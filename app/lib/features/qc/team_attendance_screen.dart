import 'package:rattil/core/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../data/qc_repository.dart';
import '../../data/reports_repository.dart';
import '../../shared/my_pay_screen.dart';
import '../../shared/text_dialog.dart';
import 'attendance_sheet.dart';
import '../../shared/async_view.dart';
import '../../core/formats.dart';

/// The QC is the team's HR: the month's attendance for every class (the
/// learner's mark with join and leave times, and the Teacher's mark), totals
/// per learner and for the Teacher, then Submit to Admin, which locks the
/// month for payroll. The Admin sees the teams first and opens one team's
/// sheet at a time (B-279), and can reopen a month.
class TeamAttendanceScreen extends ConsumerStatefulWidget {
  const TeamAttendanceScreen({super.key, this.admin = false, this.teamId, this.teamName, this.month});
  final bool admin;

  /// The Admin's sheet for one team (B-279); null shows the team cards.
  final String? teamId;
  final String? teamName;

  /// The month to open on (the current month when null).
  final DateTime? month;

  static void openForAdmin(BuildContext context) => Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => Scaffold(appBar: AppBar(title: const Text('Attendance sheets')), body: const TeamAttendanceScreen(admin: true))));

  @override
  ConsumerState<TeamAttendanceScreen> createState() => _TeamAttendanceScreenState();
}

class _TeamAttendanceScreenState extends ConsumerState<TeamAttendanceScreen> {
  // Months are UTC months, as on the server (R4-5) and in the demo.
  late DateTime _month = widget.month ?? DateTime.utc(clock.now().toUtc().year, clock.now().toUtc().month);

  /// B-152: "Every class" shows only the classes still to mark.
  bool _onlyUnmarked = false;

  final _scroll = ScrollController();
  final _everyClassKey = GlobalKey();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// "Mark N classes" shows the classes still to mark, scrolled into view.
  void _showUnmarked() {
    setState(() => _onlyUnmarked = true);
    void reveal(int tries) => WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          final target = _everyClassKey.currentContext;
          if (target != null) {
            Scrollable.ensureVisible(target, duration: const Duration(milliseconds: 250));
          } else if (tries > 0 && _scroll.hasClients) {
            // Not built yet (the list is lazy): move down and look again.
            final p = _scroll.position;
            _scroll.jumpTo((p.pixels + p.viewportDimension / 2).clamp(0, p.maxScrollExtent));
            reveal(tries - 1);
          }
        });
    reveal(6);
  }

  /// The Admin's first page lists the teams with no sheet below (B-279).
  bool get _teamList => widget.admin && widget.teamId == null;

  ({DateTime month, String? teamId}) get _sheetKey => (month: _month, teamId: widget.teamId);

  void _shift(int by) => setState(() {
        _month = DateTime.utc(_month.year, _month.month + by);
        _onlyUnmarked = false;
      });

  void _openTeam(AttendanceMonth m) => Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => TeamAttendanceScreen(admin: true, teamId: m.teamId, teamName: m.teamName, month: _month)));

  Future<void> _submit(AttendanceMonth m) async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Submit ${monthName(_month)} to the Admin?'),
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
      showMessage(messenger, userMessage(e));
    } on StateError catch (e) {
      showMessage(messenger, userMessage(e));
    }
  }

  Future<void> _reopen(AttendanceMonth m) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(qcRepositoryProvider).reopenMonth(m.teamId, _month);
      ref.invalidate(attendanceMonthProvider(_month));
      showMessage(messenger, 'Reopened. ${m.teamName}\'s QC can change it again.');
    } on PostgrestException catch (e) {
      showMessage(messenger, userMessage(e));
    }
  }

  /// What the QC's card offers (B-279): no Submit before the month ends.
  Widget? _action(AttendanceMonth m, bool isCurrent) {
    if (widget.admin || m.submitted) return null;
    if (m.unmarked > 0) {
      // B-152: says what is missing, and shows those classes.
      return FilledButton(onPressed: _showUnmarked, child: Text('Mark ${plural(m.unmarked, 'class')}'));
    }
    if (isCurrent) {
      return Text('Submit opens on 1 ${monthName(DateTime.utc(_month.year, _month.month + 1))}.',
          style: Theme.of(context).textTheme.bodyMedium);
    }
    return FilledButton(onPressed: () => _submit(m), child: const Text('Submit'));
  }

  Widget _teamCard(AttendanceMonth m, bool isCurrent) {
    final action = _action(m, isCurrent);
    return Card(
      key: ValueKey('team-sheet-${m.teamId}'),
      color: m.submitted ? const Color(0x1F2F7D57) : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ListTile(
          leading: Icon(m.submitted ? Icons.lock_outline : Icons.fact_check_outlined),
          title: Text(m.teamName),
          // B-152: a closed month says how many classes it had.
          subtitle: Text(m.submitted
              ? '${plural(m.classes, 'class')} · submitted ${whenLabel(m.submittedAt!.toLocal())}'
              : '${plural(m.classes, 'class')} so far · ${m.unmarked == 0 ? 'all marked' : '${m.unmarked} not marked'}'),
          trailing: widget.admin && m.submitted
              ? OutlinedButton(onPressed: () => _reopen(m), child: const Text('Reopen'))
              : _teamList
                  ? const Icon(Icons.chevron_right)
                  : null,
          onTap: _teamList ? () => _openTeam(m) : null,
        ),
        if (action != null) Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 12), child: action),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final status = ref.watch(attendanceMonthProvider(_month));
    final sheet = _teamList ? null : ref.watch(monthSheetProvider(_sheetKey));
    final text = Theme.of(context).textTheme;
    final now = clock.now().toUtc();
    final isCurrent = _month.year == now.year && _month.month == now.month;
    final head = <Widget>[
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
        Expanded(child: Text(monthYear(_month), style: text.titleLarge, textAlign: TextAlign.center)),
        IconButton(tooltip: 'Next month', onPressed: isCurrent ? null : () => _shift(1), icon: const Icon(Icons.chevron_right)),
      ]),
      ...status.when(
        loading: () => [const LinearProgressIndicator()],
        error: (e, _) => [LoadError(what: 'the month', error: e, onRetry: () => ref.invalidate(attendanceMonthProvider(_month)))],
        data: (teams) => [
          for (final m in teams)
            if (widget.teamId == null || m.teamId == widget.teamId) _teamCard(m, isCurrent),
        ],
      ),
    ];
    var items = const <_Item>[];
    if (sheet != null) {
      sheet.when(
        loading: () => head.add(const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))),
        error: (e, _) => head.add(LoadError(what: 'the sheet', error: e, onRetry: () => ref.invalidate(monthSheetProvider(_sheetKey)))),
        data: (rows) {
          final past = rows.where((r) => r.startsAt.isBefore(clock.now().toUtc())).toList();
          head.addAll(_summary(context, past));
          items = _classItems(past);
        },
      );
    }
    final body = RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(attendanceMonthProvider(_month));
        if (!_teamList) {
          final _ = await ref.refresh(monthSheetProvider(_sheetKey).future);
        }
      },
      child: Theme(
        data: Theme.of(context).copyWith(cardTheme: Theme.of(context).cardTheme.copyWith(margin: const EdgeInsets.symmetric(vertical: 6))),
        // B-279: "Every class" is built as it scrolls into view.
        child: CustomScrollView(
          controller: _scroll,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(pageGutter, 8, pageGutter, items.isEmpty ? 24 : 0),
              sliver: SliverList.list(children: head),
            ),
            if (items.isNotEmpty)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(pageGutter, 0, pageGutter, 24),
                sliver: SliverList.builder(itemCount: items.length, itemBuilder: (context, i) => _classTile(context, items[i])),
              ),
          ],
        ),
      ),
    );
    if (widget.admin && widget.teamId != null) {
      return Scaffold(appBar: AppBar(title: Text('${widget.teamName ?? 'Team'} · ${monthYear(_month)}')), body: body);
    }
    return body;
  }

  /// "Every class", newest first, with a heading for each day.
  List<_Item> _classItems(List<ClassReport> rows) {
    final unmarked = rows.where((r) => r.studentMark == null).length;
    final out = <_Item>[];
    String? lastDay;
    for (final r in rows.reversed) {
      if (_onlyUnmarked && unmarked > 0 && r.studentMark != null) continue;
      final d = dayFormat.format(r.startsAt.toLocal());
      if (d != lastDay) {
        out.add((day: d, report: null));
        lastDay = d;
      }
      out.add((day: null, report: r));
    }
    return out;
  }

  Widget _classTile(BuildContext context, _Item item) {
    const time = timeFormat;
    final r = item.report;
    if (r == null) {
      return Padding(
          padding: const EdgeInsets.fromLTRB(4, 10, 4, 2), child: Text(item.day!, style: Theme.of(context).textTheme.labelLarge));
    }
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 2),
      child: ListTile(
        dense: true,
        leading: Text(time.format(r.startsAt.toLocal())),
        title: Text(r.studentName),
        // B-279: both marks are named; no lone "-".
        subtitle: Text([
          'Learner: ${attendanceMarks[r.studentMark] ?? 'not marked'}',
          'Teacher: ${attendanceMarks[r.teacherMark] ?? 'not marked'}',
          if (r.joinedAt != null) 'in ${time.format(r.joinedAt!.toLocal())}',
          if (r.leftAt != null) 'out ${time.format(r.leftAt!.toLocal())}',
        ].join(' · ')),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => AttendanceSheet.open(context, r.sessionId, r.studentName),
      ),
    );
  }

  List<Widget> _summary(BuildContext context, List<ClassReport> rows) {
    if (rows.isEmpty) return [const Padding(padding: EdgeInsets.all(24), child: Text('No classes this month yet.'))];
    final text = Theme.of(context).textTheme;

    // Totals per learner, and for the Teacher.
    final learners = <String, List<ClassReport>>{};
    for (final r in rows) {
      (learners[r.studentName] ??= []).add(r);
    }
    int count(Iterable<ClassReport> xs, String mark, {bool teacher = false}) =>
        xs.where((r) => (teacher ? r.teacherMark : r.studentMark) == mark).length;
    final unmarked = rows.where((r) => r.studentMark == null).length;
    const figures = TextStyle(fontFeatures: [FontFeature.tabularFigures()]);
    const cell = EdgeInsets.symmetric(horizontal: 4, vertical: 4);

    /// B-279: the rest of the row under the name, only what is not zero.
    String details(List<ClassReport> xs) {
      final lates = xs.map((r) => r.lateMinutes).whereType<int>().where((m) => m > 0).toList();
      final excused = count(xs, 'excused');
      final notMarked = xs.where((r) => r.studentMark == null).length;
      return [
        if (excused > 0) 'Excused $excused',
        if (notMarked > 0) 'Not marked $notMarked',
        if (lates.isNotEmpty) 'Avg late ${(lates.reduce((a, b) => a + b) / lates.length).round()}m',
      ].join(' · ');
    }

    return [
      const SizedBox(height: 8),
      Text('Learners', style: text.titleMedium),
      // B-279: five columns that fit a 360 px phone with no sideways scroll;
      // the rest of each row is a line under the name.
      Card(
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Table(
            key: const ValueKey('learners-table'),
            columnWidths: const {0: FlexColumnWidth(1.8)},
            defaultColumnWidth: const FlexColumnWidth(),
            defaultVerticalAlignment: TableCellVerticalAlignment.middle,
            children: [
              TableRow(children: [
                for (final (i, h) in ['Learner', 'Classes', 'Present', 'Late', 'Absent'].indexed)
                  Padding(
                    padding: cell,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: i == 0 ? Alignment.centerLeft : Alignment.centerRight,
                      child: Text(h, style: text.labelSmall, maxLines: 1),
                    ),
                  ),
              ]),
              for (final e in learners.entries)
                TableRow(children: [
                  Padding(
                    padding: cell,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                      Text(e.key, style: text.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                      if (details(e.value).isNotEmpty) Text(details(e.value), style: text.bodySmall),
                    ]),
                  ),
                  for (final v in [
                    e.value.length,
                    count(e.value, 'present'),
                    count(e.value, 'late'),
                    count(e.value, 'absent'),
                  ])
                    Padding(
                      padding: cell,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: Text('$v', textAlign: TextAlign.end, style: figures, maxLines: 1),
                      ),
                    ),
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
      Row(key: _everyClassKey, children: [
        Expanded(child: Text('Every class', style: text.titleMedium)),
        // B-152: one chip for the classes still to mark.
        if (unmarked > 0)
          FilterChip(
            key: const ValueKey('unmarked-chip'),
            label: Text('Unmarked ($unmarked)'),
            selected: _onlyUnmarked,
            onSelected: (v) => setState(() => _onlyUnmarked = v),
          ),
      ]),
    ];
  }
}

/// A row of "Every class": a day heading or one class.
typedef _Item = ({String? day, ClassReport? report});
