// QA verify, round 4, final pass (docs/team/qa_verify_r4.md, "Round 4
// verification"). Probes for criteria the developers' tests did not cover.
// Each test states the CORRECT behaviour; a failing test is a listed finding.
import 'package:clock/clock.dart' as package_clock;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/core/clock.dart';
import 'package:rattil/core/roles.dart';
import 'package:rattil/core/session.dart';
import 'package:rattil/core/theme.dart';
import 'package:rattil/core/formats.dart';
import 'package:rattil/data/classes_repository.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/data/oversight_repository.dart';
import 'package:rattil/data/qc_repository.dart';
import 'package:rattil/data/reports_repository.dart';
import 'package:rattil/data/sample_data.dart';
import 'package:rattil/features/qc/team_attendance_screen.dart';
import 'package:rattil/features/qc/attendance_sheet.dart';
import 'package:rattil/features/qc/start_class_sheet.dart';
import 'package:rattil/features/teacher/lesson_log_screen.dart';
import 'package:rattil/shared/class_actions.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'shell_helpers.dart' as shell;

void main() {
  package_clock.Clock? saved;
  setUp(() {
    saved = debugClockOverride;
    SharedPreferences.setMockInitialValues({});
    DemoClassChanges.resetForTests();
  });
  tearDown(() => debugSetClock(saved));

  const parent = AppUser(id: 'demo-parent', name: 'Ahmed Khan', role: AppRole.parent, demo: true);
  const learner = AppUser(id: 'demo-learner', name: 'Aisha', role: AppRole.learner, demo: true);
  const teacher = AppUser(id: 'demo-teacher', name: 'Ustadha Amina', role: AppRole.teacher, demo: true);
  const qc = AppUser(id: 'demo-qc', name: 'Sana', role: AppRole.qc, demo: true);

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
    await shell.enterClasses(tester);
  }

  Finder tab(String label) => find.descendant(of: find.byType(NavigationBar), matching: find.text(label));

  // R4-1 (B-274), criterion 1: after Cancel this class, the Timetable shows
  // the class as "Cancelled · makeup pending" (the developer's test checks
  // only the message).
  testWidgets('R4-1 a cancelled class shows Cancelled · makeup pending on the Timetable', (tester) async {
    debugSetClock(package_clock.Clock.fixed(DateTime.utc(2026, 12, 22, 7)));
    await start(tester, parent);
    final now = clock.now();
    final c = SampleData.classesBetween(now.add(const Duration(days: 2)), now.add(const Duration(days: 9))).first;
    openClassActions(tester.element(find.byType(NavigationBar)), c);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel this class'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Cancel class'));
    await tester.pumpAndSettle();
    expect(find.text('Class cancelled. A coordinator will book a makeup class.'), findsOneWidget);
    expect(find.textContaining('Using "ref"'), findsNothing);
    await tester.tap(tab('Timetable'));
    await tester.pumpAndSettle();
    final day = c.startsAt.toLocal();
    final monday = DateTime(now.toLocal().year, now.toLocal().month, now.toLocal().day - now.toLocal().weekday + 1);
    if (!DateTime(day.year, day.month, day.day).isBefore(DateTime(monday.year, monday.month, monday.day + 7))) {
      await tester.tap(find.byTooltip('Next week'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.byKey(ValueKey('day-${day.weekday}')));
    await tester.pumpAndSettle();
    expect(find.text('Cancelled · makeup pending'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  // R4-1 criterion 3: Write remarks (Teacher), Start class and Attendance
  // (QC) open from the page under the closed sheet.
  testWidgets('R4-1 Teacher Write remarks opens from the class sheet', (tester) async {
    debugSetClock(package_clock.Clock.fixed(DateTime.utc(2026, 12, 22, 16, 8)));
    await start(tester, teacher);
    final c = SampleData.todayClasses().firstWhere((c) => !c.startsAt.isAfter(clock.now()) && c.status == 'scheduled');
    openClassActions(tester.element(find.byType(NavigationBar)), c);
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(ClassActionsSheet), matching: find.textContaining('remarks')));
    await tester.pumpAndSettle();
    expect(find.byType(ClassActionsSheet), findsNothing);
    expect(find.byType(LessonLogScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final (label, type) in [('Start class', StartClassSheet), ('Attendance', AttendanceSheet)]) {
    testWidgets('R4-1 QC $label opens from the class sheet', (tester) async {
      debugSetClock(package_clock.Clock.fixed(DateTime.utc(2026, 12, 22, 16, 8)));
      await start(tester, qc);
      final c = SampleData.todayClasses().firstWhere((c) => c.endsAt.isAfter(clock.now()) && c.status == 'scheduled'
          && !clock.now().isBefore(c.startsAt.subtract(const Duration(minutes: 15))));
      openClassActions(tester.element(find.byType(NavigationBar)), c);
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byType(ClassActionsSheet), matching: find.text(label)));
      await tester.pumpAndSettle();
      expect(find.byType(ClassActionsSheet), findsNothing);
      expect(find.byType(type), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  // R4-11 (B-037), criterion "such a class shows 'Cancelled by the academy ·
  // free makeup' on every role's Today": the Learner's Today. Its next-class
  // card takes today's first class that has not ended, whatever its status,
  // so an academy-cancelled class shows as a normal class with Join class.
  testWidgets('R4-11 the Learner\'s Today does not offer Join for a class the academy cancelled', (tester) async {
    debugSetClock(package_clock.Clock.fixed(DateTime.utc(2026, 12, 22, 16, 8)));
    final mine = SampleData.todayClasses().where((c) => c.studentName == 'Aisha').first;
    await DemoOversightRepository().cancelByAcademy(mine.id, 'Late start');
    await start(tester, learner);
    final items = DemoClassChanges.apply(SampleData.todayClasses());
    expect(items.firstWhere((c) => c.id == mine.id).status, 'cancelled_academy', reason: 'fixture');
    // Either the card says the class will not run, or it shows another class.
    final saysCancelled = find.textContaining('Cancelled by the academy').evaluate().isNotEmpty;
    final joinForIt = find.text('Join class').evaluate().isNotEmpty &&
        find.text('Today, ${localTime(mine.startsAt)}').evaluate().isNotEmpty;
    expect(saysCancelled || !joinForIt, isTrue,
        reason: 'the Learner\'s Today shows the cancelled ${localTime(mine.startsAt)} class with Join class');
    expect(tester.takeException(), isNull);
  });

  // R4-6 (B-279) with R4-5 (B-278): the server and the demo use UTC months,
  // the Team screen uses the phone's month. A QC in Pakistan (UTC+5) ends
  // the night shift after midnight: from 00:00 to 05:00 PKT on the 1st the
  // screen offers Submit for the month just ended, and the server refuses
  // it with "This month can be submitted from 1 January." Only meaningful
  // on a clock ahead of UTC: run with TZ=Asia/Karachi.
  testWidgets('R4-6 Submit is not offered before the server lets the month submit (TZ=Asia/Karachi)', (tester) async {
    if (DateTime(2027, 1, 1).timeZoneOffset.inMinutes <= 0) {
      markTestSkipped('needs a phone clock ahead of UTC (TZ=Asia/Karachi)');
      return;
    }
    DemoReportsRepository.resetForTests();
    DemoQcRepository.resetForTests();
    // 00:30 on 1 January in Pakistan is 19:30 on 31 December in UTC.
    debugSetClock(package_clock.Clock.fixed(DateTime(2027, 1, 1, 0, 30)));
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [initialUserProvider.overrideWithValue(qc)],
      child: MaterialApp(theme: RattilTheme.light(), home: const Scaffold(body: TeamAttendanceScreen())),
    ));
    await tester.pumpAndSettle();
    final repo = DemoReportsRepository();
    final now = clock.now().toUtc();
    for (final r in await repo.month(DateTime.utc(2026, 12))) {
      if (r.studentMark == null && r.startsAt.isBefore(now)) await repo.recordAttendance(r.sessionId, 'student', 'present');
    }
    await tester.tap(find.byTooltip('Previous month'));
    await tester.pumpAndSettle();
    final submit = find.widgetWithText(FilledButton, 'Submit');
    if (submit.evaluate().isNotEmpty) {
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      final confirm = find.widgetWithText(FilledButton, 'Submit');
      if (confirm.evaluate().isNotEmpty) {
        await tester.tap(confirm.last);
        await tester.pumpAndSettle();
      }
    }
    expect(find.textContaining('can be submitted from'), findsNothing,
        reason: 'the screen offered Submit and the server refused it on 1 January');
  });
}
