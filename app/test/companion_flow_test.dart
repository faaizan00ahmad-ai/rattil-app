import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/data/companion/companion_prefs.dart';
import 'package:rattil/data/companion/companion_repository.dart';
import 'package:rattil/data/companion/places.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/features/companion/admin_companion_card.dart';
import 'package:rattil/data/companion/prayer_location.dart';
import 'package:rattil/features/companion/qibla_screen.dart';
import 'package:rattil/features/reader/quran_audio.dart';
import 'package:rattil/features/reader/tasbeeh_screen.dart';

import 'shell_helpers.dart';

/// Plays nothing; records the addresses and lets the test finish an ayah.
class _FakePlayer implements AyahAudioPlayer {
  final urls = <String>[];
  final _done = StreamController<void>.broadcast();
  void finishAyah() => _done.add(null);

  @override
  Stream<void> get completed => _done.stream;
  @override
  Stream<bool> get playingChanged => const Stream<bool>.empty();
  @override
  Future<void> play(String url) async => urls.add(url);
  @override
  Future<void> pause() async {}
  @override
  Future<void> resume() async {}
  @override
  Future<void> stop() async {}
  @override
  Future<void> dispose() async => _done.close();
}

void main() {
  late _FakePlayer player;
  setUp(() => player = _FakePlayer());

  /// The app at 360 x 780 with no compass, no GPS and a fake audio player.
  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        ayahAudioPlayerFactoryProvider.overrideWithValue(() => player),
        tasbeehClockProvider.overrideWithValue(() => DateTime(2027, 3, 1, 12)),
        compassHeadingProvider.overrideWith((ref, at) => Stream.value(null)),
        locateProvider.overrideWithValue(() async => LocateResult.found(cities.firstWhere((c) => c.name == 'Karachi'))),
      ],
      child: const RattilApp(),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> explore(WidgetTester tester) async {
    await openGuestCompanion(tester);
    expect(find.text('Explore Islam'), findsOneWidget);
  }

  Future<void> section(WidgetTester tester, String label) async {
    final tile = find.byKey(ValueKey('companion-$label'));
    await tester.scrollUntilVisible(tile, 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(tile);
    await tester.pumpAndSettle();
  }

  testWidgets('a guest explores every section without an account', (tester) async {
    await open(tester);
    await explore(tester);
    expect(find.byKey(const ValueKey('today-hijri')), findsOneWidget);
    expect(find.byKey(const ValueKey('today-next-prayer')), findsOneWidget);
    for (final s in ['Quran', 'Search', 'Pages', 'Prayer times', 'Qibla', 'Hijri calendar', 'Adhkar', 'Tasbeeh']) {
      expect(find.byKey(ValueKey('companion-$s')), findsOneWidget, reason: s);
    }
    // R6-2: listening is on the Quran page; no Listen tile.
    expect(find.byKey(const ValueKey('companion-Listen')), findsNothing);

    // Prayer times: next prayer, six rows, settings, change to Karachi by GPS.
    await section(tester, 'Prayer times');
    expect(find.byKey(const ValueKey('next-prayer')), findsOneWidget);
    expect(find.byKey(const ValueKey('next-countdown')), findsOneWidget);
    for (final p in ['fajr', 'sunrise', 'dhuhr', 'asr', 'maghrib', 'isha']) {
      await tester.scrollUntilVisible(find.byKey(ValueKey('prayer-$p')), 100, scrollable: find.byType(Scrollable).first);
      expect(find.byKey(ValueKey('prayer-$p')), findsOneWidget);
    }
    await tester.scrollUntilVisible(find.byKey(const ValueKey('place-card')), 100, scrollable: find.byType(Scrollable).first);
    expect(find.text('London'), findsOneWidget);
    // London is far enough north for the night rule.
    expect(find.byKey(const ValueKey('night-rule')), findsOneWidget);
    await tester.ensureVisible(find.text('Change'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Change'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Use my location'));
    await tester.pumpAndSettle();
    expect(find.text('Karachi'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('How times are worked out'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.textContaining('University of Islamic Sciences, Karachi'), findsOneWidget);
    expect(find.textContaining('Hanafi'), findsWidgets);
    expect(find.text('Karachi method · Hanafi Asr'), findsOneWidget);
    await tester.tap(find.text('How times are worked out'));
    await tester.pumpAndSettle();
    expect(find.text('Prayer time settings'), findsOneWidget);
    await tester.tapAt(const Offset(180, 40));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();

    // Qibla from Karachi, without a compass.
    await section(tester, 'Qibla');
    expect(find.text('267.7° from true north'), findsOneWidget);
    expect(find.textContaining('No compass on this phone'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await section(tester, 'Hijri calendar');
    expect(find.byKey(const ValueKey('hijri-today')), findsOneWidget);
    await tester.tap(find.byTooltip('Next month'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Eid al-Adha'), 200, scrollable: find.byType(Scrollable).first);
    await tester.pageBack();
    await tester.pumpAndSettle();

    // Zakat with the demo's sample prices (GBP silver 1.00 a gram).
    await section(tester, 'Zakat');
    // The place is Karachi, so the currency starts as PKR; switch to GBP.
    await tester.tap(find.byKey(const ValueKey('zakat-currency')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('GBP').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('zakat-cash')), '10000');
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const ValueKey('zakat-result')), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Zakat due: £250 (2.5% of £10,000)'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await section(tester, '99 Names');
    expect(find.byKey(const ValueKey('name-of-the-day')), findsOneWidget);
    expect(find.byKey(const ValueKey('name-meaning-1')), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await section(tester, 'Hadith');
    expect(find.text('Hadith of the day'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    // Learn with Rattil takes a guest to sign-up.
    await tester.scrollUntilVisible(find.byKey(const ValueKey('learn-with-rattil')), 200,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(find.byKey(const ValueKey('learn-with-rattil')));
    await tester.pumpAndSettle();
    expect(find.text('Create a parent account'), findsOneWidget);
  });

  testWidgets('a guest reads, searches, keeps a note and changes the theme', (tester) async {
    await open(tester);
    await explore(tester);
    await section(tester, 'Quran');
    await tester.tap(find.text('Al-Faatiha · The Opening'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1:2'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add a note'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('note-field')), 'Read slowly');
    await tester.tap(find.text('Save note'));
    await tester.pumpAndSettle();
    expect(find.text('Note saved.'), findsOneWidget);
    expect(find.text('Read slowly'), findsOneWidget);

    await tester.tap(find.byTooltip('Reading options'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('translation-ur')), findsOneWidget);
    // The Basmala header is an option, off until the teacher decides.
    expect(tester.widget<SwitchListTile>(find.byKey(const ValueKey('basmala-option'))).value, isFalse);
    await tester.tap(find.text('Sepia'));
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.text('Sepia'))).pop();
    await tester.pumpAndSettle();
    expect(find.byType(ColoredBox), findsWidgets);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Notes'));
    await tester.pumpAndSettle();
    expect(find.text('Al-Faatiha 1:2'), findsOneWidget);
    expect(find.text('Read slowly'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('quran-search')), '2:255');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('result-2-255')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('result-2-255')));
    await tester.pumpAndSettle();
    expect(find.text('2. Al-Baqara'), findsOneWidget);
    expect(find.text('2:255'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Pages'));
    await tester.pumpAndSettle();
    expect(find.text('Page 1'), findsOneWidget);
    expect(find.byKey(const ValueKey('page-ayah-1-1')), findsOneWidget);
  });

  testWidgets('▶ on a surah plays it with the player bar; the bar opens the text to read along', (tester) async {
    await open(tester);
    await explore(tester);
    await section(tester, 'Quran');
    await tester.tap(find.byKey(const ValueKey('surah-play-1')));
    await tester.pumpAndSettle();
    // Still on the surah list, with the player below.
    expect(find.byKey(const ValueKey('surah-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('audio-bar')), findsNothing);
    expect(find.byKey(const ValueKey('quran-player-bar')), findsOneWidget);
    expect(find.textContaining('Ayah 1'), findsWidgets);
    // Tap it: the surah, with the full controls, and the slim bar steps aside.
    await tester.tap(find.byKey(const ValueKey('quran-player-open')));
    await tester.pumpAndSettle();
    expect(find.text('1. Al-Faatiha'), findsOneWidget);
    expect(find.byKey(const ValueKey('audio-bar')), findsOneWidget);
    expect(find.byKey(const ValueKey('quran-player-bar')), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('quran-player-bar')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('quran-player-stop')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('quran-player-bar')), findsNothing);
  });

  testWidgets('listen to a whole surah, repeat a range and set a sleep timer', (tester) async {
    await open(tester);
    await explore(tester);
    await section(tester, 'Quran');
    await tester.tap(find.byKey(const ValueKey('surah-play-1')));
    await tester.pumpAndSettle();
    expect(player.urls.single, endsWith('/001001.mp3'));
    player.finishAyah();
    await tester.pumpAndSettle();
    expect(player.urls.last, endsWith('/001002.mp3'));
    // Read along: the reader holds the range and the sleep timer.
    await tester.tap(find.byKey(const ValueKey('quran-player-open')));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Repeat range and sleep timer'));
    await tester.pumpAndSettle();
    // From 2 (where it is) to 3 (down from 7), twice (down from 3).
    for (var i = 0; i < 4; i++) {
      await tester.tap(find.byTooltip('Less').at(1));
      await tester.pump();
    }
    await tester.tap(find.byTooltip('Less').at(2));
    await tester.pumpAndSettle();
    await tester.tap(find.text('30 min'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Stops at'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('play-range')));
    await tester.pumpAndSettle();
    expect(find.textContaining('range 2-3, 1 of 2'), findsOneWidget);

    expect(player.urls.last, endsWith('/001002.mp3'), reason: 'the range starts at once');
    player.urls.clear();
    for (var i = 0; i < 4; i++) {
      player.finishAyah();
      await tester.pumpAndSettle();
    }
    // After 2: 3, then 2 and 3 again; then it stops (the fourth finish does nothing).
    expect(player.urls.map((u) => u.substring(u.length - 7, u.length - 4)), ['003', '002', '003']);
    expect(find.byTooltip('Repeat range and sleep timer'), findsNothing);
  });

  testWidgets('the Admin switches sections, the Hijri correction and Zakat prices', (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: Scaffold(body: SingleChildScrollView(child: CompanionSettingsCard()))),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Explore without an account'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('companion-qibla')));
    await tester.pumpAndSettle();
    expect((await container.read(companionProvider.future)).on(CompanionSection.qibla), isFalse);

    await tester.tap(find.byKey(const ValueKey('companion-guest')));
    await tester.pumpAndSettle();
    expect((await container.read(companionProvider.future)).guest, isFalse);

    await tester.tap(find.byKey(const ValueKey('hijri-adjust')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('+1 day').last);
    await tester.pumpAndSettle();
    expect((await container.read(companionProvider.future)).hijriAdjust, 1);

    await tester.scrollUntilVisible(find.text('Gold and silver prices (Zakat)'), 100);
    await tester.tap(find.text('Gold and silver prices (Zakat)'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('gold-GBP')), '90');
    await tester.enterText(find.byKey(const ValueKey('silver-GBP')), '1.1');
    await tester.enterText(find.byKey(const ValueKey('gold-USD')), '');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final prices = (await container.read(companionProvider.future)).metalPrices;
    expect(prices['GBP']!.goldPerGram, 90);
    expect(prices['GBP']!.silverPerGram, 1.1);
    expect(prices.containsKey('USD'), isFalse);
  });

  testWidgets('with Explore turned off, the free entry opens the reading account sign-in', (tester) async {
    await DemoCompanionRepository().setSwitch(guestKey, false);
    await open(tester);
    await openFreeSide(tester);
    expect(find.byKey(const ValueKey('home-tile-quran')), findsNothing);
    expect(find.text('New here? Create a free reading account'), findsOneWidget);
  });
}
