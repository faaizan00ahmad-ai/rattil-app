import 'dart:convert';
import 'dart:io' as io;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../core/config.dart';
import 'companion/companion_repository.dart';

/// Files the Quran side downloads once and keeps on the phone: the printed
/// mushaf pages (KFGQPC QCF v2 page fonts and their line layout) and the
/// translations. Nothing is bundled but the list of files with their sizes
/// and SHA-256 (assets/quran_mushaf/manifest.json); a downloaded file whose
/// bytes differ is refused, so what is shown is always exactly the file
/// recorded in assets/quran/MUSHAF_SOURCE.md.
const quranManifestAsset = 'assets/quran_mushaf/manifest.json';

/// The storage bucket the academy hosts the files in (public read; only the
/// service role writes, see the migration and scripts/upload_quran_mushaf.sh).
const quranMushafBucket = 'quran-mushaf';

class QuranFileInfo {
  const QuranFileInfo(this.bytes, this.sha256);
  final int bytes;
  final String sha256;
}

class TranslationInfo {
  const TranslationInfo({required this.id, required this.language, required this.name, required this.by, required this.file});
  final String id;

  /// ContentLanguage code: en, ur, hi.
  final String language;
  final String name;
  final String by;
  final String file;
}

class QuranManifest {
  QuranManifest({required this.files, required this.upstream, required this.pageStarts, required this.translations});

  final Map<String, QuranFileInfo> files;

  /// Path prefix -> the pinned public copy the files were taken from.
  final Map<String, String> upstream;

  /// For each page 1-604, the first ayah on it (surah, ayah).
  final List<(int, int)> pageStarts;
  final List<TranslationInfo> translations;

  factory QuranManifest.fromJson(Map<String, dynamic> j) => QuranManifest(
        files: {
          for (final e in (j['files'] as Map).entries)
            e.key as String: QuranFileInfo(((e.value as List)[0] as num).toInt(), (e.value as List)[1] as String),
        },
        upstream: (j['upstream'] as Map).cast<String, String>(),
        pageStarts: [for (final p in (j['pageStarts'] as List).cast<List>()) ((p[0] as num).toInt(), (p[1] as num).toInt())],
        translations: [
          for (final t in (j['translations'] as List).cast<Map>())
            TranslationInfo(
              id: t['id'] as String,
              language: t['language'] as String,
              name: t['name'] as String,
              by: t['by'] as String,
              file: t['file'] as String,
            ),
        ],
      );

  static Future<QuranManifest> load(AssetBundle bundle) async =>
      QuranManifest.fromJson(jsonDecode(utf8.decode((await bundle.load(quranManifestAsset)).buffer.asUint8List())) as Map<String, dynamic>);

  int get pages => pageStarts.length;

  /// The mushaf page an ayah is on.
  int pageOf(int surah, int ayah) {
    var lo = 0, hi = pageStarts.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) ~/ 2;
      final (s, a) = pageStarts[mid];
      if (s < surah || (s == surah && a <= ayah)) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return lo + 1;
  }

  static String fontPath(int page) => 'v2/fonts/QCF2${page.toString().padLeft(3, '0')}.ttf';
  static String pagePath(int page) => 'v2/pages/page-${page.toString().padLeft(3, '0')}.json';
  static const basmalaFontPath = 'v2/fonts/QCF2BSML.ttf';

  /// The files one page needs (its font and its layout).
  List<String> pageFiles(int page) => [fontPath(page), pagePath(page)];

  /// Every file "Download all pages" fetches.
  List<String> get allPageFiles => [basmalaFontPath, for (var p = 1; p <= pages; p++) ...pageFiles(p)];

  int sizeOf(Iterable<String> paths) => paths.fold(0, (s, p) => s + (files[p]?.bytes ?? 0));

  /// Where [path] is fetched from: the academy's copy at [baseUrl], or the
  /// pinned public copy when there is no base URL (demo mode).
  Uri urlFor(String path, String baseUrl) {
    final base = baseUrl.trim();
    if (base.isNotEmpty) return Uri.parse('${base.endsWith('/') ? base.substring(0, base.length - 1) : base}/$path');
    for (final e in upstream.entries) {
      if (path.startsWith(e.key)) return Uri.parse('${e.value}${path.substring(e.key.length)}');
    }
    throw ArgumentError('No source for $path');
  }
}

final quranManifestProvider = FutureProvider<QuranManifest>((ref) => QuranManifest.load(rootBundle));

/// The project's own bucket when there is a server; demo mode reads the
/// pinned public copies.
String defaultMushafBaseUrl() =>
    AppConfig.hasBackend ? '${AppConfig.supabaseUrl}/storage/v1/object/public/$quranMushafBucket' : '';

/// The Admin's base URL (Settings, Read side), or the default.
final quranFilesBaseUrlProvider = Provider<String>((ref) {
  final set = ref.watch(companionProvider).value?.readSide.mushafBaseUrl ?? '';
  return set.trim().isNotEmpty ? set.trim() : defaultMushafBaseUrl();
});

// ------------------------------------------------------------------ cache
/// Where downloaded files are kept on the phone.
abstract class QuranFileCache {
  /// Removes every kept file under [prefix] (e.g. 'v2/').
  Future<void> remove(String prefix);
  Future<Uint8List?> read(String path);
  Future<void> write(String path, Uint8List bytes);
  Future<bool> has(String path);
}

class MemoryQuranFileCache implements QuranFileCache {
  final _files = <String, Uint8List>{};
  @override
  Future<Uint8List?> read(String path) async => _files[path];
  @override
  Future<void> write(String path, Uint8List bytes) async => _files[path] = bytes;
  @override
  Future<bool> has(String path) async => _files.containsKey(path);
  @override
  Future<void> remove(String prefix) async => _files.removeWhere((k, _) => k.startsWith(prefix));
}

/// Files under the app's support folder (kept until the app is removed).
class DiskQuranFileCache implements QuranFileCache {
  Future<io.Directory?>? _dir;

  /// Where files are kept; null when the phone gives no folder (then they
  /// are kept for this run only).
  Future<io.Directory?> get _root => _dir ??= getApplicationSupportDirectory()
      .then<io.Directory?>((d) => io.Directory('${d.path}/quran_downloads'))
      .catchError((Object _) => null);
  final _memory = MemoryQuranFileCache();

  Future<io.File?> _file(String path) async {
    final root = await _root;
    return root == null ? null : io.File('${root.path}/$path');
  }

  @override
  Future<Uint8List?> read(String path) async {
    final f = await _file(path);
    if (f == null) return _memory.read(path);
    return await f.exists() ? f.readAsBytes() : null;
  }

  @override
  Future<void> write(String path, Uint8List bytes) async {
    final f = await _file(path);
    if (f == null) return _memory.write(path, bytes);
    await f.parent.create(recursive: true);
    final tmp = io.File('${f.path}.part');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(f.path);
  }

  @override
  Future<bool> has(String path) async {
    final f = await _file(path);
    return f == null ? _memory.has(path) : f.exists();
  }

  @override
  Future<void> remove(String prefix) async {
    await _memory.remove(prefix);
    final root = await _root;
    if (root == null) return;
    final d = io.Directory('${root.path}/$prefix');
    if (await d.exists()) await d.delete(recursive: true);
  }
}

final quranFileCacheProvider = Provider<QuranFileCache>((ref) => kIsWeb ? MemoryQuranFileCache() : DiskQuranFileCache());

/// Fetches a file's bytes (tests give a fake that reads fixtures).
typedef QuranFetch = Future<Uint8List> Function(Uri url);

Future<Uint8List> _httpFetch(Uri url) async {
  final r = await http.get(url).timeout(const Duration(seconds: 60));
  if (r.statusCode != 200) throw QuranDownloadError('The server answered ${r.statusCode}.');
  return r.bodyBytes;
}

final quranFetchProvider = Provider<QuranFetch>((ref) => _httpFetch);

/// Could not download: no connection, or the host refused.
class QuranDownloadError implements Exception {
  const QuranDownloadError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// A downloaded file was not the recorded one; it is not kept.
class QuranChecksumError implements Exception {
  const QuranChecksumError(this.path);
  final String path;
  @override
  String toString() => 'The downloaded file $path is not the checked copy, so it was not used.';
}

/// Gets files: from the phone when already downloaded, else downloads,
/// checks the SHA-256 and keeps them.
class QuranFiles {
  QuranFiles({required this.manifest, required this.cache, required this.fetch, required this.baseUrl});
  final QuranManifest manifest;
  final QuranFileCache cache;
  final QuranFetch fetch;
  final String baseUrl;

  Future<bool> has(String path) => cache.has(path);

  Future<Uint8List> get(String path) async {
    final cached = await cache.read(path);
    if (cached != null) return cached;
    final info = manifest.files[path];
    if (info == null) throw ArgumentError('Unknown file $path');
    Uint8List bytes;
    try {
      bytes = await fetch(manifest.urlFor(path, baseUrl));
    } on QuranDownloadError {
      rethrow;
    } catch (e) {
      throw QuranDownloadError('$e');
    }
    if (bytes.length != info.bytes || sha256.convert(bytes).toString() != info.sha256) throw QuranChecksumError(path);
    await cache.write(path, bytes);
    return bytes;
  }
}

final quranFilesProvider = FutureProvider<QuranFiles>((ref) async => QuranFiles(
      manifest: await ref.watch(quranManifestProvider.future),
      cache: ref.watch(quranFileCacheProvider),
      fetch: ref.watch(quranFetchProvider),
      baseUrl: ref.watch(quranFilesBaseUrlProvider),
    ));

/// Plain words for a failed download.
String downloadProblem(Object e) => e is QuranChecksumError
    ? 'The download did not match the checked copy, so it was not used. Try again later.'
    : 'Connect to the internet once to download this page.';

/// "2.0 MB", "212 MB".
String megabytes(int bytes) {
  final mb = bytes / (1024 * 1024);
  return mb >= 10 ? '${mb.round()} MB' : '${mb.toStringAsFixed(1)} MB';
}
