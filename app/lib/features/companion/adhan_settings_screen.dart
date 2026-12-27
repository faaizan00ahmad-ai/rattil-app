import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/clock.dart';
import '../../core/config.dart';
import '../../core/theme.dart';
import '../../data/companion/companion_prefs.dart';
import '../../data/companion/prayer.dart';
import '../../data/companion/prayer_adhan.dart';
import '../../data/companion/prayer_alerts.dart';
import '../../shared/info_button.dart';
import '../../shared/text_dialog.dart';
import 'fajr_alarm/fajr_alarm_screen.dart';
import 'fajr_alarm/wake_vision.dart';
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
                'The adhan is inside the app: it plays offline, and with the app closed too. '
                'Some phones (Xiaomi, Huawei, Oppo, Samsung battery saver) stop alerts for closed apps: allow Rattil to run in the background there.\n\n'
                'On iPhone the alert uses the phone\'s notification sound.',
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          const AlertsCheck(),
          // The Fajr alarm (photo check) is easy to miss under Times; it is here too.
          if (ref.watch(fajrAlarmSupportedProvider))
            const Glass(
              margin: EdgeInsets.fromLTRB(16, 0, 16, 8),
              padding: EdgeInsets.symmetric(vertical: 4),
              child: FajrAlarmTile(),
            ),
          _Section('At each prayer'),
          Glass(
            key: const ValueKey('adhan-modes'),
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            padding: const EdgeInsets.fromLTRB(16, 6, 4, 6),
            child: Column(
              children: [
                for (final p in fivePrayers) ...[
                  if (p != Prayer.fajr) const Divider(height: 8),
                  Row(
                    key: ValueKey('mode-row-${p.name}'),
                    children: [
                      SizedBox(width: 84, child: Text(p.label, style: text.titleMedium)),
                      Expanded(
                        child: DropdownButton<AdhanMode>(
                          key: ValueKey('mode-${p.name}'),
                          value: prefs.modeOf(p),
                          isExpanded: true,
                          underline: const SizedBox.shrink(),
                          items: [for (final m in AdhanMode.values) DropdownMenuItem(value: m, child: Text(m.label))],
                          onChanged: (m) async {
                            if (m == null) return;
                            await ctrl.setMode(p, m);
                            if (m != AdhanMode.off) await askForAlertsOnce(ref);
                          },
                        ),
                      ),
                      IconButton(
                        key: ValueKey('play-${p.name}'),
                        tooltip: 'Play now',
                        icon: const Icon(Icons.play_arrow),
                        onPressed: () => previewMode(ref, p, prefs.modeOf(p) == AdhanMode.off ? defaultMode : prefs.modeOf(p)),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      const SizedBox(width: 84),
                      Expanded(
                        child: DropdownButton<int>(
                          key: ValueKey('pre-${p.name}'),
                          value: prefs.preAlertOf(p),
                          isExpanded: true,
                          underline: const SizedBox.shrink(),
                          style: text.bodyMedium,
                          items: [
                            for (final m in preAlertChoices) DropdownMenuItem(value: m, child: Text(m == 0 ? 'No reminder before' : '$m minutes before')),
                          ],
                          onChanged: (m) async {
                            if (m == null) return;
                            await ctrl.setPreAlert(p, m);
                            if (m > 0) await askForAlertsOnce(ref);
                          },
                        ),
                      ),
                      const SizedBox(width: 48),
                    ],
                  ),
                ],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
            child: Text(
              Theme.of(context).platform == TargetPlatform.iOS
                  ? 'iPhone alerts play up to 30 seconds; the full adhan plays while Rattil is open.'
                  : 'The adhan plays whether Rattil is open or closed, with no internet needed. '
                      'Tap Stop on the alert to silence it at once. Short adhan: the opening only.',
              style: text.bodySmall,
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

/// The first time a prayer's alert is switched on, asks the phone for
/// notification permission (once).
Future<void> askForAlertsOnce(WidgetRef ref) async {
  final prefs = ref.read(companionPrefsProvider);
  if (prefs.askedForAlerts) return;
  await ref.read(companionPrefsProvider.notifier).markAskedForAlerts();
  final scheduler = ref.read(prayerAlertSchedulerProvider);
  if (!scheduler.worksWhenClosed) return;
  await scheduler.requestAccess();
  ref.invalidate(alertAccessProvider);
}

/// "Play now": what [mode] sounds like for [prayer].
Future<void> previewMode(WidgetRef ref, Prayer prayer, AdhanMode mode) async {
  final prefs = ref.read(companionPrefsProvider);
  switch (mode) {
    case AdhanMode.full || AdhanMode.short:
      final onPhone = ref.read(adhanFilesProvider).value ?? const <String>{};
      final src = adhanSourceFor(prayer: prayer, mode: mode, muezzin: muezzinById(prefs.muezzin), onPhone: onPhone);
      if (src != null) await ref.read(adhanPlayerProvider).play(src);
    case AdhanMode.beep:
      await SystemSound.play(SystemSoundType.alert);
    case AdhanMode.vibrate:
      await HapticFeedback.heavyImpact();
    case AdhanMode.off:
      break;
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

  void _choose(Muezzin m, Set<String> onPhone) {
    if (m.readyWith(onPhone)) {
      ref.read(companionPrefsProvider.notifier).setMuezzin(m.id);
    } else {
      _download(m);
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
        onChanged: (id) => _choose(muezzinById(id), onPhone),
        child: Column(
          children: [
            for (final m in offeredMuezzins(live: AppConfig.hasBackend))
              Builder(
                builder: (context) {
                  final have = m.readyWith(onPhone);
                  final busy = _busy.contains(m.id);
                  return ListTile(
                    key: ValueKey('voice-${m.id}'),
                    // The whole row chooses the voice, not only the radio.
                    onTap: busy ? null : () => _choose(m, onPhone),
                    contentPadding: const EdgeInsets.only(left: 4, right: 8),
                    leading: Radio<String>(value: m.id),
                    title: Text(m.name),
                    subtitle: Text(
                      m.bundled
                          ? 'On this phone · works offline'
                          : m.inApp
                          ? (m.credit ?? 'In the app · works offline')
                          : have
                          ? 'Downloaded'
                          : !m.licensed
                          ? 'Not uploaded yet'
                          : (m.fajr != null ? 'Download once · Fajr adhan included' : 'Download once'),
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
