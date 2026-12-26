import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rattil/core/clock.dart';
import 'package:rattil/features/reader/tasbeeh_phrases.dart';
import 'package:rattil/features/reader/voice_counter.dart';

/// A recogniser the test drives. Each listening session keeps its own
/// callbacks, so a late result from a session that has ended can be sent.
class FakeRecognizer implements DhikrRecognizer {
  final _words = <void Function(String, bool)>[];
  void Function(double)? _level;
  void Function()? _stopped;
  int get listens => _words.length;

  /// Words in the current session (or in session [session], 1-based).
  void say(String words, {bool done = false, int? session}) => _words[(session ?? listens) - 1](words, done);
  void level(double l) => _level?.call(l);

  /// The recogniser stops by itself (after a pause, or its time limit).
  void pause() => _stopped?.call();

  @override
  Future<VoiceReady> prepare() async => VoiceReady.ready;
  @override
  Future<String?> arabicLocale() async => 'ar-SA';
  @override
  Future<void> listen({
    String? localeId,
    required void Function(String words, bool done) onWords,
    required void Function(double level) onLevel,
    required void Function() onStopped,
  }) async {
    _words.add(onWords);
    _level = onLevel;
    _stopped = onStopped;
  }

  @override
  Future<void> stop() async {}
}

const subhan = 'سبحان الله';
String times(int n, [String phrase = subhan]) => List.filled(n, phrase).join(' ');

/// Drives a [VoiceCounter] with a fake recogniser on a fixed clock, frame
/// by frame (20 ms), with word results at chosen moments.
class Rig {
  Rig._(this.container, this.fake);
  final ProviderContainer container;
  final FakeRecognizer fake;
  var now = DateTime.utc(2027, 3, 3, 12);
  int counted = 0;
  static const frame = Duration(milliseconds: 20);

  /// Things to do at a time (ms from the start), in order.
  final _at = <(int, void Function())>[];
  int _ms = 0;

  static Future<Rig> words({List<String>? keys}) => _start((v, r) => v.start(keys: keys ?? phraseById('subhanallah')!.keys, onCount: () => r.counted++));

  static Future<Rig> sounds() async {
    final r = await _start((v, r) async {});
    await r.container.read(voiceCounterProvider.notifier).startSounds(onCount: () => r.counted++);
    return r;
  }

  static Future<Rig> _start(Future<void> Function(VoiceCounter, Rig) begin) async {
    final fake = FakeRecognizer();
    final c = ProviderContainer(overrides: [dhikrRecognizerProvider.overrideWithValue(fake)]);
    addTearDown(c.dispose);
    final r = Rig._(c, fake);
    final before = debugClockOverride;
    debugSetClock(Clock(() => r.now));
    addTearDown(() => debugSetClock(before));
    await begin(c.read(voiceCounterProvider.notifier), r);
    return r;
  }

  void at(int ms, void Function() f) => _at.add((ms, f));

  /// Plays [levels], one per frame, doing what is due on the way.
  Future<void> play(List<double> levels) async {
    _at.sort((a, b) => a.$1.compareTo(b.$1));
    for (final l in levels) {
      while (_at.isNotEmpty && _at.first.$1 <= _ms) {
        _at.removeAt(0).$2();
        // Let a restart (a zero timer) run.
        await Future<void>.delayed(Duration.zero);
      }
      fake.level(l);
      now = now.add(frame);
      _ms += frame.inMilliseconds;
    }
  }
}

/// [n] phrases: [voice] frames of voice (with small syllable dips) and
/// [gap] frames between them at [gapLevel] (0 is silence; 4.5 is a dip
/// above the noise but below the midpoint). Returns the levels and the
/// time (ms) each phrase ends.
(List<double>, List<int>) phrases(int n, {required int voice, required int gap, double gapLevel = 0, int lead = 15, int tail = 60}) {
  final levels = <double>[...List.filled(lead, 0.5)];
  final ends = <int>[];
  for (var k = 0; k < n; k++) {
    for (var i = 0; i < voice; i++) {
      levels.add(i % 4 == 2 ? 7.5 : (i.isEven ? 10 : 9));
    }
    ends.add(levels.length * 20);
    levels.addAll(List.filled(gap, gapLevel));
  }
  levels.addAll(List.filled(tail, 0.5));
  return (levels, ends);
}

void main() {
  group('the burst counter', () {
    int run(List<double> levels) {
      final b = BurstCounter();
      final t0 = DateTime.utc(2027, 1, 1);
      var n = 0;
      for (final (i, l) in levels.indexed) {
        if (b.add(l, t0.add(Duration(milliseconds: 20 * i)))) n++;
      }
      return n;
    }

    test('splits fast phrases at a dip in the level, not only at a pause', () {
      expect(run(phrases(33, voice: 10, gap: 7, gapLevel: 4.5).$1), 33, reason: '~3 a second, dips only');
      expect(run(phrases(33, voice: 17, gap: 8, gapLevel: 4.5).$1), 33, reason: '2 a second, dips only');
      expect(run(phrases(33, voice: 28, gap: 14).$1), 33, reason: '1.2 a second, pauses');
    });

    test('a dip shorter than 100 ms does not split a phrase; a click is not one', () {
      expect(run(phrases(10, voice: 20, gap: 4, gapLevel: 4.5).$1), 1, reason: '80 ms dips: one long stretch');
      expect(run([...List.filled(10, 0.0), ...List.filled(5, 9.0), ...List.filled(20, 0.0)]), 0, reason: '100 ms of sound');
    });

    test('a quieter voice after a loud one is still split at its dips', () {
      final (loud, _) = phrases(5, voice: 12, gap: 7);
      final quiet = [for (var k = 0; k < 5; k++) ...[...List.filled(12, 7.0), ...List.filled(7, 4.2)]];
      expect(run([...loud, ...quiet, ...List.filled(30, 0.5)]), 10);
    });

    test('B-398: a slow phrase with a pause inside is joined; an even pace is not', () {
      final b = BurstCounter();
      final t0 = DateTime.utc(2027, 1, 1);
      var joined = 0;
      // 400 ms, a 300 ms pause, 400 ms: one slow "Subhaan … Allah".
      for (final (i, l) in phrases(2, voice: 20, gap: 15).$1.indexed) {
        if (b.add(l, t0.add(Duration(milliseconds: 20 * i))) && b.lastJoined) joined++;
      }
      expect(joined, 1);
      b.reset();
      joined = 0;
      for (final (i, l) in phrases(6, voice: 28, gap: 14).$1.indexed) {
        if (b.add(l, t0.add(Duration(milliseconds: 20 * i + 60000))) && b.lastJoined) joined++;
      }
      expect(joined, 0, reason: '1.2 a second keeps every phrase');
    });

    test('steady noise (a TV) is not counted', () {
      final rnd = Random(7);
      expect(run([...List.filled(10, 0.5), for (var i = 0; i < 600; i++) 7 + rnd.nextDouble() * 3, ...List.filled(30, 0.5)]), 0);
    });
  });

  group('the tally', () {
    final t0 = DateTime.utc(2027, 1, 1);
    DateTime at(int ms) => t0.add(Duration(milliseconds: ms));

    test('bursts before the first match wait for it; words catching up add nothing twice', () {
      final t = DhikrTally();
      expect(t.heardBurst(at(300), at(400)), 0);
      expect(t.heardBurst(at(700), at(800)), 0);
      expect(t.heardWords(1, at(1200)), 2, reason: 'both waiting bursts are confirmed');
      expect(t.heardBurst(at(1100), at(1300)), 1);
      expect(t.heardWords(2, at(1900)), 0, reason: '3 words, 3 bursts: already counted');
      expect(t.heardWords(1, at(2100)), 1, reason: 'a 4th word the sound missed');
      expect(t.count, 4);
    });

    test('bursts with no match nearby are dropped', () {
      final t = DhikrTally();
      t.heardBurst(at(100), at(200));
      t.heardBurst(at(500), at(600));
      t.drop(at(6000));
      expect(t.heardWords(1, at(6000)), 1, reason: 'the old bursts waited too long');
      expect(t.heardBurst(at(11000), at(11100)), 0, reason: '5 s after the last match');
      expect(t.count, 1);
    });
  });

  test('B-398: a burst after the last match waits for the next one', () {
    final t0 = DateTime.utc(2027, 1, 1);
    DateTime at(int ms) => t0.add(Duration(milliseconds: ms));
    final t = DhikrTally();
    expect(t.heardWords(1, at(1000)), 1);
    expect(t.heardBurst(at(900), at(1100)), 0, reason: 'ended before the match: confirmed, already counted');
    expect(t.heardBurst(at(2000), at(2100)), 0, reason: 'after the match: waits');
    expect(t.heardBurst(at(2600), at(2700)), 0);
    t.drop(at(7000));
    expect(t.count, 1, reason: 'no match came after them');
    expect(t.heardBurst(at(7500), at(7600)), 0);
    expect(t.heardWords(1, at(8000)), 1);
    expect(t.count, 2);
  });

  group('the matcher', () {
    test('a partial rewritten shorter loses nothing and counts nothing twice', () {
      final m = PhraseMatcher(phraseById('subhanallah')!.keys);
      expect(m.heard(times(2), utterance: 1), 2);
      expect(m.heard(times(1), utterance: 1), 0);
      expect(m.heard(times(2), utterance: 1), 0);
      expect(m.heard(times(3), utterance: 1), 1);
      // The next session starts from nothing; a late final from the first
      // still counts only what is new in it.
      expect(m.heard(times(1), utterance: 2), 1);
      expect(m.heard(times(4), done: true, utterance: 1), 1);
      expect(m.heard(times(2), utterance: 2), 1);
      expect(m.total, 6);
    });
  });

  group('counting by voice', () {
    /// 33 phrases at a pace; the recogniser writes [shown] of the first i
    /// phrases [latency] ms after phrase i ends (with a rewrite now and then).
    Future<int> session({
      required int voice,
      required int gap,
      double gapLevel = 0,
      required int Function(int i) shown,
      int latency = 700,
      int? restartAfter,
    }) async {
      final r = await Rig.words();
      final (levels, ends) = phrases(33, voice: voice, gap: gap, gapLevel: gapLevel);
      var session = 1;
      var base = 0;
      var last = -1;
      for (final (k, e) in ends.indexed) {
        final i = k + 1;
        if (restartAfter == i) {
          r.at(e + latency, () {
            r.fake.pause();
            session++;
            base = shown(i);
            last = -1;
          });
          continue;
        }
        r.at(e + latency, () {
          final n = shown(i) - base;
          if (n <= 0 || n == last) return;
          // The recogniser first writes one fewer, then the full text.
          if (i % 5 == 0 && n > 1) r.fake.say(times(n - 1));
          r.fake.say(times(n));
          last = n;
        });
      }
      await r.play(levels);
      expect(r.fake.listens, session);
      return r.counted;
    }

    test('33 at a normal pace (about 1.2 a second), every word heard', () async {
      expect(await session(voice: 28, gap: 14, shown: (i) => i), 33);
    });

    test('33 at a normal pace with only the sound to go on after the first words', () async {
      expect(await session(voice: 28, gap: 14, shown: (i) => i ~/ 3), 33);
    });

    test('33 fast (2 a second): the recogniser writes half of them', () async {
      expect(await session(voice: 17, gap: 8, gapLevel: 4.5, shown: (i) => (i + 1) ~/ 2), 33);
    });

    test('33 very fast (3 a second): a third written, and a restart half way', () async {
      expect(await session(voice: 10, gap: 7, gapLevel: 4.5, shown: (i) => i ~/ 3, latency: 900, restartAfter: 15), 33);
    });

    test('three quick phrases the recogniser writes once count three', () async {
      final r = await Rig.words();
      final (levels, ends) = phrases(3, voice: 10, gap: 7, gapLevel: 4.5);
      r.at(ends.last + 500, () => r.fake.say(subhan));
      r.at(ends.last + 900, () => r.fake.say(subhan, done: true));
      await r.play(levels);
      expect(r.counted, 3);
    });

    test('words that catch up later are not counted again', () async {
      final r = await Rig.words();
      final (levels, ends) = phrases(6, voice: 17, gap: 8, gapLevel: 4.5);
      r.at(ends[0] + 400, () => r.fake.say(subhan));
      r.at(ends.last + 300, () => r.fake.say(times(4)));
      r.at(ends.last + 800, () => r.fake.say(times(6), done: true));
      await r.play(levels);
      expect(r.counted, 6);
    });

    test('rewritten partials and a late final after a restart count once each', () async {
      final r = await Rig.words();
      r.fake.say(subhan);
      r.fake.say(times(2));
      r.fake.say(subhan);
      r.fake.say(times(2));
      r.now = r.now.add(const Duration(seconds: 20));
      r.fake.pause();
      await Future<void>.delayed(Duration.zero);
      expect(r.fake.listens, 2, reason: 'listening again at once');
      r.fake.say(times(3), done: true, session: 1);
      r.fake.say(subhan);
      r.fake.say(subhan);
      expect(r.counted, 4);
    });

    test('a session that fails at once is retried after a moment', () async {
      final r = await Rig.words();
      r.fake.pause();
      await Future<void>.delayed(Duration.zero);
      expect(r.fake.listens, 1);
      await Future<void>.delayed(VoiceCounter.retryAfter + const Duration(milliseconds: 50));
      expect(r.fake.listens, 2);
    });

    test('a TV in the room and other words count nothing', () async {
      final r = await Rig.words();
      final rnd = Random(3);
      // 10 s of steady noise, then 15 s of talk with pauses.
      final levels = <double>[...List.filled(10, 0.5), for (var i = 0; i < 500; i++) 7 + rnd.nextDouble() * 3, ...List.filled(20, 0.5)];
      while (levels.length < 1280) {
        levels.addAll(List.filled(8 + rnd.nextInt(30), 8 + rnd.nextDouble() * 2));
        levels.addAll(List.filled(7 + rnd.nextInt(15), 0.5));
      }
      for (var s = 1; s <= 12; s++) {
        r.at(s * 2000, () => r.fake.say(s.isEven ? 'مرحبا كيف حالك اليوم' : 'hello how are you today'));
      }
      await r.play(levels);
      expect(r.counted, 0);
    });

    test('another phrase said fast does not count for the chosen one', () async {
      final r = await Rig.words();
      final (levels, ends) = phrases(6, voice: 10, gap: 7, gapLevel: 4.5);
      r.at(ends[2] + 500, () => r.fake.say(times(2, 'الحمد لله')));
      r.at(ends.last + 500, () => r.fake.say(times(4, 'الحمد لله')));
      await r.play(levels);
      expect(r.counted, 0);
    });

    test('once the words stop matching, sound alone stops counting', () async {
      final r = await Rig.words();
      final (first, ends) = phrases(3, voice: 17, gap: 8, gapLevel: 4.5);
      r.at(ends.last + 300, () => r.fake.say(times(3)));
      // 6 s later: more voice, no words.
      final (more, _) = phrases(5, voice: 17, gap: 8, gapLevel: 4.5);
      await r.play([...first, ...List.filled(300, 0.5), ...more]);
      expect(r.counted, 3);
    });

    test('a new phrase to listen for starts its own count', () async {
      final r = await Rig.words();
      final (levels, ends) = phrases(3, voice: 10, gap: 7, gapLevel: 4.5);
      r.at(ends.last + 400, () => r.fake.say(subhan));
      await r.play(levels);
      expect(r.counted, 3);
      r.container.read(voiceCounterProvider.notifier).listenFor(phraseById('alhamdulillah')!.keys);
      await r.play(phrases(2, voice: 10, gap: 7, gapLevel: 4.5).$1);
      expect(r.counted, 3, reason: 'not confirmed for Alhamdulillah');
    });

    test('sounds only: 33 very fast phrases count 33, words are ignored', () async {
      final r = await Rig.sounds();
      r.at(500, () => r.fake.say(subhan));
      await r.play(phrases(33, voice: 10, gap: 7, gapLevel: 4.5).$1);
      expect(r.counted, 33);
    });
  });
}
