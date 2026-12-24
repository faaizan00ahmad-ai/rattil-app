import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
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
    await tester.tap(find.text(entry));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue as $role'));
    await tester.pumpAndSettle();
    await enterClasses(tester);
  }

  testWidgets('parent changes class time, cancels a class and complains', (tester) async {
    await signIn(tester, 'I am a Parent', 'Parent');
    await tester.tap(find.text('Account'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Paid · £244.00 a month'), findsOneWidget);
    expect(find.text('Family total a month'), findsOneWidget);
    expect(find.text('Change time (2 left)'), findsNWidgets(3)); // Aisha, Yusuf and Maryam
    expect(find.textContaining('Waiting for a team'), findsNothing);

    await tester.tap(find.text('Change time (2 left)').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Same teacher and QC').first);
    await tester.pumpAndSettle();
    // A change is limited, so the parent confirms it first.
    expect(find.textContaining('1 change left after this'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Change time'));
    await tester.pumpAndSettle();
    expect(find.text('Change time (1 left)'), findsOneWidget);

    await tester.tap(find.text('Cancel a class').first);
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(BottomSheet), matching: find.byType(ListTile)).last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Cancel class'));
    await tester.pumpAndSettle();
    expect(find.textContaining('makeup class'), findsOneWidget);

    await tester.tap(find.text('Raise a complaint').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Class time or lateness'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Teacher joined late.');
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Complaint sent'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Teacher joined late.'), 200);
    expect(find.text('Teacher joined late.'), findsOneWidget);
  });

  testWidgets('QC acknowledges and resolves a complaint; the family can reopen it', (tester) async {
    await signIn(tester, 'Staff', 'QC');
    // B-104: Complaints is part of the QC's Inbox.
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Inbox')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('inbox-complaints')));
    await tester.pumpAndSettle();
    expect(find.text('Aisha · Class time or lateness'), findsOneWidget);
    expect(find.textContaining('Due in'), findsOneWidget);
    // Yusuf's was escalated to the Coordinator: not the QC's to resolve.
    expect(find.textContaining('Yusuf'), findsNothing);
    await tester.tap(find.text('Escalated'));
    await tester.pumpAndSettle();
    expect(find.text('Yusuf · Connection or app'), findsOneWidget);
    await tester.tap(find.text('To handle'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Aisha · Class time or lateness'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Acknowledge'));
    await tester.pumpAndSettle();
    expect(find.text('Acknowledged'), findsOneWidget);

    await tester.tap(find.text('Note'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Teacher had a power cut.');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Staff note (staff only)'), findsOneWidget);

    // B-180: after Acknowledge the next step is Reply (black); Resolve is outlined.
    expect(find.widgetWithText(FilledButton, 'Reply'), findsOneWidget);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Resolve'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'We have spoken to the teacher.');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Resolved'), findsWidgets);

    // The parent sees the answer, not the staff note, and reopens it.
    await tester.pageBack();
    await tester.pumpAndSettle();
    await signOut(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text('I am a Parent'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue as Parent'));
    await tester.pumpAndSettle();
    await enterClasses(tester);
    await tester.tap(find.text('Account'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.textContaining('started 10 minutes late'), 200);
    await tester.tap(find.textContaining('started 10 minutes late'));
    await tester.pumpAndSettle();
    expect(find.textContaining('We have spoken to the teacher.'), findsOneWidget);
    expect(find.textContaining('power cut'), findsNothing);
    await tester.tap(find.text('Not resolved? Reopen'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Still late today.');
    await tester.tap(find.text('Reopen'));
    await tester.pumpAndSettle();
    expect(find.text('Reopened by the family'), findsOneWidget);
  });

  testWidgets('a complaint about the QC goes to the Coordinator; the QC does not see it', (tester) async {
    Finder nav(String t) => find.descendant(of: find.byType(NavigationBar), matching: find.text(t));
    await signIn(tester, 'Staff', 'QC');
    await tester.tap(nav('Inbox'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('inbox-complaints')));
    await tester.pumpAndSettle();
    for (final box in ['To handle', 'Escalated', 'Closed']) {
      await tester.tap(find.text(box));
      await tester.pumpAndSettle();
      expect(find.text('Aisha · The QC'), findsNothing);
    }
    // On Yusuf's level-2 complaint the QC sees only what the family sees and cannot write.
    await tester.tap(find.text('Escalated'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Yusuf · Connection or app'));
    await tester.pumpAndSettle();
    expect(find.textContaining('headset is faulty'), findsNothing);
    expect(find.textContaining('The office handles it from here'), findsOneWidget);
    expect(find.text('Note'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await signOut(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Staff'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue as Coordinator'));
    await tester.pumpAndSettle();
    await tester.tap(nav('Complaints'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Aisha · The QC'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Second complaint about the QC'), findsOneWidget);
    expect(find.text('Resolve'), findsOneWidget);
  });

  testWidgets('coordinator sees makeups to book', (tester) async {
    await signIn(tester, 'Staff', 'Coordinator');
    await tester.tap(find.text('Requests'));
    await tester.pumpAndSettle();
    expect(find.text('1 makeup class to book'), findsOneWidget);
    expect(find.text('Book'), findsOneWidget);
  });

  testWidgets('parent deletes the account only after typing DELETE', (tester) async {
    await signIn(tester, 'I am a Parent', 'Parent');
    await tester.tap(find.text('Account'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Delete account'), 200);
    await tester.tap(find.text('Delete account'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'delete');
    await tester.tap(find.widgetWithText(FilledButton, 'Delete account'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Not deleted'), findsOneWidget);
    expect(find.text('Account'), findsOneWidget); // still signed in

    await tester.tap(find.text('Delete account'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'DELETE');
    await tester.tap(find.widgetWithText(FilledButton, 'Delete account'));
    await tester.pumpAndSettle();
    expect(find.text('I am a Parent'), findsOneWidget); // back at the start
  });
}
