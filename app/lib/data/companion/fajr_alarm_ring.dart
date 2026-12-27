import 'dart:async';
import 'dart:io' show Platform;

import 'package:alarm/alarm.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show Color;
import 'package:timezone/timezone.dart' as tz;

import 'fajr_alarm.dart';

/// Makes the phone ring at the times worked out in fajr_alarm.dart.
///
/// - Android: a true alarm (the `alarm` plugin): an exact alarm-clock entry
///   that Doze lets through, a full-screen screen over the lock screen, a
///   foreground service playing on the alarm stream until the photo matches,
///   and rings kept across a restart.
/// - iPhone: apps cannot ring like the Clock app, so each ring is a
///   time-sensitive notification with a short sound; opening it shows the
///   wake-up check.
/// - Web and tests: nothing rings.
abstract class FajrRinger {
  /// Replaces every scheduled ring with [rings] (UTC).
  Future<void> schedule(List<DateTime> rings, FajrAlarmSettings s);
  Future<void> cancel();

  /// One extra ring at [at] (the single snooze, or a test ring).
  Future<void> snooze(DateTime at, FajrAlarmSettings s);

  /// Stops the sound of a ringing alarm.
  Future<void> stop();

  /// Whether a Fajr alarm is ringing now (Android).
  Future<bool> isRinging();

  /// The short adhan has played for [adhanRingLimit]: the ringing alarm
  /// goes on with the soft chime (Android).
  Future<void> soften(FajrAlarmSettings s);

  /// True while a Fajr alarm is ringing (Android).
  Stream<bool> get ringing;

  /// Rings like an alarm clock, until dismissed (Android). Otherwise the app
  /// plays the sound itself while the wake-up check is open.
  bool get trueAlarm;
}

const firstRingId = 7301;
const ringsAhead = 7;
const snoozeRingId = 7310;
bool isFajrRingId(int id) => (id >= firstRingId && id < firstRingId + ringsAhead) || id == snoozeRingId;

const _title = 'Fajr alarm';

/// The notification's text for each way to stop.
String ringBody(StopMode m) => switch (m) {
      StopMode.tap => 'Tap Stop, or open Rattil.',
      StopMode.photo => 'Tap here to open Rattil and show the camera your wake-up photo.',
    };

class SilentRinger implements FajrRinger {
  List<DateTime> scheduled = const [];
  DateTime? snoozedTo;
  int stops = 0;
  int softened = 0;
  bool ringingNow = false;
  final _ringing = StreamController<bool>.broadcast();

  void ring(bool on) {
    ringingNow = on;
    _ringing.add(on);
  }

  @override
  Future<bool> isRinging() async => ringingNow;
  @override
  Future<void> soften(FajrAlarmSettings s) async => softened++;

  @override
  Future<void> schedule(List<DateTime> rings, FajrAlarmSettings s) async => scheduled = rings;
  @override
  Future<void> cancel() async => scheduled = const [];
  @override
  Future<void> snooze(DateTime at, FajrAlarmSettings s) async => snoozedTo = at;
  @override
  Future<void> stop() async => stops++;
  @override
  Stream<bool> get ringing => _ringing.stream;
  @override
  bool get trueAlarm => false;
}

class AndroidRinger implements FajrRinger {
  Future<void>? _ready;
  Future<void> _init() => _ready ??= Alarm.init();

  AlarmSettings _settings(int id, DateTime at, FajrAlarmSettings s, {String? sound}) {
    final tap = s.stopMode == StopMode.tap;
    return AlarmSettings(
      id: id,
      dateTime: at.toLocal(),
      assetAudioPath: sound ?? s.soundPath,
      loopAudio: true,
      vibrate: s.vibrate,
      warningNotificationOnKill: false,
      androidFullScreenIntent: true,
      // Swiping the app away must not silence it.
      androidStopAlarmOnTermination: false,
      volumeSettings: s.rampSeconds > 0 && sound == null
          ? VolumeSettings.fade(fadeDuration: Duration(seconds: s.rampSeconds), volume: 0.9, volumeEnforced: true)
          : const VolumeSettings.fixed(volume: 0.9, volumeEnforced: true),
      notificationSettings: NotificationSettings(
        title: _title,
        body: ringBody(s.stopMode),
        iconColor: const Color(0xFF1D1D1F),
        // Tap Stop: a Stop button on the notification (it works on the lock
        // screen, with the app closed), and a swipe stops it too. The photo
        // check: no Stop; the swipe brings the notification back, and
        // tapping it opens the wake-up check.
        stopButton: tap ? 'Stop' : null,
        androidStopAlarmOnDismiss: tap,
      ),
    );
  }

  @override
  Future<void> schedule(List<DateTime> rings, FajrAlarmSettings s) async {
    await _init();
    // Never replace a ring that is sounding now: the wake-up check
    // reschedules once it is dismissed.
    if (await Alarm.isRinging()) return;
    for (var i = 0; i < ringsAhead; i++) {
      if (i < rings.length) {
        await Alarm.set(alarmSettings: _settings(firstRingId + i, rings[i], s));
      } else {
        await Alarm.stop(firstRingId + i);
      }
    }
  }

  @override
  Future<void> cancel() async {
    await _init();
    for (var i = 0; i < ringsAhead; i++) {
      await Alarm.stop(firstRingId + i);
    }
    await Alarm.stop(snoozeRingId);
  }

  @override
  Future<void> snooze(DateTime at, FajrAlarmSettings s) async {
    await stop();
    await Alarm.set(alarmSettings: _settings(snoozeRingId, at, s));
  }

  @override
  Future<void> stop() async {
    await _init();
    for (final a in Alarm.ringing.value.alarms) {
      if (isFajrRingId(a.id)) await Alarm.stop(a.id);
    }
  }

  @override
  Future<bool> isRinging() async {
    await _init();
    return Alarm.ringing.value.alarms.any((a) => isFajrRingId(a.id));
  }

  /// Rings the same alarm again in a second, with the soft chime.
  @override
  Future<void> soften(FajrAlarmSettings s) async {
    await _init();
    final at = DateTime.now().add(const Duration(seconds: 1));
    for (final a in Alarm.ringing.value.alarms.toList()) {
      if (isFajrRingId(a.id)) await Alarm.set(alarmSettings: _settings(a.id, at, s, sound: AlarmSound.chime.asset));
    }
  }

  @override
  Stream<bool> get ringing async* {
    await _init();
    yield* Alarm.ringing.map((set) => set.alarms.any((a) => isFajrRingId(a.id)));
  }

  @override
  bool get trueAlarm => true;
}

class IosRinger implements FajrRinger {
  final _plugin = FlutterLocalNotificationsPlugin();
  Future<bool?>? _ready;

  // Shares the plugin with the prayer alerts; asks for alert and sound once.
  Future<void> _init() => _ready ??= _plugin.initialize(
        settings: const InitializationSettings(iOS: DarwinInitializationSettings()),
      );

  NotificationDetails get _details => const NotificationDetails(
        iOS: DarwinNotificationDetails(
          presentAlert: true,
          presentSound: true,
          presentBanner: true,
          interruptionLevel: InterruptionLevel.timeSensitive,
        ),
      );

  Future<void> _at(int id, DateTime at) => _plugin.zonedSchedule(
        id: id,
        scheduledDate: tz.TZDateTime.from(at.toUtc(), tz.UTC),
        notificationDetails: _details,
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        title: _title,
        body: ringBody(_mode),
      );

  StopMode _mode = StopMode.tap;

  /// iOS keeps at most 64 waiting notifications: 3 mornings of 10
  /// (one a minute for 10 minutes), plus 10 for a snooze or test ring.
  static const _mornings = 3;
  static const _repeats = 10;
  static int _id(int ring, int k) => 7400 + ring * _repeats + k;

  Future<void> _ring(int ring, DateTime at) async {
    for (var k = 0; k < _repeats; k++) {
      await _at(_id(ring, k), at.add(Duration(minutes: k)));
    }
  }

  Future<void> _cancelRing(int ring) async {
    for (var k = 0; k < _repeats; k++) {
      await _plugin.cancel(id: _id(ring, k));
    }
  }

  @override
  Future<void> schedule(List<DateTime> rings, FajrAlarmSettings s) async {
    await _init();
    _mode = s.stopMode;
    for (var i = 0; i < _mornings; i++) {
      await _cancelRing(i);
      if (i < rings.length) await _ring(i, rings[i]);
    }
  }

  @override
  Future<void> cancel() async {
    await _init();
    for (var i = 0; i <= _mornings; i++) {
      await _cancelRing(i);
    }
  }

  @override
  Future<void> snooze(DateTime at, FajrAlarmSettings s) async {
    await _init();
    await _cancelRing(_mornings);
    await _ring(_mornings, at);
  }

  /// Stopping the alarm clears the rest of this morning's reminders (only
  /// the alarm's own; prayer alerts are left alone). The next mornings are
  /// set again right after.
  @override
  Future<void> stop() async => cancel();

  @override
  Stream<bool> get ringing => const Stream.empty();

  @override
  Future<bool> isRinging() async => false;

  /// The app plays the sound itself on iPhone (the ringing screen).
  @override
  Future<void> soften(FajrAlarmSettings s) async {}

  @override
  bool get trueAlarm => false;
}

FajrRinger _platformRinger() {
  if (kIsWeb) return SilentRinger();
  if (Platform.isAndroid) return AndroidRinger();
  if (Platform.isIOS) return IosRinger();
  return SilentRinger();
}

final fajrRingerProvider = Provider<FajrRinger>((ref) => _platformRinger());
