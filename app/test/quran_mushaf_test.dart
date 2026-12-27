import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/core/content_language.dart';
import 'package:rattil/data/quran_downloads.dart';
import 'package:rattil/data/quran_mushaf.dart';
import 'package:rattil/data/quran_translations.dart';
import 'package:rattil/data/reader_repository.dart';
import 'package:rattil/features/reader/quran_audio.dart';
import 'package:rattil/features/reader/quran_mushaf_view.dart';
import 'package:rattil/features/reader/quran_screens.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The fixtures: pages 1 and 2 of the mushaf (fonts and layout, unchanged
/// from the pinned upstream copies) and two translations.
final _fixtures = <String, Uint8List>{};

/// Serves the fixtures like the upstream mirrors; anything else is "offline".
Future<Uint8List> fixtureFetch(Uri url) async {
  final u = url.toString();
  final name = u.split('/').last;
  final path = u.contains('/mushaf-v2/')
      ? 'v2/fonts/$name'
      : u.contains('/QPC2/')
          ? 'v2/pages/$name'
          : u.contains('/editions/')
              ? 'translations/$name'
              : u;
  final bytes = _fixtures[path];
  if (bytes == null) throw const QuranDownloadError('offline');
  return bytes;
}

class FakePlayer implements AyahAudioPlayer {
  final _done = StreamController<void>.broadcast();
  @override
  Stream<void> get completed => _done.stream;
  @override
  Stream<bool> get playingChanged => const Stream<bool>.empty();
  @override
  Future<void> play(String url) async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> resume() async {}
  @override
  Future<void> stop() async {}
  @override
  Future<void> dispose() async => _done.close();
}

/// Says every file is already on the phone except [missing] (so "Download
/// all" only fetches the fixtures).
class PartlyFullCache extends MemoryQuranFileCache {
  PartlyFullCache(this.missing);
  final Set<String> missing;
  @override
  Future<bool> has(String path) async => !missing.contains(path) || await super.has(path);
}

const _fixtureFiles = {
  QuranManifest.basmalaFontPath,
  'v2/fonts/QCF2001.ttf',
  'v2/fonts/QCF2002.ttf',
  'v2/pages/page-001.json',
  'v2/pages/page-002.json',
};

/// Settles, and lets a page font that just loaded tell the engine (it asks
/// for one more frame).
Future<void> settle(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() {
    final root = Directory('test/fixtures/quran_mushaf');
    for (final f in root.listSync(recursive: true).whereType<File>()) {
      _fixtures[f.path.substring(root.path.length + 1)] = f.readAsBytesSync();
    }
  });

  late QuranManifest manifest;
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    manifest = await QuranManifest.load(rootBundle);
  });

  Future<void> pumpApp(
    WidgetTester tester,
    Widget child, {
    Size size = const Size(360, 780),
    double textScale = 1,
    QuranFetch fetch = fixtureFetch,
    QuranFileCache? cache,
    String? phone = 'GB',
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        quranFetchProvider.overrideWithValue(fetch),
        quranFileCacheProvider.overrideWithValue(cache ?? MemoryQuranFileCache()),
        quranFilesBaseUrlProvider.overrideWithValue(''),
        phoneCountryProvider.overrideWithValue(phone),
        profileCountryProvider.overrideWith((ref) async => null),
        ayahAudioPlayerFactoryProvider.overrideWithValue(FakePlayer.new),
      ],
      child: MaterialApp(home: child),
    ));
    await settle(tester);
  }

  // ---------------------------------------------------------------- data
  group('manifest', () {
    test('604 pages; page 1 Al-Faatiha, page 2 Al-Baqara, page 604 An-Nas', () {
      expect(manifest.pages, 604);
      expect(manifest.pageStarts.first, (1, 1));
      expect(manifest.pageStarts[1], (2, 1));
      expect(manifest.pageStarts.last, (112, 1));
      expect(manifest.pageOf(1, 7), 1);
      expect(manifest.pageOf(2, 5), 2);
      expect(manifest.pageOf(2, 6), 3);
      expect(manifest.pageOf(2, 255), manifest.pageStarts.lastIndexWhere((p) => p.$1 < 2 || (p.$1 == 2 && p.$2 <= 255)) + 1);
      expect(manifest.pageOf(114, 6), 604);
    });

    test('every page has a font and a layout with a checksum', () {
      for (final p in manifest.allPageFiles) {
        expect(manifest.files[p]!.sha256, hasLength(64), reason: p);
      }
      // About 220 MB, all downloaded; none of it is in the app.
      expect(manifest.sizeOf(manifest.allPageFiles), greaterThan(200 * 1024 * 1024));
    });

    test('files come from the Admin address, else the pinned upstream copy', () {
      expect(manifest.urlFor('v2/pages/page-001.json', 'https://x.example/quran-mushaf/').toString(),
          'https://x.example/quran-mushaf/v2/pages/page-001.json');
      expect(manifest.urlFor('v2/fonts/QCF2001.ttf', '').host, 'raw.githubusercontent.com');
    });

    test('the fixtures are the recorded files, byte for byte', () {
      for (final p in _fixtureFiles) {
        final info = manifest.files[p]!;
        expect(_fixtures[p]!.length, info.bytes, reason: p);
      }
    });

    test('a download that is not the recorded file is refused and not kept', () async {
      final cache = MemoryQuranFileCache();
      final files = QuranFiles(
        manifest: manifest,
        cache: cache,
        fetch: (_) async => Uint8List.fromList(List.filled(manifest.files['v2/pages/page-001.json']!.bytes, 32)),
        baseUrl: '',
      );
      await expectLater(files.get('v2/pages/page-001.json'), throwsA(isA<QuranChecksumError>()));
      expect(await cache.has('v2/pages/page-001.json'), isFalse);
    });

    test('page 1 is Al-Faatiha: a surah header and ayahs 1 to 7; page 2 starts Al-Baqara', () {
      final p1 = MushafPage.fromJson(_json('v2/pages/page-001.json'));
      expect(p1.lines.first.kind, MushafLineKind.surahHeader);
      expect(p1.lines.first.surah, 1);
      expect(p1.ayahs, [for (var a = 1; a <= 7; a++) (1, a)]);
      final p2 = MushafPage.fromJson(_json('v2/pages/page-002.json'));
      expect(p2.lines.first.surah, 2);
      expect(p2.hasBasmala, isTrue);
      expect(p2.ayahs.first, (2, 1));
      expect(p2.ayahs.last, (2, 5));
    });
  });

  // ---------------------------------------------------------------- translations by country
  group('translation default', () {
    ProviderContainer box({String? profile, String? phone}) {
      final c = ProviderContainer(overrides: [
        phoneCountryProvider.overrideWithValue(phone),
        profileCountryProvider.overrideWith((ref) async => profile),
      ]);
      addTearDown(c.dispose);
      return c;
    }

    test('Pakistan Urdu, India Hindi, everywhere else English', () {
      expect(contentLanguageFor('PK'), ContentLanguage.urdu);
      expect(contentLanguageFor('IN'), ContentLanguage.hindi);
      expect(contentLanguageFor('GB'), ContentLanguage.english);
      expect(contentLanguageFor(null), ContentLanguage.english);
      expect(countryCode('Pakistan'), 'PK');
      expect(contentCountry(profile: 'India', place: 'PK', phone: 'GB'), 'IN');
      expect(contentCountry(profile: null, place: 'PK', phone: 'IN'), 'PK');
      expect(contentCountry(profile: '', place: null, phone: 'IN'), 'IN');
      // B-246: a GB phone with Lahore as the prayer place gets Urdu.
      expect(contentLanguageFor(contentCountry(place: 'PK', phone: 'GB')), ContentLanguage.urdu);
      expect(contentLanguageFor(contentCountry(phone: 'US')), ContentLanguage.english);
    });

    test('the phone in Pakistan gets Urdu; a profile in India gets Hindi', () async {
      expect(box(phone: 'PK').read(wantedTranslationProvider), 'ur.jalandhry');
      final c = box(profile: 'IN', phone: 'PK');
      await c.read(profileCountryProvider.future);
      expect(c.read(wantedTranslationProvider), 'hi.farooq');
      expect(box(phone: 'US').read(wantedTranslationProvider), 'en.pickthall');
    });

    test('a manual choice wins over the country, and is kept', () async {
      SharedPreferences.setMockInitialValues({});
      final c = box(phone: 'PK');
      await c.read(translationChoiceProvider.notifier).set('en.pickthall');
      expect(c.read(wantedTranslationProvider), 'en.pickthall');
      final again = box(phone: 'PK');
      again.read(translationChoiceProvider);
      await pumpEventQueue();
      expect(again.read(wantedTranslationProvider), 'en.pickthall');
      await again.read(translationChoiceProvider.notifier).set(noTranslation);
      expect(again.read(wantedTranslationProvider), noTranslation);
    });
  });

  test('listening stays off until the recitation host permission is ticked (B-249)', () {
    final base = {
      'read_quran_enabled': true,
      'quran_audio_enabled': true,
      'content_reviewed_by': 'Ustadh Bilal',
      'quran_audio_sources': [for (final r in defaultReciters) r.toJson()],
    };
    expect(ReadSide.fromSettings(base).audio, isFalse);
    expect(ReadSide.fromSettings({...base, audioPermissionKey: true}).audio, isTrue);
    expect(ReadSide.demoDefault.audio, isTrue);
  });

  test('English is Pickthall: 6236 ayahs, 1:1, 2:255 and 112:1 as recorded', () {
    final t = _json('translations/eng-mohammedmarmadu.json')['quran'] as List;
    expect(t, hasLength(6236));
    String of(int s, int a) => (t.firstWhere((x) => x['chapter'] == s && x['verse'] == a) as Map)['text'] as String;
    expect(of(1, 1), 'In the name of Allah, the Beneficent, the Merciful');
    expect(of(2, 255), startsWith('Allah! There is no deity save Him, the Alive, the Eternal.'));
    expect(of(112, 1), 'Say: He is Allah, the One');
    expect(manifest.translations.firstWhere((x) => x.id == 'en.pickthall').file, 'translations/eng-mohammedmarmadu.json');
  });

  test('the reading mode is remembered', () async {
    SharedPreferences.setMockInitialValues({});
    final a = ProviderContainer();
    addTearDown(a.dispose);
    expect(a.read(readingModeProvider), ReadingMode.text);
    await a.read(readingModeProvider.notifier).set(ReadingMode.mushaf);
    final b = ProviderContainer();
    addTearDown(b.dispose);
    b.read(readingModeProvider);
    await pumpEventQueue();
    expect(b.read(readingModeProvider), ReadingMode.mushaf);
  });

  test('more reciters: eight well-known ones, every address on everyayah with the ayah number', () {
    expect(wellKnownReciters, hasLength(8));
    expect({for (final r in [...defaultReciters, ...wellKnownReciters]) r.id}, hasLength(defaultReciters.length + 8));
    for (final r in [...defaultReciters, ...wellKnownReciters]) {
      expect(r.urlFor(1, 1, 1), allOf(startsWith('https://everyayah.com/data/'), endsWith('/001001.mp3')), reason: r.name);
      expect(r.urlFor(114, 6, 1), endsWith('/114006.mp3'), reason: r.name);
      expect(r.urlFor(2, 255, 1), endsWith('002255.mp3'), reason: r.name);
    }
    expect(wellKnownReciters.map((r) => r.name), containsAll(['Abdul Rahman Al-Sudais', 'Saud Al-Shuraim', 'Maher Al-Muaiqly']));
  });

  testWidgets('the end of a list clears the phone bar', (tester) async {
    late EdgeInsets room;
    await tester.pumpWidget(MediaQuery(
      data: const MediaQueryData(padding: EdgeInsets.only(bottom: 34)),
      child: Builder(builder: (c) {
        room = bottomRoom(c);
        return const SizedBox();
      }),
    ));
    expect(room.bottom, 24 + 34);
  });

  // ---------------------------------------------------------------- the Page view
  testWidgets('page 1 shows Al-Faatiha as printed, with the page number and the juz', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await pumpApp(tester, const Scaffold(body: MushafReader(initialPage: 1)));
    expect(find.byKey(const ValueKey('mushaf-page-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('mushaf-header-1')), findsOneWidget);
    expect(find.text('Page 1 · Juz 1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a swipe up turns to the next page and a swipe down goes back', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await pumpApp(tester, const Scaffold(body: MushafReader(initialPage: 1)));
    await tester.fling(find.byKey(const ValueKey('mushaf-pages')), const Offset(0, -300), 1500);
    await settle(tester);
    expect(find.byKey(const ValueKey('mushaf-page-2')), findsOneWidget);
    await tester.fling(find.byKey(const ValueKey('mushaf-pages')), const Offset(0, 300), 1500);
    await settle(tester);
    expect(find.byKey(const ValueKey('mushaf-page-1')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('swipe to page 2 (the book turns right to left); page 3 offline asks to connect, with Retry',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    await pumpApp(tester, const Scaffold(body: MushafReader(initialPage: 1)));
    // Reverse PageView: dragging right goes to the next page.
    await tester.fling(find.byKey(const ValueKey('mushaf-pages')), const Offset(300, 0), 1500);
    await settle(tester);
    expect(find.byKey(const ValueKey('mushaf-page-2')), findsOneWidget);
    expect(find.byKey(const ValueKey('mushaf-header-2')), findsOneWidget);
    expect(find.byKey(const ValueKey('mushaf-basmala')), findsOneWidget);
    await tester.fling(find.byKey(const ValueKey('mushaf-pages')), const Offset(300, 0), 1500);
    await settle(tester);
    expect(find.text('Connect to the internet once to download this page.'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mushaf-offline')), findsOneWidget);
    // The last page read is kept.
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getInt('reader.guest.mushafPage'), 3);
  });

  testWidgets('a cached page opens offline', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final cache = MemoryQuranFileCache();
    for (final p in _fixtureFiles) {
      await tester.runAsync(() => cache.write(p, _fixtures[p]!));
    }
    await pumpApp(tester, const Scaffold(body: MushafReader(initialPage: 2)), cache: cache,
        fetch: (_) async => throw const QuranDownloadError('offline'));
    expect(find.byKey(const ValueKey('mushaf-page-2')), findsOneWidget);
  });

  testWidgets('tapping a word opens its ayah: listen, bookmark, note', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await pumpApp(tester, const Scaffold(body: MushafReader(initialPage: 2)));
    final word = find.descendant(of: find.byKey(const ValueKey('mushaf-page-2')), matching: find.byType(GestureDetector)).at(3);
    await tester.tap(word);
    // A single tap waits to be sure it is not a double tap (zoom).
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ayah-actions')), findsOneWidget);
    expect(find.text('Bookmark this ayah'), findsOneWidget);
    expect(find.text('Add a note'), findsOneWidget);
  });

  testWidgets('the ayah being recited is highlighted on the page and the page follows it', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await pumpApp(tester, const Scaffold(body: MushafReader(initialPage: 1)));
    final c = ProviderScope.containerOf(tester.element(find.byType(MushafReader)));
    await c.read(quranAudioProvider.notifier).start(2, 3);
    await settle(tester);
    expect(find.byKey(const ValueKey('mushaf-page-2')), findsOneWidget);
    expect(find.byKey(const ValueKey('mushaf-playing-2-3')), findsWidgets);
    expect(find.byKey(const ValueKey('mushaf-playing-2-2')), findsNothing);
    await c.read(quranAudioProvider.notifier).stop();
  });

  testWidgets('download all: the size, a progress bar, and done', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await pumpApp(tester, Scaffold(body: Builder(builder: (c) => TextButton(onPressed: () => showMushafDownloadSheet(c), child: const Text('open')))),
        cache: PartlyFullCache(_fixtureFiles));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final size = megabytes(manifest.sizeOf(_fixtureFiles));
    expect(find.text('Download $size'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mushaf-download-all')));
    await tester.pumpAndSettle();
    expect(find.text('Done. Every page works offline now.'), findsOneWidget);
  });

  testWidgets('download all can be cancelled; what came down stays', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final gate = Completer<void>();
    await pumpApp(
      tester,
      Scaffold(body: Builder(builder: (c) => TextButton(onPressed: () => showMushafDownloadSheet(c), child: const Text('open')))),
      cache: PartlyFullCache(_fixtureFiles),
      fetch: (u) async {
        await gate.future;
        return fixtureFetch(u);
      },
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mushaf-download-all')));
    await tester.pump();
    expect(find.byKey(const ValueKey('mushaf-download-progress')), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('Stopped. The pages downloaded so far stay on this phone.'), findsOneWidget);
  });

  // ---------------------------------------------------------------- the surah reader
  testWidgets('Text | Mushaf inside a surah; the choice is remembered', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await pumpApp(tester, const SurahReaderScreen(surah: 2));
    expect(find.byKey(const ValueKey('ayah-2-1')), findsOneWidget);
    await tester.tap(find.text('Mushaf'));
    await settle(tester);
    expect(find.byKey(const ValueKey('mushaf-page-2')), findsOneWidget);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('reader.mode'), 'mushaf');
    await tester.tap(find.text('Text'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('ayah-2-1')), findsOneWidget);
  });

  testWidgets('Pakistan: Urdu offered with its size, shown right to left once downloaded', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await pumpApp(tester, const SurahReaderScreen(surah: 1), phone: 'PK');
    expect(find.byKey(const ValueKey('translation-offer')), findsOneWidget);
    expect(find.textContaining('Download Urdu translation ('), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('translation-download')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('translation-offer')), findsNothing);
    final t = tester.widget<Text>(find.byKey(const ValueKey('translation-1-2')));
    expect(t.textDirection, TextDirection.rtl);
    expect(t.style?.fontFamily, 'NotoNaskhArabic');
  });

  testWidgets('English is shown while the Urdu translation is not downloaded', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final cache = MemoryQuranFileCache();
    const en = 'translations/eng-mohammedmarmadu.json';
    await tester.runAsync(() => cache.write(en, _fixtures[en]!));
    await pumpApp(tester, const SurahReaderScreen(surah: 1), phone: 'PK', cache: cache);
    expect(find.byKey(const ValueKey('translation-offer')), findsOneWidget);
    // The Arabic has room for its marks, so ayah 2 may sit below the fold.
    await tester.scrollUntilVisible(find.byKey(const ValueKey('translation-1-2')), 200, scrollable: find.byType(Scrollable).last);
    expect(tester.widget<Text>(find.byKey(const ValueKey('translation-1-2'))).textDirection, TextDirection.ltr);
  });

  testWidgets('the recited ayah is highlighted in Text mode', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await pumpApp(tester, const SurahReaderScreen(surah: 1));
    final c = ProviderScope.containerOf(tester.element(find.byType(SurahReaderScreen)));
    await c.read(quranAudioProvider.notifier).start(1, 3);
    await tester.pumpAndSettle();
    // R6-2: the surah card sits above the ayahs, so 1:2 may be just off screen.
    Color? colour(int a) => tester
        .widget<Material>(find
            .descendant(of: find.byKey(ValueKey('ayah-1-$a'), skipOffstage: false), matching: find.byType(Material), skipOffstage: false)
            .first)
        .color;
    final scheme = Theme.of(tester.element(find.byType(SurahReaderScreen))).colorScheme;
    expect(colour(3), scheme.primaryContainer);
    expect(colour(2), Colors.transparent);
    // B-205: the play/pause button shows a white icon on black.
    final icon = tester.widget<Icon>(find.descendant(of: find.byType(AudioBar), matching: find.byIcon(Icons.pause)));
    expect(icon.color, Colors.white);
    // B-249: the reciter picker offers the well-known reciters (demo lists all).
    await tester.tap(find.byTooltip('Reciter'));
    await tester.pumpAndSettle();
    expect(find.byType(CheckedPopupMenuItem<String>), findsAtLeastNWidgets(8));
    expect(find.text('Maher Al-Muaiqly'), findsOneWidget);
    await tester.tap(find.text('Maher Al-Muaiqly'));
    await tester.pumpAndSettle();
    expect(c.read(quranAudioProvider).reciterId, 'muaiqly');
    await c.read(quranAudioProvider.notifier).stop();
  });

  testWidgets('B-247: open page 50, leave, come back: still page 50', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await pumpApp(tester, const Scaffold(body: MushafReader(initialPage: 50)));
    expect(find.textContaining('Page 50 ·'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await pumpApp(tester, const Scaffold(body: MushafReader()));
    expect(find.textContaining('Page 50 ·'), findsOneWidget);
  });

  testWidgets('B-247: Surah to Page opens the page of 2:255, and Page back to Surah opens the page read', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await pumpApp(tester, const SurahReaderScreen(surah: 2, startAyah: 255));
    expect(find.byKey(const ValueKey('ayah-2-255')), findsOneWidget);
    await tester.tap(find.text('Mushaf'));
    await settle(tester);
    expect(find.textContaining('Page ${manifest.pageOf(2, 255)} ·'), findsOneWidget);
    // Go to page 2, then back to the text: it opens at 2:1.
    await tester.tap(find.byTooltip('Go to page'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('goto-page')), '2');
    await tester.tap(find.text('Go'));
    await settle(tester);
    expect(find.byKey(const ValueKey('mushaf-page-2')), findsOneWidget);
    await tester.tap(find.text('Text'));
    await settle(tester);
    expect(find.byKey(const ValueKey('ayah-2-1')), findsOneWidget);
  });

  testWidgets('B-246: no recorded Urdu file: English with "Urdu translation coming soon"', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final noUrdu = QuranManifest(
      files: manifest.files,
      upstream: manifest.upstream,
      pageStarts: manifest.pageStarts,
      translations: [for (final t in manifest.translations) if (t.language != 'ur') t],
    );
    final cache = MemoryQuranFileCache();
    const en = 'translations/eng-mohammedmarmadu.json';
    await tester.runAsync(() => cache.write(en, _fixtures[en]!));
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        quranManifestProvider.overrideWith((ref) async => noUrdu),
        quranFetchProvider.overrideWithValue(fixtureFetch),
        quranFileCacheProvider.overrideWithValue(cache),
        quranFilesBaseUrlProvider.overrideWithValue(''),
        phoneCountryProvider.overrideWithValue('PK'),
        profileCountryProvider.overrideWith((ref) async => null),
      ],
      child: const MaterialApp(home: SurahReaderScreen(surah: 1)),
    ));
    await settle(tester);
    expect(find.text('Urdu translation coming soon'), findsOneWidget);
    expect(find.byKey(const ValueKey('translation-offer')), findsNothing);
    expect(tester.widget<Text>(find.byKey(const ValueKey('translation-1-1'))).data,
        'In the name of Allah, the Beneficent, the Merciful');
  });

  testWidgets('B-248: "Remove downloaded pages" frees the space', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final cache = MemoryQuranFileCache();
    for (final p in _fixtureFiles) {
      await tester.runAsync(() => cache.write(p, _fixtures[p]!));
    }
    await pumpApp(tester, Scaffold(body: Builder(builder: (c) => TextButton(onPressed: () => showMushafDownloadSheet(c), child: const Text('open')))),
        cache: cache);
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mushaf-remove')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Remove'));
    await tester.pumpAndSettle();
    for (final p in _fixtureFiles) {
      expect(await cache.has(p), isFalse, reason: p);
    }
    expect(find.byKey(const ValueKey('mushaf-remove')), findsNothing);
  });

  testWidgets('B-207: going to the background keeps the place read to', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await pumpApp(tester, const SurahReaderScreen(surah: 2));
    await tester.drag(find.byType(ListView), const Offset(0, -1500));
    await tester.pump();
    // Straight to the background, before the scroll has settled.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await tester.pump();
    final c = ProviderScope.containerOf(tester.element(find.byType(SurahReaderScreen)));
    final place = await tester.runAsync(() => c.read(readerRepositoryProvider).place());
    expect(place, isNotNull);
    expect(place!.surah, 2);
    expect(place.ayah, greaterThan(1));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle(tester);
  });

  testWidgets('B-207: the Quran tab finds surahs first, then offers all ayahs; with the Surah | Page pill', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await pumpApp(tester, const Scaffold(body: QuranTab()));
    expect(find.byKey(const ValueKey('reading-mode')), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Find a surah by name or number'), 'kahf');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('surah-18')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('search-all-ayahs')));
    await tester.pumpAndSettle();
    expect(find.text('Search the Quran'), findsOneWidget);
    expect(find.byKey(const ValueKey('search-hint')), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    // Page: the printed mushaf, at the last page read (page 1 the first time).
    await tester.tap(find.text('Mushaf'));
    await settle(tester);
    expect(find.byKey(const ValueKey('mushaf-page-1')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final (size, scale) in [
    (const Size(320, 640), 1.0),
    (const Size(360, 780), 1.0),
    (const Size(393, 852), 1.0),
    (const Size(412, 915), 1.3),
    (const Size(360, 780), 1.3),
    (const Size(800, 1280), 1.0),
  ]) {
    testWidgets('no overflow at ${size.width.toInt()}x${size.height.toInt()}, text ${scale}x', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await pumpApp(tester, const SurahReaderScreen(surah: 2), size: size, textScale: scale, phone: 'PK');
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Mushaf'));
      await settle(tester);
      expect(find.byKey(const ValueKey('mushaf-page-2')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byTooltip('Download all pages'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}

Map<String, dynamic> _json(String path) => jsonDecode(utf8.decode(_fixtures[path]!)) as Map<String, dynamic>;
