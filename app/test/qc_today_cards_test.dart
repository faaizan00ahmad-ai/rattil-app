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
import 'package:rattil/data/class_item.dart';
import 'package:rattil/data/classes_repository.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/data/sample_data.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'shell_helpers.dart' as shell;

/// R4-8 (B-281): QC Today cards keep the main button on its own row, the
/// icon buttons are big enough to tap, and "Reports" counts last shift's
/// overdue reports. Every test sets a fixed clock relative to its classes,
/// so nothing depends on the time of day.
void main() {
  package_clock.Clock? saved;
  setUp(() {
    saved = debugClockOverride;
    SharedPreferences.setMockInitialValues({});
  });
  tearDown(() => debugSetClock(saved));
  void at(DateTime utc) => debugSetClock(package_clock.Clock.fixed(utc));

  // Tue 22 Dec 2026, 23:00 PKT (18:00 UTC).
  final start0 = DateTime.utc(2026, 12, 22, 18);
  ClassItem cls(String name, DateTime starts, {String? id, String status = 'scheduled'}) => ClassItem(
      id: id ?? 'today-$name', studentId: 'demo-$name', studentName: name, course: 'Noorani Qaida',
      startsAt: starts, endsAt: starts.add(const Duration(minutes: 30)), status: status, homeZone: demoHomeZone);

  const qc = AppUser(id: 'demo-qc', name: 'Sana', role: AppRole.qc, demo: true);

  Future<void> start(WidgetTester tester, List<ClassItem> tonight,
      {List<ClassItem> lastShift = const [], Size size = const Size(360, 780), double textScale = 1}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        initialUserProvider.overrideWithValue(qc),
        shiftClassesProvider.overrideWith((ref, shift) async => tonight),
        previousShiftClassesProvider.overrideWith((ref, shift) async => lastShift),
      ],
      child: const RattilApp(),
    ));
    await tester.pumpAndSettle();
    await shell.enterClasses(tester);
  }

  Finder list() => find.byType(Scrollable).first;

  Future<void> tapChip(WidgetTester tester, String label) async {
    final chip = find.widgetWithText(ChoiceChip, label);
    await tester.scrollUntilVisible(chip, 100, scrollable: list());
    // To the middle of the list, clear of the app bar and the pill bar.
    await Scrollable.ensureVisible(tester.element(chip), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(chip);
    await tester.pumpAndSettle();
  }

  /// Every main button's label is shown whole: no overflow and no ellipsis.
  void expectMainButtonsWhole(WidgetTester tester, List<String> labels) {
    for (final label in labels) {
      final text = find.descendant(of: find.byKey(const ValueKey('class-card-main')), matching: find.text(label));
      expect(text, findsWidgets, reason: label);
      for (final e in text.evaluate()) {
        final p = e.renderObject! as RenderParagraph;
        expect(p.didExceedMaxLines, isFalse, reason: label);
        expect(tester.widget<Text>(find.byWidget(e.widget)).overflow, isNot(TextOverflow.ellipsis));
      }
    }
  }

  group('B-281 QC Today cards', () {
    for (final (size, scale) in [(const Size(360, 780), 1.0), (const Size(320, 640), 1.3)]) {
      testWidgets('the main button has its own row and is never cut at ${size.width.toInt()} px, ${scale}x', (tester) async {
        at(start0.add(const Duration(minutes: 45))); // Aisha ended 15 min ago; Yusuf and Bilal later.
        final aisha = cls('Aisha', start0);
        final yusuf = cls('Yusuf', start0.add(const Duration(hours: 2)));
        final bilal = cls('Bilal', start0.add(const Duration(hours: 3)));
        await start(tester, [aisha, yusuf, bilal], size: size, textScale: scale);
        expect(tester.takeException(), isNull);
        await tester.scrollUntilVisible(find.text('Write report'), 200, scrollable: list());
        await tester.pumpAndSettle();
        expectMainButtonsWhole(tester, ['Write report']);
        await tester.scrollUntilVisible(find.byKey(const ValueKey('class-card-main')).last, 200, scrollable: list());
        await tester.pumpAndSettle();
        expectMainButtonsWhole(tester, ['Start class']);
        // The button spans the card: the icon buttons sit under it, not beside.
        final main = find.byKey(const ValueKey('class-card-main')).last;
        final card = find.ancestor(of: main, matching: find.byType(Card)).first;
        final attendance = find.descendant(of: card, matching: find.byTooltip('Attendance'));
        expect(tester.getTopLeft(attendance).dy, greaterThanOrEqualTo(tester.getBottomLeft(main).dy));
        expect(tester.getSize(main).width, greaterThan(tester.getSize(card).width * 0.8));
        // Tile labels: one 12 px size, not shrunk.
        await tester.drag(list(), const Offset(0, 3000));
        await tester.pumpAndSettle();
        // The tiles take one row, or two rows of two when a label would not
        // fit a quarter (the test font is wider than Inter, so not asserted).
        for (final label in ['Classes', 'Live', 'Reports', 'Complaints']) {
          final t = tester.widget<Text>(find.byKey(ValueKey('stat-$label')));
          expect(t.style?.fontSize, 12, reason: label);
          final p = tester.renderObject<RenderParagraph>(find.byKey(ValueKey('stat-$label')));
          expect(p.didExceedMaxLines, isFalse, reason: label);
          expect(find.ancestor(of: find.byKey(ValueKey('stat-$label')), matching: find.byType(FittedBox)), findsNothing);
        }
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('icon buttons are at least 44 by 44', (tester) async {
      at(start0.subtract(const Duration(hours: 1)));
      await start(tester, [cls('Aisha', start0), cls('Yusuf', start0.add(const Duration(hours: 2)))]);
      // Yusuf is only in the list (Aisha is also "Up next").
      await tester.scrollUntilVisible(find.text('Yusuf'), 200, scrollable: list());
      await tester.drag(list(), const Offset(0, -150));
      await tester.pumpAndSettle();
      final card = find.ancestor(of: find.text('Yusuf'), matching: find.byType(Card)).first;
      for (final tip in ['Attendance', 'Report', 'Message family', 'Report a concern']) {
        expect(find.descendant(of: card, matching: find.byTooltip(tip)), findsOneWidget, reason: tip);
      }
      // Each child of the icon row (one per action) is at least 44 by 44.
      final row = find.ancestor(of: find.descendant(of: card, matching: find.byTooltip('Report a concern')), matching: find.byType(Wrap)).first;
      final children = tester.widget<Wrap>(row).children;
      expect(children, hasLength(4));
      for (final child in children) {
        final s = tester.getSize(find.byWidget(child));
        expect(s.width, greaterThanOrEqualTo(44));
        expect(s.height, greaterThanOrEqualTo(44));
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('Reports counts the overdue reports from the last shift', (tester) async {
      at(start0.subtract(const Duration(hours: 1))); // Tonight's class has not started.
      final yesterday = start0.subtract(const Duration(days: 1));
      final overdue = [
        cls('Zainab', yesterday, id: 'last-Zainab'),
        cls('Hamza', yesterday.add(const Duration(hours: 1)), id: 'last-Hamza'),
      ];
      await start(tester, [cls('Aisha', start0)], lastShift: overdue);
      expect(find.bySemanticsLabel(RegExp(r'^2 reports to send, show them$')), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'Report due 2'), findsOneWidget);
      // "Still to do" lists both, and says attendance is not marked.
      await tester.scrollUntilVisible(find.text('Still to do'), 200, scrollable: list());
      await tester.scrollUntilVisible(find.text('Hamza'), 200, scrollable: list());
      expect(find.text('Attendance not marked'), findsWidgets);

      await tester.drag(list(), const Offset(0, 3000));
      await tester.pumpAndSettle();
      await tapChip(tester, 'Report due 2');
      for (final name in ['Zainab', 'Hamza']) {
        await tester.scrollUntilVisible(find.text(name), 200, scrollable: list());
        expect(find.text(name), findsOneWidget, reason: name);
      }
      await tester.drag(list(), const Offset(0, -3000));
      await tester.pumpAndSettle();
      expect(find.text('No classes in this list right now.'), findsNothing);
      expect(find.text('Still to do'), findsNothing, reason: 'the overdue cards are in the list, not twice');
      expect(tester.takeException(), isNull);
    });

    testWidgets('a class the academy cancelled stays, greyed, with nothing to start or report', (tester) async {
      at(start0.subtract(const Duration(hours: 1)));
      final hamza = cls('Hamza', start0.add(const Duration(hours: 1)), status: 'cancelled_academy');
      final moved = cls('Bilal', start0.add(const Duration(hours: 2)), status: 'rescheduled');
      await start(tester, [cls('Aisha', start0), hamza, moved]);
      // Only running classes are counted.
      expect(find.widgetWithText(ChoiceChip, 'All 1'), findsOneWidget);
      final card = find.byKey(const ValueKey('not-running-today-Hamza'));
      await tester.scrollUntilVisible(card, 200, scrollable: list());
      expect(find.descendant(of: card, matching: find.text('Hamza')), findsOneWidget);
      expect(find.descendant(of: card, matching: find.textContaining('Cancelled by the academy · free makeup')), findsOneWidget);
      expect(tester.widget<Opacity>(card).opacity, lessThan(1));
      for (final word in ['Start class', 'Write report']) {
        expect(find.descendant(of: card, matching: find.text(word)), findsNothing, reason: word);
      }
      expect(find.descendant(of: card, matching: find.byType(ButtonStyleButton)), findsNothing);
      expect(find.descendant(of: card, matching: find.byType(IconButton)), findsNothing);
      // A moved class is not on tonight's list (as on the Teacher's Today).
      expect(find.text('Bilal'), findsNothing);
      // A filter of one stage leaves it out.
      await tapChip(tester, 'To start 1');
      expect(card, findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('an empty filter says so', (tester) async {
      at(start0.subtract(const Duration(hours: 1)));
      await start(tester, [cls('Aisha', start0)]);
      await tapChip(tester, 'Live 0');
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('No classes in this list right now.'), 200, scrollable: list());
      expect(find.text('No classes in this list right now.'), findsOneWidget);
      expect(find.text('Nothing here.'), findsNothing);
    });

    testWidgets('when tonight is done it asks for last week\'s weekly reports', (tester) async {
      at(start0.add(const Duration(hours: 1)));
      await start(tester, [cls('Aisha', start0)]);
      // Aisha's report is due, so the hero card is the "done" card.
      expect(find.text("Send last week's weekly reports by Monday evening."), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Attendance not marked'), 200, scrollable: list());
      expect(find.text('Attendance not marked'), findsOneWidget);
    });
  });
}
