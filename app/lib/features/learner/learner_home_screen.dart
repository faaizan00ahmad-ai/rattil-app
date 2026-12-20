import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/learner_focus.dart';
import '../../core/session.dart';
import '../../data/reports_repository.dart';
import '../../shared/async_view.dart';
import '../../shared/reports_list.dart';
import '../../shared/role_shell.dart';
import '../../shared/timetable_list.dart';
import '../../shared/today_classes_list.dart';
import '../class_room/class_room_screen.dart';

/// The learner's own app: today's class to join, the timetable, homework and
/// lessons. A child signs in with the username and PIN their parent set up;
/// a parent can also open it for one child from their own app.
/// No billing, chat or requests here: those stay with the parent.
class LearnerHomeScreen extends ConsumerWidget {
  const LearnerHomeScreen({super.key, this.fromParent = false});
  final bool fromParent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = ref.watch(focusedLearnerProvider) ?? ref.watch(sessionProvider)?.name ?? '';
    return RoleShell(
      title: name.isEmpty ? 'My classes' : 'Assalamu alaikum, $name',
      onExit: fromParent
          ? () {
              ref.read(learnerFocusProvider.notifier).clear();
              context.go('/parent');
            }
          : null,
      exitLabel: 'Parent',
      tabs: const [
        ShellTab(label: 'Today', icon: Icons.today, body: TodayClassesList(actionLabel: 'Join class', onAction: ClassRoomScreen.open)),
        ShellTab(label: 'Homework', icon: Icons.menu_book_outlined, body: HomeworkList()),
        ShellTab(label: 'Timetable', icon: Icons.calendar_month_outlined, body: TimetableList()),
        ShellTab(label: 'Lessons', icon: Icons.description_outlined, body: ReportsList(forParent: true)),
      ],
    );
  }
}

/// The homework from the latest lessons, newest first.
class HomeworkList extends ConsumerWidget {
  const HomeworkList({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => AsyncView(
        value: ref.watch(recentReportsProvider(true)),
        onRetry: () => ref.invalidate(recentReportsProvider(true)),
        builder: (reports) {
          final withHomework = reports.where((r) => (r.homework ?? '').trim().isNotEmpty).toList();
          return RefreshIndicator(
            onRefresh: () => ref.refresh(recentReportsProvider(true).future),
            child: withHomework.isEmpty
                ? ListView(children: const [
                    Padding(padding: EdgeInsets.all(24), child: Text('No homework yet. Your teacher writes it after each class.')),
                  ])
                : ListView(padding: const EdgeInsets.all(16), children: [
                    for (final (i, r) in withHomework.indexed)
                      Card(
                        color: i == 0 ? Theme.of(context).colorScheme.secondaryContainer : null,
                        child: ListTile(
                          leading: Icon(i == 0 ? Icons.star_outline : Icons.check_circle_outline),
                          title: Text(r.homework!),
                          subtitle: Text([
                            DateFormat('EEEE d MMM').format(r.startsAt.toLocal()),
                            if ((r.lesson ?? '').isNotEmpty) 'Lesson: ${r.lesson}',
                          ].join(' · ')),
                        ),
                      ),
                  ]),
          );
        },
      );
}
