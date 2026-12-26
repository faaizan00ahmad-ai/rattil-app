// R5-5 (B-290, closes B-167): Admin › Payroll has one main action at a time,
// and approving before every attendance sheet is in needs a reason, which
// the month then shows. The clock is fixed mid-month, so both demo teams
// have classes that have started whatever the time of day.
import 'package:clock/clock.dart' as package_clock;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/core/clock.dart';
import 'package:rattil/data/demo_attendance.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/features/admin/admin_screens.dart';

import 'shell_helpers.dart';

void main() {
  final now = DateTime(2027, 1, 15, 12);
  final saved = debugClockOverride;
  setUp(() {
    debugSetClock(package_clock.Clock.fixed(now));
    DemoAttendanceMonths.resetForTests();
  });
  tearDown(() {
    debugSetClock(saved);
    DemoAttendanceMonths.resetForTests();
  });

  Future<void> openPayroll(WidgetTester tester, {Size size = const Size(1200, 3000), double scale = 1.0}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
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
    await tester.tap(find.text('Payroll').last);
    await tester.pumpAndSettle();
  }

  Future<void> build(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(FilledButton, 'Build payroll'));
    await tester.pumpAndSettle();
  }

  Finder approveAnyway() => find.widgetWithText(FilledButton, 'Approve anyway');
  const hint = 'Approve after both QCs submit their sheets, or give a reason.';

  test('the hint names both QCs only when there are two teams', () {
    expect(payrollApproveHint(2), hint);
    expect(payrollApproveHint(1), 'Approve after every QC submits their sheet, or give a reason.');
    expect(payrollApproveHint(3), 'Approve after every QC submits their sheet, or give a reason.');
  });

  testWidgets('Build payroll is the black button', (tester) async {
    await openPayroll(tester);
    expect(find.text('Not built yet'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Build payroll'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Build payroll'), findsNothing);
    expect(find.widgetWithText(FilledButton, 'Approve'), findsNothing);
    expect(approveAnyway(), findsNothing);
  });

  testWidgets('Approve anyway needs a reason', (tester) async {
    await openPayroll(tester);
    await build(tester);
    expect(find.text('Attendance sheets: 0 of 2 submitted'), findsOneWidget);
    // One black button, the next step; Rebuild is outlined; Copy CSV is text.
    expect(approveAnyway(), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Approve'), findsNothing);
    expect(find.widgetWithText(OutlinedButton, 'Rebuild'), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Copy CSV'), findsOneWidget);
    expect(find.byType(FilledButton), findsOneWidget);
    expect(find.text(hint), findsOneWidget);

    // An empty reason does not approve.
    await tester.tap(approveAnyway());
    await tester.pumpAndSettle();
    expect(find.text('Approve without every sheet?'), findsOneWidget);
    expect(
        find.text('Not submitted yet: Team Amina, Team Bilal. Pay is worked out from attendance, so it may change. '
            'An approved month cannot be rebuilt.'),
        findsOneWidget);
    expect(find.text('Reason (staff do not see this)'), findsOneWidget);
    await tester.tap(approveAnyway().last);
    await tester.pumpAndSettle();
    expect(find.text('Give a reason to approve.'), findsOneWidget);
    expect(find.textContaining(RegExp(r'^Draft')), findsOneWidget);

    // With a reason it approves, and the month shows the reason.
    await tester.tap(approveAnyway());
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '  Sana is ill; paying on the plan ');
    await tester.tap(approveAnyway().last);
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('payroll-status'))).data, 'Approved Fri 15 Jan');
    expect(tester.widget<Text>(find.byKey(const Key('payroll-reason'))).data,
        'Approved before every sheet was in: Sana is ill; paying on the plan');
    expect(find.text('Rebuild'), findsNothing);
    expect(find.text(hint), findsNothing);
    expect(find.byType(FilledButton), findsNothing);
  });

  testWidgets('all sheets in: Approve with no reason', (tester) async {
    final month = DateTime.utc(now.year, now.month);
    DemoAttendanceMonths.submit(month, teamId: 'tm1');
    DemoAttendanceMonths.submit(month, teamId: 'tm2');
    await openPayroll(tester);
    await build(tester);
    expect(find.text('Attendance sheets: 2 of 2 submitted'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Approve'), findsOneWidget);
    expect(approveAnyway(), findsNothing);
    expect(find.text(hint), findsNothing);
    await tester.tap(find.widgetWithText(FilledButton, 'Approve'));
    await tester.pumpAndSettle();
    expect(find.text('Approve payroll?'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.widgetWithText(FilledButton, 'Approve').last);
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('payroll-status'))).data, 'Approved Fri 15 Jan');
    expect(find.byKey(const Key('payroll-reason')), findsNothing);
  });

  for (final (size, scale) in [(const Size(360, 780), 1.0), (const Size(320, 640), 1.3)]) {
    testWidgets('fits ${size.width.toInt()} x ${size.height.toInt()} with ${scale}x text', (tester) async {
      await openPayroll(tester, size: size, scale: scale);
      expect(tester.takeException(), isNull);
      final buildButton = find.widgetWithText(FilledButton, 'Build payroll');
      await tester.scrollUntilVisible(buildButton, 100, scrollable: find.byType(Scrollable).last);
      tester.widget<FilledButton>(buildButton).onPressed!();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(approveAnyway(), 100, scrollable: find.byType(Scrollable).last);
      await tester.pumpAndSettle();
      // The floating nav bar may cover the button: press it directly.
      tester.widget<FilledButton>(approveAnyway()).onPressed!();
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Paying on the plan');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(approveAnyway().last);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.byKey(const Key('payroll-reason')), -100, scrollable: find.byType(Scrollable).last);
      expect(find.byKey(const Key('payroll-reason')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
