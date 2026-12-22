import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/clock.dart';
import '../../data/companion/companion_prefs.dart';
import '../../data/companion/prayer.dart';
import 'learn_banner.dart';
import 'place_picker.dart';

String hhmm(DateTime t) {
  final l = t.toLocal();
  return '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
}

/// Today's five prayers and sunrise, the next prayer with a countdown, and
/// the calculation settings. Worked out on the phone; no network.
class PrayerTimesScreen extends ConsumerStatefulWidget {
  const PrayerTimesScreen({super.key});

  @override
  ConsumerState<PrayerTimesScreen> createState() => _PrayerTimesScreenState();
}

class _PrayerTimesScreenState extends ConsumerState<PrayerTimesScreen> {
  Timer? _tick;
  int _dayOffset = 0;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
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
    final now = clock.now();
    final local = now.toLocal();
    final date = DateTime(local.year, local.month, local.day + _dayOffset);
    final day = prayerDay(latitude: place.latitude, longitude: place.longitude, date: date, settings: settings);
    final next = nextPrayer(latitude: place.latitude, longitude: place.longitude, now: now, settings: settings);
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Prayer times')),
      body: ListView(
        children: [
          const PlaceBar(),
          Card(
            margin: const EdgeInsets.symmetric(horizontal: 12),
            color: scheme.primaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Text('Next: ${next.prayer.label} at ${hhmm(next.at)}', key: const ValueKey('next-prayer'), style: text.titleLarge),
                  Text('in ${countdown(next.at.difference(now))}'),
                ],
              ),
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(tooltip: 'Previous day', icon: const Icon(Icons.chevron_left), onPressed: () => setState(() => _dayOffset--)),
              TextButton(
                onPressed: () => setState(() => _dayOffset = 0),
                child: Text(_dayOffset == 0 ? 'Today' : '${date.day}/${date.month}/${date.year}'),
              ),
              IconButton(tooltip: 'Next day', icon: const Icon(Icons.chevron_right), onPressed: () => setState(() => _dayOffset++)),
            ],
          ),
          for (final p in Prayer.values)
            ListTile(
              key: ValueKey('prayer-${p.name}'),
              dense: true,
              leading: Icon(
                p == Prayer.sunrise ? Icons.wb_sunny_outlined : Icons.access_time,
                color: _dayOffset == 0 && p == next.prayer ? scheme.primary : null,
              ),
              title: Text(p.label, style: _dayOffset == 0 && p == next.prayer ? const TextStyle(fontWeight: FontWeight.bold) : null),
              trailing: Text(hhmm(day[p]), style: text.titleMedium),
            ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.tune),
            title: const Text('How times are worked out'),
            subtitle: Text('${settings.method.label} · Asr: ${settings.asr.label} · ${settings.highLatitude.label}'),
            onTap: () =>
                showModalBottomSheet<void>(context: context, isScrollControlled: true, builder: (_) => const PrayerSettingsSheet()),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              'Times are calculated, so they can differ by a few minutes from your local mosque. '
              'Follow your mosque\'s timetable where you have one. Shown in this phone\'s time zone.',
            ),
          ),
          const LearnBanner(),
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
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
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
              'Far north, the sky may not get dark enough in summer for Fajr and Isha by angle. '
              'The high-latitude rule sets them from the length of the night instead.',
            ),
          ],
        ),
      ),
    );
  }
}
