import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/core/app_locale.dart';
import 'package:rattil/core/formats.dart';

void main() {
  group('B-109 one date and time format', () {
    final t = DateTime(2026, 12, 22, 21, 5);

    test('12-hour times and "Tue 22 Dec" dates', () {
      expect(clockTime(t), '9:05 PM');
      expect(clockTime(DateTime(2026, 12, 22, 0, 30)), '12:30 AM');
      expect(dayDate(t), 'Tue 22 Dec');
      expect(dayDate(t, year: true), 'Tue 22 Dec 2026');
      expect(dateTime(t), 'Tue 22 Dec, 9:05 PM');
      expect(monthYear(t), 'December 2026');
      expect(fileDate(t), '2026-12-22');
    });

    test('lists say Today, Yesterday, then the date', () {
      final now = DateTime(2026, 12, 22, 23, 50);
      expect(dayLabel(DateTime(2026, 12, 22, 0, 1), now: now), 'Today');
      expect(dayLabel(DateTime(2026, 12, 21, 23, 59), now: now), 'Yesterday');
      expect(dayLabel(DateTime(2026, 12, 23, 9), now: now), 'Tomorrow');
      expect(dayLabel(DateTime(2026, 12, 20, 9), now: now), 'Sun 20 Dec');
      expect(whenLabel(DateTime(2026, 12, 21, 20, 15), now: now), 'Yesterday, 8:15 PM');
      // Across the new year: still the short date.
      expect(dayLabel(DateTime(2026, 12, 30, 9), now: DateTime(2027, 1, 2)), 'Wed 30 Dec');
      // Over the clock change (a 23-hour day) yesterday is still yesterday.
      expect(dayLabel(DateTime(2027, 3, 27, 23, 30), now: DateTime(2027, 3, 28, 23, 30)), 'Yesterday');
    });

    test('server notices with 24-hour times read like the app', () {
      expect(noticeText('Class at 21:00'), 'Class at 9:00 PM');
      expect(noticeText('We hold this time until Tue 05 Jan 09:30 (London time)'), 'We hold this time until Tue 5 Jan, 9:30 AM (London time)');
      expect(noticeText('Read 2:255 tonight'), 'Read 2:255 tonight');
      expect(noticeText('Class at 9:00 PM'), 'Class at 9:00 PM');
      // The same time as the class card shows.
      expect(noticeText('Class at 21:05'), 'Class at ${clockTime(t)}');
    });

    test('the staff 24-hour switch is off until the owner decides (Q-16)', () {
      expect(staffUse24Hour, isFalse);
      expect(clockTime(t, staff: true), '9:05 PM');
    });

    test('countdowns', () {
      expect(shortDuration(const Duration(minutes: 80)), '1 h 20 m');
      expect(shortDuration(const Duration(minutes: 45)), '45 m');
      expect(shortDuration(const Duration(hours: 2)), '2 h');
    });
  });

  group('B-108 plurals', () {
    test('one and many', () {
      expect(plural(1, 'absence'), '1 absence');
      expect(plural(1, 'makeup'), '1 makeup');
      expect(plural(1, 'learner'), '1 learner');
      expect(plural(1, 'late start'), '1 late start');
      expect(plural(1, 'report overdue'), '1 report overdue');
      expect(plural(1, 'complaint overdue'), '1 complaint overdue');
      expect(plural(0, 'absence'), '0 absences');
      expect(plural(2, 'late start'), '2 late starts');
      expect(plural(2, 'report overdue'), '2 reports overdue');
      expect(plural(3, 'complaint overdue'), '3 complaints overdue');
      expect(plural(2, 'class'), '2 classes');
      expect(plural(1, 'class'), '1 class');
    });
  });

  testWidgets('the app runs in en_GB: pickers start on Monday, times stay 12-hour', (tester) async {
    late MaterialLocalizations l;
    await tester.pumpWidget(MaterialApp(
      locale: appLocale,
      supportedLocales: const [appLocale],
      localizationsDelegates: appLocalizationsDelegates,
      home: Builder(builder: (c) {
        l = MaterialLocalizations.of(c);
        return Text(const TimeOfDay(hour: 21, minute: 0).format(c));
      }),
    ));
    expect(l.firstDayOfWeekIndex, 1);
    expect(find.text('9:00 PM'), findsOneWidget);
  });
}
