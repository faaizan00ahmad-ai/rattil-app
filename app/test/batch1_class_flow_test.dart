import 'package:clock/clock.dart' as package_clock;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/core/theme.dart' show PillTone, StatusPill;
import 'package:rattil/app.dart';
import 'package:rattil/core/clock.dart';
import 'package:rattil/core/roles.dart';
import 'package:rattil/core/session.dart';
import 'package:rattil/core/shift.dart';
import 'package:rattil/core/time_zones.dart';
import 'package:rattil/data/class_flow_repository.dart';
import 'package:rattil/data/class_item.dart';
import 'package:rattil/data/classes_repository.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/data/oversight_repository.dart';
import 'package:rattil/data/reports_repository.dart';
import 'package:rattil/features/office/oversight_screens.dart';
import 'package:rattil/features/qc/qc_today_screen.dart';
import 'package:rattil/features/teacher/lesson_log_screen.dart';
import 'shell_helpers.dart';

/// Batch 1 (B-122 to B-156): the night shift, family times, Accept, the
/// waiting dialog, late starts and the report rules. Every widget test sets
/// a fixed clock, so nothing depends on the time the suite runs.
/// intl puts a narrow space before AM and PM.
String? n(String? s) => s?.replaceAll('\u202f', ' ');

void main() {
  package_clock.Clock? saved;
  setUp(() => saved = debugClockOverride);
  tearDown(() => debugSetClock(saved));
  void at(DateTime utc) => debugSetClock(package_clock.Clock.fixed(utc));

  group('B-122 the night shift', () {
    test('23:50 and 00:30 Pakistan time are the same shift, titled Tue 22 → Wed 23 Dec', () {
      final before = shiftAt(DateTime.utc(2026, 12, 22, 18, 50)); // 23:50 PKT Tue
      final after = shiftAt(DateTime.utc(2026, 12, 22, 19, 30)); // 00:30 PKT Wed
      final utcMidnight = shiftAt(DateTime.utc(2026, 12, 23, 0, 10)); // 05:10 PKT Wed
      expect(after, before);
      expect(utcMidnight, before);
      expect(before.start, DateTime.utc(2026, 12, 22, 7)); // noon PKT
      expect(before.title, 'Tonight · Tue 22 → Wed 23 Dec');
      // 11:59 PKT is still last night's shift; noon starts the next one.
      expect(shiftAt(DateTime.utc(2026, 12, 23, 6, 59)), before);
      expect(shiftAt(DateTime.utc(2026, 12, 23, 7)), isNot(before));
      expect(shiftAt(DateTime.utc(2026, 12, 23, 7)).previous, before);
    });

    test('the title names both months across a month end', () {
      expect(shiftAt(DateTime.utc(2026, 12, 31, 20)).title, 'Tonight · Thu 31 Dec → Fri 1 Jan');
    });

    test('a class at 01:00 Pakistan time belongs to the shift that started the day before', () {
      final s = shiftAt(DateTime.utc(2026, 12, 22, 18));
      expect(s.contains(DateTime.utc(2026, 12, 22, 20)), isTrue); // 01:00 PKT Wed
      expect(s.contains(DateTime.utc(2026, 12, 22, 6, 59)), isFalse); // 11:59 PKT Tue
    });
  });

  group('B-124 family times', () {
    test('Toronto and London in winter', () {
      final t = DateTime.utc(2027, 1, 12, 2, 5);
      expect(n(familyTime(t, 'America/Toronto')), '9:05 PM Toronto');
      expect(n(familyTime(t, 'Europe/London')), '2:05 AM London');
      expect(familyTime(t, 'Mars/Base'), isNull);
    });

    test('the clock-change weeks: Toronto moves on 14 March, London on 28 March', () {
      // 20 March 2027: Toronto on daylight time (UTC-4), London not yet.
      final t = DateTime.utc(2027, 3, 20, 1);
      expect(n(familyTime(t, 'America/Toronto')), '9:00 PM Toronto');
      expect(n(familyTime(t, 'Europe/London')), '1:00 AM London');
      // London moves at 01:00 UTC on the last Sunday of March.
      expect(zoneOffset('Europe/London', DateTime.utc(2027, 3, 28, 0, 59)), Duration.zero);
      expect(zoneOffset('Europe/London', DateTime.utc(2027, 3, 28, 1)), const Duration(hours: 1));
      // Toronto: 2:00 local on the second Sunday of March (7:00 UTC).
      expect(zoneOffset('America/Toronto', DateTime.utc(2027, 3, 14, 6, 59)), const Duration(hours: -5));
      expect(zoneOffset('America/Toronto', DateTime.utc(2027, 3, 14, 7)), const Duration(hours: -4));
      // And back on the first Sunday of November (6:00 UTC).
      expect(zoneOffset('America/Toronto', DateTime.utc(2027, 11, 7, 5, 59)), const Duration(hours: -4));
      expect(zoneOffset('America/Toronto', DateTime.utc(2027, 11, 7, 6)), const Duration(hours: -5));
      // Pakistan never moves.
      expect(zoneOffset('Asia/Karachi', DateTime.utc(2027, 7, 1)), pktOffset);
    });

    test('office times put the chosen zone first (B-125)', () {
      final t = DateTime.utc(2026, 12, 22, 21);
      expect(n(officeClassTime(t, 'Europe/London', first: 'family')), '9:00 PM UK · 2:00 AM PKT');
      expect(n(officeClassTime(t, 'Europe/London', first: 'pk')), '2:00 AM PKT · 9:00 PM UK');
      expect(n(officeClassTime(t, null, first: 'family')), '2:00 AM PKT');
      // The line under a staff class time, unless the family shares the phone's offset.
      final toronto = DateTime.utc(2027, 1, 12, 2, 5);
      final sameAsPhone = toronto.toLocal().timeZoneOffset == const Duration(hours: -5);
      expect(n(familyLine(toronto, 'America/Toronto')), sameAsPhone ? isNull : '9:05 PM Toronto for the family');
      expect(familyLine(toronto, null), isNull);
      expect(n(familyNowIn('Europe/London', DateTime.utc(2026, 12, 22, 21, 14))), '9:14 PM in London');
    });
  });

  group('rules', () {
    ClassItem item(DateTime start, {String status = 'scheduled'}) => ClassItem(
        id: 'x', studentId: 's', studentName: 'Aisha', course: 'Nazra',
        startsAt: start, endsAt: start.add(const Duration(minutes: 30)), status: status);

    test('B-133 the late start counts from the start time, after the setting', () {
      final s = DateTime.utc(2026, 12, 22, 21);
      expect(lateStartMinutes(item(s), started: false, now: s.add(const Duration(minutes: 4)), lateAfter: 5), isNull);
      expect(lateStartMinutes(item(s), started: false, now: s.add(const Duration(minutes: 6)), lateAfter: 5), 6);
      expect(lateStartMinutes(item(s), started: true, now: s.add(const Duration(minutes: 6)), lateAfter: 5), isNull);
    });

    test('B-122 the QC still has to mark attendance or send the report', () {
      final c = item(DateTime.utc(2026, 12, 21, 21));
      expect(qcStillToDo(c, null), isFalse);
      ClassReport r({String? mark}) =>
          ClassReport(sessionId: 'x', startsAt: c.startsAt, studentName: 'Aisha', course: 'Nazra', studentMark: mark);
      expect(qcStillToDo(c, r()), isTrue);
      expect(qcStillToDo(c, r(mark: 'present')), isTrue);
    });

    test('B-135 the last lesson line and the homework chips', () {
      final r = ClassReport(sessionId: 'x', startsAt: DateTime.utc(2026, 12, 21, 21), studentName: 'Aisha', course: 'Nazra', lesson: 'Lesson 7: joined letters', toRef: 'page 15', homework: 'Read page 15 twice');
      expect(lastTimeLine(r), 'Last time: Lesson 7: joined letters, to page 15 · Homework: Read page 15 twice');
      expect(homeworkChips, ['Revise this page', 'Read twice', 'Learn next ayahs']);
    });

    testWidgets('B-133 the monitor chip shows the minutes in the bad colour', (tester) async {
      await tester.pumpWidget(const MaterialApp(
          home: Scaffold(body: Column(children: [MonitorChip(MonitorStage.lateStart, lateMinutes: 6), MonitorChip(MonitorStage.live, lateMinutes: 6)]))));
      expect(find.text('Late start · 6 min'), findsOneWidget);
      expect(find.text('Live'), findsOneWidget);
      // B-101: the shared pill in its bad tone.
      final pill = tester.widget<StatusPill>(find.ancestor(of: find.text('Late start · 6 min'), matching: find.byType(StatusPill)));
      expect(pill.tone, PillTone.bad);
      final style = tester.widget<Text>(find.text('Late start · 6 min')).style!;
      expect(style.color, StatusPill.colorOf(PillTone.bad));
    });
  });

  group('screens on a fixed clock', () {
    // Tue 22 Dec 2026, shift noon PKT (07:00 UTC) to noon Wed.
    final aisha = ClassItem(
        id: 'today-Aisha', studentId: 'demo-Aisha', studentName: 'Aisha', course: 'Noorani Qaida',
        startsAt: DateTime.utc(2026, 12, 22, 18), endsAt: DateTime.utc(2026, 12, 22, 18, 30), // 23:00 PKT Tue
        status: 'scheduled', homeZone: 'America/Toronto');
    final yusuf = ClassItem(
        id: 'today-Yusuf', studentId: 'demo-Yusuf', studentName: 'Yusuf', course: 'Nazra',
        startsAt: DateTime.utc(2026, 12, 22, 20), endsAt: DateTime.utc(2026, 12, 22, 20, 30), // 01:00 PKT Wed
        status: 'scheduled', homeZone: 'America/Toronto');
    final all = [aisha, yusuf];

    Future<void> start(WidgetTester tester, AppUser user, {Size size = const Size(360, 780)}) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          initialUserProvider.overrideWithValue(user),
          shiftClassesProvider.overrideWith((ref, shift) async => all.where((c) => shift.contains(c.startsAt)).toList()),
          previousShiftClassesProvider.overrideWith((ref, shift) async => const []),
        ],
        child: const RattilApp(),
      ));
      await tester.pumpAndSettle();
      await enterClasses(tester);
    }

    Finder list() => find.ancestor(of: find.textContaining('Aisha').first, matching: find.byType(Scrollable)).first;

    const teacher = AppUser(id: 'demo-teacher', name: 'Demo Teacher', role: AppRole.teacher, demo: true);
    const qc = AppUser(id: 'demo-qc', name: 'Sana', role: AppRole.qc, demo: true);

    for (final (label, now) in [
      ('23:50 PKT', DateTime.utc(2026, 12, 22, 18, 50)),
      ('00:30 PKT, after midnight', DateTime.utc(2026, 12, 22, 19, 30)),
    ]) {
      testWidgets('B-122 the Teacher sees the same shift at $label', (tester) async {
        at(now);
        await start(tester, teacher);
        expect(find.text('Tonight · Tue 22 → Wed 23 Dec'), findsOneWidget);
        expect(find.textContaining('Aisha'), findsWidgets);
        await tester.scrollUntilVisible(find.text('Yusuf'), 200, scrollable: list());
        expect(find.textContaining('Yusuf'), findsWidgets);
        expect(tester.takeException(), isNull);
      });

      testWidgets('B-122 the QC sees the same shift at $label', (tester) async {
        at(now);
        await start(tester, qc);
        expect(find.text('Tonight · Tue 22 → Wed 23 Dec'), findsOneWidget);
        final scroller = find.ancestor(of: find.byKey(const ValueKey('shift-title')), matching: find.byType(Scrollable)).first;
        for (var i = 0; i < 10 && find.textContaining('Aisha').evaluate().isEmpty; i++) {
          await tester.drag(scroller, const Offset(0, -200));
          await tester.pumpAndSettle();
        }
        expect(find.textContaining('Aisha'), findsWidgets);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('B-124 and B-130 the card shows the family time; Accept 45 minutes before', (tester) async {
      at(DateTime.utc(2026, 12, 22, 19, 15)); // Yusuf in 45 min, Aisha over
      await start(tester, teacher);
      // Yusuf: 01:00 PKT is 3:00 PM in Toronto (shown unless this
      // computer is itself on Toronto time).
      await tester.scrollUntilVisible(find.text('Yusuf'), 200, scrollable: list());
      final sameZone = yusuf.startsAt.toLocal().timeZoneOffset == const Duration(hours: -5);
      expect(find.textContaining(RegExp('3:00.PM Toronto for the family')), sameZone ? findsNothing : findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Accept'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('B-283 15 minutes before a class the QC has not started there is Accept, not Join', (tester) async {
      at(DateTime.utc(2026, 12, 22, 19, 45));
      await start(tester, teacher);
      await tester.scrollUntilVisible(find.text('Yusuf'), 200, scrollable: list());
      expect(find.widgetWithText(FilledButton, 'Accept'), findsOneWidget);
      expect(find.text('Join class'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('B-133 the QC sees "Late start · N min" in the bad colour', (tester) async {
      at(DateTime.utc(2026, 12, 22, 20, 7)); // Yusuf's class 7 minutes ago, not started
      await start(tester, qc);
      expect(find.textContaining(RegExp(r'Late start · \d+ min', caseSensitive: false)), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('B-156 and B-125 the class monitor says when it updated and shows UK and Pakistan times', (tester) async {
    at(DateTime.utc(2026, 12, 22, 19, 30));
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        initialUserProvider.overrideWithValue(const AppUser(id: 'demo-coordinator', name: 'Nadia', role: AppRole.coordinator, demo: true)),
      ],
      child: const RattilApp(),
    ));
    await tester.pumpAndSettle();
    await enterClasses(tester);
    expect(find.byType(ClassMonitorScreen), findsOneWidget);
    // 19:30 UTC on a computer in any zone: "Updated" and the time.
    expect(find.textContaining('Updated '), findsOneWidget);
    // Both times on each card, Pakistan first when asked.
    await tester.tap(find.byTooltip('Which time shows first'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pakistan time first'), warnIfMissed: false); // the menu item, not its label, takes the tap
    await tester.pumpAndSettle();
    expect(find.textContaining(RegExp(r'^\d+:\d\d.[AP]M PKT · \d+:\d\d.[AP]M UK$')), findsWidgets);
    await tester.tap(find.byTooltip('Which time shows first'));
    await tester.pumpAndSettle();
    await tester.tap(find.text("Family's time first"), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.textContaining(RegExp(r'^\d+:\d\d.[AP]M UK · \d+:\d\d.[AP]M PKT$')), findsWidgets);
    expect(tester.takeException(), isNull);
    // Fetched again by itself after 30 seconds (B-156).
    await tester.pump(const Duration(seconds: 31));
    await tester.pumpAndSettle();
    expect(find.textContaining('Updated '), findsOneWidget);
  });

  test('B-131 the Teacher may remind the QC once in 5 minutes', () async {
    final now = clock.now().toUtc();
    final c = ClassItem(
        id: 'today-Aisha', studentId: 'demo-Aisha', studentName: 'Aisha', course: 'Nazra',
        startsAt: now.subtract(const Duration(minutes: 2)), endsAt: now.add(const Duration(minutes: 28)), status: 'scheduled');
    final repo = DemoClassFlowRepository();
    expect(await repo.remindQc(c), isTrue);
    expect(await repo.remindQc(c), isFalse);
    final later = ClassItem(
        id: 'today-Later', studentId: 'demo-Later', studentName: 'Later', course: 'Nazra',
        startsAt: now.add(const Duration(minutes: 20)), endsAt: now.add(const Duration(minutes: 50)), status: 'scheduled');
    expect(() => repo.remindQc(later), throwsStateError);
    expect(reminderGap, const Duration(minutes: 5));
  });
}
