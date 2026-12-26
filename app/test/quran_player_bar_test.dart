import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/core/demo_people.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/features/reader/quran_audio.dart';
import 'package:rattil/features/reader/quran_media_session.dart';
import 'package:rattil/features/reader/quran_player_bar.dart';
import 'package:rattil/features/reader/quran_screens.dart';
import 'package:rattil/features/reader/tasbeeh_screen.dart';
import 'package:rattil/shared/pill_nav_bar.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'shell_helpers.dart';

/// Plays nothing; records what it was asked to do.
class _FakePlayer implements AyahAudioPlayer {
  final urls = <String>[];
  final calls = <String>[];
  final _done = StreamController<void>.broadcast();
  final _playing = StreamController<bool>.broadcast(sync: true);

  /// B-408: while loading an ayah, the real player goes quiet and plays again.
  bool flickerOnPlay = false;

  /// What the phone does to the sound: false for a call, true when it ends.
  void soundChanged(bool playing) => _playing.add(playing);

  @override
  Stream<void> get completed => _done.stream;
  @override
  Stream<bool> get playingChanged => _playing.stream;
  @override
  Future<void> play(String url) async {
    urls.add(url);
    if (flickerOnPlay) {
      _playing.add(false);
      await Future<void>.value();
      _playing.add(true);
    }
  }
  @override
  Future<void> pause() async => calls.add('pause');
  @override
  Future<void> resume() async => calls.add('resume');
  @override
  Future<void> stop() async => calls.add('stop');
  @override
  Future<void> dispose() async {
    await _done.close();
    await _playing.close();
  }
}

/// Stands in for the phone's notification: keeps what it was told to show,
/// and presses its buttons like a person would.
class _FakeMediaSession implements QuranMediaSession {
  QuranMediaCommands? commands;
  final shown = <QuranNowPlaying?>[];

  @override
  void attach(QuranMediaCommands c) => commands = c;
  @override
  void detach(QuranMediaCommands c) {
    if (identical(commands, c)) commands = null;
  }

  @override
  void show(QuranNowPlaying? now) => shown.add(now);
}

void main() {
  late _FakePlayer player;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    player = _FakePlayer();
  });

  /// The bar alone on a page, at [size] and [textScale].
  Future<ProviderContainer> pumpBar(WidgetTester tester,
      {Size size = const Size(360, 780), double textScale = 1, QuranMediaSession? media}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = ProviderContainer(overrides: [
      ayahAudioPlayerFactoryProvider.overrideWithValue(() => player),
      if (media != null) quranMediaSessionProvider.overrideWithValue(media),
    ]);
    addTearDown(c.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: const Scaffold(body: Center(child: Text('Elsewhere')), bottomNavigationBar: SafeArea(child: QuranPlayerBar())),
      ),
    ));
    await tester.pumpAndSettle();
    return c;
  }

  testWidgets('the bar appears once a recitation starts, and play/pause toggles it', (tester) async {
    final c = await pumpBar(tester);
    expect(find.byKey(const ValueKey('quran-player-bar')), findsNothing);

    await c.read(quranAudioProvider.notifier).start(1, 3);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('quran-player-bar')), findsOneWidget);
    expect(find.text('Al-Faatiha · Ayah 3'), findsOneWidget);
    expect(player.urls.single, endsWith('/001003.mp3'));

    await tester.tap(find.byKey(const ValueKey('quran-player-toggle')));
    await tester.pumpAndSettle();
    expect(c.read(quranAudioProvider).playing, isFalse);
    expect(find.byTooltip('Play'), findsOneWidget);
    // Paused, it stays: the recitation is still loaded.
    expect(find.byKey(const ValueKey('quran-player-bar')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('quran-player-toggle')));
    await tester.pumpAndSettle();
    expect(c.read(quranAudioProvider).playing, isTrue);
    expect(find.byTooltip('Pause'), findsOneWidget);
    expect(player.calls, ['pause', 'resume']);
  });

  testWidgets('a phone call pauses the bar', (tester) async {
    final media = _FakeMediaSession();
    final c = await pumpBar(tester, media: media);
    await c.read(quranAudioProvider.notifier).start(1, 3);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Pause'), findsOneWidget);

    // Mid-ayah the phone takes the sound (a call): Rattil shows paused.
    player.soundChanged(false);
    await tester.pumpAndSettle();
    expect(c.read(quranAudioProvider).playing, isFalse);
    expect(c.read(quranAudioProvider).active, isTrue);
    expect(find.byTooltip('Play'), findsOneWidget);
    expect(media.shown.last?.playing, isFalse);

    // One tap on play resumes.
    await tester.tap(find.byKey(const ValueKey('quran-player-toggle')));
    await tester.pumpAndSettle();
    expect(c.read(quranAudioProvider).playing, isTrue);
    expect(find.byTooltip('Pause'), findsOneWidget);
    expect(player.calls, ['resume']);
    expect(media.shown.last?.playing, isTrue);
  });

  testWidgets('the player resuming by itself shows playing', (tester) async {
    final media = _FakeMediaSession();
    final c = await pumpBar(tester, media: media);
    await c.read(quranAudioProvider.notifier).start(1, 3);
    await tester.pumpAndSettle();
    player.soundChanged(false);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Play'), findsOneWidget);

    // The call ends and the phone gives the sound back.
    player.soundChanged(true);
    await tester.pumpAndSettle();
    expect(c.read(quranAudioProvider).playing, isTrue);
    expect(find.byTooltip('Pause'), findsOneWidget);
    expect(media.shown.last?.playing, isTrue);
    expect(player.calls, isEmpty);
  });

  testWidgets('a new ayah loading is not a pause, and a pause by the user stays paused', (tester) async {
    final c = await pumpBar(tester);
    player.flickerOnPlay = true;
    await c.read(quranAudioProvider.notifier).start(1, 3);
    await tester.pumpAndSettle();
    expect(c.read(quranAudioProvider).playing, isTrue);
    final seen = <bool>[];
    final sub = c.listen(quranAudioProvider, (_, s) => seen.add(s.playing));
    await c.read(quranAudioProvider.notifier).next();
    await tester.pumpAndSettle();
    sub.close();
    expect(seen, everyElement(isTrue), reason: 'never shown paused while the next ayah loads');
    expect(c.read(quranAudioProvider).playing, isTrue);
    expect(find.text('Al-Faatiha · Ayah 4'), findsOneWidget);

    // Paused by the user: the player going quiet changes nothing.
    await tester.tap(find.byKey(const ValueKey('quran-player-toggle')));
    await tester.pumpAndSettle();
    player.soundChanged(false);
    await tester.pumpAndSettle();
    expect(c.read(quranAudioProvider).playing, isFalse);
    expect(find.byTooltip('Play'), findsOneWidget);
  });

  testWidgets('✕ stops the recitation and hides the bar', (tester) async {
    final c = await pumpBar(tester);
    await c.read(quranAudioProvider.notifier).start(1, 1);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quran-player-stop')));
    await tester.pumpAndSettle();
    expect(c.read(quranAudioProvider).active, isFalse);
    expect(player.calls, contains('stop'));
    expect(find.byKey(const ValueKey('quran-player-bar')), findsNothing);
  });

  testWidgets('tapping the bar opens the text at the ayah being recited; back, the bar returns', (tester) async {
    final c = await pumpBar(tester);
    await c.read(quranAudioProvider.notifier).start(1, 4);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quran-player-open')));
    await tester.pumpAndSettle();
    final reader = tester.widget<SurahReaderScreen>(find.byType(SurahReaderScreen));
    expect((reader.surah, reader.startAyah), (1, 4));
    // The reader has the full controls in front, so the slim bar steps aside.
    expect(find.byKey(const ValueKey('audio-bar')), findsOneWidget);
    expect(find.byKey(const ValueKey('quran-player-bar')), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('quran-player-bar')), findsOneWidget);
  });

  testWidgets('fits 320x640 at 1.3x text with a long surah name', (tester) async {
    final c = await pumpBar(tester, size: const Size(320, 640), textScale: 1.3);
    await c.read(quranAudioProvider.notifier).start(2, 255);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('quran-player-bar')), findsOneWidget);
    expect(tester.takeException(), isNull);
    final bar = tester.getRect(find.byKey(const ValueKey('quran-player-bar')));
    expect(bar.right, lessThanOrEqualTo(320));
    // Both buttons are whole and tappable.
    for (final k in ['quran-player-toggle', 'quran-player-stop']) {
      final r = tester.getRect(find.byKey(ValueKey(k)));
      expect(r.width, greaterThanOrEqualTo(40), reason: k);
      expect(r.right, lessThanOrEqualTo(320), reason: k);
    }
  });

  testWidgets('the phone notification shows surah, ayah and reciter, and its buttons drive the player', (tester) async {
    final media = _FakeMediaSession();
    final c = await pumpBar(tester, media: media);
    await c.read(quranAudioProvider.notifier).start(1, 2);
    await tester.pumpAndSettle();
    final now = media.shown.last!;
    expect(now.title, 'Al-Faatiha');
    expect(now.subtitle, 'Ayah 2');
    expect(now.reciter, isNotNull);
    expect(now.line, 'Ayah 2 · ${now.reciter}');
    expect(now.playing, isTrue);

    await media.commands!.pause();
    await tester.pumpAndSettle();
    expect(media.shown.last!.playing, isFalse);
    expect(find.byTooltip('Play'), findsOneWidget);
    await media.commands!.resume();
    await media.commands!.next();
    await tester.pumpAndSettle();
    expect(media.shown.last!.subtitle, 'Ayah 3');
    await media.commands!.previous();
    await tester.pumpAndSettle();
    expect(media.shown.last!.subtitle, 'Ayah 2');

    // Stop (✕) in the notification ends it and removes the notification.
    await media.commands!.stop();
    await tester.pumpAndSettle();
    expect(media.shown.last, isNull);
    expect(find.byKey(const ValueKey('quran-player-bar')), findsNothing);
  });

  testWidgets('in the Quran space: Listen keeps you there with the bar, which opens Read at the ayah', (tester) async {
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
      ],
      child: const RattilApp(),
    ));
    await tester.pumpAndSettle();
    await openReaderSignIn(tester);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Email'), 'reader@rattil.demo');
    await tester.enterText(find.widgetWithText(TextField, 'Password'), demoPassword);
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();
    await enterSpace(tester, 'quran');

    Finder tab(String label) => find.descendant(of: find.byType(PillNavBar), matching: find.text(label));
    await tester.tap(tab('Listen'));
    await tester.pumpAndSettle();
    expect(find.text('Choose what to hear'), findsOneWidget);
    expect(find.byKey(const ValueKey('listen-help')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('listen-1')));
    await tester.pumpAndSettle();
    expect(find.text('Choose what to hear'), findsOneWidget, reason: 'Play stays on Listen');
    expect(find.byKey(const ValueKey('quran-player-bar')), findsOneWidget);

    // Read along: the Read tab, at Al-Faatiha 1:1.
    await tester.tap(find.byKey(const ValueKey('quran-player-open')));
    await tester.pumpAndSettle();
    expect(find.text('1. Al-Faatiha'), findsOneWidget);
    expect(find.byKey(const ValueKey('audio-bar')), findsOneWidget);
    expect(find.byKey(const ValueKey('quran-player-bar')), findsNothing);

    // Back on Listen the reader is hidden, so the bar shows again.
    await tester.tap(tab('Listen'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('quran-player-bar')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('quran-player-stop')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('quran-player-bar')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
