import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/clock.dart';
import 'companion_prefs.dart';
import 'places.dart';
import 'prayer.dart';

/// Prayer times for the place from aladhan.com (free, no key), for a whole
/// month at a time, kept on the phone so they work offline (R6-4). When
/// online timings are off, not fetched yet, or the site cannot be reached,
/// the app works the times out on the phone (prayer.dart), as before.
///
/// Privacy: only the place's position rounded to 2 decimals (about 1 km)
/// and the calculation settings are sent; a city typed in the city search
/// sends only that name.

const aladhanHost = 'api.aladhan.com';

/// Aladhan's number for each calculation method.
int aladhanMethod(PrayerMethod m) => switch (m) {
      PrayerMethod.karachi => 1,
      PrayerMethod.isna => 2,
      PrayerMethod.mwl => 3,
      PrayerMethod.ummAlQura => 4,
      PrayerMethod.egyptian => 5,
      PrayerMethod.moonsighting => 15,
    };

/// 0 Standard (Shafi), 1 Hanafi.
int aladhanSchool(AsrSchool a) => a == AsrSchool.hanafi ? 1 : 0;

/// 1 middle of the night, 2 one-seventh, 3 angle based; "Automatic" as on
/// the phone (one-seventh above 48 degrees).
int aladhanHighLatitude(HighLatitude h, double latitude) => switch (h.ruleFor(latitude).name) {
      'middle_of_the_night' => 1,
      'seventh_of_the_night' => 2,
      _ => 3,
    };

/// Coordinates as sent: 2 decimals.
String round2(double v) => v.toStringAsFixed(2);

/// Which cached month a place and its settings use: "24.86,67.00|1|1|1".
String timingsKey(double latitude, double longitude, PrayerSettings s) =>
    '${round2(latitude)},${round2(longitude)}|${aladhanMethod(s.method)}|${aladhanSchool(s.asr)}|${aladhanHighLatitude(s.highLatitude, latitude)}';

/// "2026-12".
String monthKey(int year, int month) => '$year-${month.toString().padLeft(2, '0')}';

/// The month's calendar for a place, by rounded coordinates.
Uri calendarUri({required double latitude, required double longitude, required PrayerSettings settings, required int year, required int month}) =>
    Uri.https(aladhanHost, '/v1/calendar/$year/$month', {
      'latitude': round2(latitude),
      'longitude': round2(longitude),
      'method': '${aladhanMethod(settings.method)}',
      'school': '${aladhanSchool(settings.asr)}',
      'latitudeAdjustmentMethod': '${aladhanHighLatitude(settings.highLatitude, latitude)}',
      'iso8601': 'true',
    });

/// One day's times for a typed address (used only to find where it is).
Uri addressUri(String address, DateTime day) => Uri.https(aladhanHost, '/v1/timingsByAddress/${_dmy(day)}', {
      'address': address,
      'iso8601': 'true',
    });

String _dmy(DateTime d) => '${d.day.toString().padLeft(2, '0')}-${d.month.toString().padLeft(2, '0')}-${d.year}';

/// A month of times from aladhan.com: day of the month to the day's times
/// (UTC), and the method's name as the site gives it.
class OnlineMonth {
  const OnlineMonth({required this.days, required this.methodName});
  final Map<int, PrayerDay> days;
  final String methodName;

  Map<String, Object?> toJson() => {
        'name': methodName,
        'days': {
          for (final e in days.entries)
            '${e.key}': [for (final p in Prayer.values) e.value[p].millisecondsSinceEpoch ~/ 60000],
        },
      };

  static OnlineMonth? fromJson(Object? j) {
    if (j is! Map) return null;
    final raw = j['days'];
    if (raw is! Map) return null;
    final days = <int, PrayerDay>{};
    for (final e in raw.entries) {
      final d = int.tryParse('${e.key}');
      final v = e.value;
      if (d == null || v is! List || v.length != Prayer.values.length || v.any((x) => x is! int)) continue;
      days[d] = PrayerDay({
        for (final (i, p) in Prayer.values.indexed) p: DateTime.fromMillisecondsSinceEpoch((v[i] as int) * 60000, isUtc: true),
      });
    }
    return days.isEmpty ? null : OnlineMonth(days: days, methodName: '${j['name'] ?? ''}');
  }
}

const _apiNames = {
  Prayer.fajr: 'Fajr',
  Prayer.sunrise: 'Sunrise',
  Prayer.dhuhr: 'Dhuhr',
  Prayer.asr: 'Asr',
  Prayer.maghrib: 'Maghrib',
  Prayer.isha: 'Isha',
};

/// "2026-12-27T05:32:00+05:00" (iso8601=true) to a UTC minute; null for
/// anything else.
DateTime? _instant(Object? v) {
  if (v is! String) return null;
  final m = RegExp(r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}(:\d{2})?([+-]\d{2}:\d{2}|Z)').firstMatch(v.trim());
  if (m == null) return null;
  final t = DateTime.tryParse(m.group(0)!)?.toUtc();
  return t == null ? null : DateTime.utc(t.year, t.month, t.day, t.hour, t.minute);
}

/// Reads the calendar answer of aladhan.com. Days with a missing or odd
/// time are left out (the phone works those out). Throws [FormatException]
/// when the answer is not a calendar.
OnlineMonth parseCalendar(String body, {required int year, required int month}) {
  final j = jsonDecode(body);
  if (j is! Map || j['code'] != 200 || j['data'] is! List) throw const FormatException('not a calendar');
  final days = <int, PrayerDay>{};
  var name = '';
  for (final d in j['data'] as List) {
    if (d is! Map) continue;
    final g = (d['date'] is Map ? (d['date'] as Map)['gregorian'] : null);
    if (g is! Map) continue;
    final parts = '${g['date']}'.split('-'); // "27-12-2026"
    if (parts.length != 3) continue;
    final day = int.tryParse(parts[0]), mon = int.tryParse(parts[1]), yr = int.tryParse(parts[2]);
    if (day == null || mon != month || yr != year) continue;
    final t = d['timings'];
    if (t is! Map) continue;
    final times = <Prayer, DateTime>{};
    for (final p in Prayer.values) {
      final at = _instant(t[_apiNames[p]]);
      if (at != null) times[p] = at;
    }
    if (times.length != Prayer.values.length) continue;
    // The times must run in order through the day.
    final list = [for (final p in Prayer.values) times[p]!];
    var ordered = true;
    for (var i = 1; i < list.length; i++) {
      if (!list[i].isAfter(list[i - 1])) ordered = false;
    }
    if (!ordered) continue;
    days[day] = PrayerDay(times);
    final meta = d['meta'];
    if (name.isEmpty && meta is Map && meta['method'] is Map) name = '${(meta['method'] as Map)['name'] ?? ''}';
  }
  if (days.isEmpty) throw const FormatException('no days');
  return OnlineMonth(days: days, methodName: name);
}

/// Where a typed address is, from aladhan.com's answer for one day.
({double latitude, double longitude, String zone})? parseAddress(String body) {
  try {
    final j = jsonDecode(body);
    if (j is! Map || j['code'] != 200 || j['data'] is! Map) return null;
    final meta = (j['data'] as Map)['meta'];
    if (meta is! Map) return null;
    final lat = meta['latitude'], lng = meta['longitude'];
    if (lat is! num || lng is! num || lat.abs() > 90 || lng.abs() > 180) return null;
    return (latitude: lat.toDouble(), longitude: lng.toDouble(), zone: '${meta['timezone'] ?? ''}');
  } catch (_) {
    return null;
  }
}

/// Asks aladhan.com. Every call gives up after [timeout].
class AladhanClient {
  AladhanClient(this.client, {this.timeout = const Duration(seconds: 15)});
  final http.Client client;
  final Duration timeout;

  Future<OnlineMonth> month({required double latitude, required double longitude, required PrayerSettings settings, required int year, required int month}) async {
    final res = await client.get(calendarUri(latitude: latitude, longitude: longitude, settings: settings, year: year, month: month)).timeout(timeout);
    if (res.statusCode != 200) throw _httpError(res.statusCode);
    return parseCalendar(utf8.decode(res.bodyBytes), year: year, month: month);
  }

  /// A city or town typed in the city search, or null when not found.
  Future<Place?> findPlace(String name, DateTime today) async {
    final q = name.trim();
    if (q.length < 2) return null;
    final res = await client.get(addressUri(q, today)).timeout(timeout);
    if (res.statusCode != 200) return null;
    final at = parseAddress(utf8.decode(res.bodyBytes));
    if (at == null) return null;
    return Place(
      name: q.length > 40 ? q.substring(0, 40) : _title(q),
      country: countryForZone(at.zone),
      latitude: double.parse(at.latitude.toStringAsFixed(4)),
      longitude: double.parse(at.longitude.toStringAsFixed(4)),
      zone: at.zone,
    );
  }
}

Exception _httpError(int code) => Exception('aladhan.com answered $code');

String _title(String s) => s.split(RegExp(r'\s+')).map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}').join(' ');

/// The country of a time zone, from the listed cities ('' when unknown).
String countryForZone(String zone) {
  final z = zone == 'Asia/Calcutta' ? 'Asia/Kolkata' : zone;
  return cities.where((c) => c.zone == z).firstOrNull?.country ?? '';
}

/// The months of online times kept on the phone. [prayerDay] asks it first.
class OnlineTimings {
  OnlineTimings._();
  static final instance = OnlineTimings._();

  /// "Use online timings" (on by default).
  bool enabled = true;

  /// key ("lat,lng|method|school|high") -> month ("2026-12") -> month.
  final Map<String, Map<String, OnlineMonth>> _months = {};

  /// The times for [date] (its year, month and day) at the place, if a
  /// month from aladhan.com is on the phone.
  PrayerDay? lookup(double latitude, double longitude, DateTime date, PrayerSettings settings) {
    if (!enabled || _months.isEmpty) return null;
    return _months[timingsKey(latitude, longitude, settings)]?[monthKey(date.year, date.month)]?.days[date.day];
  }

  OnlineMonth? month(String key, String month) => _months[key]?[month];

  bool has(String key, String month) => _months[key]?.containsKey(month) ?? false;

  void put(String key, String month, OnlineMonth m) => (_months[key] ??= {})[month] = m;

  /// Keeps only [keep] (newest last) of the places and months from [from].
  void prune({required String keepKey, required String from}) {
    _months.removeWhere((k, _) => k != keepKey);
    _months[keepKey]?.removeWhere((m, _) => m.compareTo(from) < 0);
  }

  Map<String, Object?> toJson() => {
        for (final e in _months.entries) e.key: {for (final m in e.value.entries) m.key: m.value.toJson()},
      };

  void loadJson(Object? j) {
    if (j is! Map) return;
    for (final e in j.entries) {
      final months = e.value;
      if (months is! Map) continue;
      for (final m in months.entries) {
        final month = OnlineMonth.fromJson(m.value);
        if (month != null) put('${e.key}', '${m.key}', month);
      }
    }
  }

  /// Tests: back to nothing on the phone.
  void clear() {
    _months.clear();
    enabled = true;
  }
}

/// Where the times on screen come from.
sealed class TimesSource {
  const TimesSource();
}

class FromAladhan extends TimesSource {
  const FromAladhan(this.methodName);
  final String methodName;
}

class OnThisPhone extends TimesSource {
  const OnThisPhone();
}

/// "From aladhan.com · Muslim World League" or "Worked out on this phone".
String sourceLabel(TimesSource s, PrayerSettings settings) => switch (s) {
      FromAladhan(:final methodName) => 'From aladhan.com · ${methodName.isEmpty ? settings.method.label : methodName}',
      OnThisPhone() => 'Worked out on this phone',
    };

/// The HTTP client for aladhan.com; null where nothing is fetched (tests,
/// unless they give one).
final aladhanHttpProvider = Provider<http.Client?>((ref) {
  if (!kIsWeb && Platform.environment.containsKey('FLUTTER_TEST')) return null;
  final c = http.Client();
  ref.onDispose(c.close);
  return c;
});

const _storeKey = 'prayer_online.v1';

/// Keeps this month and next month of online times on the phone for the
/// place and settings, fetching what is missing. Its state says where
/// today's times come from; it changes when new times arrive, so the alerts
/// and the Fajr alarm are set again.
class PrayerTimesSync extends Notifier<TimesSource> {
  bool _loaded = false;
  Future<void>? _running;
  final _failedAt = <String, DateTime>{};

  /// A month that failed is tried again after this long (or on Retry).
  static const retryAfter = Duration(minutes: 10);

  OnlineTimings get _store => OnlineTimings.instance;

  @override
  TimesSource build() {
    ref.listen(companionPrefsProvider, (before, now) {
      if (!now.loaded) return;
      if (before != null && before.loaded && before.place == now.place && before.settings.toJson().toString() == now.settings.toJson().toString() && before.onlineTimes == now.onlineTimes) {
        return;
      }
      unawaited(sync());
    }, fireImmediately: true);
    return const OnThisPhone();
  }

  /// Fetches what is missing; [force] tries a failed month again at once.
  Future<void> sync({bool force = false}) {
    if (force) _failedAt.clear();
    return _running ??= _sync().whenComplete(() => _running = null);
  }

  Future<void> _sync() async {
    final prefs = ref.read(companionPrefsProvider);
    if (!prefs.loaded) return;
    _store.enabled = prefs.onlineTimes;
    SharedPreferences? sp;
    try {
      sp = await SharedPreferences.getInstance();
      if (!_loaded) {
        _loaded = true;
        _store.loadJson(jsonDecode(sp.getString(_storeKey) ?? 'null'));
      }
    } catch (_) {}
    if (!ref.mounted) return;
    _publish();
    if (!prefs.onlineTimes) return;
    final client = ref.read(aladhanHttpProvider);
    if (client == null) return;
    final place = prefs.place;
    final s = prefs.settings;
    final key = timingsKey(place.latitude, place.longitude, s);
    final today = _placeToday(place);
    final months = [DateTime.utc(today.year, today.month), DateTime.utc(today.year, today.month + 1)];
    final api = AladhanClient(client);
    var changed = false;
    for (final m in months) {
      final mk = monthKey(m.year, m.month);
      if (_store.has(key, mk)) continue;
      final failed = _failedAt['$key/$mk'];
      if (failed != null && clock.now().difference(failed) < retryAfter) continue;
      try {
        final got = await api.month(latitude: place.latitude, longitude: place.longitude, settings: s, year: m.year, month: m.month);
        _store.put(key, mk, got);
        changed = true;
      } catch (_) {
        _failedAt['$key/$mk'] = clock.now();
      }
      if (!ref.mounted) return;
    }
    if (changed) {
      final prev = DateTime.utc(today.year, today.month - 1);
      _store.prune(keepKey: key, from: monthKey(prev.year, prev.month));
      try {
        await sp?.setString(_storeKey, jsonEncode(_store.toJson()));
      } catch (_) {}
    }
    if (ref.mounted) _publish();
  }

  void _publish() {
    final prefs = ref.read(companionPrefsProvider);
    final place = prefs.place;
    final today = _placeToday(place);
    final key = timingsKey(place.latitude, place.longitude, prefs.settings);
    final m = _store.month(key, monthKey(today.year, today.month));
    final online = _store.enabled && m != null && m.days.containsKey(today.day);
    final next = online ? FromAladhan(m.methodName) : const OnThisPhone();
    final same = switch ((state, next)) {
      (FromAladhan(methodName: final a), FromAladhan(methodName: final b)) => a == b,
      (OnThisPhone(), OnThisPhone()) => true,
      _ => false,
    };
    // A new object even when the label is the same, so listeners set the
    // alerts again with the new times.
    if (!same || next is FromAladhan) state = next;
  }

  /// The place's own date (by its longitude), as prayer.dart counts days.
  static DateTime _placeToday(Place p) {
    final t = clock.now().toUtc().add(Duration(minutes: (p.longitude * 4).round()));
    return DateTime.utc(t.year, t.month, t.day);
  }
}

final prayerTimesSyncProvider = NotifierProvider<PrayerTimesSync, TimesSource>(PrayerTimesSync.new);

/// Finds a city by name on aladhan.com (the typed name only is sent).
final findPlaceOnlineProvider = Provider<Future<Place?> Function(String name)?>((ref) {
  final client = ref.watch(aladhanHttpProvider);
  if (client == null) return null;
  return (name) => AladhanClient(client).findPlace(name, clock.now());
});
