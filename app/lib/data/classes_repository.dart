import 'package:rattil/core/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/learner_focus.dart';
import '../core/roles.dart';
import '../core/session.dart';
import '../core/shift.dart';
import 'class_flow_repository.dart';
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
    final now = clock.now();
    final from = DateTime(now.year, now.month, now.day).toUtc();
    return between(from, from.add(const Duration(days: 1)));
  }

  /// The staff's night shift (B-122): 12:00 noon Pakistan time to 11:59
  /// the next day, so classes after midnight stay on the same "Today".
  Future<List<ClassItem>> shift(StaffShift shift) async {
    if (_user.demo) {
      final now = clock.now();
      if (shiftAt(now) == shift) return SampleData.shiftClasses(shift);
      // An earlier shift: the demo's past classes (their reports are seeded).
      if (!shift.end.isAfter(now.toUtc())) return SampleData.recentClasses().where((c) => shift.contains(c.startsAt)).toList();
      return SampleData.classesBetween(shift.start, shift.end);
    }
    return between(shift.start, shift.end);
  }

  /// Classes starting in [from, to). Fetches from the server and refreshes
  /// the SQLite copy for that range; when offline, returns the copy.
  Future<List<ClassItem>> between(DateTime from, DateTime to) async {
    if (_user.demo) {
      return SampleData.classesBetween(from, to);
    }

    try {
      final rows = await Supabase.instance.client
          .from('class_sessions')
          .select('id, starts_at, ends_at, status, is_assessment, enrollments!inner(students!inner(id, full_name, course))')
          .gte('starts_at', from.toUtc().toIso8601String())
          .lt('starts_at', to.toUtc().toIso8601String())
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
          status: (r['is_assessment'] == true) ? 'assessment' : r['status'] as String,
        );
      }).toList();
      await _db.replaceSessionsBetween(from.toUtc(), to.toUtc(), companions);
    } catch (_) {
      // Offline or server error: fall through to the SQLite copy.
    }

    final cached = await _db.sessionsBetween(from.toUtc(), to.toUtc());
    final items = cached
        .map((s) => ClassItem(
              id: s.id,
              studentId: s.studentId,
              studentName: s.studentName,
              course: s.course,
              startsAt: s.startsAt,
              endsAt: s.endsAt,
              status: s.status,
            ))
        .toList();
    return _withZones(items);
  }

  /// Staff see the family's time next to theirs (B-124). Parents and
  /// learners are in their own zone, and offline the times show alone.
  Future<List<ClassItem>> _withZones(List<ClassItem> items) async {
    const staff = {AppRole.teacher, AppRole.qc, AppRole.coordinator, AppRole.admin};
    if (!staff.contains(_user.role) || items.isEmpty) return items;
    try {
      final zones = await SupabaseClassFlowRepository().homeZones(items.map((c) => c.studentId).toSet().toList());
      return [for (final c in items) c.withZone(zones[c.studentId])];
    } catch (_) {
      return items;
    }
  }
}

final classesRepositoryProvider = Provider<ClassesRepository?>((ref) {
  final user = ref.watch(sessionProvider);
  if (user == null) return null;
  return ClassesRepository(ref.watch(appDatabaseProvider), user);
});

List<ClassItem> _forLearner(List<ClassItem> items, String? learner) =>
    learner == null ? items : items.where((c) => c.studentName == learner).toList();

/// The Teacher's and QC's "Today": tonight's shift (B-122). Keyed by the
/// shift, so the list moves on at noon Pakistan time.
final shiftClassesProvider = FutureProvider.family<List<ClassItem>, StaffShift>((ref, shift) async {
  final repo = ref.watch(classesRepositoryProvider);
  return repo == null ? const [] : repo.shift(shift);
});

/// The shift before [shift], for "Still to do" (classes of the last 24
/// hours with remarks, attendance or a report missing).
final previousShiftClassesProvider = FutureProvider.family<List<ClassItem>, StaffShift>((ref, shift) async {
  final repo = ref.watch(classesRepositoryProvider);
  if (repo == null) return const [];
  final items = await repo.shift(shift.previous);
  return items.where((c) => c.status != 'cancelled').toList();
});

final todayClassesProvider = FutureProvider<List<ClassItem>>((ref) async {
  final repo = ref.watch(classesRepositoryProvider);
  final learner = ref.watch(focusedLearnerProvider);
  return repo == null ? const [] : _forLearner(await repo.today(), learner);
});


/// The next 4 weeks of classes, for the Timetable tab.
final upcomingClassesProvider = FutureProvider<List<ClassItem>>((ref) async {
  final repo = ref.watch(classesRepositoryProvider);
  final learner = ref.watch(focusedLearnerProvider);
  if (repo == null) return const [];
  final now = clock.now();
  final from = DateTime(now.year, now.month, now.day);
  return _forLearner(await repo.between(from, from.add(const Duration(days: 28))), learner);
});

/// One week of classes (Monday to Sunday, local time), for the Timetable.
final weekClassesProvider = FutureProvider.family<List<ClassItem>, DateTime>((ref, monday) async {
  final repo = ref.watch(classesRepositoryProvider);
  final learner = ref.watch(focusedLearnerProvider);
  if (repo == null) return const [];
  return _forLearner(await repo.between(monday, monday.add(const Duration(days: 7))), learner);
});
