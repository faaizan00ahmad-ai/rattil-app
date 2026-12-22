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
  const CompanionPrefs({
    this.place = defaultPlace,
    this.prayer,
    this.alerts = defaultAlerts,
    this.autoLocate = false,
    this.loaded = false,
  });
  final Place place;

  /// null: the usual settings for [place]'s country.
  final PrayerSettings? prayer;

  /// Prayers the person wants an alert for (never sunrise).
  final Set<Prayer> alerts;

  /// Follow the phone's location each time prayer times or the Qibla open.
  final bool autoLocate;
  final bool loaded;

  PrayerSettings get settings => prayer ?? place.defaultSettings;

  CompanionPrefs copyWith({Place? place, PrayerSettings? prayer, Set<Prayer>? alerts, bool? autoLocate}) => CompanionPrefs(
    place: place ?? this.place,
    prayer: prayer ?? this.prayer,
    alerts: alerts ?? this.alerts,
    autoLocate: autoLocate ?? this.autoLocate,
    loaded: true,
  );
}

/// Alerts start on for the five daily prayers.
const defaultAlerts = {Prayer.fajr, Prayer.dhuhr, Prayer.asr, Prayer.maghrib, Prayer.isha};

const _placeKey = 'companion.place';
const _prayerKey = 'companion.prayer';
const _alertsKey = 'companion.alerts';
const _autoKey = 'companion.autoLocate';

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
    Set<Prayer>? alerts;
    try {
      place = Place.fromJson(jsonDecode(p.getString(_placeKey) ?? 'null'));
      final raw = p.getString(_prayerKey);
      if (raw != null) prayer = PrayerSettings.fromJson((jsonDecode(raw) as Map).cast<String, Object?>());
      final names = p.getStringList(_alertsKey);
      if (names != null) {
        alerts = {for (final n in names) ...Prayer.values.where((x) => x.name == n && x != Prayer.sunrise)};
      }
    } catch (_) {}
    if (!ref.mounted) return;
    state = CompanionPrefs(
      place: place ?? defaultPlace,
      prayer: prayer,
      alerts: alerts ?? defaultAlerts,
      autoLocate: p.getBool(_autoKey) ?? false,
      loaded: true,
    );
  }

  Future<void> setPlace(Place place) async {
    state = state.copyWith(place: place);
    await (await SharedPreferences.getInstance()).setString(_placeKey, jsonEncode(place.toJson()));
  }

  Future<void> setPrayer(PrayerSettings settings) async {
    state = state.copyWith(prayer: settings);
    await (await SharedPreferences.getInstance()).setString(_prayerKey, jsonEncode(settings.toJson()));
  }

  /// Back to the usual method and Asr for the place's country.
  Future<void> useUsualSettings() async {
    state = CompanionPrefs(place: state.place, alerts: state.alerts, autoLocate: state.autoLocate, loaded: true);
    await (await SharedPreferences.getInstance()).remove(_prayerKey);
  }

  /// Turns the alert for one prayer on or off (sunrise has none).
  Future<void> setAlert(Prayer prayer, bool on) async {
    if (prayer == Prayer.sunrise) return;
    final alerts = {...state.alerts};
    on ? alerts.add(prayer) : alerts.remove(prayer);
    state = state.copyWith(alerts: alerts);
    await (await SharedPreferences.getInstance()).setStringList(_alertsKey, [for (final a in alerts) a.name]);
  }

  Future<void> setAutoLocate(bool on) async {
    state = state.copyWith(autoLocate: on);
    await (await SharedPreferences.getInstance()).setBool(_autoKey, on);
  }

  /// With Auto on: asks the phone where it is and moves there. Returns false
  /// when the location could not be read (no permission, no GPS, offline).
  Future<bool> followPhone(LocateFn locate) async {
    final here = await locate();
    if (here == null) return false;
    if (ref.mounted && here != state.place) await setPlace(here);
    return true;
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
    return placeFromGps(r(pos.latitude), r(pos.longitude));
  } catch (_) {
    return null;
  }
}

final locateProvider = Provider<LocateFn>((ref) => locateWithGps);
