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
import 'package:rattil/data/demo_attendance.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/data/reports_repository.dart';
import 'package:rattil/data/teacher_repository.dart';
import 'package:rattil/features/qc/attendance_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

/// R5-1 (B-288, B-378): the QC's attendance sheet tells the truth and saves
/// both marks in one call. Every test sets a fixed clock relative to the
/// class, so nothing depends on the time of day.
void main() {
  package_clock.Clock? saved;
  setUp(() {
    saved = debugClockOverride;
    SharedPreferences.setMockInitialValues({});
    DemoReportsRepository.resetForTests();
    DemoAttendanceMonths.resetForTests();
  });
  tearDown(() {
    debugSetClock(saved);
    DemoReportsRepository.resetForTests();
    DemoAttendanceMonths.resetForTests();
  });
  void at(DateTime utc) => debugSetClock(package_clock.Clock.fixed(utc));

  // Tue 22 Dec 2026, 18:00 UTC.
  final s = DateTime.utc(2026, 12, 22, 18);
  String t(DateTime d) => timeFormat.format(d.toLocal());
  String line(WidgetTester tester, String key) => tester.widget<Text>(find.byKey(ValueKey(key))).data!;
  Finder learnerChip(String m) => find.widgetWithText(ChoiceChip, m).first;
  Finder teacherChip(String m) => find.widgetWithText(ChoiceChip, m).last;
  bool selected(WidgetTester tester, Finder f) => tester.widget<ChoiceChip>(f).selected;

  testWidgets("times recorded: no 'Has not tapped' hint", (tester) async {
    at(s.add(const Duration(minutes: 40)));
    final repo = _FakeReports(_report(s));
    await _host(tester, repo);
    await _open(tester);
    expect(line(tester, 'learner-hint'), 'Has not tapped Join class in the app');
    expect(find.text('In'), findsNothing, reason: 'no times before a mark');

    await tester.tap(learnerChip('Present'));
    await tester.pumpAndSettle();
    expect(find.text('In ${t(s)}'), findsOneWidget);
    expect(find.text('Out'), findsOneWidget);
    expect(line(tester, 'learner-hint'), 'Joined ${t(s)}');
    await tester.tap(find.text('Left now'));
    await tester.pumpAndSettle();
    expect(find.text('Out ${t(s.add(const Duration(minutes: 40)))}'), findsOneWidget);
    await tester.tap(find.text('Save attendance'));
    await tester.pumpAndSettle();
    expect(find.byType(AttendanceSheet), findsNothing);

    // Reopened: the recorded times, not "Has not tapped".
    await _open(tester);
    expect(line(tester, 'learner-hint'), 'Joined ${t(s)} · left ${t(s.add(const Duration(minutes: 40)))}');
    expect(find.text('Has not tapped Join class in the app'), findsNothing);
    expect(find.text('In ${t(s)}'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the learner who tapped Join, with no time yet, keeps "Tapped Join class at"', (tester) async {
    at(s.add(const Duration(minutes: 40)));
    await _host(tester, _FakeReports(_report(s)), learnerJoin: s.add(const Duration(minutes: 3)));
    await _open(tester);
    expect(line(tester, 'learner-hint'), 'Tapped Join class at ${t(s.add(const Duration(minutes: 3)))}');
  });

  testWidgets('suggestion shows only until a Teacher mark is chosen', (tester) async {
    // Not joined 25 minutes after the start: Absent is suggested.
    at(s.add(const Duration(minutes: 25)));
    await _host(tester, _FakeReports(_report(s)));
    await _open(tester);
    expect(line(tester, 'teacher-join-line'), 'Suggested: Absent (not joined 20 min after start)');
    expect(selected(tester, teacherChip('Absent')), isTrue);
    await tester.tap(teacherChip('Present'));
    await tester.pumpAndSettle();
    expect(line(tester, 'teacher-join-line'), 'Has not tapped Join class yet');
    expect(find.textContaining('Suggested'), findsNothing);
    expect(find.textContaining('→'), findsNothing);
  });

  testWidgets('a late Teacher: the suggestion, then only the join and its minutes', (tester) async {
    at(s.add(const Duration(minutes: 25)));
    final joined = s.add(const Duration(minutes: 12));
    await _host(tester, _FakeReports(_report(s)), teacherJoin: joined);
    await _open(tester);
    expect(line(tester, 'teacher-join-line'), 'Suggested: Late (joined 12 min after start)');
    await tester.tap(teacherChip('Present'));
    await tester.pumpAndSettle();
    expect(line(tester, 'teacher-join-line'), 'Joined ${t(joined)} · 12 min after start');
  });

  testWidgets('a saved Teacher mark shows the facts, not the suggestion', (tester) async {
    at(s.add(const Duration(minutes: 25)));
    await _host(tester, _FakeReports(_report(s).copyWith(teacherMark: 'present')));
    await _open(tester);
    expect(line(tester, 'teacher-join-line'), 'Has not tapped Join class yet');
    expect(selected(tester, teacherChip('Present')), isTrue);
  });

  for (final (size, scale) in [(const Size(360, 780), 1.0), (const Size(320, 640), 1.3)]) {
    testWidgets('In and Out buttons do not wrap at ${size.width.toInt()} x ${size.height.toInt()} with ${scale}x text',
        (tester) async {
      at(s.add(const Duration(minutes: 40)));
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _host(tester, _FakeReports(_report(s)), size: size);
      await _open(tester);
      await tester.tap(learnerChip('Present'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Joined now'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Left now'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final inText = find.text('In ${t(s.add(const Duration(minutes: 40)))}');
      final outText = find.text('Out ${t(s.add(const Duration(minutes: 40)))}');
      for (final f in [inText, outText]) {
        expect(f, findsOneWidget);
        expect(tester.widget<Text>(f).maxLines, 1);
        expect(find.ancestor(of: f, matching: find.byType(FittedBox)), findsOneWidget);
        // One line: no taller than the line of the "Joined now" button.
        expect(tester.getSize(f).height, lessThanOrEqualTo(tester.getSize(find.text('Joined now')).height + 0.5));
      }
      Finder button(Finder f) => find.ancestor(of: f, matching: find.byType(OutlinedButton));
      expect(tester.getTopLeft(button(inText)).dy, tester.getTopLeft(button(outText)).dy);
      expect(tester.getSize(button(inText)).height, tester.getSize(button(outText)).height);
      // The sheet scrolls to its Save button on a small phone.
      await tester.ensureVisible(find.text('Save attendance'));
      await tester.pumpAndSettle();
      expect(tester.getBottomLeft(find.text('Save attendance')).dy, lessThanOrEqualTo(size.height));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('one call saves both marks', (tester) async {
    at(s.add(const Duration(minutes: 40)));
    final repo = _FakeReports(_report(s));
    await _host(tester, repo, teacherJoin: s.add(const Duration(minutes: 2)));
    await _open(tester);
    await tester.tap(learnerChip('Present'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save attendance'));
    await tester.pumpAndSettle();
    expect(repo.classCalls, 1);
    expect(repo.singleCalls, 0);
    expect(repo.report.studentMark, 'present');
    expect(repo.report.teacherMark, 'present', reason: 'the suggested Teacher mark is saved with the learner');
    expect(repo.report.joinedAt!.isAtSameMomentAs(s), isTrue);
    expect(find.byType(AttendanceSheet), findsNothing);
  });

  testWidgets('a failed save keeps the sheet open with the message', (tester) async {
    at(s.add(const Duration(minutes: 40)));
    final repo = _FakeReports(_report(s), fail: const PostgrestException(message: 'Mark attendance once the class starts.', code: '22023'));
    await _host(tester, repo);
    await _open(tester);
    await tester.tap(learnerChip('Present'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save attendance'));
    await tester.pumpAndSettle();
    expect(repo.classCalls, 1);
    expect(find.byType(AttendanceSheet), findsOneWidget);
    expect(find.text('Mark attendance once the class starts.'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Save attendance')).onPressed, isNotNull);
    expect(tester.takeException(), isNull);
  });

  group('demo: both marks or neither', () {
    // Mon 21 Dec 2026: Maryam's class today starts at 13:00 UTC.
    test('a refused call saves neither mark', () async {
      at(DateTime.utc(2026, 12, 21, 12));
      final repo = DemoReportsRepository();
      await expectLater(repo.recordClassAttendance('today-Maryam', learnerMark: 'present', teacherMark: 'present'),
          throwsA(isA<StateError>().having((e) => e.message, 'message', 'Mark attendance once the class starts.')));
      final start = (await repo.get('today-Maryam')).startsAt;
      expect(start, DateTime.utc(2026, 12, 21, 13));
      at(start.add(const Duration(minutes: 20)));
      await expectLater(
          repo.recordClassAttendance('today-Maryam',
              learnerMark: 'present', joinedAt: start, leftAt: start.subtract(const Duration(minutes: 5)), teacherMark: 'absent'),
          throwsA(isA<StateError>().having((e) => e.message, 'message', 'The leaving time is before the joining time')));
      final r = await repo.get('today-Maryam');
      expect(r.studentMark, isNull);
      expect(r.teacherMark, isNull);
    });

    test('one call saves both, and absent clears the times', () async {
      at(DateTime.utc(2026, 12, 21, 12));
      final repo = DemoReportsRepository();
      final start = (await repo.get('today-Maryam')).startsAt;
      at(start.add(const Duration(minutes: 20)));
      await repo.recordClassAttendance('today-Maryam',
          learnerMark: 'present', joinedAt: start, leftAt: start.add(const Duration(minutes: 30)), teacherMark: 'late');
      var r = await repo.get('today-Maryam');
      expect((r.studentMark, r.teacherMark, r.joinedAt, r.leftAt),
          ('present', 'late', start, start.add(const Duration(minutes: 30))));
      await repo.recordClassAttendance('today-Maryam', learnerMark: 'absent', joinedAt: start);
      r = await repo.get('today-Maryam');
      expect((r.studentMark, r.teacherMark, r.joinedAt, r.leftAt), ('absent', 'late', null, null));
    });
  });
}

ClassReport _report(DateTime start) => ClassReport(
    sessionId: 's1', startsAt: start, endsAt: start.add(const Duration(minutes: 30)), studentName: 'Aisha', course: 'Nazra');

/// Counts the save calls; [fail] makes the one-call save throw.
class _FakeReports implements ReportsRepository {
  _FakeReports(this.report, {this.fail});
  ClassReport report;
  final Exception? fail;
  int classCalls = 0;
  int singleCalls = 0;

  @override
  Future<ClassReport> get(String sessionId) async => report;

  @override
  Future<void> recordAttendance(String sessionId, String attendee, String mark, {DateTime? joinedAt, DateTime? leftAt}) async =>
      singleCalls++;

  @override
  Future<void> recordClassAttendance(String sessionId,
      {required String learnerMark, DateTime? joinedAt, DateTime? leftAt, String? teacherMark}) async {
    classCalls++;
    if (fail != null) throw fail!;
    report = report
        .copyWith(studentMark: learnerMark, teacherMark: teacherMark, clearTimes: true)
        .copyWith(joinedAt: joinedAt, leftAt: leftAt);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _host(WidgetTester tester, _FakeReports repo,
    {DateTime? teacherJoin, DateTime? learnerJoin, Size size = const Size(360, 780)}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final db = AppDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  final start = repo.report.startsAt;
  await tester.pumpWidget(ProviderScope(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      initialUserProvider.overrideWithValue(const AppUser(id: 'demo-qc', name: 'Sana', role: AppRole.qc, demo: true)),
      reportsRepositoryProvider.overrideWithValue(repo),
      checkInsProvider.overrideWith((ref, id) async => [
            if (teacherJoin != null) CheckIn(role: 'teacher', firstJoinedAt: teacherJoin),
            if (learnerJoin != null) CheckIn(role: 'learner', firstJoinedAt: learnerJoin),
          ]),
      acceptedAtProvider.overrideWith((ref, id) async => start.subtract(const Duration(hours: 1))),
    ],
    child: MaterialApp(
      theme: RattilTheme.light(),
      home: Scaffold(
        body: Builder(
            builder: (context) =>
                TextButton(onPressed: () => AttendanceSheet.open(context, 's1', 'Aisha'), child: const Text('Open sheet'))),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

Future<void> _open(WidgetTester tester) async {
  await tester.tap(find.text('Open sheet'));
  await tester.pumpAndSettle();
}
