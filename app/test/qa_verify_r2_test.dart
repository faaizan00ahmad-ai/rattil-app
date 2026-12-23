import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/core/demo_people.dart';
import 'package:rattil/core/roles.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/data/modules_repository.dart';
import 'package:rattil/data/scholars_repository.dart';

import 'shell_helpers.dart';

/// QA verify, round 2 (docs/team/qa_verify_r2.md). Each test states the
/// correct behaviour; the ones marked "QA-R2 FAILING" fail today on purpose
/// and are listed in the report. 360 x 780; nothing depends on the time of day.
void main() {
  Future<void> start(WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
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

  void offForReaders(List<String> keys) {
    for (final k in keys) {
      DemoModuleStore.settings.add(ModuleSetting(key: k, scope: 'role', role: 'reader', enabled: false));
    }
  }

  // QA-R2-01 (B-068 x B-071). QA-R2 FAILING: the Scholars screen reads only
  // the Scholars settings, never the ask_scholar / book_scholar / qa_library
  // modules.
  testWidgets('QA-R2-01 with Ask, Book and Library off for readers, a reader has no Scholars entry', (tester) async {
    offForReaders(['ask_scholar', 'book_scholar', 'qa_library']);
    await start(tester);
    await signInReader(tester);
    expect(find.byTooltip('Scholars'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  // QA-R2-02 (B-068 demo store). QA-R2 FAILING: the demo repository does not
  // refuse, unlike every other demo repository behind a module.
  test('QA-R2-02 the demo repository refuses a question when Ask a scholar is off for the person', () async {
    DemoModuleStore.settings.add(const ModuleSetting(key: 'ask_scholar', scope: 'person', personId: 'demo-reader', enabled: false));
    DemoWorld.useId('demo-reader');
    addTearDown(() => DemoWorld.useId(null));
    final repo = DemoScholarsRepository('demo-reader', 'Hamza', AppRole.reader);
    await expectLater(repo.ask(category: 'salah', body: 'QA question', adult: true), throwsA(isA<ModuleOff>()));
  });

  // QA-R2-03 (B-068 x B-078 merge). QA-R2 FAILING: the companion hub uses the
  // global Read side switches (companionProvider), not readSideProvider.
  testWidgets('QA-R2-03 with Quran, Listen, Adhkar and Tasbeeh off for readers, Home and Dhikr show none of them', (tester) async {
    offForReaders(['read_quran', 'quran_audio', 'read_adhkar', 'tasbeeh']);
    await start(tester);
    await signInReader(tester);
    Finder bar(String t) => find.descendant(of: find.byType(NavigationBar), matching: find.text(t));
    expect(find.byKey(const ValueKey('home-tile-prayer')), findsOneWidget, reason: 'Home opened, with the prayer side');
    expect(find.byKey(const ValueKey('home-tile-quran')), findsNothing, reason: 'Quran follows the reader\'s modules');
    expect(bar('Quran'), findsNothing);
    await enterSpace(tester, 'prayer');
    expect(bar('Times'), findsOneWidget);
    await goHome(tester);
    await enterSpace(tester, 'dhikr');
    for (final t in ['Adhkar', 'Tasbeeh', 'Read', 'Listen', 'Saved']) {
      expect(bar(t), findsNothing, reason: '$t should follow the reader\'s modules');
    }
    expect(tester.takeException(), isNull);
  });
}
