import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';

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
    await tester.tap(find.text(entry));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue as $role'));
    await tester.pumpAndSettle();
  }

  testWidgets('teacher logs a lesson and sees it under Students', (tester) async {
    await signIn(tester, 'Staff', 'Quran Teacher');
    await tester.tap(find.text('Log').first);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Save lesson'));
    await tester.pumpAndSettle();
    expect(find.text('Write what was taught'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, 'Lesson or surah'), 'Surah Al-Fil');
    await tester.enterText(find.widgetWithText(TextField, 'Homework'), 'Revise ayah 1-5');
    await tester.tap(find.text('Save lesson'));
    await tester.pumpAndSettle();
    expect(find.text('Lesson saved for Aisha'), findsOneWidget);

    await tester.tap(find.text('Students'));
    await tester.pumpAndSettle();
    expect(find.text('Aisha'), findsOneWidget);
  });

  testWidgets('QC must mark attendance before sending the report', (tester) async {
    await signIn(tester, 'Staff', 'QC');
    await tester.tap(find.text('Report').first);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Send report'));
    await tester.pumpAndSettle();
    expect(find.textContaining('attendance first'), findsOneWidget);

    await tester.tap(find.text('Present').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Notes for the family (English)'), 'Lovely reading today.');
    await tester.tap(find.text('Send report'));
    await tester.pumpAndSettle();
    expect(find.text("Report sent to Aisha's family"), findsOneWidget);

    await tester.tap(find.text('Reports'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Sent'), findsWidgets);
  });

  testWidgets('parent reads a daily report', (tester) async {
    await signIn(tester, 'I am a Parent', 'Parent');
    await tester.tap(find.text('Reports'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.mark_email_unread_outlined), findsOneWidget);

    await tester.tap(find.textContaining('Aisha ·'));
    await tester.pumpAndSettle();
    expect(find.text('From the QC'), findsOneWidget);
    expect(find.text('Read page 15 twice'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.mark_email_unread_outlined), findsNothing);
  });
}
