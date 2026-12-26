import 'package:clock/clock.dart' as package_clock;
import 'package:flutter_test/flutter_test.dart';
import 'package:rattil/core/clock.dart';
import 'package:rattil/data/demo_attendance.dart';
import 'package:rattil/data/qc_repository.dart';
import 'package:rattil/data/reports_repository.dart';

/// B-278 (R4-5): the demo refuses what the server refuses: marking a class
/// more than 15 minutes before it starts, and submitting a month before it
/// has ended. Every test sets a fixed clock, so nothing depends on the time
/// of day.
void main() {
  package_clock.Clock? saved;
  setUp(() {
    saved = debugClockOverride;
    DemoReportsRepository.resetForTests();
    DemoQcRepository.resetForTests();
    DemoAttendanceMonths.resetForTests();
  });
  tearDown(() {
    debugSetClock(saved);
    DemoReportsRepository.resetForTests();
    DemoQcRepository.resetForTests();
    DemoAttendanceMonths.resetForTests();
  });
  void at(DateTime utc) => debugSetClock(package_clock.Clock.fixed(utc));

  test('demo refuses marking a class more than 15 minutes ahead', () async {
    // Mon 21 Dec 2026, 12:00 UTC: Maryam's class today starts in an hour,
    // Yusuf's in 5 minutes.
    at(DateTime.utc(2026, 12, 21, 12));
    final repo = DemoReportsRepository();
    final maryam = await repo.get('today-Maryam');
    expect(maryam.startsAt.difference(clock.now().toUtc()), const Duration(hours: 1));
    await expectLater(
      repo.recordAttendance('today-Maryam', 'student', 'present'),
      throwsA(isA<StateError>().having((e) => e.message, 'message', 'Mark attendance once the class starts.')),
    );
    await expectLater(
      repo.markAttendance('today-Maryam', 'teacher', 'present'),
      throwsA(isA<StateError>().having((e) => e.message, 'message', 'Mark attendance once the class starts.')),
    );
    expect((await repo.get('today-Maryam')).studentMark, isNull);

    // From 15 minutes before the start it works as before.
    await repo.recordAttendance('today-Yusuf', 'student', 'present');
    expect((await repo.get('today-Yusuf')).studentMark, 'present');
    at(DateTime.utc(2026, 12, 21, 12, 45));
    await repo.recordAttendance('today-Maryam', 'student', 'present');
    expect((await repo.get('today-Maryam')).studentMark, 'present');
  });

  test('demo refuses submitting the current month', () async {
    at(DateTime.utc(2026, 12, 21, 12));
    final qc = DemoQcRepository();
    await expectLater(
      qc.submitMonth('tm1', DateTime.utc(2026, 12)),
      throwsA(isA<StateError>().having((e) => e.message, 'message', 'This month can be submitted from 1 January.')),
    );
    await expectLater(
      qc.submitMonth('tm1', DateTime.utc(2027, 1)),
      throwsA(isA<StateError>().having((e) => e.message, 'message', 'This month can be submitted from 1 February.')),
    );
    expect(DemoAttendanceMonths.submittedAt(DateTime.utc(2026, 12), teamId: 'tm1'), isNull);
  });

  test('demo still submits last month when it is all marked', () async {
    at(DateTime.utc(2026, 12, 21, 12));
    final qc = DemoQcRepository();
    final reports = DemoReportsRepository();
    final november = DateTime.utc(2026, 11);
    for (final r in DemoReportsRepository.everyoneInMonth(november)) {
      if (DemoAttendanceMonths.teamOfLearner(r.studentName) == 'tm1') {
        await reports.recordAttendance(r.sessionId, 'student', 'present');
      }
    }
    final sheet = (await qc.monthStatus(november)).single;
    expect(sheet.classes, greaterThan(0));
    expect(sheet.unmarked, 0);
    await qc.submitMonth('tm1', november);
    expect(DemoAttendanceMonths.submittedAt(november, teamId: 'tm1'), isNotNull);
  });
}
