import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/clock.dart';
import '../../../core/formats.dart';
import '../../../core/roles.dart';
import '../../../core/router.dart';
import '../../../core/session.dart';
import '../../../core/theme.dart';
import '../../../data/companion/companion_prefs.dart';
import '../../../data/companion/fajr_alarm.dart';
import '../../../data/companion/fajr_alarm_controller.dart';
import '../../../data/companion/fajr_alarm_ring.dart';
import '../prayer_screen.dart';
import 'fajr_alarm_screen.dart';
import 'wake_vision.dart';

/// Plays the alarm sound inside the app where the phone does not ring it
/// (iPhone). Tests use a silent one.
abstract class InAppAlarmSound {
  Future<void> start(String? asset);
  Future<void> stop();
}

class _JustAudioSound implements InAppAlarmSound {
  AudioPlayer? _p;
  @override
  Future<void> start(String? asset) async {
    try {
      final p = _p ??= AudioPlayer();
      await p.setAsset(asset ?? AlarmSound.chime.asset!);
      await p.setLoopMode(LoopMode.one);
      unawaited(p.play());
    } catch (_) {}
  }

  @override
  Future<void> stop() async {
    try {
      await _p?.stop();
      await _p?.dispose();
    } catch (_) {}
    _p = null;
  }
}

class SilentSound implements InAppAlarmSound {
  int starts = 0;
  @override
  Future<void> start(String? asset) async => starts++;
  @override
  Future<void> stop() async {}
}

final inAppAlarmSoundProvider = Provider<InAppAlarmSound>((ref) => !kIsWeb && Platform.isIOS ? _JustAudioSound() : SilentSound());

/// Sits over the whole app. When a Fajr alarm rings (or, on iPhone, when
/// the app opens while a ring is due) it shows the wake-up check over
/// everything, and nothing else can be used until it is done.
class FajrAlarmGate extends ConsumerStatefulWidget {
  const FajrAlarmGate({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<FajrAlarmGate> createState() => _FajrAlarmGateState();
}

class _FajrAlarmGateState extends ConsumerState<FajrAlarmGate> with WidgetsBindingObserver {
  StreamSubscription<bool>? _ring;
  bool _showing = false;
  bool _on = false;

  /// The short adhan gives way to the soft chime after [adhanRingLimit].
  Timer? _soften;

  /// Checks a moment after the ringing stops: a brief stop while the sound
  /// changes is not a stop.
  Timer? _settle;

  @override
  void initState() {
    super.initState();
    _on = ref.read(fajrAlarmSupportedProvider);
    if (!_on) return;
    WidgetsBinding.instance.addObserver(this);
    _ring = ref.read(fajrRingerProvider).ringing.listen(_onRinging, onError: (_) {});
    unawaited(_checkDue());
  }

  void _onRinging(bool r) {
    _settle?.cancel();
    if (r) {
      _show();
      _soften ??= ref.read(fajrAlarmProvider).settings.sound == AlarmSound.adhan
          ? Timer(adhanRingLimit, () => unawaited(_softenNow()))
          : null;
      return;
    }
    _settle = Timer(const Duration(seconds: 4), () => unawaited(_stoppedOutside()));
  }

  Future<void> _softenNow() async {
    try {
      await ref.read(fajrRingerProvider).soften(ref.read(fajrAlarmProvider).settings);
    } catch (_) {}
  }

  /// Stop on the notification (or a swipe) silenced it while the app was
  /// open or asleep: close the ringing screen and record it.
  Future<void> _stoppedOutside() async {
    if (!mounted) return;
    final ringer = ref.read(fajrRingerProvider);
    if (await ringer.isRinging()) return;
    _soften?.cancel();
    _soften = null;
    if (!mounted) return;
    final c = ref.read(fajrAlarmProvider.notifier);
    if (ref.read(fajrAlarmProvider).dueRing(clock.now().toUtc()) == null) return; // stopped in the app
    await c.stoppedOutside();
    if (mounted && _showing) setState(() => _showing = false);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) unawaited(_checkDue());
  }

  Future<void> _checkDue() async {
    final c = ref.read(fajrAlarmProvider.notifier);
    await c.ready();
    if (!mounted) return;
    final ringer = ref.read(fajrRingerProvider);
    final a = ref.read(fajrAlarmProvider);
    final now = clock.now().toUtc();
    final dueAt = a.dueRing(now);
    final due = dueAt != null;
    // A ring takes a few seconds to become audible: only a ring that came
    // due a while ago and is silent was stopped.
    if (ringer.trueAlarm && due && !a.settings.needsPhoto && now.difference(dueAt) > const Duration(minutes: 1)) {
      // Android, Tap Stop: the phone rings the alarm itself. Not ringing
      // any more means it was stopped from the notification.
      bool ringing;
      try {
        ringing = await ringer.isRinging();
      } catch (_) {
        ringing = true;
      }
      if (!mounted) return;
      if (!ringing) {
        await c.stoppedOutside();
        return;
      }
    }
    if (due) _show();
  }

  void _show() {
    if (!mounted || _showing) return;
    setState(() => _showing = true);
  }

  @override
  void dispose() {
    if (_on) WidgetsBinding.instance.removeObserver(this);
    _soften?.cancel();
    _settle?.cancel();
    unawaited(_ring?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_showing) return widget.child;
    return Stack(children: [
      widget.child,
      Positioned.fill(
        child: HeroControllerScope.none(
          child: Navigator(
            onGenerateRoute: (_) => PageRouteBuilder<void>(
              pageBuilder: (_, _, _) => FajrRingFlow(onClosed: () {
                _soften?.cancel();
                _soften = null;
                setState(() => _showing = false);
              }),
            ),
          ),
        ),
      ),
    ]);
  }
}

enum RingStep { ringing, camera, code, done }

/// The ringing screen, then the camera check, the safety code if needed,
/// and "Fajr at 5:32 AM · Pray now".
class FajrRingFlow extends ConsumerStatefulWidget {
  const FajrRingFlow({super.key, required this.onClosed, this.initialStep = RingStep.ringing});
  final VoidCallback onClosed;
  final RingStep initialStep;

  @override
  ConsumerState<FajrRingFlow> createState() => FajrRingFlowState();
}

class FajrRingFlowState extends ConsumerState<FajrRingFlow> {
  /// A try is this long; after it a frame-by-frame miss counts as one failed try.
  static const tryLength = Duration(seconds: 20);

  late RingStep _step = widget.initialStep;
  WakeVision? _vision;
  StreamSubscription<WakeFrame>? _sub;
  WakeMatcher? _matcher;
  SafetyExit? _exit;
  DateTime? _tryStarted;
  Timer? _tick;
  Timer? _soften;
  String? _cameraError;
  final _code = TextEditingController();
  late final InAppAlarmSound _sound;

  RingStep get step => _step;
  SafetyExit? get safetyExit => _exit;

  @override
  void initState() {
    super.initState();
    _sound = ref.read(inAppAlarmSoundProvider);
    if (!ref.read(fajrRingerProvider).trueAlarm) {
      final sound = ref.read(fajrAlarmProvider).settings.sound;
      unawaited(_sound.start(sound == AlarmSound.mine ? AlarmSound.chime.asset : sound.asset));
      // The short adhan gives way to the soft chime.
      if (sound == AlarmSound.adhan) {
        _soften = Timer(adhanRingLimit, () {
          if (mounted && _step != RingStep.done) unawaited(_sound.start(AlarmSound.chime.asset));
        });
      }
    }
    if (_step == RingStep.camera) unawaited(_openCamera());
  }

  @override
  void dispose() {
    _tick?.cancel();
    _soften?.cancel();
    unawaited(_sub?.cancel());
    unawaited(_vision?.dispose());
    unawaited(_sound.stop());
    _code.dispose();
    super.dispose();
  }

  Future<void> _openCamera() async {
    final a = ref.read(fajrAlarmProvider);
    setState(() {
      _step = RingStep.camera;
      _exit ??= SafetyExit(startedAt: clock.now());
      _matcher = WakeMatcher(a.photo.vectors, a.settings.strictness);
      _tryStarted = clock.now();
    });
    _tick ??= Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
    final v = _vision ??= ref.read(wakeVisionProvider)();
    final err = await v.start(torch: true);
    if (!mounted) return;
    setState(() => _cameraError = err);
    _sub ??= v.frames.listen(_onFrame);
  }

  void _onTick() {
    if (!mounted || _step != RingStep.camera) return;
    final now = clock.now();
    final started = _tryStarted;
    if (started != null && !now.isBefore(started.add(tryLength))) countFailedTry();
    setState(() {});
  }

  /// A try ran out without a match.
  void countFailedTry() {
    _exit?.failedTries++;
    _matcher?.reset();
    _tryStarted = clock.now();
    if (mounted) setState(() {});
  }

  void _onFrame(WakeFrame f) {
    final m = _matcher;
    if (m == null || _step != RingStep.camera || !mounted) return;
    final hit = m.feed(f.vector);
    setState(() {});
    if (hit) unawaited(_finish(StopHow.photo));
  }

  Future<void> _finish(StopHow how) async {
    _tick?.cancel();
    _soften?.cancel();
    // Called from inside a frame: let the camera close in the background.
    unawaited(_sub?.cancel());
    _sub = null;
    unawaited(_vision?.dispose());
    _vision = null;
    unawaited(_sound.stop());
    await ref.read(fajrAlarmProvider.notifier).dismiss(how: how);
    if (mounted) setState(() => _step = RingStep.done);
  }

  Future<void> _snooze() async {
    if (await ref.read(fajrAlarmProvider.notifier).snooze()) {
      await _sound.stop();
      widget.onClosed();
    }
  }

  void _openPrayer() {
    final role = ref.read(sessionProvider)?.role;
    if (role == AppRole.parent || role == AppRole.learner || role == AppRole.reader) {
      widget.onClosed();
      ref.read(routerProvider).go('${role!.homePath}?space=dhikr&tab=Prayer');
    } else {
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PrayerTimesScreen()));
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
        // Back does not stop the alarm.
        canPop: _step == RingStep.done,
        child: switch (_step) {
          RingStep.ringing => _ringing(context),
          RingStep.camera => _camera(context),
          RingStep.code => _codePage(context),
          RingStep.done => _done(context),
        },
      );

  DateTime get _fajr => todaysFajr(ref.read(companionPrefsProvider), clock.now());

  Widget _dark({required List<Widget> children}) => Scaffold(
        backgroundColor: RattilColors.ink,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
          ),
        ),
      );

  Widget _ringing(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final now = clock.now();
    final a = ref.watch(fajrAlarmProvider);
    final canSnooze = a.canSnooze(now.toUtc());
    // The photo check needs a tested photo; without one it stops with Stop.
    final photo = a.settings.needsPhoto && a.photo.verified;
    const white = TextStyle(color: Colors.white);
    return _dark(children: [
      const Spacer(),
      const Icon(Icons.alarm, size: 48, color: Colors.white),
      const SizedBox(height: 12),
      Text(localTime(now), key: const ValueKey('ring-clock'), textAlign: TextAlign.center,
          style: text.headlineLarge?.copyWith(color: Colors.white, fontSize: 56)),
      Text('Fajr alarm', textAlign: TextAlign.center, style: text.titleLarge?.merge(white)),
      Text('Fajr at ${localTime(_fajr)}', textAlign: TextAlign.center, style: text.bodyMedium?.copyWith(color: Colors.white70)),
      const Spacer(),
      Text(photo ? 'To stop it, show the camera your wake-up photo.' : 'Tap Stop to turn the alarm off.', textAlign: TextAlign.center,
          style: text.bodySmall?.copyWith(color: Colors.white70)),
      const SizedBox(height: 12),
      if (photo)
        FilledButton(
          key: const ValueKey('ring-up'),
          style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: RattilColors.ink, minimumSize: const Size.fromHeight(56)),
          onPressed: _openCamera,
          child: const Text("I'm up"),
        )
      else
        FilledButton(
          key: const ValueKey('ring-stop'),
          style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: RattilColors.ink, minimumSize: const Size.fromHeight(56)),
          onPressed: () => _finish(StopHow.tap),
          child: const Text('Stop'),
        ),
      if (canSnooze) ...[
        const SizedBox(height: 8),
        TextButton(
          key: const ValueKey('ring-snooze'),
          style: TextButton.styleFrom(foregroundColor: Colors.white),
          onPressed: _snooze,
          child: const Text('Snooze 5 minutes (once)'),
        ),
      ],
    ]);
  }

  Widget _camera(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final m = _matcher;
    final exit = _exit;
    final now = clock.now();
    // No camera (refused or broken): the code at once.
    final offered = _cameraError != null || (exit != null && exit.offered(now));
    final tries = exit?.failedTries ?? 0;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(fit: StackFit.expand, children: [
        if (_cameraError == null && _vision != null) _vision!.preview(),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Glass(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(_cameraError ?? 'Show the camera your wake-up photo', key: const ValueKey('camera-status'), style: text.titleMedium),
                  Text(
                    tries == 0 ? 'Fill the frame and hold still.' : 'Not yet (${plural(tries, 'try', 'tries')}). Move closer and turn on the light.',
                    style: text.bodySmall,
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      key: const ValueKey('camera-match-bar'),
                      value: m == null ? 0 : m.run / m.strictness.frames,
                      minHeight: 6,
                    ),
                  ),
                ]),
              ),
              const Spacer(),
              if (offered)
                FilledButton(
                  key: const ValueKey('camera-code'),
                  style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: RattilColors.ink),
                  onPressed: () => setState(() => _step = RingStep.code),
                  child: const Text('Type this code instead'),
                ),
            ]),
          ),
        ),
      ]),
    );
  }

  Widget _codePage(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final exit = _exit!;
    final ok = exit.accepts(_code.text);
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: const Text('Type this code'),
        actions: [
          TextButton(onPressed: () => setState(() => _step = RingStep.camera), child: const Text('Camera')),
        ],
      ),
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.fromLTRB(pageGutter, 4, pageGutter, 16), children: [
          Text('Type it exactly to stop the alarm.', style: text.bodySmall),
          const SizedBox(height: 12),
          Glass(
            child: Text(
              groupedCode(exit.code),
              key: const ValueKey('safety-code'),
              textAlign: TextAlign.center,
              style: text.headlineSmall?.copyWith(fontFeatures: const [FontFeature.tabularFigures()], letterSpacing: 2),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('safety-input'),
            controller: _code,
            autocorrect: false,
            enableSuggestions: false,
            enableInteractiveSelection: false,
            textCapitalization: TextCapitalization.characters,
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp('[A-Za-z0-9 ]')), LengthLimitingTextInputFormatter(15)],
            decoration: const InputDecoration(hintText: 'Type the code here'),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          FilledButton(
            key: const ValueKey('safety-stop'),
            onPressed: ok ? () => _finish(StopHow.code) : null,
            child: const Text('Stop the alarm'),
          ),
        ]),
      ),
    );
  }

  Widget _done(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Spacer(),
            const Icon(Icons.check_circle_outline, size: 56, color: RattilColors.good),
            const SizedBox(height: 12),
            Text('Fajr at ${localTime(_fajr)} · Pray now', key: const ValueKey('done-fajr'), textAlign: TextAlign.center, style: text.headlineSmall),
            const SizedBox(height: 6),
            Text('The alarm is off. The next one is set.', textAlign: TextAlign.center, style: text.bodySmall),
            const Spacer(),
            FilledButton(key: const ValueKey('done-prayer'), onPressed: _openPrayer, child: const Text('Prayer times')),
            const SizedBox(height: 8),
            OutlinedButton(key: const ValueKey('done-close'), onPressed: widget.onClosed, child: const Text('Close')),
          ]),
        ),
      ),
    );
  }
}
