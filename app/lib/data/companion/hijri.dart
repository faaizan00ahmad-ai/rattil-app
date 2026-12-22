import 'package:hijri/hijri_array.dart' as hijri_names;
import 'package:hijri/hijri_calendar.dart';

/// A Hijri date (Umm al-Qura calendar, from the `hijri` package, BSD-2).
class HijriDate {
  const HijriDate(this.year, this.month, this.day);
  final int year;
  final int month;
  final int day;

  String get monthName => hijriMonthName(month);

  @override
  String toString() => '$day $monthName $year AH';

  @override
  bool operator ==(Object other) => other is HijriDate && other.year == year && other.month == month && other.day == day;
  @override
  int get hashCode => Object.hash(year, month, day);
}

/// English month names as the hijri package gives them.
String hijriMonthName(int month) => hijri_names.monthNames[month] ?? '';

/// The Hijri date of the Gregorian calendar day [date]. [adjustDays] is the
/// Admin's moon-sighting correction (-2 to 2): +1 means the local Hijri date
/// is one day ahead of Umm al-Qura.
HijriDate toHijri(DateTime date, {int adjustDays = 0}) {
  HijriCalendar.language = 'en';
  final d = DateTime(date.year, date.month, date.day + adjustDays.clamp(-2, 2));
  final h = HijriCalendar.fromDate(d);
  return HijriDate(h.hYear, h.hMonth, h.hDay);
}

/// The Gregorian day of a Hijri date, with the same correction.
DateTime fromHijri(int year, int month, int day, {int adjustDays = 0}) {
  final g = HijriCalendar().hijriToGregorian(year, month, day);
  return DateTime(g.year, g.month, g.day - adjustDays.clamp(-2, 2));
}

/// Days in a Hijri month (29 or 30).
int hijriMonthLength(int year, int month) => HijriCalendar().getDaysInMonth(year, month);

/// The main dates of the Islamic year, as plain English labels.
class IslamicDay {
  const IslamicDay(this.month, this.day, this.label);
  final int month;
  final int day;
  final String label;
}

const islamicDays = [
  IslamicDay(1, 1, 'Islamic New Year'),
  IslamicDay(1, 10, 'Day of Ashura'),
  IslamicDay(9, 1, 'Ramadan begins'),
  IslamicDay(9, 27, '27th night of Ramadan'),
  IslamicDay(10, 1, 'Eid al-Fitr'),
  IslamicDay(12, 8, 'Hajj begins'),
  IslamicDay(12, 9, 'Day of Arafah'),
  IslamicDay(12, 10, 'Eid al-Adha'),
];

String? islamicDayLabel(HijriDate h) => islamicDays.where((d) => d.month == h.month && d.day == h.day).firstOrNull?.label;

/// Ramadan as Gregorian days: this year's while it is Ramadan or still to
/// come, otherwise next year's. Starts follow Umm al-Qura with the Admin's
/// correction; local moon sighting can move them by a day.
({int year, List<DateTime> days}) ramadanFor(DateTime today, {int adjustDays = 0}) {
  final h = toHijri(today, adjustDays: adjustDays);
  final year = h.month <= 9 ? h.year : h.year + 1;
  final first = fromHijri(year, 9, 1, adjustDays: adjustDays);
  final length = hijriMonthLength(year, 9);
  return (year: year, days: [for (var i = 0; i < length; i++) DateTime(first.year, first.month, first.day + i)]);
}
