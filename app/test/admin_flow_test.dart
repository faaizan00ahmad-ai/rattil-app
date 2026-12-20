import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/data/admin_repository.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/features/admin/admin_screens.dart';

void main() {
  Future<void> start(WidgetTester tester, String role) async {
    tester.view.physicalSize = const Size(1200, 3000);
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
  }

  testWidgets('admin sees the dashboard, builds and approves payroll', (tester) async {
    await start(tester, 'Admin');
    expect(find.text('Active learners'), findsOneWidget);
    expect(find.text('Overdue families'), findsOneWidget);

    await tester.tap(find.text('Payroll'));
    await tester.pumpAndSettle();
    expect(find.text('Not built'), findsOneWidget);
    await tester.tap(find.text('Build payroll'));
    await tester.pumpAndSettle();
    expect(find.text('Draft'), findsOneWidget);
    expect(find.text(r'$248.86'), findsOneWidget); // 250 less 250/220 for one absence not made up

    await tester.tap(find.text('Approve'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Approve').last);
    await tester.pumpAndSettle();
    expect(find.text('Approved'), findsOneWidget);
    expect(find.text('Rebuild'), findsNothing);
  });

  testWidgets('admin creates a team and edits a rule', (tester) async {
    await start(tester, 'Admin');
    await tester.tap(find.text('Staff').last);
    await tester.pumpAndSettle();
    expect(find.text('Team Bilal'), findsOneWidget);
    await tester.tap(find.text('New team'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Team name'), 'Team Umar');
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    expect(find.text('Team Umar'), findsOneWidget);

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Days to pay before classes pause'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '7');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('7'), findsOneWidget);
  });

  testWidgets('teacher sees pay; coordinator sees slots and overdue', (tester) async {
    await start(tester, 'Quran Teacher');
    await tester.tap(find.text('Payroll'));
    await tester.pumpAndSettle();
    expect(find.text('This month so far'), findsOneWidget);
    expect(find.text(r'$250.00'), findsOneWidget);
    await tester.tap(find.byTooltip('Sign out'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Staff'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue as Coordinator'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Slots'));
    await tester.pumpAndSettle();
    expect(find.text('1 of 4 free'), findsOneWidget);
    await tester.tap(find.text('Overdue'));
    await tester.pumpAndSettle();
    expect(find.text('Ahmed family'), findsOneWidget);
  });

  test('payroll CSV quotes names with commas', () {
    final csv = payrollCsv([
      PayLine(month: DateTime(2026, 12), status: 'draft', name: 'Khan, Ali', role: 'qc', classesTaken: 88, absences: 1, makeups: 0, amountCents: 24886),
    ]);
    expect(csv.split('\n').last, '2026-12,"Khan, Ali",qc,88,1,0,248.86,draft');
  });
}
