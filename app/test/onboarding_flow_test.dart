import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'shell_helpers.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';

void main() {
  testWidgets('new parent signs up, adds two learners, sees price, saves', (tester) async {
    tester.view.physicalSize = const Size(1200, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(ProviderScope(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
      child: const RattilApp(),
    ));

    await tester.tap(find.text('I am a Parent'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New here? Create a parent account'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Fatima Khan');
    await tester.tap(find.text('Create account'));
    await tester.pumpAndSettle();

    // Step 1: family
    expect(find.textContaining('Step 1 of 3'), findsOneWidget);
    expect(find.text('Assalamu alaikum, Fatima Khan'), findsOneWidget);
    await tester.tap(find.text('Next: add learners'));
    await tester.pumpAndSettle();

    // Step 2: learners. Next is disabled until a learner is added.
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Next: review')).onPressed, isNull);

    Future<void> addLearner(String name, String age, {bool female = false}) async {
      await tester.tap(find.textContaining('Add a').first);
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextFormField, 'Name'), name);
      await tester.enterText(find.widgetWithText(TextFormField, 'Age'), age);
      // B-011: the learner's gender has no default.
      await tester.tap(find.text(female ? 'Female' : 'Male').first);
      await tester.pumpAndSettle();
      if (female) await tester.tap(find.text('Female (+£10)')); // teacher picker shows the premium
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save learner'));
      await tester.pumpAndSettle();
      expect(find.text('Pick a class time'), findsOneWidget); // slot is required
      await tester.tap(find.byType(ChoiceChip).first);
      await tester.tap(find.text('Save learner'));
      await tester.pumpAndSettle();
    }

    await addLearner('Aisha', '8', female: true);
    await addLearner('Yusuf', '10');
    expect(find.text('Aisha'), findsOneWidget);
    expect(find.text('Yusuf'), findsOneWidget);
    expect(find.text('Siblings get 10% off.'), findsOneWidget);

    await tester.tap(find.text('Next: review'));
    await tester.pumpAndSettle();

    // Step 3: review. Aisha (female teacher, £90) pays full; Yusuf gets 10% off £80.
    expect(find.text('£90.00'), findsNothing); // shown as separate lines
    expect(find.text('−£8.00'), findsOneWidget);
    expect(find.text('£162.00'), findsOneWidget);

    final save = find.widgetWithText(FilledButton, 'Save and send to a coordinator');
    expect(tester.widget<FilledButton>(save).onPressed, isNull); // terms not accepted
    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();

    // Lands on the parent home; the classes are one tap away.
    expect(find.byKey(const ValueKey('home-tile-classes')), findsOneWidget);
    await enterClasses(tester);
    expect(find.text('Today'), findsOneWidget);
    expect(find.textContaining('We tell you when your team is ready'), findsOneWidget);

    // B-010: the consent given at sign-up shows in Account, with its version.
    await tester.tap(find.text('Account'));
    await tester.pumpAndSettle();
    // (The demo parent's own learners are listed too, so Aisha and Yusuf may show twice.)
    expect(find.text('Aisha · Terms, privacy and use of details'), findsWidgets);
    expect(find.text('Yusuf · Terms, privacy and use of details'), findsWidgets);
    expect(find.textContaining('policy 2026-12-01'), findsWidgets);
  });
}
