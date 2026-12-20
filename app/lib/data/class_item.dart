/// One class on a timetable, as the screens show it.
class ClassItem {
  const ClassItem({
    required this.id,
    this.studentId = '',
    required this.studentName,
    required this.course,
    required this.startsAt,
    required this.endsAt,
    required this.status,
  });

  final String id;
  final String studentId;
  final String studentName;
  final String course;
  final DateTime startsAt; // UTC
  final DateTime endsAt; // UTC
  final String status;
}
