import 'package:material_ui/material_ui.dart';

import '../../shared/chat_screens.dart';
import '../../shared/complaints_screen.dart';
import '../../shared/reports_list.dart';
import '../../shared/role_shell.dart';
import '../../shared/timetable_list.dart';
import 'qc_today_screen.dart';
import 'start_class_sheet.dart';
import 'team_attendance_screen.dart';

/// The QC runs each class day: starts classes on Google Meet, marks
/// attendance (as the team's HR), scores assessments, sends daily and weekly
/// reports, and handles complaints first.
class QcHomeScreen extends StatefulWidget {
  const QcHomeScreen({super.key});

  @override
  State<QcHomeScreen> createState() => _QcHomeScreenState();
}

class _QcHomeScreenState extends State<QcHomeScreen> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Rattil may have been closed while the QC was making the Meet.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) StartClassSheet.resumePending(context);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) StartClassSheet.resumePending(context);
  }

  @override
  Widget build(BuildContext context) => const RoleShell(
        title: 'QC',
        tabs: [
          ShellTab(modules: ['qc_today'], label: 'Today', icon: Icons.today, body: QcTodayScreen()),
          ShellTab(modules: ['qc_timetable'], label: 'Timetable', icon: Icons.calendar_month_outlined, body: TimetableList()),
          ShellTab(modules: ['qc_daily_reports', 'qc_weekly_reports', 'qc_assessments'], label: 'Reports', icon: Icons.fact_check_outlined, body: ReportsList(forParent: false)),
          ShellTab(modules: ['qc_team'], label: 'Team', icon: Icons.groups_outlined, body: TeamAttendanceScreen()),
          ShellTab(modules: ['qc_complaints'], label: 'Complaints', icon: Icons.report_outlined, body: ComplaintsScreen()),
          ShellTab(modules: ['qc_messages'], label: 'Messages', icon: Icons.chat_bubble_outline, body: ChatInboxScreen()),
        ],
      );
}
