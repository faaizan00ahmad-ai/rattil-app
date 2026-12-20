import 'package:material_ui/material_ui.dart';

import '../../shared/role_shell.dart';
import '../../shared/timetable_list.dart';
import '../../shared/today_classes_list.dart';

class TeacherHomeScreen extends StatelessWidget {
  const TeacherHomeScreen({super.key});

  @override
  Widget build(BuildContext context) => const RoleShell(
        title: 'Teacher',
        tabs: [
          ShellTab(label: 'Today', icon: Icons.today, body: TodayClassesList(actionLabel: 'Start', onAction: showVideoComingSoon)),
          ShellTab(label: 'Timetable', icon: Icons.calendar_month_outlined, body: TimetableList()),
          ShellTab(label: 'Students', icon: Icons.groups_outlined, body: ComingSoon('My students and lesson logs')),
          ShellTab(label: 'Messages', icon: Icons.chat_bubble_outline, body: ComingSoon('Chat with parents')),
          ShellTab(label: 'Payroll', icon: Icons.payments_outlined, body: ComingSoon('My payroll')),
        ],
      );
}
