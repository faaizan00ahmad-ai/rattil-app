import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';

import '../core/domain.dart';
import '../data/qc_repository.dart';
import '../data/homework_repository.dart';
import '../features/reader/memorise_sheet.dart';
import '../data/modules_repository.dart';
import '../data/reports_repository.dart';
import '../data/account_repository.dart';
import '../core/roles.dart';
import '../core/learner_focus.dart';
import '../core/session.dart';
import '../features/qc/assessment_screen.dart';
import '../features/qc/qc_reports_lists.dart';
import '../features/qc/weekly_report_screen.dart';
import 'arabic_text.dart';
import 'report_pdf.dart';
import 'async_view.dart';
import '../core/formats.dart';

const _markLabels = {'present': 'Present', 'late': 'Late', 'absent': 'Absent', 'excused': 'Excused'};
const _homeworkLabels = {'done': 'Done', 'partly': 'Partly done', 'not_done': 'Not done', 'none': 'No homework set'};

enum _Kind { daily, weekly, assessment }

/// Reports: a daily report after each class, a weekly summary, and the
/// placement assessment. Families see what was sent; the QC also sees
/// drafts and writes the weekly reports here.
class ReportsList extends ConsumerStatefulWidget {
  const ReportsList({super.key, required this.forParent});
  final bool forParent;

  @override
  ConsumerState<ReportsList> createState() => _ReportsListState();
}

class _ReportsListState extends ConsumerState<ReportsList> {
  var _kind = _Kind.daily;

  /// The QC sees only the kinds the Admin left on (B-068).
  bool _on(ModuleAccess access, _Kind k) =>
      widget.forParent ||
      access.on(switch (k) { _Kind.daily => 'qc_daily_reports', _Kind.weekly => 'qc_weekly_reports', _Kind.assessment => 'qc_assessments' });

  @override
  Widget build(BuildContext context) {
    final access = ref.watch(moduleAccessProvider);
    final kinds = [for (final k in _Kind.values) if (_on(access, k)) k];
    final kind = kinds.contains(_kind) || kinds.isEmpty ? _kind : kinds.first;
    return Column(children: [
        if (kinds.length > 1)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 2),
            child: SegmentedButton<_Kind>(
              showSelectedIcon: false,
              segments: [
                for (final k in kinds)
                  switch (k) {
                    _Kind.daily => const ButtonSegment(value: _Kind.daily, label: Text('Daily')),
                    _Kind.weekly => const ButtonSegment(value: _Kind.weekly, label: Text('Weekly')),
                    _Kind.assessment =>
                      const ButtonSegment(value: _Kind.assessment, label: Text('Assessment')),
                  },
              ],
              selected: {kind},
              onSelectionChanged: (s) => setState(() => _kind = s.first),
            ),
          ),
        Expanded(
          child: switch (kind) {
            // B-146: the QC's daily reports are grouped To send, then Sent.
            _Kind.daily => widget.forParent ? const _DailyList() : const QcDailyReports(),
            _Kind.weekly => widget.forParent ? const _FamilyWeeklyList() : const WeeklyReportsQc(),
            _Kind.assessment => widget.forParent
                ? const _AssessmentList(forParent: true)
                : const Column(children: [QcPendingAssessments(), Expanded(child: _AssessmentList(forParent: false))]),
          },
        ),
      ]);
  }
}

/// R5-8: [rows] (newest first) as builders under month headings
/// ("December 2026"), for a `ListView.builder` over one flat list.
List<Widget Function()> withMonthHeadings(BuildContext context, List<ClassReport> rows, Widget Function(ClassReport r) tile) {
  final out = <Widget Function()>[];
  String? month;
  for (final r in rows) {
    final m = monthYear(r.startsAt.toLocal());
    if (m != month) {
      month = m;
      out.add(() => ReportsMonthHeading(m));
    }
    out.add(() => tile(r));
  }
  return out;
}

/// R5-8: "December 2026" above that month's reports.
class ReportsMonthHeading extends StatelessWidget {
  const ReportsMonthHeading(this.month, {super.key});
  final String month;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 12, bottom: 4),
        child: Text(month, key: ValueKey('month-$month'), style: Theme.of(context).textTheme.labelLarge),
      );
}

/// R5-8: the end of a paged Reports list: "Show older reports" while older
/// ones may exist, a small spinner while they load, then "That's every
/// report."
class ReportsPageFooter extends StatelessWidget {
  const ReportsPageFooter({super.key, required this.page, required this.onMore});
  final ReportsPage page;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      key: const ValueKey('reports-end'),
      padding: const EdgeInsets.only(top: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (page.moreError != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text('Could not load older reports. ${userMessage(page.moreError!)}', style: text.bodyMedium),
          ),
        if (page.loadingMore)
          const Center(
            child: SizedBox(
                key: ValueKey('reports-loading-more'), width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2)),
          )
        else if (page.hasMore)
          OutlinedButton(key: const ValueKey('reports-older'), onPressed: onMore, child: const Text('Show older reports'))
        else
          Center(child: Text("That's every report.", style: text.bodyMedium)),
      ]),
    );
  }
}

/// Classes of [items] with homework set: the only ones whose marks are asked.
String homeworkKeyOf(Iterable<ClassReport> items) =>
    homeworkKey(items.where((r) => (r.homework ?? '').trim().isNotEmpty).map((r) => r.sessionId));

/// The family's daily reports (parent, and a learner's own view). R5-8: in
/// pages under month headings, with a chip per child for a parent with two
/// or more learners.
class _DailyList extends ConsumerStatefulWidget {
  const _DailyList();

  @override
  ConsumerState<_DailyList> createState() => _DailyListState();
}

class _DailyListState extends ConsumerState<_DailyList> {
  /// The chosen child's id (null: All).
  String? _child;

  @override
  Widget build(BuildContext context) {
    final focus = ref.watch(focusedLearnerProvider);
    final parent = ref.watch(sessionProvider)?.role == AppRole.parent;
    final learners = parent || focus != null ? ref.watch(myLearnersProvider) : const AsyncData(<MyLearner>[]);
    // A parent's Learner view: that child's reports (the server filters by
    // id; the name filter in the pager covers a learner not in the list).
    if (focus != null && learners.isLoading && !learners.hasValue) {
      return const Center(child: CircularProgressIndicator());
    }
    final family = learners.value ?? const <MyLearner>[];
    final chips = parent && focus == null && family.length >= 2;
    final chosen = chips ? family.where((l) => l.studentId == _child).firstOrNull : null;
    final studentId = focus != null ? family.where((l) => l.fullName == focus).firstOrNull?.studentId : chosen?.studentId;
    final key = (true, studentId);
    final pager = reportsPagerProvider(key);
    final reports = ref.watch(pager);
    String first(String name) => name.trim().split(' ').first;
    return Column(children: [
      if (chips)
        SingleChildScrollView(
          key: const ValueKey('child-chips'),
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(pageGutter, 10, pageGutter, 0),
          child: Row(children: [
            for (final l in [null, ...family])
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  showCheckmark: false,
                  label: Text(l == null ? 'All' : first(l.fullName)),
                  selected: l?.studentId == chosen?.studentId,
                  onSelected: (_) => setState(() => _child = l?.studentId),
                ),
              ),
          ]),
        ),
      Expanded(
        child: RefreshIndicator(
          onRefresh: () {
            ref.invalidate(homeworkChecksForProvider);
            return ref.read(pager.notifier).refresh();
          },
          child: reports.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => LoadError(what: 'reports', error: e, onRetry: () => ref.invalidate(pager)),
            data: (page) => _rows(context, page, pager, chosen == null ? null : first(chosen.fullName)),
          ),
        ),
      ),
    ]);
  }

  Widget _rows(BuildContext context, ReportsPage page, AsyncNotifierProvider<ReportsPager, ReportsPage> pager, String? child) {
    final items = page.items;
    if (items.isEmpty && !page.hasMore) {
      return ListView(children: [
        Padding(
          padding: const EdgeInsets.all(24),
          child: Text(child == null
              ? 'No reports yet. A report arrives here after each class.'
              : 'No reports for $child yet. A report arrives here after each class.'),
        ),
      ]);
    }
    final checks = ref.watch(homeworkChecksForProvider(homeworkKeyOf(items))).value ?? const <String, HomeworkCheck>{};
    Widget tile(ClassReport r) {
      final unread = r.readAt == null;
      return Card(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ListTile(
          leading: Icon(unread ? Icons.mark_email_unread_outlined : Icons.description_outlined),
          title: Text('${r.studentName} · ${dayFormat.format(r.startsAt.toLocal())}',
              style: unread ? const TextStyle(fontWeight: FontWeight.w600) : null),
          subtitle: Text([
            _markLabels[r.studentMark] ?? 'Attendance not marked',
            r.covered ?? courseLabel(r.course),
            if (checks.containsKey(r.sessionId)) 'Homework done',
          ].join(' · ')),
          trailing: r.recitation == null
              ? null
              : Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.star, size: 16, color: RattilColors.ink),
                  Text('${r.recitation}'),
                ]),
          onTap: () async {
            await Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => ReportDetailScreen(sessionId: r.sessionId, forParent: true),
            ));
            // Read now: no longer bold.
            await ref.read(pager.notifier).reloadOne(r.sessionId);
          },
        ),
          // R6-3: the lesson's and homework's ayahs, to listen and memorise.
          LessonRanges(lesson: r.lessonRange, homework: r.homeworkRange, padding: const EdgeInsets.fromLTRB(16, 0, 12, 8)),
        ]),
      );
    }

    final rows = [
      ...withMonthHeadings(context, items, tile),
      () => ReportsPageFooter(page: page, onMore: () => ref.read(pager.notifier).loadMore()),
    ];
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(cardTheme: theme.cardTheme.copyWith(margin: const EdgeInsets.symmetric(vertical: 6))),
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(pageGutter, 4, pageGutter, 24),
        itemCount: rows.length,
        itemBuilder: (context, i) => rows[i](),
      ),
    );
  }
}

class _FamilyWeeklyList extends ConsumerWidget {
  const _FamilyWeeklyList();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final weekly = ref.watch(weeklyReportsProvider);
    const d = shortDayFormat;
    return RefreshIndicator(
      onRefresh: () => ref.refresh(weeklyReportsProvider.future),
      child: weekly.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => LoadError(what: 'reports', error: e),
        data: (items) {
          final sent = items.where((w) => w.isSent).toList();
          return sent.isEmpty
              ? ListView(children: const [Padding(padding: EdgeInsets.all(24), child: Text('The QC sends a weekly summary at the end of each week.'))])
              : ListView(padding: const EdgeInsets.all(12), children: [
                  for (final w in sent)
                    Card(
                      child: ListTile(
                        leading: CircleAvatar(child: Text('${w.attendancePct}%', style: const TextStyle(fontSize: 11))),
                        title: Text('${w.studentName} · week of ${d.format(w.weekStart)}',
                            style: w.readAt == null ? const TextStyle(fontWeight: FontWeight.w600) : null),
                        subtitle: Text('${w.attended} of ${plural(w.classesHeld, 'class')} · ${w.summary ?? ''}', maxLines: 2, overflow: TextOverflow.ellipsis),
                        onTap: () => Navigator.of(context)
                            .push(MaterialPageRoute<void>(builder: (_) => WeeklyReportView(report: w, forFamily: true))),
                      ),
                    ),
                ]);
        },
      ),
    );
  }
}

class _AssessmentList extends ConsumerWidget {
  const _AssessmentList({required this.forParent});
  final bool forParent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(assessmentsProvider);
    return RefreshIndicator(
      onRefresh: () => ref.refresh(assessmentsProvider.future),
      child: list.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => LoadError(what: 'reports', error: e),
        data: (items) {
          final shown = forParent ? items.where((a) => a.isSent).toList() : items;
          return shown.isEmpty
              ? ListView(children: [
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(forParent
                        ? 'A new learner\'s first class is a placement assessment. The result shows here.'
                        : 'Assessments you score from Today show here.'),
                  ),
                ])
              : ListView(padding: const EdgeInsets.all(12), children: [
                  for (final a in shown)
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.assignment_ind_outlined),
                        title: Text(a.studentName),
                        subtitle: Text([a.level ?? 'No level yet', if (a.course != null) courseLabel(a.course!), if (!forParent) a.isSent ? 'Sent' : 'Draft']
                            .join(' · ')),
                        onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(builder: (_) => AssessmentResultScreen(assessment: a, forFamily: forParent))),
                      ),
                    ),
                ]);
        },
      ),
    );
  }
}

class ReportDetailScreen extends ConsumerStatefulWidget {
  const ReportDetailScreen({super.key, required this.sessionId, required this.forParent});
  final String sessionId;
  final bool forParent;

  @override
  ConsumerState<ReportDetailScreen> createState() => _ReportDetailScreenState();
}

class _ReportDetailScreenState extends ConsumerState<ReportDetailScreen> {
  @override
  void initState() {
    super.initState();
    // Only the parent, in their own view, marks a report read: a child
    // reading it (own login or the parent's Learner view) leaves it unread
    // for the parent.
    final parentView = ref.read(sessionProvider)?.role == AppRole.parent && ref.read(learnerFocusProvider) == null;
    if (widget.forParent && parentView) {
      Future.microtask(() async {
        await ref.read(reportsRepositoryProvider).markRead(widget.sessionId);
        ref.invalidate(recentReportsProvider(true));
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final report = ref.watch(reportProvider(widget.sessionId));
    final text = Theme.of(context).textTheme;
    const time = timeFormat;
    Widget section(String title, String? body) => body == null || body.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: text.titleSmall),
              const SizedBox(height: 4),
              // B-113: Arabic in notes in the Arabic font, about 1.2x.
              ArabicAwareText(body, style: text.bodyLarge),
            ]),
          );
    Widget stars(String label, int? v) => v == null
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(children: [
              SizedBox(width: 100, child: Text(label)),
              for (var i = 1; i <= 5; i++) Icon(i <= v ? Icons.star : Icons.star_border, size: 20, color: RattilColors.ink),
              // Flexible: "Developing" shortens rather than overflow 360 px.
              Flexible(child: Text('  ${scoreLabels[v]}', maxLines: 1, overflow: TextOverflow.ellipsis)),
            ]),
          );
    return Scaffold(
      appBar: AppBar(title: const Text('Daily report'), actions: [
        if (report.value != null)
          IconButton(
            tooltip: 'Share PDF',
            icon: const Icon(Icons.picture_as_pdf_outlined),
            onPressed: () => sharePdf(context, () => dailyReportPdf(report.value!),
                pdfName('Daily', report.value!.studentName, report.value!.startsAt)),
          ),
      ]),
      body: report.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Could not load. ${friendlyError(e)}')),
        data: (r) => ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(r.studentName, style: text.titleLarge),
            Text('${dateTime(r.startsAt.toLocal())} · ${courseLabel(r.course)}'),
            const SizedBox(height: 20),
            section('Attendance', [
              _markLabels[r.studentMark] ?? 'Not marked',
              if (r.joinedAt != null) 'joined ${time.format(r.joinedAt!.toLocal())}',
              if (r.leftAt != null) 'left ${time.format(r.leftAt!.toLocal())}',
              if (r.minutesTaught != null) '${r.minutesTaught} minutes taught',
            ].join(' · ')),
            if (r.recitation != null || r.tajweed != null || r.focus != null) ...[
              Text('How it went', style: text.titleSmall),
              const SizedBox(height: 4),
              stars('Recitation', r.recitation),
              stars('Tajweed', r.tajweed),
              stars('Focus', r.focus),
              const SizedBox(height: 16),
            ],
            section('What was covered', r.covered),
            section('To revise', r.mistakes),
            section('Homework', r.homework),
            // R6-3: the ayahs, with "Listen and memorise".
            LessonRanges(
              key: const ValueKey('report-ayahs'),
              lesson: r.lessonRange,
              homework: r.homeworkRange,
              padding: const EdgeInsets.only(bottom: 16),
            ),
            if ((r.homework ?? '').isNotEmpty)
              Builder(builder: (context) {
                final check = ref.watch(homeworkChecksForProvider(r.sessionId)).value?[r.sessionId];
                return check == null
                    ? const SizedBox.shrink()
                    : Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: Row(children: [
                          Icon(Icons.check_circle, color: RattilColors.good, size: 18),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text('Done · marked by ${check.byLearner ? r.studentName : 'the parent'} '
                                '${dateTime(check.doneAt.toLocal())}'),
                          ),
                        ]),
                      );
              }),
            section('Last homework', _homeworkLabels[r.homeworkStatus]),
            section('From the Teacher', r.teacherNotes),
            section('From the QC', r.qcNotes),
          ],
        ),
      ),
    );
  }
}
