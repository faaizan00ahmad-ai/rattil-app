// R6-3: "▶ Listen and memorise" wherever a lesson or homework range is
// shown (learner Home, Homework, Progress, the parent's reports and report
// detail, the Teacher's Students), with the range and its surah names.
// Hidden when listening is off; the range text still shows.
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/core/demo_people.dart';
import 'package:rattil/core/theme.dart';
import 'package:rattil/data/ayah_range.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/data/reader_repository.dart';
import 'package:rattil/features/reader/memorise_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'shell_helpers.dart';

const _range = AyahRange.inSurah(3, 12, 21);
const _title = 'Aal-i-Imraan 3:12–3:21';
final _button = find.byKey(ValueKey('memorise-${_range.label}'));
final _text = find.byKey(ValueKey('ayah-range-${_range.label}'));

const _listenOff = ReadSide(
  quranSwitch: true,
  adhkarSwitch: true,
  audioSwitch: false,
  audioPermission: true,
  tasbeeh: true,
  reviewedBy: 'Demo (not a real review)',
  reciters: demoReciters,
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> open(WidgetTester tester, {Size size = const Size(360, 780), double scale = 1, ReadSide? side}) async {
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
        if (side != null) readSideProvider.overrideWith((ref) async => side),
      ],
      child: const RattilApp(),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> signIn(WidgetTester tester, String entry, String login, String password) async {
    if (entry.startsWith('I am')) {
      await tester.ensureVisible(find.text(entry));
      await tester.pumpAndSettle();
    }
    await tapWelcome(tester, entry);
    await tester.pumpAndSettle();
    final learner = entry == 'I am a Learner';
    await tester.enterText(find.widgetWithText(TextField, learner ? 'Username' : 'Email'), login);
    await tester.enterText(find.widgetWithText(TextField, learner ? 'PIN' : 'Password'), password);
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();
    // On a small phone with large text the Classes tile sits lower down.
    final tile = find.byKey(const ValueKey('home-tile-classes'), skipOffstage: false);
    if (tile.evaluate().isNotEmpty) {
      await tester.dragUntilVisible(tile, find.byType(Scrollable).first, const Offset(0, -150), maxIteration: 40);
      await tester.pumpAndSettle();
      await Scrollable.ensureVisible(tester.element(tile), alignment: 0.4);
      await tester.pumpAndSettle();
      await tester.tap(tile);
      await tester.pumpAndSettle();
    }
  }

  Finder tab(String label) => find.descendant(of: find.byType(NavigationBar), matching: find.text(label));

  Future<void> scrollTo(WidgetTester tester, Finder f) async {
    await tester.scrollUntilVisible(f, 150, scrollable: find.byType(Scrollable).last, maxScrolls: 60);
    await tester.pumpAndSettle();
  }

  for (final (size, scale) in [(const Size(360, 780), 1.0), (const Size(320, 640), 1.3)]) {
    testWidgets('Yusuf: Home, Homework and Progress show 3:12–3:21 with Listen and memorise (${size.width.toInt()}w x$scale)',
        (tester) async {
      await open(tester, size: size, scale: scale);
      await signIn(tester, 'I am a Learner', 'yusuf', demoPin);

      // Home: today's lesson.
      final lesson = find.descendant(of: find.byKey(const ValueKey('learner-home-lesson-ayahs')), matching: _button);
      await scrollTo(tester, lesson);
      expect(find.textContaining(_title), findsWidgets);
      expect(tester.takeException(), isNull);
      await tester.tap(lesson);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('memorise-sheet')), findsOneWidget);
      expect(find.byKey(const ValueKey('memorise-range')), findsOneWidget);
      expect(tester.takeException(), isNull);
      Navigator.of(tester.element(find.byKey(const ValueKey('memorise-sheet')))).pop();
      await tester.pumpAndSettle();

      // Progress: the current lesson.
      await tester.tap(tab('Progress'));
      await tester.pumpAndSettle();
      expect(find.descendant(of: find.byKey(const ValueKey('progress-lesson-ayahs')), matching: _button), findsOneWidget);
      expect(find.textContaining('Lesson ayahs: $_title'), findsWidgets);
      expect(tester.takeException(), isNull);

      // Homework: the report's homework ayahs (this week or under Earlier).
      await tester.tap(tab('Homework'));
      await tester.pumpAndSettle();
      if (_button.evaluate().isEmpty) {
        await scrollTo(tester, find.byKey(const ValueKey('homework-earlier')));
        await tester.tap(find.byKey(const ValueKey('homework-earlier')));
        await tester.pumpAndSettle();
      }
      await scrollTo(tester, _button.first);
      expect(_button, findsWidgets);
      expect(find.textContaining('Homework ayahs: $_title'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Aisha (Noorani Qaida) has no ayah ranges and no Listen and memorise', (tester) async {
    await open(tester);
    await signIn(tester, 'I am a Learner', 'aisha', demoPin);
    for (final t in ['Today', 'Homework', 'Progress']) {
      await tester.tap(tab(t));
      await tester.pumpAndSettle();
      expect(find.text('Listen and memorise'), findsNothing, reason: t);
      expect(find.textContaining('ayahs:'), findsNothing, reason: t);
    }
  });

  testWidgets('listening off: the range text shows, the button does not', (tester) async {
    await open(tester, side: _listenOff);
    await signIn(tester, 'I am a Learner', 'yusuf', demoPin);
    await tester.tap(tab('Progress'));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byKey(const ValueKey('progress-lesson-ayahs')), matching: _text), findsOneWidget);
    expect(find.text('Listen and memorise'), findsNothing);
    await tester.tap(tab('Today'));
    await tester.pumpAndSettle();
    expect(find.text('Listen and memorise'), findsNothing);
  });

  testWidgets('the parent sees Listen and memorise on Yusuf\'s report, in the list and the detail', (tester) async {
    await open(tester);
    await signIn(tester, 'I am a Parent', 'ahmed@rattil.demo', demoPassword);
    await tester.tap(tab('Reports'));
    await tester.pumpAndSettle();
    await scrollTo(tester, _button.first);
    expect(find.textContaining('Lesson and homework ayahs: $_title'), findsWidgets);
    expect(tester.takeException(), isNull);
    // The report's detail.
    final card = find.ancestor(of: _button.first, matching: find.byType(Card)).first;
    final row = find.descendant(of: card, matching: find.byType(ListTile));
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.text('Daily report'), findsOneWidget);
    await scrollTo(tester, find.descendant(of: find.byKey(const ValueKey('report-ayahs')), matching: _button));
    await tester.tap(find.descendant(of: find.byKey(const ValueKey('report-ayahs')), matching: _button));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('memorise-play')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the Teacher\'s Students list shows Yusuf\'s ayahs with the button', (tester) async {
    await open(tester);
    await signIn(tester, 'Staff', 'amina@rattil.demo', demoPassword);
    await tester.tap(tab('Students'));
    await tester.pumpAndSettle();
    await scrollTo(tester, _button.first);
    expect(find.textContaining(_title), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('LessonRanges: one line when lesson and homework match, two when they differ, names across surahs', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [readSideProvider.overrideWith((ref) async => ReadSide.demoDefault)],
      child: MaterialApp(
        theme: RattilTheme.light(),
        home: const Scaffold(
          body: Column(children: [
            LessonRanges(lesson: _range, homework: _range),
            LessonRanges(lesson: AyahRange.inSurah(67, 1, 15), homework: AyahRange(fromSurah: 2, fromAyah: 285, toSurah: 3, toAyah: 2)),
            LessonRanges(),
          ]),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Lesson and homework ayahs: $_title'), findsOneWidget);
    expect(find.text('Lesson ayahs: Al-Mulk 67:1–67:15'), findsOneWidget);
    expect(find.text('Homework ayahs: Al-Baqara 2:285 – Aal-i-Imraan 3:2'), findsOneWidget);
    expect(find.text('Listen and memorise'), findsNWidgets(3));
  });
}
