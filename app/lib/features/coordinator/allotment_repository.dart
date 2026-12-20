import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/domain.dart';
import '../../core/session.dart';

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
  });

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

  /// The family's first payment has gone through. No timetable before that.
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

  /// Returns the number of classes created.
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
  final _queue = <QueueItem>[
    QueueItem(
      enrollmentId: 'demo-e1', fullName: 'Zara Ahmed', category: LearnerCategory.child, course: 'noorani_qaida',
      level: 'Complete beginner', teacherGender: Gender.female, qcGender: Gender.female, classMinutes: 30,
      country: 'GB', preferredSlotId: 'slot-uk-17', waitingSince: DateTime.now().subtract(const Duration(hours: 5)),
    ),
    QueueItem(
      enrollmentId: 'demo-e2', fullName: 'Omar Ahmed', category: LearnerCategory.child, course: 'nazra',
      level: 'Reads slowly', teacherGender: Gender.male, qcGender: Gender.male, classMinutes: 45,
      country: 'GB', preferredSlotId: 'slot-uk-18', waitingSince: DateTime.now().subtract(const Duration(hours: 4)),
    ),
    QueueItem(
      enrollmentId: 'demo-e3', fullName: 'Ibrahim Malik', category: LearnerCategory.adult, course: 'tajweed',
      level: 'Reads fluently', teacherGender: Gender.male, qcGender: Gender.male, classMinutes: 30,
      country: 'US', preferredSlotId: 'slot-na-22', waitingSince: DateTime.now().subtract(const Duration(hours: 1)),
      paid: false,
    ),
  ];

  @override
  Future<List<QueueItem>> queue() async => List.of(_queue);

  @override
  Future<List<TeamSuggestion>> suggest(String enrollmentId, String slotId) async {
    final item = _queue.firstWhere((q) => q.enrollmentId == enrollmentId);
    return item.teacherGender == Gender.female
        ? const [TeamSuggestion(teamId: 'demo-t2', teamName: 'Team Khadija', teacherName: 'Ustadha Amina', qcName: 'Sana', learners: 6, capacity: 10, hasSibling: false)]
        : const [
            TeamSuggestion(teamId: 'demo-t1', teamName: 'Team Bilal', teacherName: 'Qari Hamza', qcName: 'Usman', learners: 4, capacity: 10, hasSibling: true),
            TeamSuggestion(teamId: 'demo-t3', teamName: 'Team Zaid', teacherName: 'Hafiz Imran', qcName: 'Ali', learners: 8, capacity: 10, hasSibling: false),
          ];
  }

  @override
  Future<int> confirm(String enrollmentId, String teamId, String slotId) async {
    _queue.removeWhere((q) => q.enrollmentId == enrollmentId);
    return 8;
  }
}

final allotmentRepositoryProvider = Provider<AllotmentRepository>((ref) {
  final user = ref.watch(sessionProvider);
  return (user?.demo ?? true) ? DemoAllotmentRepository() : SupabaseAllotmentRepository();
});

final allotmentQueueProvider = FutureProvider<List<QueueItem>>((ref) => ref.watch(allotmentRepositoryProvider).queue());
