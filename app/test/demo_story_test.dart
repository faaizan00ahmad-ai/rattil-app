import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rattil/data/sample_data.dart';
import 'package:rattil/core/formats.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/core/clock.dart';
import 'package:rattil/core/demo_people.dart';
import 'package:rattil/core/roles.dart';
import 'package:rattil/core/session.dart';
import 'package:rattil/data/billing_repository.dart';
import 'package:rattil/data/consents_repository.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/data/notifications_repository.dart';
import 'package:rattil/data/qc_repository.dart';
import 'shell_helpers.dart';

/// Demo data tells one story (B-241, B-242, B-154 demo part): a new family
/// lands in its own empty world, each role gets only its own sample notices,
/// and weekly and assessment reports have sample data. At 360 x 780; nothing
/// depends on the time of day.
void main() {
  setUp(DemoBillingStore.reset);
  tearDown(() => DemoWorld.useId(null));

  Future<ProviderContainer> startAs(WidgetTester tester, AppUser user) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(ProviderScope(
      overrides: [appDatabaseProvider.overrideWithValue(db), initialUserProvider.overrideWithValue(user)],
      child: const RattilApp(),
    ));
    await tester.pumpAndSettle();
    await enterClasses(tester);
    return ProviderScope.containerOf(tester.element(find.byType(Scaffold).first));
  }

  testWidgets('B-241 a new family sees its own "waiting for a team", not the Khan family', (tester) async {
    // As after demo sign-up and onboarding with one learner, Hana.
    DemoConsentStore.giveAtSignUp(demoNewParentId, ['Hana']);
    await startAs(tester, const AppUser(id: demoNewParentId, name: 'Sara Ali', role: AppRole.parent, demo: true));
    expect(DemoWorld.isNewFamily, isTrue);

    expect(find.text('Waiting for a team'), findsOneWidget);
    expect(find.textContaining('for Hana'), findsOneWidget);
    for (final khan in ['Aisha', 'Yusuf', 'Maryam']) {
      expect(find.textContaining(khan), findsNothing, reason: khan);
    }
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Account'));
    await tester.pumpAndSettle();
    expect(find.text('Nothing to pay yet. We will tell you when your team is ready.'), findsOneWidget);
    expect(find.text('Hana'), findsOneWidget);
    expect(find.textContaining('Waiting for a team. We will tell you'), findsOneWidget);
    for (final khan in ['Aisha', 'Yusuf', 'Maryam', '£244.00']) {
      expect(find.textContaining(khan), findsNothing, reason: khan);
    }
    expect(tester.takeException(), isNull);

    // The bell: a welcome, no class or payment notices.
    final notices = await DemoNotificationsRepository(userId: demoNewParentId, role: AppRole.parent).recent();
    expect(notices.map((n) => n.title), ['Thank you for signing up']);
  });

  test('B-241 demo sign-up is a new family, not Ahmed Khan', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.read(sessionProvider.notifier).signUpDemo('Sara Ali');
    expect(container.read(sessionProvider)!.id, demoNewParentId);
    expect(DemoWorld.family, 'new');
    expect(DemoWorld.team, 'none');
  });

  group('B-154 each role gets only its own sample notices', () {
    Future<List<String>> titles(String personId) async {
      final p = demoPersonById(personId)!;
      DemoWorld.useId(p.id);
      return [for (final n in await DemoNotificationsRepository(userId: p.id, role: p.role).recent()) n.title];
    }

    test('only families see payments', () async {
      expect(await titles('demo-parent'), contains('Payment received'));
      for (final id in ['demo-teacher', 'demo-qc', 'demo-coordinator', 'demo-admin', 'demo-learner']) {
        expect(await titles(id), isNot(contains('Payment received')), reason: id);
      }
    });

    test('a Teacher gets class and remarks notices', () async {
      final t = await titles('demo-teacher');
      expect(t.any((x) => x.startsWith('Class at')), isTrue);
      expect(t, contains('Remarks to write'));
    });

    test('a learner gets only their own class', () async {
      DemoWorld.useId('demo-learner');
      final items = await DemoNotificationsRepository(userId: 'demo-learner', role: AppRole.learner).recent();
      // B-154: the time is the one on the learner's Today.
      final aisha = SampleData.todayClasses().firstWhere((c) => c.studentName == 'Aisha');
      expect(items.first.body, 'Your class starts at ${localTime(aisha.startsAt)}.');
      for (final other in ['Yusuf', 'Maryam']) {
        expect(items.any((n) => n.title.contains(other) || n.body.contains(other)), isFalse, reason: other);
      }
    });

    test('the Coordinator gets no family notices', () async {
      final t = await titles('demo-coordinator');
      expect(t.any((x) => x.startsWith('Daily report') || x == 'Payment received'), isFalse);
    });
  });

  group('B-242 sample weekly and assessment reports', () {
    test('the Khan family has a sent weekly report per child and placement results', () async {
      DemoWorld.useId('demo-parent');
      final repo = DemoQcRepository();
      final weekly = await repo.weeklyReports();
      expect({for (final w in weekly) w.studentName}, {'Aisha', 'Yusuf'});
      expect(weekly.every((w) => w.isSent && w.summary != null && w.weekStart.weekday == DateTime.monday), isTrue);
      final assessments = await repo.assessments();
      expect({for (final a in assessments) a.studentName}, {'Aisha', 'Yusuf'});
      expect(assessments.firstWhere((a) => a.studentName == 'Aisha').course, 'noorani_qaida');
      expect(assessments.firstWhere((a) => a.studentName == 'Yusuf').course, 'nazra');
    });

    test('the Rahman family sees only Ibrahim\'s', () async {
      DemoWorld.useId('demo-parent-rahman');
      final repo = DemoQcRepository();
      expect({for (final w in await repo.weeklyReports()) w.studentName}, {'Ibrahim'});
      expect({for (final a in await repo.assessments()) a.studentName}, {'Ibrahim'});
    });

    test('last week is left for the QC to write', () async {
      DemoWorld.useId('demo-qc');
      final repo = DemoQcRepository();
      await repo.weeklyReports();
      final lastWeek = mondayOf(clock.now().toUtc()).subtract(const Duration(days: 7));
      expect((await repo.weekly('demo-Aisha', 'Aisha', lastWeek)).isSent, isFalse);
    });
  });
}
