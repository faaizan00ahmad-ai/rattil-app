import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rattil/core/clock.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';

import 'shell_helpers.dart';

void main() {
  Future<void> signIn(WidgetTester tester, String entry, String role) async {
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(ProviderScope(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
      child: const RattilApp(),
    ));
    await tapWelcome(tester, entry);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue as $role'));
    await tester.pumpAndSettle();
    await enterClasses(tester);
  }

  testWidgets('teacher writes class remarks and sees them under Students', (tester) async {
    await signIn(tester, 'Staff', 'Quran Teacher');
    await tester.tap(find.text('Remarks').first);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Save remarks'));
    await tester.pumpAndSettle();
    expect(find.text('Write what was taught'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, 'Lesson or surah'), 'Surah Al-Fil');
    await tester.enterText(find.widgetWithText(TextField, 'Homework'), 'Revise ayah 1-5');
    await tester.tap(find.text('Save remarks'));
    await tester.pumpAndSettle();
    expect(find.text('Remarks saved for Aisha'), findsOneWidget);

    await tester.tap(find.text('Students'));
    await tester.pumpAndSettle();
    expect(find.text('Aisha'), findsOneWidget);
    await tester.tap(find.text('Aisha'));
    await tester.pumpAndSettle();
    expect(find.text('Surah Al-Fil'), findsOneWidget);
  });

  testWidgets('QC must mark attendance before sending the report', (tester) async {
    await signIn(tester, 'Staff', 'QC');
    // Before or after the class (depends on the clock): the report button.
    final report = find.byTooltip('Report');
    await tester.tap(report.evaluate().isNotEmpty ? report.first : find.text('Write report').first);
    await tester.pumpAndSettle();
    expect(find.text('Daily report · Aisha'), findsOneWidget);

    // B-134: during the class, Send waits for the end (and says so); then
    // move the clock past the end.
    if (find.textContaining('You can send the report when the class ends').evaluate().isNotEmpty) {
      expect(tester.widget<ButtonStyleButton>(find.widgetWithText(FilledButton, 'Send report')).onPressed, isNull);
      final previous = debugClockOverride;
      final base = clock.now().add(const Duration(minutes: 40));
      final started = DateTime.now();
      debugSetClock(Clock(() => base.add(DateTime.now().difference(started))));
      addTearDown(() => debugSetClock(previous));
      await tester.pump(const Duration(seconds: 31));
      await tester.pumpAndSettle();
    }
    expect(find.textContaining('You can send the report when'), findsNothing);

    await tester.tap(find.text('Send report'));
    await tester.pumpAndSettle();
    expect(find.textContaining('attendance first'), findsOneWidget);

    await tester.tap(find.text('Mark attendance'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Present').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('Joined'), findsWidgets);
    await tester.tap(find.text('Present').last); // the Teacher
    await tester.tap(find.text('Save attendance'));
    await tester.pumpAndSettle();
    expect(find.text('Learner: Present'), findsOneWidget);

    await tester.tap(find.byTooltip('4 Good').first); // recitation
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Notes for the family (English)'), 'Lovely reading today.');
    // B-134: every rating needs a score or "Not rated".
    await tester.tap(find.text('Send report'));
    await tester.pumpAndSettle();
    expect(find.text('Give Tajweed, Focus a score, or choose Not rated.'), findsOneWidget);
    await tester.ensureVisible(find.text('Not rated').at(1));
    await tester.tap(find.text('Not rated').at(1)); // tajweed
    await tester.tap(find.byTooltip('5 Excellent').at(2)); // focus
    await tester.pumpAndSettle();
    // No Teacher remarks: remind the Teacher, or send anyway.
    await tester.tap(find.text('Send report'));
    await tester.pumpAndSettle();
    expect(find.text('Ustadha Amina has not written remarks.'), findsOneWidget);
    await tester.tap(find.text('Remind Teacher'));
    await tester.pumpAndSettle();
    expect(find.text('Reminder sent to Ustadha Amina.'), findsOneWidget);
    await tester.tap(find.text('Send report'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send anyway'));
    await tester.pumpAndSettle();
    expect(find.text("Report sent to Aisha's family"), findsOneWidget);

    // The Reports tab (QC Today also has a "Reports" tile, B-281).
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Reports')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Sent'), findsWidgets);

    // The parent sees it, with the rating.
    await signOut(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text('I am a Parent'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue as Parent'));
    await tester.pumpAndSettle();
    await enterClasses(tester);
    await tester.tap(find.text('Reports'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Aisha ·').first);
    await tester.pumpAndSettle();
    expect(find.text('Lovely reading today.'), findsOneWidget);
    expect(find.text('How it went'), findsOneWidget);
  });

  testWidgets('parent reads a daily report', (tester) async {
    await signIn(tester, 'I am a Parent', 'Parent');
    await tester.tap(find.text('Reports'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.mark_email_unread_outlined), findsOneWidget);

    await tester.tap(find.textContaining('Aisha ·').first);
    await tester.pumpAndSettle();
    expect(find.text('From the QC'), findsOneWidget);
    expect(find.byTooltip('Share PDF'), findsOneWidget);
    expect(find.text('Read page 15 twice'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.mark_email_unread_outlined), findsNothing);
  });
}
