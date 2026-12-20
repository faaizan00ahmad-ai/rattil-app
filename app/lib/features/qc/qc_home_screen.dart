import 'package:material_ui/material_ui.dart';

import '../../shared/role_shell.dart';
import '../../shared/timetable_list.dart';
import '../../shared/today_classes_list.dart';

class QcHomeScreen extends StatelessWidget {
  const QcHomeScreen({super.key});

  @override
  Widget build(BuildContext context) => const RoleShell(
        title: 'QC',
        tabs: [
          ShellTab(label: 'Today', icon: Icons.today, body: TodayClassesList(actionLabel: 'Join', onAction: showVideoComingSoon)),
          ShellTab(label: 'Timetable', icon: Icons.calendar_month_outlined, body: TimetableList()),
          ShellTab(label: 'Reports', icon: Icons.fact_check_outlined, body: ComingSoon('Attendance and daily reports')),
          ShellTab(label: 'Complaints', icon: Icons.report_outlined, body: ComingSoon('Complaints inbox')),
          ShellTab(label: 'Messages', icon: Icons.chat_bubble_outline, body: ComingSoon('Chat with parents')),
        ],
      );
}
