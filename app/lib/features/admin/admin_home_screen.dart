import 'package:material_ui/material_ui.dart';

import '../../shared/role_shell.dart';
import '../office/oversight_screens.dart';
import 'admin_screens.dart';

/// The Admin runs the academy: watches every class and QC, keeps staff and
/// teams, and approves payroll from the attendance the QCs submit.
///
/// B-104: five tabs at most; Settings opens from the profile menu. B-185:
/// the scorecard tab is "QCs", as for the Coordinator.
class AdminHomeScreen extends StatelessWidget {
  const AdminHomeScreen({super.key});

  static const settingsEntry = ProfileMenuEntry(label: 'Settings', icon: Icons.settings_outlined, onTap: AdminSettingsPage.open);

  @override
  Widget build(BuildContext context) => const RoleShell(
        title: 'Admin',
        menu: [settingsEntry],
        tabs: [
          ShellTab(label: 'Overview', icon: Icons.dashboard_outlined, body: AdminDashboardScreen()),
          ShellTab(label: 'Classes', icon: Icons.video_call_outlined, body: ClassMonitorScreen()),
          ShellTab(label: 'QCs', icon: Icons.insights_outlined, body: QcScorecardScreen()),
          ShellTab(label: 'Staff', icon: Icons.badge_outlined, body: StaffScreen()),
          ShellTab(label: 'Payroll', icon: Icons.account_balance_outlined, body: FinanceScreen()),
        ],
      );
}
