import 'package:rattil/core/clock.dart';
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../safeguarding/safeguarding_screens.dart';

import '../../core/domain.dart';
import '../../core/roles.dart';
import '../../core/live_data.dart';
import '../../core/shift.dart';
import '../../core/time_zones.dart';
import '../../data/chat_repository.dart';
import '../../data/class_flow_repository.dart';
import '../../data/class_item.dart';
import '../../data/class_link_repository.dart';
import '../../data/classes_repository.dart';
import '../../data/complaints_repository.dart';
import '../../data/modules_repository.dart';
import '../../data/reports_repository.dart';
import '../../data/teacher_repository.dart';
import '../../data/video_repository.dart';
import '../../shared/chat_screens.dart';
import '../../shared/join_class.dart';
import '../../shared/reports_list.dart';
import '../../shared/role_shell.dart' show shellTabRequestProvider;
import '../../shared/text_dialog.dart';
import 'assessment_screen.dart';
import 'attendance_sheet.dart';
import 'class_people_line.dart';
import 'class_report_screen.dart';
import 'meeting_links_screen.dart';
import 'qc_inbox_screen.dart';
import 'start_class_sheet.dart';
import '../../shared/async_view.dart';
import '../../core/formats.dart';
import '../../shared/info_button.dart';

/// Where a class stands on the QC's day.
enum ClassStage {
  upcoming('Upcoming'),
  startNow('Start now'),
  live('Started'),
  reportDue('Report due'),
  done('Report sent');

  const ClassStage(this.label);
  final String label;
}

ClassStage stageOf(ClassItem c, {required bool hasLink, required bool reportSent, DateTime? now}) {
  final t = now ?? clock.now();
  if (reportSent) return ClassStage.done;
  if (t.isAfter(c.endsAt)) return ClassStage.reportDue;
  if (hasLink) return ClassStage.live;
  if (t.isAfter(c.startsAt.subtract(const Duration(minutes: 15)))) return ClassStage.startNow;
  return ClassStage.upcoming;
}

/// B-101: things to do are warn, a running class is neutral, and good is
/// only for a class that is finished (report sent).
PillTone stageTone(ClassStage s) => switch (s) {
      ClassStage.upcoming || ClassStage.live => PillTone.neutral,
      ClassStage.startNow || ClassStage.reportDue => PillTone.warn,
      ClassStage.done => PillTone.good,
    };

String untilText(DateTime start, DateTime now) {
  final d = start.difference(now);
  if (d.inMinutes <= 0) return 'now';
  if (d.inMinutes < 60) return 'in ${d.inMinutes} min';
  final h = d.inHours;
  final m = d.inMinutes % 60;
  return m == 0 ? 'in ${h}h' : 'in ${h}h ${m}m';
}

/// QC Today's filter chips (B-128): every class, or one stage.
enum QcFilter {
  all('All'),
  toStart('To start'),
  live('Live'),
  reportDue('Report due'),
  done('Done');

  const QcFilter(this.label);
  final String label;

  bool matches(ClassStage s) => switch (this) {
        QcFilter.all => true,
        QcFilter.toStart => s == ClassStage.upcoming || s == ClassStage.startNow,
        QcFilter.live => s == ClassStage.live,
        QcFilter.reportDue => s == ClassStage.reportDue,
        QcFilter.done => s == ClassStage.done,
      };
}

/// The QC's day: what to start next, then every class with its stage and
/// one-tap actions (start on Google Meet, attendance, report or assessment,
/// message the family).
class QcTodayScreen extends ConsumerStatefulWidget {
  const QcTodayScreen({super.key});

  @override
  ConsumerState<QcTodayScreen> createState() => _QcTodayScreenState();
}

class _QcTodayScreenState extends ConsumerState<QcTodayScreen> {
  late final Timer _tick;
  var _filter = QcFilter.all;
  var _ticks = 0;
  late DateTime _updatedAt = clock.now();

  @override
  void initState() {
    super.initState();
    // B-157: every 15 seconds while a class is live (else every 30), the
    // links, check-ins, reports and complaints load again without a pull.
    _tick = Timer.periodic(liveClassRefetch, (_) {
      if (!mounted) return;
      _ticks++;
      final items = ref.read(shiftClassesProvider(shiftAt())).value ?? const <ClassItem>[];
      if (anyClassLive(items, clock.now()) || _ticks.isEven) {
        _reload();
      } else {
        setState(() {});
      }
    });
  }

  void _reload() {
    ref.invalidate(complaintsProvider);
    ref.invalidate(reportProvider);
    ref.invalidate(classLinkProvider);
    ref.invalidate(checkInsProvider);
    ref.invalidate(acceptedAtProvider);
    setState(() => _updatedAt = clock.now());
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    setState(() => _updatedAt = clock.now());
    ref.invalidate(classLinkProvider);
    ref.invalidate(reportProvider);
    ref.invalidate(complaintsProvider);
    ref.invalidate(acceptedAtProvider);
    ref.invalidate(checkInsProvider);
    final shift = shiftAt();
    ref.invalidate(previousShiftClassesProvider(shift));
    final _ = await ref.refresh(shiftClassesProvider(shift).future);
  }

  @override
  Widget build(BuildContext context) {
    // B-122: "Today" is tonight's shift (noon to noon, Pakistan time).
    final classes = ref.watch(shiftClassesProvider(shiftAt()));
    // B-157: Realtime changes to classes reload at once.
    ref.listen(liveTickProvider('class_sessions'), (_, _) => _reload());
    return RefreshIndicator(
      onRefresh: _refresh,
      child: classes.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => LoadError(what: 'your classes', error: e, onRetry: _refresh),
        // Cancelled and moved classes are not on tonight's list.
        data: (items) => _body(context, items.where((c) => !c.isNotRunning).toList(),
            cancelled: items.where((c) => c.status == 'cancelled_academy').toList()),
      ),
    );
  }

  Widget _body(BuildContext context, List<ClassItem> items, {List<ClassItem> cancelled = const []}) {
    final now = clock.now();
    final shift = shiftAt(now);
    final lateAfter = ref.watch(lateStartMinutesProvider);
    // B-122: classes of the last shift with attendance or the report missing.
    final stillToDo = [
      for (final c in ref.watch(previousShiftClassesProvider(shift)).value ?? const <ClassItem>[])
        if (now.isAfter(c.endsAt) && qcStillToDo(c, ref.watch(reportProvider(c.id)).value)) c,
    ];
    final stages = {
      for (final c in items)
        c.id: stageOf(
          c,
          hasLink: ref.watch(classLinkProvider(c.id)).value?.started ?? false,
          reportSent: ref.watch(reportProvider(c.id)).value?.isSent ?? false,
          now: now,
        ),
    };
    // B-142: only the complaints the QC can act on ("To handle").
    final openComplaints = ref.watch(complaintsProvider).value?.where((c) => c.canAct(AppRole.qc)).length;
    final next = items.where((c) => now.isBefore(c.endsAt) && stages[c.id] != ClassStage.done).firstOrNull;
    final shown = items.where((c) => _filter.matches(stages[c.id]!)).toList();
    // B-281: last shift's classes whose report is still not sent count as
    // reports due too, so the tile, the chip and "Still to do" agree.
    final overdue = [
      for (final c in stillToDo)
        if (!(ref.watch(reportProvider(c.id)).value?.isSent ?? false)) c,
    ];
    final reportsDue = _countStage(stages.values, QcFilter.reportDue) + overdue.length;
    int count(QcFilter f) => f == QcFilter.reportDue ? reportsDue : _countStage(stages.values, f);
    // With "Report due" chosen, the overdue cards join the list and leave
    // "Still to do", so nothing shows twice.
    final listsOverdue = _filter == QcFilter.reportDue && items.isNotEmpty;
    final stillShown = listsOverdue ? [for (final c in stillToDo) if (!overdue.contains(c)) c] : stillToDo;
    final meetLinks =
        (ref.watch(videoOptionsProvider).value?.meetEnabled ?? true) && ref.watch(moduleAccessProvider).on('qc_meet_links');
    final text = Theme.of(context).textTheme;

    return GutterList(children: [
      // B-128: the shift's dates on one line, nothing beside them.
      FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(shift.title, key: const ValueKey('shift-title'), style: text.titleLarge, maxLines: 1),
      ),
      // One short line: when it was updated, whose times these are, and
      // Meet links (rooms prepared ahead) while Google Meet is on.
      Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text('Updated ${localTime(_updatedAt)}', key: const ValueKey('updated-at'), style: text.bodySmall),
        const ZoneTag(family: true),
        if (meetLinks)
          TextButton.icon(
            style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
            onPressed: () => MeetingLinksScreen.open(context),
            icon: const Icon(Icons.link, size: 18),
            label: const Text('Meet links'),
          ),
      ]),
      const SizedBox(height: 10),
      // B-142: each tile sets the filter (Complaints opens the Inbox).
      _StatRow(tiles: [
        _Stat(label: 'Classes', value: '${items.length}', icon: Icons.event, onTap: () => setState(() => _filter = QcFilter.all)),
        _Stat(
            label: 'Live',
            value: '${count(QcFilter.live)}',
            icon: Icons.videocam_outlined,
            onTap: () => setState(() => _filter = QcFilter.live)),
        _Stat(
            label: 'Reports',
            value: '$reportsDue',
            icon: Icons.assignment_late_outlined,
            semantics: '${plural(reportsDue, 'report')} to send, show them',
            onTap: () => setState(() => _filter = QcFilter.reportDue)),
        _Stat(
          label: 'Complaints',
          value: openComplaints == null ? '-' : '$openComplaints',
          icon: Icons.report_outlined,
          semantics: '${plural(openComplaints ?? 0, 'complaint')} to handle, open the inbox',
          onTap: () {
            ref.read(inboxPartProvider.notifier).open(InboxPart.complaints);
            ref.read(shellTabRequestProvider.notifier).open(const ['Inbox', 'Complaints']);
          },
        ),
      ]),
      const SizedBox(height: 14),
      if (items.isEmpty)
        const Card(child: ListTile(leading: Icon(Icons.free_breakfast_outlined), title: Text('No classes tonight')))
      else if (next != null)
        _UpNext(item: next, stage: stages[next.id]!, now: now, lateAfter: lateAfter)
      else
        const Card(
          child: ListTile(
            leading: Icon(Icons.task_alt, color: RattilColors.good),
            title: Text('All of tonight\'s classes are done'),
            subtitle: Text("Send last week's weekly reports by Monday evening."),
          ),
        ),
      const SizedBox(height: 14),
      if (items.isNotEmpty) ...[
        // B-128: a wrap of chips with counts, so nothing is cut at 360 px.
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final f in QcFilter.values)
            ChoiceChip(
              key: ValueKey('qc-filter-${f.name}'),
              label: Text('${f.label} ${count(f)}'),
              selected: _filter == f,
              onSelected: (_) => setState(() => _filter = f),
            ),
        ]),
        const SizedBox(height: 8),
        if (shown.isEmpty && !(listsOverdue && overdue.isNotEmpty))
          const Padding(padding: EdgeInsets.all(16), child: Text('No classes in this list right now.')),
        for (final c in shown) _ClassCard(item: c, stage: stages[c.id]!, now: now, lateAfter: lateAfter),
        if (listsOverdue)
          for (final c in overdue) _ClassCard(item: c, stage: ClassStage.reportDue, now: now, showDay: true),
      ],
      // B-037 / R4-8: tonight's classes the academy cancelled stay, greyed,
      // with nothing to start or report (as on the Teacher's Today).
      if (_filter == QcFilter.all || items.isEmpty)
        for (final c in cancelled)
          Opacity(
            key: ValueKey('not-running-${c.id}'),
            opacity: 0.55,
            child: Card(
              child: ListTile(
                title: Text(c.studentName, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text('${timeFormat.format(c.startsAt.toLocal())} · ${c.notRunningLabel}'),
              ),
            ),
          ),
      if (stillShown.isNotEmpty) ...[
        const SizedBox(height: 8),
        Text('Still to do', style: text.titleMedium),
        Text('From the last shift: ${plural(stillShown.length, 'class', 'classes')} with attendance or the report missing.',
            style: text.bodySmall),
        const SizedBox(height: 6),
        for (final c in stillShown)
          _ClassCard(
            item: c,
            stage: stageOf(c, hasLink: false, reportSent: ref.watch(reportProvider(c.id)).value?.isSent ?? false, now: now),
            now: now,
            showDay: true,
          ),
      ],
    ]);
  }
}

/// B-281: the four tiles in one row, or two rows of two when a label at
/// 12 px (with the phone's text size) would not fit a quarter of the width.
class _StatRow extends StatelessWidget {
  const _StatRow({required this.tiles});
  final List<_Stat> tiles;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final style = Theme.of(context).textTheme.labelSmall?.copyWith(fontSize: 12);
        final scaler = MediaQuery.textScalerOf(context);
        final widest = tiles.map((t) {
          final p = TextPainter(text: TextSpan(text: t.label, style: style), textScaler: scaler, textDirection: TextDirection.ltr)
            ..layout();
          final w = p.width;
          p.dispose();
          return w;
        }).fold<double>(0, (a, b) => a > b ? a : b);
        // Each tile loses its margin and padding ([_Stat.inset]).
        if (box.maxWidth / tiles.length - _Stat.inset >= widest + 1) return Row(children: tiles);
        final half = (tiles.length / 2).ceil();
        return Column(children: [
          Row(children: tiles.sublist(0, half)),
          const SizedBox(height: 6),
          Row(children: tiles.sublist(half)),
        ]);
      });
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value, required this.icon, required this.onTap, this.semantics});
  final String label;
  final String value;
  final IconData icon;
  final VoidCallback onTap;

  /// What a screen reader says (B-112); else "3 Live, show them".
  final String? semantics;

  /// The width a tile gives up around its label: margin and padding.
  static const inset = 6.0 + 4.0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Expanded(
      child: Card(
        margin: const EdgeInsets.symmetric(horizontal: 3),
        color: scheme.surfaceContainerHighest,
        clipBehavior: Clip.antiAlias,
        child: Semantics(
          button: true,
          excludeSemantics: true,
          label: semantics ?? '$value $label, show them',
          child: InkWell(
            onTap: onTap,
            child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 2),
          child: Column(children: [
            Icon(icon, size: 18, color: scheme.primary),
            Text(value, style: Theme.of(context).textTheme.headlineSmall),
            // B-281: one 12 px size for every tile, never shrunk.
            Text(label,
                key: ValueKey('stat-$label'),
                textAlign: TextAlign.center,
                maxLines: 2,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(fontSize: 12)),
          ]),
            ),
          ),
        ),
      ),
    );
  }
}

class StageChip extends StatelessWidget {
  const StageChip(this.stage, {super.key, this.lateMinutes, this.reportLeft});
  final ClassStage stage;

  /// B-137: for a report due, the time left to send it.
  final Duration? reportLeft;

  /// B-133: an unstarted class past the Admin's "QC started the class late
  /// after" setting shows "Late start · 6 min" in the bad style.
  final int? lateMinutes;

  @override
  Widget build(BuildContext context) {
    if (lateMinutes != null) return StatusPill('Late start · $lateMinutes min', tone: PillTone.bad);
    final left = reportLeft;
    if (stage == ClassStage.reportDue && left != null) {
      return StatusPill(reportDueLabel(left), tone: reportDueTone(left));
    }
    return StatusPill(stage.label, tone: stageTone(stage));
  }
}

/// B-137: "Report due · 1 h 20 m left", or "Report overdue · 25 m".
String reportDueLabel(Duration left) =>
    left.isNegative ? 'Report overdue · ${shortDuration(left)}' : 'Report due · ${shortDuration(left)} left';

/// Warn under 30 minutes left, bad once overdue; plain before that.
PillTone reportDueTone(Duration left) {
  if (left.isNegative) return PillTone.bad;
  if (left < const Duration(minutes: 30)) return PillTone.warn;
  return PillTone.neutral;
}

/// How many classes of tonight [f] matches.
int _countStage(Iterable<ClassStage> stages, QcFilter f) => stages.where(f.matches).length;

/// B-142: the QC's finished steps for a class, as labels on the card.
List<String> doneSteps(ClassReport? r) => [
      if (r?.studentMark != null) '✓ Attendance',
      if (r?.isSent ?? false) '✓ Report sent',
    ];

/// True when the QC still owes something for a class that ran (B-122
/// "Still to do"): the learner's attendance, or the daily report.
bool qcStillToDo(ClassItem c, ClassReport? r) {
  if (r == null) return false;
  if (r.studentMark == null) return true;
  return c.status != 'assessment' && !r.isSent;
}

/// The class to act on now, with one big button.
class _UpNext extends ConsumerWidget {
  const _UpNext({required this.item, required this.stage, required this.now, required this.lateAfter});
  final ClassItem item;
  final ClassStage stage;
  final DateTime now;
  final int lateAfter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    const time = timeFormat;
    final live = stage == ClassStage.live;
    final inApp = !(ref.watch(classLinkProvider(item.id)).value?.isMeet ?? true);
    final assessment = item.status == 'assessment';
    final late = lateStartMinutes(item, started: live, now: now, lateAfter: lateAfter);
    return Card(
      color: scheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(
              child: Text(
                  live
                      ? 'In class now'
                      : late != null
                          ? 'Late start · $late min'
                          : 'Up next · ${untilText(item.startsAt, now)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.bodySmall?.copyWith(color: late != null ? RattilColors.bad : RattilColors.ink2, fontWeight: FontWeight.w500)),
            ),
            if (assessment) const Chip(label: Text('Assessment'), visualDensity: VisualDensity.compact),
          ]),
          const SizedBox(height: 4),
          Text(item.studentName,
              maxLines: 1, overflow: TextOverflow.ellipsis, style: text.titleLarge),
          Text('${courseLabel(item.course)} · ${time.format(item.startsAt.toLocal())} – ${time.format(item.endsAt.toLocal())}',
              style: text.bodySmall),
          if (familyLine(item.startsAt, item.homeZone) case final fam?) Text(fam, style: text.bodySmall),
          const SizedBox(height: 4),
          ClassPeopleLine(item: item),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: () => StartClassSheet.open(context, item),
                icon: Icon(live ? (inApp ? Icons.videocam : Icons.link) : Icons.video_call),
                label: Text(live ? (inApp ? 'Class room' : 'Class link') : 'Start class'),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filledTonal(
              tooltip: 'Attendance',
              onPressed: () => AttendanceSheet.open(context, item.id, item.studentName),
              icon: const Icon(Icons.how_to_reg),
            ),
            if (live)
              IconButton.filledTonal(tooltip: 'Join class', onPressed: () => joinClass(context, item), icon: const Icon(Icons.login)),
          ]),
        ]),
      ),
    );
  }
}

/// The smallest tap target on a class card (B-281).
const _tap = BoxConstraints(minWidth: 44, minHeight: 44);

class _ClassCard extends ConsumerWidget {
  const _ClassCard({required this.item, required this.stage, required this.now, this.lateAfter, this.showDay = false});
  final ClassItem item;
  final ClassStage stage;
  final DateTime now;

  /// Minutes after the start a class counts as a late start (null: never).
  final int? lateAfter;

  /// Show the day (a class from the last shift).
  final bool showDay;

  Future<void> _message(BuildContext context, WidgetRef ref) async {
    final navigator = Navigator.of(context);
    final threadId = await ref.read(chatRepositoryProvider).openChat(item.studentId);
    final teacher = ref.read(reportProvider(item.id)).value?.teacherName;
    await navigator.push(MaterialPageRoute<void>(
        builder: (_) => ChatScreen(
            threadId: threadId, title: item.studentName, studentId: item.studentId, staff: teacher == null ? null : '$teacher (Teacher)')));
    ref.invalidate(chatInboxProvider);
  }

  void _report(BuildContext context) {
    // The Admin may have switched this off for the QC (B-068).
    final access = ProviderScope.containerOf(context).read(moduleAccessProvider);
    final needed = item.status == 'assessment' ? 'qc_assessments' : (stage == ClassStage.done ? null : 'qc_daily_reports');
    if (needed != null && !access.on(needed)) {
      showMessage(ScaffoldMessenger.of(context), moduleOffMessage);
      return;
    }
    if (item.status == 'assessment') {
      AssessmentScreen.open(context, item);
    } else if (stage == ClassStage.done) {
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ReportDetailScreen(sessionId: item.id, forParent: false)));
    } else {
      ClassReportScreen.open(context, item);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const time = timeFormat;
    final text = Theme.of(context).textTheme;
    final dueLeft = stage == ClassStage.reportDue ? reportTimeLeft(item, now: now, dueHours: ref.watch(reportDueHoursProvider)) : null;
    final tone = dueLeft != null ? reportDueTone(dueLeft) : stageTone(stage);
    // A side stripe only for things that need doing (warn) or are wrong.
    final stripe = tone == PillTone.warn || tone == PillTone.bad ? StatusPill.colorOf(tone) : Colors.transparent;
    final report = ref.watch(reportProvider(item.id)).value;
    final assessment = item.status == 'assessment';
    final inApp = !(ref.watch(classLinkProvider(item.id)).value?.isMeet ?? true);
    final late = lateAfter == null ? null : lateStartMinutes(item, started: stage == ClassStage.live, now: now, lateAfter: lateAfter!);
    final (label, icon, action) = switch (stage) {
      ClassStage.upcoming || ClassStage.startNow => ('Start class', Icons.video_call, () => StartClassSheet.open(context, item)),
      ClassStage.live => inApp
          ? ('Class room', Icons.videocam, () => StartClassSheet.open(context, item))
          : ('Class link', Icons.link, () => StartClassSheet.open(context, item)),
      ClassStage.reportDue => (assessment ? 'Assessment' : 'Write report', Icons.edit_note, () => _report(context)),
      ClassStage.done => (assessment ? 'Assessment' : 'View report', Icons.description_outlined, () => _report(context)),
    };
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(width: 5, color: stripe),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 8, 6),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                // The stage pill goes under the time when both do not fit.
                Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text.rich(
                    TextSpan(children: [
                      if (showDay) TextSpan(text: '${weekdayName(item.startsAt, short: true)} ', style: text.titleMedium),
                      TextSpan(text: time.format(item.startsAt.toLocal()), style: text.titleMedium),
                      TextSpan(text: '  –  ${time.format(item.endsAt.toLocal())}', style: text.bodySmall),
                    ]),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  StageChip(stage,
                          lateMinutes: late,
                          reportLeft: report?.isSent ?? false
                              ? null
                              : reportTimeLeft(item, now: now, dueHours: ref.watch(reportDueHoursProvider))),
                ]),
                // B-124: the family's time under the class time.
                if (familyLine(item.startsAt, item.homeZone) case final fam?) Text(fam, style: text.bodySmall),
                const SizedBox(height: 4),
                Row(children: [
                  Flexible(child: Text(item.studentName, style: text.titleMedium)),
                  if (assessment) ...[
                    const SizedBox(width: 6),
                    const Icon(Icons.assignment_ind_outlined, size: 16),
                    const Flexible(child: Text(' Assessment', overflow: TextOverflow.ellipsis)),
                  ],
                ]),
                if (stage != ClassStage.done) ...[
                  const SizedBox(height: 2),
                  // B-281: once the class has ended, what the QC still owes.
                  if (now.isAfter(item.endsAt))
                    Text(report?.studentMark == null ? 'Attendance not marked' : 'Attendance marked',
                        key: const ValueKey('attendance-state'), style: text.bodySmall)
                  else
                    ClassPeopleLine(item: item),
                ],
                Text([
                  courseLabel(item.course),
                  if (stage == ClassStage.upcoming) untilText(item.startsAt, now),
                  if (report?.studentMark != null) attendanceMarks[report!.studentMark]!,
                  if ((report?.lateMinutes ?? 0) > 0) '${report!.lateMinutes} min late',
                ].join(' · ')),
                // B-142: what is done, in words.
                if (doneSteps(report).isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(doneSteps(report).join('   '),
                        key: const ValueKey('done-steps'),
                        style: text.bodySmall?.copyWith(color: RattilColors.good, fontWeight: FontWeight.w500)),
                  ),
                const SizedBox(height: 6),
                // B-281: the main button has its own row, so its label is never cut.
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.tonalIcon(
                    key: const ValueKey('class-card-main'),
                    onPressed: action,
                    icon: Icon(icon, size: 18),
                    label: FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1, softWrap: false)),
                  ),
                ),
                // Under it, the other actions, each at least 44 by 44.
                Wrap(children: [
                  IconButton(
                    constraints: _tap,
                    tooltip: 'Attendance',
                    onPressed: () => AttendanceSheet.open(context, item.id, item.studentName),
                    icon: Icon(report?.studentMark == null ? Icons.how_to_reg_outlined : Icons.how_to_reg),
                  ),
                  if (stage != ClassStage.reportDue && stage != ClassStage.done)
                    IconButton(
                      constraints: _tap,
                      tooltip: assessment ? 'Assessment' : 'Report',
                      onPressed: () => _report(context),
                      icon: const Icon(Icons.edit_note),
                    ),
                  if (ref.watch(moduleAccessProvider).on('qc_messages'))
                    IconButton(
                      constraints: _tap,
                      tooltip: 'Message family',
                      onPressed: () => _message(context, ref),
                      icon: const Icon(Icons.chat_bubble_outline),
                    ),
                  // B-026: always on (the safeguarding module is locked).
                  ConstrainedBox(
                    constraints: _tap,
                    child: Center(
                      widthFactor: 1,
                      heightFactor: 1,
                      child: ReportConcernButton(studentId: item.studentId, learnerName: item.studentName, source: 'qc_today'),
                    ),
                  ),
                ]),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}
