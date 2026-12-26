import 'package:clock/clock.dart' as package_clock;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/core/clock.dart';
import 'package:rattil/core/demo_people.dart';
import 'package:rattil/core/formats.dart';
import 'package:rattil/core/roles.dart';
import 'package:rattil/core/session.dart';
import 'package:rattil/core/theme.dart';
import 'package:rattil/data/demo_attendance.dart';
import 'package:rattil/data/qc_repository.dart';
import 'package:rattil/data/reports_repository.dart';
import 'package:rattil/features/qc/team_attendance_screen.dart';

/// R4-6 (B-279): the Admin opens one team's attendance sheet at a time, the
/// QC sees no Submit before the month ends, and the learner table fits a
/// small phone. Every test sets a fixed clock (Tue 22 Dec 2026, 19:00 UTC;
/// the demo's classes today are built around it), so nothing depends on the
/// time of day.
void main() {
  package_clock.Clock? saved;
  setUp(() {
    saved = debugClockOverride;
    DemoReportsRepository.resetForTests();
    DemoQcRepository.resetForTests();
    DemoAttendanceMonths.resetForTests();
    debugSetClock(package_clock.Clock.fixed(DateTime.utc(2026, 12, 22, 19)));
  });
  tearDown(() {
    debugSetClock(saved);
    DemoWorld.useId(null);
    DemoReportsRepository.resetForTests();
    DemoQcRepository.resetForTests();
    DemoAttendanceMonths.resetForTests();
  });

  Future<void> pump(WidgetTester tester, {required bool admin, Size size = const Size(360, 780), double textScale = 1}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final user = admin
        ? const AppUser(id: 'demo-admin', name: 'Admin', role: AppRole.admin, demo: true)
        : const AppUser(id: 'demo-qc', name: 'Sana', role: AppRole.qc, demo: true);
    await tester.pumpWidget(ProviderScope(
      overrides: [initialUserProvider.overrideWithValue(user)],
      child: MaterialApp(
        theme: RattilTheme.light(),
        home: admin
            ? Builder(
                builder: (context) => Scaffold(
                      body: Center(
                          child: TextButton(
                              onPressed: () => TeamAttendanceScreen.openForAdmin(context), child: const Text('Open sheets'))),
                    ))
            : const Scaffold(body: TeamAttendanceScreen()),
      ),
    ));
    await tester.pumpAndSettle();
    if (admin) {
      await tester.tap(find.text('Open sheets'));
      await tester.pumpAndSettle();
    }
  }

  /// Every class of the QC's team that has started this month is marked.
  Future<void> markAll() async {
    final repo = DemoReportsRepository();
    final now = clock.now().toUtc();
    for (final r in await repo.month(DateTime.utc(2026, 12))) {
      if (r.studentMark == null && r.startsAt.isBefore(now)) await repo.recordAttendance(r.sessionId, 'student', 'present');
    }
  }

  testWidgets('the Admin sees one sheet per team', (tester) async {
    await pump(tester, admin: true);
    // The first page lists the teams, with no sheet below them.
    expect(find.text('Attendance sheets'), findsOneWidget);
    expect(find.text('Team Amina'), findsOneWidget);
    expect(find.text('Team Bilal'), findsOneWidget);
    expect(find.text('Learners'), findsNothing);
    expect(find.text('Quran Teacher'), findsNothing);

    await tester.tap(find.text('Team Amina'));
    await tester.pumpAndSettle();
    expect(find.text('Team Amina · December 2026'), findsOneWidget);
    final table = find.byKey(const ValueKey('learners-table'));
    for (final name in ['Aisha', 'Yusuf']) {
      expect(find.descendant(of: table, matching: find.text(name)), findsOneWidget);
    }
    expect(find.text('Ibrahim'), findsNothing);
    expect(find.text('Ustadha Amina'), findsOneWidget);

    // The month arrows move the heading.
    await tester.tap(find.byTooltip('Previous month'));
    await tester.pumpAndSettle();
    expect(find.text('Team Amina · November 2026'), findsOneWidget);

    // Back on the list, Team Bilal's sheet holds only Ibrahim.
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Team Bilal'));
    await tester.pumpAndSettle();
    expect(find.text('Team Bilal · December 2026'), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('learners-table')), matching: find.text('Ibrahim')), findsOneWidget);
    expect(find.text('Aisha'), findsNothing);
    expect(find.text('Ustadh Bilal'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('month(teamId:) holds only that team\'s classes', () async {
    DemoWorld.useId('demo-admin');
    final repo = DemoReportsRepository();
    final bilal = await repo.month(DateTime.utc(2026, 12), teamId: 'tm2');
    final amina = await repo.month(DateTime.utc(2026, 12), teamId: 'tm1');
    expect(bilal, isNotEmpty);
    expect(amina, isNotEmpty);
    expect(bilal.every((r) => r.teamId == 'tm2' && r.studentName == 'Ibrahim'), isTrue);
    expect(amina.every((r) => r.teamId == 'tm1' && r.studentName != 'Ibrahim'), isTrue);
    expect(ClassReport.fromJson({'session_id': 's', 'starts_at': '2026-12-22T18:00:00Z', 'student_name': 'A', 'course': 'nazra', 'team_id': 't9'}).teamId, 't9');
    expect(ClassReport.fromJson({'session_id': 's', 'starts_at': '2026-12-22T18:00:00Z', 'student_name': 'A', 'course': 'nazra'}).teamId, '');
  });

  testWidgets('the QC sees no Submit in the current month', (tester) async {
    await pump(tester, admin: false);
    // Classes still to mark: the button says how many, without "to submit".
    final mark = find.textContaining(RegExp(r'^Mark \d+ class(es)?$'));
    expect(mark, findsOneWidget);
    expect(find.textContaining('to submit'), findsNothing);
    expect(find.widgetWithText(FilledButton, 'Submit'), findsNothing);

    // Everything marked: still no Submit until the month ends.
    await markAll();
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 300));
    await tester.pumpAndSettle();
    expect(find.text('Submit opens on 1 January.'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Submit'), findsNothing);
    expect(mark, findsNothing);

    // Last month submits as before.
    await tester.tap(find.byTooltip('Previous month'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(FilledButton, 'Submit'), findsOneWidget);
    expect(find.textContaining('Submit opens'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final (size, scale) in [(const Size(360, 780), 1.0), (const Size(320, 640), 1.3)]) {
    testWidgets('the learner table fits a ${size.width.toInt()} px phone at ${scale}x text', (tester) async {
      await pump(tester, admin: false, size: size, textScale: scale);
      final table = find.byKey(const ValueKey('learners-table'));
      expect(table, findsOneWidget);
      expect(find.byType(SingleChildScrollView), findsNothing, reason: 'no sideways scroll');
      for (final h in ['Learner', 'Classes', 'Present', 'Late', 'Absent']) {
        final cell = find.descendant(of: table, matching: find.text(h));
        expect(cell, findsOneWidget);
        final r = tester.getRect(cell);
        expect(r.right, lessThanOrEqualTo(size.width - pageGutter), reason: '$h is not cut');
      }
      expect(find.text('Excused'), findsNothing);
      expect(find.text('Avg late'), findsNothing);
      // The rest of the row is a line under the name, only what is not zero.
      final details = find.descendant(of: table, matching: find.textContaining(RegExp(r'^(Excused|Not marked|Avg late) ')));
      expect(details, findsWidgets);
      expect(find.descendant(of: table, matching: find.textContaining(RegExp(r'(Excused|Not marked) 0\b'))), findsNothing);
      expect(find.descendant(of: table, matching: find.textContaining('Not marked')), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('class rows name both marks', (tester) async {
    // B-406: noon on Tue 22 Dec in the phone's own time zone, so "today" is
    // the same day in UTC, Pakistan and London (19:00 UTC is already
    // midnight in Pakistan, where Aisha's class would not have started).
    debugSetClock(package_clock.Clock.fixed(DateTime(2026, 12, 22, 12)));
    // Aisha's class today started 5 minutes ago; the QC marks the learner only.
    final repo = DemoReportsRepository();
    await repo.recordAttendance('today-Aisha', 'student', 'present');
    final aisha = (await repo.month(DateTime.utc(2026, 12))).singleWhere((r) => r.sessionId == 'today-Aisha');
    expect(aisha.startsAt.isBefore(clock.now().toUtc()), isTrue);
    await pump(tester, admin: false);
    final first = find.textContaining('Learner: Present · Teacher: not marked');
    await tester.scrollUntilVisible(first, 300, scrollable: find.byType(Scrollable).first);
    expect(first, findsWidgets);
    // Its time and day heading come from the same clock and formatters as the screen.
    final row = find.ancestor(of: first.first, matching: find.byType(ListTile));
    expect(find.descendant(of: row, matching: find.text(timeFormat.format(aisha.startsAt.toLocal()))), findsOneWidget);
    expect(find.text(dayFormat.format(aisha.startsAt.toLocal())), findsOneWidget);
    expect(find.textContaining(RegExp(r'Teacher: -|: -$')), findsNothing);
    // The list is built as it scrolls: fewer class rows than classes.
    final total = (await repo.month(DateTime.utc(2026, 12))).where((r) => r.startsAt.isBefore(clock.now().toUtc())).length;
    final built = find.textContaining(RegExp(r'^Learner: ')).evaluate().length;
    expect(built, lessThan(total));
    expect(find.byType(SliverList), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
