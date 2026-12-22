import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/core/roles.dart';
import 'package:rattil/core/router.dart';
import 'package:rattil/core/session.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/features/auth/password_reset_screens.dart';

/// B-114 Forgot password for parents and readers, in demo mode (nothing is
/// sent), at 360 x 780.
void main() {
  Future<ProviderContainer> start(WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(ProviderScope(overrides: [appDatabaseProvider.overrideWithValue(db)], child: const RattilApp()));
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(tester.element(find.byType(Scaffold).first));
  }

  Future<void> openLogin(WidgetTester tester, ProviderContainer c, LoginEntry entry) async {
    c.read(routerProvider).go('/login/${entry.name}');
    await tester.pumpAndSettle();
  }

  testWidgets('a parent asks for a reset link and gets the same answer whatever the email', (tester) async {
    final c = await start(tester);
    await openLogin(tester, c, LoginEntry.parent);
    await tester.enterText(find.widgetWithText(TextField, 'Email'), 'nobody@example.com');
    await tester.tap(find.text('Forgot password?'));
    await tester.pumpAndSettle();
    expect(find.text('Forgot password'), findsOneWidget);
    // The email typed on the sign-in page is carried over.
    expect(find.widgetWithText(TextFormField, 'nobody@example.com'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('forgot-email')), 'not an email');
    await tester.tap(find.text('Send reset link'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a valid email'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('forgot-email')), 'ahmed@rattil.demo');
    await tester.tap(find.text('Send reset link'));
    await tester.pumpAndSettle();
    expect(find.text(resetLinkSentMessage), findsOneWidget);
    expect(find.textContaining('Demo: nothing is sent'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Back to sign in'));
    await tester.pumpAndSettle();
    expect(find.text('Parent sign in'), findsOneWidget);
  });

  testWidgets('readers have it; staff, admin and learners do not (Q-28)', (tester) async {
    final c = await start(tester);
    await openLogin(tester, c, LoginEntry.reader);
    expect(find.text('Forgot password?'), findsOneWidget);
    for (final e in [LoginEntry.staff, LoginEntry.admin, LoginEntry.learner]) {
      await openLogin(tester, c, e);
      expect(find.text('Forgot password?'), findsNothing, reason: e.name);
    }
  });

  testWidgets('the reset link page checks the new password twice', (tester) async {
    final c = await start(tester);
    c.read(routerProvider).go(resetPasswordPath);
    await tester.pumpAndSettle();
    expect(find.text('Set a new password'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('new-password')), 'short');
    await tester.tap(find.text('Save and sign in'));
    await tester.pumpAndSettle();
    expect(find.text('Use at least 8 characters'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('new-password')), 'longenough1');
    await tester.enterText(find.byKey(const ValueKey('new-password-again')), 'longenough2');
    await tester.tap(find.text('Save and sign in'));
    await tester.pumpAndSettle();
    expect(find.text('The two passwords are not the same'), findsOneWidget);

    // Demo mode never changes a password, and says so.
    await tester.enterText(find.byKey(const ValueKey('new-password-again')), 'longenough1');
    await tester.tap(find.text('Save and sign in'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Demo mode: passwords are not changed'), findsOneWidget);
    expect(c.read(sessionProvider), isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a signed-in person can still open the reset page', (tester) async {
    final c = await start(tester);
    c.read(sessionProvider.notifier).signInDemo(AppRole.reader);
    await tester.pumpAndSettle();
    c.read(routerProvider).go(resetPasswordPath);
    await tester.pumpAndSettle();
    expect(find.text('Set a new password'), findsOneWidget);
    expect(GoRouter.of(tester.element(find.text('Set a new password'))).state.matchedLocation, resetPasswordPath);
  });
}
