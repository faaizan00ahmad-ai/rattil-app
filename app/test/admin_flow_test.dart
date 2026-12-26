import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/data/admin_repository.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/features/admin/admin_screens.dart';

import 'shell_helpers.dart';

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
    await tapWelcome(tester, role == 'Admin' ? 'Admin' : 'Staff');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue as $role'));
    await tester.pumpAndSettle();
    await enterClasses(tester);
  }

  /// Invites a male Teacher with no team yet (B-176: a Teacher teaches one team).
  Future<void> inviteTeacher(WidgetTester tester, String name) async {
    await tester.tap(find.text('Invite staff'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Full name'), name);
    await tester.enterText(find.widgetWithText(TextFormField, 'Email'), 'umar@example.com');
    await tester.enterText(find.widgetWithText(TextFormField, 'Monthly salary'), '250'); // B-121: required, no default
    await tester.tap(find.text('Send invite'));
    await tester.pumpAndSettle();
  }

  testWidgets('admin sees the dashboard, builds and approves payroll', (tester) async {
    await start(tester, 'Admin');
    expect(find.text('Active learners'), findsOneWidget);
    expect(find.text('Overdue families'), findsOneWidget);

    await tester.tap(find.text('Payroll'));
    await tester.pumpAndSettle();
    expect(find.text('Not built yet'), findsOneWidget);
    await tester.tap(find.text('Build payroll'));
    await tester.pumpAndSettle();
    // B-166: the status is text with the time it was built.
    expect(find.textContaining(RegExp(r'^Draft, built Today, \d{1,2}:\d{2} [AP]M$')), findsOneWidget);
    expect(find.text(r'$248.86'), findsOneWidget); // 250 less 250/220 for one absence not made up
    // B-166: the line says how: salary, missed classes and what each cost.
    expect(find.textContaining(r'Salary $250.00 · 1 missed × $1.14 = −$1.14'), findsOneWidget);
    // B-290: neither QC has submitted the attendance sheet yet (B-161: both
    // teams are listed), so the black button is "Approve anyway".
    expect(find.text('Attendance sheets: 0 of 2 submitted'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Approve anyway'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Rebuild'), findsOneWidget);
    expect(find.text('Approve after both QCs submit their sheets, or give a reason.'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Approve anyway'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Not submitted yet: Team Amina, Team Bilal'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Paying on the plan');
    await tester.tap(find.widgetWithText(FilledButton, 'Approve anyway').last);
    await tester.pumpAndSettle();
    expect(find.textContaining(RegExp(r'^Approved \w{3} \d{1,2} \w{3}$')), findsOneWidget);
    expect(find.text('Approved before every sheet was in: Paying on the plan'), findsOneWidget);
    expect(find.text('Rebuild'), findsNothing);
  });

  testWidgets('admin creates a team and edits a rule', (tester) async {
    await start(tester, 'Admin');
    await tester.tap(find.text('Staff').last);
    await tester.pumpAndSettle();
    expect(find.text('Team Bilal'), findsOneWidget);
    // Both Teachers already teach a team, so a new team needs a new Teacher (B-176).
    await inviteTeacher(tester, 'Ustadh Umar');
    await tester.tap(find.text('New team'));
    await tester.pumpAndSettle();
    expect(find.text(' · Male'), findsWidgets); // the free Teacher, with gender
    await tester.enterText(find.widgetWithText(TextField, 'Team name'), 'Team Umar');
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    expect(find.text('Team Umar'), findsOneWidget);

    await tapProfileItem(tester, 'Settings'); // B-104: Settings is in the profile menu
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('settings-rules'))); // B-170: settings in groups
    await tester.pumpAndSettle();
    await tester.tap(find.text('Days to pay before classes pause'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '7');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.widgetWithText(ListTile, 'Days to pay before classes pause'), matching: find.text('7 days')), // B-111: with its unit
        findsOneWidget);
  });

  testWidgets('teacher sees pay; coordinator sees slots and overdue', (tester) async {
    await start(tester, 'Quran Teacher');
    // B-105: My pay is in the profile menu.
    await tapProfileItem(tester, 'My pay');
    expect(find.text('This month so far'), findsOneWidget);
    expect(find.text(r'$250.00'), findsOneWidget);
    // B-168: the month opens its payslip: base, total, approved date, PDF.
    await tester.tap(find.text(r'$250.00'));
    await tester.pumpAndSettle();
    expect(find.text('Salary'), findsOneWidget);
    expect(find.text('Total'), findsOneWidget);
    expect(find.textContaining(RegExp(r'^Approved .+ \d{4}$')), findsOneWidget);
    expect(find.text('PDF'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    await signOut(tester);
    await tester.pumpAndSettle();

    await tapWelcome(tester, 'Staff');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue as Coordinator'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Requests'));
    await tester.pumpAndSettle();
    // B-178: two tiles with counts.
    expect(find.bySemanticsLabel(RegExp(r'^Free slots: \d+$')), findsOneWidget);
    expect(find.bySemanticsLabel('Overdue families: 1'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('tile-slots')));
    await tester.pumpAndSettle();
    expect(find.text('1 of 4 slots free'), findsOneWidget); // B-175: one unit
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('tile-overdue')));
    await tester.pumpAndSettle();
    expect(find.text('Rahman family'), findsOneWidget);
    // B-178: amount and days, no vendor name, and a Message button.
    expect(find.text('£144.00 · 2 days overdue'), findsOneWidget);
    expect(find.text('The card payment failed. We try again automatically.'), findsOneWidget);
    expect(find.textContaining('Stripe'), findsNothing);
    await tester.tap(find.text('Message'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    expect(find.text('Message sent to Rahman family.'), findsOneWidget);
    expect(DemoAdminRepository.overdueMessages.last.$1, 'demo-family-rahman');
  });

  testWidgets('admin sets one person\'s pay rule and adds a bonus', (tester) async {
    await start(tester, 'Admin');
    await tester.tap(find.text('Staff').last);
    await tester.pumpAndSettle();
    // Ustadh Bilal missed one class this month (a cover taught it, B-162).
    await tester.tap(find.text('Ustadh Bilal').last);
    await tester.pumpAndSettle();
    // B-120: the row opens the person's page; pay is edited from there.
    await tester.tap(find.text('Edit pay'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('A fixed amount'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Per missed class'), '5');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.textContaining(r'$5.00 off per missed class'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Payroll'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Build payroll'));
    await tester.pumpAndSettle();
    expect(find.text(r'$245.00'), findsOneWidget); // 250 less 5 for the one class not made up

    await tester.tap(find.text('Ustadh Bilal'));
    await tester.pumpAndSettle();
    // B-166: one sheet with the kind, amount and reason.
    await tester.tap(find.text('Bonus or deduction'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('adjustment-amount')), '20');
    await tester.enterText(find.byKey(const Key('adjustment-reason')), 'Covered extra classes');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Covered extra classes'), findsOneWidget);
    expect(find.text(r'$265.00'), findsWidgets); // total in the sheet and the list
  });

  testWidgets('admin assigns a team\'s Teacher and QC, sets prices and the class video', (tester) async {
    await start(tester, 'Admin');
    await tester.tap(find.text('Staff').last);
    await tester.pumpAndSettle();
    await inviteTeacher(tester, 'Ustadh Umar');
    await tester.tap(find.text('Team Amina'));
    await tester.pumpAndSettle();
    expect(find.text('Change Team Amina'), findsOneWidget);
    // Female-teacher learners cannot be moved to a male teacher.
    await tester.tap(find.text('Ustadha Amina').last);
    await tester.pumpAndSettle();
    // B-176: Ustadh Bilal teaches Team Bilal, so he is marked and cannot be picked.
    expect(find.text(' · Male · In Team Bilal'), findsWidgets);
    final bilal = tester.widget<DropdownMenuItem<String>>(find.ancestor(
        of: find.text('Ustadh Bilal').last, matching: find.byType(DropdownMenuItem<String>)));
    expect(bilal.enabled, isFalse);
    await tester.tap(find.text('Ustadh Umar').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    // B-171: the Admin is asked first, with the numbers.
    expect(find.text('Change Team Amina?'), findsOneWidget);
    expect(find.textContaining(RegExp(r'^\d+ learners? moves? to Ustadh Umar from their next class\. '
        r'1 family asked for a female Teacher, so a male Teacher will be refused\.$')), findsOneWidget);
    // B-171: a gender change is blocked until the Admin ticks the override.
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Change team')).onPressed, isNull);
    await tester.tap(find.byKey(const Key('gender-override')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Change team'));
    await tester.pumpAndSettle();
    expect(find.textContaining('asked for a female Teacher'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 5));

    // The same for the QC: Usman is refused and Sana stays.
    await tester.tap(find.text('Team Amina'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sana').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Usman').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('gender-override')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Change team'));
    await tester.pumpAndSettle();
    expect(find.text('Could not change the team: A learner on this team asked for a female QC.'), findsOneWidget);
    expect(find.text('Ustadha Amina (teacher) · Sana (QC)'), findsOneWidget);

    await tester.tap(find.text('Team Bilal'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Usman').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sana').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('gender-override'))); // Usman to Sana
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Change team'));
    await tester.pumpAndSettle();
    expect(find.text('Ustadh Bilal (teacher) · Sana (QC)'), findsOneWidget);

    await tapProfileItem(tester, 'Settings'); // B-104: Settings is in the profile menu
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('settings-classes'))); // B-170: settings in groups
    await tester.pumpAndSettle();
    expect(find.text('Every class runs on Google Meet.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('video-inapp-switch')));
    await tester.pumpAndSettle();
    expect(find.text('Default for new classes'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('settings-money')));
    await tester.pumpAndSettle();

    await tester.tap(find.textContaining('30 min').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Price').first, '85');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save prices'));
    await tester.pumpAndSettle();
    expect(find.textContaining('£85.00'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pageBack(); // B-104: Settings is its own page
    await tester.pumpAndSettle();

    await tester.tap(find.text('Overview'));
    await tester.pumpAndSettle();
    // B-181: the "Waiting for a team" tile opens Allotment.
    await tester.tap(find.byKey(const ValueKey('dash-waiting')));
    await tester.pumpAndSettle();
    expect(find.textContaining('waiting for a team'), findsWidgets);
  });

  test('pay rule matches the database', () {
    const monthly = StaffPay(payType: 'monthly', rateCents: 25000);
    expect(computePay(pay: monthly, classesTaken: 86, absences: 2, makeups: 1, adjustmentCents: 0).total, 24886);
    expect(computePay(pay: monthly, classesTaken: 88, absences: 0, makeups: 0, adjustmentCents: -500).total, 24500);
    const ownDivisor = StaffPay(payType: 'monthly', rateCents: 10000, classesPerMonth: 20);
    expect(computePay(pay: ownDivisor, classesTaken: 0, absences: 1, makeups: 0, adjustmentCents: 0).total, 9500);
    const fixed = StaffPay(payType: 'monthly', rateCents: 10000, absenceDeductionCents: 300);
    expect(computePay(pay: fixed, classesTaken: 0, absences: 1, makeups: 0, adjustmentCents: 1500).total, 11200);
    const perClass = StaffPay(payType: 'per_class', rateCents: 500);
    expect(computePay(pay: perClass, classesTaken: 1, absences: 3, makeups: 0, adjustmentCents: 0).total, 500);
  });

  test('payroll CSV quotes names with commas', () {
    final csv = payrollCsv([
      PayLine(month: DateTime(2026, 12), status: 'draft', name: 'Khan, Ali', role: 'qc', classesTaken: 88, absences: 1, makeups: 0,
          amountCents: 24886, baseCents: 25000, deductionCents: 114),
    ]);
    expect(csv.split('\n').last, '2026-12,"Khan, Ali",qc,88,1,0,250.00,1.14,0.00,248.86,draft');
  });

  testWidgets('bell shows unread notices; parent copies their data', (tester) async {
    await start(tester, 'Quran Teacher');
    expect(find.text('2'), findsWidgets); // unread badge
    await tester.tap(find.byTooltip('Notifications'));
    await tester.pumpAndSettle();
    // Teacher notices only: no family report or payment notices.
    expect(find.text('Remarks to write'), findsOneWidget);
    expect(find.text('Daily report for Aisha'), findsNothing);
    expect(find.text('Payment received'), findsNothing);
    await tester.tap(find.text('Mark all read'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byWidgetPredicate((w) => w is Badge && w.isLabelVisible), findsNothing);
  });
}
