import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/ayah_range.dart';
import '../../data/class_item.dart';
import '../../data/reports_repository.dart';
import '../../data/surah_names.dart';
import '../../shared/async_view.dart';
import '../../shared/ayah_range_field.dart';

/// B-135: the learner's last class with a lesson logged, before [before].
final lastLessonProvider = FutureProvider.family<ClassReport?, (String, DateTime)>((ref, k) async {
  final (learner, before) = k;
  final reports = await ref.watch(recentReportsProvider(false).future);
  final earlier = reports
      .where((r) => r.studentName == learner && r.startsAt.isBefore(before) && (r.lesson ?? '').trim().isNotEmpty)
      .toList()
    ..sort((a, b) => b.startsAt.compareTo(a.startsAt));
  return earlier.firstOrNull;
});

/// "Last time: Lesson 7, to page 15 · Homework: read page 15 twice".
String lastTimeLine(ClassReport r) => [
      'Last time: ${r.lesson}${(r.toRef ?? '').isEmpty ? '' : ', to ${r.toRef}'}',
      if ((r.homework ?? '').isNotEmpty) 'Homework: ${r.homework}',
    ].join(' · ');

/// B-136: the remarks a Teacher is writing are kept on this phone, per
/// class, until they are saved, so leaving the screen loses nothing.
class RemarksDrafts {
  static String _key(String classId) => 'remarks_draft.$classId';

  static Future<Map<String, String>?> load(String classId) async {
    final raw = (await SharedPreferences.getInstance()).getString(_key(classId));
    if (raw == null) return null;
    try {
      return (jsonDecode(raw) as Map).map((k, v) => MapEntry(k as String, '$v'));
    } catch (_) {
      return null;
    }
  }

  static Future<void> save(String classId, Map<String, String> fields) async {
    final prefs = await SharedPreferences.getInstance();
    if (fields.values.every((v) => v.trim().isEmpty)) {
      await prefs.remove(_key(classId));
    } else {
      await prefs.setString(_key(classId), jsonEncode(fields));
    }
  }

  static Future<void> clear(String classId) async => (await SharedPreferences.getInstance()).remove(_key(classId));
}

/// Quick homework for the Teacher (B-135).
const homeworkChips = ['Revise this page', 'Read twice', 'Learn next ayahs'];

/// The Teacher's remarks on a class: what was taught, mistakes, homework
/// and a note. The QC uses them for the daily report, and the family sees the
/// note as "From the Teacher". Opens with any earlier entry for this class.
class LessonLogScreen extends ConsumerStatefulWidget {
  const LessonLogScreen({super.key, required this.item});
  final ClassItem item;

  static void open(BuildContext context, ClassItem item) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => LessonLogScreen(item: item)));

  @override
  ConsumerState<LessonLogScreen> createState() => _LessonLogScreenState();
}

class _LessonLogScreenState extends ConsumerState<LessonLogScreen> {
  final _lesson = TextEditingController();
  final _from = TextEditingController();
  final _to = TextEditingController();
  final _mistakes = TextEditingController();
  final _homework = TextEditingController();
  final _notes = TextEditingController();

  /// R6-1: the lesson and homework as ayahs (Quran courses only).
  final _lessonRange = AyahRangeController();
  final _homeworkRange = AyahRangeController();
  bool _loaded = false;
  bool _fromPrefilled = false;
  bool _busy = false;
  String? _error;

  /// B-136: "Write what was taught" under the Lesson field.
  String? _lessonError;
  final _lessonKey = GlobalKey();
  final _lessonFocus = FocusNode();

  /// A draft from this phone (B-136), read once when the screen opens.
  Map<String, String>? _draft;
  bool _draftRead = false;
  bool _fromDraft = false;
  Timer? _draftTimer;

  Map<String, TextEditingController> get _fields =>
      {'lesson': _lesson, 'from': _from, 'to': _to, 'mistakes': _mistakes, 'homework': _homework, 'notes': _notes};

  @override
  void initState() {
    super.initState();
    RemarksDrafts.load(widget.item.id).then((d) {
      if (!mounted) return;
      setState(() {
        _draft = d;
        _draftRead = true;
      });
    });
  }

  /// What the draft keeps: the text fields and the two ranges.
  Map<String, String> get _draftNow => {
        for (final e in _fields.entries) e.key: e.value.text,
        'lesson_ayahs': _lessonRange.draft,
        'homework_ayahs': _homeworkRange.draft,
      };

  /// Called on every edit by the Teacher (not when the form is filled in).
  void _keepDraft() {
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 400), () {
      RemarksDrafts.save(widget.item.id, _draftNow);
    });
  }

  @override
  void dispose() {
    // Keep what was typed (a quick back press loses nothing).
    if (_draftTimer?.isActive == true) {
      _draftTimer!.cancel();
      RemarksDrafts.save(widget.item.id, _draftNow);
    }
    for (final c in _fields.values) {
      c.dispose();
    }
    _lessonRange.dispose();
    _homeworkRange.dispose();
    _lessonFocus.dispose();
    super.dispose();
  }

  void _fill(ClassReport r) {
    if (_loaded) return;
    _loaded = true;
    final d = _draft;
    if (d != null) {
      _fromDraft = true;
      for (final e in _fields.entries) {
        e.value.text = d[e.key] ?? '';
      }
      _lessonRange.restore(d['lesson_ayahs']);
      _homeworkRange.restore(d['homework_ayahs']);
      return;
    }
    _lesson.text = r.lesson ?? '';
    _from.text = r.fromRef ?? '';
    _to.text = r.toRef ?? '';
    _mistakes.text = r.mistakes ?? '';
    _homework.text = r.homework ?? '';
    _notes.text = r.teacherNotes ?? '';
    _lessonRange.set(r.lessonRange);
    _homeworkRange.set(r.homeworkRange);
  }

  /// Nazra, Tajweed and Hifz take ayahs; Noorani Qaida does not.
  bool get _quran => isQuranCourse(widget.item.course);

  Future<void> _save() async {
    if (_lesson.text.trim().isEmpty) {
      setState(() => _lessonError = 'Write what was taught');
      // Scroll to the field and put the cursor in it.
      final ctx = _lessonKey.currentContext;
      if (ctx != null) await Scrollable.ensureVisible(ctx, alignment: 0.2, duration: const Duration(milliseconds: 250));
      _lessonFocus.requestFocus();
      return;
    }
    if (_quran) {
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
    setState(() {
      _busy = true;
      _error = null;
      _lessonError = null;
    });
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(reportsRepositoryProvider).saveLessonLog(
            widget.item.id,
            lesson: _lesson.text,
            fromRef: _from.text,
            toRef: _to.text,
            mistakes: _mistakes.text,
            homework: _homework.text,
            notes: _notes.text,
            setRanges: _quran,
            lessonRange: _quran ? _lessonRange.range : null,
            homeworkRange: _quran ? _homeworkRange.range : null,
          );
      ref.invalidate(reportProvider(widget.item.id));
      ref.invalidate(studentProgressProvider);
      ref.invalidate(recentReportsProvider); // Students tab: last lesson and homework
      _draftTimer?.cancel();
      await RemarksDrafts.clear(widget.item.id);
      navigator.pop();
      messenger.showSnackBar(SnackBar(content: Text('Remarks saved for ${widget.item.studentName}')));
    } catch (e) {
      setState(() => _error = 'Could not save. ${friendlyError(e)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _field(TextEditingController c, String label, {String? hint, int lines = 1, Key? key, FocusNode? focus, String? error}) => Padding(
        key: key,
        padding: const EdgeInsets.only(bottom: 14),
        child: TextField(
          controller: c,
          focusNode: focus,
          minLines: lines,
          maxLines: lines + 2,
          textCapitalization: TextCapitalization.sentences,
          onChanged: (_) {
            _keepDraft();
            if (error != null) setState(() => _lessonError = null);
          },
          decoration: InputDecoration(labelText: label, hintText: hint, errorText: error),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final report = ref.watch(reportProvider(widget.item.id));
    final last = ref.watch(lastLessonProvider((widget.item.studentName, widget.item.startsAt))).value;
    return Scaffold(
      appBar: AppBar(title: Text('Class remarks · ${widget.item.studentName}')),
      body: !_draftRead
          ? const Center(child: CircularProgressIndicator())
          : report.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => LoadError(what: 'the remarks', error: e, onRetry: () => ref.invalidate(reportProvider(widget.item.id))),
        data: (r) {
          _fill(r);
          // "From" starts where the learner stopped last time (once, on a new log).
          if (last != null && !_fromPrefilled) {
            _fromPrefilled = true;
            if (_from.text.isEmpty && _lesson.text.isEmpty && (last.toRef ?? '').isNotEmpty) _from.text = last.toRef!;
          }
          final text = Theme.of(context).textTheme;
          // B-136: Save stays pinned above the keyboard.
          return Column(children: [
            Expanded(
              child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
            children: [
              if (_fromDraft)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text('Your unsaved remarks from earlier are back. Save to send them to the QC.', style: text.bodySmall),
                ),
              if (last != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Icon(Icons.history, size: 18),
                    const SizedBox(width: 8),
                    Expanded(child: Text(lastTimeLine(last), style: text.bodyMedium)),
                  ]),
                ),
              _field(_lesson, 'Lesson or surah',
                  hint: 'e.g. Surah Al-Mulk, or Qaida lesson 7', key: _lessonKey, focus: _lessonFocus, error: _lessonError),
              // Side by side when there is room; one under the other on a
              // narrow phone, so the labels are never cut.
              LayoutBuilder(
                builder: (context, box) => box.maxWidth >= 420
                    ? Row(children: [
                        Expanded(child: _field(_from, 'From (page or ayah)')),
                        const SizedBox(width: 12),
                        Expanded(child: _field(_to, 'To (page or ayah)')),
                      ])
                    : Column(children: [_field(_from, 'From (page or ayah)'), _field(_to, 'To (page or ayah)')]),
              ),
              if (_quran)
                AyahRangeField(
                  id: 'lesson-ayahs',
                  label: 'Lesson ayahs (optional)',
                  controller: _lessonRange,
                  onChanged: () {
                    _keepDraft();
                    if (_error != null) setState(() => _error = null);
                  },
                ),
              _field(_mistakes, 'Mistakes to revise', lines: 2),
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Wrap(spacing: 8, runSpacing: 4, children: [
                  for (final h in homeworkChips)
                    ActionChip(
                        label: Text(h),
                        onPressed: () {
                          setState(() => _homework.text = h);
                          _keepDraft();
                        }),
                ]),
              ),
              _field(_homework, 'Homework', lines: 2),
              if (_quran)
                AyahRangeField(
                  id: 'homework-ayahs',
                  label: 'Homework ayahs (optional)',
                  controller: _homeworkRange,
                  onChanged: () {
                    _keepDraft();
                    if (_error != null) setState(() => _error = null);
                  },
                ),
              _field(_notes, 'Your remarks on today\'s class', hint: 'How the learner did, what to work on', lines: 3),
              Text('The QC uses these for the daily report; the family sees them as "From the Teacher".',
                  style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 8),
              if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(onPressed: _busy ? null : _save, child: const Text('Save remarks')),
                ),
              ),
            ),
          ]);
        },
      ),
    );
  }
}
