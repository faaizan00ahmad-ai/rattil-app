import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/core/clock.dart';
import 'package:rattil/core/demo_people.dart';
import 'package:rattil/core/roles.dart';
import 'package:rattil/core/session.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/data/notifications_repository.dart';
import 'package:rattil/data/safeguarding_repository.dart';
import 'package:rattil/data/scholars_repository.dart';
import 'package:rattil/features/safeguarding/safeguarding_screens.dart';
import 'package:rattil/shared/chat_screens.dart';

import 'shell_helpers.dart';

/// B-026: report a safeguarding concern to a named lead, at 360 x 780.
/// Nothing depends on the time of day (forms are opened directly).
void main() {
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
  }

  Future<void> sendConcern(WidgetTester tester, String what) async {
    await tester.enterText(find.byKey(const Key('concern-what')), what);
    await tester.enterText(find.byKey(const Key('concern-when')), 'Today');
    final send = find.textContaining('Send');
    await tester.ensureVisible(send.last);
    await tester.tap(send.last);
    await tester.pumpAndSettle();
  }

  testWidgets('a QC reports from a class card; only the named lead (demo Admin) reads it', (tester) async {
    await startAs(tester, 'demo-qc');
    final button = find.byTooltip('Report a concern');
    // The class cards sit below Up next; they are built once scrolled to.
    for (var i = 0; i < 15 && button.evaluate().isEmpty; i++) {
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -200));
      await tester.pumpAndSettle();
    }
    expect(button, findsWidgets, reason: 'every class card has the button');
    // To the middle, clear of the floating bar.
    await Scrollable.ensureVisible(tester.element(button.first), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(button.first);
    await tester.pumpAndSettle();
    expect(find.text('Report a concern'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'the form fits 360 x 780');
    await sendConcern(tester, 'She said someone at home shouts at her.');
    expect(find.text(concernSentMessage), findsOneWidget);
    expect(find.text('Report a concern'), findsNothing, reason: 'the form closes; it cannot be opened again');

    // The reporter (not the lead) reads none.
    expect(await DemoSafeguardingRepository(userId: 'demo-qc', role: 'qc').concerns(), isEmpty);
    // The lead is told without a learner's name.
    final sent = await DemoNotificationsRepository(userId: 'demo-admin', classNotices: false).recent();
    expect(sent.where((n) => n.title == concernNoticeTitle), hasLength(1));
    expect(sent.any((n) => n.title.contains('Aisha') || n.body.contains('Aisha')), isFalse);
  });

  testWidgets('the lead sees the bar and the list, with a scholar call concern in it', (tester) async {
    final reader = DemoScholarsRepository('demo-reader', 'Hamza', AppRole.reader);
    final now = clock.now().toUtc();
    final slots = await reader.openSlots(DemoScholarStore.scholarId, now, now.add(const Duration(days: 3)));
    final call = await reader.book(CallRequest(scholarId: DemoScholarStore.scholarId, startsAt: slots.first.startsAt, adult: true));
    await reader.reportConcern(call, 'The caller sounded frightened.');
    await DemoSafeguardingRepository(userId: 'demo-teacher', userName: 'Ustadha Amina', role: 'teacher')
        .report(what: 'Bruise on her arm', learnerName: 'Maryam', source: 'teacher_class');

    await startAs(tester, 'demo-admin');
    expect(find.textContaining('Safeguarding lead · 2 concerns'), findsOneWidget);
    expect(find.text('Name a safeguarding lead'), findsNothing, reason: 'the demo Admin is the named lead');
    await tester.tap(find.textContaining('Safeguarding lead · 2 concerns'));
    await tester.pumpAndSettle();
    expect(find.text('Safeguarding concerns'), findsOneWidget);
    expect(find.text('The caller sounded frightened.'), findsOneWidget);
    expect(find.textContaining('Scholar call'), findsWidgets);
    expect(find.text('Learner: Maryam'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('with no lead named the Admin is told to name one; the dashboard says so', (tester) async {
    DemoSafeguardingStore.leadId = null;
    await DemoSafeguardingRepository(userId: 'demo-parent', role: 'parent').report(what: 'Worried about a message');
    expect(DemoSafeguardingStore.concerns, hasLength(1), reason: 'stored even with no lead');
    await startAs(tester, 'demo-admin');
    expect(find.text('Name a safeguarding lead'), findsOneWidget);
    expect(find.textContaining('Safeguarding lead ·'), findsNothing);
    final sent = await DemoNotificationsRepository(userId: 'demo-admin', classNotices: false).recent();
    expect(sent.any((n) => n.title == noLeadNoticeTitle), isTrue);
  });

  testWidgets('a learner can tell someone they trust', (tester) async {
    await startAs(tester, 'demo-learner');
    await enterClasses(tester);
    final tile = find.text('Tell someone you trust');
    await tester.scrollUntilVisible(tile, 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(find.text('What happened?'), findsOneWidget);
    await sendConcern(tester, 'Someone online asked for my photo.');
    expect(find.text(concernSentMessage), findsOneWidget);
    expect(DemoSafeguardingStore.concerns.single.source, 'learner');
  });

  testWidgets('the chat menu has Report a concern', (tester) async {
    phone(tester);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final p = demoPersonById('demo-parent')!;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        initialUserProvider.overrideWithValue(AppUser(id: p.id, name: p.name, role: p.role, demo: true)),
      ],
      child: const MaterialApp(home: ChatScreen(threadId: 'demo-thread-aisha', title: 'Aisha')),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Report a concern'));
    await tester.pumpAndSettle();
    expect(find.byType(ReportConcernScreen), findsOneWidget);
    await sendConcern(tester, 'A message worried me.');
    expect(DemoSafeguardingStore.concerns.single.source, 'chat');
  });

  testWidgets('the Admin names a lead and deputy in Settings', (tester) async {
    DemoSafeguardingStore.leadId = null;
    phone(tester);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final p = demoPersonById('demo-admin')!;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        initialUserProvider.overrideWithValue(AppUser(id: p.id, name: p.name, role: p.role, demo: true)),
      ],
      child: const MaterialApp(home: Scaffold(body: SafeguardingSettingsCard())),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('Not named yet'), findsOneWidget);
    await tester.tap(find.text('Safeguarding lead'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String?>).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nadia').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(DemoSafeguardingStore.leadId, 'demo-coordinator');
    expect(find.textContaining('Lead: Nadia'), findsOneWidget);
  });
}
