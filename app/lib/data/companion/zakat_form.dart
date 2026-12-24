import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'zakat.dart';

/// One piece (or group) of gold or silver: by weight with its purity, or by
/// its value.
class MetalHolding {
  const MetalHolding({this.byValue = false, this.amount = 0, this.unit = WeightUnit.gram, this.purity = 0});

  /// Entered as a value in the currency rather than a weight.
  final bool byValue;

  /// Weight in [unit], or the value.
  final double amount;
  final WeightUnit unit;

  /// Karat for gold (24, 22...), fineness for silver (999, 925...). 0 means
  /// the metal's default (24 karat, 999).
  final int purity;

  MetalHolding copyWith({bool? byValue, double? amount, WeightUnit? unit, int? purity}) => MetalHolding(
    byValue: byValue ?? this.byValue,
    amount: amount ?? this.amount,
    unit: unit ?? this.unit,
    purity: purity ?? this.purity,
  );

  Map<String, Object> toJson() => {'v': byValue, 'a': amount, 'u': unit.name, 'p': purity};

  static MetalHolding fromJson(Object? j) {
    if (j is! Map) return const MetalHolding();
    final a = j['a'], p = j['p'];
    return MetalHolding(
      byValue: j['v'] == true,
      amount: a is num ? a.toDouble() : 0,
      unit: WeightUnit.values.where((u) => u.name == j['u']).firstOrNull ?? WeightUnit.gram,
      purity: p is num ? p.toInt() : 0,
    );
  }
}

/// The money fields of the form, in order.
enum ZakatField {
  cash('Cash at home and in the bank', 'All cash you hold: at home, in current and savings accounts, and in wallets or apps.'),
  business('Business stock', 'Goods you hold to sell, at the price you would sell them for today. Not the shop, tools or equipment.'),
  owed('Money owed to you', 'Loans and payments you expect to get back. Leave out money you do not expect to be repaid.'),
  investments('Investments and shares', 'The zakatable part of shares and funds. Scholars differ on how to work this out (for example the whole value for shares held to trade, or the company\'s zakatable assets for long-term holdings): ask a scholar and enter that part.'),
  pension('Pension and savings you can withdraw', 'Pensions and savings plans you can take money out of now, after any penalty or tax. Leave out pensions you cannot reach yet, or ask a scholar.'),
  other('Other', 'Any other zakatable wealth, such as rental income you have kept.'),
  debts('Debts due now', 'Loan repayments and money you owe that is due now (for long loans, scholars often deduct only the amount due this year).'),
  bills('Bills due now', 'Bills you must pay now: rent, utilities, tax, and similar.');

  const ZakatField(this.label, this.help);
  final String label;
  final String help;

  bool get deduction => this == debts || this == bills;
}

/// Everything the person typed, kept on the phone.
class ZakatForm {
  const ZakatForm({
    this.values = const {},
    this.gold = const [MetalHolding()],
    this.silver = const [MetalHolding()],
    this.basis = NisabBasis.silver,
    this.currency,
    this.goldPrice,
    this.silverPrice,
    this.priceNote,
  });

  final Map<ZakatField, double> values;
  final List<MetalHolding> gold;
  final List<MetalHolding> silver;
  final NisabBasis basis;

  /// null: from the person's place.
  final String? currency;

  /// Per gram of pure metal, as the person entered or accepted them; null
  /// until there is a price.
  final double? goldPrice;
  final double? silverPrice;

  /// Where the prices came from ("Price updated ... · source", "Entered by
  /// you"), shown under them.
  final String? priceNote;

  double value(ZakatField f) => values[f] ?? 0;

  bool get hasPrices => (goldPrice ?? 0) > 0 && (silverPrice ?? 0) > 0;

  ZakatInput toInput() {
    double grams(List<MetalHolding> list, bool isGold) => list
        .where((h) => !h.byValue)
        .fold(0, (s, h) => s + (isGold ? pureGold(h.amount, h.unit, h.purity == 0 ? 24 : h.purity) : pureSilver(h.amount, h.unit, h.purity == 0 ? 999 : h.purity)));
    double byValue(List<MetalHolding> list) => list.where((h) => h.byValue).fold(0, (s, h) => s + (h.amount > 0 ? h.amount : 0));
    return ZakatInput(
      cash: value(ZakatField.cash),
      goldGrams: grams(gold, true),
      goldValue: byValue(gold),
      silverGrams: grams(silver, false),
      silverValue: byValue(silver),
      businessAssets: value(ZakatField.business),
      moneyOwedToYou: value(ZakatField.owed),
      investments: value(ZakatField.investments),
      pension: value(ZakatField.pension),
      other: value(ZakatField.other),
      debtsDue: value(ZakatField.debts),
      billsDue: value(ZakatField.bills),
    );
  }

  ZakatResult? result() => hasPrices
      ? calculateZakat(toInput(), MetalPrices(goldPerGram: goldPrice!, silverPerGram: silverPrice!), basis: basis)
      : null;

  ZakatForm copyWith({
    Map<ZakatField, double>? values,
    List<MetalHolding>? gold,
    List<MetalHolding>? silver,
    NisabBasis? basis,
    String? currency,
    double? goldPrice,
    double? silverPrice,
    String? priceNote,
  }) => ZakatForm(
    values: values ?? this.values,
    gold: gold ?? this.gold,
    silver: silver ?? this.silver,
    basis: basis ?? this.basis,
    currency: currency ?? this.currency,
    goldPrice: goldPrice ?? this.goldPrice,
    silverPrice: silverPrice ?? this.silverPrice,
    priceNote: priceNote ?? this.priceNote,
  );

  /// The same form with new prices (or none).
  ZakatForm withPrices(double? gold, double? silver, String? note) => ZakatForm(
    values: values,
    gold: this.gold,
    silver: this.silver,
    basis: basis,
    currency: currency,
    goldPrice: gold,
    silverPrice: silver,
    priceNote: note,
  );

  Map<String, Object?> toJson() => {
    'values': {for (final e in values.entries) e.key.name: e.value},
    'gold': [for (final h in gold) h.toJson()],
    'silver': [for (final h in silver) h.toJson()],
    'basis': basis.name,
    'currency': currency,
    'goldPrice': goldPrice,
    'silverPrice': silverPrice,
    'priceNote': priceNote,
  };

  static ZakatForm fromJson(Object? j) {
    if (j is! Map) return const ZakatForm();
    final v = j['values'];
    List<MetalHolding> metal(Object? raw) {
      final list = raw is List ? [for (final h in raw) MetalHolding.fromJson(h)] : <MetalHolding>[];
      return list.isEmpty ? const [MetalHolding()] : list;
    }

    double? price(Object? p) => p is num && p > 0 ? p.toDouble() : null;
    return ZakatForm(
      values: {
        if (v is Map)
          for (final f in ZakatField.values)
            if (v[f.name] is num) f: (v[f.name] as num).toDouble(),
      },
      gold: metal(j['gold']),
      silver: metal(j['silver']),
      basis: j['basis'] == 'gold' ? NisabBasis.gold : NisabBasis.silver,
      currency: zakatCurrencies.contains(j['currency']) ? j['currency'] as String : null,
      goldPrice: price(j['goldPrice']),
      silverPrice: price(j['silverPrice']),
      priceNote: j['priceNote'] is String ? j['priceNote'] as String : null,
    );
  }
}

const _formKey = 'companion.zakat.form';

Future<ZakatForm?> loadZakatForm() async {
  final raw = (await SharedPreferences.getInstance()).getString(_formKey);
  if (raw == null) return null;
  try {
    return ZakatForm.fromJson(jsonDecode(raw));
  } catch (_) {
    return null;
  }
}

Future<void> saveZakatForm(ZakatForm f) async => (await SharedPreferences.getInstance()).setString(_formKey, jsonEncode(f.toJson()));

Future<void> clearZakatForm() async => (await SharedPreferences.getInstance()).remove(_formKey);
