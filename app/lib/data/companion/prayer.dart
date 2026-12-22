import 'package:adhan/adhan.dart' as adhan;

/// Prayer times, worked out on the phone with the `adhan` package (MIT).
/// No network and no location leaves the phone.

enum PrayerMethod {
  karachi('University of Islamic Sciences, Karachi', adhan.CalculationMethod.karachi),
  mwl('Muslim World League', adhan.CalculationMethod.muslim_world_league),
  isna('ISNA (North America)', adhan.CalculationMethod.north_america),
  ummAlQura('Umm al-Qura, Makkah', adhan.CalculationMethod.umm_al_qura),
  moonsighting('Moonsighting Committee', adhan.CalculationMethod.moon_sighting_committee),
  egyptian('Egyptian General Authority', adhan.CalculationMethod.egyptian);

  const PrayerMethod(this.label, this.method);
  final String label;
  final adhan.CalculationMethod method;
}

enum AsrSchool {
  shafi('Standard (Shafi, Maliki, Hanbali)'),
  hanafi('Hanafi');

  const AsrSchool(this.label);
  final String label;
}

/// What to do where the sky never gets dark enough for Fajr and Isha by
/// angle (the UK, Ireland and Canada in summer).
enum HighLatitude {
  automatic('Automatic (recommended)'),
  middleOfNight('Middle of the night'),
  seventhOfNight('One-seventh of the night'),
  twilightAngle('Twilight angle');

  const HighLatitude(this.label);
  final String label;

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
