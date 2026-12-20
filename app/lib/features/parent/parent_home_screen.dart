import 'package:material_ui/material_ui.dart';

import '../../shared/reports_list.dart';
import '../../shared/role_shell.dart';
import '../../shared/timetable_list.dart';
import '../../shared/today_classes_list.dart';

class ParentHomeScreen extends StatelessWidget {
  const ParentHomeScreen({super.key});

  @override
  Widget build(BuildContext context) => const RoleShell(
        title: 'Rattil',
        tabs: [
          ShellTab(label: 'Today', icon: Icons.today, body: TodayClassesList(actionLabel: 'Join', onAction: showVideoComingSoon)),
          ShellTab(label: 'Timetable', icon: Icons.calendar_month_outlined, body: TimetableList()),
          ShellTab(label: 'Reports', icon: Icons.description_outlined, body: ReportsList(forParent: true)),
          ShellTab(label: 'Messages', icon: Icons.chat_bubble_outline, body: ComingSoon('Chat with Teacher and QC')),
          ShellTab(label: 'Account', icon: Icons.person_outline, body: ComingSoon('Learners, billing and class times')),
        ],
      );
}
