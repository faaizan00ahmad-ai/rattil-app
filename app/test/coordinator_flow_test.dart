import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';

void main() {
  Future<void> start(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(ProviderScope(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
      child: const RattilApp(),
    ));
  }

  testWidgets('coordinator allots a waiting learner to a suggested team', (tester) async {
    await start(tester);
    await tester.tap(find.text('Staff'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue as Coordinator'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Allotment'));
    await tester.pumpAndSettle();
    expect(find.text('3 waiting for a team'), findsOneWidget);
    await tester.tap(find.text('Zara Ahmed'));
    await tester.pumpAndSettle();

    expect(find.text('Team Khadija'), findsOneWidget); // female team only
    await tester.tap(find.text('Confirm'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Zara Ahmed joined Team Khadija'), findsOneWidget);
    expect(find.text('2 waiting for a team'), findsOneWidget);
  });

  testWidgets('parent timetable lists classes by day', (tester) async {
    await start(tester);
    await tester.tap(find.text('I am a Parent'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue as Parent'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Timetable'));
    await tester.pumpAndSettle();
    expect(find.textContaining('This week: 15 classes'), findsOneWidget);

    // Monday: everyone's first class this week; Maryam's is her assessment.
    await tester.tap(find.byKey(const ValueKey('day-1')));
    await tester.pumpAndSettle();
    expect(find.text('Aisha'), findsWidgets);
    expect(find.text('Assessment'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('day-6')));
    await tester.pumpAndSettle();
    expect(find.text('No classes on Saturday'), findsOneWidget);
  });
}
