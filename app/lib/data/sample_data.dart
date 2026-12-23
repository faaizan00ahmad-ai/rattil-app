import 'package:rattil/core/clock.dart';
import '../core/demo_people.dart';
import '../core/shift.dart';
import 'class_item.dart';

/// Both demo families live in the UK (the staff see their time, B-124).
const demoHomeZone = 'Europe/London';

/// Sample data for demo mode (no backend configured). Team Amina teaches the
/// Khan family; Team Bilal teaches Ibrahim Rahman (his brother Zaid is still
/// waiting for a team). Each demo person sees their own team's classes.
class SampleData {
  static const _amina = [
    ('Aisha', 'Noorani Qaida', 16, 0, 30),
    ('Yusuf', 'Nazra', 16, 45, 30),
    ('Maryam', 'Tajweed', 17, 30, 45),
  ];
  static const _bilal = [
    ('Ibrahim', 'Nazra', 15, 15, 30),
  ];

  /// A new family (B-241) has no team, so no classes yet.
  static List<(String, String, int, int, int)> get _learners =>
      DemoWorld.isNewFamily ? const [] : (DemoWorld.isBilal ? _bilal : _amina);

  /// Team Bilal teaches Ibrahim; Team Amina the Khan children.
  static bool isBilalLearner(String name) => _bilal.any((l) => l.$1 == name);

  /// Each team's daily class times (local hour, minute, length), for the
  /// makeup slots the Coordinator can book (B-173).
  static List<(int, int, int)> get teamTimesAmina => [for (final l in _amina) (l.$3, l.$4, l.$5)];
  static List<(int, int, int)> get teamTimesBilal => [for (final l in _bilal) (l.$3, l.$4, l.$5)];

  /// The demo learners the signed-in person sees.
  static List<String> get learnerNames => [for (final l in _learners) l.$1];

  /// The phone's local calendar day of [t].
  static DateTime _localDay(DateTime t) {
    final l = t.toLocal();
    return DateTime(l.year, l.month, l.day);
  }

  /// Classes starting in [from, to). Other days have weekday classes at
  /// fixed local times; today (the phone's local day) has [todayClasses],
  /// which are built around the current time.
  static List<ClassItem> classesBetween(DateTime from, DateTime to) {
    final items = <ClassItem>[];
    final f = from.toUtc(), t = to.toUtc();
    final today = _localDay(clock.now());
    for (var day = _localDay(from); day.isBefore(t); day = DateTime(day.year, day.month, day.day + 1)) {
      if (day == today) {
        items.addAll(todayClasses().where((c) => !c.startsAt.isBefore(f) && c.startsAt.isBefore(t)));
        continue;
      }
      if (day.weekday > DateTime.friday) continue;
      for (final (name, course, h, m, minutes) in _learners) {
        final start = DateTime(day.year, day.month, day.day, h, m).toUtc();
        if (!start.isBefore(f) && start.isBefore(t)) {
          items.add(ClassItem(
            id: '$name-${start.toIso8601String()}',
            studentId: 'demo-$name',
            studentName: name,
            course: course,
            startsAt: start,
            endsAt: start.add(Duration(minutes: minutes)),
            status: 'scheduled',
            homeZone: demoHomeZone,
          ));
        }
      }
    }
    return items..sort((a, b) => a.startsAt.compareTo(b.startsAt));
  }

  /// Minutes from "now" (rounded down to 5 minutes) to the start of each
  /// learner's class today: the first learner's class is under way and can be
  /// joined, the second opens within 10 minutes, the third is later. So the
  /// demo works the same at any time of day.
  static const _todayOffsets = {'Aisha': -5, 'Yusuf': 5, 'Maryam': 60, 'Ibrahim': -5};

  /// Latest start (minutes after local midnight) of each class, so today's
  /// classes stay on today's date late in the evening.
  static const _latestStart = {'Aisha': 23 * 60 + 50, 'Yusuf': 23 * 60 + 58, 'Maryam': 23 * 60 + 59, 'Ibrahim': 23 * 60 + 50};

  /// Today's classes (every day in demo mode, weekend included), built
  /// relative to the clock, all starting on the phone's local today. With
  /// [everyone], both teams' (the office's view).
  static List<ClassItem> todayClasses({bool everyone = false}) {
    final now = clock.now();
    final ms = now.millisecondsSinceEpoch;
    final base = DateTime.fromMillisecondsSinceEpoch(ms - ms % 300000, isUtc: true);
    final midnight = _localDay(now).toUtc();
    DateTime startOf(String name) {
      var start = base.add(Duration(minutes: _todayOffsets[name] ?? 0));
      final latest = midnight.add(Duration(minutes: _latestStart[name] ?? 0));
      if (start.isAfter(latest)) start = latest;
      return start.isBefore(midnight) ? midnight : start;
    }

    return [
      for (final (name, course, _, _, minutes) in everyone ? [..._amina, ..._bilal] : _learners)
        ClassItem(
          id: 'today-$name',
          studentId: 'demo-$name',
          studentName: name,
          course: course,
          startsAt: startOf(name),
          endsAt: startOf(name).add(Duration(minutes: minutes)),
          // Maryam is new: today's class is her placement assessment.
          status: name == 'Maryam' ? 'assessment' : 'scheduled',
          homeZone: demoHomeZone,
        ),
    ];
  }

  /// The staff's shift (B-122): today's classes (same ids and times), kept
  /// inside the shift so they stay on "Tonight" after midnight.
  static List<ClassItem> shiftClasses(StaffShift shift) {
    final latest = shift.start.add(const Duration(hours: 23, minutes: 50));
    return [
      for (final c in todayClasses())
        if (c.startsAt.isBefore(shift.start) || c.startsAt.isAfter(latest))
          ClassItem(
            id: c.id,
            studentId: c.studentId,
            studentName: c.studentName,
            course: c.course,
            startsAt: c.startsAt.isBefore(shift.start) ? shift.start : latest,
            endsAt: (c.startsAt.isBefore(shift.start) ? shift.start : latest).add(c.endsAt.difference(c.startsAt)),
            status: c.status,
            homeZone: c.homeZone,
          )
        else
          c,
    ]..sort((a, b) => a.startsAt.compareTo(b.startsAt));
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

  /// Weekday classes from the first of last month (at least the last 35
  /// days; not today), for reports, the attendance sheet and payroll, so last
  /// month's sheet and payslip are whole (B-242).
  static List<ClassItem> recentClasses({bool everyone = false}) {
    final today = _localDay(clock.now());
    final items = <ClassItem>[];
    final from = (today.difference(DateTime(today.year, today.month - 1)).inHours / 24).round();
    for (var back = from < 35 ? 35 : from; back >= 1; back--) {
      final day = DateTime(today.year, today.month, today.day - back);
      if (day.weekday > DateTime.friday) continue;
      for (final (name, course, h, m, minutes) in everyone ? [..._amina, ..._bilal] : _learners) {
        if (name == 'Maryam') continue; // Maryam starts today.
        final start = DateTime(day.year, day.month, day.day, h, m).toUtc();
        items.add(ClassItem(
          id: pastId(name, day),
          studentId: 'demo-$name',
          studentName: name,
          course: course,
          startsAt: start,
          endsAt: start.add(Duration(minutes: minutes)),
          status: 'done',
          homeZone: demoHomeZone,
        ));
      }
    }
    return items;
  }
}
