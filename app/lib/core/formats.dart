import 'package:intl/intl.dart';

import 'clock.dart';

/// B-109: one date and time format for the whole app.
///
/// Times are 12-hour ("9:00 PM"), dates "Tue 22 Dec", lists say "Today",
/// "Yesterday", then "Mon 21 Dec". The patterns are fixed to English, so
/// they read the same whatever the phone's locale (the app runs in en_GB
/// for pickers, which would otherwise give "21:00").

/// Q-16: staff may later see 24-hour times. One switch, off until the
/// owner answers; [clockTime] with `staff: true` follows it.
const staffUse24Hour = false;

final _h12 = DateFormat('h:mm a', 'en_US');
final _h24 = DateFormat('HH:mm', 'en_US');
final _day = DateFormat('EEE d MMM', 'en_US');
final _dayYear = DateFormat('EEE d MMM y', 'en_US');
final _dayLong = DateFormat('EEEE d MMMM', 'en_US');
final _dayLongYear = DateFormat('EEEE d MMMM y', 'en_US');
final _shortDay = DateFormat('d MMM', 'en_US');
final _shortDayYear = DateFormat('d MMM y', 'en_US');
final _month = DateFormat('MMMM y', 'en_US');
final _monthName = DateFormat('MMMM', 'en_US');
final _weekday = DateFormat('EEEE', 'en_US');
final _weekdayShort = DateFormat('EEE', 'en_US');
final _fileDate = DateFormat('yyyy-MM-dd', 'en_US');

/// "9:00 PM" for a wall-clock time, formatted as given (no zone change).
/// Use it for times already in the zone to show, such as [inZone]'s.
String clockTime(DateTime wall, {bool staff = false}) => (staff && staffUse24Hour ? _h24 : _h12).format(wall);

/// "9:00 PM" in the phone's time.
String localTime(DateTime t, {bool staff = false}) => clockTime(t.toLocal(), staff: staff);

/// "Tue 22 Dec" (the phone's date). [year] adds the year: "Tue 22 Dec 2026".
String dayDate(DateTime t, {bool year = false}) => (year ? _dayYear : _day).format(t.toLocal());

/// "Tuesday 22 December" for page headings; [year] adds the year.
String longDate(DateTime t, {bool year = false}) => (year ? _dayLongYear : _dayLong).format(t.toLocal());

/// "22 Dec" for short ranges and table headers; [year] adds the year.
String shortDate(DateTime t, {bool year = false}) => (year ? _shortDayYear : _shortDay).format(t.toLocal());

/// "Tue 22 Dec, 9:00 PM".
String dateTime(DateTime t, {bool year = false}) => '${dayDate(t, year: year)}, ${localTime(t)}';

/// "Tue 22 Dec 2026, 9:00 PM" (PDFs and bills, which are kept).
String dateTimeYear(DateTime t) => dateTime(t, year: true);

/// "December 2026".
String monthYear(DateTime t) => _month.format(t);

/// "December".
String monthName(DateTime t) => _monthName.format(t);

/// "Tuesday" ([short]: "Tue").
String weekdayName(DateTime t, {bool short = false}) => (short ? _weekdayShort : _weekday).format(t.toLocal());

/// "2026-12-22" for file names.
String fileDate(DateTime t) => _fileDate.format(t.toLocal());

DateTime _dateOnly(DateTime t) => DateTime(t.year, t.month, t.day);

/// "Today", "Yesterday", "Tomorrow", else "Mon 21 Dec" (with the year when
/// it is not this year). [now] defaults to the app clock.
String dayLabel(DateTime t, {DateTime? now}) {
  final d = _dateOnly(t.toLocal());
  final today = _dateOnly((now ?? clock.now()).toLocal());
  // Compare calendar dates, not hours: clock changes make 23 or 25 hour days.
  if (d == today) return 'Today';
  if (d == DateTime(today.year, today.month, today.day - 1)) return 'Yesterday';
  if (d == DateTime(today.year, today.month, today.day + 1)) return 'Tomorrow';
  return dayDate(t, year: d.difference(today).inDays.abs() > 300);
}

/// "Today, 9:00 PM", "Yesterday, 8:15 AM", "Mon 21 Dec, 9:00 PM": for lists
/// of notices, messages and complaints.
String whenLabel(DateTime t, {DateTime? now}) => '${dayLabel(t, now: now)}, ${localTime(t)}';

/// Server notices write times as "21:00" or "Tue 22 Dec 21:00": show them as
/// "9:00 PM" and "Tue 22 Dec, 9:00 PM" like the rest of the app. Only
/// two-digit hours are changed, so Quran references ("2:255") stay.
String noticeText(String text) {
  if (staffUse24Hour) return text;
  final days = RegExp(r'\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun) 0?(\d{1,2}) (Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec) (?=\d{2}:\d{2}\b)');
  var out = text.replaceAllMapped(days, (m) => '${m[1]} ${int.parse(m[2]!)} ${m[3]}, ');
  out = out.replaceAllMapped(RegExp(r'\b([01]\d|2[0-3]):([0-5]\d)\b(?!\s?[AaPp]\.?[Mm])'), (m) {
    final h = int.parse(m[1]!);
    final h12 = h % 12 == 0 ? 12 : h % 12;
    return '$h12:${m[2]} ${h < 12 ? 'AM' : 'PM'}';
  });
  return out;
}

/// "1 learner", "3 learners": a count with its noun (B-108). [many] for
/// irregular plurals ("1 class", "2 classes").
String plural(int n, String one, [String? many]) => '$n ${n == 1 ? one : many ?? _pluralOf(one)}';

String _pluralOf(String one) {
  final words = one.split(' ');
  if (words.length > 1) {
    // "report overdue" → "reports overdue"; "late start" → "late starts".
    const after = {'overdue', 'due', 'left', 'open', 'missing', 'waiting', 'unread', 'sent', 'marked'};
    final i = after.contains(words.last) ? words.length - 2 : words.length - 1;
    words[i] = _pluralOf(words[i]);
    return words.join(' ');
  }
  // "class" → "classes", "absence" → "absences", "makeup" → "makeups".
  if (one.endsWith('ss') || one.endsWith('sh') || one.endsWith('ch') || one.endsWith('x')) return '${one}es';
  return '${one}s';
}

/// "1 h 20 m", "45 m", "2 h": a short duration for countdowns.
String shortDuration(Duration d) {
  final m = d.inMinutes.abs();
  if (m < 60) return '$m m';
  final h = m ~/ 60, r = m % 60;
  return r == 0 ? '$h h' : '$h h $r m';
}

/// A fixed format as an object, for code that keeps a formatter in a
/// variable (`time.format(t)`). Formats the fields as given, like intl's
/// DateFormat: call `.toLocal()` first for the phone's time.
class Fmt {
  const Fmt(this._f);
  final String Function(DateTime) _f;
  String format(DateTime t) => _f(t);
}

String _asGivenDay(DateTime t) => _day.format(t);
String _asGivenShortDay(DateTime t) => _shortDay.format(t);
String _asGivenDayYear(DateTime t) => _dayYear.format(t);
String _asGivenTime(DateTime t) => clockTime(t);

/// "9:00 PM".
const timeFormat = Fmt(_asGivenTime);

/// "Tue 22 Dec".
const dayFormat = Fmt(_asGivenDay);

/// "22 Dec".
const shortDayFormat = Fmt(_asGivenShortDay);

/// "Tue 22 Dec 2026" (PDFs and bills, which are kept).
const dayYearFormat = Fmt(_asGivenDayYear);

/// A short name for the phone's time zone, for a small tag: "PKT", "GMT",
/// "UTC". Phones that give a long name ("Pakistan Standard Time") get its
/// usual abbreviation, or its initials.
String zoneTag([DateTime? at]) {
  final name = (at ?? clock.now()).timeZoneName.trim();
  if (!name.contains(' ')) return name;
  const known = {
    'Coordinated Universal Time': 'UTC',
    'Greenwich Mean Time': 'GMT',
    'British Summer Time': 'BST',
    'Irish Standard Time': 'IST',
    'Pakistan Standard Time': 'PKT',
    'Eastern Standard Time': 'EST',
    'Eastern Daylight Time': 'EDT',
    'Central Standard Time': 'CST',
    'Central Daylight Time': 'CDT',
    'Mountain Standard Time': 'MST',
    'Mountain Daylight Time': 'MDT',
    'Pacific Standard Time': 'PST',
    'Pacific Daylight Time': 'PDT',
    'Atlantic Standard Time': 'AST',
    'Atlantic Daylight Time': 'ADT',
    'Newfoundland Standard Time': 'NST',
    'Central European Standard Time': 'CET',
    'Central European Summer Time': 'CEST',
    'Gulf Standard Time': 'GST',
    'Arabian Standard Time': 'AST',
  };
  return known[name] ?? name.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).map((w) => w[0].toUpperCase()).join();
}

/// "£1,250", "£12.50", "CA$135", "Rs 30,000": an amount in [currency] with
/// its symbol, a thousands separator, and pence only when there are some.
String moneyAmount(double v, String currency) {
  const symbols = {'GBP': '£', 'EUR': '€', 'USD': r'$', 'CAD': r'CA$', 'PKR': 'Rs ', 'SAR': 'SAR '};
  final whole = (v * 100).round() % 100 == 0;
  return NumberFormat.currency(locale: 'en_GB', symbol: symbols[currency] ?? '$currency ', decimalDigits: whole ? 0 : 2).format(v);
}
