import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/clock.dart';
import '../../core/theme.dart';
import '../../data/companion/content_formats.dart';
import '../../shared/async_view.dart';
import '../reader/quran_data.dart';

class _ComingSoon extends StatelessWidget {
  const _ComingSoon(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => ListView(
    children: [
      Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            const Icon(Icons.hourglass_empty, size: 48),
            const SizedBox(height: 12),
            Text('Coming soon', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(text, textAlign: TextAlign.center),
          ],
        ),
      ),
    ],
  );
}

/// The 99 Names of Allah with their meanings: a name of the day, search,
/// and a card for each name that opens it larger.
class NamesScreen extends ConsumerStatefulWidget {
  const NamesScreen({super.key});

  @override
  ConsumerState<NamesScreen> createState() => _NamesScreenState();
}

class _NamesScreenState extends ConsumerState<NamesScreen> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('99 Names')),
        body: AsyncView(
          value: ref.watch(namesDataProvider),
          onRetry: () => ref.invalidate(namesDataProvider),
          builder: (data) {
            if (data == null) {
              return const _ComingSoon('The 99 Names with their meanings will be added once we have a licensed source.');
            }
            final q = _search.text.trim();
            final list = data.search(q);
            final now = clock.now();
            final dayOfYear = now.difference(DateTime(now.year)).inDays;
            final today = data.names[dayOfYear % data.names.length];
            return ListView(
              padding: const EdgeInsets.fromLTRB(pageGutter, 4, pageGutter, 24),
              children: [
                if (q.isEmpty) ...[
                  _NameOfTheDay(name: today),
                  const SizedBox(height: 10),
                ],
                TextField(
                  key: const ValueKey('names-search'),
                  controller: _search,
                  decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search a name or meaning'),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 8),
                if (list.isEmpty)
                  const Padding(padding: EdgeInsets.all(16), child: Text('No name matches. Try "Rahman" or "Merciful".')),
                for (final n in list) _NameCard(name: n),
                Padding(padding: const EdgeInsets.only(top: 12), child: Text('Source: ${data.source}', style: Theme.of(context).textTheme.bodySmall)),
              ],
            );
          },
        ),
      );
}

void _openName(BuildContext context, DivineName n) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => NameDetailScreen(name: n)));

const _nameArabic = TextStyle(fontFamily: quranFontFamily, fontSize: 30, height: 1.6, color: RattilColors.ink);

class _NameOfTheDay extends StatelessWidget {
  const _NameOfTheDay({required this.name});
  final DivineName name;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Glass(
      key: const ValueKey('name-of-the-day'),
      padding: EdgeInsets.zero,
      child: InkWell(
        onTap: () => _openName(context, name),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Name of the day', style: text.bodySmall),
            Text(name.arabic, textAlign: TextAlign.center, textDirection: TextDirection.rtl, style: _nameArabic.copyWith(fontSize: 36)),
            Text(name.transliteration, textAlign: TextAlign.center, style: text.titleMedium),
            Text(name.meaning, textAlign: TextAlign.center, style: text.bodyMedium),
          ]),
        ),
      ),
    );
  }
}

class _NameCard extends StatelessWidget {
  const _NameCard({required this.name});
  final DivineName name;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card(
      key: ValueKey('name-${name.number}'),
      margin: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        onTap: () => _openName(context, name),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
          child: Row(children: [
            CircleAvatar(radius: 16, child: Text('${name.number}', style: text.labelMedium)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name.transliteration, style: text.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                Text(name.meaning, key: ValueKey('name-meaning-${name.number}'), style: text.bodyMedium),
              ]),
            ),
            const SizedBox(width: 8),
            Flexible(child: Text(name.arabic, textDirection: TextDirection.rtl, style: _nameArabic)),
          ]),
        ),
      ),
    );
  }
}

/// One name, larger, with where the list comes from.
class NameDetailScreen extends StatelessWidget {
  const NameDetailScreen({super.key, required this.name});
  final DivineName name;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: Text('${name.number} of 99')),
      body: GutterList(children: [
        Glass(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(name.arabic,
                key: const ValueKey('name-detail-arabic'),
                textAlign: TextAlign.center,
                textDirection: TextDirection.rtl,
                style: _nameArabic.copyWith(fontSize: 56)),
            const SizedBox(height: 8),
            Text(name.transliteration, textAlign: TextAlign.center, style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            Text(name.meaning, key: const ValueKey('name-detail-meaning'), textAlign: TextAlign.center, style: text.titleMedium),
          ]),
        ),
        const SizedBox(height: 12),
        Text(
          "Reference: the 99 Names as listed in Jami' at-Tirmidhi 3507. Source: $namesSource",
          key: const ValueKey('name-detail-reference'),
          style: text.bodySmall,
        ),
      ]),
    );
  }
}

const _shortNames = {
  'bukhari': 'Bukhari',
  'muslim': 'Muslim',
  'abudawud': 'Abu Dawud',
  'tirmidhi': 'Tirmidhi',
  'nasai': "Nasa'i",
  'ibnmajah': 'Ibn Majah',
};

/// Hadith collections; each opens once its licensed file is added. While
/// none is, one card says which are coming (B-209).
class HadithScreen extends ConsumerWidget {
  const HadithScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ready = [for (final c in hadithCollections) if (ref.watch(hadithBookProvider(c)).value != null) c];
    final waiting = [for (final c in hadithCollections) if (!ready.contains(c)) c];
    return Scaffold(
      appBar: AppBar(title: const Text('Hadith')),
      body: GutterList(children: [
        if (ready.isNotEmpty)
          Card(
            child: Column(children: [
              for (final c in ready)
                ListTile(
                  key: ValueKey('hadith-${c.id}'),
                  leading: const Icon(Icons.library_books_outlined),
                  title: Text(c.title),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _HadithBookScreen(c))),
                ),
            ]),
          ),
        if (waiting.isNotEmpty)
          Glass(
            key: const ValueKey('hadith-coming-soon'),
            child: Row(children: [
              const Icon(Icons.hourglass_empty),
              const SizedBox(width: 12),
              Expanded(child: Text('Coming soon: ${waiting.map((c) => _shortNames[c.id] ?? c.title).join(', ')}')),
            ]),
          ),
        const SizedBox(height: 8),
        Text(
          'Collections open here once we have Arabic text and translations we are licensed to share, '
          'checked by a qualified teacher.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ]),
    );
  }
}

class _HadithBookScreen extends ConsumerStatefulWidget {
  const _HadithBookScreen(this.collection);
  final HadithCollection collection;

  @override
  ConsumerState<_HadithBookScreen> createState() => _HadithBookScreenState();
}

class _HadithBookScreenState extends ConsumerState<_HadithBookScreen> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.collection.title)),
    body: AsyncView(
      value: ref.watch(hadithBookProvider(widget.collection)),
      onRetry: () => ref.invalidate(hadithBookProvider(widget.collection)),
      builder: (book) {
        if (book == null) return const _ComingSoon('This collection is not added yet.');
        final q = _search.text.trim().toLowerCase();
        final list = q.isEmpty ? book.hadith : book.hadith.where((h) => h.english.toLowerCase().contains(q) || '${h.number}' == q).toList();
        return ListView(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: TextField(
                controller: _search,
                decoration: const InputDecoration(prefixIcon: Icon(Icons.search), labelText: 'Search'),
                onChanged: (_) => setState(() {}),
              ),
            ),
            for (final h in list.take(200))
              ListTile(
                title: Text('${book.collection.title} ${h.number}'),
                subtitle: Text(h.english, maxLines: 3, overflow: TextOverflow.ellipsis),
              ),
            Padding(padding: const EdgeInsets.all(16), child: Text('Source: ${book.source}')),
          ],
        );
      },
    ),
  );
}
