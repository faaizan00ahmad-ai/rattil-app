import 'package:rattil/core/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';

import '../../core/domain.dart';
import '../../core/learner_focus.dart';
import '../../core/roles.dart';
import '../../core/session.dart';
import '../../data/class_item.dart';
import '../../data/class_link_repository.dart';
import '../../data/classes_repository.dart';
import '../../data/homework_repository.dart';
import '../../data/modules_repository.dart';
import '../../data/qc_repository.dart';
import '../../data/reports_repository.dart';
import '../../data/teacher_repository.dart';
import '../../shared/async_view.dart';
import '../../shared/join_class.dart';
import '../../shared/join_state.dart';
import '../../shared/reports_list.dart';
import '../reader/memorise_sheet.dart';
import '../../shared/text_dialog.dart';
import '../../core/formats.dart';
import '../safeguarding/safeguarding_screens.dart';


/// The course a class or report is for, from its stored or shown name.
Course? courseOf(String value) {
  final v = value.toLowerCase();
  for (final c in Course.values) {
    if (c.dbName == v || c.label.toLowerCase().startsWith(v)) return c;
  }
  return null;
}

/// The learner's sent reports, newest first.
List<ClassReport> _sent(List<ClassReport> all) => all.where((r) => r.isSent).toList()..sort((a, b) => b.startsAt.compareTo(a.startsAt));

/// B-199: Monday 00:00 of [now]'s week in the phone's time. Built with
/// calendar days, so a clock change inside the week does not move it.
DateTime homeworkWeekStart(DateTime now) {
  final l = now.toLocal();
  final day = DateTime(l.year, l.month, l.day);
  return calendarDays(day, 1 - day.weekday);
}

/// B-199: whether a class at [t] is in [now]'s week (Monday 00:00 to
/// Sunday 24:00, phone's time).
bool inHomeworkWeek(DateTime t, DateTime now) {
  final start = homeworkWeekStart(now);
  final end = calendarDays(start, 7);
  final l = t.toLocal();
  return !l.isBefore(start) && l.isBefore(end);
}

/// The learner's sent reports that have homework, newest first, split into
/// this week's and the earlier ones (B-199).
({List<ClassReport> week, List<ClassReport> earlier}) homeworkByWeek(List<ClassReport> all, DateTime now) {
  final withHomework = _sent(all).where((r) => (r.homework ?? '').trim().isNotEmpty);
  return (
    week: withHomework.where((r) => inHomeworkWeek(r.startsAt, now)).toList(),
    earlier: withHomework.where((r) => !inHomeworkWeek(r.startsAt, now)).toList(),
  );
}

Future<void> _markHomework(BuildContext context, WidgetRef ref, ClassReport r, bool done) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await ref.read(homeworkRepositoryProvider).setDone(r.sessionId, done);
    ref.invalidate(homeworkChecksProvider);
    showMessage(messenger, done ? 'Well done! Your Teacher and QC can see it.' : 'Marked as not done yet.');
  } catch (e) {
    showMessage(messenger, userMessage(e));
  }
}

/// Done / not done for one homework, for the learner and their parent.
class HomeworkDoneButton extends ConsumerWidget {
  const HomeworkDoneButton({super.key, required this.report});
  final ClassReport report;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final check = ref.watch(homeworkChecksProvider).value?[report.sessionId];
    if (!ref.watch(moduleAccessProvider).on('learner_homework')) return const SizedBox.shrink();
    if (check == null) {
      return FilledButton.tonalIcon(
        onPressed: () => _markHomework(context, ref, report, true),
        icon: const Icon(Icons.check),
        label: const Text('I\'ve done it'),
      );
    }
    return Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 4, children: [
      Chip(
        avatar: Icon(Icons.check_circle, color: RattilColors.good),
        label: Text('Done ${whenLabel(check.doneAt.toLocal())}'),
      ),
      TextButton(onPressed: () => _markHomework(context, ref, report, false), child: const Text('Undo')),
    ]);
  }
}

// ======================================================================= Home

/// The learner's first screen: the next class to join, today's homework,
/// what the Teacher said last time and this month's attendance.
class LearnerHomeTab extends ConsumerWidget {
  const LearnerHomeTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.watch(todayClassesProvider);
    final upcoming = ref.watch(upcomingClassesProvider);
    final reports = ref.watch(recentReportsProvider(true));
    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(homeworkChecksProvider);
        ref.invalidate(upcomingClassesProvider);
        ref.invalidate(recentReportsProvider(true));
        final _ = await ref.refresh(todayClassesProvider.future);
      },
      child: ListView(padding: const EdgeInsets.all(16), children: [
        AsyncView(
          value: today,
          onRetry: () => ref.invalidate(todayClassesProvider),
          builder: (items) {
            final now = clock.now().toUtc();
            // A class that will not run (cancelled by the academy, say) is
            // never the next class: it shows below with its label instead.
            final next = items.where((c) => c.endsAt.isAfter(now) && !c.isNotRunning).firstOrNull ??
                (upcoming.value ?? const <ClassItem>[]).where((c) => c.startsAt.isAfter(now) && !c.isNotRunning).firstOrNull;
            final off = items.where((c) => c.endsAt.isAfter(now) && c.isNotRunning).toList();
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              next == null
                  ? const Card(child: ListTile(leading: Icon(Icons.event_available), title: Text('No class coming up')))
                  : NextClassCard(item: next, isToday: items.any((c) => c.id == next.id)),
              for (final c in off)
                Opacity(
                  opacity: 0.6,
                  child: Card(
                    child: ListTile(
                      key: ValueKey('learner-off-${c.id}'),
                      leading: const Icon(Icons.event_busy),
                      title: Text('Today, ${localTime(c.startsAt)}'),
                      subtitle: Text(c.notRunningLabel!),
                    ),
                  ),
                ),
            ]);
          },
        ),
        const SizedBox(height: 12),
        ...switch (reports) {
          AsyncData(:final value) => _fromReports(context, _sent(value)),
          AsyncError() => [const Text('Could not load your lessons. Pull down to try again.')],
          _ => [const LinearProgressIndicator()],
        },
        const SizedBox(height: 12),
        // B-026: a learner can always tell the safeguarding lead. Only the
        // learner's own sign-in (a Parent viewing as the learner reports from
        // their own app, so it never reads as if the child wrote it).
        if (ref.watch(sessionProvider) case final me? when me.role == AppRole.learner)
          Card(
            child: ListTile(
              leading: const Icon(Icons.shield_outlined),
              title: const Text('Tell someone you trust'),
              subtitle: const Text('If something worries you or someone hurts you'),
              onTap: () => ReportConcernScreen.open(context,
                  source: 'learner',
                  forLearner: true,
                  learnerName: me.name,
                  // QA-R4-06: linked to the learner's own record, so the lead knows the family.
                  studentId: [...?today.value, ...?upcoming.value].firstOrNull?.studentId),
            ),
          ),
      ]),
    );
  }

  List<Widget> _fromReports(BuildContext context, List<ClassReport> sent) {
    final text = Theme.of(context).textTheme;
    final now = clock.now();
    // B-199: the newest homework of this week; none means nothing is due.
    final withHomework = homeworkByWeek(sent, now).week.firstOrNull;
    final last = sent.firstOrNull;
    final month = sent.where((r) => r.startsAt.toLocal().year == now.year && r.startsAt.toLocal().month == now.month).toList();
    final attended = month.where((r) => r.studentMark == 'present' || r.studentMark == 'late').length;
    final onTime = month.where((r) => r.studentMark == 'present').length;
    var streak = 0;
    for (final r in sent) {
      if (r.studentMark == 'present' || r.studentMark == 'late') {
        streak++;
      } else if (r.studentMark != null) {
        break;
      }
    }
    return [
      if (withHomework == null)
        const Card(
          key: ValueKey('learner-home-homework'),
          child: ListTile(
            leading: Icon(Icons.menu_book_outlined),
            title: Text('My homework'),
            subtitle: Text('No homework this week. Well done!'),
          ),
        )
      else
        Card(
          key: const ValueKey('learner-home-homework'),
          color: Theme.of(context).colorScheme.secondaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Icon(Icons.menu_book_outlined),
                const SizedBox(width: 8),
                Flexible(child: Text('My homework', style: text.titleMedium, overflow: TextOverflow.ellipsis)),
              ]),
              const SizedBox(height: 6),
              Text(withHomework.homework!, style: text.bodyLarge),
              Text('From ${dayFormat.format(withHomework.startsAt.toLocal())}', style: text.bodySmall),
              // R6-3: listen to the homework's ayahs on repeat.
              LessonRanges(homework: withHomework.homeworkRange, padding: const EdgeInsets.only(top: 6)),
              const SizedBox(height: 8),
              HomeworkDoneButton(report: withHomework),
            ]),
          ),
        ),
      if (last != null) ...[
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Last class · ${dayFormat.format(last.startsAt.toLocal())}', style: text.titleMedium),
              if ((last.lesson ?? '').isNotEmpty) Text('Lesson: ${last.lesson}'),
              // R6-3: today's lesson ayahs, to listen and memorise.
              LessonRanges(
                key: const ValueKey('learner-home-lesson-ayahs'),
                // The newest lesson's ayahs (the last class may have been missed).
                lesson: sent.where((r) => (r.lesson ?? '').isNotEmpty).firstOrNull?.lessonRange,
                padding: const EdgeInsets.only(top: 4),
              ),
              if ((last.teacherNotes ?? '').isNotEmpty) ...[
                const SizedBox(height: 6),
                Text('From the Teacher', style: text.labelLarge),
                Text(last.teacherNotes!),
              ],
              if ((last.qcNotes ?? '').isNotEmpty) ...[
                const SizedBox(height: 6),
                Text('From the QC', style: text.labelLarge),
                Text(last.qcNotes!),
              ],
              if (last.recitation != null || last.focus != null) ...[
                const SizedBox(height: 6),
                Wrap(spacing: 12, children: [
                  if (last.recitation != null) StarRow(label: 'Reading', stars: last.recitation!),
                  if (last.tajweed != null) StarRow(label: 'Tajweed', stars: last.tajweed!),
                  if (last.focus != null) StarRow(label: 'Focus', stars: last.focus!),
                ]),
              ],
            ]),
          ),
        ),
      ],
      const SizedBox(height: 12),
      Card(
        child: ListTile(
          leading: const Icon(Icons.emoji_events_outlined),
          title: Text('This month: $attended of ${plural(month.length, 'class')}'),
          subtitle: Text([
            '$onTime on time',
            if (streak > 1) '$streak classes in a row',
          ].join(' · ')),
        ),
      ),
    ];
  }
}

/// Stars out of 5, e.g. for reading in the last class.
class StarRow extends StatelessWidget {
  const StarRow({super.key, required this.label, required this.stars});
  final String label;
  final int stars;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Flexible(child: Text('$label ', maxLines: 2)),
        for (var i = 1; i <= 5; i++) Icon(i <= stars ? Icons.star : Icons.star_border, size: 16, color: RattilColors.ink),
      ]);
}

/// The line at the top of the next-class card, in the second person, from
/// the same Join rule as Home and the Parent's Today ([joinStateFor], R5-6).
String nextClassStatus(ClassItem item, ClassLink? link, DateTime now, {required bool isToday}) {
  if (!isToday) return 'Your next class';
  final join = joinStateFor(item, link, now, own: true);
  return switch (join.kind) {
    JoinKind.live => join.status == 'Live now' ? 'Your class has started. Join now!' : 'Your class room is open. Join now!',
    JoinKind.waitingForQc => 'Waiting for your QC to start the class.',
    JoinKind.later => '${join.status}. Join opens 10 minutes before.',
    JoinKind.finished => 'Your class has finished.',
  };
}

/// The next class: when, whether the QC has started it, and Join (the same
/// button and hint as Home, R5-6). It refreshes by itself.
class NextClassCard extends ConsumerWidget {
  const NextClassCard({super.key, required this.item, required this.isToday});
  final ClassItem item;
  final bool isToday;

  @override
  Widget build(BuildContext context, WidgetRef ref) => JoinRefresher(
        sessionIds: [if (isToday) item.id],
        onResume: () {
          ref.invalidate(todayClassesProvider);
          ref.invalidate(upcomingClassesProvider);
        },
        builder: (context) => _card(context, ref),
      );

  Widget _card(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final now = clock.now().toUtc();
    final link = isToday ? ref.watch(classLinkProvider(item.id)).value : null;
    final mine = isToday ? ref.watch(checkInsProvider(item.id)).value?.where((c) => c.role == 'learner' || c.role == 'parent').firstOrNull : null;
    final join = joinStateFor(item, link, now, own: true);
    final started = isToday && join.isLive;
    final when = !isToday
        ? whenLabel(item.startsAt.toLocal())
        : 'Today, ${localTime(item.startsAt)}';
    final status = nextClassStatus(item, link, now, isToday: isToday);
    return Card(
      color: started ? const Color(0x1F2F7D57) : null,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(started ? Icons.videocam : Icons.schedule, color: started ? RattilColors.good : null),
            const SizedBox(width: 8),
            Expanded(child: Text(status, key: const ValueKey('learner-next-status'), style: text.titleMedium)),
          ]),
          const SizedBox(height: 6),
          Text(when, style: text.headlineSmall),
          Text(courseOf(item.course)?.label ?? courseLabel(item.course)),
          if (mine != null) Text('You joined at ${localTime(mine.firstJoinedAt)}'),
          if (isToday) ...[
            const SizedBox(height: 12),
            JoinButton(
              state: join,
              onJoin: () => joinClass(context, item),
              buttonKey: const ValueKey('learner-next-join'),
              hintKey: const ValueKey('learner-next-hint'),
            ),
          ],
        ]),
      ),
    );
  }
}

// =================================================================== Homework

/// B-199: this week's homework first (Monday to Sunday, phone's time), each
/// with done / not done; older homework folded under "Earlier homework (n)",
/// read-only.
class HomeworkList extends ConsumerWidget {
  const HomeworkList({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => AsyncView(
        value: ref.watch(recentReportsProvider(true)),
        onRetry: () => ref.invalidate(recentReportsProvider(true)),
        builder: (reports) {
          final text = Theme.of(context).textTheme;
          final split = homeworkByWeek(reports, clock.now());
          final week = split.week;
          final earlier = split.earlier;
          final checks = ref.watch(homeworkChecksProvider).value ?? const {};
          final done = week.where((r) => checks.containsKey(r.sessionId)).length;
          return RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(homeworkChecksProvider);
              final _ = await ref.refresh(recentReportsProvider(true).future);
            },
            child: week.isEmpty && earlier.isEmpty
                ? ListView(children: const [
                    Padding(padding: EdgeInsets.all(24), child: Text('No homework yet. Your teacher writes it after each class.')),
                  ])
                : ListView(padding: const EdgeInsets.all(16), children: [
                    Text(
                      week.isEmpty ? 'No homework this week yet.' : 'This week: $done of ${week.length} done',
                      key: const ValueKey('homework-week-count'),
                      style: text.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    for (final (i, r) in week.indexed)
                      Card(
                        key: ValueKey('homework-week-${r.sessionId}'),
                        color: i == 0 ? Theme.of(context).colorScheme.secondaryContainer : null,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 12, 12, 8),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(r.homework!, style: text.bodyLarge),
                            Text(_homeworkLine(r)),
                            LessonRanges(homework: r.homeworkRange, padding: const EdgeInsets.only(top: 6)),
                            Align(alignment: Alignment.centerRight, child: HomeworkDoneButton(report: r)),
                          ]),
                        ),
                      ),
                    if (earlier.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Card(
                        // A fresh bucket: the list is collapsed each time the
                        // tab opens (ExpansionTile otherwise remembers it).
                        child: PageStorage(
                          bucket: PageStorageBucket(),
                          child: ExpansionTile(
                          key: const ValueKey('homework-earlier'),
                          shape: const Border(),
                          collapsedShape: const Border(),
                          title: Text('Earlier homework (${earlier.length})'),
                          children: [
                            for (final r in earlier)
                              ListTile(
                                key: ValueKey('homework-earlier-${r.sessionId}'),
                                title: Text(r.homework!),
                                subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text([
                                    _homeworkLine(r),
                                    checks.containsKey(r.sessionId) ? 'Done' : 'Not marked',
                                  ].join('\n')),
                                  LessonRanges(homework: r.homeworkRange, padding: const EdgeInsets.only(top: 4)),
                                ]),
                              ),
                          ],
                          ),
                        ),
                      ),
                    ],
                  ]),
          );
        },
      );
}

/// "Mon 14 Dec · Lesson: …" under a homework.
String _homeworkLine(ClassReport r) => [
      dayFormat.format(r.startsAt.toLocal()),
      if ((r.lesson ?? '').isNotEmpty) 'Lesson: ${r.lesson}',
    ].join(' · ');

// =================================================================== Progress

/// The learner's journey: course and level, where they are, stars, the
/// placement assessment, the QC's weekly reports and every lesson.
class LearnerProgressTab extends ConsumerWidget {
  const LearnerProgressTab({super.key});

  static const path = [Course.nooraniQaida, Course.nazra, Course.tajweed, Course.hifz];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final name = ref.watch(focusedLearnerProvider) ?? ref.watch(sessionProvider)?.name ?? '';
    final reports = _sent(ref.watch(recentReportsProvider(true)).value ?? const []);
    final progress = (ref.watch(studentProgressProvider).value ?? const <StudentProgress>[]).where((s) => s.name == name).firstOrNull;
    final assessment = ref.watch(assessmentsProvider).value?.firstOrNull;
    final weekly = ref.watch(weeklyReportsProvider).value?.firstOrNull;
    final upcoming = ref.watch(upcomingClassesProvider).value;
    final course = courseOf(progress?.course ?? reports.firstOrNull?.course ?? upcoming?.firstOrNull?.course ?? '');
    final level = progress?.level ?? assessment?.level;
    final latest = reports.where((r) => (r.lesson ?? '').isNotEmpty).firstOrNull;

    double? avg(Iterable<int?> xs) {
      final v = xs.whereType<int>().toList();
      return v.isEmpty ? null : v.reduce((a, b) => a + b) / v.length;
    }

    final last10 = reports.take(10);
    final reading = avg(last10.map((r) => r.recitation));
    final tajweed = avg(last10.map((r) => r.tajweed));
    final focus = avg(last10.map((r) => r.focus));

    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(studentProgressProvider);
        ref.invalidate(assessmentsProvider);
        ref.invalidate(weeklyReportsProvider);
        final _ = await ref.refresh(recentReportsProvider(true).future);
      },
      child: ListView(padding: const EdgeInsets.all(16), children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('My Quran journey', style: text.titleMedium),
              const SizedBox(height: 10),
              for (final (i, c) in path.indexed)
                Row(children: [
                  Icon(
                    course == null
                        ? Icons.circle_outlined
                        : c == course
                            ? Icons.radio_button_checked
                            : path.indexOf(course) > i
                                ? Icons.check_circle
                                : Icons.circle_outlined,
                    color: c == course || (course != null && path.indexOf(course) > i) ? RattilColors.good : null,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(c.label,
                        style: c == course ? text.titleSmall : text.bodyMedium),
                  ),
                  if (c == course) const Text('Now'),
                ]),
              if (level != null) ...[const SizedBox(height: 8), Text('Level: $level')],
              if (latest != null)
                Text('Up to: ${latest.lesson}${(latest.toRef ?? '').isEmpty ? '' : ', ${latest.toRef}'}'),
              // R6-3: the current lesson's ayahs.
              LessonRanges(
                key: const ValueKey('progress-lesson-ayahs'),
                lesson: latest?.lessonRange ?? progress?.lessonRange,
                padding: const EdgeInsets.only(top: 6),
              ),
            ]),
          ),
        ),
        if (reading != null || focus != null)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('My stars (last ${plural(last10.length, 'class')})', style: text.titleMedium),
                const SizedBox(height: 6),
                if (reading != null) StarRow(label: 'Reading ${reading.toStringAsFixed(1)}', stars: reading.round()),
                if (tajweed != null) StarRow(label: 'Tajweed ${tajweed.toStringAsFixed(1)}', stars: tajweed.round()),
                if (focus != null) StarRow(label: 'Focus ${focus.toStringAsFixed(1)}', stars: focus.round()),
              ]),
            ),
          ),
        if (weekly != null)
          Card(
            child: ListTile(
              leading: const Icon(Icons.date_range),
              title: Text('This week from the QC · ${shortDayFormat.format(weekly.weekStart)}'),
              subtitle: Text([
                '${weekly.attended} of ${plural(weekly.classesHeld, 'class')}',
                if ((weekly.summary ?? '').isNotEmpty) weekly.summary!,
                if ((weekly.nextTarget ?? '').isNotEmpty) 'Next target: ${weekly.nextTarget}',
              ].join('\n')),
            ),
          ),
        if (assessment != null)
          Card(
            child: ListTile(
              leading: const Icon(Icons.assignment_ind_outlined),
              title: const Text('My placement assessment'),
              subtitle: Text([
                if (assessment.course != null) 'Course: ${courseLabel(assessment.course!)}',
                if ((assessment.strengths ?? '').isNotEmpty) 'Strengths: ${assessment.strengths}',
                if ((assessment.focusAreas ?? '').isNotEmpty) 'To work on: ${assessment.focusAreas}',
              ].join('\n')),
            ),
          ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => Scaffold(
              appBar: AppBar(title: const Text('My lessons and reports')),
              body: const ReportsList(forParent: true),
            ),
          )),
          icon: const Icon(Icons.description_outlined),
          label: const Text('All my lessons and reports'),
        ),
      ]),
    );
  }
}
