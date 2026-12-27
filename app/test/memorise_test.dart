// R6-2: the Memorise player (one ayah, repeat each ayah, repeat the range,
// until I stop, across surahs, speed, pause between repeats, Stop) and the
// Listen buttons on the Quran page, which hide when listening is off.
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/core/theme.dart';
import 'package:rattil/data/ayah_range.dart';
import 'package:rattil/data/reader_repository.dart';
import 'package:rattil/features/reader/memorise_sheet.dart';
import 'package:rattil/features/reader/quran_audio.dart';
import 'package:rattil/features/reader/quran_media_session.dart';
import 'package:rattil/features/reader/quran_player_bar.dart';
import 'package:rattil/features/reader/quran_screens.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Plays nothing; records the ayahs asked for and the speed set.
class _FakePlayer implements AyahAudioPlayer, AyahSpeedControl {
  final urls = <String>[];
  final speeds = <double>[];
  final calls = <String>[];
  final _done = StreamController<void>.broadcast();
  final _playing = StreamController<bool>.broadcast(sync: true);

  void finishAyah() => _done.add(null);

  /// Each ayah asked for as its file name, e.g. "001003".
  List<String> get played => [for (final u in urls) u.substring(u.length - 10, u.length - 4)];

  @override
  Stream<void> get completed => _done.stream;
  @override
  Stream<bool> get playingChanged => _playing.stream;
  @override
  Future<void> play(String url) async => urls.add(url);
  @override
  Future<void> setSpeed(double speed) async => speeds.add(speed);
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

class _FakeMediaSession implements QuranMediaSession {
  final shown = <QuranNowPlaying?>[];
  @override
  void attach(QuranMediaCommands c) {}
  @override
  void detach(QuranMediaCommands c) {}
  @override
  void show(QuranNowPlaying? now) => shown.add(now);
}

const _listenOff = ReadSide(
  quranSwitch: true,
  adhkarSwitch: true,
  audioSwitch: false,
  audioPermission: true,
  tasbeeh: true,
  reviewedBy: 'Demo (not a real review)',
  reciters: demoReciters,
);

void main() {
  late _FakePlayer player;
  late List<Duration> waits;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    player = _FakePlayer();
    waits = [];
  });

  Future<ProviderContainer> pump(
    WidgetTester tester, {
    Widget home = const Scaffold(body: SizedBox()),
    ReadSide side = ReadSide.demoDefault,
    Size size = const Size(360, 780),
    double textScale = 1,
    Future<void> Function(Duration)? wait,
    QuranMediaSession? media,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = ProviderContainer(overrides: [
      ayahAudioPlayerFactoryProvider.overrideWithValue(() => player),
      readSideProvider.overrideWith((ref) async => side),
      quranGapWaitProvider.overrideWithValue(wait ?? (d) async => waits.add(d)),
      if (media != null) quranMediaSessionProvider.overrideWithValue(media),
    ]);
    addTearDown(c.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        theme: RattilTheme.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: home,
      ),
    ));
    await tester.pumpAndSettle();
    return c;
  }

  Future<void> finish(WidgetTester tester) async {
    player.finishAyah();
    await tester.pumpAndSettle();
  }

  testWidgets('one ayah plays once and stops after it', (tester) async {
    final c = await pump(tester);
    await c.read(quranAudioProvider.notifier).playAyah(1, 3);
    await tester.pumpAndSettle();
    expect(player.played, ['001003']);
    expect(c.read(quranAudioProvider).isPlaying(1, 3), isTrue);
    await finish(tester);
    expect(c.read(quranAudioProvider).active, isFalse, reason: 'it does not play on to 1:4');
    expect(player.played, ['001003']);
  });

  testWidgets('repeat each ayah and repeat the range: the counts and the label', (tester) async {
    final c = await pump(tester);
    final labels = <String>[];
    c.listen(quranAudioProvider, (_, s) {
      if (s.active) labels.add(s.label);
    });
    await c.read(quranAudioProvider.notifier).playRange(const AyahRange.inSurah(1, 2, 3), loops: 2, each: 2);
    await tester.pumpAndSettle();
    for (var i = 0; i < 8; i++) {
      await finish(tester);
    }
    expect(player.played, ['001002', '001002', '001003', '001003', '001002', '001002', '001003', '001003']);
    expect(c.read(quranAudioProvider).active, isFalse);
    expect(labels, contains('Ayah 1:2 · play 2 of 2 · round 1 of 2'));
    expect(labels, contains('Ayah 1:3 · play 1 of 2 · round 2 of 2'));
  });

  testWidgets('repeat this ayah N times', (tester) async {
    final c = await pump(tester);
    await c.read(quranAudioProvider.notifier).repeatAyah(112, 1, 3);
    await tester.pumpAndSettle();
    for (var i = 0; i < 3; i++) {
      await finish(tester);
    }
    expect(player.played, ['112001', '112001', '112001']);
    expect(c.read(quranAudioProvider).active, isFalse);
  });

  testWidgets('the speed goes to the player and is remembered', (tester) async {
    final c = await pump(tester);
    await c.read(quranAudioProvider.notifier).setSpeed(0.75);
    await c.read(quranAudioProvider.notifier).playAyah(1, 1);
    await tester.pumpAndSettle();
    expect(player.speeds, [0.75]);
    expect(c.read(quranAudioProvider).label, 'Ayah 1:1 · 0.75×');
    await c.read(quranAudioProvider.notifier).setSpeed(0.5);
    expect(player.speeds, [0.75, 0.5]);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getDouble('reader.speed'), 0.5);

    // A new start of the app reads it back.
    final again = ProviderContainer(overrides: [ayahAudioPlayerFactoryProvider.overrideWithValue(() => player)]);
    addTearDown(again.dispose);
    again.read(quranAudioProvider);
    await tester.pumpAndSettle();
    expect(again.read(quranAudioProvider).speed, 0.5);
  });

  testWidgets('the pause between repeats waits before an ayah or the range plays again, not between ayahs', (tester) async {
    final c = await pump(tester);
    await c.read(quranAudioProvider.notifier).setGap(2);
    await c.read(quranAudioProvider.notifier).playRange(const AyahRange.inSurah(1, 1, 2), loops: 2, each: 2);
    await tester.pumpAndSettle();
    // 1, (wait) 1, 2, (wait) 2, (wait) 1, (wait) 1, 2, (wait) 2.
    for (var i = 0; i < 8; i++) {
      await finish(tester);
    }
    expect(player.played, ['001001', '001001', '001002', '001002', '001001', '001001', '001002', '001002']);
    expect(waits, List.filled(5, const Duration(seconds: 2)));
  });

  testWidgets('paused during the pause between repeats: Play plays the ayah again', (tester) async {
    final gate = Completer<void>();
    final c = await pump(tester, wait: (_) => gate.future);
    final ctrl = c.read(quranAudioProvider.notifier);
    await ctrl.setGap(5);
    await ctrl.repeatAyah(1, 4, 2);
    await tester.pumpAndSettle();
    player.finishAyah();
    await tester.pump();
    await ctrl.pause();
    gate.complete();
    await tester.pumpAndSettle();
    expect(player.played, ['001004'], reason: 'paused: no replay yet');
    await ctrl.resume();
    await tester.pumpAndSettle();
    expect(player.played, ['001004', '001004']);
    expect(player.calls, isNot(contains('resume')));
  });

  testWidgets('until I stop goes round and round; Stop clears it', (tester) async {
    final c = await pump(tester);
    final ctrl = c.read(quranAudioProvider.notifier);
    ctrl.setRepeat(3); // the bar's own choice
    await ctrl.playRange(const AyahRange.inSurah(1, 6, 7), loops: 0);
    await tester.pumpAndSettle();
    for (var i = 0; i < 10; i++) {
      await finish(tester);
    }
    final s = c.read(quranAudioProvider);
    expect(s.active, isTrue);
    expect(s.rangeDone, 5);
    expect(s.label, 'Ayah 1:6 · round 6');
    expect(player.played.length, 11);

    await ctrl.stop();
    await tester.pumpAndSettle();
    final after = c.read(quranAudioProvider);
    expect(after.active, isFalse);
    expect(after.span, isNull);
    expect(after.repeat, 3, reason: 'the bar\'s repeat comes back');
    expect(player.calls, contains('stop'));
    await finish(tester);
    expect(player.played.length, 11, reason: 'nothing plays after Stop');
  });

  testWidgets('a range across surahs moves into the next surah; next and previous cross too', (tester) async {
    final c = await pump(tester);
    final ctrl = c.read(quranAudioProvider.notifier);
    await ctrl.playRange(const AyahRange(fromSurah: 1, fromAyah: 6, toSurah: 2, toAyah: 2));
    await tester.pumpAndSettle();
    for (var i = 0; i < 4; i++) {
      await finish(tester);
    }
    expect(player.played, ['001006', '001007', '002001', '002002']);
    expect(c.read(quranAudioProvider).active, isFalse);

    await ctrl.playRange(const AyahRange(fromSurah: 1, fromAyah: 7, toSurah: 2, toAyah: 1));
    await tester.pumpAndSettle();
    await ctrl.next();
    expect((c.read(quranAudioProvider).surah, c.read(quranAudioProvider).ayah, c.read(quranAudioProvider).lastAyah), (2, 1, 286));
    await ctrl.next();
    expect(c.read(quranAudioProvider).ayah, 1, reason: 'not past the end of the range');
    await ctrl.previous();
    expect((c.read(quranAudioProvider).surah, c.read(quranAudioProvider).ayah), (1, 7));
    await ctrl.previous();
    expect((c.read(quranAudioProvider).surah, c.read(quranAudioProvider).ayah), (1, 7), reason: 'not before its start');
    await ctrl.stop();
  });

  testWidgets('the bar and the notification show the memorise state', (tester) async {
    final media = _FakeMediaSession();
    final c = await pump(tester,
        media: media, home: const Scaffold(body: SizedBox(), bottomNavigationBar: SafeArea(child: QuranPlayerBar())));
    await c.read(quranAudioProvider.notifier).playRange(const AyahRange.inSurah(1, 2, 4), loops: 5, each: 3);
    await tester.pumpAndSettle();
    await finish(tester);
    expect(tester.widget<Text>(find.byKey(const ValueKey('quran-player-detail'))).data, 'play 2 of 3 · round 1 of 5');
    expect(media.shown.last!.line, startsWith('Ayah 2 · play 2 of 3 · round 1 of 5'));
    await c.read(quranAudioProvider.notifier).stop();
    await tester.pumpAndSettle();
  });

  for (final (size, scale) in [(const Size(360, 780), 1.0), (const Size(320, 640), 1.3)]) {
    testWidgets('the memorise sheet plays with its choices, remembers them, fits ${size.width.toInt()}w x$scale', (tester) async {
      final c = await pump(tester, size: size, textScale: scale, home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: FilledButton(
              onPressed: () => showMemoriseSheet(context, const AyahRange.inSurah(3, 12, 21)),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('memorise-sheet')), findsOneWidget);
      expect(find.textContaining('3:12–3:21'), findsOneWidget);
      expect(find.byKey(const ValueKey('memorise-status')), findsOneWidget);
      for (final k in ['loops-0', 'each-2', 'speed-0.75', 'gap-2']) {
        await tester.ensureVisible(find.byKey(ValueKey('memorise-$k')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(ValueKey('memorise-$k')));
        await tester.pumpAndSettle();
      }
      await tester.ensureVisible(find.byKey(const ValueKey('memorise-play')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('memorise-play')));
      await tester.pumpAndSettle();
      final s = c.read(quranAudioProvider);
      expect(s.span, const AyahRange.inSurah(3, 12, 21));
      expect((s.rangeLoops, s.repeat, s.speed, s.gap), (0, 2, 0.75, 2));
      expect(player.played, ['003012']);
      expect(player.speeds, [0.75]);
      expect(find.text('Ayah 3:12 · play 1 of 2 · round 1 · 0.75×'), findsOneWidget);
      expect(tester.takeException(), isNull);

      final prefs = await SharedPreferences.getInstance();
      expect((prefs.getInt('memorise.loops'), prefs.getInt('memorise.each')), (0, 2));

      // Stop in the sheet.
      await tester.tap(find.byKey(const ValueKey('memorise-stop')));
      await tester.pumpAndSettle();
      expect(c.read(quranAudioProvider).active, isFalse);
    });
  }

  testWidgets('the Quran page: ▶ on an ayah plays it alone; the menu plays on, repeats and memorises', (tester) async {
    final c = await pump(tester, home: const SurahReaderScreen(surah: 1));
    expect(find.byKey(const ValueKey('surah-listen-card')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ayah-play-1-1')));
    await tester.pumpAndSettle();
    expect(player.played, ['001001']);
    expect(c.read(quranAudioProvider).span, const AyahRange.inSurah(1, 1, 1));
    await finish(tester);
    expect(c.read(quranAudioProvider).active, isFalse);

    Future<void> menu(String item) async {
      await tester.tap(find.text('1:2'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey(item)));
      await tester.pumpAndSettle();
    }

    await menu('ayah-repeat-5');
    expect(c.read(quranAudioProvider).repeat, 5);
    expect(c.read(quranAudioProvider).span, const AyahRange.inSurah(1, 2, 2));
    await menu('ayah-play-on');
    expect(c.read(quranAudioProvider).span, isNull, reason: 'from here to the end of the surah');
    expect((c.read(quranAudioProvider).ayah, c.read(quranAudioProvider).repeat), (2, 1));
    await c.read(quranAudioProvider.notifier).stop();
    await tester.pumpAndSettle();
    await menu('ayah-memorise');
    expect(find.byKey(const ValueKey('memorise-sheet')), findsOneWidget);
    expect(find.text('To ayah 1:6'), findsOneWidget, reason: 'starts at that ayah, five ayahs');
    await tester.tap(find.byTooltip('One ayah more'));
    await tester.pumpAndSettle();
    expect(find.text('To ayah 1:7'), findsOneWidget);
    expect(find.byTooltip('One ayah more'), findsOneWidget);
    expect(tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.add)).onPressed, isNull, reason: 'the surah ends at 7');
    await tester.tap(find.byKey(const ValueKey('memorise-play')));
    await tester.pumpAndSettle();
    expect(c.read(quranAudioProvider).span, const AyahRange.inSurah(1, 2, 7));
    await c.read(quranAudioProvider.notifier).stop();
    await tester.pumpAndSettle();
  });

  testWidgets('the surah card: Listen to the surah, then Continue from where it stopped', (tester) async {
    final c = await pump(tester, home: const SurahReaderScreen(surah: 1));
    await tester.tap(find.byKey(const ValueKey('surah-listen')));
    await tester.pumpAndSettle();
    expect(player.played, ['001001']);
    await finish(tester);
    await finish(tester);
    await c.read(quranAudioProvider.notifier).stop();
    await tester.pumpAndSettle();
    // Back to the top (the page followed the recitation down).
    await tester.drag(find.byType(Scrollable).last, const Offset(0, 3000));
    await tester.pumpAndSettle();
    expect(find.text('Continue from ayah 3'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('surah-listen')));
    await tester.pumpAndSettle();
    expect(player.played.last, '001003');
    await c.read(quranAudioProvider.notifier).stop();
    await tester.pumpAndSettle();
  });

  testWidgets('▶ on a surah in the list plays it', (tester) async {
    final c = await pump(tester, home: const Scaffold(body: QuranTab()));
    await tester.tap(find.byKey(const ValueKey('surah-play-1')));
    await tester.pumpAndSettle();
    expect(player.played, ['001001']);
    expect(find.byKey(const ValueKey('quran-player-bar')), findsOneWidget);
    await c.read(quranAudioProvider.notifier).stop();
    await tester.pumpAndSettle();
  });

  testWidgets('listening off: no ▶, no surah card, no listen items, and the sheet says so', (tester) async {
    await pump(tester, side: _listenOff, home: const SurahReaderScreen(surah: 1));
    expect(find.byKey(const ValueKey('ayah-1-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('ayah-play-1-1')), findsNothing);
    expect(find.byKey(const ValueKey('surah-listen-card')), findsNothing);
    expect(find.byTooltip('Listen'), findsNothing);
    await tester.tap(find.text('1:2'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ayah-actions')), findsOneWidget);
    for (final k in ['ayah-play-once', 'ayah-play-on', 'ayah-repeat-3', 'ayah-memorise']) {
      expect(find.byKey(ValueKey(k)), findsNothing, reason: k);
    }
  });

  testWidgets('listening off: the surah list has no ▶, MemoriseButton is hidden, the sheet says off', (tester) async {
    await pump(tester, side: _listenOff, home: Builder(
      builder: (context) => Scaffold(
        body: Column(children: [
          const Expanded(child: QuranTab()),
          const MemoriseButton(range: AyahRange.inSurah(3, 12, 21)),
          TextButton(onPressed: () => showMemoriseSheet(context, const AyahRange.inSurah(3, 12, 21)), child: const Text('open')),
        ]),
      ),
    ));
    expect(find.byKey(const ValueKey('surah-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('surah-play-1')), findsNothing);
    expect(find.text('Listen and memorise'), findsNothing);
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('memorise-off')), findsOneWidget);
    expect(find.byKey(const ValueKey('memorise-play')), findsNothing);
  });

  testWidgets('MemoriseButton opens the sheet when listening is on', (tester) async {
    await pump(tester, home: const Scaffold(body: Center(child: MemoriseButton(range: AyahRange.inSurah(3, 12, 21)))));
    await tester.tap(find.text('Listen and memorise'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('memorise-sheet')), findsOneWidget);
    expect(find.byKey(const ValueKey('memorise-play')), findsOneWidget);
  });
}
