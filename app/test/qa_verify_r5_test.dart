import 'dart:async';

// QA verify, round 5, R5-0 (docs/team/qa_verify_r5.md). Probes for criteria
// the developers' tests did not cover. Each test states the CORRECT
// behaviour; a failing test is a listed finding.
import 'package:clock/clock.dart' as package_clock;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/core/clock.dart';
import 'package:rattil/core/roles.dart';
import 'package:rattil/core/demo_people.dart';
import 'package:rattil/core/session.dart';
import 'package:rattil/data/classes_repository.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/data/oversight_repository.dart';
import 'package:rattil/features/reader/quran_audio.dart';
import 'package:rattil/shared/pill_nav_bar.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fast_dhikr_test.dart' show Rig, phrases, subhan, times;
import 'shell_helpers.dart' as shell;

void main() {
  package_clock.Clock? saved;
  setUp(() {
    saved = debugClockOverride;
    SharedPreferences.setMockInitialValues({});
    DemoClassChanges.resetForTests();
  });
  tearDown(() => debugSetClock(saved));

  const parent = AppUser(id: 'demo-parent', name: 'Ahmed Khan', role: AppRole.parent, demo: true);
  const learner = AppUser(id: 'demo-learner', name: 'Aisha', role: AppRole.learner, demo: true);
  const teacher = AppUser(id: 'demo-teacher', name: 'Ustadha Amina', role: AppRole.teacher, demo: true);
  const qc = AppUser(id: 'demo-qc', name: 'Sana', role: AppRole.qc, demo: true);

  Future<void> start(WidgetTester tester, AppUser user, {Size size = const Size(360, 780), double scale = 1}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(ProviderScope(
      overrides: [appDatabaseProvider.overrideWithValue(db), initialUserProvider.overrideWithValue(user)],
      child: const RattilApp(),
    ));
    await tester.pumpAndSettle();
    await shell.enterClasses(tester);
  }

  Finder tab(String label) => find.descendant(of: find.byType(NavigationBar), matching: find.text(label));

  // B-284 (R4-13), design #312 and #661: Messages › a learner with no
  // messages › Back keeps the list, for each role with Messages.
  for (final (user, tabName) in [(parent, 'Messages'), (teacher, 'Messages'), (qc, 'Inbox')]) {
    testWidgets('B-284 ${user.role.name}: Messages › Maryam (no messages) › Back keeps the list', (tester) async {
      await start(tester, user);
      await tester.tap(tab(tabName));
      await tester.pumpAndSettle();
      final maryam = find.text('Maryam');
      expect(maryam, findsWidgets, reason: 'Maryam is in the list');
      await tester.tap(maryam.first);
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.textContaining('No element'), findsNothing);
      expect(find.text('Maryam'), findsWidgets, reason: 'the list still shows');
      // And a second time (the thread now exists but is empty).
      await tester.tap(find.text('Maryam').first);
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Maryam'), findsWidgets);
    });
  }

  // B-037 (R4-11), "such a class shows 'Cancelled by the academy · free
  // makeup' on every role's Today": the Learner's and the QC's Today say it
  // (stricter than qa_verify_r4_final_test), on a small phone too.
  final late = DateTime.utc(2026, 12, 22, 16, 8);
  for (final (size, scale) in [(const Size(360, 780), 1.0), (const Size(320, 640), 1.3)]) {
    testWidgets('B-037 the Learner\'s Today says Cancelled by the academy · free makeup (${size.width.toInt()} at ${scale}x)',
        (tester) async {
      debugSetClock(package_clock.Clock.fixed(late));
      await DemoOversightRepository().cancelByAcademy('today-Aisha', 'Late start');
      await start(tester, learner, size: size, scale: scale);
      expect(find.text('Cancelled by the academy · free makeup'), findsOneWidget);
      expect(find.byKey(const ValueKey('learner-off-today-Aisha')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(tab('Timetable'));
      await tester.pumpAndSettle();
      expect(find.text('Cancelled by the academy · free makeup'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('B-037 the QC\'s Today says Cancelled by the academy · free makeup', (tester) async {
    debugSetClock(package_clock.Clock.fixed(late));
    await DemoOversightRepository().cancelByAcademy('today-Aisha', 'Late start');
    await start(tester, qc);
    final label = find.textContaining('Cancelled by the academy · free makeup');
    await tester.scrollUntilVisible(label, 200, scrollable: find.byType(Scrollable).first);
    expect(label, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  // B-398: phone criterion "a slow 'Subhaan ... Allah' with a gap inside is
  // not counted twice". Two bursts (400 ms, a 300 ms gap, 400 ms) and the
  // recogniser writes the phrase once: one count.
  test('B-398 a slow "Subhaan ... Allah" with a gap inside counts once', () async {
    final r = await Rig.words();
    final (levels, ends) = phrases(2, voice: 20, gap: 15);
    r.at(ends.last + 600, () => r.fake.say(subhan, done: true));
    await r.play(levels);
    expect(r.counted, 1, reason: 'the gap inside one phrase split it into two bursts, both confirmed by one match');
  });

  // B-398: talk right after the dhikr ("OK, done") is not counted for it.
  test('B-398 two words of other talk just after 3 SubhanAllah add nothing', () async {
    final r = await Rig.words();
    final (dhikr, ends) = phrases(3, voice: 28, gap: 14);
    r.at(ends.last + 300, () => r.fake.say(times(3), done: true));
    // 0.5 s later, two short words of talk, never written as the phrase.
    final (talk, _) = phrases(2, voice: 15, gap: 10);
    await r.play([...dhikr, ...List.filled(25, 0.5), ...talk]);
    expect(r.counted, 3);
  });

  // B-396: the player bar shows on Listen, Saved and Search while it recites.
  testWidgets('B-396 the player bar shows on Listen, Saved and Search', (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final player = _SilentPlayer();
    await tester.pumpWidget(ProviderScope(
      overrides: [appDatabaseProvider.overrideWithValue(db), ayahAudioPlayerFactoryProvider.overrideWithValue(() => player)],
      child: const RattilApp(),
    ));
    await tester.pumpAndSettle();
    await shell.openReaderSignIn(tester);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Email'), 'reader@rattil.demo');
    await tester.enterText(find.widgetWithText(TextField, 'Password'), demoPassword);
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();
    await shell.enterSpace(tester, 'quran');
    Finder spaceTab(String label) => find.descendant(of: find.byType(PillNavBar), matching: find.text(label));
    await tester.tap(spaceTab('Listen'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('listen-1')));
    await tester.pumpAndSettle();
    for (final t in ['Saved', 'Search', 'Listen']) {
      await tester.tap(spaceTab(t));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('quran-player-bar')), findsOneWidget, reason: t);
    }
    expect(tester.takeException(), isNull);
  });
}

class _SilentPlayer implements AyahAudioPlayer {
  final _done = StreamController<void>.broadcast();
  @override
  Stream<void> get completed => _done.stream;
  @override
  Stream<bool> get playingChanged => const Stream<bool>.empty();
  @override
  Future<void> play(String url) async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> resume() async {}
  @override
  Future<void> stop() async {}
  @override
  Future<void> dispose() async => _done.close();
}
