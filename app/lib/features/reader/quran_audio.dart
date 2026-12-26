import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/clock.dart';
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

class JustAudioAyahPlayer implements AyahAudioPlayer {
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

  bool get active => surah != null && ayah != null;
  bool isPlaying(int s, int a) => surah == s && ayah == a;

  QuranAudioState copyWith({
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
  }) =>
      QuranAudioState(
        surah: surah,
        ayah: ayah ?? this.ayah,
        lastAyah: lastAyah,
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
      );
}

const _reciterKey = 'reader.reciter';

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
    ));
  }

  Future<void> _loadReciter() async {
    final id = (await SharedPreferences.getInstance()).getString(_reciterKey);
    if (id != null && ref.mounted) state = state.copyWith(reciterId: id);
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

  /// Starts playing [surah] from [ayah].
  Future<void> start(int surah, int ayah) async {
    final quran = await ref.read(quranProvider.future);
    state = QuranAudioState(
      surah: surah,
      ayah: ayah,
      lastAyah: quran.surah(surah).ayahCount,
      playing: true,
      repeat: state.repeat,
      reciterId: state.reciterId,
      sleepAt: state.sleepAt,
      sleepAtEnd: state.sleepAtEnd,
    );
    await _playCurrent();
  }

  /// Plays ayahs [from] to [to] of the current surah [loops] times, from [from].
  Future<void> setRange(int from, int to, int loops) async {
    if (!state.active) return;
    final a = from.clamp(1, state.lastAyah), b = to.clamp(a, state.lastAyah);
    state = state.copyWith(range: () => (a, b), rangeLoops: loops.clamp(1, 100), rangeDone: 0, ayah: a, played: 0);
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
    _loading++;
    _completed = false;
    try {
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
    final played = state.played + 1;
    if (played < state.repeat) {
      state = state.copyWith(played: played);
      await _playCurrent();
    } else if (state.range case (final from, final to)? when state.ayah! >= to) {
      if (state.rangeDone + 1 < state.rangeLoops && !state.sleepAtEnd) {
        state = state.copyWith(ayah: from, played: 0, rangeDone: state.rangeDone + 1);
        await _playCurrent();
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
    await _p.resume();
  }

  @override
  Future<void> next() async {
    if (!state.active || state.ayah! >= state.lastAyah) return;
    state = state.copyWith(ayah: state.ayah! + 1, played: 0);
    await _playCurrent();
  }

  @override
  Future<void> previous() async {
    if (!state.active || state.ayah! <= 1) return;
    state = state.copyWith(ayah: state.ayah! - 1, played: 0);
    await _playCurrent();
  }

  @override
  Future<void> stop() async {
    _sleep?.cancel();
    _sleep = null;
    state = QuranAudioState(repeat: state.repeat, reciterId: state.reciterId);
    await _player?.stop();
  }
}

final quranAudioProvider = NotifierProvider<QuranAudioController, QuranAudioState>(QuranAudioController.new);
