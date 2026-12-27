import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/clock.dart';
import '../../core/domain.dart';
import '../../core/time_zones.dart';
import '../../core/theme.dart';
import '../../data/class_flow_repository.dart';
import '../../data/class_item.dart';
import '../../data/classes_repository.dart';
import '../../data/modules_repository.dart';
import '../../data/qc_repository.dart';
import '../qc/attendance_sheet.dart' show attendanceMarks;
import 'lesson_log_screen.dart';
import '../../data/chat_repository.dart';
import '../../data/homework_repository.dart';
import '../../data/reports_repository.dart';
import '../../shared/chat_screens.dart';
import '../../shared/reports_list.dart';
import '../reader/memorise_sheet.dart';
import '../../shared/async_view.dart';
import '../../core/formats.dart';

/// B-145: a learner's next class from [classes] (not one that will not run).
ClassItem? nextClassOf(StudentProgress s, Iterable<ClassItem> classes, DateTime now) {
  final mine = classes
      .where((c) =>
          (s.studentId.isNotEmpty && c.studentId == s.studentId || c.studentName == s.name) &&
          c.startsAt.isAfter(now) &&
          !c.isNotRunning)
      .toList()
    ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
  return mine.firstOrNull;
}

/// "Next: Thu 9:00 PM (4:00 PM London)"; the family's time only when it
/// differs from the phone's.
String nextClassLine(ClassItem c, String? zone) {
  final mine = '${weekdayName(c.startsAt.toLocal(), short: true)} ${localTime(c.startsAt)}';
  final off = zoneOffset(zone, c.startsAt);
  final theirs = off == null || off == c.startsAt.toLocal().timeZoneOffset ? null : familyTime(c.startsAt, zone);
  return 'Next: $mine${theirs == null ? '' : ' ($theirs)'}';
}

/// Learners in order of their next class; those without one last, by name.
List<StudentProgress> byNextClass(List<StudentProgress> items, Map<StudentProgress, ClassItem?> next) =>
    [...items]..sort((a, b) {
        final na = next[a], nb = next[b];
        if (na == null && nb == null) return a.name.compareTo(b.name);
        if (na == null) return 1;
        if (nb == null) return -1;
        return na.startsAt.compareTo(nb.startsAt);
      });

/// Search shows when a Teacher has more than this many learners.
const studentsSearchFrom = 9;

/// A Teacher's learners with their next class and latest lesson.
class StudentsScreen extends ConsumerStatefulWidget {
  const StudentsScreen({super.key});

  @override
  ConsumerState<StudentsScreen> createState() => _StudentsScreenState();
}

class _StudentsScreenState extends ConsumerState<StudentsScreen> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final students = ref.watch(studentProgressProvider);
    final upcoming = ref.watch(upcomingClassesProvider).value ?? const <ClassItem>[];
    // B-124: the family's time, under each learner.
    final zones = ref.watch(homeZonesProvider(zoneKey((students.value ?? const <StudentProgress>[]).map((s) => s.studentId)))).value ?? const {};
    final now = clock.now();
    return RefreshIndicator(
      onRefresh: () {
        ref.invalidate(upcomingClassesProvider);
        return ref.refresh(studentProgressProvider.future);
      },
      child: students.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => LoadError(what: 'your learners', error: e, onRetry: () => ref.invalidate(studentProgressProvider)),
        data: (items) {
          if (items.isEmpty) {
            return ListView(children: const [Padding(padding: EdgeInsets.all(24), child: Text('No learners are allotted to your team yet.'))]);
          }
          final next = {for (final s in items) s: nextClassOf(s, upcoming, now)};
          final q = _query.trim().toLowerCase();
          final shown = byNextClass(items, next).where((s) => q.isEmpty || s.name.toLowerCase().contains(q)).toList();
          return GutterList(top: 12, children: [
            if (items.length >= studentsSearchFrom)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: TextField(
                  decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search learners'),
                  onChanged: (v) => setState(() => _query = v),
                ),
              ),
            if (shown.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('No learner matches.')),
            for (final s in shown)
              Card(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                ListTile(
                  title: Text(s.name),
                  subtitle: Text([
                    if (next[s] case final c?) nextClassLine(c, zones[s.studentId] ?? c.homeZone) else 'No class booked',
                    '${courseLabel(s.course)}${s.level == null ? '' : ' · ${s.level}'}',
                    if (s.lesson != null) 'Last: ${s.lesson}${s.toRef == null ? '' : ' (to ${s.toRef})'}' else 'No lessons logged yet',
                    if (s.homework != null) 'Homework: ${s.homework}',
                  ].join('\n')),
                  isThreeLine: true,
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => StudentHistoryScreen(student: s))),
                ),
                // R6-3: the latest lesson's and homework's ayahs.
                LessonRanges(lesson: s.lessonRange, homework: s.homeworkRange, padding: const EdgeInsets.fromLTRB(16, 0, 12, 8)),
                ]),
              ),
          ]);
        },
      ),
    );
  }
}

/// One learner's recent classes: lesson, homework and the reports sent.
class StudentHistoryScreen extends ConsumerWidget {
  const StudentHistoryScreen({super.key, required this.student});
  final StudentProgress student;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reports = ref.watch(recentReportsProvider(false));
    final checks = ref.watch(homeworkChecksProvider).value ?? const {};
    final placement = (ref.watch(assessmentsProvider).value ?? const <Assessment>[])
        .where((a) => a.studentName == student.name && a.course != null)
        .firstOrNull;
    final remarksOn = ref.watch(moduleAccessProvider).on('teacher_remarks');
    final now = clock.now().toUtc();
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: Text(student.name), actions: [
        IconButton(
          tooltip: 'Message ${student.name} and family',
          icon: const Icon(Icons.chat_bubble_outline),
          onPressed: () async {
            final navigator = Navigator.of(context);
            final threadId = await ref.read(chatRepositoryProvider).openChat(student.studentId);
            await navigator.push(MaterialPageRoute<void>(
                builder: (_) => ChatScreen(threadId: threadId, title: student.name, studentId: student.studentId)));
          },
        ),
      ]),
      body: reports.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => LoadError(what: '${student.name}\'s classes', error: e, onRetry: () => ref.invalidate(recentReportsProvider)),
        data: (all) {
          // B-145: only classes that were held, the newest first. A class
          // still running shows once the Teacher has written its remarks.
          final mine = all
              .where((r) =>
                  r.studentName == student.name &&
                  (!(r.endsAt ?? r.startsAt).isAfter(now) || (!r.startsAt.isAfter(now) && (r.lesson ?? '').trim().isNotEmpty)))
              .toList()
            ..sort((a, b) => b.startsAt.compareTo(a.startsAt));
          return GutterList(top: 12, children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${courseLabel(student.course)}${student.level == null ? '' : ' · ${student.level}'}', style: text.titleMedium),
                  // B-145: the placement from the assessment, whoever scored it.
                  if (placement != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      [
                        'Placement: ${courseLabel(placement.course!)}',
                        if ((placement.level ?? '').isNotEmpty) placement.level!,
                        if ((placement.startPoint ?? '').isNotEmpty) 'start at ${placement.startPoint}',
                      ].join(' · '),
                      style: text.bodyMedium,
                    ),
                  ],
                  const SizedBox(height: 4),
                  Text(student.homework == null ? 'No homework set' : 'Homework: ${student.homework}', style: text.bodyMedium),
                  LessonRanges(lesson: student.lessonRange, homework: student.homeworkRange, padding: const EdgeInsets.only(top: 6)),
                ]),
              ),
            ),
            if (mine.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('No classes held yet.')),
            for (final r in mine.take(40))
              _PastClassTile(
                report: r,
                homeworkDone: checks.containsKey(r.sessionId),
                remarksOn: remarksOn,
              ),
          ]);
        },
      ),
    );
  }
}


/// One past class in a learner's history (B-145): the lesson, the mark in
/// words, and "Remarks missing · Write now" when the Teacher has not
/// written them.
class _PastClassTile extends StatelessWidget {
  const _PastClassTile({required this.report, required this.homeworkDone, required this.remarksOn});
  final ClassReport report;
  final bool homeworkDone;
  final bool remarksOn;

  @override
  Widget build(BuildContext context) {
    final r = report;
    final absent = r.studentMark == 'absent';
    final missing = !absent && (r.lesson ?? '').trim().isEmpty;
    final mark = attendanceMarks[r.studentMark];
    return Card(
      child: ListTile(
        leading: Icon(switch (r.studentMark) {
          'absent' => Icons.person_off_outlined,
          null => Icons.schedule,
          _ => Icons.check_circle_outline,
        }),
        title: Text(absent ? 'Absent' : missing ? dayFormat.format(r.startsAt.toLocal()) : r.lesson!),
        subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text([
            if (!missing || absent) dayFormat.format(r.startsAt.toLocal()),
            if (mark != null && !absent) mark,
            if (mark == null) 'Not marked',
            if (r.homework != null) 'Homework: ${r.homework}',
            if (homeworkDone) 'homework done ✓',
          ].join(' · ')),
          if (missing && remarksOn)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: StatusPill('Remarks missing · Write now', tone: PillTone.warn, icon: Icons.edit_note),
            ),
        ]),
        trailing: missing && remarksOn || r.isSent ? const Icon(Icons.chevron_right) : null,
        onTap: missing && remarksOn
            ? () => LessonLogScreen.open(
                context,
                ClassItem(
                    id: r.sessionId,
                    studentName: r.studentName,
                    course: r.course,
                    startsAt: r.startsAt,
                    endsAt: r.endsAt ?? r.startsAt.add(const Duration(minutes: 30)),
                    status: 'done'))
            : r.isSent
                ? () => Navigator.of(context)
                    .push(MaterialPageRoute<void>(builder: (_) => ReportDetailScreen(sessionId: r.sessionId, forParent: false)))
                : null,
      ),
    );
  }
}
