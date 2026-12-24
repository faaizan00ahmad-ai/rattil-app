import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/core/clock.dart';
import 'package:rattil/core/demo_people.dart';
import 'package:rattil/core/roles.dart';
import 'package:rattil/data/account_repository.dart';
import 'package:rattil/data/companion/guest_carry.dart';
import 'package:rattil/data/companion/notes_repository.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/data/modules_repository.dart';
import 'package:rattil/data/notifications_repository.dart';
import 'package:rattil/data/reader_repository.dart';
import 'package:rattil/data/scholars_repository.dart';
import 'package:rattil/data/video_repository.dart';
import 'package:rattil/features/companion/quran_extras.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'shell_helpers.dart';

/// The fixes for QA verify round 2 (docs/team/qa_verify_r2.md) beyond the
/// QA's own tests: companion sections as modules, guest reading carried into
/// an account, scholar calls and per-person video, a switched-off scholar,
/// a deleted caller. 360 x 780; nothing depends on the time of day (call
/// times are built from the app clock).
void main() {
  Future<void> start(WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(ProviderScope(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
      child: const RattilApp(),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> signInReader(WidgetTester tester) async {
    await openReaderSignIn(tester);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Email'), 'reader@rattil.demo');
    await tester.enterText(find.widgetWithText(TextField, 'Password'), demoPassword);
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();
  }

  testWidgets('companion sections follow the person\'s modules; guests keep the switches for everyone', (tester) async {
    DemoModuleStore.settings.add(const ModuleSetting(key: 'companion_prayer', scope: 'person', personId: 'demo-reader', enabled: false));
    await start(tester);
    // A guest still has Prayer times.
    await openGuestCompanion(tester);
    expect(find.byKey(const ValueKey('companion-Prayer times')), findsOneWidget);
    expect(find.byKey(const ValueKey('today-next-prayer')), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    // Back at the top of the free side, where its "Sign in" is.
    // Scroll right back to the top (Home is taller now with the Next class card).
    await tester.drag(find.descendant(of: find.byKey(const ValueKey('space-home')), matching: find.byType(Scrollable)).first,
        const Offset(0, 3000));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('guest-sign-in')));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Email'), 'reader@rattil.demo');
    await tester.enterText(find.widgetWithText(TextField, 'Password'), demoPassword);
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();
    // The reader's Home: no next prayer; the Prayer space has Qibla but not Times.
    expect(find.byKey(const ValueKey('home-tile-prayer')), findsOneWidget, reason: 'Home opened');
    expect(find.byKey(const ValueKey('home-next-prayer')), findsNothing);
    await enterSpace(tester, 'prayer');
    Finder bar(String t) => find.descendant(of: find.byType(NavigationBar), matching: find.text(t));
    expect(bar('Qibla'), findsOneWidget);
    expect(bar('Times'), findsNothing);
    expect(bar('Alerts'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Search and Pages say Quran reading is off for a person with Read Quran off', (tester) async {
    DemoModuleStore.settings.add(const ModuleSetting(key: 'read_quran', scope: 'person', personId: 'demo-reader', enabled: false));
    await start(tester);
    await signInReader(tester);
    expect(find.byKey(const ValueKey('home-tile-quran')), findsNothing, reason: 'no Quran space');
    final nav = Navigator.of(tester.element(find.byTooltip('Profile')));
    nav.push(MaterialPageRoute<void>(builder: (_) => const QuranSearchScreen()));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('quran-search')), findsNothing);
    expect(find.textContaining('Quran reading is not open'), findsOneWidget);
    nav.pop();
    await tester.pumpAndSettle();
    nav.push(MaterialPageRoute<void>(builder: (_) => const QuranPagesScreen()));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('page-ayah-1-1')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  group('guest reading moves into the account', () {
    test('merged with no duplicates; the guest copy is removed', () async {
      SharedPreferences.setMockInitialValues({
        'reader.nobody.bookmarks': ['2:255', '1:1'],
        'reader.nobody.place': '18:10',
        'companion.guest.notes': jsonEncode({'2:255': 'guest note', '1:1': 'same note', '3:1': 'new note'}),
        'reader.acct.bookmarks': ['1:1'],
        'companion.acct.notes': jsonEncode({'2:255': 'my note', '1:1': 'same note'}),
      });
      final reader = DemoReaderRepository('acct');
      final notes = LocalNotesRepository('acct');
      final carried = await carryGuestReading(reader: reader, notes: notes);
      expect(carried.bookmarks, 1);
      expect(carried.notes, 2);
      expect(carried.place, isTrue);
      expect(await reader.bookmarks(), [const AyahRef(2, 255), const AyahRef(1, 1)]);
      final all = await notes.notes();
      expect(all[const AyahRef(2, 255)], 'my note\n\nguest note');
      expect(all[const AyahRef(1, 1)], 'same note');
      expect(all[const AyahRef(3, 1)], 'new note');
      expect(await reader.place(), const AyahRef(18, 10));
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList('reader.nobody.bookmarks'), isNull);
      expect(prefs.getString('companion.guest.notes'), isNull);
      // A second sign-in adds nothing twice.
      expect((await carryGuestReading(reader: reader, notes: notes)).any, isFalse);
    });

    test('a refused bookmark leaves the guest copy on the phone', () async {
      SharedPreferences.setMockInitialValues({'reader.nobody.bookmarks': ['2:255']});
      DemoModuleStore.settings.add(const ModuleSetting(key: 'read_quran', scope: 'person', personId: 'demo-reader', enabled: false));
      DemoWorld.useId('demo-reader');
      addTearDown(() => DemoWorld.useId(null));
      final carried = await carryGuestReading(reader: DemoReaderRepository('demo-reader'), notes: LocalNotesRepository('demo-reader'));
      expect(carried.leftOnPhone, isTrue);
      expect((await SharedPreferences.getInstance()).getStringList('reader.nobody.bookmarks'), ['2:255']);
    });

    testWidgets('signing in carries a guest\'s bookmark and note', (tester) async {
      SharedPreferences.setMockInitialValues({
        'reader.nobody.bookmarks': ['36:1'],
        'companion.guest.notes': jsonEncode({'36:1': 'Read on Fridays'}),
      });
      await start(tester);
      await signInReader(tester);
      expect(await DemoReaderRepository('demo-reader').bookmarks(), contains(const AyahRef(36, 1)));
      expect((await LocalNotesRepository('demo-reader').notes())[const AyahRef(36, 1)], 'Read on Fridays');
      expect(tester.takeException(), isNull);
    });
  });

  test('deleting a reader forgets their notes on the phone (QA-R2-12)', () async {
    SharedPreferences.setMockInitialValues({'companion.demo-reader.notes': '{"1:1": "x"}', 'companion.guest.notes': '{}'});
    await forgetReadingOnPhone('demo-reader');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('companion.demo-reader.notes'), isNull);
    expect(prefs.getString('companion.guest.notes'), '{}');
  });

  group('scholars', () {
    final reader = DemoScholarsRepository('demo-reader', 'Hamza', AppRole.reader);
    final scholar = DemoScholarsRepository(DemoScholarStore.scholarId, 'Shaykh Hamza', AppRole.scholar);
    final admin = DemoScholarsRepository('demo-admin', 'Admin', AppRole.admin);

    Future<String> bookFirstSlot() async {
      final now = clock.now().toUtc();
      final slots = await reader.openSlots(DemoScholarStore.scholarId, now, now.add(const Duration(days: 3)));
      return reader.book(CallRequest(scholarId: DemoScholarStore.scholarId, startsAt: slots.first.startsAt, adult: true));
    }

    test('Book a call off for one reader: refused; the Library off: empty', () async {
      DemoModuleStore.settings
        ..add(const ModuleSetting(key: 'book_scholar', scope: 'person', personId: 'demo-reader', enabled: false))
        ..add(const ModuleSetting(key: 'qa_library', scope: 'role', role: 'reader', enabled: false));
      await expectLater(bookFirstSlot(), throwsA(isA<ModuleOff>()));
      expect(await reader.library(), isEmpty);
      expect(await admin.library(), isNotEmpty, reason: 'the office still reviews it');
    });

    test('a scholar with Calls off has no free slots and can\'t change times', () async {
      DemoModuleStore.settings.add(const ModuleSetting(key: 'scholar_calls', scope: 'person', personId: DemoScholarStore.scholarId, enabled: false));
      final now = clock.now().toUtc();
      expect(await reader.openSlots(DemoScholarStore.scholarId, now, now.add(const Duration(days: 3))), isEmpty);
      await expectLater(scholar.setAvailability(const []), throwsA(isA<ModuleOff>()));
    });

    test('QA-R2-07: Google Meet off for the caller: the call offers only the app', () async {
      DemoVideoStore.options = const VideoOptions(meetEnabled: true, inAppEnabled: true);
      DemoModuleStore.settings.add(const ModuleSetting(key: 'video_meet', scope: 'person', personId: 'demo-reader', enabled: false));
      final id = await bookFirstSlot();
      final now = clock.now().toUtc();
      final call = (await scholar.calls(now, now.add(const Duration(days: 4)))).firstWhere((c) => c.id == id);
      expect(call.meetOn, isFalse);
      expect(call.inAppOn, isTrue);
      expect(call.inApp, isTrue);
      await expectLater(scholar.setCallLink(id, 'https://meet.google.com/abc-defg-hij'), throwsA(isA<StateError>()));
    });

    test('QA-R2-06: a switched-off scholar loses questions and calls; they go back to the queue and the Admin', () async {
      final q = await reader.ask(category: 'salah', body: 'A question for the queue', adult: true);
      await scholar.claim(q);
      final call = await bookFirstSlot();
      await admin.saveScholar(DemoScholarStore.scholarId, active: false);
      expect(await scholar.questions(), isEmpty);
      final now = clock.now().toUtc();
      expect(await scholar.calls(now.subtract(const Duration(days: 1)), now.add(const Duration(days: 30))), isEmpty);
      final back = DemoScholarStore.questions.firstWhere((x) => x.id == q);
      expect(back.status, 'open');
      expect(back.scholarId, isNull);
      final mine = (await reader.calls(now.subtract(const Duration(days: 1)), now.add(const Duration(days: 30)))).firstWhere((c) => c.id == call);
      expect(mine.cancelled, isTrue);
      expect((await DemoNotificationsRepository(userId: 'demo-reader', classNotices: false).recent()).any((n) => n.title == 'Call cancelled'), isTrue);
      expect((await DemoNotificationsRepository(userId: 'demo-admin', classNotices: false).recent()).any((n) => n.title == 'A scholar was switched off'), isTrue);
    });

    test('QA-R2-13: a caller deletes the account: the scholar is told and the slot is free', () async {
      final id = await bookFirstSlot();
      final slot = DemoScholarStore.calls.firstWhere((c) => c.$1.id == id).$1.startsAt;
      DemoWorld.useId('demo-reader');
      addTearDown(() => DemoWorld.useId(null));
      await DemoAccountRepository().deleteAccount();
      expect(DemoScholarStore.calls.where((c) => c.$1.id == id), isEmpty);
      final now = clock.now().toUtc();
      expect((await reader.openSlots(DemoScholarStore.scholarId, now, now.add(const Duration(days: 3)))).map((s) => s.startsAt), contains(slot));
      expect(
          (await DemoNotificationsRepository(userId: DemoScholarStore.scholarId, classNotices: false).recent()).any((n) => n.body.contains('deleted their account')), isTrue);
    });
  });
}
