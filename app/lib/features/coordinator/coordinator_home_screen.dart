import 'package:material_ui/material_ui.dart';

import '../../shared/role_shell.dart';
import 'allotment_screen.dart';
import 'requests_screen.dart';

class CoordinatorHomeScreen extends StatelessWidget {
  const CoordinatorHomeScreen({super.key});

  @override
  Widget build(BuildContext context) => const RoleShell(
        title: 'Coordinator',
        tabs: [
          ShellTab(label: 'Allotment', icon: Icons.assignment_ind_outlined, body: AllotmentQueueScreen()),
          ShellTab(label: 'Slots', icon: Icons.grid_view, body: ComingSoon('Slot board: teams × shifts × slots')),
          ShellTab(label: 'Requests', icon: Icons.swap_horiz, body: CoordinatorRequestsScreen()),
          ShellTab(label: 'Overdue', icon: Icons.warning_amber_outlined, body: ComingSoon('Overdue payments')),
        ],
      );
}
