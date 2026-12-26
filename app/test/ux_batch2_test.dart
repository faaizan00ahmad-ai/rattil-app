import 'dart:math' as math;

import 'package:clock/clock.dart' as package_clock;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/core/clock.dart';
import 'package:rattil/core/live_data.dart';
import 'package:rattil/core/roles.dart';
import 'package:rattil/core/session.dart';
import 'package:rattil/core/theme.dart';
import 'package:rattil/data/account_repository.dart';
import 'package:rattil/data/class_flow_repository.dart';
import 'package:rattil/data/class_item.dart';
import 'package:rattil/data/classes_repository.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/data/notifications_repository.dart';
import 'package:rattil/data/qc_repository.dart';
import 'package:rattil/data/reports_repository.dart';
import 'package:rattil/data/sample_data.dart';
import 'package:rattil/features/qc/class_report_screen.dart';
import 'package:rattil/features/qc/qc_today_screen.dart';
import 'package:rattil/features/qc/qc_reports_lists.dart';
import 'package:rattil/features/teacher/lesson_log_screen.dart';
import 'package:rattil/features/teacher/students_screen.dart';
import 'package:rattil/shared/arabic_text.dart';
import 'package:rattil/shared/class_actions.dart';
import 'package:rattil/shared/pdf_fonts.dart';
import 'package:rattil/shared/report_pdf.dart';
import 'package:rattil/shared/notifications_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'shell_helpers.dart' as shell;

/// UX batch 2 (design system, Teacher and QC): pills, the profile menu, the
/// QC inbox, friendly load errors, the class sheet, cancelled classes,
/// drafts and the report countdown. Every widget test sets a fixed clock.
void main() {
  package_clock.Clock? saved;
  setUp(() {
    saved = debugClockOverride;
    SharedPreferences.setMockInitialValues({});
  });
  tearDown(() => debugSetClock(saved));
  void at(DateTime utc) => debugSetClock(package_clock.Clock.fixed(utc));

  // Tue 22 Dec 2026, 23:00 PKT (18:00 UTC).
  final aisha = ClassItem(
      id: 'today-Aisha', studentId: 'demo-Aisha', studentName: 'Aisha', course: 'Noorani Qaida',
      startsAt: DateTime.utc(2026, 12, 22, 18), endsAt: DateTime.utc(2026, 12, 22, 18, 30), status: 'scheduled');

  const teacher = AppUser(id: 'demo-teacher', name: 'Ustadha Amina', role: AppRole.teacher, demo: true);
  const qc = AppUser(id: 'demo-qc', name: 'Sana', role: AppRole.qc, demo: true);
  const parent = AppUser(id: 'demo-parent', name: 'Ahmed Khan', role: AppRole.parent, demo: true);

  Future<void> start(WidgetTester tester, AppUser user,
      {Future<List<ClassItem>> Function()? classes}) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        initialUserProvider.overrideWithValue(user),
        shiftClassesProvider.overrideWith((ref, shift) => classes?.call() ?? Future.value([aisha])),
        previousShiftClassesProvider.overrideWith((ref, shift) async => const []),
      ],
      child: const RattilApp(),
    ));
    await tester.pumpAndSettle();
    await shell.enterClasses(tester);
  }

  group('B-101 status pills', () {
    test('due dates: overdue is bad, under a day is warn, later is plain', () {
      final now = DateTime.utc(2026, 12, 22, 12);
      expect(dueTone(now.subtract(const Duration(minutes: 1)), now), PillTone.bad);
      expect(dueTone(now.add(const Duration(hours: 23)), now), PillTone.warn);
      expect(dueTone(now.add(const Duration(days: 3)), now), PillTone.neutral);
    });

    test('QC stages: only what needs doing is warn, done is good', () {
      expect(stageTone(ClassStage.upcoming), PillTone.neutral);
      expect(stageTone(ClassStage.live), PillTone.neutral);
      expect(stageTone(ClassStage.startNow), PillTone.warn);
      expect(stageTone(ClassStage.done), PillTone.good);
    });

    testWidgets('a pill is never yellow and its text keeps 4.5:1 on white', (tester) async {
      await tester.pumpWidget(MaterialApp(
          theme: RattilTheme.light(),
          home: const Scaffold(
              body: Column(children: [
            StatusPill('Plain'),
            StatusPill('Warn', tone: PillTone.warn),
            StatusPill('Bad', tone: PillTone.bad),
            StatusPill('Good', tone: PillTone.good),
          ]))));
      for (final t in PillTone.values) {
        final c = StatusPill.colorOf(t);
        // No yellow: red and green together well above blue.
        expect(c.r > 0.7 && c.g > 0.7 && c.b < 0.4, isFalse, reason: '$t');
        expect(_contrast(c, Colors.white), greaterThanOrEqualTo(4.5), reason: '$t');
      }
      expect(_contrast(RattilColors.ink2, Colors.white), greaterThanOrEqualTo(4.5));
    });
  });

  group('B-137 report countdown', () {
    test('"Report due · 1 h 20 m left", warn under 30 minutes, bad once overdue', () {
      expect(reportDueLabel(const Duration(hours: 1, minutes: 20)), 'Report due · 1 h 20 m left');
      expect(reportDueTone(const Duration(hours: 1, minutes: 20)), PillTone.neutral);
      expect(reportDueTone(const Duration(minutes: 29)), PillTone.warn);
      expect(reportDueLabel(const Duration(minutes: -25)), 'Report overdue · 25 m');
      expect(reportDueTone(const Duration(minutes: -25)), PillTone.bad);
    });

    test('time left counts from the class end plus the Admin\'s hours', () {
      final left = reportTimeLeft(aisha, now: DateTime.utc(2026, 12, 22, 19, 10), dueHours: 2);
      expect(left, const Duration(hours: 1, minutes: 20));
    });

    testWidgets('the QC card shows the countdown', (tester) async {
      at(DateTime.utc(2026, 12, 22, 18, 45)); // 15 minutes after Aisha's class
      await start(tester, qc);
      // B-281: the card sits under the tiles, the hero and the chips.
      await tester.scrollUntilVisible(find.text('Write report'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.textContaining(RegExp(r'Report due · \d+ h( \d+ m)? left')), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });

  group('B-105 profile menu', () {
    testWidgets('staff title names the team; Sign out is in the menu and asks first', (tester) async {
      at(DateTime.utc(2026, 12, 22, 17));
      await start(tester, teacher);
      expect(find.textContaining('Ustadha Amina · Team Amina'), findsOneWidget);
      expect(find.byTooltip('Sign out'), findsNothing);
      expect(await shell.profileMenuHas(tester, 'My pay'), isTrue);
      await shell.tapProfileItem(tester, 'Sign out');
      expect(find.text('Sign out of Rattil?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Ustadha Amina · Team Amina'), findsOneWidget, reason: 'still signed in');
      expect(tester.takeException(), isNull);
    });
  });

  group('B-104 QC tabs', () {
    testWidgets('five tabs, with Messages and Complaints in one Inbox', (tester) async {
      at(DateTime.utc(2026, 12, 22, 17));
      await start(tester, qc);
      final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
      expect(bar.destinations.length, 5);
      await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Inbox')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('inbox-messages')), findsOneWidget);
      expect(find.byKey(const ValueKey('inbox-complaints')), findsOneWidget);
      expect(find.textContaining(RegExp(r'^Messages \(\d+\)$')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    test('a chat notice opens the Inbox', () {
      expect(tabsForNotice('chat'), contains('Inbox'));
      expect(tabsForNotice('class_cancelled').first, 'Timetable');
    });
  });

  group('B-107 friendly load errors', () {
    for (final user in [teacher, qc]) {
      testWidgets('${user.role.name} Today says what did not load, with Retry', (tester) async {
        at(DateTime.utc(2026, 12, 22, 17));
        var fail = true;
        await start(tester, user, classes: () async {
          if (fail) throw Exception('SocketException: Failed host lookup');
          return [aisha];
        });
        expect(find.textContaining('Could not load your classes.'), findsOneWidget);
        expect(find.textContaining('Check your internet.'), findsOneWidget);
        expect(find.textContaining('SocketException'), findsNothing);
        fail = false;
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Aisha'), findsWidgets);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('B-157 live Today', () {
    testWidgets('Teacher Today says when it updated', (tester) async {
      at(DateTime.utc(2026, 12, 22, 18, 5)); // during Aisha's class
      await start(tester, teacher);
      expect(find.byKey(const ValueKey('updated-at')), findsOneWidget);
      expect((tester.widget<Text>(find.byKey(const ValueKey('updated-at'))).data!), startsWith('Updated '));
    });

    test('a class counts as live from 10 minutes before to its end', () {
      expect(anyClassLiveAt(DateTime.utc(2026, 12, 22, 17, 49)), isFalse);
      expect(anyClassLiveAt(DateTime.utc(2026, 12, 22, 17, 50)), isTrue);
      expect(anyClassLiveAt(DateTime.utc(2026, 12, 22, 18, 30)), isFalse);
    });
  });

  group('B-143 and B-144 the class sheet and cancelled classes', () {
    testWidgets('the QC\'s sheet offers Start class and Attendance; the Teacher\'s Join', (tester) async {
      at(DateTime.utc(2026, 12, 22, 17, 55));
      await start(tester, qc);
      openClassActions(tester.element(find.byType(NavigationBar)), aisha);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('Start class'), findsWidgets);
      expect(find.text('Attendance'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    test('a cancelled class keeps its place with what happens next', () {
      final makeup = ClassItem(
          id: 'x', studentName: 'Aisha', course: 'Nazra', startsAt: aisha.startsAt, endsAt: aisha.endsAt, status: 'cancelled');
      final taken = ClassItem(
          id: 'y', studentName: 'Aisha', course: 'Nazra', startsAt: aisha.startsAt, endsAt: aisha.endsAt, status: 'cancelled_taken');
      expect(makeup.notRunningLabel, 'Cancelled · makeup pending');
      expect(taken.notRunningLabel, 'Cancelled · counts as taken');
      expect(aisha.notRunningLabel, isNull);
      DemoClassChanges.cancelled['today-Aisha'] = 'makeup_credit';
      expect(DemoClassChanges.apply([aisha]).single.notRunningLabel, 'Cancelled · makeup pending');
    });

    testWidgets('a parent sees the 12-hour rule before cancelling', (tester) async {
      at(DateTime.utc(2026, 12, 22, 12));
      await start(tester, parent);
      final soon = ClassItem(
          id: 'demo-soon', studentName: 'Aisha', course: 'Nazra',
          startsAt: DateTime.utc(2026, 12, 22, 18), endsAt: DateTime.utc(2026, 12, 22, 18, 30), status: 'scheduled');
      openClassActions(tester.element(find.byType(NavigationBar)), soon);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text('Cancel this class'), findsOneWidget);
      expect(find.textContaining('$cancelNoticeHours hours'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });

  group('B-158 the team is told', () {
    test('a family\'s cancel reaches the Teacher and the QC, naming the learner', () async {
      at(DateTime.utc(2026, 12, 22, 7));
      final now = clock.now();
      final c = SampleData.classesBetween(now.add(const Duration(days: 2)), now.add(const Duration(days: 9))).first;
      await DemoAccountRepository().cancelClass(c.id, 'Travelling');
      for (final id in ['demo-teacher', 'demo-qc']) {
        final notices = await DemoNotificationsRepository(userId: id, classNotices: false).recent();
        final told = notices.where((n) => n.kind == 'class_cancelled').toList();
        expect(told, hasLength(1), reason: id);
        expect(told.single.body, contains(c.studentName));
      }
      final family = await DemoNotificationsRepository(userId: 'demo-parent', classNotices: false).recent();
      expect(family.where((n) => n.kind == 'class_cancelled'), isEmpty);
    });
  });

  group('B-136 remarks form', () {
    Future<void> openRemarks(WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          initialUserProvider.overrideWithValue(teacher),
          reportProvider.overrideWith((ref, id) async => ClassReport(
              sessionId: id, startsAt: aisha.startsAt, studentName: 'Aisha', course: 'Noorani Qaida')),
          lastLessonProvider.overrideWith((ref, k) async => null),
        ],
        child: MaterialApp(theme: RattilTheme.light(), home: Scaffold(body: Builder(builder: (c) {
          return Center(child: TextButton(onPressed: () => LessonLogScreen.open(c, aisha), child: const Text('Open')));
        }))),
      ));
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
    }

    testWidgets('"Write what was taught" shows under the Lesson field; From and To say page or ayah', (tester) async {
      await openRemarks(tester);
      expect(find.text('From (page or ayah)'), findsOneWidget);
      expect(find.text('To (page or ayah)'), findsOneWidget);
      await tester.tap(find.text('Save remarks'));
      await tester.pumpAndSettle();
      final field = tester.widget<TextField>(find.widgetWithText(TextField, 'Lesson or surah'));
      expect(field.decoration?.errorText, 'Write what was taught');
      expect(tester.takeException(), isNull);
    });

    testWidgets('leaving and coming back keeps a draft for the class', (tester) async {
      await openRemarks(tester);
      await tester.enterText(find.widgetWithText(TextField, 'Lesson or surah'), 'Qaida lesson 9');
      await tester.pump(const Duration(seconds: 1));
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect((await RemarksDrafts.load('today-Aisha'))?['lesson'], 'Qaida lesson 9');
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.text('Qaida lesson 9'), findsOneWidget);
      expect(find.textContaining('unsaved remarks from earlier'), findsOneWidget);
    });

    testWidgets('Remarks is offered from the class start, not before', (tester) async {
      at(DateTime.utc(2026, 12, 22, 17, 50));
      await start(tester, teacher);
      expect(find.text('Remarks'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('B-137 report drafts and resend', () {
    test('a resent report keeps the earlier one', () async {
      at(DateTime.utc(2026, 12, 22, 19));
      final repo = DemoReportsRepository();
      final r = await repo.get('today-Aisha');
      at((r.endsAt ?? r.startsAt).add(const Duration(hours: 1))); // after the class
      await repo.markAttendance('today-Aisha', 'student', 'present');
      await repo.sendReport('today-Aisha', 'Read well.', 30, recitation: 4);
      expect(await repo.history('today-Aisha'), isEmpty);
      await repo.sendReport('today-Aisha', 'Read very well.', 30, recitation: 5);
      final h = await repo.history('today-Aisha');
      expect(h, hasLength(1));
      expect(h.single.qcNotes, 'Read well.');
      expect((await repo.get('today-Aisha')).qcNotes, 'Read very well.');
    });

    test('ratings and notes are kept on the phone until sent', () async {
      await ReportDrafts.save('today-Aisha', {'notes': 'Good focus', 'recitation': 4});
      expect((await ReportDrafts.load('today-Aisha'))?['notes'], 'Good focus');
      await ReportDrafts.clear('today-Aisha');
      expect(await ReportDrafts.load('today-Aisha'), isNull);
    });
  });

  group('B-145 Teacher Students', () {
    const amna = StudentProgress(studentId: 's1', name: 'Amna', course: 'nazra');
    const bilal = StudentProgress(studentId: 's2', name: 'Bilal', course: 'nazra');
    const zara = StudentProgress(studentId: 's3', name: 'Zara', course: 'nazra');
    ClassItem cls(String id, String who, DateTime at, {String status = 'scheduled', String? zone}) => ClassItem(
        id: id, studentId: id.split('-').first, studentName: who, course: 'nazra',
        startsAt: at, endsAt: at.add(const Duration(minutes: 30)), status: status, homeZone: zone);

    test('the next class skips past and cancelled ones; learners sort by it', () {
      final now = DateTime.utc(2026, 12, 22, 12);
      final classes = [
        cls('s1-a', 'Amna', DateTime.utc(2026, 12, 22, 10)), // over
        cls('s1-b', 'Amna', DateTime.utc(2026, 12, 23, 16), status: 'cancelled'),
        cls('s1-c', 'Amna', DateTime.utc(2026, 12, 24, 16)),
        cls('s2-a', 'Bilal', DateTime.utc(2026, 12, 23, 16)),
      ];
      expect(nextClassOf(amna, classes, now)?.id, 's1-c');
      expect(nextClassOf(bilal, classes, now)?.id, 's2-a');
      expect(nextClassOf(zara, classes, now), isNull);
      final next = {for (final s in [amna, bilal, zara]) s: nextClassOf(s, classes, now)};
      expect(byNextClass([zara, amna, bilal], next).map((s) => s.name), ['Bilal', 'Amna', 'Zara']);
    });

    test('"Next: Thu 9:00 PM (4:00 PM London)" names the family\'s time when it differs', () {
      final c = cls('s1-x', 'Amna', DateTime.utc(2026, 12, 24, 16));
      final line = nextClassLine(c, 'Europe/London');
      final sameZone = c.startsAt.toLocal().timeZoneOffset == Duration.zero;
      expect(line, startsWith('Next: Thu '));
      expect(line.contains('(4:00 PM London)'), !sameZone);
      expect(nextClassLine(c, null), isNot(contains('(')));
    });

    test('search shows from 9 learners', () => expect(studentsSearchFrom, 9));
  });

  group('B-146 QC Reports groups', () {
    final now = DateTime.utc(2026, 12, 22, 20);
    ClassReport rep(String id, DateTime at, {bool sent = false, bool assessment = false}) => ClassReport(
        sessionId: id, startsAt: at, endsAt: at.add(const Duration(minutes: 30)), studentName: 'Aisha', course: 'nazra',
        sentAt: sent ? at.add(const Duration(hours: 1)) : null, isAssessment: assessment);

    test('To send has ended classes only; Sent comes after; assessments are elsewhere', () {
      final g = qcDailyGroups([
        rep('running', DateTime.utc(2026, 12, 22, 19, 45)),
        rep('ended', DateTime.utc(2026, 12, 22, 18)),
        rep('sent', DateTime.utc(2026, 12, 21, 18), sent: true),
        rep('placement', DateTime.utc(2026, 12, 22, 17), assessment: true),
      ], now);
      expect(g.toSend.map((r) => r.sessionId), ['ended']);
      expect(g.sent.map((r) => r.sessionId), ['sent']);
    });

    test('a held assessment without scores is pending', () {
      final reports = [
        rep('m1', DateTime.utc(2026, 12, 22, 19), assessment: true),
        rep('m2', DateTime.utc(2026, 12, 21, 19), assessment: true),
        rep('m3', DateTime.utc(2026, 12, 23, 19), assessment: true), // not yet
      ];
      final scored = [const Assessment(sessionId: 'm2', studentName: 'Maryam', scores: {'letters': 3})];
      expect(pendingAssessments(reports, scored, now).map((r) => r.sessionId), ['m1']);
    });
  });

  group('B-152 team attendance sheet', () {
    testWidgets('Excused and Not marked columns, one Unmarked chip, Submit says what is missing', (tester) async {
      at(DateTime.utc(2026, 12, 22, 19));
      await start(tester, qc);
      await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Team')));
      await tester.pumpAndSettle();
      expect(find.text('Excused'), findsOneWidget);
      expect(find.text('Not marked'), findsOneWidget);
      expect(tester.widget<Text>(find.text('Excused')).style?.fontSize, 11);
      expect(find.byIcon(Icons.error_outline), findsNothing);
      final mark = find.textContaining(RegExp(r'^Mark \d+ class(es)? to submit$'));
      expect(mark, findsOneWidget);
      if (mark.evaluate().isNotEmpty) {
        final n = RegExp(r'\d+').firstMatch(tester.widget<Text>(mark).data!)!.group(0);
        await tester.tap(mark);
        await tester.pumpAndSettle();
        expect(find.text('Unmarked ($n)'), findsOneWidget);
        expect(tester.widget<FilterChip>(find.byKey(const ValueKey('unmarked-chip'))).selected, isTrue);
      } else {
        expect(find.widgetWithText(FilledButton, 'Submit'), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });
  });

  group('B-113 PDFs offline and in Style A', () {
    testWidgets('the fonts come with the app, and a report with Arabic embeds the Arabic font', (tester) async {
      final pdf = await tester.runAsync(() async {
        expect(await pdfTheme(), isNotNull);
        final r = ClassReport(
            sessionId: 's', startsAt: DateTime.utc(2026, 12, 22, 18), studentName: 'Aisha', course: 'nazra',
            qcNotes: 'Revise بِسْمِ اللَّهِ slowly.', sentAt: DateTime.utc(2026, 12, 22, 19));
        return dailyReportPdf(r);
      });
      final text = String.fromCharCodes(pdf!);
      expect(text, contains('NotoNaskhArabic'));
      expect(text, contains('NotoSans'));
    });

    test('Arabic in notes is picked out', () {
      expect(arabicRuns('Revise بِسْمِ اللَّهِ slowly.').map((r) => r.$2), [false, true, false]);
      expect(arabicRuns('No Arabic here'), [('No Arabic here', false)]);
      expect(arabicScale, 1.2);
    });

    testWidgets('the report view shows Arabic larger, in the Arabic font', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: ArabicAwareText('Revise بِسْمِ slowly', style: TextStyle(fontSize: 16)))));
      final rich = tester.widget<RichText>(find.byType(RichText));
      final spans = (rich.text as TextSpan).children!.first as TextSpan;
      final arabic = spans.children!.whereType<TextSpan>().firstWhere((t) => t.style?.fontFamily == 'AmiriQuran');
      expect(arabic.style!.fontSize, closeTo(19.2, 0.01));
    });
  });
}

bool anyClassLiveAt(DateTime now) => anyClassLive([
      ClassItem(
          id: 'a', studentName: 'A', course: 'Nazra', startsAt: DateTime.utc(2026, 12, 22, 18), endsAt: DateTime.utc(2026, 12, 22, 18, 30), status: 'scheduled')
    ], now);

double _lum(Color c) {
  double ch(double v) => v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * ch(c.r) + 0.7152 * ch(c.g) + 0.0722 * ch(c.b);
}

double _contrast(Color a, Color b) {
  final la = _lum(a), lb = _lum(b);
  return (la > lb ? la + 0.05 : lb + 0.05) / (la > lb ? lb + 0.05 : la + 0.05);
}
