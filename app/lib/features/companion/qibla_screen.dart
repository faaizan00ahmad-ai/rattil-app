import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sensors_plus/sensors_plus.dart';

import '../../core/clock.dart';
import '../../core/theme.dart';
import '../../data/companion/companion_prefs.dart';
import '../../data/companion/qibla.dart';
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

class QiblaScreen extends ConsumerStatefulWidget {
  const QiblaScreen({super.key});

  @override
  ConsumerState<QiblaScreen> createState() => _QiblaScreenState();
}

class _QiblaScreenState extends ConsumerState<QiblaScreen> {
  bool _followed = false;

  @override
  void initState() {
    super.initState();
    ref.listenManual(companionPrefsProvider, (_, prefs) {
      if (prefs.loaded && !_followed) {
        _followed = true;
        unawaited(followPhoneIfAuto(ref));
      }
    }, fireImmediately: true);
  }

  @override
  Widget build(BuildContext context) {
    final place = ref.watch(companionPrefsProvider).place;
    final bearing = qiblaBearing(place.latitude, place.longitude);
    final km = distanceToKaabaKm(place.latitude, place.longitude);
    final heading = ref.watch(compassHeadingProvider((lat: place.latitude, lng: place.longitude))).value;
    final text = Theme.of(context).textTheme;
    final turn = heading == null ? null : turnTo(heading, bearing);
    final facing = turn != null && turn.abs() <= 3;
    return Scaffold(
      appBar: AppBar(title: const Text('Qibla')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 16),
        children: [
          Glass(
            key: const ValueKey('qibla-card'),
            margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(child: Text('Qibla', style: text.titleMedium)),
                    _Status(heading != null),
                  ],
                ),
                const SizedBox(height: 12),
                QiblaDial(bearing: bearing, heading: heading, facing: facing),
                const SizedBox(height: 14),
                Text(
                  '${bearing.toStringAsFixed(1)}° from true north',
                  key: const ValueKey('qibla-bearing'),
                  textAlign: TextAlign.center,
                  style: text.headlineSmall,
                ),
                Text('${_compassPoint(bearing)} · ${km.round()} km to the Kaaba', textAlign: TextAlign.center, style: text.bodySmall),
                const SizedBox(height: 10),
                Text(
                  turn == null
                      ? 'No compass reading. Face ${bearing.round()}° clockwise from north (use a map or a compass).'
                      : _turn(turn),
                  key: const ValueKey('qibla-turn'),
                  textAlign: TextAlign.center,
                  style: text.titleMedium?.copyWith(color: facing ? RattilColors.good : null),
                ),
              ],
            ),
          ),
          const PlaceCard(showSettings: false),
          Glass(
            key: const ValueKey('qibla-help'),
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(heading == null ? 'Finding the Qibla without a compass' : 'For a steady reading', style: text.titleMedium),
                const SizedBox(height: 6),
                for (final line in heading == null ? _noCompass(bearing) : _calibrate)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Padding(padding: EdgeInsets.only(top: 7, right: 10), child: Icon(Icons.circle, size: 6)),
                        Expanded(child: Text(line)),
                      ],
                    ),
                  ),
                Text('Works offline. Your location stays on this phone.', style: text.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static const _calibrate = [
    'Hold the phone flat, screen up, away from metal, magnets and other phones.',
    'If the arrow jumps or seems wrong, calibrate: move the phone slowly in a figure of eight a few times.',
    'Phone cases with magnets (wallets, car mounts) can turn the reading. Take it out of the case to check.',
  ];

  static List<String> _noCompass(double bearing) => [
    'This phone is not giving a compass reading, so the dial shows north at the top.',
    'Face north with a map app or a real compass, then turn ${bearing.round()}° clockwise.',
    'Or line up with a local mosque\'s prayer direction.',
  ];

  static String _turn(double d) {
    if (d.abs() <= 3) return 'You are facing the Qibla';
    return d > 0 ? 'Turn right ${d.round()}°' : 'Turn left ${(-d).round()}°';
  }

  /// "East-south-east" for 119 degrees.
  static String _compassPoint(double b) {
    const names = [
      'North', 'North-north-east', 'North-east', 'East-north-east', 'East', 'East-south-east', 'South-east', 'South-south-east',
      'South', 'South-south-west', 'South-west', 'West-south-west', 'West', 'West-north-west', 'North-west', 'North-north-west',
    ];
    return names[((b % 360) / 22.5).round() % 16];
  }
}

class _Status extends StatelessWidget {
  const _Status(this.live);
  final bool live;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(
      color: live ? RattilColors.ink : const Color(0x66FFFFFF),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: live ? RattilColors.ink : RattilColors.glassEdge),
    ),
    child: Text(
      live ? 'Compass on' : 'No compass',
      key: const ValueKey('qibla-status'),
      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: live ? Colors.white : RattilColors.ink),
    ),
  );
}

/// A thin compass dial: N, E, S, W and ticks, and a needle to the Qibla.
/// With a compass the dial turns so north points to real north; without one
/// north is at the top and the needle shows the bearing.
class QiblaDial extends StatelessWidget {
  const QiblaDial({super.key, required this.bearing, required this.heading, this.facing = false});
  final double bearing;
  final double? heading;
  final bool facing;

  @override
  Widget build(BuildContext context) {
    final rotate = -(heading ?? 0) * math.pi / 180;
    final ink = facing ? RattilColors.good : RattilColors.ink;
    return SizedBox.square(
      dimension: 230,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Transform.rotate(
            angle: rotate,
            child: CustomPaint(
              size: const Size.square(230),
              painter: _DialPainter(bearing: bearing, color: ink),
            ),
          ),
          // Where the phone points: a small mark at the top.
          const Align(
            alignment: Alignment.topCenter,
            child: Icon(Icons.arrow_drop_down, size: 22, color: RattilColors.ink2),
          ),
          Container(
            width: 14,
            height: 14,
            decoration: BoxDecoration(color: ink, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2)),
          ),
        ],
      ),
    );
  }
}

class _DialPainter extends CustomPainter {
  const _DialPainter({required this.bearing, required this.color});
  final double bearing;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2 - 14;
    canvas.drawCircle(c, r, Paint()..color = const Color(0x59FFFFFF));
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = const Color(0x40000000),
    );
    final tick = Paint()
      ..color = const Color(0x55000000)
      ..strokeWidth = 1;
    for (var d = 0; d < 360; d += 15) {
      final a = d * math.pi / 180;
      final long = d % 90 == 0;
      final dir = Offset(math.sin(a), -math.cos(a));
      canvas.drawLine(c + dir * (r - (long ? 10 : 6)), c + dir * r, tick..strokeWidth = long ? 1.6 : 1);
    }
    for (final (label, d) in const [('N', 0), ('E', 90), ('S', 180), ('W', 270)]) {
      final a = d * math.pi / 180;
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(fontFamily: rattilFont, fontSize: 13, fontWeight: d == 0 ? FontWeight.w700 : FontWeight.w500, color: RattilColors.ink2),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final at = c + Offset(math.sin(a), -math.cos(a)) * (r - 22);
      tp.paint(canvas, at - Offset(tp.width / 2, tp.height / 2));
    }
    // The needle to the Qibla, with a small Kaaba square at its tip.
    final a = bearing * math.pi / 180;
    final dir = Offset(math.sin(a), -math.cos(a));
    final tip = c + dir * (r - 34);
    canvas.drawLine(
      c,
      tip,
      Paint()
        ..color = color
        ..strokeWidth = 4
        ..strokeCap = StrokeCap.round,
    );
    canvas.save();
    canvas.translate(tip.dx, tip.dy);
    canvas.rotate(a + math.pi / 4);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: 15, height: 15), const Radius.circular(3)),
      Paint()..color = color,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_DialPainter old) => old.bearing != bearing || old.color != color;
}
