import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart' show debugPrint, defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// What the phone's media controls can ask the Quran player to do: the
/// notification, the lock screen, and headset or Bluetooth buttons.
abstract class QuranMediaCommands {
  Future<void> resume();
  Future<void> pause();
  Future<void> next();
  Future<void> previous();
  Future<void> stop();
}

/// What the phone shows about the recitation.
class QuranNowPlaying {
  const QuranNowPlaying({
    required this.surah,
    required this.ayah,
    required this.surahName,
    required this.lastAyah,
    required this.playing,
    this.reciter,
    this.detail,
  });
  final int surah;
  final int ayah;
  final String surahName;
  final int lastAyah;
  final bool playing;
  final String? reciter;

  /// R6-2, memorising: "play 2 of 3 · round 1 of 5 · 0.75×".
  final String? detail;

  String get title => surahName;
  String get subtitle => 'Ayah $ayah';

  /// The second line: "Ayah 5 · Mishary Alafasy", or while memorising
  /// "Ayah 5 · play 2 of 3 · round 1 of 5 · Mishary Alafasy".
  String get line => [subtitle, ?detail, ?reciter].join(' · ');
}

/// The phone's media session for the Quran player. Null in tests, on the
/// web and wherever the plugin could not start: the player then works
/// only while the app is open.
abstract class QuranMediaSession {
  void attach(QuranMediaCommands commands);
  void detach(QuranMediaCommands commands);

  /// Shows (or updates) the notification; null removes it.
  void show(QuranNowPlaying? now);
}

final quranMediaSessionProvider = Provider<QuranMediaSession?>((ref) => null);

/// The media notification on Android (with Previous, Play/Pause, Next and
/// Stop) and Now Playing on iPhone, through audio_service. The audio itself
/// stays in just_audio; this only mirrors it and passes the buttons on.
class _QuranAudioHandler extends BaseAudioHandler implements QuranMediaSession {
  QuranMediaCommands? _commands;

  /// Stop is an ✕ (ic_media_close), so it reads as "close the player".
  static const _close = MediaControl(androidIcon: 'drawable/ic_media_close', label: 'Stop', action: MediaAction.stop);

  @override
  void attach(QuranMediaCommands commands) => _commands = commands;

  @override
  void detach(QuranMediaCommands commands) {
    if (identical(_commands, commands)) _commands = null;
  }

  @override
  void show(QuranNowPlaying? now) {
    if (now == null) {
      mediaItem.add(null);
      playbackState.add(PlaybackState(processingState: AudioProcessingState.idle, playing: false));
      return;
    }
    mediaItem.add(MediaItem(
      id: 'quran:${now.surah}:${now.ayah}',
      title: now.title,
      album: 'Quran',
      artist: now.line,
      displayTitle: now.title,
      displaySubtitle: now.line,
    ));
    playbackState.add(PlaybackState(
      controls: [
        MediaControl.skipToPrevious,
        now.playing ? MediaControl.pause : MediaControl.play,
        MediaControl.skipToNext,
        _close,
      ],
      systemActions: const {MediaAction.stop, MediaAction.playPause},
      androidCompactActionIndices: const [0, 1, 2],
      processingState: AudioProcessingState.ready,
      playing: now.playing,
    ));
  }

  @override
  Future<void> play() async => _commands?.resume();
  @override
  Future<void> pause() async => _commands?.pause();
  @override
  Future<void> skipToNext() async => _commands?.next();
  @override
  Future<void> skipToPrevious() async => _commands?.previous();

  @override
  Future<void> stop() async {
    final c = _commands;
    if (c != null) {
      await c.stop();
    } else {
      show(null);
    }
  }

  /// Swiping Rattil away while paused ends the player; while it recites,
  /// it keeps reciting (as other players do) until Stop.
  @override
  Future<void> onTaskRemoved() async {
    if (!playbackState.value.playing) await stop();
  }
}

/// Starts the phone's media session; null where there is none (web,
/// desktop) or it failed. Called once from main().
Future<QuranMediaSession?> initQuranMediaSession() async {
  if (kIsWeb || (defaultTargetPlatform != TargetPlatform.android && defaultTargetPlatform != TargetPlatform.iOS)) {
    return null;
  }
  try {
    return await AudioService.init<_QuranAudioHandler>(
      builder: _QuranAudioHandler.new,
      config: const AudioServiceConfig(
        androidNotificationChannelId: 'com.rattil.rattil.quran',
        androidNotificationChannelName: 'Quran recitation',
        androidNotificationChannelDescription: 'Controls for the Quran while it recites',
        // One colour (white on transparent), as Android requires.
        androidNotificationIcon: 'drawable/ic_stat_quran',
        androidNotificationOngoing: true,
        androidStopForegroundOnPause: true,
      ),
    ).timeout(const Duration(seconds: 5));
  } catch (e) {
    debugPrint('Quran media controls unavailable: $e');
    return null;
  }
}
