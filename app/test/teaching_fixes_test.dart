import 'package:clock/clock.dart' as package_clock;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/core/clock.dart';
import 'package:rattil/core/formats.dart';
import 'package:rattil/core/roles.dart';
import 'package:rattil/core/session.dart';
import 'package:rattil/core/theme.dart';
import 'package:rattil/data/admin_repository.dart';
import 'package:rattil/data/chat_repository.dart';
import 'package:rattil/data/class_flow_repository.dart';
import 'package:rattil/data/class_item.dart';
import 'package:rattil/data/class_link_repository.dart';
import 'package:rattil/data/classes_repository.dart';
import 'package:rattil/data/complaints_repository.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/data/notifications_repository.dart';
import 'package:rattil/data/reports_repository.dart';
import 'package:rattil/data/sample_data.dart';
import 'package:rattil/data/teacher_repository.dart';
import 'package:rattil/features/qc/assessment_screen.dart';
import 'package:rattil/features/qc/attendance_sheet.dart';
import 'package:rattil/features/qc/qc_today_screen.dart';
import 'package:rattil/features/teacher/teacher_today_screen.dart';
import 'package:rattil/shared/chat_screens.dart';
import 'package:rattil/shared/class_actions.dart';
import 'package:rattil/shared/complaints_screen.dart';
import 'package:rattil/shared/notifications_screen.dart';
import 'package:rattil/shared/reports_list.dart';
import 'package:rattil/shared/timetable_list.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'shell_helpers.dart' as shell;

/// Teacher and QC fixes from the UX reviews (B-051, B-112, B-123, B-128,
/// B-137, B-139 to B-142, B-144, B-147, B-153 to B-155, B-244). Every widget
/// test sets a fixed clock, so nothing depends on the time of day.
void main() {
  package_clock.Clock? saved;
  setUp(() {
    saved = debugClockOverride;
    SharedPreferences.setMockInitialValues({});
  });
  tearDown(() => debugSetClock(saved));
  void at(DateTime utc) => debugSetClock(package_clock.Clock.fixed(utc));

  // Tue 22 Dec 2026, 23:00 PKT (18:00 UTC).
  final start0 = DateTime.utc(2026, 12, 22, 18);
  ClassItem cls(String name, DateTime starts, {int minutes = 30, String status = 'scheduled'}) => ClassItem(
      id: 'today-$name', studentId: 'demo-$name', studentName: name, course: 'Noorani Qaida',
      startsAt: starts, endsAt: starts.add(Duration(minutes: minutes)), status: status, homeZone: demoHomeZone);

  const teacher = AppUser(id: 'demo-teacher', name: 'Ustadha Amina', role: AppRole.teacher, demo: true);
  const qc = AppUser(id: 'demo-qc', name: 'Sana', role: AppRole.qc, demo: true);
  const parent = AppUser(id: 'demo-parent', name: 'Ahmed Khan', role: AppRole.parent, demo: true);
  const learner = AppUser(id: 'demo-learner', name: 'Aisha', role: AppRole.learner, demo: true);

  Future<void> start(WidgetTester tester, AppUser user, List<ClassItem> classes,
      {List<Override> more = const [], bool enter = true}) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        initialUserProvider.overrideWithValue(user),
        shiftClassesProvider.overrideWith((ref, shift) async => classes),
        previousShiftClassesProvider.overrideWith((ref, shift) async => const []),
        ...more,
      ],
      child: const RattilApp(),
    ));
    await tester.pumpAndSettle();
    if (enter) await shell.enterClasses(tester);
  }

  ProviderContainer containerOf(WidgetTester tester) => ProviderScope.containerOf(tester.element(find.byType(Scaffold).first));
  Finder list() => find.byType(Scrollable).first;

  group('B-051 Late after 10 minutes, Absent after 20, with the minutes', () {
    final s = DateTime.utc(2026, 12, 22, 21, 5);
    String? mark(int? joinedAfter, {int nowAfter = 25, int late = 10, int absent = 20}) => suggestedTeacherMark(
        startsAt: s,
        joinedAt: joinedAfter == null ? null : s.add(Duration(minutes: joinedAfter)),
        now: s.add(Duration(minutes: nowAfter)),
        lateAfter: late,
        absentAfter: absent);

    test('8 minutes is Present, 11 is Late, no join by 21 is Absent', () {
      expect(mark(8), 'present');
      expect(mark(11), 'late');
      expect(mark(null, nowAfter: 21), 'absent');
      expect(mark(null, nowAfter: 15), isNull, reason: 'not yet 20 minutes: nothing to suggest');
    });

    test('the line shows the suggestion until a mark is chosen, then the facts', () {
      final joined = s.add(const Duration(minutes: 8));
      expect(teacherJoinLine(startsAt: s, joinedAt: joined, suggested: 'present', chosen: null, absentAfter: 20),
          'Suggested: Present (joined on time)');
      expect(
          teacherJoinLine(
              startsAt: s, joinedAt: s.add(const Duration(minutes: 12)), suggested: 'late', chosen: null, absentAfter: 20),
          'Suggested: Late (joined 12 min after start)');
      expect(teacherJoinLine(startsAt: s, joinedAt: null, suggested: 'absent', chosen: null, absentAfter: 20),
          'Suggested: Absent (not joined 20 min after start)');
      final line = teacherJoinLine(startsAt: s, joinedAt: joined, suggested: 'present', chosen: 'late', absentAfter: 20);
      expect(line, matches(RegExp(r'^Joined \d{1,2}:\d\d.[AP]M · 8 min after start$')));
      expect(teacherJoinLine(startsAt: s, joinedAt: null, suggested: 'absent', chosen: 'present', absentAfter: 20),
          'Has not tapped Join class yet');
    });

    test('the demo settings say 10 and 20, and the report is due in 2 hours', () async {
      final container = ProviderContainer(overrides: [initialUserProvider.overrideWithValue(qc)]);
      addTearDown(container.dispose);
      await container.read(settingsProvider.future);
      expect(container.read(lateAfterMinutesProvider), 10);
      expect(container.read(absentAfterMinutesProvider), 20);
      // B-137 / B-052: docs/03 says within 2 hours of the class.
      expect(container.read(reportDueHoursProvider), 2);
      final c = cls('Aisha', start0);
      expect(reportTimeLeft(c, now: c.endsAt.add(const Duration(minutes: 40)), dueHours: 2), const Duration(minutes: 80));
    });

    for (final (minutes, expected) in [(8, 'Present'), (11, 'Late'), (21, null)]) {
      testWidgets('the sheet suggests ${expected ?? 'Absent'} for a Teacher ${minutes == 21 ? 'not joined by' : 'joined at'} $minutes min',
          (tester) async {
        final s = DateTime.utc(2026, 12, 22, 18);
        at(s.add(Duration(minutes: minutes == 21 ? 21 : minutes + 1)));
        await _sheet(tester, s, teacherJoin: minutes == 21 ? null : s.add(Duration(minutes: minutes)));
        final line = tester.widget<Text>(find.byKey(const ValueKey('teacher-join-line'))).data!;
        expect(line, startsWith('Suggested: ${expected ?? 'Absent'} ('));
        if (expected == 'Late') expect(line, contains('$minutes min after start'));
        // The Teacher's chip (the second row of marks) is the suggestion.
        bool chosen(String m) => tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, m).last).selected;
        expect(chosen(expected ?? 'Absent'), isTrue);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('the Admin setting, not a constant, decides: Late after 15 makes 11 minutes Present', (tester) async {
      final s = DateTime.utc(2026, 12, 22, 18);
      at(s.add(const Duration(minutes: 12)));
      await DemoAdminRepository().saveSetting('late_after_minutes', 15);
      await _sheet(tester, s, teacherJoin: s.add(const Duration(minutes: 11)));
      expect(tester.widget<Text>(find.byKey(const ValueKey('teacher-join-line'))).data, 'Suggested: Present (joined on time)');
    });

    testWidgets('B-139 choosing Late for the learner asks the join time and shows the minutes', (tester) async {
      final s = DateTime.utc(2026, 12, 22, 18);
      at(s.add(const Duration(minutes: 12)));
      await _sheet(tester, s);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Late').first);
      await tester.pumpAndSettle();
      expect(find.text('When did they join?'), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.byKey(const ValueKey('learner-late'))).data, '12 min late');
      expect(tester.takeException(), isNull);
    });
  });

  group('QC Today (B-128, B-142, B-112)', () {
    testWidgets('chips with counts, short tiles that filter, the date on one line, nothing cut at 360', (tester) async {
      at(start0.add(const Duration(minutes: 45))); // Aisha ended 15 min ago, Yusuf later.
      final aisha = cls('Aisha', start0);
      final yusuf = cls('Yusuf', start0.add(const Duration(hours: 2)));
      await start(tester, qc, [aisha, yusuf]);
      expect(tester.takeException(), isNull);
      for (final label in ['All 2', 'To start 1', 'Live 0', 'Report due 1', 'Done 0']) {
        expect(find.widgetWithText(ChoiceChip, label), findsOneWidget, reason: label);
      }
      for (final label in ['Classes', 'Live', 'Reports', 'Complaints']) {
        expect(find.byKey(ValueKey('stat-$label')), findsOneWidget, reason: label);
      }
      final title = tester.widget<Text>(find.byKey(const ValueKey('shift-title')));
      expect(title.maxLines, 1);
      // The Meet links button sits on the "Updated" line, not beside the date.
      expect(tester.getTopLeft(find.text('Meet links')).dy, greaterThan(tester.getBottomLeft(find.byKey(const ValueKey('shift-title'))).dy));

      // B-142: the Reports tile sets the filter; B-112: tiles are buttons with a label.
      await tester.tap(find.bySemanticsLabel(RegExp(r'^1 report to send, show them$')));
      await tester.pumpAndSettle();
      expect(tester.widget<ChoiceChip>(find.byKey(const ValueKey('qc-filter-reportDue'))).selected, isTrue);
      // Yusuf stays only in "Up next", not in the filtered list.
      expect(find.text('Yusuf'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel(RegExp(r'^2 Classes, show them$')));
      await tester.pumpAndSettle();
      expect(tester.widget<ChoiceChip>(find.byKey(const ValueKey('qc-filter-all'))).selected, isTrue);

      // The complaints tile counts only what the QC can handle.
      final complaints = await containerOf(tester).read(complaintsProvider.future);
      final toHandle = complaints.where((c) => c.canAct(AppRole.qc)).length;
      expect(find.bySemanticsLabel(RegExp('^${toHandle == 1 ? '1 complaint' : '$toHandle complaints'} to handle')), findsOneWidget);
    });

    testWidgets('B-142 a card says "✓ Attendance" once marked, and "✓ Report sent"', (tester) async {
      at(start0.add(const Duration(minutes: 45)));
      final aisha = cls('Aisha', start0);
      await start(tester, qc, [aisha]);
      expect(find.byKey(const ValueKey('done-steps')), findsNothing);
      await containerOf(tester).read(reportsRepositoryProvider).recordAttendance(aisha.id, 'student', 'present', joinedAt: start0);
      containerOf(tester).invalidate(reportProvider);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.byKey(const ValueKey('done-steps')), 200, scrollable: list());
      expect(tester.widget<Text>(find.byKey(const ValueKey('done-steps'))).data, '✓ Attendance');
      expect(doneSteps(ClassReport(
              sessionId: 'x', startsAt: start0, studentName: 'Aisha', course: 'Nazra', studentMark: 'late', sentAt: start0)),
          ['✓ Attendance', '✓ Report sent']);
      expect(tester.takeException(), isNull);
    });
  });

  group('Teacher Today (B-128, B-141, B-140)', () {
    testWidgets('a "Next" hero, Remarks due that filters, a full-width Accept all, chips on their own line', (tester) async {
      at(start0.add(const Duration(minutes: 52))); // Aisha ended 22 min ago; Yusuf in 8 min.
      final aisha = cls('Aisha', start0);
      final yusuf = cls('Yusuf', start0.add(const Duration(hours: 1)));
      final maryam = cls('Maryam', start0.add(const Duration(hours: 3)));
      await start(tester, teacher, [aisha, yusuf, maryam]);
      expect(tester.takeException(), isNull);
      expect(find.text('Next: Yusuf in 8 min'), findsOneWidget);
      // B-407: the hero shows the card's main button: Yusuf is not
      // accepted and the QC has not started, so Accept, never Join.
      expect(find.byKey(const ValueKey('hero-accept')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('next-hero')), matching: find.textContaining('Join')), findsNothing);
      // Stat tiles are gone.
      expect(find.text('Remarks done'), findsNothing);
      // Accept all: one-line title, the button the card's full width.
      final banner = find.byKey(const ValueKey('accept-banner'));
      expect(find.descendant(of: banner, matching: find.text('2 classes to accept')), findsOneWidget);
      expect(find.text('Accept all 2'), findsOneWidget);
      final inner = tester.getSize(banner).width - 32;
      expect(tester.getSize(find.byKey(const ValueKey('accept-all'))).width, moreOrLessEquals(inner, epsilon: 1));
      // Short status labels, each on its own line under the time.
      await tester.scrollUntilVisible(find.text('Remarks due').first, 200, scrollable: list());
      expect(find.text('Remarks due'), findsWidgets);
      final pill = find.widgetWithText(StatusPill, 'Remarks due').first;
      final card = find.ancestor(of: pill, matching: find.byType(TeacherClassCard)).first;
      final time = find.descendant(of: card, matching: find.textContaining(RegExp(r'^\d{1,2}:\d\d'))).first;
      expect(tester.getTopLeft(pill).dy, greaterThan(tester.getBottomLeft(time).dy - 1));
      // "Remarks due 1" shows only the classes that need remarks.
      await tester.scrollUntilVisible(find.byKey(const ValueKey('remarks-due')), -200, scrollable: list());
      expect(find.text('Remarks due 1'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('remarks-due')));
      await tester.pumpAndSettle();
      expect(find.byType(TeacherClassCard), findsOneWidget);
      expect(find.descendant(of: find.byType(TeacherClassCard), matching: find.text('Aisha')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('B-140 five minutes in with no learner: "Aisha hasn\'t joined" opens the chat with the message ready', (tester) async {
      at(start0.add(const Duration(minutes: 6)));
      final aisha = cls('Aisha', start0);
      await DemoClassLinkRepository('qc').setLink(aisha.id, 'https://meet.google.com/abc-defg-hij');
      await start(tester, teacher, [aisha]);
      expect(find.text('Aisha hasn\'t joined'), findsOneWidget);
      // To the middle of the list, clear of the floating tab bar.
      await Scrollable.ensureVisible(tester.element(find.text('Message family')), alignment: 0.3);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Message family'));
      await tester.pumpAndSettle();
      expect(find.byType(ChatScreen), findsOneWidget);
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
          'Assalamu alaikum, we are waiting for Aisha in class.');
      expect(tester.takeException(), isNull);
    });

    testWidgets('B-140 not before 5 minutes', (tester) async {
      at(start0.add(const Duration(minutes: 3)));
      final aisha = cls('Aisha', start0);
      await DemoClassLinkRepository('qc').setLink(aisha.id, 'https://meet.google.com/abc-defg-hij');
      await start(tester, teacher, [aisha]);
      expect(find.byKey(const ValueKey('learner-missing')), findsNothing);
    });

    testWidgets('B-244 staff chat has three quick replies that fill the message', (tester) async {
      at(start0);
      await start(tester, teacher, [cls('Aisha', start0)]);
      final nav = Navigator.of(tester.element(find.byType(TeacherTodayScreen)));
      nav.push(MaterialPageRoute<void>(builder: (_) => const ChatScreen(threadId: 'demo-thread-Aisha', title: 'Aisha')));
      await tester.pumpAndSettle();
      for (final q in staffQuickReplies) {
        expect(find.widgetWithText(ActionChip, q), findsOneWidget);
      }
      await tester.ensureVisible(find.widgetWithText(ActionChip, 'Running 5 minutes late'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ActionChip, 'Running 5 minutes late'));
      await tester.pump();
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'Running 5 minutes late');
      await tester.ensureVisible(find.widgetWithText(ActionChip, 'Please revise page …'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ActionChip, 'Please revise page …'));
      await tester.pump();
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'Please revise page ');
    });
  });

  testWidgets('B-147 the assessment shows the learner\'s name, "Placement assessment" and one legend', (tester) async {
    at(start0);
    await _pump(tester, qc, AssessmentScreen(item: cls('Maryam', start0, status: 'assessment')));
    expect(find.descendant(of: find.byType(AppBar), matching: find.text('Maryam')), findsOneWidget);
    expect(find.text('Placement assessment'), findsOneWidget);
    expect(find.text('1 Not yet · 2 Beginning · 3 Developing · 4 Good · 5 Excellent'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('B-123 the Timetable keeps the night shift together', () {
    test('a class after midnight belongs to the evening before', () {
      expect(shiftDayOf(DateTime.utc(2026, 12, 22, 16)), DateTime(2026, 12, 22)); // 21:00 PKT Tue
      expect(shiftDayOf(DateTime.utc(2026, 12, 22, 21)), DateTime(2026, 12, 22)); // 02:00 PKT Wed
      expect(shiftDayOf(DateTime.utc(2026, 12, 23, 6)), DateTime(2026, 12, 22)); // 11:00 PKT Wed
      expect(shiftDayOf(DateTime.utc(2026, 12, 23, 7)), DateTime(2026, 12, 23)); // noon PKT Wed
    });

    testWidgets('staff see it under the evening with "after midnight"; the week total counts each class once', (tester) async {
      at(DateTime.utc(2026, 12, 22, 10)); // Tue 15:00 PKT
      final evening = cls('Aisha', DateTime.utc(2026, 12, 22, 16)); // Tue 21:00 PKT
      final late = cls('Yusuf', DateTime.utc(2026, 12, 23, 1)); // Wed 06:00 PKT, Tue's shift
      await _pump(tester, teacher, const Scaffold(body: TimetableList()), overrides: [
        staffWeekClassesProvider.overrideWith((ref, monday) async => [evening, late]),
      ]);
      expect(find.text('This week: 2 classes · 1h 0m'), findsOneWidget);
      // Both classes are on Tuesday's shift.
      expect(find.text('Aisha'), findsOneWidget);
      expect(find.text('Yusuf'), findsOneWidget);
      final afterMidnight = late.startsAt.toLocal().day != 22;
      expect(find.byKey(const ValueKey('after-midnight')), afterMidnight ? findsOneWidget : findsNothing);
      // B-112: rows are buttons with a label.
      expect(find.bySemanticsLabel(RegExp(r'^Yusuf, .*open actions')), findsOneWidget);
      // Wednesday has no classes of its own.
      await tester.tap(find.byKey(const ValueKey('day-3')));
      await tester.pumpAndSettle();
      expect(find.text('Yusuf'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('B-144 a late cancellation reads "Cancelled · counts as taken" for staff', () {
    test('the server\'s outcome is used when the request is hidden', () {
      final row = {'status': 'missed', 'is_assessment': false, 'is_makeup': false, 'requests': <dynamic>[]};
      expect(classStatusOf(row), 'missed');
      expect(classStatusOf(row, cancelOutcome: 'counts_as_taken'), 'cancelled_taken');
      expect(classStatusOf({...row, 'status': 'cancelled'}, cancelOutcome: 'makeup_credit'), 'cancelled');
    });
  });

  group('Notifications (B-153, B-154, B-155)', () {
    Future<void> openBell(WidgetTester tester) async {
      await tester.tap(find.byTooltip('Notifications'));
      await tester.pumpAndSettle();
    }

    testWidgets('B-154 the demo notices match the demo: the class time and the report\'s lesson', (tester) async {
      at(start0);
      final container = ProviderContainer(overrides: [initialUserProvider.overrideWithValue(parent)]);
      addTearDown(container.dispose);
      final items = await container.read(notificationsProvider.future);
      final yusuf = SampleData.todayClasses().firstWhere((c) => c.studentName == 'Yusuf');
      final reminder = items.firstWhere((n) => n.kind == 'class_reminder');
      expect(reminder.sessionId, yusuf.id);
      expect(reminder.title, 'Class at ${localTime(yusuf.startsAt)}');
      final report = items.firstWhere((n) => n.kind == 'report');
      final latest = DemoReportsRepository.latestSent('Aisha')!;
      expect(report.sessionId, latest.sessionId);
      expect(report.body, startsWith(latest.lesson!));
      expect(report.body, isNot(contains('Surah')), reason: 'Aisha reads Noorani Qaida');
      // The QC's notice gives the 2-hour rule.
      final qcItems = DemoNotificationsRepository(userId: 'demo-qc', role: AppRole.qc);
      expect((await qcItems.recent()).map((n) => n.body), contains('Send the daily report within 2 hours of the class.'));
      // Staff get no payment notice.
      final teacherItems = await DemoNotificationsRepository(userId: 'demo-teacher', role: AppRole.teacher).recent();
      expect(teacherItems.where((n) => n.kind == 'billing'), isEmpty);
    });

    testWidgets('B-153 a report notice opens the report, and marks it read', (tester) async {
      at(start0);
      await start(tester, parent, const []);
      await openBell(tester);
      await tester.tap(find.textContaining('Daily report for Aisha'));
      await tester.pumpAndSettle();
      expect(find.byType(ReportDetailScreen), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      final items = await containerOf(tester).read(notificationsProvider.future);
      expect(items.firstWhere((n) => n.kind == 'report').read, isTrue);
    });

    testWidgets('B-153 a class notice opens Today and the class\'s sheet', (tester) async {
      at(start0);
      final yusuf = SampleData.todayClasses().firstWhere((c) => c.studentName == 'Yusuf');
      await start(tester, teacher, [yusuf]);
      await openBell(tester);
      await tester.tap(find.textContaining('Class at'));
      await tester.pumpAndSettle();
      expect(find.byType(NotificationsScreen), findsNothing);
      expect(find.byType(ClassActionsSheet), findsOneWidget);
      expect(find.descendant(of: find.byType(ClassActionsSheet), matching: find.textContaining('Yusuf')), findsWidgets);
    });

    testWidgets('B-153 a chat notice opens the thread; a complaint notice opens the complaint', (tester) async {
      at(start0);
      final thread = await DemoChatRepository().openChat('demo-Aisha');
      DemoNotificationsRepository.addFor('demo-qc',
          kind: 'chat', title: 'New message about Aisha', body: 'Salaam', data: {'thread_id': thread});
      await start(tester, qc, const []);
      await openBell(tester);
      await tester.tap(find.text('New message about Aisha'));
      await tester.pumpAndSettle();
      expect(find.byType(ChatScreen), findsOneWidget);
      expect(find.descendant(of: find.byType(AppBar), matching: find.text('Aisha')), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      final complaint = (await containerOf(tester).read(complaintsProvider.future)).first;
      DemoNotificationsRepository.addFor('demo-qc',
          kind: 'complaint', title: 'New complaint', body: 'A family raised a complaint.', data: {'request_id': complaint.id});
      containerOf(tester).invalidate(notificationsProvider);
      await tester.pumpAndSettle();
      await tester.tap(find.text('New complaint'));
      await tester.pumpAndSettle();
      expect(find.byType(ComplaintDetailScreen), findsOneWidget);
    });

    testWidgets('B-155 a learner opening a report leaves it unread for the parent', (tester) async {
      at(start0);
      final latest = DemoReportsRepository.latestSent('Aisha')!;
      expect(latest.readAt, isNull, reason: 'the demo keeps the newest report unread');
      await _pump(tester, learner, ReportDetailScreen(sessionId: latest.sessionId, forParent: false));
      await tester.pumpAndSettle();
      expect(DemoReportsRepository.latestSent('Aisha')!.readAt, isNull);
      // Only the parent marks it read.
      await _pump(tester, parent, ReportDetailScreen(sessionId: latest.sessionId, forParent: true));
      await tester.pumpAndSettle();
      expect(DemoReportsRepository.latestSent('Aisha')!.readAt, isNotNull);
    });
  });
}


/// The attendance sheet for one class, with the Teacher's join at [teacherJoin].
Future<void> _sheet(WidgetTester tester, DateTime start, {DateTime? teacherJoin}) => _pump(
      tester,
      const AppUser(id: 'demo-qc', name: 'Sana', role: AppRole.qc, demo: true),
      const Scaffold(body: SingleChildScrollView(child: AttendanceSheet(sessionId: 's1', title: 'Aisha'))),
      overrides: [
        reportProvider.overrideWith((ref, id) async => ClassReport(
            sessionId: id, startsAt: start, endsAt: start.add(const Duration(minutes: 30)), studentName: 'Aisha', course: 'Nazra')),
        checkInsProvider.overrideWith((ref, id) async => [if (teacherJoin != null) CheckIn(role: 'teacher', firstJoinedAt: teacherJoin)]),
        acceptedAtProvider.overrideWith((ref, id) async => start.subtract(const Duration(hours: 1))),
      ],
    );

Future<void> _pump(WidgetTester tester, AppUser user, Widget home, {List<Override> overrides = const []}) async {
  tester.view.physicalSize = const Size(360, 780);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final db = AppDatabase(NativeDatabase.memory());
  addTearDown(db.close);
  await tester.pumpWidget(ProviderScope(
    key: UniqueKey(),
    overrides: [appDatabaseProvider.overrideWithValue(db), initialUserProvider.overrideWithValue(user), ...overrides],
    child: MaterialApp(theme: RattilTheme.light(), home: home),
  ));
  await tester.pumpAndSettle();
}
