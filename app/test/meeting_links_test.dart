import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/core/clock.dart';
import 'package:rattil/app.dart';
import 'package:rattil/core/roles.dart';
import 'package:rattil/core/session.dart';
import 'package:rattil/data/class_link_repository.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/data/sample_data.dart';
import 'package:rattil/features/qc/start_class_sheet.dart';
import 'shell_helpers.dart';

void main() {
  Future<void> startAsQc(WidgetTester tester, {Size size = const Size(1200, 4000)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') return {'text': 'Join: https://meet.google.com/tst-abcd-efg'};
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        initialUserProvider.overrideWithValue(const AppUser(id: 'demo-qc', name: 'Sana', role: AppRole.qc, demo: true)),
      ],
      child: const RattilApp(),
    ));
    await tester.pumpAndSettle();
    await enterClasses(tester);
  }

  test('Join opens 10 minutes before the start for the family and Teacher; the QC sees it at once', () {
    final start = DateTime.utc(2026, 12, 21, 16);
    final early = start.subtract(const Duration(minutes: 30));
    final near = start.subtract(const Duration(minutes: 10));
    expect(linkOpenFor('family', start, early), isFalse);
    expect(linkOpenFor('teacher', start, early), isFalse);
    expect(linkOpenFor('qc', start, early), isTrue);
    expect(linkOpenFor('observer', start, early), isTrue);
    expect(linkOpenFor('family', start, near), isTrue);
  });

  test('a link prepared for a later day waits for the family; a finished class takes none', () async {
    final qc = DemoClassLinkRepository('qc');
    final room = await qc.saveRoom('Team room', 'meet.google.com/abc-defg-hij');
    expect((await qc.rooms()).single.label, 'Team room');

    final now = clock.now().toUtc();
    final later = SampleData.classesBetween(now.add(const Duration(days: 1)), now.add(const Duration(days: 8))).first;
    await qc.setLink(later.id, room.url);
    expect((await qc.info(later.id)).meetUrl, room.url);
    final family = await DemoClassLinkRepository('family').info(later.id);
    expect(family.meetUrl, isNull);
    expect(family.canJoin, isFalse);
    expect((await qc.upcoming()).firstWhere((u) => u.item.id == later.id).meetUrl, room.url);

    await qc.clearLink(later.id);
    expect((await qc.info(later.id)).meetUrl, isNull);

    final past = SampleData.classesBetween(now.subtract(const Duration(days: 8)), now.subtract(const Duration(hours: 2))).last;
    expect(() => qc.setLink(past.id, room.url), throwsStateError);

    await qc.deleteRoom(room.id);
    expect(await qc.rooms(), isEmpty);
  });

  testWidgets('QC makes a test meeting, saves the link and attaches it to upcoming classes', (tester) async {
    await startAsQc(tester);
    await tester.tap(find.text('Meet links'));
    await tester.pumpAndSettle();
    expect(find.text('No saved links yet'), findsOneWidget);
    // B-138: Upcoming classes come first, then saved links; the test
    // meeting is last and starts closed.
    expect(tester.getTopLeft(find.text('Upcoming classes')).dy, lessThan(tester.getTopLeft(find.text('My saved links')).dy));
    expect(find.text('Test meeting link'), findsNothing);
    await tester.ensureVisible(find.text('Test meeting'));
    await tester.tap(find.text('Test meeting'));
    await tester.pumpAndSettle();

    // Back from Meet with a copied link: paste, then save it with a name.
    await tester.tap(find.byTooltip('Paste'));
    await tester.pumpAndSettle();
    expect(find.text('https://meet.google.com/tst-abcd-efg'), findsOneWidget);
    await tester.tap(find.text('Save link'));
    await tester.pumpAndSettle();
    await tester.enterText(find.descendant(of: find.byType(AlertDialog), matching: find.byType(TextField)), 'Aisha room');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Aisha room'), findsOneWidget);

    // Add one more made ahead in Meet ("Create a meeting for later").
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'meet.google.com/tea-mroo-mab');
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Team room');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Team room'), findsOneWidget);

    // Upcoming: attach the saved room to all of Yusuf's classes this week.
    final yusuf = find.textContaining('· Yusuf');
    await tester.ensureVisible(yusuf.first);
    await tester.pumpAndSettle();
    await tester.tap(yusuf.first);
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(BottomSheet), matching: find.text('Team room')));
    await tester.tap(find.textContaining('Use for all'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Attach link'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Link attached to'), findsOneWidget);
    final classes = await DemoClassLinkRepository('qc').upcoming();
    final ofYusuf = classes.where((u) => u.item.studentName == 'Yusuf');
    expect(ofYusuf.length, greaterThan(1));
    expect(ofYusuf.every((u) => u.meetUrl == 'https://meet.google.com/tea-mroo-mab'), isTrue);
    expect(classes.where((u) => u.item.studentName == 'Aisha').every((u) => u.meetUrl == null), isTrue);
  });

  testWidgets('Start class offers the saved links', (tester) async {
    await DemoClassLinkRepository('qc').saveRoom('Team room', 'https://meet.google.com/tea-mroo-mab');
    await startAsQc(tester);
    final aisha = SampleData.todayClasses().firstWhere((c) => c.studentName == 'Aisha');
    unawaited(StartClassSheet.open(tester.element(find.byType(NavigationBar)), aisha));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Use saved link: Team room'));
    await tester.pumpAndSettle();
    expect(DemoClassLinkRepository.linkFor(aisha.id), 'https://meet.google.com/tea-mroo-mab');
  });

  testWidgets('Meet links fit a phone', (tester) async {
    await DemoClassLinkRepository('qc').saveRoom('A rather long name for the team meeting room', 'https://meet.google.com/tea-mroo-mab');
    await startAsQc(tester, size: const Size(360, 780));
    await tester.tap(find.text('Meet links'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).first, const Offset(0, -3000));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Test meeting'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).first, const Offset(0, -1500));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
