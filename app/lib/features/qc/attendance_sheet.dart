import 'package:rattil/core/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../data/class_flow_repository.dart';
import '../../data/qc_repository.dart';
import '../../data/reports_repository.dart';
import '../../data/teacher_repository.dart';
import '../../shared/async_view.dart';
import '../../core/theme.dart';
import '../../core/formats.dart';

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

  Future<void> _pickTime(bool joined, {DateTime? initial}) async {
    final base = initial ?? (joined ? _joined : _left) ?? _start ?? clock.now();
    final picked = await showTimePicker(
        context: context,
        initialTime: TimeOfDay.fromDateTime(base),
        initialEntryMode: TimePickerEntryMode.input,
        helpText: joined ? 'When did they join?' : 'When did they leave?');
    if (picked == null || !mounted) return;
    setState(() => joined ? _joined = _onClassDay(picked) : _left = _onClassDay(picked));
  }

  /// The picked time on the class's day; a class near midnight keeps a time
  /// after midnight on the next day (the night shift).
  DateTime _onClassDay(TimeOfDay t) {
    final start = _start ?? clock.now();
    var value = DateTime(start.year, start.month, start.day, t.hour, t.minute);
    if (value.isBefore(start.subtract(const Duration(hours: 12)))) value = value.add(const Duration(days: 1));
    if (value.isAfter(start.add(const Duration(hours: 12)))) value = value.subtract(const Duration(days: 1));
    return value;
  }

  Future<void> _setMark(String mark) async {
    setState(() {
      _learner = mark;
      if (mark == 'absent' || mark == 'excused') {
        _joined = null;
        _left = null;
      } else if (mark == 'present') {
        _joined ??= _selfJoined?.toLocal() ?? _start;
      }
    });
    // B-139: a late learner: ask when they joined (their own Join, else now).
    if (mark == 'late') await _pickTime(true, initial: _selfJoined?.toLocal() ?? clock.now());
  }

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
    final lateAfter = ref.watch(lateAfterMinutesProvider);
    final absentAfter = ref.watch(absentAfterMinutesProvider);
    final text = Theme.of(context).textTheme;
    const time = timeFormat;
    final noTimes = _learner == 'absent' || _learner == 'excused';
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: report.when(
          loading: () => const SizedBox(height: 160, child: Center(child: CircularProgressIndicator())),
          error: (e, _) => Text('Could not load. ${friendlyError(e)}'),
          data: (r) {
            _load(r);
            // B-051: suggest the Teacher's mark from their own join, by the
            // Admin's late and absent minutes (the QC can change it).
            final suggested = suggestedTeacherMark(
                startsAt: r.startsAt, joinedAt: teacherJoined, now: clock.now(), lateAfter: lateAfter, absentAfter: absentAfter);
            if (_teacher == null && suggested != null && !_teacherSuggested) {
              _teacherSuggested = true;
              _teacher = suggested;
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
                // A wrap: the minutes go under the buttons on a narrow phone.
                Wrap(spacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  TextButton(onPressed: () => setState(() => _joined = clock.now()), child: const Text('Joined now')),
                  TextButton(onPressed: () => setState(() => _left = clock.now()), child: const Text('Left now')),
                  if (late != null && late > 0)
                    Text(late >= lateAfter || _learner == 'late' ? '$late min late' : '$late min after start',
                        key: const ValueKey('learner-late'),
                        style: TextStyle(color: late >= lateAfter ? RattilColors.warn : RattilColors.ink2)),
                ]),
              ],
              const SizedBox(height: 12),
              Text('Teacher', style: text.titleSmall),
              Text(accepted == null ? 'Not accepted' : 'Accepted ${time.format(accepted.toLocal())}', style: text.bodySmall),
              // B-051: the join with its minutes and the suggested mark.
              Text(
                  teacherJoinLine(
                      startsAt: r.startsAt, joinedAt: teacherJoined, suggested: suggested, absentAfter: absentAfter),
                  key: const ValueKey('teacher-join-line'),
                  style: text.bodySmall),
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

/// B-051: "Joined 2:13 AM · 8 min after start → Present", or "Not joined
/// yet", or "Not joined 20 min after start → Absent".
String teacherJoinLine({required DateTime startsAt, required DateTime? joinedAt, required String? suggested, required int absentAfter}) {
  final mark = suggested == null ? '' : ' → ${attendanceMarks[suggested]}';
  if (joinedAt == null) {
    return suggested == 'absent' ? 'Not joined $absentAfter min after start$mark' : 'Has not tapped Join class yet';
  }
  final m = joinedAt.difference(startsAt).inMinutes;
  final when = m <= 0 ? 'on time' : '$m min after start';
  return 'Joined ${timeFormat.format(joinedAt.toLocal())} · $when$mark';
}
