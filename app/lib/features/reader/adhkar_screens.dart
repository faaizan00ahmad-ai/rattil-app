import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/clock.dart';
import '../../core/theme.dart';
import '../../data/reader_repository.dart';
import '../../shared/async_view.dart';
import '../companion/dial_ring.dart';
import 'adhkar_data.dart';
import 'adhkar_library.dart';
import 'quran_data.dart';
import 'quran_screens.dart';

/// Today's taps on each dhikr ("morning:2" -> 3), kept on the phone so the
/// counters survive leaving the screen. A new day starts afresh.
class AdhkarProgress {
  const AdhkarProgress({this.day = '', this.counts = const {}});
  final String day;
  final Map<String, int> counts;

  int of(String category, int index) => counts['$category:$index'] ?? 0;

  /// Adhkar in [c] said the full number of times today.
  int doneIn(AdhkarCategory c) => [for (var i = 0; i < c.items.length; i++) if (of(c.id, i) >= c.items[i].count) i].length;
}

String _today() {
  final d = clock.now().toLocal();
  return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

const _progressKey = 'adhkar.progress';

class AdhkarProgressController extends Notifier<AdhkarProgress> {
  @override
  AdhkarProgress build() {
    unawaited(_load());
    return AdhkarProgress(day: _today());
  }

  Future<void> _load() async {
    final raw = (await SharedPreferences.getInstance()).getString(_progressKey);
    if (raw == null || !ref.mounted) return;
    try {
      final j = jsonDecode(raw) as Map;
      if (j['day'] != _today()) return;
      state = AdhkarProgress(
        day: _today(),
        counts: {...{for (final e in (j['counts'] as Map).entries) '${e.key}': (e.value as num).toInt()}, ...state.counts},
      );
    } catch (_) {}
  }

  Future<void> _save() async =>
      (await SharedPreferences.getInstance()).setString(_progressKey, jsonEncode({'day': state.day, 'counts': state.counts}));

  /// Counts one recitation of [category]'s dhikr [index], up to [target].
  Future<void> tap(String category, int index, int target) async {
    final day = _today();
    final counts = day == state.day ? {...state.counts} : <String, int>{};
    final key = '$category:$index';
    final now = counts[key] ?? 0;
    if (now >= target) return;
    counts[key] = now + 1;
    if (now + 1 == target) unawaited(HapticFeedback.mediumImpact());
    state = AdhkarProgress(day: day, counts: counts);
    await _save();
  }

  Future<void> resetOne(String category, int index) async {
    state = AdhkarProgress(day: state.day, counts: {...state.counts}..remove('$category:$index'));
    await _save();
  }

  Future<void> resetCategory(String category) async {
    state = AdhkarProgress(day: state.day, counts: {...state.counts}..removeWhere((k, _) => k.startsWith('$category:')));
    await _save();
  }
}

final adhkarProgressProvider = NotifierProvider<AdhkarProgressController, AdhkarProgress>(AdhkarProgressController.new);

/// Adhkar: a random dhikr, search, Morning and Evening (with today's
/// progress), the library's categories and the hadith books.
class AdhkarTab extends ConsumerStatefulWidget {
  const AdhkarTab({super.key});

  @override
  ConsumerState<AdhkarTab> createState() => _AdhkarTabState();
}

class _AdhkarTabState extends ConsumerState<AdhkarTab> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _go(Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

  @override
  Widget build(BuildContext context) => AsyncView(
        value: ref.watch(readSideProvider),
        onRetry: () => ref.invalidate(readSideProvider),
        builder: (side) => !side.adhkar
            ? const ReadOffNotice('Adhkar')
            : AsyncView(
                value: ref.watch(adhkarProvider),
                onRetry: () => ref.invalidate(adhkarProvider),
                builder: (adhkar) {
                  final progress = ref.watch(adhkarProgressProvider);
                  final library = ref.watch(duaLibraryProvider).value;
                  final text = Theme.of(context).textTheme;
                  final ready = [for (final c in adhkar.categories) if (!c.pending) c];
                  final q = _search.text.trim();
                  final results = q.isEmpty || library == null ? const <LibraryDua>[] : library.search(q);
                  return ListView(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    children: [
                      const Padding(padding: EdgeInsets.fromLTRB(16, 0, 16, 8), child: RandomDhikrCard()),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                        child: TextField(
                          key: const ValueKey('adhkar-search'),
                          controller: _search,
                          decoration: InputDecoration(
                            prefixIcon: const Icon(Icons.search),
                            hintText: 'Search adhkar and duas',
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
                      if (q.isNotEmpty) ...[
                        if (results.isEmpty)
                          const Padding(
                            key: ValueKey('adhkar-no-results'),
                            padding: EdgeInsets.all(16),
                            child: Text('Nothing found. Try "sleep", "travel" or "Muslim".'),
                          ),
                        for (final d in results.take(60)) DuaRow(dua: d, siblings: results.take(60).toList()),
                      ] else ...[
                        for (final c in ready)
                          Card(
                            margin: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                            child: ListTile(
                              key: ValueKey('adhkar-${c.id}'),
                              contentPadding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                              leading: DialRing(
                                progress: c.items.isEmpty ? 0 : progress.doneIn(c) / c.items.length,
                                size: 42,
                                stroke: 2.5,
                                child: Icon(c.id == 'evening' ? Icons.nights_stay_outlined : Icons.wb_twilight_outlined, size: 18),
                              ),
                              title: Text(c.title, style: text.titleMedium),
                              subtitle: Text('${c.subtitle} · ${progress.doneIn(c)} of ${c.items.length} done today'),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: () => _go(AdhkarCategoryScreen(category: c)),
                            ),
                          ),
                        if (library != null) ...[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(20, 14, 20, 4),
                            child: Text('By category', style: text.titleSmall),
                          ),
                          Glass(
                            margin: const EdgeInsets.fromLTRB(16, 0, 16, 0),
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Column(children: [
                              for (final (i, c) in library.categories.indexed) ...[
                                if (i > 0) const Divider(indent: 16, height: 1),
                                ListTile(
                                  key: ValueKey('library-${c.id}'),
                                  title: Text(c.title),
                                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                                    Text('${c.items.length}', style: text.bodySmall),
                                    const Icon(Icons.chevron_right),
                                  ]),
                                  onTap: () => _go(DuaListScreen(title: c.title, items: c.items)),
                                ),
                              ],
                              const Divider(indent: 16, height: 1),
                              ListTile(
                                key: const ValueKey('library-books'),
                                leading: const Icon(Icons.menu_book_outlined),
                                title: const Text('By hadith book'),
                                trailing: const Icon(Icons.chevron_right),
                                onTap: () => _go(const HadithBooksScreen()),
                              ),
                            ]),
                          ),
                          if (library.missing.isNotEmpty)
                            Padding(
                              key: const ValueKey('library-missing'),
                              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                              child: Text('Coming soon: ${library.missing.join(', ')}', style: text.bodySmall),
                            ),
                        ],
                      ],
                      const _AdhkarSourceNote(),
                    ],
                  );
                },
              ),
      );
}

/// A dua in a list: its title, the start of its meaning and its reference.
class DuaRow extends StatelessWidget {
  const DuaRow({super.key, required this.dua, this.siblings = const []});
  final LibraryDua dua;

  /// The list the row is in: the dua page swipes left and right through it.
  final List<LibraryDua> siblings;

  @override
  Widget build(BuildContext context) => ListTile(
        key: ValueKey('dua-${dua.id}'),
        contentPadding: const EdgeInsets.symmetric(horizontal: 20),
        title: Text(dua.title, maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: Text(dua.source, maxLines: 1, overflow: TextOverflow.ellipsis),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => DuaScreen(dua: dua, siblings: siblings))),
      );
}

/// A category's (or a book's) duas.
class DuaListScreen extends StatelessWidget {
  const DuaListScreen({super.key, required this.title, required this.items});
  final String title;
  final List<LibraryDua> items;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(title)),
        body: ListView(padding: const EdgeInsets.symmetric(vertical: 8), children: [
          for (final d in items) DuaRow(dua: d, siblings: items),
          const _AdhkarSourceNote(),
        ]),
      );
}

/// The hadith books the library's duas come from, with how many each.
class HadithBooksScreen extends ConsumerWidget {
  const HadithBooksScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
        appBar: AppBar(title: const Text('By hadith book')),
        body: AsyncView(
          value: ref.watch(duaLibraryProvider),
          onRetry: () => ref.invalidate(duaLibraryProvider),
          builder: (library) => GutterList(children: [
            Card(
              child: Column(children: [
                for (final (i, e) in library.byBook.entries.indexed) ...[
                  if (i > 0) const Divider(indent: 16, height: 1),
                  ListTile(
                    key: ValueKey('book-${e.key}'),
                    title: Text(e.key == 'Quran' ? 'The Quran' : e.key),
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      Text('${e.value.length}', style: Theme.of(context).textTheme.bodySmall),
                      const Icon(Icons.chevron_right),
                    ]),
                    onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(builder: (_) => DuaListScreen(title: e.key == 'Quran' ? 'The Quran' : e.key, items: e.value))),
                  ),
                ],
              ]),
            ),
          ]),
        ),
      );
}

/// The Arabic of a dua: the Tanzil text for a Quranic one.
class DuaArabic extends ConsumerWidget {
  const DuaArabic({super.key, required this.dua, this.size = 24, this.maxLines});
  final LibraryDua dua;
  final double size;
  final int? maxLines;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    var arabic = dua.arabic;
    final r = dua.ayahs;
    if (r != null) {
      final quran = ref.watch(quranProvider).value;
      if (quran == null) return const SizedBox(height: 24);
      final ayahs = quran.ayahsOf(r.surah).where((a) => a.number >= r.from && a.number <= r.to);
      arabic = [for (final a in ayahs) '${a.text} \u06DD${arabicNumber(a.number)}'].join(' ');
    }
    return Text(
      arabic,
      key: const ValueKey('dua-arabic'),
      textDirection: TextDirection.rtl,
      textAlign: TextAlign.center,
      maxLines: maxLines,
      overflow: maxLines == null ? null : TextOverflow.ellipsis,
      style: arabicStyle(size, color: RattilColors.ink),
    );
  }
}

/// "Quran 2:201" for an ayah dua, else the hadith reference.
String duaReference(LibraryDua d) {
  final r = d.ayahs;
  if (r == null) return d.source;
  return 'Quran ${r.surah}:${r.from}${r.to != r.from ? '-${r.to}' : ''}';
}

/// One dua: Arabic, transliteration, meaning, reference, and a counter.
/// Opened from a list, a swipe left or right goes to the next or the
/// previous dua in that list.
class DuaScreen extends StatefulWidget {
  const DuaScreen({super.key, required this.dua, this.siblings = const []});
  final LibraryDua dua;
  final List<LibraryDua> siblings;

  @override
  State<DuaScreen> createState() => _DuaScreenState();
}

class _DuaScreenState extends State<DuaScreen> {
  late final List<LibraryDua> _items = widget.siblings.any((d) => d.id == widget.dua.id) ? widget.siblings : [widget.dua];
  late int _index = _items.indexWhere((d) => d.id == widget.dua.id);
  late final _pages = PageController(initialPage: _index);

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final d = _items[_index];
    final many = _items.length > 1;
    return Scaffold(
      appBar: AppBar(
        title: Text(d.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          if (many)
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: Center(child: Text('${_index + 1} of ${_items.length}', key: const ValueKey('dua-position'))),
            ),
        ],
      ),
      body: PageView.builder(
        key: const ValueKey('dua-pages'),
        controller: _pages,
        itemCount: _items.length,
        onPageChanged: (i) => setState(() => _index = i),
        itemBuilder: (context, i) => _DuaPage(key: ValueKey('dua-page-${_items[i].id}'), dua: _items[i], swipeHint: many),
      ),
    );
  }
}

class _DuaPage extends StatefulWidget {
  const _DuaPage({super.key, required this.dua, required this.swipeHint});
  final LibraryDua dua;
  final bool swipeHint;

  @override
  State<_DuaPage> createState() => _DuaPageState();
}

class _DuaPageState extends State<_DuaPage> {
  int _count = 0;

  @override
  Widget build(BuildContext context) {
    final d = widget.dua;
    final text = Theme.of(context).textTheme;
    final done = _count >= d.count;
    return GutterList(children: [
        Glass(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            DuaArabic(dua: d, size: 26),
            if (d.transliteration.isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(d.transliteration, style: text.bodyMedium?.copyWith(fontStyle: FontStyle.italic, color: RattilColors.ink2)),
            ],
            if (d.translation.isNotEmpty) ...[const SizedBox(height: 10), Text(d.translation, key: const ValueKey('dua-translation'))],
            const SizedBox(height: 10),
            Text(duaReference(d), key: const ValueKey('dua-reference'), style: text.titleSmall),
            if (d.quranic) Text('Arabic from the Tanzil Quran text. ${d.source}', style: text.bodySmall),
          ]),
        ),
        const SizedBox(height: 16),
        Center(
          child: GestureDetector(
            key: const ValueKey('dua-counter'),
            onTap: done ? null : () {
              setState(() => _count++);
              if (_count == d.count) unawaited(HapticFeedback.mediumImpact());
            },
            child: DialRing(
              progress: _count / d.count,
              size: 150,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text('$_count', style: text.displaySmall?.copyWith(fontWeight: FontWeight.w300)),
                Text(done ? 'Done' : 'of ${d.count}', style: text.bodySmall),
              ]),
            ),
          ),
        ),
        if (d.countLabel.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(d.countLabel, textAlign: TextAlign.center, style: text.bodySmall)),
        if (done) Center(child: TextButton(onPressed: () => setState(() => _count = 0), child: const Text('Again'))),
        if (d.benefit.isNotEmpty)
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            shape: const Border(),
            collapsedShape: const Border(),
            title: Text('Virtue', style: text.labelLarge),
            children: [Text(d.benefit, style: text.bodySmall)],
          ),
        if (widget.swipeHint)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text('Swipe left or right for the next dua', textAlign: TextAlign.center, style: text.bodySmall),
          ),
    ]);
  }
}

/// Shares a dua's text (tests count the calls).
final shareTextProvider = Provider<Future<void> Function(String text)>(
    (ref) => (text) async => SharePlus.instance.share(ShareParams(text: text)));

/// A random short dhikr or dua with its reference, "Another" and Share.
/// A new one each time the page opens.
class RandomDhikrCard extends ConsumerStatefulWidget {
  const RandomDhikrCard({super.key});

  @override
  ConsumerState<RandomDhikrCard> createState() => _RandomDhikrCardState();
}

class _RandomDhikrCardState extends ConsumerState<RandomDhikrCard> {
  LibraryDua? _dua;

  void _pick(DuaLibrary library) {
    final r = ref.read(adhkarRandomProvider);
    var next = library.random(r);
    for (var i = 0; i < 5 && next.id == _dua?.id && library.short.length > 1; i++) {
      next = library.random(r);
    }
    _dua = next;
  }

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(duaLibraryProvider).value;
    if (library == null || library.short.isEmpty) return const SizedBox.shrink();
    if (_dua == null) _pick(library);
    final d = _dua!;
    final text = Theme.of(context).textTheme;
    return Glass(
      key: const ValueKey('random-dhikr'),
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        InkWell(
          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => DuaScreen(dua: d))),
          child: Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              DuaArabic(dua: d, size: 22, maxLines: 3),
              const SizedBox(height: 4),
              Text(d.translation, key: const ValueKey('random-translation'), style: text.bodyMedium, maxLines: 4, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 4),
              Text(duaReference(d), key: const ValueKey('random-reference'), style: text.bodySmall, maxLines: 2, overflow: TextOverflow.ellipsis),
            ]),
          ),
        ),
        Row(mainAxisAlignment: MainAxisAlignment.end, children: [
          TextButton.icon(
            key: const ValueKey('random-another'),
            onPressed: () => setState(() => _pick(library)),
            icon: const Icon(Icons.refresh, size: 18),
            label: const Text('Another'),
          ),
          IconButton(
            key: const ValueKey('random-share'),
            tooltip: 'Share',
            icon: const Icon(Icons.ios_share, size: 20),
            onPressed: () => ref.read(shareTextProvider)(
                [d.ayahs == null ? d.arabic : '', d.translation, '(${duaReference(d)})'].where((s) => s.isNotEmpty).join('\n\n')),
          ),
        ]),
      ]),
    );
  }
}

/// Where the adhkar come from (always shown under the lists).
class _AdhkarSourceNote extends StatelessWidget {
  const _AdhkarSourceNote();

  @override
  Widget build(BuildContext context) => Padding(
    key: const ValueKey('adhkar-source'),
    padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
    child: Text(
      'Sources: "Morning and Evening Adhkar DB" by Seen Arabic, from Hisn al-Muslim by Sheikh Sa\'id '
      'bin Ali bin Wahf al-Qahtani, and "Dua & Dhikr" by Fitrahive (both MIT licence). Each dua shows '
      'its hadith or ayah reference; Quranic duas use the Tanzil Quran text.',
      style: Theme.of(context).textTheme.bodySmall,
    ),
  );
}

class AdhkarCategoryScreen extends ConsumerWidget {
  const AdhkarCategoryScreen({super.key, required this.category});
  final AdhkarCategory category;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = ref.watch(adhkarProgressProvider);
    final done = progress.doneIn(category);
    final total = category.items.length;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        title: Text('${category.title} adhkar'),
        actions: [
          IconButton(
            key: const ValueKey('adhkar-reset'),
            tooltip: 'Start all again',
            icon: const Icon(Icons.restart_alt),
            onPressed: () => ref.read(adhkarProgressProvider.notifier).resetCategory(category.id),
          ),
        ],
      ),
      body: ListView.builder(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 16),
        itemCount: total + 2,
        itemBuilder: (_, i) {
          if (i == 0) {
            return Glass(
              key: const ValueKey('adhkar-progress'),
              margin: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              child: Row(
                children: [
                  DialRing(
                    progress: total == 0 ? 0 : done / total,
                    size: 64,
                    child: Text('$done', style: text.titleMedium),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(done == total ? 'All done today' : '$done of $total done today', style: text.titleMedium),
                        Text('${category.subtitle}. Tap the counter each time you say a dhikr.', style: text.bodySmall),
                      ],
                    ),
                  ),
                ],
              ),
            );
          }
          if (i == total + 1) return const _AdhkarSourceNote();
          final index = i - 1;
          return DhikrCard(
            key: ValueKey('dhikr-${category.id}-$index'),
            dhikr: category.items[index],
            done: progress.of(category.id, index),
            onTap: () => ref.read(adhkarProgressProvider.notifier).tap(category.id, index, category.items[index].count),
            onAgain: () => ref.read(adhkarProgressProvider.notifier).resetOne(category.id, index),
          );
        },
      ),
    );
  }
}

/// Arabic, transliteration, meaning, its source, and a tap counter.
class DhikrCard extends StatelessWidget {
  const DhikrCard({super.key, required this.dhikr, required this.done, required this.onTap, required this.onAgain});
  final Dhikr dhikr;
  final int done;
  final VoidCallback onTap;
  final VoidCallback onAgain;

  @override
  Widget build(BuildContext context) {
    final d = dhikr;
    final text = Theme.of(context).textTheme;
    final finished = done >= d.count;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              d.arabic,
              textDirection: TextDirection.rtl,
              textAlign: TextAlign.right,
              style: arabicStyle(22, color: RattilColors.ink),
            ),
            if (d.transliteration.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(d.transliteration, style: text.bodyMedium?.copyWith(fontStyle: FontStyle.italic, color: RattilColors.ink2)),
            ],
            if (d.translation.isNotEmpty) ...[const SizedBox(height: 8), Text(d.translation)],
            if (d.source.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(d.source, key: const ValueKey('dhikr-source'), style: text.bodySmall),
            ],
            if (d.virtue.isNotEmpty)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                shape: const Border(),
                collapsedShape: const Border(),
                title: Text('Virtue', style: text.labelLarge),
                children: [Text(d.virtue, style: text.bodySmall)],
              ),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(child: Text(d.countLabel.isEmpty ? '${d.count} times' : d.countLabel, style: text.labelLarge)),
                if (finished) TextButton(onPressed: onAgain, child: const Text('Again')),
                FilledButton.icon(
                  onPressed: finished ? null : onTap,
                  style: finished ? FilledButton.styleFrom(disabledForegroundColor: RattilColors.good) : null,
                  icon: Icon(finished ? Icons.check : Icons.touch_app_outlined, size: 18),
                  label: Text(finished ? 'Done' : '$done / ${d.count}'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
