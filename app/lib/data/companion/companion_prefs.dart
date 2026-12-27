import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'places.dart';
import 'prayer.dart';
import 'prayer_adhan.dart';
import 'prayer_location.dart';

/// The person's place and prayer settings. They stay on the phone (never
/// sent to the server), so a guest and a signed-in person work the same.
class CompanionPrefs {
  const CompanionPrefs({
    this.place = defaultPlace,
    this.prayer,
    this.alerts = defaultAlerts,
    this.autoLocate = false,
    this.loaded = false,
    this.placeChosen = false,
    this.modes = const {},
    this.preAlerts = const {},
    this.muezzin = defaultMuezzinId,
    this.askedForAlerts = false,
    this.onlineTimes = true,
  });
  final Place place;

  /// "Use online timings": the month's times from aladhan.com (only the
  /// place's rounded position is sent), else worked out on the phone.
  final bool onlineTimes;

  /// False until the person picks a city or uses their location: [place] is
  /// then the default for the phone's time zone (else London), and screens
  /// say "Set your location".
  final bool placeChosen;

  /// What each prayer's alert does when it is on ([alerts]); missing means
  /// [defaultMode].
  final Map<Prayer, AdhanMode> modes;

  /// Minutes before a prayer for a reminder, per prayer (missing: none).
  final Map<Prayer, int> preAlerts;

  /// The phone was asked once for notification permission.
  final bool askedForAlerts;

  /// The reminder for [p] in minutes (0: none).
  int preAlertOf(Prayer p) => preAlerts[p] ?? 0;

  /// The chosen voice ([muezzins]).
  final String muezzin;

  /// The mode for [p]: off when its alert is off.
  AdhanMode modeOf(Prayer p) => p == Prayer.sunrise || !alerts.contains(p) ? AdhanMode.off : (modes[p] ?? defaultMode);

  /// null: the usual settings for [place]'s country.
  final PrayerSettings? prayer;

  /// Prayers the person wants an alert for (never sunrise).
  final Set<Prayer> alerts;

  /// Follow the phone's location each time prayer times or the Qibla open.
  final bool autoLocate;
  final bool loaded;

  PrayerSettings get settings => prayer ?? place.defaultSettings;

  CompanionPrefs copyWith({
    Place? place,
    PrayerSettings? prayer,
    Set<Prayer>? alerts,
    bool? autoLocate,
    bool? placeChosen,
    Map<Prayer, AdhanMode>? modes,
    Map<Prayer, int>? preAlerts,
    String? muezzin,
    bool? askedForAlerts,
    bool? onlineTimes,
  }) => CompanionPrefs(
    place: place ?? this.place,
    prayer: prayer ?? this.prayer,
    alerts: alerts ?? this.alerts,
    autoLocate: autoLocate ?? this.autoLocate,
    loaded: true,
    placeChosen: placeChosen ?? this.placeChosen,
    modes: modes ?? this.modes,
    preAlerts: preAlerts ?? this.preAlerts,
    muezzin: muezzin ?? this.muezzin,
    askedForAlerts: askedForAlerts ?? this.askedForAlerts,
    onlineTimes: onlineTimes ?? this.onlineTimes,
  );
}

/// A prayer whose alert is switched on plays the short adhan (the bundled
/// sound until a recording is downloaded).
const defaultMode = AdhanMode.short;


/// Every prayer's alert starts off until the person chooses (B-253).
const defaultAlerts = <Prayer>{};

/// The five daily prayers (all that can have an alert).
const fivePrayers = {Prayer.fajr, Prayer.dhuhr, Prayer.asr, Prayer.maghrib, Prayer.isha};

const _placeKey = 'companion.place';
const _prayerKey = 'companion.prayer';
const _alertsKey = 'companion.alerts';
const _autoKey = 'companion.autoLocate';
const _modesKey = 'companion.adhanModes';
const _preKey = 'companion.preAlerts';
const _askedKey = 'companion.alertsAsked';
const _muezzinKey = 'companion.muezzin';
const _onlineKey = 'companion.onlineTimes';

class CompanionPrefsController extends Notifier<CompanionPrefs> {
  @override
  CompanionPrefs build() {
    unawaited(_load());
    return const CompanionPrefs();
  }

  Future<void> _load() async {
    SharedPreferences p;
    try {
      p = await SharedPreferences.getInstance();
    } catch (_) {
      return; // No storage (some tests): stay on the defaults.
    }
    Place? place;
    PrayerSettings? prayer;
    Set<Prayer>? alerts;
    final modes = <Prayer, AdhanMode>{};
    final pres = <Prayer, int>{};
    try {
      place = Place.fromJson(jsonDecode(p.getString(_placeKey) ?? 'null'));
      final raw = p.getString(_prayerKey);
      if (raw != null) prayer = PrayerSettings.fromJson((jsonDecode(raw) as Map).cast<String, Object?>());
      final names = p.getStringList(_alertsKey);
      if (names != null) {
        alerts = {for (final n in names) ...Prayer.values.where((x) => x.name == n && x != Prayer.sunrise)};
      }
      final m = jsonDecode(p.getString(_modesKey) ?? '{}');
      if (m is Map) {
        for (final e in m.entries) {
          final pr = Prayer.values.where((x) => x.name == e.key && x != Prayer.sunrise).firstOrNull;
          final mode = AdhanMode.byName(e.value, defaultMode);
          if (pr != null && mode != AdhanMode.off) modes[pr] = mode;
        }
      }
      final pm = jsonDecode(p.getString(_preKey) ?? '{}');
      if (pm is Map) {
        for (final e in pm.entries) {
          final pr = Prayer.values.where((x) => x.name == e.key && x != Prayer.sunrise).firstOrNull;
          final v = e.value;
          if (pr != null && v is int && v > 0 && preAlertChoices.contains(v)) pres[pr] = v;
        }
      }
    } catch (_) {}
    if (!ref.mounted) return;
    state = CompanionPrefs(
      place: place ?? defaultPlace,
      placeChosen: place != null,
      prayer: prayer,
      alerts: alerts ?? defaultAlerts,
      autoLocate: p.getBool(_autoKey) ?? false,
      modes: modes,
      preAlerts: pres,
      muezzin: muezzinById(p.getString(_muezzinKey)).id,
      askedForAlerts: p.getBool(_askedKey) ?? false,
      onlineTimes: p.getBool(_onlineKey) ?? true,
      loaded: true,
    );
    // Before a place is chosen: the usual city for the phone's time zone.
    if (place == null) unawaited(refreshDefaultPlace());
  }

  /// With no place chosen, follows the phone's time zone (after a trip or a
  /// zone change).
  Future<void> refreshDefaultPlace() async {
    if (!state.loaded || state.placeChosen) return;
    String? zone;
    try {
      zone = await ref.read(phoneTimeZoneProvider)();
    } catch (_) {}
    if (!ref.mounted) return;
    final place = defaultPlaceForZone(zone);
    if (ref.mounted && !state.placeChosen && place != state.place) state = state.copyWith(place: place);
  }

  Future<void> setPlace(Place place) async {
    state = state.copyWith(place: place, placeChosen: true);
    await (await SharedPreferences.getInstance()).setString(_placeKey, jsonEncode(place.toJson()));
  }

  Future<void> setPrayer(PrayerSettings settings) async {
    state = state.copyWith(prayer: settings);
    await (await SharedPreferences.getInstance()).setString(_prayerKey, jsonEncode(settings.toJson()));
  }

  /// Back to the usual method and Asr for the place's country.
  Future<void> useUsualSettings() async {
    state = CompanionPrefs(
      place: state.place,
      placeChosen: state.placeChosen,
      alerts: state.alerts,
      autoLocate: state.autoLocate,
      modes: state.modes,
      preAlerts: state.preAlerts,
      muezzin: state.muezzin,
      askedForAlerts: state.askedForAlerts,
      onlineTimes: state.onlineTimes,
      loaded: true,
    );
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

  /// What [prayer]'s alert does; [AdhanMode.off] switches it off.
  Future<void> setMode(Prayer prayer, AdhanMode mode) async {
    if (prayer == Prayer.sunrise) return;
    if (mode == AdhanMode.off) return setAlert(prayer, false);
    final modes = {...state.modes, prayer: mode};
    state = state.copyWith(modes: modes, alerts: {...state.alerts, prayer});
    final p = await SharedPreferences.getInstance();
    await p.setString(_modesKey, jsonEncode({for (final e in modes.entries) e.key.name: e.value.name}));
    await p.setStringList(_alertsKey, [for (final a in state.alerts) a.name]);
  }

  /// A reminder [minutes] before [prayer] (0: none).
  Future<void> setPreAlert(Prayer prayer, int minutes) async {
    if (prayer == Prayer.sunrise || !preAlertChoices.contains(minutes)) return;
    final pres = {...state.preAlerts}..remove(prayer);
    if (minutes > 0) pres[prayer] = minutes;
    state = state.copyWith(preAlerts: pres);
    await (await SharedPreferences.getInstance()).setString(_preKey, jsonEncode({for (final e in pres.entries) e.key.name: e.value}));
  }

  /// Remembers that the phone was asked for notification permission.
  Future<void> markAskedForAlerts() async {
    state = state.copyWith(askedForAlerts: true);
    await (await SharedPreferences.getInstance()).setBool(_askedKey, true);
  }

  Future<void> setMuezzin(String id) async {
    state = state.copyWith(muezzin: muezzinById(id).id);
    await (await SharedPreferences.getInstance()).setString(_muezzinKey, state.muezzin);
  }

  Future<void> setOnlineTimes(bool on) async {
    state = state.copyWith(onlineTimes: on);
    await (await SharedPreferences.getInstance()).setBool(_onlineKey, on);
  }

  Future<void> setAutoLocate(bool on) async {
    state = state.copyWith(autoLocate: on);
    await (await SharedPreferences.getInstance()).setBool(_autoKey, on);
  }

  /// Asks the phone where it is and moves there. The result says why when
  /// the location could not be read (off, not allowed, no fix in time).
  Future<LocateResult> followPhone(LocateFn locate) async {
    final here = await locate();
    final place = here.place;
    if (place != null && ref.mounted && (place != state.place || !state.placeChosen)) await setPlace(place);
    return here;
  }
}

final companionPrefsProvider = NotifierProvider<CompanionPrefsController, CompanionPrefs>(CompanionPrefsController.new);

/// Reads the phone's position (asking permission). Tests override it.
typedef LocateFn = Future<LocateResult> Function();

final locateProvider = Provider<LocateFn>((ref) {
  final service = ref.watch(locationServiceProvider);
  return () => locateWith(service);
});
