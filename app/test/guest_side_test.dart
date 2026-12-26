import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/core/clock.dart';
import 'package:rattil/core/demo_people.dart';
import 'package:rattil/core/formats.dart';
import 'package:rattil/data/account_repository.dart';
import 'package:rattil/data/class_item.dart';
import 'package:rattil/data/class_link_repository.dart';
import 'package:rattil/data/classes_repository.dart';
import 'package:rattil/data/donations_repository.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/data/scholars_repository.dart';
import 'package:rattil/data/video_repository.dart';
import 'package:rattil/core/roles.dart';
import 'package:rattil/core/router.dart';
import 'package:rattil/features/scholars/guest_scholars.dart';
import 'package:rattil/features/scholars/scholars_screen.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';
import 'package:rattil/shared/join_state.dart';
import 'package:rattil/shared/next_class_card.dart';

import 'package:go_router/go_router.dart';
import 'package:rattil/features/companion/hadith_library_screen.dart';
import 'package:rattil/features/reader/quran_screens.dart';

import 'shell_helpers.dart';

class _Launcher extends Fake with MockPlatformInterfaceMixin implements UrlLauncherPlatform {
  final opened = <String>[];
  @override
  LinkDelegate? get linkDelegate => null;
  @override
  Future<bool> canLaunch(String url) async => true;
  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    opened.add(url);
    return true;
  }

  @override
  Future<bool> supportsMode(PreferredLaunchMode mode) async => true;
  @override
  Future<bool> supportsCloseForMode(PreferredLaunchMode mode) async => false;
}

/// The welcome screen and the free side without an account (owner request):
/// Enrol, Parent and Learner sign-in, one entry to Quran, Dhikr, Hadith,
/// Qibla and Scholars, Donate, and Staff/Admin behind the small icon.
void main() {
  Future<void> start(WidgetTester tester, {Size size = const Size(360, 780)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(ProviderScope(overrides: [appDatabaseProvider.overrideWithValue(db)], child: const RattilApp()));
    await tester.pumpAndSettle();
  }

  Future<void> signInFromSheet(WidgetTester tester, {String password = demoPassword}) async {
    await tester.enterText(find.byKey(const ValueKey('draft-email')), 'reader@rattil.demo');
    await tester.enterText(find.byKey(const ValueKey('draft-password')), password);
    await tester.tap(find.byKey(const ValueKey('draft-sign-in')));
    await tester.pumpAndSettle();
  }

  Future<void> openGuestScholars(WidgetTester tester) async {
    await openFreeSide(tester);
    final tile = find.byKey(const ValueKey('home-tile-scholars'));
    await tester.ensureVisible(tile);
    await tester.pumpAndSettle();
    await tester.tap(tile);
    await tester.pumpAndSettle();
  }

  group('welcome screen', () {
    testWidgets('Enrol, Parent and Learner, the free side and Donate; Staff and Admin behind the icon', (tester) async {
      await start(tester);
      expect(find.text('Enrol your child or yourself'), findsOneWidget);
      expect(find.text('I am a Parent'), findsOneWidget);
      expect(find.text('I am a Learner'), findsOneWidget);
      expect(find.byKey(const ValueKey('free-side')), findsOneWidget);
      expect(find.byKey(const ValueKey('welcome-donate')), findsOneWidget);
      // No Staff or Admin buttons on the panel any more.
      expect(find.text('Staff'), findsNothing);
      expect(find.text('Admin'), findsNothing);
      expect(find.bySemanticsLabel('Staff and Admin sign in'), findsOneWidget);
      expect(find.byTooltip('Staff and Admin sign in'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byKey(const ValueKey('staff-sign-in')));
      await tester.pumpAndSettle();
      expect(find.text('Teacher, QC, Coordinator, Scholar'), findsOneWidget);
      await tester.tap(find.text('Staff'));
      await tester.pumpAndSettle();
      expect(find.text('Staff sign in'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tapWelcome(tester, 'Admin');
      expect(find.text('Admin sign in'), findsOneWidget);
    });

    testWidgets('the old staff and admin links still work', (tester) async {
      await start(tester);
      final router = ProviderScope.containerOf(tester.element(find.byType(Scaffold).first)).read(routerProvider);
      router.go('/login/staff');
      await tester.pumpAndSettle();
      expect(find.text('Staff sign in'), findsOneWidget);
      router.go('/login/admin');
      await tester.pumpAndSettle();
      expect(find.text('Admin sign in'), findsOneWidget);
    });
  });

  group('the free side', () {
    testWidgets('Quran, Prayer, Dhikr, Hadith, Scholars, Donate and More, with no sign-in', (tester) async {
      await start(tester);
      await openFreeSide(tester);
      for (final t in ['quran', 'prayer', 'dhikr', 'hadith', 'scholars', 'donate', 'more']) {
        final tile = find.byKey(ValueKey('home-tile-$t'));
        await tester.scrollUntilVisible(tile, 200, scrollable: find.byType(Scrollable).first);
        expect(tile, findsOneWidget, reason: t);
      }
      // Qibla is a tab inside Prayer.
      expect(find.byKey(const ValueKey('home-tile-qibla')), findsNothing);
      expect(find.text('Classes'), findsNothing);
      expect(tester.takeException(), isNull);

      // Hadith opens without an account.
      await tester.scrollUntilVisible(find.byKey(const ValueKey('home-tile-hadith')), -200, scrollable: find.byType(Scrollable).first);
      await tester.tap(find.byKey(const ValueKey('home-tile-hadith')));
      await tester.pumpAndSettle();
      expect(find.text('Hadith'), findsWidgets);
      expect(find.text('Email'), findsNothing);
    });

    testWidgets('a guest gives from the welcome screen without an account', (tester) async {
      await start(tester);
      await tester.tap(find.byKey(const ValueKey('welcome-donate')));
      await tester.pumpAndSettle();
      final vertical = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).first;
      await tester.scrollUntilVisible(find.text('General Sadaqah'), 200, scrollable: vertical);
      await tester.pumpAndSettle();
      await tester.tap(find.text('General Sadaqah'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('donate-email')), 'guest@example.com');
      await tester.tap(find.byKey(const ValueKey('donate-continue')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('donate-pay')));
      await tester.pumpAndSettle();
      expect(find.text('JazakAllahu khayran'), findsOneWidget);
      final mine = await DemoDonationsRepository(guestDonorId, '', AppRole.reader, guest: true).myDonations();
      expect(mine.single.guest, isTrue);
      expect(mine.single.receiptEmail, 'guest@example.com');
    });
  });

  group('Scholars: sign in only at the last step', () {
    testWidgets('a guest writes a question, signs in at Send, and it is sent as written', (tester) async {
      await start(tester);
      await openGuestScholars(tester);
      await tester.tap(find.text('Ask a question'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('question-body')), 'How do I make up a missed Fajr?');
      await tester.tap(find.text('I am 18 or over'));
      await tester.pumpAndSettle();
      final send = find.text('Send question');
      await tester.ensureVisible(send);
      await tester.tap(send);
      await tester.pumpAndSettle();

      // Only now: the short sign-in. Nothing has been sent yet.
      expect(find.text('Sign in to send'), findsOneWidget);
      expect(DemoScholarStore.questions.where((q) => q.body.contains('missed Fajr')), isEmpty);

      // A wrong password: the draft stays on the phone.
      await signInFromSheet(tester, password: 'wrong');
      expect(find.text('Wrong email or password.'), findsOneWidget);
      expect((await ScholarDraft.load())?.body, 'How do I make up a missed Fajr?');

      await signInFromSheet(tester);
      expect(find.byKey(const ValueKey('home-name')), findsOneWidget); // the reader's Home
      final sent = DemoScholarStore.questions.where((q) => q.body == 'How do I make up a missed Fajr?').toList();
      expect(sent, hasLength(1));
      expect(sent.single.askerId, 'demo-reader');
      expect(sent.single.category, 'salah');
      expect(await ScholarDraft.load(), isNull);
      expect(find.textContaining('Your question is sent'), findsOneWidget);
    });

    testWidgets('a guest picks a call time, signs in at Book, and that time is booked', (tester) async {
      await start(tester, size: const Size(360, 1400));
      await openGuestScholars(tester);
      await tester.tap(find.text('Calls'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Book a call'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(ListTile).first);
      await tester.pumpAndSettle();
      // B-231: the times sit under a part of the day, three to a row.
      expect(find.byWidgetPredicate((w) => w is Text && w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('slot-part-')),
          findsWidgets);
      expect(find.byType(GridView), findsWidgets);
      final slot = find.byWidgetPredicate((w) => w is ActionChip && (w.key as ValueKey<String>?)?.value.startsWith('slot-') == true).first;
      final key = (tester.widget<ActionChip>(slot).key! as ValueKey<String>).value;
      final chosen = DateTime.parse(key.substring(5)).toUtc();
      await tester.tap(slot);
      await tester.pumpAndSettle();
      await tester.tap(find.text('I am 18 or over'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Book this call'));
      await tester.pumpAndSettle();
      expect(find.text('Sign in to book'), findsOneWidget);
      expect(DemoScholarStore.calls, isEmpty);

      await signInFromSheet(tester);
      final booked = DemoScholarStore.calls.where((c) => c.$2 == 'demo-reader').toList();
      expect(booked, hasLength(1));
      expect(booked.single.$1.startsAt.isAtSameMomentAs(chosen), isTrue);
      expect(find.textContaining('Booked: ${callWhen(chosen)}'), findsOneWidget);
    });

    testWidgets('a draft survives a restart, and a taken time offers the next free times', (tester) async {
      // Saved before a restart: a time that is not free (in the past).
      final taken = clock.now().toUtc().subtract(const Duration(hours: 3));
      await ScholarDraft.call(scholarId: DemoScholarStore.scholarId, scholarName: 'Shaykh Hamza', startsAt: taken, adult: true).save();
      await start(tester, size: const Size(360, 1000));
      await openReaderSignIn(tester);
      await tester.enterText(find.widgetWithText(TextField, 'Email'), 'reader@rattil.demo');
      await tester.enterText(find.widgetWithText(TextField, 'Password'), demoPassword);
      await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
      await tester.pumpAndSettle();
      expect(find.text('That time was just taken'), findsOneWidget);
      final next = find.byWidgetPredicate((w) => w is ActionChip && (w.key as ValueKey<String>?)?.value.startsWith('next-slot-') == true).first;
      await tester.tap(next);
      await tester.pumpAndSettle();
      expect(DemoScholarStore.calls.where((c) => c.$2 == 'demo-reader'), hasLength(1));
      expect(await ScholarDraft.load(), isNull);
    });
  });

  group('Enrol: who is learning', () {
    for (final (key, line) in [
      ('children', 'Add each child who will learn. You can add yourself too.'),
      ('myself', 'Add yourself as the learner.'),
      ('both', 'Add yourself first, then each child.'),
    ]) {
      testWidgets('"$key" goes to the sign-up, then the learners step for it', (tester) async {
        await start(tester, size: const Size(360, 1200));
        await tester.tap(find.byKey(const ValueKey('welcome-enrol')));
        await tester.pumpAndSettle();
        expect(find.text('Who is learning?'), findsOneWidget);
        await tester.tap(find.byKey(ValueKey('enrol-who-$key')));
        await tester.pumpAndSettle();
        expect(find.text('Create a parent account'), findsOneWidget);
        await tester.enterText(find.widgetWithText(TextFormField, 'Your full name'), 'Sara Malik');
        await tester.tap(find.widgetWithText(FilledButton, 'Create account'));
        await tester.pumpAndSettle();
        expect(find.textContaining('Your family'), findsOneWidget);
        await tester.tap(find.widgetWithText(FilledButton, 'Next: add learners'));
        await tester.pumpAndSettle();
        expect(find.text(line), findsOneWidget);
        expect(find.byKey(const ValueKey('add-myself')), key == 'children' ? findsNothing : findsOneWidget);
        if (key == 'myself') {
          expect(find.text('Add a learner'), findsNothing);
          // "Myself": an adult learner with the parent's own name.
          await tester.tap(find.byKey(const ValueKey('add-myself')));
          await tester.pumpAndSettle();
          expect(find.widgetWithText(TextFormField, 'Sara Malik'), findsOneWidget);
          final seg = tester.widget<SegmentedButton<Object>>(find.byWidgetPredicate((w) => w is SegmentedButton).first);
          expect(seg.selected.single.toString(), endsWith('adult'));
        }
        if (key == 'both') expect(find.text('Add a child'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('Home: Next class', () {
    final now = clock.now();
    ClassItem at(Duration from, {String name = 'Aisha Khan', int minutes = 30}) => ClassItem(
          id: 'c-${from.inMinutes}-$name',
          studentName: name,
          course: 'Noorani Qaida',
          startsAt: now.add(from).toUtc(),
          endsAt: now.add(from).add(Duration(minutes: minutes)).toUtc(),
          status: 'scheduled',
        );

    test('R5-6: Join is live once the QC starts; from 10 minutes before it waits for the QC', () {
      // Built around today's local noon, so "today" holds at any hour.
      final noon = DateTime(now.year, now.month, now.day, 12);
      ClassItem c(int mins) => ClassItem(
            id: 'x$mins', studentName: 'Aisha Khan', course: 'Noorani Qaida',
            startsAt: noon.add(Duration(minutes: mins)).toUtc(), endsAt: noon.add(Duration(minutes: mins + 30)).toUtc(), status: 'scheduled');
      final soon = NextClassView.of([c(5)], noon);
      expect(soon.canJoin, isFalse);
      expect(soon.join?.kind, JoinKind.waitingForQc);
      expect(soon.when, 'Waiting for the QC · from ${localTime(noon.add(const Duration(minutes: 5)))}');
      const started = ClassLink(provider: googleMeet, role: 'family', meetUrl: 'https://meet.google.com/abc-defg-hij', canJoin: true);
      final live = NextClassView.of([c(-5)], noon, link: started);
      expect(live.canJoin, isTrue);
      expect(live.when, 'Live now · until ${localTime(noon.add(const Duration(minutes: 25)))}');
      expect(soon.title, 'Aisha · Noorani Qaida');
      final later = NextClassView.of([c(25), c(120)], noon);
      expect(later.canJoin, isFalse);
      expect(later.when, 'in 25 min');
      expect(later.opensAt, noon.add(const Duration(minutes: 15)).toUtc());
      expect(later.more, 1);
      final evening = NextClassView.of([c(6 * 60)], noon);
      expect(evening.when, 'Tonight ${localTime(noon.add(const Duration(hours: 6)))}');
      final tomorrow = NextClassView.of([c(24 * 60)], noon);
      expect(tomorrow.title, 'No class today');
      expect(tomorrow.when, 'Next ${weekdayName(noon.add(const Duration(days: 1)), short: true)} ${localTime(noon.add(const Duration(days: 1)))}');
      expect(tomorrow.item, isNull);
      expect(NextClassView.of(const [], noon, waiting: true).title, 'Waiting for a team');
    });

    Future<void> pumpCard(WidgetTester tester, List<ClassItem> items) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [
          upcomingClassesProvider.overrideWith((ref) async => items),
          myLearnersProvider.overrideWith((ref) async => const <MyLearner>[]),
          classLinkProvider.overrideWith((ref, id) async => const ClassLink(provider: googleMeet, role: 'parent')),
        ],
        child: MaterialApp(home: Scaffold(body: NextClassCard(onClasses: () {}))),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('before the window: a tonal Join that says when it opens', (tester) async {
      // Far enough ahead that the class cannot be in the window, still today
      // unless it is late: then the card shows the next day instead.
      final c = at(const Duration(minutes: 40));
      await pumpCard(tester, [c]);
      final v = NextClassView.of([c], clock.now());
      if (v.item != null) {
        // R5-6: the same tonal Join as Classes · Today; tapping says when it opens.
        expect(find.descendant(of: find.byKey(const ValueKey('next-class-join')), matching: find.byIcon(Icons.videocam)), findsNothing);
        await tester.tap(find.byKey(const ValueKey('next-class-join')));
        await tester.pump();
        expect(find.text('Aisha\'s class starts at ${localTime(c.startsAt)}. Join opens 10 minutes before.'), findsOneWidget);
      } else {
        expect(find.text('No class today'), findsOneWidget);
      }
    });

    testWidgets('no class today: the next day and no button', (tester) async {
      final c = at(const Duration(days: 2));
      await pumpCard(tester, [c]);
      expect(find.text('No class today'), findsOneWidget);
      expect(find.text('Next ${weekdayName(c.startsAt, short: true)} ${localTime(c.startsAt)}'), findsOneWidget);
      expect(find.byKey(const ValueKey('next-class-join')), findsNothing);
    });

    testWidgets('a parent joins from Home at class time', (tester) async {
      final launcher = _Launcher();
      UrlLauncherPlatform.instance = launcher;
      await start(tester);
      await tapWelcome(tester, 'I am a Parent');
      await tester.tap(find.text('Continue as Parent'));
      await tester.pumpAndSettle();
      // The demo's classes are built around now: Aisha's has just started.
      expect(find.byKey(const ValueKey('home-next-class')), findsOneWidget);
      expect(find.textContaining('Aisha'), findsWidgets);
      final join = find.byKey(const ValueKey('next-class-join'));
      expect(join, findsOneWidget);
      expect(find.textContaining('more today'), findsOneWidget);
      expect(tester.takeException(), isNull);
      // R5-6: until the QC starts it, Join is disabled and says why.
      expect(tester.widget<ButtonStyleButton>(join).onPressed, isNull);
      expect(find.descendant(of: join, matching: find.text('Waiting for the QC')), findsOneWidget);
      expect(find.text('Opens when the QC starts the class.'), findsOneWidget);
      // The QC starts the class: at the next tick Join turns black by itself.
      await DemoClassLinkRepository('qc').setLink('today-Aisha', 'https://meet.google.com/abc-defg-hij');
      await tester.pump(const Duration(seconds: 31));
      await tester.pumpAndSettle();
      expect(find.descendant(of: join, matching: find.text('Join class')), findsOneWidget);
      await tester.tap(join);
      await tester.pumpAndSettle();
      expect(launcher.opened, isNotEmpty);
    });
  });

  test('B-231: call times fall under Morning, Afternoon and Evening', () {
    expect(slotPartOf(DateTime(2027, 1, 4, 9, 30)), 'Morning');
    expect(slotPartOf(DateTime(2027, 1, 4, 12)), 'Afternoon');
    expect(slotPartOf(DateTime(2027, 1, 4, 16, 59)), 'Afternoon');
    expect(slotPartOf(DateTime(2027, 1, 4, 17)), 'Evening');
    expect(slotPartOf(DateTime(2027, 1, 4, 23, 30)), 'Evening');
  });

  testWidgets('the sign-in sheet fits a 360 x 780 phone', (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: ScholarSignInSheet(draft: ScholarDraft.question(category: 'salah', body: 'x', adult: true)),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
  // Last in the file: it opens Hadith, whose download keeps running.
  group('welcome: Option 1', () {
    testWidgets('Read the Quran and the four tiles open their section straight away', (tester) async {
      await start(tester);
      expect(tester.takeException(), isNull, reason: 'fits a 360 x 780 phone');
      await tester.tap(find.byKey(const ValueKey('welcome-quran')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('space-home')), findsWidgets, reason: 'inside the Quran space');
      expect(find.byType(QuranTab), findsOneWidget);
      GoRouter.of(tester.element(find.byType(QuranTab))).go('/');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('welcome-hadith')));
      // The library may still be loading: wait a little, not for it to settle.
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(find.byType(HadithLibraryScreen), findsOneWidget);
    });
  });
}
