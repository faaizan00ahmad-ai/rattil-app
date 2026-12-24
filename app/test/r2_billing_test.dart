import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/core/clock.dart';
import 'package:rattil/core/demo_people.dart';
import 'package:rattil/core/session.dart';
import 'package:rattil/data/admin_repository.dart';
import 'package:rattil/data/billing_repository.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/shared/notice_pdf.dart';
import 'shell_helpers.dart';

/// Round 2 billing items in the app, at 360 x 780: team first then pay
/// (B-013, B-014), the payment summary and start choice (B-017, B-020),
/// cancelling at the end of the month (B-016), notices (B-018) and the
/// cooling-off refund (B-021). Date sums are tested at month ends and on
/// clock-change days; nothing depends on the time of day the tests run.
void main() {
  setUp(DemoBillingStore.reset);

  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<void> startAs(WidgetTester tester, String personId) async {
    phone(tester);
    final p = demoPersonById(personId)!;
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        initialUserProvider.overrideWithValue(AppUser(id: p.id, name: p.name, role: p.role, demo: true)),
      ],
      child: const RattilApp(),
    ));
    await tester.pumpAndSettle();
    await enterClasses(tester);
  }

  /// Scrolls the page down until [target] is built, then into view.
  Future<void> scrollTo(WidgetTester tester, Finder target, {bool up = false}) async {
    if (target.evaluate().isEmpty) {
      await tester.scrollUntilVisible(target, up ? -200 : 200, scrollable: find.byType(Scrollable).first);
    }
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
  }

  Future<void> openAccount(WidgetTester tester, String personId) async {
    await startAs(tester, personId);
    await tester.tap(find.text('Account'));
    await tester.pumpAndSettle();
  }

  group('first payment pro rata (dates, not hours)', () {
    test('month ends', () {
      final dec = FirstPeriod.starting(DateTime(2026, 12, 31));
      expect((dec.days, dec.daysInMonth, dec.renewsOn), (1, 31, DateTime.utc(2027, 1, 1)));
      expect(dec.proRata(8000), 258);
      final feb = FirstPeriod.starting(DateTime(2027, 2, 28));
      expect((feb.days, feb.daysInMonth, feb.renewsOn), (1, 28, DateTime.utc(2027, 3, 1)));
      final leap = FirstPeriod.starting(DateTime(2028, 2, 29));
      expect((leap.days, leap.daysInMonth), (1, 29));
      final first = FirstPeriod.starting(DateTime(2027, 1, 1));
      expect((first.days, first.proRata(8000)), (31, 8000));
    });

    test('clock-change days count whole days', () {
      final spring = FirstPeriod.starting(DateTime(2027, 3, 28));
      expect((spring.days, spring.daysInMonth, spring.renewsOn), (4, 31, DateTime.utc(2027, 4, 1)));
      final autumn = FirstPeriod.starting(DateTime(2027, 10, 31));
      expect((autumn.days, autumn.renewsOn), (1, DateTime.utc(2027, 11, 1)));
    });

    test('start after 14 days: billed from the start date, next month if need be', () {
      final p = FirstPeriod.starting(DateTime(2026, 12, 20), delayDays: 14);
      expect((p.from, p.to, p.days, p.renewsOn),
          (DateTime.utc(2027, 1, 3), DateTime.utc(2027, 1, 31), 29, DateTime.utc(2027, 2, 1)));
    });
  });

  group('B-021 refund rule', () {
    test('3 classes taken out of 20', () {
      expect(refundDue(paidCents: 8000, monthlyCents: 8000, taken: 3, classesInMonth: 20), 6800);
      expect(refundDue(paidCents: 8000, monthlyCents: 8000, taken: 25, classesInMonth: 20), 0);
      expect(weekdaysInMonth(DateTime(2027, 2, 10)), 20);
      expect(weekdaysInMonth(DateTime(2026, 12, 1)), 23);
    });
  });

  testWidgets('B-014: a waiting learner is not charged, with the promised wait', (tester) async {
    await openAccount(tester, 'demo-parent-rahman');
    expect(find.text('Zaid · Starts when a team is confirmed, not charged yet'), findsOneWidget);
    expect(find.text('£0.00'), findsOneWidget);
    expect(find.text('£80.00'), findsWidgets); // Ibrahim only
    await scrollTo(tester, find.textContaining('Waiting for a team. We will tell you within 7 days'));
    expect(find.textContaining('Waiting for a team. We will tell you within 7 days'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('B-013, B-017, B-020: team held, summary, start choice, Agree and pay', (tester) async {
    DemoBillingStore.holdZaid();
    await openAccount(tester, 'demo-parent-rahman');
    expect(find.text('Your team is ready. Pay to start.'), findsOneWidget);
    expect(find.text('Team held: starts after payment'), findsOneWidget);
    expect(find.text('Zaid · Starts when a team is confirmed, not charged yet'), findsNothing);
    await tester.tap(find.text('Pay to start'));
    await tester.pumpAndSettle();

    expect(find.text('Before you pay'), findsOneWidget);
    expect(find.text('Zaid: Noorani Qaida, 30 min, 5 days a week'), findsOneWidget); // only the held learner
    expect(find.text('Total each month'), findsOneWidget);
    final pay = find.byWidgetPredicate((w) => w is FilledButton && w.onPressed == null);
    await scrollTo(tester, find.textContaining('Agree and pay'));
    expect(pay, findsOneWidget, reason: 'GB: the start choice is required first');
    expect(find.textContaining('14 days to change your mind'), findsOneWidget);
    expect(find.textContaining('Cancel any time in the app'), findsOneWidget);

    await scrollTo(tester, find.text('Start classes now'), up: true);
    await tester.tap(find.text('Start classes now'));
    await tester.pumpAndSettle();
    await scrollTo(tester, find.textContaining('Agree and pay'));
    expect(find.byWidgetPredicate((w) => w is FilledButton && w.onPressed == null), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.tap(find.textContaining('Agree and pay'));
    await tester.pumpAndSettle();

    expect(DemoBillingStore.zaid, 'active');
    expect(DemoBillingStore.agreedAt, isNotNull);
    expect(find.textContaining('Paid (demo)'), findsOneWidget);
    expect(find.text('Your team is ready. Pay to start.'), findsNothing);
    expect(find.textContaining('Paid · £152.00 a month'), findsOneWidget);
  });

  testWidgets('"Start after 14 days" moves the first period on 14 days', (tester) async {
    DemoBillingStore.holdZaid();
    await openAccount(tester, 'demo-parent-rahman');
    await tester.tap(find.text('Pay to start'));
    await tester.pumpAndSettle();
    await scrollTo(tester, find.text('Start after 14 days'));
    await tester.tap(find.text('Start after 14 days'));
    await tester.pumpAndSettle();
    final now = clock.now();
    final p = FirstPeriod.starting(DateTime(now.year, now.month, now.day), delayDays: 14);
    expect(find.textContaining('(${p.days} of ${p.daysInMonth} days)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('B-016, B-018: cancel in two taps, notice, keep my subscription', (tester) async {
    await openAccount(tester, 'demo-parent');
    // The renewal reminder (7 days before) is in Notices.
    await scrollTo(tester, find.textContaining('Renewal on'));
    expect(find.textContaining('Renewal on'), findsOneWidget);

    await scrollTo(tester, find.text('Cancel subscription'), up: true);
    await tester.tap(find.text('Cancel subscription')); // tap 1
    await tester.pumpAndSettle();
    expect(find.textContaining('Classes continue until'), findsOneWidget);
    expect(find.textContaining('No more charges.'), findsOneWidget);
    await tester.tap(find.text('Moving or travelling'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Within 14 days'), findsNothing, reason: 'the Khan family paid 24 days ago');
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Cancel at the end of the month')); // tap 2
    await tester.pumpAndSettle();

    expect(find.textContaining('Ends on'), findsOneWidget);
    expect(find.text('Keep my subscription'), findsOneWidget);
    expect(find.text('Cancel subscription'), findsNothing);
    await scrollTo(tester, find.text('Cancellation confirmed'));
    expect(find.text('Cancellation confirmed'), findsOneWidget);

    // Open the notice: it can be saved as a PDF.
    await tester.tap(find.text('Cancellation confirmed'));
    await tester.pumpAndSettle();
    expect(find.text('Save as PDF'), findsOneWidget);
    expect(find.textContaining('Classes continue until then'), findsOneWidget);
    await tester.tapAt(const Offset(180, 40));
    await tester.pumpAndSettle();

    await scrollTo(tester, find.text('Keep my subscription'), up: true);
    await tester.tap(find.text('Keep my subscription'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Paid · £244.00 a month'), findsOneWidget);
    expect(find.text('Cancel subscription'), findsOneWidget);
  });

  testWidgets('B-021: cancel within 14 days with a refund; the Admin issues it', (tester) async {
    await openAccount(tester, 'demo-parent-rahman');
    await scrollTo(tester, find.text('Cancel subscription'));
    await tester.tap(find.text('Cancel subscription'));
    await tester.pumpAndSettle();
    final q = await DemoBillingRepository().refundQuote();
    expect(q.eligible, isTrue);
    expect(find.text('Within 14 days of paying'), findsOneWidget);
    expect(find.textContaining('get ${q.refundCents == 0 ? '£0.00' : '£${(q.refundCents / 100).toStringAsFixed(2)}'} back'),
        findsOneWidget);
    expect(tester.takeException(), isNull);
    await scrollTo(tester, find.textContaining('Cancel now with a'));
    await tester.tap(find.textContaining('Cancel now with a'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel with refund'));
    await tester.pumpAndSettle();
    expect(find.textContaining('asked for'), findsOneWidget);
    expect(DemoBillingStore.refunds.single.toIssue, isTrue);

    await tester.pumpWidget(const SizedBox());
    await startAs(tester, 'demo-admin');
    await tapProfileItem(tester, 'Settings'); // B-104: Settings is in the profile menu
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('settings-money'))); // B-170: settings in groups
    await tester.pumpAndSettle();
    await scrollTo(tester, find.text('Refunds'));
    await tester.tap(find.text('Refunds'));
    await tester.pumpAndSettle();
    expect(find.text('Fatima Rahman'), findsOneWidget);
    expect(find.text('To issue'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Issue refund'));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('Issue refund')));
    await tester.pumpAndSettle();
    expect(find.text('Refunded'), findsOneWidget);
    expect((await DemoBillingRepository().overview()), isNotNull);
    expect(DemoBillingStore.ended, contains('rahman'));
    // Dashboard revenue is net of the refund.
    final refunded = DemoBillingStore.refunds.single.amountCents;
    final d = await DemoAdminRepository().dashboard();
    expect((d['revenue_this_month'] as Map)['GBP'], 24400 - refunded);
  });

  testWidgets('Coordinator holds a team for a family that has not paid', (tester) async {
    await startAs(tester, 'demo-coordinator');
    await tester.tap(find.text('Allotment'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Not paid yet: team first, then pay'), findsOneWidget);
    await tester.tap(find.text('Zaid Rahman'));
    await tester.pumpAndSettle();
    expect(find.text('Hold'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Hold'));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.widgetWithText(FilledButton, 'Hold'))); // B-175: confirm
    await tester.pumpAndSettle();
    expect(DemoBillingStore.zaid, 'held');
    expect(DemoBillingStore.zaidHeldUntil!.difference(clock.now()).inHours, inInclusiveRange(47, 48));
  });

  test('a notice becomes a PDF', () async {
    final n = BillingNotice(
        id: 'n1', kind: 'renewal', title: 'Renewal on 1 January: £80.00', body: 'Your subscription renews.',
        createdAt: DateTime.utc(2026, 12, 25), amountCents: 8000, currency: 'GBP', appliesOn: DateTime.utc(2027, 1, 1));
    final bytes = await noticePdf(n, withFonts: false);
    expect(String.fromCharCodes(bytes.take(4)), '%PDF');
    expect(noticeFileName(n), startsWith('Rattil-notice-renewal-'));
  });
}
