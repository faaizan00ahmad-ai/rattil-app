import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/core/clock.dart';
import 'package:rattil/core/demo_people.dart';
import 'package:rattil/core/session.dart';
import 'package:rattil/data/account_repository.dart';
import 'package:rattil/data/billing_repository.dart';
import 'package:rattil/data/class_link_repository.dart';
import 'package:rattil/data/consents_repository.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/features/parent/consents_card.dart';
import 'shell_helpers.dart';

/// QA verify round 3 fixes in the app (docs/team/qa_verify_r3.md), at
/// 360 x 780: one Meet room whatever the spelling (QA-R3-01), one refund per
/// payment (QA-R3-02), Try again for a refund that did not finish (QA-R3-03),
/// agreements kept as records (QA-R3-08, -12) and every notice can be opened
/// (QA-R3-11). Nothing depends on the time of day.
void main() {
  setUp(() {
    DemoBillingStore.reset();
    DemoClassLinkRepository.resetForTests();
  });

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

  Future<void> scrollTo(WidgetTester tester, Finder target) async {
    if (target.evaluate().isEmpty) {
      await tester.scrollUntilVisible(target, 200, scrollable: find.byType(Scrollable).first);
    }
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
  }

  group('QA-R3-01 a Meet room is its code', () {
    test('stored as the room: lower case, no query', () {
      expect(cleanMeetLink('meet.google.com/ABC-DEFG-HIJ?authuser=1'), 'https://meet.google.com/abc-defg-hij');
      expect(cleanMeetLink('http://meet.google.com/abc-defg-hij'), 'https://meet.google.com/abc-defg-hij');
      expect(cleanMeetLink('https://example.com/abc'), isNull);
      expect(cleanMeetLink('  '), isNull);
    });

    test('another family cannot use the room with a query string or capitals', () async {
      final sana = DemoClassLinkRepository('qc');
      expect(await sana.setLink('today-Aisha', 'https://meet.google.com/khan-room-two'),
          'https://meet.google.com/khan-room-two');
      for (final spelling in ['https://meet.google.com/khan-room-two?pli=1', 'meet.google.com/KHAN-ROOM-TWO']) {
        expect(() => DemoClassLinkRepository('qc').setLink('today-Ibrahim', spelling),
            throwsA(isA<StateError>().having((e) => e.message, 'message', meetRoomOtherFamily)));
      }
      // The same family may use it in any spelling.
      expect(await sana.setLink('today-Yusuf', 'meet.google.com/KHAN-ROOM-TWO?pli=1'),
          'https://meet.google.com/khan-room-two');
    });
  });

  group('QA-R3-08, -12 agreements are records', () {
    test('the payment agreement and the start choice cannot be withdrawn', () {
      expect(ConsentKind.canWithdraw(ConsentKind.contractSummary), isFalse);
      expect(ConsentKind.canWithdraw(ConsentKind.expressStart), isFalse);
      expect(ConsentKind.canWithdraw(ConsentKind.recording), isTrue);
      expect(ConsentKind.canWithdraw(ConsentKind.dataProcessing), isTrue);
    });

    test('a replaced agreement reads "replaced", not "withdrawn"', () {
      final at = DateTime.utc(2027, 1, 10, 12);
      final c = Consent(
          id: 'c1', learner: 'Aisha', kind: ConsentKind.contractSummary, policyVersion: '2026-12-01',
          givenAt: DateTime.utc(2026, 12, 20, 12), withdrawnAt: at);
      expect(consentLine(c), contains('replaced'));
      expect(consentLine(c), isNot(contains('withdrawn')));
    });
  });

  group('QA-R3-02 one refund per payment (demo)', () {
    test('after a refund is asked for or made, no second one', () async {
      DemoWorld.family = 'rahman'; // paid 10 days ago: inside the 14 days
      addTearDown(() => DemoWorld.family = 'khan');
      final repo = DemoBillingRepository();
      expect((await repo.refundQuote()).eligible, isTrue);
      await repo.cancelWithRefund();
      expect((await repo.refundQuote()).eligible, isFalse);
      expect(repo.cancelWithRefund, throwsA(isA<StateError>()));
      await repo.issueRefund(DemoBillingStore.refunds.single.id);
      expect((await repo.refundQuote()).eligible, isFalse);
      expect(
          repo.cancelWithRefund,
          throwsA(isA<StateError>()
              .having((e) => e.message, 'message', 'You have already had a refund for this payment')));
    });
  });

  testWidgets('QA-R3-03 a refund that did not finish shows Try again', (tester) async {
    DemoBillingStore.refunds.add(RefundItem(
        id: 'demo-refund-retry', family: 'Fatima Rahman', status: 'pending', paidCents: 8000, chargeCents: 1200,
        amountCents: 6800, currency: 'GBP', classesTaken: 3, requestedAt: clock.now(), refundSent: true));
    await startAs(tester, 'demo-admin');
    await tapProfileItem(tester, 'Settings'); // B-104: Settings is in the profile menu
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('settings-money'))); // B-170: settings in groups
    await tester.pumpAndSettle();
    await scrollTo(tester, find.text('Refunds'));
    await tester.tap(find.text('Refunds'));
    await tester.pumpAndSettle();
    expect(find.text('Not finished'), findsOneWidget);
    expect(find.textContaining('ending the subscription did not finish'), findsOneWidget);
    // The refund rule is behind the page's i button.
    await tester.tap(find.byTooltip('About How refunds are worked out'));
    await tester.pumpAndSettle();
    expect(find.textContaining('fixed when the family confirms'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tapAt(const Offset(10, 10)); // close the sheet
    await tester.pumpAndSettle();
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Refunded'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
  });

  test('QA-R3-11 Copy my data includes the notices', () async {
    DemoBillingStore.addNotice('khan', 'price_change', 'Price change from 1 March 2027', 'Body');
    final json = jsonDecode(await DemoAccountRepository().exportMyData()) as Map<String, dynamic>;
    expect((json['notices'] as List).map((n) => (n as Map)['title']), contains('Price change from 1 March 2027'));
  });

  testWidgets('QA-R3-11 every notice can be opened, a page at a time', (tester) async {
    // 30 notices besides the renewal reminder.
    for (var i = 1; i <= 30; i++) {
      DemoBillingStore.addNotice('khan', 'price_change', 'Notice number $i', 'Body $i');
    }
    await startAs(tester, 'demo-parent');
    await tester.tap(find.text('Account'));
    await tester.pumpAndSettle();
    await scrollTo(tester, find.text('See all notices'));
    expect(find.text('Notice number 30'), findsOneWidget, reason: 'newest on the card');
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('See all notices'));
    await tester.pumpAndSettle();
    expect(find.text('All notices'), findsOneWidget);

    // The first page, then the older ones.
    await scrollTo(tester, find.text('Show older notices'));
    expect(find.text('Notice number 11'), findsOneWidget);
    expect(find.text('Notice number 10'), findsNothing);
    await tester.tap(find.text('Show older notices'));
    await tester.pumpAndSettle();
    await scrollTo(tester, find.textContaining('Renewal on'));
    expect(find.text('Notice number 1'), findsOneWidget);
    expect(find.text('Show older notices'), findsNothing);
    expect(tester.takeException(), isNull);

    // The oldest can be opened and saved.
    await tester.tap(find.textContaining('Renewal on'));
    await tester.pumpAndSettle();
    expect(find.text('Save as PDF'), findsOneWidget);
  });
}
