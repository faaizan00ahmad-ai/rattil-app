import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:rattil/app.dart';
import 'package:rattil/core/clock.dart';
import 'package:rattil/core/demo_people.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/data/scholars_repository.dart';
import 'package:rattil/data/video_repository.dart';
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

/// B-071: Ask a scholar and Book a call with a scholar, on a 360 x 780
/// phone. Free times are always at least an hour ahead, so the booked call
/// is moved to "5 minutes from now" before joining: nothing depends on the
/// time of day.
void main() {
  late _FakeLauncher launcher;
  setUp(() {
    launcher = _FakeLauncher();
    UrlLauncherPlatform.instance = launcher;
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

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  Future<void> signInReader(WidgetTester tester) async {
    await tester.tap(find.text('Read Quran free'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Email'), 'reader@rattil.demo');
    await tester.enterText(find.widgetWithText(TextField, 'Password'), demoPassword);
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();
  }

  Future<void> signInScholar(WidgetTester tester) async {
    await tester.tap(find.text('Staff'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue as Scholar'));
    await tester.pumpAndSettle();
    expect(find.text('Rattil Scholar'), findsOneWidget);
  }

  Future<void> signOut(WidgetTester tester) async {
    // Close any pages on top of the home screen first.
    final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
    nav.popUntil((r) => r.isFirst);
    await tester.pumpAndSettle();
    ScaffoldMessenger.of(tester.element(find.byTooltip('Profile'))).removeCurrentSnackBar();
    await tester.pumpAndSettle();
    await shell.signOut(tester);
    await tester.pumpAndSettle();
  }

  Finder navTab(String label) => find.descendant(of: find.byType(NavigationBar), matching: find.text(label));
  Finder topTab(String label) => find.descendant(of: find.byType(TabBar), matching: find.text(label));

  Future<void> openScholars(WidgetTester tester, {String? tab}) async {
    await tester.tap(find.byTooltip('Scholars'));
    await tester.pumpAndSettle();
    if (tab != null) {
      await tester.tap(topTab(tab));
      await tester.pumpAndSettle();
    }
  }

  testWidgets('a reader asks, the scholar answers, and the reader is told and reads it', (tester) async {
    const question = 'Is it better to read a little Quran every day or a lot once a week?';
    await start(tester);
    await signInReader(tester);
    await openScholars(tester);
    expect(topTab('Questions'), findsOneWidget);
    expect(topTab('Calls'), findsOneWidget);
    expect(topTab('Library'), findsOneWidget);

    await tapText(tester, 'Ask a question');
    await tester.enterText(find.byKey(const ValueKey('question-body')), question);
    await tester.pumpAndSettle();
    // A reader must say they are 18 or over.
    final send = find.widgetWithText(FilledButton, 'Send question');
    await tester.scrollUntilVisible(send, 200, scrollable: find.byType(Scrollable).first);
    expect(tester.widget<FilledButton>(send).onPressed, isNull);
    await tapText(tester, 'I am 18 or over');
    await tapText(tester, 'Send question');
    expect(find.text(question), findsOneWidget);
    expect(find.text('Waiting for a scholar'), findsOneWidget);
    await signOut(tester);

    await signInScholar(tester);
    expect(find.text(question), findsOneWidget);
    expect(find.textContaining('Hamza'), findsWidgets);
    await tapText(tester, 'Take this question');
    expect(find.text('The question is yours to answer.'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Answer'), -200, scrollable: find.byType(Scrollable).first);
    await tapText(tester, 'Answer');
    await tester.enterText(find.widgetWithText(TextField, 'Answer'), 'A little every day is better.');
    await tapText(tester, 'Send answer');
    expect(find.text('Answer sent. The asker has been told.'), findsOneWidget);
    await signOut(tester);

    await signInReader(tester);
    await tester.tap(find.byTooltip('Notifications'));
    await tester.pumpAndSettle();
    expect(find.text('Your question has an answer'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await openScholars(tester);
    expect(find.text('A little every day is better.'), findsOneWidget);
    expect(find.text(answerDisclaimer), findsOneWidget);
    expect(find.text('Answered'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // The library has the approved demo answers.
    await tester.tap(topTab('Library'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Noorani Qaida'), findsOneWidget);
  });

  /// Moves the reader's booked call to start in 5 minutes.
  void moveCallToSoon() {
    final now = clock.now().toUtc();
    final (c, booker) = DemoScholarStore.calls.single;
    DemoScholarStore.calls[0] = (
      ScholarCall(
        id: c.id,
        scholarId: c.scholarId,
        scholarName: c.scholarName,
        bookerName: c.bookerName,
        startsAt: now.add(const Duration(minutes: 5)),
        endsAt: now.add(const Duration(minutes: 35)),
        topic: c.topic,
      ),
      booker,
    );
  }

  Future<void> bookACall(WidgetTester tester) async {
    await signInReader(tester);
    await openScholars(tester, tab: 'Calls');
    await tapText(tester, 'Book a call');
    await tapText(tester, 'Shaykh Hamza');
    expect(find.textContaining('Times are in your time zone'), findsOneWidget);
    await tester.tap(find.byType(ActionChip).first);
    await tester.pumpAndSettle();
    expect(find.textContaining('not recorded'), findsWidgets);
    await tapText(tester, 'I am 18 or over');
    await tapText(tester, 'Book this call');
    expect(find.textContaining('Booked:'), findsOneWidget);
    expect(DemoScholarStore.calls, hasLength(1));
    await signOut(tester);
  }

  testWidgets('a reader books a call; the scholar adds a Meet link and both join', (tester) async {
    await start(tester);
    await bookACall(tester);
    moveCallToSoon();

    await signInScholar(tester);
    await tester.tap(navTab('Calls'));
    await tester.pumpAndSettle();
    expect(find.text('With Hamza'), findsOneWidget);
    expect(find.text('Start in the app'), findsNothing); // in-app video is off
    // B-235: no link yet is flagged, with Add link as the main action.
    expect(find.text('No Meet link yet'), findsOneWidget);
    await tapText(tester, 'Add link');
    expect(find.text('Google Meet link'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('call-meet-link')), 'Join here: meet.google.com/abc-defg-hij');
    await tapText(tester, 'Save link');
    expect(find.textContaining('Meet link saved'), findsOneWidget);
    expect(find.text('No Meet link yet'), findsNothing);
    expect(find.text('Change Meet link'), findsOneWidget);
    await signOut(tester);

    await signInReader(tester);
    await openScholars(tester, tab: 'Calls');
    expect(find.text('With Shaykh Hamza'), findsOneWidget);
    await tapText(tester, 'Join call');
    expect(launcher.opened, ['https://meet.google.com/abc-defg-hij']);
  });

  testWidgets('with in-app video on, the scholar starts the call in the app and the reader joins it', (tester) async {
    DemoVideoStore.options = const VideoOptions(meetEnabled: true, inAppEnabled: true, defaultProvider: googleMeet);
    await start(tester);
    await bookACall(tester);
    moveCallToSoon();

    await signInScholar(tester);
    await tester.tap(navTab('Calls'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Start in the app');
    expect(find.text('Call with Hamza'), findsOneWidget);
    expect(find.textContaining('This call is not recorded.'), findsOneWidget);
    await signOut(tester);

    await signInReader(tester);
    await tester.tap(find.byTooltip('Notifications'));
    await tester.pumpAndSettle();
    expect(find.text('Your call has started'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await openScholars(tester, tab: 'Calls');
    expect(find.textContaining('In the app · started'), findsOneWidget);
    await tapText(tester, 'Join call');
    expect(find.text('Call with Shaykh Hamza'), findsOneWidget);
    expect(launcher.opened, isEmpty);
  });

  testWidgets('with Meet only, a parent books for a learner only when present', (tester) async {
    await start(tester);
    await tester.tap(find.text('I am a Parent'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue as Parent'));
    await tester.pumpAndSettle();
    await shell.enterClasses(tester);
    await tester.tap(navTab('Account'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Ask a scholar, book a call, or read answers'), 200);
    await tapText(tester, 'Ask a scholar, book a call, or read answers');
    await tester.tap(topTab('Calls'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Book a call');
    await tapText(tester, 'Shaykh Hamza');
    await tester.tap(find.byType(ActionChip).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Me').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Aisha').last);
    await tester.pumpAndSettle();
    final book = find.widgetWithText(FilledButton, 'Book this call');
    await tester.ensureVisible(book);
    expect(tester.widget<FilledButton>(book).onPressed, isNull);
    await tapText(tester, 'I will be present for the whole call');
    await tapText(tester, 'Book this call');
    expect(find.textContaining('Booked:'), findsOneWidget);
    expect(DemoScholarStore.calls.single.$1.studentName, 'Aisha');
    expect(DemoScholarStore.calls.single.$1.parentPresent, isTrue);
  });
}
