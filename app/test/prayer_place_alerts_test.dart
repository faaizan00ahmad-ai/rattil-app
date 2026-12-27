import 'dart:async';
import 'dart:convert';

import 'package:adhan/adhan.dart' as adhan;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/core/clock.dart';
import 'package:rattil/core/theme.dart';
import 'package:rattil/data/companion/companion_prefs.dart';
import 'package:rattil/data/companion/companion_repository.dart';
import 'package:rattil/data/companion/places.dart';
import 'package:rattil/data/companion/prayer.dart';
import 'package:rattil/data/companion/prayer_adhan.dart';
import 'package:rattil/data/companion/prayer_alerts.dart';
import 'package:rattil/data/companion/prayer_location.dart';
import 'package:rattil/data/companion/qibla.dart';
import 'package:rattil/features/companion/adhan_settings_screen.dart';
import 'package:rattil/features/companion/place_picker.dart';
import 'package:rattil/features/companion/prayer_alert_host.dart';
import 'package:rattil/features/companion/prayer_screen.dart';
import 'package:rattil/features/companion/qibla_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The phone's location, playing each case: services off, a refusal, a
/// fix, a slow fix with or without a last known position.
class FakeLocation implements LocationService {
  FakeLocation({
    this.on = true,
    this.permission = LocationPermission.whileInUse,
    this.afterAsk,
    this.fix,
    this.last,
    this.zone = 'Asia/Karachi',
  });
  bool on;
  LocationPermission permission;
  LocationPermission? afterAsk;
  ({double latitude, double longitude})? fix;
  ({double latitude, double longitude})? last;
  String? zone;
  int asked = 0, openedLocation = 0, openedApp = 0;

  @override
  Future<bool> servicesEnabled() async => on;
  @override
  Future<LocationPermission> checkPermission() async => permission;
  @override
  Future<LocationPermission> requestPermission() async {
    asked++;
    return permission = afterAsk ?? permission;
  }

  @override
  Future<({double latitude, double longitude})> currentPosition(Duration timeLimit) async {
    final f = fix;
    if (f == null) throw TimeoutException('slow');
    return f;
  }

  @override
  Future<({double latitude, double longitude})?> lastKnownPosition() async => last;
  @override
  Future<String?> timeZone() async => zone;
  @override
  Future<bool> openLocationSettings() async {
    openedLocation++;
    return true;
  }

  @override
  Future<bool> openAppSettings() async {
    openedApp++;
    return true;
  }
}

class FakeStore implements AdhanSoundStore {
  FakeStore({this.files = const {}, this.ok = false});
  Set<String> files;
  bool ok;
  final asked = <String>[];
  @override
  Future<bool> download(String file) async {
    asked.add(file);
    if (ok) files = {...files, file};
    return ok;
  }

  @override
  Future<Set<String>> onPhone() async => files;
  @override
  Future<String?> pathOf(String file) async => files.contains(file) ? '/x/$file' : null;
}

Place city(String name) => cities.firstWhere((c) => c.name == name);

void main() {
  group('next prayer', () {
    final london = city('London');

    test('after Isha it is tomorrow\'s Fajr, across midnight', () {
      final day = prayerDay(latitude: london.latitude, longitude: london.longitude, date: DateTime.utc(2026, 12, 22), settings: london.defaultSettings);
      final tomorrow = prayerDay(latitude: london.latitude, longitude: london.longitude, date: DateTime.utc(2026, 12, 23), settings: london.defaultSettings);
      for (final now in [day[Prayer.isha].add(const Duration(minutes: 1)), DateTime.utc(2026, 12, 22, 23, 59), DateTime.utc(2026, 12, 23, 0, 1)]) {
        final next = nextPrayer(latitude: london.latitude, longitude: london.longitude, now: now, settings: london.defaultSettings);
        expect(next.prayer, Prayer.fajr, reason: '$now');
        expect(next.at, tomorrow[Prayer.fajr], reason: '$now');
        final prev = previousPrayer(latitude: london.latitude, longitude: london.longitude, now: now, settings: london.defaultSettings);
        expect(prev.prayer, Prayer.isha);
        expect(prev.at, day[Prayer.isha]);
      }
    });

    test('across the spring clock change (London, 28 March 2027)', () {
      // Clocks go forward at 01:00 UTC; Fajr is a few hours later.
      final now = DateTime.utc(2027, 3, 28, 0, 59);
      final next = nextPrayer(latitude: london.latitude, longitude: london.longitude, now: now, settings: london.defaultSettings);
      final day = prayerDay(latitude: london.latitude, longitude: london.longitude, date: DateTime.utc(2027, 3, 28), settings: london.defaultSettings);
      expect(next.prayer, Prayer.fajr);
      expect(next.at, day[Prayer.fajr]);
      expect(next.at.difference(now).inHours, lessThan(6));
    });

    test('every hour for two days and in every place the next prayer is under a day away', () {
      // The phone's own time zone must not matter (it once skipped a
      // prayer when the phone's date and the place's date differed).
      for (final place in [london, city('Karachi'), city('Los Angeles'), city('Toronto'), city('Makkah')]) {
        for (var h = 0; h < 48; h++) {
          final now = DateTime.utc(2026, 12, 22).add(Duration(hours: h, minutes: 17));
          final next = nextPrayer(latitude: place.latitude, longitude: place.longitude, now: now, settings: place.defaultSettings);
          final gap = next.at.difference(now);
          expect(gap.isNegative, isFalse, reason: '${place.name} $now');
          // The longest wait is Isha to Fajr in a northern winter night.
          expect(gap, lessThan(const Duration(hours: 15)), reason: '${place.name} $now ${next.prayer}');
          final prev = previousPrayer(latitude: place.latitude, longitude: place.longitude, now: now, settings: place.defaultSettings);
          expect(prev.at.isAfter(now), isFalse);
          expect(next.at.difference(prev.at), lessThan(const Duration(hours: 16)));
        }
      }
    });

    test('a week of alerts: five a day, in order, from now', () {
      final now = DateTime.utc(2027, 1, 12, 19, 30);
      final list = upcomingAlerts(latitude: london.latitude, longitude: london.longitude, from: now, alerts: fivePrayers, settings: london.defaultSettings);
      expect(list.length, inInclusiveRange(34, 35));
      expect(list.first.at.isAfter(now), isTrue);
      for (var i = 1; i < list.length; i++) {
        expect(list[i].at.isAfter(list[i - 1].at), isTrue);
      }
    });
  });

  group('alert plan', () {
    final now = DateTime.utc(2027, 1, 12, 12);
    CompanionPrefs prefs({Set<Prayer> alerts = fivePrayers, Map<Prayer, AdhanMode> modes = const {}, int pre = 0, String muezzin = 'chime'}) =>
        CompanionPrefs(
          place: city('London'),
          placeChosen: true,
          alerts: alerts,
          modes: modes,
          preAlerts: {if (pre > 0) for (final p in alerts) p: pre},
          muezzin: muezzin,
          loaded: true,
        );

    test('only the prayers switched on, each with its mode, and the notification text', () {
      final plan = planAlerts(prefs(alerts: {Prayer.fajr, Prayer.maghrib}, modes: {Prayer.maghrib: AdhanMode.vibrate}), now);
      expect(plan.map((a) => a.prayer).toSet(), {Prayer.fajr, Prayer.maghrib});
      expect(plan.where((a) => a.prayer == Prayer.maghrib).every((a) => a.mode == AdhanMode.vibrate), isTrue);
      expect(plan.where((a) => a.prayer == Prayer.fajr).every((a) => a.mode == AdhanMode.short), isTrue);
      expect(plan.length, 14);
      expect(plan.map((a) => a.id).toSet().length, plan.length);
      expect(plan.every((a) => a.id >= alertIdBase && a.id < alertIdBase + alertIdCount), isTrue);
      final m = plan.firstWhere((a) => a.prayer == Prayer.maghrib);
      expect(m.title, matches(RegExp(r'^Maghrib · \d{1,2}:\d{2} (AM|PM) — time to pray$')));
      // Vibrate and beep play no adhan in the app.
      expect(m.sound, isNull);
    });

    test('pre-alerts come the chosen minutes before, and only in the future', () {
      final plan = planAlerts(prefs(pre: 10), now);
      final pre = plan.where((a) => a.pre).toList();
      final main = plan.where((a) => !a.pre).toList();
      expect(main.length, inInclusiveRange(34, 35));
      // A prayer starting within the 10 minutes has no reminder left.
      expect(pre.length, inInclusiveRange(main.length - 1, main.length));
      for (final p in pre) {
        expect(p.at, p.prayerAt.subtract(const Duration(minutes: 10)));
        expect(p.at.isAfter(now), isTrue);
        expect(p.title, contains('in 10 minutes'));
        expect(p.mode, AdhanMode.beep);
      }
      // Per prayer: only Asr has a reminder.
      final asrOnly = planAlerts(
        CompanionPrefs(place: city('London'), alerts: fivePrayers, preAlerts: const {Prayer.asr: 15}, loaded: true),
        now,
      );
      expect(asrOnly.where((a) => a.pre).every((a) => a.prayer == Prayer.asr && a.before == 15), isTrue);
      expect(asrOnly.where((a) => a.pre).length, 7);
      // Nothing switched on: nothing scheduled, not even reminders.
      expect(planAlerts(CompanionPrefs(place: city('London'), preAlerts: const {Prayer.asr: 15}, loaded: true), now), isEmpty);
      // A prayer off has no pre-alert either.
      expect(planAlerts(prefs(alerts: {Prayer.isha}, pre: 5), now).every((a) => a.prayer == Prayer.isha), isTrue);
    });

    test('the Fajr adhan for Fajr where the voice has one, and the bundled sound when a file is missing', () {
      final makkah = muezzinById('makkah');
      final all = {...makkah.files};
      expect(adhanSourceFor(prayer: Prayer.fajr, mode: AdhanMode.full, muezzin: makkah, onPhone: all), const DownloadedSound('makkah_fajr.mp3'));
      expect(adhanSourceFor(prayer: Prayer.asr, mode: AdhanMode.full, muezzin: makkah, onPhone: all), const DownloadedSound('makkah.mp3'));
      expect(adhanSourceFor(prayer: Prayer.fajr, mode: AdhanMode.short, muezzin: makkah, onPhone: all), const DownloadedSound('makkah_short.mp3'));
      // No Fajr recording for this voice: the usual one.
      final basit = muezzinById('abdulbasit');
      expect(adhanSourceFor(prayer: Prayer.fajr, mode: AdhanMode.full, muezzin: basit, onPhone: {...basit.files}), const DownloadedSound('abdulbasit.mp3'));
      // Offline and never downloaded: the bundled sound, so it still sounds.
      expect(adhanSourceFor(prayer: Prayer.fajr, mode: AdhanMode.full, muezzin: makkah, onPhone: const {}), const BundledSound());
      // Fajr file lost, the full one kept.
      expect(adhanSourceFor(prayer: Prayer.fajr, mode: AdhanMode.full, muezzin: makkah, onPhone: {'makkah.mp3'}), const DownloadedSound('makkah.mp3'));
      expect(adhanSourceFor(prayer: Prayer.fajr, mode: AdhanMode.vibrate, muezzin: makkah, onPhone: all), isNull);
      expect(adhanSourceFor(prayer: Prayer.fajr, mode: AdhanMode.full, muezzin: bundledMuezzin, onPhone: const {}), const BundledSound());
      // In the plan.
      final plan = planAlerts(prefs(modes: {Prayer.fajr: AdhanMode.full}, muezzin: 'makkah'), now, onPhone: all);
      expect(plan.firstWhere((a) => a.prayer == Prayer.fajr).sound, const DownloadedSound('makkah_fajr.mp3'));
      expect(planAlerts(prefs(muezzin: 'makkah'), now).firstWhere((a) => a.prayer == Prayer.fajr).sound, const BundledSound());
      // In the app: no download, the short file for Short.
      final azeez = muezzinById('azeez');
      expect(adhanSourceFor(prayer: Prayer.asr, mode: AdhanMode.full, muezzin: azeez, onPhone: const {}), const InAppSound('adhan_azeez'));
      expect(adhanSourceFor(prayer: Prayer.asr, mode: AdhanMode.short, muezzin: azeez, onPhone: const {}), const InAppSound('adhan_azeez_short'));
      expect(const CompanionPrefs().muezzin, defaultMuezzinId);
    });

    test('mode per prayer is saved, and Off switches the alert off', () async {
      SharedPreferences.setMockInitialValues({});
      final c = ProviderContainer(overrides: [phoneTimeZoneProvider.overrideWithValue(() async => null)]);
      addTearDown(c.dispose);
      c.read(companionPrefsProvider);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      final ctrl = c.read(companionPrefsProvider.notifier);
      await ctrl.setMode(Prayer.fajr, AdhanMode.full);
      await ctrl.setMode(Prayer.asr, AdhanMode.off);
      await ctrl.setPreAlert(Prayer.asr, 15);
      await ctrl.setMuezzin('madinah');
      final again = ProviderContainer(overrides: [phoneTimeZoneProvider.overrideWithValue(() async => null)]);
      addTearDown(again.dispose);
      again.read(companionPrefsProvider);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      final p = again.read(companionPrefsProvider);
      expect(p.modeOf(Prayer.fajr), AdhanMode.full);
      expect(p.modeOf(Prayer.asr), AdhanMode.off);
      expect(p.modeOf(Prayer.dhuhr), AdhanMode.off);
      expect(p.modeOf(Prayer.sunrise), AdhanMode.off);
      expect(p.preAlertOf(Prayer.asr), 15);
      expect(p.preAlertOf(Prayer.fajr), 0);
      expect(p.muezzin, 'madinah');
    });
  });

  group('location', () {
    test('services off, refused, blocked, slow with and without a last fix', () async {
      expect((await locateWith(FakeLocation(on: false))).failure, LocateFailure.servicesOff);
      final ask = FakeLocation(permission: LocationPermission.denied, afterAsk: LocationPermission.denied);
      expect((await locateWith(ask)).failure, LocateFailure.denied);
      expect(ask.asked, 1);
      expect((await locateWith(FakeLocation(permission: LocationPermission.deniedForever))).failure, LocateFailure.deniedForever);
      expect((await locateWith(FakeLocation())).failure, LocateFailure.timeout);
      final last = await locateWith(FakeLocation(last: (latitude: 31.52, longitude: 74.36)));
      expect(last.place?.name, 'Near Lahore');
      expect(last.place?.zone, 'Asia/Karachi');
      // Allowed when asked: a fresh fix far from any listed city.
      final far = await locateWith(FakeLocation(
        permission: LocationPermission.denied,
        afterAsk: LocationPermission.whileInUse,
        fix: (latitude: 40.0, longitude: -40.0),
        zone: 'Atlantic/Azores',
      ));
      expect(far.place?.name, 'My location');
      expect(far.place?.isGps, isTrue);
      expect(far.place?.zone, 'Atlantic/Azores');
    });

    test('each failure has a message and the settings page that fixes it', () {
      expect(locateMessage(LocateFailure.servicesOff).fix, LocateFix.locationSettings);
      expect(locateMessage(LocateFailure.deniedForever).fix, LocateFix.appSettings);
      expect(locateMessage(LocateFailure.denied).fix, LocateFix.none);
      for (final f in LocateFailure.values) {
        expect(locateMessage(f).text, contains('city'));
      }
    });

    test('the default before a place is chosen follows the phone\'s time zone', () {
      expect(defaultPlaceForZone('Asia/Karachi').name, 'Karachi');
      expect(defaultPlaceForZone('America/Toronto').name, 'Toronto');
      expect(defaultPlaceForZone('Europe/Dublin').name, 'Dublin');
      expect(defaultPlaceForZone('Asia/Calcutta').name, 'Delhi');
      expect(defaultPlaceForZone('Pacific/Fiji').name, 'London');
      expect(defaultPlaceForZone(null).name, 'London');
      expect(searchCities('lah').map((c) => c.name), ['Lahore']);
      expect(searchCities('Pakistan').length, greaterThan(5));
      expect(searchCities('zzz'), isEmpty);
    });

    test('a phone in Pakistan starts on Karachi with "Set your location"', () async {
      SharedPreferences.setMockInitialValues({});
      final c = ProviderContainer(overrides: [phoneTimeZoneProvider.overrideWithValue(() async => 'Asia/Karachi')]);
      addTearDown(c.dispose);
      c.read(companionPrefsProvider);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      final p = c.read(companionPrefsProvider);
      expect(p.place.name, 'Karachi');
      expect(p.placeChosen, isFalse);
      expect(p.settings.asr, AsrSchool.hanafi);
    });
  });

  group('screens at 360 x 780', () {
    late Clock? before;
    late DateTime now;
    setUp(() {
      before = debugClockOverride;
      now = DateTime.utc(2027, 1, 12, 19, 30);
      debugSetClock(Clock(() => now));
    });
    tearDown(() => debugSetClock(before));

    Future<ProviderContainer> pump(
      WidgetTester tester,
      Widget screen, {
      Map<String, Object> saved = const {},
      FakeLocation? location,
      PrayerAlertScheduler? scheduler,
      AdhanSoundStore? store,
      Stream<CompassReading?>? compass,
      Companion? companion,
    }) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues(saved);
      late ProviderContainer container;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            myCompanionProvider.overrideWith((ref) async => companion ?? const Companion(sections: {CompanionSection.prayer, CompanionSection.qibla})),
            phoneTimeZoneProvider.overrideWithValue(() async => null),
            locationServiceProvider.overrideWithValue(location ?? FakeLocation(on: false)),
            prayerAlertSchedulerProvider.overrideWithValue(scheduler ?? InAppOnlyAlertScheduler()),
            adhanSoundStoreProvider.overrideWithValue(store ?? FakeStore()),
            adhanPlayerProvider.overrideWithValue(SilentAdhanPlayer()),
            compassHeadingProvider.overrideWith((ref, at) => compass ?? Stream.value(null)),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              container = ProviderScope.containerOf(context);
              return MaterialApp(
                theme: RattilTheme.light(),
                builder: (context, child) => PrayerAlertHost(child: child!),
                home: screen,
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      return container;
    }

    testWidgets('no place yet: London with "Set your location"; a picked city saves and moves the times', (tester) async {
      final c = await pump(tester, const PrayerTimesScreen());
      expect(find.byKey(const ValueKey('next-prayer')), findsOneWidget);
      expect(find.byKey(const ValueKey('next-countdown')), findsOneWidget);
      expect(find.byKey(const ValueKey('next-set-location')), findsOneWidget);
      // 19:30 UTC in London in January: after Isha, so the next is tomorrow's Fajr.
      expect(tester.widget<Text>(find.byKey(const ValueKey('next-prayer'))).data, startsWith('Fajr at'));
      await tester.tap(find.byKey(const ValueKey('next-set-location')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('city-search')), 'lah');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('city-Lahore')));
      await tester.pumpAndSettle();
      final prefs = c.read(companionPrefsProvider);
      expect(prefs.place.name, 'Lahore');
      expect(prefs.placeChosen, isTrue);
      expect(find.byKey(const ValueKey('next-set-location')), findsNothing);
      final lahore = city('Lahore');
      final next = nextPrayer(latitude: lahore.latitude, longitude: lahore.longitude, now: now, settings: lahore.defaultSettings);
      expect(tester.widget<Text>(find.byKey(const ValueKey('next-prayer'))).data, startsWith('${prayerLabel(next.prayer, next.at.toLocal())} at ${hhmm(next.at)}'));
      // Saved on the phone.
      final saved = jsonDecode((await SharedPreferences.getInstance()).getString('companion.place')!) as Map;
      expect(saved['name'], 'Lahore');
      expect(saved['zone'], 'Asia/Karachi');
      expect(tester.takeException(), isNull);
    });

    testWidgets('location off: the message offers the phone\'s location settings', (tester) async {
      final loc = FakeLocation(on: false);
      await pump(tester, const Scaffold(body: SingleChildScrollView(child: PlaceCard()))  , location: loc);
      await tester.tap(find.text('Change'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('place-gps')));
      await tester.pumpAndSettle();
      expect(find.text(locateMessage(LocateFailure.servicesOff).text), findsOneWidget);
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      expect(loc.openedLocation, 1);
    });

    testWidgets('location blocked: the message offers the app settings; allowed: the place is set', (tester) async {
      final loc = FakeLocation(permission: LocationPermission.deniedForever);
      final c = await pump(tester, const Scaffold(body: SingleChildScrollView(child: PlaceCard())), location: loc);
      await tester.tap(find.byKey(const ValueKey('place-auto')));
      await tester.pumpAndSettle();
      expect(find.text(locateMessage(LocateFailure.deniedForever).text), findsOneWidget);
      await tester.tap(find.text('App settings'));
      await tester.pumpAndSettle();
      expect(loc.openedApp, 1);
      expect(c.read(companionPrefsProvider).autoLocate, isFalse);
      // Now allowed, with a fix near Karachi.
      loc
        ..permission = LocationPermission.whileInUse
        ..fix = (latitude: 24.9, longitude: 67.05);
      await tester.tap(find.byKey(const ValueKey('place-auto')));
      await tester.pumpAndSettle();
      expect(c.read(companionPrefsProvider).place.name, 'Near Karachi');
      expect(c.read(companionPrefsProvider).autoLocate, isTrue);
      expect(find.text('Location set: Near Karachi, Pakistan.'), findsOneWidget);
    });

    testWidgets('Alerts and adhan: modes, reminder, a voice that is not uploaded, the test alert', (tester) async {
      final scheduler = InAppOnlyAlertScheduler();
      final store = FakeStore();
      final c = await pump(tester, const AdhanSettingsScreen(), scheduler: scheduler, store: store);
      expect(find.byKey(const ValueKey('alerts-check')), findsOneWidget);
      expect(find.text('In the app only'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('mode-maghrib')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Vibrate only').last);
      await tester.pumpAndSettle();
      expect(c.read(companionPrefsProvider).modeOf(Prayer.maghrib), AdhanMode.vibrate);
      await tester.tap(find.byKey(const ValueKey('pre-maghrib')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('10 minutes before').last);
      await tester.pumpAndSettle();
      expect(c.read(companionPrefsProvider).preAlertOf(Prayer.maghrib), 10);
      // The first alert switched on asked the phone once.
      expect(c.read(companionPrefsProvider).askedForAlerts, isTrue);
      await tester.tap(find.byKey(const ValueKey('play-maghrib')));
      await tester.pumpAndSettle();
      expect(scheduler.last.any((a) => a.pre), isTrue);
      expect(scheduler.last.where((a) => a.prayer == Prayer.maghrib && !a.pre).every((a) => a.mode == AdhanMode.vibrate), isTrue);
      expect(scheduler.last.map((a) => a.prayer).toSet(), {Prayer.maghrib});
      // The adhan is inside the app: picking it needs no download, and a
      // voice not uploaded yet is not listed.
      expect(find.byKey(const ValueKey('download-makkah')), findsNothing);
      await tester.scrollUntilVisible(find.byKey(const ValueKey('voice-chime')), 100, scrollable: find.byType(Scrollable).first);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -200));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('voice-chime')));
      await tester.pumpAndSettle();
      expect(c.read(companionPrefsProvider).muezzin, 'chime');
      await tester.ensureVisible(find.byKey(const ValueKey('voice-azeez')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('voice-azeez')));
      await tester.pumpAndSettle();
      expect(c.read(companionPrefsProvider).muezzin, 'azeez');
      expect(store.asked, isEmpty);
      expect(find.textContaining('In the app'), findsWidgets);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('alerts-test')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('prayer-banner')), findsOneWidget);
      expect(find.textContaining('time to pray'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the alert arrives in the app at prayer time', (tester) async {
      final scheduler = InAppOnlyAlertScheduler();
      final karachi = city('Karachi');
      final day = prayerDay(latitude: karachi.latitude, longitude: karachi.longitude, date: DateTime.utc(2027, 1, 13), settings: karachi.defaultSettings);
      now = day[Prayer.dhuhr].subtract(const Duration(seconds: 5));
      await pump(
        tester,
        const Scaffold(body: Text('elsewhere')),
        scheduler: scheduler,
        saved: {'companion.place': jsonEncode(karachi.toJson()), 'companion.alerts': ['dhuhr']},
      );
      expect(scheduler.last.first.prayer, Prayer.dhuhr);
      expect(find.byKey(const ValueKey('prayer-banner')), findsNothing);
      now = day[Prayer.dhuhr].add(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 6));
      await tester.pump();
      expect(find.text(alertTitle(Prayer.dhuhr, day[Prayer.dhuhr])), findsOneWidget);
      await tester.pump(const Duration(seconds: 1));
      // R6-4: an adhan alert has Stop, which also silences the phone's
      // notification sound.
      await tester.tap(find.text('Stop'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('prayer-banner')), findsNothing);
      expect(scheduler.silenced, [scheduler.last.first.id]);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('prayer times off for this person: every alert is cancelled', (tester) async {
      final scheduler = InAppOnlyAlertScheduler()..last = [for (var i = 0; i < 3; i++) planAlerts(const CompanionPrefs(alerts: fivePrayers, loaded: true), now).first];
      await pump(tester, const Scaffold(body: Text('elsewhere')), scheduler: scheduler, companion: const Companion(sections: {CompanionSection.qibla}));
      expect(scheduler.last, isEmpty);
    });

    testWidgets('Qibla: not aligned, aligned within 5 degrees, calibration and flat warnings', (tester) async {
      final readings = StreamController<CompassReading?>.broadcast();
      addTearDown(readings.close);
      await pump(tester, const QiblaScreen(), compass: readings.stream, saved: {'companion.place': jsonEncode(city('Lahore').toJson())});
      final bearing = qiblaBearing(city('Lahore').latitude, city('Lahore').longitude);
      readings.add(CompassReading(heading: bearing - 8));
      await tester.pump();
      await tester.pump();
      expect(find.text('Turn right 8°'), findsOneWidget);
      readings.add(CompassReading(heading: bearing + 2.5));
      await tester.pump();
      await tester.pump();
      expect(find.text('You are facing the Qibla'), findsOneWidget);
      readings.add(CompassReading(heading: bearing + 4.5));
      await tester.pump();
      await tester.pump();
      expect(find.text('You are facing the Qibla'), findsOneWidget, reason: 'within 5 degrees');
      readings.add(CompassReading(heading: bearing + 5.5));
      await tester.pump();
      await tester.pump();
      expect(find.text('You are facing the Qibla'), findsNothing);
      readings.add(CompassReading(heading: bearing, accuracy: CompassAccuracy.low, tilt: 60, field: 120));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const ValueKey('qibla-calibrate')), findsOneWidget);
      expect(find.text('Calibrate: move your phone in a figure 8'), findsOneWidget);
      expect(find.text('Hold the phone flat, screen up.'), findsOneWidget);
      expect(find.textContaining('Metal or a magnet'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('Qibla with no compass: the static bearing and north on the dial', (tester) async {
      await pump(tester, const QiblaScreen(), saved: {'companion.place': jsonEncode(city('New York').toJson())});
      expect(find.text('No compass'), findsOneWidget);
      expect(find.text('58.5° from true north'), findsOneWidget);
      expect(find.textContaining('No compass on this phone. Face 58°'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('Qibla maths', () {
    test('bearings for six cities, checked against the adhan library', () {
      // Great-circle initial bearing to the Kaaba (21.4225 N, 39.8262 E).
      const expected = {'London': 118.99, 'Lahore': 260.37, 'New York': 58.48, 'Toronto': 54.58, 'Dublin': 114.10, 'Karachi': 267.74};
      for (final e in expected.entries) {
        final c = city(e.key);
        final b = qiblaBearing(c.latitude, c.longitude);
        expect(b, closeTo(e.value, 0.5), reason: e.key);
        expect(b, closeTo(adhan.Qibla(adhan.Coordinates(c.latitude, c.longitude)).direction, 0.05), reason: e.key);
      }
    });

    test('declination from the World Magnetic Model 2025 for mid-2026', () {
      // WMM-2025 (NOAA, public domain) via the geomag package. Expected
      // values as the NOAA calculator gives them for July 2026 (east positive).
      final when = DateTime.utc(2026, 7, 1);
      expect(magneticDeclination(51.5074, -0.1278, when), closeTo(1.2, 0.5)); // London
      expect(magneticDeclination(43.6532, -79.3832, when), closeTo(-10.1, 0.5)); // Toronto
      expect(magneticDeclination(40.7128, -74.0060, when), closeTo(-12.5, 0.5)); // New York
    });

    test('smoothing across the 359 to 0 wrap', () {
      final s = HeadingSmoother();
      s.add(358);
      for (var i = 0; i < 20; i++) {
        s.add(i.isEven ? 359 : 1);
      }
      final v = s.value!;
      expect(v < 2 || v > 358, isTrue, reason: '$v');
      // A real turn is followed, not dragged through 180.
      for (var i = 0; i < 10; i++) {
        s.add(90);
      }
      expect(s.value, closeTo(90, 2));
    });

    test('aligned within 5 degrees, tilt and field checks', () {
      expect(isAligned(turnTo(100, 105)), isTrue);
      expect(isAligned(turnTo(100, 94.9)), isFalse);
      expect(isAligned(turnTo(359, 2)), isTrue);
      expect(isAligned(null), isFalse);
      expect(tiltFromFlat(0, 0, 9.8), closeTo(0, 0.01));
      expect(tiltFromFlat(0, 9.8, 0), closeTo(90, 0.01));
      expect(fieldDisturbed(48), isFalse);
      expect(fieldDisturbed(150), isTrue);
      expect(compassAccuracy([45, 46, 45, 44]), CompassAccuracy.high);
      expect(compassAccuracy([45, 60, 30]), CompassAccuracy.low);
    });
  });
}
