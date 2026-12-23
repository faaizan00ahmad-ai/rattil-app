import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/clock.dart';
import '../../core/domain.dart';
import '../../core/time_zones.dart';
import '../../data/class_flow_repository.dart';
import '../../data/chat_repository.dart';
import '../../data/homework_repository.dart';
import '../../data/reports_repository.dart';
import '../../shared/chat_screens.dart';
import '../../shared/reports_list.dart';
import '../../shared/async_view.dart';

/// A Teacher's or QC's learners with their latest lesson.
class StudentsScreen extends ConsumerWidget {
  const StudentsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final students = ref.watch(studentProgressProvider);
    // B-124: the family's time now, under each learner.
    final zones = ref.watch(homeZonesProvider(zoneKey((students.value ?? const <StudentProgress>[]).map((s) => s.studentId)))).value ?? const {};
    return RefreshIndicator(
      onRefresh: () => ref.refresh(studentProgressProvider.future),
      child: students.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ListView(children: [Padding(padding: const EdgeInsets.all(24), child: Text('Could not load learners. ${friendlyError(e)}'))]),
        data: (items) => items.isEmpty
            ? ListView(children: const [Padding(padding: EdgeInsets.all(24), child: Text('No learners are allotted to your team yet.'))])
            : ListView.builder(
                padding: const EdgeInsets.all(12),
                itemCount: items.length,
                itemBuilder: (context, i) {
                  final s = items[i];
                  return Card(
                    child: ListTile(
                      title: Text(s.name),
                      subtitle: Text([
                        '${courseLabel(s.course)}${s.level == null ? '' : ' · ${s.level}'}',
                        if (s.lesson != null) 'Last: ${s.lesson}${s.toRef == null ? '' : ' (to ${s.toRef})'}'
                        else 'No lessons logged yet',
                        if (s.homework != null) 'Homework: ${s.homework}',
                        if (s.lastClassAt != null) DateFormat('EEE d MMM').format(s.lastClassAt!.toLocal()),
                        if (familyNowIn(zones[s.studentId], clock.now()) case final now?) 'Family: $now',
                      ].join('\n')),
                      isThreeLine: true,
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.of(context)
                          .push(MaterialPageRoute<void>(builder: (_) => StudentHistoryScreen(student: s))),
                    ),
                  );
                },
              ),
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
        error: (e, _) => Center(child: Text('Could not load. ${friendlyError(e)}')),
        data: (all) {
          final mine = all.where((r) => r.studentName == student.name).toList();
          return ListView(padding: const EdgeInsets.all(12), children: [
            Card(
              child: ListTile(
                title: Text('${courseLabel(student.course)}${student.level == null ? '' : ' · ${student.level}'}'),
                subtitle: Text(student.homework == null ? 'No homework set' : 'Homework: ${student.homework}'),
              ),
            ),
            if (mine.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('No classes yet.')),
            for (final r in mine.take(40))
              ListTile(
                leading: Icon(switch (r.studentMark) {
                  'absent' => Icons.person_off_outlined,
                  null => Icons.schedule,
                  _ => Icons.check_circle_outline,
                }),
                title: Text(r.lesson ?? (r.studentMark == 'absent' ? 'Absent' : 'No lesson logged')),
                subtitle: Text([
                  DateFormat('EEE d MMM').format(r.startsAt.toLocal()),
                  if (r.studentMark != null) r.studentMark!,
                  if (r.homework != null) 'Homework: ${r.homework}',
                  if (checks.containsKey(r.sessionId)) 'homework done ✓',
                ].join(' · ')),
                trailing: r.isSent ? const Icon(Icons.chevron_right) : null,
                onTap: r.isSent
                    ? () => Navigator.of(context).push(MaterialPageRoute<void>(
                        builder: (_) => ReportDetailScreen(sessionId: r.sessionId, forParent: false)))
                    : null,
              ),
          ]);
        },
      ),
    );
  }
}
