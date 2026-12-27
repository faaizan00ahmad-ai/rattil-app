import 'package:adhan/adhan.dart' as adhan;

import 'prayer_online.dart';

/// Prayer times, worked out on the phone with the `adhan` package (MIT),
/// or, where a month of them came from aladhan.com and is kept on the phone,
/// those (prayer_online.dart, R6-4).

enum PrayerMethod {
  karachi('University of Islamic Sciences, Karachi', 'Karachi', adhan.CalculationMethod.karachi),
  mwl('Muslim World League', 'MWL', adhan.CalculationMethod.muslim_world_league),
  isna('ISNA (North America)', 'ISNA', adhan.CalculationMethod.north_america),
  ummAlQura('Umm al-Qura, Makkah', 'Umm al-Qura', adhan.CalculationMethod.umm_al_qura),
  moonsighting('Moonsighting Committee', 'Moonsighting', adhan.CalculationMethod.moon_sighting_committee),
  egyptian('Egyptian General Authority', 'Egyptian', adhan.CalculationMethod.egyptian);

  const PrayerMethod(this.label, this.short, this.method);
  final String label;

  /// For the place card: "Karachi method".
  final String short;
  final adhan.CalculationMethod method;
}

enum AsrSchool {
  shafi('Standard (Shafi, Maliki, Hanbali)', 'Standard'),
  hanafi('Hanafi', 'Hanafi');

  const AsrSchool(this.label, this.short);
  final String label;
  final String short;
}

/// What to do where the sky never gets dark enough for Fajr and Isha by
/// angle (the UK, Ireland and Canada in summer).
enum HighLatitude {
  automatic('Automatic (recommended)', 'Automatic'),
  middleOfNight('Middle of the night', 'Middle'),
  seventhOfNight('One-seventh of the night', '1/7 night'),
  twilightAngle('Twilight angle', 'Angle');

  const HighLatitude(this.label, this.short);
  final String label;
  final String short;

  /// Automatic follows the adhan library's recommendation: one-seventh of the
  /// night above 48 degrees, middle of the night below.
  adhan.HighLatitudeRule ruleFor(double latitude) => switch (this) {
    HighLatitude.automatic =>
      latitude.abs() > 48 ? adhan.HighLatitudeRule.seventh_of_the_night : adhan.HighLatitudeRule.middle_of_the_night,
    HighLatitude.middleOfNight => adhan.HighLatitudeRule.middle_of_the_night,
    HighLatitude.seventhOfNight => adhan.HighLatitudeRule.seventh_of_the_night,
    HighLatitude.twilightAngle => adhan.HighLatitudeRule.twilight_angle,
  };
}

class PrayerSettings {
  const PrayerSettings({this.method = PrayerMethod.mwl, this.asr = AsrSchool.shafi, this.highLatitude = HighLatitude.automatic});
  final PrayerMethod method;
  final AsrSchool asr;
  final HighLatitude highLatitude;

  PrayerSettings copyWith({PrayerMethod? method, AsrSchool? asr, HighLatitude? highLatitude}) =>
      PrayerSettings(method: method ?? this.method, asr: asr ?? this.asr, highLatitude: highLatitude ?? this.highLatitude);

  Map<String, String> toJson() => {'method': method.name, 'asr': asr.name, 'high': highLatitude.name};

  static PrayerSettings fromJson(Map<String, Object?> j, {PrayerSettings fallback = const PrayerSettings()}) {
    T pick<T extends Enum>(List<T> all, Object? name, T d) => all.where((e) => e.name == name).firstOrNull ?? d;
    return PrayerSettings(
      method: pick(PrayerMethod.values, j['method'], fallback.method),
      asr: pick(AsrSchool.values, j['asr'], fallback.asr),
      highLatitude: pick(HighLatitude.values, j['high'], fallback.highLatitude),
    );
  }
}

enum Prayer {
  fajr('Fajr'),
  sunrise('Sunrise'),
  dhuhr('Dhuhr'),
  asr('Asr'),
  maghrib('Maghrib'),
  isha('Isha');

  const Prayer(this.label);
  final String label;
}

/// One day's times, as UTC instants.
class PrayerDay {
  const PrayerDay(this.times);
  final Map<Prayer, DateTime> times;

  DateTime operator [](Prayer p) => times[p]!;
}

/// Times for the calendar [date] (year, month, day) at [latitude], [longitude].
PrayerDay prayerDay({
  required double latitude,
  required double longitude,
  required DateTime date,
  PrayerSettings settings = const PrayerSettings(),
}) {
  final online = OnlineTimings.instance.lookup(latitude, longitude, date, settings);
  if (online != null) return online;
  return prayerDayOnPhone(latitude: latitude, longitude: longitude, date: date, settings: settings);
}

/// The times worked out on the phone, whatever is kept from aladhan.com.
PrayerDay prayerDayOnPhone({
  required double latitude,
  required double longitude,
  required DateTime date,
  PrayerSettings settings = const PrayerSettings(),
}) {
  final params = settings.method.method.getParameters()
    ..madhab = settings.asr == AsrSchool.hanafi ? adhan.Madhab.hanafi : adhan.Madhab.shafi
    ..highLatitudeRule = settings.highLatitude.ruleFor(latitude);
  final t = adhan.PrayerTimes.utc(adhan.Coordinates(latitude, longitude), adhan.DateComponents(date.year, date.month, date.day), params);
  DateTime u(DateTime d) {
    final x = d.toUtc();
    return DateTime.utc(x.year, x.month, x.day, x.hour, x.minute);
  }

  return PrayerDay({
    Prayer.fajr: u(t.fajr),
    Prayer.sunrise: u(t.sunrise),
    Prayer.dhuhr: u(t.dhuhr),
    Prayer.asr: u(t.asr),
    Prayer.maghrib: u(t.maghrib),
    Prayer.isha: u(t.isha),
  });
}

/// The calendar date at the place (by its longitude: the sun's time), so a
/// phone in another time zone still gets the place's own days.
DateTime _placeDate(DateTime now, double longitude) {
  final t = now.toUtc().add(Duration(minutes: (longitude * 4).round()));
  return DateTime.utc(t.year, t.month, t.day);
}

/// Every prayer (not sunrise) from [fromDay] to [toDay] days around the
/// place's own date at [now], in time order.
List<({Prayer prayer, DateTime at})> _prayersAround({
  required double latitude,
  required double longitude,
  required DateTime now,
  required PrayerSettings settings,
  int fromDay = -1,
  int toDay = 1,
}) {
  final base = _placeDate(now, longitude);
  final out = <({Prayer prayer, DateTime at})>[];
  for (var add = fromDay; add <= toDay; add++) {
    final day = prayerDay(
      latitude: latitude,
      longitude: longitude,
      date: DateTime.utc(base.year, base.month, base.day + add),
      settings: settings,
    );
    for (final p in Prayer.values) {
      if (p != Prayer.sunrise) out.add((prayer: p, at: day[p]));
    }
  }
  out.sort((x, y) => x.at.compareTo(y.at));
  return out;
}

/// The next prayer (not sunrise) after [now], looking into tomorrow (after
/// Isha it is tomorrow's Fajr). Days are the place's own, so it works when
/// the phone is set to another time zone.
({Prayer prayer, DateTime at}) nextPrayer({
  required double latitude,
  required double longitude,
  required DateTime now,
  PrayerSettings settings = const PrayerSettings(),
}) {
  final all = _prayersAround(latitude: latitude, longitude: longitude, now: now, settings: settings, toDay: 2);
  return all.firstWhere((x) => x.at.isAfter(now), orElse: () => all.last);
}

/// "2 h 05 min", "12 min", "under a minute".
String countdown(Duration d) {
  if (d.inMinutes < 1) return 'under a minute';
  final h = d.inHours, m = d.inMinutes % 60;
  return h == 0 ? '$m min' : '$h h ${m.toString().padLeft(2, '0')} min';
}

/// The prayer (not sunrise) that last began at or before [now], looking
/// back into yesterday. With [nextPrayer] it gives the span the countdown
/// ring fills.
({Prayer prayer, DateTime at}) previousPrayer({
  required double latitude,
  required double longitude,
  required DateTime now,
  PrayerSettings settings = const PrayerSettings(),
}) {
  final all = _prayersAround(latitude: latitude, longitude: longitude, now: now, settings: settings, fromDay: -2);
  return all.lastWhere((x) => !x.at.isAfter(now), orElse: () => all.first);
}

/// How far through the wait for the next prayer we are, 0 to 1.
double waitProgress({required DateTime from, required DateTime to, required DateTime now}) {
  final total = to.difference(from).inSeconds;
  if (total <= 0) return 1;
  return (now.difference(from).inSeconds / total).clamp(0, 1).toDouble();
}

/// A ticking countdown: "34:12" under an hour, "2:05:09" above.
String clockCountdown(Duration d) {
  if (d.isNegative) return '0:00';
  String two(int n) => n.toString().padLeft(2, '0');
  final h = d.inHours, m = d.inMinutes % 60, s = d.inSeconds % 60;
  return h == 0 ? '$m:${two(s)}' : '$h:${two(m)}:${two(s)}';
}

/// Dhuhr on a Friday is Jumu'ah.
bool isJumuah(DateTime localDay) => localDay.weekday == DateTime.friday;

/// The prayer's name on [localDay]: "Jumu'ah" for Dhuhr on Fridays.
String prayerLabel(Prayer p, DateTime localDay) => p == Prayer.dhuhr && isJumuah(localDay) ? "Jumu'ah" : p.label;

/// One alert to give: [prayer] begins [at] (UTC). [before] is a reminder
/// that many minutes ahead (0: the alert at the time itself).
typedef PrayerAlert = ({Prayer prayer, DateTime at});

/// Every prayer start from [from] for [days] days, in time order: the list
/// a phone reminder service schedules (for the prayers in [alerts]).
List<PrayerAlert> upcomingAlerts({
  required double latitude,
  required double longitude,
  required DateTime from,
  required Set<Prayer> alerts,
  PrayerSettings settings = const PrayerSettings(),
  int days = 7,
}) {
  final until = from.add(Duration(days: days));
  return [
    for (final x in _prayersAround(latitude: latitude, longitude: longitude, now: from, settings: settings, toDay: days))
      if (alerts.contains(x.prayer) && x.at.isAfter(from) && !x.at.isAfter(until)) x,
  ];
}
