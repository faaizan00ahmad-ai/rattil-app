import 'dart:async';

import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../data/companion/quran_tools.dart';
import '../../data/quran_downloads.dart';
import '../../data/quran_mushaf.dart';
import '../../data/reader_repository.dart';
import '../../shared/text_dialog.dart';
import '../companion/quran_extras.dart';
import 'quran_audio.dart';
import 'quran_data.dart';
import 'quran_screens.dart';

/// The printed mushaf: 604 pages swiped like a book (page 1 on the right),
/// 15 lines each, pinch or double-tap to zoom, the ayah being recited
/// highlighted, and the last page remembered.

/// A two-way pill at the top of the Read tab and of a surah: how to read.
class ReadingModePill extends ConsumerWidget {
  const ReadingModePill({super.key, this.textLabel = 'Surah', this.mushafLabel = 'Page'});
  final String textLabel;
  final String mushafLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(readingModeProvider);
    return Padding(
      padding: const EdgeInsets.fromLTRB(pageGutter, 6, pageGutter, 4),
      child: SegmentedButton<ReadingMode>(
        key: const ValueKey('reading-mode'),
        segments: [
          ButtonSegment(value: ReadingMode.text, label: Text(textLabel)),
          ButtonSegment(value: ReadingMode.mushaf, label: Text(mushafLabel)),
        ],
        selected: {mode},
        showSelectedIcon: false,
        onSelectionChanged: (v) => ref.read(readingModeProvider.notifier).set(v.first),
      ),
    );
  }
}

/// The page to open: the last one read, else page 1.
int mushafStartPage(WidgetRef ref) => ref.read(mushafPlaceProvider) ?? 1;

/// Pages with a thin bar above them (page, juz, go to page, download all).
class MushafReader extends ConsumerStatefulWidget {
  const MushafReader({super.key, this.initialPage, this.onPage});

  /// null: the last page read.
  final int? initialPage;

  /// Told the page shown (at the start and after each turn).
  final ValueChanged<int>? onPage;

  @override
  ConsumerState<MushafReader> createState() => MushafReaderState();
}

class MushafReaderState extends ConsumerState<MushafReader> {
  late int _page = (widget.initialPage ?? mushafStartPage(ref)).clamp(1, quranPages);
  late final _pages = PageController(initialPage: _page - 1);
  Offset? _swipeStart;
  int _pointers = 0;
  bool _zoomed = false;

  int get page => _page;

  @override
  void initState() {
    super.initState();
    if (widget.initialPage != null || ref.read(mushafPlaceProvider) != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _remember(_page));
      return;
    }
    // The last page read may still be loading: open it once known.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(ref.read(mushafPlaceProvider.notifier).load().then((p) {
        if (!mounted) return;
        if (p != null && p != _page && _page == 1) {
          goTo(p);
        } else {
          unawaited(_remember(_page));
        }
      }));
    });
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void goTo(int page) {
    if (_pages.hasClients) _pages.jumpToPage(page.clamp(1, quranPages) - 1);
  }

  Future<void> _remember(int page) async {
    if (!mounted) return;
    widget.onPage?.call(page);
    unawaited(ref.read(mushafPlaceProvider.notifier).set(page));
    final manifest = ref.read(quranManifestProvider).value;
    if (manifest == null) return;
    final (s, a) = manifest.pageStarts[page - 1];
    try {
      await ref.read(readerRepositoryProvider).savePlace(AyahRef(s, a));
      if (mounted) ref.invalidate(readingPlaceProvider);
    } catch (_) {
      // Kept on the phone; the server copy follows next time.
    }
  }

  /// Turns to the page of the ayah being recited.
  void _follow(QuranAudioState? before, QuranAudioState now) {
    if (now.surah == null || now.ayah == null || (before?.surah == now.surah && before?.ayah == now.ayah)) return;
    final manifest = ref.read(quranManifestProvider).value;
    if (manifest == null) return;
    final p = manifest.pageOf(now.surah!, now.ayah!);
    if (p != _page && _pages.hasClients) {
      unawaited(_pages.animateToPage(p - 1, duration: const Duration(milliseconds: 300), curve: Curves.easeOut));
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(quranAudioProvider, _follow);
    final quran = ref.watch(quranProvider).value;
    final manifest = ref.watch(quranManifestProvider).value;
    String where() {
      if (quran == null || manifest == null) return 'Page $_page';
      final (s, a) = manifest.pageStarts[_page - 1];
      return 'Page $_page · Juz ${quran.ayah(s, a).juz}';
    }

    final text = Theme.of(context).textTheme;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(pageGutter, 0, 4, 0),
        child: Row(children: [
          Expanded(child: Text(where(), key: const ValueKey('mushaf-where'), style: text.bodySmall)),
          IconButton(
            tooltip: 'Go to page',
            icon: const Icon(Icons.pin_outlined),
            onPressed: () async {
              final p = await askPageNumber(context, _page);
              if (p != null) goTo(p);
            },
          ),
          IconButton(
            tooltip: 'Download all pages',
            icon: const Icon(Icons.download_for_offline_outlined),
            onPressed: () => showMushafDownloadSheet(context),
          ),
        ]),
      ),
      Expanded(
        // Pages turn with a mouse or trackpad drag too (web, desktop).
        // A swipe up or down turns the page too (up: next, down: back), as a
        // left or right swipe does. Raw pointers, so the zoom and the page
        // drag keep their own gestures.
        child: Listener(
          onPointerDown: (e) {
            _swipeStart = e.position;
            _pointers++;
          },
          onPointerCancel: (_) => _pointers = 0,
          onPointerUp: (e) {
            final start = _swipeStart;
            final single = _pointers == 1;
            _pointers = 0;
            if (start == null || !single || _zoomed) return;
            final d = e.position - start;
            if (d.dy.abs() < 70 || d.dy.abs() < d.dx.abs() * 1.5) return;
            const dur = Duration(milliseconds: 280);
            if (d.dy < 0 && _page < quranPages) {
              unawaited(_pages.nextPage(duration: dur, curve: Curves.easeOut));
            } else if (d.dy > 0 && _page > 1) {
              unawaited(_pages.previousPage(duration: dur, curve: Curves.easeOut));
            }
          },
          child: ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(dragDevices: PointerDeviceKind.values.toSet()),
          child: PageView.builder(
          key: const ValueKey('mushaf-pages'),
          controller: _pages,
          reverse: true, // page 1 on the right, as a mushaf turns
          physics: _zoomed ? const NeverScrollableScrollPhysics() : const PageScrollPhysics(),
          itemCount: quranPages,
          onPageChanged: (i) {
            setState(() => _page = i + 1);
            unawaited(_remember(i + 1));
          },
          itemBuilder: (context, i) => _ZoomablePage(
            page: i + 1,
            onZoom: (z) {
              if (z != _zoomed) setState(() => _zoomed = z);
            },
          ),
        ),
        ),
        ),
      ),
    ]);
  }
}

/// One page with pinch and double-tap zoom.
class _ZoomablePage extends StatefulWidget {
  const _ZoomablePage({required this.page, required this.onZoom});
  final int page;
  final ValueChanged<bool> onZoom;

  @override
  State<_ZoomablePage> createState() => _ZoomablePageState();
}

class _ZoomablePageState extends State<_ZoomablePage> {
  final _t = TransformationController();
  Offset _tap = Offset.zero;

  /// Panning only once zoomed in, so a drag at normal size turns the page.
  bool _zoomedIn = false;

  void _zoomChanged() {
    final z = _isZoomed;
    if (z != _zoomedIn) setState(() => _zoomedIn = z);
    widget.onZoom(z);
  }

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  bool get _isZoomed => _t.value.getMaxScaleOnAxis() > 1.01;

  void _doubleTap() {
    if (_isZoomed) {
      _t.value = Matrix4.identity();
    } else {
      const s = 2.2;
      _t.value = Matrix4.identity()
        ..translateByDouble(-_tap.dx * (s - 1), -_tap.dy * (s - 1), 0, 1)
        ..scaleByDouble(s, s, 1, 1);
    }
    _zoomChanged();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
        onDoubleTapDown: (d) => _tap = d.localPosition,
        onDoubleTap: _doubleTap,
        child: InteractiveViewer(
          transformationController: _t,
          minScale: 1,
          maxScale: 4,
          panEnabled: _zoomedIn,
          onInteractionEnd: (_) => _zoomChanged(),
          child: MushafPageView(page: widget.page),
        ),
      );
}

/// One printed page: frame, surah and juz above, the 15 lines, the page
/// number below. Tapping a word opens its ayah's actions.
class MushafPageView extends ConsumerWidget {
  const MushafPageView({super.key, required this.page});
  final int page;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = ref.watch(mushafPageProvider(page));
    return value.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => MushafOffline(message: downloadProblem(e), onRetry: () => ref.invalidate(mushafPageProvider(page))),
      data: (p) => _PrintedPage(page: p),
    );
  }
}

/// A page not on the phone, and no connection.
class MushafOffline extends StatelessWidget {
  const MushafOffline({super.key, required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
        key: const ValueKey('mushaf-offline'),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.cloud_download_outlined, size: 36),
            const SizedBox(height: 8),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton(onPressed: onRetry, child: const Text('Retry')),
            TextButton(
              onPressed: () => showMushafDownloadSheet(context),
              child: const Text('Download all pages for offline'),
            ),
          ]),
        ),
      );
}

class _PrintedPage extends ConsumerWidget {
  const _PrintedPage({required this.page});
  final MushafPage page;

  /// A full line of a QCF v2 page is about 15.6 em wide (39,000 font units
  /// at 2,500 to the em), so the font size is the line width / 15.6.
  static const lineEms = 15.6;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final quran = ref.watch(quranProvider).value;
    final audio = ref.watch(quranAudioProvider);
    final playing = audio.surah != null && audio.ayah != null ? (audio.surah!, audio.ayah!) : null;
    final fg = DefaultTextStyle.of(context).style.color ?? RattilColors.ink;
    final first = page.ayahs.firstOrNull;
    final surahName = quran != null && first != null ? quran.surah(first.$1).arabicName : '';
    final juz = quran != null && first != null ? quran.ayah(first.$1, first.$2).juz : null;
    final meta = Theme.of(context).textTheme.bodySmall;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
      child: Container(
        key: ValueKey('mushaf-page-${page.number}'),
        decoration: BoxDecoration(
          color: const Color(0x8CFFFFFF),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: fg.withValues(alpha: 0.45), width: 1.2),
        ),
        padding: const EdgeInsets.all(3),
        child: Container(
          decoration: BoxDecoration(border: Border.all(color: fg.withValues(alpha: 0.25), width: 0.6)),
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
          child: Column(children: [
            Row(children: [
              Text(juz == null ? '' : 'Juz $juz', style: meta),
              const Spacer(),
              Text(surahName, style: TextStyle(fontFamily: quranFontFamily, fontSize: 15, color: fg)),
            ]),
            Expanded(
              child: LayoutBuilder(builder: (context, box) {
                final lineH = box.maxHeight / MushafPage.linesPerPage;
                final fs = (box.maxWidth / lineEms).clamp(4.0, lineH * 0.9);
                return Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (final l in page.lines)
                      SizedBox(height: lineH, width: box.maxWidth, child: _line(context, ref, l, fs, lineH, fg, playing)),
                  ],
                );
              }),
            ),
            Text(arabicNumber(page.number), key: const ValueKey('mushaf-page-number'), style: TextStyle(fontFamily: quranFontFamily, fontSize: 14, color: fg)),
          ]),
        ),
      ),
    );
  }

  Widget _line(BuildContext context, WidgetRef ref, MushafLine l, double fs, double lineH, Color fg, (int, int)? playing) {
    switch (l.kind) {
      case MushafLineKind.surahHeader:
        return Center(
          child: Container(
            key: ValueKey('mushaf-header-${l.surah}'),
            width: double.infinity,
            height: lineH * 0.86,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(lineH),
              border: Border.all(color: fg.withValues(alpha: 0.5)),
              color: fg.withValues(alpha: 0.04),
            ),
            child: FittedBox(
              child: Text(l.header,
                  textDirection: TextDirection.rtl,
                  style: TextStyle(fontFamily: quranFontFamily, fontSize: lineH * 0.5, color: fg, height: 1.2)),
            ),
          ),
        );
      case MushafLineKind.basmala:
        return Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(l.glyphs,
                key: const ValueKey('mushaf-basmala'),
                textDirection: TextDirection.rtl,
                style: TextStyle(fontFamily: mushafBasmalaFontFamily, fontSize: fs, color: fg, height: 1.2)),
          ),
        );
      case MushafLineKind.text:
        final style = TextStyle(fontFamily: page.fontFamily, fontSize: fs, color: fg, height: 1.25);
        return Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              textDirection: TextDirection.rtl,
              children: [
                for (final w in l.words)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => showAyahActions(context, ref, AyahRef(w.surah, w.ayah)),
                    child: Container(
                      key: playing == (w.surah, w.ayah) ? ValueKey('mushaf-playing-${w.surah}-${w.ayah}') : null,
                      color: playing == (w.surah, w.ayah) ? fg.withValues(alpha: 0.12) : null,
                      child: Text(w.glyphs, textDirection: TextDirection.rtl, style: style),
                    ),
                  ),
              ],
            ),
          ),
        );
    }
  }
}

/// A full page of its own (from "Continue reading" in page mode).
class MushafScreen extends StatelessWidget {
  const MushafScreen({super.key, this.page});
  final int? page;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Quran')),
        body: QuranOnly(child: ReadingThemeBox(child: MushafReader(initialPage: page))),
      );
}

// ------------------------------------------------------------------ download all
Future<void> showMushafDownloadSheet(BuildContext context) =>
    showModalBottomSheet<void>(context: context, useRootNavigator: true, isScrollControlled: true, builder: (_) => const _DownloadAllSheet());

class _DownloadAllSheet extends ConsumerStatefulWidget {
  const _DownloadAllSheet();

  @override
  ConsumerState<_DownloadAllSheet> createState() => _DownloadAllSheetState();
}

class _DownloadAllSheetState extends ConsumerState<_DownloadAllSheet> {
  late Future<({List<String> paths, int bytes})> _missing = ref.read(mushafDownloadProvider.notifier).missing();

  Future<void> _remove() async {
    final ok = await confirmAction(context,
        title: 'Remove downloaded pages?',
        message: 'This frees the space on this phone. Pages download again when you open them.',
        confirm: 'Remove');
    if (!ok || !mounted) return;
    await ref.read(mushafDownloadProvider.notifier).removeAll();
    for (var p = 1; p <= quranPages; p++) {
      ref.invalidate(mushafPageProvider(p));
    }
    if (!mounted) return;
    final missing = ref.read(mushafDownloadProvider.notifier).missing();
    setState(() {
      _missing = missing;
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(mushafDownloadProvider);
    final text = Theme.of(context).textTheme;
    final ctrl = ref.read(mushafDownloadProvider.notifier);
    return SafeArea(
      child: Padding(
        key: const ValueKey('mushaf-download-sheet'),
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
        child: FutureBuilder(
          future: _missing,
          builder: (context, snap) {
            final m = snap.data;
            return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Pages for offline reading', style: text.titleMedium),
              const SizedBox(height: 6),
              Text(
                m == null
                    ? 'Checking what is on this phone...'
                    : m.paths.isEmpty
                        ? 'All 604 pages are on this phone. They work without the internet.'
                        : 'Download all 604 pages once (${megabytes(m.bytes)} still to download). '
                            'Use Wi-Fi if you can. Pages you have opened are already kept.',
              ),
              const SizedBox(height: 14),
              if (s.running) ...[
                LinearProgressIndicator(key: const ValueKey('mushaf-download-progress'), value: s.progress),
                const SizedBox(height: 6),
                Text('${megabytes(s.bytesDone)} of ${megabytes(s.bytesTotal)}', style: text.bodySmall),
                const SizedBox(height: 10),
                OutlinedButton(onPressed: ctrl.cancel, child: const Text('Cancel')),
              ] else ...[
                if (s.error != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(s.error!)),
                if (s.finished) const Padding(padding: EdgeInsets.only(bottom: 8), child: Text('Done. Every page works offline now.')),
                if (m != null && m.paths.isNotEmpty && !s.finished)
                  FilledButton.icon(
                    key: const ValueKey('mushaf-download-all'),
                    onPressed: () async {
                      final messenger = ScaffoldMessenger.of(context);
                      await ctrl.start();
                      final end = ref.read(mushafDownloadProvider);
                      if (end.finished) showMessage(messenger, 'All pages downloaded.');
                    },
                    icon: const Icon(Icons.download),
                    label: Text('Download ${megabytes(m.bytes)}'),
                  ),
                if (m != null && m.paths.length < ref.read(quranManifestProvider).value!.allPageFiles.length)
                  TextButton(
                    key: const ValueKey('mushaf-remove'),
                    onPressed: _remove,
                    child: const Text('Remove downloaded pages'),
                  ),
              ],
            ]);
          },
        ),
      ),
    );
  }
}
