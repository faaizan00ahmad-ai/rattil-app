import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/learner_focus.dart';
import '../core/session.dart';

/// One class with its attendance, lesson log and QC report
/// (the `class_reports` view).
class ClassReport {
  const ClassReport({
    required this.sessionId,
    required this.startsAt,
    required this.studentName,
    required this.course,
    this.studentMark,
    this.teacherMark,
    this.lesson,
    this.fromRef,
    this.toRef,
    this.mistakes,
    this.homework,
    this.teacherNotes,
    this.qcNotes,
    this.minutesTaught,
    this.sentAt,
    this.readAt,
  });

  final String sessionId;
  final DateTime startsAt;
  final String studentName;
  final String course;
  final String? studentMark;
  final String? teacherMark;
  final String? lesson;
  final String? fromRef;
  final String? toRef;
  final String? mistakes;
  final String? homework;
  final String? teacherNotes;
  final String? qcNotes;
  final int? minutesTaught;
  final DateTime? sentAt;
  final DateTime? readAt;

  bool get isSent => sentAt != null;

  String? get covered {
    if (lesson == null) return null;
    if (fromRef == null && toRef == null) return lesson;
    return '$lesson, ${fromRef ?? ''}${toRef == null ? '' : ' to $toRef'}';
  }

  factory ClassReport.fromJson(Map<String, dynamic> j) {
    DateTime? t(String k) => j[k] == null ? null : DateTime.parse(j[k] as String);
    return ClassReport(
      sessionId: j['session_id'] as String,
      startsAt: DateTime.parse(j['starts_at'] as String),
      studentName: j['student_name'] as String,
      course: j['course'] as String,
      studentMark: j['student_mark'] as String?,
      teacherMark: j['teacher_mark'] as String?,
      lesson: j['lesson'] as String?,
      fromRef: j['from_ref'] as String?,
      toRef: j['to_ref'] as String?,
      mistakes: j['mistakes'] as String?,
      homework: j['homework'] as String?,
      teacherNotes: j['teacher_notes'] as String?,
      qcNotes: j['qc_notes'] as String?,
      minutesTaught: (j['minutes_taught'] as num?)?.toInt(),
      sentAt: t('sent_at'),
      readAt: t('read_at'),
    );
  }

  ClassReport copyWith({
    String? studentMark,
    String? teacherMark,
    String? lesson,
    String? fromRef,
    String? toRef,
    String? mistakes,
    String? homework,
    String? teacherNotes,
    String? qcNotes,
    int? minutesTaught,
    DateTime? sentAt,
    DateTime? readAt,
  }) =>
      ClassReport(
        sessionId: sessionId,
        startsAt: startsAt,
        studentName: studentName,
        course: course,
        studentMark: studentMark ?? this.studentMark,
        teacherMark: teacherMark ?? this.teacherMark,
        lesson: lesson ?? this.lesson,
        fromRef: fromRef ?? this.fromRef,
        toRef: toRef ?? this.toRef,
        mistakes: mistakes ?? this.mistakes,
        homework: homework ?? this.homework,
        teacherNotes: teacherNotes ?? this.teacherNotes,
        qcNotes: qcNotes ?? this.qcNotes,
        minutesTaught: minutesTaught ?? this.minutesTaught,
        sentAt: sentAt ?? this.sentAt,
        readAt: readAt ?? this.readAt,
      );
}

class StudentProgress {
  const StudentProgress({required this.name, required this.course, this.level, this.lesson, this.toRef, this.homework, this.lastClassAt});
  final String name;
  final String course;
  final String? level;
  final String? lesson;
  final String? toRef;
  final String? homework;
  final DateTime? lastClassAt;

  factory StudentProgress.fromJson(Map<String, dynamic> j) => StudentProgress(
        name: j['full_name'] as String,
        course: j['course'] as String,
        level: j['level'] as String?,
        lesson: j['lesson'] as String?,
        toRef: j['to_ref'] as String?,
        homework: j['homework'] as String?,
        lastClassAt: j['last_class_at'] == null ? null : DateTime.parse(j['last_class_at'] as String),
      );
}

abstract class ReportsRepository {
  /// Recent classes with reports. [sentOnly] for parents.
  Future<List<ClassReport>> recent({bool sentOnly = false});
  Future<ClassReport> get(String sessionId);
  Future<void> saveLessonLog(String sessionId, {String? lesson, String? fromRef, String? toRef, String? mistakes, String? homework, String? notes});
  Future<void> markAttendance(String sessionId, String attendee, String mark);
  Future<void> sendReport(String sessionId, String qcNotes, int minutesTaught);
  Future<void> markRead(String sessionId);
  Future<List<StudentProgress>> students();
}

class SupabaseReportsRepository implements ReportsRepository {
  SupabaseClient get _db => Supabase.instance.client;

  @override
  Future<List<ClassReport>> recent({bool sentOnly = false}) async {
    final since = DateTime.now().toUtc().subtract(const Duration(days: 30)).toIso8601String();
    var q = _db.from('class_reports').select().gte('starts_at', since).lte('starts_at', DateTime.now().toUtc().toIso8601String());
    if (sentOnly) q = q.not('sent_at', 'is', null);
    final rows = await q.order('starts_at', ascending: false).limit(100);
    return rows.map(ClassReport.fromJson).toList();
  }

  @override
  Future<ClassReport> get(String sessionId) async =>
      ClassReport.fromJson(await _db.from('class_reports').select().eq('session_id', sessionId).single());

  @override
  Future<void> saveLessonLog(String sessionId, {String? lesson, String? fromRef, String? toRef, String? mistakes, String? homework, String? notes}) =>
      _db.rpc('save_lesson_log', params: {
        'p_session_id': sessionId,
        'p_lesson': lesson,
        'p_from_ref': fromRef,
        'p_to_ref': toRef,
        'p_mistakes': mistakes,
        'p_homework': homework,
        'p_teacher_notes': notes,
      });

  @override
  Future<void> markAttendance(String sessionId, String attendee, String mark) =>
      _db.rpc('mark_attendance', params: {'p_session_id': sessionId, 'p_attendee': attendee, 'p_mark': mark});

  @override
  Future<void> sendReport(String sessionId, String qcNotes, int minutesTaught) => _db.rpc('send_daily_report',
      params: {'p_session_id': sessionId, 'p_qc_notes': qcNotes, 'p_minutes_taught': minutesTaught});

  @override
  Future<void> markRead(String sessionId) => _db.rpc('mark_report_read', params: {'p_session_id': sessionId});

  @override
  Future<List<StudentProgress>> students() async {
    final rows = await _db.from('student_progress').select().order('full_name');
    return rows.map(StudentProgress.fromJson).toList();
  }
}

/// In-memory reports for demo mode.
class DemoReportsRepository implements ReportsRepository {
  DemoReportsRepository() {
    final y = DateTime.now().toUtc().subtract(const Duration(days: 1));
    final yesterday = DateTime.utc(y.year, y.month, y.day, 16);
    _reports['demo-yesterday'] = ClassReport(
      sessionId: 'demo-yesterday',
      startsAt: yesterday,
      studentName: 'Aisha',
      course: 'noorani_qaida',
      studentMark: 'present',
      teacherMark: 'present',
      lesson: 'Lesson 7: joined letters',
      fromRef: 'page 14',
      toRef: 'page 15',
      mistakes: 'Mixing up ث and س',
      homework: 'Read page 15 twice',
      qcNotes: 'Aisha was focused and read confidently. Please help her practise page 15.',
      minutesTaught: 30,
      sentAt: yesterday.add(const Duration(hours: 1)),
    );
  }

  final _reports = <String, ClassReport>{};

  ClassReport _ensure(String sessionId) => _reports.putIfAbsent(
        sessionId,
        () => ClassReport(sessionId: sessionId, startsAt: DateTime.now().toUtc(), studentName: sessionId.replaceFirst('today-', ''), course: 'nazra'),
      );

  @override
  Future<List<ClassReport>> recent({bool sentOnly = false}) async {
    final list = _reports.values.where((r) => !sentOnly || r.isSent).toList()
      ..sort((a, b) => b.startsAt.compareTo(a.startsAt));
    return list;
  }

  @override
  Future<ClassReport> get(String sessionId) async => _ensure(sessionId);

  @override
  Future<void> saveLessonLog(String sessionId, {String? lesson, String? fromRef, String? toRef, String? mistakes, String? homework, String? notes}) async {
    _reports[sessionId] = _ensure(sessionId).copyWith(
        lesson: lesson, fromRef: fromRef, toRef: toRef, mistakes: mistakes, homework: homework, teacherNotes: notes);
  }

  @override
  Future<void> markAttendance(String sessionId, String attendee, String mark) async {
    final r = _ensure(sessionId);
    _reports[sessionId] = attendee == 'student' ? r.copyWith(studentMark: mark) : r.copyWith(teacherMark: mark);
  }

  @override
  Future<void> sendReport(String sessionId, String qcNotes, int minutesTaught) async {
    final r = _ensure(sessionId);
    if (r.studentMark == null) throw StateError('Mark the learner\'s attendance first');
    _reports[sessionId] = r.copyWith(qcNotes: qcNotes, minutesTaught: minutesTaught, sentAt: DateTime.now().toUtc());
  }

  @override
  Future<void> markRead(String sessionId) async {
    _reports[sessionId] = _ensure(sessionId).copyWith(readAt: DateTime.now().toUtc());
  }

  @override
  Future<List<StudentProgress>> students() async => const [
        StudentProgress(name: 'Aisha', course: 'noorani_qaida', level: 'Knows some letters', lesson: 'Lesson 7: joined letters', toRef: 'page 15', homework: 'Read page 15 twice'),
        StudentProgress(name: 'Maryam', course: 'tajweed', level: 'Reads fluently', lesson: 'Rules of noon sakinah', toRef: 'Ikhfa'),
        StudentProgress(name: 'Yusuf', course: 'nazra', level: 'Reads slowly'),
      ];
}

final reportsRepositoryProvider = Provider<ReportsRepository>((ref) {
  final user = ref.watch(sessionProvider);
  return (user?.demo ?? true) ? DemoReportsRepository() : SupabaseReportsRepository();
});

final recentReportsProvider = FutureProvider.family<List<ClassReport>, bool>((ref, sentOnly) async {
  final learner = ref.watch(focusedLearnerProvider);
  final items = await ref.watch(reportsRepositoryProvider).recent(sentOnly: sentOnly);
  return learner == null ? items : items.where((r) => r.studentName == learner).toList();
});

final reportProvider = FutureProvider.family<ClassReport, String>((ref, id) => ref.watch(reportsRepositoryProvider).get(id));

final studentProgressProvider = FutureProvider<List<StudentProgress>>((ref) => ref.watch(reportsRepositoryProvider).students());
