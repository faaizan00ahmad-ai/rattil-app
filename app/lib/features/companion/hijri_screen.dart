import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/clock.dart';
import '../../data/companion/companion_repository.dart';
import '../../data/companion/hijri.dart';

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String shortDate(DateTime d) => '${d.day} ${_months[d.month - 1]} ${d.year}';

/// "Tue 22 Dec".
String weekdayDate(DateTime d) => '${_weekdays[d.weekday - 1]} ${d.day} ${_months[d.month - 1]}';

/// Today's Hijri date (with the Admin's moon-sighting correction), a month
/// view and the main dates of the year.
class HijriCalendarScreen extends ConsumerStatefulWidget {
  const HijriCalendarScreen({super.key});

  @override
  ConsumerState<HijriCalendarScreen> createState() => _HijriCalendarScreenState();
}

class _HijriCalendarScreenState extends ConsumerState<HijriCalendarScreen> {
  int _monthOffset = 0;

  @override
  Widget build(BuildContext context) {
    final adjust = ref.watch(companionProvider).value?.hijriAdjust ?? 0;
    final now = clock.now().toLocal();
    final today = toHijri(now, adjustDays: adjust);
    var y = today.year, m = today.month + _monthOffset;
    while (m > 12) {
      m -= 12;
      y++;
    }
    while (m < 1) {
      m += 12;
      y--;
    }
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final length = hijriMonthLength(y, m);
    final first = fromHijri(y, m, 1, adjustDays: adjust);
    final blanks = first.weekday - 1;
    final todayLabel = islamicDayLabel(today);
    return Scaffold(
      appBar: AppBar(title: const Text('Hijri calendar')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 8),
        children: [
          Card(
            margin: const EdgeInsets.all(12),
            color: scheme.primaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Text('$today', key: const ValueKey('hijri-today'), style: text.titleLarge, textAlign: TextAlign.center),
                  Text(shortDate(now)),
                  if (todayLabel != null) Text(todayLabel, style: text.titleMedium),
                  if (adjust != 0)
                    Text(
                      'Adjusted ${adjust > 0 ? '+' : ''}$adjust day${adjust.abs() == 1 ? '' : 's'} for local moon sighting',
                      style: text.bodySmall,
                    ),
                ],
              ),
            ),
          ),
          Row(
            children: [
              IconButton(tooltip: 'Previous month', icon: const Icon(Icons.chevron_left), onPressed: () => setState(() => _monthOffset--)),
              Expanded(
                child: Text('${hijriMonthName(m)} $y', textAlign: TextAlign.center, style: text.titleMedium),
              ),
              IconButton(tooltip: 'Next month', icon: const Icon(Icons.chevron_right), onPressed: () => setState(() => _monthOffset++)),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: GridView.count(
              crossAxisCount: 7,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              childAspectRatio: 1,
              children: [
                for (final w in _weekdays) Center(child: Text(w, style: text.labelSmall)),
                for (var i = 0; i < blanks; i++) const SizedBox.shrink(),
                for (var d = 1; d <= length; d++) _cell(context, HijriDate(y, m, d), today, first.add(Duration(days: d - 1))),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text('Main dates in ${today.year} AH', style: text.titleMedium),
          ),
          for (final d in islamicDays)
            ListTile(
              dense: true,
              title: Text(d.label),
              subtitle: Text('${d.day} ${hijriMonthName(d.month)}'),
              trailing: Text(shortDate(fromHijri(today.year, d.month, d.day, adjustDays: adjust))),
            ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              'Dates follow the Umm al-Qura calendar. Months start on the sighting of the moon, so '
              'your local mosque may be a day apart; the academy can adjust the date.',
            ),
          ),
        ],
      ),
    );
  }

  Widget _cell(BuildContext context, HijriDate h, HijriDate today, DateTime g) {
    final scheme = Theme.of(context).colorScheme;
    final isToday = h == today;
    final special = islamicDayLabel(h) != null;
    return Container(
      margin: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: isToday ? scheme.primary : (special ? scheme.secondaryContainer : null),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            '${h.day}',
            style: TextStyle(fontWeight: FontWeight.bold, color: isToday ? scheme.onPrimary : null, fontSize: 13),
          ),
          Text('${g.day}', style: TextStyle(fontSize: 9, color: isToday ? scheme.onPrimary : scheme.outline)),
        ],
      ),
    );
  }
}
