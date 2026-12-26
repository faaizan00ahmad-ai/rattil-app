import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/core/roles.dart';
import 'package:rattil/core/router.dart';
import 'package:rattil/core/session.dart';
import 'package:rattil/data/admin_repository.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/features/admin/office_code_switch.dart';
import 'package:rattil/features/auth/second_step_screen.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthException;

/// Stands in for Supabase Auth's MFA calls. The right code is 123456.
class FakeSecondStepAuth implements SecondStepAuth {
  FakeSecondStepAuth({this.hasVerifiedFactor = false});

  @override
  bool sessionHasCode = false;

  @override
  bool hasVerifiedFactor;

  final tried = <String>[];

  @override
  Future<TotpSetup> startEnrol() async =>
      const TotpSetup(factorId: 'f1', secret: 'JBSWY3DPEHPK3PXPJBSWY3DPEHPK3PXP', uri: 'otpauth://totp/Rattil:admin?secret=X');

  void _check(String code) {
    tried.add(code);
    if (code != '123456') throw const AuthException('Invalid TOTP code entered', statusCode: '422');
    sessionHasCode = true;
    hasVerifiedFactor = true;
  }

  @override
  Future<void> confirmEnrol(String factorId, String code) async => _check(code);

  @override
  Future<void> verify(String code) async => _check(code);
}

void main() {
  const admin = AppUser(id: 'demo-admin', name: 'Admin', role: AppRole.admin, demo: true);

  Future<ProviderContainer> start(WidgetTester tester, AppUser user,
      {FakeSecondStepAuth? auth, Size size = const Size(360, 780), double textScale = 1}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        initialUserProvider.overrideWithValue(user),
        secondStepAuthProvider.overrideWithValue(auth ?? FakeSecondStepAuth()),
      ],
      child: const RattilApp(),
    ));
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(tester.element(find.byType(Scaffold).first));
  }

  String where(ProviderContainer c) => c.read(routerProvider).routerDelegate.currentConfiguration.uri.path;

  Finder submit() => find.byKey(const ValueKey('second-step-submit'));

  // The page scrolls on a small phone (and with the test font).
  Future<void> reach(WidgetTester tester, Finder f, {double delta = 150}) =>
      tester.scrollUntilVisible(f, delta, scrollable: find.byType(Scrollable).first);

  Future<void> typeCode(WidgetTester tester, String code) async {
    await reach(tester, find.byKey(const ValueKey('second-step-code')));
    await tester.enterText(find.byKey(const ValueKey('second-step-code')), code);
    await tester.pump();
  }

  Future<void> tapSubmit(WidgetTester tester) async {
    await reach(tester, submit());
    await tester.tap(submit());
    await tester.pumpAndSettle();
  }

  Future<bool> enabled(WidgetTester tester) async {
    await reach(tester, submit());
    return tester.widget<FilledButton>(submit()).onPressed != null;
  }

  testWidgets('an Admin without a factor is sent to set up codes, and nowhere else', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String?;
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final c = await start(tester, admin.copyWith(needsSecondStep: SecondStep.enrol));
    expect(where(c), secondStepPath);
    expect(find.text('Set up sign-in codes'), findsOneWidget);
    expect(find.text('Open authenticator app'), findsOneWidget);
    expect(find.text('JBSW Y3DP EHPK 3PXP JBSW Y3DP EHPK 3PXP'), findsOneWidget);
    for (final path in [AppRole.admin.homePath, AppRole.coordinator.homePath, '/', '/login/admin', '/donate']) {
      c.read(routerProvider).go(path);
      await tester.pumpAndSettle();
      expect(where(c), secondStepPath, reason: path);
    }
    // Copy key says so.
    await reach(tester, find.text('Copy key'));
    await tester.tap(find.text('Copy key'));
    await tester.pumpAndSettle();
    expect(find.text('Key copied.'), findsOneWidget);
    expect(copied, 'JBSWY3DPEHPK3PXPJBSWY3DPEHPK3PXP');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Turn on is disabled until 6 digits', (tester) async {
    await start(tester, admin.copyWith(needsSecondStep: SecondStep.enrol));
    expect(await enabled(tester), isFalse);
    expect(find.widgetWithText(FilledButton, 'Turn on'), findsOneWidget);
    expect(await enabled(tester), isFalse);
    await typeCode(tester, '12345');
    expect(await enabled(tester), isFalse);
    // Letters are dropped and a seventh digit is not taken.
    await typeCode(tester, '12a34567');
    expect(find.text('123456'), findsOneWidget);
    expect(await enabled(tester), isTrue);
  });

  testWidgets('a wrong code shows the message', (tester) async {
    final auth = FakeSecondStepAuth();
    final c = await start(tester, admin.copyWith(needsSecondStep: SecondStep.enrol), auth: auth);
    await typeCode(tester, '000000');
    await tapSubmit(tester);
    expect(auth.tried, ['000000']);
    expect(find.text(wrongCodeMessage), findsOneWidget);
    expect(where(c), secondStepPath);
  });

  testWidgets('a right code goes home', (tester) async {
    final c = await start(tester, admin.copyWith(needsSecondStep: SecondStep.enrol));
    await typeCode(tester, '123456');
    await tapSubmit(tester);
    expect(c.read(sessionProvider)!.needsSecondStep, SecondStep.none);
    expect(where(c), AppRole.admin.homePath);
    // The page is gone for good this session.
    c.read(routerProvider).go(secondStepPath);
    await tester.pumpAndSettle();
    expect(where(c), AppRole.admin.homePath);
  });

  testWidgets('an Admin with a factor is asked for the code', (tester) async {
    final auth = FakeSecondStepAuth(hasVerifiedFactor: true);
    expect(secondStepFor(AppRole.admin, auth), SecondStep.verify);
    final c = await start(tester, admin.copyWith(needsSecondStep: SecondStep.verify), auth: auth);
    expect(find.text('Enter your sign-in code'), findsOneWidget);
    expect(find.text('Open authenticator app'), findsNothing);
    expect(find.text('Lost your phone? Ask the academy owner to reset your sign-in codes.'), findsOneWidget);
    expect(await enabled(tester), isFalse);
    await typeCode(tester, '654321');
    expect(find.widgetWithText(FilledButton, 'Continue'), findsOneWidget);
    await tapSubmit(tester);
    expect(find.text(wrongCodeMessage), findsOneWidget);
    await typeCode(tester, '123456');
    expect(find.widgetWithText(FilledButton, 'Continue'), findsOneWidget);
    await tapSubmit(tester);
    expect(where(c), AppRole.admin.homePath);
  });

  test('which roles are asked', () {
    final none = FakeSecondStepAuth();
    expect(secondStepFor(AppRole.admin, none), SecondStep.enrol);
    expect(secondStepFor(AppRole.coordinator, none), SecondStep.enrol);
    for (final role in AppRole.values.where((r) => r != AppRole.admin && r != AppRole.coordinator)) {
      expect(secondStepFor(role, none), SecondStep.none, reason: role.name);
      expect(secondStepFor(role, FakeSecondStepAuth(hasVerifiedFactor: true)), SecondStep.none, reason: role.name);
    }
    // With the code already entered in this session, nobody is asked.
    expect(secondStepFor(AppRole.admin, FakeSecondStepAuth(hasVerifiedFactor: true)..sessionHasCode = true), SecondStep.none);
  });

  for (final (id, role) in [('demo-parent', AppRole.parent), ('demo-teacher', AppRole.teacher), ('demo-qc', AppRole.qc)]) {
    testWidgets('a parent, a Teacher and a QC never see it (${role.name})', (tester) async {
      final c = await start(tester, AppUser(id: id, name: role.label, role: role, demo: true));
      expect(where(c), startsWith(role.homePath), reason: role.name);
      c.read(routerProvider).go(secondStepPath);
      await tester.pumpAndSettle();
      expect(where(c), startsWith(role.homePath), reason: role.name);
      expect(find.text('Set up sign-in codes'), findsNothing);
      expect(find.text('Enter your sign-in code'), findsNothing);
    });
  }

  testWidgets('demo sign-in as the Admin has no second step', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(overrides: [appDatabaseProvider.overrideWithValue(db)], child: const RattilApp()));
    await tester.pumpAndSettle();
    final c = ProviderScope.containerOf(tester.element(find.byType(Scaffold).first));
    c.read(sessionProvider.notifier).signInDemo(AppRole.admin);
    await tester.pumpAndSettle();
    expect(c.read(sessionProvider)!.needsSecondStep, SecondStep.none);
    expect(where(c), AppRole.admin.homePath);
  });

  testWidgets('Sign out works from the screen', (tester) async {
    final c = await start(tester, admin.copyWith(needsSecondStep: SecondStep.verify), auth: FakeSecondStepAuth(hasVerifiedFactor: true));
    await reach(tester, find.byKey(const ValueKey('second-step-sign-out')));
    await tester.tap(find.byKey(const ValueKey('second-step-sign-out')));
    await tester.pumpAndSettle();
    expect(c.read(sessionProvider), isNull);
    expect(where(c), '/');
  });

  testWidgets('the Settings switch asks first', (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(home: Scaffold(body: ListView(children: const [OfficeCodeSwitch()]))),
    ));
    await tester.pumpAndSettle();
    expect(find.text(OfficeCodeSwitch.title), findsOneWidget);
    expect(find.text('Not used in the demo.'), findsOneWidget);
    Switch sw() => tester.widget<Switch>(find.descendant(of: find.byKey(const ValueKey('office-code-switch')), matching: find.byType(Switch)));
    expect(sw().value, isFalse);

    // Cancel keeps it off.
    await tester.tap(find.byKey(const ValueKey('office-code-switch')));
    await tester.pumpAndSettle();
    expect(find.text('Turn on sign-in codes?'), findsOneWidget);
    expect(find.text('Office accounts without a code can no longer use office screens.'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(sw().value, isFalse);
    expect((await DemoAdminRepository().settings()).firstWhere((s) => s.key == officeMfaKey).value, false);

    // Turn on saves it.
    await tester.tap(find.byKey(const ValueKey('office-code-switch')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Turn on'));
    await tester.pumpAndSettle();
    expect(sw().value, isTrue);
    expect((await DemoAdminRepository().settings()).firstWhere((s) => s.key == officeMfaKey).value, true);

    // Turning it off does not ask.
    await tester.tap(find.byKey(const ValueKey('office-code-switch')));
    await tester.pumpAndSettle();
    expect(find.text('Turn on sign-in codes?'), findsNothing);
    expect(sw().value, isFalse);
    expect(tester.takeException(), isNull);
  });

  for (final (size, scale) in [(const Size(360, 780), 1.0), (const Size(320, 640), 1.3)]) {
    for (final step in [SecondStep.enrol, SecondStep.verify]) {
      testWidgets('the ${step.name} page fits ${size.width.toInt()} x ${size.height.toInt()} at ${scale}x', (tester) async {
        await start(tester, admin.copyWith(needsSecondStep: step),
            auth: FakeSecondStepAuth(hasVerifiedFactor: step == SecondStep.verify), size: size, textScale: scale);
        await typeCode(tester, '000000');
        await tapSubmit(tester);
        expect(find.text(wrongCodeMessage), findsOneWidget);
        expect(tester.takeException(), isNull);
        // Every part is reachable and inside the screen's width.
        for (final key in ['second-step-code', 'second-step-submit', 'second-step-sign-out']) {
          await reach(tester, find.byKey(ValueKey(key)));
          final r = tester.getRect(find.byKey(ValueKey(key)));
          expect(r.left, greaterThanOrEqualTo(0), reason: key);
          expect(r.right, lessThanOrEqualTo(size.width), reason: key);
        }
        if (step == SecondStep.enrol) {
          await reach(tester, find.byKey(const ValueKey('second-step-key')), delta: -150);
          final key = tester.getRect(find.byKey(const ValueKey('second-step-key')));
          expect(key.right, lessThanOrEqualTo(size.width));
        }
        expect(tester.takeException(), isNull);
      });
    }
  }
}
