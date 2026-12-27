import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/clock.dart';
import '../../data/ayah_range.dart';
import '../../data/reader_repository.dart';
import 'quran_data.dart';
import 'quran_media_session.dart';

/// Plays one ayah's recitation at a time. The real one streams with
/// just_audio; tests use a fake (no network in tests).
abstract class AyahAudioPlayer {
  Future<void> play(String url);
  Future<void> pause();
  Future<void> resume();
  Future<void> stop();

  /// Fires when the ayah finished playing.
  Stream<void> get completed;

  /// B-408: whether sound is really playing, each time it changes. It goes
  /// false when the phone takes the sound (a call, another app), and true
  /// when it gives it back.
  Stream<bool> get playingChanged;
  Future<void> dispose();
}

/// R6-2: a player that can slow down (memorising). Separate from
/// [AyahAudioPlayer] so players without it keep working at normal speed.
abstract class AyahSpeedControl {
  /// 0.5 to 1; the pitch stays the same.
  Future<void> setSpeed(double speed);
}

class JustAudioAyahPlayer implements AyahAudioPlayer, AyahSpeedControl {
  final _player = AudioPlayer();
  final _done = StreamController<void>.broadcast();
  final _playing = StreamController<bool>.broadcast();
  StreamSubscription<PlayerState>? _sub;
  bool? _lastPlaying;

  JustAudioAyahPlayer() {
    _sub = _player.playerStateStream.listen((s) {
      if (s.processingState == ProcessingState.completed) _done.add(null);
      // B-408: only real changes.
      if (s.playing != _lastPlaying) {
        _lastPlaying = s.playing;
        _playing.add(s.playing);
      }
    });
  }

  @override
  Stream<void> get completed => _done.stream;

  @override
  Stream<bool> get playingChanged => _playing.stream;

  @override
  Future<void> play(String url) async {
    await _player.setUrl(url);
    unawaited(_player.play());
  }

  @override
  Future<void> setSpeed(double speed) => _player.setSpeed(speed);

  @override
  Future<void> pause() => _player.pause();
  @override
  Future<void> resume() async => unawaited(_player.play());
  @override
  Future<void> stop() => _player.stop();

  @override
  Future<void> dispose() async {
    await _sub?.cancel();
    await _done.close();
    await _playing.close();
    await _player.dispose();
  }
}

/// Makes the player. Tests override this with a fake.
final ayahAudioPlayerFactoryProvider = Provider<AyahAudioPlayer Function()>((ref) => JustAudioAyahPlayer.new);

/// R6-2: waits the pause between repeats. Tests override it to skip the
/// wait and record it.
final quranGapWaitProvider = Provider<Future<void> Function(Duration)>((ref) => (d) => Future<void>.delayed(d));

/// The speeds offered for memorising.
const memoriseSpeeds = [0.5, 0.75, 1.0];

/// "0.75×".
String speedLabel(double speed) => '${speed == speed.roundToDouble() ? speed.toInt() : speed}×';

class QuranAudioState {
  const QuranAudioState({
    this.surah,
    this.ayah,
    this.lastAyah = 0,
    this.playing = false,
    this.repeat = 1,
    this.played = 0,
    this.reciterId,
    this.error,
    this.range,
    this.rangeLoops = 1,
    this.rangeDone = 0,
    this.sleepAt,
    this.sleepAtEnd = false,
    this.span,
    this.speed = 1,
    this.gap = 0,
  });

  /// The ayah playing (or paused); null when stopped.
  final int? surah;
  final int? ayah;
  final int lastAyah;
  final bool playing;

  /// Times to play each ayah (for memorising), and how many times this one has played.
  final int repeat;
  final int played;
  final String? reciterId;
  final String? error;

  /// Repeat range (B-078): play [range] (first and last ayah) [rangeLoops]
  /// times, then stop. null: play on to the end of the surah.
  final (int, int)? range;
  final int rangeLoops;
  final int rangeDone;

  /// Sleep timer: stop at this time, or at the end of the surah.
  final DateTime? sleepAt;
  final bool sleepAtEnd;

  /// R6-2, memorising: play [span] (which may cross surahs) [rangeLoops]
  /// times (0: until stopped), each ayah [repeat] times. One ayah alone is
  /// a span of one. null: play on to the end of the surah, as before.
  final AyahRange? span;

  /// Playback speed, 0.5 to 1 (pitch kept), and the pause in seconds
  /// before an ayah or the range plays again. Both are remembered.
  final double speed;
  final int gap;

  /// "play 2 of 3 · round 1 of 5 · 0.75×"; null when playing plainly.
  String? get detail {
    final parts = [
      if (repeat > 1) 'play ${played + 1} of $repeat',
      if (span != null && (rangeLoops != 1 || !span!.singleAyah))
        rangeLoops == 0 ? 'round ${rangeDone + 1}' : 'round ${rangeDone + 1} of $rangeLoops',
      if (speed != 1) speedLabel(speed),
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  /// "Ayah 3:14 · play 2 of 3 · round 1 of 5".
  String get label => ['Ayah $surah:$ayah', ?detail].join(' · ');

  bool get active => surah != null && ayah != null;
  bool isPlaying(int s, int a) => surah == s && ayah == a;

  QuranAudioState copyWith({
    int? surah,
    int? lastAyah,
    int? ayah,
    bool? playing,
    int? repeat,
    int? played,
    String? reciterId,
    String? error,
    (int, int)? Function()? range,
    int? rangeLoops,
    int? rangeDone,
    DateTime? Function()? sleepAt,
    bool? sleepAtEnd,
    AyahRange? Function()? span,
    double? speed,
    int? gap,
  }) =>
      QuranAudioState(
        surah: surah ?? this.surah,
        ayah: ayah ?? this.ayah,
        lastAyah: lastAyah ?? this.lastAyah,
        playing: playing ?? this.playing,
        repeat: repeat ?? this.repeat,
        played: played ?? this.played,
        reciterId: reciterId ?? this.reciterId,
        error: error,
        range: range == null ? this.range : range(),
        rangeLoops: rangeLoops ?? this.rangeLoops,
        rangeDone: rangeDone ?? this.rangeDone,
        sleepAt: sleepAt == null ? this.sleepAt : sleepAt(),
        sleepAtEnd: sleepAtEnd ?? this.sleepAtEnd,
        span: span == null ? this.span : span(),
        speed: speed ?? this.speed,
        gap: gap ?? this.gap,
      );
}

const _reciterKey = 'reader.reciter';
const _speedKey = 'reader.speed';
const _gapKey = 'reader.gap';

/// Listening: plays a surah ayah by ayah from any ayah, repeats each ayah
/// N times if asked, and moves on by itself. The reader highlights
/// [QuranAudioState.ayah].
class QuranAudioController extends Notifier<QuranAudioState> implements QuranMediaCommands {
  AyahAudioPlayer? _player;
  StreamSubscription<void>? _sub;
  StreamSubscription<bool>? _playingSub;
  Timer? _sleep;

  /// B-408: an ayah is loading (or has just finished), so the player's own
  /// playing / not playing is not a pause by the phone.
  int _loading = 0;
  bool _completed = false;

  /// R6-2: changes with every new play, skip or stop, so a pause between
  /// repeats that is still waiting does nothing afterwards.
  int _gen = 0;

  /// Paused during the pause between repeats: Play plays the ayah again.
  bool _replayOnResume = false;

  /// The speed last given to the player.
  double _playerSpeed = 1;

  /// The bar's "repeat each ayah" choice, kept while a memorise or
  /// one-ayah play uses its own.
  int _barRepeat = 1;

  @override
  QuranAudioState build() {
    // The phone's media controls (notification, lock screen, headset):
    // they mirror this player and send their buttons here.
    final media = ref.read(quranMediaSessionProvider);
    media?.attach(this);
    if (media != null) listenSelf((_, now) => _publish(media, now));
    ref.onDispose(() {
      media?.detach(this);
      media?.show(null);
      _sleep?.cancel();
      _sub?.cancel();
      _playingSub?.cancel();
      _player?.dispose();
    });
    unawaited(_loadReciter());
    return const QuranAudioState();
  }

  void _publish(QuranMediaSession media, QuranAudioState now) {
    final s = now.surah, a = now.ayah;
    if (s == null || a == null) {
      media.show(null);
      return;
    }
    final reciters = ref.read(readSideProvider).value?.reciters ?? const <Reciter>[];
    media.show(QuranNowPlaying(
      surah: s,
      ayah: a,
      surahName: ref.read(quranProvider).value?.surah(s).name ?? 'Surah $s',
      lastAyah: now.lastAyah,
      playing: now.playing,
      reciter: reciters.isEmpty ? null : _reciter(reciters)?.name,
      detail: now.detail,
    ));
  }

  Future<void> _loadReciter() async {
    final p = await SharedPreferences.getInstance();
    final id = p.getString(_reciterKey);
    final speed = p.getDouble(_speedKey), gap = p.getInt(_gapKey);
    if (!ref.mounted) return;
    state = state.copyWith(
      reciterId: id,
      speed: speed != null && memoriseSpeeds.contains(speed) ? speed : null,
      gap: gap?.clamp(0, 30),
    );
  }

  AyahAudioPlayer get _p {
    if (_player == null) {
      _player = ref.read(ayahAudioPlayerFactoryProvider)();
      _sub = _player!.completed.listen((_) {
        _completed = true;
        _finished();
      });
      _playingSub = _player!.playingChanged.listen(_soundChanged);
    }
    return _player!;
  }

  Reciter? _reciter(List<Reciter> reciters) {
    for (final r in reciters) {
      if (r.id == state.reciterId) return r;
    }
    return reciters.isEmpty ? null : reciters.first;
  }

  Future<void> chooseReciter(String id) async {
    state = state.copyWith(reciterId: id);
    await (await SharedPreferences.getInstance()).setString(_reciterKey, id);
    if (state.active) await _playCurrent();
  }

  void setRepeat(int times) => state = state.copyWith(repeat: times.clamp(1, 50), played: 0);

  /// R6-2: plays at [speed] (0.5 to 1, pitch kept) from now on; remembered.
  Future<void> setSpeed(double speed) async {
    state = state.copyWith(speed: speed.clamp(0.5, 1.0));
    await _applySpeed();
    await (await SharedPreferences.getInstance()).setDouble(_speedKey, state.speed);
  }

  /// R6-2: waits [seconds] before an ayah or the range plays again; remembered.
  Future<void> setGap(int seconds) async {
    state = state.copyWith(gap: seconds.clamp(0, 30));
    await (await SharedPreferences.getInstance()).setInt(_gapKey, state.gap);
  }

  /// R6-2: how many times the memorise range plays (0: until stopped).
  void setLoops(int loops) => state = state.copyWith(rangeLoops: loops.clamp(0, 100));

  Future<void> _applySpeed() async {
    if (_player case final AyahSpeedControl p when _playerSpeed != state.speed) {
      _playerSpeed = state.speed;
      await p.setSpeed(state.speed);
    }
  }

  /// R6-2, memorising: plays [range] (across surahs if it says so)
  /// [loops] times (0: until stopped), each ayah [each] times, with the
  /// remembered speed and pause between repeats.
  Future<void> playRange(AyahRange range, {int loops = 1, int each = 1}) async {
    final quran = await ref.read(quranProvider.future);
    final fs = range.fromSurah.clamp(1, 114), t = range.toSurah.clamp(1, 114), ts = t < fs ? fs : t;
    final fa = range.fromAyah.clamp(1, quran.surah(fs).ayahCount);
    var ta = range.toAyah.clamp(1, quran.surah(ts).ayahCount);
    if (ts == fs && ta < fa) ta = fa;
    if (state.span == null) _barRepeat = state.repeat;
    _gen++;
    _replayOnResume = false;
    state = QuranAudioState(
      surah: fs,
      ayah: fa,
      lastAyah: quran.surah(fs).ayahCount,
      playing: true,
      repeat: each.clamp(1, 50),
      reciterId: state.reciterId,
      sleepAt: state.sleepAt,
      sleepAtEnd: state.sleepAtEnd,
      span: AyahRange(fromSurah: fs, fromAyah: fa, toSurah: ts, toAyah: ta),
      rangeLoops: loops.clamp(0, 100),
      speed: state.speed,
      gap: state.gap,
    );
    await _playCurrent();
  }

  /// Plays one ayah, once, and stops.
  Future<void> playAyah(int surah, int ayah) => playRange(AyahRange.inSurah(surah, ayah, ayah));

  /// Plays one ayah [times] times and stops.
  Future<void> repeatAyah(int surah, int ayah, int times) =>
      playRange(AyahRange.inSurah(surah, ayah, ayah), each: times);

  /// Starts playing [surah] from [ayah].
  Future<void> start(int surah, int ayah) async {
    final quran = await ref.read(quranProvider.future);
    _gen++;
    _replayOnResume = false;
    state = QuranAudioState(
      surah: surah,
      ayah: ayah,
      lastAyah: quran.surah(surah).ayahCount,
      playing: true,
      repeat: state.span == null ? state.repeat : _barRepeat,
      reciterId: state.reciterId,
      sleepAt: state.sleepAt,
      sleepAtEnd: state.sleepAtEnd,
      speed: state.speed,
      gap: state.gap,
    );
    await _playCurrent();
  }

  /// Plays ayahs [from] to [to] of the current surah [loops] times, from [from].
  Future<void> setRange(int from, int to, int loops) async {
    if (!state.active) return;
    final a = from.clamp(1, state.lastAyah), b = to.clamp(a, state.lastAyah);
    _gen++;
    _replayOnResume = false;
    state = state.copyWith(
        range: () => (a, b), span: () => null, rangeLoops: loops.clamp(1, 100), rangeDone: 0, ayah: a, played: 0);
    await _playCurrent();
  }

  void clearRange() => state = state.copyWith(range: () => null, rangeLoops: 1, rangeDone: 0);

  /// Stops after [after] (null: no timer), or at the end of the surah.
  void setSleep({Duration? after, bool atEnd = false}) {
    _sleep?.cancel();
    _sleep = after == null ? null : Timer(after, stop);
    state = state.copyWith(sleepAt: () => after == null ? null : clock.now().add(after), sleepAtEnd: atEnd);
  }

  Future<void> _playCurrent() async {
    final s = state.surah, a = state.ayah;
    if (s == null || a == null) return;
    final side = await ref.read(readSideProvider.future);
    final reciter = _reciter(side.reciters);
    if (!side.audio || reciter == null) {
      state = state.copyWith(playing: false, error: 'Listening is turned off.');
      return;
    }
    final quran = await ref.read(quranProvider.future);
    final n = quran.surah(s).firstIndex + a;
    state = state.copyWith(playing: true, reciterId: reciter.id);
    unawaited(ref.read(listenPlaceProvider.notifier).set(s, a));
    _loading++;
    _completed = false;
    try {
      _p;
      await _applySpeed();
      await _p.play(reciter.urlFor(s, a, n));
    } catch (_) {
      state = state.copyWith(playing: false, error: 'Could not play. Check your connection and try again.');
    } finally {
      _loading--;
    }
  }

  /// B-408: the player stopped or started by itself. A phone call (or
  /// another app) took the sound: show paused, so the bar and the
  /// notification say so and one tap resumes. The phone gave it back
  /// (Android does after a short call): show playing again. Ignored while an
  /// ayah loads or has just finished, when the player is between ayahs.
  void _soundChanged(bool playing) {
    if (!ref.mounted || !state.active || _loading > 0 || _completed) return;
    if (!playing && state.playing) {
      state = state.copyWith(playing: false);
    } else if (playing && !state.playing) {
      state = state.copyWith(playing: true);
    }
  }

  Future<void> _finished() async {
    if (!state.active || !state.playing) return;
    final gen = _gen;
    final played = state.played + 1;
    if (played < state.repeat) {
      state = state.copyWith(played: played);
      await _again(gen);
    } else if (state.span case final span?) {
      final s = state.surah!, a = state.ayah!;
      final atEnd = s > span.toSurah || (s == span.toSurah && a >= span.toAyah);
      if (!atEnd) {
        final n = _after(s, a);
        if (n == null) return stop();
        await _go(n.$1, n.$2);
        await _playCurrent();
      } else if ((state.rangeLoops == 0 || state.rangeDone + 1 < state.rangeLoops) && !state.sleepAtEnd) {
        await _go(span.fromSurah, span.fromAyah, rangeDone: state.rangeDone + 1);
        await _again(gen);
      } else {
        await stop();
      }
    } else if (state.range case (final from, final to)? when state.ayah! >= to) {
      if (state.rangeDone + 1 < state.rangeLoops && !state.sleepAtEnd) {
        state = state.copyWith(ayah: from, played: 0, rangeDone: state.rangeDone + 1);
        await _again(gen);
      } else {
        await stop();
      }
    } else if (state.ayah! < state.lastAyah) {
      state = state.copyWith(ayah: state.ayah! + 1, played: 0);
      await _playCurrent();
    } else {
      await stop();
    }
  }

  /// Plays the current ayah again after the pause between repeats, unless
  /// something else was asked meanwhile. Paused during the wait: Play
  /// plays it.
  Future<void> _again(int gen) async {
    if (state.gap > 0) {
      await ref.read(quranGapWaitProvider)(Duration(seconds: state.gap));
      if (!ref.mounted || gen != _gen || !state.active) return;
      if (!state.playing) {
        _replayOnResume = true;
        return;
      }
    }
    await _playCurrent();
  }

  /// Moves to [surah]:[ayah] (another surah too), from its first play.
  Future<void> _go(int surah, int ayah, {int? rangeDone}) async {
    final count = surah == state.surah ? state.lastAyah : (await ref.read(quranProvider.future)).surah(surah).ayahCount;
    state = state.copyWith(surah: surah, lastAyah: count, ayah: ayah, played: 0, rangeDone: rangeDone);
  }

  /// The ayah after [s]:[a]: the next surah's first in a range that
  /// crosses surahs; null at the end.
  (int, int)? _after(int s, int a) {
    final span = state.span;
    if (span != null && (s > span.toSurah || (s == span.toSurah && a >= span.toAyah))) return null;
    if (a < state.lastAyah) return (s, a + 1);
    if (span != null && s < span.toSurah) return (s + 1, 1);
    return null;
  }

  /// The ayah before [s]:[a], back into the previous surah within a range.
  Future<(int, int)?> _before(int s, int a) async {
    final span = state.span;
    if (span != null && (s < span.fromSurah || (s == span.fromSurah && a <= span.fromAyah))) return null;
    if (a > 1) return (s, a - 1);
    if (span != null && s > span.fromSurah) {
      return (s - 1, (await ref.read(quranProvider.future)).surah(s - 1).ayahCount);
    }
    return null;
  }

  Future<void> togglePause() => state.playing ? pause() : resume();

  @override
  Future<void> pause() async {
    if (!state.active || !state.playing) return;
    state = state.copyWith(playing: false);
    await _p.pause();
  }

  @override
  Future<void> resume() async {
    if (!state.active || state.playing) return;
    state = state.copyWith(playing: true);
    if (_replayOnResume) {
      _replayOnResume = false;
      await _playCurrent();
      return;
    }
    await _p.resume();
  }

  @override
  Future<void> next() async {
    if (!state.active) return;
    final n = _after(state.surah!, state.ayah!);
    if (n == null) return;
    _gen++;
    _replayOnResume = false;
    await _go(n.$1, n.$2);
    await _playCurrent();
  }

  @override
  Future<void> previous() async {
    if (!state.active) return;
    final b = await _before(state.surah!, state.ayah!);
    if (b == null) return;
    _gen++;
    _replayOnResume = false;
    await _go(b.$1, b.$2);
    await _playCurrent();
  }

  @override
  Future<void> stop() async {
    _sleep?.cancel();
    _sleep = null;
    _gen++;
    _replayOnResume = false;
    // A one-ayah or memorise play sets its own repeat; the bar's own
    // choice comes back after it.
    final repeat = state.span == null ? state.repeat : _barRepeat;
    state = QuranAudioState(repeat: repeat, reciterId: state.reciterId, speed: state.speed, gap: state.gap);
    await _player?.stop();
  }
}

final quranAudioProvider = NotifierProvider<QuranAudioController, QuranAudioState>(QuranAudioController.new);

const _listenPlaceKey = 'reader.listenPlace';

/// R6-2: the last ayah listened to (surah, ayah), so a surah's card can
/// offer "Continue from ayah N".
class ListenPlace extends Notifier<(int, int)?> {
  @override
  (int, int)? build() {
    unawaited(SharedPreferences.getInstance().then((p) {
      final at = AyahRef.parse(p.getString(_listenPlaceKey));
      if (at != null && ref.mounted && state == null) state = (at.surah, at.ayah);
    }));
    return null;
  }

  Future<void> set(int surah, int ayah) async {
    if (state == (surah, ayah)) return;
    state = (surah, ayah);
    await (await SharedPreferences.getInstance()).setString(_listenPlaceKey, '$surah:$ayah');
  }
}

final listenPlaceProvider = NotifierProvider<ListenPlace, (int, int)?>(ListenPlace.new);
