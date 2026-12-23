import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show NumberFormat;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/clock.dart';
import '../../core/theme.dart';
import '../../data/companion/hadith_library.dart';
import '../../shared/async_view.dart';
import '../../shared/info_button.dart';
import '../../shared/text_dialog.dart';
import '../reader/quran_data.dart';

// The hadith books: the library (book list and Hadith of the day), a book's
// chapters with search, a chapter's hadith, and one hadith with copy, share
// and bookmark. Text, translations and grades are shown exactly as the
// dataset has them (assets/hadith/SOURCE.md).

const _sourceHelp =
    'The books come from the open "hadith-api" dataset by Fawaz Ahmed (public domain, Unlicense), at a fixed version. '
    'Arabic with English and Urdu translations; English of Sahih al-Bukhari by Muhsin Khan and of Sahih Muslim by '
    'Abdul Hamid Siddiqui. Grades are the named scholars\' grades as the dataset gives them; Bukhari and Muslim have none '
    'listed. Each book is checked after download so it matches the dataset exactly. Riyad as-Salihin is not added yet: '
    'no openly licensed copy was found.';

void _push(BuildContext context, Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

TextStyle _arabicStyle(double size) => TextStyle(fontFamily: quranFontFamily, fontSize: size, height: 1.9, color: RattilColors.ink);

/// Hadith: Hadith of the day, the books with their size and download state,
/// and bookmarks. Link it from Dhikr, More, Hadith.
class HadithLibraryScreen extends ConsumerWidget {
  const HadithLibraryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lang = ref.watch(hadithLangProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Hadith'),
        actions: [
          IconButton(
            key: const ValueKey('hadith-bookmarks'),
            tooltip: 'Bookmarks',
            icon: const Icon(Icons.bookmarks_outlined),
            onPressed: () => _push(context, const HadithBookmarksScreen()),
          ),
          const _LangMenu(),
        ],
      ),
      body: AsyncView(
        what: 'the hadith books',
        value: ref.watch(hadithLibraryProvider),
        onRetry: () => ref.invalidate(hadithLibraryProvider),
        builder: (lib) {
          if (ref.watch(hadithLicensedProvider).value == false) {
            return const _ComingSoonCard();
          }
          final downloaded = ref.watch(hadithDownloadedProvider).value ?? const <String>{};
          final text = Theme.of(context).textTheme;
          return GutterList(
            top: 4,
            children: [
              Text('Arabic with ${lang.label}. Books download once, then work offline.', style: text.bodySmall),
              const SizedBox(height: 8),
              const _HadithOfTheDay(),
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 16, 0, 6),
                child: Row(children: [
                  const Expanded(child: Text('Books', style: TextStyle(fontSize: RattilType.section, fontWeight: FontWeight.w600))),
                  const InfoButton(title: 'About these books', text: _sourceHelp),
                ]),
              ),
              Glass(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(children: [
                  for (final b in lib.index.books)
                    ListTile(
                      key: ValueKey('hadith-book-${b.id}'),
                      title: Text(b.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text(
                        '${_count(b.count)} · ${b.bundled ? 'In the app' : downloaded.contains(b.id) ? 'On this phone' : hadithSize(b.downloadBytes(lang))}',
                      ),
                      trailing: b.bundled
                          ? const Icon(Icons.chevron_right)
                          : IconButton(
                              key: ValueKey('hadith-download-${b.id}'),
                              tooltip: downloaded.contains(b.id) ? 'Downloaded' : 'Download for offline',
                              icon: Icon(downloaded.contains(b.id) ? Icons.offline_pin_outlined : Icons.download_outlined),
                              onPressed: () => showHadithDownloadSheet(context, b),
                            ),
                      onTap: () => openHadithBook(context, ref, b),
                    ),
                  for (final t in hadithNotYetAdded)
                    ListTile(
                      enabled: false,
                      title: Text(t),
                      subtitle: const Text('Not added yet'),
                    ),
                ]),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// "7,563 hadith".
String _count(int n) => '${NumberFormat.decimalPattern('en_US').format(n)} hadith';

/// B-209: one card while the books' licence is not on file (live build).
class _ComingSoonCard extends StatelessWidget {
  const _ComingSoonCard();

  @override
  Widget build(BuildContext context) => GutterList(children: [
    Glass(
      key: const ValueKey('hadith-coming-soon'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Coming soon', style: TextStyle(fontSize: RattilType.cardTitle, fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        Text(
          'Sahih al-Bukhari, Sahih Muslim, Abu Dawud, Tirmidhi, Nasa\'i, Ibn Majah, Muwatta Malik, Riyad as-Salihin '
          'and the 40 Hadith of an-Nawawi.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      ]),
    ),
  ]);
}

/// Opens a book: at once when it is on the phone, else after the download
/// sheet.
Future<void> openHadithBook(BuildContext context, WidgetRef ref, HadithBookInfo book) async {
  final lib = await ref.read(hadithLibraryProvider.future);
  final lang = ref.read(hadithLangProvider);
  final ready = await lib.isDownloaded(book, lang);
  if (!context.mounted) return;
  if (!ready) {
    final ok = await showHadithDownloadSheet(context, book, openAfter: true);
    if (ok != true || !context.mounted) return;
  }
  _push(context, HadithChaptersScreen(bookId: book.id));
}

/// "Download for offline": the size, a progress bar, and Remove when the
/// book is already on the phone. True when the book is ready.
Future<bool?> showHadithDownloadSheet(BuildContext context, HadithBookInfo book, {bool openAfter = false}) =>
    showModalBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => _DownloadSheet(book: book, openAfter: openAfter),
    );

class _DownloadSheet extends ConsumerStatefulWidget {
  const _DownloadSheet({required this.book, required this.openAfter});
  final HadithBookInfo book;
  final bool openAfter;

  @override
  ConsumerState<_DownloadSheet> createState() => _DownloadSheetState();
}

class _DownloadSheetState extends ConsumerState<_DownloadSheet> {
  double? _progress;
  String? _error;
  bool? _have;

  @override
  void initState() {
    super.initState();
    _check();
  }

  Future<void> _check() async {
    final lib = await ref.read(hadithLibraryProvider.future);
    final have = await lib.isDownloaded(widget.book, ref.read(hadithLangProvider));
    if (mounted) setState(() => _have = have);
  }

  Future<void> _download() async {
    setState(() {
      _progress = 0;
      _error = null;
    });
    try {
      final lib = await ref.read(hadithLibraryProvider.future);
      await lib.open(widget.book, ref.read(hadithLangProvider), onProgress: (p) {
        if (mounted) setState(() => _progress = p);
      });
      ref.invalidate(hadithDownloadedProvider);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _progress = null;
          _error = LoadError.reason(e);
        });
      }
    }
  }

  Future<void> _remove() async {
    final ok = await confirmAction(
      context,
      title: 'Remove ${widget.book.title}?',
      message: 'It is taken off this phone. You can download it again at any time.',
      confirm: 'Remove',
    );
    if (!ok) return;
    final lib = await ref.read(hadithLibraryProvider.future);
    await lib.remove(widget.book);
    ref.invalidate(hadithDownloadedProvider);
    for (final l in HadithLang.values) {
      ref.invalidate(hadithVolumeProvider((widget.book.id, l)));
    }
    if (mounted) Navigator.of(context).pop(false);
  }

  @override
  Widget build(BuildContext context) {
    final lang = widget.book.langFor(ref.watch(hadithLangProvider));
    final text = Theme.of(context).textTheme;
    final persistent = ref.watch(hadithStoreProvider).persistent;
    final p = _progress;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(widget.book.title, style: text.titleLarge),
          const SizedBox(height: 4),
          Text(
            '${_count(widget.book.count)} · Arabic and ${lang.label} · ${hadithSize(widget.book.downloadBytes(lang))}',
            key: const ValueKey('hadith-sheet-size'),
          ),
          const SizedBox(height: 4),
          Text(
            persistent ? 'Kept on this phone, so it opens without internet.' : 'Kept until you close the app.',
            style: text.bodySmall,
          ),
          const SizedBox(height: 16),
          if (p != null) ...[
            LinearProgressIndicator(value: p),
            const SizedBox(height: 6),
            Text('Downloading… ${(p * 100).round()}%', key: const ValueKey('hadith-progress'), style: text.bodySmall),
          ] else if (_have == true) ...[
            if (widget.openAfter)
              FilledButton(onPressed: () => Navigator.of(context).pop(true), child: const Text('Open'))
            else
              Text('On this phone', style: text.bodyMedium),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const ValueKey('hadith-remove'),
              onPressed: _remove,
              icon: const Icon(Icons.delete_outline),
              label: const Text('Remove from this phone'),
            ),
          ] else ...[
            if (_error != null) ...[
              Text('Could not download. $_error', style: const TextStyle(color: RattilColors.bad)),
              const SizedBox(height: 8),
            ],
            FilledButton.icon(
              key: const ValueKey('hadith-download-go'),
              onPressed: _have == null ? null : _download,
              icon: const Icon(Icons.download_outlined),
              label: Text(_error == null ? 'Download' : 'Try again'),
            ),
          ],
        ]),
      ),
    );
  }
}

class _LangMenu extends ConsumerWidget {
  const _LangMenu();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lang = ref.watch(hadithLangProvider);
    return PopupMenuButton<HadithLang>(
      key: const ValueKey('hadith-lang'),
      tooltip: 'Translation',
      icon: const Icon(Icons.translate),
      initialValue: lang,
      onSelected: (l) => ref.read(hadithLangProvider.notifier).set(l),
      itemBuilder: (_) => [
        for (final l in HadithLang.values) CheckedPopupMenuItem(value: l, checked: l == lang, child: Text(l.label)),
      ],
    );
  }
}

/// One of the 40 Hadith of an-Nawawi each day (shipped with the app).
class _HadithOfTheDay extends ConsumerWidget {
  const _HadithOfTheDay();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lang = ref.watch(hadithLangProvider);
    final v = ref.watch(hadithVolumeProvider(('nawawi', lang))).value;
    if (v == null || v.entries.isEmpty) return const SizedBox.shrink();
    final h = hadithOfTheDay(v.entries, clock.now());
    final text = Theme.of(context).textTheme;
    return Glass(
      key: const ValueKey('hadith-of-the-day'),
      padding: EdgeInsets.zero,
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: () => _push(context, HadithPage(bookId: 'nawawi', number: h.number)),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Hadith of the day', style: text.labelLarge),
            const SizedBox(height: 8),
            Text(
              h.arabic,
              textDirection: TextDirection.rtl,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: _arabicStyle(20),
            ),
            const SizedBox(height: 8),
            Text(h.translation, maxLines: 4, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 6),
            Text(hadithReference(v.book, h), style: text.bodySmall),
          ]),
        ),
      ),
    );
  }
}

/// A book's chapters, with search by number or words.
class HadithChaptersScreen extends ConsumerStatefulWidget {
  const HadithChaptersScreen({super.key, required this.bookId});
  final String bookId;

  @override
  ConsumerState<HadithChaptersScreen> createState() => _HadithChaptersScreenState();
}

class _HadithChaptersScreenState extends ConsumerState<HadithChaptersScreen> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lang = ref.watch(hadithLangProvider);
    final key = (widget.bookId, lang);
    final title = ref.watch(hadithIndexProvider).value?.book(widget.bookId)?.title ?? 'Hadith';
    return Scaffold(
      appBar: AppBar(title: Text(title), actions: const [_LangMenu()]),
      body: AsyncView(
        what: 'this book',
        value: ref.watch(hadithVolumeProvider(key)),
        onRetry: () => ref.invalidate(hadithVolumeProvider(key)),
        builder: (v) {
          final q = _search.text.trim();
          final results = v.search(q);
          final text = Theme.of(context).textTheme;
          return Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(pageGutter, 4, pageGutter, 8),
              child: TextField(
                key: const ValueKey('hadith-search'),
                controller: _search,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: 'Search by number or words',
                  isDense: true,
                  suffixIcon: q.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear',
                          icon: const Icon(Icons.close),
                          onPressed: () => setState(_search.clear),
                        ),
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
            Expanded(
              child: q.isNotEmpty
                  ? (results.isEmpty
                        ? Padding(padding: const EdgeInsets.all(24), child: Text('No hadith found for "$q".', textAlign: TextAlign.center))
                        : ListView.builder(
                            padding: const EdgeInsets.fromLTRB(pageGutter, 0, pageGutter, 24),
                            itemCount: results.length,
                            itemBuilder: (_, i) => _HadithCard(book: v.book, hadith: results[i]),
                          ))
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(pageGutter, 0, pageGutter, 24),
                      itemCount: v.book.chapters.length,
                      itemBuilder: (_, i) {
                        final c = v.book.chapters[i];
                        return Card(
                          child: ListTile(
                            key: ValueKey('hadith-chapter-${c.number}'),
                            leading: CircleAvatar(
                              backgroundColor: RattilColors.track,
                              foregroundColor: RattilColors.ink,
                              child: Text('${c.number}', style: const TextStyle(fontSize: 13)),
                            ),
                            title: Text(c.name, maxLines: 2, overflow: TextOverflow.ellipsis),
                            subtitle: Text(
                              '${_count(c.count)} · ${hadithNumberLabel(c.first)}–${hadithNumberLabel(c.last)}',
                              style: text.bodySmall,
                            ),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => _push(context, HadithListScreen(bookId: widget.bookId, chapter: c.number)),
                          ),
                        );
                      },
                    ),
            ),
          ]);
        },
      ),
    );
  }
}

/// The hadith of one chapter.
class HadithListScreen extends ConsumerWidget {
  const HadithListScreen({super.key, required this.bookId, required this.chapter});
  final String bookId;
  final int chapter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = (bookId, ref.watch(hadithLangProvider));
    final book = ref.watch(hadithIndexProvider).value?.book(bookId);
    final c = book?.chapters.where((x) => x.number == chapter).firstOrNull;
    return Scaffold(
      appBar: AppBar(title: Text(c?.name ?? 'Hadith', maxLines: 1, overflow: TextOverflow.ellipsis)),
      body: AsyncView(
        what: 'this chapter',
        value: ref.watch(hadithVolumeProvider(key)),
        onRetry: () => ref.invalidate(hadithVolumeProvider(key)),
        builder: (v) {
          final list = v.chapter(chapter);
          return ListView.builder(
            padding: const EdgeInsets.fromLTRB(pageGutter, 4, pageGutter, 24),
            itemCount: list.length,
            itemBuilder: (_, i) => _HadithCard(book: v.book, hadith: list[i]),
          );
        },
      ),
    );
  }
}

/// The first grade as a pill: "Sahih · Al-Albani".
Widget? _gradePill(HadithEntry h) {
  if (h.grades.isEmpty) return null;
  final g = h.grades.first;
  return StatusPill(g.grade);
}

class _HadithCard extends StatelessWidget {
  const _HadithCard({required this.book, required this.hadith});
  final HadithBookInfo book;
  final HadithEntry hadith;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final pill = _gradePill(hadith);
    return Card(
      key: ValueKey('hadith-${hadith.label}'),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => _push(context, HadithPage(bookId: book.id, number: hadith.number)),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(hadithReference(book, hadith), style: const TextStyle(fontWeight: FontWeight.w600))),
              if (pill != null) Flexible(child: pill),
            ]),
            if (hadith.arabic.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(hadith.arabic, textDirection: TextDirection.rtl, maxLines: 2, overflow: TextOverflow.ellipsis, style: _arabicStyle(18)),
            ],
            if (hadith.translation.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(hadith.translation, maxLines: 3, overflow: TextOverflow.ellipsis, style: text.bodyMedium),
            ],
          ]),
        ),
      ),
    );
  }
}

/// One hadith: Arabic, translation, reference, grades, and copy, share and
/// bookmark. Arrows go to the previous and next hadith.
class HadithPage extends ConsumerStatefulWidget {
  const HadithPage({super.key, required this.bookId, required this.number});
  final String bookId;
  final num number;

  @override
  ConsumerState<HadithPage> createState() => _HadithPageState();
}

class _HadithPageState extends ConsumerState<HadithPage> {
  late num _number = widget.number;

  @override
  Widget build(BuildContext context) {
    final lang = ref.watch(hadithLangProvider);
    final key = (widget.bookId, lang);
    final value = ref.watch(hadithVolumeProvider(key));
    final v = value.value;
    // Previous and Next stay within the chapter.
    final chapter = v?.book.chapterOf(_number);
    final list = v == null ? const <HadithEntry>[] : (chapter == null ? v.entries : v.chapter(chapter.number));
    final i = list.indexWhere((h) => h.number == _number);
    return Scaffold(
      appBar: AppBar(
        title: Text(v == null || i < 0 ? 'Hadith' : hadithReference(v.book, list[i]), maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: 'Previous hadith',
            icon: const Icon(Icons.chevron_left),
            onPressed: i > 0 ? () => setState(() => _number = list[i - 1].number) : null,
          ),
          IconButton(
            tooltip: 'Next hadith',
            icon: const Icon(Icons.chevron_right),
            onPressed: i >= 0 && i < list.length - 1 ? () => setState(() => _number = list[i + 1].number) : null,
          ),
        ],
      ),
      body: AsyncView(
        what: 'this hadith',
        value: value,
        onRetry: () => ref.invalidate(hadithVolumeProvider(key)),
        builder: (v) {
          final h = v.find(_number);
          if (h == null) return const Center(child: Text('This hadith is not in the book.'));
          return _HadithBody(book: v.book, hadith: h, lang: v.lang);
        },
      ),
    );
  }
}

class _HadithBody extends ConsumerWidget {
  const _HadithBody({required this.book, required this.hadith, required this.lang});
  final HadithBookInfo book;
  final HadithEntry hadith;
  final HadithLang lang;

  String _shareText() {
    final grade = hadith.grades.isEmpty ? '' : ' (${hadith.grades.first.grade}, ${hadith.grades.first.grader})';
    return [
      if (hadith.arabic.isNotEmpty) hadith.arabic,
      if (hadith.translation.isNotEmpty) hadith.translation,
      '${hadithReference(book, hadith)}$grade',
      'Source: hadith-api (fawazahmed0), ${lang.label}${book.editions[lang.code]?.translator == null ? '' : ' translation by ${book.editions[lang.code]!.translator}'}',
    ].join('\n\n');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final marks = ref.watch(hadithBookmarksProvider);
    final saved = marks.contains(HadithBookmarks.keyOf(book.id, hadith.number));
    final translator = book.editions[lang.code]?.translator;
    final rtl = lang == HadithLang.urdu;
    return GutterList(
      top: 4,
      children: [
        Text(hadithReference(book, hadith), key: const ValueKey('hadith-reference'), style: const TextStyle(fontSize: RattilType.section, fontWeight: FontWeight.w600)),
        if (book.chapterOf(hadith.number) case final c?) Text(c.name, style: text.bodySmall),
        const SizedBox(height: 10),
        Glass(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (hadith.arabic.isNotEmpty)
              SelectableText(
                hadith.arabic,
                key: const ValueKey('hadith-arabic'),
                textDirection: TextDirection.rtl,
                textAlign: TextAlign.right,
                style: _arabicStyle(22),
              ),
            if (hadith.arabic.isNotEmpty) const Divider(height: 28),
            SelectableText(
              hadith.translation.isEmpty ? 'This edition has no ${lang.label} text for this hadith.' : hadith.translation,
              key: const ValueKey('hadith-translation'),
              textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
              textAlign: rtl ? TextAlign.right : TextAlign.left,
              style: TextStyle(fontSize: rtl ? 18 : RattilType.body, height: rtl ? 1.9 : 1.5, color: RattilColors.ink),
            ),
            const SizedBox(height: 8),
            Text(
              '${lang.label}${translator == null ? '' : ' translation by $translator'}',
              style: text.bodySmall,
            ),
          ]),
        ),
        if (hadith.grades.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text('Grade', style: text.labelLarge),
          const SizedBox(height: 4),
          for (final g in hadith.grades)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Flexible(child: StatusPill(g.grade)),
                const SizedBox(width: 8),
                Expanded(child: Text(g.grader, style: text.bodySmall)),
              ]),
            ),
        ],
        const SizedBox(height: 16),
        Wrap(spacing: 8, runSpacing: 8, children: [
          OutlinedButton.icon(
            key: const ValueKey('hadith-copy'),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: _shareText()));
              if (context.mounted) showMessage(ScaffoldMessenger.of(context), 'Copied');
            },
            icon: const Icon(Icons.copy, size: RattilType.buttonIcon),
            label: const Text('Copy'),
          ),
          OutlinedButton.icon(
            key: const ValueKey('hadith-share'),
            onPressed: () => _share(context, _shareText()),
            icon: const Icon(Icons.share_outlined, size: RattilType.buttonIcon),
            label: const Text('Share'),
          ),
          OutlinedButton.icon(
            key: const ValueKey('hadith-bookmark'),
            onPressed: () => ref.read(hadithBookmarksProvider.notifier).toggle(book.id, hadith.number),
            icon: Icon(saved ? Icons.bookmark : Icons.bookmark_border, size: RattilType.buttonIcon),
            label: Text(saved ? 'Saved' : 'Bookmark'),
          ),
        ]),
      ],
    );
  }
}

/// Share by WhatsApp or email, or copy.
Future<void> _share(BuildContext context, String body) => showModalBottomSheet<void>(
  context: context,
  useRootNavigator: true,
  showDragHandle: true,
  builder: (c) => SafeArea(
    child: Column(mainAxisSize: MainAxisSize.min, children: [
      ListTile(
        leading: const Icon(Icons.chat_outlined),
        title: const Text('WhatsApp'),
        onTap: () {
          Navigator.pop(c);
          launchUrl(Uri.parse('https://wa.me/?text=${Uri.encodeComponent(body)}'), mode: LaunchMode.externalApplication);
        },
      ),
      ListTile(
        leading: const Icon(Icons.mail_outline),
        title: const Text('Email'),
        onTap: () {
          Navigator.pop(c);
          launchUrl(Uri(scheme: 'mailto', query: 'subject=${Uri.encodeComponent('A hadith')}&body=${Uri.encodeComponent(body)}'));
        },
      ),
      ListTile(
        leading: const Icon(Icons.copy),
        title: const Text('Copy text'),
        onTap: () async {
          Navigator.pop(c);
          await Clipboard.setData(ClipboardData(text: body));
          if (context.mounted) showMessage(ScaffoldMessenger.of(context), 'Copied');
        },
      ),
    ]),
  ),
);

/// Saved hadith, newest first.
class HadithBookmarksScreen extends ConsumerWidget {
  const HadithBookmarksScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final marks = ref.watch(hadithBookmarksProvider);
    final index = ref.watch(hadithIndexProvider).value;
    return Scaffold(
      appBar: AppBar(title: const Text('Bookmarks')),
      body: marks.isEmpty || index == null
          ? const Padding(
              padding: EdgeInsets.all(24),
              child: Text('No bookmarks yet. Tap Bookmark on a hadith to keep it here.', textAlign: TextAlign.center),
            )
          : GutterList(children: [
              for (final m in marks)
                if (_parse(index, m) case (final book, final number))
                  Card(
                    child: ListTile(
                      key: ValueKey('hadith-mark-$m'),
                      leading: const Icon(Icons.bookmark_outline),
                      title: Text('${book.title} ${hadithNumberLabel(number)}'),
                      subtitle: book.chapterOf(number) == null ? null : Text(book.chapterOf(number)!.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => _push(context, HadithPage(bookId: book.id, number: number)),
                    ),
                  ),
            ]),
    );
  }

  static (HadithBookInfo, num)? _parse(HadithIndex index, String key) {
    final parts = key.split(':');
    if (parts.length != 2) return null;
    final book = index.book(parts[0]);
    final n = num.tryParse(parts[1]);
    return book == null || n == null ? null : (book, n);
  }
}

/// Admin, Settings: where the app downloads the hadith books from. Link it
/// from the Admin companion card.
class HadithSourceAdminTile extends ConsumerWidget {
  const HadithSourceAdminTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final url = ref.watch(hadithBaseUrlProvider).value ?? defaultHadithBaseUrl;
    final licensed = ref.watch(hadithLicensedProvider).value ?? false;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      SwitchListTile(
        key: const ValueKey('hadith-licence-admin'),
        title: const Text('Hadith licence on file'),
        subtitle: const Text('Shows the books to everyone (Q-12)'),
        value: licensed,
        onChanged: (v) async {
          final messenger = ScaffoldMessenger.of(context);
          try {
            await ref.read(hadithSettingsRepositoryProvider).setLicensed(v);
            ref.invalidate(hadithLicensedProvider);
          } catch (e) {
            showMessage(messenger, 'Could not save: ${friendlyError(e)}');
          }
        },
      ),
      ListTile(
      key: const ValueKey('hadith-source-admin'),
      title: const Text('Hadith books address'),
      subtitle: Text(url == defaultHadithBaseUrl ? 'The dataset\'s own copy (default)' : url, maxLines: 2, overflow: TextOverflow.ellipsis),
      trailing: const Icon(Icons.edit_outlined),
      onTap: () async {
        final messenger = ScaffoldMessenger.of(context);
        final r = await showTextDialog<bool>(
          context,
          title: 'Hadith books address',
          message: 'Where the app downloads the books. Each file is checked, so any copy must hold the same files '
              '(editions/<name>.min.json). Leave empty for the default.',
          label: 'https address',
          initial: url == defaultHadithBaseUrl ? '' : url,
          actions: const [('Save', true)],
        );
        if (r == null) return;
        try {
          await ref.read(hadithSettingsRepositoryProvider).setBaseUrl(r.$2.isEmpty ? defaultHadithBaseUrl : r.$2);
          ref.invalidate(hadithBaseUrlProvider);
          showMessage(messenger, 'Saved');
        } catch (e) {
          showMessage(messenger, 'Could not save: ${friendlyError(e)}');
        }
      },
    ),
    ]);
  }
}
