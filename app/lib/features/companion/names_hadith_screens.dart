import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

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

/// The 99 Names, from a licensed dataset once one is added.
class NamesScreen extends ConsumerWidget {
  const NamesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    appBar: AppBar(title: const Text('99 Names')),
    body: AsyncView(
      value: ref.watch(namesDataProvider),
      onRetry: () => ref.invalidate(namesDataProvider),
      builder: (data) => data == null
          ? const _ComingSoon(
              'The 99 Names with their meanings will be added once we have a source we are '
              'licensed to use and a qualified teacher has checked it.',
            )
          : ListView(
              children: [
                for (final n in data.names)
                  ListTile(
                    leading: CircleAvatar(child: Text('${n.number}')),
                    title: Text(n.transliteration),
                    subtitle: Text(n.meaning),
                    trailing: Text(
                      n.arabic,
                      textDirection: TextDirection.rtl,
                      style: const TextStyle(fontFamily: quranFontFamily, fontSize: 22),
                    ),
                  ),
                Padding(padding: const EdgeInsets.all(16), child: Text('Source: ${data.source}')),
              ],
            ),
    ),
  );
}

/// Hadith collections; each opens once its licensed file is added.
class HadithScreen extends ConsumerWidget {
  const HadithScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    appBar: AppBar(title: const Text('Hadith')),
    body: ListView(
      children: [
        Glass(
          margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            children: [
              for (final c in hadithCollections)
                Builder(
                  builder: (context) {
                    final ready = ref.watch(hadithBookProvider(c)).value != null;
                    return ListTile(
                      key: ValueKey('hadith-${c.id}'),
                      // Not added yet: shown greyed, and does nothing on tap.
                      enabled: ready,
                      leading: Icon(ready ? Icons.library_books_outlined : Icons.hourglass_empty),
                      title: Text(c.title),
                      subtitle: Text(ready ? 'Open' : 'Coming soon'),
                      trailing: ready ? const Icon(Icons.chevron_right) : null,
                      onTap: ready
                          ? () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => _HadithBookScreen(c)))
                          : null,
                    );
                  },
                ),
            ],
          ),
        ),
        const Padding(
          padding: EdgeInsets.all(16),
          child: Text(
            'Collections open here once we have Arabic text and English or Urdu translations we are '
            'licensed to share, checked by a qualified teacher.',
          ),
        ),
      ],
    ),
  );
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
