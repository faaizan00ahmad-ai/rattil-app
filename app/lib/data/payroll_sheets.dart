import 'package:rattil/core/clock.dart';

import '../core/demo_people.dart';
import '../core/roles.dart';
import 'demo_attendance.dart';
import 'qc_repository.dart' show AttendanceMonth;
import 'reports_repository.dart';

/// What one staff member's pay line counts for a month, from the team's
/// attendance sheet (B-162, the same rule as `staff_month_activity`): every
/// class on the sheet counts unless they were marked absent or excused; a
/// learner no-show is still taken (they were there).
class StaffMonth {
  const StaffMonth({this.classes = 0, this.taken = 0, this.absences = 0, this.makeups = 0, this.excused = 0});

  /// The sheet's number: classes held or due so far, not cancelled.
  final int classes;
  final int taken;
  final int absences;
  final int makeups;
  final int excused;
}

/// The demo's attendance sheets and pay lines, from one set of rows
/// (B-161, B-162, B-242): the office sees every team; a QC sees their own.
class DemoSheets {
  static const teams = {'tm1': 'Team Amina', 'tm2': 'Team Bilal'};

  /// The signed-in demo person works in the office (Coordinator or Admin).
  static bool get office {
    final role = DemoWorld.userId == null ? null : demoPersonById(DemoWorld.userId!)?.role;
    return role == AppRole.admin || role == AppRole.coordinator;
  }

  /// [teamId]'s classes in [month] that have started (every team's if null).
  static List<ClassReport> rows(DateTime month, {String? teamId}) {
    final now = clock.now().toUtc();
    return [
      for (final r in DemoReportsRepository.everyoneInMonth(month))
        if (r.startsAt.isBefore(now) && (teamId == null || DemoAttendanceMonths.teamOfLearner(r.studentName) == teamId)) r,
    ];
  }

  /// One team's sheet for [month], as the QC's Attendance screen counts it.
  static AttendanceMonth sheet(String teamId, DateTime month) {
    final list = rows(month, teamId: teamId);
    return AttendanceMonth(
      teamId: teamId,
      teamName: teams[teamId] ?? teamId,
      classes: list.length,
      unmarked: list.where((r) => r.studentMark == null).length,
      submittedAt: DemoAttendanceMonths.submittedAt(DateTime.utc(month.year, month.month), teamId: teamId),
    );
  }

  /// Every team with classes in [month] (the office), or the signed-in
  /// person's team.
  static List<AttendanceMonth> sheets(DateTime month) => office
      ? [for (final id in teams.keys) sheet(id, month)].where((s) => s.classes > 0).toList()
      : [sheet(DemoAttendanceMonths.myTeamId, month)];

  /// The Teacher's ([teacher]) or the QC's count on [teamId]'s sheet. The
  /// demo records no QC marks, so the QC was at every class.
  static StaffMonth activity(String teamId, DateTime month, {required bool teacher}) {
    final list = rows(month, teamId: teamId);
    String? mark(ClassReport r) => teacher ? r.teacherMark : null;
    final absent = list.where((r) => mark(r) == 'absent').length;
    final excused = list.where((r) => mark(r) == 'excused').length;
    return StaffMonth(
      classes: list.length,
      taken: list.length - absent - excused,
      absences: absent,
      excused: excused,
    );
  }
}
