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
    this.homeZone,
  });

  final String id;
  final String studentId;
  final String studentName;
  final String course;
  final DateTime startsAt; // UTC
  final DateTime endsAt; // UTC
  final String status;

  /// The family's home time zone (e.g. Europe/London), when known, so staff
  /// see the family's time next to their own (B-124).
  final String? homeZone;

  ClassItem withZone(String? zone) => zone == homeZone
      ? this
      : ClassItem(
          id: id,
          studentId: studentId,
          studentName: studentName,
          course: course,
          startsAt: startsAt,
          endsAt: endsAt,
          status: status,
          homeZone: zone,
        );
}
