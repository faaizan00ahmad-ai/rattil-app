import 'package:intl/intl.dart';

import 'shift.dart';

/// Family time zones for staff screens (B-124, B-125). The academy serves
/// the UK, Ireland, the US and Canada, and staff work in Pakistan, so the
/// rules for those zones are kept here (no time zone database needed).
/// An unknown zone gives null: the screens then show only the staff time.

/// Standard offset in minutes, and whether the zone uses daylight saving.
const _northAmerica = <String, (int, bool)>{
  'America/St_Johns': (-210, true),
  'America/Halifax': (-240, true),
  'America/New_York': (-300, true),
  'America/Toronto': (-300, true),
  'America/Detroit': (-300, true),
  'America/Montreal': (-300, true),
  'America/Chicago': (-360, true),
  'America/Winnipeg': (-360, true),
  'America/Regina': (-360, false),
  'America/Denver': (-420, true),
  'America/Edmonton': (-420, true),
  'America/Phoenix': (-420, false),
  'America/Los_Angeles': (-480, true),
  'America/Vancouver': (-480, true),
  'America/Anchorage': (-540, true),
  'Pacific/Honolulu': (-600, false),
};

const _europe = {'Europe/London': 0, 'Europe/Dublin': 0, 'Europe/Belfast': 0};

DateTime _lastSunday(int year, int month) {
  final last = DateTime.utc(year, month + 1, 0);
  return DateTime.utc(year, month, last.day - last.weekday % 7);
}

DateTime _nthSunday(int year, int month, int n) {
  final first = DateTime.utc(year, month, 1);
  final firstSunday = 1 + (7 - first.weekday % 7) % 7;
  return DateTime.utc(year, month, firstSunday + 7 * (n - 1));
}

/// The zone's offset from UTC at instant [utc], or null for an unknown zone.
Duration? zoneOffset(String? zone, DateTime utc) {
  if (zone == null) return null;
  final t = utc.toUtc();
  if (zone == 'UTC' || zone == 'Etc/UTC') return Duration.zero;
  if (zone == 'Asia/Karachi') return pktOffset;
  final eu = _europe[zone];
  if (eu != null) {
    // Last Sunday of March to the last Sunday of October, at 01:00 UTC.
    final from = _lastSunday(t.year, 3).add(const Duration(hours: 1));
    final to = _lastSunday(t.year, 10).add(const Duration(hours: 1));
    final summer = !t.isBefore(from) && t.isBefore(to);
    return Duration(minutes: eu + (summer ? 60 : 0));
  }
  final na = _northAmerica[zone];
  if (na != null) {
    final (std, dst) = na;
    if (!dst) return Duration(minutes: std);
    // Second Sunday of March, 2:00 local standard time, to the first Sunday
    // of November, 2:00 local daylight time.
    final from = _nthSunday(t.year, 3, 2).add(Duration(minutes: 120 - std));
    final to = _nthSunday(t.year, 11, 1).add(Duration(minutes: 120 - std - 60));
    final summer = !t.isBefore(from) && t.isBefore(to);
    return Duration(minutes: std + (summer ? 60 : 0));
  }
  return null;
}

/// The wall-clock time in [zone] (as a UTC-flagged DateTime), or null.
DateTime? inZone(DateTime utc, String? zone) {
  final off = zoneOffset(zone, utc);
  return off == null ? null : utc.toUtc().add(off);
}

/// "Toronto", "London", "New York": the city of a zone id.
String zonePlace(String zone) => zone.split('/').last.replaceAll('_', ' ');

/// The office's short name: "UK" for London, "Ireland" for Dublin,
/// otherwise the city.
String zoneShort(String zone) => switch (zone) {
      'Europe/London' || 'Europe/Belfast' => 'UK',
      'Europe/Dublin' => 'Ireland',
      'Asia/Karachi' => 'PKT',
      _ => zonePlace(zone),
    };

/// "9:05 PM Toronto": the family's time, or null for an unknown zone.
String? familyTime(DateTime utc, String? zone, {bool short = false}) {
  final local = inZone(utc, zone);
  if (local == null) return null;
  return '${DateFormat.jm().format(local)} ${short ? zoneShort(zone!) : zonePlace(zone!)}';
}

/// A staff class time: "2:05 AM · 9:05 PM Toronto" (the phone's time, then
/// the family's). Only the phone's time when the family's zone is unknown
/// or the same as the phone's.
String staffClassTime(DateTime utc, String? zone) {
  final mine = DateFormat.jm().format(utc.toLocal());
  final off = zoneOffset(zone, utc);
  if (off == null || off == utc.toLocal().timeZoneOffset) return mine;
  return '$mine · ${familyTime(utc, zone)}';
}

/// "9:00 PM UK · 2:00 AM PKT" for the office (B-125), in the order the
/// office picked: [first] is 'family', 'pk' or 'device' (the device's own
/// time first: Pakistan time on a phone in Pakistan, else the family's).
String officeClassTime(DateTime utc, String? zone, {String first = 'device'}) {
  final pk = '${DateFormat.jm().format(utc.toUtc().add(pktOffset))} PKT';
  final fam = familyTime(utc, zone, short: true);
  if (fam == null || zone == 'Asia/Karachi') return pk;
  final pkFirst = switch (first) {
    'pk' => true,
    'family' => false,
    _ => utc.toLocal().timeZoneOffset == pktOffset,
  };
  return pkFirst ? '$pk · $fam' : '$fam · $pk';
}

/// "9:14 PM in London": the time for the family now (chat header, B-124).
String? familyNowIn(String? zone, DateTime now) {
  final local = inZone(now, zone);
  return local == null ? null : '${DateFormat.jm().format(local)} in ${zonePlace(zone!)}';
}

/// "9:05 PM Toronto for the family": the line under a staff class time
/// (B-124), or null when the family's zone is unknown or has the phone's
/// own offset (then the phone's time already is the family's).
String? familyLine(DateTime utc, String? zone) {
  final off = zoneOffset(zone, utc);
  if (off == null || off == utc.toLocal().timeZoneOffset) return null;
  return '${familyTime(utc, zone)} for the family';
}
