import 'package:rattil/core/clock.dart';
import '../../core/formats.dart';
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/live_data.dart';
import '../../core/office_time.dart';
import '../../core/time_zones.dart';
import '../../data/class_flow_repository.dart';
import '../../data/oversight_repository.dart';
import '../../data/qc_repository.dart';
import '../../shared/async_view.dart';
import '../../shared/join_class.dart';
import '../../shared/reports_list.dart';
import '../../shared/info_button.dart';
import '../../shared/text_dialog.dart';
import '../qc/assessment_screen.dart';

/// B-101: the stage in one of the four pill styles. Good only for done.
PillTone monitorTone(MonitorStage s) => switch (s) {
      MonitorStage.lateStart || MonitorStage.notStarted || MonitorStage.reportOverdue => PillTone.bad,
      MonitorStage.reportDue => PillTone.warn,
      MonitorStage.done => PillTone.good,
      MonitorStage.live || MonitorStage.upcoming || MonitorStage.cancelled => PillTone.neutral,
    };

class MonitorChip extends StatelessWidget {
  const MonitorChip(this.stage, {super.key, this.lateMinutes});
  final MonitorStage stage;

  /// B-133: "Late start · 6 min".
  final int? lateMinutes;

  @override
  Widget build(BuildContext context) => StatusPill(
        stage == MonitorStage.lateStart && lateMinutes != null ? 'Late start · $lateMinutes min' : monitorStageLabels[stage]!,
        tone: monitorTone(stage),
        icon: stage == MonitorStage.live ? Icons.circle : null,
      );
}

String _err(Object e) => e is PostgrestException ? e.message : e is StateError ? e.message : friendlyError(e);

/// Asks the office for a reminder and sends it to the team's QC. The field
/// starts with the suggested text (B-159); [sessionId] names the class, so
/// every office screen shows "Reminded 8:59 PM by Nadia".
Future<void> remindQc(BuildContext context, WidgetRef ref,
    {required String teamId, required String qcName, String? suggestion, String? sessionId, DateTime? day}) async {
  final messenger = ScaffoldMessenger.of(context);
  final r = await showTextDialog<bool>(
    context,
    title: 'Remind $qcName',
    message: 'The QC gets this as a notification.',
    label: 'Message to the QC',
    initial: suggestion ?? '',
    actions: const [('Send reminder', true)],
  );
  if (r == null) return;
  final text = r.$2.trim();
  if (text.isEmpty) {
    showMessage(messenger, 'Write what the QC should do.');
    return;
  }
  try {
    await ref.read(oversightRepositoryProvider).nudge(teamId, text, sessionId: sessionId);
    if (day != null) ref.invalidate(classNudgesProvider(day));
    showMessage(messenger, 'Reminder sent to $qcName.');
  } catch (e) {
    showMessage(messenger, _err(e));
  }
}

/// B-037: asks, then cancels [c] for the academy. The family gets a free
/// makeup and a message saying sorry; the monitor refreshes.
Future<void> cancelByAcademy(BuildContext context, WidgetRef ref, MonitorClass c, MonitorStage stage) async {
  final messenger = ScaffoldMessenger.of(context);
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('Cancel ${c.studentName}\'s class by the academy?'),
      content: const Text('The family gets a free makeup class, booked within 7 days, and a message saying sorry.'),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Keep the class')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: RattilColors.bad, foregroundColor: Colors.white),
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Cancel by academy'),
        ),
      ],
    ),
  );
  if (ok != true) return;
  try {
    await ref.read(oversightRepositoryProvider).cancelByAcademy(c.sessionId, monitorStageLabels[stage] ?? '');
    ref.invalidate(monitorProvider);
    showMessage(messenger, 'Cancelled. The family is told and has a makeup credit.');
  } catch (e) {
    showMessage(messenger, _err(e));
  }
}

String? _suggestion(MonitorClass c, MonitorStage s) => switch (s) {
      MonitorStage.lateStart => c.inApp
          ? '${c.studentName}\'s class started at ${localTime(c.startsAt)}. Please start it in the app now.'
          : '${c.studentName}\'s class started at ${localTime(c.startsAt)}. Please start the Meet and paste the link now.',
      MonitorStage.notStarted => '${c.studentName}\'s class at ${localTime(c.startsAt)} was not started. Please mark attendance and tell us why.',
      MonitorStage.reportDue || MonitorStage.reportOverdue =>
        'Please send ${c.studentName}\'s ${c.isAssessment ? 'assessment result' : 'daily report'} for ${dayDate(c.startsAt)}.',
      _ => null,
    };

// ------------------------------------------------------------------ class monitor

/// B-177: the four tiles are also the filter.
enum MonitorFilter { all, live, lateOrMissed, done }

bool monitorShows(MonitorFilter f, MonitorStage s) => switch (f) {
      MonitorFilter.all => true,
      MonitorFilter.live => s == MonitorStage.live,
      MonitorFilter.lateOrMissed => needsAttention(s),
      MonitorFilter.done => s == MonitorStage.done,
    };

/// "Today · Tue 22 Dec", "Yesterday · Mon 21 Dec", "Wed 16 Dec".
String monitorDayLabel(DateTime day, [DateTime? now]) {
  final label = dayLabel(day, now: now);
  final date = dayDate(day);
  return label == date || label.startsWith(date) ? label : '$label · $date';
}

/// Every team's classes for a day: which started on time, which are live,
/// which still need attendance or a report. The office can join any class as
/// an observer and remind the QC.
class ClassMonitorScreen extends ConsumerStatefulWidget {
  const ClassMonitorScreen({super.key, this.initialFilter = MonitorFilter.all});

  /// The dashboard's "Late or missed" tile opens the monitor filtered.
  final MonitorFilter initialFilter;

  static Future<void> open(BuildContext context, {MonitorFilter filter = MonitorFilter.all}) => Navigator.of(context).push(
      MaterialPageRoute<void>(
          builder: (_) => Scaffold(appBar: AppBar(title: const Text('Classes')), body: ClassMonitorScreen(initialFilter: filter))));

  @override
  ConsumerState<ClassMonitorScreen> createState() => _ClassMonitorScreenState();
}

class _ClassMonitorScreenState extends ConsumerState<ClassMonitorScreen> {
  late DateTime _day = _today();
  late var _filter = widget.initialFilter;
  late DateTime _now = clock.now().toUtc();
  Timer? _tick;

  /// B-156: when the list was last fetched.
  DateTime? _updatedAt;

  static DateTime _today() {
    final n = clock.now();
    return DateTime(n.year, n.month, n.day);
  }

  @override
  void initState() {
    super.initState();
    // The clock for the stages; fetching again is the live tick's job (B-156).
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() => _now = clock.now().toUtc());
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  /// B-177: tap the day to jump to another one (two weeks back, one ahead).
  Future<void> _pickDay() async {
    final today = _today();
    final picked = await showModalBottomSheet<DateTime>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * 0.7),
          child: ListView(shrinkWrap: true, children: [
            for (var i = 7; i >= -14; i--)
              Builder(builder: (_) {
                final d = DateTime(today.year, today.month, today.day + i);
                return ListTile(
                  title: Text(monitorDayLabel(d)),
                  trailing: d == _day ? const Icon(Icons.check) : null,
                  onTap: () => Navigator.pop(c, d),
                );
              }),
          ]),
        ),
      ),
    );
    if (picked != null) setState(() => _day = picked);
  }

  @override
  Widget build(BuildContext context) {
    final value = ref.watch(monitorProvider(_day));
    final nudges = ref.watch(classNudgesProvider(_day)).value ?? const <String, ClassNudge>{};
    final lateAfter = ref.watch(lateStartMinutesProvider);
    final timeFirst = ref.watch(officeTimeFirstProvider);
    // B-156: a class a QC just started shows without a pull: Realtime on
    // class_sessions, or a fetch every 30 seconds.
    ref.listen(liveTickProvider('class_sessions'), (_, _) {
      setState(() => _now = clock.now().toUtc());
      ref.invalidate(monitorProvider(_day));
      ref.invalidate(classNudgesProvider(_day));
    });
    ref.listen(monitorProvider(_day), (_, next) {
      if (next.hasValue && !next.isLoading) setState(() => _updatedAt = clock.now());
    });
    _updatedAt ??= value.hasValue ? clock.now() : null;
    final zones = ref.watch(homeZonesProvider(zoneKey((value.value ?? const <MonitorClass>[]).map((c) => c.studentId)))).value ?? const {};
    final text = Theme.of(context).textTheme;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
        child: Row(children: [
          IconButton(
            tooltip: 'Previous day',
            onPressed: () => setState(() => _day = DateTime(_day.year, _day.month, _day.day - 1)),
            icon: const Icon(Icons.chevron_left),
          ),
          Expanded(
            child: Semantics(
              button: true,
              label: 'Choose a day',
              child: InkWell(
                key: const ValueKey('monitor-day'),
                borderRadius: BorderRadius.circular(12),
                onTap: _pickDay,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Column(children: [
                    Text(monitorDayLabel(_day), textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: text.titleMedium),
                    if (_updatedAt != null) Text('Updated ${localTime(_updatedAt!)}', textAlign: TextAlign.center, style: text.bodySmall),
                  ]),
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Next day',
            onPressed: () => setState(() => _day = DateTime(_day.year, _day.month, _day.day + 1)),
            icon: const Icon(Icons.chevron_right),
          ),
          // B-125: which time comes first (both always show).
          PopupMenuButton<String>(
            tooltip: officeTimeMenuTooltip,
            icon: const Icon(Icons.schedule),
            initialValue: timeFirst,
            onSelected: (v) => ref.read(officeTimeFirstProvider.notifier).set(v),
            itemBuilder: (_) => [
              const PopupMenuItem<String>(enabled: false, child: Text(officeTimeMenuHeading)),
              for (final e in officeTimeChoices.entries) CheckedPopupMenuItem(value: e.key, checked: e.key == timeFirst, child: Text(e.value)),
            ],
          ),
        ]),
      ),
      Expanded(
        child: AsyncView(
          value: value,
          onRetry: () => ref.invalidate(monitorProvider(_day)),
          builder: (all) {
            final stages = {for (final c in all) c.sessionId: c.stage(_now, lateMinutes: lateAfter)};
            int count(MonitorFilter f) => all.where((c) => monitorShows(f, stages[c.sessionId]!)).length;
            final late = count(MonitorFilter.lateOrMissed);
            final shown = all.where((c) => monitorShows(_filter, stages[c.sessionId]!)).toList();
            Widget tile(MonitorFilter f, String label, {Color? color}) => CountTile(
                  key: ValueKey('monitor-tile-${f.name}'),
                  label: label,
                  value: count(f),
                  color: color,
                  selected: _filter == f && f != MonitorFilter.all,
                  onTap: () => setState(() => _filter = _filter == f ? MonitorFilter.all : f),
                );
            return RefreshIndicator(
              onRefresh: () async {
                setState(() => _now = clock.now().toUtc());
                ref.invalidate(classNudgesProvider(_day));
                final _ = await ref.refresh(monitorProvider(_day).future);
              },
              child: GutterList(top: 4, children: [
                // B-177: four equal tiles in one row; each is a filter.
                Row(children: [
                  Expanded(child: tile(MonitorFilter.all, 'Classes')),
                  const SizedBox(width: 8),
                  Expanded(child: tile(MonitorFilter.live, 'Live')),
                  const SizedBox(width: 8),
                  Expanded(child: tile(MonitorFilter.lateOrMissed, 'Late', color: late > 0 ? RattilColors.bad : null)),
                  const SizedBox(width: 8),
                  Expanded(child: tile(MonitorFilter.done, 'Done')),
                ]),
                const SizedBox(height: 6),
                if (shown.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                        switch (_filter) {
                          MonitorFilter.all => 'No classes on this day.',
                          MonitorFilter.lateOrMissed => 'Nothing late or missed. Every QC is on track.',
                          MonitorFilter.live => 'No class is live right now.',
                          MonitorFilter.done => 'No class is done yet.',
                        },
                        textAlign: TextAlign.center),
                  ),
                for (final c in shown)
                  MonitorCard(
                    item: c,
                    stage: stages[c.sessionId]!,
                    time: officeClassTime(c.startsAt, zones[c.studentId], first: timeFirst),
                    lateMinutes: _now.difference(c.startsAt).inMinutes,
                    nudge: nudges[c.sessionId],
                    now: _now,
                    day: _day,
                  ),
              ]),
            );
          },
        ),
      ),
    ]);
  }
}

/// A number tile that opens or filters something (B-112: a button with a label).
class CountTile extends StatelessWidget {
  const CountTile({super.key, required this.label, required this.value, this.color, this.selected = false, this.onTap});
  final String label;
  final int value;
  final Color? color;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Semantics(
      button: onTap != null,
      selected: selected,
      label: '$label: $value',
      excludeSemantics: true,
      child: Card(
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: selected ? RattilColors.ink : RattilColors.glassEdge, width: selected ? 1.5 : 1),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('$value', style: text.titleLarge?.copyWith(color: color)),
              // R5-2: one line, never cut mid-word ("Classe/s"); a long label
              // shrinks a little at large text, the number keeps its size.
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(label, maxLines: 1, softWrap: false, style: text.bodySmall?.copyWith(height: 1.2)),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

String _hm(DateTime? t) => t == null ? '–' : localTime(t);

/// One class in the monitor.
class MonitorCard extends ConsumerWidget {
  const MonitorCard(
      {super.key, required this.item, required this.stage, this.time, this.lateMinutes, this.nudge, this.now, this.day, this.showRemind = true});
  final MonitorClass item;
  final MonitorStage stage;

  /// "9:00 PM UK · 2:00 AM PKT" (B-125); the phone's time when null.
  final String? time;

  /// Minutes since the start, for "Late start · 6 min" (B-133).
  final int? lateMinutes;

  /// B-159: the office's last reminder for this class.
  final ClassNudge? nudge;
  final DateTime? now;

  /// The monitor's day, to refresh its reminders after sending one.
  final DateTime? day;

  /// R5-2: false on a QC's own page, where the app bar has "Remind {QC}".
  final bool showRemind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = item;
    final text = Theme.of(context).textTheme;
    final facts = <String>[
      if (c.teacherAcceptedAt != null) 'Teacher accepted',
      if (c.started && (c.startedAt ?? c.meetUrlSetAt) != null)
        'Started ${c.inApp ? 'in the app ' : ''}${_hm(c.startedAt ?? c.meetUrlSetAt)}'
            '${(c.startDelayMinutes ?? 0) > 5 ? ' (${c.startDelayMinutes} min late)' : ''}'
      else if (c.started && c.inApp)
        'Started in the app',
      if (c.teacherCheckinAt != null) 'Teacher joined ${_hm(c.teacherCheckinAt)}',
      if (c.studentCheckinAt != null) 'Learner joined ${_hm(c.studentCheckinAt)}',
      if (c.studentMark != null) 'Learner ${c.studentMark}',
      if (c.teacherMark != null) 'Teacher ${c.teacherMark}',
      if (c.resultSentAt != null) '${c.isAssessment ? 'Result' : 'Report'} sent ${_hm(c.resultSentAt)}',
    ];
    final suggestion = _suggestion(c, stage);
    final quiet = nudge != null && nudge!.recent(now ?? clock.now().toUtc());
    // B-112: a screen reader hears the class as one row, then its buttons.
    return Semantics(
      container: true,
      label: '${c.studentName}, ${c.teamName}, ${monitorStageLabels[stage]}',
      child: Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 4, 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          // Both times on their own line (B-125); the stage sits by the name.
          Text(time ?? _hm(c.startsAt), maxLines: 1, overflow: TextOverflow.ellipsis, style: text.titleSmall),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            // B-177: the name is never cut for "Assessment": that is its own pill.
            Expanded(flex: 3, child: Text(c.studentName, maxLines: 2, overflow: TextOverflow.ellipsis, style: text.titleMedium)),
            const SizedBox(width: 8),
            // Shrinks (its label ellipsises) on a small phone with large text.
            Flexible(flex: 2, child: Align(alignment: Alignment.centerRight, child: MonitorChip(stage, lateMinutes: lateMinutes))),
            const SizedBox(width: 8),
          ]),
          if (c.isAssessment) ...[
            const SizedBox(height: 4),
            const StatusPill('Assessment', icon: Icons.assignment_outlined),
          ],
          const SizedBox(height: 2),
          Text('${c.teamName} · Teacher ${c.teacherName ?? '–'} · QC ${c.qcName ?? '–'}',
              maxLines: 2, overflow: TextOverflow.ellipsis, style: text.bodySmall),
          if (facts.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(facts.join(' · '), style: text.bodySmall),
          ],
          if (nudge != null) ...[
            const SizedBox(height: 4),
            Text('Reminded ${localTime(nudge!.sentAt)} by ${nudge!.by}',
                key: ValueKey('reminded-${c.sessionId}'), style: text.bodySmall?.copyWith(color: RattilColors.ink)),
          ],
          Wrap(alignment: WrapAlignment.end, children: [
            if (stage == MonitorStage.live)
              TextButton.icon(
                onPressed: () => joinClass(context, c.toItem()),
                icon: const Icon(Icons.visibility_outlined, size: 18),
                label: const Text('Observe'),
              ),
            if (c.resultSentAt != null)
              TextButton(
                onPressed: () => _openResult(context),
                child: Text(c.isAssessment ? 'Result' : 'Report'),
              ),
            if (showRemind && suggestion != null && c.qcName != null)
              TextButton.icon(
                // B-159: greyed for 10 minutes after anyone reminds.
                onPressed: quiet
                    ? null
                    : () => remindQc(context, ref,
                        teamId: c.teamId, qcName: c.qcName!, suggestion: suggestion, sessionId: c.sessionId, day: day),
                icon: const Icon(Icons.notifications_active_outlined, size: 18),
                label: const Text('Remind QC'),
              ),
            // B-037: late, not started, or no Teacher: the office can call it off.
            if (canCancelByAcademy(c, now ?? clock.now().toUtc()))
              TextButton.icon(
                key: ValueKey('cancel-academy-${c.sessionId}'),
                onPressed: () => cancelByAcademy(context, ref, c, stage),
                icon: const Icon(Icons.event_busy, size: 18, color: RattilColors.bad),
                label: const Text('Cancel by academy', style: TextStyle(color: RattilColors.bad)),
              ),
          ]),
        ]),
      ),
      ),
    );
  }

  void _openResult(BuildContext context) => Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => item.isAssessment
            ? _AssessmentLoader(sessionId: item.sessionId)
            : ReportDetailScreen(sessionId: item.sessionId, forParent: false),
      ));
}

class _AssessmentLoader extends ConsumerWidget {
  const _AssessmentLoader({required this.sessionId});
  final String sessionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(assessmentProvider(sessionId));
    return value.maybeWhen(
      data: (a) => a == null
          ? Scaffold(appBar: AppBar(title: const Text('Assessment')), body: const Center(child: Text('No result yet.')))
          : AssessmentResultScreen(assessment: a, forFamily: false),
      orElse: () => Scaffold(
        appBar: AppBar(title: const Text('Assessment')),
        body: AsyncView(value: value, onRetry: () => ref.invalidate(assessmentProvider(sessionId)), builder: (_) => const SizedBox()),
      ),
    );
  }
}

// ------------------------------------------------------------------ QC scorecards

enum ScorePeriod { thisWeek, lastWeek, thisMonth }

(DateTime, DateTime) periodRange(ScorePeriod p, [DateTime? today]) {
  final t = today ?? clock.now();
  final day = DateTime(t.year, t.month, t.day);
  final monday = day.subtract(Duration(days: day.weekday - 1));
  return switch (p) {
    ScorePeriod.thisWeek => (monday, day),
    ScorePeriod.lastWeek => (monday.subtract(const Duration(days: 7)), monday.subtract(const Duration(days: 1))),
    ScorePeriod.thisMonth => (DateTime(day.year, day.month), day),
  };
}

/// The period just before [p] to compare with (B-163): the week before, or
/// last month.
(DateTime, DateTime) previousRange(ScorePeriod p, [DateTime? today]) {
  final (from, _) = periodRange(p, today);
  return switch (p) {
    ScorePeriod.thisMonth => (DateTime(from.year, from.month - 1), DateTime(from.year, from.month, 0)),
    _ => (from.subtract(const Duration(days: 7)), from.subtract(const Duration(days: 1))),
  };
}

/// "▲ 4 on last week", "▼ 12 on last month", "Same as last week"; null when
/// either period has no score yet.
String? scoreTrend(int? now, int? before, ScorePeriod p) {
  if (now == null || before == null) return null;
  final what = switch (p) {
    ScorePeriod.thisWeek => 'last week',
    ScorePeriod.lastWeek => 'the week before',
    ScorePeriod.thisMonth => 'last month',
  };
  final d = now - before;
  return d == 0 ? 'Same as $what' : '${d > 0 ? '▲' : '▼'} ${d.abs()} on $what';
}

/// How each QC is doing: classes started on time, attendance marked,
/// reports sent on time, assessments, weekly reports and complaints.
class QcScorecardScreen extends ConsumerStatefulWidget {
  const QcScorecardScreen({super.key});

  @override
  ConsumerState<QcScorecardScreen> createState() => _QcScorecardScreenState();
}

class _QcScorecardScreenState extends ConsumerState<QcScorecardScreen> {
  var _period = ScorePeriod.thisWeek;

  @override
  Widget build(BuildContext context) {
    final range = periodRange(_period);
    final value = ref.watch(scorecardProvider(range));
    final before = {for (final s in ref.watch(scorecardProvider(previousRange(_period))).value ?? const <QcScore>[]) s.teamId: s.score};
    return GutterList(top: 10, children: [
      SegmentedButton<ScorePeriod>(
        showSelectedIcon: false,
        segments: const [
          ButtonSegment(value: ScorePeriod.thisWeek, label: Text('This week')),
          ButtonSegment(value: ScorePeriod.lastWeek, label: Text('Last week')),
          ButtonSegment(value: ScorePeriod.thisMonth, label: Text('Month')),
        ],
        selected: {_period},
        onSelectionChanged: (s) => setState(() => _period = s.first),
      ),
      // One short line; how the score works is behind the "i".
      Row(children: [
        Expanded(
          child: Text('${shortDate(range.$1)} to ${shortDate(range.$2)} · worst first',
              style: Theme.of(context).textTheme.bodySmall),
        ),
        const InfoButton(
          title: 'QC score',
          text: 'The score counts classes started on time, attendance marked and reports sent, '
              'less overdue complaints. It shows once a QC has ${QcScore.minClassesForScore} classes in the period; '
              'before that the card shows "–". Only classes that have started count.',
        ),
      ]),
      AsyncView(
        value: value,
        onRetry: () => ref.invalidate(scorecardProvider(range)),
        builder: (items) {
          if (items.isEmpty) return const Padding(padding: EdgeInsets.all(24), child: Text('No teams yet.'));
          final sorted = [...items]..sort((a, b) => (a.score ?? 101).compareTo(b.score ?? 101));
          return Column(children: [
            for (final s in sorted) QcScoreCard(score: s, range: range, trend: scoreTrend(s.score, before[s.teamId], _period)),
          ]);
        },
      ),
    ]);
  }
}

Color _scoreColor(BuildContext context, int? score) => score == null
    ? Theme.of(context).colorScheme.outline
    : score >= 90
        ? RattilColors.good
        : score >= 75
            ? RattilColors.warn
            : Theme.of(context).colorScheme.error;

/// "3 classes so far" while the period runs; "10 classes" once it is over.
String classesInPeriod(int n, (DateTime, DateTime) range, [DateTime? today]) {
  final t = today ?? clock.now();
  final running = !DateTime(t.year, t.month, t.day).isAfter(range.$2);
  return '${plural(n, 'class', 'classes')}${running ? ' so far' : ''}';
}

class QcScoreCard extends ConsumerWidget {
  const QcScoreCard({super.key, required this.score, required this.range, this.trend});
  final QcScore score;
  final (DateTime, DateTime) range;

  /// The change from the period before (B-163), or null.
  final String? trend;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = score;
    final text = Theme.of(context).textTheme;
    final color = _scoreColor(context, s.score);
    // B-112: announced as a button with what it shows.
    return Semantics(
      button: true,
      label: '${s.qcName ?? 'No QC'}, ${s.teamName}, score ${s.score ?? 'not yet'}',
      child: Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => QcDetailScreen(score: s, range: range))),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              CircleAvatar(
                radius: 24,
                backgroundColor: color.withValues(alpha: 0.12),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Text(s.score == null ? '–' : '${s.score}', style: text.titleMedium?.copyWith(color: color, height: 1.0)),
                  // R5-2: say what the number is.
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text('score', maxLines: 1, softWrap: false,
                        style: text.bodySmall?.copyWith(color: RattilColors.ink2, height: 1.0)),
                  ),
                ]),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(s.qcName ?? 'No QC assigned', style: text.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
                  Text('${s.teamName} · ${plural(s.learners, 'learner')}', style: text.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                  // On its own line so "so far" is never cut at 360 px (B-163).
                  Text([classesInPeriod(s.classes, range), ?trend].join(' · '),
                      style: text.bodySmall, maxLines: 2, overflow: TextOverflow.ellipsis),
                ]),
              ),
              const Icon(Icons.chevron_right),
            ]),
            const SizedBox(height: 10),
            _Meter('Started on time', s.onTimePct),
            _Meter('Attendance marked', s.attendancePct),
            _Meter('Reports sent', s.reportsPct),
            if (s.issues > 0) ...[
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 6, children: [
                if (s.startedLate > 0) _Issue(plural(s.startedLate, 'late start')),
                if (s.notStarted > 0) _Issue('${s.notStarted} not started'),
                if (s.reportsOverdue > 0) _Issue('${plural(s.reportsOverdue, 'report')} overdue'),
                if (s.assessmentsPending > 0) _Issue('${plural(s.assessmentsPending, 'assessment')} pending'),
                if (s.complaintsOverdue > 0) _Issue('${plural(s.complaintsOverdue, 'complaint')} overdue'),
              ]),
            ],
          ]),
        ),
      ),
      ),
    );
  }
}

class _Meter extends StatelessWidget {
  const _Meter(this.label, this.pct);
  final String label;
  final int? pct;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          SizedBox(width: 130, child: Text(label, style: Theme.of(context).textTheme.bodySmall)),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: (pct ?? 0) / 100,
                minHeight: 8,
                color: _scoreColor(context, pct),
              ),
            ),
          ),
          SizedBox(width: 44, child: Text(pct == null ? '–' : '$pct%', textAlign: TextAlign.end)),
        ]),
      );
}

class _Issue extends StatelessWidget {
  const _Issue(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => StatusPill(text, tone: PillTone.bad);
}

/// One QC's numbers and their team's classes in the period.
class QcDetailScreen extends ConsumerWidget {
  const QcDetailScreen({super.key, required this.score, required this.range});
  final QcScore score;
  final (DateTime, DateTime) range;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = score;
    final classes = ref.watch(teamClassesProvider((s.teamId, range.$1, range.$2)));
    final now = clock.now().toUtc();
    final lateAfter = ref.watch(lateStartMinutesProvider);
    final month = DateTime(range.$2.year, range.$2.month);
    final sheets = ref.watch(attendanceMonthProvider(month));
    final sheet = sheets.value?.where((m) => m.teamId == s.teamId).firstOrNull;
    final submitted = sheet?.submittedAt ?? s.sheetSubmittedAt;
    return Scaffold(
      // B-185: Remind sits in the app bar, not over the list.
      appBar: AppBar(title: Text(s.qcName ?? s.teamName), actions: [
        if (s.qcName != null)
          TextButton.icon(
            onPressed: () => remindQc(context, ref, teamId: s.teamId, qcName: s.qcName!),
            icon: const Icon(Icons.notifications_active_outlined, size: 18),
            label: Text('Remind ${s.qcName}'),
          ),
      ]),
      body: GutterList(top: 8, children: [
        Text('${s.teamName} · ${shortDate(range.$1)} to ${shortDate(range.$2)}',
            style: Theme.of(context).textTheme.bodySmall),
        Card(
          child: Column(children: [
            _Row('Classes', classesInPeriod(s.classes, range)),
            _Row('Score', s.score == null ? '– (from ${QcScore.minClassesForScore} classes)' : '${s.score}'),
            _Row('Started on time', '${s.startedOnTime}'),
            _Row('Started late', '${s.startedLate}', warn: s.startedLate > 0),
            _Row('Not started', '${s.notStarted}', warn: s.notStarted > 0),
            _Row('Attendance marked', '${s.attendanceMarked} of ${s.classes}', warn: s.attendanceMarked < s.classes),
            _Row('Reports sent', '${s.reportsSent} (${s.reportsOnTime} on time)'),
            _Row('Reports overdue', '${s.reportsOverdue}', warn: s.reportsOverdue > 0),
            _Row('Assessments pending', '${s.assessmentsPending}', warn: s.assessmentsPending > 0),
            _Row('Weekly reports sent', '${s.weeklySent} for ${plural(s.learners, 'learner')}'),
            _Row('Open complaints', '${s.complaintsOpen}${s.complaintsOverdue > 0 ? ' (${s.complaintsOverdue} overdue)' : ''}',
                warn: s.complaintsOverdue > 0),
            _Row('Attendance sheet, ${monthName(month)}',
                submitted == null ? 'Not submitted' : 'Submitted ${shortDate(submitted)}'),
          ]),
        ),
        const SizedBox(height: 8),
        Text('Classes', style: Theme.of(context).textTheme.titleMedium),
        AsyncView(
          value: classes,
          onRetry: () => ref.invalidate(teamClassesProvider((s.teamId, range.$1, range.$2))),
          builder: (items) => Column(children: [
            if (items.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('No classes in this period.')),
            for (final c in items.take(60))
              MonitorCard(
                item: c,
                stage: c.stage(now, lateMinutes: lateAfter),
                // R5-2: "Wed 23 Dec · 3:15 PM"; the learner is on the next line.
                time: '${dayDate(c.startsAt)} · ${localTime(c.startsAt)}',
                lateMinutes: now.difference(c.startsAt).inMinutes,
                showRemind: false,
              ),
          ]),
        ),
      ]),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(this.label, this.value, {this.warn = false});
  final String label;
  final String value;
  final bool warn;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(children: [
          Expanded(child: Text(label)),
          const SizedBox(width: 8),
          Flexible(
            child: Text(value,
                textAlign: TextAlign.end,
                style: TextStyle(fontWeight: FontWeight.w500, color: warn ? Theme.of(context).colorScheme.error : null)),
          ),
        ]),
      );
}

/// The office's link to every daily, weekly and assessment report.
class OfficeReportsScreen extends StatelessWidget {
  const OfficeReportsScreen({super.key});

  static void open(BuildContext context) => Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => Scaffold(appBar: AppBar(title: const Text('Reports')), body: const ReportsList(forParent: false))));

  @override
  Widget build(BuildContext context) => const ReportsList(forParent: false);
}
