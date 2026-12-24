import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/core/clock.dart';
import 'package:rattil/core/theme.dart';
import 'package:rattil/data/reader_repository.dart';
import 'package:rattil/features/reader/tasbeeh_phrases.dart';
import 'package:rattil/features/reader/tasbeeh_screen.dart';
import 'package:rattil/features/reader/voice_counter.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A recogniser the test drives: it says what was "heard" and the levels.
class FakeRecognizer implements DhikrRecognizer {
  FakeRecognizer({this.ready = VoiceReady.ready, this.locale = 'ar-SA'});
  final VoiceReady ready;
  final String? locale;
  void Function(String, bool)? _words;
  void Function(double)? _level;
  void Function()? _stopped;
  String? listenedLocale;
  int listens = 0;
  bool stopped = false;

  void say(String words, {bool done = false}) => _words?.call(words, done);
  void level(double l) => _level?.call(l);
  void pause() => _stopped?.call();

  @override
  Future<VoiceReady> prepare() async => ready;
  @override
  Future<String?> arabicLocale() async => locale;
  @override
  Future<void> listen({
    String? localeId,
    required void Function(String words, bool done) onWords,
    required void Function(double level) onLevel,
    required void Function() onStopped,
  }) async {
    listens++;
    listenedLocale = localeId;
    _words = onWords;
    _level = onLevel;
    _stopped = onStopped;
    stopped = false;
  }

  @override
  Future<void> stop() async => stopped = true;
}

class CountingFeedback extends TasbeehFeedback {
  int taps = 0, targets = 0;
  @override
  void tap() => taps++;
  @override
  void target() => targets++;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('phrases', () {
    test('each Arabic phrase is copied from a bundled, sourced adhkar file', () {
      String plainAll(String path) => File(path).readAsStringSync();
      final sources = [
        jsonDecode(plainAll('assets/adhkar/morning_evening_en.json')).toString(),
        for (final f in Directory('assets/adhkar/library').listSync().whereType<File>().where((f) => f.path.endsWith('.json')))
          jsonDecode(f.readAsStringSync()).toString(),
      ].join('\n');
      for (final p in tasbeehPhrases) {
        expect(sources.contains(p.arabic), isTrue, reason: '${p.label} is not in the sourced files');
        expect(p.meaning, isNotEmpty, reason: '${p.label} has no English meaning');
        expect(sources.contains(p.meaning), isTrue, reason: 'the meaning of ${p.label} is not in the sourced files');
      }
      expect([for (final p in tasbeehPhrases) p.label], [
        'SubhanAllah',
        'Alhamdulillah',
        'Allahu Akbar',
        'Astaghfirullah',
        'La ilaha illallah',
        'SubhanAllahi wa bihamdihi',
        'Salawat',
      ]);
    });

    test('what was said matches the phrase however it is spelt', () {
      final s = phraseById('subhanallah')!.keys;
      expect(countPhrase('subhanallah', s), 1);
      expect(countPhrase('Subhan Allah', s), 1);
      expect(countPhrase('subhaan allaah subhanallah', s), 2);
      expect(countPhrase('سبحان الله', s), 1);
      expect(countPhrase('سُبْحَانَ اللهِ سبحان الله', s), 2);
      expect(countPhrase('alhamdulillah', s), 0);
      expect(countPhrase('الحمد لله', s), 0);
      final a = phraseById('astaghfirullah')!.keys;
      expect(countPhrase('astagfirullah', a), 1);
      expect(countPhrase('استغفر الله', a), 1);
      final t = phraseById('allahuakbar')!.keys;
      expect(countPhrase('الله اكبر الله أكبر', t), 2);
      expect(countPhrase('allahu akbar', t), 1);
      final sal = phraseById('salawat')!.keys;
      expect(countPhrase('اللهم صل على محمد', sal), 1);
    });

    test('a growing utterance counts each new match once', () {
      final m = PhraseMatcher(phraseById('alhamdulillah')!.keys);
      expect(m.heard('الحمد'), 0);
      expect(m.heard('الحمد لله'), 1);
      expect(m.heard('الحمد لله'), 0, reason: 'the same partial again');
      expect(m.heard('الحمد لله الحمد لله'), 1);
      expect(m.heard('الحمد لله الحمد لله', done: true), 0);
      expect(m.heard('الحمد لله'), 1, reason: 'a new session starts from zero');
    });

    test('a misheard letter still counts, other phrases do not', () {
      final h = phraseById('alhamdulillah')!.keys;
      expect(countPhrase('الحمد الله', h), 1, reason: 'one letter wrong');
      expect(countPhrase('الحمد لله الحمد الله الحمدلله', h), 3, reason: 'fast, run together');
      expect(countPhrase('سبحان الله', h), 0);
      expect(countPhrase('الحمد', h), 0, reason: 'half a phrase');
      final a = phraseById('astaghfirullah')!.keys;
      expect(countPhrase('استغفر اله', a), 1);
      expect(countPhrase('الله اكبر', a), 0);
    });

    test('fast phrases with short gaps each count; long talk in the room does not', () {
      final t0 = DateTime(2027, 1, 1);
      int run(List<double> levels) {
        final b = BurstCounter();
        var n = 0;
        for (final (i, l) in levels.indexed) {
          if (b.add(l, t0.add(Duration(milliseconds: 20 * i)))) n++;
        }
        return n;
      }

      // 5 quick phrases: 400 ms of voice, 300 ms gap.
      expect(run([...List.filled(10, 0), for (var k = 0; k < 5; k++) ...[...List.filled(20, 9), ...List.filled(15, 0)]]), 5);
      // 10 s of steady chatter, then quiet: nothing counted.
      expect(run([...List.filled(10, 0), ...List.filled(500, 9), ...List.filled(30, 0)]), 0);
    });

    test('the burst counter counts a phrase and a pause as one', () {
      final b = BurstCounter();
      final t0 = DateTime(2027, 1, 1);
      var n = 0;
      // 20 ms frames: quiet, then three phrases of voice with pauses, and a click.
      final levels = <double>[
        ...List.filled(10, 0),
        for (var k = 0; k < 3; k++) ...[...List.filled(30, 9), ...List.filled(30, 0)],
        ...List.filled(3, 9), ...List.filled(40, 0), // 60 ms: too short to be a phrase
      ];
      for (final (i, l) in levels.indexed) {
        if (b.add(l, t0.add(Duration(milliseconds: 20 * i)))) n++;
      }
      expect(n, 3);
    });
  });

  group('counter', () {
    late ProviderContainer container;
    late CountingFeedback feedback;

    setUp(() {
      feedback = CountingFeedback();
      container = ProviderContainer(overrides: [
        tasbeehClockProvider.overrideWithValue(() => DateTime(2027, 3, 3, 12)), // a Wednesday
        tasbeehFeedbackProvider.overrideWithValue(feedback),
      ]);
      addTearDown(container.dispose);
    });

    test('each phrase keeps its own count and target; the target is felt', () async {
      final c = container.read(tasbeehProvider.notifier);
      await Future<void>.delayed(Duration.zero);
      for (var i = 0; i < 3; i++) {
        await c.tap();
      }
      c.select('astaghfirullah');
      c.setTarget(2);
      await c.tap();
      await c.tap();
      expect(container.read(tasbeehProvider).currentCount, 2);
      expect(container.read(tasbeehProvider).reached, isTrue);
      expect(feedback.targets, 1);
      expect(feedback.taps, 4);
      c.select('subhanallah');
      expect(container.read(tasbeehProvider).currentCount, 3);
      expect(container.read(tasbeehProvider).currentTarget, 33);
      c.reset();
      expect(container.read(tasbeehProvider).currentCount, 0);
      expect(container.read(tasbeehProvider).counts['astaghfirullah'], 2);
      expect(c.todayTotal, 5);
    });

    test('no vibration on each tap when it is off', () async {
      final c = container.read(tasbeehProvider.notifier);
      c.setVibrate(false);
      await c.tap();
      expect(feedback.taps, 0);
    });

    test('Tasbeeh Fatimah moves through 33, 33 and 34, then stops', () async {
      final c = container.read(tasbeehProvider.notifier);
      c.useFatimah(true);
      for (var i = 0; i < 100; i++) {
        await c.tap();
      }
      final s = container.read(tasbeehProvider);
      expect(s.currentId, 'allahuakbar');
      expect(s.complete, isTrue);
      await c.tap();
      expect(c.todayTotal, 100, reason: 'taps after the end do not count');
      expect(feedback.targets, 3);
    });

    test('a custom phrase has its own words and target', () async {
      final c = container.read(tasbeehProvider.notifier);
      c.setCustom('Ya Hayyu Ya Qayyum');
      c.setTarget(7);
      final s = container.read(tasbeehProvider);
      expect(s.currentLabel, 'Ya Hayyu Ya Qayyum');
      expect(s.currentTarget, 7);
      expect(s.targetOf('subhanallah'), 33);
    });

    test('this week adds Monday to today', () async {
      SharedPreferences.setMockInitialValues({
        'tasbeeh.nobody.log': jsonEncode({'2027-02-28': 50, '2027-03-01': 10, '2027-03-02': 20, '2027-03-03': 5}),
      });
      final c2 = ProviderContainer(overrides: [tasbeehClockProvider.overrideWithValue(() => DateTime(2027, 3, 3, 12))]);
      addTearDown(c2.dispose);
      c2.read(tasbeehProvider);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      final ctrl = c2.read(tasbeehProvider.notifier);
      expect(ctrl.todayTotal, 5);
      expect(ctrl.weekTotal, 35, reason: 'Sunday 28 Feb is last week');
    });
  });

  group('screen', () {
    Future<(ProviderContainer, FakeRecognizer)> pump(WidgetTester tester, {FakeRecognizer? recognizer, bool web = false}) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final fake = recognizer ?? FakeRecognizer();
      var settingsOpened = 0;
      late ProviderContainer container;
      await tester.pumpWidget(ProviderScope(
        overrides: [
          readSideProvider.overrideWith((ref) async => ReadSide.demoDefault),
          tasbeehClockProvider.overrideWithValue(() => DateTime(2027, 3, 3, 12)),
          tasbeehFeedbackProvider.overrideWithValue(CountingFeedback()),
          dhikrRecognizerProvider.overrideWithValue(fake),
          voiceSupportedProvider.overrideWithValue(!web),
          openPhoneSettingsProvider.overrideWithValue(() async => settingsOpened++),
        ],
        child: Consumer(builder: (context, ref, _) {
          container = ProviderScope.containerOf(context);
          return MaterialApp(theme: RattilTheme.light(), home: const Scaffold(body: TasbeehTab()));
        }),
      ));
      await tester.pumpAndSettle();
      return (container, fake);
    }

    String label(WidgetTester tester) => tester.widget<Text>(find.byKey(const ValueKey('tasbeeh-label'))).data!;
    String count(WidgetTester tester) => tester.widget<Text>(find.byKey(const ValueKey('tasbeeh-count'))).data!;

    testWidgets('the phrase picker shows Arabic and the transliteration; each keeps its count', (tester) async {
      await pump(tester);
      expect(label(tester), 'SubhanAllah');
      final arabic = tester.widget<Text>(find.byKey(const ValueKey('tasbeeh-arabic')));
      expect(arabic.data, phraseById('subhanallah')!.arabic);
      expect(arabic.style!.fontFamily, 'AmiriQuran');
      expect(find.text('Glory be to Allah'), findsOneWidget, reason: 'the meaning is shown');
      // Tapping the Arabic counts too (the whole area counts).
      await tester.tap(find.byKey(const ValueKey('tasbeeh-arabic')));
      await tester.tap(find.byKey(const ValueKey('tasbeeh-count')));
      await tester.pumpAndSettle();
      expect(count(tester), '2');
      await tester.tap(find.byKey(const ValueKey('phrase-alhamdulillah')));
      await tester.pumpAndSettle();
      expect(label(tester), 'Alhamdulillah');
      expect(count(tester), '0');
      await tester.tap(find.byKey(const ValueKey('phrase-subhanallah')));
      await tester.pumpAndSettle();
      expect(count(tester), '2');
      expect(find.text('Today 2'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Start again asks first', (tester) async {
      await pump(tester);
      await tester.tap(find.byKey(const ValueKey('tasbeeh-count')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('tasbeeh-reset')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(count(tester), '1');
      await tester.tap(find.byKey(const ValueKey('tasbeeh-reset')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Start again'));
      await tester.pumpAndSettle();
      expect(count(tester), '0');
    });

    testWidgets('Customize: target, Tasbeeh Fatimah and vibration', (tester) async {
      final (c, _) = await pump(tester);
      await tester.tap(find.byKey(const ValueKey('tasbeeh-customize')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('target-1000')));
      await tester.pumpAndSettle();
      expect(c.read(tasbeehProvider).currentTarget, 1000);
      await tester.tap(find.byKey(const ValueKey('customize-vibrate')));
      await tester.pumpAndSettle();
      expect(c.read(tasbeehProvider).vibrate, isFalse);
      await tester.tap(find.byKey(const ValueKey('customize-fatimah')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.text('Tasbeeh Fatimah · Step 1 of 3'), findsOneWidget);
      expect(find.text('of 33'), findsOneWidget);
    });

    testWidgets('voice: the chosen phrase counts, others do not; Stop turns the mic off', (tester) async {
      final (c, fake) = await pump(tester);
      await tester.tap(find.byKey(const ValueKey('tasbeeh-voice')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(fake.listenedLocale, 'ar-SA');
      expect(find.byKey(const ValueKey('voice-mic')), findsOneWidget);
      expect(find.text('Listening for SubhanAllah'), findsOneWidget);
      fake.say('سبحان');
      fake.say('سبحان الله');
      fake.say('سبحان الله الحمد لله');
      fake.say('سبحان الله الحمد لله سبحان الله', done: true);
      await tester.pump();
      expect(count(tester), '2');
      // The recogniser stops after a pause and starts again by itself.
      fake.pause();
      await tester.pump(const Duration(milliseconds: 300));
      expect(fake.listens, 2);
      fake.say('subhan allah');
      await tester.pump();
      expect(count(tester), '3');
      // Another phrase picked: it listens for that one.
      await tester.tap(find.byKey(const ValueKey('phrase-alhamdulillah')));
      await tester.pump();
      fake.say('subhan allah alhamdulillah');
      await tester.pump();
      expect(count(tester), '1');
      expect(c.read(tasbeehProvider).counts['subhanallah'], 3);
      await tester.tap(find.byKey(const ValueKey('voice-stop')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(fake.stopped, isTrue);
      expect(find.byKey(const ValueKey('voice-mic')), findsNothing);
      fake.say('alhamdulillah alhamdulillah');
      await tester.pump();
      expect(count(tester), '1', reason: 'nothing counts once stopped');
      expect(tester.takeException(), isNull);
    });

    testWidgets('voice: "subhanallah subhanallah alhamdulillah" adds 2 to SubhanAllah', (tester) async {
      final (c, fake) = await pump(tester);
      await tester.tap(find.byKey(const ValueKey('tasbeeh-voice')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      fake.say('subhanallah subhanallah alhamdulillah', done: true);
      await tester.pump();
      expect(c.read(tasbeehProvider).counts['subhanallah'], 2);
      expect(c.read(tasbeehProvider).counts['alhamdulillah'], isNull);
      await tester.tap(find.byKey(const ValueKey('voice-stop')));
      await tester.pump(const Duration(milliseconds: 100));
    });

    testWidgets('voice stops by itself after two minutes without a count', (tester) async {
      final before = debugClockOverride;
      var now = DateTime.utc(2027, 3, 3, 12);
      debugSetClock(Clock(() => now));
      addTearDown(() => debugSetClock(before));
      final (_, fake) = await pump(tester);
      await tester.tap(find.byKey(const ValueKey('tasbeeh-voice')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      now = now.add(const Duration(minutes: 1));
      fake.pause();
      await tester.pump(const Duration(milliseconds: 300));
      expect(fake.listens, 2, reason: 'a minute of quiet: it listens again');
      now = now.add(const Duration(minutes: 2));
      fake.pause();
      await tester.pump(const Duration(milliseconds: 300));
      expect(fake.listens, 2);
      expect(fake.stopped, isTrue);
      expect(find.byKey(const ValueKey('voice-mic')), findsNothing);
    });

    testWidgets('Tasbeeh Fatimah: 100 taps end on Done', (tester) async {
      final (c, _) = await pump(tester);
      c.read(tasbeehProvider.notifier).useFatimah(true);
      await tester.pumpAndSettle();
      for (var i = 0; i < 100; i++) {
        await tester.tap(find.byKey(const ValueKey('tasbeeh-count')));
      }
      await tester.pumpAndSettle();
      expect(label(tester), 'Allahu Akbar');
      expect(find.text('Done'), findsOneWidget);
      expect(find.text('Today 100'), findsOneWidget);
    });

    testWidgets('voice without Arabic recognition offers counting by sound', (tester) async {
      // The levels' own clock (the run may have a fixed one).
      final before = debugClockOverride;
      var now = DateTime.utc(2027, 3, 3, 12);
      debugSetClock(Clock(() => now));
      addTearDown(() => debugSetClock(before));
      final (_, fake) = await pump(tester, recognizer: FakeRecognizer(locale: null));
      await tester.tap(find.byKey(const ValueKey('tasbeeh-voice')));
      await tester.pumpAndSettle();
      expect(find.text('This phone cannot recognise Arabic speech.'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('voice-sounds')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Counting phrases by sound'), findsOneWidget);
      expect(fake.listenedLocale, isNull);
      // Words are ignored in this mode; the levels count.
      fake.say('subhanallah');
      for (var k = 0; k < 2; k++) {
        for (final l in [...List.filled(5, 0.0), ...List.filled(25, 9.0), ...List.filled(30, 0.0)]) {
          fake.level(l);
          now = now.add(const Duration(milliseconds: 20));
          await tester.pump(const Duration(milliseconds: 20));
        }
      }
      expect(count(tester), '2');
      await tester.tap(find.byKey(const ValueKey('voice-stop')));
      await tester.pump(const Duration(milliseconds: 100));
    });

    testWidgets('voice with the microphone refused says so, with Open settings', (tester) async {
      await pump(tester, recognizer: FakeRecognizer(ready: VoiceReady.denied));
      await tester.tap(find.byKey(const ValueKey('tasbeeh-voice')));
      await tester.pumpAndSettle();
      expect(find.text('Rattil needs the microphone to count by voice.'), findsOneWidget);
      expect(find.byKey(const ValueKey('voice-mic')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('voice-settings')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('voice-panel')), findsNothing);
    });

    testWidgets('no voice button on the web', (tester) async {
      await pump(tester, web: true);
      expect(find.byKey(const ValueKey('tasbeeh-voice')), findsNothing);
      expect(find.byKey(const ValueKey('tasbeeh-customize')), findsOneWidget);
    });
  });
}
