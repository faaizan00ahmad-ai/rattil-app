import 'package:rattil/core/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/session.dart';
import 'modules_repository.dart';

/// Someone who tapped Join class for a class.
class CheckIn {
  const CheckIn({required this.role, required this.firstJoinedAt, this.joins = 1});
  final String role; // teacher | qc | learner | parent | office
  final DateTime firstJoinedAt;
  final int joins;
}

/// The Teacher accepts each class, and everyone's Join class is recorded
/// (the self check-in the QC compares with their own attendance marks).
abstract class ClassCheckInRepository {
  Future<DateTime> accept(String sessionId);
  Future<DateTime?> acceptedAt(String sessionId);

  /// Records that the signed-in person joined. Never throws: joining the
  /// class matters more than the record.
  Future<void> checkIn(String sessionId);
  Future<List<CheckIn>> checkIns(String sessionId);
}

DateTime? _ts(Object? v) => v == null ? null : DateTime.parse(v as String).toUtc();

class SupabaseClassCheckInRepository implements ClassCheckInRepository {
  SupabaseClient get _db => Supabase.instance.client;

  @override
  Future<DateTime> accept(String sessionId) async =>
      _ts(await _db.rpc('accept_class', params: {'p_session_id': sessionId}))!;

  @override
  Future<DateTime?> acceptedAt(String sessionId) async {
    final row = await _db.from('class_sessions').select('teacher_accepted_at').eq('id', sessionId).maybeSingle();
    return _ts(row?['teacher_accepted_at']);
  }

  @override
  Future<void> checkIn(String sessionId) async {
    try {
      await _db.rpc('check_in', params: {'p_session_id': sessionId});
    } catch (_) {}
  }

  @override
  Future<List<CheckIn>> checkIns(String sessionId) async {
    final rows = await _db.from('class_checkins').select('role, first_joined_at, joins').eq('session_id', sessionId) as List;
    return [
      for (final r in rows.cast<Map<String, dynamic>>())
        CheckIn(role: r['role'] as String, firstJoinedAt: _ts(r['first_joined_at'])!, joins: (r['joins'] as num).toInt()),
    ];
  }
}

/// Demo mode: kept for the whole app run, so a Teacher's accept and join
/// show to the QC and the office after signing in as them.
class DemoClassCheckInRepository implements ClassCheckInRepository {
  DemoClassCheckInRepository(this._role);
  final String _role;

  static final _accepted = <String, DateTime>{};
  static final _checkIns = <String, Map<String, CheckIn>>{};
  static void resetForTests() {
    _accepted.clear();
    _checkIns.clear();
  }

  static DateTime? acceptedFor(String sessionId) => _accepted[sessionId];
  static DateTime? joinedFor(String sessionId, String role) => _checkIns[sessionId]?[role]?.firstJoinedAt;

  /// Everyone who joined a demo class, for the demo in-app room.
  static List<CheckIn> checkInsFor(String sessionId) => (_checkIns[sessionId] ?? const {}).values.toList();

  @override
  Future<DateTime> accept(String sessionId) async {
    DemoModuleStore.requireCurrent('teacher_accept');
    if (_role != 'teacher') throw StateError('Only the class\'s Teacher accepts it');
    return _accepted.putIfAbsent(sessionId, () => clock.now().toUtc());
  }

  @override
  Future<DateTime?> acceptedAt(String sessionId) async => _accepted[sessionId];

  @override
  Future<void> checkIn(String sessionId) async {
    final byRole = _checkIns.putIfAbsent(sessionId, () => {});
    final old = byRole[_role];
    byRole[_role] = CheckIn(role: _role, firstJoinedAt: old?.firstJoinedAt ?? clock.now().toUtc(), joins: (old?.joins ?? 0) + 1);
    // B-130: as the server's check_in, a Teacher who joins has accepted.
    if (_role == 'teacher') _accepted.putIfAbsent(sessionId, () => clock.now().toUtc());
  }

  @override
  Future<List<CheckIn>> checkIns(String sessionId) async => (_checkIns[sessionId] ?? const {}).values.toList();
}

final checkInRepositoryProvider = Provider<ClassCheckInRepository>((ref) {
  final user = ref.watch(sessionProvider);
  if (user?.demo ?? true) {
    final role = switch (user?.role.name) {
      'teacher' => 'teacher',
      'qc' => 'qc',
      'learner' => 'learner',
      'admin' || 'coordinator' => 'office',
      _ => 'parent',
    };
    return DemoClassCheckInRepository(role);
  }
  return SupabaseClassCheckInRepository();
});

final acceptedAtProvider =
    FutureProvider.family<DateTime?, String>((ref, id) => ref.watch(checkInRepositoryProvider).acceptedAt(id));

final checkInsProvider =
    FutureProvider.family<List<CheckIn>, String>((ref, id) => ref.watch(checkInRepositoryProvider).checkIns(id));

/// The first join by the Teacher, and by the learner or their parent.
(DateTime?, DateTime?) joinTimes(List<CheckIn> items) {
  DateTime? first(bool Function(CheckIn) test) {
    final times = items.where(test).map((c) => c.firstJoinedAt).toList()..sort();
    return times.isEmpty ? null : times.first;
  }

  return (first((c) => c.role == 'teacher'), first((c) => c.role == 'learner' || c.role == 'parent'));
}
