import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'companion_prefs.dart';
import 'prayer.dart';

/// Gives the prayer alerts the person chose. The phone reminder service
/// (local notifications while the app is closed) plugs in here; until it is
/// added, alerts show inside the app while it is open (the prayer times
/// screen announces each prayer as it begins).
abstract class PrayerAlertScheduler {
  /// Replaces every scheduled alert with [alerts].
  Future<void> schedule(List<PrayerAlert> alerts);

  /// Whether alerts reach the person while the app is closed.
  bool get worksWhenClosed;
}

/// No phone reminder service yet: nothing is scheduled outside the app.
class InAppOnlyAlertScheduler implements PrayerAlertScheduler {
  List<PrayerAlert> last = const [];

  @override
  Future<void> schedule(List<PrayerAlert> alerts) async => last = alerts;

  @override
  bool get worksWhenClosed => false;
}

final prayerAlertSchedulerProvider = Provider<PrayerAlertScheduler>((ref) => InAppOnlyAlertScheduler());

/// Recomputes the next week's alerts from the place, settings and choices.
List<PrayerAlert> alertsFor(CompanionPrefs prefs, DateTime now) => upcomingAlerts(
  latitude: prefs.place.latitude,
  longitude: prefs.place.longitude,
  from: now,
  alerts: prefs.alerts,
  settings: prefs.settings,
);
