import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/session.dart';
import 'class_item.dart';
import 'local/app_database.dart';
import 'local/database_provider.dart';
import 'sample_data.dart';

/// Reads classes for the signed-in user. Row level security on the server
/// already limits rows to what this user may see (a parent's own learners,
/// a teacher's or QC's team), so the same query serves every role.
class ClassesRepository {
  ClassesRepository(this._db, this._user);
  final AppDatabase _db;
  final AppUser _user;

  Future<List<ClassItem>> today() async {
    if (_user.demo) return SampleData.todayClasses();

    final now = DateTime.now();
    final from = DateTime(now.year, now.month, now.day).toUtc();
    final to = from.add(const Duration(days: 1));

    try {
      final rows = await Supabase.instance.client
          .from('class_sessions')
          .select('id, starts_at, ends_at, status, enrollments!inner(students!inner(id, full_name, course))')
          .gte('starts_at', from.toIso8601String())
          .lt('starts_at', to.toIso8601String())
          .order('starts_at');
      final companions = rows.map((r) {
        final student = r['enrollments']['students'] as Map<String, dynamic>;
        return CachedSessionsCompanion.insert(
          id: r['id'] as String,
          studentId: student['id'] as String,
          studentName: student['full_name'] as String,
          course: student['course'] as String,
          startsAt: DateTime.parse(r['starts_at'] as String).toUtc(),
          endsAt: DateTime.parse(r['ends_at'] as String).toUtc(),
          status: r['status'] as String,
        );
      }).toList();
      await _db.replaceSessionsBetween(from, to, companions);
    } catch (_) {
      // Offline or server error: fall through to the SQLite copy.
    }

    final cached = await _db.sessionsBetween(from, to);
    return cached
        .map((s) => ClassItem(
              id: s.id,
              studentName: s.studentName,
              course: s.course,
              startsAt: s.startsAt,
              endsAt: s.endsAt,
              status: s.status,
            ))
        .toList();
  }
}

final classesRepositoryProvider = Provider<ClassesRepository?>((ref) {
  final user = ref.watch(sessionProvider);
  if (user == null) return null;
  return ClassesRepository(ref.watch(appDatabaseProvider), user);
});

final todayClassesProvider = FutureProvider<List<ClassItem>>((ref) async {
  final repo = ref.watch(classesRepositoryProvider);
  return repo == null ? const [] : repo.today();
});

