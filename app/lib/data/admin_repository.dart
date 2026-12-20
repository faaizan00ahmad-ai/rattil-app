import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/session.dart';

class StaffMember {
  const StaffMember({required this.id, required this.name, required this.role, required this.gender, this.teamName, this.payType, this.payRateCents});
  final String id;
  final String name;
  final String role;
  final String gender;
  final String? teamName;
  final String? payType;
  final int? payRateCents;
}

class TeamInfo {
  const TeamInfo({required this.id, required this.name, required this.teacherName, required this.qcName, required this.teacherGender, required this.learners});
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
  });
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

abstract class AdminRepository {
  Future<Map<String, dynamic>> dashboard();
  Future<List<StaffMember>> staff();
  Future<List<TeamInfo>> teams();
  Future<void> createTeam(String name, String teacherId, String qcId);
  Future<void> inviteStaff({required String email, required String name, required String role, required String gender, required int payRateCents, required String payType});
  Future<List<PayLine>> payroll(DateTime month);
  Future<void> buildPayroll(DateTime month);
  Future<void> approvePayroll(DateTime month);
  Future<List<SettingItem>> settings();
  Future<void> saveSetting(String key, Object value);
  Future<List<OverdueFamily>> overdue();

  /// The signed-in staff member's own pay lines and this month so far.
  Future<(List<PayLine>, Map<String, int>)> myPay();
}

String _monthIso(DateTime m) => DateTime(m.year, m.month).toIso8601String().substring(0, 10);

class SupabaseAdminRepository implements AdminRepository {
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
          ))
      .toList();

  @override
  Future<void> createTeam(String name, String teacherId, String qcId) =>
      _db.from('teams').insert({'name': name, 'teacher_id': teacherId, 'qc_id': qcId});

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
  Future<void> approvePayroll(DateTime month) => _db.rpc('approve_payroll', params: {'p_month': _monthIso(month)});

  @override
  Future<List<SettingItem>> settings() async =>
      (await _db.from('app_settings').select().order('key')).map((r) => SettingItem(r['key'] as String, r['value'])).toList();

  @override
  Future<void> saveSetting(String key, Object value) =>
      _db.from('app_settings').update({'value': value, 'updated_at': DateTime.now().toUtc().toIso8601String()}).eq('key', key);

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
    final now = await _db.from('staff_month_activity').select().eq('month', _monthIso(DateTime.now())).maybeSingle();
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
  final _staff = <StaffMember>[
    const StaffMember(id: 't1', name: 'Qari Hamza', role: 'teacher', gender: 'male', teamName: 'Team Bilal', payType: 'monthly', payRateCents: 25000),
    const StaffMember(id: 't2', name: 'Ustadha Amina', role: 'teacher', gender: 'female', teamName: 'Team Khadija', payType: 'monthly', payRateCents: 25000),
    const StaffMember(id: 'q1', name: 'Usman', role: 'qc', gender: 'male', teamName: 'Team Bilal', payType: 'monthly', payRateCents: 25000),
    const StaffMember(id: 'q2', name: 'Sana', role: 'qc', gender: 'female', teamName: 'Team Khadija', payType: 'monthly', payRateCents: 25000),
    const StaffMember(id: 't3', name: 'Hafiz Imran', role: 'teacher', gender: 'male', payType: 'per_class', payRateCents: 120),
    const StaffMember(id: 'q3', name: 'Ali', role: 'qc', gender: 'male', payType: 'per_class', payRateCents: 120),
  ];
  final _teams = <TeamInfo>[
    const TeamInfo(id: 'tm1', name: 'Team Bilal', teacherName: 'Qari Hamza', qcName: 'Usman', teacherGender: 'male', learners: 4),
    const TeamInfo(id: 'tm2', name: 'Team Khadija', teacherName: 'Ustadha Amina', qcName: 'Sana', teacherGender: 'female', learners: 6),
  ];
  final _settings = <String, Object>{
    'cancel_notice_hours': 12,
    'grace_days': 5,
    'late_after_minutes': 15,
    'makeup_credits_per_month': 2,
    'sibling_discount_pct': 10,
    'payroll_classes_per_month': 220,
    'time_changes_per_month': 2,
  };
  var _payrollStatus = 'none';

  @override
  Future<Map<String, dynamic>> dashboard() async => {
        'active_learners': 10,
        'awaiting_team': 3,
        'paused_learners': 1,
        'classes_today': 9,
        'attendance_pct_30d': 92.5,
        'overdue_families': 1,
        'open_complaints': 1,
        'revenue_this_month': {'GBP': 81000, 'USD': 30000},
        'free_capacity': [
          {'shift': 'UK/Ireland evening', 'teacher_gender': 'female', 'free_slots': 1, 'total_slots': 4},
          {'shift': 'UK/Ireland evening', 'teacher_gender': 'male', 'free_slots': 3, 'total_slots': 4},
        ],
      };

  @override
  Future<List<StaffMember>> staff() async => List.of(_staff);

  @override
  Future<List<TeamInfo>> teams() async => List.of(_teams);

  @override
  Future<void> createTeam(String name, String teacherId, String qcId) async {
    final t = _staff.firstWhere((s) => s.id == teacherId);
    final q = _staff.firstWhere((s) => s.id == qcId);
    _teams.add(TeamInfo(id: 'tm${_teams.length + 1}', name: name, teacherName: t.name, qcName: q.name, teacherGender: t.gender, learners: 0));
  }

  @override
  Future<void> inviteStaff({required String email, required String name, required String role, required String gender, required int payRateCents, required String payType}) async {
    _staff.add(StaffMember(id: 'n${_staff.length}', name: name, role: role, gender: gender, payType: payType, payRateCents: payRateCents));
  }

  @override
  Future<List<PayLine>> payroll(DateTime month) async => _payrollStatus == 'none'
      ? const []
      : [
          for (final s in _staff.where((s) => s.role == 'teacher' || s.role == 'qc'))
            PayLine(
              month: DateTime(month.year, month.month),
              status: _payrollStatus,
              name: s.name,
              role: s.role,
              classesTaken: s.teamName == null ? 0 : 88,
              absences: s.name == 'Usman' ? 2 : 0,
              makeups: 1,
              amountCents: s.teamName == null ? 0 : (s.name == 'Usman' ? 24886 : 25000),
            ),
        ];

  @override
  Future<void> buildPayroll(DateTime month) async {
    if (_payrollStatus == 'approved') throw StateError('Payroll for this month is already approved');
    _payrollStatus = 'draft';
  }

  @override
  Future<void> approvePayroll(DateTime month) async => _payrollStatus = 'approved';

  @override
  Future<List<SettingItem>> settings() async => [for (final e in _settings.entries) SettingItem(e.key, e.value)];

  @override
  Future<void> saveSetting(String key, Object value) async => _settings[key] = value;

  @override
  Future<List<OverdueFamily>> overdue() async =>
      [OverdueFamily(parentName: 'Ahmed family', learners: 'Ibrahim', graceUntil: DateTime.now().add(const Duration(days: 3)))];

  @override
  Future<(List<PayLine>, Map<String, int>)> myPay() async {
    final last = DateTime(DateTime.now().year, DateTime.now().month - 1);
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
final payrollProvider = FutureProvider.family<List<PayLine>, DateTime>((ref, m) => ref.watch(adminRepositoryProvider).payroll(m));
final settingsProvider = FutureProvider<List<SettingItem>>((ref) => ref.watch(adminRepositoryProvider).settings());
final overdueProvider = FutureProvider<List<OverdueFamily>>((ref) => ref.watch(adminRepositoryProvider).overdue());
final myPayProvider = FutureProvider<(List<PayLine>, Map<String, int>)>((ref) => ref.watch(adminRepositoryProvider).myPay());
