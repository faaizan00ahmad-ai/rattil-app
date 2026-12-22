import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/learner_focus.dart';
import '../../core/session.dart';
import '../../shared/chat_screens.dart';
import '../../shared/role_shell.dart';
import '../../shared/timetable_list.dart';
import 'learner_tabs.dart';

/// The learner's own app: Home (the next class to join, homework, the last
/// class's remarks and stars), Homework (mark it done), Progress (the Quran
/// journey, stars, assessment, weekly reports and every lesson), Timetable
/// and Messages. A child signs in with the username and PIN their parent set up;
/// a parent can also open it for one child from their own app.
/// Messages are the learner's own thread with their Teacher and QC, which
/// the parent sees too. Billing and requests stay with the parent.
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
      // The parent's own notices (billing, all their children) stay in the
      // parent's app, not on the child's screen.
      showNotifications: !fromParent,
      tabs: const [
        ShellTab(modules: ['learner_home'], label: 'Home', icon: Icons.home_outlined, body: LearnerHomeTab()),
        ShellTab(modules: ['learner_homework'], label: 'Homework', icon: Icons.menu_book_outlined, body: HomeworkList()),
        ShellTab(modules: ['learner_progress'], label: 'Progress', icon: Icons.insights_outlined, body: LearnerProgressTab()),
        ShellTab(modules: ['learner_timetable'], label: 'Timetable', icon: Icons.calendar_month_outlined, body: TimetableList()),
        ShellTab(modules: ['learner_messages'], label: 'Messages', icon: Icons.chat_bubble_outline, body: ChatInboxScreen(forLearner: true)),
      ],
    );
  }
}
