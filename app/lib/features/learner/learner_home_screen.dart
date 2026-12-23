import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/learner_focus.dart';
import '../../core/session.dart';
import '../../data/modules_repository.dart';
import '../../shared/chat_screens.dart';
import '../../shared/home_front.dart';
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
  const LearnerHomeScreen({super.key, this.fromParent = false, this.space, this.tab});
  final bool fromParent;

  /// A deep link's space and tab (see [HomeFront]).
  final String? space;
  final String? tab;

  static const _tabs = [
    // "Today" (not "Home"): Home is the front of the app.
    ShellTab(modules: ['learner_home'], label: 'Today', icon: Icons.today, body: LearnerHomeTab()),
    ShellTab(modules: ['learner_homework'], label: 'Homework', icon: Icons.menu_book_outlined, body: HomeworkList()),
    ShellTab(modules: ['learner_progress'], label: 'Progress', icon: Icons.insights_outlined, body: LearnerProgressTab()),
    ShellTab(modules: ['learner_timetable'], label: 'Timetable', icon: Icons.calendar_month_outlined, body: TimetableList()),
    ShellTab(modules: ['learner_messages'], label: 'Messages', icon: Icons.chat_bubble_outline, body: ChatInboxScreen(forLearner: true)),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = ref.watch(focusedLearnerProvider) ?? ref.watch(sessionProvider)?.name ?? '';
    final access = ref.watch(moduleAccessProvider);
    final onExit = fromParent
        ? () {
            ref.read(learnerFocusProvider.notifier).clear();
            context.go('/parent');
          }
        : null;
    return HomeFront(
      name: name,
      initialSpace: space,
      initialTab: tab,
      ownClasses: true,
      onExit: onExit,
      exitLabel: 'Parent',
      // The parent's own notices (billing, all their children) stay in the
      // parent's app, not on the child's screen.
      showNotifications: !fromParent,
      hasClasses: _tabs.any((t) => access.any(t.modules)),
      classes: (onHome) => RoleShell(
        title: name.isEmpty ? 'My classes' : 'Assalamu alaikum, $name',
        onHome: onHome,
        onExit: onExit,
        exitLabel: 'Parent',
        showNotifications: !fromParent,
        tabs: _tabs,
      ),
    );
  }
}
