import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/core/clock.dart';
import 'package:rattil/data/billing_repository.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/data/sample_data.dart';
import 'shell_helpers.dart';

void main() {
  setUp(DemoBillingStore.reset);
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
    expect(find.text('1 waiting for a team'), findsOneWidget);
    await tester.tap(find.text('Zaid Rahman'));
    await tester.pumpAndSettle();

    expect(find.text('Team Bilal · teaches a sibling'), findsOneWidget); // male team, Ibrahim's
    expect(find.text('Team Amina'), findsNothing);
    // Team first, then pay (B-013): Zaid's place is not paid for in the demo,
    // so the team is held for 48 hours and the family is asked to pay.
    // B-175: the capacity in slots, as on Free slots.
    expect(find.textContaining(RegExp(r'· \d+ of 10 slots free$')), findsOneWidget);
    await tester.tap(find.text('Hold'));
    await tester.pumpAndSettle();
    // B-175: Hold asks first, with the team, the time and how long.
    expect(find.textContaining(RegExp(r'^Hold Team Bilal at \d{1,2}:\d{2} [AP]M .+ for 48 hours\?$')), findsOneWidget);
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.widgetWithText(FilledButton, 'Hold')));
    await tester.pumpAndSettle();

    expect(find.textContaining('Team Bilal is held for Zaid Rahman for 48 hours'), findsOneWidget);
    expect(find.textContaining('Nobody is waiting'), findsOneWidget);
  });

  testWidgets('parent timetable lists classes by day', (tester) async {
    await start(tester);
    await tester.tap(find.text('I am a Parent'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue as Parent'));
    await tester.pumpAndSettle();
    await enterClasses(tester);
    await tester.tap(find.text('Timetable'));
    await tester.pumpAndSettle();
    // This week (Monday to Sunday, local): weekday classes plus today's.
    final now = clock.now();
    final today = DateTime(now.year, now.month, now.day);
    final monday = DateTime(today.year, today.month, today.day - (today.weekday - 1));
    final week = SampleData.classesBetween(monday, DateTime(monday.year, monday.month, monday.day + 7));
    expect(week.length, greaterThanOrEqualTo(15));
    expect(find.textContaining('This week: ${week.length} classes'), findsOneWidget);

    // Today: everyone's class; Maryam's is her assessment.
    await tester.tap(find.byKey(ValueKey('day-${today.weekday}')));
    await tester.pumpAndSettle();
    expect(find.text('Aisha'), findsWidgets);
    expect(find.text('Assessment'), findsOneWidget);

    // A weekend day that is not today has no classes.
    final saturday = today.weekday != DateTime.saturday;
    await tester.tap(find.byKey(ValueKey('day-${saturday ? DateTime.saturday : DateTime.sunday}')));
    await tester.pumpAndSettle();
    expect(find.text('No classes on ${saturday ? 'Saturday' : 'Sunday'}'), findsOneWidget);
  });
}
