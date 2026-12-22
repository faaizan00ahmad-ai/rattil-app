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
  /// Every mark the signed-in person can see, by class id.
  Future<Map<String, HomeworkCheck>> checks();
  Future<void> setDone(String sessionId, bool done, {String? note});
}

class SupabaseHomeworkRepository implements HomeworkRepository {
  SupabaseClient get _db => Supabase.instance.client;

  @override
  Future<Map<String, HomeworkCheck>> checks() async {
    final rows = await _db.from('homework_checks').select('session_id, done_at, note, marked_role');
    return {
      for (final r in (rows as List).cast<Map<String, dynamic>>())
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
  Future<Map<String, HomeworkCheck>> checks() async => Map.of(_checks);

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

/// For the QC's daily report: the homework set in the learner's previous
/// class (before [before]), and whether the learner marked it done.
final previousHomeworkProvider =
    FutureProvider.family<({ClassReport report, HomeworkCheck? check})?, (String, DateTime)>((ref, k) async {
  final (learner, before) = k;
  final reports = await ref.watch(recentReportsProvider(false).future);
  final checks = await ref.watch(homeworkChecksProvider.future);
  final earlier = reports
      .where((r) => r.studentName == learner && r.startsAt.isBefore(before) && (r.homework ?? '').trim().isNotEmpty)
      .toList()
    ..sort((a, b) => b.startsAt.compareTo(a.startsAt));
  if (earlier.isEmpty) return null;
  return (report: earlier.first, check: checks[earlier.first.sessionId]);
});
