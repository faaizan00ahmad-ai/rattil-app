// R6-4: prayer times from aladhan.com, kept on the phone, with the phone's
// own calculation when offline. The network is never used: a fake HTTP
// client answers with sample JSON written for these tests
// (test/fixtures/aladhan/). The clock is set by each test.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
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
import 'package:rattil/data/companion/prayer_online.dart';
import 'package:rattil/data/companion/qibla.dart';
import 'package:rattil/features/companion/place_picker.dart';
import 'package:rattil/features/companion/prayer_alert_host.dart';
import 'package:rattil/features/companion/prayer_screen.dart';
import 'package:rattil/features/companion/qibla_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

final calendar = File('test/fixtures/aladhan/calendar_karachi_2027_01.json').readAsStringSync();
final okara = File('test/fixtures/aladhan/address_okara.json').readAsStringSync();

Place city(String name) => cities.firstWhere((c) => c.name == name);

/// Answers January 2027 for Karachi; anything else is "not found".
class FakeAladhan {
  final asked = <Uri>[];
  bool offline = false;

  MockClient get client => MockClient((req) async {
        asked.add(req.url);
        if (offline) throw const SocketException('offline');
        if (req.url.path == '/v1/calendar/2027/1') return http.Response(calendar, 200, headers: {'content-type': 'application/json'});
        if (req.url.path.startsWith('/v1/timingsByAddress/')) {
          return req.url.queryParameters['address']!.toLowerCase() == 'okara' ? http.Response(okara, 200) : http.Response('{"code":400}', 400);
        }
        return http.Response('{"code":404,"data":"Not found"}', 404);
      });
}

DateTime at(int day, String hm) {
  final p = hm.split(':');
  return DateTime.utc(2027, 1, day, int.parse(p[0]) - 5, int.parse(p[1]));
}

void main() {
  final before = debugClockOverride;
  setUp(() {
    // Noon in Karachi, 12 January 2027.
    debugSetClock(Clock.fixed(DateTime.utc(2027, 1, 12, 7)));
    OnlineTimings.instance.clear();
  });
  tearDown(() {
    debugSetClock(before);
    OnlineTimings.instance.clear();
  });

  group('the request', () {
    test('only rounded coordinates and the settings are sent', () {
      final k = city('Karachi');
      final u = calendarUri(latitude: k.latitude, longitude: k.longitude, settings: k.defaultSettings, year: 2027, month: 1);
      expect(u.host, 'api.aladhan.com');
      expect(u.path, '/v1/calendar/2027/1');
      expect(u.queryParameters, {
        'latitude': '24.86',
        'longitude': '67.00',
        'method': '1',
        'school': '1',
        'latitudeAdjustmentMethod': '1',
        'iso8601': 'true',
      });
    });

    test('each method, Asr school and night rule has its aladhan number', () {
      expect({for (final m in PrayerMethod.values) m: aladhanMethod(m)}, {
        PrayerMethod.karachi: 1,
        PrayerMethod.mwl: 3,
        PrayerMethod.isna: 2,
        PrayerMethod.ummAlQura: 4,
        PrayerMethod.moonsighting: 15,
        PrayerMethod.egyptian: 5,
      });
      expect(aladhanSchool(AsrSchool.hanafi), 1);
      expect(aladhanSchool(AsrSchool.shafi), 0);
      // Automatic: middle of the night in Karachi, one-seventh in Edinburgh.
      expect(aladhanHighLatitude(HighLatitude.automatic, 24.86), 1);
      expect(aladhanHighLatitude(HighLatitude.automatic, 55.95), 2);
      expect(aladhanHighLatitude(HighLatitude.twilightAngle, 55.95), 3);
    });

    test('a typed city sends only its name', () {
      final u = addressUri('Okara', DateTime.utc(2027, 1, 12));
      expect(u.path, '/v1/timingsByAddress/12-01-2027');
      expect(u.queryParameters, {'address': 'Okara', 'iso8601': 'true'});
    });
  });

  group('the answer', () {
    test('a month of times, in UTC; a day with a broken time is left out', () {
      final m = parseCalendar(calendar, year: 2027, month: 1);
      expect(m.methodName, 'University of Islamic Sciences, Karachi');
      expect(m.days.keys, [11, 12, 13]);
      final d = m.days[12]!;
      expect(d[Prayer.fajr], at(12, '05:59'));
      expect(d[Prayer.sunrise], at(12, '07:19'));
      expect(d[Prayer.dhuhr], at(12, '12:39'));
      expect(d[Prayer.asr], at(12, '16:03'));
      expect(d[Prayer.maghrib], at(12, '18:00'));
      expect(d[Prayer.isha], at(12, '19:20'));
      expect(d[Prayer.fajr].isUtc, isTrue);
    });

    test('not a calendar, or another month: refused', () {
      expect(() => parseCalendar('{"code":404,"data":"x"}', year: 2027, month: 1), throwsFormatException);
      expect(() => parseCalendar(calendar, year: 2027, month: 2), throwsFormatException);
      expect(() => parseCalendar('nonsense', year: 2027, month: 1), throwsFormatException);
    });

    test('kept as JSON and read back the same', () {
      final m = parseCalendar(calendar, year: 2027, month: 1);
      final back = OnlineMonth.fromJson(jsonDecode(jsonEncode(m.toJson())))!;
      expect(back.methodName, m.methodName);
      for (final p in Prayer.values) {
        expect(back.days[13]![p], m.days[13]![p]);
      }
    });

    test('a typed address gives its place and time zone', () async {
      final fake = FakeAladhan();
      final p = await AladhanClient(fake.client).findPlace('okara', DateTime.utc(2027, 1, 12));
      expect(p!.name, 'Okara');
      expect(p.latitude, 30.8138);
      expect(p.country, 'PK');
      expect(p.zone, 'Asia/Karachi');
      expect(p.defaultSettings.method, PrayerMethod.karachi);
      expect(await AladhanClient(fake.client).findPlace('nowhere', DateTime.utc(2027, 1, 12)), isNull);
    });
  });

  group('kept on the phone, with the phone as the fallback', () {
    final karachi = city('Karachi');

    ProviderContainer container(FakeAladhan fake, {Map<String, Object> saved = const {}}) {
      SharedPreferences.setMockInitialValues({'companion.place': jsonEncode(karachi.toJson()), ...saved});
      final c = ProviderContainer(overrides: [aladhanHttpProvider.overrideWithValue(fake.client)]);
      addTearDown(c.dispose);
      return c;
    }

    Future<void> synced(ProviderContainer c) async {
      c.listen(prayerTimesSyncProvider, (_, _) {});
      for (var i = 0; i < 20 && !c.read(companionPrefsProvider).loaded; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      await c.read(prayerTimesSyncProvider.notifier).sync();
    }

    test('fetches this month and next, then the app uses those times', () async {
      final fake = FakeAladhan();
      final c = container(fake);
      await synced(c);
      expect(fake.asked.map((u) => u.path), containsAll(['/v1/calendar/2027/1', '/v1/calendar/2027/2']));
      final s = c.read(prayerTimesSyncProvider);
      expect(s, isA<FromAladhan>());
      expect(sourceLabel(s, karachi.defaultSettings), 'From aladhan.com · University of Islamic Sciences, Karachi');
      final day = prayerDay(latitude: karachi.latitude, longitude: karachi.longitude, date: DateTime(2027, 1, 12), settings: karachi.defaultSettings);
      expect(day[Prayer.fajr], at(12, '05:59'));
      // Another day of the month that came without a time: the phone's.
      final phone = prayerDayOnPhone(latitude: karachi.latitude, longitude: karachi.longitude, date: DateTime(2027, 1, 20), settings: karachi.defaultSettings);
      expect(prayerDay(latitude: karachi.latitude, longitude: karachi.longitude, date: DateTime(2027, 1, 20), settings: karachi.defaultSettings)[Prayer.fajr], phone[Prayer.fajr]);
      // The next prayer and the alerts follow the online times.
      final next = nextPrayer(latitude: karachi.latitude, longitude: karachi.longitude, now: DateTime.utc(2027, 1, 12, 7), settings: karachi.defaultSettings);
      expect(next.at, at(12, '12:39'));
    });

    test('offline next time: the kept month still answers, nothing is asked again', () async {
      final first = FakeAladhan();
      final c1 = container(first);
      await synced(c1);
      final kept = (await SharedPreferences.getInstance()).getString('prayer_online.v1');
      expect(kept, isNotNull);
      OnlineTimings.instance.clear();
      final offline = FakeAladhan()..offline = true;
      final c2 = container(offline, saved: {'prayer_online.v1': kept!});
      await synced(c2);
      expect(offline.asked.map((u) => u.path), isNot(contains('/v1/calendar/2027/1')));
      expect(c2.read(prayerTimesSyncProvider), isA<FromAladhan>());
      expect(prayerDay(latitude: karachi.latitude, longitude: karachi.longitude, date: DateTime(2027, 1, 12), settings: karachi.defaultSettings)[Prayer.isha], at(12, '19:20'));
    });

    test('offline with nothing kept: worked out on this phone', () async {
      final fake = FakeAladhan()..offline = true;
      final c = container(fake);
      await synced(c);
      expect(c.read(prayerTimesSyncProvider), isA<OnThisPhone>());
      expect(sourceLabel(c.read(prayerTimesSyncProvider), karachi.defaultSettings), 'Worked out on this phone');
      final phone = prayerDayOnPhone(latitude: karachi.latitude, longitude: karachi.longitude, date: DateTime(2027, 1, 12), settings: karachi.defaultSettings);
      expect(prayerDay(latitude: karachi.latitude, longitude: karachi.longitude, date: DateTime(2027, 1, 12), settings: karachi.defaultSettings)[Prayer.fajr], phone[Prayer.fajr]);
    });

    test('"Use online timings" off: nothing is sent, and kept times are not used', () async {
      final fake = FakeAladhan();
      final c = container(fake, saved: {'companion.onlineTimes': false});
      await synced(c);
      expect(fake.asked, isEmpty);
      expect(c.read(prayerTimesSyncProvider), isA<OnThisPhone>());
      // Kept from before: switched off, the phone's times are used.
      OnlineTimings.instance.put(timingsKey(karachi.latitude, karachi.longitude, karachi.defaultSettings), '2027-01', parseCalendar(calendar, year: 2027, month: 1));
      OnlineTimings.instance.enabled = false;
      final phone = prayerDayOnPhone(latitude: karachi.latitude, longitude: karachi.longitude, date: DateTime(2027, 1, 12), settings: karachi.defaultSettings);
      expect(prayerDay(latitude: karachi.latitude, longitude: karachi.longitude, date: DateTime(2027, 1, 12), settings: karachi.defaultSettings)[Prayer.fajr], phone[Prayer.fajr]);
    });

    test('another method or Asr: a different month is asked for, not the kept one', () async {
      final fake = FakeAladhan();
      final c = container(fake);
      await synced(c);
      await c.read(companionPrefsProvider.notifier).setPrayer(karachi.defaultSettings.copyWith(asr: AsrSchool.shafi));
      await c.read(prayerTimesSyncProvider.notifier).sync(force: true);
      expect(fake.asked.last.queryParameters['school'], '0');
      final shafi = karachi.defaultSettings.copyWith(asr: AsrSchool.shafi);
      expect(OnlineTimings.instance.lookup(karachi.latitude, karachi.longitude, DateTime(2027, 1, 12), shafi), isNotNull);
    });
  });

  group('screens', () {
    Future<ProviderContainer> pump(WidgetTester t, Widget screen, {required FakeAladhan fake, Size size = const Size(360, 780), double text = 1, Stream<CompassReading?>? compass}) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = text;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      SharedPreferences.setMockInitialValues({'companion.place': jsonEncode(city('Karachi').toJson())});
      late ProviderContainer c;
      await t.pumpWidget(ProviderScope(
        overrides: [
          aladhanHttpProvider.overrideWithValue(fake.client),
          myCompanionProvider.overrideWith((ref) async => const Companion(sections: {CompanionSection.prayer, CompanionSection.qibla})),
          phoneTimeZoneProvider.overrideWithValue(() async => null),
          prayerAlertSchedulerProvider.overrideWithValue(InAppOnlyAlertScheduler()),
          adhanPlayerProvider.overrideWithValue(SilentAdhanPlayer()),
          compassHeadingProvider.overrideWith((ref, at) => compass ?? Stream.value(null)),
        ],
        child: Consumer(builder: (context, ref, _) {
          c = ProviderScope.containerOf(context);
          return MaterialApp(theme: RattilTheme.light(), builder: (context, child) => PrayerAlertHost(child: child!), home: screen);
        }),
      ));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await t.pump();
      await t.runAsync(() => c.read(prayerTimesSyncProvider.notifier).sync());
      await t.pump();
      return c;
    }

    for (final (size, scale) in [(const Size(360, 780), 1.0), (const Size(320, 640), 1.3)]) {
      testWidgets('the source line, and the "Use online timings" switch (${size.width.toInt()} x ${size.height.toInt()}, ${scale}x)', (t) async {
        final fake = FakeAladhan();
        final c = await pump(t, const PrayerTimesScreen(), fake: fake, size: size, text: scale);
        expect(find.text('From aladhan.com · University of Islamic Sciences, Karachi'), findsOneWidget);
        expect(t.widget<Text>(find.byKey(const ValueKey('prayer-source'))).data, contains('aladhan.com'));
        await t.tap(find.byTooltip('How times are worked out'));
        await t.pumpAndSettle();
        await t.scrollUntilVisible(find.byKey(const ValueKey('settings-online')), 100, scrollable: find.byType(Scrollable).last);
        expect(find.textContaining('Only the city, or your position rounded to about 1 km, is sent.'), findsOneWidget);
        await t.tap(find.byKey(const ValueKey('settings-online')));
        await t.pump();
        await t.runAsync(() => c.read(prayerTimesSyncProvider.notifier).sync());
        await t.pumpAndSettle();
        expect(c.read(companionPrefsProvider).onlineTimes, isFalse);
        expect(c.read(prayerTimesSyncProvider), isA<OnThisPhone>());
        await t.tapAt(const Offset(10, 10));
        await t.pumpAndSettle();
        expect(find.text('Worked out on this phone'), findsOneWidget);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
      });
    }

    testWidgets('a town not in the list is found online; the search stays above the keyboard', (t) async {
      final fake = FakeAladhan();
      final c = await pump(t, const Scaffold(body: SingleChildScrollView(child: PlaceCard())), fake: fake);
      t.view.viewInsets = const FakeViewPadding(bottom: 320);
      await t.tap(find.text('Change'));
      await t.pumpAndSettle();
      final box = t.getRect(find.byKey(const ValueKey('city-search')));
      expect(box.top, greaterThanOrEqualTo(0));
      expect(box.bottom, lessThanOrEqualTo(780 - 320));
      await t.enterText(find.byKey(const ValueKey('city-search')), 'okara');
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('city-online')), findsOneWidget);
      await t.runAsync(() async {
        await t.tap(find.byKey(const ValueKey('city-online')));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await t.pumpAndSettle();
      final place = c.read(companionPrefsProvider).place;
      expect(place.name, 'Okara');
      expect(place.country, 'PK');
      expect(fake.asked.any((u) => u.path.startsWith('/v1/timingsByAddress/') && u.queryParameters['address'] == 'okara'), isTrue);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('the Qibla works from a chosen city, and says when the compass is starting', (t) async {
      final fake = FakeAladhan();
      final pending = StreamController<CompassReading?>.broadcast();
      addTearDown(pending.close);
      final c = await pump(t, const QiblaScreen(), fake: fake, compass: pending.stream);
      expect(find.text('Starting…'), findsOneWidget);
      expect(find.textContaining('Starting the compass'), findsOneWidget);
      await c.read(companionPrefsProvider.notifier).setPlace(city('Sialkot'));
      await t.pump();
      final b = qiblaBearing(city('Sialkot').latitude, city('Sialkot').longitude);
      expect(find.text('${b.toStringAsFixed(1)}° from true north'), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    });
  });

  test('more towns to choose from, each with its country and time zone', () {
    for (final name in ['Sialkot', 'Gujranwala', 'Hyderabad (Sindh)', 'Bradford', 'Blackburn', 'Brampton', 'Doha']) {
      final p = city(name);
      expect(countryName(p.country), isNotEmpty, reason: name);
      expect(p.zone, isNotEmpty, reason: name);
    }
    expect({for (final c in cities) c.name}.length, cities.length, reason: 'names are unique (they are keys)');
    expect(searchCities('lah').map((c) => c.name), ['Lahore']);
  });
}
