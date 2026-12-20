import 'package:material_ui/material_ui.dart';

import '../../shared/role_shell.dart';
import '../../shared/join_class.dart';
import '../../shared/today_classes_list.dart';
import '../coordinator/allotment_screen.dart';
import 'admin_screens.dart';

class AdminHomeScreen extends StatelessWidget {
  const AdminHomeScreen({super.key});

  @override
  Widget build(BuildContext context) => const RoleShell(
        title: 'Admin',
        tabs: [
          ShellTab(label: 'Dashboard', icon: Icons.dashboard_outlined, body: AdminDashboardScreen()),
          ShellTab(label: 'Classes', icon: Icons.video_call_outlined, body: TodayClassesList(actionLabel: 'Join class', onAction: joinClass)),
          ShellTab(label: 'Allotment', icon: Icons.assignment_ind_outlined, body: AllotmentQueueScreen()),
          ShellTab(label: 'Staff', icon: Icons.badge_outlined, body: StaffScreen()),
          ShellTab(label: 'Payroll', icon: Icons.account_balance_outlined, body: FinanceScreen()),
          ShellTab(label: 'Settings', icon: Icons.settings_outlined, body: SettingsScreen()),
        ],
      );
}
