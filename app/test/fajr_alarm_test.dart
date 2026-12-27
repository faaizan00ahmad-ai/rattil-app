import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/core/clock.dart';
import 'package:rattil/core/theme.dart';
import 'package:rattil/core/time_zones.dart';
import 'package:rattil/data/companion/fajr_alarm.dart';
import 'package:rattil/data/companion/fajr_alarm_controller.dart';
import 'package:rattil/data/companion/fajr_alarm_frames.dart';
import 'package:rattil/data/companion/fajr_alarm_ring.dart';
import 'package:rattil/data/companion/places.dart';
import 'package:rattil/data/companion/prayer.dart';
import 'package:rattil/features/companion/fajr_alarm/fajr_alarm_screen.dart';
import 'package:rattil/features/companion/fajr_alarm/fajr_ring_screen.dart';
import 'package:rattil/features/companion/fajr_alarm/wake_photo_screen.dart';
import 'package:rattil/features/companion/fajr_alarm/wake_vision.dart';

/// Embeddings the bundled model gave for CC0 / public-domain sample images
/// (see assets/models/SOURCE.md): three references and five live frames each.
final _fixture = (jsonDecode(File('test/fixtures/wake_embeddings.json').readAsStringSync()) as Map)['objects'] as Map;

Float32List _dq(String b64) {
  final b = base64Decode(b64);
  return Float32List.fromList([for (final x in Int8List.view(b.buffer, b.offsetInBytes, b.length)) x / 127]);
}

List<Float32List> refsOf(String name) => [for (final v in ((_fixture[name] as Map)['refs'] as Map).values) _dq(v as String)];
Map<String, Float32List> probesOf(String name) =>
    {for (final e in ((_fixture[name] as Map)['probes'] as Map).entries) e.key as String: _dq(e.value as String)};
List<String> get objects => [for (final k in _fixture.keys) k as String];

bool matchesFor(List<Float32List> refs, WakeStrictness s, Float32List frame, {int frames = 6}) {
  final m = WakeMatcher(refs, s);
  for (var i = 0; i < frames; i++) {
    if (m.feed(frame)) return true;
  }
  return false;
}

Duration londonOffset(DateTime utc) => zoneOffset('Europe/London', utc)!;

/// A camera that shows nothing and sends the frames a test gives it.
class FakeVision implements WakeVision {
  final _c = StreamController<WakeFrame>.broadcast();
  WakeFrame? _latest;
  bool started = false;
  bool disposed = false;

  void show(Float32List? v) {
    final f = WakeFrame(Uint8List(frameSide * frameSide * 3)..fillRange(0, frameSide * frameSide * 3, 120), v);
    _latest = f;
    _c.add(f);
  }

  @override
  Future<String?> start({bool torch = true}) async {
    started = true;
    return null;
  }

  @override
  Widget preview() => const ColoredBox(key: ValueKey('fake-preview'), color: Color(0xFF333333));
  @override
  Stream<WakeFrame> get frames => _c.stream;
  @override
  WakeFrame? get latest => _latest;
  @override
  Future<void> dispose() async => disposed = true;
}

class NoCamera extends FakeVision {
  @override
  Future<String?> start({bool torch = true}) async => 'Allow the camera for Rattil in the phone settings.';
}

class AlarmRinger extends SilentRinger {
  @override
  bool get trueAlarm => true;
}

ProviderContainer container({FajrRinger? ringer, FakeVision? vision}) {
  final c = ProviderContainer(overrides: [
    fajrRingerProvider.overrideWithValue(ringer ?? AlarmRinger()),
    wakeVisionProvider.overrideWithValue(() => vision ?? FakeVision()),
    fajrAlarmSupportedProvider.overrideWithValue(true),
    fajrPermissionsProvider.overrideWithValue(() async {}),
    inAppAlarmSoundProvider.overrideWithValue(SilentSound()),
    pickAlarmSoundProvider.overrideWithValue(() async => (path: 'alarm_sounds/my_sound_1.mp3', name: 'Adhan Makkah.mp3')),
  ]);
  addTearDown(c.dispose);
  return c;
}

/// The wake-up photo check (R6-4: Tap Stop is the default).
Future<void> photoMode(ProviderContainer c) async {
  final ctrl = c.read(fajrAlarmProvider.notifier);
  await ctrl.ready();
  await ctrl.update(c.read(fajrAlarmProvider).settings.copyWith(stopMode: StopMode.photo));
}

Future<void> verifiedPhoto(ProviderContainer c, String object) async {
  final ctrl = c.read(fajrAlarmProvider.notifier);
  await ctrl.ready();
  final refs = refsOf(object);
  for (final (i, k) in RefKind.values.indexed) {
    await ctrl.saveReference(WakeReference(k, refs[i]));
  }
  await ctrl.markVerified();
}

Widget app(ProviderContainer c, Widget home) => UncontrolledProviderScope(
      container: c,
      child: MaterialApp(theme: RattilTheme.light(), home: home),
    );

Future<void> phone(WidgetTester t) async {
  t.view.physicalSize = const Size(360, 780);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
}

void main() {
  group('photo match (calibrated on sample images)', () {
    test('the same object in other light matches at every strictness', () {
      for (final s in WakeStrictness.values) {
        for (final o in objects) {
          for (final p in ['torch', 'dim']) {
            expect(matchesFor(refsOf(o), s, probesOf(o)[p]!), isTrue, reason: '$o $p at ${s.label}');
          }
        }
      }
    });

    test('Easy also matches other angles, blur and closer', () {
      for (final o in objects) {
        for (final e in probesOf(o).entries) {
          expect(matchesFor(refsOf(o), WakeStrictness.easy, e.value), isTrue, reason: '$o ${e.key}');
        }
      }
    });

    test('a different object never matches, at any strictness', () {
      for (final s in WakeStrictness.values) {
        for (final o in objects) {
          for (final other in objects.where((x) => x != o)) {
            for (final e in probesOf(other).entries) {
              expect(matchesFor(refsOf(o), s, e.value, frames: 20), isFalse, reason: '$other ${e.key} against $o at ${s.label}');
            }
          }
        }
      }
    });

    test('the thresholds get stricter and need more frames', () {
      expect(WakeStrictness.easy.threshold < WakeStrictness.normal.threshold, isTrue);
      expect(WakeStrictness.normal.threshold < WakeStrictness.strict.threshold, isTrue);
      expect(WakeStrictness.easy.frames < WakeStrictness.strict.frames, isTrue);
    });

    test('a match needs that many frames in a row; a dark frame or a miss starts again', () {
      final refs = refsOf('coffee');
      final hit = probesOf('coffee')['torch']!, miss = probesOf('rocket')['torch']!;
      final m = WakeMatcher(refs, WakeStrictness.normal);
      expect(m.feed(hit), isFalse);
      expect(m.feed(hit), isFalse);
      expect(m.feed(null), isFalse); // too dark to use
      expect(m.feed(hit), isFalse);
      expect(m.feed(hit), isFalse);
      expect(m.feed(miss), isFalse);
      expect(m.feed(hit), isFalse);
      expect(m.feed(hit), isFalse);
      expect(m.feed(hit), isTrue);
    });

    test('a dark frame and a blank wall are never counted', () {
      expect(usableFrame(Uint8List(300)), isFalse);
      expect(usableFrame(Uint8List(300)..fillRange(0, 300, 200)), isFalse);
      final r = Random(1);
      expect(usableFrame(Uint8List.fromList(List.generate(3000, (_) => 40 + r.nextInt(180)))), isTrue);
    });

    test('camera frames come out upright, 224 square, from the centre', () {
      // A 6 x 4 frame: grey levels by column. Turned 90 degrees, columns become rows.
      const w = 6, h = 4;
      final y = Uint8List.fromList([for (var r = 0; r < h; r++) for (var c = 0; c < w; c++) c * 40]);
      final uv = Uint8List(w * h)..fillRange(0, w * h, 128);
      final planes = [FramePlane(y, w), FramePlane(uv, w ~/ 2), FramePlane(uv, w ~/ 2)];
      final up = yuv420ToRgb(w, h, planes);
      expect(up.length, frameSide * frameSide * 3);
      expect(up[0], 40); // the centre square starts at column 1
      final turned = yuv420ToRgb(w, h, planes, rotation: 90);
      // Turned clockwise: the top row is the left column, the bottom row the right one.
      expect(turned[0], 40);
      expect(turned[(frameSide - 1) * 3], 40);
      expect(turned[(frameSide - 1) * frameSide * 3], 160);
    });
  });

  group('safety exit', () {
    final start = DateTime.utc(2027, 1, 1, 5);

    test('offered after 3 failed tries, or after 2 minutes, not before', () {
      final e = SafetyExit(startedAt: start, random: Random(3));
      expect(e.offered(start.add(const Duration(seconds: 30))), isFalse);
      e.failedTries = 2;
      expect(e.offered(start.add(const Duration(seconds: 119))), isFalse);
      expect(e.offered(start.add(const Duration(minutes: 2))), isTrue);
      e.failedTries = 3;
      expect(e.offered(start), isTrue);
    });

    test('a random 12-character code, typed exactly (spaces and case do not matter)', () {
      final a = SafetyExit(startedAt: start, random: Random(1)), b = SafetyExit(startedAt: start, random: Random(2));
      expect(a.code.length, 12);
      expect(a.code, isNot(b.code));
      expect(a.code.split('').every(safetyAlphabet.contains), isTrue);
      expect(a.accepts(a.code), isTrue);
      expect(a.accepts(groupedCode(a.code).toLowerCase()), isTrue);
      expect(a.accepts(a.code.substring(1)), isFalse);
      expect(a.accepts('${a.code.substring(0, 11)}${a.code[11] == 'A' ? 'B' : 'A'}'), isFalse);
      expect(groupedCode('ABCDEFGHJKMN'), 'ABCD EFGH JKMN');
    });

    testWidgets('ringing, camera, 3 failed tries, the code, then "Fajr at … · Pray now"', (t) async {
      await phone(t);
      final vision = FakeVision();
      final ringer = AlarmRinger();
      final c = container(ringer: ringer, vision: vision);
      await photoMode(c);
      await verifiedPhoto(c, 'coffee');
      final key = GlobalKey<FajrRingFlowState>();
      var closed = false;
      await t.pumpWidget(app(c, FajrRingFlow(key: key, onClosed: () => closed = true)));
      expect(find.text("I'm up"), findsOneWidget);
      expect(find.byKey(const ValueKey('ring-snooze')), findsNothing); // snooze is off by default
      await t.tap(find.text("I'm up"));
      await t.pump();
      expect(vision.started, isTrue);
      expect(find.byKey(const ValueKey('fake-preview')), findsOneWidget);
      expect(find.text('Type this code instead'), findsNothing);
      // Other objects do not stop it.
      for (var i = 0; i < 6; i++) {
        vision.show(probesOf('rocket')['torch']);
        await t.pump();
      }
      expect(key.currentState!.step, RingStep.camera);
      for (var i = 0; i < 3; i++) {
        key.currentState!.countFailedTry();
      }
      await t.pump();
      await t.tap(find.text('Type this code instead'));
      await t.pump();
      final code = key.currentState!.safetyExit!.code;
      expect(find.text(groupedCode(code)), findsOneWidget);
      final stop = find.byKey(const ValueKey('safety-stop'));
      await t.enterText(find.byKey(const ValueKey('safety-input')), code.substring(0, 11));
      await t.pump();
      expect(t.widget<FilledButton>(stop).onPressed, isNull);
      await t.enterText(find.byKey(const ValueKey('safety-input')), groupedCode(code));
      await t.pump();
      await t.tap(stop);
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('done-fajr')), findsOneWidget);
      expect(find.textContaining('· Pray now'), findsOneWidget);
      expect(ringer.stops, 1);
      expect(vision.disposed, isTrue);
      expect(c.read(fajrAlarmProvider).lastStop!.how, 'Stopped with code');
      await t.tap(find.text('Close'));
      expect(closed, isTrue);
    });

    testWidgets('showing the object stops it', (t) async {
      await phone(t);
      final vision = FakeVision();
      final c = container(vision: vision);
      await verifiedPhoto(c, 'brick');
      final key = GlobalKey<FajrRingFlowState>();
      await t.pumpWidget(app(c, FajrRingFlow(key: key, onClosed: () {}, initialStep: RingStep.camera)));
      await t.pump();
      expect(key.currentState!.step, RingStep.camera);
      for (var i = 0; i < WakeStrictness.normal.frames; i++) {
        vision.show(probesOf('brick')['dim']);
        await t.pump();
      }
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('done-fajr')), findsOneWidget);
      expect(c.read(fajrAlarmProvider).lastStop!.how, 'Stopped with photo');
    });

    testWidgets('no camera: the code is offered at once', (t) async {
      await phone(t);
      final c = container(vision: NoCamera());
      await verifiedPhoto(c, 'brick');
      await t.pumpWidget(app(c, FajrRingFlow(onClosed: () {}, initialStep: RingStep.camera)));
      await t.pump();
      expect(find.text('Allow the camera for Rattil in the phone settings.'), findsOneWidget);
      expect(find.text('Type this code instead'), findsOneWidget);
    });
  });

  group('when it rings', () {
    final london = cities.firstWhere((p) => p.name == 'London');
    DateTime fajrOn(DateTime day) => prayerDay(latitude: london.latitude, longitude: london.longitude, date: day, settings: london.defaultSettings)[Prayer.fajr];
    List<DateTime> rings(FajrAlarmSettings s, DateTime now, {int count = 4}) => nextRings(
          s,
          latitude: london.latitude,
          longitude: london.longitude,
          prayer: london.defaultSettings,
          now: now,
          count: count,
          offsetAt: _london,
        );

    test('follows Fajr with the offset, day by day', () {
      final now = DateTime.utc(2027, 1, 10, 12);
      final r = rings(const FajrAlarmSettings(offsetMinutes: -20), now);
      expect(r, [for (var d = 11; d <= 14; d++) fajrOn(DateTime(2027, 1, d)).subtract(const Duration(minutes: 20))]);
      final after = rings(const FajrAlarmSettings(offsetMinutes: 15), now, count: 1).single;
      expect(after, fajrOn(DateTime(2027, 1, 11)).add(const Duration(minutes: 15)));
    });

    test('today still counts when Fajr has not come yet', () {
      final fajr = fajrOn(DateTime(2027, 1, 10));
      final r = rings(const FajrAlarmSettings(), fajr.subtract(const Duration(minutes: 1)), count: 1).single;
      expect(r, fajr);
    });

    test('across the clock change (UK, 28 March 2027) it moves with Fajr, not by an hour', () {
      final now = DateTime.utc(2027, 3, 26, 12);
      final r = rings(const FajrAlarmSettings(offsetMinutes: -10), now, count: 3);
      int clockMinutes(DateTime x) {
        final w = x.add(_london(x));
        return w.hour * 60 + w.minute;
      }

      expect(r[0], fajrOn(DateTime(2027, 3, 27)).subtract(const Duration(minutes: 10)));
      expect(r[1], fajrOn(DateTime(2027, 3, 28)).subtract(const Duration(minutes: 10)));
      // Fajr moves by minutes in real time; only the clock face jumps an hour.
      expect(r[1].difference(r[0]) - const Duration(days: 1), lessThan(const Duration(minutes: 5)));
      expect(clockMinutes(r[1]) - clockMinutes(r[0]), inInclusiveRange(50, 65));
    });

    test('a fixed time keeps its clock time across the change', () {
      final now = DateTime.utc(2027, 3, 26, 12);
      final r = rings(const FajrAlarmSettings(timing: AlarmTiming.fixed, fixedMinutes: 5 * 60 + 30), now, count: 3);
      expect(r, [DateTime.utc(2027, 3, 27, 5, 30), DateTime.utc(2027, 3, 28, 4, 30), DateTime.utc(2027, 3, 29, 4, 30)]);
      // And back in October.
      final o = rings(const FajrAlarmSettings(timing: AlarmTiming.fixed, fixedMinutes: 5 * 60), DateTime.utc(2027, 10, 30, 12), count: 2);
      expect(o, [DateTime.utc(2027, 10, 31, 5), DateTime.utc(2027, 11, 1, 5)]);
    });

    test('only on the chosen days', () {
      final now = DateTime.utc(2027, 1, 10, 12); // a Sunday
      final r = rings(const FajrAlarmSettings(days: {1, 3, 5}), now, count: 6);
      expect([for (final x in r) x.add(_london(x)).weekday], [1, 3, 5, 1, 3, 5]);
      expect(rings(const FajrAlarmSettings(days: {}), now), isEmpty);
      expect(daysLabel(allDays), 'Every day');
      expect(daysLabel({1, 2, 3, 4, 5}), 'Weekdays');
      expect(daysLabel({6, 7}), 'Weekends');
      expect(daysLabel({5, 1}), 'Mon, Fri');
    });

    test('the settings survive a save', () {
      const s = FajrAlarmSettings(
        armed: true,
        timing: AlarmTiming.fixed,
        offsetMinutes: -25,
        fixedMinutes: 300,
        days: {2, 4},
        sound: AlarmSound.phone,
        rampSeconds: 60,
        vibrate: false,
        snooze: true,
        strictness: WakeStrictness.strict,
      );
      expect(FajrAlarmSettings.fromJson(jsonDecode(jsonEncode(s.toJson())) as Map<String, Object?>).toJson(), s.toJson());
      expect(const FajrAlarmSettings().copyWith(offsetMinutes: 200).offsetMinutes, maxOffsetMinutes);
      final photo = const WakePhoto().withRef(WakeReference(RefKind.angle, Float32List.fromList([0.5, -1, 2])));
      final back = WakePhoto.fromJson(jsonDecode(jsonEncode(photo.toJson())) as Map<String, Object?>);
      expect(back.refs.single.vector, [0.5, -1, 2]);
    });
  });

  group('arming needs a tested photo', () {
    test('refused without photos, without the test, and again after a retake', () async {
      final ringer = AlarmRinger();
      final c = container(ringer: ringer);
      final ctrl = c.read(fajrAlarmProvider.notifier);
      await photoMode(c);
      expect(await ctrl.setArmed(true), isFalse);
      expect(c.read(fajrAlarmProvider).settings.armed, isFalse);
      final refs = refsOf('chelsea');
      for (final (i, k) in RefKind.values.indexed) {
        await ctrl.saveReference(WakeReference(k, refs[i]));
      }
      expect(c.read(fajrAlarmProvider).photo.complete, isTrue);
      expect(await ctrl.setArmed(true), isFalse, reason: 'not tested yet');
      expect(ringer.scheduled, isEmpty);
      await ctrl.markVerified();
      expect(await ctrl.setArmed(true), isTrue);
      expect(ringer.scheduled.length, ringsAhead);
      // A new photo turns it off until it is tested again.
      await ctrl.saveReference(WakeReference(RefKind.angle, refs[0]));
      expect(c.read(fajrAlarmProvider).settings.armed, isFalse);
      expect(c.read(fajrAlarmProvider).photo.verified, isFalse);
      expect(ringer.scheduled, isEmpty);
    });

    test('"Test alarm in 10 seconds" needs the tested photo, then rings once', () async {
      final ringer = AlarmRinger();
      final c = container(ringer: ringer);
      final ctrl = c.read(fajrAlarmProvider.notifier);
      await photoMode(c);
      expect(await ctrl.testRing(), isFalse);
      expect(ringer.snoozedTo, isNull);
      await verifiedPhoto(c, 'camera');
      final before = clock.now().toUtc();
      expect(await ctrl.testRing(), isTrue);
      final at = ringer.snoozedTo!;
      expect(at.difference(before).inSeconds, inInclusiveRange(9, 11));
      final a = c.read(fajrAlarmProvider);
      expect(a.dueRing(at.add(const Duration(seconds: 1))), at);
      expect(a.canSnooze(at.add(const Duration(seconds: 1))), isFalse);
    });

    test('one snooze of 5 minutes, only when switched on', () async {
      final c = container();
      await verifiedPhoto(c, 'chelsea');
      final now = DateTime.now().toUtc();
      final ring = now.subtract(const Duration(minutes: 1));
      final s = FajrAlarmState(settings: const FajrAlarmSettings(armed: true), scheduled: [ring], loaded: true);
      expect(s.dueRing(now), ring);
      expect(s.canSnooze(now), isFalse);
      final on = FajrAlarmState(settings: const FajrAlarmSettings(armed: true, snooze: true), scheduled: [ring], loaded: true);
      expect(on.canSnooze(now), isTrue);
      final snoozed = FajrAlarmState(
        settings: const FajrAlarmSettings(armed: true, snooze: true),
        scheduled: [ring],
        handledUntil: now,
        snoozeAt: now.add(snoozeLength),
        loaded: true,
      );
      final later = now.add(snoozeLength).add(const Duration(seconds: 5));
      expect(snoozed.dueRing(later), now.add(snoozeLength));
      expect(snoozed.canSnooze(later), isFalse, reason: 'only once');
      expect(snoozed.dueRing(now.add(const Duration(hours: 1))), isNull);
    });

    testWidgets('the switch says to set the photo first; at 360 x 780 nothing overflows', (t) async {
      await phone(t);
      final c = container();
      await t.pumpWidget(app(c, const FajrAlarmScreen()));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(find.byKey(const ValueKey('stop-photo')), 200, scrollable: find.byType(Scrollable).first);
      await t.ensureVisible(find.byKey(const ValueKey('stop-photo')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('stop-photo')));
      await t.pumpAndSettle();
      await t.drag(find.byType(Scrollable).first, const Offset(0, 1000));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('fajr-armed')));
      await t.pump();
      expect(find.text('Set and test your wake-up photo first, or choose Tap Stop.'), findsOneWidget);
      expect(c.read(fajrAlarmProvider).settings.armed, isFalse);
      // The message goes away (it would cover the options below).
      ScaffoldMessenger.of(t.element(find.byType(FajrAlarmScreen))).removeCurrentSnackBar();
      await t.pumpAndSettle();
      await t.scrollUntilVisible(find.byKey(const ValueKey('days-label')), 200, scrollable: find.byType(Scrollable).first);
      await t.tap(find.byKey(const ValueKey('day-7')));
      await t.pump();
      expect(find.text('Mon, Tue, Wed, Thu, Fri, Sat'), findsOneWidget);
      await t.ensureVisible(find.byKey(const ValueKey('offset-earlier')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('offset-earlier')));
      await t.pump();
      expect(find.text('5 min before Fajr'), findsOneWidget);
      await t.scrollUntilVisible(find.text('Not set'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text('Not set'), findsOneWidget);
      await t.scrollUntilVisible(find.byKey(const ValueKey('fajr-more')), 200, scrollable: find.byType(Scrollable).first);
      await t.ensureVisible(find.byKey(const ValueKey('fajr-more')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('fajr-more')));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(find.byKey(const ValueKey('strict-strict')), 200, scrollable: find.byType(Scrollable).first);
      await t.ensureVisible(find.byKey(const ValueKey('strict-strict')));
      await t.drag(find.byType(Scrollable).first, const Offset(0, -300));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('strict-strict')));
      await t.pump();
      expect(c.read(fajrAlarmProvider).settings.strictness, WakeStrictness.strict);
      expect(t.takeException(), isNull);
    });

    testWidgets('My sound: choose a file on the phone; the alarm plays the copy', (t) async {
      await phone(t);
      final c = container();
      await t.pumpWidget(app(c, const FajrAlarmScreen()));
      await t.pumpAndSettle();
      await t.scrollUntilVisible(find.byKey(const ValueKey('fajr-more')), 200);
      await t.tap(find.byKey(const ValueKey('fajr-more')));
      await t.pumpAndSettle();
      await t.ensureVisible(find.byKey(const ValueKey('sound-mine')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('sound-mine')));
      await t.pumpAndSettle();
      final s = c.read(fajrAlarmProvider).settings;
      expect(s.sound, AlarmSound.mine);
      expect(s.soundPath, 'alarm_sounds/my_sound_1.mp3');
      expect(find.text('Adhan Makkah.mp3'), findsOneWidget);
      final back = FajrAlarmSettings.fromJson(s.toJson());
      expect(back.sound, AlarmSound.mine);
      expect(back.customSoundName, 'Adhan Makkah.mp3');
      expect(const FajrAlarmSettings(sound: AlarmSound.mine).soundPath, AlarmSound.chime.asset, reason: 'no file yet: the chime');
      expect(t.takeException(), isNull);
    });

    testWidgets('setup: three photos, then "Test it now" must match before it can be armed', (t) async {
      await phone(t);
      final vision = FakeVision();
      final c = container(vision: vision);
      await photoMode(c);
      await t.pumpWidget(app(c, const WakePhotoScreen()));
      await t.pump();
      // Too dark: not taken.
      vision.show(null);
      await t.tap(find.byKey(const ValueKey('wake-take')));
      await t.pump();
      expect(find.textContaining('Too dark'), findsOneWidget);
      final refs = refsOf('clock');
      for (final (i, k) in RefKind.values.indexed) {
        expect(find.text('Photo ${i + 1} of 3 · ${k.label}'), findsOneWidget);
        vision.show(refs[i]);
        await t.tap(find.byKey(const ValueKey('wake-take')));
        await t.pump();
      }
      expect(find.text('Test it now'), findsOneWidget);
      expect(c.read(fajrAlarmProvider).photo.complete, isTrue);
      expect(c.read(fajrAlarmProvider).photo.thumbnail, isNotNull);
      expect(await c.read(fajrAlarmProvider.notifier).setArmed(true), isFalse);
      // Another object does not pass the test.
      for (var i = 0; i < 6; i++) {
        vision.show(probesOf('text')['torch']);
        await t.pump();
      }
      expect(c.read(fajrAlarmProvider).photo.verified, isFalse);
      for (var i = 0; i < WakeStrictness.normal.frames; i++) {
        vision.show(probesOf('clock')['torch']);
        await t.pump();
      }
      await t.pump();
      expect(find.text('Matched. You can turn the alarm on.'), findsOneWidget);
      expect(c.read(fajrAlarmProvider).photo.verified, isTrue);
      expect(await c.read(fajrAlarmProvider.notifier).setArmed(true), isTrue);
      expect(t.takeException(), isNull);
    });
  });
}

Duration _london(DateTime utc) => londonOffset(utc);
