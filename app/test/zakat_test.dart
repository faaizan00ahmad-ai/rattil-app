import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/core/formats.dart';
import 'package:rattil/core/theme.dart';
import 'package:rattil/data/companion/companion_prefs.dart';
import 'package:rattil/data/companion/places.dart';
import 'package:rattil/data/companion/zakat.dart';
import 'package:rattil/data/companion/zakat_form.dart';
import 'package:rattil/data/companion/zakat_prices.dart';
import 'package:rattil/features/companion/zakat_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const prices = MetalPrices(goldPerGram: 80, silverPerGram: 1);

  group('arithmetic', () {
    test('nisab by silver and by gold', () {
      const i = ZakatInput(cash: 5000);
      final silver = calculateZakat(i, prices);
      expect(silver.nisab, 612.36);
      expect(silver.payable, isTrue);
      final gold = calculateZakat(i, prices, basis: NisabBasis.gold);
      expect(gold.nisab, 6998.4); // 87.48 g x 80
      expect(gold.payable, isFalse, reason: '5,000 is below the gold nisab');
      expect(gold.due, 0);
    });

    test('only the pure part of gold and silver counts; 1 tola is 11.664 g', () {
      expect(pureGold(24, WeightUnit.gram, 22), 22);
      expect(pureGold(10, WeightUnit.gram, 18), 7.5);
      expect(pureGold(1, WeightUnit.tola, 24), 11.664);
      expect(pureSilver(100, WeightUnit.gram, 925), 92.5);
      const form = ZakatForm(
        gold: [MetalHolding(amount: 24, purity: 22), MetalHolding(byValue: true, amount: 100)],
        silver: [MetalHolding(amount: 1, unit: WeightUnit.tola)],
        goldPrice: 80,
        silverPrice: 1,
      );
      final input = form.toInput();
      expect(input.goldGrams, 22);
      expect(input.goldValue, 100);
      expect(input.silverGrams, closeTo(11.652336, 1e-9), reason: 'silver defaults to 999 fine when no fineness is chosen');
    });

    test('debts and bills reduce the total; never below 0', () {
      final r = calculateZakat(const ZakatInput(cash: 10000, debtsDue: 1500, billsDue: 500), prices);
      expect(r.wealth, 8000);
      expect(r.lines.map((l) => (l.label, l.amount)), [('Cash and bank', 10000.0), ('Debts due now', -1500.0), ('Bills due now', -500.0)]);
      final neg = calculateZakat(const ZakatInput(cash: 100, debtsDue: 900), prices);
      expect(neg.wealth, 0);
      expect(neg.payable, isFalse);
    });

    test('2.5% of a known example', () {
      final r = calculateZakat(
        const ZakatInput(
          cash: 3000,
          goldGrams: 10,
          silverGrams: 100,
          businessAssets: 500,
          moneyOwedToYou: 200,
          investments: 1000,
          pension: 2000,
          other: 300,
          debtsDue: 400,
          billsDue: 600,
        ),
        prices,
      );
      // 3000 + 800 + 100 + 500 + 200 + 1000 + 2000 + 300 - 400 - 600
      expect(r.wealth, 6900);
      expect(r.due, 172.5);
    });

    test('above the silver nisab but below the gold; debts larger than assets; PKR', () {
      const pkr = MetalPrices(goldPerGram: 30000, silverPerGram: 350);
      const i = ZakatInput(cash: 500000);
      expect(calculateZakat(i, pkr).nisab, 214326); // 612.36 x 350
      expect(calculateZakat(i, pkr).due, 12500);
      expect(calculateZakat(i, pkr, basis: NisabBasis.gold).payable, isFalse); // 87.48 x 30,000 = 2,624,400
      expect(calculateZakat(const ZakatInput(cash: 1000, debtsDue: 5000), pkr).wealth, 0);
      expect(moneyAmount(12500, 'PKR'), 'Rs 12,500');
    });

    test('below the nisab nothing is due', () {
      final r = calculateZakat(const ZakatInput(cash: 612), prices);
      expect(r.payable, isFalse);
      expect(r.due, 0);
      expect(calculateZakat(const ZakatInput(cash: 612.36), prices).due, 15.31);
    });

    test('money is formatted with the currency symbol and separators', () {
      expect(moneyAmount(1250, 'GBP'), '£1,250');
      expect(moneyAmount(12.5, 'GBP'), '£12.50');
      expect(moneyAmount(135, 'CAD'), r'CA$135');
      expect(moneyAmount(30000, 'PKR'), 'Rs 30,000');
      expect(moneyAmount(1000.75, 'EUR'), '€1,000.75');
      expect(amount(99, 'USD'), r'$99');
    });

    test('currency follows the place', () {
      expect(currencyForCountry('GB'), 'GBP');
      expect(currencyForCountry('IE'), 'EUR');
      expect(currencyForCountry('US'), 'USD');
      expect(currencyForCountry('CA'), 'CAD');
      expect(currencyForCountry('PK'), 'PKR');
      expect(currencyForCountry(''), 'GBP');
    });

    test('the form is saved and read back', () {
      const f = ZakatForm(
        values: {ZakatField.cash: 1200, ZakatField.bills: 50},
        gold: [MetalHolding(amount: 2, unit: WeightUnit.tola, purity: 21)],
        basis: NisabBasis.gold,
        currency: 'PKR',
        goldPrice: 30000,
        silverPrice: 350,
        priceNote: 'Entered by you',
      );
      final back = ZakatForm.fromJson(jsonDecode(jsonEncode(f.toJson())));
      expect(back.value(ZakatField.cash), 1200);
      expect(back.value(ZakatField.bills), 50);
      expect(back.gold.single.unit, WeightUnit.tola);
      expect(back.gold.single.purity, 21);
      expect(back.basis, NisabBasis.gold);
      expect(back.currency, 'PKR');
      expect(back.hasPrices, isTrue);
      expect(const ZakatForm().result(), isNull, reason: 'no result without prices');
    });

    test('live prices are per troy ounce and become per gram', () {
      final p = parseLiveMetalPrices(
        '{"date":"2026-12-23","xau":{"gbp":3110.34768,"usd":4000,"zzz":1}}',
        '{"date":"2026-12-23","xag":{"gbp":31.1034768,"usd":40}}',
        DateTime(2026, 12, 23, 9),
      )!;
      expect(p.prices['GBP']!.goldPerGram, closeTo(100, 1e-9));
      expect(p.prices['GBP']!.silverPerGram, closeTo(1, 1e-9));
      expect(p.prices.keys, ['GBP', 'USD']);
      expect(p.date, DateTime(2026, 12, 23));
      expect(parseLiveMetalPrices('not json', '{}', DateTime(2026)), isNull);
    });
  });

  group('screen at 360 x 780', () {
    Future<void> open(WidgetTester tester, {bool live = true}) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({
        'companion.place': jsonEncode(cities.firstWhere((c) => c.country == 'GB').toJson()),
      });
      await tester.pumpWidget(ProviderScope(
        overrides: [
          metalPriceGetProvider.overrideWithValue((uri) async {
            if (!live) throw StateError('offline');
            return '$uri'.contains('xau')
                ? '{"date":"2026-12-23","xau":{"gbp":3110.34768}}'
                : '{"date":"2026-12-23","xag":{"gbp":31.1034768}}';
          }),
        ],
        child: MaterialApp(theme: RattilTheme.light(), home: const ZakatScreen()),
      ));
      await tester.pumpAndSettle();
    }

    Future<void> scrollTo(WidgetTester tester, Key key) =>
        tester.scrollUntilVisible(find.byKey(key), 200, scrollable: find.byType(Scrollable).first);

    testWidgets('prices from the live source, then cash, gold and debts give the result', (tester) async {
      await open(tester);
      expect(find.textContaining('Price updated'), findsOneWidget);
      expect(find.textContaining(metalPriceSourceName), findsOneWidget);
      expect(find.text('100'), findsOneWidget); // gold per gram
      await tester.enterText(find.byKey(const ValueKey('zakat-cash')), '10000');
      await tester.pumpAndSettle();
      await scrollTo(tester, const ValueKey('zakat-gold-0'));
      await tester.enterText(find.byKey(const ValueKey('zakat-gold-0')), '24');
      await tester.pumpAndSettle();
      await scrollTo(tester, const ValueKey('zakat-debts'));
      await tester.enterText(find.byKey(const ValueKey('zakat-debts')), '400');
      await tester.pumpAndSettle();

      await scrollTo(tester, const ValueKey('zakat-basis-note'));
      expect(find.textContaining('Silver (612.36 g) is the default'), findsOneWidget);
      await scrollTo(tester, const ValueKey('zakat-hawl'));
      // 10,000 + 24 g x 100 - 400 = 12,000; 2.5% = 300.
      expect(find.text('Zakat due: £300 (2.5% of £12,000)'), findsOneWidget);
      expect(find.text('£12,000'), findsWidgets);
      expect(find.textContaining('AH (about'), findsOneWidget);
      expect(tester.takeException(), isNull);

      final saved = await loadZakatForm();
      expect(saved!.value(ZakatField.cash), 10000);
    });

    testWidgets('gold nisab: below it nothing is due', (tester) async {
      await open(tester);
      await tester.enterText(find.byKey(const ValueKey('zakat-cash')), '5000');
      await tester.pumpAndSettle();
      await scrollTo(tester, const ValueKey('zakat-basis'));
      await tester.tap(find.descendant(of: find.byKey(const ValueKey('zakat-basis')), matching: find.text('Gold')));
      await tester.pumpAndSettle();
      await scrollTo(tester, const ValueKey('zakat-hawl'));
      expect(find.text('Below the nisab of £8,748: no Zakat due'), findsOneWidget);
      expect(find.text('£8,748'), findsOneWidget);
    });

    testWidgets('offline with no academy price, the person enters today\'s price', (tester) async {
      await open(tester, live: false);
      // Demo mode has the academy's sample prices, marked as samples.
      expect(find.textContaining('Demo sample prices'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('zakat-gold-price')), '90');
      await tester.pumpAndSettle();
      expect(find.text('Entered by you'), findsOneWidget);
    });

    testWidgets('Clear all asks first, then empties the form', (tester) async {
      await open(tester);
      await tester.enterText(find.byKey(const ValueKey('zakat-cash')), '777');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('zakat-clear')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('777'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('zakat-clear')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Clear all'));
      await tester.pumpAndSettle();
      expect(find.text('777'), findsNothing);
      expect((await loadZakatForm())!.value(ZakatField.cash), 0);
    });
  });

  test('the place decides the default currency', () {
    expect(currencyForCountry(const CompanionPrefs().place.country), isNotEmpty);
  });
}
