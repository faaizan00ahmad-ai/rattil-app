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
const _body = 'Open Rattil and show the camera your wake-up photo.';

class SilentRinger implements FajrRinger {
  List<DateTime> scheduled = const [];
  DateTime? snoozedTo;
  int stops = 0;
  final _ringing = StreamController<bool>.broadcast();

  void ring(bool on) => _ringing.add(on);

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

  AlarmSettings _settings(int id, DateTime at, FajrAlarmSettings s) => AlarmSettings(
        id: id,
        dateTime: at.toLocal(),
        assetAudioPath: s.sound.asset,
        loopAudio: true,
        vibrate: s.vibrate,
        warningNotificationOnKill: false,
        androidFullScreenIntent: true,
        // Swiping the app away or the notification must not silence it:
        // only the photo (or the safety code) does.
        androidStopAlarmOnTermination: false,
        volumeSettings: s.rampSeconds > 0
            ? VolumeSettings.fade(fadeDuration: Duration(seconds: s.rampSeconds), volume: 0.9, volumeEnforced: true)
            : const VolumeSettings.fixed(volume: 0.9, volumeEnforced: true),
        notificationSettings: const NotificationSettings(
          title: _title,
          body: _body,
          iconColor: Color(0xFF1D1D1F),
          androidStopAlarmOnDismiss: false,
        ),
      );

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
        body: _body,
      );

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
  bool get trueAlarm => false;
}

FajrRinger _platformRinger() {
  if (kIsWeb) return SilentRinger();
  if (Platform.isAndroid) return AndroidRinger();
  if (Platform.isIOS) return IosRinger();
  return SilentRinger();
}

final fajrRingerProvider = Provider<FajrRinger>((ref) => _platformRinger());
