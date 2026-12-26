// R5-4 (B-313, B-311): one plain sentence for any error, and one red style
// for actions that cannot be undone. Nothing here depends on the time of
// day: the class-sheet and makeup tests set a fixed clock.
import 'dart:async' show TimeoutException;
import 'dart:io' show SocketException;

import 'package:clock/clock.dart' as package_clock;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/core/clock.dart';
import 'package:rattil/core/demo_people.dart';
import 'package:rattil/core/session.dart';
import 'package:rattil/core/theme.dart';
import 'package:rattil/data/account_repository.dart';
import 'package:rattil/data/consents_repository.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/data/sample_data.dart';
import 'package:rattil/features/admin/staff_person_screen.dart';
import 'package:rattil/shared/async_view.dart';
import 'package:rattil/shared/class_actions.dart';
import 'package:rattil/shared/text_dialog.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show FunctionException, PostgrestException;

import 'shell_helpers.dart' as shell;

/// Books nothing: the server says the team already has a class then.
class _ClashingAccounts extends DemoAccountRepository {
  @override
  Future<void> bookMakeup(String creditId, DateTime startsAt) async =>
      throw const PostgrestException(message: 'anything', code: '23P01');
}

PostgrestException pg(String code, [String message = 'duplicate key value violates unique constraint "x_pkey"']) =>
    PostgrestException(message: message, code: code, details: 'Key (id)=(1) already exists.', hint: 'smallint out of range');

Color? confirmColour(WidgetTester tester, String label) {
  final b = tester.widget<FilledButton>(find.widgetWithText(FilledButton, label));
  return b.style?.backgroundColor?.resolve(const {});
}

void main() {
  package_clock.Clock? saved;
  setUp(() {
    saved = debugClockOverride;
    SharedPreferences.setMockInitialValues({});
  });
  tearDown(() => debugSetClock(saved));

  group('userMessage', () {
    test('maps server errors by code, never shows a database\'s words', () {
      expect(userMessage(pg('42501')), "You can't do this with your account. If you think you should, ask the academy.");
      expect(userMessage(pg('23505')), 'This clashes with something already saved. Refresh and try again.');
      expect(userMessage(pg('23P01')), 'This clashes with something already saved. Refresh and try again.');
      expect(userMessage(pg('40001')), 'Someone else changed this just now. Refresh and try again.');
      expect(userMessage(pg('22023', 'this class has already started')), 'This class has already started.');
      expect(userMessage(pg('P0001', 'Pick a time in the future.')), 'Pick a time in the future.');
      final unknown = userMessage(pg('22003', 'smallint out of range'));
      expect(unknown, 'Something went wrong on our side. Please try again.');
      for (final m in [userMessage(pg('XX000')), userMessage(pg('23505')), unknown]) {
        expect(m, isNot(contains('duplicate key')));
        expect(m, isNot(contains('smallint')));
        expect(m, isNot(contains('Key (id)')));
      }
    });

    test('edge functions: their short error, else the generic line', () {
      expect(userMessage(const FunctionException(status: 400, details: {'error': 'Your card was declined.'})), 'Your card was declined.');
      expect(userMessage(FunctionException(status: 500, details: {'error': 'x' * 300})), 'Something went wrong on our side. Please try again.');
      expect(userMessage(const FunctionException(status: 500, details: 'boom')), 'Something went wrong on our side. Please try again.');
    });

    test('Dart\'s own errors and connection problems read plainly', () {
      expect(userMessage(StateError('No element')), 'Something went wrong. Please try again.');
      expect(userMessage(StateError('Bad state: x')), 'Something went wrong. Please try again.');
      expect(userMessage(StateError('Too many elements')), 'Something went wrong. Please try again.');
      expect(userMessage(StateError('This class has already been reported.')), 'This class has already been reported.');
      expect(userMessage(const SocketException('Failed host lookup: x.supabase.co')), 'No connection. Check your internet and try again.');
      expect(userMessage(TimeoutException('slow')), 'This is taking too long. Check your connection and try again.');
      expect(friendlyError(pg('23505')), 'This clashes with something already saved. Refresh and try again.');
    });
  });

  testWidgets('LoadError tells the person what to do if it keeps happening', (tester) async {
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: LoadError(what: 'your classes', error: pg('XX000'), onRetry: () {}))));
    expect(find.text('Could not load your classes. Something went wrong on our side. Please try again.'), findsOneWidget);
    expect(find.text('If this keeps happening, tell the academy.'), findsOneWidget);
    expect(tester.widget<Text>(find.text('If this keeps happening, tell the academy.')).style?.color, RattilColors.ink2);
  });

  group('the shared dialogs fit small phones', () {
    for (final (size, scale) in [(const Size(360, 780), 1.0), (const Size(320, 640), 1.3)]) {
      testWidgets('at ${size.width.toInt()} x ${size.height.toInt()}, text ${scale}x', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(MaterialApp(
          theme: RattilTheme.light(),
          builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
          home: Builder(
            builder: (context) => Scaffold(
              body: Column(children: [
                TextButton(
                    onPressed: () => confirmAction(context,
                        title: 'End Ustadha Amina\'s employment?',
                        message: 'Ustadha Amina is signed out and cannot sign in. Past classes, reports and pay stay on record.',
                        confirm: 'End employment',
                        destructive: true),
                    child: const Text('confirm')),
                TextButton(
                    onPressed: () => showTextDialog<bool>(context,
                        title: 'Delete account?',
                        message: 'Your subscription is cancelled and your learners, classes, reports and messages are erased. '
                            'This cannot be undone.',
                        label: 'Type DELETE',
                        actions: const [('Delete account', true)],
                        destructive: true,
                        mustType: 'DELETE'),
                    child: const Text('type')),
              ]),
            ),
          ),
        ));
        await tester.tap(find.text('confirm'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(confirmColour(tester, 'End employment'), RattilColors.bad);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('type'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('Type DELETE in capital letters.'), findsOneWidget);
        expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Delete account')).onPressed, isNull);
        await tester.enterText(find.byType(TextField), 'Delete');
        await tester.pump();
        expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Delete account')).onPressed, isNull);
        await tester.enterText(find.byType(TextField), 'DELETE');
        await tester.pump();
        expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Delete account')).onPressed, isNotNull);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('destructive confirms are red filled', () {
    Future<void> startAs(WidgetTester tester, String personId, {List<Override> extra = const []}) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final p = demoPersonById(personId)!;
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await tester.pumpWidget(ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          initialUserProvider.overrideWithValue(AppUser(id: p.id, name: p.name, role: p.role, demo: true)),
          ...extra,
        ],
        child: const RattilApp(),
      ));
      await tester.pumpAndSettle();
      await shell.enterClasses(tester);
    }

    Future<void> scrollTo(WidgetTester tester, Finder target) async {
      await tester.dragUntilVisible(target, find.byType(Scrollable).first, const Offset(0, -250));
      await tester.pumpAndSettle();
    }

    testWidgets('Parent, Account, Delete account: off until DELETE is typed, then red', (tester) async {
      await startAs(tester, 'demo-parent');
      await tester.tap(find.text('Account'));
      await tester.pumpAndSettle();
      await scrollTo(tester, find.text('Delete account'));
      await tester.tap(find.text('Delete account'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final confirm = find.widgetWithText(FilledButton, 'Delete account');
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
      expect(find.textContaining('Not deleted'), findsNothing);
      await tester.enterText(find.byType(TextField), 'DELETE');
      await tester.pump();
      expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);
      expect(confirmColour(tester, 'Delete account'), RattilColors.bad);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
    });

    testWidgets('Parent, Account, Withdraw consent: red text on the page, red filled confirm', (tester) async {
      await startAs(tester, 'demo-parent');
      await tester.tap(find.text('Account'));
      await tester.pumpAndSettle();
      final aisha = find.text('Aisha · ${ConsentKind.label(ConsentKind.dataProcessing)}');
      await scrollTo(tester, aisha);
      final withdraw = find.descendant(
          of: find.ancestor(of: aisha, matching: find.byType(ListTile)), matching: find.widgetWithText(TextButton, 'Withdraw'));
      expect(tester.widget<TextButton>(withdraw).style?.foregroundColor?.resolve(const {}), RattilColors.bad);
      await tester.tap(withdraw);
      await tester.pumpAndSettle();
      expect(find.text('Withdraw consent?'), findsOneWidget);
      expect(confirmColour(tester, 'Withdraw'), RattilColors.bad);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
    });

    testWidgets('Admin, Staff, a person, End employment: red filled confirm', (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      // Nadia (c1) is on no team, so ending her employment is offered.
      await tester.pumpWidget(ProviderScope(
        child: MaterialApp(theme: RattilTheme.light(), home: const StaffPersonScreen(staffId: 'c1')),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('End employment'));
      await tester.pumpAndSettle();
      expect(find.text("End Nadia's employment?"), findsOneWidget);
      expect(confirmColour(tester, 'End employment'), RattilColors.bad);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
    });

    testWidgets('the class sheet\'s Cancel class: red text, then a red filled confirm', (tester) async {
      debugSetClock(package_clock.Clock.fixed(DateTime.utc(2026, 12, 22, 7)));
      await startAs(tester, 'demo-parent');
      final now = clock.now();
      final c = SampleData.classesBetween(now.add(const Duration(days: 2)), now.add(const Duration(days: 9))).first;
      openClassActions(tester.element(find.byType(NavigationBar)), c);
      await tester.pumpAndSettle();
      final trigger = find.widgetWithText(TextButton, 'Cancel this class');
      expect(tester.widget<TextButton>(trigger).style?.foregroundColor?.resolve(const {}), RattilColors.bad);
      await tester.tap(trigger);
      await tester.pumpAndSettle();
      expect(find.text('Keep the class'), findsOneWidget);
      expect(confirmColour(tester, 'Cancel class'), RattilColors.bad);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Keep the class'));
      await tester.pumpAndSettle();
    });

    testWidgets('requests overlap uses the error code', (tester) async {
      debugSetClock(package_clock.Clock.fixed(DateTime.utc(2026, 12, 22, 12)));
      await startAs(tester, 'demo-coordinator', extra: [accountRepositoryProvider.overrideWithValue(_ClashingAccounts())]);
      await tester.tap(find.text('Requests'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Book'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('PKT').first);
      await tester.pumpAndSettle();
      expect(find.text('The team is busy then. Pick another time.'), findsOneWidget);
      expect(find.textContaining('anything'), findsNothing);
    });
  });
}
