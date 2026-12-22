import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/companion/companion_repository.dart';
import '../../data/companion/zakat.dart';
import '../../shared/async_view.dart';
import 'learn_banner.dart';

/// "£1,250", "£12.50", "CA$135", "Rs 30,000": the currency's symbol, a
/// thousands separator, and pence only when there are some.
String amount(double v, String currency) {
  const symbols = {'GBP': '£', 'EUR': '€', 'USD': r'$', 'CAD': r'CA$', 'PKR': 'Rs ', 'SAR': 'SAR '};
  final whole = (v * 100).round() % 100 == 0;
  return NumberFormat.currency(locale: 'en_GB', symbol: symbols[currency] ?? '$currency ', decimalDigits: whole ? 0 : 2).format(v);
}

/// Cash, gold, silver, business assets and debts; nisab by silver or gold at
/// the Admin's prices. Arithmetic only, with a disclaimer.
class ZakatScreen extends ConsumerStatefulWidget {
  const ZakatScreen({super.key});

  @override
  ConsumerState<ZakatScreen> createState() => _ZakatScreenState();
}

class _ZakatScreenState extends ConsumerState<ZakatScreen> {
  final _fields = {
    for (final k in ['cash', 'gold', 'silver', 'business', 'owed', 'debts']) k: TextEditingController(),
  };
  String? _currency;
  NisabBasis _basis = NisabBasis.silver;

  @override
  void dispose() {
    for (final c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  double _v(String k) => double.tryParse(_fields[k]!.text.replaceAll(',', '').trim()) ?? 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Zakat calculator')),
      body: AsyncView(
        value: ref.watch(companionProvider),
        onRetry: () => ref.invalidate(companionProvider),
        builder: (c) {
          if (c.metalPrices.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'The academy has not set gold and silver prices yet, so the calculator is not ready.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          final currencies = c.metalPrices.keys.toList()..sort();
          final cur = currencies.contains(_currency) ? _currency! : (currencies.contains('GBP') ? 'GBP' : currencies.first);
          final prices = c.metalPrices[cur]!;
          final result = calculateZakat(
            ZakatInput(
              cash: _v('cash'),
              goldGrams: _v('gold'),
              silverGrams: _v('silver'),
              businessAssets: _v('business'),
              moneyOwedToYou: _v('owed'),
              debtsDue: _v('debts'),
            ),
            prices,
            basis: _basis,
          );
          Widget field(String k, String label, {String? suffix}) => Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: TextField(
              key: ValueKey('zakat-$k'),
              controller: _fields[k],
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: label, suffixText: suffix ?? cur, isDense: true),
              onChanged: (_) => setState(() {}),
            ),
          );
          final text = Theme.of(context).textTheme;
          return ListView(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                child: Row(
                  children: [
                    const Text('Currency'),
                    const SizedBox(width: 12),
                    DropdownButton<String>(
                      value: cur,
                      items: [for (final x in currencies) DropdownMenuItem(value: x, child: Text(x))],
                      onChanged: (v) => setState(() => _currency = v),
                    ),
                  ],
                ),
              ),
              field('cash', 'Cash and savings'),
              field('gold', 'Gold', suffix: 'grams'),
              field('silver', 'Silver', suffix: 'grams'),
              field('business', 'Business stock and trade goods'),
              field('owed', 'Money owed to you'),
              field('debts', 'Debts and bills due now'),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SegmentedButton<NisabBasis>(
                  segments: const [
                    ButtonSegment(value: NisabBasis.silver, label: Text('Nisab by silver')),
                    ButtonSegment(value: NisabBasis.gold, label: Text('Nisab by gold')),
                  ],
                  selected: {_basis},
                  onSelectionChanged: (v) => setState(() => _basis = v.first),
                ),
              ),
              Card(
                margin: const EdgeInsets.all(12),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Your zakatable wealth: ${amount(result.wealth, cur)}'),
                      Text('Nisab: ${amount(result.nisab, cur)}'),
                      const SizedBox(height: 8),
                      Text(
                        result.payable ? 'Zakat due: ${amount(result.due, cur)}' : 'Below the nisab: no zakat due',
                        key: const ValueKey('zakat-result'),
                        style: text.titleLarge,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Prices used: gold ${amount(prices.goldPerGram, cur)}/g, silver ${amount(prices.silverPerGram, cur)}/g '
                        '(set by the academy${c.readSide.reviewedBy?.startsWith('Demo') ?? false ? '; demo sample prices' : ''}).',
                        style: text.bodySmall,
                      ),
                    ],
                  ),
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  'This is a guide only. Zakat is due once your wealth has stayed above the nisab for a '
                  'lunar year. Rulings differ on some assets (jewellery worn, pensions, property); ask a scholar '
                  'about your own situation.',
                ),
              ),
              const LearnBanner(),
            ],
          );
        },
      ),
    );
  }
}
