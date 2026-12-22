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
          ShellTab(modules: ['coord_classes'], label: 'Classes', icon: Icons.video_call_outlined, body: ClassMonitorScreen()),
          ShellTab(modules: ['coord_qcs'], label: 'QCs', icon: Icons.insights_outlined, body: QcScorecardScreen()),
          ShellTab(modules: ['coord_allotment'], label: 'Allotment', icon: Icons.assignment_ind_outlined, body: AllotmentQueueScreen()),
          ShellTab(modules: ['coord_requests'], label: 'Requests', icon: Icons.swap_horiz, body: CoordinatorRequestsScreen()),
          ShellTab(modules: ['coord_complaints'], label: 'Complaints', icon: Icons.report_outlined, body: ComplaintsScreen()),
        ],
      );
}
