import 'package:material_ui/material_ui.dart';

import '../../shared/role_shell.dart';
import '../office/oversight_screens.dart';
import 'admin_screens.dart';

/// The Admin runs the academy: watches every class and QC, keeps staff and
/// teams, and approves payroll from the attendance the QCs submit.
class AdminHomeScreen extends StatelessWidget {
  const AdminHomeScreen({super.key});

  @override
  Widget build(BuildContext context) => const RoleShell(
        title: 'Admin',
        tabs: [
          ShellTab(label: 'Dashboard', icon: Icons.dashboard_outlined, body: AdminDashboardScreen()),
          ShellTab(label: 'Classes', icon: Icons.video_call_outlined, body: ClassMonitorScreen()),
          ShellTab(label: 'Quality', icon: Icons.insights_outlined, body: QcScorecardScreen()),
          ShellTab(label: 'Staff', icon: Icons.badge_outlined, body: StaffScreen()),
          ShellTab(label: 'Payroll', icon: Icons.account_balance_outlined, body: FinanceScreen()),
          ShellTab(label: 'Settings', icon: Icons.settings_outlined, body: SettingsScreen()),
        ],
      );
}
