import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/data/oversight_repository.dart';
import 'package:rattil/features/office/oversight_screens.dart';
import 'shell_helpers.dart';

void main() {
  setUp(DemoOversightRepository.resetForTests);

  Future<void> start(WidgetTester tester, String entry, String role, {Size size = const Size(1200, 3000)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(ProviderScope(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
      child: const RattilApp(),
    ));
    await tapWelcome(tester, entry);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue as $role'));
    await tester.pumpAndSettle();
    await enterClasses(tester);
  }

  Finder tab(String label) => find.descendant(of: find.byType(NavigationBar), matching: find.text(label));

  test('a class\'s stage from the start time, the link and the report', () {
    final start = DateTime.utc(2026, 12, 21, 16);
    MonitorClass c({String? url, DateTime? report, String? mark}) => MonitorClass(
        sessionId: 'x', startsAt: start, endsAt: start.add(const Duration(minutes: 30)), status: 'scheduled',
        studentName: 'Aisha', course: 'Nazra', teamId: 't', teamName: 'T', meetUrl: url, reportSentAt: report, studentMark: mark);
    expect(c().stage(start.subtract(const Duration(minutes: 5))), MonitorStage.upcoming);
    expect(c().stage(start.add(const Duration(minutes: 2))), MonitorStage.upcoming);
    expect(c().stage(start.add(const Duration(minutes: 6))), MonitorStage.lateStart);
    expect(c(url: 'u').stage(start.add(const Duration(minutes: 6))), MonitorStage.live);
    expect(c().stage(start.add(const Duration(hours: 1))), MonitorStage.notStarted);
    expect(c(url: 'u', mark: 'present').stage(start.add(const Duration(hours: 1))), MonitorStage.reportDue);
    expect(c(url: 'u', mark: 'present').stage(start.add(const Duration(hours: 13))), MonitorStage.reportOverdue);
    expect(c(url: 'u', report: start).stage(start.add(const Duration(hours: 13))), MonitorStage.done);

    const s = QcScore(teamId: 't', teamName: 'T', classes: 10, startedOnTime: 8, startedLate: 2, attendanceMarked: 10, reportsSent: 9, complaintsOverdue: 1);
    expect(s.onTimePct, 80);
    expect(s.score, 85); // (80 + 100 + 90) / 3 - 5
    expect(periodRange(ScorePeriod.lastWeek, DateTime(2026, 12, 23)), (DateTime(2026, 12, 14), DateTime(2026, 12, 20)));
  });

  testWidgets('coordinator watches classes and reminds a late QC', (tester) async {
    await start(tester, 'Staff', 'Coordinator');
    // B-177: the day label names the date too.
    expect(find.textContaining(RegExp(r'^Today · \w{3} \d{1,2} \w{3}$')), findsOneWidget);
    expect(find.textContaining('Team Bilal'), findsWidgets);
    // B-177: the "Late or missed" tile is the filter.
    await tester.tap(find.byKey(const ValueKey('monitor-tile-lateOrMissed')));
    await tester.pumpAndSettle();
    // B-133: the late start shows its minutes.
    expect(find.textContaining(RegExp(r'^Late start · \d+ min$')), findsWidgets);
    await tester.tap(find.text('Remind QC').first);
    await tester.pumpAndSettle();
    // B-159: the field starts with the suggestion; the button says what it does.
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller!.text, contains('Please'));
    await tester.tap(find.text('Send reminder'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Reminder sent to'), findsOneWidget);
    // B-159: the card says who reminded, and Remind QC rests for 10 minutes.
    expect(find.textContaining(RegExp(r'^Reminded \d{1,2}:\d{2} [AP]M by Nadia$')), findsOneWidget);
    expect(tester.widget<TextButton>(find.widgetWithText(TextButton, 'Remind QC').first).onPressed, isNull);
    expect(DemoOversightRepository.nudges, hasLength(1));

    await tester.tap(tab('QCs'));
    await tester.pumpAndSettle();
    expect(find.text('Usman'), findsOneWidget);
    expect(find.text('Sana'), findsOneWidget);
    await tester.tap(find.text('Usman'));
    await tester.pumpAndSettle();
    expect(find.text('Started late'), findsOneWidget);
    expect(find.text('Remind Usman'), findsOneWidget);
  });

  testWidgets('admin has Classes, QCs and the reports link', (tester) async {
    await start(tester, 'Admin', 'Admin');
    await tester.tap(find.text('Reports'));
    await tester.pumpAndSettle();
    expect(find.text('Daily'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(tab('QCs')); // B-185: one name for both roles
    await tester.pumpAndSettle();
    await tester.tap(find.text('Last week'));
    await tester.pumpAndSettle();
    expect(find.text('Team Amina · 3 learners'), findsOneWidget);
    // The class count has its own line (B-163); last week is over, so no "so far".
    expect(find.textContaining(RegExp(r'^10 classes( · |$)')), findsOneWidget);
  });

  testWidgets('oversight screens fit a phone', (tester) async {
    await start(tester, 'Staff', 'Coordinator', size: const Size(360, 780));
    await tester.drag(find.byType(ListView).first, const Offset(0, -600));
    await tester.pumpAndSettle();
    await tester.tap(tab('QCs'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Usman'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).first, const Offset(0, -800));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
