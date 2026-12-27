// R6-4: a ringing alarm can always be stopped, and the adhan does not play
// for minutes. Tests set the clock themselves, so they do not depend on the
// time of day.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/core/clock.dart';
import 'package:rattil/core/theme.dart';
import 'package:rattil/data/companion/fajr_alarm.dart';
import 'package:rattil/data/companion/fajr_alarm_controller.dart';
import 'package:rattil/data/companion/fajr_alarm_ring.dart';
import 'package:rattil/data/companion/prayer.dart';
import 'package:rattil/data/companion/prayer_adhan.dart';
import 'package:rattil/data/companion/prayer_alerts.dart';
import 'package:rattil/features/companion/fajr_alarm/fajr_alarm_screen.dart';
import 'package:rattil/features/companion/fajr_alarm/fajr_ring_screen.dart';
import 'package:rattil/features/companion/fajr_alarm/wake_vision.dart';
import 'package:rattil/features/companion/prayer_alert_host.dart';

class TrueAlarm extends SilentRinger {
  @override
  bool get trueAlarm => true;
}

class Refused implements LockScreenAccess {
  int opened = 0;
  @override
  Future<bool> allowed() async => false;
  @override
  Future<void> openSettings() async => opened++;
}

ProviderContainer container({FajrRinger? ringer, LockScreenAccess? lock}) {
  final c = ProviderContainer(overrides: [
    fajrRingerProvider.overrideWithValue(ringer ?? TrueAlarm()),
    fajrAlarmSupportedProvider.overrideWithValue(true),
    fajrPermissionsProvider.overrideWithValue(() async {}),
    inAppAlarmSoundProvider.overrideWithValue(SilentSound()),
    lockScreenAccessProvider.overrideWithValue(lock ?? const AlwaysAllowedLockScreen()),
  ]);
  addTearDown(c.dispose);
  return c;
}

Widget app(ProviderContainer c, Widget home) => UncontrolledProviderScope(
      container: c,
      child: MaterialApp(theme: RattilTheme.light(), home: home),
    );

Future<void> phone(WidgetTester t, {Size size = const Size(360, 780), double text = 1}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  t.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
}

/// A clock the test moves by hand.
DateTime now = DateTime.utc(2027, 1, 12, 3);

void main() {
  final saved = debugClockOverride;
  setUp(() {
    now = DateTime.utc(2027, 1, 12, 3);
    debugSetClock(Clock(() => now));
  });
  tearDown(() => debugSetClock(saved));

  group('the setting', () {
    test('Tap Stop is the default, also for an alarm saved before R6-4', () {
      expect(const FajrAlarmSettings().stopMode, StopMode.tap);
      final old = {'armed': true, 'timing': 'fajr', 'sound': 'adhan', 'strict': 'easy'};
      expect(FajrAlarmSettings.fromJson(old).stopMode, StopMode.tap);
      const photo = FajrAlarmSettings(stopMode: StopMode.photo);
      expect(FajrAlarmSettings.fromJson(jsonDecode(jsonEncode(photo.toJson())) as Map<String, Object?>).stopMode, StopMode.photo);
      expect(StopMode.tap.label, 'Tap Stop');
      expect(StopMode.photo.label, 'Take a wake-up photo');
    });

    test('Tap Stop arms without a photo; the photo check still needs a tested photo', () async {
      final ringer = TrueAlarm();
      final c = container(ringer: ringer);
      final ctrl = c.read(fajrAlarmProvider.notifier);
      await ctrl.ready();
      expect(await ctrl.setArmed(true), isTrue);
      expect(ringer.scheduled, hasLength(ringsAhead));
      expect(await ctrl.update(c.read(fajrAlarmProvider).settings.copyWith(stopMode: StopMode.photo)), isFalse);
      expect(c.read(fajrAlarmProvider).settings.armed, isFalse);
      expect(ringer.scheduled, isEmpty);
    });

    test('the notification has Stop with Tap Stop, and says to open the app with the photo check', () {
      expect(ringBody(StopMode.tap), contains('Stop'));
      expect(ringBody(StopMode.photo), contains('open Rattil'));
    });
  });

  group('the adhan sound is short', () {
    test('the alarm plays the opening of the adhan (a bundled file), never the full one', () {
      final asset = AlarmSound.adhan.asset!;
      expect(asset, endsWith('_short.mp3'));
      expect(File(asset).existsSync(), isTrue);
      expect(File('pubspec.yaml').readAsStringSync(), contains('- $asset'));
      expect(adhanRingLimit, lessThanOrEqualTo(const Duration(minutes: 3)));
    });

    testWidgets('after the limit the ringing alarm goes on with the soft chime', (t) async {
      await phone(t);
      final ringer = TrueAlarm();
      final c = container(ringer: ringer);
      await c.read(fajrAlarmProvider.notifier).ready();
      await c.read(fajrAlarmProvider.notifier).update(const FajrAlarmSettings(sound: AlarmSound.adhan));
      await t.pumpWidget(app(c, const FajrAlarmGate(child: Scaffold(body: Text('home')))));
      await t.pump();
      ringer.ring(true);
      await t.pump();
      await t.pump();
      expect(find.byKey(const ValueKey('ring-stop')), findsOneWidget);
      await t.pump(adhanRingLimit - const Duration(seconds: 1));
      expect(ringer.softened, 0);
      await t.pump(const Duration(seconds: 2));
      expect(ringer.softened, 1);
      await t.pumpWidget(const SizedBox());
    });
  });

  group('stopping', () {
    testWidgets('Tap Stop: one tap on Stop silences it, then "Pray now"', (t) async {
      await phone(t);
      final ringer = TrueAlarm();
      final c = container(ringer: ringer);
      await c.read(fajrAlarmProvider.notifier).ready();
      var closed = false;
      await t.pumpWidget(app(c, FajrRingFlow(onClosed: () => closed = true)));
      expect(find.text('Tap Stop to turn the alarm off.'), findsOneWidget);
      expect(find.text("I'm up"), findsNothing);
      await t.tap(find.byKey(const ValueKey('ring-stop')));
      await t.pumpAndSettle();
      expect(ringer.stops, 1);
      expect(find.byKey(const ValueKey('done-fajr')), findsOneWidget);
      expect(c.read(fajrAlarmProvider).lastStop!.how, 'Stopped');
      await t.tap(find.text('Close'));
      expect(closed, isTrue);
      expect(t.takeException(), isNull);
    });

    testWidgets('the photo check without a tested photo still offers Stop', (t) async {
      await phone(t);
      final c = container();
      await c.read(fajrAlarmProvider.notifier).ready();
      await c.read(fajrAlarmProvider.notifier).update(const FajrAlarmSettings(stopMode: StopMode.photo));
      await t.pumpWidget(app(c, FajrRingFlow(onClosed: () {})));
      expect(find.byKey(const ValueKey('ring-stop')), findsOneWidget);
    });

    testWidgets('Stop on the notification: the ringing screen closes and the stop is recorded', (t) async {
      await phone(t);
      final ringer = TrueAlarm();
      final c = container(ringer: ringer);
      final ctrl = c.read(fajrAlarmProvider.notifier);
      await ctrl.ready();
      // A real ring (the test ring), due now.
      expect(await ctrl.testRing(), isTrue);
      now = now.add(const Duration(seconds: 11));
      await t.pumpWidget(app(c, const FajrAlarmGate(child: Scaffold(body: Text('home')))));
      await t.pump();
      ringer.ring(true);
      await t.pump();
      await t.pump();
      expect(find.byKey(const ValueKey('ring-stop')), findsOneWidget);
      // Stopped outside the app.
      ringer.ring(false);
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('ring-stop')), findsNothing);
      expect(find.text('home'), findsOneWidget);
      expect(c.read(fajrAlarmProvider).lastStop!.by, StopHow.notification);
      expect(c.read(fajrAlarmProvider).dueRing(now.toUtc()), isNull);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('a brief stop while the sound changes is not a stop', (t) async {
      await phone(t);
      final ringer = TrueAlarm();
      final c = container(ringer: ringer);
      final ctrl = c.read(fajrAlarmProvider.notifier);
      await ctrl.ready();
      await ctrl.testRing();
      now = now.add(const Duration(seconds: 11));
      await t.pumpWidget(app(c, const FajrAlarmGate(child: Scaffold(body: Text('home')))));
      await t.pump();
      ringer.ring(true);
      await t.pump();
      ringer.ring(false);
      await t.pump(const Duration(seconds: 1));
      ringer.ring(true);
      await t.pump(const Duration(seconds: 5));
      expect(find.byKey(const ValueKey('ring-stop')), findsOneWidget);
      expect(c.read(fajrAlarmProvider).lastStop, isNull);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('opening the app after Stop on the notification does not ring again', (t) async {
      await phone(t);
      final ringer = TrueAlarm();
      final c = container(ringer: ringer);
      final ctrl = c.read(fajrAlarmProvider.notifier);
      await ctrl.ready();
      await ctrl.testRing();
      now = now.add(const Duration(seconds: 90));
      // Not ringing: it was stopped from the notification while the app was closed.
      await t.pumpWidget(app(c, const FajrAlarmGate(child: Scaffold(body: Text('home')))));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('ring-stop')), findsNothing);
      expect(c.read(fajrAlarmProvider).lastStop!.by, StopHow.notification);
    });

    testWidgets('on iPhone (no true alarm) a due ring opens the ringing screen with Stop', (t) async {
      await phone(t);
      final ringer = SilentRinger();
      final c = container(ringer: ringer);
      final ctrl = c.read(fajrAlarmProvider.notifier);
      await ctrl.ready();
      await ctrl.testRing();
      now = now.add(const Duration(seconds: 30));
      await t.pumpWidget(app(c, const FajrAlarmGate(child: Scaffold(body: Text('home')))));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('ring-stop')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('ring-stop')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('done-fajr')), findsOneWidget);
    });
  });

  group('the settings page', () {
    for (final (size, scale) in [(const Size(360, 780), 1.0), (const Size(320, 640), 1.3)]) {
      testWidgets('choose how to stop; the lock screen note; fits ${size.width.toInt()} x ${size.height.toInt()} at ${scale}x', (t) async {
        await phone(t, size: size, text: scale);
        final lock = Refused();
        final c = container(lock: lock);
        await t.pumpWidget(app(c, const FajrAlarmScreen()));
        await t.pumpAndSettle();
        expect(find.byKey(const ValueKey('lock-screen-refused')), findsOneWidget);
        await t.tap(find.text('Allow').first);
        await t.pumpAndSettle();
        expect(lock.opened, 1);
        expect(find.text('To stop it, tap Stop on the alarm or its notification.'), findsOneWidget);
        await t.tap(find.byKey(const ValueKey('fajr-armed')));
        await t.pumpAndSettle();
        expect(c.read(fajrAlarmProvider).settings.armed, isTrue, reason: 'Tap Stop needs no photo');
        await t.scrollUntilVisible(find.byKey(const ValueKey('stop-photo')), 150, scrollable: find.byType(Scrollable).first);
        await t.ensureVisible(find.byKey(const ValueKey('stop-photo')));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const ValueKey('stop-photo')));
        await t.pumpAndSettle();
        expect(c.read(fajrAlarmProvider).settings.stopMode, StopMode.photo);
        expect(c.read(fajrAlarmProvider).settings.armed, isFalse, reason: 'no tested photo yet');
        expect(find.byKey(const ValueKey('wake-photo-card')), findsOneWidget);
        await t.tap(find.byKey(const ValueKey('stop-tap')));
        await t.pumpAndSettle();
        expect(c.read(fajrAlarmProvider).settings.stopMode, StopMode.tap);
        expect(find.byKey(const ValueKey('wake-photo-card')), findsNothing);
        expect(t.takeException(), isNull);
      });
    }
  });

  group('prayer alerts', () {
    testWidgets('the banner of an adhan alert has Stop, which silences the notification too', (t) async {
      await phone(t);
      final scheduler = InAppOnlyAlertScheduler();
      final c = ProviderContainer(overrides: [
        prayerAlertSchedulerProvider.overrideWithValue(scheduler),
        adhanPlayerProvider.overrideWithValue(SilentAdhanPlayer()),
      ]);
      addTearDown(c.dispose);
      final alert = ScheduledAlert(
        id: alertIdBase + 3,
        prayer: Prayer.maghrib,
        prayerAt: now,
        mode: AdhanMode.full,
        title: 'Maghrib · time to pray',
        body: 'Prayer times',
        sound: const InAppSound('adhan_madinah'),
      );
      await t.pumpWidget(app(c, Builder(builder: (context) {
        return Scaffold(
          body: TextButton(onPressed: () => showPrayerBanner(ScaffoldMessenger.of(context), alert), child: const Text('go')),
        );
      })));
      await t.tap(find.text('go'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('prayer-banner-stop')));
      await t.pumpAndSettle();
      expect(scheduler.silenced, [alertIdBase + 3]);
      expect(find.byKey(const ValueKey('prayer-banner')), findsNothing);
    });

    test('the in-app list does not play the adhan itself', () {
      expect(InAppOnlyAlertScheduler().playsAdhanItself, isFalse);
    });

    test('Android adhan notifications carry a Stop that removes them', () {
      final src = File('lib/data/companion/prayer_alerts_native.dart').readAsStringSync();
      expect(src, contains("AndroidNotificationAction('stop', 'Stop', cancelNotification: true"));
      expect(RegExp(r'actions: (const )?\[stopAction\]').allMatches(src).length, 2);
      final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      expect(manifest, contains('com.dexterous.flutterlocalnotifications.ActionBroadcastReceiver'));
      expect(manifest, contains('com.gdelataillade.alarm.action.RING'));
    });
  });
}
