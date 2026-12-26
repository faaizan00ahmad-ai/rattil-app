import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/core/clock.dart';
import 'package:rattil/core/theme.dart';
import 'package:rattil/data/companion/companion_prefs.dart';
import 'package:rattil/data/companion/companion_repository.dart';
import 'package:rattil/data/companion/fajr_alarm.dart';
import 'package:rattil/data/companion/fajr_alarm_controller.dart';
import 'package:rattil/data/companion/fajr_alarm_ring.dart';
import 'package:rattil/data/companion/prayer_alerts.dart';
import 'package:rattil/data/companion/prayer_location.dart';
import 'package:rattil/data/reader_repository.dart';
import 'package:rattil/features/companion/companion_home_screen.dart';
import 'package:rattil/features/companion/fajr_alarm/fajr_alarm_card.dart';
import 'package:rattil/features/companion/fajr_alarm/fajr_alarm_screen.dart';
import 'package:rattil/features/companion/fajr_alarm/wake_vision.dart';
import 'package:rattil/features/companion/prayer_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A Fajr alarm already set up (or not), without the phone.
class FixedAlarm extends FajrAlarmController {
  FixedAlarm(this.initial);
  final FajrAlarmState initial;
  @override
  FajrAlarmState build() => initial;
}

void main() {
  // Midday the day before, in the phone's own time zone; the ring is
  // built from it, so the test reads the same at any time of day.
  final now = DateTime(2027, 1, 1, 12);
  final ring = DateTime(2027, 1, 2, 5, 12);
  final on = FajrAlarmState(settings: const FajrAlarmSettings(armed: true), scheduled: [ring.toUtc()], loaded: true);
  const off = FajrAlarmState(loaded: true);
  late Clock? before;

  setUp(() {
    before = debugClockOverride;
    debugSetClock(Clock(() => now));
  });
  tearDown(() => debugSetClock(before));

  Future<void> pump(
    WidgetTester tester,
    Widget screen, {
    FajrAlarmState state = off,
    Map<String, Object> prefs = const {},
    Size size = const Size(360, 780),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    SharedPreferences.setMockInitialValues(prefs);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          fajrAlarmSupportedProvider.overrideWithValue(true),
          fajrAlarmProvider.overrideWith(() => FixedAlarm(state)),
          fajrRingerProvider.overrideWithValue(SilentRinger()),
          fajrPermissionsProvider.overrideWithValue(() async {}),
          myCompanionProvider.overrideWith((ref) async => const Companion(sections: {CompanionSection.prayer, CompanionSection.hijri}, readSide: ReadSide.demoDefault)),
          prayerAlertSchedulerProvider.overrideWithValue(InAppOnlyAlertScheduler()),
          locateProvider.overrideWithValue(() async => const LocateResult.failed(LocateFailure.unavailable)),
        ],
        child: MaterialApp(theme: RattilTheme.light(), home: screen),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('Prayer › Times', () {
    testWidgets('off: the card says what it does and offers "Set it up", near the top', (tester) async {
      await pump(tester, const PrayerTimesScreen());
      final card = find.byKey(const ValueKey('fajr-alarm-card'));
      expect(card, findsOneWidget);
      expect(find.descendant(of: card, matching: find.text('Fajr alarm')), findsOneWidget);
      expect(find.text('Wakes you until you take your wake-up photo'), findsOneWidget);
      expect(find.byKey(const ValueKey('fajr-card-setup')), findsOneWidget);
      expect(find.byKey(const ValueKey('fajr-card-status')), findsNothing);
      // Right under the next prayer, on the first screen.
      final nextPrayer = tester.getRect(find.byKey(const ValueKey('next-prayer-card')));
      expect(tester.getRect(card).top, greaterThanOrEqualTo(nextPrayer.bottom));
      expect(tester.getRect(card).bottom, lessThan(780));
      // The pill is black, not a colour.
      final pill = tester.widget<FilledButton>(find.byKey(const ValueKey('fajr-card-setup')));
      final bg = pill.style?.backgroundColor?.resolve({}) ?? Theme.of(tester.element(card)).filledButtonTheme.style!.backgroundColor!.resolve({});
      expect(bg, RattilColors.ink);
      expect(tester.takeException(), isNull);
    });

    testWidgets('on: the card shows when it rings next', (tester) async {
      await pump(tester, const PrayerTimesScreen(), state: on);
      expect(find.byKey(const ValueKey('fajr-card-setup')), findsNothing);
      expect(tester.widget<Text>(find.byKey(const ValueKey('fajr-card-status'))).data, 'On · tomorrow 5:12 AM');
    });

    testWidgets('tapping the card or "Set it up" opens the Fajr alarm', (tester) async {
      await pump(tester, const PrayerTimesScreen());
      await tester.tap(find.byKey(const ValueKey('fajr-card-setup')));
      await tester.pumpAndSettle();
      expect(find.byType(FajrAlarmScreen), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Wakes you until you take your wake-up photo'));
      await tester.pumpAndSettle();
      expect(find.byType(FajrAlarmScreen), findsOneWidget);
    });

    testWidgets('the Week view keeps the card too', (tester) async {
      await pump(tester, const PrayerTimesScreen(), state: on);
      await tester.tap(find.byKey(const ValueKey('view-week')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.byKey(const ValueKey('fajr-alarm-card')), 200, scrollable: find.byType(Scrollable).first);
      expect(find.byKey(const ValueKey('fajr-card-status')), findsOneWidget);
    });
  });

  group('the companion home', () {
    const hub = Scaffold(body: CompanionHub());

    testWidgets('on: a badge under the next prayer', (tester) async {
      await pump(tester, hub, state: on);
      final badge = find.byKey(const ValueKey('today-fajr-alarm'));
      expect(badge, findsOneWidget);
      expect(find.descendant(of: badge, matching: find.text('Fajr alarm · tomorrow 5:12 AM')), findsOneWidget);
      expect(find.byKey(const ValueKey('fajr-alarm-hint')), findsNothing);
    });

    testWidgets('off: a one-line hint that opens the alarm', (tester) async {
      await pump(tester, hub);
      expect(find.byKey(const ValueKey('today-fajr-alarm')), findsNothing);
      expect(find.byKey(const ValueKey('fajr-alarm-hint')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('fajr-hint-open')));
      await tester.pumpAndSettle();
      expect(find.byType(FajrAlarmScreen), findsOneWidget);
    });

    testWidgets('the hint can be closed, and stays closed', (tester) async {
      await pump(tester, hub);
      await tester.tap(find.byKey(const ValueKey('fajr-hint-close')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('fajr-alarm-hint')), findsNothing);
      expect((await SharedPreferences.getInstance()).getBool(FajrHintHidden.key), isTrue);
      await tester.pumpWidget(const SizedBox());
      await pump(tester, hub, prefs: {FajrHintHidden.key: true});
      expect(find.byKey(const ValueKey('fajr-alarm-hint')), findsNothing);
    });

    testWidgets('no hint or card where the phone has no alarm (the web)', (tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          fajrAlarmSupportedProvider.overrideWithValue(false),
          fajrAlarmProvider.overrideWith(() => FixedAlarm(on)),
        ],
        child: MaterialApp(
          theme: RattilTheme.light(),
          home: const Scaffold(body: Column(children: [FajrAlarmCard(), FajrAlarmHint(), FajrAlarmBadge()])),
        ),
      ));
      expect(find.byKey(const ValueKey('fajr-alarm-card')), findsNothing);
      expect(find.byKey(const ValueKey('today-fajr-alarm')), findsNothing);
    });
  });

  group('fits a small phone at large text (320 x 640, 1.3x)', () {
    for (final (name, state) in [('off', off), ('on', on)]) {
      testWidgets('Prayer › Times, $name', (tester) async {
        await pump(tester, const PrayerTimesScreen(), state: state, size: const Size(320, 640), textScale: 1.3);
        await tester.scrollUntilVisible(find.byKey(const ValueKey('fajr-alarm-card')), 100, scrollable: find.byType(Scrollable).first);
        expect(tester.takeException(), isNull);
        final card = tester.getRect(find.byKey(const ValueKey('fajr-alarm-card')));
        expect(card.right, lessThanOrEqualTo(320));
        final line = find.byKey(ValueKey(state.settings.armed ? 'fajr-card-status' : 'fajr-card-setup'));
        expect(tester.getRect(line).right, lessThanOrEqualTo(card.right));
      });

      testWidgets('home, $name', (tester) async {
        await pump(tester, hub(), state: state, size: const Size(320, 640), textScale: 1.3);
        expect(tester.takeException(), isNull);
        expect(find.byKey(ValueKey(state.settings.armed ? 'today-fajr-alarm' : 'fajr-alarm-hint')), findsOneWidget);
      });
    }
  });
}

Widget hub() => const Scaffold(body: CompanionHub());
