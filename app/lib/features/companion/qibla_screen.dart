import 'dart:async';
import 'dart:math' as math;
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sensors_plus/sensors_plus.dart';

import '../../core/clock.dart';
import '../../core/theme.dart';
import '../../data/companion/companion_prefs.dart';
import '../../data/companion/qibla.dart';
import 'place_picker.dart';

/// The phone's compass from true north: tilt-compensated from the
/// accelerometer and magnetometer (sensors_plus), smoothed across the
/// 359°/0° wrap, with the World Magnetic Model declination applied, the
/// field strength, the tilt and an accuracy estimate. Nothing on phones
/// (and in tests, and on the web) without a magnetometer. The sensors run
/// only while the Qibla screen watches this.
final compassHeadingProvider = StreamProvider.autoDispose.family<CompassReading?, ({double lat, double lng})>((ref, at) {
  final declination = magneticDeclination(at.lat, at.lng, clock.now());
  final out = StreamController<CompassReading?>();
  final smoother = HeadingSmoother();
  final fields = <double>[];
  // Low-pass filtered sensor vectors: a shaking hand no longer swings the arrow.
  List<double>? acc, mag;
  List<double> lowPass(List<double>? old, double x, double y, double z) =>
      old == null ? [x, y, z] : [old[0] + 0.2 * (x - old[0]), old[1] + 0.2 * (y - old[1]), old[2] + 0.2 * (z - old[2])];
  // Android: the rotation vector (gyroscope fused in) gives the heading
  // when the phone has one; the magnetometer still gives field and accuracy.
  var fused = false;
  final subs = <StreamSubscription<Object?>>[];
  try {
    subs.add(accelerometerEventStream(samplingPeriod: SensorInterval.uiInterval).listen((e) => acc = lowPass(acc, e.x, e.y, e.z), onError: (_) {}));
    subs.add(
      magnetometerEventStream(samplingPeriod: SensorInterval.uiInterval).listen((m) {
        final field = math.sqrt(m.x * m.x + m.y * m.y + m.z * m.z);
        fields.add(field);
        if (fields.length > 25) fields.removeAt(0);
        mag = lowPass(mag, m.x, m.y, m.z);
        final a = acc, g = mag!;
        if (a == null || fused) return;
        final h = compassHeading(ax: a[0], ay: a[1], az: a[2], mx: g[0], my: g[1], mz: g[2]);
        if (h == null) return;
        out.add(CompassReading(
          heading: smoother.add((h + declination + 360) % 360),
          field: field,
          tilt: tiltFromFlat(a[0], a[1], a[2]),
          accuracy: compassAccuracy(fields),
        ));
      }, onError: (_) => out.add(null)),
    );
    if (!kIsWeb && Platform.isAndroid) {
      subs.add(const EventChannel('rattil/heading').receiveBroadcastStream().listen((e) {
        final v = e as List<Object?>;
        fused = true;
        final a = acc;
        final sensorAccuracy = (v[1] as num).toInt();
        final fromField = compassAccuracy(fields);
        out.add(CompassReading(
          heading: smoother.add(((v[0] as num).toDouble() + declination + 360) % 360),
          field: fields.isEmpty ? 45 : fields.last,
          tilt: a == null ? 0 : tiltFromFlat(a[0], a[1], a[2]),
          accuracy: sensorAccuracy <= 1 || fromField == CompassAccuracy.low
              ? CompassAccuracy.low
              : (sensorAccuracy == 2 || fromField == CompassAccuracy.medium ? CompassAccuracy.medium : CompassAccuracy.high),
        ));
      }, onError: (_) => fused = false, onDone: () => fused = false));
    }
  } catch (_) {
    out.add(null);
  }
  // R6-4: a phone with no compass (or with sensors refused) sends nothing:
  // after a few seconds say so, instead of waiting for ever.
  final noReading = Timer(compassWait, () {
    if (!out.isClosed && fields.isEmpty && !fused) out.add(null);
  });
  ref.onDispose(() {
    noReading.cancel();
    for (final s in subs) {
      s.cancel();
    }
    out.close();
  });
  return out.stream;
});

/// How long the Qibla screen waits for a first compass reading.
const compassWait = Duration(seconds: 5);

class QiblaScreen extends ConsumerStatefulWidget {
  const QiblaScreen({super.key});

  @override
  ConsumerState<QiblaScreen> createState() => _QiblaScreenState();
}

class _QiblaScreenState extends ConsumerState<QiblaScreen> with WidgetsBindingObserver {
  bool _followed = false;
  bool _wasAligned = false;
  bool _awake = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ref.listenManual(companionPrefsProvider, (_, prefs) {
      if (prefs.loaded && !_followed) {
        _followed = true;
        unawaited(followPhoneIfAuto(ref));
      }
    }, fireImmediately: true);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Screen off or app in the background: the sensors stop.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final awake = state == AppLifecycleState.resumed;
    if (awake != _awake) setState(() => _awake = awake);
  }

  @override
  Widget build(BuildContext context) {
    final place = ref.watch(companionPrefsProvider).place;
    final bearing = qiblaBearing(place.latitude, place.longitude);
    final km = distanceToKaabaKm(place.latitude, place.longitude);
    // A hidden tab (TickerMode off) or a sleeping app does not listen, so
    // the sensors are released.
    final listening = _awake && TickerMode.valuesOf(context).enabled;
    final compass = listening ? ref.watch(compassHeadingProvider((lat: place.latitude, lng: place.longitude))) : null;
    final reading = compass?.value;
    // Waiting for the first reading (not yet "no compass").
    final starting = compass != null && compass.isLoading && !compass.hasValue;
    final heading = reading?.heading;
    final text = Theme.of(context).textTheme;
    final turn = heading == null ? null : turnTo(heading, bearing);
    final facing = isAligned(turn);
    if (facing && !_wasAligned) unawaited(HapticFeedback.mediumImpact());
    _wasAligned = facing;
    final warnings = [
      if (reading != null && reading.accuracy == CompassAccuracy.low) 'calibrate',
      if (reading != null && !reading.flat) 'Hold the phone flat, screen up.',
      if (reading != null && reading.disturbed) 'Metal or a magnet nearby is pulling the compass. Move away from it.',
    ];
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
                    _Status(reading, starting: starting),
                  ],
                ),
                const SizedBox(height: 12),
                QiblaDial(bearing: bearing, heading: heading, facing: facing),
                const SizedBox(height: 14),
                Text(
                  turn == null
                      ? starting
                          ? 'Starting the compass… hold the phone flat.'
                          : 'No compass on this phone. Face ${bearing.round()}° clockwise from north (use a map).'
                      : _turn(turn),
                  key: const ValueKey('qibla-turn'),
                  textAlign: TextAlign.center,
                  style: (turn == null ? text.titleMedium : text.headlineMedium)
                      ?.copyWith(fontWeight: FontWeight.w700, color: facing ? RattilColors.good : null),
                ),
                const SizedBox(height: 4),
                Text(
                  '${bearing.toStringAsFixed(1)}° from true north',
                  key: const ValueKey('qibla-bearing'),
                  textAlign: TextAlign.center,
                  style: text.bodyMedium,
                ),
                Text(
                  '${_compassPoint(bearing)} · ${_km(km)} km to the Kaaba',
                  key: const ValueKey('qibla-numbers'),
                  textAlign: TextAlign.center,
                  style: text.bodySmall,
                ),
                for (final w in warnings)
                  w == 'calibrate'
                      ? const _Calibrate()
                      : Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Row(
                            children: [
                              const Icon(Icons.info_outline, size: 18, color: RattilColors.warn),
                              const SizedBox(width: 8),
                              Expanded(child: Text(w, style: text.bodySmall?.copyWith(color: RattilColors.ink))),
                            ],
                          ),
                        ),
              ],
            ),
          ),
          const PlaceCard(showSettings: false),
          Glass(
            key: const ValueKey('qibla-help'),
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            padding: EdgeInsets.zero,
            child: Theme(
              data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
              child: ExpansionTile(
                tilePadding: const EdgeInsets.symmetric(horizontal: 18),
                childrenPadding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
                expandedCrossAxisAlignment: CrossAxisAlignment.start,
                leading: const Icon(Icons.tips_and_updates_outlined),
                title: Text(heading == null ? 'Finding the Qibla without a compass' : 'For a steady reading'),
                children: [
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
                  Text('Worked out on this phone from the place above, so it works offline and for a chosen city too. Your location stays on this phone.', style: text.bodySmall),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// "4,794".
  static String _km(double km) {
    final s = km.round().toString();
    return s.length > 3 ? '${s.substring(0, s.length - 3)},${s.substring(s.length - 3)}' : s;
  }

  static const _calibrate = [
    'Hold the phone flat, screen up, away from metal, magnets and other phones.',
    'Arrow jumping? Move the phone slowly in a figure of eight a few times.',
    'Magnetic cases and car mounts upset the reading. Take the phone out to check.',
  ];

  static List<String> _noCompass(double bearing) => [
    'This phone is not giving a compass reading, so the dial shows north at the top.',
    'Face north with a map app or a real compass, then turn ${bearing.round()}° clockwise.',
    'Or line up with a local mosque\'s prayer direction.',
  ];

  static String _turn(double d) {
    if (isAligned(d)) return 'You are facing the Qibla';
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
  const _Status(this.reading, {this.starting = false});
  final CompassReading? reading;
  final bool starting;

  @override
  Widget build(BuildContext context) {
    final r = reading;
    final live = r != null;
    final label = r == null
        ? (starting ? 'Starting…' : 'No compass')
        : switch (r.accuracy) {
            CompassAccuracy.high => 'Compass on',
            CompassAccuracy.medium => 'Compass on · fair',
            CompassAccuracy.low => 'Compass · low accuracy',
          };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: live ? RattilColors.ink : const Color(0x66FFFFFF),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: live ? RattilColors.ink : RattilColors.glassEdge),
      ),
      child: Text(
        label,
        key: const ValueKey('qibla-status'),
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: live ? Colors.white : RattilColors.ink),
      ),
    );
  }
}

/// "Calibrate: move your phone in a figure 8", with a dot tracing an 8.
class _Calibrate extends StatefulWidget {
  const _Calibrate();

  @override
  State<_Calibrate> createState() => _CalibrateState();
}

class _CalibrateState extends State<_Calibrate> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(seconds: 2))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    key: const ValueKey('qibla-calibrate'),
    padding: const EdgeInsets.only(top: 10),
    child: Row(
      children: [
        SizedBox(
          width: 54,
          height: 28,
          child: AnimatedBuilder(animation: _c, builder: (_, _) => CustomPaint(painter: _EightPainter(_c.value))),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            'Calibrate: move your phone in a figure 8',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );
}

class _EightPainter extends CustomPainter {
  const _EightPainter(this.t);
  final double t;

  Offset _at(double u, Size s) {
    final a = u * 2 * math.pi;
    final d = 1 + math.pow(math.sin(a), 2);
    return Offset(s.width / 2 + (s.width / 2 - 3) * math.cos(a) / d, s.height / 2 + (s.height - 4) * math.sin(a) * math.cos(a) / d);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()..moveTo(_at(0, size).dx, _at(0, size).dy);
    for (var i = 1; i <= 60; i++) {
      final p = _at(i / 60, size);
      path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = RattilColors.ink2,
    );
    canvas.drawCircle(_at(t, size), 4, Paint()..color = RattilColors.ink);
  }

  @override
  bool shouldRepaint(_EightPainter old) => old.t != t;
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
      dimension: 250,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Transform.rotate(
            angle: rotate,
            child: CustomPaint(
              size: const Size.square(250),
              painter: _DialPainter(bearing: bearing, color: ink, facing: facing, heading: heading ?? 0),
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
  const _DialPainter({required this.bearing, required this.color, this.facing = false, this.heading = 0});
  final double bearing;
  final Color color;

  /// The dial is turned by -heading: labels and the Kaaba turn back by it
  /// so they stay upright.
  final double heading;

  /// Facing the Qibla: the ring turns green.
  final bool facing;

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
        ..strokeWidth = facing ? 4 : 1.5
        ..color = facing ? RattilColors.good : const Color(0x40000000),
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
      canvas.save();
      canvas.translate(at.dx, at.dy);
      canvas.rotate(heading * math.pi / 180);
      tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
      canvas.restore();
    }
    // The needle to the Qibla, and the Kaaba marker on the ring.
    final a = bearing * math.pi / 180;
    final dir = Offset(math.sin(a), -math.cos(a));
    final tip = c + dir * (r - 30);
    final kaaba = c + dir * r;
    // A big arrow from the centre to the Kaaba.
    final side = Offset(-dir.dy, dir.dx);
    final shaft = Paint()
      ..color = color
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(c - dir * 18, tip - dir * 14, shaft);
    canvas.drawPath(
      Path()
        ..moveTo(tip.dx, tip.dy)
        ..lineTo((tip - dir * 22 + side * 13).dx, (tip - dir * 22 + side * 13).dy)
        ..lineTo((tip - dir * 22 - side * 13).dx, (tip - dir * 22 - side * 13).dy)
        ..close(),
      Paint()..color = color,
    );
    canvas.save();
    canvas.translate(kaaba.dx, kaaba.dy);
    canvas.rotate(heading * math.pi / 180);
    final box = Rect.fromCenter(center: Offset.zero, width: 22, height: 22);
    canvas.drawRRect(RRect.fromRectAndRadius(box.inflate(2), const Radius.circular(4)), Paint()..color = Colors.white);
    canvas.drawRRect(RRect.fromRectAndRadius(box, const Radius.circular(3)), Paint()..color = const Color(0xFF1D1D1F));
    // The gold band of the kiswa, drawn as a thin white line (no gold in Style A).
    canvas.drawLine(Offset(box.left + 2, box.top + 6), Offset(box.right - 2, box.top + 6), Paint()
      ..color = Colors.white
      ..strokeWidth = 1.5);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_DialPainter old) => old.bearing != bearing || old.color != color || old.facing != facing || old.heading != heading;
}
