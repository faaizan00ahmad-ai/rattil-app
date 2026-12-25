// QA verify, round 4, UK payment gate (docs/team/qa_verify_r4.md, section
// "UK payment gate (round 4)"). B-020: families in the US and Canada have no
// 14-day cooling-off, so the payment summary must not ask when classes start
// and must let them agree and pay at once. The demo is always a GB family,
// so this uses a plan as the server returns it for a US family
// (cooling_off false). Nothing depends on the time of day.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/data/billing_repository.dart';
import 'package:rattil/features/parent/billing_screens.dart';

class _PlanRepo extends DemoBillingRepository {
  _PlanRepo(this.coolingOff);
  final bool coolingOff;

  @override
  Future<PaymentPlan> plan({bool? expressStart}) async => PaymentPlan(
        currency: coolingOff ? 'GBP' : 'USD',
        lines: const [
          PaymentPlanLine(learner: 'Sara', description: 'Sara: Nazra, 30 min, 5 days a week', monthlyCents: 8000, firstCents: 4000),
        ],
        first: FirstPeriod(from: DateTime.utc(2027, 1, 16), to: DateTime.utc(2027, 1, 31), days: 16, daysInMonth: 31),
        coolingOff: coolingOff,
        expressStart: expressStart ?? false,
      );
}

void main() {
  Future<void> open(WidgetTester tester, bool coolingOff) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [billingRepositoryProvider.overrideWithValue(_PlanRepo(coolingOff))],
      child: const MaterialApp(home: PaymentSummaryScreen()),
    ));
    await tester.pumpAndSettle();
  }

  Finder payButton() => find.ancestor(of: find.textContaining('Agree and pay'), matching: find.byType(FilledButton));

  testWidgets('B-020: a US or CA family sees no start choice and no 14-day terms', (tester) async {
    await open(tester, false);
    expect(find.text('When should classes start?'), findsNothing);
    expect(find.text('Start classes now'), findsNothing);
    expect(find.text('Start after 14 days'), findsNothing);
    expect(find.text('14 days to change your mind'), findsNothing);
    await tester.scrollUntilVisible(find.textContaining('Agree and pay'), 200, scrollable: find.byType(Scrollable).first);
    expect(tester.widget<FilledButton>(payButton()).onPressed, isNotNull, reason: 'no choice to make first');
    expect(tester.takeException(), isNull);
  });

  testWidgets('B-020: a GB or IE family must choose before Agree and pay', (tester) async {
    await open(tester, true);
    expect(find.text('Start classes now'), findsOneWidget);
    expect(find.text('Start after 14 days'), findsOneWidget);
    await tester.scrollUntilVisible(find.textContaining('Agree and pay'), 200, scrollable: find.byType(Scrollable).first);
    expect(tester.widget<FilledButton>(payButton()).onPressed, isNull);
    expect(find.text('14 days to change your mind'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
