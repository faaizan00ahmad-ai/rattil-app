// QA verify round 1: extra checks for B-069 (Read side) and B-070 (Donations).
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/core/demo_people.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/data/reader_repository.dart';
import 'package:rattil/features/reader/reader_home_screen.dart';

import 'shell_helpers.dart';

void main() {
  Future<void> open(WidgetTester tester, {Size size = const Size(360, 780)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(ProviderScope(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
      child: const RattilApp(),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> signInReader(WidgetTester tester) async {
    await tester.tap(find.text('Read Quran free'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Email'), 'reader@rattil.demo');
    await tester.enterText(find.widgetWithText(TextField, 'Password'), demoPassword);
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();
  }

  Future<void> continueAs(WidgetTester tester, String door, String role) async {
    await tester.tap(find.text(door));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue as $role'));
    await tester.pumpAndSettle();
    await enterClasses(tester);
  }

  testWidgets('a reader cannot open another role\'s area by address', (tester) async {
    await open(tester);
    await signInReader(tester);
    expect(find.byType(ReaderHomeScreen), findsOneWidget);
    final router = GoRouter.of(tester.element(find.byType(ReaderHomeScreen)));
    for (final path in ['/parent', '/parent/learner', '/learner', '/teacher', '/qc', '/coordinator', '/admin']) {
      router.go(path);
      await tester.pumpAndSettle();
      expect(find.byType(ReaderHomeScreen), findsOneWidget, reason: path);
    }
  });

  testWidgets('Donate shows for a parent and a reader (donations on), never for a learner', (tester) async {
    await open(tester);
    await continueAs(tester, 'I am a Parent', 'Parent');
    expect(await profileMenuHas(tester, 'Donate'), isTrue, reason: 'control: donations are on in the demo');
    await signOut(tester);
    await tester.pumpAndSettle();
    await continueAs(tester, 'I am a Learner', 'Learner');
    expect(await profileMenuHas(tester, 'Donate'), isFalse);
    await signOut(tester);
    await tester.pumpAndSettle();
    await signInReader(tester);
    expect(await profileMenuHas(tester, 'Donate'), isTrue);
  });

  testWidgets('Enroll myself: the reader finishes onboarding as a parent and still has the bookmark', (tester) async {
    await open(tester, size: const Size(1200, 3000));
    await signInReader(tester);
    await DemoReaderRepository('demo-reader').setBookmark(const AyahRef(2, 255), true);
    await enterClasses(tester); // "Join classes"
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Learn')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enroll myself (adult)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Step 1 of 3'), findsOneWidget);
    await tester.tap(find.text('Next: add learners'));
    await tester.pumpAndSettle();
    expect(find.text('Hamza'), findsWidgets, reason: 'the adult learner is pre-filled');
    final next = find.widgetWithText(FilledButton, 'Next: review');
    if (tester.widget<FilledButton>(next).onPressed == null) {
      // The pre-filled learner has no class time yet: pick one.
      await tester.tap(find.text('Hamza').first);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(ChoiceChip).first);
      await tester.tap(find.text('Save learner'));
      await tester.pumpAndSettle();
    }
    await tester.tap(next);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Save and send to a coordinator'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home-tile-classes')), findsOneWidget, reason: 'lands on the parent home');
    await enterClasses(tester);
    expect(find.text('Today'), findsOneWidget);

    await goHome(tester);
    await enterSpace(tester, 'quran');
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Saved')));
    await tester.pumpAndSettle();
    expect(find.textContaining('2:255'), findsOneWidget, reason: 'the reader\'s bookmark is kept after becoming a parent');
  });
}
