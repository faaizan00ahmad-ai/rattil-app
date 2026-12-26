import 'package:clock/clock.dart' as package_clock;
import 'package:drift/native.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/core/clock.dart';
import 'package:rattil/core/office_time.dart';
import 'package:rattil/core/roles.dart';
import 'package:rattil/core/session.dart';
import 'package:rattil/core/theme.dart' show StatusPill;
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/data/oversight_repository.dart';
import 'package:rattil/features/office/oversight_screens.dart';
import 'package:rattil/features/qc/qc_reports_lists.dart';
import 'shell_helpers.dart';

/// R5-2: every office and QC row says which day, in one format; the monitor
/// tiles and the weekly heading fit a small phone with large text. Every
/// test runs on a fixed clock (Thu 24 Dec 2026, noon UTC).
void main() {
  package_clock.Clock? saved;
  setUp(() {
    saved = debugClockOverride;
    debugSetClock(package_clock.Clock.fixed(DateTime.utc(2026, 12, 24, 12)));
    DemoOversightRepository.resetForTests();
  });
  tearDown(() => debugSetClock(saved));

  const coordinator = AppUser(id: 'demo-coordinator', name: 'Nadia', role: AppRole.coordinator, demo: true);
  const sana = AppUser(id: 'demo-qc', name: 'Sana', role: AppRole.qc, demo: true);

  Future<void> start(WidgetTester tester, AppUser user, {Size size = const Size(360, 780), double scale = 1.0}) async {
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
    await enterClasses(tester);
  }

  Finder tab(String label) => find.descendant(of: find.byType(NavigationBar), matching: find.text(label));

  String plain(String s) => s.replaceAll('\u202f', ' ').replaceAll('\u00a0', ' ');

  /// The first line of each class card on the screen.
  List<String> cardTimes(WidgetTester tester) => [
        for (final card in tester.widgetList<MonitorCard>(find.byType(MonitorCard)))
          plain(card.time ?? ''),
      ];

  Future<void> openUsman(WidgetTester tester, {Size size = const Size(360, 780), double scale = 1.0}) async {
    await start(tester, coordinator, size: size, scale: scale);
    await tester.tap(tab('QCs'));
    await tester.pumpAndSettle();
    final usman = find.descendant(of: find.byType(QcScoreCard), matching: find.text('Usman'));
    await tester.ensureVisible(usman);
    await tester.pumpAndSettle();
    await tester.tap(usman);
    await tester.pumpAndSettle();
    expect(find.byType(QcDetailScreen), findsOneWidget);
  }

  /// Scrolls the QC page until its class cards are built.
  Future<void> scrollToCards(WidgetTester tester) async {
    final list = find.descendant(of: find.byType(QcDetailScreen), matching: find.byType(Scrollable)).first;
    for (var i = 0; i < 20 && find.byType(MonitorCard).evaluate().isEmpty; i++) {
      await tester.drag(list, const Offset(0, -300));
      await tester.pumpAndSettle();
    }
    expect(find.byType(MonitorCard), findsWidgets);
  }

  testWidgets('QC detail rows show the day', (tester) async {
    await openUsman(tester);
    expect(find.byType(QcDetailScreen), findsOneWidget);
    await scrollToCards(tester);
    final times = cardTimes(tester);
    expect(times, isNotEmpty);
    final day = RegExp(r'^(Mon|Tue|Wed|Thu|Fri|Sat|Sun) \d{1,2} [A-Z][a-z]{2} · \d{1,2}:\d{2} [AP]M$');
    for (final t in times) {
      expect(t, matches(day));
    }
    // The visible first line is exactly that text; the learner is on the next line.
    final first = tester.widget<MonitorCard>(find.byType(MonitorCard).first);
    expect(find.descendant(of: find.byType(MonitorCard).first, matching: find.text(first.time!)), findsOneWidget);
    expect(find.descendant(of: find.byType(MonitorCard).first, matching: find.text(first.item.studentName)), findsOneWidget);
    // Only the app bar reminds, by name.
    expect(find.text('Remind QC'), findsNothing);
    expect(find.widgetWithText(AppBar, 'Remind Usman'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('QC detail fits 320 x 640 at 1.3x', (tester) async {
    await openUsman(tester, size: const Size(320, 640), scale: 1.3);
    await scrollToCards(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('score circle has a label', (tester) async {
    await start(tester, coordinator);
    await tester.tap(tab('QCs'));
    await tester.pumpAndSettle();
    final cards = find.byType(QcScoreCard);
    expect(cards, findsWidgets);
    final n = cards.evaluate().length;
    expect(find.descendant(of: cards, matching: find.text('score')), findsNWidgets(n));
    for (var i = 0; i < n; i++) {
      final circle = find.descendant(of: cards.at(i), matching: find.byType(CircleAvatar));
      final label = find.descendant(of: circle, matching: find.text('score'));
      expect(label, findsOneWidget);
      final number = find.descendant(of: circle, matching: find.byWidgetPredicate((w) => w is Text && w.data != 'score'));
      expect(tester.getTopLeft(label).dy, greaterThan(tester.getTopLeft(number).dy));
    }
    expect(tester.takeException(), isNull);
  });

  for (final (size, scale) in [(const Size(360, 780), 1.0), (const Size(320, 640), 1.3)]) {
    testWidgets('monitor tiles are whole words at ${size.width.toInt()} x ${size.height.toInt()}, ${scale}x', (tester) async {
      await start(tester, coordinator, size: size, scale: scale);
      expect(find.byType(ClassMonitorScreen), findsOneWidget);
      for (final label in ['Classes', 'Live', 'Late', 'Done']) {
        final text = find.descendant(of: find.byType(CountTile), matching: find.text(label));
        expect(text, findsOneWidget, reason: label);
        final p = tester.renderObject<RenderParagraph>(text);
        expect(p.didExceedMaxLines, isFalse, reason: label);
        final lines = p.getBoxesForSelection(TextSelection(baseOffset: 0, extentOffset: label.length)).map((b) => b.top).toSet();
        expect(lines, hasLength(1), reason: '$label is on one line');
        expect(tester.getSize(text).height, lessThan(40), reason: label);
      }
      expect(find.text('Late or missed'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  /// Each CountTile label on screen is whole, on one line.
  void expectTilesWhole(WidgetTester tester) {
    final labels = find.descendant(of: find.byType(CountTile), matching: find.byType(FittedBox));
    expect(labels, findsWidgets);
    for (final e in labels.evaluate()) {
      final text = find.descendant(of: find.byWidget(e.widget), matching: find.byType(Text));
      final p = tester.renderObject<RenderParagraph>(text);
      final s = p.text.toPlainText();
      expect(p.didExceedMaxLines, isFalse, reason: s);
      final tops = p.getBoxesForSelection(TextSelection(baseOffset: 0, extentOffset: s.length)).map((b) => b.top).toSet();
      expect(tops, hasLength(1), reason: '$s is on one line');
    }
  }

  testWidgets('the Admin dashboard tiles are whole at 320 x 640, 1.3x', (tester) async {
    await start(tester, const AppUser(id: 'demo-admin', name: 'Admin', role: AppRole.admin, demo: true),
        size: const Size(320, 640), scale: 1.3);
    expect(find.byKey(const ValueKey('dash-late')), findsOneWidget);
    expectTilesWhole(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the Requests tiles are whole at 320 x 640, 1.3x', (tester) async {
    await start(tester, coordinator, size: const Size(320, 640), scale: 1.3);
    await tester.tap(tab('Requests'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('tile-slots')), findsOneWidget);
    expectTilesWhole(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the Late filter keeps its empty text', (tester) async {
    await start(tester, coordinator);
    await tester.tap(find.byKey(const ValueKey('monitor-tile-lateOrMissed')));
    await tester.pumpAndSettle();
    final empty = find.text('Nothing late or missed. Every QC is on track.');
    expect(empty.evaluate().isNotEmpty || find.byType(MonitorCard).evaluate().isNotEmpty, isTrue);
  });

  testWidgets('time menu names what shows first', (tester) async {
    expect(officeTimeChoices, {'device': 'Automatic', 'pk': 'Pakistan time first', 'family': "Family's time first"});
    await start(tester, coordinator);
    await tester.tap(find.byTooltip('Which time shows first'));
    await tester.pumpAndSettle();
    for (final label in ['Show first', 'Automatic', 'Pakistan time first', "Family's time first"]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(find.text('This device'), findsNothing);
    await tester.tap(find.text('Pakistan time first'), warnIfMissed: false);
    await tester.pumpAndSettle();
    // Every time on a card names its place.
    for (final t in cardTimes(tester)) {
      expect(t, matches(RegExp(r'^\d{1,2}:\d{2} [AP]M PKT( · \d{1,2}:\d{2} [AP]M [A-Z][A-Za-z ]+)?$')));
    }
  });

  Future<void> openReports(WidgetTester tester, String which, {Size size = const Size(360, 780), double scale = 1.0}) async {
    await start(tester, sana, size: size, scale: scale);
    await tester.tap(tab('Reports'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(which).first);
    await tester.pumpAndSettle();
  }

  testWidgets('report rows use one date format', (tester) async {
    await openReports(tester, 'Daily');
    final titles = [
      for (final tile in tester.widgetList<ListTile>(find.descendant(of: find.byType(QcDailyReports), matching: find.byType(ListTile))))
        plain((tile.title! as Text).data!),
    ];
    expect(titles, isNotEmpty);
    final row = RegExp(r'^.+ · (Mon|Tue|Wed|Thu|Fri|Sat|Sun) \d{1,2} [A-Z][a-z]{2}, \d{1,2}:\d{2} [AP]M$');
    for (final t in titles) {
      expect(t, isNot(contains('Today')));
      expect(t, isNot(contains('Yesterday')));
      expect(t, matches(row));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('Write is one black pill', (tester) async {
    await openReports(tester, 'Daily');
    expect(find.byType(WritePill), findsWidgets);
    expect(find.byWidgetPredicate((w) => w is StatusPill && w.label == 'Write'), findsNothing);
    await tester.tap(find.text('Weekly'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Last week'));
    await tester.pumpAndSettle();
    expect(find.byType(WritePill), findsWidgets);
    expect(find.widgetWithText(FilledButton, 'Write'), findsNothing);
    // The weekly pill is the action: at least 44 px high to tap.
    expect(tester.getSize(find.byType(WritePill).first).height, greaterThanOrEqualTo(44));
    await tester.tap(find.byType(WritePill).first);
    await tester.pumpAndSettle();
    expect(find.textContaining('Weekly report · '), findsOneWidget);
  });

  for (final (size, scale) in [(const Size(360, 780), 1.0), (const Size(320, 640), 1.3)]) {
    testWidgets('weekly heading and switch fit at ${size.width.toInt()} x ${size.height.toInt()}, ${scale}x', (tester) async {
      await openReports(tester, 'Weekly', size: size, scale: scale);
      final heading = find.byKey(const ValueKey('weekly-heading'));
      final toggle = find.byKey(const ValueKey('weekly-switch'));
      expect(heading, findsOneWidget);
      expect(toggle, findsOneWidget);
      expect(tester.getTopLeft(toggle).dy, greaterThanOrEqualTo(tester.getBottomLeft(heading).dy));
      final p = tester.renderObject<RenderParagraph>(heading);
      expect(p.didExceedMaxLines, isFalse);
      // The last line is never one word alone.
      final text = plain(p.text.toPlainText());
      final words = <(String, double)>[];
      for (final m in RegExp(r'\S+').allMatches(text)) {
        final box = p.getBoxesForSelection(TextSelection(baseOffset: m.start, extentOffset: m.end)).first;
        words.add((m.group(0)!, box.top));
      }
      final lastTop = words.map((w) => w.$2).reduce((a, b) => a > b ? a : b);
      final last = [for (final w in words) if (w.$2 == lastTop) w.$1];
      expect(last.length, greaterThan(1), reason: 'last line: "${last.join(' ')}"');
      expect(tester.takeException(), isNull);
      // Daily fits too.
      await tester.tap(find.text('Daily'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
