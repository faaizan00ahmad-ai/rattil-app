import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:geolocator/geolocator.dart';

import 'places.dart';

/// Why the phone's location could not be read.
enum LocateFailure {
  /// Location (GPS) is switched off on the phone.
  servicesOff,

  /// The person said no this time; asking again is possible.
  denied,

  /// The person said "Don't ask again": only the app's settings can change it.
  deniedForever,

  /// No position came in time and the phone had no recent one.
  timeout,

  /// Anything else (no GPS hardware, a browser without location).
  unavailable,
}

/// What [locateWith] found: a place, or why there is none.
class LocateResult {
  const LocateResult.found(Place this.place) : failure = null;
  const LocateResult.failed(LocateFailure this.failure) : place = null;
  final Place? place;
  final LocateFailure? failure;
}

/// The message for each failure, and which settings page can fix it.
({String text, LocateFix fix}) locateMessage(LocateFailure f) => switch (f) {
  LocateFailure.servicesOff => (text: 'Location is off on this phone. Turn it on, or choose a city.', fix: LocateFix.locationSettings),
  LocateFailure.denied => (text: 'Rattil was not allowed to use your location. Try again, or choose a city.', fix: LocateFix.none),
  LocateFailure.deniedForever => (text: 'Location is blocked for Rattil. Allow it in the app settings, or choose a city.', fix: LocateFix.appSettings),
  LocateFailure.timeout => (text: 'Location took too long. Try near a window or outdoors, or choose a city.', fix: LocateFix.none),
  LocateFailure.unavailable => (text: 'Could not get your location on this device. Choose a city.', fix: LocateFix.none),
};

enum LocateFix { none, locationSettings, appSettings }

/// The phone's location, behind an interface so tests can play every case.
abstract class LocationService {
  Future<bool> servicesEnabled();
  Future<LocationPermission> checkPermission();
  Future<LocationPermission> requestPermission();

  /// A fresh fix within [timeLimit]; throws [TimeoutException] when none came.
  Future<({double latitude, double longitude})> currentPosition(Duration timeLimit);

  /// The phone's last known fix, if it has one.
  Future<({double latitude, double longitude})?> lastKnownPosition();

  /// The phone's time zone ("Asia/Karachi"), null when unknown.
  Future<String?> timeZone();

  Future<bool> openLocationSettings();
  Future<bool> openAppSettings();
}

class GeolocatorLocationService implements LocationService {
  const GeolocatorLocationService();

  @override
  Future<bool> servicesEnabled() => Geolocator.isLocationServiceEnabled();

  @override
  Future<LocationPermission> checkPermission() => Geolocator.checkPermission();

  @override
  Future<LocationPermission> requestPermission() => Geolocator.requestPermission();

  @override
  Future<({double latitude, double longitude})> currentPosition(Duration timeLimit) async {
    // Low accuracy answers from Wi-Fi and cell towers in a second or two,
    // indoors too, without waiting for GPS; the city is all prayer times
    // and the Qibla need.
    try {
      final p = await Geolocator.getCurrentPosition(
        locationSettings: LocationSettings(accuracy: LocationAccuracy.low, timeLimit: timeLimit),
      ).timeout(timeLimit + const Duration(seconds: 2));
      return (latitude: p.latitude, longitude: p.longitude);
    } on TimeoutException {
      // R6-4: some phones give no network fix (Wi-Fi scanning or Google
      // location accuracy off, or no Google services): try the GPS too.
    }
    final p = await Geolocator.getCurrentPosition(
      locationSettings: LocationSettings(accuracy: LocationAccuracy.high, timeLimit: timeLimit * 2),
    ).timeout(timeLimit * 2 + const Duration(seconds: 2));
    return (latitude: p.latitude, longitude: p.longitude);
  }

  @override
  Future<({double latitude, double longitude})?> lastKnownPosition() async {
    final p = await Geolocator.getLastKnownPosition();
    return p == null ? null : (latitude: p.latitude, longitude: p.longitude);
  }

  @override
  Future<String?> timeZone() => phoneTimeZone();

  @override
  Future<bool> openLocationSettings() => Geolocator.openLocationSettings();

  @override
  Future<bool> openAppSettings() => Geolocator.openAppSettings();
}

/// The phone's IANA time zone, or null (tests, or the plugin is missing).
Future<String?> phoneTimeZone() async {
  try {
    final z = (await FlutterTimezone.getLocalTimezone()).identifier;
    return z.isEmpty ? null : z;
  } catch (_) {
    return null;
  }
}

/// Asks for permission when needed, reads a fresh fix (falling back to the
/// last known one), and turns it into a place with the phone's time zone.
Future<LocateResult> locateWith(LocationService s, {Duration timeLimit = const Duration(seconds: 10)}) async {
  try {
    if (!await s.servicesEnabled()) return const LocateResult.failed(LocateFailure.servicesOff);
    var perm = await s.checkPermission();
    if (perm == LocationPermission.denied) perm = await s.requestPermission();
    if (perm == LocationPermission.deniedForever) return const LocateResult.failed(LocateFailure.deniedForever);
    if (perm == LocationPermission.denied) return const LocateResult.failed(LocateFailure.denied);
    if (perm == LocationPermission.unableToDetermine) return const LocateResult.failed(LocateFailure.unavailable);
  } catch (_) {
    return const LocateResult.failed(LocateFailure.unavailable);
  }
  ({double latitude, double longitude})? fix;
  var timedOut = false;
  try {
    fix = await s.currentPosition(timeLimit);
  } on TimeoutException {
    timedOut = true;
  } catch (_) {}
  if (fix == null) {
    try {
      fix = await s.lastKnownPosition();
    } catch (_) {}
  }
  if (fix == null) return LocateResult.failed(timedOut ? LocateFailure.timeout : LocateFailure.unavailable);
  final zone = await s.timeZone().catchError((_) => null);
  double r(double v) => (v * 1000).roundToDouble() / 1000; // about 100 m is plenty
  return LocateResult.found(placeFromGps(r(fix.latitude), r(fix.longitude), zone: zone ?? ''));
}

final locationServiceProvider = Provider<LocationService>((ref) => const GeolocatorLocationService());

/// The phone's time zone, read once per call (tests override it).
final phoneTimeZoneProvider = Provider<Future<String?> Function()>((ref) => phoneTimeZone);
