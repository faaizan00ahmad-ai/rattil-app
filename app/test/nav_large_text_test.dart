import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/shared/pill_nav_bar.dart';
import 'package:rattil/shared/role_shell.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'shell_helpers.dart';

/// B-280 (R4-7): the bottom bar keeps whole words on one line with large
/// text, staff reach Quran, Prayer and Dhikr from the app bar, and the demo
/// banner is one line. Nothing here depends on the time of day.
Future<void> _font(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await l.load();
}

void main() {
  // The app's own font, so labels are measured as a phone draws them (the
  // test font sets every letter a full square wide).
  setUpAll(() => _font('Inter', [
        'assets/fonts/Inter-Regular.otf',
        'assets/fonts/Inter-Medium.otf',
        'assets/fonts/Inter-SemiBold.otf',
        'assets/fonts/Inter-Bold.otf',
      ]));
  setUp(() => SharedPreferences.setMockInitialValues({}));

  const roles = [
    ('I am a Parent', 'Parent'),
    ('I am a Learner', 'Learner'),
    ('Staff', 'Quran Teacher'),
    ('Staff', 'QC'),
    ('Staff', 'Coordinator'),
    ('Admin', 'Admin'),
  ];

  /// Signs in as the demo [role] from the welcome screen on a [size] phone
  /// with [scale] text, and opens the role's own tabs.
  Future<void> signIn(WidgetTester t, String entry, String role, {Size size = const Size(320, 640), double scale = 1.3}) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await t.pumpWidget(ProviderScope(overrides: [appDatabaseProvider.overrideWithValue(db)], child: const RattilApp()));
    await t.pumpAndSettle();
    if (entry.startsWith('I am')) {
      await t.ensureVisible(find.text(entry));
      await t.pumpAndSettle();
    }
    await tapWelcome(t, entry);
    // With 2x text the account list is long: lower accounts are built once
    // scrolled to.
    final go = find.text('Continue as $role');
    if (go.evaluate().isEmpty) await t.scrollUntilVisible(go, 150, scrollable: find.byType(Scrollable).first);
    await t.ensureVisible(go);
    await t.pumpAndSettle();
    await t.tap(find.text('Continue as $role'));
    await t.pumpAndSettle();
    // Parent and Learner open on Home: go into Classes for their tabs.
    final tile = find.byKey(const ValueKey('home-tile-classes'), skipOffstage: false);
    if (tile.evaluate().isNotEmpty) {
      await t.dragUntilVisible(tile, find.byType(Scrollable).first, const Offset(0, -150), maxIteration: 40);
      await t.pumpAndSettle();
      await Scrollable.ensureVisible(t.element(tile), alignment: 0.4);
      await t.pumpAndSettle();
      await t.tap(tile);
      await t.pumpAndSettle();
    }
  }

  /// The height of [p]'s text set on a single line.
  double oneLineHeight(RenderParagraph p) {
    final one = TextPainter(text: p.text, textDirection: TextDirection.ltr, textScaler: p.textScaler, maxLines: 1)..layout();
    final h = one.height;
    one.dispose();
    return h;
  }

  /// Every label in the bar is laid out on one line, whole: one line high,
  /// not over its line limit, and as wide as its words (nothing clipped).
  void expectLabelsOnOneLine(WidgetTester t, String role) {
    final bar = find.byType(PillNavBar);
    expect(bar, findsOneWidget, reason: '$role has a bottom bar');
    final items = t.widget<PillNavBar>(bar).items;
    expect(items.length, greaterThanOrEqualTo(2));
    // Every label shows, not only the chosen one.
    expect(t.widget<NavigationBar>(find.descendant(of: bar, matching: find.byType(NavigationBar))).labelBehavior,
        isNot(NavigationDestinationLabelBehavior.onlyShowSelected),
        reason: '$role shows every label');
    for (final item in items) {
      final text = find.descendant(of: bar, matching: find.text(item.label));
      expect(text, findsWidgets, reason: '$role: "${item.label}" is in the bar');
      for (final e in text.evaluate()) {
        final p = t.renderObject<RenderParagraph>(find.byWidget(e.widget).first);
        expect(p.didExceedMaxLines, isFalse, reason: '$role: "${item.label}" is over one line');
        expect(p.size.height, closeTo(oneLineHeight(p), 0.5), reason: '$role: "${item.label}" is one line high');
        expect(p.getMaxIntrinsicWidth(double.infinity), lessThanOrEqualTo(p.size.width + 0.5),
            reason: '$role: "${item.label}" is cut');
      }
    }
  }

  group("every role's bottom-bar labels stay on one line at 1.3x text", () {
    for (final (entry, role) in roles) {
      testWidgets(role, (t) async {
        await signIn(t, entry, role);
        expectLabelsOnOneLine(t, role);
        expect(t.takeException(), isNull, reason: role);
      });
    }
  });

  // The same at 360 x 780 with 1x text, and on the small phone at 1.5x and 2x.
  for (final (size, scale) in [(const Size(360, 780), 1.0), (const Size(320, 640), 1.5), (const Size(320, 640), 2.0)]) {
    group('bar labels at ${size.width.toInt()} x ${size.height.toInt()}, ${scale}x', () {
      for (final (entry, role) in roles) {
        testWidgets(role, (t) async {
          await signIn(t, entry, role, size: size, scale: scale);
          expectLabelsOnOneLine(t, role);
          expect(t.takeException(), isNull, reason: role);
        });
      }
    });
  }

  testWidgets('the bar measures at the phone text size, clamped at 1.15x', (t) async {
    // The Learner's five tabs on a 320 px phone.
    const learner = ['Today', 'Homework', 'Progress', 'Timetable', 'Messages'];
    final plain = PillNavBar.fit(learner, 320);
    final large = PillNavBar.fit(learner, 320, textScaler: const TextScaler.linear(1.15));
    expect(plain.fits, isTrue);
    // At 1.15x they do not fit even at 11 px with the smallest margin.
    expect(large.fits, isFalse);
    expect(large.size, 11);
    // On a real bar the labels step down towards 1x and all stay shown.
    t.view.physicalSize = const Size(320, 640);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        bottomNavigationBar: PillNavBar(
          items: [for (final l in learner) PillNavItem(label: l, icon: Icons.circle_outlined)],
          selected: 0,
          onSelect: (_) {},
        ),
      ),
    ));
    await t.pumpAndSettle();
    expect(t.widget<NavigationBar>(find.byType(NavigationBar)).labelBehavior, isNot(NavigationDestinationLabelBehavior.onlyShowSelected));
    final shown = t.renderObject<RenderParagraph>(find.text('Timetable'));
    expect(shown.textScaler.scale(10), inInclusiveRange(10, 11.5));
    expect(shown.getMaxIntrinsicWidth(double.infinity), lessThanOrEqualTo(shown.size.width + 0.5));
    expect(t.takeException(), isNull);
  });

  testWidgets('labels too wide even at 1x: only the chosen one shows, never above 1.15x', (t) async {
    final wide = PillNavBar.fit(['Allotments', 'Complaints', 'Timetables', 'Messages', 'Homework', 'Overviews'], 320);
    expect(wide.fits, isFalse);
    t.view.physicalSize = const Size(320, 640);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        bottomNavigationBar: PillNavBar(
          items: const [
            PillNavItem(label: 'Allotments', icon: Icons.event),
            PillNavItem(label: 'Complaints', icon: Icons.report),
            PillNavItem(label: 'Timetables', icon: Icons.schedule),
            PillNavItem(label: 'Messages', icon: Icons.chat),
            PillNavItem(label: 'Homework', icon: Icons.book),
            PillNavItem(label: 'Overviews', icon: Icons.home),
          ],
          selected: 0,
          onSelect: (_) {},
        ),
      ),
    ));
    await t.pumpAndSettle();
    final nav = t.widget<NavigationBar>(find.byType(NavigationBar));
    expect(nav.labelBehavior, NavigationDestinationLabelBehavior.onlyShowSelected);
    final label = t.renderObject<RenderParagraph>(find.text('Allotments'));
    expect(label.textScaler.scale(10), closeTo(11.5, 0.01), reason: 'the bar clamps text at 1.15x');
    // The chosen label is drawn whole, not clipped to its place.
    expect(t.widget<DefaultTextStyle>(find.ancestor(of: find.text('Allotments'), matching: find.byType(DefaultTextStyle)).first).overflow,
        TextOverflow.visible);
    expect(t.takeException(), isNull);
  });

  testWidgets('staff open Quran, Prayer and Dhikr from the app bar', (t) async {
    await signIn(t, 'Staff', 'Quran Teacher', size: const Size(360, 780), scale: 1.0);
    Finder bar(String label) => find.descendant(of: find.byType(NavigationBar), matching: find.text(label));
    expect(bar('Today'), findsOneWidget);
    expect(find.text('Quran · Prayer · Dhikr'), findsNothing);
    expect(find.byKey(const ValueKey('staff-companion-pill')), findsNothing);
    final button = find.byTooltip('Quran, Prayer and Dhikr');
    expect(button, findsOneWidget);
    // Before the bell.
    expect(t.getCenter(button).dx, lessThan(t.getCenter(find.byTooltip('Notifications')).dx));
    await t.tap(button);
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('back-to-work')), findsOneWidget);
    expect(bar('Read'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('back-to-work')));
    await t.pumpAndSettle();
    expect(bar('Today'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  for (final scale in [1.0, 1.3, 2.0]) {
    testWidgets('the demo banner is one line at ${scale}x text', (t) async {
      await signIn(t, 'Staff', 'Quran Teacher', scale: scale);
      final banner = find.byType(DemoBanner);
      expect(banner, findsOneWidget);
      final text = find.descendant(of: banner, matching: find.text('Demo: sample data, nothing is saved'));
      expect(text, findsOneWidget);
      final w = t.widget<Text>(text);
      expect((w.maxLines, w.overflow), (1, TextOverflow.ellipsis));
      final p = t.renderObject<RenderParagraph>(text);
      expect(p.size.height, closeTo(oneLineHeight(p), 0.5));
      expect(t.takeException(), isNull);
    });
  }
}
