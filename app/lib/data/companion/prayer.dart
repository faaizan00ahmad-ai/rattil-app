import 'package:adhan/adhan.dart' as adhan;

/// Prayer times, worked out on the phone with the `adhan` package (MIT).
/// No network and no location leaves the phone.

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

/// The next prayer (not sunrise) after [now], looking into tomorrow.
({Prayer prayer, DateTime at}) nextPrayer({
  required double latitude,
  required double longitude,
  required DateTime now,
  PrayerSettings settings = const PrayerSettings(),
}) {
  final local = now.toLocal();
  for (var add = 0; add < 2; add++) {
    final day = prayerDay(
      latitude: latitude,
      longitude: longitude,
      date: DateTime(local.year, local.month, local.day + add),
      settings: settings,
    );
    for (final p in Prayer.values) {
      if (p == Prayer.sunrise) continue;
      if (day[p].isAfter(now)) return (prayer: p, at: day[p]);
    }
  }
  final d = prayerDay(latitude: latitude, longitude: longitude, date: DateTime(local.year, local.month, local.day + 2), settings: settings);
  return (prayer: Prayer.fajr, at: d[Prayer.fajr]);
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
  final local = now.toLocal();
  for (var add = 0; add > -2; add--) {
    final day = prayerDay(
      latitude: latitude,
      longitude: longitude,
      date: DateTime(local.year, local.month, local.day + add),
      settings: settings,
    );
    for (final p in Prayer.values.reversed) {
      if (p == Prayer.sunrise) continue;
      if (!day[p].isAfter(now)) return (prayer: p, at: day[p]);
    }
  }
  final d = prayerDay(latitude: latitude, longitude: longitude, date: DateTime(local.year, local.month, local.day - 2), settings: settings);
  return (prayer: Prayer.isha, at: d[Prayer.isha]);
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

/// One alert to give: [prayer] begins [at] (UTC).
typedef PrayerAlert = ({Prayer prayer, DateTime at});

/// Every alert from [from] for [days] calendar days, in time order: the
/// list a phone reminder service schedules.
List<PrayerAlert> upcomingAlerts({
  required double latitude,
  required double longitude,
  required DateTime from,
  required Set<Prayer> alerts,
  PrayerSettings settings = const PrayerSettings(),
  int days = 7,
}) {
  final local = from.toLocal();
  final out = <PrayerAlert>[];
  for (var add = 0; add < days; add++) {
    final day = prayerDay(
      latitude: latitude,
      longitude: longitude,
      date: DateTime(local.year, local.month, local.day + add),
      settings: settings,
    );
    for (final p in Prayer.values) {
      if (p == Prayer.sunrise || !alerts.contains(p)) continue;
      if (day[p].isAfter(from)) out.add((prayer: p, at: day[p]));
    }
  }
  return out;
}
