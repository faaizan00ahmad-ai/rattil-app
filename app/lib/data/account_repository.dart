import 'package:rattil/core/clock.dart';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/demo_people.dart';
import '../core/formats.dart';
import '../core/session.dart';
import 'billing_repository.dart';
import 'catalog.dart';
import 'classes_repository.dart' show DemoClassChanges;
import 'coordinator_repository.dart' show DemoCoordinatorRepository;
import 'consents_repository.dart';
import 'notifications_repository.dart';
import 'sample_data.dart';
import 'modules_repository.dart';
import 'scholars_repository.dart';

/// A parent's learner with class time and changes left (`my_learners`).
class MyLearner {
  const MyLearner({
    required this.studentId,
    required this.enrollmentId,
    required this.fullName,
    required this.course,
    required this.status,
    this.nextSlotStart,
    required this.timeChangesLeft,
    this.teamHeldUntil,
  });

  final String studentId;
  final String enrollmentId;
  final String fullName;
  final String course;
  final String status; // awaiting_team | active | paused
  final DateTime? nextSlotStart;
  final int timeChangesLeft;

  /// B-013: a team is held for this learner until then, waiting for payment.
  final DateTime? teamHeldUntil;

  bool get isActive => status == 'active';
  bool get isHeld => status == 'awaiting_team' && teamHeldUntil != null;
  bool get isWaiting => status == 'awaiting_team' && teamHeldUntil == null;

  factory MyLearner.fromJson(Map<String, dynamic> j) => MyLearner(
        studentId: j['student_id'] as String,
        enrollmentId: j['enrollment_id'] as String,
        fullName: j['full_name'] as String,
        course: j['course'] as String,
        status: j['enrollment_status'] as String,
        nextSlotStart: j['next_slot_start'] == null ? null : DateTime.parse(j['next_slot_start'] as String),
        timeChangesLeft: (j['time_changes_left'] as num?)?.toInt() ?? 0,
        teamHeldUntil: j['team_held_until'] == null ? null : DateTime.parse(j['team_held_until'] as String),
      );

  MyLearner copyWith({DateTime? nextSlotStart, int? timeChangesLeft}) => MyLearner(
        studentId: studentId,
        enrollmentId: enrollmentId,
        fullName: fullName,
        course: course,
        status: status,
        nextSlotStart: nextSlotStart ?? this.nextSlotStart,
        timeChangesLeft: timeChangesLeft ?? this.timeChangesLeft,
        teamHeldUntil: teamHeldUntil,
      );
}

class SlotChoice {
  const SlotChoice({required this.slotId, required this.nextStart, required this.sameTeam});
  final String slotId;
  final DateTime nextStart;
  final bool sameTeam;
}

class RequestItem {
  const RequestItem({
    required this.id,
    required this.type,
    required this.status,
    required this.createdAt,
    this.details,
    this.resolution,
    this.studentName,
  });

  final String id;
  final String type;
  final String status;
  final DateTime createdAt;
  final String? details;
  final String? resolution;
  final String? studentName;

  factory RequestItem.fromJson(Map<String, dynamic> j) => RequestItem(
        id: j['id'] as String,
        type: j['type'] as String,
        status: j['status'] as String,
        createdAt: DateTime.parse(j['created_at'] as String),
        details: j['details'] as String?,
        resolution: j['resolution'] as String?,
        studentName: j['student_name'] as String?,
      );
}

class MakeupCredit {
  const MakeupCredit({required this.id, required this.studentName, required this.expiresAt, this.reason = '', this.enrollmentId});
  final String id;
  final String studentName;
  final DateTime expiresAt;

  /// Why it was given: parent_cancelled, or academy_* (B-037: the academy
  /// cancelled or missed the class).
  final String reason;
  final String? enrollmentId;

  bool get fromAcademy => reason.startsWith('academy_');

  @override
  bool operator ==(Object other) => other is MakeupCredit && other.id == id && other.expiresAt == expiresAt;

  @override
  int get hashCode => Object.hash(id, expiresAt);
}

abstract class AccountRepository {
  Future<List<MyLearner>> learners();
  Future<List<SlotChoice>> availableSlots(String enrollmentId);
  Future<void> changeTime(String enrollmentId, String slotId);

  /// Returns 'makeup_credit' or 'counts_as_taken'.
  Future<String> cancelClass(String sessionId, String reason);
  Future<void> raiseComplaint(String studentId, String details);
  Future<List<RequestItem>> requests({String? type});
  Future<void> handleRequest(String id, String status, String resolution);
  Future<List<MakeupCredit>> openCredits();
  Future<void> bookMakeup(String creditId, DateTime startsAt);

  /// Everything held about this family, as readable JSON.
  Future<String> exportMyData();

  /// Cancels billing and erases the family and the login. Cannot be undone.
  Future<void> deleteAccount();

  /// Learner id → their own login's username (null if none yet).
  Future<Map<String, String?>> learnerLogins();

  /// Creates the learner's login, or sets a new PIN. Returns the username.
  Future<String> setLearnerPin(String studentId, String pin);
}

class SupabaseAccountRepository implements AccountRepository {
  SupabaseClient get _db => Supabase.instance.client;

  @override
  Future<String> exportMyData() async =>
      const JsonEncoder.withIndent('  ').convert(await _db.rpc('export_my_data'));

  @override
  Future<Map<String, String?>> learnerLogins() async => {
        for (final r in await _db.from('learner_logins').select('student_id, login_username'))
          r['student_id'] as String: r['login_username'] as String?,
      };

  @override
  Future<String> setLearnerPin(String studentId, String pin) async {
    final res = await _db.functions.invoke('learner-login', method: HttpMethod.post, body: {'student_id': studentId, 'pin': pin});
    final username = (res.data as Map?)?['username'];
    if (username is! String) throw StateError('Could not set up the login. Please try again.');
    return username;
  }

  @override
  Future<void> deleteAccount() async {
    final res = await _db.functions.invoke('delete-account', method: HttpMethod.post, body: {'confirm': 'DELETE'});
    if ((res.data as Map?)?['deleted'] != true) throw StateError('The account was not deleted. Please try again.');
  }

  @override
  Future<List<MyLearner>> learners() async =>
      (await _db.from('my_learners').select().order('full_name')).map(MyLearner.fromJson).toList();

  @override
  Future<List<SlotChoice>> availableSlots(String enrollmentId) async {
    final rows = await _db.rpc('available_slots', params: {'p_enrollment_id': enrollmentId}) as List;
    return rows
        .cast<Map<String, dynamic>>()
        .map((r) => SlotChoice(
              slotId: r['slot_id'] as String,
              nextStart: DateTime.parse(r['next_start_at'] as String),
              sameTeam: r['same_team'] as bool? ?? false,
            ))
        .toList();
  }

  @override
  Future<void> changeTime(String enrollmentId, String slotId) =>
      _db.rpc('change_class_time', params: {'p_enrollment_id': enrollmentId, 'p_slot_id': slotId});

  @override
  Future<String> cancelClass(String sessionId, String reason) async =>
      await _db.rpc('cancel_class', params: {'p_session_id': sessionId, 'p_reason': reason}) as String;

  @override
  Future<void> raiseComplaint(String studentId, String details) =>
      _db.rpc('raise_complaint', params: {'p_student_id': studentId, 'p_details': details});

  @override
  Future<List<RequestItem>> requests({String? type}) async {
    var q = _db.from('request_inbox').select();
    if (type != null) q = q.eq('type', type);
    return (await q.order('created_at', ascending: false).limit(100)).map(RequestItem.fromJson).toList();
  }

  @override
  Future<void> handleRequest(String id, String status, String resolution) =>
      _db.rpc('handle_request', params: {'p_request_id': id, 'p_status': status, 'p_resolution': resolution});

  @override
  Future<List<MakeupCredit>> openCredits() async => (await _db.from('open_makeup_credits').select().order('expires_at'))
      .map((r) => MakeupCredit(
            id: r['id'] as String,
            studentName: r['full_name'] as String,
            expiresAt: DateTime.parse(r['expires_at'] as String),
            reason: r['reason'] as String? ?? '',
            enrollmentId: r['enrollment_id'] as String?,
          ))
      .toList();

  @override
  Future<void> bookMakeup(String creditId, DateTime startsAt) =>
      _db.rpc('book_makeup', params: {'p_credit_id': creditId, 'p_starts_at': startsAt.toUtc().toIso8601String()});
}

/// In-memory version for demo mode. Mirrors the server's rules.
class DemoAccountRepository implements AccountRepository {
  @override
  Future<String> exportMyData() async => const JsonEncoder.withIndent('  ').convert({
        'note': 'Demo mode: sample data only',
        'learners': [for (final l in _learners) {'full_name': l.fullName, 'course': l.course, 'status': l.status}],
        'consents': [
          for (final c in DemoConsentStore.forParent(DemoWorld.userId))
            {
              'learner': c.learner,
              'kind': c.kind,
              'policy_version': c.policyVersion,
              'app_version': c.appVersion,
              'given_at': c.givenAt.toIso8601String(),
              'withdrawn_at': c.withdrawnAt?.toIso8601String(),
            },
        ],
        // QA-R3-11: the notices are part of the record the family keeps.
        'notices': [
          for (final n in DemoBillingStore.noticesFor(DemoWorld.family).reversed)
            {'kind': n.kind, 'title': n.title, 'body': n.body, 'created_at': n.createdAt.toIso8601String()},
        ],
      });

  /// The demo person's calls and questions go with them; a scholar with a
  /// booked call is told (QA-R2-13).
  @override
  Future<void> deleteAccount() async {
    final id = DemoWorld.userId;
    if (id != null) DemoScholarStore.forgetCaller(id);
  }

  final _logins = <String, String?>{};

  @override
  Future<Map<String, String?>> learnerLogins() async => Map.of(_logins);

  @override
  Future<String> setLearnerPin(String studentId, String pin) async {
    DemoModuleStore.requireCurrent('parent_learner_logins');
    final name = _learners.firstWhere((l) => l.studentId == studentId).fullName.toLowerCase().replaceAll(RegExp('[^a-z]'), '');
    return _logins[studentId] ??= '${name}4821';
  }

  final _learners = DemoWorld.isNewFamily
      ? _newFamilyLearners()
      : DemoWorld.family == 'rahman'
      ? <MyLearner>[
          MyLearner(studentId: 'demo-Ibrahim', enrollmentId: 'demo-en-i', fullName: 'Ibrahim', course: 'nazra',
              status: 'active', nextSlotStart: nextWeekdayUtc(15, 15), timeChangesLeft: 2),
          const MyLearner(studentId: 'demo-Zaid', enrollmentId: 'demo-e1', fullName: 'Zaid', course: 'noorani_qaida',
              status: 'awaiting_team', timeChangesLeft: 2),
        ]
      : <MyLearner>[
    MyLearner(studentId: 'demo-Aisha', enrollmentId: 'demo-en-a', fullName: 'Aisha', course: 'noorani_qaida',
        status: 'active', nextSlotStart: nextWeekdayUtc(16, 0), timeChangesLeft: 2),
    MyLearner(studentId: 'demo-Yusuf', enrollmentId: 'demo-en-y', fullName: 'Yusuf', course: 'nazra',
        status: 'active', nextSlotStart: nextWeekdayUtc(16, 45), timeChangesLeft: 2),
    MyLearner(studentId: 'demo-Maryam', enrollmentId: 'demo-en-m', fullName: 'Maryam', course: 'tajweed',
        status: 'active', nextSlotStart: nextWeekdayUtc(17, 30), timeChangesLeft: 2),
  ];
  /// A family that signed up in this demo run (B-241): the learners it gave
  /// consent for at onboarding, all waiting for a team.
  static List<MyLearner> _newFamilyLearners() => [
        for (final name in {for (final c in DemoConsentStore.forParent(DemoWorld.userId)) c.learner})
          MyLearner(studentId: 'demo-new-$name', enrollmentId: 'demo-new-en-$name', fullName: name, course: '',
              status: 'awaiting_team', timeChangesLeft: 2),
      ];

  final _requests = DemoWorld.family != 'khan' ? <RequestItem>[] : <RequestItem>[
    RequestItem(id: 'demo-r1', type: 'complaint', status: 'open', studentName: 'Maryam',
        details: 'The class started 10 minutes late twice this week.', createdAt: clock.now().subtract(const Duration(hours: 3))),
  ];
  final _credits = DemoWorld.family != 'khan' ? <MakeupCredit>[] : <MakeupCredit>[
    MakeupCredit(id: 'demo-c1', studentName: 'Maryam', expiresAt: clock.now().add(const Duration(days: 9)), reason: 'parent_cancelled'),
  ];
  var _cancels = 0;

  @override
  Future<List<MyLearner>> learners() async => [
        for (final l in _learners)
          // Zaid follows the demo hold and payment (B-013, DemoBillingStore).
          if (l.studentId == 'demo-Zaid')
            MyLearner(
              studentId: l.studentId, enrollmentId: l.enrollmentId, fullName: l.fullName, course: l.course,
              status: DemoBillingStore.zaid == 'active' ? 'active' : 'awaiting_team',
              nextSlotStart: DemoBillingStore.zaid == 'waiting' ? null : nextWeekdayUtc(17, 0),
              timeChangesLeft: l.timeChangesLeft,
              teamHeldUntil: DemoBillingStore.zaid == 'held' ? DemoBillingStore.zaidHeldUntil : null,
            )
          else
            l,
      ];

  @override
  Future<List<SlotChoice>> availableSlots(String enrollmentId) async => [
        for (final h in const [17, 18, 19]) SlotChoice(slotId: 'slot-uk-$h', nextStart: nextWeekdayUtc(h, 0), sameTeam: h != 19),
      ];

  @override
  Future<void> changeTime(String enrollmentId, String slotId) async {
    DemoModuleStore.requireCurrent('parent_change_time');
    final i = _learners.indexWhere((l) => l.enrollmentId == enrollmentId);
    final l = _learners[i];
    if (l.timeChangesLeft == 0) throw StateError('No time changes left this month. Ask the coordinator.');
    final hour = int.parse(slotId.split('-').last);
    _learners[i] = l.copyWith(nextSlotStart: nextWeekdayUtc(hour, 0), timeChangesLeft: l.timeChangesLeft - 1);
    // B-158: the team is told.
    _tellTeam('time_change', 'Class time changed',
        '${l.fullName}\'s classes move to weekdays at ${localTime(nextWeekdayUtc(hour, 0))}.');
  }

  /// A notice for the family's Teacher and QC (the demo's notify_team).
  static void _tellTeam(String kind, String title, String body) {
    final bilal = DemoWorld.isBilal || DemoWorld.family == 'rahman';
    for (final id in [bilal ? 'demo-teacher-bilal' : 'demo-teacher', bilal ? 'demo-qc-usman' : 'demo-qc']) {
      DemoNotificationsRepository.addFor(id, kind: kind, title: title, body: body);
    }
  }

  @override
  Future<String> cancelClass(String sessionId, String reason) async {
    DemoModuleStore.requireCurrent('parent_cancel_class');
    final result = ++_cancels <= 2 ? 'makeup_credit' : 'counts_as_taken';
    // B-144: the class stays on the timetable, greyed, with the outcome.
    DemoClassChanges.cancelled[sessionId] = result;
    // B-158: the team is told, and the notice opens the class.
    final now = clock.now();
    final c = SampleData.classesBetween(now, now.add(const Duration(days: 35))).where((c) => c.id == sessionId).firstOrNull;
    final what = c == null ? 'A class' : '${c.studentName}\'s class on ${dateTime(c.startsAt)}';
    _tellTeam('class_cancelled', 'Class cancelled by the family',
        '$what was cancelled. ${result == 'makeup_credit' ? 'A makeup class will be booked.' : 'Late cancellation: the class counts as taken.'}');
    return result;
  }

  @override
  Future<void> raiseComplaint(String studentId, String details) async {
    DemoModuleStore.requireCurrent('parent_complaints');
    _requests.insert(0, RequestItem(id: 'demo-r${_requests.length + 1}', type: 'complaint', status: 'open',
        studentName: studentId.replaceFirst('demo-', ''), details: details, createdAt: clock.now()));
  }

  @override
  Future<List<RequestItem>> requests({String? type}) async => _requests.where((r) => type == null || r.type == type).toList();

  @override
  Future<void> handleRequest(String id, String status, String resolution) async {
    final i = _requests.indexWhere((r) => r.id == id);
    final r = _requests[i];
    _requests[i] = RequestItem(id: r.id, type: r.type, status: status, studentName: r.studentName,
        details: r.details, resolution: resolution, createdAt: r.createdAt);
  }

  @override
  Future<List<MakeupCredit>> openCredits() async {
    final now = clock.now();
    // B-037: the free makeups the academy owes (Cancel by academy). A
    // family sees its own learners' only; the office sees them all.
    final mine = {for (final l in _learners) l.fullName};
    final office = DemoWorld.userId == null || !DemoWorld.userId!.startsWith('demo-parent');
    return [
      ..._credits,
      for (final k in DemoClassChanges.academyCredits)
        if (k.expiresAt.isAfter(now) && (office || mine.contains(k.studentName)))
          MakeupCredit(id: k.id, studentName: k.studentName, expiresAt: k.expiresAt, reason: 'academy_cancelled'),
    ]..sort((a, b) => a.expiresAt.compareTo(b.expiresAt));
  }

  @override
  Future<void> bookMakeup(String creditId, DateTime startsAt) async {
    final c = (await openCredits()).firstWhere((c) => c.id == creditId);
    // As book_makeup: no past times, no clashes; the family and team are told (B-173).
    DemoCoordinatorRepository.book(creditId, startsAt, c.expiresAt);
    _credits.removeWhere((x) => x.id == creditId);
    DemoClassChanges.academyCredits.removeWhere((x) => x.id == creditId);
  }
}

final accountRepositoryProvider = Provider<AccountRepository>((ref) {
  final user = ref.watch(sessionProvider);
  return (user?.demo ?? true) ? DemoAccountRepository() : SupabaseAccountRepository();
});

final myLearnersProvider = FutureProvider<List<MyLearner>>((ref) => ref.watch(accountRepositoryProvider).learners());

final learnerLoginsProvider = FutureProvider<Map<String, String?>>((ref) => ref.watch(accountRepositoryProvider).learnerLogins());
final requestsProvider = FutureProvider.family<List<RequestItem>, String?>(
    (ref, type) => ref.watch(accountRepositoryProvider).requests(type: type));
final makeupCreditsProvider = FutureProvider<List<MakeupCredit>>((ref) => ref.watch(accountRepositoryProvider).openCredits());
