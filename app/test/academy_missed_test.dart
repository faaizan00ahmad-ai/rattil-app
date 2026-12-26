import 'package:clock/clock.dart' as package_clock;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/core/clock.dart';
import 'package:rattil/core/roles.dart';
import 'package:rattil/core/session.dart';
import 'package:rattil/data/class_item.dart';
import 'package:rattil/data/classes_repository.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/data/notifications_repository.dart';
import 'package:rattil/data/oversight_repository.dart';

import 'shell_helpers.dart';

/// R4-11 (B-037): a class the academy misses gives a makeup and tells the
/// family. Every test sets a fixed clock: Tue 22 Dec 2026, 16:08 UTC, when
/// Aisha's class (16:00 to 16:30 in the demo) is 8 minutes late.
void main() {
  package_clock.Clock? saved;
  setUp(() => saved = debugClockOverride);
  tearDown(() => debugSetClock(saved));
  final now = DateTime.utc(2026, 12, 22, 16, 8);
  void fixClock() => debugSetClock(package_clock.Clock.fixed(now));

  const coordinator = AppUser(id: 'demo-coordinator', name: 'Nadia', role: AppRole.coordinator, demo: true);
  const teacher = AppUser(id: 'demo-teacher', name: 'Ustadha Amina', role: AppRole.teacher, demo: true);
  const qc = AppUser(id: 'demo-qc', name: 'Sana', role: AppRole.qc, demo: true);
  const parent = AppUser(id: 'demo-parent', name: 'Ahmed Khan', role: AppRole.parent, demo: true);

  Future<void> start(WidgetTester tester, AppUser user) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(ProviderScope(
      overrides: [appDatabaseProvider.overrideWithValue(db), initialUserProvider.overrideWithValue(user)],
      child: const RattilApp(),
    ));
    await tester.pumpAndSettle();
    await enterClasses(tester);
  }

  Finder tab(String label) => find.descendant(of: find.byType(NavigationBar), matching: find.text(label));

  test('only a started class that has not ended, not started or without the Teacher, can be cancelled', () {
    final start = DateTime.utc(2026, 12, 22, 16);
    MonitorClass c({String status = 'scheduled', bool started = false, DateTime? teacherIn, bool assessment = false}) =>
        MonitorClass(
            sessionId: 'x', startsAt: start, endsAt: start.add(const Duration(minutes: 30)), status: status,
            studentName: 'Aisha', course: 'Nazra', teamId: 't', teamName: 'T', started: started,
            teacherCheckinAt: teacherIn, isAssessment: assessment);
    final during = start.add(const Duration(minutes: 8));
    expect(canCancelByAcademy(c(), during), isTrue); // late start
    expect(canCancelByAcademy(c(status: 'live', started: true), during), isTrue); // no Teacher
    expect(canCancelByAcademy(c(status: 'live', started: true, teacherIn: start), during), isFalse);
    expect(canCancelByAcademy(c(), start.subtract(const Duration(minutes: 1))), isFalse); // upcoming
    expect(canCancelByAcademy(c(), start.add(const Duration(minutes: 31))), isFalse); // ended: the job marks it
    expect(canCancelByAcademy(c(status: 'cancelled'), during), isFalse);
    expect(canCancelByAcademy(c(assessment: true), during), isFalse);

    expect(
        classStatusOf({'status': 'cancelled', 'is_assessment': false, 'is_makeup': false}, cancelOutcome: 'academy'),
        'cancelled_academy');
    expect(classStatusOf({'status': 'missed', 'is_assessment': false, 'is_makeup': false}, cancelOutcome: 'academy'),
        'cancelled_academy');
    expect(classStatusOf({'status': 'cancelled', 'is_assessment': false, 'is_makeup': false}), 'cancelled');
    final item = ClassItem(id: 'x', studentName: 'Aisha', course: 'Nazra', startsAt: start, endsAt: start, status: 'cancelled_academy');
    expect(item.notRunningLabel, 'Cancelled by the academy · free makeup');
  });

  testWidgets('the Coordinator cancels a late class by the academy', (tester) async {
    fixClock();
    await start(tester, coordinator);
    final button = find.byKey(const ValueKey('cancel-academy-today-Aisha'));
    await tester.scrollUntilVisible(button, 200, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(find.descendant(of: button, matching: find.text('Cancel by academy')), findsOneWidget);
    await tester.tap(button);
    await tester.pumpAndSettle();

    expect(find.text('Cancel Aisha\'s class by the academy?'), findsOneWidget);
    expect(find.text('The family gets a free makeup class, booked within 7 days, and a message saying sorry.'), findsOneWidget);
    expect(find.text('Keep the class'), findsOneWidget);
    expect(tester.takeException(), isNull);
    // Keep the class changes nothing.
    await tester.tap(find.text('Keep the class'));
    await tester.pumpAndSettle();
    expect(DemoClassChanges.cancelled, isEmpty);

    await tester.tap(button);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Cancel by academy'));
    await tester.pumpAndSettle();
    expect(find.text('Cancelled. The family is told and has a makeup credit.'), findsOneWidget);
    expect(button, findsNothing);
    expect(DemoClassChanges.cancelled['today-Aisha'], 'academy');
    expect(DemoClassChanges.academyCredits.single.studentName, 'Aisha');
    expect(DemoClassChanges.academyCredits.single.expiresAt, now.add(const Duration(days: 7)));
    expect(tester.takeException(), isNull);

    final family = await DemoNotificationsRepository(userId: 'demo-parent', classNotices: false).recent();
    final told = family.where((n) => n.title == 'Class cancelled by the academy').single;
    expect(told.body, startsWith('Aisha\'s class on '));
    expect(told.body, endsWith('is cancelled by the academy. We\'re sorry. A coordinator will book a free makeup class within 7 days.'));
    for (final id in ['demo-teacher', 'demo-qc']) {
      final notices = await DemoNotificationsRepository(userId: id, classNotices: false).recent();
      expect(notices.where((n) => n.title == 'Class cancelled by the academy'), hasLength(1), reason: id);
    }
  });

  testWidgets('the class shows Cancelled by the academy · free makeup for the parent', (tester) async {
    fixClock();
    await DemoOversightRepository().cancelByAcademy('today-Aisha', 'Late start');
    await start(tester, parent);
    expect(find.text('Cancelled by the academy · free makeup'), findsWidgets);
    expect(tester.takeException(), isNull);
    await tester.tap(tab('Timetable'));
    await tester.pumpAndSettle();
    expect(find.text('Cancelled by the academy · free makeup'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the Teacher\'s Today shows it too', (tester) async {
    fixClock();
    await DemoOversightRepository().cancelByAcademy('today-Aisha', 'Late start');
    await start(tester, teacher);
    final row = find.byKey(const ValueKey('not-running-today-Aisha'));
    await tester.scrollUntilVisible(row, 200, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(find.descendant(of: row, matching: find.textContaining('Cancelled by the academy · free makeup')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the parent\'s Account shows the free makeup', (tester) async {
    fixClock();
    await DemoOversightRepository().cancelByAcademy('today-Aisha', 'Late start');
    await start(tester, parent);
    await tester.tap(tab('Account'));
    await tester.pumpAndSettle();
    final line = find.byKey(const ValueKey('free-makeups-demo-Aisha'));
    await tester.scrollUntilVisible(line, 200, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(find.descendant(of: line, matching: find.text('Free makeup classes to book: 1')), findsOneWidget);
    expect(find.descendant(of: line, matching: find.text('A coordinator will book it within 7 days.')), findsOneWidget);
    // Only Aisha's card: Maryam's own cancel is not the academy's.
    expect(find.textContaining('Free makeup classes to book'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('without an academy credit the Account shows no free makeup', (tester) async {
    fixClock();
    await start(tester, parent);
    await tester.tap(tab('Account'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Free makeup classes to book'), findsNothing);
  });

  for (final user in [teacher, qc, parent]) {
    testWidgets('${user.role.name} sees no Cancel by academy', (tester) async {
      fixClock();
      await start(tester, user);
      expect(find.text('Cancel by academy'), findsNothing);
      await tester.tap(tab('Timetable'));
      await tester.pumpAndSettle();
      expect(find.text('Cancel by academy'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
