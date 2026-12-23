import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rattil/data/companion/companion_repository.dart';
import 'package:rattil/data/companion/content_formats.dart';
import 'package:rattil/data/companion/hijri.dart';
import 'package:rattil/data/companion/places.dart';
import 'package:rattil/data/companion/prayer.dart';
import 'package:rattil/data/companion/qibla.dart';
import 'package:rattil/data/companion/quran_tools.dart';
import 'package:rattil/data/companion/zakat.dart';
import 'package:rattil/features/reader/quran_data.dart';

/// Reference values were computed independently, outside this app:
/// - prayer times and Qibla with the npm `adhan` 4.4.6 package (the original
///   JavaScript library by Batoul Apps; this app uses a separate Dart port),
///   run with node in UTC; the angle-based times were also checked against the
///   npm `praytimes` 0.0.5 library (a different algorithm), which agreed within
///   1 minute (Dhuhr differs by the methods' 1-minute Dhuhr offset);
/// - Hijri dates with node's ICU calendar `islamic-umalqura`.
/// Times are UTC "HH:MM"; Isha in Toronto and New York falls after midnight UTC.
const _cities = {
  'London': (51.5074, -0.1278, PrayerMethod.moonsighting, AsrSchool.shafi),
  'Dublin': (53.3498, -6.2603, PrayerMethod.mwl, AsrSchool.shafi),
  'Toronto': (43.6532, -79.3832, PrayerMethod.isna, AsrSchool.shafi),
  'New York': (40.7128, -74.0060, PrayerMethod.isna, AsrSchool.shafi),
  'Karachi': (24.8607, 67.0011, PrayerMethod.karachi, AsrSchool.hanafi),
};

/// [fajr, sunrise, dhuhr, asr, maghrib, isha] in UTC.
const _reference = {
  ('London', 2026, 3, 20): ['04:30', '06:03', '12:13', '15:27', '18:17', '19:31'],
  ('London', 2026, 12, 21): ['06:22', '08:04', '12:04', '13:38', '15:56', '17:32'],
  ('Dublin', 2026, 3, 20): ['04:47', '06:28', '12:33', '15:49', '18:38', '20:19'],
  ('Dublin', 2026, 12, 21): ['06:27', '08:38', '12:24', '13:53', '16:08', '18:12'],
  ('Toronto', 2026, 3, 20): ['10:01', '11:21', '17:26', '20:50', '23:30', '00:49'],
  ('Toronto', 2026, 12, 21): ['11:21', '12:48', '17:17', '19:26', '21:44', '23:10'],
  ('New York', 2026, 3, 20): ['09:44', '10:59', '17:04', '20:30', '23:08', '00:24'],
  ('New York', 2026, 12, 21): ['10:54', '12:17', '16:55', '19:14', '21:32', '22:54'],
  ('Karachi', 2026, 3, 20): ['00:20', '01:36', '07:41', '12:02', '13:43', '14:59'],
  ('Karachi', 2026, 12, 21): ['00:51', '02:12', '07:31', '11:12', '12:48', '14:09'],
};

/// Minutes between a UTC time and "HH:MM", across midnight.
int _gap(DateTime t, String hhmm) {
  final p = hhmm.split(':');
  final want = int.parse(p[0]) * 60 + int.parse(p[1]);
  final got = t.toUtc().hour * 60 + t.toUtc().minute;
  final d = (got - want).abs() % 1440;
  return d > 720 ? 1440 - d : d;
}

void main() {
  group('prayer times', () {
    for (final e in _reference.entries) {
      final (city, y, m, d) = e.key;
      test('$city on $y-$m-$d is within 2 minutes of the reference', () {
        final (lat, lng, method, asr) = _cities[city]!;
        final day = prayerDay(
          latitude: lat,
          longitude: lng,
          date: DateTime(y, m, d),
          settings: PrayerSettings(method: method, asr: asr),
        );
        for (var i = 0; i < Prayer.values.length; i++) {
          final p = Prayer.values[i];
          expect(_gap(day[p], e.value[i]), lessThanOrEqualTo(2), reason: '$city ${p.label}: ${day[p]} vs ${e.value[i]}');
        }
      });
    }

    test('Dublin in June: each high-latitude rule gives the reference Fajr and Isha', () {
      const rules = {
        HighLatitude.middleOfNight: ('00:27', '00:27'),
        HighLatitude.seventhOfNight: ('02:57', '21:57'),
        HighLatitude.twilightAngle: ('01:51', '22:56'),
        // Automatic: one-seventh above 48 degrees.
        HighLatitude.automatic: ('02:57', '21:57'),
      };
      for (final r in rules.entries) {
        final day = prayerDay(
          latitude: 53.3498,
          longitude: -6.2603,
          date: DateTime(2026, 6, 21),
          settings: PrayerSettings(method: PrayerMethod.mwl, highLatitude: r.key),
        );
        expect(_gap(day[Prayer.fajr], r.value.$1), lessThanOrEqualTo(2), reason: '${r.key} Fajr ${day[Prayer.fajr]}');
        expect(_gap(day[Prayer.isha], r.value.$2), lessThanOrEqualTo(2), reason: '${r.key} Isha ${day[Prayer.isha]}');
        // Sunrise, Dhuhr, Asr and Maghrib do not depend on the rule.
        expect(_gap(day[Prayer.sunrise], '03:57'), lessThanOrEqualTo(2));
        expect(_gap(day[Prayer.maghrib], '20:57'), lessThanOrEqualTo(2));
      }
    });

    test('the next prayer comes after now and rolls over to tomorrow', () {
      final n1 = nextPrayer(latitude: 24.8607, longitude: 67.0011, now: DateTime.utc(2026, 12, 21, 3), settings: const PrayerSettings());
      expect(n1.prayer, Prayer.dhuhr);
      final n2 = nextPrayer(latitude: 24.8607, longitude: 67.0011, now: DateTime.utc(2026, 12, 21, 23), settings: const PrayerSettings());
      expect(n2.prayer, Prayer.fajr);
      expect(n2.at.isAfter(DateTime.utc(2026, 12, 21, 23)), isTrue);
      expect(countdown(const Duration(hours: 2, minutes: 5)), '2 h 05 min');
      expect(countdown(const Duration(minutes: 12)), '12 min');
    });

    test('country defaults: Karachi and Hanafi for Pakistan, ISNA for North America', () {
      expect(cities.firstWhere((c) => c.name == 'Karachi').defaultSettings.method, PrayerMethod.karachi);
      expect(cities.firstWhere((c) => c.name == 'Karachi').defaultSettings.asr, AsrSchool.hanafi);
      expect(cities.firstWhere((c) => c.name == 'Toronto').defaultSettings.method, PrayerMethod.isna);
      expect(cities.firstWhere((c) => c.name == 'London').defaultSettings.method, PrayerMethod.mwl);
    });
  });

  group('Qibla', () {
    const reference = {
      'London': 118.987,
      'Dublin': 114.100,
      'Toronto': 54.581,
      'New York': 58.482,
      'Karachi': 267.741,
    };
    for (final e in reference.entries) {
      test('${e.key} bearing within 0.5 degrees', () {
        final (lat, lng, _, _) = _cities[e.key]!;
        expect(qiblaBearing(lat, lng), closeTo(e.value, 0.5));
      });
    }

    test('distance, turning and the compass maths', () {
      expect(distanceToKaabaKm(51.5074, -0.1278), closeTo(4790, 30));
      expect(turnTo(350, 10), closeTo(20, 1e-9));
      expect(turnTo(10, 350), closeTo(-20, 1e-9));
      // Flat phone, top pointing to magnetic north: field points north and down.
      expect(compassHeading(ax: 0, ay: 0, az: 9.8, mx: 0, my: 20, mz: -40), closeTo(0, 0.5));
      // Top pointing east: north is to the phone's left.
      expect(compassHeading(ax: 0, ay: 0, az: 9.8, mx: -20, my: 0, mz: -40), closeTo(90, 0.5));
      // Top pointing west.
      expect(compassHeading(ax: 0, ay: 0, az: 9.8, mx: 20, my: 0, mz: -40), closeTo(270, 0.5));
      // Toronto's declination is about 10 degrees west in 2026 (WMM 2025).
      expect(magneticDeclination(43.6532, -79.3832, DateTime(2026, 6, 1)), inInclusiveRange(-12.0, -8.0));
    });
  });

  group('Hijri', () {
    const known = {
      (2025, 3, 1): HijriDate(1446, 9, 1),
      (2025, 3, 30): HijriDate(1446, 10, 1),
      (2024, 3, 11): HijriDate(1445, 9, 1),
      (2023, 7, 19): HijriDate(1445, 1, 1),
      (2026, 5, 27): HijriDate(1447, 12, 10),
      (2026, 6, 16): HijriDate(1448, 1, 1),
      (2026, 12, 21): HijriDate(1448, 7, 12),
      (2027, 2, 8): HijriDate(1448, 9, 1),
      (2000, 1, 1): HijriDate(1420, 9, 24),
    };
    for (final e in known.entries) {
      final (y, m, d) = e.key;
      test('$y-$m-$d is ${e.value}', () {
        expect(toHijri(DateTime(y, m, d)), e.value);
        final back = fromHijri(e.value.year, e.value.month, e.value.day);
        expect((back.year, back.month, back.day), (y, m, d));
      });
    }

    test('the Admin correction moves the date by whole days', () {
      expect(toHijri(DateTime(2025, 3, 1), adjustDays: -1), const HijriDate(1446, 8, 29));
      expect(toHijri(DateTime(2025, 3, 1), adjustDays: 1), const HijriDate(1446, 9, 2));
      expect(toHijri(DateTime(2025, 3, 1), adjustDays: 9), const HijriDate(1446, 9, 3), reason: 'clamped to 2');
      final eid = fromHijri(1446, 10, 1, adjustDays: -1);
      expect((eid.year, eid.month, eid.day), (2025, 3, 31));
      expect(hijriMonthName(9), 'Ramadan');
      expect(hijriMonthLength(1446, 9), anyOf(29, 30));
      expect(islamicDayLabel(const HijriDate(1446, 10, 1)), 'Eid al-Fitr');
    });
  });

  group('Zakat', () {
    const prices = MetalPrices(goldPerGram: 80, silverPerGram: 1);

    test('2.5% of net wealth above the silver nisab', () {
      final r = calculateZakat(
        const ZakatInput(cash: 3000, goldGrams: 10, silverGrams: 100, businessAssets: 500, moneyOwedToYou: 200, debtsDue: 400),
        prices,
      );
      // 3000 + 800 + 100 + 500 + 200 - 400
      expect(r.wealth, 4200);
      expect(r.nisab, 612.36);
      expect(r.due, 105);
      expect(r.payable, isTrue);
    });

    test('below the gold nisab nothing is due; debts never make it negative', () {
      final r = calculateZakat(const ZakatInput(cash: 5000), prices, basis: NisabBasis.gold);
      expect(r.nisab, 6998.4);
      expect(r.due, 0);
      expect(r.payable, isFalse);
      final neg = calculateZakat(const ZakatInput(cash: 100, debtsDue: 900, goldGrams: -5), prices);
      expect(neg.wealth, 0);
      expect(neg.due, 0);
    });

    test('settings parse prices and clamp the Hijri correction', () {
      final c = Companion.fromSettings({
        'companion_prayer_enabled': true,
        'companion_zakat_enabled': false,
        'hijri_adjust_days': 5,
        'zakat_metal_prices': {
          'GBP': {'gold_per_gram': 85, 'silver_per_gram': 0.9},
          'USD': {'gold_per_gram': -1, 'silver_per_gram': 1},
        },
      });
      expect(c.on(CompanionSection.prayer), isTrue);
      expect(c.on(CompanionSection.zakat), isFalse);
      expect(c.hijriAdjust, 2);
      expect(c.metalPrices.keys, ['GBP']);
      expect(c.readSide.quran, isFalse);
    });
  });

  group('Quran tools', () {
    TestWidgetsFlutterBinding.ensureInitialized();

    test('pages, ayah numbers and Arabic search on the bundled text', () async {
      final q = await QuranText.load(rootBundle);
      expect(ayahsOnPage(q, 1).map((a) => '${a.surah}:${a.number}'), ['1:1', '1:2', '1:3', '1:4', '1:5', '1:6', '1:7']);
      expect(ayahsOnPage(q, 604).last.surah, 114);
      var total = 0;
      for (var p = 1; p <= quranPages; p++) {
        final n = ayahsOnPage(q, p).length;
        expect(n, greaterThan(0), reason: 'page $p');
        total += n;
      }
      expect(total, 6236);

      expect(searchAyahs(q, '2:255').single.number, 255);
      expect(searchAyahs(q, '2 255').single.surah, 2);
      expect(searchAyahs(q, '1:8'), isEmpty);
      expect(searchAyahs(q, 'mercy'), isEmpty, reason: 'no translation bundled to search');

      // Search with a word taken from the text itself (never typed here):
      // the second word of 1:1, folded, finds 1:1.
      final word = q.ayah(1, 1).text.split(' ')[1];
      final hits = searchAyahs(q, word);
      expect(hits.first.surah, 1);
      expect(hits.first.number, 1);
      expect(foldArabic(q.ayah(1, 1).text), isNot(contains('\u064E')), reason: 'harakat are folded away');
    });
  });

  group('content', () {
    TestWidgetsFlutterBinding.ensureInitialized();

    test('SOURCE.md records each library at the version and hash in pubspec.lock', () {
      final source = File('assets/companion/SOURCE.md').readAsStringSync();
      final lock = File('pubspec.lock').readAsStringSync();
      for (final p in ['adhan', 'hijri', 'geomag', 'sensors_plus', 'geolocator']) {
        final block = RegExp('\n  $p:\n(?:    .*\n|      .*\n)+').firstMatch(lock)![0]!;
        final sha = RegExp(r'sha256: "?([0-9a-f]{64})').firstMatch(block)![1]!;
        final version = RegExp(r'version: "([^"]+)"').firstMatch(block)![1]!;
        expect(source, contains('| $p | $version |'), reason: p);
        expect(source, contains(sha), reason: p);
      }
    });

    test('no Hadith or translation file is bundled without a licence; the 99 Names are, with theirs', () async {
      Future<bool> bundled(String key) async {
        try {
          await rootBundle.load(key);
          return true;
        } catch (_) {
          return false;
        }
      }

      expect(NamesData.fromJson(null), isNull);
      for (final c in hadithCollections) {
        expect(await bundled(c.asset), isFalse, reason: c.id);
      }
      // The 99 Names ship with an MIT licence recorded in SOURCE.md.
      expect(await bundled(namesAsset), isTrue);
      expect(await bundled('assets/companion/names/LICENSE-99-names.txt'), isTrue);
      for (final t in translationOptions) {
        expect(await bundled(t.asset), isFalse, reason: t.id);
      }
      expect(hadithCollections, hasLength(6));
    });
  });
}
