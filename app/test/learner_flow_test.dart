import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';

import 'shell_helpers.dart';

void main() {
  Future<void> start(WidgetTester tester, String entry, String role) async {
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

  testWidgets('learner sees only their own classes, homework and chat, no billing', (tester) async {
    await start(tester, 'I am a Learner', 'Learner');
    await expectHomeGreets(tester, 'Aisha');
    // Aisha's class only; R5-6: it waits for the QC to start it.
    expect(find.text('Waiting for the QC'), findsOneWidget);
    expect(find.text('Yusuf'), findsNothing);
    expect(find.text('Messages'), findsOneWidget);
    expect(find.text('Account'), findsNothing);

    await tester.tap(find.text('Homework'));
    await tester.pumpAndSettle();
    expect(find.byType(Card), findsWidgets);
    await tester.tap(find.text('Timetable'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Yusuf'), findsNothing);
  });

  testWidgets('parent opens one child\'s learner view and comes back', (tester) async {
    await start(tester, 'I am a Parent', 'Parent');
    expect(find.text('Yusuf'), findsWidgets); // family view: every learner
    await tapProfileItem(tester, 'Learner view');
    await tester.pumpAndSettle();
    expect(find.text('Who is learning now?'), findsOneWidget);
    await tester.tap(find.text('Aisha').last);
    await tester.pumpAndSettle();
    await expectHomeGreets(tester, 'Aisha');
    expect(find.text('Yusuf'), findsNothing);

    await tester.tap(find.text('Parent'));
    await tester.pumpAndSettle();
    await enterClasses(tester);
    expect(find.text('Yusuf'), findsWidgets);
  });

  testWidgets('parent sets up a learner login and sees each child\'s fee', (tester) async {
    await start(tester, 'I am a Parent', 'Parent');
    await tester.tap(find.text('Account'));
    await tester.pumpAndSettle();
    expect(find.textContaining('sibling discount'), findsWidgets);
    expect(find.text('£100.00'), findsOneWidget); // Maryam's line

    await tester.tap(find.text('Set up login').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '12');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.textContaining('6 to 12 digits'), findsWidgets);

    await tester.tap(find.text('Set up login').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '482913');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Learner login: aisha4821'), findsOneWidget);
    expect(find.text('Change PIN'), findsOneWidget);
  });
}
