// Android and iOS: prayer alerts as local notifications that arrive with the
// app closed, adhan downloads in the app's files, and an in-app player.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:timezone/timezone.dart' as tz;

import 'prayer_adhan.dart';
import 'prayer_alerts.dart';

PrayerAlertScheduler? createScheduler() => Platform.isAndroid || Platform.isIOS ? LocalNotificationScheduler() : null;

AdhanSoundStore? createSoundStore() => Platform.isAndroid || Platform.isIOS ? FileAdhanSoundStore() : null;

AdhanPlayer? createPlayer(AdhanSoundStore store) => Platform.isAndroid || Platform.isIOS ? JustAudioAdhanPlayer(store) : null;

/// Times are absolute instants, so they are scheduled in UTC: a later time
/// zone change does not move them ("UTC" is understood on Android and iOS).
final _utc = tz.Location('UTC', [tz.minTime], [0], [const tz.TimeZone(Duration.zero, isDst: false, abbreviation: 'UTC')]);

/// Stop on an adhan notification (R6-4): removes the notification, which
/// silences its sound at once, with the app closed and the phone locked.
const stopAction = AndroidNotificationAction('stop', 'Stop', cancelNotification: true, showsUserInterface: false);

/// Android channels. A channel's sound is fixed when it is first made, so
/// each sound has its own channel.
const _chimeChannel = AndroidNotificationDetails(
  'prayer_adhan_chime',
  'Prayer alerts (adhan sound)',
  channelDescription: 'At each prayer time, with the adhan sound',
  importance: Importance.max,
  priority: Priority.high,
  sound: RawResourceAndroidNotificationSound(bundledSoundRaw),
  category: AndroidNotificationCategory.reminder,
  audioAttributesUsage: AudioAttributesUsage.alarm,
  actions: [stopAction],
);
const _beepChannel = AndroidNotificationDetails(
  'prayer_beep',
  'Prayer alerts (notification sound)',
  channelDescription: 'At each prayer time, with the phone\'s notification sound',
  importance: Importance.high,
  priority: Priority.high,
  category: AndroidNotificationCategory.reminder,
);
final _vibrateChannel = AndroidNotificationDetails(
  'prayer_vibrate',
  'Prayer alerts (vibrate only)',
  channelDescription: 'At each prayer time, vibrate without a sound',
  importance: Importance.high,
  priority: Priority.high,
  playSound: false,
  vibrationPattern: Int64List.fromList([0, 400, 200, 400]),
  category: AndroidNotificationCategory.reminder,
);
const _preChannel = AndroidNotificationDetails(
  'prayer_pre',
  'Before prayer reminders',
  channelDescription: 'A few minutes before each prayer',
  importance: Importance.high,
  priority: Priority.defaultPriority,
  category: AndroidNotificationCategory.reminder,
);

/// One channel per in-app recording (a channel's sound cannot change).
AndroidNotificationDetails _adhanChannel(String raw) {
  final voice = muezzins.where((m) => m.inApp && m.files.contains(raw)).firstOrNull;
  final what = raw == inAppFajr ? 'Fajr adhan' : raw.endsWith('_short') ? 'short adhan, ${voice?.name}' : 'adhan, ${voice?.name}';
  return AndroidNotificationDetails(
    'prayer_adhan_$raw',
    'Prayer alerts ($what)',
    channelDescription: 'At prayer time, with the adhan',
    importance: Importance.max,
    priority: Priority.high,
    sound: RawResourceAndroidNotificationSound(raw),
    category: AndroidNotificationCategory.reminder,
    audioAttributesUsage: AudioAttributesUsage.alarm,
    actions: const [stopAction],
  );
}

NotificationDetails _details(ScheduledAlert a) {
  final sound = a.sound;
  final android = a.pre
      ? (a.mode == AdhanMode.vibrate ? _vibrateChannel : _preChannel)
      : switch (a.mode) {
          AdhanMode.full || AdhanMode.short when sound is InAppSound => _adhanChannel(sound.name),
          AdhanMode.full || AdhanMode.short => _chimeChannel,
          AdhanMode.vibrate => _vibrateChannel,
          _ => _beepChannel,
        };
  // iOS plays the default sound (a custom sound must be a bundled .caf).
  final ios = DarwinNotificationDetails(presentSound: a.mode != AdhanMode.vibrate, interruptionLevel: InterruptionLevel.timeSensitive);
  return NotificationDetails(android: android, iOS: ios);
}

class LocalNotificationScheduler implements PrayerAlertScheduler {
  final _plugin = FlutterLocalNotificationsPlugin();
  Future<bool>? _ready;

  Future<bool> _init() => _ready ??= () async {
    try {
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('ic_stat_rattil'),
          iOS: DarwinInitializationSettings(requestAlertPermission: false, requestBadgePermission: false, requestSoundPermission: false),
        ),
      );
      return true;
    } catch (_) {
      return false;
    }
  }();

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
  IOSFlutterLocalNotificationsPlugin? get _ios => _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();

  @override
  bool get worksWhenClosed => true;

  /// Android plays the adhan with the notification (also with the app
  /// open), so the app does not play it a second time. iPhone plays only
  /// the default sound.
  @override
  bool get playsAdhanItself => Platform.isAndroid;

  /// Removing the notification stops its sound.
  @override
  Future<void> silence(int id) async {
    if (!await _init()) return;
    try {
      await _plugin.cancel(id: id);
    } catch (_) {}
  }

  @override
  Future<AlertAccess> access() async {
    if (!await _init()) return AlertAccess.none;
    try {
      if (Platform.isAndroid) {
        final a = _android;
        final allowed = await a?.areNotificationsEnabled() ?? false;
        final exact = await a?.canScheduleExactNotifications() ?? false;
        return AlertAccess(supported: true, allowed: allowed, exact: exact);
      }
      final p = await _ios?.checkPermissions();
      return AlertAccess(supported: true, allowed: p?.isEnabled ?? false, exact: true);
    } catch (_) {
      return const AlertAccess(supported: true, allowed: false, exact: false);
    }
  }

  @override
  Future<AlertAccess> requestAccess({bool exact = false}) async {
    if (!await _init()) return AlertAccess.none;
    try {
      if (Platform.isAndroid) {
        final a = _android;
        if (!(await a?.areNotificationsEnabled() ?? false)) await a?.requestNotificationsPermission();
        if (exact && !(await a?.canScheduleExactNotifications() ?? true)) await a?.requestExactAlarmsPermission();
      } else {
        await _ios?.requestPermissions(alert: true, sound: true, badge: false);
      }
    } catch (_) {}
    return access();
  }

  @override
  Future<void> schedule(List<ScheduledAlert> alerts) async {
    if (!await _init()) return;
    try {
      // Only our own ids: class pushes and other notices stay.
      for (final p in await _plugin.pendingNotificationRequests()) {
        if (p.id >= alertIdBase && p.id < alertIdBase + alertIdCount) await _plugin.cancel(id: p.id);
      }
      final exact = Platform.isAndroid ? await _android?.canScheduleExactNotifications() ?? false : true;
      final mode = exact ? AndroidScheduleMode.exactAllowWhileIdle : AndroidScheduleMode.inexactAllowWhileIdle;
      final now = DateTime.now().toUtc();
      // iOS keeps 64 pending notifications at most.
      final list = Platform.isIOS ? alerts.take(60) : alerts;
      for (final a in list) {
        if (!a.at.isAfter(now)) continue;
        await _plugin.zonedSchedule(
          id: a.id,
          title: a.title,
          body: a.body,
          scheduledDate: tz.TZDateTime.from(a.at.toUtc(), _utc),
          notificationDetails: _details(a),
          androidScheduleMode: mode,
          payload: 'prayer',
        );
      }
    } catch (_) {
      // Permission withdrawn or the alarm limit reached: in-app alerts remain.
    }
  }

  @override
  Future<void> showNow(ScheduledAlert alert) async {
    if (!await _init()) return;
    try {
      await _plugin.show(id: alertIdBase + alertIdCount - 1, title: alert.title, body: alert.body, notificationDetails: _details(alert), payload: 'prayer');
    } catch (_) {}
  }
}

/// Recordings downloaded once into the app's own files (no permission).
class FileAdhanSoundStore implements AdhanSoundStore {
  Future<Directory> _dir() async {
    final d = Directory('${(await getApplicationSupportDirectory()).path}/adhan');
    if (!d.existsSync()) d.createSync(recursive: true);
    return d;
  }

  @override
  Future<Set<String>> onPhone() async {
    try {
      final d = await _dir();
      return {
        for (final f in d.listSync().whereType<File>())
          if (f.lengthSync() > 0 && !f.path.endsWith('.part')) f.uri.pathSegments.last,
      };
    } catch (_) {
      return const {};
    }
  }

  @override
  Future<String?> pathOf(String file) async {
    try {
      final f = File('${(await _dir()).path}/$file');
      return f.existsSync() ? f.path : null;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<bool> download(String file) async {
    final url = adhanUrl(file);
    if (url == null) return false;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final dir = await _dir();
      final part = File('${dir.path}/$file.part');
      final res = await (await client.getUrl(Uri.parse(url))).close().timeout(const Duration(seconds: 20));
      if (res.statusCode != 200) return false;
      final sink = part.openWrite();
      await res.timeout(const Duration(seconds: 60)).pipe(sink);
      if (part.lengthSync() == 0) return false;
      part.renameSync('${dir.path}/$file');
      return true;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }
}

class JustAudioAdhanPlayer implements AdhanPlayer {
  JustAudioAdhanPlayer(this.store);
  final AdhanSoundStore store;
  AudioPlayer? _player;

  @override
  Future<void> play(AdhanSource source, {String? path}) async {
    try {
      final p = _player ??= AudioPlayer();
      await p.stop();
      switch (source) {
        case DownloadedSound(:final file):
          final local = path ?? await store.pathOf(file);
          if (local == null) {
            await p.setAsset(bundledSoundAsset);
          } else {
            await p.setFilePath(local);
          }
        case InAppSound(:final asset):
          await p.setAsset(asset);
        case BundledSound():
          await p.setAsset(bundledSoundAsset);
      }
      unawaited(p.play());
    } catch (_) {}
  }

  @override
  Future<void> stop() async {
    try {
      await _player?.stop();
    } catch (_) {}
  }
}
