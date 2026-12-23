import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/core/roles.dart';
import 'package:rattil/data/donations_repository.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/features/donations/donations_admin_screen.dart';
import 'package:rattil/shared/donation_receipt_pdf.dart';

import 'shell_helpers.dart';
import 'shell_helpers.dart' as shell;

void main() {
  // Phone size: every screen in this flow must fit 360 x 780.
  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(ProviderScope(overrides: [appDatabaseProvider.overrideWithValue(db)], child: const RattilApp()));
    await tester.pumpAndSettle();
  }

  Future<void> continueAs(WidgetTester tester, String door, String role) async {
    await tester.tap(find.text(door));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue as $role'));
    await tester.pumpAndSettle();
    await enterClasses(tester);
  }

  Future<void> signOut(WidgetTester tester) async {
    // Back from a settings group page (B-170) to the tabs.
    while (find.byTooltip('Profile').hitTestable().evaluate().isEmpty && find.byType(BackButton).evaluate().isNotEmpty) {
      await tester.pageBack();
      await tester.pumpAndSettle();
    }
    await shell.signOut(tester);
    await tester.pumpAndSettle();
  }

  Finder vertical() => find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).first;

  Finder tab(String label) => find.descendant(of: find.byType(NavigationBar), matching: find.text(label));

  Future<void> tapVisible(WidgetTester tester, Finder f) async {
    await tester.scrollUntilVisible(f, 200, scrollable: vertical());
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  Future<void> openAdminDonations(WidgetTester tester) async {
    await continueAs(tester, 'Admin', 'Admin');
    await tapProfileItem(tester, 'Settings'); // B-104: Settings is in the profile menu
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('settings-money'))); // B-170: settings in groups
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Donations'));
    expect(find.byType(DonationsAdminScreen), findsOneWidget);
  }

  testWidgets('Admin adds a cause, a parent gives £10 in demo, it shows in My donations and Admin totals', (tester) async {
    await open(tester);
    await openAdminDonations(tester);
    await tester.tap(find.text('New cause'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Masjid roof');
    await tester.enterText(find.widgetWithText(TextField, 'Target (optional)'), '500');
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(find.text('Masjid roof'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await signOut(tester);

    await continueAs(tester, 'I am a Parent', 'Parent');
    await tapProfileItem(tester, 'Donate');
    await tester.pumpAndSettle();
    expect(find.text('Zakat'), findsNothing, reason: 'Zakat is hidden until the Admin writes a policy');
    expect(find.text('Add Gift Aid'), findsNothing, reason: 'no charity number');
    await tapVisible(tester, find.text('Masjid roof'));
    await tapVisible(tester, find.text('Donate £10.00'));
    expect(find.textContaining('Your gift of £10.00 is paid'), findsOneWidget);
    await tester.tap(find.text('My donations'));
    await tester.pumpAndSettle();
    expect(find.text('£10.00 · Masjid roof'), findsOneWidget);
    expect(find.byTooltip('Receipt'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await signOut(tester);

    await openAdminDonations(tester);
    await tester.scrollUntilVisible(find.text('Open · £10.00 of £500.00'), 200, scrollable: vertical());
    expect(find.text('Open · £10.00 of £500.00'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('General fund, all time'), 200, scrollable: vertical());
    expect(find.text('General fund, all time'), findsOneWidget);
    expect(find.text('£10.00'), findsWidgets);
  });

  testWidgets('Admin turns donations off: Donate is hidden and giving is refused', (tester) async {
    await open(tester);
    await openAdminDonations(tester);
    await tester.tap(find.text('Accept donations'));
    await tester.pumpAndSettle();
    await tapVisible(tester, find.text('Save donation settings'));
    await tester.pageBack();
    await tester.pumpAndSettle();
    await signOut(tester);

    await continueAs(tester, 'I am a Parent', 'Parent');
    expect(await profileMenuHas(tester, 'Donate'), isFalse);
    await tester.tap(tab('Account'));
    await tester.pumpAndSettle();
    expect(find.text('Donate'), findsNothing);

    final repo = DemoDonationsRepository('demo-parent', 'Ahmed Khan', AppRole.parent);
    final cause = (await DemoDonationsRepository('demo-admin', 'Admin', AppRole.admin).causes()).first;
    expect(
      () => repo.give(GiftRequest(cause: cause, amountCents: 1000, currency: 'GBP')),
      throwsA(isA<StateError>()),
    );
  });

  testWidgets('learners see no Donate button', (tester) async {
    await open(tester);
    await continueAs(tester, 'I am a Learner', 'Learner');
    expect(await profileMenuHas(tester, 'Donate'), isFalse);
  });

  test('Zakat shows only once the Admin ticks it and writes a policy; Zakat is totalled apart', () async {
    final admin = DemoDonationsRepository('demo-admin', 'Admin', AppRole.admin);
    final parent = DemoDonationsRepository('demo-parent', 'Ahmed Khan', AppRole.parent);
    expect((await parent.causes()).any((c) => c.isZakat), isFalse);
    expect(
      () => admin.saveSettings(const DonationSettings(enabled: true, zakatSwitch: true)),
      throwsA(isA<StateError>()),
    );
    await admin.saveSettings(const DonationSettings(enabled: true, zakatSwitch: true, zakatPolicy: 'Only to eligible learners.'));
    final zakat = (await parent.causes()).firstWhere((c) => c.isZakat);
    final general = (await parent.causes()).firstWhere((c) => !c.isZakat);
    await parent.give(GiftRequest(cause: zakat, amountCents: 5000, currency: 'GBP'));
    await parent.give(GiftRequest(cause: general, amountCents: 1000, currency: 'GBP'));
    final totals = await admin.totals();
    expect(totals.where((t) => t.fund == 'zakat').single.totalCents, 5000);
    expect(totals.where((t) => t.fund == 'general').single.totalCents, 1000);
    expect(await parent.totals(), isEmpty, reason: 'only the Admin sees totals');
    expect((await DemoDonationsRepository('demo-parent-rahman', 'Fatima', AppRole.parent).myDonations()), isEmpty,
        reason: 'another donor sees none of these gifts');
  });

  test('receipts say "Not tax deductible" unless a charity number is set; Gift Aid needs one', () async {
    final admin = DemoDonationsRepository('demo-admin', 'Admin', AppRole.admin);
    final parent = DemoDonationsRepository('demo-parent', 'Ahmed Khan', AppRole.parent);
    final cause = (await parent.causes()).first;
    await parent.give(GiftRequest(cause: cause, amountCents: 1000, currency: 'GBP', giftAid: true));
    final first = (await parent.myDonations()).single;
    expect(first.giftAid, isFalse);
    expect(receiptTaxLine(await parent.settings(), first), contains('Not tax deductible'));

    await admin.saveSettings(const DonationSettings(enabled: true, charityNumber: '1234567'));
    await parent.give(GiftRequest(cause: cause, amountCents: 1000, currency: 'GBP', giftAid: true));
    final second = (await parent.myDonations()).first;
    expect(second.giftAid, isTrue);
    final line = receiptTaxLine(await parent.settings(), second);
    expect(line, contains('1234567'));
    expect(line, isNot(contains('Not tax deductible')));

    final pdf = await donationReceiptPdf(second, await parent.settings(), withFonts: false);
    expect(String.fromCharCodes(pdf.take(4)), '%PDF');
  });

  testWidgets('B-086: the donor stops a monthly gift in the app; earlier gifts stay', (tester) async {
    final parent = DemoDonationsRepository('demo-parent', 'Ahmed Khan', AppRole.parent);
    final cause = (await parent.causes()).first;
    await parent.give(GiftRequest(cause: cause, amountCents: 2500, currency: 'GBP', recurring: true));
    await open(tester);
    await continueAs(tester, 'I am a Parent', 'Parent');
    await tapProfileItem(tester, 'Donate');
    await tester.pumpAndSettle();
    await tester.tap(find.text('My donations'));
    await tester.pumpAndSettle();
    expect(find.textContaining('contact the academy office'), findsNothing);
    expect(find.textContaining('Monthly'), findsWidgets);
    final stop = find.textContaining('Stop this monthly gift');
    expect(stop, findsOneWidget);
    // Keep giving: nothing changes.
    await tester.tap(stop);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Keep giving'));
    await tester.pumpAndSettle();
    expect((await parent.myDonations()).single.monthlyEnded, isFalse);
    // Stop it.
    await tester.tap(stop);
    await tester.pumpAndSettle();
    expect(find.text('Stop monthly gift?'), findsOneWidget);
    await tester.tap(find.text('Stop gift'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Monthly gift stopped'), findsOneWidget);
    expect(find.textContaining('Monthly · Stopped'), findsOneWidget);
    expect(find.textContaining('Stop this monthly gift'), findsNothing);
    expect(find.byTooltip('Receipt'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('B-086: only the donor stops their own monthly gift, and only a monthly one', () async {
    final parent = DemoDonationsRepository('demo-parent', 'Ahmed Khan', AppRole.parent);
    final other = DemoDonationsRepository('demo-reader', 'Hamza', AppRole.reader);
    final cause = (await parent.causes()).first;
    await parent.give(GiftRequest(cause: cause, amountCents: 1000, currency: 'GBP'));
    await parent.give(GiftRequest(cause: cause, amountCents: 1000, currency: 'GBP', recurring: true));
    final [monthly, once] = await parent.myDonations();
    expect(monthly.canStopMonthly, isTrue);
    expect(once.canStopMonthly, isFalse);
    expect(() => other.stopMonthly(monthly.id), throwsStateError);
    expect(() => parent.stopMonthly(once.id), throwsStateError);
    await parent.stopMonthly(monthly.id);
    await parent.stopMonthly(monthly.id); // twice is fine
    expect((await parent.myDonations()).first.monthlyEnded, isTrue);
  });

  test('CSV export quotes commas', () {
    final csv = donationsCsv([
      Donation(
        id: '1',
        donorName: 'Khan, Ahmed',
        causeName: 'Sponsor a learner',
        fund: 'general',
        amountCents: 1000,
        currency: 'GBP',
        status: 'paid',
        createdAt: DateTime(2026, 12, 1),
        receiptNo: 'RD-2026-000001',
      ),
    ]);
    expect(csv.split('\n').first, startsWith('receipt,date,donor'));
    expect(csv, contains('"Khan, Ahmed"'));
    expect(csv, contains('10.00,GBP'));
  });
}
