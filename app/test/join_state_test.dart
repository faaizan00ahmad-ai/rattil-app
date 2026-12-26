// R5-6 (B-302, B-129): one Join rule for the Parent's and Learner's Home and
// Today. The clock is fixed and every class is built relative to it, so
// nothing depends on the time of day.
import 'dart:async';

import 'package:clock/clock.dart' as package_clock;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/core/clock.dart';
import 'package:rattil/core/formats.dart';
import 'package:rattil/core/live_data.dart';
import 'package:rattil/core/roles.dart';
import 'package:rattil/core/session.dart';
import 'package:rattil/core/theme.dart';
import 'package:rattil/data/account_repository.dart';
import 'package:rattil/data/class_item.dart';
import 'package:rattil/data/class_link_repository.dart';
import 'package:rattil/data/companion/hadith_library.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/data/classes_repository.dart';
import 'package:rattil/data/teacher_repository.dart';
import 'package:rattil/data/video_repository.dart';
import 'package:rattil/features/learner/learner_tabs.dart' as learner;
import 'package:rattil/shared/join_class.dart';
import 'package:rattil/shared/join_state.dart';
import 'package:rattil/shared/next_class_card.dart';
import 'package:rattil/shared/today_classes_list.dart';

import 'shell_helpers.dart';

/// Links the test controls: a class is started once its id is in [started].
class _Links extends Fake implements ClassLinkRepository {
  final started = <String>{};

  @override
  Future<ClassLink> info(String sessionId) async => started.contains(sessionId)
      ? ClassLink(provider: googleMeet, role: 'family', meetUrl: 'https://meet.google.com/abc-defg-hij', canJoin: true)
      : const ClassLink(provider: googleMeet, role: 'family');
}

void main() {
  // Midday local time on a fixed day: classes around it stay on that day.
  final now = DateTime(2026, 12, 22, 12);
  package_clock.Clock? saved;
  setUp(() {
    saved = debugClockOverride;
    debugSetClock(package_clock.Clock.fixed(now));
  });
  tearDown(() => debugSetClock(saved));

  ClassItem cls(String name, int minutesFromNow, {String id = '', int length = 30}) {
    final start = now.add(Duration(minutes: minutesFromNow)).toUtc();
    return ClassItem(
      id: id.isEmpty ? 'c-$name' : id,
      studentId: 's-$name',
      studentName: name,
      course: 'Noorani Qaida',
      startsAt: start,
      endsAt: start.add(Duration(minutes: length)),
      status: 'scheduled',
    );
  }

  const meet = ClassLink(provider: googleMeet, role: 'family');
  const meetStarted = ClassLink(provider: googleMeet, role: 'family', meetUrl: 'https://meet.google.com/abc-defg-hij', canJoin: true);
  const inAppOpen = ClassLink(provider: inAppVideo, role: 'family', canJoin: true);

  group('joinStateFor', () {
    test('30 minutes before: later, tonal, and tapping says when Join opens', () {
      final s = joinStateFor(cls('Maryam Khan', 30), meet, now);
      expect(s.kind, JoinKind.later);
      expect(s.status, 'Starts in 30 min');
      expect(s.buttonLabel, 'Join class');
      expect(s.tapMessage, 'Maryam\'s class starts at ${localTime(now.add(const Duration(minutes: 30)))}. Join opens 10 minutes before.');
      final own = joinStateFor(cls('Maryam Khan', 30), meet, now, own: true);
      expect(own.tapMessage, startsWith('Your class starts at '));
    });

    test('over an hour before: "Starts at …"', () {
      final s = joinStateFor(cls('Maryam', 130), meet, now);
      expect(s.status, 'Starts at ${localTime(now.add(const Duration(minutes: 130)))}');
    });

    test('8 minutes before or 2 minutes after, not started: waiting for the QC', () {
      for (final m in [8, -2]) {
        final s = joinStateFor(cls('Aisha', m), meet, now);
        expect(s.kind, JoinKind.waitingForQc, reason: '$m');
        expect(s.status, 'Waiting for the QC to start');
        expect(s.buttonLabel, 'Waiting for the QC');
        expect(s.hint, 'Opens when the QC starts the class.');
        expect(s.color, RattilColors.ink, reason: 'charcoal, never the warn colour');
      }
    });

    test('started: live', () {
      final s = joinStateFor(cls('Aisha', -2), meetStarted, now);
      expect(s.kind, JoinKind.live);
      expect(s.status, 'Live now');
      expect(s.buttonLabel, 'Join class');
      expect(s.color, RattilColors.good);
    });

    test('in-app room open 5 minutes before: live, "Class room open"', () {
      final s = joinStateFor(cls('Aisha', 5), inAppOpen, now);
      expect(s.kind, JoinKind.live);
      expect(s.status, 'Class room open');
    });

    test('ended: finished', () {
      final s = joinStateFor(cls('Aisha', -40), meetStarted, now);
      expect(s.kind, JoinKind.finished);
      expect(s.status, 'Finished');
    });

    test('the learner\'s line is in the second person', () {
      final c = cls('Aisha', -2);
      expect(learner.nextClassStatus(c, meet, now, isToday: true), 'Waiting for your QC to start the class.');
      expect(learner.nextClassStatus(c, meetStarted, now, isToday: true), 'Your class has started. Join now!');
      expect(learner.nextClassStatus(cls('Aisha', 25), meet, now, isToday: true), 'Starts in 25 min. Join opens 10 minutes before.');
      expect(learner.nextClassStatus(cls('Aisha', 25), null, now, isToday: false), 'Your next class');
    });
  });

  group('Home and Today', () {
    late _Links links;
    late StreamController<int> tick;
    setUp(() {
      links = _Links();
      tick = StreamController<int>.broadcast();
    });
    tearDown(() => tick.close());

    Future<void> pumpBoth(WidgetTester tester, List<ClassItem> items,
        {Size size = const Size(360, 780), double scale = 1.0, List<Override> extra = const []}) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          initialUserProvider.overrideWithValue(const AppUser(id: 'demo-parent', name: 'Ahmed Khan', role: AppRole.parent, demo: true)),
          todayClassesProvider.overrideWith((ref) async => items),
          upcomingClassesProvider.overrideWith((ref) async => items),
          myLearnersProvider.overrideWith((ref) async => const <MyLearner>[]),
          classLinkRepositoryProvider.overrideWithValue(links),
          liveTickProvider.overrideWith((ref, table) => tick.stream),
          ...extra,
        ],
        child: MaterialApp(
          builder: (context, child) =>
              MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
          home: Scaffold(
            body: Column(children: [
              NextClassCard(onClasses: () {}),
              const Expanded(child: TodayClassesList(actionLabel: 'Join class', onAction: joinClass)),
            ]),
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    String textIn(WidgetTester tester, Key key) =>
        find.descendant(of: find.byKey(key), matching: find.byType(Text)).evaluate().map((e) => (e.widget as Text).data).join();

    bool enabled(WidgetTester tester, Key key) => tester.widget<ButtonStyleButton>(find.byKey(key)).onPressed != null;

    testWidgets('Home and Today agree: 2 minutes after the start, not started', (tester) async {
      final c = cls('Aisha Khan', -2);
      await pumpBoth(tester, [c]);
      const homeJoin = ValueKey('next-class-join'), homeHint = ValueKey('next-class-hint');
      final todayJoin = ValueKey('today-join-${c.id}'), todayHint = ValueKey('today-hint-${c.id}');
      expect(textIn(tester, homeJoin), 'Waiting for the QC');
      expect(textIn(tester, todayJoin), textIn(tester, homeJoin));
      expect(enabled(tester, homeJoin), isFalse);
      expect(enabled(tester, todayJoin), isFalse);
      expect(tester.widget<Text>(find.byKey(homeHint)).data, 'Opens when the QC starts the class.');
      expect(tester.widget<Text>(find.byKey(todayHint)).data, tester.widget<Text>(find.byKey(homeHint)).data);
      expect(tester.widget<Text>(find.byKey(const ValueKey('next-class-when'))).data,
          'Waiting for the QC · from ${localTime(c.startsAt)}');
      expect(find.text('Waiting for the QC to start'), findsOneWidget);
      expect(find.text('Now · until ${localTime(c.endsAt)}'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('it turns black by itself when the QC starts the class', (tester) async {
      final c = cls('Aisha', -2);
      await pumpBoth(tester, [c]);
      expect(enabled(tester, const ValueKey('next-class-join')), isFalse);
      links.started.add(c.id);
      tick.add(1);
      await tester.pumpAndSettle();
      for (final key in [const ValueKey('next-class-join'), ValueKey('today-join-${c.id}')]) {
        expect(textIn(tester, key), 'Join class');
        expect(enabled(tester, key), isTrue);
        expect(find.descendant(of: find.byKey(key), matching: find.byIcon(Icons.videocam)), findsOneWidget, reason: 'the black Join');
      }
      expect(tester.widget<Text>(find.byKey(const ValueKey('next-class-when'))).data, 'Live now · until ${localTime(c.endsAt)}');
      expect(find.text('Live now'), findsOneWidget);
      expect(find.text('Opens when the QC starts the class.'), findsNothing);
    });

    testWidgets('only the next class is black', (tester) async {
      final a = cls('Aisha', -5), y = cls('Yusuf', -2);
      links.started.addAll([a.id, y.id]);
      await pumpBoth(tester, [a, y]);
      final first = ValueKey('today-join-${a.id}'), second = ValueKey('today-join-${y.id}');
      expect(enabled(tester, first), isTrue);
      expect(enabled(tester, second), isTrue);
      expect(find.descendant(of: find.byKey(first), matching: find.byIcon(Icons.videocam)), findsOneWidget);
      expect(find.descendant(of: find.byKey(second), matching: find.byIcon(Icons.videocam)), findsNothing);
      Color? fill(Key k) => tester.widget<Material>(find.descendant(of: find.byKey(k), matching: find.byType(Material)).first).color;
      expect(fill(second), isNot(fill(first)), reason: 'the second class is tonal');
    });

    testWidgets('a later class: tapping Join says when it opens', (tester) async {
      final m = cls('Maryam Khan', 40);
      await pumpBoth(tester, [m]);
      expect(find.text('Starts in 40 min'), findsOneWidget);
      await tester.tap(find.byKey(ValueKey('today-join-${m.id}')));
      await tester.pump();
      final msg = 'Maryam\'s class starts at ${localTime(m.startsAt)}. Join opens 10 minutes before.';
      expect(find.text(msg), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      await tester.pumpAndSettle(const Duration(seconds: 5));
      await tester.tap(find.byKey(const ValueKey('next-class-join')));
      await tester.pump();
      expect(find.text(msg), findsOneWidget);
    });

    for (final (size, scale) in [(const Size(360, 780), 1.0), (const Size(320, 640), 1.3)]) {
      testWidgets('fits ${size.width.toInt()} x ${size.height.toInt()} at ${scale}x', (tester) async {
        final a = cls('Aisha Khan', -2), y = cls('Yusuf Khan', 5), m = cls('Maryam Khan', 60);
        await pumpBoth(tester, [a, y, m], size: size, scale: scale);
        expect(tester.takeException(), isNull);
        // "Waiting for the QC" never wraps: one line, scaled down if needed.
        final label = find.descendant(of: find.byKey(const ValueKey('next-class-join')), matching: find.text('Waiting for the QC'));
        expect(tester.widget<Text>(label).maxLines, 1);
        expect(find.ancestor(of: label, matching: find.byType(FittedBox)), findsOneWidget);
      });
    }
  });

  group('the learner', () {
    const aisha = AppUser(id: 'demo-learner', name: 'Aisha Khan', role: AppRole.learner, demo: true);

    testWidgets('second person on the card, and the waiting dialog', (tester) async {
      final c = cls('Aisha', -2);
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          initialUserProvider.overrideWithValue(aisha),
          classLinkRepositoryProvider.overrideWithValue(_Links()),
          checkInsProvider.overrideWith((ref, id) async => const <CheckIn>[]),
          liveTickProvider.overrideWith((ref, table) => const Stream<int>.empty()),
        ],
        child: MaterialApp(home: Scaffold(body: learner.NextClassCard(item: c, isToday: true))),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Waiting for your QC to start the class.'), findsOneWidget);
      expect(find.text('Waiting for the QC'), findsOneWidget);
      expect(find.text('Opens when the QC starts the class.'), findsOneWidget);
      expect(tester.widget<ButtonStyleButton>(find.byKey(const ValueKey('learner-next-join'))).onPressed, isNull);
      expect(tester.takeException(), isNull);

      // Reached another way (the Timetable sheet): the dialog says why.
      unawaited(joinClass(tester.element(find.byType(Scaffold)), c));
      await tester.pumpAndSettle();
      expect(find.text('Not started yet'), findsOneWidget);
      expect(find.text('Your class starts soon. The Join class button works as soon as your QC opens the class.'), findsOneWidget);
      expect(find.text('Check again'), findsNothing);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
    });

    testWidgets('the parent\'s waiting dialog names the child', (tester) async {
      final c = cls('Aisha Khan', -2);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          initialUserProvider.overrideWithValue(const AppUser(id: 'demo-parent', name: 'Ahmed Khan', role: AppRole.parent, demo: true)),
          classLinkRepositoryProvider.overrideWithValue(_Links()),
        ],
        child: const MaterialApp(home: Scaffold(body: SizedBox())),
      ));
      unawaited(joinClass(tester.element(find.byType(Scaffold)), c));
      await tester.pumpAndSettle();
      expect(find.text('Not started yet'), findsOneWidget);
      expect(find.text('Aisha\'s class starts soon. The Join class button works as soon as the QC opens the class.'), findsOneWidget);
      expect(find.text('Check again'), findsNothing);
    });
  });

  group('the demo app fits', () {
    for (final (entry, role) in [('I am a Parent', 'Parent'), ('I am a Learner', 'Learner')]) {
      for (final (size, scale) in [(const Size(360, 780), 1.0), (const Size(320, 640), 1.3)]) {
        testWidgets('$role Home and Today at ${size.width.toInt()} x ${size.height.toInt()}, ${scale}x', (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.view.reset);
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          final db = AppDatabase(NativeDatabase.memory());
          addTearDown(db.close);
          await tester.pumpWidget(ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              hadithIndexProvider.overrideWith((ref) async => const HadithIndex(commit: 'test', books: [])),
            ],
            child: const RattilApp(),
          ));
          await tester.pumpAndSettle();
          await tester.ensureVisible(find.text(entry));
          await tester.pumpAndSettle();
          await tapWelcome(tester, entry);
          final go = find.text('Continue as $role');
          if (go.evaluate().isEmpty) await tester.scrollUntilVisible(go, 150, scrollable: find.byType(Scrollable).first);
          await tester.ensureVisible(go);
          await tester.pumpAndSettle();
          await tester.tap(go);
          await tester.pumpAndSettle();
          // Home: the demo class is under way and waits for the QC.
          expect(find.byKey(const ValueKey('home-next-class')), findsOneWidget);
          expect(find.text('Waiting for the QC'), findsOneWidget);
          expect(tester.takeException(), isNull);
          await enterClasses(tester);
          expect(find.text('Waiting for the QC'), findsWidgets);
          expect(find.text('Opens when the QC starts the class.'), findsWidgets);
          expect(tester.takeException(), isNull);
        });
      }
    }
  });
}
