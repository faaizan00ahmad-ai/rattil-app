import 'package:clock/clock.dart' as package_clock;
import 'package:drift/native.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/core/clock.dart';
import 'package:rattil/core/roles.dart';
import 'package:rattil/core/session.dart';
import 'package:rattil/core/theme.dart';
import 'package:rattil/data/sample_data.dart';
import 'package:rattil/data/class_item.dart';
import 'package:rattil/data/class_link_repository.dart';
import 'package:rattil/data/classes_repository.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/data/reports_repository.dart';
import 'package:rattil/data/teacher_repository.dart';
import 'package:rattil/features/teacher/teacher_today_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'shell_helpers.dart' as shell;

/// A check-in repository whose accept fails for the classes in [failFor].
class _FlakyCheckIns implements ClassCheckInRepository {
  _FlakyCheckIns(this.failFor);
  final Set<String> failFor;
  final accepted = <String, DateTime>{};

  @override
  Future<DateTime> accept(String sessionId) async {
    if (failFor.contains(sessionId)) throw StateError('The server did not answer');
    return accepted.putIfAbsent(sessionId, () => clock.now().toUtc());
  }

  @override
  Future<DateTime?> acceptedAt(String sessionId) async => accepted[sessionId];

  @override
  Future<void> checkIn(String sessionId) async {}

  @override
  Future<List<CheckIn>> checkIns(String sessionId) async => const [];
}

/// B-283: each Teacher Today card has one main button that matches its
/// status. Every test sets a fixed clock and builds the classes from it, so
/// nothing depends on the time of day.
void main() {
  package_clock.Clock? saved;
  setUp(() {
    saved = debugClockOverride;
    SharedPreferences.setMockInitialValues({});
    DemoClassCheckInRepository.resetForTests();
    DemoClassLinkRepository.resetForTests();
  });
  tearDown(() => debugSetClock(saved));
  void at(DateTime utc) => debugSetClock(package_clock.Clock.fixed(utc));

  // Tue 22 Dec 2026, 23:00 PKT (18:00 UTC).
  final start0 = DateTime.utc(2026, 12, 22, 18);
  ClassItem cls(String name, DateTime starts) => ClassItem(
      id: 'today-$name', studentId: 'demo-$name', studentName: name, course: 'Noorani Qaida',
      startsAt: starts, endsAt: starts.add(const Duration(minutes: 30)), status: 'scheduled', homeZone: demoHomeZone);

  const teacher = AppUser(id: 'demo-teacher', name: 'Ustadha Amina', role: AppRole.teacher, demo: true);

  /// Teacher Today with [classes]; [accepted] and [started] are class ids,
  /// [lesson] gives a class remarks, and [qcName] names the QC (null: unknown).
  Future<void> start(
    WidgetTester tester,
    List<ClassItem> classes, {
    Set<String> accepted = const {},
    Set<String> started = const {},
    Set<String> lesson = const {},
    String? qcName = 'Sana',
    ClassCheckInRepository? checkIns,
    Size size = const Size(360, 780),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    ClassItem byId(String id) => classes.firstWhere((c) => c.id == id);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        initialUserProvider.overrideWithValue(teacher),
        shiftClassesProvider.overrideWith((ref, shift) async => classes),
        previousShiftClassesProvider.overrideWith((ref, shift) async => const []),
        classLinkProvider.overrideWith((ref, id) async => ClassLink(
            provider: 'google_meet', role: 'teacher', meetUrl: started.contains(id) ? 'https://meet.google.com/abc-defg-hij' : null)),
        reportProvider.overrideWith((ref, id) async => ClassReport(
            sessionId: id,
            startsAt: byId(id).startsAt,
            endsAt: byId(id).endsAt,
            studentName: byId(id).studentName,
            course: 'Nazra',
            lesson: lesson.contains(id) ? 'Qaida lesson 8' : null,
            qcName: qcName)),
        if (checkIns != null)
          checkInRepositoryProvider.overrideWithValue(checkIns)
        else
          acceptedAtProvider.overrideWith((ref, id) async => accepted.contains(id) ? start0.subtract(const Duration(hours: 1)) : null),
      ],
      child: const RattilApp(),
    ));
    await tester.pumpAndSettle();
    await shell.enterClasses(tester);
  }

  Finder card() => find.byType(TeacherClassCard).first;
  Finder inCard(Finder f) => find.descendant(of: card(), matching: f);
  Finder pill(String label) => inCard(find.widgetWithText(StatusPill, label));

  testWidgets('a class more than 30 minutes away shows Accept', (tester) async {
    at(start0);
    await start(tester, [cls('Yusuf', start0.add(const Duration(hours: 1)))]);
    expect(inCard(find.widgetWithText(FilledButton, 'Accept')), findsOneWidget);
    expect(inCard(find.text('Join class')), findsNothing);
    expect(pill('To accept'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a near class the QC has not started shows Accept, not Join', (tester) async {
    at(start0.add(const Duration(minutes: 2)));
    await start(tester, [cls('Aisha', start0)]);
    expect(inCard(find.widgetWithText(FilledButton, 'Accept')), findsOneWidget);
    expect(inCard(find.text('Join class')), findsNothing);
    expect(pill('To accept'), findsOneWidget);
  });

  testWidgets('an unaccepted class the QC has started shows Accept and join', (tester) async {
    at(start0.add(const Duration(minutes: 2)));
    await start(tester, [cls('Aisha', start0)], started: {'today-Aisha'});
    final main = inCard(find.byKey(const ValueKey('main-accept-join')));
    expect(main, findsOneWidget);
    expect(find.descendant(of: main, matching: find.text('Accept and join')), findsOneWidget);
    expect(tester.widget<FilledButton>(main).onPressed, isNotNull);
    expect(pill('To accept'), findsOneWidget);
    // B-136: Remarks stays beside it during the class.
    expect(inCard(find.widgetWithText(OutlinedButton, 'Remarks')), findsOneWidget);
  });

  testWidgets('an accepted class the QC has not started shows a disabled Waiting for Sana', (tester) async {
    at(start0.add(const Duration(minutes: 2)));
    await start(tester, [cls('Aisha', start0)], accepted: {'today-Aisha'});
    final main = inCard(find.byKey(const ValueKey('main-waiting')));
    expect(find.descendant(of: main, matching: find.text('Waiting for Sana')), findsOneWidget);
    expect(tester.widget<FilledButton>(main).onPressed, isNull);
    expect(pill('Waiting for Sana'), findsOneWidget);
    expect(pill('To accept'), findsNothing);
    expect(inCard(find.text('Join class')), findsNothing);
  });

  testWidgets('an accepted, started class shows Join class', (tester) async {
    at(start0.add(const Duration(minutes: 2)));
    await start(tester, [cls('Aisha', start0)], accepted: {'today-Aisha'}, started: {'today-Aisha'});
    final main = inCard(find.byKey(const ValueKey('main-join')));
    expect(find.descendant(of: main, matching: find.text('Join class')), findsOneWidget);
    expect(tester.widget<FilledButton>(main).onPressed, isNotNull);
    expect(pill('Join now'), findsOneWidget);
    expect(inCard(find.widgetWithText(OutlinedButton, 'Remarks')), findsOneWidget);
  });

  testWidgets('an ended class shows Remarks as the main button', (tester) async {
    at(start0.add(const Duration(minutes: 40)));
    await start(tester, [cls('Aisha', start0), cls('Bilal', start0)],
        accepted: {'today-Aisha', 'today-Bilal'}, started: {'today-Aisha', 'today-Bilal'}, lesson: {'today-Bilal'});
    final aisha = find.widgetWithText(TeacherClassCard, 'Aisha');
    expect(find.descendant(of: aisha, matching: find.widgetWithText(FilledButton, 'Remarks')), findsOneWidget);
    expect(find.descendant(of: aisha, matching: find.byType(OutlinedButton)), findsNothing);
    expect(find.descendant(of: aisha, matching: find.text('Join class')), findsNothing);
    final bilal = find.widgetWithText(TeacherClassCard, 'Bilal');
    await tester.scrollUntilVisible(bilal, 200, scrollable: find.byType(Scrollable).first);
    expect(find.descendant(of: bilal, matching: find.widgetWithText(FilledButton, 'Edit remarks')), findsOneWidget);
    expect(find.descendant(of: bilal, matching: find.byType(OutlinedButton)), findsNothing);
  });

  testWidgets('Remind names the QC', (tester) async {
    at(start0.add(const Duration(minutes: 2)));
    await start(tester, [cls('Aisha', start0)], accepted: {'today-Aisha'});
    expect(inCard(find.text('Remind Sana')), findsOneWidget);
    expect(find.text('Remind QC'), findsNothing);
  });

  testWidgets('Remind reads "Remind the QC" when the QC is not known', (tester) async {
    at(start0.add(const Duration(minutes: 2)));
    await start(tester, [cls('Aisha', start0)], accepted: {'today-Aisha'}, qcName: null);
    expect(inCard(find.text('Remind the QC')), findsOneWidget);
    expect(pill('Waiting for the QC'), findsOneWidget);
  });

  testWidgets('Accept all carries on after a failure', (tester) async {
    at(start0);
    final repo = _FlakyCheckIns({'today-Aisha'});
    final later = start0.add(const Duration(hours: 1));
    await start(tester, [cls('Yusuf', later), cls('Aisha', later.add(const Duration(hours: 1))), cls('Maryam', later.add(const Duration(hours: 2)))],
        checkIns: repo);
    await tester.tap(find.byKey(const ValueKey('accept-all')));
    await tester.pumpAndSettle();
    expect(repo.accepted.keys, unorderedEquals(['today-Yusuf', 'today-Maryam']));
    expect(find.text('Accepted 2 of 3. Aisha\'s class could not be accepted.'), findsOneWidget);
  });

  // B-407: the Next card at the top shows the same main button as the card.
  Finder hero(String key) => find.descendant(of: find.byKey(const ValueKey('next-hero')), matching: find.byKey(ValueKey(key)));
  Finder heroJoin() => find.descendant(of: find.byKey(const ValueKey('next-hero')), matching: find.textContaining('Join'));

  testWidgets('Next card matches the class card: Waiting for Sana before the QC starts', (tester) async {
    at(start0.add(const Duration(minutes: 2)));
    await start(tester, [cls('Aisha', start0)], accepted: {'today-Aisha'});
    expect(inCard(find.byKey(const ValueKey('main-waiting'))), findsOneWidget);
    expect(find.descendant(of: hero('hero-waiting'), matching: find.text('Waiting for Sana')), findsOneWidget);
    expect(tester.widget<FilledButton>(hero('hero-waiting')).onPressed, isNull);
    expect(heroJoin(), findsNothing);
    expect(hero('hero-join'), findsNothing);
    final para = tester.renderObject<RenderParagraph>(find.descendant(of: hero('hero-waiting'), matching: find.byType(RichText)));
    expect(para.didExceedMaxLines, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Next card matches the class card: Join class after the start', (tester) async {
    at(start0.add(const Duration(minutes: 2)));
    await start(tester, [cls('Aisha', start0)], accepted: {'today-Aisha'}, started: {'today-Aisha'});
    expect(inCard(find.byKey(const ValueKey('main-join'))), findsOneWidget);
    expect(find.descendant(of: hero('hero-join'), matching: find.text('Join class')), findsOneWidget);
    expect(tester.widget<FilledButton>(hero('hero-join')).onPressed, isNotNull);
  });

  testWidgets('Next card matches the class card: Accept and join when started, not accepted', (tester) async {
    at(start0.add(const Duration(minutes: 2)));
    await start(tester, [cls('Aisha', start0)], started: {'today-Aisha'});
    expect(inCard(find.byKey(const ValueKey('main-accept-join'))), findsOneWidget);
    expect(find.descendant(of: hero('hero-accept-join'), matching: find.text('Accept and join')), findsOneWidget);
  });

  testWidgets('Next card matches the class card: Accept when far away', (tester) async {
    at(start0);
    await start(tester, [cls('Yusuf', start0.add(const Duration(hours: 1)))]);
    expect(inCard(find.byKey(const ValueKey('main-accept'))), findsOneWidget);
    expect(find.descendant(of: hero('hero-accept'), matching: find.text('Accept')), findsOneWidget);
    expect(heroJoin(), findsNothing);
  });

  testWidgets('Next card matches the class card: Waiting for the QC when the QC is not known', (tester) async {
    at(start0.add(const Duration(minutes: 2)));
    await start(tester, [cls('Aisha', start0)], accepted: {'today-Aisha'}, qcName: null);
    expect(find.descendant(of: hero('hero-waiting'), matching: find.text('Waiting for the QC')), findsOneWidget);
    expect(heroJoin(), findsNothing);
  });

  test('Accept all says how many were accepted, and names each learner that failed', () {
    expect(acceptAllMessage(5, const []), 'Accepted 5 classes.');
    expect(acceptAllMessage(1, const []), 'Accepted 1 class.');
    expect(acceptAllMessage(5, const ['Aisha']), 'Accepted 4 of 5. Aisha\'s class could not be accepted.');
    expect(acceptAllMessage(5, const ['Aisha', 'Yusuf']), 'Accepted 3 of 5. Aisha and Yusuf\'s classes could not be accepted.');
    expect(acceptAllMessage(5, const ['Aisha', 'Yusuf', 'Bilal']),
        'Accepted 2 of 5. Aisha, Yusuf and Bilal\'s classes could not be accepted.');
  });

  testWidgets('card buttons are at least 44 by 44', (tester) async {
    at(start0.add(const Duration(minutes: 2)));
    await start(tester, [cls('Aisha', start0)], accepted: {'today-Aisha'}, started: {'today-Aisha'});
    final icons = inCard(find.byType(IconButton));
    expect(icons, findsNWidgets(2)); // Report a concern, Message
    for (final e in icons.evaluate()) {
      final size = (e.renderObject! as RenderBox).size;
      expect(size.width, greaterThanOrEqualTo(44));
      expect(size.height, greaterThanOrEqualTo(44));
    }
    for (final f in [inCard(find.byType(FilledButton)), inCard(find.byType(OutlinedButton))]) {
      expect(tester.getSize(f).height, greaterThanOrEqualTo(44));
    }
  });

  // Every state fits 360 x 780 and 320 x 640 at 1.3x text, labels whole.
  for (final (size, scale) in [(const Size(360, 780), 1.0), (const Size(320, 640), 1.3)]) {
    testWidgets('every card state fits ${size.width.toInt()} x ${size.height.toInt()} at ${scale}x text', (tester) async {
      at(start0.add(const Duration(minutes: 2)));
      final classes = [
        cls('Aisha', start0), // accepted, not started: Waiting for Sana
        cls('Bilal', start0), // not accepted, started: Accept and join
        cls('Maryam', start0), // accepted, started: Join class
        cls('Yusuf', start0.add(const Duration(hours: 2))), // Accept
        cls('Zainab', start0.subtract(const Duration(hours: 1))), // ended: Remarks
      ];
      await start(tester, classes,
          accepted: {'today-Aisha', 'today-Maryam', 'today-Zainab'},
          started: {'today-Bilal', 'today-Maryam', 'today-Zainab'},
          size: size,
          textScale: scale);
      expect(tester.takeException(), isNull);
      // B-407: the Next card's button (Aisha: Waiting for Sana) is whole too.
      final hero = find.descendant(of: find.byKey(const ValueKey('hero-waiting')), matching: find.byType(RichText));
      expect(tester.renderObject<RenderParagraph>(hero).didExceedMaxLines, isFalse, reason: 'the Next card button is cut');
      for (final label in ['Waiting for Sana', 'Accept and join', 'Join class', 'Accept', 'Remarks']) {
        final f = find.descendant(
            of: find.byType(TeacherClassCard), matching: find.descendant(of: find.byType(FilledButton), matching: find.text(label)));
        await tester.scrollUntilVisible(f.first, 200, scrollable: find.byType(Scrollable).first);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: label);
        final para = tester.renderObject<RenderParagraph>(find.descendant(of: f.first, matching: find.byType(RichText)));
        expect(para.didExceedMaxLines, isFalse, reason: '$label is cut');
      }
      final remind = find.text('Remind Sana');
      await tester.scrollUntilVisible(remind, -200, scrollable: find.byType(Scrollable).first);
      expect(tester.renderObject<RenderParagraph>(find.descendant(of: remind.first, matching: find.byType(RichText))).didExceedMaxLines,
          isFalse, reason: 'Remind Sana is cut');
    });
  }
}
