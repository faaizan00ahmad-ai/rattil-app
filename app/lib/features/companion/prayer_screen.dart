import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/clock.dart';
import '../../core/theme.dart';
import '../../data/companion/companion_prefs.dart';
import '../../data/companion/companion_repository.dart';
import '../../data/companion/hijri.dart';
import '../../data/companion/prayer.dart';
import '../../data/companion/prayer_adhan.dart';
import '../../data/companion/prayer_alerts.dart';
import '../../data/companion/prayer_online.dart';
import 'adhan_settings_screen.dart';
import 'dial_ring.dart';
import 'fajr_alarm/fajr_alarm_card.dart';
import 'hijri_screen.dart';
import 'place_picker.dart';

String hhmm(DateTime t) {
  final l = t.toLocal();
  return '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
}

enum PrayerView { today, week, ramadan }

/// Prayer times: the next prayer with a countdown ring and its alert, the
/// day's prayers each with an alert switch, the place, the night rule for
/// short summer nights, a week view and Ramadan (Suhoor and Iftar).
/// From aladhan.com for the place (kept on the phone for offline use), or
/// worked out on the phone (R6-4).
class PrayerTimesScreen extends ConsumerStatefulWidget {
  const PrayerTimesScreen({super.key});

  @override
  ConsumerState<PrayerTimesScreen> createState() => _PrayerTimesScreenState();
}

class _PrayerTimesScreenState extends ConsumerState<PrayerTimesScreen> {
  Timer? _tick;
  int _dayOffset = 0;
  PrayerView _view = PrayerView.today;
  bool _followed = false;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
    // The alerts themselves are scheduled app-wide (PrayerAlertHost).
    ref.listenManual(companionPrefsProvider, (_, prefs) {
      if (prefs.loaded && !_followed) {
        _followed = true;
        unawaited(followPhoneIfAuto(ref));
      }
    }, fireImmediately: true);
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final prefs = ref.watch(companionPrefsProvider);
    final place = prefs.place;
    final settings = prefs.settings;
    final adjust = ref.watch(myCompanionProvider).value?.hijriAdjust ?? 0;
    final now = clock.now();
    final local = now.toLocal();
    final today = DateTime(local.year, local.month, local.day);
    final next = nextPrayer(latitude: place.latitude, longitude: place.longitude, now: now, settings: settings);
    final text = Theme.of(context).textTheme;
    final source = ref.watch(prayerTimesSyncProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Prayer times'),
        actions: [
          IconButton(
            tooltip: 'How times are worked out',
            icon: const Icon(Icons.tune),
            onPressed: () => _openSettings(context),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 16),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
            child: Text(
              '${weekdayDate(today)} · ${toHijri(today, adjustDays: adjust)}',
              key: const ValueKey('prayer-date'),
              style: text.bodyMedium?.copyWith(color: RattilColors.ink2),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
            child: Row(
              children: [
                Icon(source is FromAladhan ? Icons.cloud_done_outlined : Icons.phone_android, size: 16, color: RattilColors.ink2),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    sourceLabel(source, settings),
                    key: const ValueKey('prayer-source'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: text.bodySmall,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: Wrap(
              spacing: 8,
              children: [
                for (final v in PrayerView.values)
                  PillChoice(
                    key: ValueKey('view-${v.name}'),
                    label: switch (v) {
                      PrayerView.today => 'Today',
                      PrayerView.week => 'Week',
                      PrayerView.ramadan => 'Ramadan',
                    },
                    selected: _view == v,
                    onSelected: () => setState(() => _view = v),
                  ),
              ],
            ),
          ),
          ...switch (_view) {
            // The Fajr alarm stands out right under the next prayer.
            PrayerView.today => [
                for (final (i, w) in _todayView(context, prefs, next, now, today).indexed) ...[w, if (i == 0) const FajrAlarmCard()],
              ],
            PrayerView.week => [_WeekView(prefs: prefs, today: today)],
            PrayerView.ramadan => [_RamadanView(prefs: prefs, today: today, adjust: adjust)],
          },
          if (_view != PrayerView.today) const FajrAlarmCard(),
          const PlaceCard(),
          if (place.latitude.abs() >= 45) _NightRuleCard(prefs: prefs),
          ListTile(
            leading: const Icon(Icons.tune),
            title: const Text('How times are worked out'),
            subtitle: Text('${settings.method.label} · Asr: ${settings.asr.label} · ${settings.highLatitude.label}'
                '${prefs.onlineTimes ? '' : ' · online timings off'}'),
            onTap: () => _openSettings(context),
          ),
          const AlertsCheck(),
          ListTile(
            key: const ValueKey('open-adhan'),
            leading: const Icon(Icons.volume_up_outlined),
            title: const Text('Adhan and reminders'),
            subtitle: Text(
              prefs.alerts.isEmpty ? 'Off for every prayer · choose an adhan or a sound' : '${prefs.alerts.length} on · ${muezzinById(prefs.muezzin).name}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AdhanSettingsScreen())),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              '${source is FromAladhan ? 'Times come from aladhan.com for ${place.name} and are kept on this phone for offline use. ' : 'Times are worked out on this phone. '}'
              'They can differ by a few minutes from your local mosque: '
              'follow your mosque\'s timetable where you have one. Shown in this phone\'s time zone.'
              '${ref.watch(prayerAlertSchedulerProvider).worksWhenClosed ? '' : ' Alerts show inside the app while it is open.'}',
              style: text.bodySmall,
            ),
          ),
        ],
      ),
    );
  }

  void _openSettings(BuildContext context) =>
      showModalBottomSheet<void>(context: context, isScrollControlled: true, showDragHandle: true, builder: (_) => const PrayerSettingsSheet());

  List<Widget> _todayView(BuildContext context, CompanionPrefs prefs, ({Prayer prayer, DateTime at}) next, DateTime now, DateTime today) {
    final place = prefs.place;
    final settings = prefs.settings;
    final date = DateTime(today.year, today.month, today.day + _dayOffset);
    final day = prayerDay(latitude: place.latitude, longitude: place.longitude, date: date, settings: settings);
    final prev = previousPrayer(latitude: place.latitude, longitude: place.longitude, now: now, settings: settings);
    final ctrl = ref.read(companionPrefsProvider.notifier);
    final text = Theme.of(context).textTheme;
    final nextName = prayerLabel(next.prayer, next.at.toLocal());
    return [
      Glass(
        key: const ValueKey('next-prayer-card'),
        margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        padding: const EdgeInsets.fromLTRB(18, 10, 10, 16),
        child: Column(
          children: [
            MergeSemantics(
              child: Row(
              children: [
                Expanded(child: Text('Next prayer', style: text.titleMedium)),
                Text('Alert', style: text.labelLarge),
                Switch(
                  key: const ValueKey('next-alert'),
                  value: prefs.alerts.contains(next.prayer),
                  onChanged: (on) async {
                    await ctrl.setAlert(next.prayer, on);
                    if (on) await askForAlertsOnce(ref);
                  },
                ),
              ],
            ),
            ),
            const SizedBox(height: 4),
            Semantics(
              container: true,
              child: DialRing(
              progress: waitProgress(from: prev.at, to: next.at, now: now),
              size: 168,
              // Large text (1.3x) on a small phone: shrinks to fit the ring.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('$nextName in', style: text.bodySmall),
                    Text(
                      clockCountdown(next.at.difference(now)),
                      key: const ValueKey('next-countdown'),
                      style: text.headlineMedium?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                    ),
                  ],
                ),
              ),
            ),
            ),
            const SizedBox(height: 10),
            Text(
              '$nextName at ${hhmm(next.at)}${_isTomorrow(next.at, now) ? ' tomorrow' : ''}',
              key: const ValueKey('next-prayer'),
              style: text.titleMedium,
            ),
            if (!prefs.placeChosen)
              TextButton.icon(
                key: const ValueKey('next-set-location'),
                onPressed: () => pickPlace(context, ref),
                icon: const Icon(Icons.place_outlined, size: 18),
                label: Text('Set your location · showing ${prefs.place.name}', maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
          ],
        ),
      ),
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          IconButton(tooltip: 'Previous day', icon: const Icon(Icons.chevron_left), onPressed: () => setState(() => _dayOffset--)),
          TextButton(
            onPressed: () => setState(() => _dayOffset = 0),
            child: Text(_dayOffset == 0 ? 'Today' : weekdayDate(date)),
          ),
          IconButton(tooltip: 'Next day', icon: const Icon(Icons.chevron_right), onPressed: () => setState(() => _dayOffset++)),
        ],
      ),
      for (final p in Prayer.values)
        _PrayerRow(
          key: ValueKey('prayer-${p.name}'),
          label: prayerLabel(p, date),
          time: hhmm(day[p]),
          note: p == Prayer.sunrise ? 'Fajr ends' : null,
          isNext: _dayOffset == 0 && p == next.prayer && day[p] == next.at,
          past: _dayOffset < 0 || (_dayOffset == 0 && !day[p].isAfter(now)),
          alert: p == Prayer.sunrise ? null : prefs.alerts.contains(p),
          onAlert: (on) async {
            await ctrl.setAlert(p, on);
            if (on) await askForAlertsOnce(ref);
          },
        ),
      if (isJumuah(date))
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 2, 20, 6),
          child: Text(
            "Friday: Jumu'ah is at Dhuhr time. Your mosque sets the time of the khutbah.",
            key: const ValueKey('jumuah-note'),
            style: text.bodySmall,
          ),
        ),
    ];
  }
}

bool _isTomorrow(DateTime at, DateTime now) {
  final a = at.toLocal(), n = now.toLocal();
  return DateTime(a.year, a.month, a.day) == DateTime(n.year, n.month, n.day + 1);
}

/// One prayer: name, time, and its alert switch. The next prayer is black.
class _PrayerRow extends StatelessWidget {
  const _PrayerRow({
    super.key,
    required this.label,
    required this.time,
    required this.isNext,
    this.past = false,
    this.note,
    this.alert,
    required this.onAlert,
  });
  final String label;

  /// Already begun today: greyed.
  final bool past;
  final String time;
  final String? note;
  final bool isNext;

  /// null: no alert for this row (sunrise).
  final bool? alert;
  final ValueChanged<bool> onAlert;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final fg = isNext ? Colors.white : (past ? RattilColors.ink2 : RattilColors.ink);
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      padding: const EdgeInsets.only(left: 18, right: 8),
      constraints: const BoxConstraints(minHeight: 54),
      decoration: BoxDecoration(
        color: isNext ? RattilColors.ink : const Color(0x8CFFFFFF),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: isNext ? RattilColors.ink : RattilColors.glassEdge),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 92,
            child: Text(label, style: text.titleMedium?.copyWith(color: fg), maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: time, style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()])),
                  if (isNext) const TextSpan(text: ' · next'),
                  if (note != null) TextSpan(text: ' · $note', style: TextStyle(color: isNext ? Colors.white70 : RattilColors.ink2)),
                ],
              ),
              style: text.bodyLarge?.copyWith(color: fg),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (alert == null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              child: Icon(Icons.wb_sunny_outlined, size: 22, color: fg),
            )
          else if (isNext)
            InverseSwitch(value: alert!, onChanged: onAlert)
          else
            Switch(value: alert!, onChanged: onAlert),
        ],
      ),
    );
  }
}

/// Middle of the night, one-seventh, twilight angle or automatic.
class _NightRuleCard extends ConsumerWidget {
  const _NightRuleCard({required this.prefs});
  final CompanionPrefs prefs;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = prefs.settings;
    final text = Theme.of(context).textTheme;
    return Glass(
      key: const ValueKey('night-rule'),
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Night rule', style: text.titleMedium),
          Text('For short summer nights, when Fajr and Isha cannot be set by the sky', style: text.bodySmall),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final h in HighLatitude.values)
                PillChoice(
                  key: ValueKey('night-${h.name}'),
                  label: h.short,
                  selected: s.highLatitude == h,
                  onSelected: () => ref.read(companionPrefsProvider.notifier).setPrayer(s.copyWith(highLatitude: h)),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Seven days from today, every time in one table.
class _WeekView extends StatelessWidget {
  const _WeekView({required this.prefs, required this.today});
  final CompanionPrefs prefs;
  final DateTime today;

  static const _heads = ['Fajr', 'Sun', 'Dhuhr', 'Asr', 'Magh', 'Isha'];

  @override
  Widget build(BuildContext context) {
    final place = prefs.place;
    final small = Theme.of(context).textTheme.bodySmall!;
    Widget cell(String s, {bool bold = false, Color? color, TextAlign align = TextAlign.center}) => Text(
      s,
      textAlign: align,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.fade,
      style: small.copyWith(
        fontSize: 12,
        color: color ?? RattilColors.ink,
        fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    final rows = <Widget>[
      Row(
        children: [
          const SizedBox(width: 58),
          for (final h in _heads) Expanded(child: cell(h, color: RattilColors.ink2)),
        ],
      ),
      const SizedBox(height: 6),
    ];
    var friday = false;
    for (var i = 0; i < 7; i++) {
      final date = DateTime(today.year, today.month, today.day + i);
      final day = prayerDay(latitude: place.latitude, longitude: place.longitude, date: date, settings: prefs.settings);
      final isToday = i == 0;
      friday |= isJumuah(date);
      final fg = isToday ? Colors.white : RattilColors.ink;
      rows.add(
        Container(
          key: ValueKey('week-$i'),
          margin: const EdgeInsets.only(bottom: 4),
          padding: const EdgeInsets.symmetric(vertical: 9),
          decoration: BoxDecoration(
            color: isToday ? RattilColors.ink : const Color(0x59FFFFFF),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 58,
                child: Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: cell(
                    '${weekdayDate(date).split(' ').first} ${date.day}${isJumuah(date) ? '*' : ''}',
                    bold: true,
                    color: fg,
                    align: TextAlign.left,
                  ),
                ),
              ),
              for (final p in Prayer.values) Expanded(child: cell(hhmm(day[p]), color: fg)),
            ],
          ),
        ),
      );
    }
    return Glass(
      key: const ValueKey('week-view'),
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ...rows,
          if (friday)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
              child: Text("* Friday: Jumu'ah is at Dhuhr time.", style: small),
            ),
        ],
      ),
    );
  }
}

/// Ramadan: Suhoor ends at Fajr, Iftar at Maghrib, day by day.
class _RamadanView extends StatelessWidget {
  const _RamadanView({required this.prefs, required this.today, required this.adjust});
  final CompanionPrefs prefs;
  final DateTime today;
  final int adjust;

  @override
  Widget build(BuildContext context) {
    final place = prefs.place;
    final text = Theme.of(context).textTheme;
    final r = ramadanFor(today, adjustDays: adjust);
    return Glass(
      key: const ValueKey('ramadan-view'),
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Ramadan ${r.year} AH', style: text.titleMedium),
                Text(
                  'From ${weekdayDate(r.days.first)} ${r.days.first.year} (Umm al-Qura). The moon sighting may move it a day.',
                  style: text.bodySmall,
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    const SizedBox(width: 34),
                    Expanded(child: Text('Date', style: text.labelSmall)),
                    SizedBox(width: 92, child: Text('Suhoor ends', style: text.labelSmall, textAlign: TextAlign.right)),
                    SizedBox(width: 64, child: Text('Iftar', style: text.labelSmall, textAlign: TextAlign.right)),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          for (var i = 0; i < r.days.length; i++)
            Builder(
              builder: (context) {
                final date = r.days[i];
                final day = prayerDay(latitude: place.latitude, longitude: place.longitude, date: date, settings: prefs.settings);
                final isToday = date == today;
                final fg = isToday ? Colors.white : RattilColors.ink;
                final style = text.bodyMedium?.copyWith(color: fg, fontFeatures: const [FontFeature.tabularFigures()]);
                return Container(
                  key: ValueKey('ramadan-${i + 1}'),
                  margin: const EdgeInsets.only(bottom: 3),
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
                  decoration: BoxDecoration(
                    color: isToday ? RattilColors.ink : (i.isEven ? const Color(0x40FFFFFF) : Colors.transparent),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      SizedBox(width: 28, child: Text('${i + 1}', style: style?.copyWith(fontWeight: FontWeight.w600))),
                      Expanded(child: Text(weekdayDate(date), style: style)),
                      SizedBox(width: 92, child: Text(hhmm(day[Prayer.fajr]), style: style, textAlign: TextAlign.right)),
                      SizedBox(width: 64, child: Text(hhmm(day[Prayer.maghrib]), style: style, textAlign: TextAlign.right)),
                    ],
                  ),
                );
              },
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 6, 6, 0),
            child: Text(
              'Suhoor ends at Fajr; Iftar is at Maghrib. Follow your mosque\'s Ramadan timetable if it has one.',
              style: text.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}

class PrayerSettingsSheet extends ConsumerWidget {
  const PrayerSettingsSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(companionPrefsProvider);
    final s = prefs.settings;
    final ctrl = ref.read(companionPrefsProvider.notifier);
    Widget pick<T>(String label, T value, List<T> all, String Function(T) name, PrayerSettings Function(T) set) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DropdownButtonFormField<T>(
        initialValue: value,
        isExpanded: true,
        decoration: InputDecoration(labelText: label),
        items: [
          for (final v in all)
            DropdownMenuItem(
              value: v,
              child: Text(name(v), overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (v) => v == null ? null : ctrl.setPrayer(set(v)),
      ),
    );
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Prayer time settings', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            pick('Calculation method', s.method, PrayerMethod.values, (v) => v.label, (v) => s.copyWith(method: v)),
            pick('Asr', s.asr, AsrSchool.values, (v) => v.label, (v) => s.copyWith(asr: v)),
            pick(
              'High latitudes (UK, Ireland, Canada in summer)',
              s.highLatitude,
              HighLatitude.values,
              (v) => v.label,
              (v) => s.copyWith(highLatitude: v),
            ),
            const Text(
              'Far north, summer nights can be too light for Fajr and Isha, so they are set from the night\'s length.',
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              key: const ValueKey('settings-online'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Use online timings'),
              subtitle: Text(
                'The month\'s times for your city from aladhan.com, kept on this phone. Only the city, or your position '
                'rounded to about 1 km, is sent. Off, or offline: worked out on this phone.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              value: prefs.onlineTimes,
              onChanged: (on) => ctrl.setOnlineTimes(on),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                key: const ValueKey('settings-usual'),
                onPressed: prefs.prayer == null ? null : () => ctrl.useUsualSettings(),
                child: Text('Use the usual settings for ${prefs.place.name}'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
