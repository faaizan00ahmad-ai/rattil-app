import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/core/demo_people.dart';
import 'package:rattil/core/roles.dart';
import 'package:rattil/core/session.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/data/reader_repository.dart';
import 'package:rattil/features/reader/reader_home_screen.dart';

import 'shell_helpers.dart';

/// B-118: Learn, then Continue opens the onboarding while the account is
/// still a reader; "Back to reading" brings the reading tabs back; the role
/// becomes parent only when the onboarding is sent.
void main() {
  tearDown(() => DemoWorld.useId(null));

  Future<ProviderContainer> open(WidgetTester tester, {Size size = const Size(360, 780)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final reader = demoPersonFor(AppRole.reader);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        initialUserProvider.overrideWithValue(AppUser(id: reader.id, name: reader.name, role: AppRole.reader, demo: true)),
      ],
      child: const RattilApp(),
    ));
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(tester.element(find.byType(ReaderHomeScreen)));
  }

  Future<void> startEnrolling(WidgetTester tester) async {
    // B-118: "Join classes" on Home opens Learn with a teacher.
    await tester.tap(find.byKey(const ValueKey('home-tile-classes')));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Learn')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Enroll myself (adult)'), 200, scrollable: find.byType(Scrollable).last);
    await tester.tap(find.text('Enroll myself (adult)'));
    await tester.pumpAndSettle();
    expect(find.textContaining('only when you send them'), findsOneWidget);
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
  }

  testWidgets('Back to reading on step 1 brings the reading tabs back; still a reader', (tester) async {
    final c = await open(tester);
    await DemoReaderRepository('demo-reader').setBookmark(const AyahRef(2, 255), true);
    await startEnrolling(tester);

    expect(find.textContaining('Step 1 of 3'), findsOneWidget);
    expect(find.text('Back to reading'), findsOneWidget);
    expect(c.read(sessionProvider)!.role, AppRole.reader, reason: 'the role changes only when the onboarding is sent');
    expect(tester.takeException(), isNull, reason: 'no overflow at 360 x 780');

    await tester.tap(find.text('Back to reading'));
    await tester.pumpAndSettle();
    expect(find.byType(ReaderHomeScreen), findsOneWidget);
    // Back on the reader's Home, with Quran and Dhikr (Adhkar, Tasbeeh) one tap away.
    for (final t in ['Quran', 'Dhikr', 'Classes']) {
      expect(find.descendant(of: find.byType(NavigationBar), matching: find.text(t)), findsOneWidget, reason: t);
    }
    await enterSpace(tester, 'dhikr');
    for (final t in ['Adhkar', 'Tasbeeh']) {
      expect(find.descendant(of: find.byType(NavigationBar), matching: find.text(t)), findsOneWidget, reason: t);
    }
    expect(c.read(sessionProvider)!.role, AppRole.reader);
    expect(c.read(sessionProvider)!.needsOnboarding, isFalse);
    expect(await DemoReaderRepository('demo-reader').bookmarks(), [const AyahRef(2, 255)]);
  });

  testWidgets('sending the onboarding makes the reader a parent of a new family', (tester) async {
    final c = await open(tester, size: const Size(1200, 3000));
    await startEnrolling(tester);
    await tester.tap(find.text('Next: add learners'));
    await tester.pumpAndSettle();
    final next = find.widgetWithText(FilledButton, 'Next: review');
    if (tester.widget<FilledButton>(next).onPressed == null) {
      await tester.tap(find.text('Hamza').first);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(ChoiceChip).first);
      await tester.tap(find.text('Save learner'));
      await tester.pumpAndSettle();
    }
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(c.read(sessionProvider)!.role, AppRole.reader, reason: 'still a reader on the review step');
    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Save and send to a coordinator'));
    await tester.pumpAndSettle();

    expect(c.read(sessionProvider)!.role, AppRole.parent);
    // Home's Next class card and the My classes tile both say it.
    expect(find.descendant(of: find.byKey(const ValueKey('home-next-class')), matching: find.text('Waiting for a team')), findsOneWidget,
        reason: 'their own family, not the Khan family');
    expect(find.text('Waiting for a team'), findsNWidgets(2));
    expect(find.textContaining('Aisha'), findsNothing);
  });

  test('only a reader can start enrolling', () {
    final c = ProviderContainer(overrides: [
      initialUserProvider.overrideWithValue(const AppUser(id: 'demo-parent', name: 'Ahmed Khan', role: AppRole.parent, demo: true)),
    ]);
    addTearDown(c.dispose);
    expect(() => c.read(sessionProvider.notifier).startEnrolment(), throwsStateError);
  });
}
