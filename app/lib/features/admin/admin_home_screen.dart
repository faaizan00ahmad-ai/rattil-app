import 'package:material_ui/material_ui.dart';

import '../../shared/role_shell.dart';

class AdminHomeScreen extends StatelessWidget {
  const AdminHomeScreen({super.key});

  @override
  Widget build(BuildContext context) => const RoleShell(
        title: 'Admin',
        tabs: [
          ShellTab(label: 'Dashboard', icon: Icons.dashboard_outlined, body: ComingSoon('Learners, classes today, revenue, capacity')),
          ShellTab(label: 'Staff', icon: Icons.badge_outlined, body: ComingSoon('Staff and teams')),
          ShellTab(label: 'Finance', icon: Icons.account_balance_outlined, body: ComingSoon('Payments and payroll')),
          ShellTab(label: 'Settings', icon: Icons.settings_outlined, body: ComingSoon('Prices, class rules, reminders')),
        ],
      );
}
