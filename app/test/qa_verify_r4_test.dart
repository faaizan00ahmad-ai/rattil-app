// QA verify round 4: probes written while checking the merge round.
// Failing tests here are listed in docs/team/qa_verify_r4.md.
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/core/demo_people.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/data/scholars_repository.dart';
import 'package:rattil/features/scholars/guest_scholars.dart';

void main() {
  // Finding R4-P2: a Parent browsing Scholars as a guest is told their
  // account "cannot sign in as reader" at "Sign in and send", although
  // parents may ask scholars (check_scholar_user allows parent).
  testWidgets('a Parent can sign in at the guest Scholars sheet', (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: ScholarSignInSheet(draft: ScholarDraft.question(category: 'salah', body: 'x', adult: true)),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final parent = demoPeople.firstWhere((p) => p.id == 'demo-parent');
    await tester.enterText(find.byKey(const ValueKey('draft-email')), parent.login);
    await tester.enterText(find.byKey(const ValueKey('draft-password')), parent.password);
    await tester.tap(find.byKey(const ValueKey('draft-sign-in')));
    await tester.pumpAndSettle();
    expect(find.textContaining('cannot sign in as'), findsNothing,
        reason: 'parents may ask a scholar; the sheet should accept a parent account');
  });

  // The welcome screen and the guest side at 360 x 780 with larger text
  // (Android "Font size: large", 1.3).
  for (final scale in [1.0, 1.3]) {
    testWidgets('welcome and guest side fit 360 x 780 at text scale $scale', (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await tester.pumpWidget(ProviderScope(overrides: [appDatabaseProvider.overrideWithValue(db)], child: const RattilApp()));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'welcome');
      await tester.tap(find.byKey(const ValueKey('free-side')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'guest home');
    });
  }
}
