// Office UX pass (backlog_ux B-111, B-112, B-159, B-166, B-171, B-177,
// B-181, B-243 and others). Nothing here depends on the time of day: counts
// are compared with the demo's own lists, and times are matched by pattern.
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/core/clock.dart';
import 'package:rattil/data/admin_repository.dart';
import 'package:rattil/data/billing_repository.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/data/oversight_repository.dart';
import 'package:rattil/features/admin/admin_screens.dart';
import 'package:rattil/features/office/oversight_screens.dart';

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
}
