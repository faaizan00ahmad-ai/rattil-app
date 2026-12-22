import 'package:rattil/core/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../data/qc_repository.dart';
import '../../data/reports_repository.dart';
import '../../data/teacher_repository.dart';
import '../../shared/async_view.dart';
import '../../core/theme.dart';
import '../../core/domain.dart';

const attendanceMarks = {'present': 'Present', 'late': 'Late', 'absent': 'Absent', 'excused': 'Excused'};

/// The QC's attendance for one class: the learner's mark with when they
/// joined and left, and the Teacher's mark. The times the Teacher and the
/// learner tapped Join class are shown next to them (the other side of
/// attendance); the QC's marks are what payroll uses.
class AttendanceSheet extends ConsumerStatefulWidget {
  const AttendanceSheet({super.key, required this.sessionId, required this.title});
  final String sessionId;
  final String title;

  static Future<void> open(BuildContext context, String sessionId, String title) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (_) => AttendanceSheet(sessionId: sessionId, title: title),
      );

  @override
  ConsumerState<AttendanceSheet> createState() => _AttendanceSheetState();
}

class _AttendanceSheetState extends ConsumerState<AttendanceSheet> {
  String? _learner;
  String? _teacher;
  DateTime? _joined;
  DateTime? _left;
  DateTime? _start;
  bool _loaded = false;
  bool _saving = false;
  String? _error;
  DateTime? _selfJoined;
  bool _teacherSuggested = false;

  void _load(ClassReport r) {
    if (_loaded) return;
    _loaded = true;
    _learner = r.studentMark;
    _teacher = r.teacherMark;
    _joined = r.joinedAt?.toLocal();
    _left = r.leftAt?.toLocal();
    _start = r.startsAt.toLocal();
  }

  Future<void> _pickTime(bool joined) async {
    final base = (joined ? _joined : _left) ?? _start ?? clock.now();
    final picked = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(base));
    if (picked == null) return;
    final day = _start ?? clock.now();
    final value = DateTime(day.year, day.month, day.day, picked.hour, picked.minute);
    setState(() => joined ? _joined = value : _left = value);
  }

  void _setMark(String mark) => setState(() {
        _learner = mark;
        if (mark == 'absent' || mark == 'excused') {
          _joined = null;
          _left = null;
        } else {
          _joined ??= _selfJoined?.toLocal() ?? _start;
        }
      });

  Future<void> _save() async {
    if (_learner == null) {
      setState(() => _error = 'Mark the learner first');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final navigator = Navigator.of(context);
    final repo = ref.read(reportsRepositoryProvider);
    try {
      await repo.recordAttendance(widget.sessionId, 'student', _learner!, joinedAt: _joined, leftAt: _left);
      if (_teacher != null) await repo.recordAttendance(widget.sessionId, 'teacher', _teacher!);
      ref.invalidate(reportProvider(widget.sessionId));
      ref.invalidate(recentReportsProvider);
      ref.invalidate(monthSheetProvider);
      ref.invalidate(attendanceMonthProvider);
      navigator.pop();
    } on PostgrestException catch (e) {
      setState(() => _error = e.message);
    } on StateError catch (e) {
      setState(() => _error = e.message);
    } catch (e) {
      setState(() => _error = 'Could not save. ${friendlyError(e)}');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final report = ref.watch(reportProvider(widget.sessionId));
    final (teacherJoined, learnerJoined) = joinTimes(ref.watch(checkInsProvider(widget.sessionId)).value ?? const []);
    final accepted = ref.watch(acceptedAtProvider(widget.sessionId)).value;
    _selfJoined = learnerJoined;
    final text = Theme.of(context).textTheme;
    final time = DateFormat.jm();
    final noTimes = _learner == 'absent' || _learner == 'excused';
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: report.when(
          loading: () => const SizedBox(height: 160, child: Center(child: CircularProgressIndicator())),
          error: (e, _) => Text('Could not load. ${friendlyError(e)}'),
          data: (r) {
            _load(r);
            // Suggest the Teacher's mark from their own join (the QC can change it).
            if (_teacher == null && teacherJoined != null && !_teacherSuggested) {
              _teacherSuggested = true;
              _teacher = teacherJoined.difference(r.startsAt).inMinutes >= lateAfterMinutes ? 'late' : 'present';
            }
            final late = _joined != null && _start != null ? _joined!.difference(_start!).inMinutes : null;
            return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Attendance · ${widget.title}', style: text.titleLarge),
              Text('Class ${time.format(r.startsAt.toLocal())}${r.endsAt == null ? '' : ' – ${time.format(r.endsAt!.toLocal())}'}'),
              const SizedBox(height: 16),
              Text('Learner', style: text.titleSmall),
              Text(learnerJoined == null
                  ? 'Has not tapped Join class in the app'
                  : 'Tapped Join class at ${time.format(learnerJoined.toLocal())}', style: text.bodySmall),
              const SizedBox(height: 6),
              Wrap(spacing: 8, children: [
                for (final m in attendanceMarks.entries)
                  ChoiceChip(label: Text(m.value), selected: _learner == m.key, onSelected: (_) => _setMark(m.key)),
              ]),
              if (!noTimes && _learner != null) ...[
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.login),
                      onPressed: () => _pickTime(true),
                      label: Text(_joined == null ? 'Joined at' : 'Joined ${time.format(_joined!)}'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.logout),
                      onPressed: () => _pickTime(false),
                      label: Text(_left == null ? 'Left at' : 'Left ${time.format(_left!)}'),
                    ),
                  ),
                ]),
                Row(children: [
                  TextButton(onPressed: () => setState(() => _joined = clock.now()), child: const Text('Joined now')),
                  TextButton(onPressed: () => setState(() => _left = clock.now()), child: const Text('Left now')),
                  const Spacer(),
                  if (late != null && late > 0)
                    Text(late >= lateAfterMinutes ? '$late min late: Late' : '$late min after start',
                        style: TextStyle(color: late >= lateAfterMinutes ? RattilColors.warn : RattilColors.ink2)),
                ]),
              ],
              const SizedBox(height: 12),
              Text('Teacher', style: text.titleSmall),
              Text([
                accepted == null ? 'Not accepted' : 'Accepted ${time.format(accepted.toLocal())}',
                teacherJoined == null ? 'has not tapped Join class' : 'joined ${time.format(teacherJoined.toLocal())}',
              ].join(' · '), style: text.bodySmall),
              const SizedBox(height: 6),
              Wrap(spacing: 8, children: [
                for (final m in attendanceMarks.entries)
                  ChoiceChip(label: Text(m.value), selected: _teacher == m.key, onSelected: (_) => setState(() => _teacher = m.key)),
              ]),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ],
              const SizedBox(height: 16),
              FilledButton(onPressed: _saving ? null : _save, child: const Text('Save attendance')),
            ]);
          },
        ),
      ),
    );
  }
}
