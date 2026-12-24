import 'hadith_library_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/companion/companion_repository.dart';
import '../../data/companion/zakat.dart';
import '../../shared/text_dialog.dart';

/// Admin, Settings: the Islamic companion. Explore without an account, each
/// section, the Hijri correction and the metal prices for Zakat.
class CompanionSettingsCard extends ConsumerWidget {
  const CompanionSettingsCard({super.key});

  Future<void> _run(BuildContext context, WidgetRef ref, Future<void> Function() f) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await f();
      ref.invalidate(companionProvider);
    } catch (e) {
      showMessage(messenger, 'Could not save: $e');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final repo = ref.read(companionRepositoryProvider);
    return ref
        .watch(companionProvider)
        .when(
          loading: () => const LinearProgressIndicator(),
          error: (e, _) => ListTile(title: Text('Could not load the companion settings: $e')),
          data: (c) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('  Islamic companion', style: text.titleMedium),
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 4, 16, 0),
                child: Text(
                  'Prayer times, Qibla, Hijri calendar and more, open to anyone. Quran, Listen, Adhkar and '
                  'Tasbeeh follow the Read side switches above.',
                ),
              ),
              SwitchListTile(
                key: const ValueKey('companion-guest'),
                title: const Text('Explore without an account'),
                subtitle: const Text('"Explore Islam free" on the start screen'),
                value: c.guest,
                onChanged: (v) => _run(context, ref, () => repo.setSwitch(guestKey, v)),
              ),
              for (final s in CompanionSection.values)
                SwitchListTile(
                  key: ValueKey('companion-${s.name}'),
                  title: Text(s.label),
                  subtitle: s == CompanionSection.names || s == CompanionSection.hadith ? const Text('Shows "coming soon" for now') : null,
                  value: c.on(s),
                  onChanged: (v) => _run(context, ref, () => repo.setSwitch(s.key, v)),
                ),
              ListTile(
                title: const Text('Hijri date correction'),
                subtitle: const Text('For the local moon sighting'),
                trailing: DropdownButton<int>(
                  key: const ValueKey('hijri-adjust'),
                  value: c.hijriAdjust,
                  items: [
                    for (final d in const [-2, -1, 0, 1, 2])
                      DropdownMenuItem(value: d, child: Text(d == 0 ? 'None' : '${d > 0 ? '+' : ''}$d day${d.abs() == 1 ? '' : 's'}')),
                  ],
                  onChanged: (v) => v == null ? null : _run(context, ref, () => repo.setHijriAdjust(v)),
                ),
              ),
              ListTile(
                title: const Text('Gold and silver prices (Zakat)'),
                subtitle: Text(
                  c.metalPrices.isEmpty
                      ? 'Not set: the calculator waits for prices'
                      : [
                          for (final e in c.metalPrices.entries)
                            '${e.key}: gold ${e.value.goldPerGram}, silver ${e.value.silverPerGram} per gram',
                        ].join('\n'),
                ),
                trailing: const Icon(Icons.edit_outlined),
                onTap: () => _prices(context, ref, c),
              ),
              const HadithSourceAdminTile(),
            ],
          ),
        );
  }

  Future<void> _prices(BuildContext context, WidgetRef ref, Companion c) async {
    final out = await showDialog<Map<String, MetalPrices>>(context: context, builder: (_) => _PricesDialog(c.metalPrices));
    if (out == null || !context.mounted) return;
    await _run(context, ref, () => ref.read(companionRepositoryProvider).setMetalPrices(out));
  }
}

class _PricesDialog extends StatefulWidget {
  const _PricesDialog(this.prices);
  final Map<String, MetalPrices> prices;

  @override
  State<_PricesDialog> createState() => _PricesDialogState();
}

class _PricesDialogState extends State<_PricesDialog> {
  static const currencies = ['GBP', 'EUR', 'USD', 'CAD', 'PKR'];
  late final _gold = {for (final c in currencies) c: TextEditingController(text: widget.prices[c]?.goldPerGram.toString() ?? '')};
  late final _silver = {for (final c in currencies) c: TextEditingController(text: widget.prices[c]?.silverPerGram.toString() ?? '')};

  @override
  void dispose() {
    for (final c in [..._gold.values, ..._silver.values]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Price per gram'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('Leave a currency empty to leave it out.'),
          for (final c in currencies)
            Row(
              children: [
                SizedBox(width: 44, child: Text(c)),
                Expanded(
                  child: TextField(
                    key: ValueKey('gold-$c'),
                    controller: _gold[c],
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Gold', isDense: true),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    key: ValueKey('silver-$c'),
                    controller: _silver[c],
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Silver', isDense: true),
                  ),
                ),
              ],
            ),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      FilledButton(
        onPressed: () {
          final out = <String, MetalPrices>{};
          for (final c in currencies) {
            final g = double.tryParse(_gold[c]!.text.trim()), s = double.tryParse(_silver[c]!.text.trim());
            if (g != null && s != null && g > 0 && s > 0) out[c] = MetalPrices(goldPerGram: g, silverPerGram: s);
          }
          Navigator.pop(context, out);
        },
        child: const Text('Save'),
      ),
    ],
  );
}
