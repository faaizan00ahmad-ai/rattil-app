import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/clock.dart';
import '../../core/theme.dart';
import '../../data/companion/companion_prefs.dart';
import '../../data/companion/companion_repository.dart';
import '../../data/companion/prayer_adhan.dart';
import '../../data/companion/prayer_alerts.dart';
import '../../data/companion/prayer_online.dart';

/// Keeps the prayer alerts in step for the whole app: it schedules the next
/// week of phone notifications when the app starts, when the place, method
/// or alert choices change, and when the app comes back to the front (a
/// rolling week, and a new time zone). While the app is open it also shows
/// each alert as a banner and plays its sound.
class PrayerAlertHost extends ConsumerStatefulWidget {
  const PrayerAlertHost({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<PrayerAlertHost> createState() => _PrayerAlertHostState();
}

class _PrayerAlertHostState extends ConsumerState<PrayerAlertHost> with WidgetsBindingObserver {
  Timer? _next;
  List<ScheduledAlert> _plan = const [];

  /// Alerts already shown in the app (by time and kind), so a reschedule
  /// does not show one twice.
  final _shown = <String>{};
  bool _front = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ref.listenManual(companionPrefsProvider, (before, prefs) {
      if (!prefs.loaded) return;
      if (before != null && before.loaded && _sameSchedule(before, prefs)) return;
      unawaited(_reschedule());
    }, fireImmediately: true);
    // Prayer times switched off for this person (module) or everyone: the
    // alerts are cancelled; on again: scheduled again.
    ref.listenManual(myCompanionProvider, (before, now) {
      if (before?.value?.on(CompanionSection.prayer) != now.value?.on(CompanionSection.prayer)) unawaited(_reschedule());
    });
    // The month's times from aladhan.com (R6-4): fetched app-wide, and the
    // alerts set again when they arrive.
    ref.listenManual(prayerTimesSyncProvider, (_, _) => unawaited(_reschedule()));
  }

  static bool _sameSchedule(CompanionPrefs a, CompanionPrefs b) =>
      a.place == b.place &&
      a.settings.toJson().toString() == b.settings.toJson().toString() &&
      a.alerts.length == b.alerts.length &&
      a.alerts.containsAll(b.alerts) &&
      a.modes.toString() == b.modes.toString() &&
      a.preAlerts.toString() == b.preAlerts.toString() &&
      a.muezzin == b.muezzin;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _front = state == AppLifecycleState.resumed;
    if (_front) {
      unawaited(ref.read(companionPrefsProvider.notifier).refreshDefaultPlace());
      unawaited(ref.read(prayerTimesSyncProvider.notifier).sync());
      unawaited(_reschedule());
    }
  }

  Future<void> _reschedule() async {
    final prefs = ref.read(companionPrefsProvider);
    if (!prefs.loaded) return;
    Set<String> onPhone = const {};
    try {
      onPhone = await ref.read(adhanSoundStoreProvider).onPhone();
    } catch (_) {}
    if (!mounted) return;
    final companion = ref.read(myCompanionProvider).value;
    final off = companion != null && !companion.on(CompanionSection.prayer);
    final plan = off ? const <ScheduledAlert>[] : planAlerts(prefs, clock.now(), onPhone: onPhone);
    _plan = plan;
    _arm();
    try {
      await ref.read(prayerAlertSchedulerProvider).schedule(plan);
    } catch (_) {}
  }

  /// A timer to the next alert, for the in-app banner.
  void _arm() {
    _next?.cancel();
    final now = clock.now();
    final next = _plan.where((a) => a.at.isAfter(now)).firstOrNull;
    if (next == null) return;
    // Wake at least every 10 minutes, so a changed test clock or a phone
    // that slept is caught up.
    final wait = next.at.difference(now);
    _next = Timer(wait > const Duration(minutes: 10) ? const Duration(minutes: 10) : wait, _tick);
  }

  void _tick() {
    if (!mounted) return;
    final now = clock.now();
    final due = _plan.where((a) => !a.at.isAfter(now) && now.difference(a.at) < const Duration(minutes: 2)).lastOrNull;
    if (due != null && _shown.add('${due.prayer.name}@${due.at.toIso8601String()}')) {
      _announce(due);
    }
    _arm();
  }

  void _announce(ScheduledAlert a) {
    if (!_front) return; // The phone notification covers a closed app.
    final messenger = ScaffoldMessenger.maybeOf(context);
    showPrayerBanner(messenger, a);
    switch (a.mode) {
      case AdhanMode.full || AdhanMode.short:
        final sound = a.sound;
        // On Android the notification already plays it: once is enough.
        if (sound != null && !a.pre && !ref.read(prayerAlertSchedulerProvider).playsAdhanItself) {
          unawaited(ref.read(adhanPlayerProvider).play(sound));
        }
      case AdhanMode.vibrate:
        unawaited(HapticFeedback.heavyImpact());
      case AdhanMode.beep:
        unawaited(SystemSound.play(SystemSoundType.alert));
      case AdhanMode.off:
        break;
    }
  }

  @override
  void dispose() {
    _next?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// The in-app alert: a banner at the top, "Maghrib · 4:02 PM — time to
/// pray", with Stop (the adhan: the app's player and the phone's
/// notification sound) or Close.
void showPrayerBanner(ScaffoldMessengerState? messenger, ScheduledAlert a) {
  if (messenger == null) return;
  final sounding = a.mode.adhan && !a.pre;
  messenger
    ..hideCurrentMaterialBanner()
    ..showMaterialBanner(
      MaterialBanner(
        key: const ValueKey('prayer-banner'),
        backgroundColor: const Color(0xF2FFFFFF),
        leading: const Icon(Icons.access_time, color: RattilColors.ink),
        content: Text(a.title, style: const TextStyle(fontWeight: FontWeight.w600, color: RattilColors.ink)),
        actions: [
          Consumer(
            builder: (context, ref, _) => TextButton(
              key: const ValueKey('prayer-banner-stop'),
              onPressed: () {
                unawaited(ref.read(adhanPlayerProvider).stop());
                unawaited(ref.read(prayerAlertSchedulerProvider).silence(a.id));
                messenger.hideCurrentMaterialBanner();
              },
              child: Text(sounding ? 'Stop' : 'Close'),
            ),
          ),
        ],
      ),
    );
}
