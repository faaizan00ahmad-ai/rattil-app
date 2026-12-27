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
  // The Teacher's mark was saved before or tapped by the QC (not only the
  // suggestion): the Teacher line then states only the facts.
  bool _teacherChosen = false;

  void _load(ClassReport r) {
    if (_loaded) return;
    _loaded = true;
    _learner = r.studentMark;
    _teacher = r.teacherMark;
    _teacherChosen = r.teacherMark != null;
    _joined = r.joinedAt?.toLocal();
    _left = r.leftAt?.toLocal();
    _start = r.startsAt.toLocal();
  }

  Future<void> _pickTime(bool joined, {DateTime? initial}) async {
    final base = initial ?? (joined ? _joined : _left) ?? _start ?? clock.now().toLocal();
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
    if (mark == 'late') await _pickTime(true, initial: _selfJoined?.toLocal() ?? clock.now().toLocal());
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
      // One call: both marks save, or neither does (R5-1).
      await repo.recordClassAttendance(widget.sessionId,
          learnerMark: _learner!, joinedAt: _joined, leftAt: _left, teacherMark: _teacher);
      ref.invalidate(reportProvider(widget.sessionId));
      ref.invalidate(recentReportsProvider);
      ref.invalidate(monthSheetProvider);
      ref.invalidate(attendanceMonthProvider);
      navigator.pop();
    } on PostgrestException catch (e) {
      if (!mounted) return;
      setState(() => _error = userMessage(e));
    } on StateError catch (e) {
      if (!mounted) return;
      setState(() => _error = userMessage(e));
    } catch (e) {
      if (!mounted) return;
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
            // Scrolls on a small phone with large text (R5-1).
            return SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Attendance · ${widget.title}', style: text.titleLarge),
              Text('Class ${time.format(r.startsAt.toLocal())}${r.endsAt == null ? '' : ' – ${time.format(r.endsAt!.toLocal())}'}'),
              const SizedBox(height: 16),
              Text('Learner', style: text.titleSmall),
              Text(learnerHint(joined: _joined, left: _left, tappedJoin: learnerJoined),
                  key: const ValueKey('learner-hint'), style: text.bodySmall),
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
                      label: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(_joined == null ? 'In' : 'In ${time.format(_joined!)}', maxLines: 1)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.logout),
                      onPressed: () => _pickTime(false),
                      label: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(_left == null ? 'Out' : 'Out ${time.format(_left!)}', maxLines: 1)),
                    ),
                  ),
                ]),
                // A wrap: the minutes go under the buttons on a narrow phone.
                Wrap(spacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  TextButton(onPressed: () => setState(() => _joined = clock.now().toLocal()), child: const Text('Joined now')),
                  TextButton(onPressed: () => setState(() => _left = clock.now().toLocal()), child: const Text('Left now')),
                  if (late != null && late > 0)
                    Text(late >= lateAfter || _learner == 'late' ? '$late min late' : '$late min after start',
                        key: const ValueKey('learner-late'),
                        style: TextStyle(color: late >= lateAfter ? RattilColors.warn : RattilColors.ink2)),
                ]),
              ],
              const SizedBox(height: 12),
              Text('Teacher', style: text.titleSmall),
              Text(accepted == null ? 'Not accepted' : 'Accepted ${time.format(accepted.toLocal())}', style: text.bodySmall),
              // B-051: the suggested mark until the QC chooses one, then the
              // join with its minutes (R5-1).
              Text(
                  teacherJoinLine(
                      startsAt: r.startsAt,
                      joinedAt: teacherJoined,
                      suggested: suggested,
                      chosen: _teacherChosen ? _teacher : null,
                      absentAfter: absentAfter),
                  key: const ValueKey('teacher-join-line'),
                  style: text.bodySmall),
              const SizedBox(height: 6),
              Wrap(spacing: 8, children: [
                for (final m in attendanceMarks.entries)
                  ChoiceChip(label: Text(m.value), selected: _teacher == m.key, onSelected: (_) => setState(() {
                            _teacher = m.key;
                            _teacherChosen = true;
                          })),
              ]),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ],
              const SizedBox(height: 16),
              FilledButton(onPressed: _saving ? null : _save, child: const Text('Save attendance')),
            ]));
          },
        ),
      ),
    );
  }
}

/// R5-1: the learner's line. The recorded times when there are any
/// ("Joined 4:47 PM · left 5:15 PM"), else when they tapped Join class in
/// the app, else that they have not.
String learnerHint({required DateTime? joined, required DateTime? left, required DateTime? tappedJoin}) {
  if (joined != null) {
    final inAt = 'Joined ${timeFormat.format(joined.toLocal())}';
    return left == null ? inAt : '$inAt · left ${timeFormat.format(left.toLocal())}';
  }
  if (left != null) return 'Left ${timeFormat.format(left.toLocal())}';
  if (tappedJoin == null) return 'Has not tapped Join class in the app';
  return 'Tapped Join class at ${timeFormat.format(tappedJoin.toLocal())}';
}

/// B-051, R5-1: the Teacher's line. While no mark is [chosen], the
/// suggestion with its reason ("Suggested: Absent (not joined 20 min after
/// start)"); once one is, only the facts ("Joined 2:13 AM · 8 min after
/// start", "Has not tapped Join class yet").
String teacherJoinLine(
    {required DateTime startsAt,
    required DateTime? joinedAt,
    required String? suggested,
    required String? chosen,
    required int absentAfter}) {
  final m = joinedAt?.difference(startsAt).inMinutes;
  if (chosen == null && suggested != null) {
    final why = switch (suggested) {
      'absent' => 'not joined $absentAfter min after start',
      'late' => 'joined ${m ?? 0} min after start',
      _ => 'joined on time',
    };
    return 'Suggested: ${attendanceMarks[suggested]} ($why)';
  }
  if (joinedAt == null) return 'Has not tapped Join class yet';
  final when = m! <= 0 ? 'on time' : '$m min after start';
  return 'Joined ${timeFormat.format(joinedAt.toLocal())} · $when';
}
