import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rattil/data/local/app_database.dart';

void main() {
  late AppDatabase db;
  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  CachedSessionsCompanion session(String id, DateTime start) => CachedSessionsCompanion.insert(
        id: id,
        studentId: 'st1',
        studentName: 'Aisha',
        course: 'Nazra',
        startsAt: start,
        endsAt: start.add(const Duration(minutes: 30)),
        status: 'scheduled',
      );

  test('replaceSessionsBetween swaps only the given day', () async {
    final day = DateTime.utc(2027, 1, 4);
    final next = day.add(const Duration(days: 1));
    await db.replaceSessionsBetween(day, next, [session('a', day.add(const Duration(hours: 16)))]);
    await db.replaceSessionsBetween(next, next.add(const Duration(days: 1)),
        [session('tomorrow', next.add(const Duration(hours: 16)))]);

    await db.replaceSessionsBetween(day, next, [
      session('b', day.add(const Duration(hours: 17))),
      session('c', day.add(const Duration(hours: 16))),
    ]);

    final today = await db.sessionsBetween(day, next);
    expect(today.map((s) => s.id), ['c', 'b']); // ordered by start
    final tomorrow = await db.sessionsBetween(next, next.add(const Duration(days: 1)));
    expect(tomorrow.single.id, 'tomorrow');
  });

  test('clearAll empties every table', () async {
    final day = DateTime.utc(2027, 1, 4);
    await db.replaceSessionsBetween(day, day.add(const Duration(days: 1)), [session('a', day)]);
    await db.clearAll();
    expect(await db.select(db.cachedSessions).get(), isEmpty);
  });
}
