import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/clock.dart';
import '../core/demo_people.dart';
import '../core/session.dart';
import 'notifications_repository.dart';

/// B-026: one safeguarding concern, as the lead and deputy read it.
class Concern {
  const Concern({
    required this.id,
    required this.what,
    required this.createdAt,
    this.reporterName = '',
    this.reporterRole = '',
    this.learnerName,
    this.happened = '',
    this.source = 'app',
    this.context = const {},
  });
  final String id;
  final String what;
  final DateTime createdAt;
  final String reporterName;
  final String reporterRole;
  final String? learnerName;
  final String happened;
  final String source;
  final Map<String, dynamic> context;

  /// Where it was reported from, in words.
  String get sourceLabel => switch (source) {
        'qc_today' => 'QC, class card',
        'teacher_class' => 'Teacher, class card',
        'chat' => 'Messages',
        'learner' => 'Learner app',
        'scholar_call' => 'Scholar call',
        'reader' => 'Reading app',
        _ => 'App',
      };

  factory Concern.fromJson(Map<String, dynamic> j) => Concern(
        id: j['id'] as String,
        what: j['what'] as String? ?? '',
        createdAt: DateTime.parse(j['created_at'] as String),
        reporterName: j['reporter_name'] as String? ?? '',
        reporterRole: j['reporter_role'] as String? ?? '',
        learnerName: j['learner_name'] as String?,
        happened: j['happened'] as String? ?? '',
        source: j['source'] as String? ?? 'app',
        context: Map<String, dynamic>.from(j['context'] as Map? ?? const {}),
      );
}

/// Who the lead and deputy are, and whether the signed-in person is one.
class SafeguardingStatus {
  const SafeguardingStatus({
    required this.leadNamed,
    required this.isLead,
    this.leadId,
    this.deputyId,
    this.leadName,
    this.deputyName,
  });
  final bool leadNamed;
  final bool isLead;

  /// Only filled for the Admin.
  final String? leadId;
  final String? deputyId;
  final String? leadName;
  final String? deputyName;

  factory SafeguardingStatus.fromJson(Map<String, dynamic> j) => SafeguardingStatus(
        leadNamed: j['lead_named'] == true,
        isLead: j['is_lead'] == true,
        leadId: j['lead_id'] as String?,
        deputyId: j['deputy_id'] as String?,
        leadName: j['lead_name'] as String?,
        deputyName: j['deputy_name'] as String?,
      );
}

/// What the reporter sees after sending.
const concernSentMessage = 'Sent to the safeguarding lead';

/// The lead's notification (on a lock screen, so it names no learner).
const concernNoticeTitle = 'New safeguarding concern';
const noLeadNoticeTitle = 'A concern was reported. Name a safeguarding lead in Settings.';

abstract class SafeguardingRepository {
  /// Anyone signed in. [source] says where the button was.
  Future<void> report({
    required String what,
    String happened = '',
    String? studentId,
    String? learnerName,
    String source = 'app',
    Map<String, dynamic> context = const {},
  });

  /// The lead and deputy: every concern. Everyone else: none.
  Future<List<Concern>> concerns();
  Future<SafeguardingStatus> status();

  /// The Admin names the lead and the deputy (null clears).
  Future<void> setLeads(String? leadId, String? deputyId);
}

class SupabaseSafeguardingRepository implements SafeguardingRepository {
  SupabaseClient get _db => Supabase.instance.client;

  @override
  Future<void> report({
    required String what,
    String happened = '',
    String? studentId,
    String? learnerName,
    String source = 'app',
    Map<String, dynamic> context = const {},
  }) =>
      _db.rpc('report_concern', params: {
        'p_what': what,
        'p_happened': happened,
        'p_student_id': studentId,
        'p_learner_name': learnerName,
        'p_source': source,
        'p_context': context,
      });

  @override
  Future<List<Concern>> concerns() async => [
        for (final r in (await _db.rpc('safeguarding_concerns_list') as List).cast<Map>())
          Concern.fromJson(Map<String, dynamic>.from(r)),
      ];

  @override
  Future<SafeguardingStatus> status() async =>
      SafeguardingStatus.fromJson(Map<String, dynamic>.from(await _db.rpc('safeguarding_status') as Map));

  @override
  Future<void> setLeads(String? leadId, String? deputyId) =>
      _db.rpc('admin_set_safeguarding_leads', params: {'p_lead_id': leadId, 'p_deputy_id': deputyId});
}

/// Demo: the demo Admin is the named lead (as in the demo data), no deputy.
class DemoSafeguardingStore {
  static String? leadId = 'demo-admin';
  static String? deputyId;
  static final concerns = <Concern>[];
  static var _n = 0;

  static void resetForTests() {
    leadId = 'demo-admin';
    deputyId = null;
    concerns.clear();
  }

  static bool isLead(String? userId) => userId != null && (userId == leadId || userId == deputyId);

  static void add(Concern c) {
    concerns.insert(0, c);
    final leads = [?leadId, ?deputyId];
    if (leads.isEmpty) {
      DemoNotificationsRepository.addFor('demo-admin', kind: 'safeguarding', title: noLeadNoticeTitle,
          body: 'Only the named lead and deputy can read concerns.');
    }
    for (final id in leads) {
      DemoNotificationsRepository.addFor(id, kind: 'safeguarding', title: concernNoticeTitle,
          body: 'Open Safeguarding in Rattil to read it.');
    }
  }

  static String nextId() => 'demo-concern-${_n++}';
}

class DemoSafeguardingRepository implements SafeguardingRepository {
  DemoSafeguardingRepository({this.userId, this.userName = '', this.role = ''});
  final String? userId;
  final String userName;
  final String role;

  @override
  Future<void> report({
    required String what,
    String happened = '',
    String? studentId,
    String? learnerName,
    String source = 'app',
    Map<String, dynamic> context = const {},
  }) async {
    if (what.trim().isEmpty || what.length > 4000) throw StateError('Write what you saw or heard (up to 4000 characters)');
    if (happened.length > 200) throw StateError('Keep "when" short (up to 200 characters)');
    DemoSafeguardingStore.add(Concern(
      id: DemoSafeguardingStore.nextId(),
      what: what.trim(),
      happened: happened.trim(),
      createdAt: clock.now().toUtc(),
      reporterName: userName,
      reporterRole: role,
      learnerName: (learnerName ?? '').trim().isEmpty ? null : learnerName!.trim(),
      source: source,
      context: context,
    ));
  }

  @override
  Future<List<Concern>> concerns() async =>
      DemoSafeguardingStore.isLead(userId) ? List.of(DemoSafeguardingStore.concerns) : const [];

  @override
  Future<SafeguardingStatus> status() async {
    String? name(String? id) => id == null ? null : demoPersonById(id)?.name;
    final admin = role == 'admin';
    return SafeguardingStatus(
      leadNamed: DemoSafeguardingStore.leadId != null,
      isLead: DemoSafeguardingStore.isLead(userId),
      leadId: admin ? DemoSafeguardingStore.leadId : null,
      deputyId: admin ? DemoSafeguardingStore.deputyId : null,
      leadName: name(DemoSafeguardingStore.leadId),
      deputyName: name(DemoSafeguardingStore.deputyId),
    );
  }

  @override
  Future<void> setLeads(String? leadId, String? deputyId) async {
    if (role != 'admin') throw StateError('Only the Admin names the safeguarding lead');
    if (leadId == null && deputyId != null) throw StateError('Name the lead first');
    if (leadId != null && leadId == deputyId) throw StateError('The lead and the deputy must be two different people');
    DemoSafeguardingStore.leadId = leadId;
    DemoSafeguardingStore.deputyId = deputyId;
  }
}

final safeguardingRepositoryProvider = Provider<SafeguardingRepository>((ref) {
  final user = ref.watch(sessionProvider);
  return (user?.demo ?? true)
      ? DemoSafeguardingRepository(userId: user?.id, userName: user?.name ?? '', role: user?.role.name ?? '')
      : SupabaseSafeguardingRepository();
});

final safeguardingStatusProvider =
    FutureProvider<SafeguardingStatus>((ref) => ref.watch(safeguardingRepositoryProvider).status());
final concernsProvider = FutureProvider<List<Concern>>((ref) => ref.watch(safeguardingRepositoryProvider).concerns());

/// The demo people who can be named lead or deputy (staff).
List<DemoPerson> get demoStaffForLead => [
      for (final p in demoPeople)
        if (const {'admin', 'coordinator', 'qc', 'teacher'}.contains(p.role.name)) p,
    ];
