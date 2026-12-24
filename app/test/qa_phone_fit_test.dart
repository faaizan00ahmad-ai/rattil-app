// QA round 1: Parent, Admin and Coordinator tabs on a 360 x 780 phone.
// (QC, Teacher, learner and oversight screens already have such tests.)
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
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
    await tester.tap(find.text(entry));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue as $role'));
    await tester.pumpAndSettle();
    await enterClasses(tester);
    expect(tester.takeException(), isNull, reason: '$role first screen');
  }

  Future<void> visit(WidgetTester tester, List<String> tabs) async {
    for (final t in tabs) {
      await tester.tap(tab(t));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: t);
    }
  }

  testWidgets('parent tabs fit a phone', (tester) async {
    await start(tester, 'I am a Parent', 'Parent');
    await visit(tester, ['Timetable', 'Reports', 'Messages', 'Account', 'Today']);
  });

  testWidgets('admin tabs fit a phone', (tester) async {
    await start(tester, 'Admin', 'Admin');
    await visit(tester, ['Classes', 'QCs', 'Staff', 'Payroll', 'Overview']);
    // B-104: Settings opens from the profile menu.
    await tapProfileItem(tester, 'Settings');
    expect(tester.takeException(), isNull);
  });

  testWidgets('coordinator tabs fit a phone', (tester) async {
    await start(tester, 'Staff', 'Coordinator');
    await visit(tester, ['QCs', 'Allotment', 'Requests', 'Complaints', 'Classes']);
  });
}
