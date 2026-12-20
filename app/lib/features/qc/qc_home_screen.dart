import 'package:material_ui/material_ui.dart';

import '../../shared/chat_screens.dart';
import '../../shared/complaints_screen.dart';
import '../../shared/reports_list.dart';
import '../../shared/role_shell.dart';
import '../../shared/timetable_list.dart';
import 'qc_today_screen.dart';
import 'team_attendance_screen.dart';

/// The QC runs each class day: starts classes on Google Meet, marks
/// attendance (as the team's HR), scores assessments, sends daily and weekly
/// reports, and handles complaints first.
class QcHomeScreen extends StatelessWidget {
  const QcHomeScreen({super.key});

  @override
  Widget build(BuildContext context) => const RoleShell(
        title: 'QC',
        tabs: [
          ShellTab(label: 'Today', icon: Icons.today, body: QcTodayScreen()),
          ShellTab(label: 'Timetable', icon: Icons.calendar_month_outlined, body: TimetableList()),
          ShellTab(label: 'Reports', icon: Icons.fact_check_outlined, body: ReportsList(forParent: false)),
          ShellTab(label: 'Team', icon: Icons.groups_outlined, body: TeamAttendanceScreen()),
          ShellTab(label: 'Complaints', icon: Icons.report_outlined, body: ComplaintsScreen()),
          ShellTab(label: 'Messages', icon: Icons.chat_bubble_outline, body: ChatInboxScreen()),
        ],
      );
}
