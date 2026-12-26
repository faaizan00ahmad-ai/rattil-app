// UK payment gate, round 4 (QA-R4-UK-02, B-021): a refund asked for in the
// 14 days that Stripe could not pay can be asked again, for the amount fixed
// the first time, also after the 14 days. Nothing depends on the time of day:
// dates are relative to now.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/core/clock.dart';
import 'package:rattil/core/demo_people.dart';
import 'package:rattil/data/billing_repository.dart';
import 'package:rattil/features/parent/billing_screens.dart';

class _AskAgainRepo extends DemoBillingRepository {
  @override
  Future<RefundQuote> refundQuote() async => RefundQuote(
        eligible: true,
        paidCents: 4000,
        chargeCents: 0,
        refundCents: 4000,
        classesInMonth: 23,
        deadline: clock.now().subtract(const Duration(days: 1)),
        askedAgain: true,
      );
}

void main() {
  late String family;
  setUp(() {
    DemoBillingStore.reset();
    family = DemoWorld.family;
  });
  tearDown(() {
    DemoWorld.family = family;
    DemoBillingStore.reset();
  });

  test('the server quote after a failed refund is read as asked again', () {
    final q = RefundQuote.fromJson({
      'eligible': true,
      'asked_again': true,
      'currency': 'GBP',
      'paid_cents': 4000,
      'charge_cents': 0,
      'refund_cents': 4000,
      'classes_taken': 0,
      'classes_in_month': 23,
      'deadline': clock.now().subtract(const Duration(days: 1)).toUtc().toIso8601String(),
    });
    expect(q.eligible, isTrue);
    expect(q.askedAgain, isTrue);
    expect(q.refundCents, 4000);
    expect(RefundQuote.fromJson({'eligible': true, 'currency': 'GBP', 'paid_cents': 1, 'charge_cents': 0,
      'refund_cents': 1, 'classes_taken': 0, 'classes_in_month': 20,
      'deadline': clock.now().toUtc().toIso8601String()}).askedAgain, isFalse);
  });

  test('demo: after a failed refund the amount first confirmed is offered again', () async {
    DemoWorld.family = 'rahman';
    DemoBillingStore.refunds.add(RefundItem(
        id: 'r1', family: 'Fatima Rahman', status: 'failed', paidCents: 8000, chargeCents: 1200, amountCents: 6800,
        currency: 'GBP', classesTaken: 3, requestedAt: clock.now().subtract(const Duration(days: 2))));
    final q = await DemoBillingRepository().refundQuote();
    expect(q.eligible, isTrue);
    expect(q.askedAgain, isTrue);
    expect(q.refundCents, 6800);
    expect(q.classesTaken, 3);
  });

  testWidgets('the cancel screen offers the refund again at 360 x 780', (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [billingRepositoryProvider.overrideWithValue(_AskAgainRepo())],
      child: MaterialApp(
          home: CancelSubscriptionScreen(
              overview: BillingOverview(currency: 'GBP', status: 'active', periodEnd: clock.now().add(const Duration(days: 20))))),
    ));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.textContaining('Cancel now with a'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Your refund could not be paid'), findsOneWidget);
    expect(find.textContaining('the amount we confirmed then'), findsOneWidget);
    expect(find.textContaining('(until'), findsNothing, reason: 'the 14 days have passed; no date to show');
    expect(find.text('Cancel now with a £40.00 refund'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
