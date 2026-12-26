import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rattil/core/formats.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/core/clock.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/data/sample_data.dart';
import 'shell_helpers.dart';

/// The demo must work at any time of day (morning, after the UK afternoon
/// classes, the US evening and just before midnight).
void main() {
  /// Runs [body] with the app's clock at [t] (ticking from there), then puts
  /// the clock back (the suite may itself run on a faked clock).
  T at<T>(DateTime t, T Function() body) {
    final before = debugClockOverride;
    final started = DateTime.now();
    debugSetClock(Clock(() => t.add(DateTime.now().difference(started)).toLocal()));
    try {
      final result = body();
      if (result is Future) {
        return result.whenComplete(() => debugSetClock(before)) as T;
      }
      debugSetClock(before);
      return result;
    } catch (_) {
      debugSetClock(before);
      rethrow;
    }
  }

  final times = [
    DateTime.utc(2026, 12, 21, 8),
    DateTime.utc(2026, 12, 21, 16, 45),
    DateTime.utc(2026, 12, 21, 20),
    DateTime.utc(2026, 12, 21, 23, 50),
  ];

  for (final t in times) {
    final label = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')} UTC';

    test('today\'s demo classes at $label: one under way, one opening, one later', () {
      at(t, () {
        final today = SampleData.todayClasses();
        final aisha = today.firstWhere((c) => c.studentName == 'Aisha');
        expect(aisha.startsAt.isAfter(t), isFalse);
        expect(aisha.endsAt.isAfter(t), isTrue);
        final yusuf = today.firstWhere((c) => c.studentName == 'Yusuf');
        expect(yusuf.startsAt.difference(t).inMinutes, inInclusiveRange(0, 10));
        final maryam = today.firstWhere((c) => c.studentName == 'Maryam');
        expect(maryam.startsAt.isAfter(yusuf.startsAt), isTrue);
        // The Timetable shows the same classes for today.
        final local = t.toLocal();
        final midnight = DateTime(local.year, local.month, local.day);
        final ids = SampleData.classesBetween(midnight, midnight.add(const Duration(days: 2))).map((c) => c.id);
        expect(ids, containsAll(['today-Aisha', 'today-Yusuf']));
        // Past classes are on earlier local days only.
        expect(SampleData.recentClasses().every((c) => c.startsAt.toLocal().isBefore(midnight)), isTrue);
      });
    });

    testWidgets('Learner Home shows Join class at $label', (tester) async {
      await at(t, () async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final db = AppDatabase(NativeDatabase.memory());
        addTearDown(db.close);
        await tester.pumpWidget(ProviderScope(overrides: [appDatabaseProvider.overrideWithValue(db)], child: const RattilApp()));
        await tester.pumpAndSettle();
        await tester.tap(find.text('I am a Learner'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Continue as Learner'));
        await tester.pumpAndSettle();
        await enterClasses(tester);
        await expectHomeGreets(tester, 'Aisha');
        // R5-6: Aisha's class is under way and waits for the QC to start it.
        expect(find.text('Waiting for the QC'), findsOneWidget);
        expect(find.text('Waiting for your QC to start the class.'), findsOneWidget);
        // The app read the faked time: the card shows Aisha's class built around it.
        final aisha = at(t, SampleData.todayClasses).firstWhere((c) => c.studentName == 'Aisha');
        expect(find.text('Today, ${localTime(aisha.startsAt)}'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    });
  }
}
