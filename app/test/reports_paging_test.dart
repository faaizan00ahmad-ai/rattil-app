import 'package:clock/clock.dart' as package_clock;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/core/clock.dart';
import 'package:rattil/core/roles.dart';
import 'package:rattil/core/session.dart';
import 'package:rattil/core/theme.dart';
import 'package:rattil/data/account_repository.dart';
import 'package:rattil/data/class_item.dart';
import 'package:rattil/data/homework_repository.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/data/reports_repository.dart';
import 'package:rattil/features/qc/class_report_screen.dart';
import 'package:rattil/shared/reports_list.dart';

/// R5-8 (B-304, B-149 chips): the Reports lists load in pages of 30 with
/// "Show older reports" and month headings; homework marks are asked only
/// for the rows loaded; the QC's "last homework" is one small query; a
/// parent with two or more learners gets a chip per child. A fixed clock:
/// Sat 26 Dec 2026, 12:00 UTC.
void main() {
  final now = DateTime.utc(2026, 12, 26, 12);
  package_clock.Clock? saved;
  setUp(() {
    saved = debugClockOverride;
    debugSetClock(package_clock.Clock.fixed(now));
  });
  tearDown(() => debugSetClock(saved));

  const parent = AppUser(id: 'demo-parent', name: 'Ahmed Khan', role: AppRole.parent, demo: true);
  const qc = AppUser(id: 'demo-qc', name: 'Sana', role: AppRole.qc, demo: true);

  Future<void> scrollToEnd(WidgetTester tester) async {
    final list = find.byType(Scrollable).last;
    await tester.dragUntilVisible(find.byKey(const ValueKey('reports-end')), list, const Offset(0, -600), maxIteration: 200);
    await tester.pumpAndSettle();
  }

  testWidgets('first page then Show older: 30, 60, 75 and "That\'s every report."', (tester) async {
    final repo = _FakeReports(_seventyFive());
    await _host(tester, user: parent, reports: repo);
    expect(find.text('Show older reports'), findsNothing, reason: 'below the first rows');
    await scrollToEnd(tester);
    expect(repo.limits, [30]);
    expect(find.text('Show older reports'), findsOneWidget);
    expect(_loadedIds(tester), hasLength(30));

    await tester.tap(find.text('Show older reports'));
    await tester.pumpAndSettle();
    expect(_loadedIds(tester), hasLength(60));
    await scrollToEnd(tester);
    await tester.tap(find.text('Show older reports'));
    await tester.pumpAndSettle();
    expect(_loadedIds(tester), hasLength(75));
    await scrollToEnd(tester);
    expect(find.text("That's every report."), findsOneWidget);
    expect(find.text('Show older reports'), findsNothing);
    // The oldest report is reached.
    expect(_loadedIds(tester).last, 's74');
    expect(repo.befores, hasLength(3));
    expect(repo.befores.first, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('month headings in order: December, November, October 2026', (tester) async {
    final repo = _FakeReports(_seventyFive());
    await _host(tester, user: parent, reports: repo);
    for (var i = 0; i < 2; i++) {
      await scrollToEnd(tester);
      await tester.tap(find.text('Show older reports'));
      await tester.pumpAndSettle();
    }
    // The list builds lazily: collect the headings by scrolling through.
    final seen = <String>{};
    final list = find.byType(Scrollable).last;
    await tester.drag(list, const Offset(0, 20000));
    await tester.pumpAndSettle();
    for (var i = 0; i < 60; i++) {
      seen.addAll(tester.widgetList<ReportsMonthHeading>(find.byType(ReportsMonthHeading)).map((h) => h.month));
      await tester.drag(list, const Offset(0, -300));
      await tester.pumpAndSettle();
    }
    expect(seen.toList(), ['December 2026', 'November 2026', 'October 2026']);
  });

  test('page size is capped at 50', () async {
    final repo = _FakeReports(_seventyFive());
    final got = await repo.page(limit: 500);
    expect(repo.limits, [500], reason: 'the fake records what was passed');
    expect(got, hasLength(50));
    // The demo repository caps it the same way.
    final demo = DemoReportsRepository();
    expect((await demo.page(limit: 500)).length, lessThanOrEqualTo(reportsPageMax));
    expect(reportsPageSize, 30);
    expect(reportsPageMax, 50);
  });

  testWidgets('the pager asks 30 rows a page, never more than 50', (tester) async {
    final repo = _FakeReports(_seventyFive());
    await _host(tester, user: parent, reports: repo);
    await scrollToEnd(tester);
    await tester.tap(find.text('Show older reports'));
    await tester.pumpAndSettle();
    expect(repo.limits, everyElement(lessThanOrEqualTo(reportsPageMax)));
    // QA-R5-09: the next page starts at the oldest row's moment, so it asks
    // one more for that row (dropped as already loaded).
    expect(repo.limits, [30, 31]);
  });

  testWidgets("child chips filter by learner (Parent Ahmed's family)", (tester) async {
    final repo = _FakeReports(_family(yusuf: true));
    await _host(tester, user: parent, reports: repo);
    expect(find.byKey(const ValueKey('child-chips')), findsOneWidget);
    for (final c in ['All', 'Aisha', 'Yusuf', 'Maryam']) {
      expect(find.widgetWithText(ChoiceChip, c), findsOneWidget);
    }
    expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'All')).selected, isTrue);
    expect(find.textContaining('Aisha ·'), findsWidgets);

    await tester.tap(find.widgetWithText(ChoiceChip, 'Yusuf'));
    await tester.pumpAndSettle();
    expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Yusuf')).selected, isTrue);
    expect(repo.studentIds.last, 'demo-Yusuf');
    expect(find.textContaining('Yusuf ·'), findsWidgets);
    expect(find.textContaining('Aisha ·'), findsNothing);
    expect(find.textContaining('Maryam ·'), findsNothing);

    await tester.tap(find.widgetWithText(ChoiceChip, 'All'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Aisha ·'), findsWidgets);
  });

  testWidgets('a chosen child with no reports: "No reports for Yusuf yet."', (tester) async {
    await _host(tester, user: parent, reports: _FakeReports(_family(yusuf: false)));
    await tester.tap(find.widgetWithText(ChoiceChip, 'Yusuf'));
    await tester.pumpAndSettle();
    expect(find.text('No reports for Yusuf yet. A report arrives here after each class.'), findsOneWidget);
    expect(find.byType(ChoiceChip), findsNWidgets(4), reason: 'the chips stay to pick another child');
  });

  testWidgets('no chips for a one-learner family', (tester) async {
    await _host(tester,
        user: parent,
        reports: _FakeReports(_family(yusuf: false)),
        learners: const [MyLearner(studentId: 'demo-Aisha', enrollmentId: 'e', fullName: 'Aisha', course: 'noorani_qaida', status: 'active', timeChangesLeft: 2)]);
    expect(find.byKey(const ValueKey('child-chips')), findsNothing);
    expect(find.byType(ChoiceChip), findsNothing);
  });

  testWidgets('homework marks are asked only for the rows on screen', (tester) async {
    final all = _seventyFive();
    final homework = _FakeHomework();
    await _host(tester, user: parent, reports: _FakeReports(all), homework: homework);
    // Only the loaded rows that have homework set.
    Set<String> withHomework(int n) => {for (final r in all.take(n)) if (r.homework != null) r.sessionId};
    expect(homework.asked, isNotEmpty);
    expect(homework.asked.last, isNotNull, reason: 'never every mark');
    expect(homework.asked.last!.toSet(), withHomework(30));
    // A mark shows on its row.
    expect(find.textContaining('Homework done'), findsWidgets);

    await scrollToEnd(tester);
    await tester.tap(find.text('Show older reports'));
    await tester.pumpAndSettle();
    expect(homework.asked.last!.toSet(), withHomework(60));
    expect(homework.asked.every((ids) => ids != null), isTrue);
  });

  test('the homework key is the ids sorted and joined', () {
    expect(homeworkKey(['b', 'a', 'b']), 'a,b');
    expect(homeworkKey(const []), '');
  });

  test('last homework uses one small query', () async {
    final reports = _FakeReports(_seventyFive());
    final homework = _FakeHomework();
    final container = ProviderContainer(overrides: [
      initialUserProvider.overrideWithValue(qc),
      reportsRepositoryProvider.overrideWithValue(reports),
      homeworkRepositoryProvider.overrideWithValue(homework),
    ]);
    addTearDown(container.dispose);
    final before = DateTime.utc(2026, 12, 20, 12);
    final prev = await container.read(previousHomeworkProvider(('Aisha', before)).future);
    expect(reports.lastHomeworkCalls, [('Aisha', before)]);
    expect(reports.limits, isEmpty, reason: 'no list pages');
    expect(reports.recentCalls, 0);
    expect(prev!.report.startsAt.isBefore(before), isTrue);
    expect(prev.report.studentName, 'Aisha');
    expect(homework.asked, [
      [prev.report.sessionId]
    ]);
  });

  testWidgets("the QC's daily report still shows the previous homework", (tester) async {
    final all = _seventyFive();
    final reports = _FakeReports(all);
    final homework = _FakeHomework();
    final today = ClassReport(
        sessionId: 'today', startsAt: now.subtract(const Duration(hours: 2)), endsAt: now.subtract(const Duration(hours: 1, minutes: 30)),
        studentName: 'Aisha', course: 'noorani_qaida', studentMark: 'present');
    reports.extra = today;
    await _host(tester, user: qc, reports: reports, homework: homework, home: Builder(
      builder: (context) => TextButton(
        onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => ClassReportScreen(
                item: ClassItem(id: 'today', studentName: 'Aisha', course: 'noorani_qaida', startsAt: today.startsAt, endsAt: today.endsAt!, status: 'scheduled')))),
        child: const Text('Open report'),
      ),
    ));
    await tester.tap(find.text('Open report'));
    await tester.pumpAndSettle();
    expect(reports.lastHomeworkCalls, hasLength(1));
    await tester.dragUntilVisible(find.textContaining('"Read page '), find.byType(Scrollable).first, const Offset(0, -200));
    expect(find.textContaining('"Read page '), findsOneWidget);
    expect(reports.limits, isEmpty, reason: 'the report form loads no list');
  });

  testWidgets('QC: To send from the loaded pages, then Sent under months, then Show older', (tester) async {
    final all = _seventyFive(unsentNewest: 6);
    await _host(tester, user: qc, reports: _FakeReports(all));
    expect(find.text('To send (6)'), findsOneWidget);
    await tester.dragUntilVisible(find.text('Sent'), find.byType(Scrollable).last, const Offset(0, -200));
    expect(find.text('Sent'), findsOneWidget);
    expect(find.byType(ReportsMonthHeading, skipOffstage: false), findsWidgets);
    await scrollToEnd(tester);
    expect(find.text('Show older reports'), findsOneWidget);
    await tester.tap(find.text('Show older reports'));
    await tester.pumpAndSettle();
    await scrollToEnd(tester);
    await tester.tap(find.text('Show older reports'));
    await tester.pumpAndSettle();
    await scrollToEnd(tester);
    expect(find.text("That's every report."), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final (size, scale) in [(const Size(360, 780), 1.0), (const Size(320, 640), 1.3)]) {
    testWidgets('Parent and QC Reports fit ${size.width.toInt()} x ${size.height.toInt()} at ${scale}x', (tester) async {
      await _host(tester, user: parent, reports: _FakeReports(_family(yusuf: true)), size: size, scale: scale);
      expect(tester.takeException(), isNull);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Yusuf'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // The chips scroll sideways to the last child.
      await tester.dragUntilVisible(find.widgetWithText(ChoiceChip, 'Maryam'), find.byKey(const ValueKey('child-chips')), const Offset(-100, 0));
      await tester.tap(find.widgetWithText(ChoiceChip, 'Maryam'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await scrollToEnd(tester);
      expect(tester.takeException(), isNull);

      await _host(tester, user: qc, reports: _FakeReports(_seventyFive(unsentNewest: 6)), size: size, scale: scale);
      expect(find.text('To send (6)'), findsOneWidget);
      await scrollToEnd(tester);
      await tester.tap(find.text('Show older reports'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}

/// The ids of the rows the list holds now (built or not).
List<String> _loadedIds(WidgetTester tester) {
  final container = ProviderScope.containerOf(tester.element(find.byType(ReportsList)));
  final keys = [(true, null), (false, null)];
  for (final k in keys) {
    final v = container.read(reportsPagerProvider(k)).value;
    if (v != null && v.items.isNotEmpty) return [for (final r in v.items) r.sessionId];
  }
  return const [];
}

/// 75 sent reports, 25 in each of December, November and October 2026, at
/// 12:00 UTC on days 1 to 25 (so the same month in any time zone), newest
/// first. Every third has homework, marked done. [unsentNewest]: the newest
/// so many are not sent yet (the QC's "To send").
List<ClassReport> _seventyFive({int unsentNewest = 0}) {
  final out = <ClassReport>[];
  var i = 0;
  for (final month in [12, 11, 10]) {
    for (var day = 25; day >= 1; day--) {
      final start = DateTime.utc(2026, month, day, 12);
      final name = const ['Aisha', 'Yusuf', 'Maryam'][i % 3];
      out.add(ClassReport(
        sessionId: 's$i',
        startsAt: start,
        endsAt: start.add(const Duration(minutes: 30)),
        studentName: name,
        course: 'nazra',
        studentMark: 'present',
        homework: i % 3 == 0 ? 'Read page $i twice' : null,
        sentAt: i < unsentNewest ? null : start.add(const Duration(hours: 1)),
        readAt: start.add(const Duration(hours: 2)),
        recitation: 4,
      ));
      i++;
    }
  }
  return out;
}

/// A family's reports: Aisha and Maryam, and Yusuf when [yusuf].
List<ClassReport> _family({required bool yusuf}) => [
      for (final r in _seventyFive().take(12))
        if (yusuf || r.studentName != 'Yusuf') r,
    ];

class _FakeReports implements ReportsRepository {
  _FakeReports(this.all);
  final List<ClassReport> all;
  ClassReport? extra;
  final limits = <int>[];
  final befores = <DateTime?>[];
  final studentIds = <String?>[];
  final lastHomeworkCalls = <(String, DateTime)>[];
  var recentCalls = 0;

  @override
  Future<List<ClassReport>> page({DateTime? before, int limit = reportsPageSize, String? studentId, bool sentOnly = false}) async {
    limits.add(limit);
    befores.add(before);
    studentIds.add(studentId);
    final now = clock.now().toUtc();
    return all
        .where((r) =>
            !r.startsAt.isAfter(now) &&
            (before == null || r.startsAt.isBefore(before)) &&
            (studentId == null || 'demo-${r.studentName}' == studentId) &&
            (!sentOnly || r.isSent))
        .take(limit.clamp(1, reportsPageMax))
        .toList();
  }

  @override
  Future<List<ClassReport>> recent({bool sentOnly = false}) async {
    recentCalls++;
    return all;
  }

  @override
  Future<ClassReport?> lastHomework(String studentName, DateTime before) async {
    lastHomeworkCalls.add((studentName, before));
    return all.where((r) => r.studentName == studentName && r.startsAt.isBefore(before) && r.homework != null).firstOrNull;
  }

  @override
  Future<ClassReport> get(String sessionId) async =>
      extra?.sessionId == sessionId ? extra! : all.firstWhere((r) => r.sessionId == sessionId);

  @override
  Future<List<ClassReport>> history(String sessionId) async => const [];

  @override
  Future<void> markRead(String sessionId) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Records which classes' marks were asked; every class with homework has
/// its mark.
class _FakeHomework implements HomeworkRepository {
  final asked = <List<String>?>[];

  @override
  Future<Map<String, HomeworkCheck>> checks({Iterable<String>? sessionIds}) async {
    asked.add(sessionIds?.toList());
    return {
      for (final id in sessionIds ?? const <String>[])
        id: HomeworkCheck(sessionId: id, doneAt: DateTime.utc(2026, 12, 1)),
    };
  }

  @override
  Future<void> setDone(String sessionId, bool done, {String? note}) async {}
}

Future<void> _host(WidgetTester tester,
    {required AppUser user,
    required _FakeReports reports,
    HomeworkRepository? homework,
    List<MyLearner>? learners,
    Widget? home,
    Size size = const Size(360, 780),
    double scale = 1.0}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final db = AppDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  await tester.pumpWidget(ProviderScope(
    key: UniqueKey(),
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      initialUserProvider.overrideWithValue(user),
      reportsRepositoryProvider.overrideWithValue(reports),
      homeworkRepositoryProvider.overrideWithValue(homework ?? _FakeHomework()),
      if (learners != null) myLearnersProvider.overrideWith((ref) async => learners),
    ],
    child: MaterialApp(
      theme: RattilTheme.light(),
      builder: (context, child) =>
          MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
      home: Scaffold(body: home ?? ReportsList(forParent: user.role == AppRole.parent)),
    ),
  ));
  await tester.pumpAndSettle();
}
