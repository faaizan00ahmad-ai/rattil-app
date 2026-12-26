import 'package:rattil/core/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/domain.dart';
import '../../data/class_item.dart';
import '../../data/qc_repository.dart';
import '../../data/reports_repository.dart';
import '../../shared/report_pdf.dart';
import '../../shared/text_dialog.dart';
import 'attendance_sheet.dart';
import '../../shared/async_view.dart';
import '../../core/formats.dart';

/// The placement assessment in a new learner's first class.
///
/// The usual approach in online Quran academies: listen to the learner
/// read, check letters and pronunciation, vowels and signs, fluency, tajweed
/// and anything memorised, then place them on the path Noorani Qaida →
/// Nazra (reading) → Tajweed → Hifz, with a starting lesson. The scores here
/// also become the learner's baseline for later reports.
/// The course's database name, from either form (demo data uses labels).
String? courseDbName(String? course) {
  if (course == null) return null;
  for (final c in Course.values) {
    if (c.dbName == course || c.label == course || c.label.startsWith(course)) return c.dbName;
  }
  return null;
}

class AssessmentScreen extends ConsumerStatefulWidget {
  const AssessmentScreen({super.key, required this.item});
  final ClassItem item;

  static void open(BuildContext context, ClassItem item) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => AssessmentScreen(item: item)));

  @override
  ConsumerState<AssessmentScreen> createState() => _AssessmentScreenState();
}

class _AssessmentScreenState extends ConsumerState<AssessmentScreen> {
  final _scores = <String, int>{};
  final _skipped = <String>{'memorisation'};
  String? _course;
  final _level = TextEditingController();
  final _start = TextEditingController();
  final _strengths = TextEditingController();
  final _focus = TextEditingController();
  final _notes = TextEditingController();
  bool _loaded = false;
  bool _levelEdited = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_level, _start, _strengths, _focus, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  void _load(Assessment? a) {
    if (_loaded) return;
    _loaded = true;
    _course = courseDbName(a?.course ?? widget.item.course);
    if (a == null) return;
    _scores.addAll(a.scores);
    _skipped.removeAll(a.scores.keys);
    _level.text = a.level ?? '';
    _start.text = a.startPoint ?? '';
    _strengths.text = a.strengths ?? '';
    _focus.text = a.focusAreas ?? '';
    _notes.text = a.notes ?? '';
    _levelEdited = a.level != null;
  }

  Map<String, int> get _activeScores => {for (final e in _scores.entries) if (!_skipped.contains(e.key)) e.key: e.value};

  void _score(String skill, int value) => setState(() {
        _scores[skill] = value;
        _skipped.remove(skill);
        // Keep the suggestion in step until the QC types their own.
        if (!_levelEdited) {
          final s = suggestPlacement(_activeScores);
          _course = s.course;
          _level.text = s.level;
          _start.text = s.start;
        }
      });

  Assessment _build() => Assessment(
        sessionId: widget.item.id,
        studentId: widget.item.studentId,
        studentName: widget.item.studentName,
        scores: _activeScores,
        course: _course,
        level: _level.text.trim(),
        startPoint: _start.text.trim(),
        strengths: _strengths.text.trim(),
        focusAreas: _focus.text.trim(),
        notes: _notes.text.trim(),
        when: widget.item.startsAt,
      );

  Future<void> _save({required bool send}) async {
    final missing = assessmentSkills.keys.where((k) => !_skipped.contains(k) && !_scores.containsKey(k)).toList();
    if (send && missing.isNotEmpty) {
      setState(() => _error = 'Score every skill, or mark it Not tested: ${missing.map((k) => assessmentSkills[k]!.$1).join(', ')}');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(qcRepositoryProvider).saveAssessment(_build(), send: send);
      ref.invalidate(assessmentProvider(widget.item.id));
      ref.invalidate(assessmentsProvider);
      ref.invalidate(reportProvider(widget.item.id));
      if (send) {
        navigator.pop();
        showMessage(messenger, 'Assessment sent to ${widget.item.studentName}\'s family');
      } else {
        showMessage(messenger, 'Draft saved');
      }
    } on PostgrestException catch (e) {
      setState(() => _error = userMessage(e));
    } on StateError catch (e) {
      setState(() => _error = userMessage(e));
    } catch (e) {
      setState(() => _error = 'Could not save. ${friendlyError(e)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final existing = ref.watch(assessmentProvider(widget.item.id));
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        // B-147: the learner's name, with what this is under it.
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text(widget.item.studentName, maxLines: 1, overflow: TextOverflow.ellipsis),
          Text('Placement assessment', style: Theme.of(context).textTheme.bodySmall),
        ]),
        actions: [
          IconButton(
            tooltip: 'Attendance',
            icon: const Icon(Icons.how_to_reg_outlined),
            onPressed: () => AttendanceSheet.open(context, widget.item.id, widget.item.studentName),
          ),
          IconButton(
            tooltip: 'Share PDF',
            icon: const Icon(Icons.picture_as_pdf_outlined),
            onPressed: () => sharePdf(context, () => assessmentPdf(_build()), pdfName('Assessment', widget.item.studentName, widget.item.startsAt)),
          ),
        ],
      ),
      body: existing.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Could not load. ${friendlyError(e)}')),
        data: (a) {
          _load(a);
          final avg = _activeScores.isEmpty ? null : _activeScores.values.reduce((x, y) => x + y) / _activeScores.length;
          return ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 120), children: [
            if (a?.isSent ?? false)
              Card(
                color: scheme.secondaryContainer,
                child: ListTile(
                  leading: const Icon(Icons.check_circle),
                  title: const Text('Sent to the family'),
                  subtitle: Text('${whenLabel(a!.sentAt!.toLocal())}. Sending again updates it.'),
                ),
              ),
            Text('Listen to ${widget.item.studentName} read, then score each skill.', style: text.bodyMedium),
            const SizedBox(height: 4),
            // B-147: one legend for the 1 to 5 scores.
            Text(scoreLegend, key: const ValueKey('score-legend'), style: text.bodySmall),
            const SizedBox(height: 8),
            for (final e in assessmentSkills.entries) _skill(e.key, e.value.$1, e.value.$2),
            const SizedBox(height: 8),
            Card(
              color: scheme.primaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Placement', style: text.titleMedium),
                  if (avg != null) Text('Average ${avg.toStringAsFixed(1)} / 5'),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: _course,
                    decoration: const InputDecoration(labelText: 'Recommended course'),
                    items: [for (final c in Course.values) DropdownMenuItem(value: c.dbName, child: Text(c.label))],
                    onChanged: (v) => setState(() => _course = v),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _level,
                    onChanged: (_) => _levelEdited = true,
                    decoration: const InputDecoration(labelText: 'Level', hintText: 'Beginner, Developing reader, Fluent reader...'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _start,
                    onChanged: (_) => _levelEdited = true,
                    decoration: const InputDecoration(labelText: 'Starting point', hintText: 'Noorani Qaida, lesson 5'),
                  ),
                ]),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _strengths,
              minLines: 2,
              maxLines: 4,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Strengths'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _focus,
              minLines: 2,
              maxLines: 4,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'What we will work on'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _notes,
              minLines: 2,
              maxLines: 5,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Note for the family (English)'),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: TextStyle(color: scheme.error)),
            ],
          ]);
        },
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Row(children: [
            Expanded(child: OutlinedButton(onPressed: _busy ? null : () => _save(send: false), child: const Text('Save draft'))),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: FilledButton.icon(
                onPressed: _busy ? null : () => _save(send: true),
                icon: const Icon(Icons.send),
                label: const Text('Send to family'),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _skill(String key, String title, String hint) {
    final skipped = _skipped.contains(key);
    final value = _scores[key];
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(title, style: Theme.of(context).textTheme.titleSmall)),
            TextButton(
              onPressed: () => setState(() => skipped ? _skipped.remove(key) : _skipped.add(key)),
              child: Text(skipped ? 'Test it' : 'Not tested'),
            ),
          ]),
          Text(hint, style: Theme.of(context).textTheme.bodySmall),
          if (!skipped) ...[
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 4, children: [
              for (var i = 1; i <= 5; i++)
                ChoiceChip(
                  label: Text('$i'),
                  tooltip: scoreLabels[i],
                  selected: value == i,
                  onSelected: (_) => _score(key, i),
                ),
            ]),
            if (value != null) Padding(padding: const EdgeInsets.only(top: 2), child: Text(scoreLabels[value]!)),
          ],
        ]),
      ),
    );
  }
}

/// What the family sees: the result of the assessment.
class AssessmentResultScreen extends ConsumerStatefulWidget {
  const AssessmentResultScreen({super.key, required this.assessment, this.forFamily = true});
  final Assessment assessment;
  final bool forFamily;

  @override
  ConsumerState<AssessmentResultScreen> createState() => _AssessmentResultScreenState();
}

class _AssessmentResultScreenState extends ConsumerState<AssessmentResultScreen> {
  @override
  void initState() {
    super.initState();
    if (widget.forFamily) {
      Future.microtask(() => ref.read(qcRepositoryProvider).markAssessmentRead(widget.assessment.sessionId));
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.assessment;
    final text = Theme.of(context).textTheme;
    Widget section(String title, String? body) => body == null || body.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: text.titleSmall),
              const SizedBox(height: 2),
              Text(body, style: text.bodyLarge),
            ]),
          );
    return Scaffold(
      appBar: AppBar(title: const Text('Assessment result'), actions: [
        IconButton(
          tooltip: 'Share PDF',
          icon: const Icon(Icons.picture_as_pdf_outlined),
          onPressed: () => sharePdf(context, () => assessmentPdf(a), pdfName('Assessment', a.studentName, a.when ?? clock.now())),
        ),
      ]),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        Text(a.studentName, style: text.titleLarge),
        if (a.when != null) Text(dayYearFormat.format(a.when!.toLocal())),
        const SizedBox(height: 16),
        Card(
          child: ListTile(
            leading: const Icon(Icons.school_outlined),
            title: Text(a.level ?? '-'),
            subtitle: Text([if (a.course != null) courseLabel(a.course!), if (a.startPoint != null) 'Starting at ${a.startPoint}'].join('\n')),
          ),
        ),
        const SizedBox(height: 8),
        for (final e in assessmentSkills.entries)
          if (a.scores[e.key] != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(children: [
                Expanded(child: Text(e.value.$1)),
                SizedBox(width: 90, child: LinearProgressIndicator(value: a.scores[e.key]! / 5, minHeight: 8)),
                SizedBox(width: 80, child: Text('  ${scoreLabels[a.scores[e.key]]}')),
              ]),
            ),
        const SizedBox(height: 16),
        section('Strengths', a.strengths),
        section('What we will work on', a.focusAreas),
        section('Notes', a.notes),
      ]),
    );
  }
}

/// B-147: "1 Not yet · 2 Beginning · 3 Developing · 4 Good · 5 Excellent".
final scoreLegend = [for (final e in scoreLabels.entries) '${e.key} ${e.value}'].join(' · ');
