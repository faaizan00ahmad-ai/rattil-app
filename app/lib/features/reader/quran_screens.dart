import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme.dart';
import '../../data/companion/notes_repository.dart';
import '../../data/quran_downloads.dart';
import '../../data/quran_mushaf.dart';
import '../../data/quran_translations.dart';
import '../../data/reader_repository.dart';
import '../../shared/async_view.dart';
import '../../shared/text_dialog.dart';
import '../companion/dial_ring.dart';
import '../../data/ayah_range.dart';
import '../companion/quran_extras.dart';
import 'memorise_sheet.dart';
import 'quran_audio.dart';
import 'quran_data.dart';
import 'quran_mushaf_view.dart';
import 'quran_player_bar.dart';

// ------------------------------------------------------------------ settings
const _fontKey = 'reader.fontSize';

class ReaderFontSize extends Notifier<double> {
  static const min = 20.0, max = 44.0, initial = 28.0;

  @override
  double build() {
    unawaited(SharedPreferences.getInstance().then((p) {
      final v = p.getDouble(_fontKey);
      if (v != null && ref.mounted) state = v;
    }));
    return initial;
  }

  Future<void> set(double v) async {
    state = v.clamp(min, max);
    await (await SharedPreferences.getInstance()).setDouble(_fontKey, state);
  }
}

final readerFontSizeProvider = NotifierProvider<ReaderFontSize, double>(ReaderFontSize.new);

const _basmalaKey = 'reader.basmalaHeader';

/// Show the Basmala as a line above ayah 1 instead of inside it (display
/// only). Off until the owner and the checking teacher decide.
class BasmalaHeader extends Notifier<bool> {
  @override
  bool build() {
    unawaited(SharedPreferences.getInstance().then((p) {
      final v = p.getBool(_basmalaKey);
      if (v != null && ref.mounted) state = v;
    }));
    return false;
  }

  Future<void> set(bool on) async {
    state = on;
    await (await SharedPreferences.getInstance()).setBool(_basmalaKey, on);
  }
}

final basmalaHeaderProvider = NotifierProvider<BasmalaHeader, bool>(BasmalaHeader.new);

/// Shown when the Admin has a part of the Read side turned off.
class ReadOffNotice extends StatelessWidget {
  const ReadOffNotice(this.what, {super.key});
  final String what;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('$what is not open yet.\n\nThe academy turns it on once a qualified teacher has checked the text.',
              textAlign: TextAlign.center),
        ),
      );
}

Future<void> openSurah(BuildContext context, int surah, {int ayah = 1}) => Navigator.of(context)
    .push(MaterialPageRoute<void>(builder: (_) => SurahReaderScreen(surah: surah, startAyah: ayah)));

/// "Continue reading": the last page in page mode, else the last ayah.
Future<void> continueReading(BuildContext context, WidgetRef ref, AyahRef place) {
  if (ref.read(readingModeProvider) == ReadingMode.mushaf) {
    return Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => MushafScreen(page: ref.read(mushafPlaceProvider))));
  }
  return openSurah(context, place.surah, ayah: place.ayah);
}

/// Room at the end of a scrolling page so the last row clears the bottom
/// bar and the phone's own bar.
EdgeInsets bottomRoom(BuildContext context, {double top = 0}) =>
    EdgeInsets.only(top: top, bottom: 24 + MediaQuery.paddingOf(context).bottom);

/// One switch at the top of the Quran tab: the surah list, the juz list,
/// or the printed mushaf.
class _QuranViewSwitch extends ConsumerWidget {
  const _QuranViewSwitch({required this.juz, required this.onJuz});
  final bool juz;
  final ValueChanged<bool> onJuz;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mushaf = ref.watch(readingModeProvider) == ReadingMode.mushaf;
    return Padding(
      padding: const EdgeInsets.fromLTRB(pageGutter, 2, pageGutter, 4),
      child: SegmentedButton<String>(
        key: const ValueKey('reading-mode'),
        style: const ButtonStyle(visualDensity: VisualDensity.compact),
        expandedInsets: EdgeInsets.zero,
        segments: const [
          ButtonSegment(value: 'surahs', label: Text('Surahs')),
          ButtonSegment(value: 'juz', label: Text('Juz')),
          ButtonSegment(value: 'mushaf', label: Text('Mushaf')),
        ],
        selected: {mushaf ? 'mushaf' : (juz ? 'juz' : 'surahs')},
        showSelectedIcon: false,
        onSelectionChanged: (v) {
          final mode = ref.read(readingModeProvider.notifier);
          if (v.first == 'mushaf') {
            mode.set(ReadingMode.mushaf);
          } else {
            mode.set(ReadingMode.text);
            onJuz(v.first == 'juz');
          }
        },
      ),
    );
  }
}

// ------------------------------------------------------------------ Quran tab
/// Surahs and juz, search, "Continue reading" and bookmarks.
class QuranTab extends ConsumerStatefulWidget {
  const QuranTab({super.key, this.inSpace = false});

  /// In the Quran space, Saved and Search have their own tabs, so only
  /// Pages and About the text stay here.
  final bool inSpace;

  @override
  ConsumerState<QuranTab> createState() => _QuranTabState();
}

class _QuranTabState extends ConsumerState<QuranTab> {
  final _search = TextEditingController();
  bool _juz = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final side = ref.watch(readSideProvider);
    return AsyncView(
      value: side,
      onRetry: () => ref.invalidate(readSideProvider),
      builder: (side) => !side.quran
          ? const ReadOffNotice('Quran reading')
          : Column(children: [
              _QuranViewSwitch(juz: _juz, onJuz: (v) => setState(() => _juz = v)),
              Expanded(
                child: ref.watch(readingModeProvider) == ReadingMode.mushaf
                    ? const ReadingThemeBox(child: MushafReader())
                    : AsyncView(
                        value: ref.watch(quranProvider),
                        onRetry: () => ref.invalidate(quranProvider),
                        builder: _list,
                      ),
              ),
              // Outside the spaces (which hold their own), the player sits here.
              if (!QuranPlayerHost.of(context)) const SafeArea(top: false, child: QuranPlayerBar()),
            ]),
    );
  }

  Widget _list(QuranText quran) {
    final place = ref.watch(readingPlaceProvider).value;
    // R6-2: ▶ on each surah (what the Listen tab did).
    final listen = listeningOn(ref);
    final surahs = quran.search(_search.text);
    return ListView(
      key: const PageStorageKey('quran-list'),
      padding: bottomRoom(context),
      children: [
        if (place != null && place.surah >= 1 && place.surah <= 114)
          Glass(
            key: const ValueKey('continue-reading'),
            margin: const EdgeInsets.fromLTRB(12, 12, 12, 0),
            padding: EdgeInsets.zero,
            child: ListTile(
              contentPadding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
              leading: DialRing(
                progress: place.ayah / quran.surah(place.surah).ayahCount,
                size: 46,
                stroke: 2.5,
                child: const Icon(Icons.play_arrow, size: 20),
              ),
              title: const Text('Continue reading'),
              subtitle: Text('${quran.surah(place.surah).name} ${place.surah}:${place.ayah}'),
              trailing: Text(quran.surah(place.surah).arabicName,
                  style: const TextStyle(fontFamily: quranFontFamily, fontSize: 20, color: RattilColors.ink)),
              onTap: () => continueReading(context, ref, place),
            ),
          ),
        if (!widget.inSpace)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
            child: Wrap(spacing: 6, runSpacing: 0, children: [
              for (final (label, icon, screen) in [
                ('Bookmarks', Icons.bookmarks_outlined, const BookmarksScreen() as Widget),
                // B-078: search the text, read by page, notes.
                ('Search', Icons.manage_search, const QuranSearchScreen()),
                ('Pages', Icons.auto_stories_outlined, const QuranPagesScreen()),
                ('Notes', Icons.sticky_note_2_outlined, const NotesScreen()),
              ])
                ActionChip(
                  avatar: Icon(icon, size: 16, color: RattilColors.ink),
                  label: Text(label),
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen)),
                ),
            ]),
          ),
        if (!_juz) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: TextField(
              controller: _search,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                labelText: 'Find a surah by name or number',
                suffixIcon: IconButton(
                  key: const ValueKey('about-the-text'),
                  tooltip: 'About the text',
                  icon: const Icon(Icons.info_outline),
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AboutTextScreen())),
                ),
              ),
              onChanged: (_) => setState(() {}),
            ),
          ),
          if (surahs.isEmpty) const ListTile(title: Text('No surah matches.')),
          for (final s in surahs)
            ListTile(
              key: ValueKey('surah-${s.number}'),
              leading: _NumberBadge(s.number),
              title: Text('${s.name} · ${s.meaning}', maxLines: 1, overflow: TextOverflow.ellipsis, style: nameStyle),
              subtitle: Text('${s.ayahCount} ayahs · ${s.place}'),
              trailing: listen
                  ? Row(mainAxisSize: MainAxisSize.min, children: [
                      Text(s.arabicName, style: arabicNameStyle),
                      _SurahPlay(surah: s),
                    ])
                  : Text(s.arabicName, style: arabicNameStyle),
              onTap: () => openSurah(context, s.number),
            ),
          // B-207: surahs first, then the ayahs.
          if (_search.text.trim().isNotEmpty)
            ListTile(
              key: const ValueKey('search-all-ayahs'),
              leading: const Icon(Icons.manage_search),
              title: Text('Search all ayahs for "${_search.text.trim()}"', maxLines: 2, overflow: TextOverflow.ellipsis),
              onTap: () => Navigator.of(context)
                  .push(MaterialPageRoute<void>(builder: (_) => QuranSearchScreen(initial: _search.text.trim()))),
            ),
        ] else
          for (final j in quran.juzs)
            ListTile(
              key: ValueKey('juz-${j.number}'),
              leading: _NumberBadge(j.number),
              title: Text('Juz ${j.number}', style: nameStyle),
              trailing: Text(quran.surah(j.surah).arabicName, style: arabicNameStyle),
              subtitle: Text('Starts at ${quran.surah(j.surah).name} ${j.surah}:${j.ayah}'),
              onTap: () => openSurah(context, j.surah, ayah: j.ayah),
            ),
      ],
    );
  }
}

/// Surah and juz names in the lists: card-title weight (600, 16).
const nameStyle = TextStyle(fontSize: RattilType.cardTitle, fontWeight: FontWeight.w600, color: RattilColors.ink);
const arabicNameStyle = TextStyle(fontFamily: quranFontFamily, fontSize: 20, fontWeight: FontWeight.w600, color: RattilColors.ink);

// ------------------------------------------------------------------ reader
/// One surah, from [startAyah] (with a button to show the start). Each ayah
/// can be bookmarked, played from, or marked as the reading place; the place
/// also moves as the reader scrolls.
class SurahReaderScreen extends ConsumerStatefulWidget {
  const SurahReaderScreen({super.key, required this.surah, this.startAyah = 1});
  final int surah;
  final int startAyah;

  @override
  ConsumerState<SurahReaderScreen> createState() => _SurahReaderScreenState();
}

class _SurahReaderScreenState extends ConsumerState<SurahReaderScreen> {
  late int _start = widget.startAyah;

  /// The page shown in Mushaf mode (back to Text opens its first ayah).
  int? _mushafPage;
  final _built = <int, BuildContext>{};
  final _scroll = ScrollController();
  AyahRef? _saved;

  /// The ayah at the top the last time we looked (saved again on leaving).
  AyahRef? _top;
  Timer? _settle;
  ProviderContainer? _container;

  /// B-207: the place is saved when the app goes to the background too.
  late final _life = AppLifecycleListener(onHide: _saveTop, onPause: _saveTop);

  void _saveTop() {
    _settle?.cancel();
    if (mounted) _onScrollEnd();
  }

  @override
  void initState() {
    super.initState();
    _life;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _savePlace(AyahRef(widget.surah, _start));
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _container = ProviderScope.containerOf(context, listen: false);
    // Hidden tabs and pages under another page have their tickers off.
    _setFront(TickerMode.valuesOf(context).enabled);
  }

  bool _front = false;

  /// Tells the player bar whether this reader is the page in front.
  void _setFront(bool front) {
    if (front == _front) return;
    _front = front;
    final c = _container, surah = widget.surah;
    if (c == null) return;
    Future.microtask(() {
      try {
        final readers = c.read(openReadersProvider.notifier);
        front ? readers.add(surah) : readers.remove(surah);
      } on StateError {
        // The app closed with the reader open: nothing to tell.
      }
    });
  }

  @override
  void dispose() {
    _life.dispose();
    _settle?.cancel();
    _setFront(false);
    // Leaving the surah keeps the place it was read to, even if the last
    // scroll had not settled yet.
    final top = _top, c = _container;
    if (top != null && top != _saved && c != null) {
      unawaited(c.read(readerRepositoryProvider).savePlace(top).then((_) => c.invalidate(readingPlaceProvider)));
    }
    _scroll.dispose();
    super.dispose();
  }

  /// Looks for the top ayah once scrolling has paused and the list has been
  /// laid out (a scroll's end notice can arrive before the new layout, e.g.
  /// with a mouse wheel, which kept the old place).
  void _scrolled() {
    _settle?.cancel();
    _settle = Timer(const Duration(milliseconds: 350), () {
      if (mounted) WidgetsBinding.instance.addPostFrameCallback((_) => _onScrollEnd());
    });
  }

  Future<void> _savePlace(AyahRef ref) async {
    if (!mounted || ref == _saved) return;
    _saved = ref;
    await this.ref.read(readerRepositoryProvider).savePlace(ref);
    if (mounted) this.ref.invalidate(readingPlaceProvider);
  }

  /// The ayah at the top of the screen.
  void _onScrollEnd() {
    final list = context.findRenderObject() as RenderBox?;
    if (list == null) return;
    final top = list.localToGlobal(Offset.zero).dy + kToolbarHeight + MediaQuery.paddingOf(context).top;
    int? best;
    for (final e in _built.entries) {
      if (!e.value.mounted) continue;
      final box = e.value.findRenderObject() as RenderBox?;
      if (box == null || !box.attached) continue;
      final y = box.localToGlobal(Offset.zero).dy;
      if (y + box.size.height > top && (best == null || e.key < best)) best = e.key;
    }
    if (best == null) return;
    _top = AyahRef(widget.surah, best);
    unawaited(_savePlace(_top!));
  }

  void _follow(QuranAudioState? before, QuranAudioState now) {
    if (now.surah != widget.surah || now.ayah == null || (now.ayah == before?.ayah && now.surah == before?.surah)) return;
    final ayah = now.ayah!;
    if (ayah < _start) {
      setState(() => _start = 1);
      WidgetsBinding.instance.addPostFrameCallback((_) => _seek(ayah, 0));
    } else {
      _seek(ayah, 0);
    }
  }

  /// R6-2: brings the playing ayah into view, paging through the list
  /// when it is not built yet (far below or above).
  void _seek(int ayah, int tries) {
    if (!mounted) return;
    final c = _built[ayah];
    if (c != null && c.mounted) {
      unawaited(Scrollable.ensureVisible(c, duration: const Duration(milliseconds: 300), alignment: 0.1));
      return;
    }
    if (tries > 60 || !_scroll.hasClients) return;
    final shown = [for (final e in _built.entries) if (e.value.mounted) e.key];
    final below = shown.isEmpty || ayah > shown.reduce((a, b) => a > b ? a : b);
    final pos = _scroll.position;
    final to = (pos.pixels + (below ? 1 : -1) * pos.viewportDimension).clamp(pos.minScrollExtent, pos.maxScrollExtent);
    if (to == pos.pixels) return;
    _scroll.jumpTo(to);
    WidgetsBinding.instance.addPostFrameCallback((_) => _seek(ayah, tries + 1));
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(quranAudioProvider, _follow);
    final quran = ref.watch(quranProvider);
    final side = ref.watch(readSideProvider).value ?? ReadSide.off;
    final translation = ref.watch(shownTranslationProvider).value;
    final offer = ref.watch(translationToOfferProvider).value;
    final soon = ref.watch(translationComingSoonProvider).value;
    final mode = ref.watch(readingModeProvider);
    ref.listen(readingModeProvider, (before, now) {
      final page = _mushafPage, m = ref.read(quranManifestProvider).value;
      if (now != ReadingMode.text || page == null || m == null) return;
      final (s, a) = m.pageStarts[page - 1];
      final ayah = s == widget.surah ? a : (s < widget.surah ? 1 : null);
      if (ayah != null) {
        setState(() {
          _start = ayah;
          _top = AyahRef(widget.surah, ayah);
        });
      }
    });
    final manifest = ref.watch(quranManifestProvider);
    final audio = ref.watch(quranAudioProvider);
    final marks = {...?ref.watch(bookmarksProvider).value};
    final notes = ref.watch(ayahNotesProvider).value ?? const <AyahRef, String>{};
    final fontSize = ref.watch(readerFontSizeProvider);
    final basmalaHeader = ref.watch(basmalaHeaderProvider);
    final surah = quran.value?.surah(widget.surah);
    return Scaffold(
      appBar: AppBar(
        title: Text(surah == null ? 'Surah ${widget.surah}' : '${surah.number}. ${surah.name}'),
        actions: [
          if (side.audio && !(audio.active && audio.surah == widget.surah))
            IconButton(
              tooltip: 'Listen',
              icon: const Icon(Icons.headphones_outlined),
              onPressed: () => ref.read(quranAudioProvider.notifier).start(widget.surah, _start),
            ),
          // Text size, theme and translations (B-078).
          IconButton(tooltip: 'Reading options', icon: const Icon(Icons.format_size), onPressed: () => showReadingOptions(context)),
        ],
      ),
      body: Column(children: [
        const ReadingModePill(textLabel: 'Text', mushafLabel: 'Mushaf'),
        Expanded(
          child: mode == ReadingMode.mushaf
              ? ReadingThemeBox(
                  child: AsyncView(
                    value: manifest,
                    onRetry: () => ref.invalidate(quranManifestProvider),
                    // The page that holds the ayah being read.
                    builder: (m) => MushafReader(
                      initialPage: m.pageOf(widget.surah, _top?.surah == widget.surah ? _top!.ayah : _start),
                      onPage: (p) => _mushafPage = p,
                    ),
                  ),
                )
              : _textView(quran, side, marks, notes, fontSize, basmalaHeader, translation, offer, soon, audio),
        ),
      ]),
      bottomNavigationBar: audio.active && audio.surah == widget.surah ? AudioBar(surah: surah) : null,
    );
  }

  Widget _textView(
    AsyncValue<QuranText> quran,
    ReadSide side,
    Set<AyahRef> marks,
    Map<AyahRef, String> notes,
    double fontSize,
    bool basmalaHeader,
    QuranTranslation? translation,
    ({TranslationInfo info, int bytes})? offer,
    String? soon,
    QuranAudioState audio,
  ) =>
      ReadingThemeBox(child: AsyncView(
        value: quran,
        onRetry: () => ref.invalidate(quranProvider),
        builder: (quran) {
          final s = quran.surah(widget.surah);
          final ayahs = quran.ayahsOf(widget.surah).sublist(_start - 1);
          final split = basmalaHeader ? splitBasmala(quran, widget.surah) : null;
          return NotificationListener<ScrollNotification>(
            onNotification: (n) {
              if (n is ScrollUpdateNotification || n is ScrollEndNotification) _scrolled();
              return false;
            },
            child: ListView.builder(
              controller: _scroll,
              padding: bottomRoom(context),
              itemCount: ayahs.length + 1,
              itemBuilder: (context, i) {
                if (i == 0) {
                  return Column(children: [
                    _header(s, quran.ayah(s.number, 1).juz, split?.basmala),
                    // R6-2, section 1: listen to the surah (scrolls away
                    // with the header; the player bar keeps the controls).
                    if (side.audio) SurahListenCard(surah: s),
                    if (soon != null)
                      Padding(
                        key: const ValueKey('translation-soon'),
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                        child: Text(soon, style: Theme.of(context).textTheme.bodySmall),
                      ),
                    if (offer != null) TranslationOffer(info: offer.info, bytes: offer.bytes),
                  ]);
                }
                final a = ayahs[i - 1];
                return _AyahTile(
                  key: ValueKey('ayah-${a.surah}-${a.number}'),
                  ayah: a,
                  text: a.number == 1 && split != null ? split.rest : a.text,
                  newPage: i > 1 && ayahs[i - 2].page != a.page,
                  fontSize: fontSize,
                  bookmarked: marks.contains(AyahRef(a.surah, a.number)),
                  playing: audio.isPlaying(a.surah, a.number),
                  translation: translation?.of(a.surah, a.number),
                  translationRtl: translation?.rtl ?? false,
                  note: notes[AyahRef(a.surah, a.number)],
                  onBuilt: (c) => _built[a.number] = c,
                  onGone: (c) {
                    if (_built[a.number] == c) _built.remove(a.number);
                  },
                  onBookmark: () => _toggleBookmark(a, marks),
                  onTap: () => _ayahMenu(a),
                  // R6-2: a small grey ▶ plays this ayah only.
                  onPlay: side.audio ? () => ref.read(quranAudioProvider.notifier).playAyah(a.surah, a.number) : null,
                );
              },
            ),
          );
        },
      ));

  Widget _header(Surah s, int juz, String? basmala) => Container(
        key: const ValueKey('surah-header'),
        margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: RattilColors.glassEdge),
          color: const Color(0x59FFFFFF),
        ),
        child: Column(children: [
          Text(s.arabicName, style: arabicStyle(32)),
          Text('${s.name} · ${s.meaning}', textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleSmall),
          Text('${s.ayahCount} ayahs · ${s.place} · Juz $juz', textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall),
          if (basmala != null && _start == 1)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                basmala,
                key: const ValueKey('basmala-header'),
                textDirection: TextDirection.rtl,
                textAlign: TextAlign.center,
                style: arabicStyle(26),
              ),
            ),
          if (_start > 1)
            TextButton.icon(
              onPressed: () => setState(() => _start = 1),
              icon: const Icon(Icons.vertical_align_top),
              label: Text('Showing from ayah $_start. Show from the start'),
            ),
        ]),
      );

  Future<void> _toggleBookmark(Ayah a, Set<AyahRef> marks) =>
      toggleBookmark(context, ref, AyahRef(a.surah, a.number), on: !marks.contains(AyahRef(a.surah, a.number)));

  Future<void> _ayahMenu(Ayah a) async {
    final key = AyahRef(a.surah, a.number);
    final choice = await showAyahActions(context, ref, key);
    if (choice == 'place') {
      _saved = key;
      _top = key;
    }
  }
}

/// Bookmarks an ayah or removes its bookmark, with a message.
Future<void> toggleBookmark(BuildContext context, WidgetRef ref, AyahRef key, {required bool on}) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    await ref.read(readerRepositoryProvider).setBookmark(key, on);
    ref.invalidate(bookmarksProvider);
    showMessage(messenger, on ? 'Bookmarked ${key.surah}:${key.ayah}.' : 'Bookmark removed.');
  } catch (e) {
    showMessage(messenger, 'Could not save the bookmark. Check your connection and try again.');
  }
}

/// The actions on one ayah (from the text or the printed page): listen,
/// bookmark, keep my place, note, and the translation if one is shown.
/// Returns the action taken.
Future<String?> showAyahActions(BuildContext context, WidgetRef ref, AyahRef key) async {
  final side = ref.read(readSideProvider).value ?? ReadSide.off;
  final marks = {...?ref.read(bookmarksProvider).value};
  final translation = ref.read(shownTranslationProvider).value;
  final quran = ref.read(quranProvider).value;
  final meaning = translation?.of(key.surah, key.ayah);
  final choice = await showModalBottomSheet<String>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (c) => SafeArea(
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            key: const ValueKey('ayah-actions'),
            title: Text(
              quran == null ? 'Ayah ${key.surah}:${key.ayah}' : '${quran.surah(key.surah).name} ${key.surah}:${key.ayah}',
              style: Theme.of(c).textTheme.titleMedium,
            ),
            subtitle: meaning == null
                ? null
                : Text(meaning, textDirection: translation!.rtl ? TextDirection.rtl : TextDirection.ltr, style: translationStyle(translation.language)),
          ),
          // R6-2, section 2: listen to this ayah.
          if (side.audio) ...[
            ListTile(
              key: const ValueKey('ayah-play-once'),
              leading: const Icon(Icons.play_arrow),
              title: const Text('Play this ayah'),
              onTap: () => Navigator.pop(c, 'once'),
            ),
            ListTile(
              key: const ValueKey('ayah-play-on'),
              leading: const Icon(Icons.playlist_play),
              title: const Text('Play from here to the end'),
              onTap: () => Navigator.pop(c, 'play'),
            ),
            ListTile(
              leading: const Icon(Icons.repeat_one),
              title: const Text('Repeat this ayah'),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Wrap(spacing: 6, runSpacing: 4, children: [
                  for (final n in const [3, 5, 10])
                    ActionChip(
                      key: ValueKey('ayah-repeat-$n'),
                      label: Text('$n times'),
                      onPressed: () => Navigator.pop(c, 'repeat$n'),
                    ),
                ]),
              ),
            ),
            ListTile(
              key: const ValueKey('ayah-memorise'),
              leading: const Icon(Icons.psychology_outlined),
              title: const Text('Memorise from here…'),
              onTap: () => Navigator.pop(c, 'memorise'),
            ),
          ],
          ListTile(
            leading: Icon(marks.contains(key) ? Icons.bookmark_remove_outlined : Icons.bookmark_add_outlined),
            title: Text(marks.contains(key) ? 'Remove bookmark' : 'Bookmark this ayah'),
            onTap: () => Navigator.pop(c, 'bookmark'),
          ),
          ListTile(leading: const Icon(Icons.flag_outlined), title: const Text('Keep my place here'), onTap: () => Navigator.pop(c, 'place')),
          ListTile(leading: const Icon(Icons.sticky_note_2_outlined), title: const Text('Add a note'), onTap: () => Navigator.pop(c, 'note')),
        ]),
      ),
    ),
  );
  if (!context.mounted) return choice;
  final audio = ref.read(quranAudioProvider.notifier);
  switch (choice) {
    case 'once':
      await audio.playAyah(key.surah, key.ayah);
    case 'play':
      await audio.start(key.surah, key.ayah);
    case 'repeat3' || 'repeat5' || 'repeat10':
      await audio.repeatAyah(key.surah, key.ayah, int.parse(choice!.substring(6)));
    case 'memorise':
      final count = quran?.surah(key.surah).ayahCount ?? key.ayah;
      final end = (key.ayah + 4).clamp(key.ayah, count);
      await showMemoriseSheet(context, AyahRange.inSurah(key.surah, key.ayah, end), adjustable: true);
    case 'bookmark':
      await toggleBookmark(context, ref, key, on: !marks.contains(key));
    case 'note':
      await editAyahNote(context, ref, key);
    case 'place':
      final messenger = ScaffoldMessenger.of(context);
      await ref.read(readerRepositoryProvider).savePlace(key);
      ref.invalidate(readingPlaceProvider);
      showMessage(messenger, 'Your place is saved.');
  }
  return choice;
}

/// Translation text: Urdu in Naskh, right to left; others in the body font.
/// With [readerSize] (the Arabic size) it grows and shrinks with the reader's
/// text size; the default Arabic size (28) gives 15 (16 for Urdu).
TextStyle translationStyle(String language, {double? readerSize}) {
  final k = readerSize == null ? 1.0 : (readerSize / 28).clamp(0.75, 1.6);
  return language == 'ur'
      ? TextStyle(fontFamily: 'NotoNaskhArabic', fontSize: 16 * k, height: 1.8)
      : TextStyle(fontSize: RattilType.body * k, height: 1.45);
}

/// "Download Urdu translation (2.0 MB)", with Not now.
class TranslationOffer extends ConsumerStatefulWidget {
  const TranslationOffer({super.key, required this.info, required this.bytes});
  final TranslationInfo info;
  final int bytes;

  @override
  ConsumerState<TranslationOffer> createState() => _TranslationOfferState();
}

class _TranslationOfferState extends ConsumerState<TranslationOffer> {
  bool _busy = false;

  Future<void> _download() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await downloadTranslation(ref, widget.info.id);
    } catch (e) {
      showMessage(messenger, downloadProblem(e).replaceFirst('this page', 'the translation'));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => Glass(
        key: const ValueKey('translation-offer'),
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${widget.info.name} translation by ${widget.info.by}', style: Theme.of(context).textTheme.bodySmall),
          Wrap(spacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
            FilledButton.icon(
              key: const ValueKey('translation-download'),
              onPressed: _busy ? null : _download,
              icon: _busy
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.download),
              label: Text('Download ${widget.info.name} translation (${megabytes(widget.bytes)})'),
            ),
            TextButton(
              onPressed: () => ref.read(translationChoiceProvider.notifier).set(noTranslation),
              child: const Text('Not now'),
            ),
          ]),
        ]),
      );
}

class _AyahTile extends StatefulWidget {
  const _AyahTile({
    super.key,
    required this.ayah,
    required this.text,
    this.newPage = false,
    required this.fontSize,
    required this.bookmarked,
    required this.playing,
    required this.translation,
    this.translationRtl = false,
    this.note,
    required this.onBuilt,
    required this.onGone,
    required this.onBookmark,
    required this.onTap,
    this.onPlay,
  });
  final Ayah ayah;

  /// The ayah's text as shown: the file's text, or with the optional
  /// Basmala header on, ayah 1 without its Basmala.
  final String text;

  /// The first ayah on a new mushaf page.
  final bool newPage;
  final double fontSize;
  final bool bookmarked;
  final bool playing;
  final String? translation;
  final bool translationRtl;
  final String? note;
  final void Function(BuildContext) onBuilt;
  final void Function(BuildContext) onGone;
  final VoidCallback onBookmark;
  final VoidCallback onTap;

  /// Plays this ayah only; null when listening is off.
  final VoidCallback? onPlay;

  @override
  State<_AyahTile> createState() => _AyahTileState();
}

class _AyahTileState extends State<_AyahTile> {
  @override
  void dispose() {
    widget.onGone(context);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    widget.onBuilt(context);
    final scheme = Theme.of(context).colorScheme;
    final a = widget.ayah;
    return Material(
      color: widget.playing ? scheme.primaryContainer : Colors.transparent,
      child: InkWell(
        onTap: widget.onTap,
        onLongPress: widget.onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 8, 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: const Color(0x33000000)),
                ),
                child: Text('${a.surah}:${a.number}', style: Theme.of(context).textTheme.labelMedium),
              ),
              if (widget.onPlay != null)
                IconButton(
                  key: ValueKey('ayah-play-${a.surah}-${a.number}'),
                  tooltip: 'Play this ayah',
                  visualDensity: VisualDensity.compact,
                  iconSize: 20,
                  color: RattilColors.ink2,
                  icon: const Icon(Icons.play_arrow),
                  onPressed: widget.onPlay,
                ),
              if (widget.newPage) ...[
                const SizedBox(width: 8),
                Text('Page ${a.page}', style: Theme.of(context).textTheme.labelSmall),
              ],
              if (widget.playing) ...[
                const SizedBox(width: 8),
                Icon(Icons.volume_up, size: 16, color: scheme.primary),
              ],
              const Spacer(),
              IconButton(
                tooltip: widget.bookmarked ? 'Remove bookmark' : 'Bookmark',
                icon: Icon(widget.bookmarked ? Icons.bookmark : Icons.bookmark_border),
                onPressed: widget.onBookmark,
              ),
            ]),
            Text(
              '${widget.text} \u06DD${arabicNumber(a.number)}',
              textDirection: TextDirection.rtl,
              textAlign: TextAlign.right,
              style: arabicStyle(widget.fontSize),
            ),
            if (widget.translation != null) ...[
              const SizedBox(height: 4),
              Text(
                widget.translation!,
                key: ValueKey('translation-${a.surah}-${a.number}'),
                textDirection: widget.translationRtl ? TextDirection.rtl : TextDirection.ltr,
                style: translationStyle(widget.translationRtl ? 'ur' : 'en', readerSize: widget.fontSize),
              ),
            ],
            if (widget.note != null) ...[
              const SizedBox(height: 4),
              Row(children: [
                const Icon(Icons.sticky_note_2_outlined, size: 16),
                const SizedBox(width: 6),
                Expanded(child: Text(widget.note!, style: const TextStyle(fontStyle: FontStyle.italic))),
              ]),
            ],
          ]),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ audio bar
/// Play/pause, previous/next ayah, repeat each ayah N times, reciter, stop.
/// The surahs whose reader is in front right now (each shows the full audio
/// bar, so the slim QuranPlayerBar stays out of the way). A reader in a
/// hidden tab or under another page is not in front.
class OpenReaders extends Notifier<List<int>> {
  @override
  List<int> build() => const [];
  void add(int surah) => state = [...state, surah];
  void remove(int surah) {
    final i = state.indexOf(surah);
    if (i >= 0) state = [...state]..removeAt(i);
  }
}

final openReadersProvider = NotifierProvider<OpenReaders, List<int>>(OpenReaders.new);

class AudioBar extends ConsumerWidget {
  const AudioBar({super.key, this.surah});
  final Surah? surah;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final audio = ref.watch(quranAudioProvider);
    final ctrl = ref.read(quranAudioProvider.notifier);
    final reciters = ref.watch(readSideProvider).value?.reciters ?? const <Reciter>[];
    final reciter = reciters.where((r) => r.id == audio.reciterId).firstOrNull ?? reciters.firstOrNull;
    final text = Theme.of(context).textTheme;
    return SafeArea(
      top: false,
      child: Glass(
        key: const ValueKey('audio-bar'),
        margin: const EdgeInsets.fromLTRB(6, 0, 6, 6),
        radius: 26,
        padding: const EdgeInsets.fromLTRB(4, 8, 4, 2),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  audio.span != null
                      ? audio.label
                      : [
                          'Ayah ${audio.surah}:${audio.ayah}',
                          if (audio.repeat > 1) 'play ${audio.played + 1} of ${audio.repeat}',
                          if (audio.range case (final f, final t)?) 'range $f-$t, ${audio.rangeDone + 1} of ${audio.rangeLoops}',
                          if (audio.speed != 1) speedLabel(audio.speed),
                        ].join(' · '),
                  key: const ValueKey('audio-bar-status'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.titleSmall,
                ),
              ),
            ]),
            if (reciter != null)
              Container(
                padding: const EdgeInsets.only(left: 10),
                alignment: Alignment.centerLeft,
                child: Text(
                  'Recited by ${reciter.name} · from ${Uri.tryParse(reciter.urlPattern)?.host ?? ''}',
                  key: const ValueKey('reciter-credit'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: text.bodySmall,
                ),
              ),
            if (audio.error != null)
              Padding(
                padding: const EdgeInsets.only(left: 10),
                child: Row(children: [
                  Expanded(child: Text(audio.error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
                  TextButton(
                    key: const ValueKey('audio-retry'),
                    onPressed: audio.surah == null || audio.ayah == null ? null : () => ctrl.start(audio.surah!, audio.ayah!),
                    child: const Text('Try again'),
                  ),
                ]),
              ),
            // Seven buttons: a narrow phone with large text gets the
            // compact ones, so none is cut.
            LayoutBuilder(builder: (context, box) => IconButtonTheme(
              data: IconButtonThemeData(
                style: IconButton.styleFrom(visualDensity: box.maxWidth < 7 * 48 ? VisualDensity.compact : null),
              ),
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              IconButton(tooltip: 'Previous ayah', icon: const Icon(Icons.skip_previous), onPressed: ctrl.previous),
              IconButton.filled(
                tooltip: audio.playing ? 'Pause' : 'Play',
                style: IconButton.styleFrom(backgroundColor: RattilColors.ink, foregroundColor: Colors.white),
                icon: Icon(audio.playing ? Icons.pause : Icons.play_arrow, color: Colors.white),
                onPressed: ctrl.togglePause,
              ),
              IconButton(tooltip: 'Next ayah', icon: const Icon(Icons.skip_next), onPressed: ctrl.next),
              PopupMenuButton<int>(
                tooltip: 'Repeat each ayah',
                icon: Badge(
                  isLabelVisible: audio.repeat > 1,
                  label: Text('${audio.repeat}'),
                  child: const Icon(Icons.repeat),
                ),
                onSelected: ctrl.setRepeat,
                itemBuilder: (_) => [
                  for (final n in const [1, 3, 5, 10, 20]) PopupMenuItem(value: n, child: Text(n == 1 ? 'Play once' : 'Repeat $n times')),
                ],
              ),
              PopupMenuButton<String>(
                tooltip: 'Reciter',
                icon: const Icon(Icons.record_voice_over_outlined),
                onSelected: ctrl.chooseReciter,
                itemBuilder: (_) => [
                  for (final r in reciters) CheckedPopupMenuItem(value: r.id, checked: r.id == reciter?.id, child: Text(r.name)),
                ],
              ),
              IconButton(
                tooltip: 'Repeat range and sleep timer',
                icon: Badge(
                  isLabelVisible: audio.range != null || audio.sleepAt != null || audio.sleepAtEnd,
                  child: const Icon(Icons.timer_outlined),
                ),
                onPressed: () => showListenOptions(context),
              ),
              IconButton(tooltip: 'Stop', icon: const Icon(Icons.stop), onPressed: ctrl.stop),
            ]),
            )),
          ]),
      ),
    );
  }
}

/// R6-2: ▶ at the end of a surah in the list: listen without opening it.
/// While that surah plays, it pauses and resumes.
class _SurahPlay extends ConsumerWidget {
  const _SurahPlay({required this.surah});
  final Surah surah;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final audio = ref.watch(quranAudioProvider);
    final ctrl = ref.read(quranAudioProvider.notifier);
    final here = audio.active && audio.surah == surah.number;
    return IconButton(
      key: ValueKey('surah-play-${surah.number}'),
      tooltip: here && audio.playing ? 'Pause' : 'Listen to ${surah.name}',
      color: RattilColors.ink,
      visualDensity: VisualDensity.compact,
      icon: Icon(here && audio.playing ? Icons.pause_circle_outline : Icons.play_circle_outline),
      onPressed: () => here ? ctrl.togglePause() : ctrl.start(surah.number, 1),
    );
  }
}

/// R6-2, section 1: the card at the top of a surah. "Listen to the surah"
/// (or "Continue from ayah N" where the person stopped), the reciter, and
/// the repeat and sleep options. Shown only while listening is on.
class SurahListenCard extends ConsumerWidget {
  const SurahListenCard({super.key, required this.surah});
  final Surah surah;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final audio = ref.watch(quranAudioProvider);
    final ctrl = ref.read(quranAudioProvider.notifier);
    final place = ref.watch(listenPlaceProvider);
    final reciters = ref.watch(readSideProvider).value?.reciters ?? const <Reciter>[];
    final reciter = reciters.where((r) => r.id == audio.reciterId).firstOrNull ?? reciters.firstOrNull;
    final here = audio.active && audio.surah == surah.number;
    final resume = !here && place != null && place.$1 == surah.number && place.$2 > 1 && place.$2 < surah.ayahCount
        ? place.$2
        : null;
    final String label;
    final IconData icon;
    final VoidCallback onPressed;
    if (here) {
      label = audio.playing ? 'Pause' : 'Resume';
      icon = audio.playing ? Icons.pause : Icons.play_arrow;
      onPressed = ctrl.togglePause;
    } else if (resume != null) {
      label = 'Continue from ayah $resume';
      icon = Icons.play_arrow;
      onPressed = () => ctrl.start(surah.number, resume);
    } else {
      label = 'Listen to the surah';
      icon = Icons.play_arrow;
      onPressed = () => ctrl.start(surah.number, 1);
    }
    return Glass(
      key: const ValueKey('surah-listen-card'),
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
      radius: 22,
      child: SizedBox(
        width: double.infinity,
        child: Wrap(spacing: 4, runSpacing: 2, crossAxisAlignment: WrapCrossAlignment.center, children: [
        FilledButton.icon(
          key: const ValueKey('surah-listen'),
          onPressed: onPressed,
          icon: Icon(icon),
          label: Text(label),
        ),
        Row(mainAxisSize: MainAxisSize.min, children: [
          if (reciters.length > 1)
            PopupMenuButton<String>(
              key: const ValueKey('surah-reciter'),
              tooltip: 'Reciter: ${reciter?.name ?? ''}',
              icon: const Icon(Icons.record_voice_over_outlined, color: RattilColors.ink),
              onSelected: ctrl.chooseReciter,
              itemBuilder: (_) => [
                for (final r in reciters) CheckedPopupMenuItem(value: r.id, checked: r.id == reciter?.id, child: Text(r.name)),
              ],
            ),
          IconButton(
            key: const ValueKey('surah-listen-options'),
            tooltip: 'Repeat and sleep timer',
            color: RattilColors.ink,
            icon: const Icon(Icons.timer_outlined),
            onPressed: () async {
              if (!here) await ctrl.start(surah.number, resume ?? 1);
              if (context.mounted) await showListenOptions(context);
            },
          ),
          IconButton(
            key: const ValueKey('surah-memorise'),
            tooltip: 'Memorise',
            color: RattilColors.ink,
            icon: const Icon(Icons.psychology_outlined),
            onPressed: () => showMemoriseSheet(
              context,
              AyahRange.inSurah(surah.number, 1, surah.ayahCount.clamp(1, 5)),
              adjustable: true,
            ),
          ),
        ]),
        if (resume != null)
          TextButton(
            key: const ValueKey('surah-listen-start'),
            style: TextButton.styleFrom(foregroundColor: RattilColors.ink, visualDensity: VisualDensity.compact),
            onPressed: () => ctrl.start(surah.number, 1),
            child: const Text('From the start'),
          ),
      ]),
      ),
    );
  }
}

/// A surah or juz number in a thin ring.
class _NumberBadge extends StatelessWidget {
  const _NumberBadge(this.n);
  final int n;

  @override
  Widget build(BuildContext context) => Container(
        width: 40,
        height: 40,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: const Color(0x59FFFFFF),
          border: Border.all(color: const Color(0x40000000)),
        ),
        child: Text('$n', style: Theme.of(context).textTheme.labelLarge),
      );
}

// ------------------------------------------------------------------ bookmarks
class BookmarksScreen extends StatelessWidget {
  const BookmarksScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: const Text('Bookmarks')), body: const BookmarksList());
}

/// Every bookmarked ayah; tapping one opens it.
class BookmarksList extends ConsumerWidget {
  const BookmarksList({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final quran = ref.watch(quranProvider).value;
    return AsyncView(
        value: ref.watch(bookmarksProvider),
        onRetry: () => ref.invalidate(bookmarksProvider),
        builder: (marks) => marks.isEmpty
            ? const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('No bookmarks yet. Tap the bookmark on any ayah to keep it here.', textAlign: TextAlign.center),
                ),
              )
            : ListView(children: [
                for (final m in marks)
                  ListTile(
                    leading: const Icon(Icons.bookmark),
                    title: Text(quran == null ? '${m.surah}:${m.ayah}' : '${quran.surah(m.surah).name} ${m.surah}:${m.ayah}'),
                    subtitle: quran == null
                        ? null
                        : Text(quran.ayah(m.surah, m.ayah).text,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textDirection: TextDirection.rtl,
                            style: const TextStyle(fontFamily: quranFontFamily, fontSize: 18)),
                    onTap: () => openSurah(context, m.surah, ayah: m.ayah),
                  ),
              ]),
    );
  }
}

// ------------------------------------------------------------------ about
/// Where the Quran text, names, font, recitations and Adhkar come from, with
/// the Tanzil notice as Tanzil requires.
class AboutTextScreen extends ConsumerWidget {
  const AboutTextScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final side = ref.watch(readSideProvider).value;
    final quran = ref.watch(quranProvider).value;
    Widget h(String s) => Padding(padding: const EdgeInsets.only(top: 16, bottom: 4), child: Text(s, style: text.titleMedium));
    return Scaffold(
      appBar: AppBar(title: const Text('About the text')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        h('Quran text'),
        const Text('The Arabic text is the Tanzil Quran Text (Uthmani, version 1.1) from the Tanzil Project, '
            'used exactly as published. It is not changed in any way.'),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => launchUrl(Uri.parse('https://tanzil.net'), mode: LaunchMode.externalApplication),
            child: const Text('tanzil.net'),
          ),
        ),
        if (quran != null) ...[
          SelectableText(quran.textNotice, style: text.bodySmall?.copyWith(fontFamily: 'monospace')),
          const SizedBox(height: 8),
          Text(quran.metadataNotice, style: text.bodySmall),
        ],
        h('Printed pages (Page view)'),
        const Text(
          'The Page view shows the Madani mushaf with the King Fahd Glorious Quran Printing Complex (KFGQPC) '
          'QCF version 2 page fonts, one font per page, and their line layout. Each page is downloaded once, '
          'exactly as published, and checked against its recorded checksum.',
        ),
        const SizedBox(height: 4),
        Text(
          'Fonts: copyright King Fahd Glorious Quran Printing Complex, Madinah. The Complex grants free use, '
          'copying and distribution, and does not allow the fonts to be sold, modified or altered. '
          'Line layout: Quran.com page data, via the mushaf-layout project.',
          key: const ValueKey('mushaf-credit'),
          style: text.bodySmall,
        ),
        h('Translations'),
        const Text('English: Mohammed Marmaduke Pickthall (1930). Urdu: Fateh Muhammad Jalandhry, or Abul A\'la '
            'Maududi. Hindi: Suhel Farooq Khan and Saifur Rahman Nadwi. As published by the Tanzil Project '
            '(tanzil.net), downloaded once and never changed. The translators and publishers keep their rights.'),
        h('Surah names'),
        const Text('English surah names: quran-meta (MIT licence).'),
        h('Font'),
        const Text('Amiri Quran by Khaled Hosny and Sebastian Kosch, SIL Open Font License 1.1.'),
        h('Recitations'),
        const Text('Recitations stream from the reciter\'s web address set by the academy (by default everyayah.com). '
            'They are not stored in the app.'),
        h('Adhkar'),
        const Text('Morning and evening adhkar: "Morning and Evening Adhkar DB" by Seen Arabic (MIT licence), based on '
            'Hisn al-Muslim by Sheikh Sa\'id bin Ali bin Wahf al-Qahtani. Each dhikr shows its hadith source. '
            'Other categories are pending review.'),
        h('Checked by'),
        Text(side?.reviewedBy == null
            ? 'Not yet reviewed.'
            : '${side!.reviewedBy}${side.reviewedAt == null ? '' : ', ${side.reviewedAt!.toLocal().toString().substring(0, 10)}'}'),
      ]),
    );
  }
}
