import 'package:material_ui/material_ui.dart';

import '../../shared/role_shell.dart';
import 'admin_screens.dart';

class AdminHomeScreen extends StatelessWidget {
  const AdminHomeScreen({super.key});

  @override
  Widget build(BuildContext context) => const RoleShell(
        title: 'Admin',
        tabs: [
          ShellTab(label: 'Dashboard', icon: Icons.dashboard_outlined, body: AdminDashboardScreen()),
          ShellTab(label: 'Staff', icon: Icons.badge_outlined, body: StaffScreen()),
          ShellTab(label: 'Payroll', icon: Icons.account_balance_outlined, body: FinanceScreen()),
          ShellTab(label: 'Settings', icon: Icons.settings_outlined, body: SettingsScreen()),
        ],
      );
}
