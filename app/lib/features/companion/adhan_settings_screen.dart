import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/clock.dart';
import '../../core/theme.dart';
import '../../data/companion/companion_prefs.dart';
import '../../data/companion/prayer.dart';
import '../../data/companion/prayer_adhan.dart';
import '../../data/companion/prayer_alerts.dart';
import '../../shared/info_button.dart';
import '../../shared/text_dialog.dart';
import 'dial_ring.dart';
import 'prayer_alert_host.dart';

/// Whether this phone allows alerts, refreshed after asking.
final alertAccessProvider = FutureProvider.autoDispose<AlertAccess>((ref) => ref.watch(prayerAlertSchedulerProvider).access());

/// Alerts and adhan: the phone check, what each prayer does, a reminder
/// before the prayer, and the voice.
class AdhanSettingsScreen extends ConsumerWidget {
  const AdhanSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(companionPrefsProvider);
    final ctrl = ref.read(companionPrefsProvider.notifier);
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Alerts and adhan'),
        actions: const [
          InfoButton(
            title: 'How prayer alerts work',
            text:
                'Alerts are set on this phone for the next 7 days and renewed each time you open Rattil, so they arrive with the app closed. '
                'After a restart the phone sets them again by itself.\n\n'
                'With the app closed the phone plays the bundled adhan sound. A downloaded voice plays in full while Rattil is open. '
                'Some phones (Xiaomi, Huawei, Oppo, Samsung battery saver) stop alerts for closed apps: allow Rattil to run in the background there.\n\n'
                'On iPhone the alert uses the phone\'s notification sound.',
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          const AlertsCheck(),
          _Section('At each prayer'),
          Glass(
            key: const ValueKey('adhan-modes'),
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
            child: Column(
              children: [
                for (final p in Prayer.values)
                  if (p != Prayer.sunrise)
                    Row(
                      key: ValueKey('mode-row-${p.name}'),
                      children: [
                        SizedBox(width: 96, child: Text(p.label, style: text.titleMedium)),
                        Expanded(
                          child: DropdownButton<AdhanMode>(
                          key: ValueKey('mode-${p.name}'),
                          value: prefs.modeOf(p),
                          isExpanded: true,
                          underline: const SizedBox.shrink(),
                          items: [for (final m in AdhanMode.values) DropdownMenuItem(value: m, child: Text(m.label))],
                          onChanged: (m) => m == null ? null : ctrl.setMode(p, m),
                          ),
                        ),
                      ],
                    ),
              ],
            ),
          ),
          _Section('Before each prayer'),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final m in preAlertChoices)
                  PillChoice(
                    key: ValueKey('pre-$m'),
                    label: m == 0 ? 'No reminder' : '$m min',
                    selected: prefs.preAlert == m,
                    onSelected: () => ctrl.setPreAlert(m),
                  ),
              ],
            ),
          ),
          _Section('Adhan voice'),
          const _Voices(),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title);
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
    child: Text(title, style: Theme.of(context).textTheme.titleMedium),
  );
}

/// The phone check: are notifications allowed, exact timing, and a test.
class AlertsCheck extends ConsumerWidget {
  const AlertsCheck({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheduler = ref.watch(prayerAlertSchedulerProvider);
    final access = ref.watch(alertAccessProvider).value;
    final text = Theme.of(context).textTheme;
    final closed = scheduler.worksWhenClosed;
    Future<void> ask({bool exact = false}) async {
      await scheduler.requestAccess(exact: exact);
      ref.invalidate(alertAccessProvider);
    }

    final (label, tone) = !closed || access == null || !access.supported
        ? ('In the app only', PillTone.neutral)
        : access.allowed
        ? ('Allowed', PillTone.good)
        : ('Not allowed', PillTone.bad);
    return Glass(
      key: const ValueKey('alerts-check'),
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text('Alerts on this phone', style: text.titleMedium)),
              StatusPill(label, key: const ValueKey('alerts-status'), tone: tone),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            !closed
                ? 'Alerts show here while Rattil is open.'
                : access?.allowed ?? false
                ? (access!.exact ? 'Alerts arrive on time, even with the app closed.' : 'Alerts may come a few minutes late. Allow exact timing.')
                : 'Allow notifications so alerts arrive with the app closed.',
            style: text.bodySmall,
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              if (closed && access != null && access.supported && !access.allowed)
                FilledButton(key: const ValueKey('alerts-allow'), onPressed: ask, child: const Text('Allow alerts')),
              if (closed && access != null && access.allowed && !access.exact)
                OutlinedButton(key: const ValueKey('alerts-exact'), onPressed: () => ask(exact: true), child: const Text('Allow exact timing')),
              OutlinedButton(
                key: const ValueKey('alerts-test'),
                onPressed: () => sendTestAlert(context, ref),
                child: const Text('Send a test alert'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Shows a sample alert now: as a phone notification where there is one,
/// and as the in-app banner with its sound.
Future<void> sendTestAlert(BuildContext context, WidgetRef ref) async {
  final messenger = ScaffoldMessenger.of(context);
  final prefs = ref.read(companionPrefsProvider);
  final now = clock.now();
  final next = nextPrayer(latitude: prefs.place.latitude, longitude: prefs.place.longitude, now: now, settings: prefs.settings);
  final mode = prefs.modeOf(next.prayer) == AdhanMode.off ? defaultMode : prefs.modeOf(next.prayer);
  final onPhone = ref.read(adhanFilesProvider).value ?? const <String>{};
  final alert = ScheduledAlert(
    id: alertIdBase + alertIdCount - 1,
    prayer: next.prayer,
    prayerAt: next.at,
    mode: mode,
    title: alertTitle(next.prayer, next.at),
    body: 'This is a test alert',
    sound: adhanSourceFor(prayer: next.prayer, mode: mode, muezzin: muezzinById(prefs.muezzin), onPhone: onPhone),
  );
  final scheduler = ref.read(prayerAlertSchedulerProvider);
  if (scheduler.worksWhenClosed) await scheduler.showNow(alert);
  showPrayerBanner(messenger, alert);
  final sound = alert.sound;
  if (sound != null) unawaited(ref.read(adhanPlayerProvider).play(sound));
}

/// The voices: the bundled sound, and recordings to download once.
class _Voices extends ConsumerStatefulWidget {
  const _Voices();

  @override
  ConsumerState<_Voices> createState() => _VoicesState();
}

class _VoicesState extends ConsumerState<_Voices> {
  final _busy = <String>{};

  Future<void> _download(Muezzin m) async {
    final messenger = ScaffoldMessenger.of(context);
    final store = ref.read(adhanSoundStoreProvider);
    setState(() => _busy.add(m.id));
    var ok = true;
    for (final f in m.files) {
      ok = await store.download(f) && ok;
    }
    if (!mounted) return;
    setState(() => _busy.remove(m.id));
    ref.invalidate(adhanFilesProvider);
    if (ok) {
      await ref.read(companionPrefsProvider.notifier).setMuezzin(m.id);
      showMessage(messenger, '${m.name} downloaded. It works offline now.');
    } else {
      showMessage(messenger, '${m.name} is not available to download yet. The bundled sound stays on.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final prefs = ref.watch(companionPrefsProvider);
    final onPhone = ref.watch(adhanFilesProvider).value ?? const <String>{};
    final text = Theme.of(context).textTheme;
    return Glass(
      key: const ValueKey('adhan-voices'),
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: RadioGroup<String>(
        groupValue: prefs.muezzin,
        onChanged: (id) {
          final m = muezzinById(id);
          if (m.bundled || m.files.every(onPhone.contains)) {
            ref.read(companionPrefsProvider.notifier).setMuezzin(m.id);
          } else {
            _download(m);
          }
        },
        child: Column(
          children: [
            for (final m in muezzins)
              Builder(
                builder: (context) {
                  final have = m.bundled || m.files.every(onPhone.contains);
                  final busy = _busy.contains(m.id);
                  return ListTile(
                    key: ValueKey('voice-${m.id}'),
                    contentPadding: const EdgeInsets.only(left: 4, right: 8),
                    leading: Radio<String>(value: m.id),
                    title: Text(m.name),
                    subtitle: Text(
                      m.bundled ? 'On this phone · works offline' : (have ? 'Downloaded' : (m.fajr != null ? 'Download once · Fajr adhan included' : 'Download once')),
                      style: text.bodySmall,
                    ),
                    trailing: busy
                        ? const SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2))
                        : have
                        ? IconButton(
                            key: ValueKey('preview-${m.id}'),
                            tooltip: 'Play ${m.name}',
                            icon: const Icon(Icons.play_arrow),
                            onPressed: () => ref
                                .read(adhanPlayerProvider)
                                .play(adhanSourceFor(prayer: Prayer.dhuhr, mode: AdhanMode.short, muezzin: m, onPhone: onPhone)!),
                          )
                        : IconButton(
                            key: ValueKey('download-${m.id}'),
                            tooltip: 'Download ${m.name}',
                            icon: const Icon(Icons.download_outlined),
                            onPressed: () => _download(m),
                          ),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}
