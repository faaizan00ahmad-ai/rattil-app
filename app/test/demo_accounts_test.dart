import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:rattil/core/clock.dart';
import 'package:rattil/app.dart';
import 'package:rattil/core/demo_people.dart';
import 'package:rattil/data/class_link_repository.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/data/sample_data.dart';
import 'package:rattil/features/qc/start_class_sheet.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import 'shell_helpers.dart' as shell;

class _Launcher extends Fake with MockPlatformInterfaceMixin implements UrlLauncherPlatform {
  final opened = <(String, PreferredLaunchMode)>[];
  @override
  LinkDelegate? get linkDelegate => null;
  @override
  Future<bool> canLaunch(String url) async => true;
  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    opened.add((url, options.mode));
    return true;
  }

  @override
  Future<bool> supportsMode(PreferredLaunchMode mode) async => true;
  @override
  Future<bool> supportsCloseForMode(PreferredLaunchMode mode) async => false;
}

void main() {
  late _Launcher launcher;
  late String clipboard;

  setUp(() {
    launcher = _Launcher();
    UrlLauncherPlatform.instance = launcher;
    clipboard = '';
  });

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') return {'text': clipboard};
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(ProviderScope(overrides: [appDatabaseProvider.overrideWithValue(db)], child: const RattilApp()));
    await tester.pumpAndSettle();
  }

  Future<void> signIn(WidgetTester tester, String entry, String login, String password) async {
    await shell.tapWelcome(tester, entry);
    await tester.pumpAndSettle();
    final learner = entry == 'I am a Learner';
    await tester.enterText(find.widgetWithText(TextField, learner ? 'Username' : 'Email'), login);
    await tester.enterText(find.widgetWithText(TextField, learner ? 'PIN' : 'Password'), password);
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();
    await shell.enterClasses(tester);
  }

  Future<void> signOut(WidgetTester tester) async {
    await shell.signOut(tester);
    await tester.pumpAndSettle();
  }

  test('every person has a sign-in, and the logins are unique', () {
    expect(demoPeople, hasLength(15));
    expect({for (final p in demoPeople) p.login}, hasLength(15));
    expect(findDemoLogin(' Usman@Rattil.demo ', demoPassword)?.name, 'Usman');
    expect(findDemoLogin('usman@rattil.demo', 'wrong'), isNull);
    expect(findDemoLogin('ibrahim', demoPin)?.name, 'Ibrahim');
  });

  testWidgets('a wrong password is refused; the login screen lists the demo accounts', (tester) async {
    await open(tester);
    await shell.tapWelcome(tester, 'Staff');
    await tester.pumpAndSettle();
    expect(find.text('Usman · QC'), findsOneWidget);
    expect(find.text('Ustadh Bilal · Quran Teacher'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Email'), 'usman@rattil.demo');
    await tester.enterText(find.widgetWithText(TextField, 'Password'), 'nope');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();
    await shell.enterClasses(tester);
    expect(find.text('Wrong email or password.'), findsOneWidget);

    // Tapping an account fills in its email and password.
    await tester.tap(find.text('Usman · QC'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();
    await shell.enterClasses(tester);
    expect(find.textContaining('Ibrahim'), findsWidgets);
    expect(find.textContaining('Aisha'), findsNothing);
  });

  testWidgets('each person sees their own family and team', (tester) async {
    await open(tester);
    await signIn(tester, 'I am a Parent', 'fatima@rattil.demo', demoPassword);
    expect(find.textContaining('Ibrahim'), findsWidgets);
    expect(find.textContaining('Aisha'), findsNothing);
    await tester.tap(find.text('Account'));
    await tester.pumpAndSettle();
    expect(find.text('Zaid'), findsWidgets);
    expect(find.textContaining('Waiting for a team. We will tell you within 7 days'), findsOneWidget);
    await signOut(tester);

    await signIn(tester, 'Staff', 'bilal@rattil.demo', demoPassword);
    expect(find.textContaining('Ibrahim'), findsWidgets);
    expect(find.textContaining('Maryam'), findsNothing);
    await signOut(tester);

    await signIn(tester, 'I am a Learner', 'maryam', demoPin);
    await shell.expectHomeGreets(tester, 'Maryam'); // her own name on Home
    expect(find.textContaining('Yusuf'), findsNothing);
  });

  testWidgets('QC opens Chrome, makes a Meet, attaches the link; the learner joins it', (tester) async {
    await open(tester);
    await signIn(tester, 'Staff', 'sana@rattil.demo', demoPassword);
    await tester.tap(find.text('Meet links'));
    await tester.pumpAndSettle();
    // The test meeting sits last and starts closed (B-138).
    await tester.ensureVisible(find.text('Test meeting'));
    await tester.tap(find.text('Test meeting'));
    await tester.pumpAndSettle();

    // Chrome opens on top of Rattil at meet.google.com/new.
    await tester.tap(find.text('Chrome in app'));
    await tester.pumpAndSettle();
    expect(launcher.opened.last, ('https://meet.google.com/new', PreferredLaunchMode.inAppBrowserView));

    // In Meet the QC copies the new link and comes back: Rattil pastes it.
    clipboard = 'Join with Google Meet: https://meet.google.com/yus-ufro-omx';
    for (final state in const [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused,
        AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('https://meet.google.com/yus-ufro-omx'), findsOneWidget);

    // Test it, then keep it as Yusuf's room.
    await tester.tap(find.text('Open to test'));
    await tester.pumpAndSettle();
    expect(launcher.opened.last.$1, 'https://meet.google.com/yus-ufro-omx');
    await tester.tap(find.text('Save link'));
    await tester.pumpAndSettle();
    await tester.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), 'Yusuf room');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Yusuf room'), findsOneWidget);

    // Pick the saved link for all of Yusuf's upcoming classes.
    final now = clock.now().toUtc();
    final later = SampleData.classesBetween(now.add(const Duration(days: 1)), now.add(const Duration(days: 8)))
        .firstWhere((c) => c.studentName == 'Yusuf');
    final tile = find.textContaining('· Yusuf');
    await tester.ensureVisible(tile.last);
    await tester.pumpAndSettle();
    await tester.tap(tile.last);
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(BottomSheet), matching: find.text('Yusuf room')));
    await tester.tap(find.textContaining('Use for all'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Attach link'));
    await tester.pumpAndSettle();
    expect(DemoClassLinkRepository.linkFor(later.id), 'https://meet.google.com/yus-ufro-omx');
    // A class on a later day: the family does not see it yet.
    expect((await DemoClassLinkRepository('family').info(later.id)).meetUrl, isNull);

    // Today's class: Start class offers the saved link.
    await tester.pageBack();
    await tester.pumpAndSettle();
    final today = SampleData.todayClasses().firstWhere((c) => c.studentName == 'Yusuf');
    // ("Use for all" covers today's class too while it has not ended.)
    await DemoClassLinkRepository('qc').clearLink(today.id);
    unawaited(StartClassSheet.open(tester.element(find.byType(NavigationBar)), today));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Use saved link: Yusuf room'));
    await tester.pumpAndSettle();
    expect(DemoClassLinkRepository.linkFor(today.id), 'https://meet.google.com/yus-ufro-omx');
    expect(find.text('Class started'), findsOneWidget);
    Navigator.of(tester.element(find.text('Class started'))).pop();
    await tester.pumpAndSettle();
    await signOut(tester);

    // Yusuf signs in with his username and PIN and joins the same meeting.
    await signIn(tester, 'I am a Learner', 'yusuf', demoPin);
    expect(find.textContaining('Yusuf'), findsWidgets);
    await tester.tap(find.text('Join class').first);
    await tester.pumpAndSettle();
    expect(launcher.opened.last.$1, 'https://meet.google.com/yus-ufro-omx');
  });
}
