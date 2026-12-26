import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/clock.dart';
import '../../core/domain.dart';
import '../../core/formats.dart';
import '../../core/theme.dart';
import '../../data/class_item.dart';
import '../../data/homework_repository.dart';
import '../../data/qc_repository.dart';
import '../../data/reports_repository.dart';
import '../../shared/async_view.dart';
import '../../shared/reports_list.dart';
import 'assessment_screen.dart';
import 'attendance_sheet.dart' show attendanceMarks;
import 'class_report_screen.dart';

/// B-146: the QC's daily reports in two groups: "To send (n)" for classes
/// that have ended without a sent report, then "Sent". Classes not yet
/// held, and placement assessments (under Assessment), are left out.
({List<ClassReport> toSend, List<ClassReport> sent}) qcDailyGroups(List<ClassReport> items, DateTime now) {
  final held = items.where((r) => !r.isAssessment && !(r.endsAt ?? r.startsAt.add(const Duration(minutes: 30))).isAfter(now));
  final toSend = held.where((r) => !r.isSent).toList()..sort((a, b) => a.startsAt.compareTo(b.startsAt));
  final sent = held.where((r) => r.isSent).toList()..sort((a, b) => b.startsAt.compareTo(a.startsAt));
  return (toSend: toSend, sent: sent);
}

/// B-146: assessment classes that have started and are not scored yet.
List<ClassReport> pendingAssessments(List<ClassReport> reports, List<Assessment> scored, DateTime now) {
  final done = {for (final a in scored) if (a.scores.isNotEmpty) a.sessionId};
  return reports.where((r) => r.isAssessment && !r.startsAt.isAfter(now) && !done.contains(r.sessionId)).toList()
    ..sort((a, b) => b.startsAt.compareTo(a.startsAt));
}

ClassItem _itemOf(ClassReport r, {String status = 'scheduled'}) => ClassItem(
      id: r.sessionId,
      studentName: r.studentName,
      course: r.course,
      startsAt: r.startsAt,
      endsAt: r.endsAt ?? r.startsAt.add(const Duration(minutes: 30)),
      status: status,
    );

/// R5-2: the one "Write" style for Daily and Weekly: a small black pill.
/// With [onTap] it is the row's action, at least 44 px high to tap.
class WritePill extends StatelessWidget {
  const WritePill({super.key, this.onTap});
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final pill = Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: RattilColors.ink, borderRadius: BorderRadius.circular(999)),
      child: Text('Write',
          maxLines: 1,
          softWrap: false,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.w600)),
    );
    if (onTap == null) return pill;
    return Semantics(
      button: true,
      excludeSemantics: true,
      label: 'Write',
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
          child: Center(widthFactor: 1, child: pill),
        ),
      ),
    );
  }
}

/// The QC's daily reports. R5-8: loaded in pages; "To send (n)" is built
/// from the loaded pages, then "Sent" under month headings, then "Show
/// older reports".
class QcDailyReports extends ConsumerWidget {
  const QcDailyReports({super.key});

  static const (bool, String?) _key = (false, null);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pager = reportsPagerProvider(_key);
    final reports = ref.watch(pager);
    final text = Theme.of(context).textTheme;
    return RefreshIndicator(
      onRefresh: () {
        ref.invalidate(homeworkChecksForProvider);
        return ref.read(pager.notifier).refresh();
      },
      child: reports.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => LoadError(what: 'reports', error: e, onRetry: () => ref.invalidate(pager)),
        data: (page) {
          final g = qcDailyGroups(page.items, clock.now().toUtc());
          if (g.toSend.isEmpty && g.sent.isEmpty && !page.hasMore) {
            return ListView(children: const [
              Padding(padding: EdgeInsets.all(24), child: Text('No reports yet. A class shows here once it has ended.')),
            ]);
          }
          final checks =
              ref.watch(homeworkChecksForProvider(homeworkKeyOf(page.items))).value ?? const <String, HomeworkCheck>{};
          Widget tile(ClassReport r) => Card(
                child: ListTile(
                  leading: Icon(r.isSent ? Icons.description_outlined : Icons.edit_note),
                  // R5-2: one date format in lists: "Thu 24 Dec, 4:00 PM".
                  title: Text('${r.studentName} · ${dateTime(r.startsAt)}'),
                  subtitle: Text([
                    attendanceMarks[r.studentMark] ?? 'Attendance not marked',
                    r.covered ?? courseLabel(r.course),
                    if (checks.containsKey(r.sessionId)) 'Homework done',
                  ].join(' · ')),
                  trailing: r.isSent ? const Icon(Icons.chevron_right) : const WritePill(),
                  onTap: () async {
                    if (r.isSent) {
                      await Navigator.of(context).push(MaterialPageRoute<void>(
                          builder: (_) => ReportDetailScreen(sessionId: r.sessionId, forParent: false)));
                      return;
                    }
                    await Navigator.of(context)
                        .push(MaterialPageRoute<void>(builder: (_) => ClassReportScreen(item: _itemOf(r))));
                    // Sent now: it moves from To send to Sent.
                    await ref.read(pager.notifier).reloadOne(r.sessionId);
                  },
                ),
              );
          Widget note(String s) =>
              Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(s, style: text.bodyMedium));
          final rows = <Widget Function()>[
            () => Text('To send (${g.toSend.length})', key: const ValueKey('to-send'), style: text.titleSmall),
            if (g.toSend.isEmpty) () => note('All sent.'),
            for (final r in g.toSend) () => tile(r),
            () => Padding(padding: const EdgeInsets.only(top: 12), child: Text('Sent', style: text.titleSmall)),
            if (g.sent.isEmpty) () => note('None sent yet.'),
            ...withMonthHeadings(context, g.sent, tile),
            () => ReportsPageFooter(page: page, onMore: () => ref.read(pager.notifier).loadMore()),
          ];
          final theme = Theme.of(context);
          return Theme(
            data: theme.copyWith(cardTheme: theme.cardTheme.copyWith(margin: const EdgeInsets.symmetric(vertical: 6))),
            child: ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(pageGutter, 12, pageGutter, 24),
              itemCount: rows.length,
              itemBuilder: (context, i) => rows[i](),
            ),
          );
        },
      ),
    );
  }
}

/// B-146: "Maryam · Thu 24 Dec, 3:10 AM · not scored" with Score, above the
/// scored assessments.
class QcPendingAssessments extends ConsumerWidget {
  const QcPendingAssessments({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reports = ref.watch(recentReportsProvider(false)).value ?? const <ClassReport>[];
    final scored = ref.watch(assessmentsProvider).value ?? const <Assessment>[];
    final pending = pendingAssessments(reports, scored, clock.now().toUtc());
    if (pending.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(pageGutter, 12, pageGutter, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('To score (${pending.length})', style: Theme.of(context).textTheme.titleSmall),
        for (final r in pending)
          Card(
            margin: const EdgeInsets.symmetric(vertical: 6),
            child: ListTile(
              leading: const Icon(Icons.assignment_ind_outlined),
              title: Text(r.studentName),
              subtitle: Text('${dateTime(r.startsAt)} · not scored'),
              trailing: FilledButton.tonal(
                onPressed: () => AssessmentScreen.open(context, _itemOf(r, status: 'assessment')),
                child: const Text('Score'),
              ),
            ),
          ),
      ]),
    );
  }
}
