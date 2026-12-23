import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config.dart';
import '../../core/session.dart';
import 'hadith_store.dart';

// The hadith books (see assets/hadith/SOURCE.md). Nobody types, edits or
// generates hadith text, translations or grades: each book is the dataset's
// own file at a pinned commit, checked against its SHA-256 after download.

/// The dataset commit every file comes from (also in assets/hadith/index.json).
const hadithDatasetCommit = 'df57907be35291c91ad6a6691180e22ca9920784';

/// The dataset's own CDN, pinned to [hadithDatasetCommit]. The Admin can
/// point the app at another copy (for example the academy's storage).
const defaultHadithBaseUrl = 'https://cdn.jsdelivr.net/gh/fawazahmed0/hadith-api@$hadithDatasetCommit';

/// Always tried after the Admin's address: GitHub's raw files at the same
/// commit (the dataset's README asks apps to keep a fallback).
const fallbackHadithBaseUrl = 'https://raw.githubusercontent.com/fawazahmed0/hadith-api/$hadithDatasetCommit';

/// app_settings key for the Admin's base address.
const hadithBaseUrlKey = 'hadith_base_url';

/// app_settings key: the Admin has the permission for the hadith text and
/// translations on file (Q-12). Off: a live build shows "Coming soon".
const hadithLicenceKey = 'hadith_licence_on_file';

const hadithIndexAsset = 'assets/hadith/index.json';

/// Not in the dataset: no openly licensed copy was found (SOURCE.md).
const hadithNotYetAdded = ['Riyad as-Salihin'];

/// The translation shown under the Arabic. The dataset has no Hindi
/// edition of these books.
enum HadithLang {
  english('eng', 'English'),
  urdu('urd', 'Urdu');

  const HadithLang(this.code, this.label);
  final String code;
  final String label;
}

class HadithEditionInfo {
  const HadithEditionInfo({required this.file, required this.bytes, required this.sha256, this.translator});
  final String file;
  final int bytes;
  final String sha256;
  final String? translator;

  static HadithEditionInfo fromJson(Map<String, dynamic> j) => HadithEditionInfo(
    file: j['file'] as String,
    bytes: (j['bytes'] as num).toInt(),
    sha256: j['sha256'] as String,
    translator: j['translator'] as String?,
  );
}

class HadithChapterInfo {
  const HadithChapterInfo(this.number, this.name, this.first, this.last, this.count);
  final int number;
  final String name;
  final num first;
  final num last;
  final int count;

  bool holds(num n) => n >= first && n <= last;
}

class HadithBookInfo {
  const HadithBookInfo({required this.id, required this.title, required this.count, required this.editions, required this.chapters});
  final String id;
  final String title;
  final int count;

  /// By language code: ara, eng, urd.
  final Map<String, HadithEditionInfo> editions;
  final List<HadithChapterInfo> chapters;

  /// Shipped with the app (the 40 Hadith of an-Nawawi).
  bool get bundled => id == 'nawawi';

  List<HadithLang> get languages => [for (final l in HadithLang.values) if (editions.containsKey(l.code)) l];

  /// The translation to show: [want] when this book has it, else English.
  HadithLang langFor(HadithLang want) => editions.containsKey(want.code) ? want : HadithLang.english;

  HadithEditionInfo get arabic => editions['ara']!;

  /// The files a reader needs: the Arabic and one translation.
  List<HadithEditionInfo> files(HadithLang want) => [arabic, editions[langFor(want).code]!];

  int downloadBytes(HadithLang want) => files(want).fold(0, (s, e) => s + e.bytes);

  HadithChapterInfo? chapterOf(num n) => chapters.where((c) => c.holds(n)).firstOrNull;

  static HadithBookInfo fromJson(Map<String, dynamic> j) => HadithBookInfo(
    id: j['id'] as String,
    title: j['title'] as String,
    count: (j['count'] as num).toInt(),
    editions: {
      for (final e in (j['editions'] as Map<String, dynamic>).entries) e.key: HadithEditionInfo.fromJson(e.value as Map<String, dynamic>),
    },
    chapters: [
      for (final c in (j['chapters'] as List).cast<List>())
        HadithChapterInfo((c[0] as num).toInt(), c[1] as String, c[2] as num, c[3] as num, (c[4] as num).toInt()),
    ],
  );
}

class HadithIndex {
  const HadithIndex({required this.commit, required this.books});
  final String commit;
  final List<HadithBookInfo> books;

  HadithBookInfo? book(String id) => books.where((b) => b.id == id).firstOrNull;

  static HadithIndex fromJson(Map<String, dynamic> j) => HadithIndex(
    commit: j['commit'] as String,
    books: [for (final b in (j['books'] as List)) HadithBookInfo.fromJson(b as Map<String, dynamic>)],
  );
}

class HadithGrade {
  const HadithGrade(this.grader, this.grade);
  final String grader;
  final String grade;
}

class HadithEntry {
  const HadithEntry({required this.number, required this.arabic, required this.translation, this.grades = const []});

  /// The dataset's hadith number (some have a part: 402.2).
  final num number;
  final String arabic;

  /// '' when the edition has no text for this hadith.
  final String translation;
  final List<HadithGrade> grades;

  String get label => hadithNumberLabel(number);
}

/// "1", "402.2".
String hadithNumberLabel(num n) => n == n.truncate() ? '${n.toInt()}' : '$n';

/// "Sahih al-Bukhari 1".
String hadithReference(HadithBookInfo book, HadithEntry h) => '${book.title} ${h.label}';

/// "14.2 MB", "81 KB".
String hadithSize(int bytes) => bytes >= 1000000 ? '${(bytes / 1000000).toStringAsFixed(1)} MB' : '${(bytes / 1000).ceil()} KB';

/// One book in one translation, ready to read.
class HadithVolume {
  HadithVolume(this.book, this.lang, this.entries) {
    for (final h in entries) {
      final c = book.chapterOf(h.number)?.number;
      if (c != null) (_byChapter[c] ??= []).add(h);
    }
  }
  final HadithBookInfo book;
  final HadithLang lang;
  final List<HadithEntry> entries;
  final _byChapter = <int, List<HadithEntry>>{};

  List<HadithEntry> chapter(int number) => _byChapter[number] ?? const [];

  HadithEntry? find(num number) => entries.where((h) => h.number == number).firstOrNull;

  /// By number ("1", "402.2") or by words in the translation or the Arabic
  /// (ignoring harakat). At most [limit] results.
  List<HadithEntry> search(String query, {int limit = 100}) {
    final q = query.trim();
    if (q.isEmpty) return const [];
    final n = num.tryParse(q);
    if (n != null) return [...entries.where((h) => h.number == n || h.number.truncate() == n)].take(limit).toList();
    final lower = q.toLowerCase();
    final arabic = stripHarakat(q);
    return entries
        .where((h) => h.translation.toLowerCase().contains(lower) || (arabic.isNotEmpty && stripHarakat(h.arabic).contains(arabic)))
        .take(limit)
        .toList();
  }
}

/// Arabic without harakat and tatweel, for search.
String stripHarakat(String s) => s.replaceAll(RegExp('[\u064B-\u0652\u0670\u0640]'), '');

/// Joins the Arabic edition and the translation by hadith number. Grades
/// come from the translation's file (the dataset puts them in each edition).
List<HadithEntry> parseHadithEditions(Uint8List arabic, Uint8List translation) {
  List<Map<String, dynamic>> list(Uint8List b) => ((jsonDecode(utf8.decode(b)) as Map<String, dynamic>)['hadiths'] as List).cast<Map<String, dynamic>>();
  final tr = {for (final h in list(translation)) h['hadithnumber'] as num: h};
  return [
    for (final a in list(arabic))
      if ('${a['text']}'.trim().isNotEmpty || '${tr[a['hadithnumber']]?['text'] ?? ''}'.trim().isNotEmpty)
        HadithEntry(
          number: a['hadithnumber'] as num,
          arabic: '${a['text'] ?? ''}',
          translation: '${tr[a['hadithnumber']]?['text'] ?? ''}',
          grades: [
            for (final g in ((tr[a['hadithnumber']]?['grades'] ?? a['grades'] ?? const []) as List).cast<Map<String, dynamic>>())
              HadithGrade('${g['name'] ?? ''}', '${g['grade'] ?? ''}'),
          ],
        ),
  ];
}

List<HadithEntry> _parseInIsolate((Uint8List, Uint8List) files) => parseHadithEditions(files.$1, files.$2);

/// Downloads [uri], reporting bytes as they arrive (tests replace it).
typedef HadithFetch = Future<Uint8List> Function(Uri uri, void Function(int received) onBytes);

Future<Uint8List> _httpFetch(Uri uri, void Function(int received) onBytes) async {
  final client = http.Client();
  try {
    final r = await client.send(http.Request('GET', uri)).timeout(const Duration(seconds: 30));
    if (r.statusCode != 200) throw StateError('The book could not be downloaded (${r.statusCode}).');
    final out = BytesBuilder(copy: false);
    await for (final chunk in r.stream.timeout(const Duration(seconds: 60))) {
      out.add(chunk);
      onBytes(out.length);
    }
    return out.takeBytes();
  } finally {
    client.close();
  }
}

/// Opens books: from the app (40 Nawawi), from the phone, or by download.
class HadithLibrary {
  HadithLibrary({required this.index, required this.store, required this.fetch, required this.baseUrls, AssetBundle? bundle})
    : _bundle = bundle ?? rootBundle;
  final HadithIndex index;
  final HadithStore store;
  final HadithFetch fetch;

  /// Tried in order.
  final List<String> baseUrls;
  final AssetBundle _bundle;

  String _name(HadithEditionInfo e) => '${e.file}.min.json';

  /// On the phone (or shipped with the app) in this translation.
  Future<bool> isDownloaded(HadithBookInfo book, HadithLang lang) async {
    if (book.bundled) return true;
    for (final e in book.files(lang)) {
      if (!await store.has(_name(e))) return false;
    }
    return true;
  }

  Future<Uint8List> _file(HadithEditionInfo e, {void Function(int received)? onBytes, bool bundled = false}) async {
    if (bundled) {
      final d = await _bundle.load('assets/hadith/${_name(e)}');
      return d.buffer.asUint8List(d.offsetInBytes, d.lengthInBytes);
    }
    final kept = await store.read(_name(e));
    if (kept != null && sha256.convert(kept).toString() == e.sha256) return kept;
    Object? last;
    for (final base in baseUrls) {
      try {
        final bytes = await fetch(Uri.parse('$base/editions/${_name(e)}'), onBytes ?? (_) {});
        if (sha256.convert(bytes).toString() != e.sha256) {
          last = StateError('The download did not match the book. Try again.');
          continue;
        }
        await store.write(_name(e), bytes);
        return bytes;
      } catch (err) {
        last = err;
      }
    }
    throw last ?? StateError('The book could not be downloaded.');
  }

  /// Downloads what is missing (reporting progress from 0 to 1) and reads
  /// the book.
  Future<HadithVolume> open(HadithBookInfo book, HadithLang want, {void Function(double progress)? onProgress}) async {
    final lang = book.langFor(want);
    final files = book.files(lang);
    final total = files.fold<int>(0, (s, e) => s + e.bytes);
    var done = 0;
    final bytes = <Uint8List>[];
    for (final e in files) {
      final b = await _file(e, bundled: book.bundled, onBytes: (n) => onProgress?.call(((done + n) / total).clamp(0, 1)));
      done += e.bytes;
      onProgress?.call((done / total).clamp(0, 1));
      bytes.add(b);
    }
    // Big books are parsed off the main thread; small ones (40 Nawawi) at once.
    final entries = total > 500000 ? await compute(_parseInIsolate, (bytes[0], bytes[1])) : parseHadithEditions(bytes[0], bytes[1]);
    return HadithVolume(book, lang, entries);
  }

  /// Frees the space a downloaded book takes (all its translations).
  Future<void> remove(HadithBookInfo book) async {
    for (final e in book.editions.values) {
      await store.delete(_name(e));
    }
  }
}

/// A URL the app may download books from: https, no spaces, no trailing slash.
String? cleanHadithBaseUrl(String raw) {
  var s = raw.trim();
  while (s.endsWith('/')) {
    s = s.substring(0, s.length - 1);
  }
  final u = Uri.tryParse(s);
  if (u == null || u.scheme != 'https' || u.host.isEmpty || s.contains(' ') || s.length > 300) return null;
  return s;
}

// ------------------------------------------------------------------ settings

/// The Admin's base address for the books.
abstract class HadithSettingsRepository {
  Future<String> baseUrl();
  Future<void> setBaseUrl(String url);

  /// Whether the books may show (B-264): always in demo mode; in a live
  /// build only once the Admin records the licence. Guests cannot read
  /// app_settings, so they see "Coming soon" in a live build.
  Future<bool> licensed();
  Future<void> setLicensed(bool on);
}

/// Signed-in people read it from app_settings; guests (who cannot) use the
/// default. Only the Admin can write it (RLS on app_settings).
class SupabaseHadithSettingsRepository implements HadithSettingsRepository {
  SupabaseClient get _db => Supabase.instance.client;

  @override
  Future<String> baseUrl() async {
    if (_db.auth.currentUser == null) return defaultHadithBaseUrl;
    try {
      final row = await _db.from('app_settings').select('value').eq('key', hadithBaseUrlKey).maybeSingle();
      final v = row?['value'];
      return v is String ? cleanHadithBaseUrl(v) ?? defaultHadithBaseUrl : defaultHadithBaseUrl;
    } catch (_) {
      return defaultHadithBaseUrl;
    }
  }

  @override
  Future<void> setBaseUrl(String url) async {
    final clean = cleanHadithBaseUrl(url);
    if (clean == null) throw StateError('Enter an https address.');
    await _db.from('app_settings').upsert({'key': hadithBaseUrlKey, 'value': clean, 'updated_at': DateTime.now().toUtc().toIso8601String()});
  }

  @override
  Future<bool> licensed() async {
    if (_db.auth.currentUser == null) return false;
    final row = await _db.from('app_settings').select('value').eq('key', hadithLicenceKey).maybeSingle();
    return row?['value'] == true;
  }

  @override
  Future<void> setLicensed(bool on) =>
      _db.from('app_settings').upsert({'key': hadithLicenceKey, 'value': on, 'updated_at': DateTime.now().toUtc().toIso8601String()});
}

class DemoHadithSettingsRepository implements HadithSettingsRepository {
  static const _key = 'hadith.demo.baseUrl';

  @override
  Future<String> baseUrl() async => (await SharedPreferences.getInstance()).getString(_key) ?? defaultHadithBaseUrl;

  @override
  Future<void> setBaseUrl(String url) async {
    final clean = cleanHadithBaseUrl(url);
    if (clean == null) throw StateError('Enter an https address.');
    await (await SharedPreferences.getInstance()).setString(_key, clean);
  }

  /// Demo mode shows the books (marked as needing the licence in SOURCE.md).
  @override
  Future<bool> licensed() async => (await SharedPreferences.getInstance()).getBool('hadith.demo.licensed') ?? true;

  @override
  Future<void> setLicensed(bool on) async => (await SharedPreferences.getInstance()).setBool('hadith.demo.licensed', on);
}

final hadithSettingsRepositoryProvider = Provider<HadithSettingsRepository>((ref) {
  final user = ref.watch(sessionProvider);
  final demo = user?.demo ?? !AppConfig.hasBackend;
  return demo ? DemoHadithSettingsRepository() : SupabaseHadithSettingsRepository();
});

final hadithBaseUrlProvider = FutureProvider<String>((ref) => ref.watch(hadithSettingsRepositoryProvider).baseUrl());

final hadithLicensedProvider = FutureProvider<bool>((ref) => ref.watch(hadithSettingsRepositoryProvider).licensed());

// ------------------------------------------------------------------ providers

final hadithIndexProvider = FutureProvider<HadithIndex>((ref) async {
  final raw = await rootBundle.loadString(hadithIndexAsset);
  return HadithIndex.fromJson(jsonDecode(raw) as Map<String, dynamic>);
});

final hadithStoreProvider = Provider<HadithStore>((ref) => createHadithStore());
final hadithFetchProvider = Provider<HadithFetch>((ref) => _httpFetch);

final hadithLibraryProvider = FutureProvider<HadithLibrary>((ref) async {
  final index = await ref.watch(hadithIndexProvider.future);
  String base;
  try {
    base = await ref.watch(hadithBaseUrlProvider.future);
  } catch (_) {
    base = defaultHadithBaseUrl;
  }
  return HadithLibrary(
    index: index,
    store: ref.watch(hadithStoreProvider),
    fetch: ref.watch(hadithFetchProvider),
    baseUrls: {base, defaultHadithBaseUrl, fallbackHadithBaseUrl}.toList(),
  );
});

/// One book in the person's translation. Downloads it if needed (the
/// screens show the download sheet first, with progress).
final hadithVolumeProvider = FutureProvider.family<HadithVolume, (String, HadithLang)>((ref, key) async {
  final lib = await ref.watch(hadithLibraryProvider.future);
  final book = lib.index.book(key.$1);
  if (book == null) throw StateError('This book is not in the library.');
  return lib.open(book, key.$2);
});

/// The books on the phone in the person's translation (40 Nawawi always).
final hadithDownloadedProvider = FutureProvider<Set<String>>((ref) async {
  final lib = await ref.watch(hadithLibraryProvider.future);
  final lang = ref.watch(hadithLangProvider);
  return {
    for (final b in lib.index.books)
      if (await lib.isDownloaded(b, lang)) b.id,
  };
});

const _langKey = 'hadith.lang';

class HadithLangController extends Notifier<HadithLang> {
  @override
  HadithLang build() {
    unawaited(SharedPreferences.getInstance().then((p) {
      final saved = HadithLang.values.where((l) => l.code == p.getString(_langKey)).firstOrNull;
      if (saved != null && ref.mounted) state = saved;
    }));
    return HadithLang.english;
  }

  Future<void> set(HadithLang lang) async {
    state = lang;
    await (await SharedPreferences.getInstance()).setString(_langKey, lang.code);
  }
}

final hadithLangProvider = NotifierProvider<HadithLangController, HadithLang>(HadithLangController.new);

/// "bukhari:1" for each saved hadith, newest first.
class HadithBookmarks extends Notifier<List<String>> {
  static const _key = 'hadith.bookmarks';

  @override
  List<String> build() {
    unawaited(SharedPreferences.getInstance().then((p) {
      if (ref.mounted) state = p.getStringList(_key) ?? const [];
    }));
    return const [];
  }

  static String keyOf(String book, num number) => '$book:${hadithNumberLabel(number)}';

  bool has(String book, num number) => state.contains(keyOf(book, number));

  Future<void> toggle(String book, num number) async {
    final k = keyOf(book, number);
    state = state.contains(k) ? [...state.where((x) => x != k)] : [k, ...state];
    await (await SharedPreferences.getInstance()).setStringList(_key, state);
  }
}

final hadithBookmarksProvider = NotifierProvider<HadithBookmarks, List<String>>(HadithBookmarks.new);

/// Hadith of the day: one of the 40 Hadith of an-Nawawi (shipped with the
/// app, so it works offline), the same all day and the next one tomorrow.
HadithEntry hadithOfTheDay(List<HadithEntry> nawawi, DateTime day) {
  final days = DateTime.utc(day.year, day.month, day.day).difference(DateTime.utc(2024)).inDays;
  return nawawi[days % nawawi.length];
}
