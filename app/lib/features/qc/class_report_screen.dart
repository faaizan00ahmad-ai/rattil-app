import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart' show FilteringTextInputFormatter, LengthLimitingTextInputFormatter;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/clock.dart';
import '../../data/ayah_range.dart';
import '../../data/class_flow_repository.dart';
import '../../data/class_item.dart';
import '../../data/homework_repository.dart';
import '../../data/qc_repository.dart';
import '../../data/reports_repository.dart';
import '../../data/surah_names.dart';
import '../../shared/ayah_range_field.dart';
import '../../shared/report_pdf.dart';
import '../../shared/text_dialog.dart';
import 'attendance_sheet.dart';
import '../../shared/async_view.dart';
import '../../core/formats.dart';

/// B-137: the QC's ratings and notes are kept on this phone, per class,
/// until the report is sent.
class ReportDrafts {
  static String _key(String classId) => 'report_draft.$classId';

  static Future<Map<String, dynamic>?> load(String classId) async {
    final raw = (await SharedPreferences.getInstance()).getString(_key(classId));
    if (raw == null) return null;
    try {
      return jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  static Future<void> save(String classId, Map<String, dynamic> draft) async =>
      (await SharedPreferences.getInstance()).setString(_key(classId), jsonEncode(draft));

  static Future<void> clear(String classId) async => (await SharedPreferences.getInstance()).remove(_key(classId));
}

const homeworkLabels = {'done': 'Done', 'partly': 'Partly', 'not_done': 'Not done', 'none': 'None set'};

/// The daily report the QC sends after each class: attendance (with join
/// and leave times), what the Teacher logged, the QC's ratings for
/// recitation, tajweed and focus, last homework, and a note in English.
/// The family gets it in the app and can save it as a PDF.
class ClassReportScreen extends ConsumerStatefulWidget {
  const ClassReportScreen({super.key, required this.item});
  final ClassItem item;

  static void open(BuildContext context, ClassItem item) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ClassReportScreen(item: item)));

  @override
  ConsumerState<ClassReportScreen> createState() => _ClassReportScreenState();
}

class _ClassReportScreenState extends ConsumerState<ClassReportScreen> {
  final _notes = TextEditingController();
  late final _minutes = TextEditingController(text: '${widget.item.endsAt.difference(widget.item.startsAt).inMinutes}');
  int? _recitation;
  int? _tajweed;
  int? _focus;
  String? _homework;

  /// R6-1: the lesson and homework as ayahs, prefilled from the Teacher's
  /// log; the QC can set or correct them (Quran courses only).
  final _lessonRange = AyahRangeController();
  final _homeworkRange = AyahRangeController();

  /// Nazra, Tajweed and Hifz take ayahs; Noorani Qaida does not.
  bool get _quran => isQuranCourse(widget.item.course);

  /// Minutes taught as typed: null when empty (R5-11, sent as null).
  int? get _minutesValue => int.tryParse(_minutes.text.trim());

  /// Typed but outside 1 to 180: Send stays off until it is fixed.
  bool get _minutesBad => _minutes.text.trim().isNotEmpty && !minutesTaughtOk(_minutesValue);

  /// B-134: ratings the QC chose not to give ("Not rated").
  final _notRated = <String>{};
  Timer? _tick;
  bool _homeworkPrefilled = false;
  bool _loaded = false;
  bool _busy = false;
  String? _error;

  /// B-137: a draft from this phone, read before the form is filled.
  Map<String, dynamic>? _savedDraft;
  bool _draftRead = false;
  bool _fromDraft = false;
  bool _dirty = false;

  Map<String, dynamic> get _draftNow => {
        'notes': _notes.text,
        'minutes': _minutes.text,
        'recitation': _recitation,
        'tajweed': _tajweed,
        'focus': _focus,
        'homework': _homework,
        'notRated': _notRated.toList(),
        'lessonAyahs': _lessonRange.draft,
        'homeworkAyahs': _homeworkRange.draft,
        'ayahsChanged': _lessonRange.changed || _homeworkRange.changed,
      };

  /// Called on every change by the QC.
  void _changed() {
    _dirty = true;
    ReportDrafts.save(widget.item.id, _draftNow);
  }

  @override
  void initState() {
    super.initState();
    ReportDrafts.load(widget.item.id).then((d) {
      if (!mounted) return;
      setState(() {
        _savedDraft = d;
        _draftRead = true;
      });
    });
    // Send opens by itself when the class ends.
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  /// B-134: the report goes out only after the class.
  bool get _ended => !clock.now().toUtc().isBefore(widget.item.endsAt);

  @override
  void dispose() {
    _tick?.cancel();
    _notes.dispose();
    _minutes.dispose();
    _lessonRange.dispose();
    _homeworkRange.dispose();
    super.dispose();
  }

  void _load(ClassReport r) {
    if (_loaded || !_draftRead) return;
    _loaded = true;
    final d = _savedDraft;
    if (d != null) {
      _fromDraft = true;
      _homeworkPrefilled = true;
      _notes.text = d['notes'] as String? ?? '';
      _minutes.text = d['minutes'] as String? ?? _minutes.text;
      _recitation = (d['recitation'] as num?)?.toInt();
      _tajweed = (d['tajweed'] as num?)?.toInt();
      _focus = (d['focus'] as num?)?.toInt();
      _homework = d['homework'] as String?;
      _notRated.addAll(((d['notRated'] as List?) ?? const []).whereType<String>());
      if (d['ayahsChanged'] == true) {
        _lessonRange
          ..restore(d['lessonAyahs'] as String?)
          ..changed = true;
        _homeworkRange
          ..restore(d['homeworkAyahs'] as String?)
          ..changed = true;
      } else {
        _lessonRange.set(r.lessonRange);
        _homeworkRange.set(r.homeworkRange);
      }
      return;
    }
    _notes.text = r.qcNotes ?? '';
    if (r.minutesTaught != null) _minutes.text = '${r.minutesTaught}';
    _recitation = r.recitation;
    _tajweed = r.tajweed;
    _focus = r.focus;
    _homework = r.homeworkStatus;
    _lessonRange.set(r.lessonRange);
    _homeworkRange.set(r.homeworkRange);
  }

  /// The QC changed the ranges (only then are they sent, so a Teacher's
  /// later edit is not overwritten).
  bool get _ayahsChanged => _quran && (_lessonRange.changed || _homeworkRange.changed);

  ClassReport _draft(ClassReport r) => r.copyWith(
        qcNotes: _notes.text.trim(),
        minutesTaught: _minutesValue,
        clearMinutes: _minutesValue == null,
        recitation: _recitation,
        tajweed: _tajweed,
        focus: _focus,
        homeworkStatus: _homework,
      );

  Future<void> _send(ClassReport r) async {
    if (!_ended) {
      setState(() => _error = 'Send the report after the class ends.');
      return;
    }
    if (r.studentMark == null) {
      setState(() => _error = 'Mark the learner\'s attendance first');
      return;
    }
    final missing = [
      if (_recitation == null && !_notRated.contains('recitation')) 'Recitation',
      if (_tajweed == null && !_notRated.contains('tajweed')) 'Tajweed',
      if (_focus == null && !_notRated.contains('focus')) 'Focus',
    ];
    if (missing.isNotEmpty) {
      setState(() => _error = 'Give ${missing.join(', ')} a score, or choose Not rated.');
      return;
    }
    if (_ayahsChanged) {
      final names = ref.read(surahNamesProvider).value;
      String nameOf(int s) => surahLabel(names, s);
      final problem = [
        if (_lessonRange.problem(nameOf: nameOf) case final p?) 'Lesson ayahs: $p',
        if (_homeworkRange.problem(nameOf: nameOf) case final p?) 'Homework ayahs: $p',
      ];
      if (problem.isNotEmpty) {
        setState(() => _error = problem.join(' '));
        return;
      }
    }
    if ((r.lesson ?? '').trim().isEmpty && r.studentMark != 'absent') {
      final teacher = r.teacherName ?? 'The Teacher';
      final choice = await showDialog<String>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text('$teacher has not written remarks.'),
          content: const Text('The family sees the Teacher\'s lesson log in the report. Ask for it, or send without it.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, 'remind'), child: const Text('Remind Teacher')),
            FilledButton(onPressed: () => Navigator.pop(c, 'send'), child: const Text('Send anyway')),
          ],
        ),
      );
      if (!mounted || choice == null) return;
      if (choice == 'remind') {
        final messenger = ScaffoldMessenger.of(context);
        try {
          final sent = await ref.read(classFlowRepositoryProvider).remindTeacher(widget.item);
          showMessage(messenger, sent ? 'Reminder sent to $teacher.' : 'You reminded $teacher less than 5 minutes ago.');
        } on PostgrestException catch (e) {
          showMessage(messenger, userMessage(e));
        } catch (e) {
          showMessage(messenger, 'Could not send the reminder. ${friendlyError(e)}');
        }
        return;
      }
    }
    if (!mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(reportsRepositoryProvider).sendReport(widget.item.id, _notes.text, _minutesValue,
          recitation: _recitation,
          tajweed: _tajweed,
          focus: _focus,
          homeworkStatus: _homework,
          setRanges: _ayahsChanged,
          lessonRange: _ayahsChanged ? _lessonRange.range : null,
          homeworkRange: _ayahsChanged ? _homeworkRange.range : null);
      final resent = r.isSent;
      await ReportDrafts.clear(widget.item.id);
      ref.invalidate(reportProvider(widget.item.id));
      ref.invalidate(reportHistoryProvider(widget.item.id));
      ref.invalidate(recentReportsProvider);
      ref.invalidate(monthSheetProvider);
      navigator.pop();
      showMessage(messenger,
          resent ? 'Report updated. ${widget.item.studentName}\'s family sees the new one.' : 'Report sent to ${widget.item.studentName}\'s family');
    } on PostgrestException catch (e) {
      setState(() => _error = userMessage(e));
    } on StateError catch (e) {
      setState(() => _error = userMessage(e));
    } catch (e) {
      setState(() => _error = 'Could not send. ${friendlyError(e)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _rating(String key, String title, String hint, int? value, ValueChanged<int?> onChanged) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          // A Wrap, so a long score label goes under the title on a narrow phone.
          Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text(title, style: Theme.of(context).textTheme.titleSmall),
            if (value != null) Text(scoreLabels[value]!, style: Theme.of(context).textTheme.bodySmall),
          ]),
          Text(hint, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 4),
          Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
            for (var i = 1; i <= 5; i++)
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: '$i ${scoreLabels[i]}',
                onPressed: () {
                  setState(() {
                    _notRated.remove(key);
                    onChanged(i);
                  });
                  _changed();
                },
                icon: Icon(value != null && i <= value ? Icons.star : Icons.star_border, color: RattilColors.ink),
              ),
            const SizedBox(width: 4),
            // B-134: every rating needs a score, or "Not rated" on purpose.
            ChoiceChip(
              label: const Text('Not rated'),
              selected: value == null && _notRated.contains(key),
              onSelected: (_) {
                setState(() {
                  _notRated.add(key);
                  onChanged(null);
                });
                _changed();
              },
            ),
          ]),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final report = ref.watch(reportProvider(widget.item.id));
    final text = Theme.of(context).textTheme;
    const time = timeFormat;
    // The homework from the learner's previous class, and whether the family
    // marked it done (then "Done" is picked for the QC, who can change it).
    final prev = ref.watch(previousHomeworkProvider((widget.item.studentName, widget.item.startsAt))).value;
    if (report.value case final r?) _load(r);
    if (prev?.check != null && _loaded && _homework == null && !_homeworkPrefilled) {
      _homeworkPrefilled = true;
      _homework = 'done';
    }
    return Scaffold(
      appBar: AppBar(title: Text('Daily report · ${widget.item.studentName}')),
      body: !_draftRead
          ? const Center(child: CircularProgressIndicator())
          : report.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => LoadError(what: 'the report', error: e, onRetry: () => ref.invalidate(reportProvider(widget.item.id))),
        data: (r) {
          _load(r);
          return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 120), children: [
            if (r.isSent)
              // B-137: change it and resend; the family sees the latest and
              // the earlier one is kept.
              Card(
                child: ListTile(
                  leading: const Icon(Icons.check_circle),
                  title: Text('Sent ${whenLabel(r.sentAt!)}'),
                  subtitle: const Text('Change anything and tap Edit and resend. The family sees the new report; the old one is kept.'),
                ),
              ),
            if (_fromDraft && _dirty == false)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text('Your unsent ratings and notes from earlier are back.', style: text.bodySmall),
              ),
            Card(
              child: ListTile(
                leading: Icon(r.studentMark == null ? Icons.how_to_reg_outlined : Icons.how_to_reg),
                title: Text(r.studentMark == null ? 'Mark attendance' : 'Learner: ${attendanceMarks[r.studentMark]}'),
                subtitle: Text([
                  if (r.joinedAt != null) 'Joined ${time.format(r.joinedAt!.toLocal())}',
                  if (r.leftAt != null) 'left ${time.format(r.leftAt!.toLocal())}',
                  if ((r.lateMinutes ?? 0) > 0) '${r.lateMinutes} min late',
                  'Teacher: ${attendanceMarks[r.teacherMark] ?? 'not marked'}',
                ].join(' · ')),
                trailing: const Icon(Icons.edit),
                onTap: () => AttendanceSheet.open(context, widget.item.id, widget.item.studentName),
              ),
            ),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Teacher\'s lesson log', style: text.titleSmall),
                  const SizedBox(height: 4),
                  Text(r.covered ?? 'The Teacher has not logged this lesson yet.'),
                  if (r.mistakes != null) Text('Revise: ${r.mistakes}'),
                  if (r.homework != null) Text('Homework: ${r.homework}'),
                  if (r.teacherNotes != null) Text('Teacher\'s note: ${r.teacherNotes}'),
                ]),
              ),
            ),
            if (_quran)
              Card(
                key: const ValueKey('report-ayahs'),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 0),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Ayahs to listen to', style: text.titleSmall),
                    const SizedBox(height: 2),
                    Text('From the Teacher\'s log. Set or correct them; the learner can listen to them on repeat.',
                        style: text.bodySmall),
                    const SizedBox(height: 10),
                    AyahRangeField(
                      id: 'lesson-ayahs',
                      label: 'Lesson ayahs (optional)',
                      controller: _lessonRange,
                      onChanged: () {
                        setState(() => _error = null);
                        _changed();
                      },
                    ),
                    AyahRangeField(
                      id: 'homework-ayahs',
                      label: 'Homework ayahs (optional)',
                      controller: _homeworkRange,
                      onChanged: () {
                        setState(() => _error = null);
                        _changed();
                      },
                    ),
                  ]),
                ),
              ),
            const SizedBox(height: 6),
            _rating('recitation', 'Recitation', 'Reading accuracy and flow', _recitation, (v) => setState(() => _recitation = v)),
            _rating('tajweed', 'Tajweed', 'Pronunciation and rules', _tajweed, (v) => setState(() => _tajweed = v)),
            _rating('focus', 'Focus', 'Attention and behaviour in class', _focus, (v) => setState(() => _focus = v)),
            Text('Last homework', style: text.titleSmall),
            Builder(builder: (context) {
              if (prev == null) return const SizedBox.shrink();
              final check = prev.check;
              return Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  '"${prev.report.homework}" (${dayFormat.format(prev.report.startsAt.toLocal())}): '
                  '${check == null ? 'not marked done by the family' : '${check.byLearner ? widget.item.studentName : 'the parent'} marked it done ${whenLabel(check.doneAt.toLocal())}'}',
                  style: TextStyle(color: check == null ? null : RattilColors.good),
                ),
              );
            }),
            const SizedBox(height: 4),
            Wrap(spacing: 8, children: [
              for (final h in homeworkLabels.entries)
                ChoiceChip(
                    label: Text(h.value),
                    selected: _homework == h.key,
                    onSelected: (_) {
                      setState(() => _homework = h.key);
                      _changed();
                    }),
            ]),
            const SizedBox(height: 14),
            TextField(
              controller: _notes,
              onChanged: (_) => _changed(),
              minLines: 3,
              maxLines: 6,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Notes for the family (English)'),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('minutes-taught'),
              controller: _minutes,
              onChanged: (_) {
                setState(() {});
                _changed();
              },
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(3)],
              decoration: InputDecoration(
                labelText: 'Minutes taught',
                helperText: '1 to 180 minutes',
                errorText: _minutesBad ? minutesTaughtError : null,
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
          ]);
        },
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (!_ended)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text('You can send the report when the class ends at ${time.format(widget.item.endsAt.toLocal())}.',
                    style: text.bodySmall, textAlign: TextAlign.center),
              ),
            Row(children: [
              OutlinedButton.icon(
                onPressed: report.value == null
                    ? null
                    : () => sharePdf(context, () => dailyReportPdf(_draft(report.value!)),
                        pdfName('Daily', widget.item.studentName, widget.item.startsAt)),
                icon: const Icon(Icons.picture_as_pdf_outlined),
                label: const Text('PDF'),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  onPressed: _busy || report.value == null || !_ended || _minutesBad ? null : () => _send(report.value!),
                  icon: const Icon(Icons.send),
                  label: Text(report.value?.isSent ?? false ? 'Edit and resend' : 'Send report'),
                ),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}
