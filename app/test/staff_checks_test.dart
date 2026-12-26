import 'package:clock/clock.dart' as package_clock;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/core/clock.dart';
import 'package:rattil/core/formats.dart';
import 'package:rattil/core/roles.dart';
import 'package:rattil/core/session.dart';
import 'package:rattil/core/theme.dart';
import 'package:rattil/data/admin_repository.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/features/admin/staff_checks_screen.dart';
import 'package:rattil/features/admin/staff_person_screen.dart';

import 'shell_helpers.dart';

/// R4-12 (B-028): the Admin records each staff member's safer-hiring checks.
/// Every test runs at a fixed time (noon on 10 Jan 2027), so nothing depends
/// on the time of day.
void main() {
  package_clock.Clock? saved;
  final noon = DateTime(2027, 1, 10, 12);
  setUp(() {
    saved = debugClockOverride;
    debugSetClock(package_clock.Clock.fixed(noon));
  });
  tearDown(() => debugSetClock(saved));

  const admin = AppUser(id: 'demo-admin', name: 'Admin', role: AppRole.admin, demo: true);
  const coordinator = AppUser(id: 'demo-coordinator', name: 'Nadia', role: AppRole.coordinator, demo: true);

  Future<void> pumpScreen(WidgetTester tester, Widget home, {AppUser user = admin, Size size = const Size(360, 780)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(ProviderScope(
      overrides: [appDatabaseProvider.overrideWithValue(db), initialUserProvider.overrideWithValue(user)],
      child: MaterialApp(theme: RattilTheme.light(), home: home),
    ));
    await tester.pumpAndSettle();
  }

  Finder tile(String key) => find.byKey(Key('check-$key'));

  testWidgets('the Admin opens a Teacher\'s Checks', (tester) async {
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(ProviderScope(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
      child: const RattilApp(),
    ));
    await tapWelcome(tester, 'Admin');
    await tester.tap(find.text('Continue as Admin'));
    await tester.pumpAndSettle();
    await enterClasses(tester);
    await tester.tap(find.text('Staff').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ustadha Amina').last);
    await tester.pumpAndSettle();

    final checks = find.byKey(const Key('person-checks'));
    expect(checks, findsOneWidget);
    expect(find.descendant(of: checks, matching: find.text('All checks done')), findsOneWidget);
    await tester.tap(checks);
    await tester.pumpAndSettle();

    expect(find.text('Checks'), findsWidgets);
    expect(find.textContaining('Probation ends '), findsOneWidget);
    final titles = ['ID seen', 'Reference 1', 'Reference 2', 'Teaching test', 'Police certificate', 'Safeguarding training'];
    final ys = [for (final t in titles) tester.getTopLeft(find.text(t)).dy];
    expect(ys, [...ys]..sort(), reason: 'the checks are in this order');
    expect(find.text('Missing'), findsNothing);
    expect(find.widgetWithText(FilledButton, 'Save checks'), findsOneWidget);
    // Recorded by the Admin, with the expiry on the police certificate.
    expect(find.descendant(of: tile('police'), matching: find.textContaining(RegExp(r'^Done \d{1,2} \w{3} \d{4} · recorded by Admin, \d{1,2} \w{3} \d{4} · expires \d{1,2} \w{3} \d{4}$'))),
        findsOneWidget);
  });

  testWidgets('Ustadh Bilal shows safeguarding training Missing', (tester) async {
    await pumpScreen(tester, const StaffPersonScreen(staffId: 't2'));
    expect(find.descendant(of: find.byKey(const Key('person-checks')), matching: find.text('1 missing')), findsOneWidget);
    await tester.tap(find.byKey(const Key('person-checks')));
    await tester.pumpAndSettle();

    expect(find.descendant(of: tile('safeguarding'), matching: find.text('Not recorded')), findsOneWidget);
    final pill = find.descendant(of: tile('safeguarding'), matching: find.byType(StatusPill));
    expect(pill, findsOneWidget);
    expect(tester.widget<StatusPill>(pill).label, 'Missing');
    expect(tester.widget<StatusPill>(pill).tone, PillTone.bad);
    expect(find.text('Missing'), findsOneWidget, reason: 'only the training is missing');
  });

  testWidgets('saving a check shows Checks saved. and who recorded it', (tester) async {
    await pumpScreen(tester, const StaffChecksScreen(staffId: 't2'));
    final save = find.widgetWithText(FilledButton, 'Save checks');
    expect(tester.widget<FilledButton>(save).onPressed, isNull, reason: 'nothing to save yet');

    await tester.ensureVisible(tile('safeguarding'));
    await tester.pumpAndSettle();
    await tester.tap(tile('safeguarding'));
    await tester.pumpAndSettle();
    expect(find.text('Safeguarding training'), findsWidgets); // the picker's heading
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('Expires on'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    final today = DateTime(noon.year, noon.month, noon.day);
    final expires = DateTime(today.year + 3, today.month, today.day);
    expect(find.descendant(of: tile('safeguarding'), matching: find.text('Done ${shortDate(today, year: true)} · not saved yet · expires ${shortDate(expires, year: true)}')),
        findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('checks-notes')));
    await tester.enterText(find.byKey(const Key('checks-notes')), 'Training done online.');
    await tester.pump();
    await tester.tap(save);
    await tester.pumpAndSettle();

    expect(find.text('Checks saved.'), findsOneWidget);
    await tester.ensureVisible(tile('safeguarding'));
    await tester.pumpAndSettle();
    expect(
        find.descendant(
            of: tile('safeguarding'),
            matching: find.text('Done 10 Jan 2027 · recorded by Admin, 10 Jan 2027 · expires 10 Jan 2030')),
        findsOneWidget);
    expect(find.text('Missing'), findsNothing);
    // The other checks keep who recorded them before.
    expect(find.descendant(of: tile('id_seen'), matching: find.textContaining('recorded by Admin, ${shortDate(noon.subtract(const Duration(days: 123)), year: true)}')),
        findsOneWidget);
  });

  test('probation ends three months after the start', () async {
    final c = await DemoAdminRepository().staffChecks('t1');
    // Started 120 days before 10 Jan 2027: 12 Sep 2026; probation to 12 Dec 2026.
    expect(c.startedOn, DateTime(2026, 9, 12));
    expect(c.probationEnds, DateTime(2026, 12, 12));
    // A short month: the last day of that month, as Postgres adds months.
    expect(StaffChecks(startedOn: DateTime(2026, 11, 30)).probationEnds, DateTime(2027, 2, 28));
    expect(c.summary(noon), 'All checks done');
    expect((await DemoAdminRepository().staffChecks('t2')).summary(noon), '1 missing');

    // An expiry within 60 days is "soon"; a past one is expired.
    final soon = c.withCheck(StaffCheckKind.police, DateTime(2024, 1, 1), expires: DateTime(2027, 2, 1));
    expect(soon.stateOf(StaffCheckKind.police, noon), CheckState.soon);
    final gone = c.withCheck(StaffCheckKind.police, DateTime(2024, 1, 1), expires: DateTime(2027, 1, 9));
    expect(gone.stateOf(StaffCheckKind.police, noon), CheckState.expired);
    expect(gone.summary(noon), '1 expired');
    // A future check date is refused, as on the server.
    await expectLater(
        DemoAdminRepository().saveStaffChecks('t1', c.withCheck(StaffCheckKind.idSeen, DateTime(2027, 2, 1))),
        throwsA(isA<StateError>().having((e) => e.message, 'message', 'A check date cannot be in the future.')));
  });

  testWidgets('probation ends three months after the start (on the screen)', (tester) async {
    await pumpScreen(tester, const StaffChecksScreen(staffId: 't1'));
    expect(find.text('Probation ends 12 Dec 2026'), findsOneWidget);
    final top = tester.getTopLeft(find.byKey(const Key('checks-probation'))).dy;
    expect(top, lessThan(tester.getTopLeft(tile('id_seen')).dy), reason: 'the first line');
  });

  testWidgets('an expired and an expiring check show their pills', (tester) async {
    await pumpScreen(tester, const StaffChecksScreen(staffId: 't1'));
    await tester.ensureVisible(tile('police'));
    await tester.pumpAndSettle();
    await tester.tap(tile('police'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    // Expiry: 30 days on (the picker opens three years on; type the date).
    await tester.tap(find.byIcon(Icons.edit_outlined));
    await tester.pumpAndSettle();
    final in30 = DateTime(2027, 2, 9);
    await tester.enterText(find.byType(TextField).last, '${in30.month.toString().padLeft(2, '0')}/${in30.day.toString().padLeft(2, '0')}/${in30.year}');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    final pill = find.descendant(of: tile('police'), matching: find.byType(StatusPill));
    expect(tester.widget<StatusPill>(pill).label, 'Expires soon');
    expect(tester.widget<StatusPill>(pill).tone, PillTone.warn);
  });

  testWidgets('a Coordinator sees the Checks read-only', (tester) async {
    await pumpScreen(tester, const StaffChecksScreen(staffId: 't2'), user: coordinator);
    expect(find.widgetWithText(FilledButton, 'Save checks'), findsNothing);
    await tester.dragUntilVisible(find.text('Only the Admin can record checks.'), find.byType(ListView), const Offset(0, -200));
    expect(find.text('Only the Admin can record checks.'), findsOneWidget);
    expect(tester.widget<ListTile>(tile('safeguarding')).onTap, isNull);
    expect(tester.widget<TextField>(find.byKey(const Key('checks-notes'))).readOnly, isTrue);
  });

  testWidgets('the Checks screen fits 360 x 780', (tester) async {
    await pumpScreen(tester, const StaffChecksScreen(staffId: 't2'));
    expect(tester.takeException(), isNull);
    expect(find.widgetWithText(FilledButton, 'Save checks').hitTestable(), findsOneWidget);

    // A small phone with large text.
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpScreen(tester, const StaffChecksScreen(staffId: 't2'), size: const Size(320, 640));
    expect(tester.takeException(), isNull);
    expect(find.widgetWithText(FilledButton, 'Save checks').hitTestable(), findsOneWidget);
    await tester.dragUntilVisible(find.byKey(const Key('checks-notes')), find.byType(ListView), const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // The person page with the Checks tile, too.
    await pumpScreen(tester, const StaffPersonScreen(staffId: 't2'), size: const Size(320, 640));
    expect(tester.takeException(), isNull);
  });
}
