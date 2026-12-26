import 'package:rattil/core/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/domain.dart';
import '../../data/qc_repository.dart';
import '../../data/reports_repository.dart';
import '../../shared/report_pdf.dart';
import '../../shared/text_dialog.dart';
import '../../shared/async_view.dart';
import '../../core/formats.dart';
import 'qc_reports_lists.dart' show WritePill;

/// The QC's weekly reports: one per learner, built from the week's
/// attendance, lesson logs and ratings, plus a short summary and next
/// week's target.
class WeeklyReportsQc extends ConsumerStatefulWidget {
  const WeeklyReportsQc({super.key});

  @override
  ConsumerState<WeeklyReportsQc> createState() => _WeeklyReportsQcState();
}

class _WeeklyReportsQcState extends ConsumerState<WeeklyReportsQc> {
  // Before Thursday, last week's report is the one still to write.
  var _lastWeek = clock.now().weekday < DateTime.thursday;

  DateTime get _week {
    final m = mondayOf(clock.now());
    return _lastWeek ? m.subtract(const Duration(days: 7)) : m;
  }

  @override
  Widget build(BuildContext context) {
    final learners = ref.watch(studentProgressProvider);
    const d = shortDayFormat;
    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(weeklyProvider);
        final _ = await ref.refresh(studentProgressProvider.future);
      },
      child: ListView(padding: const EdgeInsets.all(12), children: [
        // R5-2 (design #67): the heading on its own line, the switch under it.
        // Each date is kept whole ("27 Dec", "– 27 Dec"), so a wrapped
        // heading never ends with one word alone.
        Text('Week of ${_nb(d.format(_week))} –\u00a0${_nb(d.format(_week.add(const Duration(days: 6))))}',
            key: const ValueKey('weekly-heading'),
            maxLines: 2,
            textAlign: TextAlign.start,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: SegmentedButton<bool>(
            key: const ValueKey('weekly-switch'),
            showSelectedIcon: false,
            segments: const [ButtonSegment(value: true, label: Text('Last week')), ButtonSegment(value: false, label: Text('This week'))],
            selected: {_lastWeek},
            onSelectionChanged: (s) => setState(() => _lastWeek = s.first),
          ),
        ),
        const SizedBox(height: 8),
        ...learners.when(
          loading: () => [const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))],
          error: (e, _) => [Text('Could not load learners. ${friendlyError(e)}')],
          data: (list) => list.isEmpty
              ? [const Padding(padding: EdgeInsets.all(24), child: Text('No learners on your team yet.'))]
              : [
                  for (final l in list) _LearnerWeek(studentId: l.studentId, name: l.name, week: _week),
                  // B-146: learners with no class that week are left out.
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
                    child: Text('Learners with no class this week are not listed.', style: Theme.of(context).textTheme.bodySmall),
                  ),
                ],
        ),
      ]),
    );
  }
}

/// "21 Dec" with a no-break space, so a date never splits across lines.
String _nb(String s) => s.replaceAll(' ', '\u00a0');

class _LearnerWeek extends ConsumerWidget {
  const _LearnerWeek({required this.studentId, required this.name, required this.week});
  final String studentId;
  final String name;
  final DateTime week;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final w = ref.watch(weeklyProvider((studentId, name, week)));
    // B-146: nothing to report for a learner with no class that week.
    if (w.value case final r? when r.classesHeld == 0 && !r.isSent) return const SizedBox.shrink();
    return Card(
      child: w.when(
        loading: () => ListTile(title: Text(name), subtitle: const LinearProgressIndicator()),
        error: (e, _) => ListTile(title: Text(name), subtitle: Text('Could not load. ${friendlyError(e)}')),
        data: (r) => ListTile(
          leading: CircleAvatar(child: Text(r.classesHeld == 0 ? '-' : '${r.attendancePct}%', style: const TextStyle(fontSize: 11))),
          title: Text(name),
          subtitle: Text('${r.attended} of ${plural(r.classesHeld, 'class')} · ${r.late} late · ${r.absent} absent'),
          trailing: r.isSent
              ? const Chip(label: Text('Sent'), avatar: Icon(Icons.check, size: 16))
              : WritePill(onTap: () => WeeklyReportScreen.open(context, r)),
          onTap: () => r.isSent
              ? Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => WeeklyReportView(report: r, forFamily: false)))
              : WeeklyReportScreen.open(context, r),
        ),
      ),
    );
  }
}

class WeeklyReportScreen extends ConsumerStatefulWidget {
  const WeeklyReportScreen({super.key, required this.report});
  final WeeklyReport report;

  static void open(BuildContext context, WeeklyReport r) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => WeeklyReportScreen(report: r)));

  @override
  ConsumerState<WeeklyReportScreen> createState() => _WeeklyReportScreenState();
}

class _WeeklyReportScreenState extends ConsumerState<WeeklyReportScreen> {
  late final _summary = TextEditingController(text: widget.report.summary ?? _suggest(widget.report));
  late final _target = TextEditingController(text: widget.report.nextTarget ?? '');
  bool _busy = false;
  String? _error;

  /// A starting point the QC edits.
  static String _suggest(WeeklyReport w) {
    if (w.classesHeld == 0) return '';
    final parts = <String>[
      '${w.studentName} attended ${w.attended} of ${plural(w.classesHeld, 'class')} this week'
          '${w.late > 0 ? ' (${w.late} late)' : ''}.',
      if (w.covered.isNotEmpty) 'We covered ${w.covered.last}.',
      if ((w.avgFocus ?? 0) >= 4) '${w.studentName} stayed focused in class.',
      if (w.absent > 0) 'Please let us know in advance if a class will be missed.',
    ];
    return parts.join(' ');
  }

  @override
  void dispose() {
    _summary.dispose();
    _target.dispose();
    super.dispose();
  }

  WeeklyReport get _draft => WeeklyReport(
        studentId: widget.report.studentId,
        studentName: widget.report.studentName,
        course: widget.report.course,
        weekStart: widget.report.weekStart,
        classesHeld: widget.report.classesHeld,
        attended: widget.report.attended,
        late: widget.report.late,
        absent: widget.report.absent,
        covered: widget.report.covered,
        avgRecitation: widget.report.avgRecitation,
        avgFocus: widget.report.avgFocus,
        summary: _summary.text.trim(),
        nextTarget: _target.text.trim(),
      );

  Future<void> _send() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final r = widget.report;
    try {
      await ref.read(qcRepositoryProvider).sendWeekly(r.studentId, r.weekStart, _summary.text, _target.text);
      ref.invalidate(weeklyProvider);
      ref.invalidate(weeklyReportsProvider);
      navigator.pop();
      showMessage(messenger, 'Weekly report sent to ${r.studentName}\'s family');
    } on PostgrestException catch (e) {
      setState(() => _error = userMessage(e));
    } on StateError catch (e) {
      setState(() => _error = userMessage(e));
    } catch (e) {
      setState(() => _error = 'Could not send. ${friendlyError(e)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.report;
    const d = shortDayFormat;
    return Scaffold(
      appBar: AppBar(title: Text('Weekly report · ${r.studentName}')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 120), children: [
        Text('Week of ${d.format(r.weekStart)} – ${d.format(r.weekStart.add(const Duration(days: 6)))}',
            style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 10),
        WeeklyStats(report: r),
        const SizedBox(height: 14),
        TextField(
          controller: _summary,
          minLines: 4,
          maxLines: 8,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(labelText: 'Summary for the family (English)'),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _target,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(labelText: 'Target for next week', hintText: 'Finish Qaida lesson 9'),
        ),
        if (_error != null) ...[
          const SizedBox(height: 10),
          Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ],
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Row(children: [
            OutlinedButton.icon(
              onPressed: () => sharePdf(context, () => weeklyReportPdf(_draft), pdfName('Weekly', r.studentName, r.weekStart)),
              icon: const Icon(Icons.picture_as_pdf_outlined),
              label: const Text('PDF'),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton.icon(onPressed: _busy ? null : _send, icon: const Icon(Icons.send), label: const Text('Send weekly report')),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Attendance tiles and the week's lessons.
class WeeklyStats extends StatelessWidget {
  const WeeklyStats({super.key, required this.report});
  final WeeklyReport report;

  @override
  Widget build(BuildContext context) {
    final r = report;
    Widget tile(String label, String value) => Expanded(
          child: Card(
            margin: const EdgeInsets.symmetric(horizontal: 3),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Column(children: [
                Text(value, style: Theme.of(context).textTheme.titleLarge),
                Text(label, style: Theme.of(context).textTheme.labelSmall),
              ]),
            ),
          ),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        tile('Attended', '${r.attended}/${r.classesHeld}'),
        tile('Late', '${r.late}'),
        tile('Absent', '${r.absent}'),
        tile('Recitation', r.avgRecitation == null ? '-' : '${r.avgRecitation}'),
      ]),
      if (r.covered.isNotEmpty) ...[
        const SizedBox(height: 10),
        Text('Lessons', style: Theme.of(context).textTheme.titleSmall),
        for (final c in r.covered) Text('• $c'),
      ],
    ]);
  }
}

class WeeklyReportView extends ConsumerStatefulWidget {
  const WeeklyReportView({super.key, required this.report, required this.forFamily});
  final WeeklyReport report;
  final bool forFamily;

  @override
  ConsumerState<WeeklyReportView> createState() => _WeeklyReportViewState();
}

class _WeeklyReportViewState extends ConsumerState<WeeklyReportView> {
  @override
  void initState() {
    super.initState();
    final id = widget.report.id;
    if (widget.forFamily && id != null) {
      Future.microtask(() async {
        await ref.read(qcRepositoryProvider).markWeeklyRead(id);
        ref.invalidate(weeklyReportsProvider);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.report;
    const d = shortDayFormat;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Weekly report'), actions: [
        IconButton(
          tooltip: 'Share PDF',
          icon: const Icon(Icons.picture_as_pdf_outlined),
          onPressed: () => sharePdf(context, () => weeklyReportPdf(r), pdfName('Weekly', r.studentName, r.weekStart)),
        ),
      ]),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        Text(r.studentName, style: text.titleLarge),
        Text('Week of ${d.format(r.weekStart)} – ${d.format(r.weekStart.add(const Duration(days: 6)))}'
            '${r.course.isEmpty ? '' : ' · ${courseLabel(r.course)}'}'),
        const SizedBox(height: 14),
        WeeklyStats(report: r),
        const SizedBox(height: 16),
        if (r.summary != null) ...[Text('Summary', style: text.titleSmall), Text(r.summary!, style: text.bodyLarge), const SizedBox(height: 14)],
        if (r.nextTarget != null) ...[Text('Target for next week', style: text.titleSmall), Text(r.nextTarget!, style: text.bodyLarge)],
      ]),
    );
  }
}
