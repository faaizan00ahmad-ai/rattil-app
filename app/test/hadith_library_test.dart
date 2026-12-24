import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/core/theme.dart';
import 'package:rattil/data/companion/hadith_library.dart';
import 'package:rattil/data/companion/hadith_store.dart';
import 'package:rattil/data/companion/hadith_store_memory.dart';
import 'package:rattil/features/companion/hadith_library_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Test books use placeholder strings ("Arabic 1", "Translation 1"), never
// real hadith text.

Uint8List _edition(String name, List<(num, String, List<(String, String)>)> rows) => Uint8List.fromList(utf8.encode(jsonEncode({
  'metadata': {'name': name},
  'hadiths': [
    for (final r in rows)
      {
        'hadithnumber': r.$1,
        'arabicnumber': r.$1,
        'text': r.$2,
        'grades': [for (final g in r.$3) {'name': g.$1, 'grade': g.$2}],
        'reference': {'book': 1, 'hadith': r.$1},
      },
  ],
})));

final _ara = _edition('Test', [(1, 'عربي واحد', []), (2, 'عربي اثنان', []), (3, 'عربي ثلاثة', []), (3.2, 'عربي جزء', [])]);
final _eng = _edition('Test', [
  (1, 'Translation one about patience', [('Grader A', 'Sahih')]),
  (2, 'Translation two', [('Grader A', 'Hasan'), ('Grader B', 'Da\'if')]),
  (3, '', []),
  (3.2, 'Translation part', []),
]);

HadithEditionInfo _info(String file, Uint8List b, [String? translator]) =>
    HadithEditionInfo(file: file, bytes: b.length, sha256: sha256.convert(b).toString(), translator: translator);

final _book = HadithBookInfo(
  id: 'testbook',
  title: 'Test Book',
  count: 3,
  editions: {'ara': _info('ara-testbook', _ara), 'eng': _info('eng-testbook', _eng, 'A Translator')},
  chapters: const [HadithChapterInfo(1, 'First chapter', 1, 2, 2), HadithChapterInfo(2, 'Second chapter', 3, 3.2, 1)],
);

/// Serves the test book's files; [bad] base URLs answer with wrong bytes.
class _FakeServer {
  _FakeServer({this.bad = const {}});
  final Set<String> bad;
  final asked = <String>[];

  Future<Uint8List> fetch(Uri uri, void Function(int) onBytes) async {
    asked.add('$uri');
    if (bad.any((b) => '$uri'.startsWith(b))) return Uint8List.fromList([1, 2, 3]);
    final b = '$uri'.endsWith('ara-testbook.min.json') ? _ara : _eng;
    onBytes(b.length ~/ 2);
    onBytes(b.length);
    return b;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('bundled files', () {
    test('index.json and the 40 Nawawi files are the ones recorded in SOURCE.md', () async {
      final source = File('assets/hadith/SOURCE.md').readAsStringSync();
      for (final f in ['index.json', 'ara-nawawi.min.json', 'eng-nawawi.min.json']) {
        final bytes = (await rootBundle.load('assets/hadith/$f')).buffer.asUint8List();
        expect(source, contains('`${sha256.convert(bytes)}`'), reason: f);
      }
    });

    test('the index lists the eight books with sizes, checksums and chapters', () async {
      final index = HadithIndex.fromJson(jsonDecode(await rootBundle.loadString(hadithIndexAsset)) as Map<String, dynamic>);
      expect(index.commit, hadithDatasetCommit);
      expect(index.books.map((b) => b.id), ['bukhari', 'muslim', 'abudawud', 'tirmidhi', 'nasai', 'ibnmajah', 'malik', 'nawawi']);
      final bukhari = index.book('bukhari')!;
      expect(bukhari.title, 'Sahih al-Bukhari');
      expect(bukhari.count, 7563);
      expect(bukhari.chapters.first.name, 'Revelation');
      expect(bukhari.editions['eng']!.translator, 'Muhsin Khan');
      expect(bukhari.languages, [HadithLang.english, HadithLang.urdu]);
      for (final b in index.books) {
        expect(b.editions['ara']!.sha256, hasLength(64));
        expect(b.chapters, isNotEmpty);
      }
      final nawawi = index.book('nawawi')!;
      expect(nawawi.bundled, isTrue);
      expect(nawawi.count, 42);
      expect(nawawi.langFor(HadithLang.urdu), HadithLang.english, reason: 'the dataset has no Urdu Nawawi');
    });

    test('the 40 Nawawi open offline; Hadith of the day is the same all day and moves on tomorrow', () async {
      final index = HadithIndex.fromJson(jsonDecode(await rootBundle.loadString(hadithIndexAsset)) as Map<String, dynamic>);
      final lib = HadithLibrary(index: index, store: MemoryHadithStore(), fetch: (_, _) => throw StateError('offline'), baseUrls: const []);
      final v = await lib.open(index.book('nawawi')!, HadithLang.english);
      expect(v.entries, hasLength(42));
      expect(v.entries.first.translation, isNotEmpty);
      expect(v.entries.first.arabic, isNotEmpty);
      final morning = hadithOfTheDay(v.entries, DateTime(2027, 3, 1, 0, 5));
      final night = hadithOfTheDay(v.entries, DateTime(2027, 3, 1, 23, 55));
      final tomorrow = hadithOfTheDay(v.entries, DateTime(2027, 3, 2, 9));
      expect(morning.number, night.number);
      expect(tomorrow.number, isNot(morning.number));
    });
  });

  group('library', () {
    HadithIndex index() => HadithIndex(commit: 'c', books: [_book]);

    test('joins Arabic and translation by number, with grades', () {
      final list = parseHadithEditions(_ara, _eng);
      expect(list.map((h) => h.label), ['1', '2', '3', '3.2']);
      expect(list[1].grades.map((g) => '${g.grader}: ${g.grade}'), ['Grader A: Hasan', 'Grader B: Da\'if']);
      expect(list[2].translation, '');
      expect(hadithReference(_book, list[0]), 'Test Book 1');
    });

    test('downloads once, checks the SHA-256, falls back to the next address, and removes', () async {
      final server = _FakeServer(bad: {'https://bad.example'});
      final store = MemoryHadithStore();
      final lib = HadithLibrary(index: index(), store: store, fetch: server.fetch, baseUrls: const ['https://bad.example', 'https://good.example']);
      expect(await lib.isDownloaded(_book, HadithLang.english), isFalse);
      final progress = <double>[];
      final v = await lib.open(_book, HadithLang.english, onProgress: progress.add);
      expect(progress.last, 1.0);
      expect(server.asked.where((u) => u.startsWith('https://good.example/editions/')), hasLength(2));
      expect(v.chapter(1).map((h) => h.label), ['1', '2']);
      expect(v.chapter(2).map((h) => h.label), ['3', '3.2']);
      expect(await lib.isDownloaded(_book, HadithLang.english), isTrue);

      server.asked.clear();
      await lib.open(_book, HadithLang.english);
      expect(server.asked, isEmpty, reason: 'the second open reads the phone');

      await lib.remove(_book);
      expect(await lib.isDownloaded(_book, HadithLang.english), isFalse);
    });

    test('a copy that does not match is never kept', () async {
      final store = MemoryHadithStore();
      final lib = HadithLibrary(index: index(), store: store, fetch: _FakeServer(bad: {'https://bad.example'}).fetch, baseUrls: const ['https://bad.example']);
      await expectLater(lib.open(_book, HadithLang.english), throwsA(isA<StateError>()));
      expect(await store.has('ara-testbook.min.json'), isFalse);
    });

    test('search by number or by words, Arabic without harakat', () {
      final v = HadithVolume(_book, HadithLang.english, parseHadithEditions(_ara, _eng));
      expect(v.search('2').map((h) => h.label), ['2']);
      expect(v.search('3').map((h) => h.label), ['3', '3.2']);
      expect(v.search('3.2').map((h) => h.label), ['3.2']);
      expect(v.search('PATIENCE').map((h) => h.label), ['1']);
      expect(v.search('اثنان').map((h) => h.label), ['2']);
      expect(stripHarakat('سَمِعْتُ'), 'سمعت');
      expect(v.search('nothing like this'), isEmpty);
    });

    test('the Admin address must be https', () {
      expect(cleanHadithBaseUrl(' https://x.example/hadith/ '), 'https://x.example/hadith');
      expect(cleanHadithBaseUrl('http://x.example'), isNull);
      expect(cleanHadithBaseUrl('https://a b.example'), isNull);
      expect(cleanHadithBaseUrl('not a url'), isNull);
      expect(hadithSize(23800000), '23.8 MB');
      expect(hadithSize(81191), '82 KB');
    });

    test('bookmarks are kept on the phone', () async {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      c.read(hadithBookmarksProvider);
      await c.read(hadithBookmarksProvider.notifier).toggle('bukhari', 1);
      await c.read(hadithBookmarksProvider.notifier).toggle('nawawi', 3.2);
      expect(c.read(hadithBookmarksProvider), ['nawawi:3.2', 'bukhari:1']);
      expect((await SharedPreferences.getInstance()).getStringList('hadith.bookmarks'), ['nawawi:3.2', 'bukhari:1']);
      await c.read(hadithBookmarksProvider.notifier).toggle('bukhari', 1);
      expect(c.read(hadithBookmarksProvider), ['nawawi:3.2']);
    });
  });

  group('screens at 360 x 780', () {
    late _FakeServer server;
    late HadithStore store;
    late HadithIndex real;
    setUpAll(() async {
      real = HadithIndex.fromJson(jsonDecode(await rootBundle.loadString(hadithIndexAsset)) as Map<String, dynamic>);
    });

    Future<void> pump(WidgetTester tester, Widget home, {HadithSettingsRepository? settings}) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      server = _FakeServer();
      store = MemoryHadithStore();
      await tester.pumpWidget(ProviderScope(
        overrides: [
          hadithIndexProvider.overrideWith((ref) async => HadithIndex(commit: 'c', books: [_book, real.book('nawawi')!])),
          hadithStoreProvider.overrideWithValue(store),
          hadithFetchProvider.overrideWithValue(server.fetch),
          hadithSettingsRepositoryProvider.overrideWithValue(settings ?? DemoHadithSettingsRepository()),
        ],
        child: MaterialApp(theme: RattilTheme.light(), home: home),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('book list, download sheet, chapters, list and a hadith page with bookmark', (tester) async {
      await pump(tester, const HadithLibraryScreen());
      expect(find.byKey(const ValueKey('hadith-of-the-day')), findsOneWidget);
      expect(find.text('Test Book'), findsOneWidget);
      expect(find.textContaining('3 hadith · '), findsOneWidget);
      expect(find.textContaining('42 hadith · In the app'), findsOneWidget);
      expect(find.text('Riyad as-Salihin'), findsOneWidget);

      // Not on the phone: the sheet shows the size, then downloads and opens.
      await tester.tap(find.text('Test Book'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('hadith-sheet-size')), findsOneWidget);
      expect(find.textContaining('Arabic and English · '), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('hadith-download-go')));
      await tester.pumpAndSettle();
      expect(await store.has('eng-testbook.min.json'), isTrue);

      expect(find.byKey(const ValueKey('hadith-chapter-1')), findsOneWidget);
      expect(find.text('First chapter'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('hadith-search')), 'patience');
      await tester.pumpAndSettle();
      expect(find.text('Test Book 1'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('hadith-search')), '');
      await tester.pumpAndSettle();

      await tester.tap(find.text('First chapter'));
      await tester.pumpAndSettle();
      expect(find.text('Test Book 2'), findsOneWidget);
      await tester.tap(find.text('Test Book 2'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('hadith-arabic')), findsOneWidget);
      expect(find.text('Translation two'), findsOneWidget);
      expect(find.text('Hasan'), findsOneWidget);
      expect(find.text('Grader B'), findsOneWidget);
      expect(find.text('English translation by A Translator'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('hadith-bookmark')));
      await tester.pumpAndSettle();
      expect(find.text('Saved'), findsOneWidget);
      // Next and Previous stay within the chapter (1 and 2).
      expect(tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.chevron_right)).onPressed, isNull);
      await tester.tap(find.byTooltip('Previous hadith'));
      await tester.pumpAndSettle();
      expect(find.text('Translation one about patience'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a downloaded book offers Remove', (tester) async {
      await pump(tester, const HadithLibraryScreen());
      await tester.tap(find.byKey(const ValueKey('hadith-download-testbook')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('hadith-download-go')));
      await tester.pumpAndSettle();
      expect(find.textContaining('On this phone'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('hadith-download-testbook')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('hadith-remove')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();
      expect(await store.has('ara-testbook.min.json'), isFalse);
      expect(find.textContaining('On this phone'), findsNothing);
    });

    testWidgets('without the licence on file the library is one Coming soon card; the Admin ticks it', (tester) async {
      final settings = DemoHadithSettingsRepository();
      await settings.setLicensed(false);
      await pump(tester, const Scaffold(body: HadithSourceAdminTile()), settings: settings);
      expect(tester.widget<SwitchListTile>(find.byKey(const ValueKey('hadith-licence-admin'))).value, isFalse);
      expect(find.text('The dataset\'s own copy (default)'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await pump(tester, const HadithLibraryScreen(), settings: settings);
      expect(find.byKey(const ValueKey('hadith-coming-soon')), findsOneWidget);
      expect(find.text('Test Book'), findsNothing);
      await settings.setLicensed(true);
      await tester.pumpWidget(const SizedBox());
      await pump(tester, const HadithLibraryScreen(), settings: settings);
      expect(find.byKey(const ValueKey('hadith-coming-soon')), findsNothing);
      expect(find.text('Test Book'), findsOneWidget);
    });

    testWidgets('a Nawawi hadith page in the bundled book', (tester) async {
      await pump(tester, const HadithPage(bookId: 'nawawi', number: 1));
      expect(find.text('40 Hadith of an-Nawawi 1'), findsWidgets);
      await tester.scrollUntilVisible(find.byKey(const ValueKey('hadith-share')), 300, scrollable: find.byType(Scrollable).first);
      expect(find.byKey(const ValueKey('hadith-copy')), findsOneWidget);
      expect(find.byKey(const ValueKey('hadith-share')), findsOneWidget);
      expect(server.asked, isEmpty);
      expect(tester.takeException(), isNull);
    });
  });
}
