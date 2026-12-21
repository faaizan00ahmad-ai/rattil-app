import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/reader_repository.dart';
import '../../shared/async_view.dart';
import 'adhkar_data.dart';
import 'quran_data.dart';
import 'quran_screens.dart';

/// Adhkar categories. One with no reviewed dataset says "Content pending review".
class AdhkarTab extends ConsumerWidget {
  const AdhkarTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => AsyncView(
        value: ref.watch(readSideProvider),
        onRetry: () => ref.invalidate(readSideProvider),
        builder: (side) => !side.adhkar
            ? const ReadOffNotice('Adhkar')
            : AsyncView(
                value: ref.watch(adhkarProvider),
                onRetry: () => ref.invalidate(adhkarProvider),
                builder: (adhkar) => ListView(padding: const EdgeInsets.symmetric(vertical: 8), children: [
                  for (final c in adhkar.categories)
                    ListTile(
                      key: ValueKey('adhkar-${c.id}'),
                      leading: Icon(c.pending ? Icons.hourglass_empty : Icons.wb_twilight_outlined),
                      title: Text(c.title),
                      subtitle: Text(c.pending ? 'Content pending review' : '${c.subtitle} · ${c.items.length} adhkar'),
                      enabled: !c.pending,
                      trailing: c.pending ? null : const Icon(Icons.chevron_right),
                      onTap: c.pending
                          ? null
                          : () => Navigator.of(context)
                              .push(MaterialPageRoute<void>(builder: (_) => AdhkarCategoryScreen(category: c))),
                    ),
                ]),
              ),
      );
}

class AdhkarCategoryScreen extends StatelessWidget {
  const AdhkarCategoryScreen({super.key, required this.category});
  final AdhkarCategory category;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text('${category.title} adhkar')),
        body: ListView.builder(
          padding: const EdgeInsets.all(8),
          itemCount: category.items.length,
          itemBuilder: (_, i) => DhikrCard(key: ValueKey('dhikr-${category.id}-$i'), dhikr: category.items[i]),
        ),
      );
}

/// Arabic, transliteration, meaning, its source, and a tap counter.
class DhikrCard extends StatefulWidget {
  const DhikrCard({super.key, required this.dhikr});
  final Dhikr dhikr;

  @override
  State<DhikrCard> createState() => _DhikrCardState();
}

class _DhikrCardState extends State<DhikrCard> {
  int _done = 0;

  void _tap() {
    if (_done >= widget.dhikr.count) return;
    setState(() => _done++);
    if (_done == widget.dhikr.count) HapticFeedback.mediumImpact();
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.dhikr;
    final text = Theme.of(context).textTheme;
    final finished = _done >= d.count;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(d.arabic,
              textDirection: TextDirection.rtl,
              textAlign: TextAlign.right,
              style: const TextStyle(fontFamily: quranFontFamily, fontSize: 22, height: 1.8)),
          if (d.transliteration.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(d.transliteration, style: text.bodyMedium?.copyWith(fontStyle: FontStyle.italic)),
          ],
          if (d.translation.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(d.translation),
          ],
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text('Source', style: text.labelLarge),
            children: [
              Text(d.source, style: text.bodySmall),
              if (d.virtue.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(d.virtue, style: text.bodySmall),
              ],
            ],
          ),
          Row(children: [
            Expanded(child: Text(d.countLabel.isEmpty ? '${d.count} times' : d.countLabel, style: text.labelLarge)),
            if (finished)
              TextButton(onPressed: () => setState(() => _done = 0), child: const Text('Again')),
            FilledButton.tonalIcon(
              onPressed: finished ? null : _tap,
              icon: Icon(finished ? Icons.check : Icons.touch_app_outlined),
              label: Text(finished ? 'Done' : '$_done / ${d.count}'),
            ),
          ]),
        ]),
      ),
    );
  }
}
