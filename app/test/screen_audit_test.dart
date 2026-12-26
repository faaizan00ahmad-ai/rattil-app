// Screen audit: fixes found by going through every role's screens.
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/core/theme.dart';
import 'package:rattil/core/domain.dart';
import 'package:rattil/core/roles.dart';
import 'package:rattil/data/complaints_repository.dart';
import 'package:rattil/data/notifications_repository.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/shared/async_view.dart';
import 'package:rattil/shared/notifications_screen.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;
import 'shell_helpers.dart';

void main() {
  Finder tab(String label) => find.descendant(of: find.byType(NavigationBar), matching: find.text(label));

  Future<void> start(WidgetTester tester, String entry, String role) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(ProviderScope(overrides: [appDatabaseProvider.overrideWithValue(db)], child: const RattilApp()));
    await tapWelcome(tester, entry);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue as $role'));
    await tester.pumpAndSettle();
    await enterClasses(tester);
  }

  test('errors shown to people are plain English, never exception names', () {
    expect(friendlyError(StateError('Pick a time first')), 'Pick a time first');
    // B-313: by code: words written for people (22023) show, others never do.
    expect(friendlyError(const PostgrestException(message: 'not your class', code: '22023')), 'Not your class.');
    expect(friendlyError(const PostgrestException(message: 'Not your class')), 'Something went wrong on our side. Please try again.');
    expect(friendlyError(Exception('SocketException: Failed host lookup')), 'No connection. Check your internet and try again.');
    expect(friendlyError(Exception('boom')), 'Something went wrong. Please try again.');
    expect(friendlyError(TypeError()), isNot(contains('TypeError')));
  });

  test('counts read naturally', () {
    expect(plural(1, 'learner'), '1 learner');
    expect(plural(3, 'learner'), '3 learners');
    expect(plural(1, 'class', 'classes'), '1 class');
    expect(plural(0, 'class', 'classes'), '0 classes');
  });

  testWidgets('a selected chip has white text on its black pill', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: RattilTheme.light(),
      home: Scaffold(
        body: Column(children: [
          ChoiceChip(label: const Text('On'), selected: true, onSelected: (_) {}),
          ChoiceChip(label: const Text('Off'), selected: false, onSelected: (_) {}),
        ]),
      ),
    ));
    Color? colorOf(String t) => tester.widget<RichText>(find.descendant(of: find.text(t), matching: find.byType(RichText))).text.style?.color;
    expect(colorOf('On'), Colors.white);
    expect(colorOf('Off'), RattilColors.ink);
  });

  testWidgets('parent Today names the time zone and says where each class stands', (tester) async {
    await start(tester, 'I am a Parent', 'Parent');
    expect(find.textContaining('Times are in your time zone'), findsOneWidget);
    // R5-6: each class has its Join, enabled or waiting for the QC.
    expect(find.byWidgetPredicate((w) => w is Text && (w.data == 'Join class' || w.data == 'Waiting for the QC')), findsWidgets);
    // Every class shows a status line: live, starts in, waiting, finished (R5-6).
    expect(
      find.byWidgetPredicate((w) => w is Text && RegExp(r'^(Live now|Class room open|Starts in|Starts at|Waiting for the QC|Finished)').hasMatch(w.data ?? '')),
      findsWidgets,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the Admin dashboard counts the same open complaints the office handles', (tester) async {
    await start(tester, 'Admin', 'Admin');
    expect(DemoComplaintsRepository.openCount, greaterThan(1));
    expect(find.text('${DemoComplaintsRepository.openCount}'), findsWidgets);
    expect(find.text('Open complaints'), findsOneWidget);
    await tester.tap(tab('Staff'));
    await tester.pumpAndSettle();
    expect(find.text('1 learner'), findsOneWidget); // not "1 learners"
    expect(tester.takeException(), isNull);
  });

  test('attendance follows the business rules: Late at 10 minutes, Absent at 20', () {
    expect(lateAfterMinutes, 10);
    expect(absentAfterMinutes, 20);
  });

  test('a notice opens the screen it is about', () {
    expect(tabsForNotice('daily_report'), contains('Reports'));
    expect(tabsForNotice('billing'), contains('Account'));
    // B-104: the QC's messages are in the Inbox tab.
    expect(tabsForNotice('chat'), ['Messages', 'Inbox']);
    expect(tabsForNotice('something_new'), isEmpty);
  });

  test('family notices go to the family only', () async {
    for (final role in [AppRole.teacher, AppRole.qc, AppRole.coordinator, AppRole.admin, AppRole.learner]) {
      final titles = (await DemoNotificationsRepository(role: role).recent()).map((n) => n.title);
      expect(titles, isNot(contains('Payment received')), reason: role.name);
      expect(titles.where((t) => t.startsWith('Daily report for')), isEmpty, reason: role.name);
    }
    final parent = (await DemoNotificationsRepository().recent()).map((n) => n.title);
    expect(parent, contains('Payment received'));
  });

  testWidgets('tapping a notice opens its tab', (tester) async {
    await start(tester, 'I am a Parent', 'Parent');
    await tester.tap(find.byTooltip('Notifications'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Payment received'), 200,
        scrollable: find.descendant(of: find.byType(NotificationsScreen), matching: find.byType(Scrollable)).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Payment received'));
    await tester.pumpAndSettle();
    expect(find.byType(NotificationsScreen), findsNothing);
    expect(tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        tester.widget<NavigationBar>(find.byType(NavigationBar)).destinations.indexWhere(
            (d) => d is NavigationDestination && d.label == 'Account'));
  });
}
