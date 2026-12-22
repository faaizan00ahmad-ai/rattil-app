// Zakat calculator. Amounts are in the person's currency (whole units with
// decimals); metal weights in grams. Only arithmetic: the app does not give
// rulings, and the screen says to ask a scholar.

/// Nisab weights in grams (the common modern conversions: 87.48 g of gold,
/// 612.36 g of silver). The Admin sets the prices, not these weights.
const nisabGoldGrams = 87.48;
const nisabSilverGrams = 612.36;

/// 2.5 percent.
const zakatRate = 0.025;

enum NisabBasis { silver, gold }

/// Admin-set prices per gram for one currency.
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
    this.silverGrams = 0,
    this.businessAssets = 0,
    this.moneyOwedToYou = 0,
    this.debtsDue = 0,
  });

  /// Cash at home and in bank accounts, savings.
  final double cash;
  final double goldGrams;
  final double silverGrams;

  /// Stock for sale and other trade goods, at their sale value.
  final double businessAssets;

  /// Loans you expect to be repaid.
  final double moneyOwedToYou;

  /// Debts and bills due now.
  final double debtsDue;
}

class ZakatResult {
  const ZakatResult({required this.wealth, required this.nisab, required this.due});
  final double wealth;
  final double nisab;

  /// 0 when below the nisab.
  final double due;
  bool get payable => due > 0;
}

ZakatResult calculateZakat(ZakatInput i, MetalPrices prices, {NisabBasis basis = NisabBasis.silver}) {
  double pos(double v) => v.isFinite && v > 0 ? v : 0;
  final wealth =
      pos(i.cash) +
      pos(i.goldGrams) * prices.goldPerGram +
      pos(i.silverGrams) * prices.silverPerGram +
      pos(i.businessAssets) +
      pos(i.moneyOwedToYou) -
      pos(i.debtsDue);
  final nisab = basis == NisabBasis.gold ? nisabGoldGrams * prices.goldPerGram : nisabSilverGrams * prices.silverPerGram;
  final net = wealth < 0 ? 0.0 : wealth;
  final due = net >= nisab && net > 0 ? _round2(net * zakatRate) : 0.0;
  return ZakatResult(wealth: _round2(net), nisab: _round2(nisab), due: due);
}

double _round2(double v) => (v * 100).roundToDouble() / 100;
