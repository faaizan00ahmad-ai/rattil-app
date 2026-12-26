import 'scholars_repository.dart';
import 'package:rattil/core/clock.dart';
import 'payroll_sheets.dart';
import '../core/demo_people.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/domain.dart' show absentAfterMinutes, lateAfterMinutes, LearnerCategory;
import '../core/session.dart';
import 'billing_repository.dart';
import 'catalog.dart';
import 'complaints_repository.dart' show DemoComplaintsRepository;
import 'oversight_repository.dart' show DemoOversightRepository;

/// A staff member's sign-in (B-120): Invited until they first sign in,
/// then Active; Ended once their employment ends.
/// B-111: what each number may be. The same ranges as private.setting_range
/// in the database (migration 20261264000100), which refuses anything else.
const settingRanges = <String, (int, int)>{
  'cancel_notice_hours': (0, 72),
  'grace_days': (0, 30),
  'late_after_minutes': (1, 60),
  'absent_after_minutes': (1, 120),
  'makeup_credits_per_month': (0, 10),
  'time_changes_per_month': (0, 10),
  'sibling_discount_pct': (0, 100),
  'reminder_minutes_before': (0, 240),
  'recording_retention_days': (1, 365),
  'max_learners_per_team_shift': (1, 50),
  'payroll_classes_per_month': (1, 1000),
  'max_learners_per_family': (1, 20),
  'complaint_ack_hours': (1, 168),
  'complaint_resolve_hours': (1, 336),
  'complaint_reopen_days': (0, 90),
  'report_due_hours': (1, 72),
  'late_start_minutes': (1, 60),
  'team_hold_hours': (1, 168),
  'team_wait_days': (1, 60),
};

class StaffAccount {
  const StaffAccount({required this.userId, required this.state, this.email, this.invitedAt, this.lastSignInAt});
  final String userId;

  /// 'invited', 'active' or 'ended'.
  final String state;
  final String? email;
  final DateTime? invitedAt;
  final DateTime? lastSignInAt;

  String get stateLabel => switch (state) { 'invited' => 'Invited', 'ended' => 'Ended', _ => 'Active' };

  factory StaffAccount.fromJson(Map<String, dynamic> j) => StaffAccount(
        userId: j['user_id'] as String,
        state: j['state'] as String? ?? 'active',
        email: j['email'] as String?,
        invitedAt: j['invited_at'] == null ? null : DateTime.parse(j['invited_at'] as String),
        lastSignInAt: j['last_sign_in_at'] == null ? null : DateTime.parse(j['last_sign_in_at'] as String),
      );
}

class StaffMember {
  const StaffMember({
    required this.id,
    required this.name,
    required this.role,
    required this.gender,
    this.teamName,
    this.payType,
    this.payRateCents,
    this.classesPerMonth,
    this.absenceDeductionCents,
  });
  final String id;
  final String name;
  final String role;
  final String gender;
  final String? teamName;
  final String? payType;
  final int? payRateCents;

  /// Monthly pay: an absence not made up deducts salary / this (null = academy default).
  final int? classesPerMonth;

  /// Monthly pay: fixed deduction per absence; overrides [classesPerMonth].
  final int? absenceDeductionCents;

  bool get isPaidStaff => role == 'teacher' || role == 'qc';

  StaffMember withPay(StaffPay p) => StaffMember(
        id: id,
        name: name,
        role: role,
        gender: gender,
        teamName: teamName,
        payType: p.payType,
        payRateCents: p.rateCents,
        classesPerMonth: p.classesPerMonth,
        absenceDeductionCents: p.absenceDeductionCents,
      );
}

/// One person's pay rule, as the admin sets it.
class StaffPay {
  const StaffPay({required this.payType, required this.rateCents, this.classesPerMonth, this.absenceDeductionCents});
  final String payType; // 'monthly' or 'per_class'
  final int rateCents;
  final int? classesPerMonth;
  final int? absenceDeductionCents;
}

/// Who recorded one staff check, and when (R4-12).
class CheckRecord {
  const CheckRecord({required this.by, required this.at});
  final String by;
  final DateTime at;
}

/// One of the six safer-hiring checks, in the order the Checks page shows.
enum StaffCheckKind {
  idSeen('id_seen', 'ID seen'),
  reference1('reference_1', 'Reference 1'),
  reference2('reference_2', 'Reference 2'),
  teachingTest('teaching_test', 'Teaching test'),
  police('police', 'Police certificate', hasExpiry: true),
  safeguarding('safeguarding', 'Safeguarding training', hasExpiry: true);

  const StaffCheckKind(this.key, this.title, {this.hasExpiry = false});

  /// The key in `staff_checks.recorded`.
  final String key;
  final String title;

  /// The police certificate and safeguarding training run out.
  final bool hasExpiry;
}

/// Where one check stands: [missing], [expired], expiring within
/// [StaffChecks.soonDays] days ([soon]), or [done].
enum CheckState { missing, expired, soon, done }

/// A Teacher's or QC's safer-hiring checks (R4-12, B-028), as on the
/// server's `staff_checks`. Dates are calendar days (local midnight).
class StaffChecks {
  const StaffChecks({
    required this.startedOn,
    this.idSeenOn,
    this.reference1On,
    this.reference2On,
    this.teachingTestOn,
    this.policeIssuedOn,
    this.policeExpiresOn,
    this.safeguardingTrainedOn,
    this.safeguardingExpiresOn,
    this.notes,
    this.recorded = const {},
  });

  final DateTime startedOn;
  final DateTime? idSeenOn;
  final DateTime? reference1On;
  final DateTime? reference2On;
  final DateTime? teachingTestOn;
  final DateTime? policeIssuedOn;
  final DateTime? policeExpiresOn;
  final DateTime? safeguardingTrainedOn;
  final DateTime? safeguardingExpiresOn;
  final String? notes;

  /// Who recorded each check and when, by [StaffCheckKind.key].
  final Map<String, CheckRecord> recorded;

  /// An expiry this close (or closer) shows "Expires soon".
  static const soonDays = 60;

  /// Probation: three months from the start (the last day of the month when
  /// the month is shorter, as Postgres adds months).
  DateTime get probationEnds {
    final lastDay = DateTime(startedOn.year, startedOn.month + 4, 0).day;
    return DateTime(startedOn.year, startedOn.month + 3, startedOn.day > lastDay ? lastDay : startedOn.day);
  }

  DateTime? dateOf(StaffCheckKind k) => switch (k) {
        StaffCheckKind.idSeen => idSeenOn,
        StaffCheckKind.reference1 => reference1On,
        StaffCheckKind.reference2 => reference2On,
        StaffCheckKind.teachingTest => teachingTestOn,
        StaffCheckKind.police => policeIssuedOn,
        StaffCheckKind.safeguarding => safeguardingTrainedOn,
      };

  DateTime? expiryOf(StaffCheckKind k) => switch (k) {
        StaffCheckKind.police => policeExpiresOn,
        StaffCheckKind.safeguarding => safeguardingExpiresOn,
        _ => null,
      };

  CheckState stateOf(StaffCheckKind k, DateTime now) {
    if (dateOf(k) == null) return CheckState.missing;
    final expires = expiryOf(k);
    if (expires == null) return CheckState.done;
    final today = DateTime(now.year, now.month, now.day);
    if (expires.isBefore(today)) return CheckState.expired;
    if (expires.difference(today).inDays <= soonDays) return CheckState.soon;
    return CheckState.done;
  }

  /// "All checks done", "2 missing", "1 expired" or "2 missing · 1 expired".
  String summary(DateTime now) {
    final states = [for (final k in StaffCheckKind.values) stateOf(k, now)];
    final missing = states.where((s) => s == CheckState.missing).length;
    final expired = states.where((s) => s == CheckState.expired).length;
    if (missing == 0 && expired == 0) return 'All checks done';
    return [if (missing > 0) '$missing missing', if (expired > 0) '$expired expired'].join(' · ');
  }

  /// A copy with one check's date (and expiry) set.
  StaffChecks withCheck(StaffCheckKind k, DateTime? date, {DateTime? expires}) => StaffChecks(
        startedOn: startedOn,
        idSeenOn: k == StaffCheckKind.idSeen ? date : idSeenOn,
        reference1On: k == StaffCheckKind.reference1 ? date : reference1On,
        reference2On: k == StaffCheckKind.reference2 ? date : reference2On,
        teachingTestOn: k == StaffCheckKind.teachingTest ? date : teachingTestOn,
        policeIssuedOn: k == StaffCheckKind.police ? date : policeIssuedOn,
        policeExpiresOn: k == StaffCheckKind.police ? expires : policeExpiresOn,
        safeguardingTrainedOn: k == StaffCheckKind.safeguarding ? date : safeguardingTrainedOn,
        safeguardingExpiresOn: k == StaffCheckKind.safeguarding ? expires : safeguardingExpiresOn,
        notes: notes,
        recorded: recorded,
      );

  StaffChecks withNotes(String? value) => StaffChecks(
        startedOn: startedOn,
        idSeenOn: idSeenOn,
        reference1On: reference1On,
        reference2On: reference2On,
        teachingTestOn: teachingTestOn,
        policeIssuedOn: policeIssuedOn,
        policeExpiresOn: policeExpiresOn,
        safeguardingTrainedOn: safeguardingTrainedOn,
        safeguardingExpiresOn: safeguardingExpiresOn,
        notes: value,
        recorded: recorded,
      );

  static String? _iso(DateTime? d) => d == null
      ? null
      : '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static DateTime? _day(Object? v) {
    if (v == null) return null;
    final d = DateTime.parse(v as String);
    return DateTime(d.year, d.month, d.day);
  }

  /// What `admin_save_staff_checks` takes as p_checks.
  Map<String, dynamic> toRpc() => {
        'id_seen_on': _iso(idSeenOn),
        'reference_1_on': _iso(reference1On),
        'reference_2_on': _iso(reference2On),
        'teaching_test_on': _iso(teachingTestOn),
        'police_issued_on': _iso(policeIssuedOn),
        'police_expires_on': _iso(policeExpiresOn),
        'safeguarding_trained_on': _iso(safeguardingTrainedOn),
        'safeguarding_expires_on': _iso(safeguardingExpiresOn),
        'notes': notes,
      };

  /// A `staff_checks` row; [names] turns the recorder ids into names.
  factory StaffChecks.fromRow(Map<String, dynamic> r, Map<String, String> names) {
    final rec = Map<String, dynamic>.from(r['recorded'] as Map? ?? const {});
    return StaffChecks(
      startedOn: _day(r['started_on'])!,
      idSeenOn: _day(r['id_seen_on']),
      reference1On: _day(r['reference_1_on']),
      reference2On: _day(r['reference_2_on']),
      teachingTestOn: _day(r['teaching_test_on']),
      policeIssuedOn: _day(r['police_issued_on']),
      policeExpiresOn: _day(r['police_expires_on']),
      safeguardingTrainedOn: _day(r['safeguarding_trained_on']),
      safeguardingExpiresOn: _day(r['safeguarding_expires_on']),
      notes: r['notes'] as String?,
      recorded: {
        for (final e in rec.entries)
          if (e.value is Map && (e.value as Map)['at'] != null)
            e.key: CheckRecord(
              by: names[(e.value as Map)['by']] ?? 'the Admin',
              at: DateTime.parse((e.value as Map)['at'] as String),
            ),
      },
    );
  }

  /// The recorder ids in a row's `recorded`, to look their names up.
  static Set<String> recorderIds(Map<String, dynamic> r) => {
        for (final v in (r['recorded'] as Map? ?? const {}).values)
          if (v is Map && v['by'] is String) v['by'] as String,
      };
}

/// A one-off bonus (+) or deduction (-) for a month, with the reason.
class PayAdjustment {
  const PayAdjustment({required this.id, required this.staffId, required this.amountCents, required this.note});
  final String id;
  final String staffId;
  final int amountCents;
  final String note;
}

/// The payroll rule, the same as `build_payroll` in the database.
({int base, int deduction, int total}) computePay({
  required StaffPay pay,
  required int classesTaken,
  required int absences,
  required int makeups,
  required int adjustmentCents,
  int defaultClassesPerMonth = 220,
}) {
  final base = pay.payType == 'per_class' ? classesTaken * pay.rateCents : pay.rateCents;
  var deduction = 0;
  if (pay.payType != 'per_class') {
    final missed = (absences - makeups).clamp(0, 1 << 30);
    final each = pay.absenceDeductionCents ?? (pay.rateCents / (pay.classesPerMonth ?? defaultClassesPerMonth)).round();
    deduction = (missed * each).clamp(0, pay.rateCents);
  }
  final total = (base - deduction + adjustmentCents).clamp(0, 1 << 30);
  return (base: base, deduction: deduction, total: total);
}

class TeamInfo {
  const TeamInfo({
    required this.id,
    required this.name,
    required this.teacherName,
    required this.qcName,
    required this.teacherGender,
    required this.learners,
    this.teacherId = '',
    this.qcId = '',
  });
  final String teacherId;
  final String qcId;
  final String id;
  final String name;
  final String teacherName;
  final String qcName;
  final String teacherGender;
  final int learners;
}

class PayLine {
  const PayLine({
    required this.month,
    required this.status,
    required this.name,
    required this.role,
    required this.classesTaken,
    required this.absences,
    required this.makeups,
    required this.amountCents,
    this.staffId = '',
    this.baseCents = 0,
    this.deductionCents = 0,
    this.adjustmentCents = 0,
    this.classes = 0,
    this.builtAt,
    this.approvedAt,
    this.approveReason,
    this.payType = 'monthly',
    this.rateCents = 0,
  });

  /// The pay rule the line was built with: 'monthly' or 'per_class', and
  /// the salary or the pay per class.
  final String payType;
  final int rateCents;

  /// What one missed class cost (deduction ÷ missed classes not made up).
  int get perMissedCents => missedNotMadeUp == 0 ? 0 : (deductionCents / missedNotMadeUp).round();
  final String staffId;

  /// When the draft was last built and when the month was approved (B-166, B-168).
  final DateTime? builtAt;
  final DateTime? approvedAt;

  /// B-167: why the Admin approved before every attendance sheet was in.
  /// Only the Admin reads it (null for staff).
  final String? approveReason;

  /// B-162: the classes on the team's attendance sheet (taken, absent or
  /// excused); 0 from an older server, which only counted [classesTaken].
  final int classes;

  /// The number the pay line shows: the sheet's.
  int get sheetClasses => classes > 0 ? classes : classesTaken;
  final int baseCents;
  final int deductionCents;
  final int adjustmentCents;
  final DateTime month;
  final String status;
  final String name;
  final String role;
  final int classesTaken;
  final int absences;
  final int makeups;
  final int amountCents;

  factory PayLine.fromJson(Map<String, dynamic> j) => PayLine(
        month: DateTime.parse(j['month'] as String),
        status: j['run_status'] as String,
        name: j['full_name'] as String,
        role: j['role'] as String,
        classesTaken: (j['classes_taken'] as num).toInt(),
        absences: (j['absences'] as num).toInt(),
        makeups: (j['makeups'] as num).toInt(),
        amountCents: (j['amount_cents'] as num).toInt(),
        staffId: j['staff_id'] as String? ?? '',
        baseCents: (j['base_cents'] as num?)?.toInt() ?? 0,
        deductionCents: (j['deduction_cents'] as num?)?.toInt() ?? 0,
        adjustmentCents: (j['adjustment_cents'] as num?)?.toInt() ?? 0,
        classes: (j['classes'] as num?)?.toInt() ?? 0,
        builtAt: j['built_at'] == null ? null : DateTime.parse(j['built_at'] as String),
        approvedAt: j['approved_at'] == null ? null : DateTime.parse(j['approved_at'] as String),
        approveReason: j['approve_reason'] as String?,
        payType: j['pay_type'] as String? ?? 'monthly',
        rateCents: (j['pay_rate_cents'] as num?)?.toInt() ?? 0,
      );

  PayLine withStatus(String newStatus, {DateTime? approvedAt, String? approveReason}) => PayLine(month: month, status: newStatus,
      name: name, role: role,
      classesTaken: classesTaken, absences: absences, makeups: makeups, amountCents: amountCents, staffId: staffId,
      baseCents: baseCents, deductionCents: deductionCents, adjustmentCents: adjustmentCents, classes: classes,
      builtAt: builtAt, approvedAt: approvedAt ?? this.approvedAt, approveReason: approveReason ?? this.approveReason,
      payType: payType, rateCents: rateCents);

  /// Missed classes not made up (what the deduction is for).
  int get missedNotMadeUp => (absences - makeups).clamp(0, 1 << 30);
}

/// A class the staff member was marked absent for (the payslip, B-168).
class PayAbsence {
  const PayAbsence({required this.startsAt, required this.learner});
  final DateTime startsAt;
  final String learner;
}

/// Money in one currency for the dashboard (B-181).
class MoneySummary {
  const MoneySummary({required this.currency, this.thisMonth = 0, this.lastMonth = 0, this.failed = 0});
  final String currency;
  final int thisMonth;
  final int lastMonth;

  /// Payments that failed this month.
  final int failed;
}

/// What changing a team's Teacher or QC touches (B-171).
class TeamImpact {
  const TeamImpact({required this.learners, this.familiesFemaleTeacher = 0, this.familiesFemaleQc = 0});
  final int learners;
  final int familiesFemaleTeacher;
  final int familiesFemaleQc;
}

class SettingItem {
  const SettingItem(this.key, this.value);
  final String key;
  final Object? value;
}

class OverdueFamily {
  const OverdueFamily({
    required this.parentName,
    required this.learners,
    this.graceUntil,
    this.familyId,
    this.amountCents,
    this.currency,
    this.failedAt,
  });
  final String parentName;
  final String learners;
  final DateTime? graceUntil;
  final String? familyId;

  /// B-178: the latest failed payment.
  final int? amountCents;
  final String? currency;
  final DateTime? failedAt;

  /// Whole days since the payment failed (0 on the day).
  int? daysOverdue(DateTime now) => failedAt == null ? null : now.difference(failedAt!).inDays;

  /// This family is [familyId], or (an older server, no id) one of its
  /// learners is called [fullName] (B-174).
  bool isFamilyOf({String? familyId, required String fullName}) {
    if (familyId != null && this.familyId != null) return familyId == this.familyId;
    final first = fullName.trim().split(' ').first;
    return learners.split(',').map((n) => n.trim().split(' ').first).contains(first);
  }
}

/// Staff are paid in US dollars (docs: \$250 a month for Teacher and QC).
const payCurrency = 'USD';

/// B-012: a class someone was marked present (or late) for, with no join
/// record for them and no Meet link: worth a look before approving pay.
class EvidenceFlag {
  const EvidenceFlag({
    required this.sessionId,
    required this.startsAt,
    required this.teamName,
    required this.learner,
    required this.attendee,
    required this.personName,
    required this.mark,
  });
  final String sessionId;
  final DateTime startsAt;
  final String teamName;
  final String learner;

  /// teacher | qc | student
  final String attendee;
  final String personName;
  final String mark;

  String get who => switch (attendee) { 'teacher' => 'Teacher', 'qc' => 'QC', _ => 'Learner' };

  factory EvidenceFlag.fromJson(Map<String, dynamic> j) => EvidenceFlag(
        sessionId: j['session_id'] as String,
        startsAt: DateTime.parse(j['starts_at'] as String).toUtc(),
        teamName: j['team_name'] as String? ?? '',
        learner: j['learner'] as String? ?? '',
        attendee: j['attendee'] as String? ?? '',
        personName: j['person_name'] as String? ?? '',
        mark: j['mark'] as String? ?? 'present',
      );
}

abstract class AdminRepository {
  /// B-012: classes marked present with no join record and no Meet link.
  Future<List<EvidenceFlag>> evidenceFlags(DateTime month);

  Future<Map<String, dynamic>> dashboard();
  Future<List<StaffMember>> staff();
  Future<List<TeamInfo>> teams();
  Future<void> createTeam(String name, String teacherId, String qcId);

  /// Admin changes a team's name, Quran Teacher or QC.
  Future<void> updateTeam(String teamId, String name, String teacherId, String qcId);

  Future<List<Plan>> plans();
  Future<void> savePlanPrices(String planId, Map<String, int> prices, Map<String, int> femalePremium);
  Future<void> inviteStaff({required String email, required String name, required String role, required String gender, required int payRateCents, required String payType});
  Future<List<PayLine>> payroll(DateTime month);
  Future<void> setStaffPay(String staffId, StaffPay pay);
  Future<List<PayAdjustment>> adjustments(DateTime month);
  Future<void> addAdjustment(DateTime month, String staffId, int amountCents, String note);
  Future<void> removeAdjustment(String id);
  Future<void> buildPayroll(DateTime month);
  /// Fails while a team's attendance sheet for the month is not submitted,
  /// unless [force] is set.
  /// Approves the month. While a team's attendance sheet is missing, a
  /// [reason] of 3 to 200 characters is needed; it is stored and shown.
  Future<void> approvePayroll(DateTime month, {String? reason});
  Future<List<SettingItem>> settings();
  Future<void> saveSetting(String key, Object value);
  Future<List<OverdueFamily>> overdue();

  /// B-178: a notice to an overdue family's parent (Account, Notices, push).
  Future<void> messageOverdueFamily(String familyId, String text);

  /// The signed-in staff member's own pay lines and this month so far.
  Future<(List<PayLine>, Map<String, int>)> myPay();

  /// Each staff member's sign-in state and email, by id (Admin, B-120).
  Future<Map<String, StaffAccount>> staffAccounts();

  /// Sends the invite email again to someone who has not signed in yet.
  Future<void> resendInvite(StaffMember member, String email);

  /// Changes a staff member's role (not while they are on a team).
  Future<void> setStaffRole(String staffId, String role);

  /// B-030: ends a staff member's employment (sign-in and access stop) or
  /// restores it. Refused while they are on a team.
  Future<void> setStaffActive(String staffId, bool active);

  /// B-171: learners on the team, and families who asked for female staff.
  Future<TeamImpact> teamImpact(String teamId);

  /// B-171: families paying for a plan now (they get the price notice).
  Future<int> planFamilies(String planId);

  /// B-181: per currency, this month, last month and failed payments.
  Future<List<MoneySummary>> moneySummary();

  /// B-168: the classes a staff member (default: me) was marked absent for.
  Future<List<PayAbsence>> payAbsences(DateTime month, {String? staffId});

  /// R4-12 (B-028): a Teacher's or QC's safer-hiring checks.
  Future<StaffChecks> staffChecks(String staffId);

  /// Saves the checks (Admin only on the server). Returns them as saved,
  /// with who recorded each check.
  Future<StaffChecks> saveStaffChecks(String staffId, StaffChecks checks);
}

String _monthIso(DateTime m) => DateTime(m.year, m.month).toIso8601String().substring(0, 10);

class SupabaseAdminRepository implements AdminRepository {
  @override
  Future<List<EvidenceFlag>> evidenceFlags(DateTime month) async => [
        for (final r in await _db.rpc('attendance_evidence_flags', params: {'p_month': _monthIso(month)}) as List)
          EvidenceFlag.fromJson(Map<String, dynamic>.from(r as Map)),
      ];

  SupabaseClient get _db => Supabase.instance.client;

  @override
  Future<Map<String, dynamic>> dashboard() async => (await _db.rpc('admin_dashboard')) as Map<String, dynamic>;

  @override
  Future<List<StaffMember>> staff() async => (await _db.from('staff_directory').select().order('role').order('full_name'))
      .map((r) => StaffMember(
            id: r['id'] as String,
            name: r['full_name'] as String,
            role: r['role'] as String,
            gender: r['gender'] as String,
            teamName: r['team_name'] as String?,
            payType: r['pay_type'] as String?,
            payRateCents: (r['pay_rate_cents'] as num?)?.toInt(),
            classesPerMonth: (r['classes_per_month'] as num?)?.toInt(),
            absenceDeductionCents: (r['absence_deduction_cents'] as num?)?.toInt(),
          ))
      .toList();

  @override
  Future<List<TeamInfo>> teams() async => (await _db.from('team_overview').select().eq('active', true).order('name'))
      .map((r) => TeamInfo(
            id: r['id'] as String,
            name: r['name'] as String,
            teacherName: r['teacher_name'] as String,
            qcName: r['qc_name'] as String,
            teacherGender: r['teacher_gender'] as String,
            learners: (r['learners'] as num).toInt(),
            teacherId: r['teacher_id'] as String? ?? '',
            qcId: r['qc_id'] as String? ?? '',
          ))
      .toList();

  @override
  Future<void> createTeam(String name, String teacherId, String qcId) =>
      _db.from('teams').insert({'name': name, 'teacher_id': teacherId, 'qc_id': qcId});

  @override
  Future<void> updateTeam(String teamId, String name, String teacherId, String qcId) => _db.rpc('admin_update_team',
      params: {'p_team_id': teamId, 'p_name': name, 'p_teacher_id': teacherId, 'p_qc_id': qcId});

  @override
  Future<List<Plan>> plans() async =>
      (await _db.from('plans').select().eq('active', true).order('category').order('class_minutes')).map(Plan.fromJson).toList();

  @override
  Future<void> savePlanPrices(String planId, Map<String, int> prices, Map<String, int> femalePremium) =>
      _db.from('plans').update({'prices': prices, 'female_premium': femalePremium}).eq('id', planId);

  @override
  Future<void> inviteStaff({required String email, required String name, required String role, required String gender, required int payRateCents, required String payType}) async {
    await _db.functions.invoke('invite-staff', method: HttpMethod.post, body: {
      'email': email,
      'full_name': name,
      'role': role,
      'gender': gender,
      'pay_type': payType,
      'pay_rate_cents': payRateCents,
    });
  }

  @override
  Future<List<PayLine>> payroll(DateTime month) async =>
      (await _db.from('payroll_sheet').select().eq('month', _monthIso(month)).order('role').order('full_name'))
          .map(PayLine.fromJson)
          .toList();

  @override
  Future<void> buildPayroll(DateTime month) => _db.rpc('build_payroll', params: {'p_month': _monthIso(month)});

  @override
  Future<void> setStaffPay(String staffId, StaffPay pay) => _db.rpc('set_staff_pay', params: {
        'p_user_id': staffId,
        'p_pay_type': pay.payType,
        'p_pay_rate_cents': pay.rateCents,
        'p_classes_per_month': pay.classesPerMonth,
        'p_absence_deduction_cents': pay.absenceDeductionCents,
      });

  @override
  Future<List<PayAdjustment>> adjustments(DateTime month) async =>
      (await _db.from('payroll_adjustments').select().eq('month', _monthIso(month)).order('created_at'))
          .map((r) => PayAdjustment(
                id: r['id'] as String,
                staffId: r['staff_id'] as String,
                amountCents: (r['amount_cents'] as num).toInt(),
                note: r['note'] as String,
              ))
          .toList();

  @override
  Future<void> addAdjustment(DateTime month, String staffId, int amountCents, String note) => _db.rpc('add_pay_adjustment',
      params: {'p_month': _monthIso(month), 'p_staff_id': staffId, 'p_amount_cents': amountCents, 'p_note': note});

  @override
  Future<void> removeAdjustment(String id) => _db.rpc('remove_pay_adjustment', params: {'p_id': id});

  @override
  Future<void> approvePayroll(DateTime month, {String? reason}) =>
      _db.rpc('approve_payroll', params: {'p_month': _monthIso(month), 'p_reason': ?reason});

  @override
  Future<List<SettingItem>> settings() async =>
      (await _db.from('app_settings').select().order('key')).map((r) => SettingItem(r['key'] as String, r['value'])).toList();

  @override
  Future<void> saveSetting(String key, Object value) =>
      _db.from('app_settings').update({'value': value, 'updated_at': clock.now().toUtc().toIso8601String()}).eq('key', key);

  @override
  Future<void> messageOverdueFamily(String familyId, String text) =>
      _db.rpc('message_overdue_family', params: {'p_family_id': familyId, 'p_text': text});

  @override
  Future<List<OverdueFamily>> overdue() async => (await _db.from('overdue_families').select().order('grace_until'))
      .map((r) => OverdueFamily(
            parentName: r['parent_name'] as String,
            learners: r['learners'] as String? ?? '',
            graceUntil: r['grace_until'] == null ? null : DateTime.parse(r['grace_until'] as String),
            amountCents: (r['amount_cents'] as num?)?.toInt(),
            currency: r['currency'] as String?,
            failedAt: r['failed_at'] == null ? null : DateTime.parse(r['failed_at'] as String),
            familyId: r['family_id'] as String?,
          ))
      .toList();

  @override
  Future<Map<String, StaffAccount>> staffAccounts() async {
    final rows = await _db.rpc('staff_accounts') as List;
    return {for (final r in rows.cast<Map<String, dynamic>>()) r['user_id'] as String: StaffAccount.fromJson(r)};
  }

  /// The invite function again, with the person's current details: Supabase
  /// sends a new invite email to someone who has not signed in yet.
  @override
  Future<void> resendInvite(StaffMember member, String email) => inviteStaff(
        email: email,
        name: member.name,
        role: member.role,
        gender: member.gender,
        payType: member.payType ?? 'monthly',
        payRateCents: member.payRateCents ?? 0,
      );

  @override
  Future<void> setStaffRole(String staffId, String role) =>
      _db.rpc('admin_set_staff_role', params: {'p_user_id': staffId, 'p_role': role});

  @override
  Future<void> setStaffActive(String staffId, bool active) async {
    // The function also bans (or unbans) the login and deletes device tokens.
    await _db.functions.invoke('deactivate-staff', method: HttpMethod.post, body: {'user_id': staffId, 'active': active});
  }

  @override
  Future<TeamImpact> teamImpact(String teamId) async {
    final rows = await _db.rpc('team_change_impact', params: {'p_team_id': teamId}) as List;
    final r = rows.isEmpty ? const <String, dynamic>{} : Map<String, dynamic>.from(rows.first as Map);
    int n(String k) => (r[k] as num?)?.toInt() ?? 0;
    return TeamImpact(learners: n('learners'), familiesFemaleTeacher: n('families_female_teacher'), familiesFemaleQc: n('families_female_qc'));
  }

  @override
  Future<int> planFamilies(String planId) async => ((await _db.rpc('plan_families', params: {'p_plan_id': planId})) as num?)?.toInt() ?? 0;

  @override
  Future<List<MoneySummary>> moneySummary() async {
    final m = Map<String, dynamic>.from((await _db.rpc('admin_money_summary')) as Map? ?? const {});
    return [
      for (final e in m.entries)
        MoneySummary(
          currency: e.key,
          thisMonth: ((e.value as Map)['this_month'] as num?)?.toInt() ?? 0,
          lastMonth: ((e.value as Map)['last_month'] as num?)?.toInt() ?? 0,
          failed: ((e.value as Map)['failed'] as num?)?.toInt() ?? 0,
        ),
    ]..sort((a, b) => a.currency.compareTo(b.currency));
  }

  @override
  Future<List<PayAbsence>> payAbsences(DateTime month, {String? staffId}) async => [
        for (final r in (await _db.rpc('pay_absences', params: {'p_month': _monthIso(month), 'p_staff_id': staffId}) as List)
            .cast<Map<String, dynamic>>())
          PayAbsence(startsAt: DateTime.parse(r['starts_at'] as String).toUtc(), learner: r['learner'] as String? ?? ''),
      ];

  @override
  Future<StaffChecks> staffChecks(String staffId) async {
    final row = await _db.from('staff_checks').select().eq('staff_id', staffId).maybeSingle();
    // Every staff member has a row; until one exists nothing is recorded.
    if (row == null) {
      final now = clock.now();
      return StaffChecks(startedOn: DateTime(now.year, now.month, now.day));
    }
    return StaffChecks.fromRow(row, await _names(StaffChecks.recorderIds(row)));
  }

  @override
  Future<StaffChecks> saveStaffChecks(String staffId, StaffChecks checks) async {
    final row = Map<String, dynamic>.from(
        await _db.rpc('admin_save_staff_checks', params: {'p_staff_id': staffId, 'p_checks': checks.toRpc()}) as Map);
    return StaffChecks.fromRow(row, await _names(StaffChecks.recorderIds(row)));
  }

  /// Names for profile ids the signed-in person may see.
  Future<Map<String, String>> _names(Set<String> ids) async {
    if (ids.isEmpty) return const {};
    final rows = await _db.from('profiles').select('id, full_name').inFilter('id', ids.toList());
    return {for (final r in rows) r['id'] as String: r['full_name'] as String? ?? ''};
  }

  @override
  Future<(List<PayLine>, Map<String, int>)> myPay() async {
    final lines = (await _db.from('payroll_sheet').select().order('month', ascending: false).limit(12)).map(PayLine.fromJson).toList();
    final now = await _db.from('staff_month_activity').select().eq('month', _monthIso(clock.now())).maybeSingle();
    return (
      lines,
      {
        'classes_taken': (now?['classes_taken'] as num?)?.toInt() ?? 0,
        'absences': (now?['absences'] as num?)?.toInt() ?? 0,
        'makeups': (now?['makeups'] as num?)?.toInt() ?? 0,
        'classes': (now?['classes'] as num?)?.toInt() ?? 0,
      }
    );
  }
}

/// Sample data for demo mode.
class DemoAdminRepository implements AdminRepository {
  /// One class in every month: Usman marked Ustadh Bilal present for
  /// Ibrahim's class, but Bilal never tapped Join and no Meet link was set.
  /// In a month with demo classes it is a real class on Team Bilal's sheet.
  @override
  Future<List<EvidenceFlag>> evidenceFlags(DateTime month) async {
    final c = DemoSheets.rows(month, teamId: 'tm2').where((r) => r.teacherMark == 'present').firstOrNull;
    return [
      EvidenceFlag(
        sessionId: c?.sessionId ?? 'demo-flag-${month.year}-${month.month}',
        startsAt: c?.startsAt ?? DateTime.utc(month.year, month.month, 2, 17),
        teamName: 'Team Bilal',
        learner: c?.studentName ?? 'Ibrahim',
        attendee: 'teacher',
        personName: 'Ustadh Bilal',
        mark: 'present',
      ),
    ];
  }

  final _staff = <StaffMember>[
    const StaffMember(id: 't1', name: 'Ustadha Amina', role: 'teacher', gender: 'female', teamName: 'Team Amina', payType: 'monthly', payRateCents: 25000),
    const StaffMember(id: 't2', name: 'Ustadh Bilal', role: 'teacher', gender: 'male', teamName: 'Team Bilal', payType: 'monthly', payRateCents: 25000),
    const StaffMember(id: 'q1', name: 'Sana', role: 'qc', gender: 'female', teamName: 'Team Amina', payType: 'monthly', payRateCents: 25000),
    const StaffMember(id: 'q2', name: 'Usman', role: 'qc', gender: 'male', teamName: 'Team Bilal', payType: 'monthly', payRateCents: 25000),
    const StaffMember(id: 'c1', name: 'Nadia', role: 'coordinator', gender: 'female'),
  ];
  final _teams = <TeamInfo>[
    const TeamInfo(id: 'tm1', name: 'Team Amina', teacherName: 'Ustadha Amina', qcName: 'Sana', teacherGender: 'female', learners: 3, teacherId: 't1', qcId: 'q1'),
    const TeamInfo(id: 'tm2', name: 'Team Bilal', teacherName: 'Ustadh Bilal', qcName: 'Usman', teacherGender: 'male', learners: 1, teacherId: 't2', qcId: 'q2'),
  ];
  /// The demo's settings live for the whole app run, so an Admin's change
  /// shows when the demo signs in as a QC or Teacher (B-051).
  static final _settings = <String, Object>{..._defaultSettings};
  static void resetForTests() => _settings
    ..clear()
    ..addAll(_defaultSettings);
  static const _defaultSettings = <String, Object>{
    'cancel_notice_hours': 12,
    'grace_days': 5,
    'late_after_minutes': lateAfterMinutes, // business rules: Late at 10+ minutes
    'absent_after_minutes': absentAfterMinutes, // and Absent with no join by 20
    'makeup_credits_per_month': 2,
    'sibling_discount_pct': 10,
    'payroll_classes_per_month': 220,
    'time_changes_per_month': 2,
    'report_due_hours': 2, // docs/03: the daily report within 2 hours (B-052)
    'late_start_minutes': 5,
    'team_hold_hours': 48,
    'team_wait_days': 7,
    'office_mfa_required': false, // R5-7: not used in the demo
  };

  /// Teams with a learner who asked for a female Teacher or QC (the Khan
  /// children on Team Amina asked for both).
  static const _femaleAsked = {'tm1': (teacher: true, qc: true)};

  /// B-243: the tiles count the demo's own lists, so they match the screens
  /// they open (the monitor, Allotment, Overdue families, Complaints).
  @override
  Future<Map<String, dynamic>> dashboard() async {
    final now = clock.now();
    final today = DateTime(now.year, now.month, now.day);
    final classesToday = (await DemoOversightRepository().classes(today, today.add(const Duration(days: 1))))
        .where((c) => c.status != 'cancelled')
        .length;
    return {
        'active_learners': _teams.fold<int>(0, (t, x) => t + x.learners),
        'awaiting_team': DemoBillingStore.zaid == 'waiting' ? 1 : 0,
        'paused_learners': 0,
        'classes_today': classesToday,
        'attendance_pct_30d': 92.5,
        'overdue_families': (await overdue()).length,
        'open_complaints': DemoComplaintsRepository.openCount,
        // Net of refunds made this month (B-021).
        'revenue_this_month': {
          'GBP': 24400 -
              DemoBillingStore.refunds.where((r) => r.status == 'succeeded').fold<int>(0, (t, r) => t + r.amountCents),
          'USD': 9000,
        },
        'refunds_to_issue': DemoBillingStore.refunds.where((r) => r.toIssue).length,
        'free_capacity': [
          {'shift': 'UK/Ireland evening', 'teacher_gender': 'female', 'free_slots': 1, 'total_slots': 4},
          {'shift': 'UK/Ireland evening', 'teacher_gender': 'male', 'free_slots': 3, 'total_slots': 4},
        ],
      };
  }

  @override
  Future<List<StaffMember>> staff() async => [
        // As the server's staff_directory: the team comes from the teams.
        for (final s in _staff)
          StaffMember(
            id: s.id, name: s.name, role: s.role, gender: s.gender,
            teamName: s.role == 'teacher' || s.role == 'qc'
                ? _teams.where((t) => t.teacherId == s.id || t.qcId == s.id).map((t) => t.name).firstOrNull
                : s.teamName,
            payType: s.payType, payRateCents: s.payRateCents,
            classesPerMonth: s.classesPerMonth, absenceDeductionCents: s.absenceDeductionCents,
          ),
      ];

  @override
  Future<List<TeamInfo>> teams() async => List.of(_teams);

  late final _plans = Catalog.sample.plans.toList();

  @override
  Future<List<Plan>> plans() async => List.of(_plans);

  @override
  Future<void> savePlanPrices(String planId, Map<String, int> prices, Map<String, int> femalePremium) async {
    final i = _plans.indexWhere((p) => p.id == planId);
    final p = _plans[i];
    _plans[i] = Plan(id: p.id, name: p.name, category: p.category, classMinutes: p.classMinutes, prices: prices, femalePremium: femalePremium);
  }

  @override
  Future<void> updateTeam(String teamId, String name, String teacherId, String qcId) async {
    if (teacherId == qcId) throw StateError('The Teacher and the QC must be two different people');
    final t = _staff.firstWhere((s) => s.id == teacherId);
    final q = _staff.firstWhere((s) => s.id == qcId);
    if (t.role != 'teacher' || q.role != 'qc') throw StateError('Pick a Quran Teacher and a QC');
    final i = _teams.indexWhere((x) => x.id == teamId);
    final old = _teams[i];
    // Same rule as the server: a learner who asked for female staff keeps them.
    final asked = _femaleAsked[teamId];
    if ((asked?.teacher ?? false) && t.gender != 'female') {
      throw StateError('A learner on this team asked for a female Teacher.');
    }
    if ((asked?.qc ?? false) && q.gender != 'female') {
      throw StateError('A learner on this team asked for a female QC.');
    }
    _oneTeam(t, exceptTeamId: teamId);
    _teams[i] = TeamInfo(id: old.id, name: name.trim().isEmpty ? old.name : name.trim(), teacherName: t.name, qcName: q.name,
        teacherGender: t.gender, learners: old.learners, teacherId: t.id, qcId: q.id);
  }

  /// As the server (B-176): a Teacher teaches one team.
  void _oneTeam(StaffMember t, {String? exceptTeamId}) {
    final other = _teams.where((x) => x.id != exceptTeamId && x.teacherId == t.id).firstOrNull;
    if (other != null) throw StateError('${t.name} already teaches ${other.name}. Move them off that team first.');
  }

  @override
  Future<void> createTeam(String name, String teacherId, String qcId) async {
    final t = _staff.firstWhere((s) => s.id == teacherId);
    final q = _staff.firstWhere((s) => s.id == qcId);
    _oneTeam(t);
    _teams.add(TeamInfo(id: 'tm${_teams.length + 1}', name: name, teacherName: t.name, qcName: q.name, teacherGender: t.gender, learners: 0, teacherId: t.id, qcId: q.id));
  }

  @override
  Future<void> inviteStaff({required String email, required String name, required String role, required String gender, required int payRateCents, required String payType}) async {
    // A scholar is not paid staff: they appear under Settings, Scholars.
    if (role == 'scholar') {
      DemoScholarStore.scholars.add(Scholar(id: 'demo-scholar-${DemoScholarStore.scholars.length + 1}', name: name, gender: gender));
      return;
    }
    final id = 'n${_staff.length}';
    _invitedEmails[id] = email;
    _staff.add(StaffMember(id: id, name: name, role: role, gender: gender, payType: payType, payRateCents: payRateCents));
  }

  final _adjustments = <({String month, PayAdjustment adjustment})>[];

  /// Built pay lines and the run's status, per month ('y-m').
  final _lines = <String, List<PayLine>>{};
  final _status = <String, String>{};
  static String _m(DateTime month) => '${month.year}-${month.month}';

  /// The team a staff member teaches in (by the team list, as the Admin set it).
  String? _teamOf(String staffId) => _teams.where((t) => t.teacherId == staffId || t.qcId == staffId).firstOrNull?.id;

  /// B-162: each line counts the classes on its team's attendance sheet.
  PayLine _line(StaffMember s, DateTime month, String status, {DateTime? builtAt, DateTime? approvedAt}) {
    final team = _teamOf(s.id);
    final a = team == null ? const StaffMonth() : DemoSheets.activity(team, month, teacher: s.role == 'teacher');
    final adj = _adjustments
        .where((x) => x.month == _m(month) && x.adjustment.staffId == s.id)
        .fold<int>(0, (t, x) => t + x.adjustment.amountCents);
    final pay = computePay(
      pay: StaffPay(payType: s.payType!, rateCents: s.payRateCents!, classesPerMonth: s.classesPerMonth,
          absenceDeductionCents: s.absenceDeductionCents),
      classesTaken: a.taken, absences: a.absences, makeups: a.makeups, adjustmentCents: adj,
      defaultClassesPerMonth: _settings['payroll_classes_per_month'] as int,
    );
    return PayLine(month: DateTime(month.year, month.month), status: status, name: s.name, role: s.role,
        classesTaken: a.taken, absences: a.absences, makeups: a.makeups, amountCents: pay.total, staffId: s.id,
        baseCents: pay.base, deductionCents: pay.deduction, adjustmentCents: adj, classes: a.classes,
        builtAt: builtAt, approvedAt: approvedAt, payType: s.payType!, rateCents: s.payRateCents!);
  }

  @override
  Future<List<PayLine>> payroll(DateTime month) async => List.of(_lines[_m(month)] ?? const <PayLine>[]);

  @override
  Future<void> buildPayroll(DateTime month) async {
    if (_status[_m(month)] == 'approved') throw StateError('Payroll for this month is already approved');
    _status[_m(month)] = 'draft';
    final built = clock.now();
    _lines[_m(month)] = [
      for (final s in _staff.where((s) => s.isPaidStaff))
        // As the server: an ended employment is paid only for months with classes.
        if (!_ended.contains(s.id) || _line(s, month, 'draft').classes > 0) _line(s, month, 'draft', builtAt: built),
    ];
  }

  @override
  Future<void> setStaffPay(String staffId, StaffPay pay) async {
    final i = _staff.indexWhere((s) => s.id == staffId);
    _staff[i] = _staff[i].withPay(pay);
  }

  @override
  Future<List<PayAdjustment>> adjustments(DateTime month) async =>
      [for (final a in _adjustments) if (a.month == _m(month)) a.adjustment];

  @override
  Future<void> addAdjustment(DateTime month, String staffId, int amountCents, String note) async {
    if (_status[_m(month)] == 'approved') throw StateError('Payroll for this month is already approved');
    _adjustments.add((
      month: _m(month),
      adjustment: PayAdjustment(id: 'a${_adjustments.length}', staffId: staffId, amountCents: amountCents, note: note),
    ));
  }

  @override
  Future<void> removeAdjustment(String id) async {
    final a = _adjustments.where((a) => a.adjustment.id == id).firstOrNull;
    if (a == null) return;
    if (_status[a.month] == 'approved') throw StateError('Payroll for this month is already approved');
    _adjustments.remove(a);
  }

  @override
  Future<void> approvePayroll(DateTime month, {String? reason}) async {
    // As the server: while a team with classes that month has not submitted
    // its sheet, a reason of 3 or more characters is needed.
    final missing = [for (final s in DemoSheets.sheets(month)) if (s.classes > 0 && !s.submitted) s.teamName];
    final why = reason?.trim() ?? '';
    if (why.length > 200) throw StateError('Keep the reason under 200 characters.');
    if (missing.isNotEmpty && why.length < 3) throw StateError('Give a reason to approve before every sheet is in.');
    if (_status[_m(month)] != 'draft') throw StateError('Build the payroll first');
    _status[_m(month)] = 'approved';
    final at = clock.now();
    _lines[_m(month)] = [
      for (final l in _lines[_m(month)] ?? const <PayLine>[])
        l.withStatus('approved', approvedAt: at, approveReason: why.length >= 3 ? why : null),
    ];
  }

  @override
  Future<List<SettingItem>> settings() async => [for (final e in _settings.entries) SettingItem(e.key, e.value)];

  @override
  Future<void> saveSetting(String key, Object value) async {
    // As the database (B-111): a rule number outside its range is refused.
    final range = settingRanges[key];
    if (range != null && (value is! int || value < range.$1 || value > range.$2)) {
      throw StateError('Enter a whole number from ${range.$1} to ${range.$2}.');
    }
    _settings[key] = value;
  }

  @override
  Future<List<OverdueFamily>> overdue() async =>
      [OverdueFamily(parentName: 'Rahman family', learners: 'Ibrahim, Zaid', graceUntil: clock.now().add(const Duration(days: 3)),
          familyId: 'demo-family-rahman', amountCents: 14400, currency: 'GBP',
          failedAt: clock.now().subtract(const Duration(days: 2)))];

  /// B-178: messages the office sent to overdue families (demo).
  static final overdueMessages = <(String, String)>[];

  @override
  Future<void> messageOverdueFamily(String familyId, String text) async {
    // As the database: only an overdue family, and a real message.
    if (!(await overdue()).any((f) => f.familyId == familyId)) throw StateError('This family is not overdue.');
    final t = text.trim();
    if (t.length < 2 || t.length > 500) throw StateError('Write a message of 2 to 500 characters.');
    overdueMessages.add((familyId, t));
  }

  /// The signed-in Teacher's or QC's pay (B-242): last month's payslip and
  /// this month so far count the classes on their team's sheet.
  @override
  Future<(List<PayLine>, Map<String, int>)> myPay() async {
    final me = _staff.where((s) => s.id == _demoStaffId).firstOrNull ?? _staff.first;
    final now = clock.now();
    final last = DateTime(now.year, now.month - 1);
    final team = _teamOf(me.id);
    final so = team == null ? const StaffMonth() : DemoSheets.activity(team, now, teacher: me.role == 'teacher');
    return (
      // Approved on the 2nd of this month, built the day before.
      [_line(me, last, 'approved', builtAt: DateTime(now.year, now.month, 1, 21), approvedAt: DateTime(now.year, now.month, 2, 10))],
      {'classes_taken': so.taken, 'absences': so.absences, 'makeups': so.makeups, 'classes': so.classes},
    );
  }

  /// Emails of people invited in the demo; they stay Invited.
  final _invitedEmails = <String, String>{};
  static const _demoEmails = {
    't1': 'amina@rattil.demo',
    't2': 'bilal@rattil.demo',
    'q1': 'sana@rattil.demo',
    'q2': 'usman@rattil.demo',
    'c1': 'nadia@rattil.demo',
  };

  @override
  Future<Map<String, StaffAccount>> staffAccounts() async => {
        for (final s in _staff)
          s.id: _ended.contains(s.id)
              ? StaffAccount(userId: s.id, state: 'ended', email: _invitedEmails[s.id] ?? _demoEmails[s.id])
              : _invitedEmails.containsKey(s.id)
              ? StaffAccount(userId: s.id, state: 'invited', email: _invitedEmails[s.id], invitedAt: clock.now())
              : StaffAccount(userId: s.id, state: 'active', email: _demoEmails[s.id],
                  lastSignInAt: clock.now().subtract(const Duration(hours: 2))),
      };

  @override
  Future<void> resendInvite(StaffMember member, String email) async {
    if (!_invitedEmails.containsKey(member.id)) throw StateError('${member.name} has already signed in.');
  }

  @override
  Future<void> setStaffRole(String staffId, String role) async {
    if (!const ['teacher', 'qc', 'coordinator', 'admin'].contains(role)) {
      throw StateError('pick Teacher, QC, Coordinator or Admin');
    }
    final i = _staff.indexWhere((s) => s.id == staffId);
    final team = _teams.where((t) => t.teacherId == staffId || t.qcId == staffId).firstOrNull;
    if (team != null) throw StateError('Move them off ${team.name} first.');
    final s = _staff[i];
    final paid = role == 'teacher' || role == 'qc';
    _staff[i] = StaffMember(id: s.id, name: s.name, role: role, gender: s.gender, teamName: s.teamName,
        payType: paid ? (s.payType ?? 'monthly') : s.payType, payRateCents: paid ? (s.payRateCents ?? 0) : s.payRateCents,
        classesPerMonth: s.classesPerMonth, absenceDeductionCents: s.absenceDeductionCents);
  }

  /// Staff whose employment ended (B-030).
  final _ended = <String>{};

  @override
  Future<void> setStaffActive(String staffId, bool active) async {
    final s = _staff.firstWhere((x) => x.id == staffId);
    if (!active) {
      // As the server: someone on a team is moved off it first.
      final team = _teams.where((t) => t.teacherId == staffId || t.qcId == staffId).firstOrNull;
      if (team != null) throw StateError('Move them off ${team.name} first.');
      _ended.add(s.id);
    } else {
      _ended.remove(s.id);
    }
  }

  @override
  Future<TeamImpact> teamImpact(String teamId) async {
    final team = _teams.firstWhere((t) => t.id == teamId);
    final asked = _femaleAsked[teamId];
    // The Khan children on Team Amina are one family.
    return TeamImpact(
      learners: team.learners,
      familiesFemaleTeacher: (asked?.teacher ?? false) ? 1 : 0,
      familiesFemaleQc: (asked?.qc ?? false) ? 1 : 0,
    );
  }

  /// The two demo families pay for the children's plans.
  @override
  Future<int> planFamilies(String planId) async =>
      _plans.where((p) => p.id == planId && p.category == LearnerCategory.child).isEmpty ? 0 : 2;

  @override
  Future<List<MoneySummary>> moneySummary() async {
    final revenue = ((await dashboard())['revenue_this_month'] as Map).cast<String, int>();
    return [
      // The Rahman family's card payment failed this month (the Overdue list).
      MoneySummary(currency: 'GBP', thisMonth: revenue['GBP'] ?? 0, lastMonth: 24400, failed: (await overdue()).length),
      MoneySummary(currency: 'USD', thisMonth: revenue['USD'] ?? 0, lastMonth: 9000),
    ];
  }

  /// The Teacher's absences on their team's sheet (the demo records no QC marks).
  @override
  Future<List<PayAbsence>> payAbsences(DateTime month, {String? staffId}) async {
    final me = _staff.where((s) => s.id == (staffId ?? _demoStaffId)).firstOrNull;
    final team = me == null ? null : _teamOf(me.id);
    if (me == null || team == null || me.role != 'teacher') return const [];
    return [
      for (final r in DemoSheets.rows(month, teamId: team))
        if (r.teacherMark == 'absent') PayAbsence(startsAt: r.startsAt, learner: r.studentName),
    ];
  }

  /// Checks saved in this demo run, by staff id.
  final _checks = <String, StaffChecks>{};

  /// As supabase/demo_people.sql: every Teacher and QC has every check,
  /// expiring in three years, except Ustadh Bilal (t2), who has no
  /// safeguarding training yet. Recorded by the Admin.
  static StaffChecks demoChecks(String staffId, DateTime now) {
    DateTime ago(int days) => DateTime(now.year, now.month, now.day - days);
    DateTime in3Years(DateTime d) => DateTime(d.year + 3, d.month, d.day);
    final bilal = staffId == 't2';
    final by = CheckRecord(by: 'Admin', at: now.subtract(const Duration(days: 123)));
    return StaffChecks(
      startedOn: ago(120),
      idSeenOn: ago(130),
      reference1On: ago(128),
      reference2On: ago(127),
      teachingTestOn: ago(126),
      policeIssuedOn: ago(125),
      policeExpiresOn: in3Years(ago(125)),
      safeguardingTrainedOn: bilal ? null : ago(124),
      safeguardingExpiresOn: bilal ? null : in3Years(ago(124)),
      recorded: {
        for (final k in StaffCheckKind.values)
          if (!(bilal && k == StaffCheckKind.safeguarding)) k.key: by,
      },
    );
  }

  @override
  Future<StaffChecks> staffChecks(String staffId) async {
    final now = clock.now();
    if (_checks[staffId] case final c?) return c;
    final s = _staff.where((x) => x.id == staffId).firstOrNull;
    if (s == null) throw StateError('This person is no longer on the staff list.');
    // Someone invited in this demo run starts today with nothing recorded.
    return personIdFor(staffId) != null && s.isPaidStaff
        ? demoChecks(staffId, now)
        : StaffChecks(startedOn: DateTime(now.year, now.month, now.day));
  }

  @override
  Future<StaffChecks> saveStaffChecks(String staffId, StaffChecks checks) async {
    // As admin_save_staff_checks (only the Admin sees the edit controls).
    final now = clock.now();
    final today = DateTime(now.year, now.month, now.day);
    final old = await staffChecks(staffId);
    final recorded = Map<String, CheckRecord>.of(old.recorded);
    final by = CheckRecord(by: demoPersonById(DemoWorld.userId ?? '')?.name ?? 'Admin', at: now);
    for (final k in StaffCheckKind.values) {
      final d = checks.dateOf(k);
      if (d != null && d.isAfter(today)) throw StateError('A check date cannot be in the future.');
      final e = checks.expiryOf(k);
      if (d != null && e != null && e.isBefore(d)) {
        throw StateError('An expiry date cannot be before the date it starts from.');
      }
      if (d != old.dateOf(k) || e != old.expiryOf(k)) recorded[k.key] = by;
    }
    final notes = checks.notes?.trim();
    final saved = StaffChecks(
      startedOn: old.startedOn,
      idSeenOn: checks.idSeenOn,
      reference1On: checks.reference1On,
      reference2On: checks.reference2On,
      teachingTestOn: checks.teachingTestOn,
      policeIssuedOn: checks.policeIssuedOn,
      policeExpiresOn: checks.policeExpiresOn,
      safeguardingTrainedOn: checks.safeguardingTrainedOn,
      safeguardingExpiresOn: checks.safeguardingExpiresOn,
      notes: notes == null || notes.isEmpty ? null : notes,
      recorded: recorded,
    );
    _checks[staffId] = saved;
    return saved;
  }

  /// A demo staff id as the demo person id (modules, sign-in).
  static String? personIdFor(String staffId) => const {
        't1': 'demo-teacher',
        't2': 'demo-teacher-bilal',
        'q1': 'demo-qc',
        'q2': 'demo-qc-usman',
        'c1': 'demo-coordinator',
      }[staffId];

  /// The demo person signed in, as a staff id here.
  static String? get _demoStaffId => switch (DemoWorld.userId) {
        'demo-teacher' => 't1',
        'demo-teacher-bilal' => 't2',
        'demo-qc' => 'q1',
        'demo-qc-usman' => 'q2',
        _ => null,
      };
}

/// Each staff member's sign-in state (Admin, B-120).
final staffAccountsProvider = FutureProvider<Map<String, StaffAccount>>((ref) => ref.watch(adminRepositoryProvider).staffAccounts());

final adminRepositoryProvider = Provider<AdminRepository>((ref) {
  final user = ref.watch(sessionProvider);
  return (user?.demo ?? true) ? DemoAdminRepository() : SupabaseAdminRepository();
});

final dashboardProvider = FutureProvider<Map<String, dynamic>>((ref) => ref.watch(adminRepositoryProvider).dashboard());
final staffProvider = FutureProvider<List<StaffMember>>((ref) => ref.watch(adminRepositoryProvider).staff());
/// R4-12: one staff member's safer-hiring checks, by staff id.
final staffChecksProvider =
    FutureProvider.family<StaffChecks, String>((ref, id) => ref.watch(adminRepositoryProvider).staffChecks(id));
final teamsProvider = FutureProvider<List<TeamInfo>>((ref) => ref.watch(adminRepositoryProvider).teams());
final adjustmentsProvider = FutureProvider.family<List<PayAdjustment>, DateTime>(
    (ref, m) => ref.watch(adminRepositoryProvider).adjustments(m));
final evidenceFlagsProvider =
    FutureProvider.family<List<EvidenceFlag>, DateTime>((ref, m) => ref.watch(adminRepositoryProvider).evidenceFlags(m));
final payrollProvider = FutureProvider.family<List<PayLine>, DateTime>((ref, m) => ref.watch(adminRepositoryProvider).payroll(m));
final plansProvider = FutureProvider<List<Plan>>((ref) => ref.watch(adminRepositoryProvider).plans());
final settingsProvider = FutureProvider<List<SettingItem>>((ref) => ref.watch(adminRepositoryProvider).settings());
final overdueProvider = FutureProvider<List<OverdueFamily>>((ref) => ref.watch(adminRepositoryProvider).overdue());
final myPayProvider = FutureProvider<(List<PayLine>, Map<String, int>)>((ref) => ref.watch(adminRepositoryProvider).myPay());
final moneySummaryProvider = FutureProvider<List<MoneySummary>>((ref) => ref.watch(adminRepositoryProvider).moneySummary());
