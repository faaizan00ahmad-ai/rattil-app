import 'package:clock/clock.dart' as package_clock;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/core/clock.dart';
import 'package:rattil/core/formats.dart';
import 'package:rattil/core/roles.dart';
import 'package:rattil/core/session.dart';
import 'package:rattil/core/theme.dart';
import 'package:rattil/data/class_item.dart';
import 'package:rattil/data/classes_repository.dart';
import 'package:rattil/data/homework_repository.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/data/reports_repository.dart';
import 'package:rattil/features/learner/learner_tabs.dart';

/// B-199: the learner's homework shows this week first, with the buttons,
/// and folds the older homework, read-only. Every test sets a fixed clock in
/// the phone's own time (a Wednesday afternoon) and builds the homework from
/// it, so nothing depends on the time of day or the time zone. Run it with
/// `TZ=Europe/London` too, for the October clock change.
void main() {
  package_clock.Clock? saved;
  AppDatabase? db0;
  setUp(() {
    saved = debugClockOverride;
    DemoHomeworkRepository.resetForTests();
  });
  tearDown(() async {
    debugSetClock(saved);
    await db0?.close();
    db0 = null;
  });
  void at(DateTime local) => debugSetClock(package_clock.Clock.fixed(local));

  // Wed 16 Dec 2026, 15:00 on the phone.
  final wed = DateTime(2026, 12, 16, 15);

  var n = 0;
  ClassReport report(DateTime local, {String? homework = 'Read the page twice', bool sent = true, String? lesson = 'Lesson 7'}) {
    n++;
    final starts = local.toUtc();
    return ClassReport(
      sessionId: 'past-Aisha-$n',
      startsAt: starts,
      endsAt: starts.add(const Duration(minutes: 30)),
      studentName: 'Aisha',
      course: 'noorani_qaida',
      studentMark: 'present',
      lesson: lesson,
      homework: homework,
      sentAt: sent ? starts.add(const Duration(minutes: 50)) : null,
    );
  }

  /// Three this week (Mon, Tue, Wed), four the week before, and two that do
  /// not count: one not sent yet, one without homework.
  List<ClassReport> fortnight() => [
        report(DateTime(2026, 12, 14, 16), homework: 'Monday homework'),
        report(DateTime(2026, 12, 15, 16), homework: 'Tuesday homework'),
        report(DateTime(2026, 12, 16, 10), homework: 'Wednesday homework'),
        report(DateTime(2026, 12, 16, 12), homework: 'Not sent yet', sent: false),
        report(DateTime(2026, 12, 16, 11), homework: null),
        report(DateTime(2026, 12, 13, 23, 30), homework: 'Sunday night homework'),
        report(DateTime(2026, 12, 11, 16), homework: 'Last Friday homework'),
        report(DateTime(2026, 12, 9, 16), homework: 'Last Wednesday homework'),
        report(DateTime(2026, 12, 7, 16), homework: 'Last Monday homework', lesson: null),
      ];

  const learner = AppUser(id: 'demo-learner', name: 'Aisha', role: AppRole.learner, demo: true);

  Future<void> pump(WidgetTester tester, List<ClassReport> reports,
      {Widget child = const HomeworkList(), Size size = const Size(360, 780), double textScale = 1}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final db = db0 ??= AppDatabase(NativeDatabase.memory());
    await tester.pumpWidget(ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        initialUserProvider.overrideWithValue(learner),
        recentReportsProvider.overrideWith((ref, sentOnly) async => reports),
        todayClassesProvider.overrideWith((ref) async => const <ClassItem>[]),
        upcomingClassesProvider.overrideWith((ref) async => const <ClassItem>[]),
      ],
      child: MaterialApp(theme: RattilTheme.light(), home: Scaffold(body: child)),
    ));
    await tester.pumpAndSettle();
  }

  Finder earlierTile() => find.byKey(const ValueKey('homework-earlier'));

  testWidgets('this week first with buttons, earlier folded without buttons', (tester) async {
    at(wed);
    await pump(tester, fortnight());
    // This week's three, newest first, each with its button.
    final week = ['Wednesday homework', 'Tuesday homework', 'Monday homework'];
    final tops = [for (final t in week) tester.getTopLeft(find.text(t)).dy];
    expect(tops, [...tops]..sort());
    expect(find.text('I\'ve done it'), findsNWidgets(3));
    expect(find.text('Not sent yet'), findsNothing);
    // The newest keeps the highlighted card.
    final newest = tester.widget<Card>(find.ancestor(of: find.text('Wednesday homework'), matching: find.byType(Card)).first);
    expect(newest.color, isNotNull);
    final older = tester.widget<Card>(find.ancestor(of: find.text('Monday homework'), matching: find.byType(Card)).first);
    expect(older.color, isNull);

    // The earlier ones are folded.
    expect(earlierTile(), findsOneWidget);
    expect(find.text('Last Friday homework'), findsNothing);
    await tester.tap(earlierTile());
    await tester.pumpAndSettle();
    expect(find.text('Sunday night homework'), findsOneWidget);
    expect(find.text('Last Friday homework'), findsOneWidget);
    final friday = DateTime(2026, 12, 11, 16);
    expect(find.text('${dayFormat.format(friday)} · Lesson: Lesson 7\nNot marked'), findsOneWidget);
    expect(find.text('${dayFormat.format(DateTime(2026, 12, 7, 16))}\nNot marked'), findsOneWidget);
    // Read-only: still only this week's three buttons, none under Earlier.
    expect(find.text('I\'ve done it'), findsNWidgets(3));
    expect(find.descendant(of: earlierTile(), matching: find.byType(ButtonStyleButton)), findsNothing);
    expect(find.descendant(of: earlierTile(), matching: find.text('Undo')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the counter says This week: 1 of 3 done', (tester) async {
    at(wed);
    final reports = fortnight();
    final repo = DemoHomeworkRepository(AppRole.learner, 'Aisha');
    await repo.setDone(reports[1].sessionId, true); // Tuesday's
    await repo.setDone(reports[6].sessionId, true); // last Friday's: not this week
    await pump(tester, reports);
    expect(find.text('This week: 1 of 3 done'), findsOneWidget);
    expect(find.text('Undo'), findsOneWidget);

    // Marking one more counts it.
    await tester.tap(find.text('I\'ve done it').first);
    await tester.pumpAndSettle();
    expect(find.text('This week: 2 of 3 done'), findsOneWidget);

    // An earlier one marked done reads "Done".
    await tester.tap(earlierTile());
    await tester.pumpAndSettle();
    expect(find.text('${dayFormat.format(DateTime(2026, 12, 11, 16))} · Lesson: Lesson 7\nDone'), findsOneWidget);
  });

  testWidgets('earlier count in the title', (tester) async {
    at(wed);
    await pump(tester, fortnight());
    expect(find.text('Earlier homework (4)'), findsOneWidget);
  });

  testWidgets('no homework this week: the line says so, earlier still folded', (tester) async {
    // The Monday after: all of them are earlier now.
    at(DateTime(2026, 12, 21, 9));
    await pump(tester, fortnight());
    expect(find.text('No homework this week yet.'), findsOneWidget);
    expect(find.text('Earlier homework (7)'), findsOneWidget);
    expect(find.text('I\'ve done it'), findsNothing);
  });

  testWidgets('it is collapsed again each time the tab opens', (tester) async {
    at(wed);
    await pump(tester, fortnight());
    await tester.tap(earlierTile());
    await tester.pumpAndSettle();
    expect(find.text('Last Friday homework'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await pump(tester, fortnight());
    expect(find.text('Last Friday homework'), findsNothing);
  });

  test('the week is Monday 00:00 to Sunday 24:00 on the phone', () {
    expect(homeworkWeekStart(wed), DateTime(2026, 12, 14));
    expect(homeworkWeekStart(DateTime(2026, 12, 14)), DateTime(2026, 12, 14));
    expect(homeworkWeekStart(DateTime(2026, 12, 20, 23, 59)), DateTime(2026, 12, 14));
    expect(inHomeworkWeek(DateTime(2026, 12, 13, 23, 59), wed), isFalse);
    expect(inHomeworkWeek(DateTime(2026, 12, 14), wed), isTrue);
    expect(inHomeworkWeek(DateTime(2026, 12, 20, 23, 59), wed), isTrue);
    expect(inHomeworkWeek(DateTime(2026, 12, 21), wed), isFalse);
  });

  test('a week boundary on Sunday night across the October clock change', () {
    // Clocks go back at 02:00 on Sun 25 Oct 2026 in London: that week is 169
    // hours long there. A Sunday 23:30 class still belongs to it, and the
    // next week starts at Monday 00:00. Run with TZ=Europe/London.
    final sundayNight = DateTime(2026, 10, 25, 23, 45);
    expect(homeworkWeekStart(sundayNight), DateTime(2026, 10, 19));
    expect(inHomeworkWeek(DateTime(2026, 10, 25, 23, 30), sundayNight), isTrue);
    expect(inHomeworkWeek(DateTime(2026, 10, 19, 0, 10), sundayNight), isTrue);
    final monday = DateTime(2026, 10, 26, 9);
    expect(homeworkWeekStart(monday), DateTime(2026, 10, 26));
    expect(inHomeworkWeek(DateTime(2026, 10, 25, 23, 30), monday), isFalse);
    expect(inHomeworkWeek(DateTime(2026, 10, 26, 0, 30), monday), isTrue);
    // And the spring change: clocks go forward on Sun 29 Mar 2026.
    expect(inHomeworkWeek(DateTime(2026, 3, 29, 23, 30), DateTime(2026, 3, 29, 23, 45)), isTrue);
    expect(homeworkWeekStart(DateTime(2026, 3, 30, 9)), DateTime(2026, 3, 30));
  });

  testWidgets('a Sunday-night homework across the October clock change is in its own week', (tester) async {
    at(DateTime(2026, 10, 25, 23, 45));
    await pump(tester, [
      report(DateTime(2026, 10, 25, 23, 30), homework: 'Sunday night homework'),
      report(DateTime(2026, 10, 19, 0, 10), homework: 'Monday early homework'),
      report(DateTime(2026, 10, 18, 23, 50), homework: 'Week before homework'),
    ]);
    expect(find.text('This week: 0 of 2 done'), findsOneWidget);
    expect(find.text('Earlier homework (1)'), findsOneWidget);
  });

  testWidgets('Home shows this week\'s newest homework, or No homework this week. Well done!', (tester) async {
    at(wed);
    await pump(tester, fortnight(), child: const LearnerHomeTab());
    final card = find.byKey(const ValueKey('learner-home-homework'));
    expect(find.descendant(of: card, matching: find.text('My homework')), findsOneWidget);
    expect(find.descendant(of: card, matching: find.text('Wednesday homework')), findsOneWidget);
    expect(find.descendant(of: card, matching: find.text('I\'ve done it')), findsOneWidget);

    // The Monday after: nothing this week.
    at(DateTime(2026, 12, 21, 9));
    await tester.pumpWidget(const SizedBox());
    await pump(tester, fortnight(), child: const LearnerHomeTab());
    expect(find.descendant(of: card, matching: find.text('No homework this week. Well done!')), findsOneWidget);
    expect(find.descendant(of: card, matching: find.byType(ButtonStyleButton)), findsNothing);
    expect(find.text('I\'ve done it'), findsNothing);
  });

  for (final (size, scale) in [(const Size(360, 780), 1.0), (const Size(320, 640), 1.3)]) {
    testWidgets('fits ${size.width.toInt()} x ${size.height.toInt()} at ${scale}x text', (tester) async {
      at(wed);
      final reports = fortnight();
      await DemoHomeworkRepository(AppRole.learner, 'Aisha').setDone(reports[0].sessionId, true);
      await pump(tester, reports, size: size, textScale: scale);
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(earlierTile(), 200, scrollable: find.byType(Scrollable).first);
      await tester.tap(earlierTile());
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Last Monday homework'), 200, scrollable: find.byType(Scrollable).first);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox());
      await pump(tester, reports, child: const LearnerHomeTab(), size: size, textScale: scale);
      expect(tester.takeException(), isNull);
    });
  }
}
