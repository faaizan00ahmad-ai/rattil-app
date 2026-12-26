import 'dart:async';
import 'dart:io' show SocketException;
import 'dart:ui' show PlatformDispatcher;

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/core/error_reporting.dart';
import 'package:rattil/core/local_drafts.dart';
import 'package:rattil/core/roles.dart';
import 'package:rattil/core/second_step.dart';
import 'package:rattil/core/session.dart';
import 'package:rattil/core/sign_out_auth.dart';
import 'package:rattil/core/theme.dart';
import 'package:rattil/data/chat_repository.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/shared/chat_screens.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthChangeEvent, AuthRetryableFetchException, AuthState;

import 'shell_helpers.dart';

/// An offline phone: the server sign-out throws; the local one works.
class OfflineSignOutAuth implements SignOutAuth {
  final events = StreamController<AuthState>.broadcast();
  int serverCalls = 0;
  int localCalls = 0;

  @override
  Future<void> signOut() async {
    serverCalls++;
    throw const SocketException('Failed host lookup');
  }

  @override
  Future<void> signOutLocal() async => localCalls++;

  @override
  Stream<AuthState>? get changes => events.stream;
}

/// The office account's code step, so a live user sees a screen that needs
/// no server.
class _NoCodeYet implements SecondStepAuth {
  @override
  bool get sessionHasCode => false;
  @override
  bool get hasVerifiedFactor => false;
  @override
  Future<TotpSetup> startEnrol() async => const TotpSetup(factorId: 'f1', secret: 'JBSWY3DPEHPK3PXP', uri: 'otpauth://totp/Rattil:x?secret=X');
  @override
  Future<void> confirmEnrol(String factorId, String code) async {}
  @override
  Future<void> verify(String code) async {}
}

/// A chat whose read marks always fail.
class _ReadFails implements ChatRepository {
  @override
  Future<List<ChatInboxItem>> inbox() async => const [];
  @override
  Future<String> openChat(String studentId) async => 't1';
  @override
  Stream<List<ChatMessage>> messages(String threadId) => Stream.value(const []);
  @override
  Future<void> send(String threadId, String body) async {}
  @override
  Future<void> markRead(String threadId) async => throw const SocketException('Failed host lookup');
}

const _liveAdmin = AppUser(id: 'live-admin', name: 'Office', role: AppRole.admin, needsSecondStep: SecondStep.enrol);

const _drafts = {
  'report_draft.c1': '{"notes":"Aisha read well"}',
  'remarks_draft.c2': '{"remarks":"Ibrahim"}',
  'scholar.answer_draft.q1': '{"body":"x"}',
};

void main() {
  setUp(clearRecentErrors);

  group('error handlers', () {
    TestWidgetsFlutterBinding.ensureInitialized();

    void withHandlers(void Function() body) {
      final flutter = FlutterError.onError;
      final platform = PlatformDispatcher.instance.onError;
      try {
        setUpErrorHandlers();
        body();
      } finally {
        FlutterError.onError = flutter;
        PlatformDispatcher.instance.onError = platform;
      }
    }

    test('FlutterError.onError reaches reportError', () {
      withHandlers(() {
        FlutterError.onError!(FlutterErrorDetails(exception: StateError('build failed'), stack: StackTrace.empty, silent: true));
      });
      expect(recentErrors().single.where, 'flutter');
      expect(recentErrors().single.type, 'StateError');
    });

    test('platform errors reach reportError and are handled', () {
      late bool handled;
      withHandlers(() => handled = PlatformDispatcher.instance.onError!(const SocketException('x'), StackTrace.empty));
      expect(handled, isTrue);
      expect(recentErrors().single.where, 'platform');
      expect(recentErrors().single.type, 'SocketException');
    });

    test('the ring buffer keeps 20 and no message text', () {
      for (var i = 0; i < 25; i++) {
        reportError(StateError('Amina Khan 07700 900123'), null, where: 'call $i');
      }
      final kept = recentErrors();
      expect(kept, hasLength(20));
      expect(kept.first.where, 'call 5');
      expect(kept.last.where, 'call 24');
      for (final e in kept) {
        expect('${e.type} ${e.where}', isNot(contains('Amina')));
        expect('${e.type} ${e.where}', isNot(contains('07700')));
      }
    });

    test('offline errors are told apart', () {
      expect(isOfflineError(const SocketException('x')), isTrue);
      expect(isOfflineError(AuthRetryableFetchException()), isTrue);
      expect(isOfflineError(TimeoutException('x')), isTrue);
      expect(isOfflineError(StateError('x')), isFalse);
    });
  });

  for (final (size, scale) in [(const Size(360, 780), 1.0), (const Size(320, 640), 1.3)]) {
    testWidgets('the broken-screen card fits (${size.width.toInt()}, $scale)', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(const ScreenErrorCard());
      expect(find.text(ScreenErrorCard.message), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  test('drafts with the three prefixes are removed; other preferences stay', () async {
    SharedPreferences.setMockInitialValues({..._drafts, 'quran.font': 1.2, 'reciter': 'husary', 'report_drafts_seen': true});
    await clearLocalDrafts();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getKeys(), {'quran.font', 'reciter', 'report_drafts_seen'});
  });

  group('sign-out', () {
    Future<(ProviderContainer, AppDatabase)> start(WidgetTester tester, AppUser user, OfflineSignOutAuth auth) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({..._drafts, 'quran.font': 1.2});
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await db.into(db.cachedMessages).insert(CachedMessagesCompanion.insert(
          id: 'm1', threadId: 't1', senderName: 'Sana', body: 'Saved message', createdAt: DateTime.utc(2026, 12, 20, 10)));
      await tester.pumpWidget(ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          initialUserProvider.overrideWithValue(user),
          secondStepAuthProvider.overrideWithValue(_NoCodeYet()),
          signOutAuthProvider.overrideWithValue(auth),
        ],
        child: const RattilApp(),
      ));
      await tester.pumpAndSettle();
      return (ProviderScope.containerOf(tester.element(find.byType(Scaffold).first)), db);
    }

    Future<void> expectPhoneCleared(WidgetTester tester, ProviderContainer c, AppDatabase db) async {
      expect(c.read(sessionProvider), isNull);
      expect(find.text('I am a Parent'), findsOneWidget);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getKeys().where((k) => k.contains('draft')), isEmpty);
      expect(prefs.getDouble('quran.font'), 1.2);
      expect(await db.select(db.cachedMessages).get(), isEmpty);
    }

    testWidgets('sign-out with a throwing auth client still clears the phone and shows Welcome', (tester) async {
      final auth = OfflineSignOutAuth();
      final (c, db) = await start(tester, _liveAdmin, auth);
      final out = find.byKey(const ValueKey('second-step-sign-out'));
      await tester.scrollUntilVisible(out, 150, scrollable: find.byType(Scrollable).first);
      await tester.tap(out);
      await tester.pumpAndSettle();
      expect(auth.serverCalls, 1);
      expect(auth.localCalls, 1);
      await expectPhoneCleared(tester, c, db);
      expect(recentErrors().map((e) => e.where), contains('signOut'));
      expect(tester.takeException(), isNull);
      // The event the sign-out causes starts no second clean-up.
      auth.events.add(AuthState(AuthChangeEvent.signedOut, null));
      await tester.pumpAndSettle();
      expect(auth.localCalls, 1);
    });

    testWidgets('a signedOut event for a live user returns to Welcome once', (tester) async {
      final auth = OfflineSignOutAuth();
      final (c, db) = await start(tester, _liveAdmin, auth);
      auth.events
        ..add(AuthState(AuthChangeEvent.signedOut, null))
        ..add(AuthState(AuthChangeEvent.signedOut, null));
      await tester.pumpAndSettle();
      expect(auth.localCalls, 1);
      expect(auth.serverCalls, 0);
      await expectPhoneCleared(tester, c, db);
    });

    testWidgets('a refresh that fails offline keeps the person signed in; any other failure signs out', (tester) async {
      final auth = OfflineSignOutAuth();
      final (c, db) = await start(tester, _liveAdmin, auth);
      auth.events.addError(AuthRetryableFetchException());
      await tester.pumpAndSettle();
      expect(c.read(sessionProvider), isNotNull);
      expect(recentErrors().last.where, 'authChange');
      auth.events.addError(StateError('refresh failed'));
      await tester.pumpAndSettle();
      await expectPhoneCleared(tester, c, db);
    });

    testWidgets('a demo user ignores the event; the demo sign-out clears drafts too', (tester) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final auth = OfflineSignOutAuth();
      SharedPreferences.setMockInitialValues({..._drafts});
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await tester.pumpWidget(ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db), signOutAuthProvider.overrideWithValue(auth)],
        child: const RattilApp(),
      ));
      await tester.tap(find.text('I am a Parent'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue as Parent'));
      await tester.pumpAndSettle();
      await enterClasses(tester);
      final c = ProviderScope.containerOf(tester.element(find.byType(Scaffold).first));
      expect(c.read(sessionProvider)?.demo, isTrue);
      auth.events.add(AuthState(AuthChangeEvent.signedOut, null));
      await tester.pumpAndSettle();
      expect(c.read(sessionProvider), isNotNull);
      await signOut(tester);
      expect(c.read(sessionProvider), isNull);
      expect((await SharedPreferences.getInstance()).getKeys(), isEmpty);
      expect(auth.serverCalls + auth.localCalls, 0);
    });
  });

  group('chat offline', () {
    Future<void> openChat(WidgetTester tester, ChatRepository repo, {Size size = const Size(360, 780), double scale = 1}) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(ProviderScope(
        overrides: [chatRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(
          theme: RattilTheme.light(),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () => Navigator.of(context)
                      .push(MaterialPageRoute<void>(builder: (_) => const ChatScreen(threadId: 't1', title: 'Aisha'))),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
    }

    for (final (size, scale) in [(const Size(360, 780), 1.0), (const Size(320, 640), 1.3)]) {
      testWidgets('a participants error keeps the cached thread, with Academy (${size.width.toInt()}, $scale)', (tester) async {
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        await db.into(db.cachedMessages).insert(CachedMessagesCompanion.insert(
            id: 'm1', threadId: 't1', senderName: 'Sana (QC)', body: 'Saved message', createdAt: DateTime.utc(2026, 12, 20, 10)));
        final live = StreamController<List<Map<String, dynamic>>>();
        addTearDown(live.close);
        final repo = SupabaseChatRepository(db, 'me',
            participants: (_) async => throw const SocketException('Failed host lookup'), liveRows: (_) => live.stream);
        await openChat(tester, repo, size: size, scale: scale);
        expect(find.text('Saved message'), findsOneWidget);
        expect(find.text('Sana (QC)'), findsOneWidget);

        live.add([
          {'id': 'm1', 'sender_id': 'qc-1', 'body': 'Saved message', 'created_at': '2026-12-20T10:00:00Z'},
          {'id': 'm2', 'sender_id': 'teacher-1', 'body': 'New message', 'created_at': '2026-12-20T11:00:00Z'},
        ]);
        await tester.pumpAndSettle();
        expect(find.text('New message'), findsOneWidget);
        expect(find.text('Academy'), findsNWidgets(2));

        live.addError(const SocketException('Failed host lookup'));
        await tester.pumpAndSettle();
        expect(find.text('New message'), findsOneWidget);
        expect(find.text('Offline. Showing saved messages.'), findsOneWidget);
        expect(find.textContaining('Could not load'), findsNothing);
        expect(find.textContaining('Socket'), findsNothing);
        expect(recentErrors().map((e) => e.where), containsAll(['chatParticipants', 'chatMessages', 'markRead']));
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('markRead errors do not reach the test zone', (tester) async {
      await openChat(tester, _ReadFails());
      expect(find.text('Say assalamu alaikum 👋'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Open'), findsOneWidget);
      expect(recentErrors().where((e) => e.where == 'markRead'), hasLength(2));
      expect(tester.takeException(), isNull);
    });
  });
}
