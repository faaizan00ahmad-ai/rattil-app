import 'dart:async';

import 'package:clock/clock.dart' as package_clock;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/core/clock.dart';
import 'package:rattil/core/roles.dart';
import 'package:rattil/core/session.dart';
import 'package:rattil/core/theme.dart';
import 'package:rattil/data/demo_attendance.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/data/reports_repository.dart';
import 'package:rattil/data/teacher_repository.dart';
import 'package:rattil/features/qc/attendance_sheet.dart';
import 'package:rattil/features/qc/qc_reports_lists.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// QA verify of R5-1 (B-288, B-378, B-403, B-405) and R5-2 (B-289, B-312,
/// B-315, B-317): probes the developers' own tests did not cover. Every
/// test sets a fixed clock; nothing depends on the time of day.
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

  group('R5-1 demo is all-or-nothing like the server', () {
    test('a submitted month refuses the one call and saves neither mark', () async {
      // Mon 21 Dec 2026: Maryam's class today starts at 13:00 UTC.
      at(DateTime.utc(2026, 12, 21, 12));
      final repo = DemoReportsRepository();
      final r = await repo.get('today-Maryam');
      at(r.startsAt.add(const Duration(minutes: 20)));
      DemoAttendanceMonths.submit(r.startsAt, teamId: DemoAttendanceMonths.teamOfLearner(r.studentName));
      await expectLater(
          repo.recordClassAttendance('today-Maryam', learnerMark: 'present', joinedAt: r.startsAt, teacherMark: 'absent'),
          throwsA(isA<StateError>()));
      final after = await repo.get('today-Maryam');
      expect((after.studentMark, after.teacherMark, after.joinedAt), (null, null, null));
    });

    test('no Teacher mark keeps the Teacher mark saved before', () async {
      at(DateTime.utc(2026, 12, 21, 12));
      final repo = DemoReportsRepository();
      final r = await repo.get('today-Maryam');
      at(r.startsAt.add(const Duration(minutes: 20)));
      await repo.recordClassAttendance('today-Maryam', learnerMark: 'present', teacherMark: 'late');
      await repo.recordClassAttendance('today-Maryam', learnerMark: 'late');
      final after = await repo.get('today-Maryam');
      expect((after.studentMark, after.teacherMark), ('late', 'late'));
    });
  });

  group('R5-1 sheet closed while saving', () {
    // Tue 22 Dec 2026, 18:00 UTC.
    final s = DateTime.utc(2026, 12, 22, 18);

    testWidgets('closing the sheet during a slow save does not pop the page under it', (tester) async {
      at(s.add(const Duration(minutes: 40)));
      final repo = _SlowReports(ClassReport(
          sessionId: 's1', startsAt: s, endsAt: s.add(const Duration(minutes: 30)), studentName: 'Aisha', course: 'Nazra'));
      await _host(tester, repo);
      // The QC is on a page of their own (QC › Today › a class).
      await tester.tap(find.text('Open class page'));
      await tester.pumpAndSettle();
      expect(find.text('Class page'), findsOneWidget);
      await tester.tap(find.text('Open sheet'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Present').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save attendance'));
      await tester.pump();
      expect(repo.calls, 1);
      // The QC swipes the sheet away (taps above it) while the save is slow.
      await tester.tapAt(const Offset(180, 20));
      await tester.pumpAndSettle();
      expect(find.byType(AttendanceSheet), findsNothing);
      // The save ends.
      repo.done.complete();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Class page'), findsOneWidget, reason: 'the page under the closed sheet must stay');
    });
  });

  group('R5-2 Write pill', () {
    testWidgets('WritePill is black with white text and no warn colour', (tester) async {
      await tester.pumpWidget(MaterialApp(theme: RattilTheme.light(), home: const Scaffold(body: Center(child: WritePill()))));
      final box = tester.widget<Container>(find.descendant(of: find.byType(WritePill), matching: find.byType(Container)));
      final deco = box.decoration! as BoxDecoration;
      expect(deco.color, RattilColors.ink);
      expect(deco.borderRadius, BorderRadius.circular(999));
      final t = tester.widget<Text>(find.text('Write'));
      expect(t.style?.color, Colors.white);
      expect(t.style?.fontWeight, FontWeight.w600);
    });
  });
}

/// The save waits on [done]; counts calls.
class _SlowReports implements ReportsRepository {
  _SlowReports(this.report);
  ClassReport report;
  int calls = 0;
  final done = Completer<void>();

  @override
  Future<ClassReport> get(String sessionId) async => report;

  @override
  Future<void> recordClassAttendance(String sessionId,
      {required String learnerMark, DateTime? joinedAt, DateTime? leftAt, String? teacherMark}) async {
    calls++;
    await done.future;
    report = report.copyWith(studentMark: learnerMark, teacherMark: teacherMark);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<void> _host(WidgetTester tester, ReportsRepository repo) async {
  tester.view.physicalSize = const Size(360, 780);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final db = AppDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      initialUserProvider.overrideWithValue(const AppUser(id: 'demo-qc', name: 'Sana', role: AppRole.qc, demo: true)),
      reportsRepositoryProvider.overrideWithValue(repo),
      checkInsProvider.overrideWith((ref, id) async => const <CheckIn>[]),
      acceptedAtProvider.overrideWith((ref, id) async => null),
    ],
    child: MaterialApp(
      theme: RattilTheme.light(),
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (context) => Scaffold(
                        appBar: AppBar(title: const Text('Class page')),
                        body: Center(
                          child: TextButton(
                              onPressed: () => AttendanceSheet.open(context, 's1', 'Aisha'), child: const Text('Open sheet')),
                        ),
                      ))),
              child: const Text('Open class page'),
            ),
          ),
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}
