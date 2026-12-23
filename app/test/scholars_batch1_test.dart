import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/core/clock.dart';
import 'package:rattil/core/roles.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/data/notifications_repository.dart';
import 'package:rattil/data/scholars_repository.dart';
import 'package:rattil/features/scholars/answer_composer_screen.dart';
import 'shell_helpers.dart';

/// UX batch 1, Scholars: the answer editor with a saved draft and
/// references (B-233), About me apart from the call length (B-234), the
/// missing Meet link flag and notices (B-235), Join at the right time, and
/// female-only questions (B-236). 360 x 780; every time is relative to now.
void main() {
  Future<void> start(WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(ProviderScope(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
      child: const RattilApp(),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text).last);
    await tester.pumpAndSettle();
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }

  Future<void> signInScholar(WidgetTester tester) async {
    await tester.tap(find.text('Staff'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue as Scholar'));
    await tester.pumpAndSettle();
  }

  Future<void> signInReader(WidgetTester tester) async {
    await tester.tap(find.text('Read Quran free'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Email'), 'reader@rattil.demo');
    await tester.enterText(find.widgetWithText(TextField, 'Password'), 'Rattil@123');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();
  }

  Finder navTab(String label) => find.descendant(of: find.byType(NavigationBar), matching: find.text(label));

  final reader = DemoScholarsRepository('demo-reader', 'Hamza', AppRole.reader);
  final scholar = DemoScholarsRepository(DemoScholarStore.scholarId, 'Shaykh Hamza', AppRole.scholar);

  /// A call with Shaykh Hamza for the demo reader, starting [inMinutes] from now.
  String addCall(int inMinutes) {
    final now = clock.now().toUtc();
    final id = DemoScholarStore.nextId('call');
    DemoScholarStore.calls.add((
      ScholarCall(
        id: id,
        scholarId: DemoScholarStore.scholarId,
        scholarName: 'Shaykh Hamza',
        bookerName: 'Hamza',
        startsAt: now.add(Duration(minutes: inMinutes)),
        endsAt: now.add(Duration(minutes: inMinutes + 30)),
        topic: 'Tajweed',
      ),
      'demo-reader',
    ));
    return id;
  }

  group('B-233 answer editor', () {
    testWidgets('the draft is kept after leaving, and the references reach the asker', (tester) async {
      final q = await reader.ask(category: 'quran_tajweed', body: 'How long should I read each day?', adult: true);
      await scholar.claim(q);
      await start(tester);
      await signInScholar(tester);
      await tapText(tester, 'Answer');
      expect(find.text('Your answer'), findsOneWidget);
      expect(find.text('How long should I read each day?'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('answer-body')), 'Fifteen minutes with care is a good start.');
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('Draft saved'), findsOneWidget);
      // Leave and come back: the draft is still there.
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect((await AnswerDrafts.load(q)).body, 'Fifteen minutes with care is a good start.');
      await tapText(tester, 'Answer');
      expect(find.text('Fifteen minutes with care is a good start.'), findsOneWidget);
      expect(find.text('Draft from before'), findsOneWidget);

      await tester.enterText(find.byKey(const ValueKey('answer-references')), 'Sahih al-Bukhari 6464');
      await tapText(tester, 'Preview');
      expect(find.text('What the asker sees'), findsOneWidget);
      expect(find.text('Sahih al-Bukhari 6464'), findsOneWidget);
      await tapText(tester, 'Edit');
      await tapText(tester, 'Send answer');
      expect(find.text('Answer sent. The asker has been told.'), findsOneWidget);
      expect(tester.takeException(), isNull);
      // Sent: the draft is gone and the asker sees the references.
      expect((await AnswerDrafts.load(q)).isEmpty, isTrue);
      final mine = (await reader.questions()).firstWhere((x) => x.id == q);
      expect(mine.answer, 'Fifteen minutes with care is a good start.');
      expect(mine.references, 'Sahih al-Bukhari 6464');
    });

    test('references over 1000 characters are refused', () async {
      final q = await reader.ask(category: 'quran_tajweed', body: 'A question', adult: true);
      await scholar.claim(q);
      expect(() => scholar.answer(q, 'An answer', references: 'x' * 1001), throwsStateError);
    });
  });

  testWidgets('B-234: About me is saved on its own and keeps the call length', (tester) async {
    await start(tester);
    await signInScholar(tester);
    await tester.tap(navTab('Profile'));
    await tester.pumpAndSettle();
    expect(find.text('15-minute calls'), findsNothing);
    // Choose 15-minute calls.
    await tapText(tester, '15 min');
    expect(find.text('Calls are now 15 minutes.'), findsOneWidget);
    expect(DemoScholarStore.scholars.firstWhere((s) => s.id == DemoScholarStore.scholarId).slotMinutes, 15);
    // Edit About me: the call length stays 15.
    await tester.scrollUntilVisible(find.text('About me'), -200, scrollable: find.byType(Scrollable).first);
    await tapText(tester, 'About me');
    await tester.enterText(find.widgetWithText(TextField, 'About me'), 'I teach tajweed and fiqh of worship.');
    await tapText(tester, 'Save');
    expect(find.text('About me saved.'), findsOneWidget);
    final me = DemoScholarStore.scholars.firstWhere((s) => s.id == DemoScholarStore.scholarId);
    expect(me.bio, 'I teach tajweed and fiqh of worship.');
    expect(me.slotMinutes, 15);
    expect(tester.takeException(), isNull);
  });

  group('B-235 and Join timing', () {
    testWidgets('a call with no link is flagged to the scholar; Join opens 10 minutes before', (tester) async {
      addCall(120);
      await start(tester);
      await signInScholar(tester);
      await tester.tap(navTab('Calls'));
      await tester.pumpAndSettle();
      expect(find.text('No Meet link yet'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Add link'), findsOneWidget);
      expect(find.text('Join call'), findsNothing);
      expect(find.textContaining('Join opens at'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('inside the window with no link, the reader is told the scholar is adding it', (tester) async {
      addCall(5);
      await start(tester);
      await signInReader(tester);
      await tester.tap(find.byTooltip('Scholars'));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byType(TabBar), matching: find.text('Calls')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Join opens at'), findsNothing);
      await tapText(tester, 'Join call');
      expect(find.textContaining('Your scholar is adding the link'), findsOneWidget);
    });

    test('the scholar is told 24 hours and 1 hour before, once each; a link stops it', () async {
      final id = addCall(5 * 60);
      final later = addCall(30 * 60); // more than a day away: not yet
      await scholar.calls(clock.now(), clock.now().add(const Duration(days: 3)));
      await scholar.calls(clock.now(), clock.now().add(const Duration(days: 3)));
      Future<int> count() async => (await DemoNotificationsRepository(userId: DemoScholarStore.scholarId, role: AppRole.scholar)
              .recent())
          .where((n) => n.title == 'No Meet link yet')
          .length;
      expect(await count(), 1);
      expect(DemoScholarStore.noLink24h, {id});
      expect(DemoScholarStore.noLink24h.contains(later), isFalse);
      // Now 40 minutes away: the 1-hour notice.
      final i = DemoScholarStore.calls.indexWhere((c) => c.$1.id == id);
      final c = DemoScholarStore.calls[i].$1;
      final now = clock.now().toUtc();
      DemoScholarStore.calls[i] = (
        ScholarCall(id: c.id, scholarId: c.scholarId, scholarName: c.scholarName, bookerName: c.bookerName,
            startsAt: now.add(const Duration(minutes: 40)), endsAt: now.add(const Duration(minutes: 70)), topic: c.topic),
        'demo-reader',
      );
      await scholar.calls(clock.now(), clock.now().add(const Duration(days: 3)));
      await scholar.calls(clock.now(), clock.now().add(const Duration(days: 3)));
      expect(await count(), 2);
      // The other call has a link, then comes within a day: not flagged.
      await scholar.setCallLink(later, 'https://meet.google.com/abc-defg-hij');
      final j = DemoScholarStore.calls.indexWhere((c) => c.$1.id == later);
      final l = DemoScholarStore.calls[j].$1;
      DemoScholarStore.calls[j] = (
        ScholarCall(id: l.id, scholarId: l.scholarId, scholarName: l.scholarName, bookerName: l.bookerName,
            startsAt: now.add(const Duration(hours: 3)), endsAt: now.add(const Duration(hours: 3, minutes: 30)), topic: l.topic),
        'demo-reader',
      );
      await scholar.calls(clock.now(), clock.now().add(const Duration(days: 3)));
      expect(DemoScholarStore.noLink24h.contains(later), isFalse);
      expect(await count(), 2);
    });
  });

  group('B-236 female-only questions', () {
    testWidgets('a male scholar sees "Waiting for a female scholar", not Take', (tester) async {
      await reader.ask(category: 'other', body: 'A question for a sister', preferFemale: true, adult: true);
      await start(tester);
      await signInScholar(tester);
      expect(find.text('A question for a sister'), findsOneWidget);
      expect(find.text('Waiting for a female scholar'), findsOneWidget);
      expect(find.text('Take this question'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    test('with no female scholar, the Admin is told', () async {
      await reader.ask(category: 'other', body: 'For a sister', preferFemale: true, adult: true);
      final admin = await DemoNotificationsRepository(userId: 'demo-admin', role: AppRole.admin).recent();
      expect(admin.where((n) => n.title == 'No female scholar for a question'), hasLength(1));
      await reader.ask(category: 'other', body: 'Anyone may answer', adult: true);
      final again = await DemoNotificationsRepository(userId: 'demo-admin', role: AppRole.admin).recent();
      expect(again.where((n) => n.title == 'No female scholar for a question'), hasLength(1));
    });
  });
}
