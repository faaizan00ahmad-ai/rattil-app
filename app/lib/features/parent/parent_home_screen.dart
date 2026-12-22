import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/learner_focus.dart';
import '../../data/account_repository.dart';
import '../../data/modules_repository.dart';
import '../../shared/chat_screens.dart';
import '../../shared/join_class.dart';
import '../../shared/reports_list.dart';
import '../../shared/role_shell.dart';
import '../../shared/text_dialog.dart';
import '../../shared/timetable_list.dart';
import '../../shared/today_classes_list.dart';
import 'account_screen.dart';

/// The family's app: every learner's classes, reports, messages and billing
/// in one place. "Learner view" opens one child's own app on this phone.
class ParentHomeScreen extends ConsumerWidget {
  const ParentHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => RoleShell(
        title: 'Rattil',
        actions: [
          if (ref.watch(moduleAccessProvider).on('parent_learner_view'))
            IconButton(
              tooltip: 'Learner view',
              icon: const Icon(Icons.child_care),
              onPressed: () => _chooseLearner(context, ref),
            ),
        ],
        tabs: const [
          ShellTab(
              modules: ['parent_today'],
              label: 'Today',
              icon: Icons.today,
              body: TodayClassesList(actionLabel: 'Join class', onAction: joinClass, empty: ParentTodayEmpty())),
          ShellTab(modules: ['parent_timetable'], label: 'Timetable', icon: Icons.calendar_month_outlined, body: TimetableList()),
          ShellTab(modules: ['parent_reports'], label: 'Reports', icon: Icons.description_outlined, body: ReportsList(forParent: true)),
          ShellTab(modules: ['parent_messages'], label: 'Messages', icon: Icons.chat_bubble_outline, body: ChatInboxScreen()),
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

/// Today with no classes: a family whose learners are all still waiting
/// for a team is told so (B-241), not just "No classes today".
class ParentTodayEmpty extends ConsumerWidget {
  const ParentTodayEmpty({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final learners = ref.watch(myLearnersProvider).value ?? const <MyLearner>[];
    final waiting = learners.isNotEmpty && learners.every((l) => !l.isActive);
    if (!waiting) return const Padding(padding: EdgeInsets.all(24), child: Text('No classes today'));
    final names = [for (final l in learners) l.fullName].join(', ');
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Icon(Icons.hourglass_empty),
              const SizedBox(width: 8),
              Expanded(child: Text('Waiting for a team', style: text.titleMedium)),
            ]),
            const SizedBox(height: 8),
            Text('A coordinator is choosing a Teacher and a QC for $names. We will tell you when your team is ready. '
                'Nothing to pay until then.'),
          ]),
        ),
      ),
    );
  }
}
