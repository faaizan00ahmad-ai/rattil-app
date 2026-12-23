import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/class_item.dart';
import '../../data/reports_repository.dart';
import '../../shared/async_view.dart';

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
  bool _loaded = false;
  bool _fromPrefilled = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_lesson, _from, _to, _mistakes, _homework, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  void _fill(ClassReport r) {
    if (_loaded) return;
    _loaded = true;
    _lesson.text = r.lesson ?? '';
    _from.text = r.fromRef ?? '';
    _to.text = r.toRef ?? '';
    _mistakes.text = r.mistakes ?? '';
    _homework.text = r.homework ?? '';
    _notes.text = r.teacherNotes ?? '';
  }

  Future<void> _save() async {
    if (_lesson.text.trim().isEmpty) {
      setState(() => _error = 'Write what was taught');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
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
          );
      ref.invalidate(reportProvider(widget.item.id));
      ref.invalidate(studentProgressProvider);
      ref.invalidate(recentReportsProvider); // Students tab: last lesson and homework
      navigator.pop();
      messenger.showSnackBar(SnackBar(content: Text('Remarks saved for ${widget.item.studentName}')));
    } catch (e) {
      setState(() => _error = 'Could not save. ${friendlyError(e)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _field(TextEditingController c, String label, {String? hint, int lines = 1}) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: TextField(
          controller: c,
          minLines: lines,
          maxLines: lines + 2,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(labelText: label, hintText: hint),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final report = ref.watch(reportProvider(widget.item.id));
    final last = ref.watch(lastLessonProvider((widget.item.studentName, widget.item.startsAt))).value;
    return Scaffold(
      appBar: AppBar(title: Text('Class remarks · ${widget.item.studentName}')),
      body: report.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Could not load. ${friendlyError(e)}')),
        data: (r) {
          _fill(r);
          // "From" starts where the learner stopped last time (once, on a new log).
          if (last != null && !_fromPrefilled) {
            _fromPrefilled = true;
            if (_from.text.isEmpty && _lesson.text.isEmpty && (last.toRef ?? '').isNotEmpty) _from.text = last.toRef!;
          }
          final text = Theme.of(context).textTheme;
          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              if (last != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Icon(Icons.history, size: 18),
                    const SizedBox(width: 8),
                    Expanded(child: Text(lastTimeLine(last), style: text.bodyMedium)),
                  ]),
                ),
              _field(_lesson, 'Lesson or surah', hint: 'e.g. Surah Al-Mulk, or Qaida lesson 7'),
              Row(children: [
                Expanded(child: _field(_from, 'From', hint: 'ayah or page')),
                const SizedBox(width: 12),
                Expanded(child: _field(_to, 'To', hint: 'ayah or page')),
              ]),
              _field(_mistakes, 'Mistakes to revise', lines: 2),
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Wrap(spacing: 8, runSpacing: 4, children: [
                  for (final h in homeworkChips)
                    ActionChip(label: Text(h), onPressed: () => setState(() => _homework.text = h)),
                ]),
              ),
              _field(_homework, 'Homework', lines: 2),
              _field(_notes, 'Your remarks on today\'s class', hint: 'How the learner did, what to work on', lines: 3),
              Text('The QC reads these for the daily report, and the family sees your remarks as "From the Teacher".',
                  style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 8),
              if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              const SizedBox(height: 12),
              FilledButton(onPressed: _busy ? null : _save, child: const Text('Save remarks')),
            ],
          );
        },
      ),
    );
  }
}
