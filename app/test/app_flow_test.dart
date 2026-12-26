import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';

import 'shell_helpers.dart';

void main() {
  Widget app(AppDatabase db) => ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: const RattilApp(),
      );

  testWidgets('demo parent signs in, sees today, signs out', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(app(db));

    expect(find.text('Rattil'), findsOneWidget);
    await tester.tap(find.text('I am a Parent'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Continue as Parent'));
    await tester.pumpAndSettle();
    await enterClasses(tester);

    expect(find.text('Demo: sample data, nothing is saved'), findsOneWidget);
    expect(find.text('Aisha'), findsOneWidget);
    expect(find.text('Join class'), findsNWidgets(3));

    await signOut(tester);
    await tester.pumpAndSettle();
    expect(find.text('I am a Parent'), findsOneWidget);
  });

  testWidgets('staff entry offers Teacher, QC and Coordinator', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(app(db));

    await tapWelcome(tester, 'Staff');
    await tester.pumpAndSettle();
    expect(find.text('Continue as Quran Teacher'), findsOneWidget);
    expect(find.text('Continue as QC'), findsOneWidget);
    expect(find.text('Continue as Coordinator'), findsOneWidget);

    await tester.tap(find.text('Continue as QC'));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byType(NavigationBar), matching: find.text('Inbox')), findsOneWidget);
    expect(find.descendant(of: find.byType(NavigationBar), matching: find.text('Team')), findsOneWidget);
  });
}
