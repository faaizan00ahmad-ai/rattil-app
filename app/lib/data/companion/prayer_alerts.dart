import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/formats.dart';
import 'companion_prefs.dart';
import 'prayer.dart';
import 'prayer_adhan.dart';
import 'prayer_alerts_stub.dart' if (dart.library.io) 'prayer_alerts_native.dart' as phone;

/// One alert the phone shows: at the prayer's start, or [before] minutes
/// ahead (a pre-alert).
class ScheduledAlert {
  const ScheduledAlert({
    required this.id,
    required this.prayer,
    required this.prayerAt,
    required this.mode,
    this.before = 0,
    required this.title,
    required this.body,
    this.sound,
  });

  /// Stable within one schedule: [alertIdBase] + position.
  final int id;
  final Prayer prayer;

  /// When the prayer begins (UTC).
  final DateTime prayerAt;
  final AdhanMode mode;
  final int before;
  final String title;
  final String body;

  /// What the in-app alert plays (null: no adhan for this mode).
  final AdhanSource? sound;

  bool get pre => before > 0;

  /// When the alert fires.
  DateTime get at => prayerAt.subtract(Duration(minutes: before));
}

/// Notification ids 7000 to 7199 are prayer alerts (class pushes use others).
const alertIdBase = 7000;
const alertIdCount = 200;

/// "Maghrib · 4:02 PM — time to pray" (Jumu'ah on Fridays).
String alertTitle(Prayer p, DateTime at) => '${prayerLabel(p, at.toLocal())} · ${localTime(at)} — time to pray';

/// "Asr in 10 minutes · 3:12 PM".
String preAlertTitle(Prayer p, DateTime at, int minutes) => '${prayerLabel(p, at.toLocal())} in $minutes minutes · ${localTime(at)}';

/// The next [days] days of alerts for the prayers switched on, with their
/// mode, and each prayer's reminder ([CompanionPrefs.preAlerts]).
List<ScheduledAlert> planAlerts(CompanionPrefs prefs, DateTime now, {Set<String> onPhone = const {}, int days = 7}) {
  final muezzin = muezzinById(prefs.muezzin);
  final starts = upcomingAlerts(
    latitude: prefs.place.latitude,
    longitude: prefs.place.longitude,
    from: now,
    alerts: {for (final p in prefs.alerts) if (prefs.modeOf(p) != AdhanMode.off) p},
    settings: prefs.settings,
    days: days,
  );
  final out = <ScheduledAlert>[];
  for (final s in starts) {
    final mode = prefs.modeOf(s.prayer);
    final place = prefs.place.name;
    final minutes = prefs.preAlertOf(s.prayer);
    if (minutes > 0) {
      final pre = s.at.subtract(Duration(minutes: minutes));
      if (pre.isAfter(now)) {
        out.add(ScheduledAlert(
          id: 0,
          prayer: s.prayer,
          prayerAt: s.at,
          mode: mode == AdhanMode.vibrate ? AdhanMode.vibrate : AdhanMode.beep,
          before: minutes,
          title: preAlertTitle(s.prayer, s.at, minutes),
          body: 'Prayer times for $place',
        ));
      }
    }
    out.add(ScheduledAlert(
      id: 0,
      prayer: s.prayer,
      prayerAt: s.at,
      mode: mode,
      title: alertTitle(s.prayer, s.at),
      body: 'Prayer times for $place',
      sound: adhanSourceFor(prayer: s.prayer, mode: mode, muezzin: muezzin, onPhone: onPhone),
    ));
  }
  out.sort((a, b) => a.at.compareTo(b.at));
  return [
    for (final (i, a) in out.take(alertIdCount).indexed)
      ScheduledAlert(
        id: alertIdBase + i,
        prayer: a.prayer,
        prayerAt: a.prayerAt,
        mode: a.mode,
        before: a.before,
        title: a.title,
        body: a.body,
        sound: a.sound,
      ),
  ];
}

/// Whether this phone lets Rattil show alerts.
class AlertAccess {
  const AlertAccess({required this.supported, required this.allowed, required this.exact});

  /// Phone notifications exist here (not on the web).
  final bool supported;
  final bool allowed;

  /// Android 12+: alarms at the exact minute (else within a few minutes).
  final bool exact;

  static const none = AlertAccess(supported: false, allowed: false, exact: false);
}

/// Gives the prayer alerts: phone notifications that arrive with the app
/// closed (Android and iOS), or nothing outside the app (web, tests).
abstract class PrayerAlertScheduler {
  /// Replaces every scheduled prayer alert with [alerts].
  Future<void> schedule(List<ScheduledAlert> alerts);

  /// Whether alerts reach the person while the app is closed.
  bool get worksWhenClosed;

  Future<AlertAccess> access();

  /// Asks for notifications (Android 13+, iOS) and, when [exact], for exact
  /// alarms (Android 12+ opens a settings page).
  Future<AlertAccess> requestAccess({bool exact = false});

  /// Shows [alert] now.
  Future<void> showNow(ScheduledAlert alert);

  /// The phone's notification plays the adhan itself (Android), so the app
  /// must not play it again while open.
  bool get playsAdhanItself;

  /// Stops the sound of alert [id] now (removes its notification).
  Future<void> silence(int id);
}

/// Alerts inside the app only (web, tests): nothing is scheduled outside.
class InAppOnlyAlertScheduler implements PrayerAlertScheduler {
  List<ScheduledAlert> last = const [];
  final shown = <ScheduledAlert>[];

  @override
  Future<void> schedule(List<ScheduledAlert> alerts) async => last = alerts;

  @override
  bool get worksWhenClosed => false;

  @override
  Future<AlertAccess> access() async => AlertAccess.none;

  @override
  Future<AlertAccess> requestAccess({bool exact = false}) async => AlertAccess.none;

  @override
  Future<void> showNow(ScheduledAlert alert) async => shown.add(alert);

  final silenced = <int>[];

  @override
  bool get playsAdhanItself => false;

  @override
  Future<void> silence(int id) async => silenced.add(id);
}

/// Phone notifications on Android and iOS; in-app only elsewhere.
final prayerAlertSchedulerProvider = Provider<PrayerAlertScheduler>((ref) => phone.createScheduler() ?? InAppOnlyAlertScheduler());

/// Downloaded adhan recordings (none on the web).
final adhanSoundStoreProvider = Provider<AdhanSoundStore>((ref) => phone.createSoundStore() ?? const NoAdhanSoundStore());

/// Plays the adhan and previews inside the app.
final adhanPlayerProvider = Provider<AdhanPlayer>((ref) {
  final player = phone.createPlayer(ref.watch(adhanSoundStoreProvider)) ?? SilentAdhanPlayer();
  ref.onDispose(player.stop);
  return player;
});

/// Which recordings are on the phone; refreshed after a download.
final adhanFilesProvider = FutureProvider<Set<String>>((ref) => ref.watch(adhanSoundStoreProvider).onPhone());

/// Recomputes the next week's alert times from the place, settings and choices.
List<PrayerAlert> alertsFor(CompanionPrefs prefs, DateTime now) => upcomingAlerts(
  latitude: prefs.place.latitude,
  longitude: prefs.place.longitude,
  from: now,
  alerts: prefs.alerts,
  settings: prefs.settings,
);
