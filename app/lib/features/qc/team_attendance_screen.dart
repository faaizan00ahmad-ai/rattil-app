import 'package:rattil/core/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../data/qc_repository.dart';
import '../../data/reports_repository.dart';
import '../../shared/my_pay_screen.dart';
import '../../shared/text_dialog.dart';
import 'attendance_sheet.dart';
import '../../shared/async_view.dart';

/// The QC is the team's HR: the month's attendance for every class (the
/// learner's mark with join and leave times, and the Teacher's mark), totals
/// per learner and for the Teacher, then Submit to Admin, which locks the
/// month for payroll. The Admin sees the same screen and can reopen a month.
class TeamAttendanceScreen extends ConsumerStatefulWidget {
  const TeamAttendanceScreen({super.key, this.admin = false});
  final bool admin;

  static void openForAdmin(BuildContext context) => Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => Scaffold(appBar: AppBar(title: const Text('Attendance sheets')), body: const TeamAttendanceScreen(admin: true))));

  @override
  ConsumerState<TeamAttendanceScreen> createState() => _TeamAttendanceScreenState();
}

class _TeamAttendanceScreenState extends ConsumerState<TeamAttendanceScreen> {
  late DateTime _month = DateTime.utc(clock.now().year, clock.now().month);

  void _shift(int by) => setState(() => _month = DateTime.utc(_month.year, _month.month + by));

  Future<void> _submit(AttendanceMonth m) async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Submit ${DateFormat('MMMM').format(_month)} to the Admin?'),
        content: const Text('The Admin uses it for payroll. After this, only the Admin can change this month\'s attendance.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Submit')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(qcRepositoryProvider).submitMonth(m.teamId, _month);
      ref.invalidate(attendanceMonthProvider(_month));
      showMessage(messenger, 'Submitted. The Admin is told.');
    } on PostgrestException catch (e) {
      showMessage(messenger, e.message);
    } on StateError catch (e) {
      showMessage(messenger, e.message);
    }
  }

  Future<void> _reopen(AttendanceMonth m) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(qcRepositoryProvider).reopenMonth(m.teamId, _month);
      ref.invalidate(attendanceMonthProvider(_month));
      showMessage(messenger, 'Reopened. ${m.teamName}\'s QC can change it again.');
    } on PostgrestException catch (e) {
      showMessage(messenger, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = ref.watch(attendanceMonthProvider(_month));
    final sheet = ref.watch(monthSheetProvider(_month));
    final text = Theme.of(context).textTheme;
    final now = clock.now();
    final isCurrent = _month.year == now.year && _month.month == now.month;
    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(attendanceMonthProvider(_month));
        final _ = await ref.refresh(monthSheetProvider(_month).future);
      },
      child: ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 24), children: [
        if (!widget.admin)
          Card(
            child: ListTile(
              leading: const Icon(Icons.payments_outlined),
              title: const Text('My pay'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => Scaffold(appBar: AppBar(title: const Text('My pay')), body: const MyPayScreen()))),
            ),
          ),
        Row(children: [
          IconButton(tooltip: 'Previous month', onPressed: () => _shift(-1), icon: const Icon(Icons.chevron_left)),
          Expanded(child: Text(DateFormat('MMMM yyyy').format(_month), style: text.titleLarge, textAlign: TextAlign.center)),
          IconButton(tooltip: 'Next month', onPressed: isCurrent ? null : () => _shift(1), icon: const Icon(Icons.chevron_right)),
        ]),
        ...status.when(
          loading: () => [const LinearProgressIndicator()],
          error: (e, _) => [Text('Could not load. ${friendlyError(e)}')],
          data: (teams) => [
            for (final m in teams)
              Card(
                color: m.submitted ? const Color(0x1F2F7D57) : null,
                child: ListTile(
                  leading: Icon(m.submitted ? Icons.lock_outline : Icons.fact_check_outlined),
                  title: Text(m.teamName),
                  subtitle: Text(m.submitted
                      ? 'Submitted ${DateFormat('d MMM, h:mm a').format(m.submittedAt!.toLocal())}'
                      : '${plural(m.classes, 'class', 'classes')} so far · ${m.unmarked == 0 ? 'all marked' : '${m.unmarked} not marked'}'),
                  trailing: widget.admin
                      ? (m.submitted ? OutlinedButton(onPressed: () => _reopen(m), child: const Text('Reopen')) : null)
                      : m.submitted
                          ? null
                          : FilledButton(onPressed: m.unmarked > 0 ? null : () => _submit(m), child: const Text('Submit')),
                ),
              ),
          ],
        ),
        ...sheet.when(
          loading: () => [const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))],
          error: (e, _) => [Text('Could not load the sheet. ${friendlyError(e)}')],
          data: (rows) => _sheet(context, rows.where((r) => r.startsAt.isBefore(clock.now().toUtc())).toList()),
        ),
      ]),
    );
  }

  List<Widget> _sheet(BuildContext context, List<ClassReport> rows) {
    if (rows.isEmpty) return [const Padding(padding: EdgeInsets.all(24), child: Text('No classes this month yet.'))];
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final time = DateFormat.jm();
    final day = DateFormat('EEE d MMM');

    // Totals per learner, and for the Teacher.
    final learners = <String, List<ClassReport>>{};
    for (final r in rows) {
      (learners[r.studentName] ??= []).add(r);
    }
    int count(Iterable<ClassReport> xs, String mark, {bool teacher = false}) =>
        xs.where((r) => (teacher ? r.teacherMark : r.studentMark) == mark).length;

    final out = <Widget>[
      const SizedBox(height: 8),
      Text('Learners', style: text.titleMedium),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Table(
            columnWidths: const {0: FlexColumnWidth(2)},
            children: [
              TableRow(children: [
                for (final h in ['', 'Classes', 'Present', 'Late', 'Absent', 'Avg late'])
                  Padding(
                    padding: const EdgeInsets.all(4),
                    child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(h, style: text.labelSmall)),
                  ),
              ]),
              for (final e in learners.entries)
                TableRow(children: [
                  Padding(padding: const EdgeInsets.all(4), child: Text(e.key, style: text.titleSmall)),
                  for (final v in [
                    '${e.value.length}',
                    '${count(e.value, 'present')}',
                    '${count(e.value, 'late')}',
                    '${count(e.value, 'absent')}',
                    () {
                      final lates = e.value.map((r) => r.lateMinutes).whereType<int>().where((m) => m > 0).toList();
                      return lates.isEmpty ? '-' : '${(lates.reduce((a, b) => a + b) / lates.length).round()}m';
                    }(),
                  ])
                    Padding(padding: const EdgeInsets.all(4), child: Text(v)),
                ]),
            ],
          ),
        ),
      ),
      const SizedBox(height: 6),
      Text('Quran Teacher', style: text.titleMedium),
      Card(
        child: ListTile(
          leading: const Icon(Icons.person_outline),
          title: Text(rows.map((r) => r.teacherName).whereType<String>().firstOrNull ?? 'Teacher'),
          subtitle: Text('Present ${count(rows, 'present', teacher: true)} · Late ${count(rows, 'late', teacher: true)} · '
              'Absent ${count(rows, 'absent', teacher: true)} · Not marked ${rows.where((r) => r.teacherMark == null).length}'),
        ),
      ),
      const SizedBox(height: 6),
      Text('Every class', style: text.titleMedium),
    ];
    String? lastDay;
    for (final r in rows.reversed) {
      final d = day.format(r.startsAt.toLocal());
      if (d != lastDay) {
        out.add(Padding(padding: const EdgeInsets.fromLTRB(4, 10, 4, 2), child: Text(d, style: text.labelLarge)));
        lastDay = d;
      }
      final missing = r.studentMark == null;
      out.add(Card(
        margin: const EdgeInsets.symmetric(vertical: 2),
        child: ListTile(
          dense: true,
          leading: Text(time.format(r.startsAt.toLocal())),
          title: Text(r.studentName),
          subtitle: Text([
            'Learner: ${attendanceMarks[r.studentMark] ?? 'not marked'}',
            if (r.joinedAt != null) 'in ${time.format(r.joinedAt!.toLocal())}',
            if (r.leftAt != null) 'out ${time.format(r.leftAt!.toLocal())}',
            'Teacher: ${attendanceMarks[r.teacherMark] ?? '-'}',
          ].join(' · ')),
          trailing: Icon(missing ? Icons.error_outline : Icons.check, color: missing ? scheme.error : RattilColors.good),
          onTap: () => AttendanceSheet.open(context, r.sessionId, r.studentName),
        ),
      ));
    }
    return out;
  }
}
