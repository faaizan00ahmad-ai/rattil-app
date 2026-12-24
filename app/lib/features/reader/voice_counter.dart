import 'dart:async';

import '../../core/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart' as ph;
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'tasbeeh_phrases.dart';

/// Whether the phone can listen.
enum VoiceReady { ready, denied, unavailable }

/// The phone's speech recogniser, behind an interface so tests can use a
/// fake one. Nothing is recorded: words and levels arrive while listening
/// and are dropped once counted.
abstract class DhikrRecognizer {
  /// Asks for the microphone (and, on iPhone, speech recognition).
  Future<VoiceReady> prepare();

  /// An Arabic locale the phone recognises ("ar-SA" first), or null.
  Future<String?> arabicLocale();

  /// Listens once until the person pauses; [onStopped] when it ends.
  Future<void> listen({
    String? localeId,
    required void Function(String words, bool done) onWords,
    required void Function(double level) onLevel,
    required void Function() onStopped,
  });

  Future<void> stop();
}

/// The `speech_to_text` plugin.
class PluginRecognizer implements DhikrRecognizer {
  final _speech = SpeechToText();
  void Function()? _onStopped;

  @override
  Future<VoiceReady> prepare() async {
    try {
      final ok = await _speech.initialize(
        onStatus: (s) {
          if (s == SpeechToText.doneStatus || s == SpeechToText.notListeningStatus) _onStopped?.call();
        },
        onError: (_) => _onStopped?.call(),
      );
      if (ok) return VoiceReady.ready;
      return await _speech.hasPermission ? VoiceReady.unavailable : VoiceReady.denied;
    } catch (_) {
      return VoiceReady.unavailable;
    }
  }

  @override
  Future<String?> arabicLocale() async {
    final ids = [for (final l in await _speech.locales()) l.localeId];
    String norm(String s) => s.replaceAll('_', '-').toLowerCase();
    return ids.where((i) => norm(i) == 'ar-sa').firstOrNull ?? ids.where((i) => norm(i).startsWith('ar')).firstOrNull;
  }

  @override
  Future<void> listen({
    String? localeId,
    required void Function(String words, bool done) onWords,
    required void Function(double level) onLevel,
    required void Function() onStopped,
  }) async {
    _onStopped = onStopped;
    await _speech.listen(
      onResult: (SpeechRecognitionResult r) => onWords(r.recognizedWords, r.finalResult),
      onSoundLevelChange: onLevel,
      listenOptions: SpeechListenOptions(
        localeId: localeId,
        partialResults: true,
        listenMode: ListenMode.dictation,
        cancelOnError: true,
        listenFor: const Duration(minutes: 1),
        pauseFor: const Duration(seconds: 8),
      ),
    );
  }

  @override
  Future<void> stop() async {
    _onStopped = null;
    await _speech.stop();
  }
}

final dhikrRecognizerProvider = Provider<DhikrRecognizer>((ref) => PluginRecognizer());

/// Opens the app's page in the phone's settings (to allow the microphone).
final openPhoneSettingsProvider = Provider<Future<void> Function()>((ref) => () async {
      await ph.openAppSettings();
    });

/// Voice counting works in the phone apps only.
final voiceSupportedProvider = Provider<bool>((ref) => !kIsWeb);

enum VoiceMode { off, starting, words, sounds }

enum VoiceProblem { none, denied, noArabic, unavailable }

class VoiceState {
  const VoiceState({this.mode = VoiceMode.off, this.problem = VoiceProblem.none});
  final VoiceMode mode;
  final VoiceProblem problem;
  bool get on => mode != VoiceMode.off;
}

/// Counts the chosen phrase by voice: by words (an Arabic recogniser) or,
/// where the phone has none, by sound ("Count each phrase I say").
class VoiceCounter extends Notifier<VoiceState> {
  PhraseMatcher? _matcher;
  final _bursts = BurstCounter();
  String? _locale;
  void Function()? _onCount;
  DateTime _lastHeard = DateTime(0);

  /// Voice counting stops by itself after this long without a count.
  static const quietLimit = Duration(minutes: 2);

  void _counted() {
    _lastHeard = clock.now();
    _onCount?.call();
  }
  int _session = 0;

  /// The recogniser once voice counting has been used.
  DhikrRecognizer? _active;

  @override
  VoiceState build() {
    ref.onDispose(() {
      final r = _active;
      if (r != null) unawaited(r.stop());
    });
    return const VoiceState();
  }

  DhikrRecognizer get _recognizer {
    final DhikrRecognizer r = _active ?? ref.read<DhikrRecognizer>(dhikrRecognizerProvider);
    _active = r;
    return r;
  }

  /// The phrase to listen for changed (a new pick, or the next Tasbeeh
  /// Fatimah step).
  void listenFor(List<String> keys) {
    _matcher?.keys = keys;
    _matcher?.restart();
  }

  /// Starts counting by words; falls back to asking about sounds when the
  /// phone has no Arabic recogniser.
  Future<void> start({required List<String> keys, required void Function() onCount}) async {
    if (state.on) return;
    _onCount = onCount;
    state = const VoiceState(mode: VoiceMode.starting);
    final ready = await _recognizer.prepare();
    if (!ref.mounted) return;
    if (ready != VoiceReady.ready) {
      state = VoiceState(problem: ready == VoiceReady.denied ? VoiceProblem.denied : VoiceProblem.unavailable);
      return;
    }
    _locale = await _recognizer.arabicLocale();
    if (!ref.mounted) return;
    if (_locale == null) {
      state = const VoiceState(problem: VoiceProblem.noArabic);
      return;
    }
    _matcher = PhraseMatcher(keys);
    _lastHeard = clock.now();
    state = const VoiceState(mode: VoiceMode.words);
    await _listen();
  }

  /// "Count each phrase I say": one burst of voice and a pause is +1.
  Future<void> startSounds({required void Function() onCount}) async {
    _onCount = onCount;
    state = const VoiceState(mode: VoiceMode.starting);
    final ready = await _recognizer.prepare();
    if (!ref.mounted) return;
    if (ready != VoiceReady.ready) {
      state = VoiceState(problem: ready == VoiceReady.denied ? VoiceProblem.denied : VoiceProblem.unavailable);
      return;
    }
    _bursts.reset();
    _locale = null;
    _lastHeard = clock.now();
    state = const VoiceState(mode: VoiceMode.sounds);
    await _listen();
  }

  Future<void> _listen() async {
    final session = ++_session;
    final words = state.mode == VoiceMode.words;
    await _recognizer.listen(
      localeId: _locale,
      onWords: (text, done) {
        if (session != _session || !words) return;
        final added = _matcher?.heard(text, done: done) ?? 0;
        for (var i = 0; i < added; i++) {
          _counted();
        }
      },
      onLevel: (level) {
        if (session != _session || words) return;
        if (_bursts.add(level, clock.now())) _counted();
      },
      onStopped: () {
        // The recogniser stops after a pause: listen again while on.
        if (session != _session || !ref.mounted || !state.on) return;
        if (clock.now().difference(_lastHeard) >= quietLimit) {
          unawaited(stop());
          return;
        }
        _matcher?.restart();
        // Straight back to listening, so little is missed between sessions.
        Timer(const Duration(milliseconds: 40), () {
          if (session == _session && ref.mounted && state.on) unawaited(_listen());
        });
      },
    );
  }

  Future<void> stop() async {
    _session++;
    _onCount = null;
    final r = _active;
    if (r == null) return;
    if (state.on) state = const VoiceState();
    await r.stop();
  }

  void dismiss() => state = const VoiceState();
}

final voiceCounterProvider = NotifierProvider<VoiceCounter, VoiceState>(VoiceCounter.new);
