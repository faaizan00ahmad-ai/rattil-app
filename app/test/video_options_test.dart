import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:rattil/app.dart';
import 'package:rattil/core/clock.dart';
import 'package:rattil/core/formats.dart';
import 'package:rattil/data/class_item.dart';
import 'package:rattil/data/class_link_repository.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/data/oversight_repository.dart';
import 'package:rattil/data/reports_repository.dart';
import 'package:rattil/data/sample_data.dart';
import 'package:rattil/data/video_repository.dart';
import 'package:rattil/features/class_room/class_room_screen.dart';
import 'package:rattil/features/learner/learner_tabs.dart';
import 'package:rattil/features/qc/start_class_sheet.dart';
import 'package:rattil/shared/join_class.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import 'shell_helpers.dart' as shell;

/// Records the links the app opens instead of opening a browser.
class _FakeLauncher extends Fake with MockPlatformInterfaceMixin implements UrlLauncherPlatform {
  final opened = <String>[];

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> canLaunch(String url) async => true;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    opened.add(url);
    return true;
  }

  @override
  Future<bool> supportsMode(PreferredLaunchMode mode) async => true;

  @override
  Future<bool> supportsCloseForMode(PreferredLaunchMode mode) async => false;
}

/// B-067: Google Meet and in-app video, each switched by the Admin. Runs on
/// a 360 x 780 phone; today's demo classes are built around the current
/// time, and the sheets are opened directly, so the time of day does not
/// matter.
void main() {
  late _FakeLauncher launcher;
  setUp(() {
    launcher = _FakeLauncher();
    UrlLauncherPlatform.instance = launcher;
    StartClassSheet.isOpen = false;
  });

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

  Future<void> signIn(WidgetTester tester, String entry, String role) async {
    await shell.tapWelcome(tester, entry);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue as $role'));
    await tester.pumpAndSettle();
    await shell.enterClasses(tester);
  }

  Future<void> signOut(WidgetTester tester) async {
    // Back from a settings group page (B-170) to the tabs.
    while (find.byTooltip('Profile').hitTestable().evaluate().isEmpty && find.byType(BackButton).evaluate().isNotEmpty) {
      await tester.pageBack();
      await tester.pumpAndSettle();
    }
    // A message left from the last step would cover the next screen's buttons.
    ScaffoldMessenger.of(tester.element(find.byTooltip('Profile'))).removeCurrentSnackBar();
    await tester.pumpAndSettle();
    await shell.signOut(tester);
    await tester.pumpAndSettle();
  }

  Future<void> adminSettings(WidgetTester tester) async {
    await signIn(tester, 'Admin', 'Admin');
    await shell.tapProfileItem(tester, 'Settings'); // B-104: Settings is in the profile menu
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('settings-classes'))); // B-170: settings in groups
    await tester.pumpAndSettle();
  }

  Future<void> openStartSheet(WidgetTester tester) async {
    unawaited(StartClassSheet.open(tester.element(find.byType(NavigationBar)), SampleData.todayClasses().first));
    await tester.pumpAndSettle();
    expect(find.textContaining('Aisha · '), findsOneWidget);
  }

  Future<void> closeSheet(WidgetTester tester) async {
    Navigator.of(tester.element(find.textContaining('Aisha · '))).pop();
    await tester.pumpAndSettle();
  }

  testWidgets('the Admin\'s switches decide what the QC Start sheet offers', (tester) async {
    await start(tester);

    // Google Meet only (as a new server starts).
    await adminSettings(tester);
    expect(find.text('Every class runs on Google Meet.'), findsOneWidget);
    expect(find.text('Default for new classes'), findsNothing);
    expect(find.text('Check in-app video'), findsNothing);
    await signOut(tester);
    await signIn(tester, 'Staff', 'QC');
    expect(find.text('Meet links'), findsOneWidget);
    await openStartSheet(tester);
    expect(find.text('Meet app'), findsOneWidget);
    expect(find.text('Start on Google Meet'), findsNothing);
    expect(find.text('Start in-app video'), findsNothing);
    expect(find.text('Start in-app video instead'), findsNothing);
    expect(tester.takeException(), isNull);
    await closeSheet(tester);
    await signOut(tester);

    // Both on: the QC picks.
    await adminSettings(tester);
    await tester.tap(find.byKey(const Key('video-inapp-switch')));
    await tester.pumpAndSettle();
    expect(find.text('Default for new classes'), findsOneWidget);
    expect(DemoVideoStore.options.both, isTrue);
    // In-app video on: the Admin can check the server set-up.
    await tester.ensureVisible(find.text('Check in-app video'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Check in-app video'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Demo mode: the in-app room is a stand-in'), findsOneWidget);
    await signOut(tester);
    await signIn(tester, 'Staff', 'QC');
    await openStartSheet(tester);
    expect(find.text('Start on Google Meet'), findsOneWidget);
    expect(find.text('Start in-app video'), findsOneWidget);
    expect(find.text('Meet app'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Start on Google Meet'));
    await tester.pumpAndSettle();
    expect(find.text('Meet app'), findsOneWidget);
    expect(find.text('Start in-app video instead'), findsOneWidget);
    await closeSheet(tester);
    await signOut(tester);

    // In-app video only: Meet is off; the last one can't be switched off.
    await adminSettings(tester);
    await tester.tap(find.byKey(const Key('video-meet-switch')));
    await tester.pumpAndSettle();
    expect(find.text('Turn off Google Meet?'), findsOneWidget); // asks first
    await tester.tap(find.widgetWithText(FilledButton, 'Turn off'));
    await tester.pumpAndSettle();
    expect(find.text('Every class runs in the app.'), findsOneWidget);
    expect(DemoVideoStore.options.defaultProvider, inAppVideo);
    await tester.tap(find.byKey(const Key('video-inapp-switch')));
    await tester.pumpAndSettle();
    expect(find.text('Keep Google Meet or in-app video switched on.'), findsOneWidget);
    expect(DemoVideoStore.options.inAppEnabled, isTrue);
    await signOut(tester);
    await signIn(tester, 'Staff', 'QC');
    expect(find.text('Meet links'), findsNothing);
    await openStartSheet(tester);
    expect(find.text('Start in-app video'), findsOneWidget);
    expect(find.text('Start on Google Meet'), findsNothing);
    expect(find.text('Meet app'), findsNothing);
    expect(find.text('Google Meet link'), findsNothing);
    expect(tester.takeException(), isNull);
    await closeSheet(tester);
  });

  testWidgets('with both on, the learner\'s Join opens the in-app room or Google Meet, as the QC started it', (tester) async {
    DemoVideoStore.options = const VideoOptions(meetEnabled: true, inAppEnabled: true);
    final aisha = SampleData.todayClasses().first;
    await start(tester);

    // The QC starts Aisha's class in the app.
    await signIn(tester, 'Staff', 'QC');
    await openStartSheet(tester);
    await tester.tap(find.text('Start in-app video'));
    await tester.pumpAndSettle();
    expect(find.text('Class started in the app'), findsOneWidget);
    expect(find.text('Use Google Meet instead'), findsOneWidget);
    await closeSheet(tester);
    await signOut(tester);

    // The learner joins: the in-app room, and the join counts as attendance.
    await signIn(tester, 'I am a Learner', 'Learner');
    unawaited(joinClass(tester.element(find.byType(NavigationBar)), aisha));
    await tester.pumpAndSettle();
    expect(find.byType(DemoRoom), findsOneWidget);
    expect(find.textContaining('In the room: You'), findsOneWidget);
    expect(find.byTooltip('Leave class'), findsOneWidget);
    expect(launcher.opened, isEmpty);
    expect(tester.takeException(), isNull);
    final report = DemoReportsRepository.all().firstWhere((r) => r.sessionId == aisha.id);
    expect(report.studentMark, anyOf('present', 'late'));
    expect(report.joinedAt, isNotNull);
    await tester.tap(find.byTooltip('Leave class'));
    await tester.pumpAndSettle();
    expect(find.byType(DemoRoom), findsNothing);
    expect(DemoReportsRepository.all().firstWhere((r) => r.sessionId == aisha.id).leftAt, isNotNull);
    await signOut(tester);

    // The Teacher joins too and sees the learner in the room.
    await signIn(tester, 'Staff', 'Quran Teacher');
    unawaited(joinClass(tester.element(find.byType(NavigationBar)), aisha));
    await tester.pumpAndSettle();
    expect(find.textContaining('In the room: You, Aisha'), findsOneWidget);
    await tester.tap(find.byTooltip('Leave class'));
    await tester.pumpAndSettle();
    await signOut(tester);

    // The QC moves the class to Google Meet.
    await signIn(tester, 'Staff', 'QC');
    await openStartSheet(tester);
    await tester.tap(find.text('Use Google Meet instead'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'meet.google.com/abc-defg-hij');
    await tester.tap(find.text('Start class with this link'));
    await tester.pumpAndSettle();
    expect(find.text('Class started'), findsOneWidget);
    expect(find.text('Move to in-app video'), findsOneWidget);
    await closeSheet(tester);
    await signOut(tester);

    // Now the learner's Join opens Google Meet.
    await signIn(tester, 'I am a Learner', 'Learner');
    unawaited(joinClass(tester.element(find.byType(NavigationBar)), aisha));
    await tester.pumpAndSettle();
    expect(find.byType(DemoRoom), findsNothing);
    expect(launcher.opened.last, 'https://meet.google.com/abc-defg-hij');
  });

  testWidgets('in-app video only: a class that is not open yet waits', (tester) async {
    DemoVideoStore.options = const VideoOptions(meetEnabled: false, inAppEnabled: true, defaultProvider: inAppVideo);
    await start(tester);
    await signIn(tester, 'I am a Learner', 'Learner');
    // A class tomorrow or later is not open yet.
    final now = clock.now();
    final later = SampleData.classesBetween(now.add(const Duration(days: 1)), now.add(const Duration(days: 8))).first;
    unawaited(joinClass(tester.element(find.byType(NavigationBar)), later));
    await tester.pumpAndSettle();
    expect(find.textContaining('class room opens 10 minutes before the start'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.byType(DemoRoom), findsNothing);
  });

  test('the learner\'s next-class line follows how the class runs', () {
    const meet = ClassLink(provider: googleMeet, role: 'family');
    const inAppShut = ClassLink(provider: inAppVideo, role: 'family');
    const inAppOpen = ClassLink(provider: inAppVideo, role: 'family', canJoin: true);
    const inAppLive = ClassLink(provider: inAppVideo, role: 'family', canJoin: true, started: true);
    // R5-6: the same rule as Home and Today ([joinStateFor]), built around a
    // fixed instant.
    final now = DateTime(2026, 12, 22, 12);
    ClassItem c(int mins) => ClassItem(
        id: 'x$mins', studentName: 'Aisha', course: 'Noorani Qaida',
        startsAt: now.add(Duration(minutes: mins)).toUtc(), endsAt: now.add(Duration(minutes: mins + 30)).toUtc(), status: 'scheduled');
    String line(int mins, ClassLink? link, {bool isToday = true}) => nextClassStatus(c(mins), link, now, isToday: isToday);
    expect(line(20, meet), 'Starts in 20 min. Join opens 10 minutes before.');
    expect(line(-2, meet), 'Waiting for your QC to start the class.');
    expect(line(20, inAppShut), 'Starts in 20 min. Join opens 10 minutes before.');
    expect(line(20, inAppShut), isNot(contains('QC')));
    expect(line(8, inAppOpen), 'Your class room is open. Join now!');
    expect(line(25, inAppLive), 'Your class has started. Join now!');
    expect(line(90, inAppShut), 'Starts at ${localTime(now.add(const Duration(minutes: 90)))}. Join opens 10 minutes before.');
    expect(line(3000, null, isToday: false), 'Your next class');
  });

  test('the office monitor counts an in-app start as started', () {
    final start = DateTime.utc(2026, 12, 21, 16);
    MonitorClass c({String? provider, bool? started, DateTime? at, String? url}) => MonitorClass(
        sessionId: 'x', startsAt: start, endsAt: start.add(const Duration(minutes: 30)), status: 'live',
        studentName: 'Aisha', course: 'Nazra', teamId: 't', teamName: 'T',
        provider: provider, started: started, startedAt: at, meetUrl: url);
    final tenIn = start.add(const Duration(minutes: 10));
    // Started in the app, no Meet link: live, not a late start.
    expect(c(provider: inAppVideo, started: true, at: start.add(const Duration(minutes: 1))).stage(tenIn), MonitorStage.live);
    expect(c(provider: inAppVideo, started: true, at: start.add(const Duration(minutes: 8))).startDelayMinutes, 8);
    expect(c(provider: inAppVideo, started: false).stage(tenIn), MonitorStage.lateStart);
    expect(c(provider: inAppVideo, started: false).stage(start.add(const Duration(hours: 1))), MonitorStage.notStarted);
    // A Meet class still goes by its link; an old server (no flag) too.
    expect(c(provider: googleMeet, started: true, url: 'u', at: start).stage(tenIn), MonitorStage.live);
    expect(c(url: 'u').stage(tenIn), MonitorStage.live);
    expect(c().stage(tenIn), MonitorStage.lateStart);
  });

  testWidgets('demo: a class the QC starts in the app shows as started in the office monitor', (tester) async {
    DemoVideoStore.options = const VideoOptions(meetEnabled: true, inAppEnabled: true, defaultProvider: googleMeet);
    await start(tester);
    await signIn(tester, 'Staff', 'QC');
    final aisha = SampleData.todayClasses().first;
    await ProviderScope.containerOf(tester.element(find.byType(NavigationBar))).read(classLinkRepositoryProvider).startInApp(aisha.id);
    final now = clock.now().toUtc();
    final classes = await DemoOversightRepository().classes(now.subtract(const Duration(days: 1)), now.add(const Duration(days: 1)));
    final m = classes.firstWhere((c) => c.sessionId == aisha.id);
    expect(m.inApp, isTrue);
    expect(m.started, isTrue);
    expect(m.meetUrl, isNull);
    expect(m.stage(now), isNot(MonitorStage.lateStart));
  });
}
