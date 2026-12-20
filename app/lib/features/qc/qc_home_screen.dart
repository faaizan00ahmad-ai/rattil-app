import 'package:material_ui/material_ui.dart';

import '../../shared/chat_screens.dart';
import '../../shared/my_pay_screen.dart';
import '../../shared/role_shell.dart';
import '../class_room/class_room_screen.dart';
import '../../shared/timetable_list.dart';
import '../../shared/reports_list.dart';
import '../../shared/request_inbox.dart';
import '../../shared/today_classes_list.dart';
import 'class_report_screen.dart';

class QcHomeScreen extends StatelessWidget {
  const QcHomeScreen({super.key});

  @override
  Widget build(BuildContext context) => const RoleShell(
        title: 'QC',
        tabs: [
          ShellTab(label: 'Today', icon: Icons.today, body: TodayClassesList(
            actionLabel: 'Join',
            onAction: ClassRoomScreen.open,
            secondaryLabel: 'Report',
            onSecondary: ClassReportScreen.open,
          )),
          ShellTab(label: 'Timetable', icon: Icons.calendar_month_outlined, body: TimetableList()),
          ShellTab(label: 'Reports', icon: Icons.fact_check_outlined, body: ReportsList(forParent: false)),
          ShellTab(label: 'Complaints', icon: Icons.report_outlined, body: RequestInbox(type: 'complaint')),
          ShellTab(label: 'Messages', icon: Icons.chat_bubble_outline, body: ChatInboxScreen()),
          ShellTab(label: 'Pay', icon: Icons.payments_outlined, body: MyPayScreen()),
        ],
      );
}
