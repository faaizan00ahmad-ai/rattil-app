import 'dart:async';

import 'package:flutter/services.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme.dart';
import '../../../data/companion/fajr_alarm.dart';
import '../../../data/companion/fajr_alarm_controller.dart';
import '../../../data/companion/fajr_alarm_frames.dart';
import '../../../shared/text_dialog.dart';
import 'wake_vision.dart';

/// "Set my wake-up photo": three photos of one object that does not move
/// (light on, light off, another angle), then "Test it now", which must
/// match before the alarm can be turned on.
class WakePhotoScreen extends ConsumerStatefulWidget {
  const WakePhotoScreen({super.key, this.retake = false});

  /// Start again from photo 1 (otherwise a complete set goes to the test).
  final bool retake;

  @override
  ConsumerState<WakePhotoScreen> createState() => _WakePhotoScreenState();
}

class _WakePhotoScreenState extends ConsumerState<WakePhotoScreen> {
  late final WakeVision _vision = ref.read(wakeVisionProvider)();
  String? _error;
  bool _started = false;
  late int _step; // 0..2: the photos; 3: the test
  WakeMatcher? _matcher;
  StreamSubscription<WakeFrame>? _sub;
  bool _matched = false;
  double _score = 0;

  @override
  void initState() {
    super.initState();
    _step = ref.read(fajrAlarmProvider).photo.complete && !widget.retake ? 3 : 0;
    unawaited(_start());
  }

  Future<void> _start() async {
    final err = await _vision.start(torch: true);
    if (!mounted) return;
    setState(() {
      _error = err;
      _started = true;
    });
    _sub = _vision.frames.listen(_onFrame);
  }

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    unawaited(_vision.dispose());
    super.dispose();
  }

  void _onFrame(WakeFrame f) {
    final m = _matcher;
    if (_step != 3 || _matched || m == null || !mounted) return;
    final hit = m.feed(f.vector);
    setState(() => _score = m.lastScore);
    if (hit) {
      unawaited(HapticFeedback.heavyImpact());
      setState(() => _matched = true);
      unawaited(ref.read(fajrAlarmProvider.notifier).markVerified());
    }
  }

  Future<void> _take() async {
    final messenger = ScaffoldMessenger.of(context);
    final f = _vision.latest;
    if (f == null || f.vector == null) {
      showMessage(messenger, 'Too dark or too plain. Turn on a light, or fill the frame with the object.');
      return;
    }
    final kind = RefKind.values[_step];
    await ref.read(fajrAlarmProvider.notifier).saveReference(
          WakeReference(kind, f.vector!),
          thumbnail: kind == RefKind.lightOn ? rgbToBmp(downscaleRgb(f.rgb, frameSide, 2), frameSide ~/ 2) : null,
        );
    if (!mounted) return;
    setState(() {
      _step++;
      if (_step == 3) _beginTest();
    });
  }

  void _beginTest() {
    final a = ref.read(fajrAlarmProvider);
    _matcher = WakeMatcher(a.photo.vectors, a.settings.strictness);
    _matched = false;
    _score = 0;
  }

  @override
  Widget build(BuildContext context) {
    final a = ref.watch(fajrAlarmProvider);
    final text = Theme.of(context).textTheme;
    if (_step == 3 && _matcher == null && a.photo.complete) _beginTest();
    final testing = _step == 3;
    final m = _matcher;
    return Scaffold(
      appBar: AppBar(title: Text(testing ? 'Test it now' : 'Set my wake-up photo')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(pageGutter, 0, pageGutter, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(
              testing
                  ? (_matched
                      ? 'Matched. You can turn the alarm on.'
                      : 'Point the camera at the object in the small photo.')
                  : 'Photo ${_step + 1} of 3 · ${RefKind.values[_step].label}',
              key: const ValueKey('wake-step'),
              style: text.titleMedium,
            ),
            Text(
              testing ? 'Strictness: ${a.settings.strictness.label}' : RefKind.values[_step].hint,
              style: text.bodySmall,
            ),
            const SizedBox(height: 10),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(24),
                child: Stack(fit: StackFit.expand, children: [
                  _error != null
                      ? ColoredBox(
                          color: const Color(0x14000000),
                          child: Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Text(_error!, key: const ValueKey('wake-camera-error'), textAlign: TextAlign.center),
                            ),
                          ),
                        )
                      : _started
                          ? _vision.preview()
                          : const ColoredBox(color: Colors.black),
                  if (testing && a.photo.thumbnail != null)
                    Positioned(
                      right: 12,
                      top: 12,
                      child: Container(
                        key: const ValueKey('wake-ref-thumb'),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: Colors.white, width: 3),
                          boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 10)],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(11),
                          child: Image.memory(a.photo.thumbnail!, width: 84, height: 84, fit: BoxFit.cover, gaplessPlayback: true),
                        ),
                      ),
                    ),
                  if (testing && _matched)
                    const Center(child: Icon(Icons.check_circle, size: 96, color: Colors.white)),
                ]),
              ),
            ),
            const SizedBox(height: 10),
            if (testing) ...[
              Builder(builder: (context) {
                final v = _matched ? 1.0 : (m == null ? 0.0 : (_score / m.strictness.threshold).clamp(0, 1).toDouble());
                return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    Expanded(
                      child: Text(
                        _matched ? 'Match' : (v < 0.5 ? 'Looking…' : (v < 0.85 ? 'Getting closer' : 'Almost, hold still')),
                        key: const ValueKey('wake-match-label'),
                        style: text.titleSmall,
                      ),
                    ),
                    Text('${(v * 100).round()}%', key: const ValueKey('wake-match-percent'), style: text.titleSmall),
                  ]),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(5),
                    child: LinearProgressIndicator(
                      key: const ValueKey('wake-match-bar'),
                      value: v,
                      minHeight: 10,
                    ),
                  ),
                ]);
              }),
              const SizedBox(height: 10),
              Row(children: [
                if (!_matched)
                Expanded(
                  child: OutlinedButton(
                    key: const ValueKey('wake-retake'),
                    onPressed: () => setState(() {
                      _step = 0;
                      _matcher = null;
                      _matched = false;
                    }),
                    child: const Text('Retake photos'),
                  ),
                ),
                const SizedBox(width: 10),
                if (_matched) ...[
                  Expanded(
                    child: OutlinedButton(
                      key: const ValueKey('wake-test-again'),
                      onPressed: () => setState(_beginTest),
                      child: const Text('Test again'),
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: FilledButton(
                    key: const ValueKey('wake-done'),
                    onPressed: _matched ? () => Navigator.of(context).pop() : null,
                    child: const Text('Done'),
                  ),
                ),
              ]),
            ] else ...[
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                for (final k in RefKind.values)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: _Dot(done: a.photo.refs.any((r) => r.kind == k) && k.index < _step, current: k.index == _step, label: k.label),
                  ),
              ]),
              const SizedBox(height: 10),
              FilledButton.icon(
                key: const ValueKey('wake-take'),
                onPressed: _error == null && _started ? _take : null,
                icon: const Icon(Icons.photo_camera),
                label: const Text('Take photo'),
              ),
            ],
          ]),
        ),
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({required this.done, required this.current, required this.label});
  final bool done;
  final bool current;
  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
        label: '$label${done ? ', taken' : ''}',
        child: Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: done ? RattilColors.ink : const Color(0x8CFFFFFF),
            border: Border.all(color: current ? RattilColors.ink : RattilColors.glassEdge, width: current ? 2 : 1),
          ),
          child: done ? const Icon(Icons.check, size: 16, color: Colors.white) : null,
        ),
      );
}
