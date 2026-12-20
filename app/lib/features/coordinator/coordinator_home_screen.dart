import 'package:material_ui/material_ui.dart';

import '../../shared/complaints_screen.dart';
import '../../shared/role_shell.dart';
import '../office/oversight_screens.dart';
import 'allotment_screen.dart';
import 'requests_screen.dart';

/// The Coordinator keeps the QCs on track day to day: watches classes,
/// reminds QCs, places new learners, and handles requests and complaints
/// the QC could not settle.
class CoordinatorHomeScreen extends StatelessWidget {
  const CoordinatorHomeScreen({super.key});

  @override
  Widget build(BuildContext context) => const RoleShell(
        title: 'Coordinator',
        tabs: [
          ShellTab(label: 'Classes', icon: Icons.video_call_outlined, body: ClassMonitorScreen()),
          ShellTab(label: 'QCs', icon: Icons.insights_outlined, body: QcScorecardScreen()),
          ShellTab(label: 'Allotment', icon: Icons.assignment_ind_outlined, body: AllotmentQueueScreen()),
          ShellTab(label: 'Requests', icon: Icons.swap_horiz, body: CoordinatorRequestsScreen()),
          ShellTab(label: 'Complaints', icon: Icons.report_outlined, body: ComplaintsScreen()),
        ],
      );
}
