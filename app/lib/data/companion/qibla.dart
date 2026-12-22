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
