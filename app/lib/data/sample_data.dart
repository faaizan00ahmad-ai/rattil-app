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
          // Maryam is new: today's class is her placement assessment.
          status: name == 'Maryam' ? 'assessment' : 'scheduled',
        ),
    ];
  }

  /// A demo class by id (today's, upcoming or past), or null.
  static ClassItem? find(String id) {
    for (final c in todayClasses()) {
      if (c.id == id) return c;
    }
    for (final c in recentClasses()) {
      if (c.id == id) return c;
    }
    final dash = id.indexOf('-');
    final start = dash < 0 ? null : DateTime.tryParse(id.substring(dash + 1));
    if (start == null) return null;
    for (final c in classesBetween(start.subtract(const Duration(minutes: 1)), start.add(const Duration(minutes: 1)))) {
      if (c.id == id) return c;
    }
    return null;
  }

  /// Id of a past demo class.
  static String pastId(String name, DateTime day) =>
      'past-$name-${day.year}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';

  /// Weekday classes of the last 35 days (not today), for reports and the
  /// attendance sheet.
  static List<ClassItem> recentClasses() {
    final now = DateTime.now().toUtc();
    final today = DateTime.utc(now.year, now.month, now.day);
    final items = <ClassItem>[];
    for (var back = 35; back >= 1; back--) {
      final day = today.subtract(Duration(days: back));
      if (day.weekday > DateTime.friday) continue;
      for (final (name, course, h, m, minutes) in _learners) {
        if (name == 'Maryam') continue; // Maryam starts today.
        final start = day.add(Duration(hours: h, minutes: m));
        items.add(ClassItem(
          id: pastId(name, day),
          studentId: 'demo-$name',
          studentName: name,
          course: course,
          startsAt: start,
          endsAt: start.add(Duration(minutes: minutes)),
          status: 'done',
        ));
      }
    }
    return items;
  }
}
