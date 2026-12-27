import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/core/demo_people.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/data/reader_repository.dart';
import 'package:rattil/features/reader/quran_audio.dart';
import 'package:rattil/features/reader/tasbeeh_screen.dart';
import 'shell_helpers.dart';

/// Plays nothing; records the addresses and lets the test finish an ayah.
class FakePlayer implements AyahAudioPlayer {
  final urls = <String>[];
  final _done = StreamController<void>.broadcast();
  bool paused = false;

  void finishAyah() => _done.add(null);

  @override
  Stream<void> get completed => _done.stream;
  @override
  Stream<bool> get playingChanged => const Stream<bool>.empty();
  @override
  Future<void> play(String url) async {
    urls.add(url);
    paused = false;
  }

  @override
  Future<void> pause() async => paused = true;
  @override
  Future<void> resume() async => paused = false;
  @override
  Future<void> stop() async {}
  @override
  Future<void> dispose() async => _done.close();
}

void main() {
  late FakePlayer player;
  setUp(() => player = FakePlayer());

  Future<void> open(WidgetTester tester, {Size size = const Size(360, 780)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        ayahAudioPlayerFactoryProvider.overrideWithValue(() => player),
        // A fixed day: the tasbeeh history does not depend on the clock.
        tasbeehClockProvider.overrideWithValue(() => DateTime(2027, 3, 1, 12)),
      ],
      child: const RattilApp(),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> signInReader(WidgetTester tester) async {
    await openReaderSignIn(tester);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Email'), 'reader@rattil.demo');
    await tester.enterText(find.widgetWithText(TextField, 'Password'), demoPassword);
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();
  }

  Finder tab(String label) => find.descendant(of: find.byType(NavigationBar), matching: find.text(label));

  testWidgets('sign up free, open Al-Faatiha, bookmark it, and continue after reopening', (tester) async {
    await open(tester);
    await openReaderSignIn(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text('New here? Create a free reading account'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Your name'), 'Hamza');
    await tester.tap(find.text('Create free account'));
    await tester.pumpAndSettle();

    // Home: Quran, Dhikr and Join classes, one tap each.
    for (final t in ['Home', 'Quran', 'Dhikr', 'Classes']) {
      expect(tab(t), findsOneWidget);
    }
    expect(find.text('Join classes'), findsOneWidget);
    expect(find.text('Start reading'), findsOneWidget);
    expect(find.byTooltip('Notifications'), findsOneWidget); // scholar answers arrive here (B-071)
    await enterSpace(tester, 'quran');
    // R6-2: no Listen tab; listening is on the Quran page.
    expect(tab('Listen'), findsNothing);
    for (final t in ['Read', 'Saved', 'Search']) {
      expect(tab(t), findsOneWidget);
    }
    expect(find.text('Al-Faatiha · The Opening'), findsOneWidget);
    expect(find.text('7 ayahs · Makki'), findsOneWidget);

    await tester.tap(find.text('Al-Faatiha · The Opening'));
    await tester.pumpAndSettle();
    expect(find.text('1. Al-Faatiha'), findsOneWidget);
    expect(find.text('1:1'), findsOneWidget);
    await tester.tap(find.byTooltip('Bookmark').first);
    await tester.pumpAndSettle();
    expect(find.text('Bookmarked 1:1.'), findsOneWidget);
    expect(find.byTooltip('Remove bookmark'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Continue reading'), findsOneWidget);
    expect(find.text('Al-Faatiha 1:1'), findsOneWidget);
    await tester.tap(tab('Saved'));
    await tester.pumpAndSettle();
    expect(find.text('Al-Faatiha 1:1'), findsOneWidget);
    await tester.tap(tab('Read'));
    await tester.pumpAndSettle();

    // Close the app and open it again: the place and bookmark are still there.
    await tester.pumpWidget(const SizedBox());
    await open(tester);
    await signInReader(tester);
    expect(find.text('Al-Faatiha · Ayah 1'), findsOneWidget); // the Quran tile on Home
    await enterSpace(tester, 'quran');
    expect(find.text('Continue reading'), findsOneWidget);
    await tester.tap(find.text('Continue reading'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Remove bookmark'), findsOneWidget);
  });

  testWidgets('B-072: a reader deletes the account; bookmarks and place go with it', (tester) async {
    await open(tester);
    await signInReader(tester);
    await enterSpace(tester, 'quran');
    await tester.tap(find.text('Al-Faatiha · The Opening'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Bookmark').first);
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Continue reading'), findsOneWidget);

    await goHome(tester);
    await tapProfileItem(tester, 'Account');
    await tester.scrollUntilVisible(find.text('Delete my account'), 200);
    expect(tester.takeException(), isNull); // fits 360 x 780
    await tester.tap(find.text('Delete my account'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'delete');
    await tester.pump();
    // B-311: the red confirm stays off until DELETE is typed in capitals.
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Delete my account')).onPressed, isNull);
    expect(find.text('Type DELETE in capital letters.'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'DELETE');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete my account'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('free-side')), findsOneWidget); // back at the start
    expect(find.text('Your account has been deleted.'), findsOneWidget);
    ScaffoldMessenger.of(tester.element(find.byKey(const ValueKey('free-side')))).removeCurrentSnackBar();
    await tester.pumpAndSettle();

    // Signing in again (the demo account still exists) shows nothing kept.
    await signInReader(tester);
    expect(find.text('Start reading'), findsOneWidget);
    await enterSpace(tester, 'quran');
    expect(find.text('Continue reading'), findsNothing);
    await goHome(tester);
    await tapProfileItem(tester, 'Account');
    await tester.tap(find.text('Bookmarks'));
    await tester.pumpAndSettle();
    expect(find.text('Al-Faatiha 1:1'), findsNothing);
  });

  testWidgets('a reader finds a surah, opens a juz, and reads About the text', (tester) async {
    await open(tester);
    await signInReader(tester);
    await enterSpace(tester, 'quran');
    await tester.enterText(find.byType(TextField), 'kahf');
    await tester.pumpAndSettle();
    expect(find.text('Al-Kahf · The Cave'), findsOneWidget);
    expect(find.text('Al-Faatiha · The Opening'), findsNothing);

    await tester.tap(find.text('Juz'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Juz 2'));
    await tester.pumpAndSettle();
    expect(find.text('2. Al-Baqara'), findsOneWidget);
    expect(find.text('2:142'), findsOneWidget);
    expect(find.textContaining('Showing from ayah 142'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Surahs'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('About the text'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Tanzil Quran Text (Uthmani, version 1.1)'), findsOneWidget);
    expect(find.textContaining('CHANGING IT IS NOT ALLOWED'), findsOneWidget);
    expect(find.text('tanzil.net'), findsOneWidget);
  });

  testWidgets('Adhkar: the counter counts to the target; the library has its categories', (tester) async {
    await open(tester);
    await signInReader(tester);
    await enterSpace(tester, 'dhikr');
    await tester.tap(tab('Adhkar'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('random-dhikr')), findsOneWidget);
    await tester.scrollUntilVisible(find.byKey(const ValueKey('library-books')), 200, scrollable: find.byType(Scrollable).first);
    expect(find.byKey(const ValueKey('library-after_prayer')), findsOneWidget);
    await tester.scrollUntilVisible(find.byKey(const ValueKey('adhkar-morning')), -200, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Morning'));
    await tester.pumpAndSettle();
    expect(find.text('Morning adhkar'), findsOneWidget);
    // The third morning dhikr is said three times.
    final card = find.byKey(const ValueKey('dhikr-morning-2'));
    await tester.scrollUntilVisible(card, 300, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    for (var i = 0; i < 3; i++) {
      final button = find.descendant(of: card, matching: find.text('$i / 3'));
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
    }
    expect(find.descendant(of: card, matching: find.text('Done')), findsOneWidget);
    expect(find.descendant(of: card, matching: find.text('Again')), findsOneWidget);
  });

  testWidgets('listen: plays from an ayah, highlights it, moves on, repeats, pauses', (tester) async {
    await open(tester);
    await signInReader(tester);
    await enterSpace(tester, 'quran');
    await tester.enterText(find.byType(TextField), '112');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Al-Ikhlaas · Sincerity'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Listen'));
    await tester.pumpAndSettle();
    expect(player.urls.last, 'https://everyayah.com/data/Alafasy_128kbps/112001.mp3');
    expect(find.textContaining('Ayah 112:1'), findsOneWidget);
    expect(find.byIcon(Icons.volume_up), findsOneWidget); // the playing ayah is highlighted

    player.finishAyah();
    await tester.pumpAndSettle();
    expect(player.urls.last, endsWith('112002.mp3'));

    // Repeat each ayah 3 times (memorising).
    await tester.tap(find.byTooltip('Repeat each ayah'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Repeat 3 times'));
    await tester.pumpAndSettle();
    player.finishAyah();
    await tester.pumpAndSettle();
    expect(player.urls.last, endsWith('112002.mp3'));
    expect(find.textContaining('play 2 of 3'), findsOneWidget);

    await tester.tap(find.byTooltip('Next ayah'));
    await tester.pumpAndSettle();
    expect(player.urls.last, endsWith('112003.mp3'));
    await tester.tap(find.byTooltip('Previous ayah'));
    await tester.pumpAndSettle();
    expect(player.urls.last, endsWith('112002.mp3'));

    // Another reciter.
    await tester.tap(find.byTooltip('Reciter'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mahmoud Khalil Al-Husary'));
    await tester.pumpAndSettle();
    expect(player.urls.last, 'https://everyayah.com/data/Husary_128kbps/112002.mp3');

    await tester.tap(find.byTooltip('Pause'));
    await tester.pumpAndSettle();
    expect(player.paused, isTrue);
    await tester.tap(find.byTooltip('Stop'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.volume_up), findsNothing);
  });

  testWidgets('tasbeeh: Tasbeeh Fatimah and today\'s total', (tester) async {
    await open(tester);
    await signInReader(tester);
    await enterSpace(tester, 'dhikr');
    await tester.tap(tab('Tasbeeh'));
    await tester.pumpAndSettle();
    Finder label(String t) => find.byWidgetPredicate((w) => w is Text && w.key == const ValueKey('tasbeeh-label') && w.data == t);
    expect(label('SubhanAllah'), findsOneWidget);
    expect(find.text('of 33'), findsOneWidget);
    // Customize: Tasbeeh Fatimah moves on by itself after 33.
    await tester.tap(find.byKey(const ValueKey('tasbeeh-customize')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('customize-fatimah')));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    for (var i = 0; i < 33; i++) {
      await tester.tap(find.byKey(const ValueKey('tasbeeh-count')));
    }
    await tester.pumpAndSettle();
    expect(label('Alhamdulillah'), findsOneWidget);
    expect(find.text('Tasbeeh Fatimah · Step 2 of 3'), findsOneWidget);
    expect(find.text('Today 33'), findsOneWidget);

    // Their own pick with a target of 100.
    await tester.ensureVisible(find.byKey(const ValueKey('phrase-astaghfirullah')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('phrase-astaghfirullah')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('tasbeeh-customize')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('target-100')));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.text('of 100'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('tasbeeh-count')));
    await tester.pumpAndSettle();
    // With the meaning under the phrase, the totals may sit below the fold.
    await tester.scrollUntilVisible(find.textContaining('Today '), 150,
        scrollable: find.ancestor(of: find.byKey(const ValueKey('tasbeeh-count')), matching: find.byType(Scrollable)).first);
    expect(find.text('Today 34'), findsOneWidget);
  });

  testWidgets('Learn with a teacher: enrol myself, become a parent, keep bookmarks', (tester) async {
    await open(tester);
    await signInReader(tester);
    await DemoReaderRepository('demo-reader').setBookmark(const AyahRef(2, 255), true);
    await enterClasses(tester); // "Join classes"
    await tester.tap(tab('Learn'));
    await tester.pumpAndSettle();
    expect(find.text('Monthly prices'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Enroll myself (adult)'), 200, scrollable: find.byType(Scrollable).last);
    await tester.tap(find.text('Enroll myself (adult)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Step 1 of 3'), findsOneWidget);
    expect(await DemoReaderRepository('demo-reader').bookmarks(), [const AyahRef(2, 255)]);
  });

  testWidgets('parents reach Quran, Adhkar and Tasbeeh from Home', (tester) async {
    await open(tester);
    await tester.tap(find.text('I am a Parent'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue as Parent'));
    await tester.pumpAndSettle();
    await enterSpace(tester, 'quran');
    expect(find.text('Al-Faatiha · The Opening'), findsOneWidget);
    await goHome(tester);
    await enterSpace(tester, 'dhikr');
    await tester.tap(tab('Tasbeeh'));
    await tester.pumpAndSettle();
    expect(find.byWidgetPredicate((w) => w is Text && w.key == const ValueKey('tasbeeh-label') && w.data == 'SubhanAllah'), findsOneWidget);
  });

  testWidgets('Admin turns listening off; review cleared turns reading off', (tester) async {
    await open(tester, size: const Size(1200, 3000));
    await tapWelcome(tester, 'Admin');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue as Admin'));
    await tester.pumpAndSettle();
    await tapProfileItem(tester, 'Settings'); // B-104: Settings is in the profile menu
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('settings-quran'))); // B-170: settings in groups
    await tester.pumpAndSettle();
    expect(find.text('Text reviewed by'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('switch-quran_audio_enabled')));
    await tester.pumpAndSettle();
    expect((await DemoReaderRepository('x').readSide()).audio, isFalse);

    await DemoReaderRepository('x').setContentReview('');
    final side = await DemoReaderRepository('x').readSide();
    expect(side.quran, isFalse);
    expect(side.adhkar, isFalse);
    expect(side.tasbeeh, isTrue);
    await expectLater(DemoReaderRepository('x').setSwitch('read_quran_enabled', true), throwsStateError);
  });
}
