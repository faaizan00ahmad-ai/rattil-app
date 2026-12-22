import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:rattil/core/clock.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/demo_people.dart';
import '../core/roles.dart';
import '../core/session.dart';
import 'catalog.dart';

/// The kinds of consent the server stores (B-010). `express_start` is asked
/// for on the payment summary (B-020); `contract_summary` is the time the
/// parent tapped Agree and pay (B-017) and is a record, not withdrawable.
abstract final class ConsentKind {
  static const dataProcessing = 'data_processing';
  static const recording = 'recording';
  static const expressStart = 'express_start';
  static const contractSummary = 'contract_summary';
  static const all = [dataProcessing, recording, expressStart, contractSummary];

  /// Records of an agreement, not consents that can be taken back. The start
  /// choice is changed on the payment summary before paying, and is kept as
  /// a record once paid under (QA-R3-12).
  static bool canWithdraw(String kind) => kind != contractSummary && kind != expressStart;

  static String label(String kind) => switch (kind) {
        dataProcessing => 'Terms, privacy and use of details',
        recording => 'Class recordings',
        expressStart => 'Start classes within 14 days',
        contractSummary => 'Payment summary agreed',
        _ => kind,
      };
}

/// One consent a parent gave for a learner.
class Consent {
  const Consent({
    required this.id,
    required this.learner,
    required this.kind,
    required this.policyVersion,
    required this.givenAt,
    this.family = '',
    this.appVersion,
    this.withdrawnAt,
  });

  final String id;
  final String learner;

  /// The parent's name (the office's view).
  final String family;
  final String kind;
  final String policyVersion;
  final String? appVersion;
  final DateTime givenAt;
  final DateTime? withdrawnAt;

  bool get live => withdrawnAt == null;

  factory Consent.fromJson(Map<String, dynamic> j) => Consent(
        id: j['id'] as String,
        learner: (j['learner'] ?? j['full_name'] ?? '') as String,
        family: j['family'] as String? ?? '',
        kind: j['kind'] as String,
        policyVersion: j['policy_version'] as String? ?? '',
        appVersion: j['app_version'] as String?,
        givenAt: DateTime.parse(j['given_at'] as String).toUtc(),
        withdrawnAt: j['withdrawn_at'] == null ? null : DateTime.parse(j['withdrawn_at'] as String).toUtc(),
      );

  Consent withdrawn(DateTime at) => Consent(
      id: id, learner: learner, family: family, kind: kind, policyVersion: policyVersion, appVersion: appVersion,
      givenAt: givenAt, withdrawnAt: at);
}

abstract class ConsentsRepository {
  /// The signed-in parent's family's consents.
  Future<List<Consent>> mine();

  /// Every learner's consents (Admin and Coordinator).
  Future<List<Consent>> all();

  /// Withdraws one. Recording: the learner's add-on is turned off. Data
  /// processing: the Admins are told, to contact the family.
  Future<void> withdraw(String id);
}

class SupabaseConsentsRepository implements ConsentsRepository {
  SupabaseClient get _db => Supabase.instance.client;

  @override
  Future<List<Consent>> mine() async => [
        for (final r in await _db
            .from('consents')
            .select('id, kind, policy_version, app_version, given_at, withdrawn_at, students(full_name)')
            .order('given_at'))
          Consent.fromJson({...r, 'learner': (r['students'] as Map?)?['full_name']}),
      ];

  @override
  Future<List<Consent>> all() async =>
      [for (final r in await _db.rpc('consent_records') as List) Consent.fromJson(Map<String, dynamic>.from(r as Map))];

  @override
  Future<void> withdraw(String id) => _db.rpc('withdraw_consent', params: {'p_consent_id': id});
}

/// Demo mode: the demo families agreed at sign-up; a parent who signs up in
/// the demo adds theirs. Kept for the whole app run.
class DemoConsentStore {
  static final _records = <(String parentId, Consent)>[];
  static var _seeded = false;
  static var _next = 0;

  static void resetForTests() {
    _records.clear();
    _seeded = false;
    _next = 0;
  }

  static void _seed() {
    if (_seeded) return;
    _seeded = true;
    final at = clock.now().toUtc().subtract(const Duration(days: 10));
    for (final p in demoPeople.where((p) => p.role == AppRole.learner)) {
      final parent = demoPeople.firstWhere((x) => x.role == AppRole.parent && x.family == p.family);
      _add(parent.id, parent.name, p.name, ConsentKind.dataProcessing, at, 'demo');
    }
  }

  static void _add(String parentId, String family, String learner, String kind, DateTime at, String? appVersion) {
    _records.add((
      parentId,
      Consent(id: 'demo-consent-${_next++}', learner: learner, family: family, kind: kind,
          policyVersion: demoPolicyVersion, appVersion: appVersion, givenAt: at),
    ));
  }

  /// Onboarding in the demo: data processing for every learner, recording
  /// for those with the add-on.
  static void giveAtSignUp(String parentId, List<String> learners, {Set<String> recordingFor = const {}}) {
    _seed();
    final family = demoPersonById(parentId)?.name ?? 'New family';
    final now = clock.now().toUtc();
    for (final l in learners) {
      _add(parentId, family, l, ConsentKind.dataProcessing, now, 'demo');
      if (recordingFor.contains(l)) _add(parentId, family, l, ConsentKind.recording, now, 'demo');
    }
  }

  static List<Consent> forParent(String? parentId) {
    _seed();
    return [for (final r in _records) if (r.$1 == parentId) r.$2];
  }

  static List<Consent> everyone() {
    _seed();
    return [for (final r in _records) r.$2]..sort((a, b) => a.learner.compareTo(b.learner));
  }

  static void withdraw(String? parentId, String id, {bool office = false}) {
    _seed();
    final i = _records.indexWhere((r) => r.$2.id == id && (office || r.$1 == parentId));
    if (i < 0) throw StateError('not your consent');
    final r = _records[i];
    if (!ConsentKind.canWithdraw(r.$2.kind)) {
      throw StateError(r.$2.kind == ConsentKind.contractSummary
          ? 'This is a record of what you agreed to. To stop, cancel the subscription.'
          : 'You started classes under this choice, so it is kept as a record. To stop, cancel the subscription.');
    }
    if (!r.$2.live) return;
    _records[i] = (r.$1, r.$2.withdrawn(clock.now().toUtc()));
  }
}

class DemoConsentsRepository implements ConsentsRepository {
  DemoConsentsRepository(this.userId, this.role);
  final String userId;
  final AppRole role;

  bool get _office => role == AppRole.admin || role == AppRole.coordinator;

  @override
  Future<List<Consent>> mine() async => DemoConsentStore.forParent(userId);

  @override
  Future<List<Consent>> all() async {
    if (!_office) throw StateError('only the office sees every consent');
    return DemoConsentStore.everyone();
  }

  @override
  Future<void> withdraw(String id) async => DemoConsentStore.withdraw(userId, id, office: _office);
}

final consentsRepositoryProvider = Provider<ConsentsRepository>((ref) {
  final user = ref.watch(sessionProvider);
  if (user?.demo ?? true) return DemoConsentsRepository(user?.id ?? 'nobody', user?.role ?? AppRole.parent);
  return SupabaseConsentsRepository();
});

final myConsentsProvider = FutureProvider<List<Consent>>((ref) => ref.watch(consentsRepositoryProvider).mine());
final allConsentsProvider = FutureProvider<List<Consent>>((ref) => ref.watch(consentsRepositoryProvider).all());
