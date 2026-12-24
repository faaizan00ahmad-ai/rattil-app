import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/core/demo_people.dart';
import 'package:rattil/core/roles.dart';
import 'package:rattil/data/donations_repository.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/data/modules_repository.dart';
import 'package:rattil/data/reader_repository.dart';
import 'package:rattil/data/video_repository.dart';

import 'shell_helpers.dart' as shell;

/// B-068: Modules & permissions. Runs on a 360 x 780 phone; nothing here
/// depends on the time of day (no class needs to be "now").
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

  /// Signs in as one demo person (tap their card, then Sign in).
  Future<void> signInAs(WidgetTester tester, String entry, String personId) async {
    await shell.tapWelcome(tester, entry);
    await tester.pumpAndSettle();
    final card = find.byKey(ValueKey('demo-account-$personId'));
    await tester.dragUntilVisible(card, find.byType(ListView).first, const Offset(0, -300));
    await tester.pumpAndSettle();
    await tester.tap(card);
    await tester.pumpAndSettle();
    final signIn = find.widgetWithText(FilledButton, 'Sign in');
    await tester.dragUntilVisible(signIn, find.byType(ListView).first, const Offset(0, 300));
    await tester.pumpAndSettle();
    await tester.tap(signIn);
    await tester.pumpAndSettle();
    await shell.enterClasses(tester);
  }

  Future<void> signOut(WidgetTester tester) async {
    ScaffoldMessenger.of(tester.element(find.byTooltip('Profile'))).removeCurrentSnackBar();
    await tester.pumpAndSettle();
    await shell.signOut(tester);
    await tester.pumpAndSettle();
  }

  Future<void> openModules(WidgetTester tester) async {
    await signInAs(tester, 'Admin', 'demo-admin');
    await shell.tapProfileItem(tester, 'Settings'); // B-104: Settings is in the profile menu
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('settings-people'))); // B-170: settings in groups
    await tester.pumpAndSettle();
    await tester.dragUntilVisible(find.text('Modules & permissions'), find.byType(ListView).first, const Offset(0, -300));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Modules & permissions'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  Future<void> tapKey(WidgetTester tester, String key) async {
    final f = find.byKey(Key(key));
    await tester.dragUntilVisible(f, find.byType(ListView).last, const Offset(0, -200));
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  /// Back from the pushed Admin screens to the Admin's tabs.
  Future<void> backToTabs(WidgetTester tester) async {
    while (find.byTooltip('Profile').evaluate().isEmpty) {
      await tester.pageBack();
      await tester.pumpAndSettle();
    }
  }

  /// Scrolls the screen's list until [f] is built (it may match several).
  Future<void> scrollTo(WidgetTester tester, Finder f) async {
    for (var i = 0; i < 20 && f.evaluate().isEmpty; i++) {
      await tester.drag(find.byType(ListView).last, const Offset(0, -200));
      await tester.pumpAndSettle();
    }
  }

  Finder tab(String label) => find.descendant(of: find.byType(NavigationBar), matching: find.text(label));

  testWidgets('Messages off for Learners, then on for one learner only', (tester) async {
    await start(tester);
    await openModules(tester);

    // Learners: Messages off.
    await tester.tap(find.text('Learners'));
    await tester.pumpAndSettle();
    await tapKey(tester, 'role-learner_messages-off');
    expect(find.text('Learners: off'), findsWidgets);
    expect(tester.takeException(), isNull);
    await backToTabs(tester);
    await signOut(tester);

    await signInAs(tester, 'I am a Learner', 'demo-learner'); // Aisha
    expect(tab('Homework'), findsOneWidget);
    expect(tab('Messages'), findsNothing);
    await signOut(tester);

    // Aisha only: on (her own setting beats the role's).
    await openModules(tester);
    await tester.tap(find.text('Set for one person'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Aisha'));
    await tester.pumpAndSettle();
    expect(find.text('Modules for this person'), findsOneWidget);
    await tester.dragUntilVisible(find.byKey(const Key('person-state-learner_messages')), find.byType(ListView).last, const Offset(0, -200));
    expect(tester.widget<Text>(find.byKey(const Key('person-state-learner_messages'))).data, 'Off · From role');
    await tapKey(tester, 'person-learner_messages-on');
    expect(tester.widget<Text>(find.byKey(const Key('person-state-learner_messages'))).data, 'On · Set for this person');
    expect(tester.takeException(), isNull);
    await backToTabs(tester);
    await signOut(tester);

    await signInAs(tester, 'I am a Learner', 'demo-learner');
    expect(tab('Messages'), findsOneWidget);
    await signOut(tester);
    await signInAs(tester, 'I am a Learner', 'demo-learner-yusuf');
    expect(tab('Messages'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Pay off for one Teacher only', (tester) async {
    await start(tester);
    await openModules(tester);
    await tester.tap(find.text('Set for one person'));
    await tester.pumpAndSettle();
    await tester.dragUntilVisible(find.text('Ustadh Bilal'), find.byType(ListView).last, const Offset(0, -200));
    await tester.tap(find.text('Ustadh Bilal'));
    await tester.pumpAndSettle();
    await tapKey(tester, 'person-teacher_pay-off');
    expect(tester.widget<Text>(find.byKey(const Key('person-state-teacher_pay'))).data, 'Off · Set for this person');
    // Parent modules are not offered for a Teacher.
    expect(find.byKey(const Key('person-module-parent_messages')), findsNothing);
    await backToTabs(tester);
    await signOut(tester);

    await signInAs(tester, 'Staff', 'demo-teacher-bilal');
    expect(tab('Today'), findsOneWidget);
    // B-105: My pay is in the profile menu.
    expect(await shell.profileMenuHas(tester, 'My pay'), isFalse);
    await signOut(tester);
    await signInAs(tester, 'Staff', 'demo-teacher');
    expect(await shell.profileMenuHas(tester, 'My pay'), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a parent with requests off sees no change-time or cancel buttons', (tester) async {
    await start(tester);
    final admin = DemoModulesRepository('demo-admin', AppRole.admin);
    await admin.set('parent_change_time', 'person', personId: 'demo-parent', enabled: false);
    await admin.set('parent_cancel_class', 'role', role: 'parent', enabled: false);

    await signInAs(tester, 'I am a Parent', 'demo-parent');
    await tester.tap(tab('Account'));
    await tester.pumpAndSettle();
    await scrollTo(tester, find.text('Raise a complaint'));
    expect(find.textContaining('Change time ('), findsNothing);
    expect(find.text('Cancel a class'), findsNothing);
    expect(find.text('Raise a complaint'), findsWidgets);
    expect(tester.takeException(), isNull);
    await signOut(tester);

    // Fatima: change time still on (the off was Ahmed's own), cancel off for parents.
    await signInAs(tester, 'I am a Parent', 'demo-parent-rahman');
    await tester.tap(tab('Account'));
    await tester.pumpAndSettle();
    await scrollTo(tester, find.textContaining('Change time ('));
    expect(find.textContaining('Change time ('), findsWidgets);
    expect(find.text('Cancel a class'), findsNothing);
  });

  testWidgets('locked modules show a lock and no switch; search finds modules', (tester) async {
    await start(tester);
    await openModules(tester);
    await tester.enterText(find.byType(TextField), 'sign in');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('module-sign_in')), findsOneWidget);
    expect(find.byKey(const Key('everyone-sign_in')), findsNothing);
    expect(find.descendant(of: find.byKey(const Key('module-sign_in')), matching: find.byIcon(Icons.lock_outline)), findsOneWidget);
    expect(find.byKey(const Key('module-parent_messages')), findsNothing);

    // Scholar modules are listed even though the role may not exist yet.
    // ("scholar" alone now also finds the video modules, which cover
    // scholar calls, so the list is longer than the screen.)
    await tester.enterText(find.byType(TextField), 'ask a scholar');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('module-ask_scholar')), findsOneWidget);
    expect(tester.takeException(), isNull);
    // Every role of one module, in a sheet.
    await tester.tap(find.text('Ask a scholar'));
    await tester.pumpAndSettle();
    expect(find.text('Scholars: on'), findsOneWidget);
    // B-182: plain words for the three choices, and everyone's state as text.
    expect(find.text('Same as everyone'), findsWidgets);
    expect(find.text('Inherit'), findsNothing);
    expect(find.byKey(const Key('roles-everyone')), findsOneWidget);
    await tester.tap(find.byKey(const Key('role-ask_scholar-reader-off')));
    await tester.pumpAndSettle();
    expect(find.text('Readers: off'), findsOneWidget);
    expect(DemoModuleStore.book.roleSetting('ask_scholar', 'reader'), isFalse);
    expect(tester.takeException(), isNull);
    Navigator.of(tester.element(find.text('Readers: off'))).pop();
    await tester.pumpAndSettle();

    // Everyone's switch: Tasbeeh is also the Read side switch in Settings.
    await tester.enterText(find.byType(TextField), 'tasbeeh');
    await tester.pumpAndSettle();
    await tapKey(tester, 'everyone-tasbeeh');
    // Off for everyone asks first.
    expect(find.text('Turn off Tasbeeh counter for everyone?'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Turn off'));
    await tester.pumpAndSettle();
    expect((await DemoReaderRepository('demo-admin').readSide()).tasbeeh, isFalse);
  });

  group('rules', () {
    test('person beats role beats everyone beats the default; locked is always on', () {
      final book = ModuleBook(moduleCatalog, const [
        ModuleSetting(key: 'learner_messages', scope: 'global', enabled: false),
        ModuleSetting(key: 'learner_messages', scope: 'role', role: 'learner', enabled: true),
        ModuleSetting(key: 'learner_messages', scope: 'person', personId: 'a', enabled: false),
        ModuleSetting(key: 'sign_in', scope: 'global', enabled: false),
      ]);
      expect(book.state('learner_messages', personId: 'a', role: 'learner').source, ModuleSource.person);
      expect(book.on('learner_messages', personId: 'a', role: 'learner'), isFalse);
      expect(book.on('learner_messages', personId: 'b', role: 'learner'), isTrue);
      expect(book.state('learner_messages', personId: 'b', role: 'learner').source, ModuleSource.role);
      expect(book.on('learner_messages', personId: 'c', role: 'parent'), isFalse); // everyone
      expect(book.on('parent_messages', personId: 'c', role: 'parent'), isTrue); // default
      expect(book.state('sign_in', personId: 'a', role: 'learner').source, ModuleSource.locked);
      expect(book.on('sign_in', personId: 'a', role: 'learner'), isTrue);
      expect(book.on('no_such_module', personId: 'a', role: 'learner'), isTrue);
    });

    test('a gated module needs its gate', () {
      final book = ModuleBook(moduleCatalog, const [], gates: {'donations_enabled': false});
      expect(book.on('donations', personId: 'a', role: 'parent'), isFalse);
      expect(book.everyoneOn(book.module('donations')!), isFalse);
      expect(const ModuleAccess({'x': false}).on('unknown'), isTrue);
    });

    test('the demo store refuses non-Admins, locked modules and the wrong role', () async {
      await expectLater(DemoModulesRepository('demo-coordinator', AppRole.coordinator).set('parent_messages', 'global', enabled: false),
          throwsA(isA<StateError>()));
      final admin = DemoModulesRepository('demo-admin', AppRole.admin);
      await expectLater(admin.set('sign_in', 'global', enabled: false), throwsA(isA<StateError>()));
      await expectLater(admin.set('parent_messages', 'role', role: 'teacher', enabled: false), throwsA(isA<StateError>()));
      await expectLater(admin.set('parent_messages', 'person', personId: 'demo-teacher', enabled: false), throwsA(isA<StateError>()));
      await admin.set('parent_messages', 'person', personId: 'demo-parent', enabled: false);
      expect(() => DemoModuleStore.require('demo-parent', 'parent_messages'), throwsA(isA<ModuleOff>()));
      DemoModuleStore.require('demo-parent-rahman', 'parent_messages');
      // The office is not blocked by a family module.
      DemoModuleStore.require('demo-coordinator', 'parent_messages');
      await admin.clear('parent_messages', 'person', personId: 'demo-parent');
      DemoModuleStore.require('demo-parent', 'parent_messages');
    });

    test('a refused demo action shows the friendly message', () async {
      final admin = DemoModulesRepository('demo-admin', AppRole.admin);
      await admin.set('donations', 'person', personId: 'demo-parent', enabled: false);
      DemoWorld.useId('demo-parent');
      addTearDown(() => DemoWorld.useId(null));
      final repo = DemoDonationsRepository('demo-parent', 'Ahmed Khan', AppRole.parent);
      final cause = (await repo.causes()).first;
      await expectLater(
        repo.give(GiftRequest(cause: cause, amountCents: 1000, currency: 'GBP')),
        throwsA(predicate((e) => e is StateError && e.message == moduleOffMessage)),
      );
    });

    test('video: one family on in-app video while everyone else uses Google Meet', () async {
      final admin = DemoModulesRepository('demo-admin', AppRole.admin);
      await admin.set('video_livekit', 'global', enabled: true); // the gate
      expect(DemoVideoStore.options.both, isTrue);
      await admin.set('video_meet', 'person', personId: 'demo-parent', enabled: false);
      final khan = DemoVideoStore.forClass('today-Aisha');
      expect(khan.meetEnabled, isFalse);
      expect(khan.inAppEnabled, isTrue);
      expect(khan.defaultProvider, inAppVideo);
      final rahman = DemoVideoStore.forClass('today-Ibrahim');
      expect(rahman.both, isTrue);
      expect(rahman.defaultProvider, googleMeet);
      // A team: QC Usman has in-app video off; the family's own setting comes first.
      await admin.set('video_livekit', 'person', personId: 'demo-qc-usman', enabled: false);
      expect(DemoVideoStore.forClass('today-Ibrahim').inAppEnabled, isFalse);
      await admin.set('video_livekit', 'person', personId: 'demo-parent-rahman', enabled: true);
      expect(DemoVideoStore.forClass('today-Ibrahim').inAppEnabled, isTrue);
      // Never no way at all: the global switches stand.
      await admin.set('video_livekit', 'person', personId: 'demo-parent', enabled: false);
      expect(DemoVideoStore.forClass('today-Aisha').both, isTrue);
      // Turning one way off for everyone keeps the other and moves the default.
      await admin.set('video_meet', 'global', enabled: false);
      expect(DemoVideoStore.options.meetEnabled, isFalse);
      expect(DemoVideoStore.options.defaultProvider, inAppVideo);
      await expectLater(admin.set('video_livekit', 'global', enabled: false), throwsA(isA<StateError>()));
    });

    test('the Read side narrows per person', () {
      final side = ReadSide.demoDefault.narrow(const ModuleAccess({'read_quran': false}));
      expect(side.quran, isFalse);
      expect(side.audio, isFalse);
      expect(side.adhkar, isTrue);
      expect(ReadSide.off.narrow(ModuleAccess.all).any, isFalse);
    });

    test('the catalogue matches the migration', () {
      final keys = <String?>{};
      for (final f in ['20261241000100_modules.sql', '20261251000200_modules_everywhere.sql', '20261252000100_recordings_off.sql']) {
        final sql = File('../supabase/migrations/$f').readAsStringSync();
        final start = sql.indexOf('insert into public.modules');
        final seed = sql.substring(start, sql.indexOf('on conflict (key) do nothing', start));
        keys.addAll(RegExp(r"^\s*\('([a-z_]+)',", multiLine: true).allMatches(seed).map((m) => m.group(1)));
      }
      expect(keys, moduleCatalog.map((m) => m.key).toSet());
      expect(moduleCatalog.where((m) => m.locked).map((m) => m.key).toSet(), {'sign_in', 'account_privacy', 'safeguarding', 'billing_records'});
      expect(moduleCatalog.firstWhere((m) => m.key == 'qa_library').roles, contains('scholar'));
    });
  });
}
