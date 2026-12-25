import 'package:adhan/adhan.dart' as adhan;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/core/clock.dart';
import 'package:rattil/core/theme.dart';
import 'package:rattil/data/companion/companion_prefs.dart';
import 'package:rattil/data/companion/companion_repository.dart';
import 'package:rattil/data/companion/hijri.dart';
import 'package:rattil/data/companion/places.dart';
import 'package:rattil/data/companion/prayer.dart';
import 'package:rattil/data/companion/prayer_alerts.dart';
import 'package:rattil/data/companion/prayer_location.dart';
import 'package:rattil/data/companion/qibla.dart';
import 'package:rattil/data/reader_repository.dart';
import 'package:rattil/features/companion/companion_home_screen.dart';
import 'package:rattil/features/companion/prayer_alert_host.dart';
import 'package:rattil/features/companion/prayer_screen.dart';
import 'package:rattil/features/companion/qibla_screen.dart';
import 'package:rattil/features/reader/adhkar_data.dart';
import 'package:rattil/features/reader/adhkar_screens.dart';
import 'package:rattil/features/companion/quran_extras.dart';
import 'package:rattil/features/reader/quran_data.dart';
import 'package:rattil/features/reader/quran_screens.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:shared_preferences/shared_preferences.dart';

Place city(String name) => cities.firstWhere((c) => c.name == name);

/// The same day worked out directly with the adhan package, to the minute.
Map<Prayer, DateTime> direct(Place p, DateTime date, PrayerSettings s) {
  final params = s.method.method.getParameters()
    ..madhab = s.asr == AsrSchool.hanafi ? adhan.Madhab.hanafi : adhan.Madhab.shafi
    ..highLatitudeRule = s.highLatitude.ruleFor(p.latitude);
  final t = adhan.PrayerTimes.utc(adhan.Coordinates(p.latitude, p.longitude), adhan.DateComponents(date.year, date.month, date.day), params);
  DateTime m(DateTime d) => DateTime.utc(d.toUtc().year, d.toUtc().month, d.toUtc().day, d.toUtc().hour, d.toUtc().minute);
  return {
    Prayer.fajr: m(t.fajr),
    Prayer.sunrise: m(t.sunrise),
    Prayer.dhuhr: m(t.dhuhr),
    Prayer.asr: m(t.asr),
    Prayer.maghrib: m(t.maghrib),
    Prayer.isha: m(t.isha),
  };
}

void main() {
  group('prayer times match the adhan package with each country\'s usual settings', () {
    const places = ['London', 'Manchester', 'Glasgow', 'Dublin', 'New York', 'Chicago', 'Toronto', 'Vancouver', 'Karachi', 'Lahore'];
    final dates = [DateTime(2026, 12, 21), DateTime(2027, 3, 20), DateTime(2027, 6, 21)];
    for (final name in places) {
      test(name, () {
        final p = city(name);
        for (final date in dates) {
          final ours = prayerDay(latitude: p.latitude, longitude: p.longitude, date: date, settings: p.defaultSettings);
          final want = direct(p, date, p.defaultSettings);
          for (final pr in Prayer.values) {
            expect(ours[pr], want[pr], reason: '$name $date ${pr.label}');
          }
          // Always in order through the day.
          for (var i = 1; i < Prayer.values.length; i++) {
            expect(ours[Prayer.values[i]].isAfter(ours[Prayer.values[i - 1]]), isTrue, reason: '$name $date order at ${Prayer.values[i]}');
          }
        }
      });
    }

    test('usual settings: MWL in the UK and Ireland, ISNA in North America, Karachi and Hanafi in Pakistan', () {
      for (final n in ['London', 'Birmingham', 'Dublin', 'Cork']) {
        expect(city(n).defaultSettings.method, PrayerMethod.mwl, reason: n);
        expect(city(n).defaultSettings.asr, AsrSchool.shafi, reason: n);
      }
      for (final n in ['New York', 'Houston', 'Toronto', 'Calgary']) {
        expect(city(n).defaultSettings.method, PrayerMethod.isna, reason: n);
      }
      for (final n in ['Karachi', 'Lahore', 'Islamabad']) {
        expect(city(n).defaultSettings.method, PrayerMethod.karachi, reason: n);
        expect(city(n).defaultSettings.asr, AsrSchool.hanafi, reason: n);
      }
    });

    test('Hanafi Asr is later than the standard Asr', () {
      final p = city('London');
      final d = DateTime(2027, 3, 20);
      final std = prayerDay(latitude: p.latitude, longitude: p.longitude, date: d);
      final han = prayerDay(latitude: p.latitude, longitude: p.longitude, date: d, settings: const PrayerSettings(asr: AsrSchool.hanafi));
      expect(han[Prayer.asr].isAfter(std[Prayer.asr]), isTrue);
      expect(han[Prayer.fajr], std[Prayer.fajr]);
    });

    test('UK summer: every night rule gives Fajr before sunrise and Isha after Maghrib', () {
      for (final n in ['London', 'Glasgow', 'Dublin']) {
        final p = city(n);
        for (final h in HighLatitude.values) {
          final d = prayerDay(
            latitude: p.latitude,
            longitude: p.longitude,
            date: DateTime(2027, 6, 21),
            settings: PrayerSettings(highLatitude: h),
          );
          expect(d[Prayer.fajr].isBefore(d[Prayer.sunrise]), isTrue, reason: '$n $h');
          expect(d[Prayer.isha].isAfter(d[Prayer.maghrib]), isTrue, reason: '$n $h');
        }
        // One-seventh: Isha one-seventh of the night after Maghrib.
        final d = prayerDay(
          latitude: p.latitude,
          longitude: p.longitude,
          date: DateTime(2027, 6, 21),
          settings: const PrayerSettings(highLatitude: HighLatitude.seventhOfNight),
        );
        final next = prayerDay(
          latitude: p.latitude,
          longitude: p.longitude,
          date: DateTime(2027, 6, 22),
          settings: const PrayerSettings(highLatitude: HighLatitude.seventhOfNight),
        );
        final night = next[Prayer.sunrise].difference(d[Prayer.maghrib]).inMinutes;
        expect(d[Prayer.isha].difference(d[Prayer.maghrib]).inMinutes, closeTo(night / 7, 2), reason: n);
      }
    });
  });

  group('countdown, alerts and calendar', () {
    final karachi = city('Karachi');

    test('the ring runs from the last prayer to the next one', () {
      final now = DateTime.utc(2026, 12, 21, 9); // between Dhuhr and Asr in Karachi
      final next = nextPrayer(latitude: karachi.latitude, longitude: karachi.longitude, now: now, settings: karachi.defaultSettings);
      final prev = previousPrayer(latitude: karachi.latitude, longitude: karachi.longitude, now: now, settings: karachi.defaultSettings);
      expect(prev.prayer, Prayer.dhuhr);
      expect(next.prayer, Prayer.asr);
      final f = waitProgress(from: prev.at, to: next.at, now: now);
      expect(f, inExclusiveRange(0, 1));
      // Before Fajr, the last prayer was yesterday's Isha.
      final early = DateTime.utc(2026, 12, 20, 23, 30);
      expect(previousPrayer(latitude: karachi.latitude, longitude: karachi.longitude, now: early).prayer, Prayer.isha);
      expect(waitProgress(from: now, to: now, now: now), 1);
    });

    test('ticking countdown text', () {
      expect(clockCountdown(const Duration(minutes: 34, seconds: 12)), '34:12');
      expect(clockCountdown(const Duration(hours: 2, minutes: 5, seconds: 9)), '2:05:09');
      expect(clockCountdown(const Duration(seconds: 5)), '0:05');
      expect(clockCountdown(const Duration(seconds: -5)), '0:00');
    });

    test('alerts: only the chosen prayers, in order, all after now, for seven days', () {
      final now = DateTime.utc(2026, 12, 21, 9);
      final list = upcomingAlerts(
        latitude: karachi.latitude,
        longitude: karachi.longitude,
        from: now,
        alerts: {Prayer.fajr, Prayer.maghrib},
        settings: karachi.defaultSettings,
      );
      expect(list.every((a) => a.prayer == Prayer.fajr || a.prayer == Prayer.maghrib), isTrue);
      expect(list.every((a) => a.at.isAfter(now)), isTrue);
      for (var i = 1; i < list.length; i++) {
        expect(list[i].at.isAfter(list[i - 1].at), isTrue);
      }
      expect(list.length, inInclusiveRange(12, 14));
      expect(upcomingAlerts(latitude: 0, longitude: 0, from: now, alerts: const {}), isEmpty);
    });

    test('Jumu\'ah on Fridays', () {
      expect(isJumuah(DateTime(2027, 1, 1)), isTrue);
      expect(prayerLabel(Prayer.dhuhr, DateTime(2027, 1, 1)), "Jumu'ah");
      expect(prayerLabel(Prayer.dhuhr, DateTime(2027, 1, 2)), 'Dhuhr');
      expect(prayerLabel(Prayer.asr, DateTime(2027, 1, 1)), 'Asr');
    });

    test('Ramadan: this year\'s until it ends, then next year\'s', () {
      final r = ramadanFor(DateTime(2026, 12, 22));
      expect(r.year, 1448);
      expect(r.days.length, inInclusiveRange(29, 30));
      expect(toHijri(r.days.first), const HijriDate(1448, 9, 1));
      expect(r.days.first.year, 2027);
      expect(r.days.first.month, 2);
      // During Ramadan it is still this year's.
      expect(ramadanFor(r.days[10]).year, 1448);
      // After Eid: next year's.
      expect(ramadanFor(DateTime(2027, 3, 28)).year, 1449);
    });

    test('a GPS position takes the nearest city\'s name and country', () {
      final near = placeFromGps(51.52, -0.10);
      expect(near.name, 'Near London');
      expect(near.country, 'GB');
      expect(near.defaultSettings.method, PrayerMethod.mwl);
      expect(placeFromGps(43.70, -79.40).defaultSettings.method, PrayerMethod.isna);
      final far = placeFromGps(40.0, -40.0);
      expect(far.name, 'My location');
      expect(far.country, '');
      expect(countryName('IE'), 'Ireland');
    });
  });

  group('Qibla', () {
    test('known bearings from the listed cities', () {
      const want = {'London': 119.0, 'New York': 58.5, 'Toronto': 54.6, 'Karachi': 267.7, 'Dublin': 114.1, 'Chicago': 48.8};
      for (final e in want.entries) {
        expect(qiblaBearing(city(e.key).latitude, city(e.key).longitude), closeTo(e.value, 1), reason: e.key);
      }
      // From Makkah itself the Kaaba is a few kilometres away.
      expect(distanceToKaabaKm(city('Makkah').latitude, city('Makkah').longitude), lessThan(10));
    });
  });

  group('settings stay on the phone', () {
    test('place, alerts, Auto and method survive a restart; the usual settings come back', () async {
      SharedPreferences.setMockInitialValues({});
      final a = ProviderContainer();
      addTearDown(a.dispose);
      a.read(companionPrefsProvider);
      await Future<void>.delayed(Duration.zero);
      final ctrl = a.read(companionPrefsProvider.notifier);
      // B-253: every prayer's alert starts off until the person chooses.
      expect(a.read(companionPrefsProvider).alerts, isEmpty);
      for (final p in fivePrayers) {
        await ctrl.setAlert(p, true);
      }
      await ctrl.setPlace(city('Toronto'));
      await ctrl.setAlert(Prayer.isha, false);
      await ctrl.setAlert(Prayer.sunrise, true); // sunrise has no alert
      await ctrl.setAutoLocate(true);
      await ctrl.setPrayer(const PrayerSettings(method: PrayerMethod.moonsighting));

      final b = ProviderContainer();
      addTearDown(b.dispose);
      b.read(companionPrefsProvider);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      final p = b.read(companionPrefsProvider);
      expect(p.loaded, isTrue);
      expect(p.place.name, 'Toronto');
      expect(p.alerts, {Prayer.fajr, Prayer.dhuhr, Prayer.asr, Prayer.maghrib});
      expect(p.autoLocate, isTrue);
      expect(p.settings.method, PrayerMethod.moonsighting);
      await b.read(companionPrefsProvider.notifier).useUsualSettings();
      expect(b.read(companionPrefsProvider).settings.method, PrayerMethod.isna);
      expect(b.read(companionPrefsProvider).alerts.contains(Prayer.isha), isFalse);
    });

    test('Auto follows the phone, and keeps the place when there is no location', () async {
      SharedPreferences.setMockInitialValues({});
      final c = ProviderContainer();
      addTearDown(c.dispose);
      c.read(companionPrefsProvider);
      await Future<void>.delayed(Duration.zero);
      final ctrl = c.read(companionPrefsProvider.notifier);
      expect((await ctrl.followPhone(() async => const LocateResult.failed(LocateFailure.denied))).place, isNull);
      expect(c.read(companionPrefsProvider).place.name, 'London');
      expect((await ctrl.followPhone(() async => LocateResult.found(placeFromGps(24.86, 67.0)))).place, isNotNull);
      expect(c.read(companionPrefsProvider).place.name, 'Near Karachi');
      expect(c.read(companionPrefsProvider).settings.asr, AsrSchool.hanafi);
    });
  });

  group('adhkar counters', () {
    Dhikr dhikr(int count) => Dhikr(
      order: count,
      arabic: '',
      transliteration: '',
      translation: '',
      count: count,
      countLabel: '',
      source: '',
      virtue: '',
      type: 0,
    );
    final morning = AdhkarCategory(id: 'morning', title: 'Morning', subtitle: '', items: [dhikr(1), dhikr(3)]);

    test('count to each target, keep today\'s counts, start again', () async {
      final before = debugClockOverride;
      var now = DateTime(2027, 1, 1, 7);
      debugSetClock(Clock(() => now));
      addTearDown(() => debugSetClock(before));
      SharedPreferences.setMockInitialValues({});
      final a = ProviderContainer();
      addTearDown(a.dispose);
      final ctrl = a.read(adhkarProgressProvider.notifier);
      for (var i = 0; i < 5; i++) {
        await ctrl.tap('morning', 1, 3);
      }
      expect(a.read(adhkarProgressProvider).of('morning', 1), 3, reason: 'stops at the target');
      expect(a.read(adhkarProgressProvider).doneIn(morning), 1);
      await ctrl.tap('morning', 0, 1);
      expect(a.read(adhkarProgressProvider).doneIn(morning), 2);

      // The same day, after a restart.
      final b = ProviderContainer();
      addTearDown(b.dispose);
      b.read(adhkarProgressProvider);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(b.read(adhkarProgressProvider).doneIn(morning), 2);
      await b.read(adhkarProgressProvider.notifier).resetOne('morning', 0);
      expect(b.read(adhkarProgressProvider).doneIn(morning), 1);
      await b.read(adhkarProgressProvider.notifier).resetCategory('morning');
      expect(b.read(adhkarProgressProvider).doneIn(morning), 0);

      // A new day starts afresh.
      await b.read(adhkarProgressProvider.notifier).tap('morning', 1, 3);
      now = DateTime(2027, 1, 2, 7);
      final c = ProviderContainer();
      addTearDown(c.dispose);
      c.read(adhkarProgressProvider);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(c.read(adhkarProgressProvider).of('morning', 1), 0);
    });
  });

  group('Basmala header (display only, off by default)', () {
    test('splits ayah 1 into the file\'s own Basmala and the rest, nothing changed', () async {
      final quran = await QuranText.load(rootBundle);
      expect(splitBasmala(quran, 1), isNull, reason: 'in Al-Fatiha the Basmala is ayah 1');
      expect(splitBasmala(quran, 9), isNull, reason: 'At-Tawbah has none');
      var split = 0;
      for (var s = 2; s <= 114; s++) {
        final r = splitBasmala(quran, s);
        if (s == 9) continue;
        expect(r, isNotNull, reason: 'surah $s');
        expect('${r!.basmala} ${r.rest}', quran.ayah(s, 1).text, reason: 'surah $s: the two parts are the ayah exactly');
        expect(r.rest, isNotEmpty);
        split++;
      }
      expect(split, 112);
    });
  });

  group('screens at 360 x 780', () {
    late Clock? before;
    late DateTime now;
    late InAppOnlyAlertScheduler scheduler;

    setUp(() {
      before = debugClockOverride;
      // Friday 1 January 2027, midday UTC (Friday in every time zone near UTC).
      now = DateTime.utc(2027, 1, 1, 12);
      debugSetClock(Clock(() => now));
      scheduler = InAppOnlyAlertScheduler();
    });
    tearDown(() => debugSetClock(before));

    Future<void> pump(WidgetTester tester, Widget screen, {Place? place}) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({
        if (place != null) 'companion.place': '{"name":"${place.name}","country":"${place.country}","lat":${place.latitude},"lng":${place.longitude}}',
        // A person who switched on all five alerts.
        'companion.alerts': [for (final p in fivePrayers) p.name],
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            myCompanionProvider.overrideWith((ref) async => const Companion(sections: {CompanionSection.prayer, CompanionSection.qibla})),
            prayerAlertSchedulerProvider.overrideWithValue(scheduler),
            compassHeadingProvider.overrideWith((ref, at) => Stream.value(null)),
            locateProvider.overrideWithValue(() async => const LocateResult.failed(LocateFailure.unavailable)),
          ],
          child: MaterialApp(
            theme: RattilTheme.light(),
            builder: (context, child) => PrayerAlertHost(child: child!),
            home: screen,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('prayer times: ring, alerts, Jumu\'ah, week and Ramadan views', (tester) async {
      await pump(tester, const PrayerTimesScreen());
      expect(find.byKey(const ValueKey('next-prayer-card')), findsOneWidget);
      expect(find.byKey(const ValueKey('next-countdown')), findsOneWidget);
      // The alert list was handed to the scheduler: five a day for a week.
      expect(scheduler.last.length, inInclusiveRange(30, 35));

      // Friday: Dhuhr is Jumu'ah, with a note.
      await tester.scrollUntilVisible(find.byKey(const ValueKey('jumuah-note')), 100, scrollable: find.byType(Scrollable).first);
      expect(find.descendant(of: find.byKey(const ValueKey('prayer-dhuhr')), matching: find.text("Jumu'ah")), findsOneWidget);

      // Turn Asr's alert off.
      final asr = find.descendant(of: find.byKey(const ValueKey('prayer-asr')), matching: find.byType(Switch));
      await tester.ensureVisible(asr);
      await tester.pumpAndSettle();
      await tester.tap(asr);
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(tester.element(find.byType(PrayerTimesScreen)));
      expect(container.read(companionPrefsProvider).alerts.contains(Prayer.asr), isFalse);
      expect(scheduler.last.any((a) => a.prayer == Prayer.asr), isFalse);
      // Sunrise has no alert switch.
      expect(find.descendant(of: find.byKey(const ValueKey('prayer-sunrise')), matching: find.byType(Switch)), findsNothing);

      // Night rule (London is far enough north).
      await tester.scrollUntilVisible(find.byKey(const ValueKey('night-middleOfNight')), 100, scrollable: find.byType(Scrollable).first);
      await tester.tap(find.byKey(const ValueKey('night-middleOfNight')));
      await tester.pumpAndSettle();
      expect(container.read(companionPrefsProvider).settings.highLatitude, HighLatitude.middleOfNight);

      // Week view.
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('view-week')));
      await tester.pumpAndSettle();
      for (var i = 0; i < 7; i++) {
        expect(find.byKey(ValueKey('week-$i')), findsOneWidget);
      }
      expect(find.text("* Friday: Jumu'ah is at Dhuhr time."), findsOneWidget);

      // Ramadan 1448: about seven weeks away.
      await tester.tap(find.byKey(const ValueKey('view-ramadan')));
      await tester.pumpAndSettle();
      expect(find.text('Ramadan 1448 AH'), findsOneWidget);
      expect(find.byKey(const ValueKey('ramadan-1')), findsOneWidget);
      expect(find.text('Suhoor ends'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a prayer with its alert on is announced as it begins', (tester) async {
      final london = city('London');
      final day = prayerDay(latitude: london.latitude, longitude: london.longitude, date: DateTime(2027, 1, 1), settings: london.defaultSettings);
      now = day[Prayer.maghrib].subtract(const Duration(seconds: 2));
      await pump(tester, const PrayerTimesScreen());
      expect(find.byKey(const ValueKey('prayer-banner')), findsNothing);
      now = day[Prayer.maghrib].add(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
      // The app-wide banner (PrayerAlertHost), as the phone notification reads.
      expect(find.text(alertTitle(Prayer.maghrib, day[Prayer.maghrib])), findsOneWidget);
      // The next prayer is now Isha.
      expect(find.text('Isha at ${hhmm(day[Prayer.isha])}'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('Pakistan: Karachi method and Hanafi Asr on the place card, no night rule', (tester) async {
      await pump(tester, const PrayerTimesScreen(), place: city('Karachi'));
      await tester.scrollUntilVisible(find.byKey(const ValueKey('place-card')), 100, scrollable: find.byType(Scrollable).first);
      expect(find.text('Karachi method · Hanafi Asr'), findsOneWidget);
      expect(find.text(', Pakistan'), findsOneWidget);
      expect(find.byKey(const ValueKey('night-rule')), findsNothing);
    });

    testWidgets('Auto with no location permission keeps the place and says why', (tester) async {
      await pump(tester, const PrayerTimesScreen());
      await tester.scrollUntilVisible(find.byKey(const ValueKey('place-auto')), 100, scrollable: find.byType(Scrollable).first);
      await tester.ensureVisible(find.byKey(const ValueKey('place-card')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('place-auto')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Could not get your location'), findsOneWidget);
      final container = ProviderScope.containerOf(tester.element(find.byType(PrayerTimesScreen)));
      expect(container.read(companionPrefsProvider).autoLocate, isFalse);
      expect(container.read(companionPrefsProvider).place.name, 'London');
    });

    testWidgets('the hub: today with the next prayer, continue reading, every section', (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            myCompanionProvider.overrideWith(
              (ref) async => const Companion(
                sections: {CompanionSection.prayer, CompanionSection.qibla, CompanionSection.hijri},
                readSide: ReadSide.demoDefault,
              ),
            ),
            readingPlaceProvider.overrideWith((ref) async => const AyahRef(2, 255)),
          ],
          child: MaterialApp(theme: RattilTheme.light(), home: const Scaffold(body: CompanionHub())),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('today-hijri')), findsOneWidget);
      // Friday at 12:00 UTC, before London's Dhuhr (about 12:08): next is Jumu'ah.
      expect(find.textContaining("Jumu'ah at"), findsOneWidget);
      expect(find.byKey(const ValueKey('hub-continue-reading')), findsOneWidget);
      expect(find.text('Al-Baqara 2:255'), findsOneWidget);
      for (final s in ['Quran', 'Prayer times', 'Qibla', 'Adhkar', 'Tasbeeh']) {
        await tester.scrollUntilVisible(find.byKey(ValueKey('companion-$s')), 100, scrollable: find.byType(Scrollable).first);
      }
      expect(find.byKey(const ValueKey('companion-Zakat')), findsNothing);
      // The today card opens prayer times.
      await tester.scrollUntilVisible(find.byKey(const ValueKey('today-next-prayer')), -100, scrollable: find.byType(Scrollable).first);
      await tester.tap(find.byKey(const ValueKey('today-next-prayer')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('next-prayer-card')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    Future<ProviderContainer> pumpReader(WidgetTester tester, Widget screen) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      late ProviderContainer container;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [readSideProvider.overrideWith((ref) async => ReadSide.demoDefault)],
          child: Consumer(
            builder: (context, ref, _) {
              container = ProviderScope.containerOf(context);
              return MaterialApp(theme: RattilTheme.light(), home: screen);
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      return container;
    }

    testWidgets('Quran search runs as you type', (tester) async {
      await pumpReader(tester, const QuranSearchScreen());
      expect(find.byKey(const ValueKey('search-hint')), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('quran-search')), '2:255');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('result-2-255')), findsOneWidget);
      await tester.tap(find.byTooltip('Clear'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('result-2-255')), findsNothing);
    });

    testWidgets('Go to page: the number starts selected, and only 1 to 604 is accepted', (tester) async {
      await pumpReader(tester, const QuranPagesScreen());
      await tester.tap(find.byTooltip('Go to page'));
      await tester.pumpAndSettle();
      final field = tester.widget<TextField>(find.byKey(const ValueKey('goto-page')));
      expect(field.controller!.selection, const TextSelection(baseOffset: 0, extentOffset: 1));
      await tester.enterText(find.byKey(const ValueKey('goto-page')), '1604');
      await tester.tap(find.text('Go'));
      await tester.pumpAndSettle();
      expect(find.text('Pages go from 1 to 604.'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('goto-page')), '604');
      await tester.tap(find.text('Go'));
      await tester.pumpAndSettle();
      expect(find.text('Page 604'), findsOneWidget);
    });

    testWidgets('the reading place follows scrolling and is kept on leaving', (tester) async {
      final container = await pumpReader(
        tester,
        Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(onPressed: () => openSurah(context, 2), child: const Text('Open')),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(await container.read(readerRepositoryProvider).place(), const AyahRef(2, 1));
      // The Basmala option is off: ayah 2:1 shows as in the file.
      expect(find.byKey(const ValueKey('basmala-header')), findsNothing);
      // Arabic lines have room for their marks, so ayahs are taller: scroll twice.
      for (var i = 0; i < 2; i++) {
        await tester.drag(find.byType(ListView), const Offset(0, -900));
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pumpAndSettle();
      }
      final after = await container.read(readerRepositoryProvider).place();
      expect(after!.surah, 2);
      expect(after.ayah, greaterThan(2));
      await tester.drag(find.byType(ListView), const Offset(0, -900));
      await tester.pump(const Duration(milliseconds: 50));
      // Leave before the scroll settles: the place is still saved.
      Navigator.of(tester.element(find.byType(ListView))).pop();
      await tester.pumpAndSettle();
      final left = await container.read(readerRepositoryProvider).place();
      expect(left!.ayah, greaterThanOrEqualTo(after.ayah));
    });

    testWidgets('with the Basmala option on, it shows above ayah 1, which shows the rest', (tester) async {
      final container = await pumpReader(tester, const SurahReaderScreen(surah: 2));
      await container.read(basmalaHeaderProvider.notifier).set(true);
      await tester.pumpAndSettle();
      final quran = await container.read(quranProvider.future);
      final split = splitBasmala(quran, 2)!;
      expect(find.text(split.basmala), findsOneWidget);
      expect(find.text('${split.rest} \u06DD${arabicNumber(1)}'), findsOneWidget);
    });

    testWidgets('Qibla without a compass: static bearing, guidance, no overflow', (tester) async {
      await pump(tester, const QiblaScreen(), place: city('New York'));
      expect(find.text('58.5° from true north'), findsOneWidget);
      expect(find.byKey(const ValueKey('qibla-status')), findsOneWidget);
      expect(find.text('No compass'), findsOneWidget);
      expect(find.textContaining('No compass on this phone. Face 58°'), findsOneWidget);
      await tester.scrollUntilVisible(find.byKey(const ValueKey('qibla-help')), 100, scrollable: find.byType(Scrollable).first);
      expect(find.text('Finding the Qibla without a compass'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('Qibla with a compass: turn left or right, then facing', (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      double heading = 100;
      late ProviderContainer container;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            myCompanionProvider.overrideWith((ref) async => Companion.off),
            compassHeadingProvider.overrideWith((ref, at) => Stream.value(CompassReading(heading: heading))),
            locateProvider.overrideWithValue(() async => const LocateResult.failed(LocateFailure.unavailable)),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              container = ProviderScope.containerOf(context);
              return MaterialApp(theme: RattilTheme.light(), home: const QiblaScreen());
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Turn right 19°'), findsOneWidget); // London: 119 - 100
      expect(find.text('Compass on'), findsOneWidget);
      heading = 120;
      container.invalidate(compassHeadingProvider);
      await tester.pumpAndSettle();
      expect(find.text('You are facing the Qibla'), findsOneWidget);
      expect(find.text('For a steady reading'), findsOneWidget);
    });
  });
}
