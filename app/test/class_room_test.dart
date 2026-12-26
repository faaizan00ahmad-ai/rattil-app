import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:rattil/core/clock.dart';
import 'package:rattil/app.dart';
import 'package:rattil/data/class_item.dart';
import 'package:rattil/data/class_link_repository.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/data/sample_data.dart';
import 'package:rattil/features/qc/start_class_sheet.dart';
import 'package:rattil/features/teacher/teacher_today_screen.dart';
import 'package:rattil/shared/join_class.dart';
import 'package:rattil/features/class_room/class_room_screen.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import 'shell_helpers.dart' as shell;

/// Records the links the app opens instead of opening a browser.
class FakeLauncher extends Fake with MockPlatformInterfaceMixin implements UrlLauncherPlatform {
  final opened = <(String, PreferredLaunchMode)>[];

  /// Ways this "phone" cannot open, to test the fallbacks.
  final refused = <PreferredLaunchMode>{};

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> canLaunch(String url) async => true;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    if (refused.contains(options.mode)) return false;
    opened.add((url, options.mode));
    return true;
  }

  @override
  Future<bool> supportsMode(PreferredLaunchMode mode) async => true;

  @override
  Future<bool> supportsCloseForMode(PreferredLaunchMode mode) async => false;
}

void main() {
  late FakeLauncher launcher;
  setUp(() {
    launcher = FakeLauncher();
    UrlLauncherPlatform.instance = launcher;
    DemoClassLinkRepository.resetForTests();
  });

  Future<void> start(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(ProviderScope(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
      child: const RattilApp(),
    ));
  }

  Future<void> signIn(WidgetTester tester, String entry, String role) async {
    await shell.tapWelcome(tester, entry);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue as $role'));
    await tester.pumpAndSettle();
    await shell.enterClasses(tester);
  }

  Future<void> signOut(WidgetTester tester) async {
    await shell.signOut(tester);
    await tester.pumpAndSettle();
  }

  testWidgets('Google Meet: wait, QC starts the class, then everyone joins the link', (tester) async {
    await start(tester);

    // Parent before the QC starts the class (R5-6): Join is disabled and
    // says why; reached another way, the dialog says it has not started.
    await signIn(tester, 'I am a Parent', 'Parent');
    expect(find.text('Waiting for the QC'), findsWidgets);
    expect(find.text('Opens when the QC starts the class.'), findsWidgets);
    unawaited(joinClass(tester.element(find.byType(NavigationBar)), SampleData.todayClasses().first));
    await tester.pumpAndSettle();
    expect(find.text('Not started yet'), findsOneWidget);
    expect(find.textContaining('class starts soon'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await signOut(tester);

    // QC opens the Google Meet app, or Chrome on top of Rattil, then pastes
    // the link.
    await signIn(tester, 'Staff', 'QC');
    // Today's buttons depend on the time of day, so open the Start class
    // sheet for Aisha's class (the learner's) the way the Today card does.
    unawaited(StartClassSheet.open(tester.element(find.byType(NavigationBar)), SampleData.todayClasses().first));
    await tester.pumpAndSettle();
    expect(find.textContaining('Aisha · '), findsOneWidget);
    await tester.tap(find.text('Meet app'));
    await tester.pumpAndSettle();
    // Not an Android phone here, so no Meet app to start by package: Meet
    // opens in Chrome on top of Rattil to make the meeting.
    expect(launcher.opened.single, ('https://meet.google.com/new', PreferredLaunchMode.inAppBrowserView));
    expect(find.textContaining('Waiting for your link'), findsOneWidget);
    await tester.tap(find.text('Chrome'));
    await tester.pumpAndSettle();
    expect(launcher.opened.last, ('https://meet.google.com/new', PreferredLaunchMode.inAppBrowserView));

    await tester.enterText(find.byType(TextField), 'not a link');
    await tester.tap(find.text('Start class with this link'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Paste a Google Meet link'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'meet.google.com/abc-defg-hij');
    await tester.tap(find.text('Start class with this link'));
    await tester.pumpAndSettle();
    expect(find.text('Class started'), findsOneWidget);
    expect(find.text('https://meet.google.com/abc-defg-hij'), findsWidgets);
    Navigator.of(tester.element(find.text('Class started'))).pop();
    await tester.pumpAndSettle();
    await signOut(tester);

    // Learner (Aisha, the first class) and parent now join the meeting.
    await signIn(tester, 'I am a Learner', 'Learner');
    await tester.tap(find.text('Join class'));
    await tester.pumpAndSettle();
    expect(launcher.opened.last, ('https://meet.google.com/abc-defg-hij', PreferredLaunchMode.externalApplication));
    await signOut(tester);

    // The Teacher accepts, then joins Aisha's class (if it is still on; else
    // through the same Join class as the card).
    await signIn(tester, 'Staff', 'Quran Teacher');
    if (find.byKey(const ValueKey('accept-all')).evaluate().isNotEmpty) {
      await tester.tap(find.byKey(const ValueKey('accept-all')));
      await tester.pumpAndSettle();
    }
    final aishaJoin = find.descendant(of: find.widgetWithText(TeacherClassCard, 'Aisha'), matching: find.text('Join class'));
    if (aishaJoin.evaluate().isNotEmpty) {
      await tester.tap(aishaJoin);
    } else {
      unawaited(joinClass(tester.element(find.byType(NavigationBar)), SampleData.todayClasses().first));
    }
    await tester.pumpAndSettle();
    expect(launcher.opened.last.$1, 'https://meet.google.com/abc-defg-hij');
    expect(launcher.opened.length, 4);
  });

  testWidgets('in-app video room (when Settings choose In-app video)', (tester) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final now = clock.now();
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => ClassRoomScreen.open(
                context,
                ClassItem(id: 'x', studentName: 'Aisha', course: 'Noorani Qaida', startsAt: now, endsAt: now, status: 'scheduled')),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.textContaining('video connects in the live app'), findsOneWidget);
    await tester.tap(find.byTooltip('Mute'));
    await tester.pump();
    expect(find.byTooltip('Unmute'), findsOneWidget);
    await tester.tap(find.byTooltip('Leave class'));
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
  });
}
