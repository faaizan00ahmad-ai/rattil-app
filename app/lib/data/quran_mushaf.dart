import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/session.dart';
import 'quran_downloads.dart';

/// The printed Madani mushaf, page by page (KFGQPC QCF v2: 604 pages, 15
/// lines, one font per page whose glyphs are the printed words). The glyph
/// codes and line layout are downloaded unchanged; this only reads them.

/// One printed word (or a word with its ayah-end mark).
class MushafWord {
  const MushafWord({required this.surah, required this.ayah, required this.glyphs});
  final int surah;
  final int ayah;

  /// The word's characters in the page font, as in the file (spaces between
  /// a word and its ayah mark removed: the font's glyphs carry their own).
  final String glyphs;
}

enum MushafLineKind { surahHeader, basmala, text }

class MushafLine {
  const MushafLine({required this.kind, this.surah = 0, this.header = '', this.glyphs = '', this.words = const []});
  final MushafLineKind kind;

  /// For a surah header.
  final int surah;
  final String header;

  /// For the Basmala line (in the Basmala font).
  final String glyphs;
  final List<MushafWord> words;
}

class MushafPage {
  const MushafPage({required this.number, required this.lines});
  final int number;
  final List<MushafLine> lines;

  static const linesPerPage = 15;

  String get fontFamily => mushafFontFamily(number);

  /// The ayahs on the page, in order.
  List<(int, int)> get ayahs {
    final out = <(int, int)>[];
    for (final l in lines) {
      for (final w in l.words) {
        if (out.isEmpty || out.last != (w.surah, w.ayah)) out.add((w.surah, w.ayah));
      }
    }
    return out;
  }

  bool get hasBasmala => lines.any((l) => l.kind == MushafLineKind.basmala);

  factory MushafPage.fromJson(Map<String, dynamic> j) => MushafPage(
        number: (j['page'] as num).toInt(),
        lines: [
          for (final l in (j['lines'] as List).cast<Map>())
            switch (l['type']) {
              'surah-header' => MushafLine(
                  kind: MushafLineKind.surahHeader,
                  surah: int.parse('${l['surah']}'),
                  header: '${l['text'] ?? ''}',
                ),
              'basmala' => MushafLine(kind: MushafLineKind.basmala, glyphs: '${l['qpcV2'] ?? ''}'.replaceAll(' ', '')),
              _ => MushafLine(kind: MushafLineKind.text, words: [
                  for (final w in (l['words'] as List? ?? const []).cast<Map>())
                    () {
                      final loc = '${w['location']}'.split(':');
                      return MushafWord(
                        surah: int.parse(loc[0]),
                        ayah: int.parse(loc[1]),
                        glyphs: '${w['qpcV2'] ?? ''}'.replaceAll(' ', ''),
                      );
                    }(),
                ]),
            },
        ],
      );
}

String mushafFontFamily(int page) => 'QCF2_P${page.toString().padLeft(3, '0')}';
const mushafBasmalaFontFamily = 'QCF2_BSML';

/// Fonts already given to the engine in this run.
final _loadedFonts = <String>{};

Future<void> _loadFont(String family, Uint8List bytes) async {
  if (_loadedFonts.contains(family)) return;
  final loader = FontLoader(family)..addFont(Future.value(ByteData.sublistView(bytes)));
  await loader.load();
  _loadedFonts.add(family);
}

/// A page, its font loaded (downloaded first if needed).
final mushafPageProvider = FutureProvider.family<MushafPage, int>((ref, page) async {
  final files = await ref.watch(quranFilesProvider.future);
  final layout = await files.get(QuranManifest.pagePath(page));
  final font = await files.get(QuranManifest.fontPath(page));
  final p = MushafPage.fromJson(jsonDecode(utf8.decode(layout)) as Map<String, dynamic>);
  await _loadFont(p.fontFamily, font);
  if (p.hasBasmala) await _loadFont(mushafBasmalaFontFamily, await files.get(QuranManifest.basmalaFontPath));
  return p;
},
    // No silent retries: offline, the page says so at once and offers Retry.
    retry: (_, _) => null);

// ------------------------------------------------------------------ reading mode
/// How the Quran is read: ayah by ayah, or the printed page.
enum ReadingMode { text, mushaf }

const _modeKey = 'reader.mode';

class ReadingModeController extends Notifier<ReadingMode> {
  @override
  ReadingMode build() {
    unawaited(SharedPreferences.getInstance().then((p) {
      final v = ReadingMode.values.where((m) => m.name == p.getString(_modeKey)).firstOrNull;
      if (v != null && ref.mounted) state = v;
    }));
    return ReadingMode.text;
  }

  Future<void> set(ReadingMode m) async {
    state = m;
    await (await SharedPreferences.getInstance()).setString(_modeKey, m.name);
  }
}

final readingModeProvider = NotifierProvider<ReadingModeController, ReadingMode>(ReadingModeController.new);

/// The last mushaf page read (kept on the phone, per person).
class MushafPlaceController extends Notifier<int?> {
  String get _key => 'reader.${ref.read(sessionProvider)?.id ?? 'guest'}.mushafPage';

  @override
  int? build() {
    ref.watch(sessionProvider);
    unawaited(SharedPreferences.getInstance().then((p) {
      final v = p.getInt(_key);
      if (v != null && ref.mounted) state = v;
    }));
    return null;
  }

  Future<void> set(int page) async {
    state = page;
    await (await SharedPreferences.getInstance()).setInt(_key, page);
  }

  /// The stored page (also when [state] has not loaded yet).
  Future<int?> load() async => state ?? (await SharedPreferences.getInstance()).getInt(_key);
}

final mushafPlaceProvider = NotifierProvider<MushafPlaceController, int?>(MushafPlaceController.new);

// ------------------------------------------------------------------ download all
class MushafDownloadState {
  const MushafDownloadState({this.running = false, this.done = 0, this.total = 0, this.bytesDone = 0, this.bytesTotal = 0, this.error});
  final bool running;
  final int done;
  final int total;
  final int bytesDone;
  final int bytesTotal;
  final String? error;

  double get progress => total == 0 ? 0 : done / total;
  bool get finished => !running && total > 0 && done >= total && error == null;
}

/// Downloads every page not yet on the phone, three at a time; can be
/// cancelled (what is downloaded stays).
class MushafDownloadController extends Notifier<MushafDownloadState> {
  bool _cancel = false;

  @override
  MushafDownloadState build() => const MushafDownloadState();

  /// The files still to download and their size.
  Future<({List<String> paths, int bytes})> missing() async {
    final files = await ref.read(quranFilesProvider.future);
    final paths = <String>[
      for (final p in files.manifest.allPageFiles)
        if (!await files.has(p)) p,
    ];
    return (paths: paths, bytes: files.manifest.sizeOf(paths));
  }

  Future<void> start() async {
    if (state.running) return;
    _cancel = false;
    final files = await ref.read(quranFilesProvider.future);
    final todo = (await missing()).paths;
    state = MushafDownloadState(running: true, total: todo.length, bytesTotal: files.manifest.sizeOf(todo));
    var next = 0;
    Object? failed;
    Future<void> worker() async {
      while (!_cancel && failed == null && next < todo.length) {
        final path = todo[next++];
        try {
          await files.get(path);
          if (!ref.mounted) return;
          state = MushafDownloadState(
            running: true,
            total: state.total,
            done: state.done + 1,
            bytesTotal: state.bytesTotal,
            bytesDone: state.bytesDone + (files.manifest.files[path]?.bytes ?? 0),
          );
        } catch (e) {
          failed = e;
        }
      }
    }

    await Future.wait([worker(), worker(), worker()]);
    if (!ref.mounted) return;
    state = MushafDownloadState(
      total: state.total,
      done: state.done,
      bytesTotal: state.bytesTotal,
      bytesDone: state.bytesDone,
      error: failed == null ? (_cancel ? 'Stopped. The pages downloaded so far stay on this phone.' : null) : downloadProblem(failed!),
    );
  }

  void cancel() => _cancel = true;

  /// "Remove downloaded pages": frees the space (pages download again when opened).
  Future<void> removeAll() async {
    final files = await ref.read(quranFilesProvider.future);
    await files.cache.remove('v2/');
    if (ref.mounted) state = const MushafDownloadState();
  }
}

final mushafDownloadProvider = NotifierProvider<MushafDownloadController, MushafDownloadState>(MushafDownloadController.new);
