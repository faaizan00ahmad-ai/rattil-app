// Zakat calculator. Amounts are in the person's currency (whole units with
// decimals); metal weights in grams of the pure metal. Only arithmetic with
// the standard published figures: the app does not give rulings, and the
// screen says to ask a scholar.

/// Nisab weights in grams (the common modern conversions: 87.48 g of gold,
/// 612.36 g of silver). Prices come from a live source, the Admin or the
/// person, never from these weights.
const nisabGoldGrams = 87.48;
const nisabSilverGrams = 612.36;

/// 2.5 percent.
const zakatRate = 0.025;

/// One tola in grams.
const gramsPerTola = 11.664;

/// One troy ounce in grams (metal prices are quoted per troy ounce).
const gramsPerTroyOunce = 31.1034768;

enum NisabBasis { silver, gold }

/// Gold purity: only the pure part counts. 24 karat is pure gold.
const goldKarats = [24, 22, 21, 18, 14, 10, 9];

/// Silver fineness in parts per thousand: fine 999, sterling 925, coin 900,
/// 800 (common hallmarks).
const silverFineness = [999, 925, 900, 800];

enum WeightUnit {
  gram('g', 1),
  tola('tola', gramsPerTola);

  const WeightUnit(this.label, this.grams);
  final String label;
  final double grams;
}

/// Grams of pure gold in [weight] [unit] of [karat] gold.
double pureGold(double weight, WeightUnit unit, int karat) => _pos(weight) * unit.grams * karat.clamp(0, 24) / 24;

/// Grams of pure silver in [weight] [unit] of [fineness]/1000 silver.
double pureSilver(double weight, WeightUnit unit, int fineness) => _pos(weight) * unit.grams * fineness.clamp(0, 1000) / 1000;

/// Prices per gram of pure metal for one currency.
class MetalPrices {
  const MetalPrices({required this.goldPerGram, required this.silverPerGram});
  final double goldPerGram;
  final double silverPerGram;

  Map<String, double> toJson() => {'gold_per_gram': goldPerGram, 'silver_per_gram': silverPerGram};

  static MetalPrices? fromJson(Object? j) {
    if (j is! Map) return null;
    final g = j['gold_per_gram'], s = j['silver_per_gram'];
    if (g is! num || s is! num || g <= 0 || s <= 0) return null;
    return MetalPrices(goldPerGram: g.toDouble(), silverPerGram: s.toDouble());
  }
}

class ZakatInput {
  const ZakatInput({
    this.cash = 0,
    this.goldGrams = 0,
    this.goldValue = 0,
    this.silverGrams = 0,
    this.silverValue = 0,
    this.businessAssets = 0,
    this.moneyOwedToYou = 0,
    this.investments = 0,
    this.pension = 0,
    this.other = 0,
    this.debtsDue = 0,
    this.billsDue = 0,
  });

  /// Cash at home and in bank accounts.
  final double cash;

  /// Grams of pure gold (see [pureGold]); [goldValue] is gold entered by its
  /// value instead.
  final double goldGrams;
  final double goldValue;
  final double silverGrams;
  final double silverValue;

  /// Stock for sale and other trade goods, at their sale value.
  final double businessAssets;

  /// Loans you expect to be repaid.
  final double moneyOwedToYou;

  /// The zakatable part of investments and shares.
  final double investments;

  /// Pension or savings you can withdraw now.
  final double pension;
  final double other;

  /// Debts due now.
  final double debtsDue;

  /// Bills due now.
  final double billsDue;
}

/// One line of the result: a label and its amount (deductions negative).
typedef ZakatLine = ({String label, double amount});

class ZakatResult {
  const ZakatResult({required this.wealth, required this.nisab, required this.due, this.lines = const []});

  /// Net zakatable wealth (never below 0).
  final double wealth;
  final double nisab;

  /// 0 when below the nisab.
  final double due;

  /// Each non-zero asset and deduction, in form order.
  final List<ZakatLine> lines;
  bool get payable => due > 0;
}

ZakatResult calculateZakat(ZakatInput i, MetalPrices prices, {NisabBasis basis = NisabBasis.silver}) {
  final lines = <ZakatLine>[
    (label: 'Cash and bank', amount: _pos(i.cash)),
    (label: 'Gold', amount: _pos(i.goldGrams) * _pos(prices.goldPerGram) + _pos(i.goldValue)),
    (label: 'Silver', amount: _pos(i.silverGrams) * _pos(prices.silverPerGram) + _pos(i.silverValue)),
    (label: 'Business stock', amount: _pos(i.businessAssets)),
    (label: 'Money owed to you', amount: _pos(i.moneyOwedToYou)),
    (label: 'Investments and shares', amount: _pos(i.investments)),
    (label: 'Pension and savings', amount: _pos(i.pension)),
    (label: 'Other', amount: _pos(i.other)),
    (label: 'Debts due now', amount: -_pos(i.debtsDue)),
    (label: 'Bills due now', amount: -_pos(i.billsDue)),
  ];
  final wealth = lines.fold<double>(0, (s, l) => s + l.amount);
  final nisab = basis == NisabBasis.gold ? nisabGoldGrams * _pos(prices.goldPerGram) : nisabSilverGrams * _pos(prices.silverPerGram);
  final net = wealth < 0 ? 0.0 : wealth;
  final due = nisab > 0 && net >= nisab && net > 0 ? _round2(net * zakatRate) : 0.0;
  return ZakatResult(
    wealth: _round2(net),
    nisab: _round2(nisab),
    due: due,
    lines: [for (final l in lines) if (l.amount != 0) (label: l.label, amount: _round2(l.amount))],
  );
}

/// The person's currency from their place's country: GBP, EUR, USD, CAD or
/// PKR (GBP when the country is not one of these).
String currencyForCountry(String country) => switch (country.toUpperCase()) {
  'GB' || 'UK' => 'GBP',
  'US' => 'USD',
  'CA' => 'CAD',
  'PK' => 'PKR',
  'IE' || 'DE' || 'FR' || 'NL' || 'BE' || 'ES' || 'IT' || 'AT' || 'PT' || 'FI' || 'GR' || 'LU' => 'EUR',
  _ => 'GBP',
};

const zakatCurrencies = ['GBP', 'EUR', 'USD', 'CAD', 'PKR'];

double _pos(double v) => v.isFinite && v > 0 ? v : 0;

double _round2(double v) => (v * 100).roundToDouble() / 100;
