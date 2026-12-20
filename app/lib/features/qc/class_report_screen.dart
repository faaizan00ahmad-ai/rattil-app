import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../data/class_item.dart';
import '../../data/reports_repository.dart';

const _marks = {'present': 'Present', 'late': 'Late', 'absent': 'Absent', 'excused': 'Excused'};

/// QC marks attendance, reads the Teacher's log, adds English notes and
/// sends the daily report to the parent.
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
  bool _loaded = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _notes.dispose();
    _minutes.dispose();
    super.dispose();
  }

  Future<void> _mark(String attendee, String mark) async {
    try {
      await ref.read(reportsRepositoryProvider).markAttendance(widget.item.id, attendee, mark);
      ref.invalidate(reportProvider(widget.item.id));
    } catch (e) {
      setState(() => _error = 'Could not save attendance: $e');
    }
  }

  Future<void> _send() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(reportsRepositoryProvider).sendReport(widget.item.id, _notes.text, int.tryParse(_minutes.text) ?? 0);
      ref.invalidate(reportProvider(widget.item.id));
      ref.invalidate(recentReportsProvider);
      navigator.pop();
      messenger.showSnackBar(SnackBar(content: Text('Report sent to ${widget.item.studentName}\'s family')));
    } on PostgrestException catch (e) {
      setState(() => _error = e.message);
    } on StateError catch (e) {
      setState(() => _error = e.message);
    } catch (e) {
      setState(() => _error = 'Could not send: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _attendance(String title, String attendee, String? current) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 6),
          Wrap(spacing: 8, children: [
            for (final m in _marks.entries)
              ChoiceChip(label: Text(m.value), selected: current == m.key, onSelected: (_) => _mark(attendee, m.key)),
          ]),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final report = ref.watch(reportProvider(widget.item.id));
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: Text('Class report · ${widget.item.studentName}')),
      body: report.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Could not load: $e')),
        data: (r) {
          if (!_loaded) {
            _loaded = true;
            _notes.text = r.qcNotes ?? '';
          }
          return ListView(
            padding: const EdgeInsets.all(20),
            children: [
              if (r.isSent)
                const Card(child: ListTile(leading: Icon(Icons.check_circle), title: Text('Report already sent. Sending again updates it.'))),
              _attendance('Learner', 'student', r.studentMark),
              _attendance('Teacher', 'teacher', r.teacherMark),
              const Divider(height: 28),
              Text('Teacher\'s lesson log', style: text.titleSmall),
              const SizedBox(height: 6),
              Text(r.covered ?? 'The Teacher has not logged this lesson yet.'),
              if (r.mistakes != null) Text('Revise: ${r.mistakes}'),
              if (r.homework != null) Text('Homework: ${r.homework}'),
              if (r.teacherNotes != null) Text('Teacher\'s note: ${r.teacherNotes}'),
              const Divider(height: 28),
              TextField(
                controller: _notes,
                minLines: 3,
                maxLines: 6,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Notes for the family (English)'),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _minutes,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Minutes taught'),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ],
              const SizedBox(height: 18),
              FilledButton.icon(
                icon: const Icon(Icons.send),
                onPressed: _busy ? null : _send,
                label: const Text('Send report'),
              ),
            ],
          );
        },
      ),
    );
  }
}
