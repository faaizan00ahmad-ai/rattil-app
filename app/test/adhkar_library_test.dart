import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/core/theme.dart';
import 'package:rattil/data/reader_repository.dart';
import 'package:rattil/features/reader/adhkar_data.dart';
import 'package:rattil/features/reader/adhkar_library.dart';
import 'package:rattil/features/reader/adhkar_screens.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Reads the bundled files from disk (tests have no asset isolate).
class _DiskBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async => ByteData.sublistView(File(key).readAsBytesSync());
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<DuaLibrary> library() async {
    final b = _DiskBundle();
    return DuaLibrary.load(b, await Adhkar.load(b));
  }

  test('the library files are the ones recorded in SOURCE.md', () {
    const sums = {
      'daily-dua': 'ecd0daf95b903df345347855c053a7eea94f70ad5882ac09e2af93d3a32b142c',
      'dhikr-after-salah': '2a1b54c699a9b12771301abea169ec34e06c62773bc687b611f1c376f3ae95e5',
      'evening-dhikr': '5ed94dce020fcc67fb0f5549b5781b9a0a89cd19a57c944809e88295f72a52a3',
      'morning-dhikr': 'f7a7ff6feec4bcc40c1702489588f203c975eed5a650021e955a54cd47ef69e4',
      'selected-dua': '23a3ca5cc31102dfb42a1641863d290b200eb3076b000f2ef8f10d7819b0659c',
    };
    expect(libraryFiles.toSet(), sums.keys.toSet());
    final source = File('assets/adhkar/SOURCE.md').readAsStringSync();
    for (final e in sums.entries) {
      expect(sha256.convert(File('assets/adhkar/library/${e.key}.en.json').readAsBytesSync()).toString(), e.value, reason: e.key);
      expect(source.contains(e.value), isTrue, reason: '${e.key} is in SOURCE.md');
    }
  });

  test('every item has Arabic and a reference; ayah duas resolve to an ayah', () async {
    final l = await library();
    expect(l.items.length, greaterThan(100));
    for (final d in l.items) {
      expect(d.arabic.trim(), isNotEmpty, reason: d.id);
      expect(d.source.trim(), isNotEmpty, reason: d.id);
    }
    // Every "QS." reference is read as an ayah range (shown from Tanzil).
    final raw = [
      for (final f in libraryFiles) ...(jsonDecode(File('assets/adhkar/library/$f.en.json').readAsStringSync()) as List).cast<Map>(),
    ];
    final qs = [for (final j in raw) if ('${j['source']}'.contains('QS.')) '${j['source']}'];
    expect(qs, isNotEmpty);
    for (final s in qs) {
      expect(ayahRangeIn(s), isNotNull, reason: s);
    }
    expect(ayahRangeIn("QS. Al-Mu'minun: 97-98"), (surah: 23, from: 97, to: 98));
    expect(repeatCount('Read 3x'), 3);
    expect(repeatCount('Recite 1x or 10x in the morning, Recite 100x a day'), 1);
    expect(repeatCount(null), 1);
  });

  test('categories, books and search', () async {
    final l = await library();
    final ids = [for (final c in l.categories) c.id];
    for (final id in ['after_prayer', 'sleep', 'home_travel', 'food', 'distress', 'forgiveness', 'prophetic', 'quranic', 'daily']) {
      expect(ids, contains(id));
    }
    expect(l.categories.firstWhere((c) => c.id == 'quranic').items.every((d) => d.quranic), isTrue);
    expect(l.categories.firstWhere((c) => c.id == 'sleep').items.map((d) => d.title), contains('Supplication Before Sleeping'));
    final books = l.byBook;
    for (final b in ['Bukhari', 'Muslim', 'Abu Dawud', 'Tirmidhi', 'Quran']) {
      expect(books[b], isNotEmpty, reason: b);
    }
    expect(books['Bukhari']!.every((d) => d.books.contains('Bukhari')), isTrue);
    expect(hadithBooksIn('HR. al-Bukari No. 5376 and Muslim No. 2022'), ['Bukhari', 'Muslim']);
    expect(hadithBooksIn('HR. at-Tirmidzi'), ['Tirmidhi']);
    expect(l.search('travel').map((d) => d.title), contains('Travel Supplication'));
    expect(l.search('xyz-nothing'), isEmpty);
    expect(l.search(''), isEmpty);
  });

  test('the random dhikr is always a short item with a reference', () async {
    final l = await library();
    final r = Random(7);
    for (var i = 0; i < 200; i++) {
      final d = l.random(r);
      expect(d.source, isNotEmpty);
      expect(d.arabic.length, lessThanOrEqualTo(120));
    }
  });

  group('screens', () {
    Future<List<String>> pump(WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final shared = <String>[];
      await tester.pumpWidget(ProviderScope(
        overrides: [
          readSideProvider.overrideWith((ref) async => ReadSide.demoDefault),
          adhkarRandomProvider.overrideWithValue(Random(1)),
          shareTextProvider.overrideWithValue((t) async => shared.add(t)),
        ],
        child: MaterialApp(theme: RattilTheme.light(), home: const Scaffold(body: AdhkarTab())),
      ));
      await tester.pumpAndSettle();
      return shared;
    }

    testWidgets('random card, another and share; categories; search; by book; an item page', (tester) async {
      final shared = await pump(tester);
      final card = find.byKey(const ValueKey('random-dhikr'));
      expect(card, findsOneWidget);
      final ref1 = tester.widget<Text>(find.byKey(const ValueKey('random-reference'))).data!;
      expect(ref1, isNotEmpty);
      await tester.tap(find.byKey(const ValueKey('random-another')));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.byKey(const ValueKey('random-reference'))).data, isNotEmpty);
      await tester.tap(find.byKey(const ValueKey('random-share')));
      await tester.pumpAndSettle();
      expect(shared.single, contains('('));

      // Categories and the hadith books.
      await tester.scrollUntilVisible(find.byKey(const ValueKey('library-books')), 200, scrollable: find.byType(Scrollable).first);
      await tester.ensureVisible(find.byKey(const ValueKey('library-books')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('library-books')), warnIfMissed: true);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('book-Muslim')));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Muslim'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.byKey(const ValueKey('library-sleep')), -200, scrollable: find.byType(Scrollable).first);
      await tester.ensureVisible(find.byKey(const ValueKey('library-sleep')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('library-sleep')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Supplication Before Sleeping'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('dua-arabic')), findsOneWidget);
      expect(find.byKey(const ValueKey('dua-translation')), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const ValueKey('dua-reference'))).data, 'HR. al-Bukhari');
      await tester.tap(find.byKey(const ValueKey('dua-counter')));
      await tester.pumpAndSettle();
      expect(find.text('Done'), findsOneWidget);
      // A swipe left shows the next dua in the list, a swipe right goes back.
      final before = tester.widget<Text>(find.byKey(const ValueKey('dua-position'))).data!;
      final title = tester.widget<Text>(find.descendant(of: find.byType(AppBar), matching: find.byType(Text)).first).data;
      final atEnd = before.startsWith(before.split(' of ').last);
      await tester.fling(find.byKey(const ValueKey('dua-pages')), Offset(atEnd ? 400 : -400, 0), 1500);
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.byKey(const ValueKey('dua-position'))).data, isNot(before));
      expect(tester.widget<Text>(find.descendant(of: find.byType(AppBar), matching: find.byType(Text)).first).data, isNot(title));
      await tester.fling(find.byKey(const ValueKey('dua-pages')), Offset(atEnd ? -400 : 400, 0), 1500);
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.byKey(const ValueKey('dua-position'))).data, before);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();

      // Search.
      await tester.scrollUntilVisible(find.byKey(const ValueKey('adhkar-search')), -200, scrollable: find.byType(Scrollable).first);
      await tester.ensureVisible(find.byKey(const ValueKey('adhkar-search')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('adhkar-search')), 'rain');
      await tester.pumpAndSettle();
      expect(find.text('Supplication When it Rains'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('adhkar-search')), 'zzzz');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('adhkar-no-results')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
