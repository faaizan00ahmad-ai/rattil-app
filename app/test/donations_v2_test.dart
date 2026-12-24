// Donations v2: the Donate page (funds grid, amount, summary, thank-you),
// guests without an account, the currency default, PKR through the
// Pakistani gateway, the Admin's fund editor, gift filters and payment
// settings. Every screen is checked at 360 x 780.
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/core/roles.dart';
import 'package:rattil/core/router.dart';
import 'package:rattil/data/donations_repository.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/features/donations/donate_screen.dart';
import 'package:rattil/features/donations/donations_admin_screen.dart';

import 'shell_helpers.dart';

const defaultFundNames = [
  'Sadaqah Jariyah',
  'Build a water well',
  'Masjid',
  'Feed the poor',
  'Give water',
  'Gift a Quran',
  'Sponsor a student',
  'Help teach the Quran',
  'General Sadaqah',
];

void main() {
  Future<ProviderContainer> open(WidgetTester tester, {String? country}) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        if (country != null) donationCountryProvider.overrideWith((ref) async => country),
      ],
      child: const RattilApp(),
    ));
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(tester.element(find.byType(Navigator).first));
  }

  /// A guest (signed out) opens the Donate page by its route.
  Future<void> openAsGuest(WidgetTester tester, {String? country}) async {
    final container = await open(tester, country: country);
    container.read(routerProvider).go(donatePath);
    await tester.pumpAndSettle();
    expect(find.byType(DonateScreen), findsOneWidget);
  }

  Finder vertical() => find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).first;

  Future<void> tapVisible(WidgetTester tester, Finder f) async {
    await tester.scrollUntilVisible(f, 200, scrollable: vertical());
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  Future<void> continueAs(WidgetTester tester, String door, String role) async {
    await tester.tap(find.text(door));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue as $role'));
    await tester.pumpAndSettle();
    await enterClasses(tester);
  }

  Future<void> openAdminDonations(WidgetTester tester) async {
    await continueAs(tester, 'Admin', 'Admin');
    final settingsTab = find.descendant(of: find.byType(NavigationBar), matching: find.text('Settings'));
    if (settingsTab.evaluate().isNotEmpty) {
      await tester.tap(settingsTab);
    } else {
      await tapProfileItem(tester, 'Settings');
    }
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('settings-money')));
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Donations'));
    expect(find.byType(DonationsAdminScreen), findsOneWidget);
  }

  Future<void> adminTab(WidgetTester tester, String label) async {
    await tester.tap(find.descendant(of: find.byType(TabBar), matching: find.text(label)));
    await tester.pumpAndSettle();
  }

  group('default funds', () {
    test('the owner\'s funds are seeded once, in order, with Zakat apart and no made-up claims', () async {
      final funds = DemoDonationsRepository.seedFunds();
      expect([for (final f in funds) f.name], [...defaultFundNames, 'Zakat']);
      expect(funds.last.isZakat, isTrue);
      expect(funds.every((f) => f.impactLine.isEmpty && f.suggestedAmounts.isEmpty), isTrue);
      expect(funds.where((f) => f.isZakat), hasLength(1));

      final admin = DemoDonationsRepository('demo-admin', 'Admin', AppRole.admin);
      DemoDonationsRepository.seedDefaultFundsIfEmpty();
      expect(await admin.causes(), hasLength(10), reason: 'not seeded twice');
      DemoDonationsRepository.clearFundsForTests();
      await admin.saveCause(const DonationCause(name: 'Our own fund'));
      DemoDonationsRepository.seedDefaultFundsIfEmpty();
      expect([for (final c in await admin.causes()) c.name], ['Our own fund'], reason: 'only where no funds exist');
      DemoDonationsRepository.clearFundsForTests();
      DemoDonationsRepository.seedDefaultFundsIfEmpty();
      expect(await admin.causes(), hasLength(10));
    });

    testWidgets('the Donate page shows the funds as a grid of cards', (tester) async {
      await openAsGuest(tester);
      expect(find.text('Support Quran teaching'), findsOneWidget);
      for (final name in defaultFundNames) {
        await tester.scrollUntilVisible(find.text(name), 200, scrollable: vertical());
        expect(find.text(name), findsOneWidget);
      }
      expect(find.text('Zakat'), findsNothing, reason: 'Zakat needs a policy first');
      expect(find.text('Clean water for a family'), findsOneWidget);
      // Two cards side by side on a 360 px phone.
      final a = tester.getTopLeft(find.byKey(const ValueKey('fund-fund-jariyah')));
      final b = tester.getTopLeft(find.byKey(const ValueKey('fund-fund-well')));
      expect(a.dy, b.dy);
      expect(b.dx, greaterThan(a.dx));
      expect(tester.takeException(), isNull);
    });
  });

  group('currency', () {
    test('follows the country, the Admin\'s routes and which gateways are on', () {
      const on = PaymentOptions(gatewaysOn: {'stripe': true, 'pk': true});
      expect(on.defaultCurrency('GB'), 'GBP');
      expect(on.defaultCurrency('IE'), 'EUR');
      expect(on.defaultCurrency('DE'), 'EUR');
      expect(on.defaultCurrency('US'), 'USD');
      expect(on.defaultCurrency('CA'), 'CAD');
      expect(on.defaultCurrency('PK'), 'PKR');
      expect(on.defaultCurrency(null), 'GBP');
      const routed = PaymentOptions(gatewaysOn: {'stripe': true, 'pk': true}, routes: {'PK': 'stripe', 'AE': 'pk'});
      expect(routed.defaultCurrency('PK'), 'USD', reason: 'the Admin sent Pakistan to Stripe');
      expect(routed.defaultCurrency('AE'), 'PKR');
      const pkOff = PaymentOptions(gatewaysOn: {'stripe': true, 'pk': false});
      expect(pkOff.defaultCurrency('PK'), 'USD');
      expect(pkOff.currencies, ['GBP', 'EUR', 'USD', 'CAD']);
      expect(on.currencies.last, 'PKR');
      expect(gatewayForCurrency('PKR'), 'pk');
      expect(gatewayForCurrency('GBP'), 'stripe');
    });

    test('amounts read like money people write', () {
      expect(giftMoney(2500, 'GBP'), '£25');
      expect(giftMoney(1250, 'EUR'), '€12.50');
      expect(giftMoney(250000, 'PKR'), 'Rs 2,500');
      expect(giftMoney(100000000, 'PKR'), 'Rs 1,000,000');
      expect(defaultPresets('USD'), [1000, 2500, 5000, 10000]);
      expect(defaultPresets('PKR'), [100000, 250000, 500000, 1000000]);
    });

    testWidgets('a UK family starts in pounds with £25 chosen', (tester) async {
      await open(tester);
      await continueAs(tester, 'I am a Parent', 'Parent');
      await tapProfileItem(tester, 'Donate');
      await tapVisible(tester, find.text('General Sadaqah'));
      expect(find.widgetWithText(ChoiceChip, '£25'), findsOneWidget);
      expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '£25')).selected, isTrue);
      expect(find.text('Email for your receipt'), findsNothing, reason: 'signed in: the account email is used');
      expect(tester.takeException(), isNull);
    });
  });

  group('guests', () {
    testWidgets('a guest gives without signing in: email, summary, one black button, thank-you with receipt',
        (tester) async {
      await openAsGuest(tester, country: 'US');
      expect(find.text('My donations'), findsNothing, reason: 'guests have no gift list');
      await tapVisible(tester, find.text('Give water'));
      expect(find.text('Clean water for a family'), findsOneWidget);
      expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, r'$25')).selected, isTrue);
      await tester.tap(find.byKey(const ValueKey('donate-continue')));
      await tester.pumpAndSettle();
      expect(find.text('Enter your email for the receipt.'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('donate-email')), 'guest@example.com');
      await tester.tap(find.text("Give in someone's name"));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('donate-in-name-of')), 'My grandmother');
      await tester.tap(find.byKey(const ValueKey('donate-continue')));
      await tester.pumpAndSettle();
      expect(find.text('Your gift'), findsOneWidget);
      expect(find.text('guest@example.com'), findsOneWidget);
      expect(find.text('My grandmother'), findsOneWidget);
      expect(find.text("Stripe's secure page"), findsOneWidget);
      final pay = find.byKey(const ValueKey('donate-pay'));
      expect(find.descendant(of: pay, matching: find.text(r'Donate $25')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(pay);
      await tester.pumpAndSettle();
      expect(find.text('JazakAllahu khayran'), findsOneWidget);
      expect(find.textContaining('RD-'), findsOneWidget, reason: 'the receipt number');
      expect(find.byKey(const ValueKey('download-receipt')), findsOneWidget);
      expect(tester.takeException(), isNull);

      final guest = DemoDonationsRepository('demo-guest', '', AppRole.reader, guest: true);
      final gift = (await guest.myDonations()).single;
      expect(gift.guest, isTrue);
      expect(gift.receiptEmail, 'guest@example.com');
      expect(gift.inNameOf, 'My grandmother');
      expect(gift.currency, 'USD');
      expect(await DemoDonationsRepository('demo-parent', 'Ahmed Khan', AppRole.parent).myDonations(), isEmpty,
          reason: 'another donor does not see the guest\'s gift');
    });

    test('a guest must give an email, and Gift Aid details when Gift Aid is ticked', () async {
      final admin = DemoDonationsRepository('demo-admin', 'Admin', AppRole.admin);
      await admin.saveSettings(const DonationSettings(enabled: true, charityNumber: '1234567'));
      final guest = DemoDonationsRepository('demo-guest', '', AppRole.reader, guest: true);
      final fund = (await guest.catalog()).funds.first;
      expect(() => guest.give(GiftRequest(cause: fund, amountCents: 1000, currency: 'GBP')), throwsStateError);
      expect(
        () => guest.give(GiftRequest(cause: fund, amountCents: 1000, currency: 'GBP', email: 'a@b.co', giftAid: true)),
        throwsStateError,
      );
      await guest.give(GiftRequest(
        cause: fund,
        amountCents: 1000,
        currency: 'GBP',
        email: 'a@b.co',
        giftAid: true,
        giftAidName: 'Sara Ali',
        giftAidAddress: '1 High Street, Leeds',
        giftAidPostcode: 'ls1 1aa',
      ));
      final gift = (await guest.myDonations()).single;
      expect(gift.giftAid, isTrue);
      expect(gift.giftAidPostcode, 'LS1 1AA');
      expect(gift.donorName, 'Sara Ali');
    });
  });

  group('PKR', () {
    testWidgets('a donor in Pakistan gets rupees through Safepay, one-off only', (tester) async {
      await openAsGuest(tester, country: 'PK');
      await tapVisible(tester, find.text('Feed the poor'));
      expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Rs 2,500')).selected, isTrue);
      expect(find.text('Monthly gifts in PKR are not available yet.'), findsOneWidget);
      await tester.tap(find.text('Monthly'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('donate-email')), 'donor@example.pk');
      await tester.tap(find.byKey(const ValueKey('donate-continue')));
      await tester.pumpAndSettle();
      expect(find.text('One-off'), findsOneWidget, reason: 'Monthly cannot be picked for PKR');
      expect(find.text("Safepay's secure page"), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Donate Rs 2,500'));
      await tester.pumpAndSettle();
      expect(find.text('JazakAllahu khayran'), findsOneWidget);
      final gift = (await DemoDonationsRepository('demo-guest', '', AppRole.reader, guest: true).myDonations()).single;
      expect(gift.gateway, 'pk');
      expect(gift.currency, 'PKR');
      expect(gift.recurring, isFalse);
    });

    test('the repository refuses monthly PKR, PKR with the gateway off, and amounts out of range', () async {
      final parent = DemoDonationsRepository('demo-parent', 'Ahmed Khan', AppRole.parent);
      final fund = (await parent.catalog()).funds.first;
      expect(() => parent.give(GiftRequest(cause: fund, amountCents: 250000, currency: 'PKR', recurring: true)),
          throwsStateError);
      expect(() => parent.give(GiftRequest(cause: fund, amountCents: 5000, currency: 'PKR')), throwsStateError);
      await parent.give(GiftRequest(cause: fund, amountCents: 250000, currency: 'PKR'));
      await DemoDonationsRepository('demo-admin', 'Admin', AppRole.admin).setGateway('pk', enabled: false, mode: 'test');
      expect(() => parent.give(GiftRequest(cause: fund, amountCents: 250000, currency: 'PKR')), throwsStateError);
      expect((await parent.catalog()).options.currencies, isNot(contains('PKR')));
    });
  });

  group('admin', () {
    testWidgets('the fund editor sets icon, line, suggested amounts and currencies; donors see them', (tester) async {
      await open(tester);
      await openAdminDonations(tester);
      expect(find.text('Hidden until Zakat is on'), findsNothing);
      await tester.scrollUntilVisible(find.text('Hidden until Zakat is on'), 200, scrollable: vertical());
      expect(find.text('Hidden until Zakat is on'), findsOneWidget);
      await tester.scrollUntilVisible(find.byKey(const ValueKey('new-fund')), -200, scrollable: vertical());
      await tester.tap(find.byKey(const ValueKey('new-fund')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Iftar meals');
      await tester.enterText(find.widgetWithText(TextField, 'Short line'), 'A meal to open the fast');
      await tester.tap(find.byKey(const ValueKey('icon-meal')));
      await tester.enterText(find.byKey(const ValueKey('suggested-GBP')), '5, 15');
      await tester.scrollUntilVisible(find.byKey(const ValueKey('takes-GBP')), 200, scrollable: vertical());
      await tester.tap(find.byKey(const ValueKey('takes-GBP')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('save-fund')));
      await tester.pumpAndSettle();
      expect(find.text('Fund saved.'), findsOneWidget);

      final admin = DemoDonationsRepository('demo-admin', 'Admin', AppRole.admin);
      final saved = (await admin.causes()).firstWhere((c) => c.name == 'Iftar meals');
      expect(saved.icon, 'meal');
      expect(saved.description, 'A meal to open the fast');
      expect(saved.suggestedAmounts, {'GBP': [500, 1500]});
      expect(saved.currencies, ['GBP']);
      expect(saved.sort, 11, reason: 'a new fund goes last');

      // Move it up one place.
      await tester.scrollUntilVisible(find.byKey(ValueKey('admin-fund-${saved.id}')), 200, scrollable: vertical());
      final up = find.descendant(of: find.byKey(ValueKey('admin-fund-${saved.id}')), matching: find.byTooltip('Move up'));
      await tester.ensureVisible(up);
      await tester.pumpAndSettle();
      await tester.tap(up);
      await tester.pumpAndSettle();
      final order = [for (final c in await admin.causes()) c.name];
      expect(order.indexOf('Iftar meals'), order.indexOf('Zakat') - 1);

      // Archive "Build a water well".
      await tester.scrollUntilVisible(find.text('Build a water well'), -200, scrollable: vertical());
      await tester.tap(find.text('Build a water well'));
      await tester.pumpAndSettle();
      await tapVisible(tester, find.byKey(const ValueKey('archive-fund')));
      await tester.tap(find.widgetWithText(FilledButton, 'Archive'));
      await tester.pumpAndSettle();
      expect(find.text('Fund archived.'), findsOneWidget);
      expect((await admin.catalog()).funds.map((f) => f.name), isNot(contains('Build a water well')));
      expect(tester.takeException(), isNull);

      // A parent sees the Admin's amount chips, in pounds only.
      final parent = DemoDonationsRepository('demo-parent', 'Ahmed Khan', AppRole.parent);
      final iftar = (await parent.catalog()).funds.firstWhere((f) => f.name == 'Iftar meals');
      expect(iftar.presetsFor('GBP'), [500, 1500]);
      expect(iftar.takes('USD'), isFalse);
      expect(() => parent.give(GiftRequest(cause: iftar, amountCents: 500, currency: 'USD')), throwsStateError);
    });

    test('only the Admin edits funds and payment settings', () async {
      final parent = DemoDonationsRepository('demo-parent', 'Ahmed Khan', AppRole.parent);
      final guest = DemoDonationsRepository('demo-guest', '', AppRole.admin, guest: true);
      for (final repo in [parent, guest]) {
        expect(() => repo.saveCause(const DonationCause(name: 'Mine')), throwsStateError);
        expect(() => repo.archiveCause('fund-well', true), throwsStateError);
        expect(() => repo.orderCauses(['fund-well']), throwsStateError);
        expect(() => repo.setGateway('pk', enabled: false, mode: 'live'), throwsStateError);
        expect(() => repo.setRoute('PK', 'stripe'), throwsStateError);
        expect(() => repo.paymentSettings(), throwsStateError);
      }
    });

    test('filters and totals: by fund, currency, gateway, status and date; Zakat apart', () {
      final now = DateTime(2026, 12, 20);
      Donation g(String id, String cause, int cents, String cur, {String status = 'paid', DateTime? at, String fund = 'general'}) =>
          Donation(
            id: id,
            donorName: 'D',
            causeName: cause,
            fund: fund,
            amountCents: cents,
            currency: cur,
            status: status,
            createdAt: at ?? now,
            paidAt: at ?? now,
            gateway: gatewayForCurrency(cur),
          );
      final gifts = [
        g('1', 'Give water', 1000, 'GBP'),
        g('2', 'Give water', 2500, 'GBP', at: DateTime(2026, 10, 3)),
        g('3', 'Feed the poor', 250000, 'PKR'),
        g('4', 'Zakat', 5000, 'GBP', fund: 'zakat'),
        g('5', 'Give water', 1000, 'GBP', status: 'refunded'),
      ];
      expect(gifts.where(const DonationFilter(currency: 'PKR').matches).map((d) => d.id), ['3']);
      expect(gifts.where(const DonationFilter(gateway: 'pk').matches).map((d) => d.id), ['3']);
      expect(gifts.where(const DonationFilter(fund: 'Give water').matches), hasLength(3));
      expect(gifts.where(const DonationFilter(status: 'refunded').matches).map((d) => d.id), ['5']);
      expect(gifts.where(DonationFilter(since: DateTime(2026, 12)).matches), hasLength(4));
      final t = donationTotalsOf(gifts);
      expect(t.byFund['Give water'], {'GBP': 3500}, reason: 'refunds are not counted');
      expect(t.byFund['Zakat (Zakat)'], {'GBP': 5000});
      expect(t.byFund['Feed the poor'], {'PKR': 250000});
      expect(t.byMonth[DateTime(2026, 10)], {'GBP': 2500});
      expect(t.byMonth[DateTime(2026, 12)], {'GBP': 6000, 'PKR': 250000});
    });

    testWidgets('gifts list filters by currency; a gift opens with its receipt and Gift Aid status', (tester) async {
      final parent = DemoDonationsRepository('demo-parent', 'Ahmed Khan', AppRole.parent);
      final fund = (await parent.catalog()).funds.firstWhere((f) => f.name == 'Give water');
      await parent.give(GiftRequest(cause: fund, amountCents: 1000, currency: 'GBP'));
      await parent.give(GiftRequest(cause: fund, amountCents: 250000, currency: 'PKR'));
      await open(tester);
      await openAdminDonations(tester);
      await adminTab(tester, 'Gifts');
      expect(find.text('2 gifts'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('filter-currency')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('PKR').last);
      await tester.pumpAndSettle();
      expect(find.text('1 gift'), findsOneWidget);
      expect(find.text('Rs 2,500 · Give water'), findsOneWidget);
      expect(find.text('£10 · Give water'), findsNothing);
      await tester.tap(find.text('Rs 2,500 · Give water'));
      await tester.pumpAndSettle();
      expect(find.text('Safepay (Pakistan)'), findsOneWidget);
      expect(find.textContaining('RD-'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('payment settings: keys shown as set or not, test connection, gateway off, routing', (tester) async {
      await open(tester);
      await openAdminDonations(tester);
      await adminTab(tester, 'Settings');
      await tester.scrollUntilVisible(find.text('Payment settings'), 200, scrollable: vertical());
      await tester.scrollUntilVisible(find.byKey(const ValueKey('gateway-card-pk')), 200, scrollable: vertical());
      expect(find.text('Key not set'), findsWidgets);
      expect(find.textContaining('sk_'), findsNothing, reason: 'never a key');
      await tester.ensureVisible(find.byKey(const ValueKey('test-pk')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('test-pk')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.textContaining('Demo: no keys are set'), 100, scrollable: vertical());
      expect(find.textContaining('Demo: no keys are set'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const ValueKey('gateway-on-pk')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('gateway-on-pk')));
      await tester.pumpAndSettle();
      final admin = DemoDonationsRepository('demo-admin', 'Admin', AppRole.admin);
      expect((await admin.paymentSettings()).gateways.firstWhere((g) => g.id == 'pk').enabled, isFalse);
      expect((await admin.catalog()).options.defaultCurrency('PK'), 'USD');

      await tester.scrollUntilVisible(find.byKey(const ValueKey('add-route')), 200, scrollable: vertical());
      await tester.tap(find.byKey(const ValueKey('add-route')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('route-country')), 'ae');
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      expect((await admin.paymentSettings()).routes, {'AE': 'stripe'});
      expect(find.text('AE → Stripe'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the Admin stops a donor\'s monthly gift', (tester) async {
      final parent = DemoDonationsRepository('demo-parent', 'Ahmed Khan', AppRole.parent);
      final fund = (await parent.catalog()).funds.first;
      await parent.give(GiftRequest(cause: fund, amountCents: 2500, currency: 'GBP', recurring: true));
      final id = (await parent.myDonations()).single.id;
      await open(tester);
      await openAdminDonations(tester);
      await adminTab(tester, 'Monthly');
      await tester.tap(find.byKey(ValueKey('admin-stop-$id')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Stop gift'));
      await tester.pumpAndSettle();
      expect(find.text('Monthly gift stopped.'), findsOneWidget);
      expect((await parent.myDonations()).single.monthlyEnded, isTrue);
      expect(find.text('Stopped'), findsOneWidget);
    });
  });
}
