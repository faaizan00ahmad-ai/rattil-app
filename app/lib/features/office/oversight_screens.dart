import 'package:rattil/core/clock.dart';
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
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
import '../../shared/text_dialog.dart';
import '../qc/assessment_screen.dart';

Color monitorColor(BuildContext context, MonitorStage s) {
  final scheme = Theme.of(context).colorScheme;
  return switch (s) {
    MonitorStage.lateStart || MonitorStage.notStarted || MonitorStage.reportOverdue => scheme.error,
    MonitorStage.reportDue => RattilColors.warn,
    MonitorStage.live => RattilColors.good,
    MonitorStage.done => scheme.primary,
    MonitorStage.upcoming || MonitorStage.cancelled => scheme.outline,
  };
}

class MonitorChip extends StatelessWidget {
  const MonitorChip(this.stage, {super.key, this.lateMinutes});
  final MonitorStage stage;

  /// B-133: "Late start · 6 min".
  final int? lateMinutes;

  @override
  Widget build(BuildContext context) {
    final color = monitorColor(context, stage);
    final label = stage == MonitorStage.lateStart && lateMinutes != null
        ? 'Late start · $lateMinutes min'
        : monitorStageLabels[stage]!;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
      child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: color, fontWeight: FontWeight.w600, fontSize: 12)),
    );
  }
}

String _err(Object e) => e is PostgrestException ? e.message : e is StateError ? e.message : friendlyError(e);

/// Asks the office for a reminder and sends it to the team's QC.
Future<void> remindQc(BuildContext context, WidgetRef ref, {required String teamId, required String qcName, String? suggestion}) async {
  final messenger = ScaffoldMessenger.of(context);
  final r = await showTextDialog<bool>(
    context,
    title: 'Remind $qcName',
    message: suggestion == null ? 'The QC gets this as a notification.' : 'Suggested: "$suggestion"\nLeave it empty to send the suggestion.',
    label: 'Message to the QC',
    actions: const [('Send', true)],
  );
  if (r == null) return;
  final text = r.$2.trim().isEmpty ? (suggestion ?? '') : r.$2.trim();
  try {
    await ref.read(oversightRepositoryProvider).nudge(teamId, text);
    showMessage(messenger, 'Reminder sent to $qcName.');
  } catch (e) {
    showMessage(messenger, _err(e));
  }
}

String? _suggestion(MonitorClass c, MonitorStage s) => switch (s) {
      MonitorStage.lateStart => c.inApp
          ? '${c.studentName}\'s class started at ${DateFormat.jm().format(c.startsAt.toLocal())}. Please start it in the app now.'
          : '${c.studentName}\'s class started at ${DateFormat.jm().format(c.startsAt.toLocal())}. Please start the Meet and paste the link now.',
      MonitorStage.notStarted => '${c.studentName}\'s class at ${DateFormat.jm().format(c.startsAt.toLocal())} was not started. Please mark attendance and tell us what happened.',
      MonitorStage.reportDue || MonitorStage.reportOverdue =>
        'Please send ${c.studentName}\'s ${c.isAssessment ? 'assessment result' : 'daily report'} for ${DateFormat('EEE d MMM').format(c.startsAt.toLocal())}.',
      _ => null,
    };

// ------------------------------------------------------------------ class monitor

/// Every team's classes for a day: which started on time, which are live,
/// which still need attendance or a report. The office can join any class as
/// an observer and remind the QC.
class ClassMonitorScreen extends ConsumerStatefulWidget {
  const ClassMonitorScreen({super.key});

  @override
  ConsumerState<ClassMonitorScreen> createState() => _ClassMonitorScreenState();
}

class _ClassMonitorScreenState extends ConsumerState<ClassMonitorScreen> {
  late DateTime _day = _today();
  var _attentionOnly = false;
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

  String get _dayLabel {
    final diff = _day.difference(_today()).inDays;
    return switch (diff) { 0 => 'Today', -1 => 'Yesterday', 1 => 'Tomorrow', _ => DateFormat('EEE d MMM').format(_day) };
  }

  @override
  Widget build(BuildContext context) {
    final value = ref.watch(monitorProvider(_day));
    final lateAfter = ref.watch(lateStartMinutesProvider);
    final timeFirst = ref.watch(officeTimeFirstProvider);
    // B-156: a class a QC just started shows without a pull: Realtime on
    // class_sessions, or a fetch every 30 seconds.
    ref.listen(liveTickProvider('class_sessions'), (_, _) {
      setState(() => _now = clock.now().toUtc());
      ref.invalidate(monitorProvider(_day));
    });
    ref.listen(monitorProvider(_day), (_, next) {
      if (next.hasValue && !next.isLoading) setState(() => _updatedAt = clock.now());
    });
    _updatedAt ??= value.hasValue ? clock.now() : null;
    final zones = ref.watch(homeZonesProvider(zoneKey((value.value ?? const <MonitorClass>[]).map((c) => c.studentId)))).value ?? const {};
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
            child: Column(children: [
              Text(_dayLabel, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium),
              if (_updatedAt != null)
                Text('Updated ${DateFormat.jm().format(_updatedAt!)}',
                    textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
            ]),
          ),
          IconButton(
            tooltip: 'Next day',
            onPressed: () => setState(() => _day = DateTime(_day.year, _day.month, _day.day + 1)),
            icon: const Icon(Icons.chevron_right),
          ),
          // B-125: which time comes first (both always show).
          PopupMenuButton<String>(
            tooltip: 'Show office times in',
            icon: const Icon(Icons.schedule),
            initialValue: timeFirst,
            onSelected: (v) => ref.read(officeTimeFirstProvider.notifier).set(v),
            itemBuilder: (_) => [
              const PopupMenuItem<String>(enabled: false, child: Text('Show office times in')),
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
            final count = <MonitorStage, int>{};
            for (final s in stages.values) {
              count[s] = (count[s] ?? 0) + 1;
            }
            final attention = all.where((c) => needsAttention(stages[c.sessionId]!)).length;
            final shown = _attentionOnly ? all.where((c) => needsAttention(stages[c.sessionId]!)).toList() : all;
            return RefreshIndicator(
              onRefresh: () async {
                setState(() => _now = clock.now().toUtc());
                final _ = await ref.refresh(monitorProvider(_day).future);
              },
              child: ListView(padding: const EdgeInsets.fromLTRB(12, 4, 12, 24), children: [
                // Four tiles in one row on any phone.
                Row(children: [
                  _Count('Classes', all.length),
                  const SizedBox(width: 8),
                  _Count('Live', count[MonitorStage.live] ?? 0, color: RattilColors.good),
                  const SizedBox(width: 8),
                  _Count('To check', attention, color: attention > 0 ? Theme.of(context).colorScheme.error : null),
                  const SizedBox(width: 8),
                  _Count('Done', count[MonitorStage.done] ?? 0),
                ]),
                const SizedBox(height: 10),
                SegmentedButton<bool>(
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(value: false, label: Text('All (${all.length})')),
                    ButtonSegment(value: true, label: Text('Needs attention ($attention)')),
                  ],
                  selected: {_attentionOnly},
                  onSelectionChanged: (s) => setState(() => _attentionOnly = s.first),
                ),
                const SizedBox(height: 8),
                if (shown.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(_attentionOnly ? 'Nothing needs you. Every QC is on track.' : 'No classes on this day.',
                        textAlign: TextAlign.center),
                  ),
                for (final c in shown)
                  MonitorCard(
                    item: c,
                    stage: stages[c.sessionId]!,
                    time: officeClassTime(c.startsAt, zones[c.studentId], first: timeFirst),
                    lateMinutes: _now.difference(c.startsAt).inMinutes,
                  ),
              ]),
            );
          },
        ),
      ),
    ]);
  }
}

class _Count extends StatelessWidget {
  const _Count(this.label, this.value, {this.color});
  final String label;
  final int value;
  final Color? color;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('$value', style: Theme.of(context).textTheme.titleLarge?.copyWith(color: color)),
              Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
            ]),
          ),
        ),
      );
}

String _hm(DateTime? t) => t == null ? '–' : DateFormat.jm().format(t.toLocal());

/// One class in the monitor.
class MonitorCard extends ConsumerWidget {
  const MonitorCard({super.key, required this.item, required this.stage, this.time, this.lateMinutes});
  final MonitorClass item;
  final MonitorStage stage;

  /// "9:00 PM UK · 2:00 AM PKT" (B-125); the phone's time when null.
  final String? time;

  /// Minutes since the start, for "Late start · 6 min" (B-133).
  final int? lateMinutes;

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
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 4, 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          // Both times on their own line (B-125); the stage sits by the name.
          Text(time ?? _hm(c.startsAt), maxLines: 1, overflow: TextOverflow.ellipsis, style: text.titleSmall),
          Row(children: [
            Expanded(
              child: Text('${c.studentName}${c.isAssessment ? ' · Assessment' : ''}',
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: text.titleMedium),
            ),
            const SizedBox(width: 8),
            Flexible(flex: 0, child: MonitorChip(stage, lateMinutes: lateMinutes)),
            const SizedBox(width: 8),
          ]),
          const SizedBox(height: 2),
          Text('${c.teamName} · Teacher ${c.teacherName ?? '–'} · QC ${c.qcName ?? '–'}',
              maxLines: 2, overflow: TextOverflow.ellipsis, style: text.bodySmall),
          if (facts.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(facts.join(' · '), style: text.bodySmall),
          ],
          Row(mainAxisAlignment: MainAxisAlignment.end, children: [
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
            if (suggestion != null && c.qcName != null)
              TextButton.icon(
                onPressed: () => remindQc(context, ref, teamId: c.teamId, qcName: c.qcName!, suggestion: suggestion),
                icon: const Icon(Icons.notifications_active_outlined, size: 18),
                label: const Text('Remind QC'),
              ),
          ]),
        ]),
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
    return ListView(padding: const EdgeInsets.fromLTRB(12, 10, 12, 24), children: [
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
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text('${DateFormat('d MMM').format(range.$1)} to ${DateFormat('d MMM').format(range.$2)} · '
            'score = started on time, attendance and reports, minus overdue complaints; '
            'shown from ${QcScore.minClassesForScore} classes',
            style: Theme.of(context).textTheme.bodySmall),
      ),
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
    return Card(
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
                child: Text(s.score == null ? '–' : '${s.score}', style: text.titleMedium?.copyWith(color: color, fontWeight: FontWeight.bold)),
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
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: scheme.errorContainer, borderRadius: BorderRadius.circular(20)),
      child: Text(text, style: TextStyle(color: scheme.onErrorContainer, fontSize: 12)),
    );
  }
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
      appBar: AppBar(title: Text(s.qcName ?? s.teamName)),
      floatingActionButton: s.qcName == null
          ? null
          : FloatingActionButton.extended(
              onPressed: () => remindQc(context, ref, teamId: s.teamId, qcName: s.qcName!),
              icon: const Icon(Icons.notifications_active_outlined),
              label: const Text('Remind'),
            ),
      body: ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 96), children: [
        Text('${s.teamName} · ${DateFormat('d MMM').format(range.$1)} to ${DateFormat('d MMM').format(range.$2)}',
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
            _Row('Attendance sheet, ${DateFormat('MMMM').format(month)}',
                submitted == null ? 'Not submitted' : 'Submitted ${DateFormat('d MMM').format(submitted.toLocal())}'),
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
                lateMinutes: now.difference(c.startsAt).inMinutes,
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
                style: TextStyle(fontWeight: FontWeight.w600, color: warn ? Theme.of(context).colorScheme.error : null)),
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
