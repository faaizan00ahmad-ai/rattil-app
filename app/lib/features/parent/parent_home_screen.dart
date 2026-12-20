import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/learner_focus.dart';
import '../../data/account_repository.dart';
import '../../shared/chat_screens.dart';
import '../../shared/reports_list.dart';
import '../../shared/role_shell.dart';
import '../../shared/text_dialog.dart';
import '../../shared/timetable_list.dart';
import '../../shared/today_classes_list.dart';
import '../class_room/class_room_screen.dart';
import 'account_screen.dart';

/// The family's app: every learner's classes, reports, messages and billing
/// in one place. "Learner view" opens one child's own app on this phone.
class ParentHomeScreen extends ConsumerWidget {
  const ParentHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => RoleShell(
        title: 'Rattil',
        actions: [
          IconButton(
            tooltip: 'Learner view',
            icon: const Icon(Icons.child_care),
            onPressed: () => _chooseLearner(context, ref),
          ),
        ],
        tabs: const [
          ShellTab(label: 'Today', icon: Icons.today, body: TodayClassesList(actionLabel: 'Join', onAction: ClassRoomScreen.open)),
          ShellTab(label: 'Timetable', icon: Icons.calendar_month_outlined, body: TimetableList()),
          ShellTab(label: 'Reports', icon: Icons.description_outlined, body: ReportsList(forParent: true)),
          ShellTab(label: 'Messages', icon: Icons.chat_bubble_outline, body: ChatInboxScreen()),
          ShellTab(label: 'Account', icon: Icons.person_outline, body: AccountScreen()),
        ],
      );

  Future<void> _chooseLearner(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final learners = await ref.read(myLearnersProvider.future);
    if (!context.mounted) return;
    if (learners.isEmpty) {
      showMessage(messenger, 'Add a learner first.');
      return;
    }
    final name = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const ListTile(title: Text('Who is learning now?'), subtitle: Text('Opens their own screen: class, homework, lessons')),
          for (final l in learners)
            ListTile(
              leading: CircleAvatar(child: Text(l.fullName.isEmpty ? '?' : l.fullName[0])),
              title: Text(l.fullName),
              onTap: () => Navigator.pop(c, l.fullName),
            ),
        ]),
      ),
    );
    if (name == null || !context.mounted) return;
    ref.read(learnerFocusProvider.notifier).show(name);
    context.go('/parent/learner');
  }
}
