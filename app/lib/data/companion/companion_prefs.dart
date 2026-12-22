import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'places.dart';
import 'prayer.dart';

/// The person's place and prayer settings. They stay on the phone (never
/// sent to the server), so a guest and a signed-in person work the same.
class CompanionPrefs {
  const CompanionPrefs({this.place = defaultPlace, this.prayer, this.loaded = false});
  final Place place;

  /// null: the usual settings for [place]'s country.
  final PrayerSettings? prayer;
  final bool loaded;

  PrayerSettings get settings => prayer ?? place.defaultSettings;
}

const _placeKey = 'companion.place';
const _prayerKey = 'companion.prayer';

class CompanionPrefsController extends Notifier<CompanionPrefs> {
  @override
  CompanionPrefs build() {
    unawaited(_load());
    return const CompanionPrefs();
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    Place? place;
    PrayerSettings? prayer;
    try {
      place = Place.fromJson(jsonDecode(p.getString(_placeKey) ?? 'null'));
      final raw = p.getString(_prayerKey);
      if (raw != null) prayer = PrayerSettings.fromJson((jsonDecode(raw) as Map).cast<String, Object?>());
    } catch (_) {}
    if (ref.mounted) state = CompanionPrefs(place: place ?? defaultPlace, prayer: prayer, loaded: true);
  }

  Future<void> setPlace(Place place) async {
    state = CompanionPrefs(place: place, prayer: state.prayer, loaded: true);
    await (await SharedPreferences.getInstance()).setString(_placeKey, jsonEncode(place.toJson()));
  }

  Future<void> setPrayer(PrayerSettings settings) async {
    state = CompanionPrefs(place: state.place, prayer: settings, loaded: true);
    await (await SharedPreferences.getInstance()).setString(_prayerKey, jsonEncode(settings.toJson()));
  }
}

final companionPrefsProvider = NotifierProvider<CompanionPrefsController, CompanionPrefs>(CompanionPrefsController.new);

/// Reads the phone's position (with permission). Tests override it.
typedef LocateFn = Future<Place?> Function();

Future<Place?> locateWithGps() async {
  try {
    if (!await Geolocator.isLocationServiceEnabled()) return null;
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
    if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) return null;
    final pos = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.low, timeLimit: Duration(seconds: 20)),
    );
    double r(double v) => (v * 1000).roundToDouble() / 1000; // about 100 m is plenty
    return Place(name: 'My location', country: '', latitude: r(pos.latitude), longitude: r(pos.longitude));
  } catch (_) {
    return null;
  }
}

final locateProvider = Provider<LocateFn>((ref) => locateWithGps);
