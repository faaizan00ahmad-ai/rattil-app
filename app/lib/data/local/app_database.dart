import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'app_database.g.dart';

// SQLite on the phone. It is an offline copy of what the server already
// holds (Postgres in Supabase), so the app opens instantly and today's
// classes, reports and chat still show without internet. The server is
// always the source of truth: never write business data only here.
//
// After changing a table, regenerate with:
//   dart run build_runner build --delete-conflicting-outputs

class CachedLearners extends Table {
  TextColumn get id => text()();
  TextColumn get familyId => text()();
  TextColumn get fullName => text()();
  TextColumn get category => text()(); // child | adult
  TextColumn get course => text()();
  TextColumn get level => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

class CachedSessions extends Table {
  TextColumn get id => text()();
  TextColumn get studentId => text()();
  TextColumn get studentName => text()();
  TextColumn get course => text()();
  DateTimeColumn get startsAt => dateTime()(); // stored in UTC
  DateTimeColumn get endsAt => dateTime()();
  TextColumn get status => text()();

  @override
  Set<Column> get primaryKey => {id};
}

class CachedReports extends Table {
  TextColumn get sessionId => text()();
  TextColumn get studentId => text()();
  DateTimeColumn get classDate => dateTime()();
  TextColumn get attendance => text()();
  TextColumn get covered => text()();
  TextColumn get homework => text().nullable()();
  TextColumn get qcNotes => text().nullable()();
  DateTimeColumn get readAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {sessionId};
}

class CachedMessages extends Table {
  TextColumn get id => text()();
  TextColumn get threadId => text()();
  TextColumn get senderName => text()();
  TextColumn get body => text()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// When each table was last pulled from the server, for incremental sync.
class SyncState extends Table {
  TextColumn get tableKey => text()();
  DateTimeColumn get lastSyncedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {tableKey};
}

@DriftDatabase(tables: [CachedLearners, CachedSessions, CachedReports, CachedMessages, SyncState])
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor]) : super(executor ?? driftDatabase(name: 'rattil'));

  @override
  int get schemaVersion => 1;

  Future<List<CachedSession>> sessionsBetween(DateTime from, DateTime to) {
    return (select(cachedSessions)
          ..where((s) => s.startsAt.isBiggerOrEqualValue(from) & s.startsAt.isSmallerThanValue(to))
          ..orderBy([(s) => OrderingTerm.asc(s.startsAt)]))
        .get();
  }

  Future<void> replaceSessionsBetween(DateTime from, DateTime to, List<CachedSessionsCompanion> rows) {
    return transaction(() async {
      await (delete(cachedSessions)
            ..where((s) => s.startsAt.isBiggerOrEqualValue(from) & s.startsAt.isSmallerThanValue(to)))
          .go();
      await batch((b) => b.insertAll(cachedSessions, rows));
    });
  }

  /// Called on sign-out so the next user on this phone sees nothing.
  Future<void> clearAll() => transaction(() async {
        for (final table in allTables) {
          await delete(table).go();
        }
      });
}
