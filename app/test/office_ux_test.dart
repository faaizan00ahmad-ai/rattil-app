// Office UX pass (backlog_ux B-111, B-112, B-159, B-166, B-171, B-177,
// B-181, B-243 and others). Nothing here depends on the time of day: counts
// are compared with the demo's own lists, and times are matched by pattern.
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/core/clock.dart';
import 'package:rattil/data/admin_repository.dart';
import 'package:rattil/core/roles.dart';
import 'package:rattil/data/billing_repository.dart';
import 'package:rattil/data/complaints_repository.dart';
import 'package:rattil/shared/complaints_screen.dart';
import 'package:rattil/data/consents_repository.dart';
import 'package:rattil/features/admin/consents_screen.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/data/oversight_repository.dart';
import 'package:rattil/features/admin/admin_screens.dart';
import 'package:rattil/features/auth/login_screen.dart' show signInErrorText;
import 'package:rattil/features/office/oversight_screens.dart';
import 'package:rattil/shared/payslip_screen.dart';

import 'shell_helpers.dart';

void main() {
  setUp(DemoOversightRepository.resetForTests);

  Future<void> start(WidgetTester tester, {Size size = const Size(1200, 3000)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(ProviderScope(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
      child: const RattilApp(),
    ));
    await tester.tap(find.text('Admin'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue as Admin'));
    await tester.pumpAndSettle();
    await enterClasses(tester);
  }

  int tileValue(WidgetTester tester, String key) => tester.widget<CountTile>(find.byKey(ValueKey(key))).value;

  testWidgets('B-243: the dashboard counts are the demo lists\' own', (tester) async {
    await start(tester);
    final repo = DemoAdminRepository();
    final now = clock.now();
    final today = DateTime(now.year, now.month, now.day);
    final classes = await DemoOversightRepository().classes(today, today.add(const Duration(days: 1)));
    expect(tileValue(tester, 'dash-classes'), classes.length);
    expect(tileValue(tester, 'dash-overdue'), (await repo.overdue()).length);
    expect(tileValue(tester, 'dash-waiting'), DemoBillingStore.zaid == 'waiting' ? 1 : 0);
    final teams = await repo.teams();
    expect(tileValue(tester, 'dash-learners'), teams.fold<int>(0, (t, x) => t + x.learners));
    // B-181: one money card per currency, and free slots with a bar.
    expect(find.byKey(const ValueKey('money-GBP')), findsOneWidget);
    expect(find.byKey(const ValueKey('money-USD')), findsOneWidget);
    expect(find.byType(FreeSlotsRow), findsWidgets);
    // B-112: the tiles are buttons with a label.
    expect(find.bySemanticsLabel(RegExp(r'^Overdue families: \d+$')), findsOneWidget);
  });

  testWidgets('B-181: the Overdue families tile opens its list', (tester) async {
    await start(tester);
    await tester.tap(find.byKey(const ValueKey('dash-overdue')));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'Overdue families'), findsOneWidget);
  });

  testWidgets('B-177: the Late or missed tile opens the monitor filtered', (tester) async {
    await start(tester);
    await tester.tap(find.byKey(const ValueKey('dash-late')));
    await tester.pumpAndSettle();
    final tile = tester.widget<CountTile>(find.byKey(const ValueKey('monitor-tile-lateOrMissed')));
    expect(tile.selected, isTrue);
  });

  test('B-177: the tiles filter by stage', () {
    expect(monitorShows(MonitorFilter.lateOrMissed, MonitorStage.lateStart), isTrue);
    expect(monitorShows(MonitorFilter.lateOrMissed, MonitorStage.done), isFalse);
    expect(monitorShows(MonitorFilter.live, MonitorStage.live), isTrue);
    expect(monitorShows(MonitorFilter.done, MonitorStage.done), isTrue);
    expect(monitorShows(MonitorFilter.all, MonitorStage.upcoming), isTrue);
    final now = DateTime(2026, 12, 22, 21);
    expect(monitorDayLabel(DateTime(2026, 12, 22), now), 'Today · Tue 22 Dec');
    expect(monitorDayLabel(DateTime(2026, 12, 21), now), 'Yesterday · Mon 21 Dec');
  });

  test('B-159: a reminder rests the button for 10 minutes', () {
    final sent = DateTime.utc(2026, 12, 22, 21);
    final n = ClassNudge(sentAt: sent, by: 'Nadia');
    expect(n.recent(sent.add(const Duration(minutes: 9))), isTrue);
    expect(n.recent(sent.add(const Duration(minutes: 10))), isFalse);
  });

  test('B-166: a pay line says how it was worked out', () {
    PayLine line({String type = 'monthly', int rate = 25000, int base = 25000, int ded = 0, int missed = 0, int classes = 88}) => PayLine(
        month: DateTime(2026, 12), status: 'draft', name: 'A', role: 'teacher', classesTaken: classes, absences: missed, makeups: 0,
        amountCents: base - ded, baseCents: base, deductionCents: ded, payType: type, rateCents: rate);
    expect(payLineWorking(line(ded: 227, missed: 2)), r'Salary $250.00 · 2 missed × $1.14 = −$2.27');
    expect(payLineWorking(line()), r'Salary $250.00');
    expect(payLineWorking(line(type: 'per_class', rate: 1000, base: 18000, classes: 18)), r'18 classes × $10.00 = $180.00');
    expect(payrollStatusText(const []), 'Not built yet');
  });
  testWidgets('B-030: a Teacher moved off their team can be ended, and is not offered for a team', (tester) async {
    await start(tester);
    await tester.tap(find.text('Staff').last);
    await tester.pumpAndSettle();
    // Bilal is on Team Bilal, so ending him is refused with what to do.
    await tester.tap(find.text('Ustadh Bilal').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('End employment'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Move Ustadh Bilal off Team Bilal first'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    // A new Teacher takes Team Bilal.
    await tester.tap(find.text('Invite staff'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Full name'), 'Ustadh Umar');
    await tester.enterText(find.widgetWithText(TextFormField, 'Email'), 'umar@example.com');
    await tester.tap(find.text('Send invite'));
    await tester.pumpAndSettle();
    // B-121: the amount starts empty and is required.
    expect(find.text('Enter the agreed amount'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextFormField, 'Monthly salary'), '240');
    await tester.tap(find.text('Send invite'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Team Bilal'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ustadh Bilal').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ustadh Umar').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Change team'));
    await tester.pumpAndSettle();

    // Now Bilal can be ended; he shows as Ended.
    await tester.tap(find.text('Ustadh Bilal').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('End employment'));
    await tester.pumpAndSettle();
    expect(find.text("End Ustadh Bilal's employment?"), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'End employment'));
    await tester.pumpAndSettle();
    expect(find.text('Ended'), findsOneWidget);
    expect(find.text('Reactivate'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byKey(const ValueKey('staff-t2')), matching: find.text('Ended')), findsOneWidget);

    // He is no longer offered for a team.
    await tester.tap(find.text('Team Bilal'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ustadh Umar').last);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(DropdownMenuItem<String>, 'Ustadh Bilal'), findsNothing);
  });

  test('B-171: the team change says how many learners move and who asked for a female teacher', () {
    const team = TeamInfo(id: 't', name: 'Team Amina', teacherName: 'Ustadha Amina', qcName: 'Sana', teacherGender: 'female', learners: 3, teacherId: 'a', qcId: 'b');
    const umar = StaffMember(id: 'u', name: 'Ustadh Umar', role: 'teacher', gender: 'male');
    expect(teamChangeText(team, const TeamImpact(learners: 3, familiesFemaleTeacher: 1), teacher: umar),
        '3 learners move to Ustadh Umar from their next class. 1 family asked for a female Teacher, so a male Teacher will be refused.');
    expect(teamChangeText(team, const TeamImpact(learners: 1), teacher: umar), '1 learner moves to Ustadh Umar from their next class.');
  });
  test('B-111: the app\'s setting ranges are the database\'s', () {
    final sql = File('../supabase/migrations/20261264000100_office_ux.sql').readAsStringSync();
    final found = {
      for (final m in RegExp(r"when '(\w+)' then array\[(\d+), (\d+)\]").allMatches(sql))
        m[1]!: (int.parse(m[2]!), int.parse(m[3]!)),
    };
    expect(found, settingRanges);
  });

  test('B-111: the demo refuses a number out of range, as the database does', () async {
    final repo = DemoAdminRepository();
    await expectLater(repo.saveSetting('grace_days', 31), throwsA(isA<StateError>()));
    await repo.saveSetting('grace_days', 30);
  });

  test('B-171: the price confirm says how many families and from when', () {
    final now = DateTime(2026, 12, 23, 10);
    expect(planChangeText(2, now),
        'New price for new sign-ups now. 2 families already paying get a notice and pay it from their renewal on or after Fri 22 Jan.');
    expect(planChangeText(0, now), 'New price for new sign-ups now. No family is paying for this plan yet.');
  });

  testWidgets('B-111: a rule opens a number sheet with its unit, range and value', (tester) async {
    await start(tester);
    await tapProfileItem(tester, 'Settings');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('settings-rules')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Days to pay before classes pause'));
    await tester.pumpAndSettle();
    expect(find.text('From 0 to 30'), findsOneWidget);
    expect(find.text('days'), findsOneWidget);
    final field = tester.widget<TextField>(find.descendant(of: find.byKey(const Key('setting-value')), matching: find.byType(TextField)));
    expect(field.keyboardType, TextInputType.number);
    expect(field.controller!.text, isNotEmpty);
    await tester.enterText(find.byKey(const Key('setting-value')), '45');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a whole number from 0 to 30'), findsOneWidget);
  });
  testWidgets('B-112: monitor rows and QC score cards are announced', (tester) async {
    final handle = tester.ensureSemantics();
    await start(tester);
    await tester.tap(find.text('Classes').last);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(RegExp(r', Team (Bilal|Amina), ')), findsWidgets);
    expect(find.bySemanticsLabel(RegExp(r'^Late or missed: \d+$')), findsOneWidget);
    await tester.tap(find.text('QCs').last);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(RegExp(r'^Usman, Team Bilal, score ')), findsOneWidget);
    handle.dispose();
  });
  test('B-185: consents search by learner or family, and the withdrawn filter', () {
    final given = DateTime.utc(2026, 12, 1);
    final items = [
      Consent(id: '1', kind: 'recording', learner: 'Aisha', family: 'Khan family', policyVersion: 'v1', givenAt: given),
      Consent(id: '2', kind: 'recording', learner: 'Zaid', family: 'Rahman family', policyVersion: 'v1', givenAt: given,
          withdrawnAt: given.add(const Duration(days: 3))),
    ];
    expect(filterConsents(items, 'rahman').map((c) => c.learner), ['Zaid']);
    expect(filterConsents(items, 'AIS').map((c) => c.learner), ['Aisha']);
    expect(filterConsents(items, '', withdrawnOnly: true).map((c) => c.learner), ['Zaid']);
  });
  test('B-168: the payslip lists the base, each missed date, bonuses and the total; it makes a PDF', () async {
    final l = PayLine(month: DateTime(2026, 11), status: 'approved', name: 'Ustadh Bilal', role: 'teacher', classesTaken: 86,
        absences: 2, makeups: 0, amountCents: 26773, baseCents: 25000, deductionCents: 227, adjustmentCents: 2000,
        approvedAt: DateTime(2026, 12, 2, 10));
    final p = payslipRows(l, [PayAbsence(startsAt: DateTime(2026, 11, 10, 18), learner: 'Ibrahim')],
        const [PayAdjustment(id: 'a', staffId: 's', amountCents: 2000, note: 'Covered extra classes')]);
    expect(p.rows.first, ('Salary', r'$250.00'));
    expect(p.rows, contains((r'2 missed, not made up × $1.14', r'−$2.27')));
    expect(p.rows.any((r) => r.$1.contains('Missed Tue 10 Nov · Ibrahim')), isTrue);
    expect(p.rows, contains(('Bonus: Covered extra classes', r'+$20.00')));
    expect(p.total, r'$267.73');
    final bytes = await payslipPdf(l, p, withFonts: false);
    expect(String.fromCharCodes(bytes.take(4)), '%PDF');
    expect(payslipFileName(l), 'Rattil-payslip-2026-11.pdf');
  });
  test('B-179: inbox tabs by role; an escalation is one row with the staff note', () {
    expect(complaintBoxLabels(AppRole.coordinator, 3), ('For me (3)', 'With others', 'Closed'));
    expect(complaintBoxLabels(AppRole.admin, 1), ('Escalated to me (1)', 'All open', 'Closed'));
    final at = DateTime.utc(2026, 12, 22, 9);
    final rows = timelineRows([
      ComplaintEvent(action: 'raised', at: at, note: 'Late again'),
      ComplaintEvent(action: 'escalated', at: at.add(const Duration(hours: 1)), note: 'Teacher keeps joining late', isPublic: false),
      ComplaintEvent(action: 'escalated', at: at.add(const Duration(hours: 1)), note: 'Passed to our senior team.'),
    ]);
    expect(rows, hasLength(2));
    expect(rows.last.event.note, 'Passed to our senior team.');
    expect(rows.last.staffNote, 'Teacher keeps joining late');
  });

  test('B-180: the next step is Acknowledge, then Reply, then Resolve; the lateness week is Monday to Sunday', () {
    final c = Complaint(id: 'x', status: 'open', category: 'timing', priority: 'normal', level: 1, createdAt: DateTime(2026, 12, 23, 10));
    expect(complaintNextStep(c, const []), 'acknowledge');
    final ack = c.copyWith(acknowledgedAt: DateTime(2026, 12, 23, 11));
    expect(complaintNextStep(ack, const []), 'reply');
    expect(complaintNextStep(ack, [ComplaintEvent(action: 'replied', at: DateTime(2026, 12, 23, 12))]), 'resolve');
    expect(complaintWeek(DateTime(2026, 12, 23, 10)), (DateTime(2026, 12, 21), DateTime(2026, 12, 28)));
  });

  testWidgets('B-179: the Admin sees "Escalated to me", "All open" and a priority pill', (tester) async {
    await start(tester);
    await tester.tap(find.byKey(const ValueKey('dash-complaints')));
    await tester.pumpAndSettle();
    expect(find.textContaining(RegExp(r'^Escalated to me \(\d+\)$')), findsOneWidget);
    await tester.tap(find.text('All open'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Aisha ·').first);
    await tester.pumpAndSettle();
    expect(find.textContaining(RegExp(r'^Priority: ')), findsOneWidget);
  });
  test('B-030: a banned login reads "This account is turned off"', () {
    expect(signInErrorText('User is banned'), 'This account is turned off. Contact the academy.');
    expect(signInErrorText('Invalid login credentials'), 'Invalid login credentials');
  });
  testWidgets('nothing overflows at 360 x 780 on the new office screens', (tester) async {
    await start(tester, size: const Size(360, 780));
    expect(tester.takeException(), isNull); // Overview
    await tester.scrollUntilVisible(find.byKey(const ValueKey('dash-overdue')), 150, scrollable: find.byType(Scrollable).last);
    await tester.tap(find.byKey(const ValueKey('dash-overdue')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull); // Overdue families
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Classes').last);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull); // monitor tiles
    await tester.tap(find.text('Payroll').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Build payroll'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull); // payroll lines
    await tester.scrollUntilVisible(find.text('Ustadh Bilal'), 150, scrollable: find.byType(Scrollable).last);
    // The floating nav bar may cover the row: open it through its tile.
    tester.widget<ListTile>(find.ancestor(of: find.text('Ustadh Bilal').first, matching: find.byType(ListTile))).onTap!();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bonus or deduction'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull); // adjustment sheet
    await tester.tapAt(const Offset(180, 40));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(180, 40));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Staff').last);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull); // staff rows
    await tester.scrollUntilVisible(find.text('Ustadh Bilal'), 150, scrollable: find.byType(Scrollable).last);
    tester.widget<ListTile>(find.ancestor(of: find.text('Ustadh Bilal').last, matching: find.byType(ListTile))).onTap!();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull); // person page
  });
}
