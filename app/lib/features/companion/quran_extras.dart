import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/theme.dart';
import '../../core/content_language.dart';
import '../../data/quran_downloads.dart';
import '../../data/quran_translations.dart';
import '../../data/companion/notes_repository.dart';
import '../../data/companion/quran_tools.dart';
import '../../data/reader_repository.dart';
import '../../shared/async_view.dart';
import '../../shared/text_dialog.dart';
import '../reader/quran_audio.dart';
import '../reader/quran_data.dart';
import '../reader/quran_player_bar.dart';
import '../reader/quran_screens.dart';

// ------------------------------------------------------------------ themes
enum ReadingTheme {
  light('Light'),
  sepia('Sepia'),
  dark('Dark');

  const ReadingTheme(this.label);
  final String label;
}

const _themeKey = 'reader.theme';

class ReadingThemeController extends Notifier<ReadingTheme> {
  @override
  ReadingTheme build() {
    unawaited(
      SharedPreferences.getInstance().then((p) {
        final v = ReadingTheme.values.where((t) => t.name == p.getString(_themeKey)).firstOrNull;
        if (v != null && ref.mounted) state = v;
      }),
    );
    return ReadingTheme.light;
  }

  Future<void> set(ReadingTheme t) async {
    state = t;
    await (await SharedPreferences.getInstance()).setString(_themeKey, t.name);
  }
}

final readingThemeProvider = NotifierProvider<ReadingThemeController, ReadingTheme>(ReadingThemeController.new);

/// Wraps the reading area in the chosen theme (light, sepia, dark).
class ReadingThemeBox extends ConsumerWidget {
  const ReadingThemeBox({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(readingThemeProvider);
    if (t == ReadingTheme.light) return child;
    final dark = t == ReadingTheme.dark;
    final base = dark ? RattilTheme.dark() : RattilTheme.light();
    final bg = dark ? const Color(0xFF15191A) : const Color(0xFFF3EEE6);
    final fg = dark ? const Color(0xFFE8E6E1) : const Color(0xFF3B342B);
    return Theme(
      data: base.copyWith(
        scaffoldBackgroundColor: bg,
        textTheme: base.textTheme.apply(bodyColor: fg, displayColor: fg),
        colorScheme: base.colorScheme.copyWith(surface: bg, onSurface: fg),
      ),
      child: ColoredBox(
        color: bg,
        child: DefaultTextStyle.merge(
          style: TextStyle(color: fg),
          child: child,
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ reading options
/// Text size, theme and translations, from the reader's app bar.
Future<void> showReadingOptions(BuildContext context) => showModalBottomSheet<void>(
  // Above the space's bottom bar, so no row is hidden behind it.
  useRootNavigator: true,
  context: context,
  isScrollControlled: true,
  builder: (c) => Consumer(
    builder: (c, ref, _) {
      final size = ref.watch(readerFontSizeProvider);
      final theme = ref.watch(readingThemeProvider);
      final text = Theme.of(c).textTheme;
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Text size', style: text.titleMedium),
              Slider(
                value: size,
                min: ReaderFontSize.min,
                max: ReaderFontSize.max,
                divisions: 12,
                label: size.round().toString(),
                onChanged: (v) => ref.read(readerFontSizeProvider.notifier).set(v),
              ),
              Text('Theme', style: text.titleMedium),
              const SizedBox(height: 8),
              SegmentedButton<ReadingTheme>(
                segments: [for (final t in ReadingTheme.values) ButtonSegment(value: t, label: Text(t.label))],
                selected: {theme},
                onSelectionChanged: (v) => ref.read(readingThemeProvider.notifier).set(v.first),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                key: const ValueKey('basmala-option'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Basmala as a line above ayah 1'),
                subtitle: const Text(
                  'Display only; the text is not changed. Off until the academy\'s teacher confirms it.',
                ),
                value: ref.watch(basmalaHeaderProvider),
                onChanged: (on) => ref.read(basmalaHeaderProvider.notifier).set(on),
              ),
              const SizedBox(height: 8),
              Text('Translation', style: text.titleMedium),
              const TranslationPicker(),
            ],
          ),
        ),
      );
    },
  ),
);

// ------------------------------------------------------------------ notes
/// Add, change or remove the note on an ayah.
Future<void> editAyahNote(BuildContext context, WidgetRef ref, AyahRef at) async {
  final messenger = ScaffoldMessenger.of(context);
  final notes = await ref.read(ayahNotesProvider.future);
  if (!context.mounted) return;
  final text = await showDialog<String>(
    context: context,
    builder: (_) => _EditTextDialog(
      title: 'Note on ${at.surah}:${at.ayah}',
      initial: notes[at] ?? '',
      fieldKey: const ValueKey('note-field'),
      hint: 'Only you can see your notes',
      saveLabel: 'Save note',
      canRemove: (notes[at] ?? '').isNotEmpty,
    ),
  );
  if (text == null) return;
  try {
    await ref.read(notesRepositoryProvider).save(at, text);
    ref.invalidate(ayahNotesProvider);
    showMessage(messenger, text.trim().isEmpty ? 'Note removed.' : 'Note saved.');
  } catch (_) {
    showMessage(messenger, 'Could not save the note. Check your connection and try again.');
  }
}

class NotesScreen extends StatelessWidget {
  const NotesScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: const Text('My notes')), body: const NotesList());
}

/// The reader's notes on ayahs; tapping one opens the ayah.
class NotesList extends ConsumerWidget {
  const NotesList({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final quran = ref.watch(quranProvider).value;
    return AsyncView(
        value: ref.watch(ayahNotesProvider),
        onRetry: () => ref.invalidate(ayahNotesProvider),
        builder: (notes) => notes.isEmpty
            ? const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('No notes yet. Tap an ayah and choose "Add a note".', textAlign: TextAlign.center),
                ),
              )
            : ListView(
                children: [
                  for (final e in notes.entries)
                    ListTile(
                      leading: const Icon(Icons.sticky_note_2_outlined),
                      title: Text(quran == null ? '${e.key}' : '${quran.surah(e.key.surah).name} ${e.key}'),
                      subtitle: Text(e.value, maxLines: 2, overflow: TextOverflow.ellipsis),
                      onTap: () => openSurah(context, e.key.surah, ayah: e.key.ayah),
                    ),
                ],
              ),
    );
  }
}

/// Shows [child] only while Quran reading is on for this person (the
/// switch for everyone narrowed by their modules, B-068).
class QuranOnly extends ConsumerWidget {
  const QuranOnly({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) => AsyncView(
    value: ref.watch(readSideProvider),
    onRetry: () => ref.invalidate(readSideProvider),
    builder: (side) => side.quran ? child : const ReadOffNotice('Quran reading'),
  );
}

// ------------------------------------------------------------------ search
/// Search the Arabic text, or go to an ayah by number ("2:255").
class QuranSearchScreen extends ConsumerStatefulWidget {
  const QuranSearchScreen({super.key, this.initial = ''});

  /// Words to search for straight away (from the Quran tab).
  final String initial;

  @override
  ConsumerState<QuranSearchScreen> createState() => _QuranSearchScreenState();
}

class _QuranSearchScreenState extends ConsumerState<QuranSearchScreen> {
  late final _q = TextEditingController(text: widget.initial);
  late String _query = widget.initial;
  Timer? _wait;

  @override
  void dispose() {
    _wait?.cancel();
    _q.dispose();
    super.dispose();
  }

  /// Searches as you type, a moment after the last key.
  void _typed(String v) {
    _wait?.cancel();
    if (v.trim().isEmpty) {
      setState(() => _query = '');
      return;
    }
    _wait = Timer(const Duration(milliseconds: 300), () {
      if (mounted) setState(() => _query = v);
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Search the Quran')),
    body: QuranOnly(
      child: AsyncView(
        value: ref.watch(quranProvider),
        onRetry: () => ref.invalidate(quranProvider),
        builder: (quran) {
          final results = searchAyahs(quran, _query);
          final surahs = _query.isEmpty ? const <Surah>[] : quran.search(_query).take(5).toList();
          return ListView(
            children: [
              Padding(
                padding: const EdgeInsets.all(12),
                child: TextField(
                  key: const ValueKey('quran-search'),
                  controller: _q,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search),
                    labelText: 'Arabic words, a surah, or 2:255',
                    suffixIcon: _q.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Clear',
                            icon: const Icon(Icons.close),
                            onPressed: () {
                              _q.clear();
                              _typed('');
                            },
                          ),
                  ),
                  onSubmitted: (v) {
                    _wait?.cancel();
                    setState(() => _query = v);
                  },
                  onChanged: _typed,
                ),
              ),
              if (_query.isEmpty)
                Padding(
                  key: const ValueKey('search-hint'),
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Text(
                    'Try 2:255, Yaseen, or an Arabic word. Results show as you type.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              if (_query.isNotEmpty && results.isEmpty && surahs.isEmpty) const ListTile(title: Text('Nothing found.')),
              for (final s in surahs)
                ListTile(
                  leading: CircleAvatar(child: Text('${s.number}')),
                  title: Text('${s.name} · ${s.meaning}'),
                  onTap: () => openSurah(context, s.number),
                ),
              for (final a in results)
                ListTile(
                  key: ValueKey('result-${a.surah}-${a.number}'),
                  title: Text('${quran.surah(a.surah).name} ${a.surah}:${a.number}'),
                  subtitle: Text(
                    a.text,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textDirection: TextDirection.rtl,
                    style: arabicStyle(18),
                  ),
                  onTap: () => openSurah(context, a.surah, ayah: a.number),
                ),
              if (results.length >= 50)
                const Padding(padding: EdgeInsets.all(16), child: Text('Showing the first 50. Add more words to narrow it.')),
            ],
          );
        },
      ),
    ),
  );
}

// ------------------------------------------------------------------ pages
/// The Quran page by page (1 to 604), with a page jump.
class QuranPagesScreen extends ConsumerStatefulWidget {
  const QuranPagesScreen({super.key, this.page = 1});
  final int page;

  @override
  ConsumerState<QuranPagesScreen> createState() => _QuranPagesScreenState();
}

class _QuranPagesScreenState extends ConsumerState<QuranPagesScreen> {
  late final _pages = PageController(initialPage: widget.page - 1);
  late int _page = widget.page;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  Future<void> _jump() async {
    final raw = await showDialog<String>(
      context: context,
      builder: (_) => _EditTextDialog(
        title: 'Go to page',
        initial: '$_page',
        label: 'Page (1 to 604)',
        saveLabel: 'Go',
        number: true,
        fieldKey: const ValueKey('goto-page'),
        validate: (v) {
          final n = int.tryParse(v.trim());
          return n == null || n < 1 || n > quranPages ? 'Pages go from 1 to $quranPages.' : null;
        },
      ),
    );
    final v = int.tryParse(raw ?? '');
    if (v != null && v >= 1 && v <= quranPages && _pages.hasClients) _pages.jumpToPage(v - 1);
  }

  @override
  Widget build(BuildContext context) {
    final size = ref.watch(readerFontSizeProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text('Page $_page'),
        actions: [
          IconButton(tooltip: 'Go to page', icon: const Icon(Icons.pin_outlined), onPressed: _jump),
          IconButton(tooltip: 'Reading options', icon: const Icon(Icons.format_size), onPressed: () => showReadingOptions(context)),
        ],
      ),
      body: QuranOnly(
        child: ReadingThemeBox(
          child: AsyncView(
            value: ref.watch(quranProvider),
            onRetry: () => ref.invalidate(quranProvider),
            builder: (quran) => PageView.builder(
              controller: _pages,
              reverse: true, // right to left, like a mushaf
              itemCount: quranPages,
              onPageChanged: (i) => setState(() => _page = i + 1),
              itemBuilder: (context, i) {
                final ayahs = ayahsOnPage(quran, i + 1);
                final first = ayahs.first;
                return ListView(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  children: [
                    Text(
                      '${quran.surah(first.surah).name} · Juz ${first.juz}',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                    for (final a in ayahs)
                      InkWell(
                        key: ValueKey('page-ayah-${a.surah}-${a.number}'),
                        onTap: () => openSurah(context, a.surah, ayah: a.number),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Text(
                            '${a.text} \u06DD${arabicNumber(a.number)}',
                            textDirection: TextDirection.rtl,
                            textAlign: TextAlign.right,
                            style: arabicStyle(size),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Asks for a page number (1 to 604); the current one starts selected.
Future<int?> askPageNumber(BuildContext context, int current) async {
  final raw = await showDialog<String>(
    context: context,
    builder: (_) => _EditTextDialog(
      title: 'Go to page',
      initial: '$current',
      label: 'Page (1 to 604)',
      saveLabel: 'Go',
      number: true,
      fieldKey: const ValueKey('goto-page'),
      validate: (v) {
        final n = int.tryParse(v.trim());
        return n == null || n < 1 || n > quranPages ? 'Pages go from 1 to $quranPages.' : null;
      },
    ),
  );
  return int.tryParse(raw ?? '');
}

// ------------------------------------------------------------------ listening
/// Repeat a range of ayahs and set a sleep timer, from the audio bar.
Future<void> showListenOptions(BuildContext context) =>
    showModalBottomSheet<void>(context: context, isScrollControlled: true, builder: (c) => const _ListenOptions());

class _ListenOptions extends ConsumerStatefulWidget {
  const _ListenOptions();

  @override
  ConsumerState<_ListenOptions> createState() => _ListenOptionsState();
}

class _ListenOptionsState extends ConsumerState<_ListenOptions> {
  late final QuranAudioState _a = ref.read(quranAudioProvider);
  late int _from = _a.range?.$1 ?? _a.ayah ?? 1;
  late int _to = _a.range?.$2 ?? _a.lastAyah;
  int _loops = 3;

  @override
  Widget build(BuildContext context) {
    final audio = ref.watch(quranAudioProvider);
    final ctrl = ref.read(quranAudioProvider.notifier);
    final last = audio.lastAyah < 1 ? 1 : audio.lastAyah;
    final text = Theme.of(context).textTheme;
    Widget num(String label, int value, int min, int max, ValueChanged<int> set) => Row(
      children: [
        Expanded(child: Text(label)),
        IconButton(tooltip: 'Less', icon: const Icon(Icons.remove), onPressed: value > min ? () => set(value - 1) : null),
        SizedBox(width: 36, child: Text('$value', textAlign: TextAlign.center)),
        IconButton(tooltip: 'More', icon: const Icon(Icons.add), onPressed: value < max ? () => set(value + 1) : null),
      ],
    );
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Repeat a range', style: text.titleMedium),
            num('From ayah', _from, 1, last, (v) => setState(() => _from = v.clamp(1, _to))),
            num('To ayah', _to, _from, last, (v) => setState(() => _to = v)),
            num('Times', _loops, 1, 50, (v) => setState(() => _loops = v)),
            Wrap(
              spacing: 8,
              children: [
                FilledButton(
                  key: const ValueKey('play-range'),
                  onPressed: audio.active
                      ? () {
                          ctrl.setRange(_from, _to, _loops);
                          Navigator.pop(context);
                        }
                      : null,
                  child: const Text('Play range'),
                ),
                if (audio.range != null) OutlinedButton(onPressed: ctrl.clearRange, child: const Text('Play to the end')),
              ],
            ),
            const Divider(height: 32),
            Text('Sleep timer', style: text.titleMedium),
            if (audio.sleepAt != null || audio.sleepAtEnd)
              Text(audio.sleepAtEnd ? 'Stops at the end' : 'Stops at ${TimeOfDay.fromDateTime(audio.sleepAt!.toLocal()).format(context)}'),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final m in const [15, 30, 60])
                  OutlinedButton(
                    onPressed: () => ctrl.setSleep(after: Duration(minutes: m)),
                    child: Text('$m min'),
                  ),
                OutlinedButton(onPressed: () => ctrl.setSleep(atEnd: true), child: const Text('At the end')),
                TextButton(onPressed: () => ctrl.setSleep(), child: const Text('Off')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Listen: the place to choose what to hear, a reciter and a surah. Play
/// starts it here and the player bar appears below; the bar opens the text
/// to read along, and the phone's notification keeps the controls when the
/// app is left.
class ListenScreen extends ConsumerWidget {
  const ListenScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    appBar: AppBar(title: const Text('Choose what to hear')),
    bottomNavigationBar: QuranPlayerHost.of(context) ? null : const SafeArea(top: false, child: QuranPlayerBar()),
    body: AsyncView(
      value: ref.watch(readSideProvider),
      onRetry: () => ref.invalidate(readSideProvider),
      builder: (side) => !side.audio
          ? const ReadOffNotice('Listening')
          : AsyncView(
              value: ref.watch(quranProvider),
              onRetry: () => ref.invalidate(quranProvider),
              builder: (quran) => _ListenList(quran: quran, reciters: side.reciters),
            ),
    ),
  );
}

class _ListenList extends ConsumerWidget {
  const _ListenList({required this.quran, required this.reciters});
  final QuranText quran;
  final List<Reciter> reciters;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final audio = ref.watch(quranAudioProvider);
    final ctrl = ref.read(quranAudioProvider.notifier);
    final reciter = reciters.where((r) => r.id == audio.reciterId).firstOrNull ?? reciters.firstOrNull;
    final text = Theme.of(context).textTheme;
    return ListView(
      padding: bottomRoom(context),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(pageGutter, 4, pageGutter, 4),
          child: Text(
            'Pick a reciter and a surah. It keeps playing when you leave the app; '
            'stop it from the bar below or the phone\'s notification. Tap the bar to read along.',
            key: const ValueKey('listen-help'),
            style: text.bodyMedium?.copyWith(color: RattilColors.ink2),
          ),
        ),
        if (reciters.length > 1)
          PopupMenuButton<String>(
            key: const ValueKey('listen-reciter'),
            tooltip: 'Choose the reciter',
            onSelected: ctrl.chooseReciter,
            itemBuilder: (_) => [
              for (final r in reciters) CheckedPopupMenuItem(value: r.id, checked: r.id == reciter?.id, child: Text(r.name)),
            ],
            child: ListTile(
              leading: const Icon(Icons.record_voice_over_outlined, color: RattilColors.ink),
              title: const Text('Reciter'),
              subtitle: Text(reciter?.name ?? '', maxLines: 1, overflow: TextOverflow.ellipsis),
              trailing: const Icon(Icons.expand_more),
            ),
          )
        else if (reciter != null)
          ListTile(
            leading: const Icon(Icons.record_voice_over_outlined, color: RattilColors.ink),
            title: const Text('Reciter'),
            subtitle: Text(reciter.name, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
        const Divider(height: 1),
        for (final s in quran.surahs)
          ListTile(
            key: ValueKey('listen-${s.number}'),
            leading: CircleAvatar(child: Text('${s.number}')),
            title: Text('${s.name} · ${s.meaning}', maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text('${s.ayahCount} ayahs'),
            trailing: Icon(audio.surah == s.number ? Icons.graphic_eq : Icons.play_circle_outline, color: RattilColors.ink),
            onTap: () => unawaited(ctrl.start(s.number, 1)),
          ),
      ],
    );
  }
}

/// A one-field dialog that owns its controller (so it stays valid while the
/// dialog animates closed). Returns the text, '' for Remove, null for Cancel.
class _EditTextDialog extends StatefulWidget {
  const _EditTextDialog({
    required this.title,
    required this.initial,
    required this.saveLabel,
    this.fieldKey,
    this.hint,
    this.label,
    this.canRemove = false,
    this.number = false,
    this.validate,
  });
  final String title;
  final String initial;
  final String saveLabel;
  final Key? fieldKey;
  final String? hint;
  final String? label;
  final bool canRemove;
  final bool number;

  /// An error to show instead of closing, or null when the text is fine.
  final String? Function(String)? validate;

  @override
  State<_EditTextDialog> createState() => _EditTextDialogState();
}

class _EditTextDialogState extends State<_EditTextDialog> {
  // A number starts selected, so typing replaces it ("604", not "1604").
  late final _c = TextEditingController(text: widget.initial)
    ..selection = widget.number
        ? TextSelection(baseOffset: 0, extentOffset: widget.initial.length)
        : TextSelection.collapsed(offset: widget.initial.length);
  String? _error;

  void _save() {
    final error = widget.validate?.call(_c.text);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.pop(context, _c.text);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      key: widget.fieldKey,
      controller: _c,
      autofocus: widget.number,
      onSubmitted: widget.number ? (_) => _save() : null,
      onChanged: _error == null ? null : (_) => setState(() => _error = null),
      keyboardType: widget.number ? TextInputType.number : TextInputType.multiline,
      maxLines: widget.number ? 1 : 5,
      minLines: widget.number ? 1 : 2,
      maxLength: widget.number ? null : 2000,
      decoration: InputDecoration(hintText: widget.hint, labelText: widget.label, errorText: _error),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      if (widget.canRemove) TextButton(onPressed: () => Navigator.pop(context, ''), child: const Text('Remove')),
      FilledButton(onPressed: _save, child: Text(widget.saveLabel)),
    ],
  );
}

// ------------------------------------------------------------------ translation picker
/// None, English, Urdu or Hindi under the Arabic. The default follows the
/// person's country until they choose; a language not yet on the phone
/// shows its download size.
class TranslationPicker extends ConsumerStatefulWidget {
  const TranslationPicker({super.key});

  @override
  ConsumerState<TranslationPicker> createState() => _TranslationPickerState();
}

class _TranslationPickerState extends ConsumerState<TranslationPicker> {
  String? _busy;

  Future<void> _pick(String id, bool have) async {
    final messenger = ScaffoldMessenger.of(context);
    await ref.read(translationChoiceProvider.notifier).set(id);
    if (have || id == noTranslation || !mounted) return;
    setState(() => _busy = id);
    try {
      await downloadTranslation(ref, id);
    } catch (e) {
      showMessage(messenger, 'Could not download the translation. Connect to the internet and try again.');
    }
    if (mounted) setState(() => _busy = null);
  }

  @override
  Widget build(BuildContext context) {
    final manifest = ref.watch(quranManifestProvider).value;
    final have = ref.watch(downloadedTranslationsProvider).value ?? const <String>{};
    final wanted = ref.watch(wantedTranslationProvider);
    final chosen = ref.watch(translationChoiceProvider) != null;
    final byLanguage = {for (final l in ContentLanguage.values) l: defaultTranslationFor[l]!};
    final infos = {for (final t in manifest?.translations ?? const <TranslationInfo>[]) t.id: t};
    Widget row(String key, String title, String? subtitle, String id) {
      final on = wanted == id;
      final has = id == noTranslation || have.contains(id);
      final size = infos[id] == null ? 0 : manifest!.files[infos[id]!.file]?.bytes ?? 0;
      return ListTile(
        key: ValueKey(key),
        contentPadding: EdgeInsets.zero,
        leading: Icon(on ? Icons.radio_button_checked : Icons.radio_button_unchecked),
        title: Text(title),
        subtitle: subtitle == null && has
            ? null
            : Text([
                ?subtitle,
                if (!has) 'Download ${megabytes(size)}',
              ].join(' · ')),
        trailing: _busy == id ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : null,
        onTap: () => _pick(id, has),
      );
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (!chosen)
        Text('Chosen for your country until you pick one.', style: Theme.of(context).textTheme.bodySmall),
      row('translation-none', 'None', null, noTranslation),
      for (final e in byLanguage.entries) ...[
        row('translation-${e.key.code}', e.key.label, infos[e.value]?.by, e.value),
        // The second Urdu translation, under the first.
        if (e.key == ContentLanguage.urdu && infos['ur.maududi'] != null)
          row('translation-ur-maududi', 'Urdu', infos['ur.maududi']!.by, 'ur.maududi'),
      ],
    ]);
  }
}
