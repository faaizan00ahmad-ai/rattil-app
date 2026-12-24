import 'package:clock/clock.dart' as package_clock;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/core/clock.dart';
import 'package:rattil/core/theme.dart' show PillTone, StatusPill;
import 'package:rattil/data/admin_repository.dart';
import 'package:rattil/data/coordinator_repository.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/data/notifications_repository.dart';
import 'package:rattil/data/oversight_repository.dart';
import 'package:rattil/data/payroll_sheets.dart';
import 'package:rattil/data/sample_data.dart';
import 'package:rattil/features/admin/admin_screens.dart';
import 'package:rattil/features/coordinator/allotment_screen.dart';
import 'package:rattil/features/office/oversight_screens.dart';
import 'shell_helpers.dart';

/// Office part of UX Batch 1: B-161, B-162, B-163, B-170, B-173, B-174,
/// B-176, B-120, the rest of B-125 and the B-242 payslip. Nothing here
/// depends on the time of day: unit tests set a fixed clock, and widget
/// tests compare two screens built from the same demo data.
String n(String s) => s.replaceAll('\u202f', ' ');

void main() {
  package_clock.Clock? saved;
  setUp(() => saved = debugClockOverride);
  tearDown(() => debugSetClock(saved));
  void at(DateTime utc) => debugSetClock(package_clock.Clock.fixed(utc));

  Future<void> start(WidgetTester tester, String role, {Size size = const Size(1200, 3000)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(ProviderScope(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
      child: const RattilApp(),
    ));
    await tester.tap(find.text(role == 'Admin' ? 'Admin' : 'Staff'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue as $role'));
    await tester.pumpAndSettle();
    await enterClasses(tester);
  }

  group('B-162, B-242 pay lines count the sheet\'s classes', () {
    for (final when in [DateTime.utc(2026, 12, 22, 20, 7), DateTime.utc(2027, 1, 12, 19, 30), DateTime.utc(2026, 12, 1, 9)]) {
      test('at $when: each pay line has its team sheet\'s number', () async {
        at(when);
        final repo = DemoAdminRepository();
        for (final month in [DateTime(when.year, when.month), DateTime(when.year, when.month - 1)]) {
          await repo.buildPayroll(month);
          final lines = {for (final l in await repo.payroll(month)) l.staffId: l};
          final amina = DemoSheets.sheet('tm1', month);
          final bilal = DemoSheets.sheet('tm2', month);
          expect(lines['t1']!.classes, amina.classes, reason: 'Ustadha Amina = Team Amina\'s sheet');
          expect(lines['q1']!.classes, amina.classes, reason: 'Sana = Team Amina\'s sheet');
          expect(lines['t2']!.classes, bilal.classes, reason: 'Ustadh Bilal = Team Bilal\'s sheet');
          expect(lines['q2']!.classes, bilal.classes);
          // Taken plus absent plus excused is the sheet.
          final a = DemoSheets.activity('tm2', month, teacher: true);
          expect(a.taken + a.absences + a.excused, bilal.classes);
          expect(lines['t2']!.classesTaken, a.taken);
          expect(lines['t2']!.absences, a.absences);
        }
      });
    }

    test('last month\'s payslip and the QC\'s sheet agree (B-242)', () async {
      at(DateTime.utc(2026, 12, 22, 20, 7));
      final (lines, soFar) = await DemoAdminRepository().myPay();
      final november = DemoSheets.sheet('tm1', DateTime(2026, 11));
      expect(lines.single.month, DateTime(2026, 11));
      expect(lines.single.sheetClasses, november.classes);
      expect(november.classes, greaterThan(20));
      expect(soFar['classes'], DemoSheets.sheet('tm1', DateTime(2026, 12)).classes);
    });

    testWidgets('the payroll screen lists both teams and shows the sheet\'s number', (tester) async {
      await start(tester, 'Admin');
      await tester.tap(find.text('Payroll'));
      await tester.pumpAndSettle();
      // B-161: every team with classes, not submitted in the warn style.
      expect(find.textContaining('Team Amina · '), findsOneWidget);
      expect(find.textContaining('Team Bilal · '), findsOneWidget);
      // B-101: "Not submitted" is the shared warn pill.
      final pills = tester.widgetList<StatusPill>(find.byType(StatusPill)).where((p) => p.label.startsWith('Not submitted'));
      expect(pills, hasLength(2));
      expect(pills.every((p) => p.tone == PillTone.warn), isTrue);
      expect(find.byIcon(Icons.warning_amber_rounded), findsNWidgets(2));
      await tester.tap(find.text('Build payroll'));
      await tester.pumpAndSettle();
      final month = DateTime(clock.now().year, clock.now().month);
      final sheet = DemoSheets.sheet('tm1', month).classes;
      expect(find.textContaining('Teacher · ${sheet == 1 ? '1 class' : '$sheet classes'} on the sheet'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('B-163 QC scores agree with their class lists', () {
    MonitorClass c(DateTime start, {bool started = false, int? delay, int minutes = 30}) => MonitorClass(
          sessionId: 's$start',
          startsAt: start,
          endsAt: start.add(Duration(minutes: minutes)),
          status: 'scheduled',
          studentName: 'A',
          course: 'Nazra',
          teamId: 'tm1',
          teamName: 'Team Amina',
          started: started,
          startedAt: started ? start.add(Duration(minutes: delay ?? 0)) : null,
        );

    test('only started classes count; a running class past the late time is a late start', () {
      final now = DateTime.utc(2026, 12, 22, 17);
      final list = [
        c(now.subtract(const Duration(hours: 2)), started: true, delay: 1), // on time
        c(now.subtract(const Duration(hours: 1)), started: true, delay: 9), // late
        c(now.subtract(const Duration(minutes: 50))), // ended, never started
        c(now.subtract(const Duration(minutes: 12))), // running, not started: monitor says Late start
        c(now.subtract(const Duration(minutes: 2))), // in its first minutes: neither
        c(now.add(const Duration(hours: 1))), // not started yet: not counted
      ];
      final r = countClasses(list, now, lateMinutes: 5);
      expect(r.counted.length, 5);
      expect(r.onTime, 1);
      expect(r.late, 2);
      expect(r.notStarted, 1);
      // The monitor's own stage agrees for the running one.
      expect(list[3].stage(now, lateMinutes: 5), MonitorStage.lateStart);
    });

    test('under 5 classes there is no score; the trend reads in words', () {
      final now = DateTime.utc(2026, 12, 22, 17);
      final base = QcScore(teamId: 'tm1', teamName: 'Team Amina', qcName: 'Sana', classes: 0);
      final four = base.withClasses([for (var i = 1; i <= 4; i++) c(now.subtract(Duration(hours: i)), started: true)], now);
      expect(four.classes, 4);
      expect(four.score, isNull);
      final five = base.withClasses([for (var i = 1; i <= 5; i++) c(now.subtract(Duration(hours: i)), started: true)], now);
      expect(five.score, isNotNull);
      expect(scoreTrend(90, 86, ScorePeriod.thisWeek), '▲ 4 on last week');
      expect(scoreTrend(70, 82, ScorePeriod.thisMonth), '▼ 12 on last month');
      expect(scoreTrend(70, 70, ScorePeriod.lastWeek), 'Same as the week before');
      expect(scoreTrend(null, 70, ScorePeriod.thisWeek), isNull);
      final today = DateTime(2026, 12, 22);
      expect(classesInPeriod(3, periodRange(ScorePeriod.thisWeek, today), today), '3 classes so far');
      expect(classesInPeriod(10, periodRange(ScorePeriod.lastWeek, today), today), '10 classes');
      expect(previousRange(ScorePeriod.thisMonth, today), (DateTime(2026, 11), DateTime(2026, 11, 30)));
    });

    test('demo: each card counts exactly the classes in its detail list, both teams', () async {
      for (final when in [DateTime.utc(2026, 12, 22, 20, 7), DateTime.utc(2027, 1, 12, 19, 30), DateTime.utc(2027, 3, 28, 0, 59)]) {
        at(when);
        final container = ProviderContainer();
        addTearDown(container.dispose);
        for (final p in ScorePeriod.values) {
          final range = periodRange(p);
          final cards = await container.read(scorecardProvider(range).future);
          expect(cards.map((s) => s.teamName), ['Team Amina', 'Team Bilal']);
          for (final s in cards) {
            final rows = await container.read(teamClassesProvider((s.teamId, range.$1, range.$2)).future);
            expect(s.classes, rows.length, reason: '${s.teamName} $p at $when');
            expect(s.startedOnTime + s.startedLate + s.notStarted, lessThanOrEqualTo(s.classes));
          }
        }
      }
    });
  });

  testWidgets('B-163 the QC card says "so far" in full on a small phone', (tester) async {
    await start(tester, 'Coordinator', size: const Size(360, 780));
    await tester.tap(find.text('QCs'));
    await tester.pumpAndSettle();
    expect(find.textContaining(RegExp(r'^\d+ class(es)? so far')), findsNWidgets(2));
    expect(find.text('Team Amina · 3 learners'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('B-170 Settings in groups', () {
    test('the search finds a setting by words in its title', () {
      final hits = searchSettings('late', settingLabels.keys);
      expect(hits.map((h) => h.$1), containsAll([settingLabels['late_after_minutes'], settingLabels['late_start_minutes']]));
      expect(searchSettings('refund', const []).single, ('Refunds', SettingsGroup.money));
      expect(searchSettings('QC late', settingLabels.keys).single.$1, settingLabels['late_start_minutes']);
      expect(searchSettings('   ', settingLabels.keys), isEmpty);
    });

    testWidgets('every old setting is on one of the group pages', (tester) async {
      await start(tester, 'Admin');
      await tapProfileItem(tester, 'Settings'); // B-104: Settings is in the profile menu
      await tester.pumpAndSettle();
      for (final g in SettingsGroup.values) {
        expect(find.byKey(ValueKey('settings-${g.name}')), findsOneWidget);
      }
      final settings = await DemoAdminRepository().settings();
      final numbers = [for (final s in settings) if (settingLabels.containsKey(s.key)) settingLabels[s.key]!];
      expect(numbers, isNotEmpty);
      // Everything the old single page had, by group.
      final expected = <SettingsGroup, List<String>>{
        for (final g in SettingsGroup.values) g: [for (final e in settingsIndex.entries) if (e.value == g) e.key],
      };
      expected[SettingsGroup.rules] = numbers;
      for (final g in SettingsGroup.values) {
        await tester.tap(find.byKey(ValueKey('settings-${g.name}')));
        await tester.pumpAndSettle();
        for (final title in expected[g]!) {
          for (var i = 0; i < 10 && find.textContaining(title).evaluate().isEmpty; i++) {
            await tester.drag(find.byType(Scrollable).last, const Offset(0, -300));
            await tester.pumpAndSettle();
          }
          expect(find.textContaining(title), findsWidgets, reason: '$title on ${g.title}');
        }
        expect(tester.takeException(), isNull);
        await tester.pageBack();
        await tester.pumpAndSettle();
      }
      // The search opens the right page.
      await tester.enterText(find.byKey(const Key('settings-search')), 'pay before');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Days to pay before classes pause'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Class and payment rules'), findsOneWidget);
    });

    testWidgets('Settings home fits a small phone', (tester) async {
      await start(tester, 'Admin', size: const Size(360, 780));
      await tapProfileItem(tester, 'Settings'); // B-104: Settings is in the profile menu
      await tester.pumpAndSettle();
      expect(find.text('Quran and companion'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('B-176 one team per Teacher', () {
    test('the demo refuses a Teacher already on another team, as the server does', () async {
      final repo = DemoAdminRepository();
      await expectLater(repo.createTeam('Team Two', 't1', 'q1'),
          throwsA(isA<StateError>().having((e) => e.message, 'message', 'Ustadha Amina already teaches Team Amina. Move them off that team first.')));
      // A QC may check two teams (no rule against it).
      await repo.inviteStaff(email: 'u@example.com', name: 'Ustadh Umar', role: 'teacher', gender: 'male', payRateCents: 25000, payType: 'monthly');
      final umar = (await repo.staff()).firstWhere((s) => s.name == 'Ustadh Umar');
      await repo.createTeam('Team Umar', umar.id, 'q1');
      expect((await repo.teams()).map((t) => t.name), contains('Team Umar'));
    });
  });

  group('B-173, B-125 makeups from the team\'s free slots', () {
    test('free slots: weekdays in the family\'s time, after now, before the use-by date, no clashes', () {
      final now = DateTime.utc(2026, 12, 22, 12);
      at(now);
      final expires = now.add(const Duration(days: 9));
      final slots = DemoCoordinatorRepository.slotsFor('demo-c1', expires, now);
      expect(slots, isNotEmpty);
      for (final s in slots) {
        expect(s.startsAt.isAfter(now), isTrue);
        expect(s.endsAt.isAfter(expires), isFalse);
        expect(s.startsAt.weekday, lessThanOrEqualTo(DateTime.friday)); // London is UTC in December
        // Team Amina's classes run 16:00 to 18:15 (local): nothing overlaps them.
        final local = s.startsAt.toLocal();
        final teamStart = DateTime(local.year, local.month, local.day, 16);
        final teamEnd = DateTime(local.year, local.month, local.day, 18, 15);
        expect(local.isBefore(teamEnd) && teamStart.isBefore(s.endsAt.toLocal()), isFalse, reason: '$local');
      }
      // Christmas Day is a Friday; Saturday 26 and Sunday 27 are not offered.
      expect(slots.where((s) => s.startsAt.day == 26 || s.startsAt.day == 27), isEmpty);
    });

    test('labels show the family\'s day and time, then Pakistan time', () {
      final t = DateTime.utc(2026, 12, 23, 17, 30);
      expect(n(makeupSlotLabel(t, 'Europe/London', first: 'family')), 'Wed 23 Dec, 5:30 PM UK · 10:30 PM PKT');
      expect(n(makeupSlotLabel(t, 'Europe/London', first: 'pk')), 'Wed 23 Dec, 10:30 PM PKT · 5:30 PM UK');
      expect(n(familyDay(t, 'Europe/London')), 'Wed 23 Dec, 5:30 PM UK');
    });

    test('booking refuses a clash and tells the family and the team', () {
      final now = DateTime.utc(2026, 12, 22, 12);
      at(now);
      final expires = now.add(const Duration(days: 9));
      final first = DemoCoordinatorRepository.slotsFor('demo-c1', expires, now).first;
      DemoCoordinatorRepository.book('demo-c1', first.startsAt, expires);
      expect(() => DemoCoordinatorRepository.book('demo-c1', first.startsAt, expires),
          throwsA(isA<StateError>().having((e) => e.message, 'message', contains('another class at that time'))));
      expect(() => DemoCoordinatorRepository.book('demo-c1', now.subtract(const Duration(hours: 1)), expires),
          throwsA(isA<StateError>().having((e) => e.message, 'message', contains('has not passed'))));
      expect(DemoCoordinatorRepository.slotsFor('demo-c1', expires, now).any((s) => s.startsAt == first.startsAt), isFalse);
    });

    testWidgets('Book opens the free slots; one tap books and tells the family', (tester) async {
      await start(tester, 'Coordinator', size: const Size(360, 780));
      await tester.tap(find.text('Requests'));
      await tester.pumpAndSettle();
      expect(find.text('No other requests.'), findsOneWidget);
      await tester.tap(find.text('Book'));
      await tester.pumpAndSettle();
      expect(find.text('Book Maryam\'s makeup'), findsOneWidget);
      final first = find.textContaining('PKT').first;
      expect(n(tester.widget<Text>(first).data!), contains(' UK'));
      expect(tester.takeException(), isNull);
      await tester.tap(first);
      await tester.pumpAndSettle();
      expect(find.textContaining('Makeup booked for Maryam'), findsOneWidget);
      expect(find.text('Book'), findsNothing);
      final parent = await DemoNotificationsRepository(userId: 'demo-parent').recent();
      expect(parent.first.body, startsWith("Maryam's makeup class is on "));
      expect(tester.takeException(), isNull);
    });
  });

  group('B-174, B-125 the allot sheet', () {
    test('the overdue line names the day classes pause', () {
      final f = OverdueFamily(parentName: 'Rahman family', learners: 'Ibrahim, Zaid', graceUntil: DateTime.utc(2026, 12, 25, 12));
      expect(OverdueBanner.label(f, DateTime.utc(2026, 12, 22)), 'Family payment overdue · classes pause 25 Dec');
      expect(OverdueBanner.label(f, DateTime.utc(2026, 12, 26)), 'Family payment overdue · classes paused');
      expect(f.isFamilyOf(fullName: 'Zaid Rahman'), isTrue);
      expect(f.isFamilyOf(fullName: 'Aisha Khan'), isFalse);
    });

    testWidgets('Zaid\'s sheet shows the overdue line above the teams, and times in UK and PKT', (tester) async {
      await start(tester, 'Coordinator', size: const Size(360, 780));
      await tester.tap(find.text('Allotment'));
      await tester.pumpAndSettle();
      expect(find.textContaining('PKT'), findsWidgets); // "Wants 6:00 PM UK · 11:00 PM PKT"
      await tester.tap(find.text('Zaid Rahman'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Family payment overdue · classes pause '), findsOneWidget);
      final banner = tester.getTopLeft(find.byType(OverdueBanner));
      final teams = tester.getTopLeft(find.text('Teams free at this time'));
      expect(banner.dy, lessThan(teams.dy));
      expect(find.textContaining(RegExp(r'UK · .*PKT ★|PKT · .*UK ★')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('B-120 staff person page', () {
    testWidgets('status, email, team, pay, modules; role change refused while on a team', (tester) async {
      await start(tester, 'Admin', size: const Size(360, 780));
      await tester.tap(find.text('Staff').last);
      await tester.pumpAndSettle();
      // Scroll the row clear of the Invite button.
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -400));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ustadha Amina').last);
      await tester.pumpAndSettle();
      expect(find.text('Active'), findsOneWidget);
      expect(find.text('amina@rattil.demo'), findsOneWidget);
      expect(find.text('Modules for this person'), findsOneWidget);
      expect(find.text('Edit pay'), findsOneWidget);
      expect(find.text('Resend invite'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Change role'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Coordinator'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Change role'));
      await tester.pumpAndSettle();
      expect(find.text('Could not change the role: Move them off Team Amina first.'), findsOneWidget);
    });

    testWidgets('someone invited shows Invited and can be sent the invite again', (tester) async {
      await start(tester, 'Admin');
      await tester.tap(find.text('Staff').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Invite staff'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextFormField, 'Full name'), 'Ustadh Umar');
      await tester.enterText(find.widgetWithText(TextFormField, 'Email'), 'umar@example.com');
      await tester.enterText(find.widgetWithText(TextFormField, 'Monthly salary'), '250'); // B-121: required
      await tester.tap(find.text('Send invite'));
      await tester.pumpAndSettle();
      // B-121: the state is a pill by the name; the row says role, gender, team.
      expect(find.descendant(of: find.byType(StatusPill), matching: find.text('Invited')), findsOneWidget);
      expect(find.textContaining('Teacher · Male · No team'), findsOneWidget);
      await tester.tap(find.text('Ustadh Umar'));
      await tester.pumpAndSettle();
      expect(find.text('Invited'), findsOneWidget);
      await tester.tap(find.text('Resend invite'));
      await tester.pumpAndSettle();
      expect(find.text('Invite sent again to umar@example.com.'), findsOneWidget);
      await tester.pumpAndSettle(const Duration(seconds: 5));
      // Not on a team, so the role can change (after a confirm).
      await tester.tap(find.text('Change role'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('QC'));
      await tester.pumpAndSettle();
      expect(find.text('Make Ustadh Umar a QC?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Change role'));
      await tester.pumpAndSettle();
      expect(find.text('Ustadh Umar is now a QC.'), findsOneWidget);
      expect(find.textContaining('QC · Male · No team'), findsOneWidget);
    });
  });

  test('demo timetable: both teams on the sheets for the office', () {
    at(DateTime.utc(2026, 12, 22, 20, 7));
    expect(SampleData.todayClasses(everyone: true).map((c) => c.studentName), containsAll(['Aisha', 'Ibrahim']));
  });
}
