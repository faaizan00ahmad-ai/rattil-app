import 'package:rattil/core/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/learner_focus.dart';
import '../core/domain.dart' show lateAfterMinutes;
import '../core/session.dart';
import 'demo_attendance.dart';
import 'ayah_range.dart';
import 'sample_data.dart';
import 'modules_repository.dart';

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
    this.endsAt,
    this.isAssessment = false,
    this.joinedAt,
    this.leftAt,
    this.recitation,
    this.tajweed,
    this.focus,
    this.homeworkStatus,
    this.teacherName,
    this.qcName,
    this.teamId = '',
    this.lessonRange,
    this.homeworkRange,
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
  final DateTime? endsAt;
  final bool isAssessment;

  /// When the learner joined and left (QC's attendance sheet).
  final DateTime? joinedAt;
  final DateTime? leftAt;

  /// QC's ratings, 1 to 5.
  final int? recitation;
  final int? tajweed;
  final int? focus;

  /// done, partly, not_done or none.
  final String? homeworkStatus;
  final String? teacherName;
  final String? qcName;

  /// The class's team (`team_id`; empty when not known). B-279: the Admin's
  /// attendance sheets open one team at a time.
  final String teamId;

  /// R6-1: the lesson and the homework as ayahs (3:12 to 3:21), set by the
  /// Teacher or the QC for Quran courses; null when not given.
  final AyahRange? lessonRange;
  final AyahRange? homeworkRange;

  bool get isSent => sentAt != null;

  /// Minutes the learner joined after the start, when known.
  int? get lateMinutes {
    if (joinedAt == null) return null;
    final m = joinedAt!.difference(startsAt).inMinutes;
    return m > 0 ? m : 0;
  }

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
      endsAt: t('ends_at'),
      isAssessment: j['is_assessment'] == true,
      joinedAt: t('student_joined_at'),
      leftAt: t('student_left_at'),
      recitation: (j['recitation'] as num?)?.toInt(),
      tajweed: (j['tajweed'] as num?)?.toInt(),
      focus: (j['focus'] as num?)?.toInt(),
      homeworkStatus: j['homework_status'] as String?,
      teacherName: j['teacher_name'] as String?,
      qcName: j['qc_name'] as String?,
      teamId: j['team_id'] as String? ?? '',
      lessonRange: AyahRange.fromJson(j),
      homeworkRange: AyahRange.fromJson(j, prefix: 'hw_'),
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
    DateTime? joinedAt,
    DateTime? leftAt,
    bool clearTimes = false,
    bool clearMinutes = false,
    int? recitation,
    int? tajweed,
    int? focus,
    String? homeworkStatus,
    bool setRanges = false,
    AyahRange? lessonRange,
    AyahRange? homeworkRange,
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
        minutesTaught: clearMinutes ? null : minutesTaught ?? this.minutesTaught,
        sentAt: sentAt ?? this.sentAt,
        readAt: readAt ?? this.readAt,
        endsAt: endsAt,
        isAssessment: isAssessment,
        joinedAt: clearTimes ? null : joinedAt ?? this.joinedAt,
        leftAt: clearTimes ? null : leftAt ?? this.leftAt,
        recitation: recitation ?? this.recitation,
        tajweed: tajweed ?? this.tajweed,
        focus: focus ?? this.focus,
        homeworkStatus: homeworkStatus ?? this.homeworkStatus,
        teacherName: teacherName,
        qcName: qcName,
        teamId: teamId,
        // With [setRanges] the ranges are exactly those given (null clears).
        lessonRange: setRanges ? lessonRange : this.lessonRange,
        homeworkRange: setRanges ? homeworkRange : this.homeworkRange,
      );
}

class StudentProgress {
  const StudentProgress(
      {this.studentId = '',
      required this.name,
      required this.course,
      this.level,
      this.lesson,
      this.toRef,
      this.homework,
      this.lastClassAt,
      this.lessonRange,
      this.homeworkRange});
  final String studentId;
  final String name;
  final String course;
  final String? level;
  final String? lesson;
  final String? toRef;
  final String? homework;
  final DateTime? lastClassAt;

  /// R6-1: the latest lesson's ayahs and homework ayahs, when given.
  final AyahRange? lessonRange;
  final AyahRange? homeworkRange;

  factory StudentProgress.fromJson(Map<String, dynamic> j) => StudentProgress(
        studentId: j['student_id'] as String? ?? '',
        name: j['full_name'] as String,
        course: j['course'] as String,
        level: j['level'] as String?,
        lesson: j['lesson'] as String?,
        toRef: j['to_ref'] as String?,
        homework: j['homework'] as String?,
        lastClassAt: j['last_class_at'] == null ? null : DateTime.parse(j['last_class_at'] as String),
        lessonRange: AyahRange.fromJson(j),
        homeworkRange: AyahRange.fromJson(j, prefix: 'hw_'),
      );
}

/// R6-1: the save calls' range parameters: `p_set_ayahs` and, for each
/// range given, `p_surah_from`... and `p_hw_surah_from`... (left out = null).
Map<String, dynamic> ayahRangeParams(bool setRanges, AyahRange? lesson, AyahRange? homework) => {
      'p_set_ayahs': setRanges,
      if (setRanges && lesson != null) ...lesson.toJson(prefix: 'p_'),
      if (setRanges && homework != null) ...homework.toJson(prefix: 'p_hw_'),
    };

/// Minutes taught a QC may send (R5-11): 1 to 180, or none.
bool minutesTaughtOk(int? minutes) => minutes == null || (minutes >= 1 && minutes <= 180);

/// The words when minutes taught are out of range.
const minutesTaughtError = 'Use 1 to 180 minutes.';

abstract class ReportsRepository {
  /// Recent classes with reports. [sentOnly] for parents.
  Future<List<ClassReport>> recent({bool sentOnly = false});

  /// R5-8: one page of held classes, newest first: those that started
  /// before [before] (else up to now), [studentId]'s only when given, sent
  /// ones only with [sentOnly]. [limit] is capped at [reportsPageMax].
  Future<List<ClassReport>> page({DateTime? before, int limit = reportsPageSize, String? studentId, bool sentOnly = false});

  /// R5-8: the learner's last class before [before] with homework set (the
  /// QC's "last homework"), or null. One small query.
  Future<ClassReport?> lastHomework(String studentName, DateTime before);
  Future<ClassReport> get(String sessionId);
  /// The Teacher's lesson log. R6-1: with [setRanges] the lesson and
  /// homework ayahs are saved as given (null clears); without, kept.
  Future<void> saveLessonLog(String sessionId,
      {String? lesson,
      String? fromRef,
      String? toRef,
      String? mistakes,
      String? homework,
      String? notes,
      bool setRanges = false,
      AyahRange? lessonRange,
      AyahRange? homeworkRange});
  Future<void> markAttendance(String sessionId, String attendee, String mark);

  /// The QC's daily report. R6-1: with [setRanges] the QC sets or corrects
  /// the lesson and homework ayahs on the class's log (null clears).
  Future<void> sendReport(String sessionId, String qcNotes, int? minutesTaught,
      {int? recitation,
      int? tajweed,
      int? focus,
      String? homeworkStatus,
      bool setRanges = false,
      AyahRange? lessonRange,
      AyahRange? homeworkRange});

  /// QC's attendance sheet: the mark, and for the learner when they joined and left.
  Future<void> recordAttendance(String sessionId, String attendee, String mark, {DateTime? joinedAt, DateTime? leftAt});

  /// The QC's sheet in one call (R5-1): the learner's mark with when they
  /// joined and left, and the Teacher's mark when given. Both save or
  /// neither does.
  Future<void> recordClassAttendance(String sessionId,
      {required String learnerMark, DateTime? joinedAt, DateTime? leftAt, String? teacherMark});

  /// Every class of the month with its attendance, for the QC's sheet;
  /// only [teamId]'s classes when given (the Admin's sheet per team, B-279).
  Future<List<ClassReport>> month(DateTime month, {String? teamId});
  Future<void> markRead(String sessionId);
  Future<List<StudentProgress>> students();

  /// B-137: earlier sent versions of a daily report, newest first (the QC
  /// edited and resent it). Each has the QC's part as it was sent.
  Future<List<ClassReport>> history(String sessionId);
}

/// R5-8: rows per page of the Reports lists, and the most one page may ask.
const reportsPageSize = 30;
const reportsPageMax = 50;

class SupabaseReportsRepository implements ReportsRepository {
  SupabaseClient get _db => Supabase.instance.client;

  @override
  Future<List<ClassReport>> page({DateTime? before, int limit = reportsPageSize, String? studentId, bool sentOnly = false}) async {
    var q = _db.from('class_reports').select().lte('starts_at', clock.now().toUtc().toIso8601String());
    if (before != null) q = q.lt('starts_at', before.toUtc().toIso8601String());
    if (studentId != null) q = q.eq('student_id', studentId);
    if (sentOnly) q = q.not('sent_at', 'is', null);
    final rows = await q.order('starts_at', ascending: false).limit(limit.clamp(1, reportsPageMax));
    return rows.map(ClassReport.fromJson).toList();
  }

  @override
  Future<ClassReport?> lastHomework(String studentName, DateTime before) async {
    final rows = await _db
        .from('class_reports')
        .select()
        .eq('student_name', studentName)
        .lt('starts_at', before.toUtc().toIso8601String())
        .not('homework', 'is', null)
        .neq('homework', '')
        .order('starts_at', ascending: false)
        .limit(1);
    return rows.isEmpty ? null : ClassReport.fromJson(rows.first);
  }

  @override
  Future<List<ClassReport>> recent({bool sentOnly = false}) async {
    final since = clock.now().toUtc().subtract(const Duration(days: 30)).toIso8601String();
    var q = _db.from('class_reports').select().gte('starts_at', since).lte('starts_at', clock.now().toUtc().toIso8601String());
    if (sentOnly) q = q.not('sent_at', 'is', null);
    final rows = await q.order('starts_at', ascending: false).limit(100);
    return rows.map(ClassReport.fromJson).toList();
  }

  @override
  Future<ClassReport> get(String sessionId) async =>
      ClassReport.fromJson(await _db.from('class_reports').select().eq('session_id', sessionId).single());

  @override
  Future<List<ClassReport>> history(String sessionId) async {
    final current = await get(sessionId);
    final rows = await _db
        .from('daily_report_versions')
        .select('qc_notes, minutes_taught, recitation, tajweed, focus, homework_status, sent_at')
        .eq('session_id', sessionId)
        .order('sent_at', ascending: false);
    return [
      for (final r in rows)
        current.copyWith(
          qcNotes: r['qc_notes'] as String?,
          minutesTaught: (r['minutes_taught'] as num?)?.toInt(),
          recitation: (r['recitation'] as num?)?.toInt(),
          tajweed: (r['tajweed'] as num?)?.toInt(),
          focus: (r['focus'] as num?)?.toInt(),
          homeworkStatus: r['homework_status'] as String?,
          sentAt: DateTime.parse(r['sent_at'] as String),
        ),
    ];
  }

  @override
  Future<void> saveLessonLog(String sessionId,
          {String? lesson,
          String? fromRef,
          String? toRef,
          String? mistakes,
          String? homework,
          String? notes,
          bool setRanges = false,
          AyahRange? lessonRange,
          AyahRange? homeworkRange}) =>
      _db.rpc('save_lesson_log', params: {
        'p_session_id': sessionId,
        'p_lesson': lesson,
        'p_from_ref': fromRef,
        'p_to_ref': toRef,
        'p_mistakes': mistakes,
        'p_homework': homework,
        'p_teacher_notes': notes,
        ...ayahRangeParams(setRanges, lessonRange, homeworkRange),
      });

  @override
  Future<void> markAttendance(String sessionId, String attendee, String mark) =>
      _db.rpc('mark_attendance', params: {'p_session_id': sessionId, 'p_attendee': attendee, 'p_mark': mark});

  @override
  Future<void> sendReport(String sessionId, String qcNotes, int? minutesTaught,
          {int? recitation,
          int? tajweed,
          int? focus,
          String? homeworkStatus,
          bool setRanges = false,
          AyahRange? lessonRange,
          AyahRange? homeworkRange}) =>
      _db.rpc('send_class_report', params: {
        'p_session_id': sessionId,
        'p_qc_notes': qcNotes,
        'p_minutes_taught': minutesTaught,
        'p_recitation': recitation,
        'p_tajweed': tajweed,
        'p_focus': focus,
        'p_homework_status': homeworkStatus,
        ...ayahRangeParams(setRanges, lessonRange, homeworkRange),
      });

  @override
  Future<void> recordAttendance(String sessionId, String attendee, String mark, {DateTime? joinedAt, DateTime? leftAt}) =>
      _db.rpc('record_attendance', params: {
        'p_session_id': sessionId,
        'p_attendee': attendee,
        'p_mark': mark,
        'p_joined_at': joinedAt?.toUtc().toIso8601String(),
        'p_left_at': leftAt?.toUtc().toIso8601String(),
      });

  @override
  Future<void> recordClassAttendance(String sessionId,
          {required String learnerMark, DateTime? joinedAt, DateTime? leftAt, String? teacherMark}) =>
      _db.rpc('record_class_attendance', params: {
        'p_session_id': sessionId,
        'p_student_mark': learnerMark,
        'p_joined_at': joinedAt?.toUtc().toIso8601String(),
        'p_left_at': leftAt?.toUtc().toIso8601String(),
        'p_teacher_mark': teacherMark,
      });

  @override
  Future<List<ClassReport>> month(DateTime month, {String? teamId}) async {
    final from = DateTime.utc(month.year, month.month);
    final to = DateTime.utc(month.year, month.month + 1);
    var query = _db.from('class_reports').select();
    if (teamId != null) query = query.eq('team_id', teamId);
    final rows = await query
        .gte('starts_at', from.toIso8601String())
        .lt('starts_at', to.toIso8601String())
        .not('status', 'in', '(cancelled,rescheduled)')
        .order('starts_at');
    return rows.map(ClassReport.fromJson).toList();
  }

  @override
  Future<void> markRead(String sessionId) => _db.rpc('mark_report_read', params: {'p_session_id': sessionId});

  @override
  Future<List<StudentProgress>> students() async {
    final rows = await _db.from('student_progress').select().order('full_name');
    return rows.map(StudentProgress.fromJson).toList();
  }
}

/// In-memory reports for demo mode. Kept for the whole app run, so a report
/// the QC sends shows when you sign in again as the parent.
class DemoReportsRepository implements ReportsRepository {
  DemoReportsRepository() {
    if (_reports.isEmpty) _seed();
  }

  static final _reports = <String, ClassReport>{};

  /// B-137: earlier sent versions, by class.
  static final _history = <String, List<ClassReport>>{};
  static void resetForTests() {
    _reports.clear();
    _history.clear();
  }

  @override
  Future<List<ClassReport>> history(String sessionId) async => List.of(_history[sessionId] ?? const <ClassReport>[]);

  /// Past classes: attendance marked and reports sent, except the last two
  /// school days, which the QC still has to do.
  static void _seed() {
    final recent = SampleData.recentClasses(everyone: true);
    final cutoff = recent.isEmpty ? clock.now().toUtc() : recent.last.startsAt.subtract(const Duration(days: 2));
    const lessons = {
      'Aisha': ['Lesson 5: letters with fatha', 'Lesson 6: kasra and damma', 'Lesson 7: joined letters'],
      'Yusuf': ['Surah An-Naba', 'Surah An-Naziat', 'Surah Abasa'],
      'Ibrahim': ['Surah Al-Mulk', 'Surah Al-Qalam', 'Surah Al-Haqqah'],
    };
    // R6-1: the Nazra learners' lessons as ayahs (the surah numbers of the
    // lessons above); Aisha reads Noorani Qaida, so pages.
    const surahsOf = {
      'Yusuf': [78, 79, 80],
      'Ibrahim': [67, 68, 69],
    };
    var i = 0;
    // Ustadh Bilal was absent for Ibrahim's first class of each month (a
    // cover Teacher taught it): payroll deducts it (B-162).
    final bilalAbsent = <String>{};
    for (final c in recent) {
      i++;
      final done = c.startsAt.isBefore(cutoff);
      final teacherAbsent = done && c.studentName == 'Ibrahim' && bilalAbsent.add('${c.startsAt.year}-${c.startsAt.month}');
      final mark = !done ? null : i % 11 == 0 ? 'absent' : i % 5 == 0 ? 'late' : 'present';
      final late = mark == 'late' ? 6 + i % 7 : i % 3;
      final list = lessons[c.studentName]!;
      final taught = done && mark != 'absent';
      final k = (i ~/ 3) % list.length;
      final first = 1 + 5 * ((i ~/ 2) % 4);
      final range = taught && surahsOf[c.studentName] != null ? AyahRange.inSurah(surahsOf[c.studentName]![k], first, first + 9) : null;
      _reports[c.id] = ClassReport(
        sessionId: c.id,
        startsAt: c.startsAt,
        endsAt: c.endsAt,
        studentName: c.studentName,
        course: c.course,
        studentMark: mark,
        teacherMark: done ? (teacherAbsent ? 'absent' : i % 17 == 0 ? 'late' : 'present') : null,
        lesson: taught ? list[k] : null,
        fromRef: range?.fromRef ?? (taught ? 'page ${10 + i ~/ 2}' : null),
        toRef: range?.toRef ?? (taught ? 'page ${11 + i ~/ 2}' : null),
        homework: range != null ? 'Listen to ayahs ${range.fromAyah} to ${range.toAyah} and read them three times' : taught ? 'Read the page twice' : null,
        lessonRange: range,
        homeworkRange: range,
        qcNotes: done ? (mark == 'absent' ? '${c.studentName} did not join today.' : '${c.studentName} read well and stayed focused.') : null,
        minutesTaught: done && mark != 'absent' ? 30 - late : null,
        sentAt: done ? c.endsAt.add(const Duration(minutes: 20)) : null,
        readAt: done ? c.endsAt.add(const Duration(hours: 3)) : null,
        joinedAt: done && mark != 'absent' ? c.startsAt.add(Duration(minutes: late)) : null,
        leftAt: done && mark != 'absent' ? c.endsAt : null,
        recitation: done && mark != 'absent' ? 3 + i % 3 : null,
        tajweed: done && mark != 'absent' ? 2 + i % 4 : null,
        focus: done && mark != 'absent' ? 3 + i % 3 : null,
        homeworkStatus: done && mark != 'absent' ? const ['done', 'partly', 'done', 'not_done'][i % 4] : null,
        teacherName: _teacherOf(c.studentName),
        qcName: _qcOf(c.studentName),
        teamId: DemoAttendanceMonths.teamOfLearner(c.studentName),
      );
    }
    // The newest sent report for Aisha is still unread by the parent.
    final latest = _reports.values.where((r) => r.studentName == 'Aisha' && r.isSent && r.studentMark != 'absent').toList()
      ..sort((a, b) => b.startsAt.compareTo(a.startsAt));
    if (latest.isNotEmpty) {
      final r = latest.first;
      _reports[r.sessionId] = ClassReport(
        sessionId: r.sessionId,
        startsAt: r.startsAt,
        endsAt: r.endsAt,
        studentName: r.studentName,
        course: r.course,
        studentMark: r.studentMark,
        teacherMark: r.teacherMark,
        lesson: 'Lesson 7: joined letters',
        fromRef: 'page 14',
        toRef: 'page 15',
        mistakes: 'Mixing up ث and س',
        homework: 'Read page 15 twice',
        qcNotes: 'Aisha was focused and read confidently. Please help her practise page 15.',
        minutesTaught: r.minutesTaught,
        sentAt: r.sentAt,
        joinedAt: r.joinedAt,
        leftAt: r.leftAt,
        recitation: 4,
        tajweed: 3,
        focus: 5,
        homeworkStatus: 'done',
        teacherName: r.teacherName,
        qcName: r.qcName,
        teamId: r.teamId,
      );
    }
    // R6-1: Yusuf's newest sent report: Aal-i-Imraan 3:12 to 3:21, to
    // listen to and memorise.
    final yusuf = _reports.values.where((r) => r.studentName == 'Yusuf' && r.isSent && r.studentMark != 'absent').toList()
      ..sort((a, b) => b.startsAt.compareTo(a.startsAt));
    if (yusuf.isNotEmpty) {
      const range = AyahRange.inSurah(3, 12, 21);
      _reports[yusuf.first.sessionId] = yusuf.first.copyWith(
        lesson: 'Surah Aal-i-Imraan',
        fromRef: range.fromRef,
        toRef: range.toRef,
        mistakes: 'Stretch the madd in ayah 14',
        homework: 'Listen to ayahs 12 to 21 five times, then read them',
        setRanges: true,
        lessonRange: range,
        homeworkRange: range,
      );
    }
  }

  /// A class's report, created from the demo timetable the first time.
  /// B-154: the learner's newest sent daily report (the demo notices name it).
  static ClassReport? latestSent(String name) {
    if (_reports.isEmpty) _seed();
    final sent = _reports.values.where((r) => r.studentName == name && r.isSent && !r.isAssessment).toList()
      ..sort((a, b) => b.startsAt.compareTo(a.startsAt));
    return sent.firstOrNull;
  }

  static ClassReport _ensure(String sessionId) => _reports.putIfAbsent(sessionId, () {
        final item = [...SampleData.todayClasses(everyone: true), ...SampleData.recentClasses(everyone: true)]
            .where((c) => c.id == sessionId)
            .firstOrNull;
        return ClassReport(
          sessionId: sessionId,
          startsAt: item?.startsAt ?? clock.now().toUtc(),
          endsAt: item?.endsAt,
          studentName: item?.studentName ?? sessionId.replaceFirst('today-', ''),
          course: item?.course ?? 'nazra',
          isAssessment: item?.status == 'assessment',
          teacherName: _teacherOf(item?.studentName ?? ''),
          qcName: _qcOf(item?.studentName ?? ''),
          teamId: item == null ? '' : DemoAttendanceMonths.teamOfLearner(item.studentName),
        );
      });

  static String _teacherOf(String learner) => SampleData.isBilalLearner(learner) ? 'Ustadh Bilal' : 'Ustadha Amina';
  static String _qcOf(String learner) => SampleData.isBilalLearner(learner) ? 'Usman' : 'Sana';

  /// Only the signed-in person's team's learners.
  static bool _mine(ClassReport r) => SampleData.learnerNames.contains(r.studentName);

  /// Used by the other demo repositories (weekly reports).
  static List<ClassReport> all() => _reports.values.where(_mine).toList();

  /// Every team's reports by class id (the office's class monitor, B-163).
  static Map<String, ClassReport> everyoneById() {
    if (_reports.isEmpty) _seed();
    return Map.of(_reports);
  }

  /// As the server (B-278): attendance opens 15 minutes before the class
  /// starts, as the app's Attendance button does.
  static void _requireStarted(ClassReport r) {
    if (clock.now().toUtc().isBefore(r.startsAt.toUtc().subtract(const Duration(minutes: 15)))) {
      throw StateError('Mark attendance once the class starts.');
    }
  }

  /// The class's team's sheet for its month was submitted (per team, B-161).
  static bool _locked(ClassReport r) =>
      DemoAttendanceMonths.isLocked(r.startsAt, teamId: DemoAttendanceMonths.teamOfLearner(r.studentName));

  /// Every team's classes in [month] (the office's attendance sheets and
  /// payroll, B-161, B-162): the rows [month] gives each team.
  static List<ClassReport> everyoneInMonth(DateTime month) {
    if (_reports.isEmpty) _seed();
    final from = DateTime.utc(month.year, month.month);
    final to = DateTime.utc(month.year, month.month + 1);
    for (final c in [...SampleData.recentClasses(everyone: true), ...SampleData.todayClasses(everyone: true)]) {
      if (!c.startsAt.isBefore(from) && c.startsAt.isBefore(to)) _ensure(c.id);
    }
    return _reports.values.where((r) => !r.startsAt.isBefore(from) && r.startsAt.isBefore(to)).toList()
      ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
  }

  /// The demo in-app room records joins and leaves like the server's
  /// record_video_presence: the first join marks the learner present (late
  /// after the "late" setting, 10 minutes) and the Teacher present; a mark
  /// already there (the QC's) is kept. [attendee] is student, teacher or qc.
  static void recordVideoPresence(String sessionId, String attendee, {required bool joined}) {
    final r = _ensure(sessionId);
    if (_locked(r)) return;
    final now = clock.now().toUtc();
    if (attendee == 'student') {
      if (joined) {
        final late = now.isAfter(r.startsAt.add(const Duration(minutes: lateAfterMinutes)));
        _reports[sessionId] = r.copyWith(studentMark: r.studentMark ?? (late ? 'late' : 'present'), joinedAt: r.joinedAt ?? now);
      } else if (r.joinedAt != null) {
        _reports[sessionId] = r.copyWith(leftAt: now);
      }
    } else if (attendee == 'teacher' && joined) {
      _reports[sessionId] = r.copyWith(teacherMark: r.teacherMark ?? 'present');
    }
  }

  @override
  Future<List<ClassReport>> recent({bool sentOnly = false}) async {
    final list = _reports.values.where((r) => _mine(r) && (!sentOnly || r.isSent)).toList()
      ..sort((a, b) => b.startsAt.compareTo(a.startsAt));
    return list;
  }

  @override
  Future<List<ClassReport>> page({DateTime? before, int limit = reportsPageSize, String? studentId, bool sentOnly = false}) async {
    final now = clock.now().toUtc();
    // Demo learners' ids are "demo-<name>" (DemoAccountRepository).
    final list = _reports.values
        .where((r) =>
            _mine(r) &&
            (!sentOnly || r.isSent) &&
            !r.startsAt.isAfter(now) &&
            (before == null || r.startsAt.isBefore(before)) &&
            (studentId == null || 'demo-${r.studentName}' == studentId))
        .toList()
      ..sort((a, b) => b.startsAt.compareTo(a.startsAt));
    return list.take(limit.clamp(1, reportsPageMax)).toList();
  }

  @override
  Future<ClassReport?> lastHomework(String studentName, DateTime before) async {
    final list = _reports.values
        .where((r) => r.studentName == studentName && r.startsAt.isBefore(before) && (r.homework ?? '').trim().isNotEmpty)
        .toList()
      ..sort((a, b) => b.startsAt.compareTo(a.startsAt));
    return list.firstOrNull;
  }

  @override
  Future<ClassReport> get(String sessionId) async => _ensure(sessionId);

  @override
  Future<void> saveLessonLog(String sessionId,
      {String? lesson,
      String? fromRef,
      String? toRef,
      String? mistakes,
      String? homework,
      String? notes,
      bool setRanges = false,
      AyahRange? lessonRange,
      AyahRange? homeworkRange}) async {
    DemoModuleStore.requireCurrent('teacher_remarks');
    if (setRanges) _checkRanges(lessonRange, homeworkRange);
    final saved = _ensure(sessionId).copyWith(
        lesson: lesson, fromRef: fromRef, toRef: toRef, mistakes: mistakes, homework: homework, teacherNotes: notes);
    _reports[sessionId] = withAyahRanges(saved.copyWith(setRanges: setRanges, lessonRange: lessonRange, homeworkRange: homeworkRange));
  }

  /// As the server: a bad range is refused with a plain message.
  static void _checkRanges(AyahRange? lesson, AyahRange? homework) {
    final l = lesson?.problem();
    if (l != null) throw StateError('Lesson ayahs: $l');
    final h = homework?.problem();
    if (h != null) throw StateError('Homework ayahs: $h');
  }

  /// As the server's trigger: an empty From / To reads "3:12" / "3:21" and
  /// an empty homework "Ayahs 3:12–3:21", so screens that show only the
  /// text still read well.
  static ClassReport withAyahRanges(ClassReport r) {
    bool empty(String? s) => (s ?? '').trim().isEmpty;
    final l = r.lessonRange, h = r.homeworkRange;
    return r.copyWith(
      fromRef: l != null && empty(r.fromRef) ? l.fromRef : null,
      toRef: l != null && empty(r.toRef) ? l.toRef : null,
      homework: h != null && empty(r.homework) ? 'Ayahs ${h.label}' : null,
    );
  }

  @override
  Future<void> markAttendance(String sessionId, String attendee, String mark) async {
    _requireStarted(_ensure(sessionId));
    if (_locked(_ensure(sessionId))) {
      throw StateError('This month\'s attendance was submitted. Ask the Admin to reopen it.');
    }
    final r = _ensure(sessionId);
    _reports[sessionId] = attendee == 'student' ? r.copyWith(studentMark: mark) : r.copyWith(teacherMark: mark);
  }

  @override
  Future<void> sendReport(String sessionId, String qcNotes, int? minutesTaught,
      {int? recitation,
      int? tajweed,
      int? focus,
      String? homeworkStatus,
      bool setRanges = false,
      AyahRange? lessonRange,
      AyahRange? homeworkRange}) async {
    if (setRanges) _checkRanges(lessonRange, homeworkRange);
    final r = _ensure(sessionId);
    // B-134: as the server, only after the class.
    if (r.endsAt != null && clock.now().toUtc().isBefore(r.endsAt!)) {
      throw StateError('The class has not ended yet: send the report after it.');
    }
    if (!minutesTaughtOk(minutesTaught)) throw StateError('Minutes taught must be between 1 and 180.');
    if (r.studentMark == null) throw StateError('Mark the learner\'s attendance first');
    // B-137: a resent report keeps the earlier one in its history.
    if (r.isSent) _history.putIfAbsent(sessionId, () => []).insert(0, r);
    _reports[sessionId] = r.copyWith(
        qcNotes: qcNotes,
        minutesTaught: minutesTaught,
        clearMinutes: minutesTaught == null,
        sentAt: clock.now().toUtc(),
        recitation: recitation,
        tajweed: tajweed,
        focus: focus,
        homeworkStatus: homeworkStatus);
    if (setRanges) {
      _reports[sessionId] = withAyahRanges(
          _reports[sessionId]!.copyWith(setRanges: true, lessonRange: lessonRange, homeworkRange: homeworkRange));
    }
  }

  @override
  Future<void> recordAttendance(String sessionId, String attendee, String mark, {DateTime? joinedAt, DateTime? leftAt}) async {
    _requireStarted(_ensure(sessionId));
    if (_locked(_ensure(sessionId))) {
      throw StateError('This month\'s attendance was submitted. Ask the Admin to reopen it.');
    }
    final r = _ensure(sessionId);
    if (attendee != 'student') {
      _reports[sessionId] = r.copyWith(teacherMark: mark);
      return;
    }
    final noTimes = mark == 'absent' || mark == 'excused';
    if (!noTimes && joinedAt != null && leftAt != null && leftAt.isBefore(joinedAt)) {
      throw StateError('The leaving time is before the joining time');
    }
    _reports[sessionId] = r.copyWith(studentMark: mark, joinedAt: joinedAt, leftAt: leftAt, clearTimes: noTimes);
  }

  @override
  Future<void> recordClassAttendance(String sessionId,
      {required String learnerMark, DateTime? joinedAt, DateTime? leftAt, String? teacherMark}) async {
    // As the server: every check first, then both marks, so a refused call
    // saves neither.
    final r = _ensure(sessionId);
    _requireStarted(r);
    if (_locked(r)) {
      throw StateError('This month\'s attendance was submitted. Ask the Admin to reopen it.');
    }
    final noTimes = learnerMark == 'absent' || learnerMark == 'excused';
    if (!noTimes && joinedAt != null && leftAt != null && leftAt.isBefore(joinedAt)) {
      throw StateError('The leaving time is before the joining time');
    }
    // The times are exactly what was sent (none clears them), as the server.
    final saved = r
        .copyWith(studentMark: learnerMark, clearTimes: true)
        .copyWith(joinedAt: noTimes ? null : joinedAt, leftAt: noTimes ? null : leftAt);
    _reports[sessionId] = teacherMark == null ? saved : saved.copyWith(teacherMark: teacherMark);
  }

  @override
  Future<List<ClassReport>> month(DateTime month, {String? teamId}) async {
    final from = DateTime.utc(month.year, month.month);
    final to = DateTime.utc(month.year, month.month + 1);
    final now = clock.now().toUtc();
    if (teamId != null) {
      // One team's classes, whoever is signed in (the Admin, B-279).
      return everyoneInMonth(month)
          .where((r) => r.teamId == teamId && r.startsAt.isBefore(now.add(const Duration(days: 1))))
          .toList();
    }
    for (final c in [...SampleData.recentClasses(), ...SampleData.todayClasses()]) {
      if (!c.startsAt.isBefore(from) && c.startsAt.isBefore(to)) _ensure(c.id);
    }
    return _reports.values
        .where(_mine)
        .where((r) => !r.startsAt.isBefore(from) && r.startsAt.isBefore(to) && r.startsAt.isBefore(now.add(const Duration(days: 1))))
        .toList()
      ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
  }

  @override
  Future<void> markRead(String sessionId) async {
    _reports[sessionId] = _ensure(sessionId).copyWith(readAt: clock.now().toUtc());
  }

  @override
  Future<List<StudentProgress>> students() async => SampleData.learnerNames.contains('Ibrahim')
      ? const [
          StudentProgress(
              studentId: 'demo-Ibrahim',
              name: 'Ibrahim',
              course: 'nazra',
              level: 'Reads with some help',
              lesson: 'Surah Al-Mulk',
              toRef: 'ayah 15',
              homework: 'Revise ayahs 1 to 15',
              lessonRange: AyahRange.inSurah(67, 1, 15),
              homeworkRange: AyahRange.inSurah(67, 1, 15)),
        ]
      : const [
        StudentProgress(studentId: 'demo-Aisha', name: 'Aisha', course: 'noorani_qaida', level: 'Knows some letters', lesson: 'Lesson 7: joined letters', toRef: 'page 15', homework: 'Read page 15 twice'),
        StudentProgress(studentId: 'demo-Maryam', name: 'Maryam', course: 'tajweed', level: 'Reads fluently', lesson: 'Rules of noon sakinah', toRef: 'Ikhfa'),
        StudentProgress(
            studentId: 'demo-Yusuf',
            name: 'Yusuf',
            course: 'nazra',
            level: 'Reads slowly',
            lesson: 'Surah Aal-i-Imraan',
            toRef: '3:21',
            homework: 'Listen to ayahs 12 to 21 five times, then read them',
            lessonRange: AyahRange.inSurah(3, 12, 21),
            homeworkRange: AyahRange.inSurah(3, 12, 21)),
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

/// R5-8: what a Reports list holds: the pages loaded so far, newest first.
class ReportsPage {
  const ReportsPage({this.items = const [], this.hasMore = false, this.loadingMore = false, this.moreError});
  final List<ClassReport> items;

  /// The last page was full, so older reports may exist.
  final bool hasMore;
  final bool loadingMore;

  /// Why the last "Show older reports" failed, if it did.
  final Object? moreError;

  ReportsPage copyWith({List<ClassReport>? items, bool? hasMore, bool? loadingMore, Object? moreError}) => ReportsPage(
        items: items ?? this.items,
        hasMore: hasMore ?? this.hasMore,
        loadingMore: loadingMore ?? this.loadingMore,
        moreError: moreError,
      );
}

/// R5-8: the Reports lists load in pages of [reportsPageSize] by start
/// time, with "Show older reports". Keyed by (sentOnly, studentId). Like
/// [recentReportsProvider], a parent's Learner view keeps only the focused
/// learner's rows.
class ReportsPager extends AsyncNotifier<ReportsPage> {
  ReportsPager(this.key);
  final (bool sentOnly, String? studentId) key;

  bool get _sentOnly => key.$1;
  String? get _studentId => key.$2;

  Future<List<ClassReport>> _fetch(DateTime? before, [int limit = reportsPageSize]) async {
    final items = await ref
        .read(reportsRepositoryProvider)
        .page(before: before, limit: limit, studentId: _studentId, sentOnly: _sentOnly);
    return items;
  }

  List<ClassReport> _focus(List<ClassReport> items) {
    final learner = ref.read(focusedLearnerProvider);
    return learner == null ? items : items.where((r) => r.studentName == learner).toList();
  }

  /// The oldest start time fetched, the cursor for the next page.
  DateTime? _oldest;

  /// Every row fetched so far, by session, before the learner focus, and
  /// how many of them start at [_oldest]: the next page starts AT
  /// [_oldest] and drops these (QA-R5-09).
  final _fetched = <String>{};
  var _atOldest = 0;

  void _took(List<ClassReport> rows) {
    if (rows.isEmpty) return;
    final last = rows.last.startsAt;
    if (last != _oldest) _atOldest = 0;
    _oldest = last;
    for (final r in rows) {
      if (_fetched.add(r.sessionId) && r.startsAt == last) _atOldest++;
    }
  }

  @override
  Future<ReportsPage> build() async {
    ref.watch(reportsRepositoryProvider);
    ref.watch(focusedLearnerProvider);
    _fetched.clear();
    _oldest = null;
    _atOldest = 0;
    final first = await _fetch(null);
    _took(first);
    return ReportsPage(items: _focus(first), hasMore: first.length >= reportsPageSize);
  }

  /// The next, older page.
  ///
  /// QA-R5-09: the page asks for rows that start at or before the oldest
  /// row loaded (the repository's `before` is "strictly before", so the
  /// cursor is that time plus one microsecond, the database's precision),
  /// one more row for each loaded row at that moment, and drops the rows
  /// already loaded. So a report that starts at the same moment as the last
  /// row of a page is not skipped, and a page still brings up to 30 new
  /// rows. If a page brings nothing new (more classes at one moment than
  /// one ask may hold), the next ask steps strictly before that moment.
  Future<void> loadMore() async {
    final now = state.value;
    if (now == null || !now.hasMore || now.loadingMore || _oldest == null) return;
    state = AsyncData(now.copyWith(loadingMore: true));
    try {
      final oldest = _oldest!;
      final limit = (reportsPageSize + _atOldest).clamp(1, reportsPageMax);
      var more = await _fetch(oldest.add(const Duration(microseconds: 1)), limit);
      var full = more.length >= limit;
      var fresh = more.where((r) => !_fetched.contains(r.sessionId)).toList();
      if (fresh.isEmpty && full) {
        more = await _fetch(oldest);
        full = more.length >= reportsPageSize;
        fresh = more.where((r) => !_fetched.contains(r.sessionId)).toList();
      }
      _took(fresh);
      final seen = {for (final r in now.items) r.sessionId};
      state = AsyncData(ReportsPage(
        items: [...now.items, ..._focus(fresh).where((r) => !seen.contains(r.sessionId))],
        hasMore: full && fresh.isNotEmpty,
      ));
    } catch (e) {
      state = AsyncData(now.copyWith(loadingMore: false, moreError: e));
    }
  }

  /// Back to the first page (pull to refresh).
  Future<void> refresh() async {
    ref.invalidateSelf();
    await future;
  }

  /// One row fetched again in place (a report written or read), keeping
  /// the pages loaded.
  Future<void> reloadOne(String sessionId) async {
    final now = state.value;
    if (now == null) return;
    try {
      final fresh = await ref.read(reportsRepositoryProvider).get(sessionId);
      final current = state.value ?? now;
      state = AsyncData(current.copyWith(
        items: [for (final r in current.items) r.sessionId == sessionId ? fresh : r],
        hasMore: current.hasMore,
        loadingMore: current.loadingMore,
      ));
    } catch (_) {
      // Pull to refresh still reloads it.
    }
  }
}

final reportsPagerProvider =
    AsyncNotifierProvider.autoDispose.family<ReportsPager, ReportsPage, (bool, String?)>(ReportsPager.new);

final reportProvider = FutureProvider.family<ClassReport, String>((ref, id) => ref.watch(reportsRepositoryProvider).get(id));

/// B-137: earlier versions of a daily report that was edited and resent.
final reportHistoryProvider =
    FutureProvider.family<List<ClassReport>, String>((ref, id) => ref.watch(reportsRepositoryProvider).history(id));

final studentProgressProvider = FutureProvider<List<StudentProgress>>((ref) => ref.watch(reportsRepositoryProvider).students());
