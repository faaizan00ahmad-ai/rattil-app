import 'package:rattil/core/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/roles.dart';
import '../core/session.dart';
import 'notifications_repository.dart';
import 'reports_repository.dart';
import 'modules_repository.dart';

/// A class's homework, marked done by the learner or their parent.
class HomeworkCheck {
  const HomeworkCheck({required this.sessionId, required this.doneAt, this.byLearner = true, this.note});
  final String sessionId;
  final DateTime doneAt;

  /// Marked by the learner (else by the parent).
  final bool byLearner;
  final String? note;
}

/// Homework done marks. The learner (or parent) marks it; the Teacher, QC
/// and parent see it, and the QC uses it for "last homework" in the next
/// daily report.
abstract class HomeworkRepository {
  /// The marks the signed-in person can see, by class id: only
  /// [sessionIds]' when given (R5-8: the reports on screen), else every one.
  Future<Map<String, HomeworkCheck>> checks({Iterable<String>? sessionIds});
  Future<void> setDone(String sessionId, bool done, {String? note});
}

class SupabaseHomeworkRepository implements HomeworkRepository {
  SupabaseClient get _db => Supabase.instance.client;

  @override
  Future<Map<String, HomeworkCheck>> checks({Iterable<String>? sessionIds}) async {
    const columns = 'session_id, done_at, note, marked_role';
    final List<dynamic> rows;
    if (sessionIds == null) {
      rows = await _db.from('homework_checks').select(columns);
    } else {
      // In chunks of 100 ids, to keep each request's URL short.
      final ids = sessionIds.toSet().toList();
      rows = [
        for (var i = 0; i < ids.length; i += 100)
          ...await _db.from('homework_checks').select(columns).inFilter('session_id', ids.sublist(i, (i + 100).clamp(0, ids.length))),
      ];
    }
    return {
      for (final r in rows.cast<Map<String, dynamic>>())
        r['session_id'] as String: HomeworkCheck(
          sessionId: r['session_id'] as String,
          doneAt: DateTime.parse(r['done_at'] as String).toUtc(),
          note: r['note'] as String?,
          byLearner: r['marked_role'] != 'parent',
        ),
    };
  }

  @override
  Future<void> setDone(String sessionId, bool done, {String? note}) =>
      _db.rpc('set_homework_done', params: {'p_session_id': sessionId, 'p_done': done, 'p_note': note});
}

/// Demo mode: kept for the app run, so a learner's tap shows when you sign
/// in as the QC, Teacher or parent.
class DemoHomeworkRepository implements HomeworkRepository {
  DemoHomeworkRepository(this._role, this._name);
  final AppRole? _role;
  final String _name;
  static final _checks = <String, HomeworkCheck>{};

  static void resetForTests() => _checks.clear();

  @override
  Future<Map<String, HomeworkCheck>> checks({Iterable<String>? sessionIds}) async {
    if (sessionIds == null) return Map.of(_checks);
    final ids = sessionIds.toSet();
    return {for (final e in _checks.entries) if (ids.contains(e.key)) e.key: e.value};
  }

  @override
  Future<void> setDone(String sessionId, bool done, {String? note}) async {
    DemoModuleStore.requireCurrent('learner_homework');
    if (_role != AppRole.learner && _role != AppRole.parent) {
      throw StateError('Only the learner or their parent can mark homework');
    }
    if (!done) {
      _checks.remove(sessionId);
      return;
    }
    _checks[sessionId] = HomeworkCheck(
        sessionId: sessionId, doneAt: clock.now().toUtc(), byLearner: _role == AppRole.learner, note: note);
    DemoNotificationsRepository.addForEveryone(
        kind: 'homework', title: '$_name did the homework', body: '${_role == AppRole.learner ? _name : 'The parent'} marked the homework as done.');
  }
}

final homeworkRepositoryProvider = Provider<HomeworkRepository>((ref) {
  final user = ref.watch(sessionProvider);
  return (user?.demo ?? true) ? DemoHomeworkRepository(user?.role, user?.name ?? '') : SupabaseHomeworkRepository();
});

final homeworkChecksProvider = FutureProvider<Map<String, HomeworkCheck>>((ref) => ref.watch(homeworkRepositoryProvider).checks());

/// R5-8: the key of [homeworkChecksForProvider]: the ids sorted and joined
/// with commas, so the same rows share one fetch.
String homeworkKey(Iterable<String> sessionIds) => (sessionIds.toSet().toList()..sort()).join(',');

/// R5-8: the homework marks of only these classes (the reports on screen).
/// Keyed by [homeworkKey].
final homeworkChecksForProvider = FutureProvider.autoDispose.family<Map<String, HomeworkCheck>, String>((ref, key) {
  final ids = key.isEmpty ? const <String>[] : key.split(',');
  if (ids.isEmpty) return Future.value(const <String, HomeworkCheck>{});
  return ref.watch(homeworkRepositoryProvider).checks(sessionIds: ids);
});

/// For the QC's daily report: the homework set in the learner's previous
/// class (before [before]), and whether the learner marked it done. R5-8:
/// one small query for that class, then its one mark.
final previousHomeworkProvider =
    FutureProvider.family<({ClassReport report, HomeworkCheck? check})?, (String, DateTime)>((ref, k) async {
  final (learner, before) = k;
  final last = await ref.watch(reportsRepositoryProvider).lastHomework(learner, before);
  if (last == null) return null;
  final checks = await ref.watch(homeworkRepositoryProvider).checks(sessionIds: [last.sessionId]);
  return (report: last, check: checks[last.sessionId]);
});
