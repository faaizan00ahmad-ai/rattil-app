import 'package:clock/clock.dart' as package_clock;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/core/clock.dart';
import 'package:rattil/core/roles.dart';
import 'package:rattil/core/session.dart';
import 'package:rattil/core/theme.dart';
import 'package:rattil/data/ayah_range.dart';
import 'package:rattil/data/class_item.dart';
import 'package:rattil/data/homework_repository.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/data/reports_repository.dart';
import 'package:rattil/features/qc/class_report_screen.dart';
import 'package:rattil/shared/reports_list.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// R5-11 (B-377): minutes taught. An empty field is sent as null (never 0),
/// the form takes 1 to 180, and a report with no minutes shows no minutes
/// line. A fixed clock: Sat 26 Dec 2026, 12:00 UTC; the class ended at 11:30.
void main() {
  final now = DateTime.utc(2026, 12, 26, 12);
  package_clock.Clock? saved;
  setUp(() {
    saved = debugClockOverride;
    debugSetClock(package_clock.Clock.fixed(now));
    SharedPreferences.setMockInitialValues({});
  });
  tearDown(() => debugSetClock(saved));

  const qc = AppUser(id: 'demo-qc', name: 'Sana', role: AppRole.qc, demo: true);
  const parent = AppUser(id: 'demo-parent', name: 'Ahmed Khan', role: AppRole.parent, demo: true);
  final report = ClassReport(
    sessionId: 'today',
    startsAt: DateTime.utc(2026, 12, 26, 11),
    endsAt: DateTime.utc(2026, 12, 26, 11, 30),
    studentName: 'Aisha',
    course: 'noorani_qaida',
    studentMark: 'present',
    lesson: 'Page 4',
    recitation: 4,
    tajweed: 4,
    focus: 4,
  );

  Future<void> openForm(WidgetTester tester, _FakeReports repo, {Size size = const Size(360, 780), double scale = 1.0}) async {
    await _host(tester, user: qc, reports: repo, size: size, scale: scale, home: Builder(
      builder: (context) => TextButton(
        onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => ClassReportScreen(
                item: ClassItem(id: 'today', studentName: 'Aisha', course: 'noorani_qaida',
                    startsAt: report.startsAt, endsAt: report.endsAt!, status: 'scheduled')))),
        child: const Text('Open report'),
      ),
    ));
    await tester.tap(find.text('Open report'));
    await tester.pumpAndSettle();
    await tester.dragUntilVisible(find.byKey(const ValueKey('minutes-taught')), find.byType(Scrollable).first, const Offset(0, -200));
    await tester.pumpAndSettle();
  }

  Finder sendButton() => find.widgetWithText(FilledButton, 'Send report');

  testWidgets('empty sends null', (tester) async {
    final repo = _FakeReports(report);
    await openForm(tester, repo);
    expect(find.text('1 to 180 minutes'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('minutes-taught')), '');
    await tester.pumpAndSettle();
    await tester.tap(sendButton());
    await tester.pumpAndSettle();
    expect(repo.sent, hasLength(1));
    expect(repo.sent.single, isNull);
  });

  testWidgets('400 shows Use 1 to 180 minutes. and Send is disabled', (tester) async {
    final repo = _FakeReports(report);
    await openForm(tester, repo);
    await tester.enterText(find.byKey(const ValueKey('minutes-taught')), '400');
    await tester.pumpAndSettle();
    expect(find.text('Use 1 to 180 minutes.'), findsOneWidget);
    expect(tester.widget<FilledButton>(sendButton()).onPressed, isNull);
    // Letters are not taken, and no more than 3 digits.
    await tester.enterText(find.byKey(const ValueKey('minutes-taught')), '4a5');
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, '45'), findsOneWidget);
    expect(find.text('Use 1 to 180 minutes.'), findsNothing);
    await tester.enterText(find.byKey(const ValueKey('minutes-taught')), '0');
    await tester.pumpAndSettle();
    expect(find.text('Use 1 to 180 minutes.'), findsOneWidget);
    expect(repo.sent, isEmpty);
  });

  testWidgets('45 sends 45', (tester) async {
    final repo = _FakeReports(report);
    await openForm(tester, repo);
    await tester.enterText(find.byKey(const ValueKey('minutes-taught')), '45');
    await tester.pumpAndSettle();
    await tester.tap(sendButton());
    await tester.pumpAndSettle();
    expect(repo.sent, [45]);
  });

  testWidgets('a report with no minutes shows no minutes line', (tester) async {
    final sent = report.copyWith(sentAt: now);
    final repo = _FakeReports(sent);
    await _host(tester, user: parent, reports: repo, home: const ReportDetailScreen(sessionId: 'today', forParent: true));
    expect(find.textContaining('minutes taught'), findsNothing);
    expect(find.textContaining('Present'), findsWidgets);
  });

  testWidgets('a report with minutes shows them', (tester) async {
    final repo = _FakeReports(report.copyWith(sentAt: now, minutesTaught: 28));
    await _host(tester, user: parent, reports: repo, home: const ReportDetailScreen(sessionId: 'today', forParent: true));
    expect(find.textContaining('28 minutes taught'), findsOneWidget);
  });

  test('the demo keeps the same rule, with the same message', () async {
    final repo = DemoReportsRepository();
    final r = await repo.get('today-Aisha');
    debugSetClock(package_clock.Clock.fixed((r.endsAt ?? r.startsAt).add(const Duration(hours: 1))));
    await repo.markAttendance('today-Aisha', 'student', 'present');
    await expectLater(repo.sendReport('today-Aisha', 'Read well.', 400),
        throwsA(isA<StateError>().having((e) => e.message, 'message', 'Minutes taught must be between 1 and 180.')));
    await expectLater(repo.sendReport('today-Aisha', 'Read well.', 0), throwsA(isA<StateError>()));
    await repo.sendReport('today-Aisha', 'Read well.', null);
    expect((await repo.get('today-Aisha')).minutesTaught, isNull);
    await repo.sendReport('today-Aisha', 'Read well.', 45);
    expect((await repo.get('today-Aisha')).minutesTaught, 45);
    expect(minutesTaughtOk(null), isTrue);
    expect(minutesTaughtOk(1), isTrue);
    expect(minutesTaughtOk(180), isTrue);
    expect(minutesTaughtOk(0), isFalse);
    expect(minutesTaughtOk(181), isFalse);
    expect(minutesTaughtError, 'Use 1 to 180 minutes.');
  });

  for (final (size, scale) in [(const Size(360, 780), 1.0), (const Size(320, 640), 1.3)]) {
    testWidgets('the minutes field fits ${size.width.toInt()} x ${size.height.toInt()} at ${scale}x', (tester) async {
      final repo = _FakeReports(report);
      await openForm(tester, repo, size: size, scale: scale);
      await tester.enterText(find.byKey(const ValueKey('minutes-taught')), '400');
      await tester.pumpAndSettle();
      expect(find.text('Use 1 to 180 minutes.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}

/// Records the minutes of every send.
class _FakeReports implements ReportsRepository {
  _FakeReports(this.report);
  final ClassReport report;
  final sent = <int?>[];

  @override
  Future<ClassReport> get(String sessionId) async => report;

  @override
  Future<ClassReport?> lastHomework(String studentName, DateTime before) async => null;

  @override
  Future<List<ClassReport>> history(String sessionId) async => const [];

  @override
  Future<void> markRead(String sessionId) async {}

  @override
  Future<List<ClassReport>> recent({bool sentOnly = false}) async => [report];

  @override
  Future<void> sendReport(String sessionId, String qcNotes, int? minutesTaught,
      {int? recitation,
      int? tajweed,
      int? focus,
      String? homeworkStatus,
      bool setRanges = false,
      AyahRange? lessonRange,
      AyahRange? homeworkRange}) async {
    sent.add(minutesTaught);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHomework implements HomeworkRepository {
  @override
  Future<Map<String, HomeworkCheck>> checks({Iterable<String>? sessionIds}) async => const {};

  @override
  Future<void> setDone(String sessionId, bool done, {String? note}) async {}
}

Future<void> _host(WidgetTester tester,
    {required AppUser user, required _FakeReports reports, required Widget home, Size size = const Size(360, 780), double scale = 1.0}) async {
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
      homeworkRepositoryProvider.overrideWithValue(_FakeHomework()),
    ],
    child: MaterialApp(
      theme: RattilTheme.light(),
      builder: (context, child) =>
          MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
      home: Scaffold(body: home),
    ),
  ));
  await tester.pumpAndSettle();
}
