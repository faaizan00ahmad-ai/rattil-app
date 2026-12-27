// R6-2: "The Quran search place is not fixed properly; it gets cut."
//
// The cause: in the Quran space the space's own page already keeps its
// content above the keyboard, and the Search tab's page did it again, so
// with the keyboard open the field was squeezed into a sliver and cut. Now
// the space hands its tabs no keyboard inset, and the field stays at the
// top while the results scroll under it.
import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/core/demo_people.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/features/companion/quran_extras.dart';
import 'package:rattil/features/reader/quran_audio.dart';
import 'package:rattil/features/reader/tasbeeh_screen.dart';
import 'package:rattil/shared/pill_nav_bar.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'shell_helpers.dart';

class _SilentPlayer implements AyahAudioPlayer {
  final _done = StreamController<void>.broadcast();
  final _playing = StreamController<bool>.broadcast();
  @override
  Stream<void> get completed => _done.stream;
  @override
  Stream<bool> get playingChanged => _playing.stream;
  @override
  Future<void> play(String url) async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> resume() async {}
  @override
  Future<void> stop() async {}
  @override
  Future<void> dispose() async {
    await _done.close();
    await _playing.close();
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> open(WidgetTester tester, Size size, double scale) async {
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
        ayahAudioPlayerFactoryProvider.overrideWithValue(_SilentPlayer.new),
        tasbeehClockProvider.overrideWithValue(() => DateTime(2027, 3, 1, 12)),
      ],
      child: const RattilApp(),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> signIn(WidgetTester tester) async {
    await openReaderSignIn(tester);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Email'), 'reader@rattil.demo');
    await tester.enterText(find.widgetWithText(TextField, 'Password'), demoPassword);
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();
  }

  /// The field and the results are whole and above the keyboard ([inset])
  /// and above [floor] (the top of the player bar, if any).
  void expectWhole(WidgetTester tester, Size size, double inset, {double? floor}) {
    final bottom = [size.height - inset, ?floor].reduce((a, b) => a < b ? a : b);
    final field = tester.getRect(find.byKey(const ValueKey('quran-search')));
    final results = tester.getRect(find.byKey(const ValueKey('quran-search-results')));
    expect(field.height, greaterThanOrEqualTo(48), reason: 'the field is whole');
    expect(field.top, greaterThanOrEqualTo(0));
    expect(field.bottom, lessThanOrEqualTo(bottom), reason: 'the field is above the keyboard and the bar');
    expect(field.right, lessThanOrEqualTo(size.width));
    expect(results.top, greaterThanOrEqualTo(field.bottom - 1), reason: 'results start under the field');
    expect(results.bottom, lessThanOrEqualTo(bottom + 0.5), reason: 'results end above the keyboard and the bar');
    expect(results.height, greaterThanOrEqualTo(60), reason: 'room for results under the field: $results');
    expect(tester.takeException(), isNull);
  }

  for (final (size, scale) in [(const Size(360, 780), 1.0), (const Size(320, 640), 1.3)]) {
    final tag = '${size.width.toInt()}x${size.height.toInt()} at ${scale}x';

    testWidgets('in the Quran space with the player bar, with and without the keyboard: nothing cut ($tag)', (tester) async {
      await open(tester, size, scale);
      await signIn(tester);
      await enterSpace(tester, 'quran');
      final c = ProviderScope.containerOf(tester.element(find.byType(PillNavBar)));
      await c.read(quranAudioProvider.notifier).start(2, 255);
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: find.byType(PillNavBar), matching: find.text('Search')));
      await tester.pumpAndSettle();
      final bar = find.byKey(const ValueKey('quran-player-bar'));
      expect(bar, findsOneWidget);
      expectWhole(tester, size, 0, floor: tester.getRect(bar).top);

      await tester.enterText(find.byKey(const ValueKey('quran-search')), '2:255');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expectWhole(tester, size, 0, floor: tester.getRect(bar).top);
      expect(find.byKey(const ValueKey('result-2-255')), findsOneWidget);

      // The keyboard covers 40% of the screen (the bars sit behind it).
      final inset = (size.height * 0.4).roundToDouble();
      tester.view.viewInsets = FakeViewPadding(bottom: inset);
      await tester.pumpAndSettle();
      expectWhole(tester, size, inset);
      expect(tester.getRect(find.byKey(const ValueKey('result-2-255'))).top, lessThan(size.height - inset),
          reason: 'the first result shows above the keyboard');

      // Scrolling the results keeps the field in place.
      final top = tester.getRect(find.byKey(const ValueKey('quran-search'))).top;
      await tester.drag(find.byKey(const ValueKey('quran-search-results')), const Offset(0, -200));
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byKey(const ValueKey('quran-search'))).top, top);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      await c.read(quranAudioProvider.notifier).stop();
      await tester.pumpAndSettle();
    });

    testWidgets('pushed alone, with and without the keyboard: nothing cut ($tag)', (tester) async {
      await open(tester, size, scale);
      await signIn(tester);
      final nav = Navigator.of(tester.element(find.byTooltip('Profile')));
      unawaited(nav.push(MaterialPageRoute<void>(builder: (_) => const QuranSearchScreen(initial: 'Yaseen'))));
      await tester.pumpAndSettle();
      expectWhole(tester, size, 0);
      final inset = (size.height * 0.4).roundToDouble();
      tester.view.viewInsets = FakeViewPadding(bottom: inset);
      await tester.pumpAndSettle();
      expectWhole(tester, size, inset);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
    });
  }
}
