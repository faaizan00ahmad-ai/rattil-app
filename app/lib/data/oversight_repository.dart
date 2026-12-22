import 'package:rattil/core/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/session.dart';
import 'class_item.dart';
import 'class_link_repository.dart';
import 'demo_attendance.dart';
import 'reports_repository.dart';
import 'sample_data.dart';
import 'teacher_repository.dart';
import 'video_repository.dart';

/// How the office sees a class right now.
enum MonitorStage { upcoming, lateStart, live, notStarted, reportDue, reportOverdue, done, cancelled }

const monitorStageLabels = {
  MonitorStage.upcoming: 'Upcoming',
  MonitorStage.lateStart: 'Late start',
  MonitorStage.live: 'Live',
  MonitorStage.notStarted: 'Not started',
  MonitorStage.reportDue: 'Report due',
  MonitorStage.reportOverdue: 'Report overdue',
  MonitorStage.done: 'Done',
  MonitorStage.cancelled: 'Cancelled',
};

/// One class as the Admin or Coordinator sees it in the class monitor.
class MonitorClass {
  const MonitorClass({
    required this.sessionId,
    required this.startsAt,
    required this.endsAt,
    required this.status,
    required this.studentName,
    required this.course,
    required this.teamId,
    required this.teamName,
    this.isAssessment = false,
    this.studentId = '',
    this.teacherName,
    this.qcId,
    this.qcName,
    this.meetUrl,
    this.meetUrlSetAt,
    this.studentMark,
    this.teacherMark,
    this.reportSentAt,
    this.assessmentSentAt,
    this.teacherAcceptedAt,
    this.teacherCheckinAt,
    this.studentCheckinAt,
    this.provider,
    bool? started,
    this.startedAt,
  }) : _started = started; // ignore: prefer_initializing_formals

  final String sessionId;
  final DateTime startsAt;
  final DateTime endsAt;
  final String status;
  final bool isAssessment;
  final String studentId;
  final String studentName;
  final String course;
  final String teamId;
  final String teamName;
  final String? teacherName;
  final String? qcId;
  final String? qcName;
  final String? meetUrl;
  final DateTime? meetUrlSetAt;
  final String? studentMark;
  final String? teacherMark;
  final DateTime? reportSentAt;
  final DateTime? assessmentSentAt;

  /// The teacher tapped Accept for this class.
  final DateTime? teacherAcceptedAt;

  /// When the teacher and the learner first tapped Join class.
  final DateTime? teacherCheckinAt;
  final DateTime? studentCheckinAt;

  /// google_meet or livekit: how the class runs (null from an old server).
  final String? provider;

  /// The server's answer: a Meet class has its link, an in-app class was
  /// started in the app. Null (an old server): "has a Meet link".
  final bool? _started;

  /// When the QC started it (the Meet link was set, or the in-app start).
  final DateTime? startedAt;

  bool get started => _started ?? meetUrl != null;
  bool get inApp => provider == 'livekit';
  bool get attendanceMarked => studentMark != null;
  DateTime? get resultSentAt => isAssessment ? assessmentSentAt : reportSentAt;

  /// Minutes after the start that the QC started the class.
  int? get startDelayMinutes => (startedAt ?? meetUrlSetAt)?.difference(startsAt).inMinutes;

  ClassItem toItem() => ClassItem(
        id: sessionId,
        studentId: studentId,
        studentName: studentName,
        course: course,
        startsAt: startsAt,
        endsAt: endsAt,
        status: isAssessment ? 'assessment' : status,
      );

  MonitorStage stage(DateTime now, {int lateMinutes = 5, int reportHours = 12}) {
    if (status == 'cancelled') return MonitorStage.cancelled;
    if (resultSentAt != null) return MonitorStage.done;
    if (now.isBefore(startsAt)) return MonitorStage.upcoming;
    if (now.isBefore(endsAt)) {
      if (started) return MonitorStage.live;
      return now.difference(startsAt).inMinutes >= lateMinutes ? MonitorStage.lateStart : MonitorStage.upcoming;
    }
    if (!started && !attendanceMarked) return MonitorStage.notStarted;
    return now.difference(endsAt).inHours >= reportHours ? MonitorStage.reportOverdue : MonitorStage.reportDue;
  }
}

/// True when the office should look at it.
bool needsAttention(MonitorStage s) =>
    s == MonitorStage.lateStart || s == MonitorStage.notStarted || s == MonitorStage.reportOverdue;

/// A QC's work over a period, for the office.
class QcScore {
  const QcScore({
    required this.teamId,
    required this.teamName,
    this.qcId,
    this.qcName,
    this.classes = 0,
    this.startedOnTime = 0,
    this.startedLate = 0,
    this.notStarted = 0,
    this.attendanceMarked = 0,
    this.reportsSent = 0,
    this.reportsOnTime = 0,
    this.reportsOverdue = 0,
    this.assessmentsPending = 0,
    this.learners = 0,
    this.weeklySent = 0,
    this.complaintsOpen = 0,
    this.complaintsOverdue = 0,
    this.sheetSubmittedAt,
  });

  final String teamId;
  final String teamName;
  final String? qcId;
  final String? qcName;
  final int classes;
  final int startedOnTime;
  final int startedLate;
  final int notStarted;
  final int attendanceMarked;
  final int reportsSent;
  final int reportsOnTime;
  final int reportsOverdue;
  final int assessmentsPending;
  final int learners;
  final int weeklySent;
  final int complaintsOpen;
  final int complaintsOverdue;
  final DateTime? sheetSubmittedAt;

  static int? _pct(int part, int whole) => whole == 0 ? null : (part * 100 / whole).round();

  int? get onTimePct => _pct(startedOnTime, startedOnTime + startedLate + notStarted);
  int? get attendancePct => _pct(attendanceMarked, classes);
  int? get reportsPct => _pct(reportsSent, classes);

  /// 0 to 100 from start times, attendance and reports; null with no classes.
  int? get score {
    if (classes == 0) return null;
    final parts = [onTimePct ?? 100, attendancePct ?? 100, reportsPct ?? 100];
    final base = parts.reduce((a, b) => a + b) / parts.length;
    return (base - complaintsOverdue * 5).clamp(0, 100).round();
  }

  int get issues => startedLate + notStarted + reportsOverdue + assessmentsPending + complaintsOverdue;
}

abstract class OversightRepository {
  Future<List<MonitorClass>> classes(DateTime from, DateTime to);
  Future<List<QcScore>> scorecard(DateTime from, DateTime to);
  Future<void> nudge(String teamId, String message);
}

String _date(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

DateTime? _ts(Object? v) => v == null ? null : DateTime.parse(v as String).toUtc();

class SupabaseOversightRepository implements OversightRepository {
  SupabaseClient get _db => Supabase.instance.client;

  @override
  Future<List<MonitorClass>> classes(DateTime from, DateTime to) async {
    final rows = await _db.rpc('class_monitor', params: {
      'p_from': from.toUtc().toIso8601String(),
      'p_to': to.toUtc().toIso8601String(),
    }) as List;
    return [
      for (final r in rows.cast<Map<String, dynamic>>())
        MonitorClass(
          sessionId: r['session_id'] as String,
          startsAt: _ts(r['starts_at'])!,
          endsAt: _ts(r['ends_at'])!,
          status: r['status'] as String,
          isAssessment: r['is_assessment'] == true,
          studentId: r['student_id'] as String? ?? '',
          studentName: r['student_name'] as String? ?? '',
          course: r['course'] as String? ?? '',
          teamId: r['team_id'] as String? ?? '',
          teamName: r['team_name'] as String? ?? '',
          teacherName: r['teacher_name'] as String?,
          qcId: r['qc_id'] as String?,
          qcName: r['qc_name'] as String?,
          meetUrl: r['meet_url'] as String?,
          meetUrlSetAt: _ts(r['meet_url_set_at']),
          studentMark: r['student_mark'] as String?,
          teacherMark: r['teacher_mark'] as String?,
          reportSentAt: _ts(r['report_sent_at']),
          assessmentSentAt: _ts(r['assessment_sent_at']),
          teacherAcceptedAt: _ts(r['teacher_accepted_at']),
          teacherCheckinAt: _ts(r['teacher_checkin_at']),
          studentCheckinAt: _ts(r['student_checkin_at']),
          provider: r['provider'] as String?,
          started: r['started'] as bool?,
          startedAt: _ts(r['started_at']),
        ),
    ];
  }

  @override
  Future<List<QcScore>> scorecard(DateTime from, DateTime to) async {
    final rows = await _db.rpc('qc_scorecard', params: {'p_from': _date(from), 'p_to': _date(to)}) as List;
    int n(Object? v) => (v as num? ?? 0).toInt();
    return [
      for (final r in rows.cast<Map<String, dynamic>>())
        QcScore(
          teamId: r['team_id'] as String,
          teamName: r['team_name'] as String? ?? '',
          qcId: r['qc_id'] as String?,
          qcName: r['qc_name'] as String?,
          classes: n(r['classes']),
          startedOnTime: n(r['started_on_time']),
          startedLate: n(r['started_late']),
          notStarted: n(r['not_started']),
          attendanceMarked: n(r['attendance_marked']),
          reportsSent: n(r['reports_sent']),
          reportsOnTime: n(r['reports_on_time']),
          reportsOverdue: n(r['reports_overdue']),
          assessmentsPending: n(r['assessments_pending']),
          learners: n(r['learners']),
          weeklySent: n(r['weekly_sent']),
          complaintsOpen: n(r['complaints_open']),
          complaintsOverdue: n(r['complaints_overdue']),
          sheetSubmittedAt: _ts(r['sheet_submitted_at']),
        ),
    ];
  }

  @override
  Future<void> nudge(String teamId, String message) =>
      _db.rpc('nudge_qc', params: {'p_team_id': teamId, 'p_message': message});
}

/// Demo mode: Team Amina (Ustadha Amina, QC Sana) is the team the demo QC
/// works in, so what you do as the QC shows here. Team Bilal (Ustadh Bilal,
/// QC Usman) teaches Ibrahim of the Rahman family.
class DemoOversightRepository implements OversightRepository {
  static final nudges = <(String, String)>[];
  static void resetForTests() => nudges.clear();

  /// Ibrahim's class today, 12 minutes in without a Meet link (a late
  /// start), so the monitor has something to show.
  static List<MonitorClass> _otherClasses(DateTime now) {
    final start = DateTime.utc(now.year, now.month, now.day, now.hour, now.minute).subtract(const Duration(minutes: 12));
    return [
      MonitorClass(
        sessionId: 'tm2-Ibrahim',
        startsAt: start,
        endsAt: start.add(const Duration(minutes: 30)),
        status: 'scheduled',
        studentId: 'demo-Ibrahim',
        studentName: 'Ibrahim',
        course: 'Nazra',
        teamId: 'tm2',
        teamName: 'Team Bilal',
        teacherName: 'Ustadh Bilal',
        qcId: 'demo-qc-Usman',
        qcName: 'Usman',
        teacherAcceptedAt: start.subtract(const Duration(hours: 2)),
      ),
    ];
  }

  /// Team Amina's classes from the demo timetable and the demo QC's work.
  static List<MonitorClass> _aminaClasses() {
    final reports = {for (final r in DemoReportsRepository.all()) r.sessionId: r};
    MonitorClass from(ClassItem c) {
      final r = reports[c.id];
      final link = DemoClassLinkRepository.linkFor(c.id);
      final past = c.id.startsWith('past-');
      // How the QC started it, as the server's class_monitor tells it.
      final provider = DemoVideoStore.options.effective(DemoClassLinkRepository.providerFor(c.id));
      final inAppAt = DemoClassLinkRepository.inAppStartedAt(c.id);
      final meetStarted = link != null || (past && r?.studentMark != null);
      return MonitorClass(
        sessionId: c.id,
        startsAt: c.startsAt,
        endsAt: c.endsAt,
        status: c.status == 'assessment' ? 'scheduled' : c.status,
        isAssessment: c.status == 'assessment',
        studentId: c.studentId,
        studentName: c.studentName,
        course: c.course,
        teamId: 'tm1',
        teamName: 'Team Amina',
        teacherName: 'Ustadha Amina',
        qcId: 'demo-qc',
        qcName: 'Sana',
        meetUrl: link ?? (past && r?.studentMark != null ? 'https://meet.google.com/abc-defg-hij' : null),
        meetUrlSetAt: link != null ? c.startsAt : (past && r?.studentMark != null ? c.startsAt.add(const Duration(minutes: 1)) : null),
        studentMark: r?.studentMark,
        teacherMark: r?.teacherMark,
        reportSentAt: c.status == 'assessment' ? null : r?.sentAt,
        assessmentSentAt: c.status == 'assessment' ? r?.sentAt : null,
        teacherAcceptedAt: DemoClassCheckInRepository.acceptedFor(c.id) ?? (past ? c.startsAt.subtract(const Duration(hours: 3)) : null),
        teacherCheckinAt: DemoClassCheckInRepository.joinedFor(c.id, 'teacher') ??
            (r?.teacherMark == null || !past ? null : c.startsAt.add(const Duration(minutes: 1))),
        studentCheckinAt: DemoClassCheckInRepository.joinedFor(c.id, 'learner') ??
            DemoClassCheckInRepository.joinedFor(c.id, 'parent') ??
            (past ? r?.joinedAt : null),
        provider: provider,
        started: provider == inAppVideo ? inAppAt != null : meetStarted,
        startedAt: provider == inAppVideo && inAppAt != null
            ? inAppAt
            : (link != null ? c.startsAt : (past && r?.studentMark != null ? c.startsAt.add(const Duration(minutes: 1)) : null)),
      );
    }

    return [for (final c in [...SampleData.recentClasses(), ...SampleData.todayClasses()]) from(c)];
  }

  @override
  Future<List<MonitorClass>> classes(DateTime from, DateTime to) async {
    final all = [..._aminaClasses(), ..._otherClasses(clock.now().toUtc())];
    return all.where((c) => !c.startsAt.isBefore(from.toUtc()) && c.startsAt.isBefore(to.toUtc())).toList()
      ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
  }

  @override
  Future<List<QcScore>> scorecard(DateTime from, DateTime to) async {
    final start = DateTime.utc(from.year, from.month, from.day);
    final end = DateTime.utc(to.year, to.month, to.day + 1);
    final now = clock.now().toUtc();
    final amina = _aminaClasses()
        .where((c) => !c.startsAt.isBefore(start) && c.startsAt.isBefore(end) && c.startsAt.isBefore(now))
        .toList();
    var onTime = 0, late = 0, notStarted = 0, overdue = 0, onTimeReports = 0;
    for (final c in amina) {
      final delay = c.startDelayMinutes;
      if (delay == null) {
        if (!c.endsAt.isAfter(now)) notStarted++;
      } else if (delay <= 5) {
        onTime++;
      } else {
        late++;
      }
      final sent = c.resultSentAt;
      if (sent != null && sent.difference(c.endsAt).inHours < 12) onTimeReports++;
      if (sent == null && now.difference(c.endsAt).inHours >= 12) overdue++;
    }
    // A school week has 5 days: the other teams scale with the period.
    final days = end.difference(start).inDays.clamp(1, 31);
    final weekdays = (days * 5 / 7).ceil();
    final month = DateTime.utc(from.year, from.month);
    return [
      QcScore(
        teamId: 'tm1',
        teamName: 'Team Amina',
        qcId: 'demo-qc',
        qcName: 'Sana',
        classes: amina.length,
        startedOnTime: onTime,
        startedLate: late,
        notStarted: notStarted,
        attendanceMarked: amina.where((c) => c.attendanceMarked).length,
        reportsSent: amina.where((c) => c.resultSentAt != null).length,
        reportsOnTime: onTimeReports,
        reportsOverdue: overdue,
        assessmentsPending: amina.where((c) => c.isAssessment && c.assessmentSentAt == null && !c.endsAt.isAfter(now)).length,
        learners: 3,
        weeklySent: 0,
        complaintsOpen: 1,
        sheetSubmittedAt: DemoAttendanceMonths.submittedAt(month),
      ),
      QcScore(
        teamId: 'tm2',
        teamName: 'Team Bilal',
        qcId: 'demo-qc-Usman',
        qcName: 'Usman',
        classes: weekdays,
        startedOnTime: weekdays - 1,
        startedLate: 1,
        attendanceMarked: weekdays,
        reportsSent: weekdays - 1,
        reportsOnTime: weekdays - 1,
        reportsOverdue: 1,
        learners: 1,
        weeklySent: 1,
        complaintsOpen: 1,
        complaintsOverdue: 1,
      ),
    ];
  }

  @override
  Future<void> nudge(String teamId, String message) async {
    if (message.trim().isEmpty) throw StateError('Write what the QC should do');
    nudges.add((teamId, message.trim()));
  }
}

final oversightRepositoryProvider = Provider<OversightRepository>((ref) {
  final user = ref.watch(sessionProvider);
  return (user?.demo ?? true) ? DemoOversightRepository() : SupabaseOversightRepository();
});

/// Every class of one day (local midnight to midnight).
final monitorProvider = FutureProvider.family<List<MonitorClass>, DateTime>((ref, day) {
  final from = DateTime(day.year, day.month, day.day);
  return ref.watch(oversightRepositoryProvider).classes(from, from.add(const Duration(days: 1)));
});

/// QC scorecards for a period, inclusive dates.
final scorecardProvider = FutureProvider.family<List<QcScore>, (DateTime, DateTime)>(
    (ref, p) => ref.watch(oversightRepositoryProvider).scorecard(p.$1, p.$2));

/// One team's classes over a period, for the scorecard drill-down.
final teamClassesProvider = FutureProvider.family<List<MonitorClass>, (String, DateTime, DateTime)>((ref, p) async {
  final all = await ref.watch(oversightRepositoryProvider).classes(p.$2, p.$3.add(const Duration(days: 1)));
  return all.where((c) => c.teamId == p.$1).toList()..sort((a, b) => b.startsAt.compareTo(a.startsAt));
});
