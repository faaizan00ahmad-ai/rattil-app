// Walks every tab of every learning role (Parent, Learner, Teacher, QC,
// Coordinator, Admin), scrolls each to its end, on a 360 x 780 phone and on
// a 320 x 640 phone with 1.3x text, and fails on any layout error.
// SHOTS=1 RATTIL_SHOTS_DIR=<folder> also saves screenshots for a review.
import 'dart:io';
import 'dart:ui' as ui;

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
import 'shell_helpers.dart';

final shotKey = GlobalKey();
final out = Platform.environment['RATTIL_SHOTS_DIR'] ?? Directory.systemTemp.path;
final shots = Platform.environment['SHOTS'] == '1';

Future<void> _font(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await l.load();
}

Future<void> shot(WidgetTester t, String name) async {
  if (!shots) return;
  Directory(out).createSync(recursive: true);
  await t.runAsync(() async {
    final ro = t.renderObject<RenderRepaintBoundary>(find.byKey(shotKey));
    final image = await ro.toImage(pixelRatio: 1);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$out/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

const roles = [
  ('I am a Parent', 'Parent'),
  ('I am a Learner', 'Learner'),
  ('Staff', 'Quran Teacher'),
  ('Staff', 'QC'),
  ('Staff', 'Coordinator'),
  ('Admin', 'Admin'),
];

final problems = <String>[];

void main() {
  for (final (size, scale) in [(const Size(360, 780), 1.0), (const Size(320, 640), 1.3)]) {
    for (final (entry, role) in roles) {
      testWidgets('$role ${size.width.toInt()}w x$scale', (t) async {
        if (shots) {
          await t.runAsync(() async {
            await _font('Inter', ['assets/fonts/Inter-Regular.otf', 'assets/fonts/Inter-Medium.otf', 'assets/fonts/Inter-SemiBold.otf', 'assets/fonts/Inter-Bold.otf']);
            await _font('MaterialIcons', ['/opt/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']);
          });
        }
        t.view.physicalSize = size;
        t.view.devicePixelRatio = 1;
        t.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(t.view.reset);
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        final old = FlutterError.onError;
        final srcs = <String>[];
        FlutterError.onError = (d) {
          final txt = d.toString();
          final m = RegExp(r'file:///home/user/rattil-ui/app/(lib/[^\s:]+:\d+)').firstMatch(txt);
          srcs.add(m?.group(1) ?? '?');
          old?.call(d);
        };
        await t.pumpWidget(ProviderScope(
          overrides: [appDatabaseProvider.overrideWithValue(db)],
          child: RepaintBoundary(key: shotKey, child: const RattilApp()),
        ));
        await t.pumpAndSettle();
        if (entry.startsWith('I am')) {
          await t.ensureVisible(find.text(entry));
          await t.pumpAndSettle();
        }
        await tapWelcome(t, entry);
        await t.pumpAndSettle();
        await t.ensureVisible(find.text('Continue as $role'));
        await t.pumpAndSettle();
        await t.tap(find.text('Continue as $role'));
        await t.pumpAndSettle();
        await shot(t, '${role}_0home');
        void check(String where) {
          Object? e;
          while ((e = t.takeException()) != null) {
            problems.add('$role ${size.width.toInt()}w x$scale · $where: ${e.toString().split('\n').first} @ ${srcs.isEmpty ? '?' : srcs.removeAt(0)}');
          }
        }
        check('home');
        await enterClasses(t);
        // On a small phone with large text the Classes tile sits lower down.
        final tile = find.byKey(const ValueKey('home-tile-classes'), skipOffstage: false);
        if (tile.evaluate().isNotEmpty) {
          await t.dragUntilVisible(tile, find.byType(Scrollable).first, const Offset(0, -150), maxIteration: 40);
          await t.pumpAndSettle();
          await Scrollable.ensureVisible(t.element(tile), alignment: 0.4);
          await t.pumpAndSettle();
          await t.tap(tile);
          await t.pumpAndSettle();
        }
        check('enter classes');
        final bar = find.byType(PillNavBar);
        final items = bar.evaluate().isEmpty ? <PillNavItem>[] : t.widget<PillNavBar>(bar.first).items;
        for (final (n, item) in items.indexed) {
          final label = item.label;
          final byText = find.descendant(of: bar.first, matching: find.text(label));
          await t.tap(byText.evaluate().isNotEmpty ? byText.first : find.descendant(of: bar.first, matching: find.byIcon(item.icon)).first);
          await t.pumpAndSettle(const Duration(milliseconds: 100), EnginePhase.sendSemanticsUpdate, const Duration(seconds: 20));
          check(label);
          final tag = '${role}_${n + 1}${label.replaceAll(' ', '')}';
          if (scale == 1.0) await shot(t, '${tag}_a');
          // Scroll the page to its end.
          final scrolls = find.descendant(of: find.byType(Scaffold).first, matching: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down));
          if (scrolls.evaluate().isNotEmpty) {
            for (var k = 0; k < 6; k++) {
              await t.drag(scrolls.first, const Offset(0, -600), warnIfMissed: false);
              await t.pumpAndSettle();
            }
            check('$label scrolled');
            if (scale == 1.0) await shot(t, '${tag}_b');
          }
        }
        FlutterError.onError = old;
      });
    }
  }
  tearDownAll(() {
    expect(problems.toSet().toList(), isEmpty, reason: 'layout errors while walking the tabs');
  });
}
