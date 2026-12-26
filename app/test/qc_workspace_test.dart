import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/data/qc_repository.dart';
import 'package:rattil/data/reports_repository.dart';
import 'package:rattil/shared/report_pdf.dart';

import 'shell_helpers.dart' as shell;

void main() {
  Future<void> start(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 3200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(ProviderScope(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
      child: const RattilApp(),
    ));
  }

  Future<void> signIn(WidgetTester tester, String entry, String role) async {
    await shell.tapWelcome(tester, entry);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue as $role'));
    await tester.pumpAndSettle();
    await shell.enterClasses(tester);
  }

  Future<void> signOut(WidgetTester tester) async {
    await shell.signOut(tester);
    await tester.pumpAndSettle();
  }

  Finder tab(String label) => find.descendant(of: find.byType(NavigationBar), matching: find.text(label));

  testWidgets('QC Today shows the day, what is next and every class', (tester) async {
    await start(tester);
    await signIn(tester, 'Staff', 'QC');
    expect(find.text('Classes'), findsOneWidget);
    // B-281: the third tile is "Reports" (the Reports tab has the same word).
    expect(find.byKey(const ValueKey('stat-Reports')), findsOneWidget);
    expect(find.text('Live'), findsOneWidget);
    for (final name in ['Aisha', 'Yusuf', 'Maryam']) {
      expect(find.text(name), findsWidgets);
    }
    expect(find.byTooltip('Attendance'), findsWidgets);
    // Tonight's three classes; "Still to do" (B-122) may add last shift's.
    expect(find.byTooltip('Message family'), findsAtLeastNWidgets(3));
  });

  testWidgets('QC scores the placement assessment and the parent sees the result', (tester) async {
    await start(tester);
    await signIn(tester, 'Staff', 'QC');
    await tester.tap(find.descendant(of: find.widgetWithText(Card, 'Maryam'), matching: find.byIcon(Icons.edit_note)).first);
    await tester.pumpAndSettle();
    expect(find.text('Placement assessment'), findsOneWidget);
    expect(find.descendant(of: find.byType(AppBar), matching: find.text('Maryam')), findsOneWidget);

    await tester.tap(find.text('Send to family'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Score every skill'), findsOneWidget);

    // Letters, pronunciation, vowels, fluency, tajweed: 3 each. Memorisation is not tested.
    for (var i = 0; i < 5; i++) {
      await tester.tap(find.text('3').at(i));
      await tester.pumpAndSettle();
    }
    expect(find.widgetWithText(TextField, 'Early reader'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Note for the family (English)'), 'Maryam reads well with some help.');
    await tester.tap(find.text('Send to family'));
    await tester.pumpAndSettle();
    expect(find.text("Assessment sent to Maryam's family"), findsOneWidget);

    await signOut(tester);
    await signIn(tester, 'I am a Parent', 'Parent');
    await tester.tap(tab('Reports'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Assessment'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Maryam'));
    await tester.pumpAndSettle();
    expect(find.text('Assessment result'), findsOneWidget);
    expect(find.text('Early reader'), findsOneWidget);
    expect(find.text('Maryam reads well with some help.'), findsOneWidget);
  });

  testWidgets('QC sends a weekly report and the parent reads it', (tester) async {
    await start(tester);
    await signIn(tester, 'Staff', 'QC');
    await tester.tap(tab('Reports'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Weekly'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Last week'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Write').first);
    await tester.pumpAndSettle();
    expect(find.text('Weekly report · Aisha'), findsOneWidget);
    expect(find.text('Attended'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Target for next week'), 'Finish Qaida lesson 9');
    await tester.tap(find.text('Send weekly report'));
    await tester.pumpAndSettle();
    expect(find.text("Weekly report sent to Aisha's family"), findsOneWidget);
    expect(find.text('Sent'), findsOneWidget);

    await signOut(tester);
    await signIn(tester, 'I am a Parent', 'Parent');
    await tester.tap(tab('Reports'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Weekly'));
    await tester.pumpAndSettle();
    // The sample report from the week before is there too (B-242); the new one is first.
    expect(find.textContaining('Aisha · week of'), findsNWidgets(2));
    await tester.tap(find.textContaining('Aisha · week of').first);
    await tester.pumpAndSettle();
    expect(find.text('Finish Qaida lesson 9'), findsOneWidget);
  });

  testWidgets('QC keeps the team attendance sheet and sees own pay', (tester) async {
    await start(tester);
    await signIn(tester, 'Staff', 'QC');
    await tester.tap(tab('Team'));
    await tester.pumpAndSettle();
    expect(find.text('My pay'), findsOneWidget);
    expect(find.text('Team Amina'), findsOneWidget);
    // Last month always has demo classes (whatever today's date).
    await tester.tap(find.byTooltip('Previous month'));
    await tester.pumpAndSettle();
    expect(find.text('Learners'), findsOneWidget);
    expect(find.text('Quran Teacher'), findsOneWidget);
    expect(find.text('Every class'), findsOneWidget);
  });

  testWidgets('reading a chat clears its unread badge', (tester) async {
    await start(tester);
    await signIn(tester, 'Staff', 'QC');
    // B-104: Messages is part of the Inbox.
    await tester.tap(tab('Inbox'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('inbox-messages')));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byType(ListView), matching: find.byType(Badge)), findsOneWidget);

    await tester.tap(find.text('Maryam'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Assalamu alaikum');
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    // Aisha's message is still unread...
    expect(find.descendant(of: find.byType(ListView), matching: find.byType(Badge)), findsOneWidget);

    await tester.tap(find.text('Aisha'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    // ...until it is opened.
    expect(find.descendant(of: find.byType(ListView), matching: find.byType(Badge)), findsNothing);
  });

  testWidgets('every QC screen fits a phone', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(ProviderScope(overrides: [appDatabaseProvider.overrideWithValue(db)], child: const RattilApp()));
    await signIn(tester, 'Staff', 'QC');
    for (final t in ['Timetable', 'Reports', 'Team', 'Inbox', 'Today']) {
      await tester.tap(tab(t));
      await tester.pumpAndSettle();
      final ex = tester.takeException();
      expect(ex, isNull, reason: t);
    }
    await tester.tap(tab('Reports'));
    await tester.pumpAndSettle();
    for (final k in ['Weekly', 'Assessment', 'Daily']) {
      await tester.tap(find.text(k));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: k);
    }
    await tester.tap(tab('Today'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Attendance').first);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'attendance sheet');
    await tester.tap(find.text('Present').first);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'attendance times');
    await tester.tap(find.text('Save attendance'));
    await tester.pumpAndSettle();

    Future<void> openAndBack(Finder f, String reason) async {
      // B-281: taller cards may sit past the built part of the list.
      for (var i = 0; i < 20 && find.byType(Scrollable).evaluate().isNotEmpty && _none(f); i++) {
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -300));
        await tester.pumpAndSettle();
      }
      // To the middle of the list, clear of the floating tab bar.
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await Scrollable.ensureVisible(tester.element(f), alignment: 0.5);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: reason);
      await tester.pageBack();
      await tester.pumpAndSettle();
    }

    await openAndBack(find.descendant(of: find.widgetWithText(Card, 'Aisha'), matching: find.byIcon(Icons.edit_note)).first, 'daily report');
    await openAndBack(find.descendant(of: find.widgetWithText(Card, 'Maryam'), matching: find.byIcon(Icons.edit_note)).first, 'assessment');
    await tester.tap(tab('Reports'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Weekly'));
    await tester.pumpAndSettle();
    // Last week always has classes to report on, whatever day the test runs.
    await tester.tap(find.text('Last week'));
    await tester.pumpAndSettle();
    await openAndBack(find.text('Write').first, 'weekly report');
    await tester.tap(tab('Inbox'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('inbox-complaints')));
    await tester.pumpAndSettle();
    await openAndBack(find.textContaining('Aisha').first, 'complaint');
  });

  test('suggested placement follows Qaida, Nazra, Tajweed, Hifz', () {
    expect(suggestPlacement({'letters': 1}).course, 'noorani_qaida');
    expect(suggestPlacement({'letters': 4, 'harakat': 2, 'fluency': 2}).level, 'Developing reader');
    expect(suggestPlacement({'letters': 5, 'harakat': 4, 'fluency': 3}).course, 'nazra');
    expect(suggestPlacement({'letters': 5, 'harakat': 5, 'fluency': 5, 'tajweed': 2}).course, 'tajweed');
    expect(suggestPlacement({'letters': 5, 'harakat': 5, 'fluency': 5, 'tajweed': 5, 'memorisation': 5}).course, 'hifz');
  });

  test('daily, weekly and assessment PDFs are made', () async {
    final daily = ClassReport(
      sessionId: 's1',
      startsAt: DateTime.utc(2026, 12, 18, 16),
      endsAt: DateTime.utc(2026, 12, 18, 16, 30),
      studentName: 'Aisha',
      course: 'noorani_qaida',
      studentMark: 'late',
      joinedAt: DateTime.utc(2026, 12, 18, 16, 6),
      lesson: 'Lesson 7',
      mistakes: 'Mixing up two letters',
      recitation: 4,
      qcNotes: 'Good class.',
      qcName: 'Sana',
    );
    final weekly = WeeklyReport(
        studentId: 'a', studentName: 'Aisha', weekStart: DateTime.utc(2026, 12, 14), classesHeld: 5, attended: 4, covered: ['Lesson 6', 'Lesson 7'], summary: 'Well done.');
    const assessment = Assessment(sessionId: 's2', studentName: 'Maryam', scores: {'letters': 3}, level: 'Early reader', course: 'nazra');
    for (final bytes in [
      await dailyReportPdf(daily, withFonts: false),
      await weeklyReportPdf(weekly, withFonts: false),
      await assessmentPdf(assessment, withFonts: false),
    ]) {
      expect(ascii.decode(bytes.sublist(0, 4)), '%PDF');
      expect(bytes.length, greaterThan(1000));
    }
  });
}

/// True when [f] finds nothing (also for `.first` of nothing).
bool _none(Finder f) {
  try {
    return f.evaluate().isEmpty;
  } on StateError {
    return true;
  }
}
