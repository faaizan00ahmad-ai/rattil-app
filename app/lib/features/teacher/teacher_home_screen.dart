import 'package:material_ui/material_ui.dart';

import '../../shared/chat_screens.dart';
import '../../shared/my_pay_screen.dart';
import '../../shared/role_shell.dart';
import '../class_room/class_room_screen.dart';
import '../../shared/timetable_list.dart';
import '../../shared/today_classes_list.dart';
import 'lesson_log_screen.dart';
import 'students_screen.dart';

class TeacherHomeScreen extends StatelessWidget {
  const TeacherHomeScreen({super.key});

  @override
  Widget build(BuildContext context) => const RoleShell(
        title: 'Teacher',
        tabs: [
          ShellTab(label: 'Today', icon: Icons.today, body: TodayClassesList(
            actionLabel: 'Join',
            onAction: ClassRoomScreen.open,
            secondaryLabel: 'Log',
            onSecondary: LessonLogScreen.open,
          )),
          ShellTab(label: 'Timetable', icon: Icons.calendar_month_outlined, body: TimetableList()),
          ShellTab(label: 'Students', icon: Icons.groups_outlined, body: StudentsScreen()),
          ShellTab(label: 'Messages', icon: Icons.chat_bubble_outline, body: ChatInboxScreen()),
          ShellTab(label: 'Payroll', icon: Icons.payments_outlined, body: MyPayScreen()),
        ],
      );
}
