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

/// [d] moved by [days] calendar days, at the same wall-clock time (B-277).
/// Safe across clock changes, unlike adding `Duration(days: n)`, which adds
/// 24-hour blocks and lands an hour off on the day the clocks change. A UTC
/// [d] gives a UTC result (built with `DateTime.utc`); a local [d] a local one.
DateTime calendarDays(DateTime d, int days) => d.isUtc
    ? DateTime.utc(d.year, d.month, d.day + days, d.hour, d.minute, d.second, d.millisecond, d.microsecond)
    : DateTime(d.year, d.month, d.day + days, d.hour, d.minute, d.second, d.millisecond, d.microsecond);

/// Reads classes for the signed-in user. Row level security on the server
/// already limits rows to what this user may see (a parent's own learners,
/// a teacher's or QC's team), so the same query serves every role.
class ClassesRepository {
  ClassesRepository(this._db, this._user);
  final AppDatabase _db;
  final AppUser _user;

  Future<List<ClassItem>> today() async {
    if (_user.demo) return DemoClassChanges.apply(SampleData.todayClasses());
    final now = clock.now();
    final midnight = DateTime(now.year, now.month, now.day);
    // To the next local midnight: 23 or 25 hours on a clock-change day.
    return between(midnight.toUtc(), calendarDays(midnight, 1).toUtc());
  }

  /// The staff's night shift (B-122): 12:00 noon Pakistan time to 11:59
  /// the next day, so classes after midnight stay on the same "Today".
  Future<List<ClassItem>> shift(StaffShift shift) async {
    if (_user.demo) {
      final now = clock.now();
      if (shiftAt(now) == shift) return DemoClassChanges.apply(SampleData.shiftClasses(shift));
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
      return DemoClassChanges.apply(SampleData.classesBetween(from, to));
    }

    try {
      final rows = await Supabase.instance.client
          .from('class_sessions')
          .select('id, starts_at, ends_at, status, is_assessment, is_makeup, requests(type, resolution), '
              'enrollments!inner(students!inner(id, full_name, course))')
          .gte('starts_at', from.toUtc().toIso8601String())
          .lt('starts_at', to.toUtc().toIso8601String())
          .order('starts_at');
      final outcomes = await _cancelOutcomes(rows);
      final companions = rows.map((r) {
        final student = r['enrollments']['students'] as Map<String, dynamic>;
        return CachedSessionsCompanion.insert(
          id: r['id'] as String,
          studentId: student['id'] as String,
          studentName: student['full_name'] as String,
          course: student['course'] as String,
          startsAt: DateTime.parse(r['starts_at'] as String).toUtc(),
          endsAt: DateTime.parse(r['ends_at'] as String).toUtc(),
          status: classStatusOf(r, cancelOutcome: outcomes[r['id']]),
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

  /// B-144: Teachers and QCs cannot read the family's requests, so a late
  /// cancellation would read "Missed". For missed or cancelled classes with
  /// no request in sight, ask the server how the cancellation counts
  /// (B-037: 'academy' when the academy cancelled or missed it).
  Future<Map<String, String>> _cancelOutcomes(List<Map<String, dynamic>> rows) async {
    final ids = [
      for (final r in rows)
        if ((r['status'] == 'missed' || r['status'] == 'cancelled') && ((r['requests'] as List?) ?? const []).isEmpty)
          r['id'] as String,
    ];
    if (ids.isEmpty) return const {};
    try {
      final out = await Supabase.instance.client.rpc('class_cancel_outcomes', params: {'p_session_ids': ids}) as List;
      return {for (final o in out.cast<Map<String, dynamic>>()) o['session_id'] as String: o['outcome'] as String};
    } catch (_) {
      return const {};
    }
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

/// The status a screen shows for a class row: 'assessment', 'makeup'
/// (B-144: a booked makeup), 'cancelled' (a parent's cancellation with a
/// makeup to come), 'cancelled_taken' (a late cancellation that counts as
/// taken; the server marks those 'missed'), 'cancelled_academy' (B-037: the
/// academy cancelled it or it never started; a free makeup comes), else the
/// server's status.
///
/// [cancelOutcome] is the server's answer from `class_cancel_outcomes`, for
/// staff who cannot read the request itself.
String classStatusOf(Map<String, dynamic> r, {String? cancelOutcome}) {
  final status = r['status'] as String;
  if ((status == 'cancelled' || status == 'missed') && cancelOutcome == 'academy') return 'cancelled_academy';
  if (r['is_assessment'] == true) return 'assessment';
  final cancels = (r['requests'] as List?)?.whereType<Map<String, dynamic>>().where((q) => q['type'] == 'cancel_class') ?? const [];
  if (status == 'missed' && (cancelOutcome == 'counts_as_taken' || cancels.any((q) => q['resolution'] == 'counts_as_taken'))) {
    return 'cancelled_taken';
  }
  if (status == 'scheduled' && r['is_makeup'] == true) return 'makeup';
  return status;
}

/// Demo: classes cancelled in this run, by class id, with the outcome:
/// 'makeup_credit' or 'counts_as_taken' (a parent's, B-144), or 'academy'
/// (the office's Cancel by academy, B-037).
class DemoClassChanges {
  static final cancelled = <String, String>{};

  /// B-037: the free makeups the academy owes, as the server's
  /// makeup_credits rows with an academy_* reason.
  static final academyCredits = <DemoAcademyCredit>[];
  static void resetForTests() {
    cancelled.clear();
    academyCredits.clear();
  }

  static List<ClassItem> apply(List<ClassItem> items) => cancelled.isEmpty
      ? items
      : [
          for (final c in items)
            switch (cancelled[c.id]) {
              null => c,
              final outcome => ClassItem(
                  id: c.id,
                  studentId: c.studentId,
                  studentName: c.studentName,
                  course: c.course,
                  startsAt: c.startsAt,
                  endsAt: c.endsAt,
                  status: switch (outcome) {
                    'makeup_credit' => 'cancelled',
                    'academy' => 'cancelled_academy',
                    _ => 'cancelled_taken',
                  },
                  homeZone: c.homeZone,
                ),
            },
        ];
}

/// Demo: one free makeup the academy owes (B-037).
class DemoAcademyCredit {
  const DemoAcademyCredit({required this.id, required this.sessionId, required this.studentName, required this.expiresAt});
  final String id;
  final String sessionId;
  final String studentName;
  final DateTime expiresAt;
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
  return items.where((c) => !c.isNotRunning).toList();
});

/// B-123: the night shift a class belongs to, as a date: the Pakistan date
/// of the shift's start (noon), so a class at 1:00 AM counts for the evening
/// before.
DateTime shiftDayOf(DateTime startsAt) {
  final pk = shiftAt(startsAt).start.add(pktOffset);
  return DateTime(pk.year, pk.month, pk.day);
}

/// B-123: the staff Timetable's week (from the local Monday [monday]): the
/// classes of the seven night shifts that start on its days, including the
/// ones after midnight at the end of Sunday's shift.
final staffWeekClassesProvider = FutureProvider.family<List<ClassItem>, DateTime>((ref, monday) async {
  final repo = ref.watch(classesRepositoryProvider);
  if (repo == null) return const [];
  final next = calendarDays(monday, 7);
  final items = await repo.between(monday, calendarDays(next, 1));
  return [
    for (final c in items)
      if (!shiftDayOf(c.startsAt).isBefore(monday) && shiftDayOf(c.startsAt).isBefore(next)) c,
  ];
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
  return _forLearner(await repo.between(from, calendarDays(from, 28)), learner);
});

/// One week of classes (Monday to Sunday, local time), for the Timetable.
final weekClassesProvider = FutureProvider.family<List<ClassItem>, DateTime>((ref, monday) async {
  final repo = ref.watch(classesRepositoryProvider);
  final learner = ref.watch(focusedLearnerProvider);
  if (repo == null) return const [];
  return _forLearner(await repo.between(monday, calendarDays(monday, 7)), learner);
});
