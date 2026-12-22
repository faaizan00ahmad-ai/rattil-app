import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sensors_plus/sensors_plus.dart';

import '../../core/clock.dart';
import '../../core/theme.dart';
import '../../data/companion/companion_prefs.dart';
import '../../data/companion/qibla.dart';
import 'learn_banner.dart';
import 'place_picker.dart';

/// The phone's compass heading from true north, or nothing on phones (and
/// in tests) without a magnetometer. Tests override it.
final compassHeadingProvider = StreamProvider.autoDispose.family<double?, ({double lat, double lng})>((ref, at) {
  final declination = magneticDeclination(at.lat, at.lng, clock.now());
  final out = StreamController<double?>();
  AccelerometerEvent? acc;
  final subs = <StreamSubscription<Object>>[];
  try {
    subs.add(accelerometerEventStream(samplingPeriod: SensorInterval.uiInterval).listen((e) => acc = e, onError: (_) {}));
    subs.add(
      magnetometerEventStream(samplingPeriod: SensorInterval.uiInterval).listen((m) {
        final a = acc;
        if (a == null) return;
        final h = compassHeading(ax: a.x, ay: a.y, az: a.z, mx: m.x, my: m.y, mz: m.z);
        out.add(h == null ? null : (h + declination + 360) % 360);
      }, onError: (_) => out.add(null)),
    );
  } catch (_) {
    out.add(null);
  }
  ref.onDispose(() {
    for (final s in subs) {
      s.cancel();
    }
    out.close();
  });
  return out.stream;
});

class QiblaScreen extends ConsumerWidget {
  const QiblaScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final place = ref.watch(companionPrefsProvider).place;
    final bearing = qiblaBearing(place.latitude, place.longitude);
    final km = distanceToKaabaKm(place.latitude, place.longitude);
    final heading = ref.watch(compassHeadingProvider((lat: place.latitude, lng: place.longitude))).value;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Qibla')),
      body: ListView(
        children: [
          const PlaceBar(),
          const SizedBox(height: 8),
          Text(
            '${bearing.toStringAsFixed(1)}° from true north',
            key: const ValueKey('qibla-bearing'),
            textAlign: TextAlign.center,
            style: text.headlineSmall,
          ),
          Text('${km.round()} km to the Kaaba', textAlign: TextAlign.center),
          const SizedBox(height: 16),
          Center(
            child: _Dial(bearing: bearing, heading: heading),
          ),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              heading == null
                  ? 'No compass reading. Face ${bearing.round()}° clockwise from north (use a map or a compass).'
                  : _turn(turnTo(heading, bearing)),
              textAlign: TextAlign.center,
              style: text.titleMedium,
            ),
          ),
          const Padding(
            padding: EdgeInsets.all(16),
            child: Text(
              'Hold the phone flat, away from metal and magnets. If the arrow jumps, calibrate the '
              'compass: move the phone in a figure of eight a few times. Works offline.',
            ),
          ),
          const LearnBanner(),
        ],
      ),
    );
  }

  static String _turn(double d) {
    if (d.abs() <= 3) return 'You are facing the Qibla';
    return d > 0 ? 'Turn right ${d.round()}°' : 'Turn left ${(-d).round()}°';
  }
}

class _Dial extends StatelessWidget {
  const _Dial({required this.bearing, required this.heading});
  final double bearing;
  final double? heading;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // With a compass the dial turns so north points to real north.
    final rotate = -(heading ?? 0) * math.pi / 180;
    return SizedBox(
      width: 220,
      height: 220,
      child: Transform.rotate(
        angle: rotate,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Container(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: scheme.outline, width: 2),
              ),
            ),
            const Align(
              alignment: Alignment.topCenter,
              child: Padding(padding: EdgeInsets.all(6), child: Text('N')),
            ),
            Transform.rotate(
              angle: bearing * math.pi / 180,
              child: const Align(
                alignment: Alignment.topCenter,
                child: Padding(
                  padding: EdgeInsets.only(top: 24),
                  child: Icon(Icons.navigation, size: 64, color: RattilColors.gold),
                ),
              ),
            ),
            const Icon(Icons.circle, size: 10),
          ],
        ),
      ),
    );
  }
}
