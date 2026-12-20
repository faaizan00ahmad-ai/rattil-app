import 'class_item.dart';

/// Sample data for demo mode (no backend configured).
class SampleData {
  static const _learners = [
    ('Aisha', 'Noorani Qaida', 16, 0, 30),
    ('Yusuf', 'Nazra', 16, 45, 30),
    ('Maryam', 'Tajweed', 17, 30, 45),
  ];

  /// Weekday classes for the sample learners, at fixed UTC times.
  static List<ClassItem> classesBetween(DateTime from, DateTime to) {
    final items = <ClassItem>[];
    var day = DateTime.utc(from.toUtc().year, from.toUtc().month, from.toUtc().day);
    var first = true;
    while (day.isBefore(to.toUtc())) {
      if (day.weekday <= DateTime.friday) {
        for (final (name, course, h, m, minutes) in _learners) {
          final start = day.add(Duration(hours: h, minutes: m));
          if (!start.isBefore(from.toUtc()) && start.isBefore(to.toUtc())) {
            items.add(ClassItem(
              id: '$name-${start.toIso8601String()}',
              studentId: 'demo-$name',
          studentName: name,
              course: course,
              startsAt: start,
              endsAt: start.add(Duration(minutes: minutes)),
              status: first && name == 'Maryam' ? 'assessment' : 'scheduled',
            ));
          }
        }
        first = false;
      }
      day = day.add(const Duration(days: 1));
    }
    return items;
  }

  static List<ClassItem> todayClasses() {
    final now = DateTime.now().toUtc();
    final day = DateTime.utc(now.year, now.month, now.day);
    // Show the sample classes every day in demo mode, weekend included.
    return [
      for (final (name, course, h, m, minutes) in _learners)
        ClassItem(
          id: 'today-$name',
          studentId: 'demo-$name',
          studentName: name,
          course: course,
          startsAt: day.add(Duration(hours: h, minutes: m)),
          endsAt: day.add(Duration(hours: h, minutes: m + minutes)),
          status: 'scheduled',
        ),
    ];
  }
}
