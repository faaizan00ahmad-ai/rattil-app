import 'package:rattil/core/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/demo_people.dart';
import '../core/session.dart';
import '../core/formats.dart';
import 'class_flow_repository.dart' show lateStartMinutesProvider;
import 'class_item.dart';
import 'classes_repository.dart' show DemoAcademyCredit, DemoClassChanges;
import 'class_link_repository.dart';
import 'demo_attendance.dart';
import 'notifications_repository.dart';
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

  /// Fewer classes than this so far: no score yet ("–"), so day 2 of a week
  /// is not a disaster (B-163).
  static const minClassesForScore = 5;

  /// 0 to 100 from start times, attendance and reports; null under
  /// [minClassesForScore] classes.
  int? get score {
    if (classes < minClassesForScore) return null;
    final parts = [onTimePct ?? 100, attendancePct ?? 100, reportsPct ?? 100];
    final base = parts.reduce((a, b) => a + b) / parts.length;
    return (base - complaintsOverdue * 5).clamp(0, 100).round();
  }

  int get issues => startedLate + notStarted + reportsOverdue + assessmentsPending + complaintsOverdue;

  /// The same team's figures with the class counts worked out from [list]:
  /// the card, the detail rows and the class list come from one query.
  QcScore withClasses(List<MonitorClass> list, DateTime now, {int lateMinutes = 5, int reportHours = 12}) {
    final c = countClasses(list, now, lateMinutes: lateMinutes, reportHours: reportHours);
    return QcScore(
      teamId: teamId, teamName: teamName, qcId: qcId, qcName: qcName,
      classes: c.counted.length,
      startedOnTime: c.onTime,
      startedLate: c.late,
      notStarted: c.notStarted,
      attendanceMarked: c.counted.where((x) => x.attendanceMarked).length,
      reportsSent: c.counted.where((x) => !x.isAssessment && x.reportSentAt != null).length,
      reportsOnTime: c.reportsOnTime,
      reportsOverdue: c.reportsOverdue,
      assessmentsPending: c.assessmentsPending,
      learners: learners, weeklySent: weeklySent, complaintsOpen: complaintsOpen, complaintsOverdue: complaintsOverdue,
      sheetSubmittedAt: sheetSubmittedAt,
    );
  }
}

/// B-163: a QC's class figures, the same rules as `qc_scorecard`. Only
/// classes whose start has passed count. Late start: started more than
/// [lateMinutes] after the start, or still not started past them while the
/// class runs (the monitor's "Late start"). Not started: ended and never
/// started. A class in its first minutes, not started yet, is in neither.
({List<MonitorClass> counted, int onTime, int late, int notStarted, int reportsOnTime, int reportsOverdue, int assessmentsPending})
    countClasses(List<MonitorClass> list, DateTime now, {int lateMinutes = 5, int reportHours = 12}) {
  final t = now.toUtc();
  final counted = [for (final c in list) if (c.status != 'cancelled' && c.startsAt.isBefore(t)) c];
  var onTime = 0, late = 0, notStarted = 0, reportsOnTime = 0, overdue = 0, pending = 0;
  final due = Duration(hours: reportHours);
  for (final c in counted) {
    final delay = c.startDelayMinutes;
    if (c.started) {
      if ((delay ?? 0) > lateMinutes) {
        late++;
      } else {
        onTime++;
      }
    } else if (!c.endsAt.isAfter(t)) {
      notStarted++;
    } else if (t.difference(c.startsAt).inMinutes >= lateMinutes) {
      late++;
    }
    if (!c.isAssessment && c.reportSentAt != null && !c.reportSentAt!.isAfter(c.endsAt.add(due))) reportsOnTime++;
    if (!c.isAssessment && c.reportSentAt == null && c.endsAt.add(due).isBefore(t)) overdue++;
    if (c.isAssessment && c.assessmentSentAt == null && c.endsAt.isBefore(t)) pending++;
  }
  return (
    counted: counted,
    onTime: onTime,
    late: late,
    notStarted: notStarted,
    reportsOnTime: reportsOnTime,
    reportsOverdue: overdue,
    assessmentsPending: pending,
  );
}

abstract class OversightRepository {
  Future<List<MonitorClass>> classes(DateTime from, DateTime to);

  /// Each team's figures from [from] to [to] (local dates, inclusive). The
  /// class counts come from [classes] for the same days (B-163).
  Future<List<QcScore>> scorecard(DateTime from, DateTime to, {int lateMinutes = 5, int reportHours = 12});

  /// Reminds the team's QC; [sessionId] names the class it is about (B-159).
  Future<void> nudge(String teamId, String message, {String? sessionId});

  /// The last reminder for each class starting in [from, to) (B-159).
  Future<Map<String, ClassNudge>> classNudges(DateTime from, DateTime to);

  /// B-037: the office cancels a class that has not ended, for the academy.
  /// The family gets a free makeup (booked within 7 days) and a message
  /// saying sorry; the Teacher and QC are told.
  Future<void> cancelByAcademy(String sessionId, String reason);
}

/// B-037: a class the office can still cancel for the academy: it has
/// started and not ended, and the QC has not started it or the Teacher has
/// not joined.
bool canCancelByAcademy(MonitorClass c, DateTime now) =>
    !c.isAssessment &&
    (c.status == 'scheduled' || c.status == 'live') &&
    !now.isBefore(c.startsAt) &&
    now.isBefore(c.endsAt) &&
    (!c.started || c.teacherCheckinAt == null);

/// The office reminded a class's QC: when, and who (B-159).
class ClassNudge {
  const ClassNudge({required this.sentAt, required this.by});
  final DateTime sentAt;
  final String by;

  /// Nobody reminds the same QC again for 10 minutes.
  static const quiet = Duration(minutes: 10);
  bool recent(DateTime now) => now.difference(sentAt) < quiet;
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
  Future<List<QcScore>> scorecard(DateTime from, DateTime to, {int lateMinutes = 5, int reportHours = 12}) async {
    final rows = await _db.rpc('qc_scorecard', params: {'p_from': _date(from), 'p_to': _date(to)}) as List;
    final list = await classes(DateTime(from.year, from.month, from.day), DateTime(to.year, to.month, to.day + 1));
    final now = clock.now().toUtc();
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
        ).withClasses([for (final c in list) if (c.teamId == r['team_id']) c], now,
            lateMinutes: lateMinutes, reportHours: reportHours),
    ];
  }

  @override
  Future<void> nudge(String teamId, String message, {String? sessionId}) =>
      _db.rpc('nudge_qc', params: {'p_team_id': teamId, 'p_message': message, 'p_session_id': sessionId});

  @override
  Future<Map<String, ClassNudge>> classNudges(DateTime from, DateTime to) async {
    final rows = await _db.rpc('class_nudges',
        params: {'p_from': from.toUtc().toIso8601String(), 'p_to': to.toUtc().toIso8601String()}) as List;
    return {
      for (final r in rows.cast<Map<String, dynamic>>())
        r['session_id'] as String: ClassNudge(sentAt: _ts(r['sent_at'])!, by: r['sent_by_name'] as String? ?? 'the office'),
    };
  }

  @override
  Future<void> cancelByAcademy(String sessionId, String reason) =>
      _db.rpc('cancel_by_academy', params: {'p_session_id': sessionId, 'p_reason': reason});
}

/// Demo mode: both teams' classes from the demo timetable and the QCs'
/// work (B-163). Team Amina (Ustadha Amina, QC Sana) teaches the Khan
/// children; Team Bilal (Ustadh Bilal, QC Usman) teaches Ibrahim Rahman.
/// Today's classes are the ones the families, Teachers and QCs see.
class DemoOversightRepository implements OversightRepository {
  static final nudges = <(String, String)>[];

  /// B-159: the last reminder per class, shared by every office screen.
  static final classNudgeLog = <String, ClassNudge>{};
  static void resetForTests() {
    nudges.clear();
    classNudgeLog.clear();
  }

  static const _teams = {
    'tm1': (name: 'Team Amina', teacher: 'Ustadha Amina', qcId: 'demo-qc', qc: 'Sana', learners: 3),
    'tm2': (name: 'Team Bilal', teacher: 'Ustadh Bilal', qcId: 'demo-qc-Usman', qc: 'Usman', learners: 1),
  };

  /// Every team's classes from the demo timetable and the QCs' work.
  static List<MonitorClass> _allClasses() {
    final reports = DemoReportsRepository.everyoneById();
    MonitorClass from(ClassItem c) {
      final r = reports[c.id];
      final team = _teams[DemoAttendanceMonths.teamOfLearner(c.studentName)]!;
      final link = DemoClassLinkRepository.linkFor(c.id);
      final past = c.id.startsWith('past-');
      // How the QC started it, as the server's class_monitor tells it.
      final provider = DemoVideoStore.options.effective(DemoClassLinkRepository.providerFor(c.id));
      final inAppAt = DemoClassLinkRepository.inAppStartedAt(c.id);
      // Every past class ran (on Meet); the last two days' marks and reports
      // are the QCs' unfinished work, not classes that never started.
      final meetStarted = link != null || past;
      return MonitorClass(
        sessionId: c.id,
        startsAt: c.startsAt,
        endsAt: c.endsAt,
        // B-037: a class cancelled by the academy is cancelled here.
        status: DemoClassChanges.cancelled[c.id] == 'academy'
            ? 'cancelled'
            : (c.status == 'assessment' ? 'scheduled' : c.status),
        isAssessment: c.status == 'assessment',
        studentId: c.studentId,
        studentName: c.studentName,
        course: c.course,
        teamId: DemoAttendanceMonths.teamOfLearner(c.studentName),
        teamName: team.name,
        teacherName: team.teacher,
        qcId: team.qcId,
        qcName: team.qc,
        meetUrl: link ?? (past ? 'https://meet.google.com/abc-defg-hij' : null),
        meetUrlSetAt: link != null ? c.startsAt : (past ? c.startsAt.add(const Duration(minutes: 1)) : null),
        studentMark: r?.studentMark,
        teacherMark: r?.teacherMark,
        reportSentAt: c.status == 'assessment' ? null : r?.sentAt,
        assessmentSentAt: c.status == 'assessment' ? r?.sentAt : null,
        teacherAcceptedAt: DemoClassCheckInRepository.acceptedFor(c.id) ?? (past ? c.startsAt.subtract(const Duration(hours: 3)) : null),
        teacherCheckinAt: DemoClassCheckInRepository.joinedFor(c.id, 'teacher') ??
            (r?.teacherMark == null || r?.teacherMark == 'absent' || !past ? null : c.startsAt.add(const Duration(minutes: 1))),
        studentCheckinAt: DemoClassCheckInRepository.joinedFor(c.id, 'learner') ??
            DemoClassCheckInRepository.joinedFor(c.id, 'parent') ??
            (past ? r?.joinedAt : null),
        provider: provider,
        started: provider == inAppVideo ? inAppAt != null : meetStarted,
        startedAt: provider == inAppVideo && inAppAt != null
            ? inAppAt
            : (link != null ? c.startsAt : (past ? c.startsAt.add(const Duration(minutes: 1)) : null)),
      );
    }

    return [
      for (final c in [...SampleData.recentClasses(everyone: true), ...SampleData.todayClasses(everyone: true)]) from(c),
    ];
  }

  @override
  Future<List<MonitorClass>> classes(DateTime from, DateTime to) async {
    return _allClasses().where((c) => !c.startsAt.isBefore(from.toUtc()) && c.startsAt.isBefore(to.toUtc())).toList()
      ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
  }

  @override
  Future<List<QcScore>> scorecard(DateTime from, DateTime to, {int lateMinutes = 5, int reportHours = 12}) async {
    final list = await classes(DateTime(from.year, from.month, from.day), DateTime(to.year, to.month, to.day + 1));
    final now = clock.now().toUtc();
    final month = DateTime.utc(from.year, from.month);
    return [
      for (final e in _teams.entries)
        QcScore(
          teamId: e.key,
          teamName: e.value.name,
          qcId: e.value.qcId,
          qcName: e.value.qc,
          learners: e.value.learners,
          weeklySent: e.key == 'tm2' ? 1 : 0,
          complaintsOpen: 1,
          complaintsOverdue: e.key == 'tm2' ? 1 : 0,
          sheetSubmittedAt: DemoAttendanceMonths.submittedAt(month, teamId: e.key),
        ).withClasses([for (final c in list) if (c.teamId == e.key) c], now, lateMinutes: lateMinutes, reportHours: reportHours),
    ];
  }

  @override
  Future<void> nudge(String teamId, String message, {String? sessionId}) async {
    if (message.trim().isEmpty) throw StateError('Write what the QC should do');
    nudges.add((teamId, message.trim()));
    if (sessionId != null) {
      classNudgeLog[sessionId] = ClassNudge(sentAt: clock.now().toUtc(), by: demoPeople.where((p) => p.id == DemoWorld.userId).firstOrNull?.name ?? 'the office');
    }
  }

  @override
  Future<Map<String, ClassNudge>> classNudges(DateTime from, DateTime to) async => Map.of(classNudgeLog);

  /// As cancel_by_academy: the class is cancelled with outcome 'academy',
  /// the family has one free makeup for 7 days, the family and team are told.
  @override
  Future<void> cancelByAcademy(String sessionId, String reason) async {
    final now = clock.now().toUtc();
    final c = _allClasses().where((c) => c.sessionId == sessionId).firstOrNull;
    if (c == null || c.status == 'cancelled' || !now.isBefore(c.endsAt)) {
      throw StateError('Only a class that has not ended can be cancelled.');
    }
    DemoClassChanges.cancelled[sessionId] = 'academy';
    if (!DemoClassChanges.academyCredits.any((k) => k.sessionId == sessionId)) {
      DemoClassChanges.academyCredits.add(DemoAcademyCredit(
          id: 'demo-academy-$sessionId', sessionId: sessionId, studentName: c.studentName,
          expiresAt: now.add(const Duration(days: 7))));
    }
    final when = dateTime(c.startsAt.toLocal());
    final family = SampleData.isBilalLearner(c.studentName) ? 'demo-parent-rahman' : 'demo-parent';
    DemoNotificationsRepository.addFor(family,
        kind: 'academy_makeup',
        title: 'Class cancelled by the academy',
        body: '${c.studentName}\'s class on $when is cancelled by the academy. We\'re sorry. '
            'A coordinator will book a free makeup class within 7 days.');
    final bilal = c.teamId == 'tm2';
    for (final id in [bilal ? 'demo-teacher-bilal' : 'demo-teacher', bilal ? 'demo-qc-usman' : 'demo-qc']) {
      DemoNotificationsRepository.addFor(id,
          kind: 'class_cancelled',
          title: 'Class cancelled by the academy',
          body: '${c.studentName}\'s class on $when is cancelled by the academy.');
    }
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
final scorecardProvider = FutureProvider.family<List<QcScore>, (DateTime, DateTime)>((ref, p) =>
    ref.watch(oversightRepositoryProvider).scorecard(p.$1, p.$2, lateMinutes: ref.watch(lateStartMinutesProvider)));

/// One team's classes over a period, for the scorecard drill-down: the
/// classes the card counts (started by now), newest first (B-163).
final teamClassesProvider = FutureProvider.family<List<MonitorClass>, (String, DateTime, DateTime)>((ref, p) async {
  final from = DateTime(p.$2.year, p.$2.month, p.$2.day);
  final all = await ref.watch(oversightRepositoryProvider).classes(from, DateTime(p.$3.year, p.$3.month, p.$3.day + 1));
  final now = clock.now().toUtc();
  return all.where((c) => c.teamId == p.$1 && c.status != 'cancelled' && c.startsAt.isBefore(now)).toList()
    ..sort((a, b) => b.startsAt.compareTo(a.startsAt));
});

/// B-159: the office's last reminder for each class of one day.
final classNudgesProvider = FutureProvider.family<Map<String, ClassNudge>, DateTime>((ref, day) {
  final from = DateTime(day.year, day.month, day.day);
  return ref.watch(oversightRepositoryProvider).classNudges(from, from.add(const Duration(days: 1)));
});
