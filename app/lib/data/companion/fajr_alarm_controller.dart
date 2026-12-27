import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/clock.dart';
import 'companion_prefs.dart';
import 'fajr_alarm.dart';
import 'fajr_alarm_ring.dart';
import 'prayer_online.dart';

/// A ring stays "due" this long: opening the app inside it shows the
/// wake-up check (how the iPhone notification leads to it).
const ringWindow = Duration(minutes: 30);

/// How a ringing alarm was stopped.
enum StopHow {
  photo('Stopped with photo'),
  code('Stopped with code'),
  tap('Stopped'),

  /// With Stop on the phone's notification (Android), or a swipe.
  notification('Stopped from the notification');

  const StopHow(this.label);
  final String label;
}

/// How the last alarm was stopped, for the history line.
class AlarmStop {
  const AlarmStop(this.at, {required this.by});
  final DateTime at;
  final StopHow by;

  bool get byPhoto => by == StopHow.photo;
  String get how => by.label;
}

/// Whether [s] can be armed: Tap Stop always; the photo check only with a
/// tested photo.
bool canArm(FajrAlarmSettings s, WakePhoto photo) => !s.needsPhoto || photo.verified;

class FajrAlarmState {
  const FajrAlarmState({
    this.settings = const FajrAlarmSettings(),
    this.photo = WakePhoto.empty,
    this.scheduled = const [],
    this.handledUntil,
    this.snoozeAt,
    this.lastStop,
    this.loaded = false,
  });
  final FajrAlarmSettings settings;
  final WakePhoto photo;

  /// The rings handed to the phone (UTC).
  final List<DateTime> scheduled;

  /// Rings at or before this were dismissed (or snoozed).
  final DateTime? handledUntil;

  /// The one extra ring: the snooze, or "Test alarm in 10 seconds".
  final DateTime? snoozeAt;
  final AlarmStop? lastStop;
  final bool loaded;

  FajrAlarmState copyWith({
    FajrAlarmSettings? settings,
    WakePhoto? photo,
    List<DateTime>? scheduled,
    DateTime? handledUntil,
    DateTime? Function()? snoozeAt,
    AlarmStop? lastStop,
  }) =>
      FajrAlarmState(
        settings: settings ?? this.settings,
        photo: photo ?? this.photo,
        scheduled: scheduled ?? this.scheduled,
        handledUntil: handledUntil ?? this.handledUntil,
        snoozeAt: snoozeAt == null ? this.snoozeAt : snoozeAt(),
        lastStop: lastStop ?? this.lastStop,
        loaded: true,
      );

  /// The ring that is sounding (or due) at [now], if any.
  DateTime? dueRing(DateTime now) {
    DateTime? due;
    for (final r in [...scheduled, ?snoozeAt]) {
      if (r.isAfter(now) || !now.isBefore(r.add(ringWindow))) continue;
      if (handledUntil != null && !r.isAfter(handledUntil!)) continue;
      if (due == null || r.isAfter(due)) due = r;
    }
    return due;
  }

  /// One snooze per morning, and only when switched on.
  bool canSnooze(DateTime now) {
    final due = dueRing(now);
    return settings.snooze && due != null && due != snoozeAt;
  }

  /// The next ring still to come.
  DateTime? next(DateTime now) => [...scheduled, ?snoozeAt].where((r) => r.isAfter(now)).fold<DateTime?>(
        null,
        (a, r) => a == null || r.isBefore(a) ? r : a,
      );
}

const _settingsKey = 'fajr_alarm.settings';
const _photoKey = 'fajr_alarm.photo';
const _ringKey = 'fajr_alarm.ring';

class FajrAlarmController extends Notifier<FajrAlarmState> {
  Future<void>? _loading;

  @override
  FajrAlarmState build() {
    // A new place or prayer method moves Fajr: ring at the new time.
    ref.listen(companionPrefsProvider, (before, now) {
      if (now.loaded && state.loaded && (before?.place != now.place || before?.settings != now.settings)) {
        unawaited(reschedule());
      }
    });
    // New times from aladhan.com move Fajr too.
    ref.listen(prayerTimesSyncProvider, (_, _) {
      if (state.loaded) unawaited(reschedule());
    });
    _loading = _load();
    return const FajrAlarmState();
  }

  /// Waits for the saved alarm to load.
  Future<void> ready() => _loading ?? Future.value();

  FajrRinger get _ringer => ref.read(fajrRingerProvider);

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    var s = const FajrAlarmSettings();
    var photo = WakePhoto.empty;
    var scheduled = <DateTime>[];
    DateTime? handled, snooze;
    AlarmStop? stop;
    try {
      final rs = p.getString(_settingsKey);
      if (rs != null) s = FajrAlarmSettings.fromJson((jsonDecode(rs) as Map).cast<String, Object?>());
      final rp = p.getString(_photoKey);
      if (rp != null) photo = WakePhoto.fromJson((jsonDecode(rp) as Map).cast<String, Object?>());
      final rr = p.getString(_ringKey);
      if (rr != null) {
        final j = (jsonDecode(rr) as Map).cast<String, Object?>();
        scheduled = [for (final x in (j['at'] as List?) ?? const []) ?DateTime.tryParse('$x')];
        handled = DateTime.tryParse('${j['handled']}');
        snooze = DateTime.tryParse('${j['snooze']}');
        final stopAt = DateTime.tryParse('${j['stopAt']}');
        final how = StopHow.values.where((h) => h.name == j['stopHow']).firstOrNull ?? (j['stopPhoto'] == true ? StopHow.photo : StopHow.code);
        if (stopAt != null) stop = AlarmStop(stopAt, by: how);
      }
    } catch (_) {}
    if (!ref.mounted) return;
    // The photo check is never armed without a checked photo.
    if (s.armed && !canArm(s, photo)) s = s.copyWith(armed: false);
    state = FajrAlarmState(settings: s, photo: photo, scheduled: scheduled, handledUntil: handled, snoozeAt: snooze, lastStop: stop, loaded: true);
    await _reschedule();
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_settingsKey, jsonEncode(state.settings.toJson()));
    await p.setString(_photoKey, jsonEncode(state.photo.toJson()));
    await p.setString(_ringKey, jsonEncode({
      'at': [for (final r in state.scheduled) r.toIso8601String()],
      if (state.handledUntil != null) 'handled': state.handledUntil!.toIso8601String(),
      if (state.snoozeAt != null) 'snooze': state.snoozeAt!.toIso8601String(),
      if (state.lastStop != null) 'stopAt': state.lastStop!.at.toIso8601String(),
      if (state.lastStop != null) 'stopPhoto': state.lastStop!.byPhoto,
      if (state.lastStop != null) 'stopHow': state.lastStop!.by.name,
    }));
  }

  /// Works out the coming week's rings and hands them to the phone. A ring
  /// that is due now stays in the list until it is dismissed.
  Future<void> reschedule() async {
    await ready();
    await _reschedule();
  }

  Future<void> _reschedule() async {
    final now = clock.now().toUtc();
    final s = state.settings;
    final prefs = ref.read(companionPrefsProvider);
    final rings = s.armed && canArm(s, state.photo)
        ? nextRings(
            s,
            latitude: prefs.place.latitude,
            longitude: prefs.place.longitude,
            prayer: prefs.settings,
            now: now,
            count: ringsAhead,
          )
        : <DateTime>[];
    final due = state.dueRing(now);
    if (!ref.mounted) return;
    state = state.copyWith(scheduled: [?due, ...rings]);
    try {
      rings.isEmpty ? await _ringer.cancel() : await _ringer.schedule(rings, s);
    } catch (_) {
      // The phone refused (no permission yet): the settings page says so.
    }
    await _save();
  }

  /// Changes a setting. With the photo check, arming is refused without a
  /// checked photo.
  Future<bool> update(FajrAlarmSettings s) async {
    await ready();
    final ok = !s.armed || canArm(s, state.photo);
    state = state.copyWith(settings: ok ? s : s.copyWith(armed: false));
    await _reschedule();
    return ok;
  }

  Future<bool> setArmed(bool on) => update(state.settings.copyWith(armed: on));

  /// A new reference photo: the test must pass again before arming with
  /// the photo check (Tap Stop stays on).
  Future<void> saveReference(WakeReference r, {Uint8List? thumbnail}) async {
    await ready();
    final s = state.settings;
    state = state.copyWith(photo: state.photo.withRef(r, thumbnail: thumbnail), settings: s.needsPhoto ? s.copyWith(armed: false) : s);
    await _reschedule();
  }

  Future<void> markVerified() async {
    await ready();
    state = state.copyWith(photo: state.photo.verify(clock.now().toUtc()));
    await _save();
  }

  /// Without a photo the photo check cannot be used: back to Tap Stop
  /// (the alarm stays on, so it is never silently lost).
  Future<void> forgetPhoto() async {
    await ready();
    state = state.copyWith(photo: WakePhoto.empty, settings: state.settings.copyWith(stopMode: StopMode.tap));
    await _reschedule();
  }

  /// Stopped on the ringing screen (Stop, the photo or the code): silence
  /// it and set the next.
  Future<void> dismiss({StopHow how = StopHow.photo}) async {
    await ready();
    try {
      await _ringer.stop();
    } catch (_) {}
    final now = clock.now().toUtc();
    state = state.copyWith(handledUntil: now, snoozeAt: () => null, lastStop: AlarmStop(now, by: how));
    await _reschedule();
  }

  /// The ring stopped outside the app (Stop on the notification): records
  /// it, so opening the app does not show the ringing screen again.
  Future<void> stoppedOutside() async {
    await ready();
    final now = clock.now().toUtc();
    if (state.dueRing(now) == null) return;
    state = state.copyWith(handledUntil: now, snoozeAt: () => null, lastStop: AlarmStop(now, by: StopHow.notification));
    await _reschedule();
  }

  /// "Test alarm in 10 seconds": a real ring, stopped the same way.
  Future<bool> testRing() async {
    await ready();
    if (!canArm(state.settings, state.photo)) return false;
    final at = clock.now().toUtc().add(const Duration(seconds: 10));
    state = state.copyWith(snoozeAt: () => at);
    try {
      await _ringer.snooze(at, state.settings);
    } catch (_) {}
    await _save();
    return true;
  }

  /// The one snooze: rings again in 5 minutes.
  Future<bool> snooze() async {
    await ready();
    final now = clock.now().toUtc();
    if (!state.canSnooze(now)) return false;
    final at = now.add(snoozeLength);
    state = state.copyWith(handledUntil: now, snoozeAt: () => at);
    try {
      await _ringer.snooze(at, state.settings);
    } catch (_) {}
    await _save();
    return true;
  }
}

final fajrAlarmProvider = NotifierProvider<FajrAlarmController, FajrAlarmState>(FajrAlarmController.new);
