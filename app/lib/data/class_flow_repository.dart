import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/clock.dart';
import '../core/domain.dart' show absentAfterMinutes, lateAfterMinutes;
import '../core/session.dart';
import 'admin_repository.dart';
import 'class_item.dart';
import 'notifications_repository.dart';
import 'sample_data.dart';

/// The family time zone of each class, and the reminders between the
/// Teacher and the QC (B-124, B-131, B-134).
abstract class ClassFlowRepository {
  /// The home time zone of each learner (by student id) the user can see.
  Future<Map<String, String>> homeZones(List<String> studentIds);

  /// The Teacher tells the QC they are waiting (from the start time).
  /// False when a reminder went less than 5 minutes ago.
  Future<bool> remindQc(ClassItem item);

  /// The QC asks the Teacher for the class remarks. False when a reminder
  /// went less than 5 minutes ago.
  Future<bool> remindTeacher(ClassItem item);
}

/// How long a reminder waits before it can be sent again.
const reminderGap = Duration(minutes: 5);

class SupabaseClassFlowRepository implements ClassFlowRepository {
  SupabaseClient get _db => Supabase.instance.client;

  @override
  Future<Map<String, String>> homeZones(List<String> studentIds) async {
    if (studentIds.isEmpty) return const {};
    final rows = await _db.rpc('learner_home_zones', params: {'p_student_ids': studentIds}) as List;
    return {for (final r in rows.cast<Map<String, dynamic>>()) r['student_id'] as String: r['timezone'] as String};
  }

  @override
  Future<bool> remindQc(ClassItem item) async => await _db.rpc('remind_qc', params: {'p_session_id': item.id}) == true;

  @override
  Future<bool> remindTeacher(ClassItem item) async =>
      await _db.rpc('remind_teacher_remarks', params: {'p_session_id': item.id}) == true;
}

/// Demo mode: both demo families live in the UK. Reminders go to the demo
/// notices of the person they are for.
class DemoClassFlowRepository implements ClassFlowRepository {
  static final _sent = <String, DateTime>{};
  static void resetForTests() => _sent.clear();

  /// When a reminder of [kind] for [sessionId] was last sent, if ever.
  static DateTime? sentAt(String kind, String sessionId) => _sent['$kind/$sessionId'];

  static bool _claim(String kind, String sessionId) {
    final now = clock.now().toUtc();
    final last = _sent['$kind/$sessionId'];
    if (last != null && now.difference(last) < reminderGap) return false;
    _sent['$kind/$sessionId'] = now;
    return true;
  }

  @override
  Future<Map<String, String>> homeZones(List<String> studentIds) async => {for (final id in studentIds) id: demoHomeZone};

  @override
  Future<bool> remindQc(ClassItem item) async {
    if (clock.now().toUtc().isBefore(item.startsAt)) throw StateError('You can remind the QC from the start time');
    if (!_claim('teacher_waiting', item.id)) return false;
    final bilal = SampleData.isBilalLearner(item.studentName);
    DemoNotificationsRepository.addFor(bilal ? 'demo-qc-usman' : 'demo-qc',
        kind: 'teacher_waiting',
        title: '${bilal ? 'Ustadh Bilal' : 'Ustadha Amina'} is waiting for ${item.studentName}\'s class',
        body: 'Start the class so everyone can join.',
        data: {'session_id': item.id});
    return true;
  }

  @override
  Future<bool> remindTeacher(ClassItem item) async {
    if (!_claim('remarks_missing', item.id)) return false;
    final bilal = SampleData.isBilalLearner(item.studentName);
    DemoNotificationsRepository.addFor(bilal ? 'demo-teacher-bilal' : 'demo-teacher',
        kind: 'remarks_missing',
        title: 'Please write remarks for ${item.studentName}\'s class',
        body: 'The QC is waiting for them to send the daily report.',
        data: {'session_id': item.id});
    return true;
  }
}

final classFlowRepositoryProvider = Provider<ClassFlowRepository>((ref) {
  final user = ref.watch(sessionProvider);
  return (user?.demo ?? true) ? DemoClassFlowRepository() : SupabaseClassFlowRepository();
});

/// A whole-number Admin setting, or [fallback] when it is missing.
int settingInt(List<SettingItem>? items, String key, int fallback) {
  for (final s in items ?? const <SettingItem>[]) {
    if (s.key != key) continue;
    if (s.value is num) return (s.value as num).toInt();
    if (s.value is String) return int.tryParse(s.value as String) ?? fallback;
  }
  return fallback;
}

/// The Admin setting "QC started the class late after (min)" (B-133).
final lateStartMinutesProvider =
    Provider<int>((ref) => settingInt(ref.watch(settingsProvider).value, 'late_start_minutes', 5));

/// B-051: "Learner or Teacher counts as late after (min)", 10 by default
/// (docs/03).
final lateAfterMinutesProvider =
    Provider<int>((ref) => settingInt(ref.watch(settingsProvider).value, 'late_after_minutes', lateAfterMinutes));

/// B-051: "... counts as absent after (minutes, no join)", 20 by default.
final absentAfterMinutesProvider =
    Provider<int>((ref) => settingInt(ref.watch(settingsProvider).value, 'absent_after_minutes', absentAfterMinutes));

/// The Admin's "Hours after class for the QC to send the daily report"
/// (report_due_hours; docs/03 says within 2 hours, B-052).
final reportDueHoursProvider = Provider<int>((ref) => settingInt(ref.watch(settingsProvider).value, 'report_due_hours', 2));

/// B-051: the Teacher's mark the attendance sheet suggests from their join:
/// Present before [lateAfter] minutes, Late from then, Absent when they have
/// not joined [absentAfter] minutes after the start. Null: nothing to say yet.
String? suggestedTeacherMark({
  required DateTime startsAt,
  required DateTime? joinedAt,
  required DateTime now,
  required int lateAfter,
  required int absentAfter,
}) {
  if (joinedAt != null) return joinedAt.difference(startsAt).inMinutes >= lateAfter ? 'late' : 'present';
  return now.difference(startsAt).inMinutes >= absentAfter ? 'absent' : null;
}

/// B-137: time left to send a class's daily report, from its end plus
/// [dueHours]; negative once overdue.
Duration reportTimeLeft(ClassItem c, {required DateTime now, required int dueHours}) =>
    c.endsAt.add(Duration(hours: dueHours)).difference(now.toUtc());

/// Minutes a class is past its start without being started, once that is
/// at least [lateAfter] minutes; otherwise null (B-133).
int? lateStartMinutes(ClassItem c, {required bool started, required DateTime now, required int lateAfter}) {
  if (started || !now.toUtc().isBefore(c.endsAt)) return null;
  final m = now.toUtc().difference(c.startsAt).inMinutes;
  return m >= lateAfter ? m : null;
}

/// The home time zone of each learner, by student id. Keyed by the ids
/// joined with commas (sorted), so equal lists share one fetch.
final homeZonesProvider = FutureProvider.family<Map<String, String>, String>((ref, ids) async {
  if (ids.isEmpty) return const {};
  try {
    return await ref.watch(classFlowRepositoryProvider).homeZones(ids.split(','));
  } catch (_) {
    return const {}; // Offline: the screens show Pakistan time alone.
  }
});

/// The key for [homeZonesProvider].
String zoneKey(Iterable<String> studentIds) => (studentIds.where((id) => id.isNotEmpty).toSet().toList()..sort()).join(',');
