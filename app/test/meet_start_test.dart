import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rattil/app.dart';
import 'package:rattil/core/roles.dart';
import 'package:rattil/core/session.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/data/sample_data.dart';
import 'package:rattil/shared/meet_start.dart';
import 'package:url_launcher/url_launcher.dart';
import 'shell_helpers.dart';

void main() {
  test('a refused way of opening Meet falls through to the next', () async {
    final tried = <LaunchMode>[];
    Future<bool> phone(Uri url, LaunchMode mode) async {
      tried.add(mode);
      if (mode == LaunchMode.externalNonBrowserApplication) throw PlatformException(code: 'ACTIVITY_NOT_FOUND');
      return mode == LaunchMode.platformDefault;
    }

    // The Meet app is started by its package first (an empty "Open with"
    // list on some phones otherwise); without it, Meet opens in Chrome.
    final asked = <List<String>>[];
    expect(await openMeetApp(opener: phone, launchPackage: (p) async {
      asked.add(p);
      return true;
    }), isTrue);
    expect(asked.single, meetPackages);
    expect(tried, isEmpty);
    expect(await openMeetApp(opener: phone, launchPackage: (p) async => false), isTrue);
    expect(tried, [LaunchMode.inAppBrowserView, LaunchMode.externalApplication, LaunchMode.platformDefault]);

    tried.clear();
    expect(await openMeetInBrowser(opener: (u, m) async => false), isFalse);
    expect(await openMeetInBrowser(opener: (u, m) async {
      tried.add(m);
      return true;
    }), isTrue);
    expect(tried, [LaunchMode.inAppBrowserView]);
  });

  test('finds the link in a copied Meet invite', () {
    expect(findMeetLink('Join with Google Meet: https://meet.google.com/abc-defg-hij\nOr dial: +44 20 1234'),
        'https://meet.google.com/abc-defg-hij');
    expect(findMeetLink('meet.google.com/xyz-abcd-efg'), 'meet.google.com/xyz-abcd-efg');
    expect(findMeetLink('hello'), isNull);
  });

  test('the class being started and the signed-in person survive an app restart', () async {
    final item = SampleData.todayClasses().last;
    await PendingMeetStart.save(item);
    expect((await PendingMeetStart.load())?.id, item.id);
    await PendingMeetStart.clear();
    expect(await PendingMeetStart.load(), isNull);

    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.read(sessionProvider.notifier).signInDemo(AppRole.qc);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    final back = await restoreSavedUser();
    expect(back?.role, AppRole.qc);
    expect(back?.demo, isTrue);
  });

  testWidgets('back from Google Meet: Rattil reopens the class and pastes the copied link', (tester) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') {
        return {'text': 'Join with Google Meet: https://meet.google.com/abc-defg-hij'};
      }
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));

    // The QC tapped Meet app, then Android closed Rattil.
    final maryam = SampleData.todayClasses().firstWhere((c) => c.studentName == 'Maryam');
    await PendingMeetStart.save(maryam);
    final user = await restoreSavedUser();
    expect(user, isNull);

    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        initialUserProvider.overrideWithValue(const AppUser(id: 'demo-qc', name: 'Demo QC', role: AppRole.qc, demo: true)),
      ],
      child: const RattilApp(),
    ));
    await tester.pumpAndSettle();
    await enterClasses(tester);
    expect(find.textContaining('Maryam · '), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('https://meet.google.com/abc-defg-hij'), findsWidgets);
    expect(find.text('Link found from what you copied. Check it and start the class.'), findsOneWidget);

    await tester.tap(find.text('Start class with this link'));
    await tester.pumpAndSettle();
    expect(find.text('Class started'), findsOneWidget);
    expect(await PendingMeetStart.load(), isNull);
  });
}
