import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/core/roles.dart';
import 'package:rattil/core/session.dart';
import 'package:rattil/data/class_item.dart';
import 'package:rattil/data/companion/companion_repository.dart';
import 'package:rattil/data/companion/hadith_library.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/data/donations_repository.dart';
import 'package:rattil/data/reader_repository.dart';
import 'package:rattil/data/scholars_repository.dart';
import 'package:rattil/features/reader/adhkar_data.dart';
import 'package:rattil/features/companion/fajr_alarm/fajr_alarm_card.dart';
import 'package:rattil/features/companion/hadith_library_screen.dart';
import 'package:rattil/features/companion/qibla_screen.dart';
import 'package:rattil/features/reader/adhkar_screens.dart';
import 'package:rattil/shared/home_front.dart';
import 'package:rattil/shared/pill_nav_bar.dart';
import 'package:rattil/shared/role_shell.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'shell_helpers.dart';

/// The Home front (Parent, Learner, Reader), its Quran, Prayer, Dhikr and
/// Classes spaces, the Scholars and Donate tiles, and the staff companion button. Runs on a 360 x 780 phone.
/// Times in the unit tests are built around a fixed local day, so nothing
/// depends on when the tests run.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  const parent = AppUser(id: 'demo-parent', name: 'Ahmed Khan', role: AppRole.parent, demo: true);
  const teacher = AppUser(id: 'demo-teacher', name: 'Ustadha Amina', role: AppRole.teacher, demo: true);

  Future<void> start(WidgetTester tester, AppUser user, {List<Override> overrides = const []}) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        initialUserProvider.overrideWithValue(user),
        // The Hadith tab stays built in the Dhikr space; a small index keeps
        // the bundled one (read off the test clock) from loading forever.
        hadithIndexProvider.overrideWith((ref) async => const HadithIndex(commit: 'test', books: [])),
        ...overrides,
      ],
      child: const RattilApp(),
    ));
    await tester.pumpAndSettle();
  }

  Finder bar(String label) => find.descendant(of: find.byType(NavigationBar), matching: find.text(label));
  int selected() => find.byType(NavigationBar).evaluate().single.widget is NavigationBar
      ? (find.byType(NavigationBar).evaluate().single.widget as NavigationBar).selectedIndex
      : -1;

  group('live tile lines', () {
    // A fixed local day: Wed 23 Dec 2026.
    final day = DateTime(2026, 12, 23);
    ClassItem c(String name, DateTime start, {String status = 'scheduled'}) => ClassItem(
        id: 'c-$name', studentName: '$name Khan', course: 'Nazra', startsAt: start, endsAt: start.add(const Duration(minutes: 30)), status: status);

    test('the next class names the learner, the time and the day', () {
      final now = day.add(const Duration(hours: 15));
      final evening = c('Aisha', day.add(const Duration(hours: 19, minutes: 30)));
      expect(nextClassLine([evening], now), 'Aisha · 7:30 PM tonight');
      expect(nextClassLine([c('Yusuf', day.add(const Duration(hours: 16)))], now), 'Yusuf · 4:00 PM today');
      expect(nextClassLine([c('Yusuf', day.add(const Duration(days: 1, hours: 16)))], now), 'Yusuf · 4:00 PM tomorrow');
      expect(nextClassLine([c('Yusuf', day.add(const Duration(days: 2, hours: 16)))], now), 'Yusuf · 4:00 PM Fri');
      // A learner sees their course, not their own name.
      expect(nextClassLine([evening], now, own: true), 'Nazra · 7:30 PM tonight');
    });

    test('a running class says now; ended and cancelled classes are skipped', () {
      final now = day.add(const Duration(hours: 19, minutes: 40));
      final running = c('Aisha', day.add(const Duration(hours: 19, minutes: 30)));
      final ended = c('Maryam', day.add(const Duration(hours: 18)));
      expect(nextClassLine([ended, running], now), 'Aisha · now');
      expect(nextClassLine([ended], now), isNull);
      expect(nextClassLine([c('Yusuf', day.add(const Duration(hours: 21)), status: 'cancelled')], now), isNull);
    });

    test('the adhkar line follows the part of the day and what is left', () {
      Dhikr d(int i, int count) => Dhikr(
          order: i, arabic: 'x', transliteration: 'x', translation: 'x', count: count, countLabel: '', source: '', virtue: '', type: 0);
      final adhkar = Adhkar([
        AdhkarCategory(id: 'morning', title: 'Morning adhkar', subtitle: '', items: [d(0, 1), d(1, 3)]),
        AdhkarCategory(id: 'evening', title: 'Evening adhkar', subtitle: '', items: [d(0, 1), d(1, 3), d(2, 1)]),
      ]);
      const none = AdhkarProgress();
      expect(adhkarLine(adhkar, none, day.add(const Duration(hours: 7))), 'Morning · 2 left');
      expect(adhkarLine(adhkar, none, day.add(const Duration(hours: 18))), 'Evening · 3 left');
      const some = AdhkarProgress(counts: {'evening:0': 1, 'evening:1': 3});
      expect(adhkarLine(adhkar, some, day.add(const Duration(hours: 18))), 'Evening · 1 left');
      const all = AdhkarProgress(counts: {'evening:0': 1, 'evening:1': 3, 'evening:2': 1});
      expect(adhkarLine(adhkar, all, day.add(const Duration(hours: 18))), 'Evening · all done');
      // Not reviewed yet (no items): no line.
      expect(adhkarLine(const Adhkar([AdhkarCategory(id: 'evening', title: 'Evening', subtitle: '', items: [])]), none,
          day.add(const Duration(hours: 18))), isNull);
    });
  });

  testWidgets('a parent opens on Home: greeting, next prayer and six tiles with lines', (tester) async {
    await start(tester, parent);
    expect(find.text('Assalamu alaikum'), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const ValueKey('home-name'))).data, 'Ahmed');
    expect(find.byKey(const ValueKey('home-next-prayer')), findsOneWidget);
    expect(find.textContaining('Next prayer'), findsOneWidget);
    // With no class coming up, the six tiles fit above the bar without
    // scrolling; a Next class card pushes the lower row down.
    if (find.byKey(const ValueKey('home-next-class')).evaluate().isEmpty) {
      final barTop = tester.getTopLeft(find.byType(NavigationBar)).dy;
      expect(tester.getBottomLeft(find.byKey(const ValueKey('home-tile-donate'))).dy, lessThanOrEqualTo(barTop));
    } else {
      await tester.scrollUntilVisible(find.byKey(const ValueKey('home-tile-donate')), 200,
          scrollable: find.byType(Scrollable).first);
    }
    for (final t in ['classes', 'quran', 'prayer', 'dhikr', 'scholars', 'donate']) {
      expect(find.byKey(ValueKey('home-tile-$t')), findsOneWidget, reason: t);
    }
    expect(find.byKey(const ValueKey('home-tile-qibla')), findsNothing, reason: 'Qibla is inside Prayer');
    Finder line(String tile, Pattern text) =>
        find.descendant(of: find.byKey(ValueKey('home-tile-$tile')), matching: find.textContaining(text));
    expect(line('classes', 'My classes'), findsOneWidget);
    expect(line('quran', 'Start reading'), findsOneWidget);
    expect(line('dhikr', RegExp(r'^(Morning|Evening) · ')), findsOneWidget);
    expect(line('prayer', RegExp(r'^\S+ \d\d:\d\d · in ')), findsOneWidget);
    expect(line('scholars', 'Ask a question or book a call'), findsOneWidget);
    expect(line('donate', 'Sadaqah, water, feed the poor'), findsOneWidget);
    // The Home bar: Home, Quran, Prayer, Dhikr, Classes. No book icon in an app bar.
    for (final t in ['Home', 'Quran', 'Prayer', 'Dhikr', 'Classes']) {
      expect(bar(t), findsOneWidget);
    }
    expect(find.byTooltip('Read Quran'), findsNothing);
    expect(find.byTooltip('Explore Islam'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('each tile enters its space, and Home brings the person back', (tester) async {
    await start(tester, parent);
    await enterSpace(tester, 'classes');
    for (final t in ['Today', 'Timetable', 'Reports', 'Messages', 'Account']) {
      expect(bar(t), findsOneWidget, reason: t);
    }
    await goHome(tester);
    // Home keeps its scroll place (the Next class card pushes the tiles
    // down); the greeting is at the top.
    await tester.drag(find.byType(ListView).first, const Offset(0, 2000));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home-name')), findsOneWidget);

    await enterSpace(tester, 'quran');
    // R6-2: no Listen tab; listening is on the Quran page.
    expect(bar('Listen'), findsNothing);
    for (final t in ['Read', 'Saved', 'Search']) {
      expect(bar(t), findsOneWidget, reason: t);
    }
    await goHome(tester);

    await enterSpace(tester, 'prayer');
    for (final t in ['Times', 'Qibla', 'Alerts', 'Hijri']) {
      expect(bar(t), findsOneWidget, reason: t);
    }
    // Times holds the Fajr alarm and the way to the adhan settings.
    await tester.scrollUntilVisible(find.byType(FajrAlarmCard), 200, scrollable: find.byType(Scrollable).first);
    expect(find.byType(FajrAlarmCard), findsOneWidget);
    await tester.tap(bar('Alerts'));
    await tester.pumpAndSettle();
    // Alerts holds the adhan settings for each prayer.
    expect(find.byKey(const ValueKey('adhan-modes')), findsOneWidget);
    await goHome(tester);

    await enterSpace(tester, 'dhikr');
    for (final t in ['Tasbeeh', 'Adhkar', '99 Names', 'Hadith', 'More']) {
      expect(bar(t), findsOneWidget, reason: t);
    }
    // A tab is built only once it is opened.
    expect(find.byType(HadithLibraryScreen, skipOffstage: false), findsNothing);
    await tester.tap(bar('More'));
    await tester.pumpAndSettle();
    for (final t in ['Zakat', '99 Names of Allah']) {
      expect(find.byKey(ValueKey('more-$t')), findsOneWidget, reason: t);
    }
    // The 99 Names open from More, with their meanings.
    await tester.tap(find.byKey(const ValueKey('more-99 Names of Allah')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('name-of-the-day')), findsOneWidget);
    expect(find.byKey(const ValueKey('name-meaning-1')), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    // The system back button goes Home from a space's first page.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).first, const Offset(0, 2000));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home-name')), findsOneWidget);

    // The next prayer card opens Prayer on its Times tab.
    await tester.tap(find.byKey(const ValueKey('home-next-prayer')));
    await tester.pumpAndSettle();
    expect(bar('Times'), findsOneWidget);
    expect(selected(), 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a space keeps its page when the person goes Home and back', (tester) async {
    await start(tester, parent);
    await enterSpace(tester, 'quran');
    await tester.tap(find.text('Al-Faatiha · The Opening'));
    await tester.pumpAndSettle();
    expect(find.text('1. Al-Faatiha'), findsOneWidget);

    await goHome(tester);
    expect(find.text('1. Al-Faatiha'), findsNothing);
    await enterSpace(tester, 'dhikr');
    await tester.tap(bar('Adhkar'));
    await tester.pumpAndSettle();
    await goHome(tester);
    await enterSpace(tester, 'prayer');
    await tester.tap(bar('Hijri'));
    await tester.pumpAndSettle();
    await goHome(tester);

    // Both spaces are where they were left.
    await enterSpace(tester, 'quran');
    expect(find.text('1. Al-Faatiha'), findsOneWidget);
    await goHome(tester);
    await enterSpace(tester, 'dhikr');
    expect(selected(), 1, reason: 'still on Adhkar');
    await goHome(tester);
    await enterSpace(tester, 'prayer');
    expect(selected(), 3, reason: 'still on Hijri');
    expect(tester.takeException(), isNull);
  });

  test('the Scholars line names the next booked call of mine', () {
    final day = DateTime(2026, 12, 23, 9);
    ScholarCall call(DateTime start, {bool mine = true, String status = 'booked'}) => ScholarCall(
        id: 'k$start', scholarId: 's', scholarName: 'Shaykh', bookerName: 'Me', startsAt: start,
        endsAt: start.add(const Duration(minutes: 20)), mine: mine, status: status);
    expect(nextCallLine([call(DateTime(2026, 12, 24, 10))], day), 'Call Thu 10:00 AM');
    expect(nextCallLine([call(DateTime(2026, 12, 23, 15))], day), 'Call today 3:00 PM');
    expect(nextCallLine([call(DateTime(2026, 12, 24, 10), status: 'cancelled'), call(DateTime(2026, 12, 25, 10), mine: false)], day), isNull);
    expect(nextCallLine([call(DateTime(2026, 12, 22, 10))], day), isNull, reason: 'past');
  });

  testWidgets('the Scholars and Donate tiles go when their module is off', (tester) async {
    await start(tester, parent, overrides: [
      scholarsOpenProvider.overrideWithValue(false),
      donationsEnabledProvider.overrideWithValue(false),
    ]);
    expect(find.byKey(const ValueKey('home-tile-classes')), findsOneWidget);
    expect(find.byKey(const ValueKey('home-tile-scholars')), findsNothing);
    expect(find.byKey(const ValueKey('home-tile-donate')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the Scholars and Donate tiles open their screens', (tester) async {
    await start(tester, parent);
    await enterSpace(tester, 'scholars');
    expect(find.widgetWithText(AppBar, 'Scholars'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await enterSpace(tester, 'donate');
    expect(find.widgetWithText(AppBar, 'Donate'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('with the companion off the app opens straight on the classes', (tester) async {
    await start(tester, parent, overrides: [myCompanionProvider.overrideWith((ref) async => Companion.off)]);
    expect(find.byKey(const ValueKey('home-tile-classes')), findsNothing);
    expect(find.byKey(const ValueKey('space-home')), findsNothing, reason: 'no Home to go back to');
    expect(bar('Today'), findsOneWidget);
    expect(bar('Home'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a tile and a bar item go when their part is off', (tester) async {
    // Qibla only: no Quran text, no adhkar, no prayer times.
    await start(tester, parent, overrides: [
      myCompanionProvider.overrideWith((ref) async => const Companion(
            sections: {CompanionSection.qibla},
            readSide: ReadSide(quranSwitch: false, adhkarSwitch: false),
          )),
    ]);
    expect(find.byKey(const ValueKey('home-tile-quran')), findsNothing);
    expect(find.byKey(const ValueKey('home-next-prayer')), findsNothing);
    expect(find.byKey(const ValueKey('home-tile-dhikr')), findsNothing, reason: 'nothing of Dhikr is on');
    expect(find.byKey(const ValueKey('home-tile-prayer')), findsOneWidget);
    expect(bar('Quran'), findsNothing);
    expect(bar('Dhikr'), findsNothing);
    await enterSpace(tester, 'prayer');
    // Qibla is the only tab: no bar of its own, the compass straight away.
    expect(find.byType(QiblaScreen), findsOneWidget);
    expect(bar('Times'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a link opens the right space and tab', (tester) async {
    await start(tester, parent);
    GoRouter.of(tester.element(find.byType(HomeFront))).go('/parent?space=prayer&tab=Qibla');
    await tester.pumpAndSettle();
    expect(bar('Qibla'), findsOneWidget);
    expect(selected(), 1);
    expect(find.byKey(const ValueKey('space-home')), findsOneWidget);
    GoRouter.of(tester.element(find.byType(HomeFront))).go('/parent?space=dhikr&tab=Hadith');
    await tester.pumpAndSettle();
    expect(bar('Hadith'), findsOneWidget);
    expect(selected(), 3);
    // An older link to Dhikr's Prayer tab opens the Prayer space.
    GoRouter.of(tester.element(find.byType(HomeFront))).go('/parent?space=dhikr&tab=Prayer');
    await tester.pumpAndSettle();
    expect(bar('Times'), findsOneWidget);
    expect(selected(), 0);

    // A notification asks for a classes tab: the Classes space opens on it.
    ProviderScope.containerOf(tester.element(find.byType(HomeFront))).read(shellTabRequestProvider.notifier).open(['Reports']);
    await tester.pumpAndSettle();
    expect(bar('Reports'), findsOneWidget);
    expect(selected(), 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('staff keep their work in front, with a Quran, Prayer and Dhikr button', (tester) async {
    await start(tester, teacher);
    expect(bar('Today'), findsOneWidget);
    final pill = find.byKey(const ValueKey('staff-companion-button'));
    expect(pill, findsOneWidget);
    expect(find.byTooltip('Quran, Prayer and Dhikr'), findsOneWidget);
    expect(find.byTooltip('Read Quran'), findsNothing);
    await tester.tap(find.byTooltip('Quran, Prayer and Dhikr'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('back-to-work')), findsOneWidget);
    expect(bar('Read'), findsOneWidget);
    // Quran, Prayer and Dhikr switch in place.
    Finder seg(String t) => find.descendant(of: find.byKey(const ValueKey('staff-space-switch')), matching: find.text(t));
    await tester.tap(seg('Prayer'));
    await tester.pumpAndSettle();
    expect(bar('Times'), findsOneWidget);
    await tester.tap(seg('Dhikr'));
    await tester.pumpAndSettle();
    expect(bar('Adhkar'), findsOneWidget);
    await tester.tap(seg('Quran'));
    await tester.pumpAndSettle();
    expect(bar('Read'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('back-to-work')));
    await tester.pumpAndSettle();
    expect(bar('Today'), findsOneWidget);
    expect(pill, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the staff button is not there when the companion is off', (tester) async {
    await start(tester, teacher, overrides: [myCompanionProvider.overrideWith((ref) async => Companion.off)]);
    expect(bar('Today'), findsOneWidget);
    expect(find.byKey(const ValueKey('staff-companion-button')), findsNothing);
    expect(find.byTooltip('Quran, Prayer and Dhikr'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the bar keeps labels at 12 when they fit, and never goes under 11', (tester) async {
    // Short labels: full size and the widest edge.
    final two = PillNavBar.fit(['Home', 'Quran'], 360);
    expect((two.size, two.margin), (12.0, 14.0));
    // The Admin's six tabs on a 360 phone: smaller, but never under 11.
    final six = PillNavBar.fit(['Overview', 'Classes', 'Quality', 'Staff', 'Payroll', 'Settings'], 360);
    expect(six.size, greaterThanOrEqualTo(11));
    expect(six.margin, lessThanOrEqualTo(14));
  });
}
