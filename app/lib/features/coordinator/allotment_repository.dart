import 'package:rattil/core/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/domain.dart';
import '../../core/session.dart';
import '../../data/billing_repository.dart';

/// A learner waiting for a Teacher + QC team.
class QueueItem {
  const QueueItem({
    required this.enrollmentId,
    required this.fullName,
    required this.category,
    required this.course,
    required this.level,
    required this.teacherGender,
    required this.qcGender,
    required this.classMinutes,
    required this.country,
    required this.preferredSlotId,
    required this.waitingSince,
    this.paid = true,
    this.familyId,
    this.familyZone,
  });

  /// The family's time zone (the parent's), or null if not known (B-125).
  final String? familyZone;

  /// The zone to show times in: the family's, else the country's when it has
  /// one time zone (the UK and Ireland).
  String? get zone => familyZone ?? switch (country) { 'GB' => 'Europe/London', 'IE' => 'Europe/Dublin', _ => null };

  /// The learner's family (to spot one on the Overdue list, B-174).
  final String? familyId;

  final String enrollmentId;
  final String fullName;
  final LearnerCategory category;
  final String course;
  final String? level;
  final Gender teacherGender;
  final Gender qcGender;
  final int classMinutes;
  final String country;
  final String? preferredSlotId;
  final DateTime waitingSince;

  /// The family is paying. If not, confirming a team holds it for 48 hours
  /// and the family is asked to pay; classes start after payment (B-013).
  final bool paid;

  factory QueueItem.fromJson(Map<String, dynamic> j) => QueueItem(
        enrollmentId: j['enrollment_id'] as String,
        fullName: j['full_name'] as String,
        category: LearnerCategory.values.byName(j['category'] as String),
        course: j['course'] as String,
        level: j['level'] as String?,
        teacherGender: Gender.values.byName(j['teacher_gender'] as String),
        qcGender: Gender.values.byName(j['qc_gender'] as String),
        classMinutes: (j['class_minutes'] as num).toInt(),
        country: j['country'] as String,
        preferredSlotId: j['preferred_slot_id'] as String?,
        waitingSince: DateTime.parse(j['created_at'] as String),
        paid: j['paid'] as bool? ?? false,
        familyId: j['family_id'] as String?,
        familyZone: j['family_timezone'] as String?,
      );
}

class TeamSuggestion {
  const TeamSuggestion({
    required this.teamId,
    required this.teamName,
    required this.teacherName,
    required this.qcName,
    required this.learners,
    required this.capacity,
    required this.hasSibling,
  });

  final String teamId;
  final String teamName;
  final String teacherName;
  final String qcName;
  final int learners;
  final int capacity;
  final bool hasSibling;

  factory TeamSuggestion.fromJson(Map<String, dynamic> j) => TeamSuggestion(
        teamId: j['team_id'] as String,
        teamName: j['team_name'] as String,
        teacherName: j['teacher_name'] as String,
        qcName: j['qc_name'] as String,
        learners: (j['learners'] as num).toInt(),
        capacity: (j['capacity'] as num).toInt(),
        hasSibling: j['has_sibling'] as bool,
      );
}

abstract class AllotmentRepository {
  Future<List<QueueItem>> queue();
  Future<List<TeamSuggestion>> suggest(String enrollmentId, String slotId);

  /// Returns the number of classes created (0 when the team is held for a
  /// family that has not paid yet).
  Future<int> confirm(String enrollmentId, String teamId, String slotId);
}

class SupabaseAllotmentRepository implements AllotmentRepository {
  SupabaseClient get _db => Supabase.instance.client;

  @override
  Future<List<QueueItem>> queue() async {
    final rows = await _db.from('allotment_queue').select().order('created_at');
    return rows.map(QueueItem.fromJson).toList();
  }

  @override
  Future<List<TeamSuggestion>> suggest(String enrollmentId, String slotId) async {
    final rows = await _db.rpc('suggest_teams', params: {'p_enrollment_id': enrollmentId, 'p_slot_id': slotId});
    return (rows as List).cast<Map<String, dynamic>>().map(TeamSuggestion.fromJson).toList();
  }

  @override
  Future<int> confirm(String enrollmentId, String teamId, String slotId) async {
    final n = await _db.rpc('confirm_allotment',
        params: {'p_enrollment_id': enrollmentId, 'p_team_id': teamId, 'p_slot_id': slotId});
    return (n as num).toInt();
  }
}

/// In-memory queue for demo mode.
class DemoAllotmentRepository implements AllotmentRepository {
  // Zaid (Rahman family) has just joined; his brother Ibrahim is on Team Bilal.
  // In the demo his place is not paid for yet: confirming holds the team and
  // Fatima is asked to pay (Account, Pay to start).
  final _queue = <QueueItem>[
    QueueItem(
      enrollmentId: 'demo-e1', fullName: 'Zaid Rahman', category: LearnerCategory.child, course: 'noorani_qaida',
      level: 'Complete beginner', teacherGender: Gender.male, qcGender: Gender.male, classMinutes: 30,
      country: 'GB', preferredSlotId: 'slot-uk-18', waitingSince: clock.now().subtract(const Duration(hours: 5)),
      paid: false, familyId: 'demo-family-rahman',
    ),
  ];

  @override
  Future<List<QueueItem>> queue() async =>
      [for (final q in _queue) if (q.enrollmentId != 'demo-e1' || DemoBillingStore.zaid == 'waiting') q];

  @override
  Future<List<TeamSuggestion>> suggest(String enrollmentId, String slotId) async {
    final item = _queue.firstWhere((q) => q.enrollmentId == enrollmentId);
    return item.teacherGender == Gender.female
        ? const [TeamSuggestion(teamId: 'demo-t1', teamName: 'Team Amina', teacherName: 'Ustadha Amina', qcName: 'Sana', learners: 3, capacity: 10, hasSibling: false)]
        : const [
            TeamSuggestion(teamId: 'demo-t2', teamName: 'Team Bilal', teacherName: 'Ustadh Bilal', qcName: 'Usman', learners: 1, capacity: 10, hasSibling: true),
          ];
  }

  @override
  Future<int> confirm(String enrollmentId, String teamId, String slotId) async {
    if (enrollmentId == 'demo-e1') {
      DemoBillingStore.holdZaid();
      return 0;
    }
    _queue.removeWhere((q) => q.enrollmentId == enrollmentId);
    return 20;
  }
}

final allotmentRepositoryProvider = Provider<AllotmentRepository>((ref) {
  final user = ref.watch(sessionProvider);
  return (user?.demo ?? true) ? DemoAllotmentRepository() : SupabaseAllotmentRepository();
});

final allotmentQueueProvider = FutureProvider<List<QueueItem>>((ref) => ref.watch(allotmentRepositoryProvider).queue());
