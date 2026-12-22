import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/companion/notes_repository.dart';
import '../../data/reader_repository.dart';
import '../../shared/async_view.dart';
import '../../shared/text_dialog.dart';
import '../companion/quran_extras.dart';
import 'quran_audio.dart';
import 'quran_data.dart';

// ------------------------------------------------------------------ settings
const _fontKey = 'reader.fontSize';
const _translationKey = 'reader.showTranslation';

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

class ShowTranslation extends Notifier<bool> {
  @override
  bool build() {
    unawaited(SharedPreferences.getInstance().then((p) {
      final v = p.getBool(_translationKey);
      if (v != null && ref.mounted) state = v;
    }));
    return false;
  }

  Future<void> toggle() async {
    state = !state;
    await (await SharedPreferences.getInstance()).setBool(_translationKey, state);
  }
}

final showTranslationProvider = NotifierProvider<ShowTranslation, bool>(ShowTranslation.new);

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

// ------------------------------------------------------------------ Quran tab
/// Surahs and juz, search, "Continue reading" and bookmarks.
class QuranTab extends ConsumerStatefulWidget {
  const QuranTab({super.key});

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
          : AsyncView(
              value: ref.watch(quranProvider),
              onRetry: () => ref.invalidate(quranProvider),
              builder: _list,
            ),
    );
  }

  Widget _list(QuranText quran) {
    final place = ref.watch(readingPlaceProvider).value;
    final surahs = quran.search(_search.text);
    final text = Theme.of(context).textTheme;
    return ListView(
      key: const PageStorageKey('quran-list'),
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        if (place != null && place.surah >= 1 && place.surah <= 114)
          Card(
            margin: const EdgeInsets.fromLTRB(12, 12, 12, 0),
            child: ListTile(
              leading: const Icon(Icons.play_circle_outline),
              title: const Text('Continue reading'),
              subtitle: Text('${quran.surah(place.surah).name} ${place.surah}:${place.ayah}'),
              onTap: () => openSurah(context, place.surah, ayah: place.ayah),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('Surahs')),
                ButtonSegment(value: true, label: Text('Juz')),
              ],
              selected: {_juz},
              onSelectionChanged: (v) => setState(() => _juz = v.first),
            ),
            TextButton.icon(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const BookmarksScreen())),
              icon: const Icon(Icons.bookmarks_outlined),
              label: const Text('Bookmarks'),
            ),
            TextButton.icon(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AboutTextScreen())),
              icon: const Icon(Icons.info_outline),
              label: const Text('About the text'),
            ),
            // B-078: search the text, read by page, notes.
            TextButton.icon(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const QuranSearchScreen())),
              icon: const Icon(Icons.manage_search),
              label: const Text('Search'),
            ),
            TextButton.icon(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const QuranPagesScreen())),
              icon: const Icon(Icons.auto_stories_outlined),
              label: const Text('Pages'),
            ),
            TextButton.icon(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const NotesScreen())),
              icon: const Icon(Icons.sticky_note_2_outlined),
              label: const Text('Notes'),
            ),
          ]),
        ),
        if (!_juz) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: TextField(
              controller: _search,
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), labelText: 'Find a surah by name or number'),
              onChanged: (_) => setState(() {}),
            ),
          ),
          if (surahs.isEmpty) const ListTile(title: Text('No surah matches.')),
          for (final s in surahs)
            ListTile(
              key: ValueKey('surah-${s.number}'),
              leading: CircleAvatar(child: Text('${s.number}')),
              title: Text('${s.name} · ${s.meaning}', maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text('${s.ayahCount} ayahs · ${s.place}'),
              trailing: Text(s.arabicName, style: const TextStyle(fontFamily: quranFontFamily, fontSize: 20)),
              onTap: () => openSurah(context, s.number),
            ),
        ] else
          for (final j in quran.juzs)
            ListTile(
              key: ValueKey('juz-${j.number}'),
              leading: CircleAvatar(child: Text('${j.number}')),
              title: Text('Juz ${j.number}', style: text.titleMedium),
              subtitle: Text('Starts at ${quran.surah(j.surah).name} ${j.surah}:${j.ayah}'),
              onTap: () => openSurah(context, j.surah, ayah: j.ayah),
            ),
      ],
    );
  }
}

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
  final _built = <int, BuildContext>{};
  final _scroll = ScrollController();
  AyahRef? _saved;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _savePlace(AyahRef(widget.surah, _start)));
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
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
    if (best != null) unawaited(_savePlace(AyahRef(widget.surah, best)));
  }

  void _follow(QuranAudioState? before, QuranAudioState now) {
    if (now.surah != widget.surah || now.ayah == null || now.ayah == before?.ayah) return;
    final c = _built[now.ayah];
    if (c != null && c.mounted) {
      unawaited(Scrollable.ensureVisible(c, duration: const Duration(milliseconds: 300), alignment: 0.1));
    } else if (now.ayah! < _start) {
      setState(() => _start = 1);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(quranAudioProvider, _follow);
    final quran = ref.watch(quranProvider);
    final side = ref.watch(readSideProvider).value ?? ReadSide.off;
    final translation = ref.watch(translationProvider).value;
    final showTranslation = ref.watch(showTranslationProvider) && translation != null;
    final audio = ref.watch(quranAudioProvider);
    final marks = {...?ref.watch(bookmarksProvider).value};
    final notes = ref.watch(ayahNotesProvider).value ?? const <AyahRef, String>{};
    final fontSize = ref.watch(readerFontSizeProvider);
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
          if (translation != null)
            IconButton(
              tooltip: showTranslation ? 'Hide translation' : 'Show translation',
              icon: Icon(showTranslation ? Icons.translate : Icons.translate_outlined),
              onPressed: () => ref.read(showTranslationProvider.notifier).toggle(),
            ),
          // Text size, theme and translations (B-078).
          IconButton(tooltip: 'Reading options', icon: const Icon(Icons.format_size), onPressed: () => showReadingOptions(context)),
        ],
      ),
      body: ReadingThemeBox(child: AsyncView(
        value: quran,
        onRetry: () => ref.invalidate(quranProvider),
        builder: (quran) {
          final s = quran.surah(widget.surah);
          final ayahs = quran.ayahsOf(widget.surah).sublist(_start - 1);
          return NotificationListener<ScrollEndNotification>(
            onNotification: (_) {
              _onScrollEnd();
              return false;
            },
            child: ListView.builder(
              controller: _scroll,
              padding: const EdgeInsets.only(bottom: 24),
              itemCount: ayahs.length + 1,
              itemBuilder: (context, i) {
                if (i == 0) return _header(s);
                final a = ayahs[i - 1];
                return _AyahTile(
                  key: ValueKey('ayah-${a.surah}-${a.number}'),
                  ayah: a,
                  fontSize: fontSize,
                  bookmarked: marks.contains(AyahRef(a.surah, a.number)),
                  playing: audio.isPlaying(a.surah, a.number),
                  translation: showTranslation ? translation.of(a.surah, a.number) : null,
                  note: notes[AyahRef(a.surah, a.number)],
                  onBuilt: (c) => _built[a.number] = c,
                  onGone: () => _built.remove(a.number),
                  onBookmark: () => _toggleBookmark(a, marks),
                  onTap: () => _ayahMenu(a, side, marks),
                );
              },
            ),
          );
        },
      )),
      bottomNavigationBar: audio.active && audio.surah == widget.surah ? AudioBar(surah: surah) : null,
    );
  }

  Widget _header(Surah s) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Column(children: [
          Text(s.arabicName, style: const TextStyle(fontFamily: quranFontFamily, fontSize: 32)),
          Text('${s.meaning} · ${s.ayahCount} ayahs · ${s.place}', textAlign: TextAlign.center),
          if (_start > 1)
            TextButton.icon(
              onPressed: () => setState(() => _start = 1),
              icon: const Icon(Icons.vertical_align_top),
              label: Text('Showing from ayah $_start. Show from the start'),
            ),
        ]),
      );

  Future<void> _toggleBookmark(Ayah a, Set<AyahRef> marks) async {
    final messenger = ScaffoldMessenger.of(context);
    final key = AyahRef(a.surah, a.number);
    final on = !marks.contains(key);
    try {
      await ref.read(readerRepositoryProvider).setBookmark(key, on);
      ref.invalidate(bookmarksProvider);
      showMessage(messenger, on ? 'Bookmarked ${a.surah}:${a.number}.' : 'Bookmark removed.');
    } catch (e) {
      showMessage(messenger, 'Could not save the bookmark. Check your connection and try again.');
    }
  }

  Future<void> _ayahMenu(Ayah a, ReadSide side, Set<AyahRef> marks) async {
    final key = AyahRef(a.surah, a.number);
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(title: Text('Ayah ${a.surah}:${a.number}', style: Theme.of(c).textTheme.titleMedium)),
          if (side.audio)
            ListTile(leading: const Icon(Icons.play_arrow), title: const Text('Listen from here'), onTap: () => Navigator.pop(c, 'play')),
          ListTile(
            leading: Icon(marks.contains(key) ? Icons.bookmark_remove_outlined : Icons.bookmark_add_outlined),
            title: Text(marks.contains(key) ? 'Remove bookmark' : 'Bookmark this ayah'),
            onTap: () => Navigator.pop(c, 'bookmark'),
          ),
          ListTile(leading: const Icon(Icons.flag_outlined), title: const Text('Keep my place here'), onTap: () => Navigator.pop(c, 'place')),
          ListTile(leading: const Icon(Icons.sticky_note_2_outlined), title: const Text('Add a note'), onTap: () => Navigator.pop(c, 'note')),
        ]),
      ),
    );
    if (!mounted) return;
    switch (choice) {
      case 'play':
        await ref.read(quranAudioProvider.notifier).start(a.surah, a.number);
      case 'bookmark':
        await _toggleBookmark(a, marks);
      case 'note':
        await editAyahNote(context, ref, key);
      case 'place':
        _saved = null;
        await _savePlace(key);
        if (mounted) showMessage(ScaffoldMessenger.of(context), 'Your place is saved.');
    }
  }
}

class _AyahTile extends StatefulWidget {
  const _AyahTile({
    super.key,
    required this.ayah,
    required this.fontSize,
    required this.bookmarked,
    required this.playing,
    required this.translation,
    this.note,
    required this.onBuilt,
    required this.onGone,
    required this.onBookmark,
    required this.onTap,
  });
  final Ayah ayah;
  final double fontSize;
  final bool bookmarked;
  final bool playing;
  final String? translation;
  final String? note;
  final void Function(BuildContext) onBuilt;
  final VoidCallback onGone;
  final VoidCallback onBookmark;
  final VoidCallback onTap;

  @override
  State<_AyahTile> createState() => _AyahTileState();
}

class _AyahTileState extends State<_AyahTile> {
  @override
  void dispose() {
    widget.onGone();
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
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 8, 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Text('${a.surah}:${a.number}', style: Theme.of(context).textTheme.labelMedium),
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
              '${a.text} \u06DD${arabicNumber(a.number)}',
              textDirection: TextDirection.rtl,
              textAlign: TextAlign.right,
              style: TextStyle(fontFamily: quranFontFamily, fontSize: widget.fontSize, height: 1.9),
            ),
            if (widget.translation != null) ...[
              const SizedBox(height: 4),
              Text(widget.translation!),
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
class AudioBar extends ConsumerWidget {
  const AudioBar({super.key, this.surah});
  final Surah? surah;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final audio = ref.watch(quranAudioProvider);
    final ctrl = ref.read(quranAudioProvider.notifier);
    final reciters = ref.watch(readSideProvider).value?.reciters ?? const <Reciter>[];
    final reciter = reciters.where((r) => r.id == audio.reciterId).firstOrNull ?? reciters.firstOrNull;
    return Material(
      elevation: 6,
      color: Theme.of(context).colorScheme.surfaceContainerHigh,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              Expanded(
                child: Text(
                  [
                    'Ayah ${audio.surah}:${audio.ayah}',
                    if (audio.repeat > 1) 'play ${audio.played + 1} of ${audio.repeat}',
                    if (audio.range case (final f, final t)?) 'range $f-$t, ${audio.rangeDone + 1} of ${audio.rangeLoops}',
                    ?reciter?.name,
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ]),
            if (audio.error != null)
              Text(audio.error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              IconButton(tooltip: 'Previous ayah', icon: const Icon(Icons.skip_previous), onPressed: ctrl.previous),
              IconButton.filled(
                tooltip: audio.playing ? 'Pause' : 'Play',
                icon: Icon(audio.playing ? Icons.pause : Icons.play_arrow),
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
          ]),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ bookmarks
class BookmarksScreen extends ConsumerWidget {
  const BookmarksScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final quran = ref.watch(quranProvider).value;
    return Scaffold(
      appBar: AppBar(title: const Text('Bookmarks')),
      body: AsyncView(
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
      ),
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
        h('Translation'),
        const Text('No English translation is included yet. One will be added only with a clear licence.'),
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
