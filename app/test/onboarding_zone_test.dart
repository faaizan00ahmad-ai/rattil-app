import 'package:clock/clock.dart' as package_clock;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/core/clock.dart';
import 'package:rattil/core/domain.dart';
import 'package:rattil/core/roles.dart';
import 'package:rattil/core/session.dart';
import 'package:rattil/core/theme.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/features/parent/onboarding/onboarding_controller.dart';
import 'package:rattil/features/parent/onboarding/onboarding_screen.dart';

/// R5-11 (B-404): the parent confirms their home time zone at sign-up. The
/// phone's zone is given through the controller, not the platform.
void main() {
  // Zones are compared on a fixed date (time rules change: British Columbia
  // keeps -7 all year from November 2026).
  package_clock.Clock? saved;
  setUp(() {
    saved = debugClockOverride;
    debugSetClock(package_clock.Clock.fixed(DateTime.utc(2027, 1, 15, 12)));
  });
  tearDown(() => debugSetClock(saved));

  const parent = AppUser(id: 'demo-parent-new', name: 'Fatima Khan', role: AppRole.parent, demo: true);
  const check = 'Check this is where you live. Class times use it.';

  Future<ProviderContainer> host(WidgetTester tester,
      {String? phoneZone, Country? country, Size size = const Size(360, 780), double scale = 1.0}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final container = ProviderContainer(overrides: [
      appDatabaseProvider.overrideWithValue(db),
      initialUserProvider.overrideWithValue(parent),
    ]);
    addTearDown(container.dispose);
    final ctrl = container.read(onboardingProvider.notifier);
    if (country != null) ctrl.setCountry(country);
    if (phoneZone != null) ctrl.setPhoneZone(phoneZone);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: RattilTheme.light(),
        builder: (context, child) =>
            MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
        home: const OnboardingScreen(),
      ),
    ));
    await tester.pumpAndSettle();
    return container;
  }

  String place(WidgetTester tester) => tester.widget<Text>(find.byKey(const ValueKey('home-zone-place'))).data!;

  Future<void> showZoneRow(WidgetTester tester) async {
    await tester.dragUntilVisible(find.text('Change'), find.byType(Scrollable).first, const Offset(0, -150));
    await tester.pumpAndSettle();
  }

  testWidgets('US with a Pacific phone preselects Los Angeles', (tester) async {
    final c = await host(tester, phoneZone: 'America/Los_Angeles', country: Country.us);
    await showZoneRow(tester);
    expect(find.text('Home time zone'), findsOneWidget);
    expect(place(tester), 'Los Angeles');
    expect(find.text(check), findsNothing);
    expect(c.read(onboardingProvider).timezone, 'America/Los_Angeles');
  });

  testWidgets('an unknown zone preselects the country\'s first zone, with the check line', (tester) async {
    final c = await host(tester, phoneZone: 'Not/AZone', country: Country.ca);
    await showZoneRow(tester);
    expect(place(tester), "St. John's");
    expect(find.text(check), findsOneWidget);
    expect(c.read(onboardingProvider).timezone, 'America/St_Johns');
  });

  testWidgets('Change lists the country\'s zones', (tester) async {
    final c = await host(tester, phoneZone: 'Asia/Karachi', country: Country.us);
    await showZoneRow(tester);
    expect(place(tester), 'New York');
    expect(find.text(check), findsOneWidget);
    await tester.tap(find.text('Change'));
    await tester.pumpAndSettle();
    for (final label in ['New York (Eastern)', 'Chicago (Central)', 'Denver (Mountain)', 'Phoenix (Arizona)',
        'Los Angeles (Pacific)', 'Anchorage (Alaska)', 'Honolulu (Hawaii)']) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(find.text('Toronto (Eastern)'), findsNothing);
    await tester.tap(find.text('Denver (Mountain)'));
    await tester.pumpAndSettle();
    expect(place(tester), 'Denver');
    expect(find.text(check), findsNothing, reason: 'the parent chose it');
    // The chosen zone is the one submit sends.
    expect(c.read(onboardingProvider).timezone, 'America/Denver');
  });

  testWidgets('switching country follows', (tester) async {
    final c = await host(tester, phoneZone: 'US/Pacific');
    await showZoneRow(tester);
    // GB first: the phone is not in the UK, so London with the check line.
    expect(place(tester), 'London');
    expect(find.text(check), findsOneWidget);
    await tester.tap(find.text('United States'));
    await tester.pumpAndSettle();
    expect(place(tester), 'Los Angeles');
    expect(find.text(check), findsNothing);
    await tester.tap(find.text('Canada'));
    await tester.pumpAndSettle();
    expect(place(tester), "St. John's");
    expect(find.text(check), findsOneWidget);
    await tester.tap(find.text('Ireland'));
    await tester.pumpAndSettle();
    expect(place(tester), 'Dublin');
    expect(c.read(onboardingProvider).timezone, 'Europe/Dublin');
  });

  testWidgets('QA-R5-08 a zone of the country with its own time is kept and shown first in Change', (tester) async {
    // Adak (Aleutian Islands) has no listed zone with its time all year, so
    // the phone's zone is kept.
    final c = await host(tester, phoneZone: 'America/Adak', country: Country.us);
    await showZoneRow(tester);
    expect(place(tester), 'Adak');
    expect(find.text(check), findsNothing);
    expect(c.read(onboardingProvider).timezone, 'America/Adak');
    await tester.tap(find.text('Change'));
    await tester.pumpAndSettle();
    expect(find.text('Adak (this phone)'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.dragUntilVisible(find.text('Honolulu (Hawaii)'), find.byType(Scrollable).last, const Offset(0, -150));
    await tester.tap(find.text('Honolulu (Hawaii)'));
    await tester.pumpAndSettle();
    expect(place(tester), 'Honolulu');
    expect(c.read(onboardingProvider).timezone, 'Pacific/Honolulu');
  });

  test('QA-R5-08 zones of the country with the time of a listed zone take that zone', () {
    expect(zoneFor(Country.ca, 'America/Moncton'), 'America/Halifax');
    expect(zoneFor(Country.ca, 'America/Glace_Bay'), 'America/Halifax');
    expect(zoneFor(Country.ca, 'America/Swift_Current'), 'America/Regina');
    expect(zoneFor(Country.ca, 'America/Whitehorse'), 'America/Vancouver', reason: 'both keep -7 all year');
    expect(zoneFor(Country.ca, 'America/Montreal'), 'America/Toronto');
    expect(zoneFor(Country.us, 'America/Boise'), 'America/Denver');
    expect(zoneFor(Country.us, 'America/Detroit'), 'America/New_York');
    expect(zoneFor(Country.us, 'America/Indiana/Knox'), 'America/Chicago');
    expect(zoneFor(Country.us, 'America/Indianapolis'), 'America/New_York');
    expect(zoneFor(Country.us, 'America/Adak'), 'America/Adak', reason: 'Aleutian time is its own');
    expect(zoneFor(Country.gb, 'Europe/Belfast'), 'Europe/London');
    expect(zoneChoices(Country.us, 'America/Adak').first.id, 'America/Adak');
    expect(zoneChoices(Country.us, 'America/Boise').first.id, 'America/New_York');
    expect(zoneChoices(Country.ca, 'Asia/Karachi'), countryZones[Country.ca]);
  });

  testWidgets('a UK phone in London shows London with no check line', (tester) async {
    await host(tester, phoneZone: 'Europe/London');
    await showZoneRow(tester);
    expect(place(tester), 'London');
    expect(find.text(check), findsNothing);
    expect(find.textContaining('Time zone:'), findsNothing);
  });

  test('`US/Pacific` maps to America/Los_Angeles in Dart', () {
    expect(canonicalZone('US/Pacific'), 'America/Los_Angeles');
    expect(canonicalZone('Canada/Pacific'), 'America/Vancouver');
    expect(canonicalZone('Canada/Newfoundland'), 'America/St_Johns');
    expect(canonicalZone('GB'), 'Europe/London');
    expect(canonicalZone('Eire'), 'Europe/Dublin');
    expect(canonicalZone('Europe/Kiev'), 'Europe/Kyiv');
    expect(canonicalZone(' America/Chicago '), 'America/Chicago');
    expect(zoneFor(Country.us, canonicalZone('US/Pacific')), 'America/Los_Angeles');
    // QA-R5-08: a zone of another country takes the listed zone with the
    // same time now, else the first (on the fixed date British Columbia
    // keeps -7 all year, Los Angeles is at -8).
    expect(zoneFor(Country.ca, canonicalZone('US/Pacific')), 'America/St_Johns');
    expect(zoneFor(Country.us, 'America/Tijuana'), 'America/Los_Angeles');
    expect(zoneFor(Country.ca, 'Asia/Karachi'), 'America/St_Johns');
    expect(zonePlace('America/Vancouver'), 'Vancouver');
  });

  for (final (size, scale) in [(const Size(360, 780), 1.0), (const Size(320, 640), 1.3)]) {
    testWidgets('fits ${size.width.toInt()} x ${size.height.toInt()} at ${scale}x', (tester) async {
      await host(tester, phoneZone: 'Not/AZone', country: Country.ca, size: size, scale: scale);
      await showZoneRow(tester);
      expect(find.text(check), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Change'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.dragUntilVisible(find.text('Vancouver (Pacific)'), find.byType(Scrollable).last, const Offset(0, -150));
      await tester.tap(find.text('Vancouver (Pacific)'));
      await tester.pumpAndSettle();
      expect(place(tester), 'Vancouver');
      expect(tester.takeException(), isNull);
    });
  }
}
