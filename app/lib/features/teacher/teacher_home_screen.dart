import 'package:material_ui/material_ui.dart';

import '../../shared/chat_screens.dart';
import '../../shared/my_pay_screen.dart';
import '../../shared/role_shell.dart';
import '../../shared/timetable_list.dart';
import 'teacher_today_screen.dart';
import 'students_screen.dart';

/// The Quran Teacher: accept, join and teach each class, write remarks, see
/// their learners, chat with families and learners, and see their pay (from
/// the Admin's payroll).
class TeacherHomeScreen extends StatelessWidget {
  const TeacherHomeScreen({super.key});

  @override
  Widget build(BuildContext context) => const RoleShell(
        title: 'Teacher',
        tabs: [
          ShellTab(modules: ['teacher_today'], label: 'Today', icon: Icons.today, body: TeacherTodayScreen()),
          ShellTab(modules: ['teacher_timetable'], label: 'Timetable', icon: Icons.calendar_month_outlined, body: TimetableList()),
          ShellTab(modules: ['teacher_students'], label: 'Students', icon: Icons.groups_outlined, body: StudentsScreen()),
          ShellTab(modules: ['teacher_messages'], label: 'Messages', icon: Icons.chat_bubble_outline, body: ChatInboxScreen()),
          ShellTab(modules: ['teacher_pay'], label: 'Pay', icon: Icons.payments_outlined, body: MyPayScreen()),
        ],
      );
}
