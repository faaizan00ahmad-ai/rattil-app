import 'scholars_repository.dart';
import 'package:rattil/core/clock.dart';
import 'demo_attendance.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/domain.dart' show lateAfterMinutes;
import '../core/session.dart';
import 'billing_repository.dart';
import 'catalog.dart';
import 'complaints_repository.dart' show DemoComplaintsRepository;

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
  });
  final String staffId;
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
      );
}

class SettingItem {
  const SettingItem(this.key, this.value);
  final String key;
  final Object? value;
}

class OverdueFamily {
  const OverdueFamily({required this.parentName, required this.learners, this.graceUntil});
  final String parentName;
  final String learners;
  final DateTime? graceUntil;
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
  Future<void> approvePayroll(DateTime month, {bool force = false});
  Future<List<SettingItem>> settings();
  Future<void> saveSetting(String key, Object value);
  Future<List<OverdueFamily>> overdue();

  /// The signed-in staff member's own pay lines and this month so far.
  Future<(List<PayLine>, Map<String, int>)> myPay();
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
  Future<void> approvePayroll(DateTime month, {bool force = false}) =>
      _db.rpc('approve_payroll', params: {'p_month': _monthIso(month), 'p_force': force});

  @override
  Future<List<SettingItem>> settings() async =>
      (await _db.from('app_settings').select().order('key')).map((r) => SettingItem(r['key'] as String, r['value'])).toList();

  @override
  Future<void> saveSetting(String key, Object value) =>
      _db.from('app_settings').update({'value': value, 'updated_at': clock.now().toUtc().toIso8601String()}).eq('key', key);

  @override
  Future<List<OverdueFamily>> overdue() async => (await _db.from('overdue_families').select().order('grace_until'))
      .map((r) => OverdueFamily(
            parentName: r['parent_name'] as String,
            learners: r['learners'] as String? ?? '',
            graceUntil: r['grace_until'] == null ? null : DateTime.parse(r['grace_until'] as String),
          ))
      .toList();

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
      }
    );
  }
}

/// Sample data for demo mode.
class DemoAdminRepository implements AdminRepository {
  /// One class in every month: Usman marked Ustadh Bilal present for
  /// Ibrahim's class, but Bilal never tapped Join and no Meet link was set.
  @override
  Future<List<EvidenceFlag>> evidenceFlags(DateTime month) async => [
        EvidenceFlag(
          sessionId: 'demo-flag-${month.year}-${month.month}',
          startsAt: DateTime.utc(month.year, month.month, 2, 17),
          teamName: 'Team Bilal',
          learner: 'Ibrahim',
          attendee: 'teacher',
          personName: 'Ustadh Bilal',
          mark: 'present',
        ),
      ];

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
  final _settings = <String, Object>{
    'cancel_notice_hours': 12,
    'grace_days': 5,
    'late_after_minutes': lateAfterMinutes, // business rules: Late at 10+ minutes
    'makeup_credits_per_month': 2,
    'sibling_discount_pct': 10,
    'payroll_classes_per_month': 220,
    'time_changes_per_month': 2,
    'report_due_hours': 12,
    'late_start_minutes': 5,
    'team_hold_hours': 48,
    'team_wait_days': 7,
  };
  var _payrollStatus = 'none';

  /// Teams with a learner who asked for a female Teacher or QC (the Khan
  /// children on Team Amina asked for both).
  static const _femaleAsked = {'tm1': (teacher: true, qc: true)};

  @override
  Future<Map<String, dynamic>> dashboard() async => {
        'active_learners': 4,
        'awaiting_team': 1,
        'paused_learners': 0,
        'classes_today': 4,
        'attendance_pct_30d': 92.5,
        'overdue_families': 1,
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

  @override
  Future<List<StaffMember>> staff() async => List.of(_staff);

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
    _teams[i] = TeamInfo(id: old.id, name: name.trim().isEmpty ? old.name : name.trim(), teacherName: t.name, qcName: q.name,
        teacherGender: t.gender, learners: old.learners, teacherId: t.id, qcId: q.id);
  }

  @override
  Future<void> createTeam(String name, String teacherId, String qcId) async {
    final t = _staff.firstWhere((s) => s.id == teacherId);
    final q = _staff.firstWhere((s) => s.id == qcId);
    _teams.add(TeamInfo(id: 'tm${_teams.length + 1}', name: name, teacherName: t.name, qcName: q.name, teacherGender: t.gender, learners: 0, teacherId: t.id, qcId: q.id));
  }

  @override
  Future<void> inviteStaff({required String email, required String name, required String role, required String gender, required int payRateCents, required String payType}) async {
    // A scholar is not paid staff: they appear under Settings, Scholars.
    if (role == 'scholar') {
      DemoScholarStore.scholars.add(Scholar(id: 'demo-scholar-${DemoScholarStore.scholars.length + 1}', name: name, gender: gender));
      return;
    }
    _staff.add(StaffMember(id: 'n${_staff.length}', name: name, role: role, gender: gender, payType: payType, payRateCents: payRateCents));
  }

  // Sample attendance this month: Usman missed 2 classes and made up 1.
  static const _activity = {'t1': (66, 0, 1), 't2': (22, 0, 0), 'q1': (66, 0, 1), 'q2': (20, 2, 1)};
  final _adjustments = <PayAdjustment>[];
  List<PayLine> _lines = const [];

  @override
  Future<List<PayLine>> payroll(DateTime month) async => List.of(_lines);

  @override
  Future<void> buildPayroll(DateTime month) async {
    if (_payrollStatus == 'approved') throw StateError('Payroll for this month is already approved');
    _payrollStatus = 'draft';
    final classesPerMonth = _settings['payroll_classes_per_month'] as int;
    _lines = [
      for (final s in _staff.where((s) => s.isPaidStaff))
        () {
          final (taken, absences, makeups) = _activity[s.id] ?? (0, 0, 0);
          final adj = _adjustments.where((a) => a.staffId == s.id).fold<int>(0, (t, a) => t + a.amountCents);
          final pay = computePay(
            pay: StaffPay(payType: s.payType!, rateCents: s.payRateCents!, classesPerMonth: s.classesPerMonth,
                absenceDeductionCents: s.absenceDeductionCents),
            classesTaken: taken, absences: absences, makeups: makeups, adjustmentCents: adj,
            defaultClassesPerMonth: classesPerMonth,
          );
          return PayLine(month: DateTime(month.year, month.month), status: 'draft', name: s.name, role: s.role,
              classesTaken: taken, absences: absences, makeups: makeups, amountCents: pay.total, staffId: s.id,
              baseCents: pay.base, deductionCents: pay.deduction, adjustmentCents: adj);
        }(),
    ];
  }

  @override
  Future<void> setStaffPay(String staffId, StaffPay pay) async {
    final i = _staff.indexWhere((s) => s.id == staffId);
    _staff[i] = _staff[i].withPay(pay);
  }

  @override
  Future<List<PayAdjustment>> adjustments(DateTime month) async => List.of(_adjustments);

  @override
  Future<void> addAdjustment(DateTime month, String staffId, int amountCents, String note) async {
    if (_payrollStatus == 'approved') throw StateError('Payroll for this month is already approved');
    _adjustments.add(PayAdjustment(id: 'a${_adjustments.length}', staffId: staffId, amountCents: amountCents, note: note));
  }

  @override
  Future<void> removeAdjustment(String id) async {
    if (_payrollStatus == 'approved') throw StateError('Payroll for this month is already approved');
    _adjustments.removeWhere((a) => a.id == id);
  }

  @override
  Future<void> approvePayroll(DateTime month, {bool force = false}) async {
    if (!force && DemoAttendanceMonths.submittedAt(DateTime.utc(month.year, month.month)) == null &&
        DemoAttendanceMonths.submittedAt(month) == null) {
      throw StateError('Attendance not submitted yet: Team Amina');
    }
    _payrollStatus = 'approved';
    _lines = [
      for (final l in _lines)
        PayLine(month: l.month, status: 'approved', name: l.name, role: l.role, classesTaken: l.classesTaken,
            absences: l.absences, makeups: l.makeups, amountCents: l.amountCents, staffId: l.staffId,
            baseCents: l.baseCents, deductionCents: l.deductionCents, adjustmentCents: l.adjustmentCents),
    ];
  }

  @override
  Future<List<SettingItem>> settings() async => [for (final e in _settings.entries) SettingItem(e.key, e.value)];

  @override
  Future<void> saveSetting(String key, Object value) async => _settings[key] = value;

  @override
  Future<List<OverdueFamily>> overdue() async =>
      [OverdueFamily(parentName: 'Rahman family', learners: 'Ibrahim, Zaid', graceUntil: clock.now().add(const Duration(days: 3)))];

  @override
  Future<(List<PayLine>, Map<String, int>)> myPay() async {
    final last = DateTime(clock.now().year, clock.now().month - 1);
    return (
      [PayLine(month: last, status: 'approved', name: 'You', role: 'teacher', classesTaken: 90, absences: 1, makeups: 1, amountCents: 25000)],
      {'classes_taken': 42, 'absences': 0, 'makeups': 1}
    );
  }
}

final adminRepositoryProvider = Provider<AdminRepository>((ref) {
  final user = ref.watch(sessionProvider);
  return (user?.demo ?? true) ? DemoAdminRepository() : SupabaseAdminRepository();
});

final dashboardProvider = FutureProvider<Map<String, dynamic>>((ref) => ref.watch(adminRepositoryProvider).dashboard());
final staffProvider = FutureProvider<List<StaffMember>>((ref) => ref.watch(adminRepositoryProvider).staff());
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
