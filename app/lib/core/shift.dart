import 'formats.dart';

import 'clock.dart';

/// Pakistan time is UTC+5 all year (no daylight saving).
const pktOffset = Duration(hours: 5);

/// The staff's working "day": the night shift runs about 21:00–04:15
/// Pakistan time in winter and an hour earlier in summer (docs/03), so it
/// crosses midnight. Teacher and QC "Today" is the shift that covers
/// 12:00 noon Pakistan time to 11:59 the next day, whatever the phone's zone.
class StaffShift {
  const StaffShift(this.start);

  /// 12:00 noon Pakistan time, in UTC.
  final DateTime start;

  /// 12:00 noon Pakistan time the next day (exclusive), in UTC.
  DateTime get end => start.add(const Duration(days: 1));

  /// The shift before this one (for "Still to do").
  StaffShift get previous => StaffShift(start.subtract(const Duration(days: 1)));

  bool contains(DateTime t) => !t.toUtc().isBefore(start) && t.toUtc().isBefore(end);

  /// "Tonight · Tue 22 → Wed 23 Dec" (dates in Pakistan time).
  String get title {
    final a = start.add(pktOffset);
    final b = end.add(pktOffset);
    // Formatted as given: a and b are already Pakistan wall-clock times.
    final first = a.month == b.month ? dayFormat.format(a).replaceFirst(RegExp(r' \S+$'), '') : dayFormat.format(a);
    return 'Tonight · $first → ${dayFormat.format(b)}';
  }

  @override
  bool operator ==(Object other) => other is StaffShift && other.start == start;

  @override
  int get hashCode => start.hashCode;
}

/// The shift [now] (default: the clock) falls in.
StaffShift shiftAt([DateTime? now]) {
  final pk = (now ?? clock.now()).toUtc().add(pktOffset);
  var noon = DateTime.utc(pk.year, pk.month, pk.day, 12);
  if (pk.isBefore(noon)) noon = DateTime.utc(pk.year, pk.month, pk.day - 1, 12);
  return StaffShift(noon.subtract(pktOffset));
}
