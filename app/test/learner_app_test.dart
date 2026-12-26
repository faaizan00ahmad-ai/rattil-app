import 'package:clock/clock.dart' as package_clock;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/core/clock.dart';
import 'package:rattil/core/demo_people.dart';
import 'package:rattil/data/classes_repository.dart';
import 'package:rattil/data/homework_repository.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/data/notifications_repository.dart';
import 'package:rattil/data/sample_data.dart';
import 'package:rattil/features/learner/learner_tabs.dart';
import 'package:rattil/features/qc/class_report_screen.dart';
import 'package:rattil/shared/reports_list.dart';

import 'shell_helpers.dart';

void main() {
  // B-199: Home and Homework show this week's homework. The demo's QC has
  // sent the reports up to two school days ago, so this week has homework
  // from Saturday on: run these on the coming Saturday, at the time of day
  // it is now (still ticking), whatever the day of the week.
  package_clock.Clock? saved;
  setUp(() {
    saved = debugClockOverride;
    final now = clock.now();
    final saturday = calendarDays(now, (DateTime.saturday - now.weekday) % 7);
    final started = DateTime.now();
    debugSetClock(package_clock.Clock(() => saturday.add(DateTime.now().difference(started))));
  });
  tearDown(() => debugSetClock(saved));

  Future<void> open(WidgetTester tester, {Size size = const Size(1200, 3000)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(ProviderScope(overrides: [appDatabaseProvider.overrideWithValue(db)], child: const RattilApp()));
    await tester.pumpAndSettle();
  }

  Future<void> signIn(WidgetTester tester, String entry, String login, String password) async {
    await tapWelcome(tester, entry);
    await tester.pumpAndSettle();
    final learner = entry == 'I am a Learner';
    await tester.enterText(find.widgetWithText(TextField, learner ? 'Username' : 'Email'), login);
    await tester.enterText(find.widgetWithText(TextField, learner ? 'PIN' : 'Password'), password);
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();
    await enterClasses(tester);
  }

  Finder tab(String label) => find.descendant(of: find.byType(NavigationBar), matching: find.text(label));

  test('courses are found by stored or shown name', () {
    expect(courseOf('noorani_qaida')?.label, 'Noorani Qaida');
    expect(courseOf('Nazra'), isNotNull);
    expect(courseOf('Tajweed')?.dbName, 'tajweed');
    expect(courseOf('cooking'), isNull);
  });

  testWidgets('the learner\'s Home, Homework and Progress', (tester) async {
    await open(tester);
    await signIn(tester, 'I am a Learner', 'aisha', demoPin);
    await expectHomeGreets(tester, 'Aisha');
    for (final t in ['Today', 'Homework', 'Progress', 'Timetable', 'Messages']) {
      expect(tab(t), findsOneWidget);
    }
    // R5-6: the demo class waits for the QC to start it.
    expect(find.text('Waiting for the QC'), findsOneWidget);
    expect(find.text('My homework'), findsOneWidget);
    expect(find.textContaining('This month:'), findsOneWidget);
    expect(find.textContaining('Last class'), findsOneWidget);

    // Homework: mark the newest one done, then undo it.
    await tester.tap(find.text('I\'ve done it'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Well done'), findsOneWidget);
    expect(find.textContaining('Done '), findsOneWidget);
    await tester.tap(tab('Homework'));
    await tester.pumpAndSettle();
    expect(find.textContaining('This week: 1 of '), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.textContaining('This week: 0 of '), findsOneWidget);

    await tester.tap(tab('Progress'));
    await tester.pumpAndSettle();
    expect(find.text('My Quran journey'), findsOneWidget);
    expect(find.text('Now'), findsOneWidget); // on Noorani Qaida
    expect(find.textContaining('My stars'), findsOneWidget);
    expect(find.textContaining('Up to:'), findsOneWidget);
    await tester.tap(find.text('All my lessons and reports'));
    await tester.pumpAndSettle();
    expect(find.text('Daily'), findsOneWidget);
    expect(find.textContaining('Yusuf'), findsNothing);
  });

  testWidgets('homework done reaches the QC, the parent and the Teacher', (tester) async {
    await open(tester);
    await signIn(tester, 'I am a Learner', 'aisha', demoPin);
    await tester.tap(find.text('I\'ve done it'));
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(tester.element(find.byType(NavigationBar)));
    final done = (await container.read(homeworkChecksProvider.future)).keys.single;
    await signOut(tester);
    await tester.pumpAndSettle();

    // The QC's next daily report shows it and picks "Done".
    await signIn(tester, 'Staff', 'sana@rattil.demo', demoPassword);
    expect((await DemoNotificationsRepository().recent()).first.title, 'Aisha did the homework');
    final today = SampleData.todayClasses().firstWhere((c) => c.studentName == 'Aisha');
    ClassReportScreen.open(tester.element(find.byType(NavigationBar)), today);
    await tester.pumpAndSettle();
    expect(find.textContaining('Aisha marked it done'), findsOneWidget);
    final chip = tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Done'));
    expect(chip.selected, isTrue);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await signOut(tester);
    await tester.pumpAndSettle();

    // The parent's report shows who marked it.
    await signIn(tester, 'I am a Parent', 'ahmed@rattil.demo', demoPassword);
    Navigator.of(tester.element(find.byType(NavigationBar)))
        .push(MaterialPageRoute<void>(builder: (_) => ReportDetailScreen(sessionId: done, forParent: true)));
    await tester.pumpAndSettle();
    expect(find.textContaining('Done · marked by Aisha'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await signOut(tester);
    await tester.pumpAndSettle();

    // The Teacher's student history.
    await signIn(tester, 'Staff', 'amina@rattil.demo', demoPassword);
    await tester.tap(tab('Students'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Aisha').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('homework done ✓'), findsOneWidget);
  });

  testWidgets('learner screens fit a phone', (tester) async {
    await open(tester, size: const Size(360, 780));
    await signIn(tester, 'I am a Learner', 'maryam', demoPin);
    for (final t in ['Today', 'Homework', 'Progress', 'Timetable', 'Messages']) {
      await tester.tap(tab(t));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: t);
    }
  });
}
