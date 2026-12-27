import 'dart:convert';
import 'dart:io';

import 'package:clock/clock.dart' as package_clock;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/core/clock.dart';
import 'package:rattil/core/demo_people.dart';
import 'package:rattil/core/roles.dart';
import 'package:rattil/core/session.dart';
import 'package:rattil/core/theme.dart';
import 'package:rattil/data/ayah_range.dart';
import 'package:rattil/data/class_item.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/data/reports_repository.dart';
import 'package:rattil/data/surah_names.dart';
import 'package:rattil/features/qc/class_report_screen.dart';
import 'package:rattil/features/teacher/lesson_log_screen.dart';
import 'package:rattil/shared/ayah_range_field.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// R6-1: the lesson and homework as ayah ranges (3:12 to 3:21). A fixed
/// clock: Wed 23 Dec 2026, 12:00 UTC (the demo's past classes are built
/// from it, so nothing depends on the time of day).
void main() {
  final now = DateTime.utc(2026, 12, 23, 12);
  package_clock.Clock? saved;
  setUp(() {
    saved = debugClockOverride;
    debugSetClock(package_clock.Clock.fixed(now));
    SharedPreferences.setMockInitialValues({});
    DemoWorld.team = 'amina';
    DemoWorld.family = 'khan';
    DemoReportsRepository.resetForTests();
  });
  tearDown(() => debugSetClock(saved));

  const teacher = AppUser(id: 'demo-teacher', name: 'Ustadha Amina', role: AppRole.teacher, demo: true);
  const range = AyahRange.inSurah(3, 12, 21);

  group('the model', () {
    test('label, refs and JSON with and without the hw_ prefix', () {
      expect(range.label, '3:12–3:21');
      expect(const AyahRange.inSurah(3, 12, 12).label, '3:12');
      expect(const AyahRange(fromSurah: 2, fromAyah: 280, toSurah: 3, toAyah: 5).label, '2:280–3:5');
      expect(range.fromRef, '3:12');
      expect(range.toRef, '3:21');
      expect(AyahRange.fromJson(range.toJson()), range);
      expect(AyahRange.fromJson(range.toJson(prefix: 'hw_'), prefix: 'hw_'), range);
      expect(AyahRange.fromJson({'surah_from': 3, 'ayah_from': 12, 'surah_to': 3}), isNull);
    });

    test('the ayah counts match the bundled Quran data', () {
      final quran = jsonDecode(File('assets/quran/quran_uthmani_v1.json').readAsStringSync()) as Map<String, dynamic>;
      final counts = [for (final s in quran['surahs'] as List) ((s as List)[2] as num).toInt()];
      expect(surahAyahCounts, counts);
      expect(surahAyahCounts.length, 114);
      expect(surahAyahCounts.fold<int>(0, (a, b) => a + b), 6236);
      expect(ayahCountOf(3), 200);
      expect(ayahCountOf(0), isNull);
      expect(ayahCountOf(115), isNull);
    });

    test('problems in plain words, as the server', () {
      String name(int s) => s == 3 ? 'Aal-i-Imraan' : 'Surah $s';
      expect(ayahRangeProblem(null, null, null, null), isNull);
      expect(ayahRangeProblem(3, 12, 3, 21), isNull);
      expect(ayahRangeProblem(2, 280, 3, 5), isNull);
      expect(ayahRangeProblem(3, 12, 3, 201, nameOf: name), 'Aal-i-Imraan has 200 ayahs.');
      expect(ayahRangeProblem(3, 12, null, 21), 'Choose the surah and both ayahs, or clear them.');
      expect(ayahRangeProblem(115, 1, 115, 1), 'Choose a surah from 1 to 114.');
      expect(ayahRangeProblem(3, 0, 3, 2), 'Ayahs start at 1.');
      expect(ayahRangeProblem(3, 21, 3, 12), startsWith('The range ends before it starts'));
      expect(const AyahRange.inSurah(1, 1, 8).problem(), 'Surah 1 has 7 ayahs.');
    });

    test('Quran courses take ranges; Noorani Qaida does not', () {
      for (final c in ['nazra', 'Nazra', 'Nazra (reading)', 'tajweed', 'Tajweed', 'hifz', 'Hifz (memorising)']) {
        expect(isQuranCourse(c), isTrue, reason: c);
      }
      for (final c in ['noorani_qaida', 'Noorani Qaida', 'islamic_studies']) {
        expect(isQuranCourse(c), isFalse, reason: c);
      }
    });

    test('ClassReport and StudentProgress read both ranges', () {
      final r = ClassReport.fromJson({
        'session_id': 's',
        'starts_at': '2026-12-22T16:45:00Z',
        'student_name': 'Yusuf',
        'course': 'nazra',
        ...range.toJson(),
        ...const AyahRange.inSurah(3, 12, 15).toJson(prefix: 'hw_'),
      });
      expect(r.lessonRange, range);
      expect(r.homeworkRange, const AyahRange.inSurah(3, 12, 15));
      final none = ClassReport.fromJson({'session_id': 's', 'starts_at': '2026-12-22T16:45:00Z', 'student_name': 'Aisha', 'course': 'noorani_qaida'});
      expect(none.lessonRange, isNull);
      expect(none.homeworkRange, isNull);
      final p = StudentProgress.fromJson({'full_name': 'Yusuf', 'course': 'nazra', ...range.toJson(), ...range.toJson(prefix: 'hw_')});
      expect(p.lessonRange, range);
      expect(p.homeworkRange, range);
    });

    test('the save calls send p_set_ayahs and the p_ / p_hw_ columns', () {
      expect(ayahRangeParams(false, range, range), {'p_set_ayahs': false});
      expect(ayahRangeParams(true, range, null), {
        'p_set_ayahs': true,
        'p_surah_from': 3,
        'p_ayah_from': 12,
        'p_surah_to': 3,
        'p_ayah_to': 21,
      });
      expect(ayahRangeParams(true, null, range).keys, ['p_set_ayahs', 'p_hw_surah_from', 'p_hw_ayah_from', 'p_hw_surah_to', 'p_hw_ayah_to']);
    });
  });

  testWidgets('the surah names come from the bundled file', (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final names = await tester.runAsync(() => container.read(surahNamesProvider.future));
    expect(names, _names);
    expect(names, hasLength(114));
    expect(surahLabel(names, 3), names![2]);
    expect(surahLabel(null, 3), 'Surah 3');
  });

  group('the controller', () {
    test('set, range, one ayah, another surah, draft and restore', () {
      final c = AyahRangeController(range);
      expect(c.range, range);
      expect(c.problem(), isNull);
      c.toAyah.text = '';
      expect(c.range, const AyahRange.inSurah(3, 12, 12), reason: 'an empty To is one ayah');
      c.toAyah.text = '201';
      expect(c.range, isNull);
      expect(c.problem(), 'Surah 3 has 200 ayahs.');
      c.setOtherSurah(true);
      expect(c.problem(), 'Choose the surah it ends in.');
      c.pickEndSurah(4);
      c.toAyah.text = '5';
      expect(c.range, const AyahRange(fromSurah: 3, fromAyah: 12, toSurah: 4, toAyah: 5));
      final d = c.draft;
      final back = AyahRangeController()..restore(d);
      expect(back.range, c.range);
      c.clear();
      expect(c.isEmpty, isTrue);
      expect(c.range, isNull);
      expect(c.problem(), isNull);
      expect(c.draft, '');
      expect(c.changed, isTrue);
      c.dispose();
      back.dispose();
    });
  });

  group('demo data and saves', () {
    test('the Nazra learners\' reports have ranges; Yusuf\'s newest sent is 3:12 to 3:21; Aisha (Qaida) has none', () async {
      DemoReportsRepository();
      final all = DemoReportsRepository.everyoneById().values.toList();
      final yusuf = all.where((r) => r.studentName == 'Yusuf' && r.isSent && r.studentMark != 'absent').toList()
        ..sort((a, b) => b.startsAt.compareTo(a.startsAt));
      expect(yusuf.first.lessonRange, range);
      expect(yusuf.first.homeworkRange, range);
      expect(yusuf.first.covered, contains('3:12 to 3:21'));
      expect(now.difference(yusuf.first.startsAt).inDays, lessThan(7), reason: 'one this week');
      expect(yusuf.where((r) => r.lessonRange != null).length, greaterThan(1));
      final ibrahim = all.where((r) => r.studentName == 'Ibrahim' && r.isSent && r.studentMark != 'absent');
      expect(ibrahim, isNotEmpty);
      for (final r in [...yusuf, ...ibrahim]) {
        expect(r.lessonRange, isNotNull, reason: r.sessionId);
        expect(r.lessonRange!.problem(), isNull, reason: r.sessionId);
      }
      expect(all.where((r) => r.studentName == 'Aisha').every((r) => r.lessonRange == null && r.homeworkRange == null), isTrue);
    });

    test('the Teacher\'s save keeps, sets, fills and refuses ranges as the server', () async {
      final repo = DemoReportsRepository();
      await repo.saveLessonLog('today-Yusuf', lesson: 'Surah Aal-i-Imraan', fromRef: '', toRef: '', homework: '',
          setRanges: true, lessonRange: range, homeworkRange: range);
      var r = await repo.get('today-Yusuf');
      expect(r.lessonRange, range);
      expect(r.homeworkRange, range);
      expect((r.fromRef, r.toRef, r.homework), ('3:12', '3:21', 'Ayahs 3:12–3:21'));
      // Without setRanges the ranges stay.
      await repo.saveLessonLog('today-Yusuf', lesson: 'Surah Aal-i-Imraan', notes: 'Edited');
      r = await repo.get('today-Yusuf');
      expect(r.lessonRange, range);
      // A bad range is refused, nothing changes.
      await expectLater(
          repo.saveLessonLog('today-Yusuf', lesson: 'X', setRanges: true, lessonRange: const AyahRange.inSurah(3, 12, 201)),
          throwsA(isA<StateError>().having((e) => e.message, 'message', 'Lesson ayahs: Surah 3 has 200 ayahs.')));
      expect((await repo.get('today-Yusuf')).lesson, 'Surah Aal-i-Imraan');
      // Cleared.
      await repo.saveLessonLog('today-Yusuf', lesson: 'Surah Aal-i-Imraan', setRanges: true);
      r = await repo.get('today-Yusuf');
      expect(r.lessonRange, isNull);
      expect(r.homeworkRange, isNull);
    });

    test('the QC\'s report sets or clears the ranges only when asked', () async {
      final repo = DemoReportsRepository();
      final r0 = await repo.get('today-Yusuf');
      debugSetClock(package_clock.Clock.fixed((r0.endsAt ?? r0.startsAt).add(const Duration(hours: 1))));
      await repo.markAttendance('today-Yusuf', 'student', 'present');
      await repo.saveLessonLog('today-Yusuf', lesson: 'Surah Aal-i-Imraan', setRanges: true, lessonRange: range);
      await repo.sendReport('today-Yusuf', 'Read well.', 30);
      expect((await repo.get('today-Yusuf')).lessonRange, range);
      await expectLater(
          repo.sendReport('today-Yusuf', 'Read well.', 30, setRanges: true, homeworkRange: const AyahRange.inSurah(3, 21, 12)),
          throwsA(isA<StateError>().having((e) => e.message, 'message', startsWith('Homework ayahs: The range ends before'))));
      await repo.sendReport('today-Yusuf', 'Read well.', 30,
          setRanges: true, lessonRange: const AyahRange.inSurah(3, 12, 25), homeworkRange: range);
      final r = await repo.get('today-Yusuf');
      expect(r.lessonRange, const AyahRange.inSurah(3, 12, 25));
      expect(r.homeworkRange, range);
      expect(r.lesson, 'Surah Aal-i-Imraan');
    });
  });

  group('the field', () {
    testWidgets('pick a surah by name, write the ayahs, see the count, clear', (tester) async {
      final c = AyahRangeController();
      addTearDown(c.dispose);
      await _host(tester, user: teacher, home: ListView(padding: const EdgeInsets.all(16), children: [
        AyahRangeField(id: 'lesson-ayahs', label: 'Lesson ayahs (optional)', controller: c),
      ]));
      expect(find.text('Clear'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('lesson-ayahs-surah')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('surah-search')), 'imraan');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('surah-pick-3')), findsOneWidget);
      expect(find.byKey(const ValueKey('surah-pick-2')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('surah-pick-3')));
      await tester.pumpAndSettle();
      final name = _names[2];
      expect(find.text('3 · $name'), findsOneWidget);
      expect(find.text('$name has 200 ayahs. Write the first ayah.'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('lesson-ayahs-from')), '12');
      await tester.enterText(find.byKey(const ValueKey('lesson-ayahs-to')), '201');
      await tester.pumpAndSettle();
      expect(find.text('$name has 200 ayahs.'), findsOneWidget);
      expect(c.range, isNull);
      await tester.enterText(find.byKey(const ValueKey('lesson-ayahs-to')), '21');
      await tester.pumpAndSettle();
      expect(c.range, range);
      expect(find.text('$name 3:12–3:21'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('lesson-ayahs-clear')));
      await tester.pumpAndSettle();
      expect(c.isEmpty, isTrue);
      expect(find.text('Clear'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('the Teacher\'s lesson log', () {
    testWidgets('a Nazra class: the ranges are prefilled, changed and saved in the demo', (tester) async {
      final r = _yusufLatest();
      await _openLog(tester, _itemOf(r));
      await _show(tester, find.byKey(const ValueKey('lesson-ayahs-to')));
      expect(find.text('Lesson ayahs (optional)'), findsOneWidget);
      expect(find.widgetWithText(TextField, '12'), findsWidgets);
      expect(find.widgetWithText(TextField, '21'), findsWidgets);
      await tester.enterText(find.byKey(const ValueKey('lesson-ayahs-to')), '25');
      await _show(tester, find.byKey(const ValueKey('homework-ayahs-clear')));
      expect(find.text('Homework ayahs (optional)'), findsOneWidget);
      expect(find.widgetWithText(TextField, '21'), findsWidgets);
      await tester.tap(find.byKey(const ValueKey('homework-ayahs-clear')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save remarks'));
      await tester.pumpAndSettle();
      final saved = await DemoReportsRepository().get(r.sessionId);
      expect(saved.lessonRange, const AyahRange.inSurah(3, 12, 25));
      expect(saved.homeworkRange, isNull);
      expect(saved.lesson, 'Surah Aal-i-Imraan');
    });

    testWidgets('a bad range stops the save with the reason', (tester) async {
      final r = _yusufLatest();
      await _openLog(tester, _itemOf(r));
      await _show(tester, find.byKey(const ValueKey('lesson-ayahs-to')));
      await tester.enterText(find.byKey(const ValueKey('lesson-ayahs-to')), '205');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save remarks'));
      await tester.pumpAndSettle();
      expect(find.textContaining('has 200 ayahs.'), findsWidgets);
      expect(find.byType(LessonLogScreen), findsOneWidget);
      expect((await DemoReportsRepository().get(r.sessionId)).lessonRange, range);
    });

    testWidgets('hidden for Noorani Qaida', (tester) async {
      DemoReportsRepository();
      final aisha = DemoReportsRepository.everyoneById().values.firstWhere((r) => r.studentName == 'Aisha');
      await _openLog(tester, _itemOf(aisha));
      expect(find.text('From (page or ayah)'), findsOneWidget);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -2000));
      await tester.pumpAndSettle();
      expect(find.text('Save remarks'), findsOneWidget);
      expect(find.text('Lesson ayahs (optional)'), findsNothing);
      expect(find.text('Homework ayahs (optional)'), findsNothing);
    });
  });

  group('the QC\'s daily report', () {
    testWidgets('prefilled from the Teacher\'s log; the QC corrects it and resends', (tester) async {
      final r = _yusufLatest();
      await _openReport(tester, _itemOf(r));
      await _show(tester, find.byKey(const ValueKey('lesson-ayahs-to')));
      expect(find.text('Ayahs to listen to'), findsOneWidget);
      expect(find.widgetWithText(TextField, '21'), findsWidgets);
      await tester.enterText(find.byKey(const ValueKey('lesson-ayahs-to')), '30');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Edit and resend'));
      await tester.pumpAndSettle();
      final saved = await DemoReportsRepository().get(r.sessionId);
      expect(saved.lessonRange, const AyahRange.inSurah(3, 12, 30));
      expect(saved.homeworkRange, range);
      expect(saved.lesson, 'Surah Aal-i-Imraan');
    });

    testWidgets('untouched ranges are not sent', (tester) async {
      final r = _yusufLatest();
      await _openReport(tester, _itemOf(r));
      // The Teacher changes the log while the QC has the report open.
      await DemoReportsRepository().saveLessonLog(r.sessionId,
          lesson: r.lesson, setRanges: true, lessonRange: const AyahRange.inSurah(3, 12, 40), homeworkRange: range);
      await tester.tap(find.text('Edit and resend'));
      await tester.pumpAndSettle();
      expect((await DemoReportsRepository().get(r.sessionId)).lessonRange, const AyahRange.inSurah(3, 12, 40));
    });

    testWidgets('hidden for Noorani Qaida', (tester) async {
      DemoReportsRepository();
      final aisha = DemoReportsRepository.everyoneById().values.firstWhere((r) => r.studentName == 'Aisha' && r.isSent);
      await _openReport(tester, _itemOf(aisha));
      expect(find.text('Ayahs to listen to'), findsNothing);
      expect(find.text('Lesson ayahs (optional)'), findsNothing);
    });
  });

  for (final (size, scale) in [(const Size(360, 780), 1.0), (const Size(320, 640), 1.3)]) {
    final where = '${size.width.toInt()} x ${size.height.toInt()} at ${scale}x';
    testWidgets('the lesson log fits $where, with another surah and the picker open', (tester) async {
      await _openLog(tester, _itemOf(_yusufLatest()), size: size, scale: scale);
      await _show(tester, find.byKey(const ValueKey('lesson-ayahs-other')));
      await tester.tap(find.byKey(const ValueKey('lesson-ayahs-other')));
      await tester.pumpAndSettle();
      await _show(tester, find.byKey(const ValueKey('lesson-ayahs-end-surah')));
      await tester.tap(find.byKey(const ValueKey('lesson-ayahs-end-surah')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('surah-pick-1')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('surah-pick-4')));
      await tester.pumpAndSettle();
      await _show(tester, find.byKey(const ValueKey('lesson-ayahs-to')));
      await tester.enterText(find.byKey(const ValueKey('lesson-ayahs-to')), '999');
      await tester.pumpAndSettle();
      expect(find.text('${_names[3]} has 176 ayahs.'), findsOneWidget);
      await _show(tester, find.byKey(const ValueKey('homework-ayahs-clear')));
      expect(tester.takeException(), isNull);
    });

    testWidgets('the QC\'s report fits $where', (tester) async {
      await _openReport(tester, _itemOf(_yusufLatest()), size: size, scale: scale);
      await _show(tester, find.byKey(const ValueKey('homework-ayahs-other')));
      await tester.tap(find.byKey(const ValueKey('homework-ayahs-other')));
      await tester.pumpAndSettle();
      await _show(tester, find.byKey(const ValueKey('homework-ayahs-note')));
      await tester.pumpAndSettle();
      expect(find.text('Choose the surah it ends in.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}

/// The surahs' names, read from the bundled file (as the app does).
final _names = [
  for (final n in (jsonDecode(File(surahNamesFile).readAsStringSync()) as Map<String, dynamic>)['names'] as List) (n as List).first as String,
];

/// Brings [f] to the middle of the screen's list, building it first.
Future<void> _show(WidgetTester tester, Finder f) async {
  if (f.evaluate().isEmpty) await tester.scrollUntilVisible(f, 150, scrollable: find.byType(Scrollable).first);
  await tester.pumpAndSettle();
  await Scrollable.ensureVisible(tester.element(f), alignment: 0.5);
  await tester.pumpAndSettle();
}

/// Yusuf's newest sent report in the demo: Aal-i-Imraan 3:12 to 3:21.
ClassReport _yusufLatest() {
  DemoReportsRepository();
  return (DemoReportsRepository.everyoneById().values.where((r) => r.studentName == 'Yusuf' && r.isSent && r.studentMark != 'absent').toList()
        ..sort((a, b) => b.startsAt.compareTo(a.startsAt)))
      .first;
}

ClassItem _itemOf(ClassReport r) => ClassItem(
    id: r.sessionId,
    studentName: r.studentName,
    course: r.course,
    startsAt: r.startsAt,
    endsAt: r.endsAt ?? r.startsAt.add(const Duration(minutes: 30)),
    status: 'done');

Future<void> _openLog(WidgetTester tester, ClassItem item, {Size size = const Size(360, 780), double scale = 1.0}) async {
  await _host(tester,
      user: const AppUser(id: 'demo-teacher', name: 'Ustadha Amina', role: AppRole.teacher, demo: true),
      size: size,
      scale: scale,
      overrides: [lastLessonProvider.overrideWith((ref, k) async => null)],
      home: Builder(builder: (c) => Center(child: TextButton(onPressed: () => LessonLogScreen.open(c, item), child: const Text('Open')))));
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

Future<void> _openReport(WidgetTester tester, ClassItem item, {Size size = const Size(360, 780), double scale = 1.0}) async {
  await _host(tester,
      user: const AppUser(id: 'demo-qc', name: 'Sana', role: AppRole.qc, demo: true),
      size: size,
      scale: scale,
      home: Builder(builder: (c) => Center(child: TextButton(onPressed: () => ClassReportScreen.open(c, item), child: const Text('Open')))));
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

Future<void> _host(WidgetTester tester,
    {required AppUser user,
    required Widget home,
    List<Override> overrides = const [],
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
      surahNamesProvider.overrideWith((ref) async => _names),
      ...overrides,
    ],
    child: MaterialApp(
      theme: RattilTheme.light(),
      builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
      home: Scaffold(body: home),
    ),
  ));
  await tester.pumpAndSettle();
}
