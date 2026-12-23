import 'dart:math' as math;

import 'package:geomag/geomag.dart';

/// The Kaaba, Makkah (the same point the adhan library uses).
const kaabaLatitude = 21.4225241;
const kaabaLongitude = 39.8261818;

double _rad(double d) => d * math.pi / 180;
double _deg(double r) => r * 180 / math.pi;

/// Initial great-circle bearing from a place to the Kaaba, degrees clockwise
/// from true north (0 to 360).
double qiblaBearing(double latitude, double longitude) {
  final p1 = _rad(latitude), p2 = _rad(kaabaLatitude);
  final dl = _rad(kaabaLongitude - longitude);
  final y = math.sin(dl);
  final x = math.cos(p1) * math.tan(p2) - math.sin(p1) * math.cos(dl);
  return (_deg(math.atan2(y, x)) + 360) % 360;
}

/// Distance to the Kaaba in kilometres (haversine, mean Earth radius).
double distanceToKaabaKm(double latitude, double longitude) {
  final p1 = _rad(latitude), p2 = _rad(kaabaLatitude);
  final dp = p2 - p1, dl = _rad(kaabaLongitude - longitude);
  final a = math.pow(math.sin(dp / 2), 2) + math.cos(p1) * math.cos(p2) * math.pow(math.sin(dl / 2), 2);
  return 6371.0 * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
}

/// Magnetic declination (degrees, east positive) from the World Magnetic
/// Model bundled in the geomag package. A compass points to magnetic north;
/// adding this gives true north.
double magneticDeclination(double latitude, double longitude, DateTime when) {
  try {
    return GeoMag().calculate(latitude, longitude, 0, when).dec;
  } catch (_) {
    return 0;
  }
}

/// Heading in degrees from the phone's magnetometer and accelerometer
/// (tilt-compensated), clockwise from magnetic north, or null if the phone
/// is too flat to tell. Axes as Android and iOS report them (x right, y up
/// the screen, z out of the screen).
double? compassHeading({
  required double ax,
  required double ay,
  required double az,
  required double mx,
  required double my,
  required double mz,
}) {
  // East = M x G, North = G x East (Android SensorManager.getRotationMatrix).
  var ex = my * az - mz * ay, ey = mz * ax - mx * az;
  final ez = mx * ay - my * ax;
  final normE = math.sqrt(ex * ex + ey * ey + ez * ez);
  final normG = math.sqrt(ax * ax + ay * ay + az * az);
  if (normE < 0.1 || normG < 0.1) return null;
  ex /= normE;
  ey /= normE;
  final gx = ax / normG, gz = az / normG;
  final ny = gz * ex - gx * (ez / normE);
  final heading = _deg(math.atan2(ey, ny));
  return (heading + 360) % 360;
}

/// Shortest turn from [heading] to [target], -180 to 180 (positive: turn right).
double turnTo(double heading, double target) => ((target - heading + 540) % 360) - 180;

/// Within this many degrees the phone faces the Qibla.
const qiblaTolerance = 3.0;

/// True when a turn of [turn] degrees is within [qiblaTolerance].
bool isAligned(double? turn) => turn != null && turn.abs() <= qiblaTolerance;

/// Steadies a compass heading without lag: a low-pass filter on the unit
/// vector (sin, cos), so 359° and 1° average to 0°, not 180°. Big turns
/// follow quickly; small jitter is smoothed.
class HeadingSmoother {
  HeadingSmoother({this.slow = 0.15, this.fast = 0.6});
  final double slow;
  final double fast;
  double? _s, _c;

  double? get value => _s == null ? null : (_deg(math.atan2(_s!, _c!)) + 360) % 360;

  double add(double heading) {
    final s = math.sin(_rad(heading)), c = math.cos(_rad(heading));
    if (_s == null) {
      _s = s;
      _c = c;
    } else {
      // Small jitter: slow. A real turn: faster, the larger the turn.
      final jump = turnTo(value!, heading).abs();
      final a = slow + (fast - slow) * math.min(1.0, jump / 15);
      _s = _s! + a * (s - _s!);
      _c = _c! + a * (c - _c!);
    }
    return value!;
  }

  void reset() => _s = _c = null;
}

/// How far the phone is from lying flat, in degrees (0: flat, screen up).
double tiltFromFlat(double ax, double ay, double az) {
  final g = math.sqrt(ax * ax + ay * ay + az * az);
  if (g < 0.1) return 0;
  return _deg(math.acos((az / g).clamp(-1.0, 1.0)));
}

/// The Earth's field is about 25 to 65 microtesla; far outside that, metal
/// or a magnet nearby is bending the reading.
bool fieldDisturbed(double microtesla) => microtesla < 20 || microtesla > 75;

/// How much to trust the compass, from the field and how steady it is.
enum CompassAccuracy { high, medium, low }

/// Accuracy from recent field strengths (microtesla): steady and normal is
/// high; a swinging or abnormal field asks for a figure-8 calibration.
CompassAccuracy compassAccuracy(List<double> recentField) {
  if (recentField.isEmpty) return CompassAccuracy.medium;
  final mean = recentField.reduce((a, b) => a + b) / recentField.length;
  if (fieldDisturbed(mean)) return CompassAccuracy.low;
  final spread = recentField.map((f) => (f - mean).abs()).reduce(math.max);
  if (spread > 8) return CompassAccuracy.low;
  if (spread > 3) return CompassAccuracy.medium;
  return CompassAccuracy.high;
}

/// One compass reading for the Qibla screen.
class CompassReading {
  const CompassReading({required this.heading, this.field = 45, this.tilt = 0, this.accuracy = CompassAccuracy.high});

  /// Smoothed, from true north (declination applied), 0 to 360.
  final double heading;

  /// Field strength in microtesla.
  final double field;

  /// Degrees from flat.
  final double tilt;
  final CompassAccuracy accuracy;

  bool get flat => tilt <= 35;
  bool get disturbed => fieldDisturbed(field);
}
