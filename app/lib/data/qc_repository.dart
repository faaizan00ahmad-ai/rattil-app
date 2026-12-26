import 'package:rattil/core/clock.dart';
import 'package:rattil/core/formats.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/demo_people.dart';

import '../core/learner_focus.dart';
import '../core/session.dart';
import 'demo_attendance.dart';
import 'payroll_sheets.dart';
import 'reports_repository.dart';
import 'sample_data.dart';
import 'modules_repository.dart';

// ---------------------------------------------------------------- attendance sheets

/// One team's attendance sheet for a month.
class AttendanceMonth {
  const AttendanceMonth({required this.teamId, required this.teamName, required this.classes, required this.unmarked, this.submittedAt});
  final String teamId;
  final String teamName;
  final int classes;
  final int unmarked;
  final DateTime? submittedAt;
  bool get submitted => submittedAt != null;
}

// ---------------------------------------------------------------- assessments

/// Skills scored 1 to 5 in the placement assessment.
const assessmentSkills = {
  'letters': ('Letter recognition', 'Knows the Arabic letters by sight and name'),
  'makharij': ('Pronunciation (makharij)', 'Says each letter from the right place'),
  'harakat': ('Vowels and signs', 'Reads fatha, kasra, damma, sukoon, shaddah, tanween'),
  'fluency': ('Reading fluency', 'Reads joined words smoothly, without spelling out'),
  'tajweed': ('Tajweed rules', 'Applies noon sakinah, madd, qalqalah and others'),
  'memorisation': ('Memorisation', 'Recites surahs from memory accurately'),
};

const scoreLabels = {1: 'Not yet', 2: 'Beginning', 3: 'Developing', 4: 'Good', 5: 'Excellent'};

/// A suggested course, level and starting point from the scores, which the
/// QC can change. Follows the usual path: Noorani Qaida, then reading the
/// Quran (Nazra), then Tajweed, with Hifz for confident readers.
({String course, String level, String start}) suggestPlacement(Map<String, int> scores) {
  int s(String k) => scores[k] ?? 0;
  if (s('letters') <= 2) {
    return (course: 'noorani_qaida', level: 'Beginner', start: 'Noorani Qaida, lesson 1 (single letters)');
  }
  if (s('harakat') <= 2 || s('fluency') <= 1) {
    return (course: 'noorani_qaida', level: 'Developing reader', start: 'Noorani Qaida, lesson 5 (short vowels)');
  }
  if (s('fluency') <= 3) {
    return (course: 'nazra', level: 'Early reader', start: 'Juz Amma, from Surah An-Naba');
  }
  if (s('tajweed') <= 3) {
    return (course: 'tajweed', level: 'Fluent reader', start: 'Tajweed: noon sakinah and tanween');
  }
  if (s('memorisation') >= 4) {
    return (course: 'hifz', level: 'Advanced', start: 'Hifz: revise Juz Amma, then Surah Al-Mulk');
  }
  return (course: 'tajweed', level: 'Advanced reader', start: 'Tajweed: madd and waqf');
}

class Assessment {
  const Assessment({
    required this.sessionId,
    required this.studentName,
    this.studentId = '',
    this.scores = const {},
    this.course,
    this.level,
    this.startPoint,
    this.strengths,
    this.focusAreas,
    this.notes,
    this.assessedBy,
    this.when,
    this.sentAt,
    this.readAt,
  });
  final String sessionId;
  final String studentId;
  final String studentName;
  final Map<String, int> scores;
  final String? course;
  final String? level;
  final String? startPoint;
  final String? strengths;
  final String? focusAreas;
  final String? notes;
  final String? assessedBy;
  final DateTime? when;
  final DateTime? sentAt;
  final DateTime? readAt;
  bool get isSent => sentAt != null;

  double? get average {
    if (scores.isEmpty) return null;
    return scores.values.reduce((a, b) => a + b) / scores.length;
  }

  factory Assessment.fromJson(Map<String, dynamic> j) {
    DateTime? t(String k) => j[k] == null ? null : DateTime.parse(j[k] as String);
    return Assessment(
      sessionId: j['session_id'] as String,
      studentId: j['student_id'] as String? ?? '',
      studentName: j['student_name'] as String,
      scores: {for (final e in ((j['scores'] as Map?) ?? const {}).entries) e.key as String: (e.value as num).toInt()},
      course: j['recommended_course'] as String?,
      level: j['recommended_level'] as String?,
      startPoint: j['start_point'] as String?,
      strengths: j['strengths'] as String?,
      focusAreas: j['focus_areas'] as String?,
      notes: j['notes'] as String?,
      assessedBy: j['assessed_by_name'] as String?,
      when: t('starts_at'),
      sentAt: t('sent_at'),
      readAt: t('read_at'),
    );
  }
}

// ---------------------------------------------------------------- weekly reports

class WeeklyReport {
  const WeeklyReport({
    this.id,
    required this.studentId,
    required this.studentName,
    required this.weekStart,
    this.course = '',
    this.classesHeld = 0,
    this.attended = 0,
    this.late = 0,
    this.absent = 0,
    this.covered = const [],
    this.avgRecitation,
    this.avgFocus,
    this.summary,
    this.nextTarget,
    this.sentBy,
    this.sentAt,
    this.readAt,
  });
  final String? id;
  final String studentId;
  final String studentName;
  final String course;
  final DateTime weekStart;
  final int classesHeld;
  final int attended;
  final int late;
  final int absent;
  final List<String> covered;
  final double? avgRecitation;
  final double? avgFocus;
  final String? summary;
  final String? nextTarget;
  final String? sentBy;
  final DateTime? sentAt;
  final DateTime? readAt;
  bool get isSent => sentAt != null;
  int get attendancePct => classesHeld == 0 ? 0 : (100 * attended / classesHeld).round();

  factory WeeklyReport.fromJson(Map<String, dynamic> j) {
    DateTime? t(String k) => j[k] == null ? null : DateTime.parse(j[k] as String);
    return WeeklyReport(
      id: j['id'] as String?,
      studentId: j['student_id'] as String,
      studentName: j['student_name'] as String,
      course: j['course'] as String? ?? '',
      weekStart: DateTime.parse(j['week_start'] as String),
      classesHeld: (j['classes_held'] as num?)?.toInt() ?? 0,
      attended: (j['attended'] as num?)?.toInt() ?? 0,
      late: (j['late'] as num?)?.toInt() ?? 0,
      absent: (j['absent'] as num?)?.toInt() ?? 0,
      covered: ((j['covered'] as List?) ?? const []).cast<String>(),
      avgRecitation: (j['avg_recitation'] as num?)?.toDouble(),
      avgFocus: (j['avg_focus'] as num?)?.toDouble(),
      summary: j['summary'] as String?,
      nextTarget: j['next_target'] as String?,
      sentBy: j['sent_by_name'] as String?,
      sentAt: t('sent_at'),
      readAt: t('read_at'),
    );
  }
}

/// Monday of the week [d] falls in (as a date, no time).
DateTime mondayOf(DateTime d) {
  final day = DateTime.utc(d.year, d.month, d.day);
  return day.subtract(Duration(days: day.weekday - 1));
}

String _date(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

// ---------------------------------------------------------------- repository

abstract class QcRepository {
  Future<List<AttendanceMonth>> monthStatus(DateTime month);
  Future<void> submitMonth(String teamId, DateTime month);
  Future<void> reopenMonth(String teamId, DateTime month);

  Future<Assessment?> assessment(String sessionId);
  Future<List<Assessment>> assessments();
  Future<void> saveAssessment(Assessment a, {required bool send});
  Future<void> markAssessmentRead(String sessionId);

  /// This week's numbers for a learner, with the report if one was sent.
  Future<WeeklyReport> weekly(String studentId, String studentName, DateTime weekStart);
  Future<List<WeeklyReport>> weeklyReports();
  Future<void> sendWeekly(String studentId, DateTime weekStart, String summary, String? nextTarget);
  Future<void> markWeeklyRead(String id);
}

class SupabaseQcRepository implements QcRepository {
  SupabaseClient get _db => Supabase.instance.client;

  @override
  Future<List<AttendanceMonth>> monthStatus(DateTime month) async {
    final rows = await _db.rpc('attendance_month_status', params: {'p_month': _date(month)}) as List;
    return [
      for (final r in rows.cast<Map<String, dynamic>>())
        AttendanceMonth(
          teamId: r['team_id'] as String,
          teamName: r['team_name'] as String,
          classes: (r['classes'] as num).toInt(),
          unmarked: (r['unmarked'] as num).toInt(),
          submittedAt: r['submitted_at'] == null ? null : DateTime.parse(r['submitted_at'] as String),
        ),
    ];
  }

  @override
  Future<void> submitMonth(String teamId, DateTime month) =>
      _db.rpc('submit_attendance_month', params: {'p_team_id': teamId, 'p_month': _date(month)});

  @override
  Future<void> reopenMonth(String teamId, DateTime month) =>
      _db.rpc('reopen_attendance_month', params: {'p_team_id': teamId, 'p_month': _date(month)});

  @override
  Future<Assessment?> assessment(String sessionId) async {
    final row = await _db.from('assessment_list').select().eq('session_id', sessionId).maybeSingle();
    return row == null ? null : Assessment.fromJson(row);
  }

  @override
  Future<List<Assessment>> assessments() async {
    final rows = await _db.from('assessment_list').select().order('starts_at', ascending: false).limit(50);
    return rows.map(Assessment.fromJson).toList();
  }

  @override
  Future<void> saveAssessment(Assessment a, {required bool send}) => _db.rpc('save_assessment', params: {
        'p_session_id': a.sessionId,
        'p_scores': a.scores,
        'p_course': a.course,
        'p_level': a.level,
        'p_start_point': a.startPoint,
        'p_strengths': a.strengths,
        'p_focus_areas': a.focusAreas,
        'p_notes': a.notes,
        'p_send': send,
      });

  @override
  Future<void> markAssessmentRead(String sessionId) => _db.rpc('mark_assessment_read', params: {'p_session_id': sessionId});

  @override
  Future<WeeklyReport> weekly(String studentId, String studentName, DateTime weekStart) async {
    final sent = await _db
        .from('weekly_report_list')
        .select()
        .eq('student_id', studentId)
        .eq('week_start', _date(weekStart))
        .maybeSingle();
    final stats = (await _db.rpc('weekly_report_stats', params: {'p_student_id': studentId, 'p_week_start': _date(weekStart)}) as List)
        .cast<Map<String, dynamic>>()
        .first;
    return WeeklyReport.fromJson({
      ...?sent,
      ...stats,
      'student_id': studentId,
      'student_name': studentName,
      'week_start': _date(weekStart),
    });
  }

  @override
  Future<List<WeeklyReport>> weeklyReports() async {
    final rows = await _db.from('weekly_report_list').select().order('week_start', ascending: false).limit(60);
    return rows.map(WeeklyReport.fromJson).toList();
  }

  @override
  Future<void> sendWeekly(String studentId, DateTime weekStart, String summary, String? nextTarget) =>
      _db.rpc('send_weekly_report', params: {
        'p_student_id': studentId,
        'p_week_start': _date(weekStart),
        'p_summary': summary,
        'p_next_target': nextTarget,
      });

  @override
  Future<void> markWeeklyRead(String id) => _db.rpc('mark_weekly_report_read', params: {'p_id': id});
}

/// Demo mode. Kept for the whole app run, so what the QC sends shows when
/// you sign in again as the parent.
class DemoQcRepository implements QcRepository {
  static final _assessments = <String, Assessment>{};
  static final _weekly = <String, WeeklyReport>{};

  static final _seededFor = <String>{};

  static void resetForTests() {
    _assessments.clear();
    _weekly.clear();
    _seededFor.clear();
  }

  /// Sample scores for the placement each learner had on their first class.
  static const _sampleScores = {
    'Aisha': {'letters': 2, 'makharij': 2, 'harakat': 1, 'fluency': 1, 'tajweed': 1, 'memorisation': 1},
    'Yusuf': {'letters': 5, 'makharij': 4, 'harakat': 4, 'fluency': 3, 'tajweed': 2, 'memorisation': 2},
    'Ibrahim': {'letters': 5, 'makharij': 4, 'harakat': 4, 'fluency': 3, 'tajweed': 2, 'memorisation': 3},
  };

  /// Sample data (B-242): each learner who started before today has a sent
  /// placement assessment from their first class and a sent weekly report
  /// for the week before last (last week is left for the QC to write).
  /// Maryam starts today: her assessment is today's class. Added the first
  /// time the learner's own team looks, so the numbers match its reports.
  Future<void> _seedSamples() async {
    for (final name in SampleData.learnerNames) {
      final scores = _sampleScores[name];
      if (scores == null || !_seededFor.add(name)) continue;
      final first = SampleData.recentClasses().where((c) => c.studentName == name).firstOrNull;
      if (first == null) continue;
      final placed = suggestPlacement(scores);
      _assessments[first.id] ??= Assessment(
        sessionId: first.id,
        studentId: first.studentId,
        studentName: name,
        scores: scores,
        course: placed.course,
        level: placed.level,
        startPoint: placed.start,
        strengths: '$name listens carefully and is keen to learn.',
        focusAreas: 'Steady daily practice of the letters and vowels.',
        notes: '$name had a good first class. We start from ${placed.start}.',
        assessedBy: SampleData.isBilalLearner(name) ? 'Usman' : 'Sana',
        when: first.startsAt,
        sentAt: first.endsAt.add(const Duration(hours: 1)),
        readAt: first.endsAt.add(const Duration(hours: 5)),
      );
      final weekStart = mondayOf(clock.now().toUtc()).subtract(const Duration(days: 14));
      final key = '${first.studentId}|${_date(weekStart)}';
      if (_weekly.containsKey(key)) continue;
      final stats = await weekly(first.studentId, name, weekStart);
      final sentAt = weekStart.add(const Duration(days: 4, hours: 18));
      _weekly[key] = WeeklyReport(
        id: key,
        studentId: first.studentId,
        studentName: name,
        course: stats.course,
        weekStart: weekStart,
        classesHeld: stats.classesHeld,
        attended: stats.attended,
        late: stats.late,
        absent: stats.absent,
        covered: stats.covered,
        avgRecitation: stats.avgRecitation,
        avgFocus: stats.avgFocus,
        summary: '$name had a steady week and practised at home most days.',
        nextTarget: 'Read the new page twice each day before class.',
        sentBy: SampleData.isBilalLearner(name) ? 'Usman' : 'Sana',
        sentAt: sentAt,
        readAt: sentAt.add(const Duration(hours: 2)),
      );
    }
  }

  static String get teamId => DemoWorld.isBilal ? 'tm2' : 'tm1';
  static String get teamName => DemoWorld.teamName;

  /// The QC's own team's sheet; the office sees every team with classes
  /// (B-161), from the same rows as payroll (DemoSheets, B-162).
  @override
  Future<List<AttendanceMonth>> monthStatus(DateTime month) async => DemoSheets.sheets(month);

  @override
  Future<void> submitMonth(String teamId, DateTime month) async {
    // As the server (B-278): only a month that has ended (UTC months, as
    // the lock uses).
    final now = clock.now().toUtc();
    final first = DateTime.utc(month.year, month.month);
    if (!first.isBefore(DateTime.utc(now.year, now.month))) {
      throw StateError('This month can be submitted from 1 ${monthName(DateTime.utc(month.year, month.month + 1))}.');
    }
    final status = DemoSheets.sheet(teamId, month);
    if (status.unmarked > 0) throw StateError('${status.unmarked} classes still need attendance');
    DemoAttendanceMonths.submit(DateTime.utc(month.year, month.month), teamId: teamId);
  }

  @override
  Future<void> reopenMonth(String teamId, DateTime month) async =>
      DemoAttendanceMonths.reopen(DateTime.utc(month.year, month.month), teamId: teamId);

  @override
  Future<Assessment?> assessment(String sessionId) async {
    await _seedSamples();
    return _assessments[sessionId];
  }

  /// The signed-in person's team's or family's learners only.
  @override
  Future<List<Assessment>> assessments() async {
    await _seedSamples();
    return _assessments.values.where((a) => SampleData.learnerNames.contains(a.studentName)).toList()
      ..sort((a, b) => (b.when ?? b.sentAt ?? DateTime(0)).compareTo(a.when ?? a.sentAt ?? DateTime(0)));
  }

  @override
  Future<void> saveAssessment(Assessment a, {required bool send}) async {
    DemoModuleStore.requireCurrent('qc_assessments');
    for (final v in a.scores.values) {
      if (v < 1 || v > 5) throw StateError('Scores are 1 to 5');
    }
    if (send && (a.level == null || a.level!.trim().isEmpty)) throw StateError('Choose a level before sending');
    final old = _assessments[a.sessionId];
    _assessments[a.sessionId] = Assessment(
      sessionId: a.sessionId,
      studentId: a.studentId,
      studentName: a.studentName,
      scores: a.scores,
      course: a.course,
      level: a.level,
      startPoint: a.startPoint,
      strengths: a.strengths,
      focusAreas: a.focusAreas,
      notes: a.notes,
      assessedBy: DemoWorld.qcName,
      when: a.when ?? clock.now().toUtc(),
      sentAt: send ? clock.now().toUtc() : old?.sentAt,
    );
  }

  @override
  Future<void> markAssessmentRead(String sessionId) async {}

  @override
  Future<WeeklyReport> weekly(String studentId, String studentName, DateTime weekStart) async {
    final end = weekStart.add(const Duration(days: 7));
    final now = clock.now().toUtc();
    final classes = DemoReportsRepository.all()
        .where((r) => r.studentName == studentName && !r.startsAt.isBefore(weekStart) && r.startsAt.isBefore(end) && r.startsAt.isBefore(now))
        .toList()
      ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
    // Classes the reports store has not seen yet still count as held.
    final known = classes.map((c) => c.sessionId).toSet();
    final unseen = [...SampleData.recentClasses(), ...SampleData.todayClasses()].where((c) =>
        c.studentName == studentName && !known.contains(c.id) && !c.startsAt.isBefore(weekStart) && c.startsAt.isBefore(end) && c.endsAt.isBefore(now));
    double? avg(Iterable<int?> xs) {
      final v = xs.whereType<int>().toList();
      return v.isEmpty ? null : double.parse((v.reduce((a, b) => a + b) / v.length).toStringAsFixed(1));
    }

    final sent = _weekly['$studentId|${_date(weekStart)}'];
    return WeeklyReport(
      id: sent?.id,
      studentId: studentId,
      studentName: studentName,
      course: classes.isEmpty ? '' : classes.first.course,
      weekStart: weekStart,
      classesHeld: classes.where((c) => c.studentMark != null || c.isSent).length + unseen.length,
      attended: classes.where((c) => c.studentMark == 'present' || c.studentMark == 'late').length,
      late: classes.where((c) => c.studentMark == 'late').length,
      absent: classes.where((c) => c.studentMark == 'absent').length,
      covered: [for (final c in classes) if (c.covered != null) c.covered!],
      avgRecitation: avg(classes.map((c) => c.recitation)),
      avgFocus: avg(classes.map((c) => c.focus)),
      summary: sent?.summary,
      nextTarget: sent?.nextTarget,
      sentBy: sent?.sentBy,
      sentAt: sent?.sentAt,
      readAt: sent?.readAt,
    );
  }

  @override
  Future<List<WeeklyReport>> weeklyReports() async {
    await _seedSamples();
    return _weekly.values.where((w) => SampleData.learnerNames.contains(w.studentName)).toList()..sort((a, b) => b.weekStart.compareTo(a.weekStart));
  }

  @override
  Future<void> sendWeekly(String studentId, DateTime weekStart, String summary, String? nextTarget) async {
    DemoModuleStore.requireCurrent('qc_weekly_reports');
    if (weekStart.weekday != DateTime.monday) throw StateError('A week starts on Monday');
    if (summary.trim().isEmpty) throw StateError('Write a short summary for the family');
    final name = studentId.replaceFirst('demo-', '');
    final stats = await weekly(studentId, name, weekStart);
    final key = '$studentId|${_date(weekStart)}';
    _weekly[key] = WeeklyReport(
      id: key,
      studentId: studentId,
      studentName: name,
      course: stats.course,
      weekStart: weekStart,
      classesHeld: stats.classesHeld,
      attended: stats.attended,
      late: stats.late,
      absent: stats.absent,
      covered: stats.covered,
      avgRecitation: stats.avgRecitation,
      avgFocus: stats.avgFocus,
      summary: summary.trim(),
      nextTarget: nextTarget?.trim().isEmpty ?? true ? null : nextTarget!.trim(),
      sentBy: DemoWorld.qcName,
      sentAt: clock.now().toUtc(),
    );
  }

  @override
  Future<void> markWeeklyRead(String id) async {}
}

final qcRepositoryProvider = Provider<QcRepository>((ref) {
  final user = ref.watch(sessionProvider);
  return (user?.demo ?? true) ? DemoQcRepository() : SupabaseQcRepository();
});

final attendanceMonthProvider =
    FutureProvider.family<List<AttendanceMonth>, DateTime>((ref, month) => ref.watch(qcRepositoryProvider).monthStatus(month));

/// A month's classes; one team's when [teamId] is given (the Admin, B-279).
final monthSheetProvider = FutureProvider.family<List<ClassReport>, ({DateTime month, String? teamId})>(
    (ref, key) => ref.watch(reportsRepositoryProvider).month(key.month, teamId: key.teamId));

final assessmentProvider =
    FutureProvider.family<Assessment?, String>((ref, sessionId) => ref.watch(qcRepositoryProvider).assessment(sessionId));

/// Sent assessments for the family (or every one, for staff).
final assessmentsProvider = FutureProvider<List<Assessment>>((ref) async {
  final learner = ref.watch(focusedLearnerProvider);
  final items = await ref.watch(qcRepositoryProvider).assessments();
  return learner == null ? items : items.where((a) => a.studentName == learner).toList();
});

final weeklyProvider = FutureProvider.family<WeeklyReport, (String, String, DateTime)>(
    (ref, k) => ref.watch(qcRepositoryProvider).weekly(k.$1, k.$2, k.$3));

final weeklyReportsProvider = FutureProvider<List<WeeklyReport>>((ref) async {
  final learner = ref.watch(focusedLearnerProvider);
  final items = await ref.watch(qcRepositoryProvider).weeklyReports();
  return learner == null ? items : items.where((w) => w.studentName == learner).toList();
});
