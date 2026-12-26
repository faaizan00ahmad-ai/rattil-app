// The class sheet (B-143, B-274, lib/shared/class_actions.dart): its actions
// close the sheet first, then run from the page under it, so Cancel this
// class cancels and Join class still opens when the server is slow.
import 'package:clock/clock.dart' as package_clock;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/core/clock.dart';
import 'package:rattil/core/roles.dart';
import 'package:rattil/core/session.dart';
import 'package:rattil/data/class_item.dart';
import 'package:rattil/data/class_link_repository.dart';
import 'package:rattil/data/classes_repository.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/data/sample_data.dart';
import 'package:rattil/shared/class_actions.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'shell_helpers.dart' as shell;

/// A server that answers like a real one: after a network round trip.
class _SlowLinks extends Fake implements ClassLinkRepository {
  @override
  Future<ClassLink> info(String sessionId) async {
    await Future<void>.delayed(const Duration(milliseconds: 800));
    return ClassLink(provider: 'google_meet', role: 'family');
  }
}

void main() {
  package_clock.Clock? saved;
  setUp(() {
    saved = debugClockOverride;
    SharedPreferences.setMockInitialValues({});
  });
  tearDown(() => debugSetClock(saved));

  const parent = AppUser(id: 'demo-parent', name: 'Ahmed Khan', role: AppRole.parent, demo: true);

  Future<void> start(WidgetTester tester, {List<Override> extra = const []}) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        initialUserProvider.overrideWithValue(parent),
        ...extra,
      ],
      child: const RattilApp(),
    ));
    await tester.pumpAndSettle();
    await shell.enterClasses(tester);
  }

  testWidgets('Cancel this class from the class sheet cancels the class', (tester) async {
    debugSetClock(package_clock.Clock.fixed(DateTime.utc(2026, 12, 22, 7)));
    await start(tester);
    final now = clock.now();
    final c = SampleData.classesBetween(now.add(const Duration(days: 2)), now.add(const Duration(days: 9))).first;
    openClassActions(tester.element(find.byType(NavigationBar)), c);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel this class'));
    // (see the SnackBar text printed below on failure)
    await tester.pumpAndSettle();
    expect(find.text('Keep the class'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Cancel class'));
    await tester.pumpAndSettle();
    // The cancel reached the repository and the parent was told.
    final shown = find.descendant(of: find.byType(SnackBar), matching: find.byType(Text)).evaluate().map((e) => (e.widget as Text).data).join(' | ');
    expect(tester.takeException(), isNull);
    expect(DemoClassChanges.cancelled[c.id], isNotNull, reason: 'the class was never cancelled; the parent saw: "$shown"');
    expect(find.textContaining('Class cancelled.'), findsOneWidget);
  });

  testWidgets('Join class from the class sheet still answers when the server is slow', (tester) async {
    final soon = DateTime.utc(2026, 12, 22, 18);
    debugSetClock(package_clock.Clock.fixed(soon.subtract(const Duration(minutes: 2))));
    await start(tester, extra: [classLinkRepositoryProvider.overrideWithValue(_SlowLinks())]);
    final item = ClassItem(
        id: 'today-Aisha', studentId: 'demo-Aisha', studentName: 'Aisha', course: 'Noorani Qaida',
        startsAt: soon, endsAt: soon.add(const Duration(minutes: 30)), status: 'scheduled');
    openClassActions(tester.element(find.byType(NavigationBar)), item);
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(ClassActionsSheet), matching: find.text('Join class')));
    // Frames keep coming while the request is out, as on a phone.
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
    // No Meet link yet: the parent is told it has not started (R5-6), from
    // the page under the closed sheet.
    expect(find.text('Not started yet'), findsOneWidget, reason: 'Join class did nothing: the sheet context was unmounted');
  });
}
