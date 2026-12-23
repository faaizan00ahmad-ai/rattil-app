import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/config.dart';
import '../core/roles.dart';
import '../core/session.dart';
import 'companion/companion_repository.dart';
import 'modules_repository.dart';

/// Donations (B-070). The Admin switches them on, writes the Zakat policy and
/// the charity number, and keeps the causes. Gifts are paid on Stripe's own
/// page; only the server (Stripe webhook) marks a gift paid.

const donationCurrencies = ['GBP', 'EUR', 'USD', 'CAD'];

/// Amount buttons on the Donate screen, in cents, for every currency.
const donationPresets = [500, 1000, 2500, 5000];
const minDonationCents = 100;
const maxDonationCents = 1000000;

class DonationSettings {
  const DonationSettings({
    this.enabled = false,
    this.zakatSwitch = false,
    this.zakatPolicy = '',
    this.charityNumber = '',
  });

  final bool enabled;

  /// The Admin's "We can accept Zakat" tick.
  final bool zakatSwitch;
  final String zakatPolicy;
  final String charityNumber;

  /// Zakat is offered only when ticked and a policy is written.
  bool get zakatEnabled => enabled && zakatSwitch && zakatPolicy.trim().isNotEmpty;

  /// Gift Aid and tax wording only with a registered charity number.
  bool get isCharity => charityNumber.trim().isNotEmpty;

  factory DonationSettings.fromJson(Map<String, dynamic> j) => DonationSettings(
        enabled: j['enabled'] == true,
        zakatSwitch: j['zakat_switch'] == true,
        zakatPolicy: (j['zakat_policy'] as String?) ?? '',
        charityNumber: (j['charity_number'] as String?) ?? '',
      );
}

class DonationCause {
  const DonationCause({
    this.id,
    required this.name,
    this.description = '',
    this.targetCents,
    this.currency,
    this.isZakat = false,
    this.active = true,
    this.sort = 0,
    this.raisedCents = 0,
  });
  final String? id;
  final String name;
  final String description;
  final int? targetCents;
  final String? currency;
  final bool isZakat;
  final bool active;
  final int sort;

  /// Paid gifts in the target's currency.
  final int raisedCents;

  DonationCause copyWith({bool? active, int? raisedCents}) => DonationCause(
        id: id,
        name: name,
        description: description,
        targetCents: targetCents,
        currency: currency,
        isZakat: isZakat,
        active: active ?? this.active,
        sort: sort,
        raisedCents: raisedCents ?? this.raisedCents,
      );

  factory DonationCause.fromJson(Map<String, dynamic> j, {int raised = 0}) => DonationCause(
        id: j['id'] as String,
        name: j['name'] as String,
        description: (j['description'] as String?) ?? '',
        targetCents: (j['target_cents'] as num?)?.toInt(),
        currency: j['currency'] as String?,
        isZakat: j['is_zakat'] == true,
        active: j['active'] != false,
        sort: (j['sort'] as num?)?.toInt() ?? 0,
        raisedCents: raised,
      );
}

/// What the donor chose on the Donate screen.
class GiftRequest {
  const GiftRequest({
    required this.cause,
    required this.amountCents,
    required this.currency,
    this.recurring = false,
    this.anonymous = false,
    this.message,
    this.giftAid = false,
    this.donorName,
  });
  final DonationCause cause;
  final int amountCents;
  final String currency;
  final bool recurring;
  final bool anonymous;
  final String? message;
  final bool giftAid;

  /// A guest's name, typed in the form (Gift Aid needs it). Signed-in
  /// donors use their account's name.
  final String? donorName;
}

class Donation {
  const Donation({
    required this.id,
    required this.donorName,
    required this.causeName,
    required this.fund,
    required this.amountCents,
    required this.currency,
    required this.status,
    required this.createdAt,
    this.recurring = false,
    this.anonymous = false,
    this.giftAid = false,
    this.message,
    this.receiptNo,
    this.paidAt,
    this.monthlyEnded = false,
    this.parentId,
  });
  final String id;
  final String donorName;
  final String causeName;
  final String fund; // general | zakat
  final int amountCents;
  final String currency;
  final String status; // pending | paid | failed | refunded
  final DateTime createdAt;
  final bool recurring;
  final bool anonymous;
  final bool giftAid;
  final String? message;
  final String? receiptNo;
  final DateTime? paidAt;
  final bool monthlyEnded;

  /// A later month's payment points at the first gift of its monthly series.
  final String? parentId;

  /// The first gift of a monthly series that is still running: the donor
  /// can stop it (B-086).
  bool get canStopMonthly => recurring && parentId == null && !monthlyEnded && status != 'failed';

  Donation stopped() => Donation(
        id: id,
        donorName: donorName,
        causeName: causeName,
        fund: fund,
        amountCents: amountCents,
        currency: currency,
        status: status,
        createdAt: createdAt,
        recurring: recurring,
        anonymous: anonymous,
        giftAid: giftAid,
        message: message,
        receiptNo: receiptNo,
        paidAt: paidAt,
        monthlyEnded: true,
        parentId: parentId,
      );

  bool get isZakat => fund == 'zakat';
  bool get isPaid => status == 'paid';

  factory Donation.fromJson(Map<String, dynamic> j) => Donation(
        id: j['id'] as String,
        donorName: (j['donor_name'] as String?) ?? '',
        causeName: ((j['donation_causes'] as Map?)?['name'] as String?) ?? '',
        fund: j['fund'] as String,
        amountCents: (j['amount_cents'] as num).toInt(),
        currency: j['currency'] as String,
        status: j['status'] as String,
        createdAt: DateTime.parse(j['created_at'] as String),
        recurring: j['recurring'] == true,
        anonymous: j['anonymous'] == true,
        giftAid: j['gift_aid'] == true,
        message: j['message'] as String?,
        receiptNo: j['receipt_no'] as String?,
        paidAt: j['paid_at'] == null ? null : DateTime.parse(j['paid_at'] as String),
        monthlyEnded: j['monthly_ended_at'] != null,
        parentId: j['parent_id'] as String?,
      );
}

/// One line of the Admin's totals: a month, a fund and a cause.
class DonationTotal {
  const DonationTotal({
    required this.month,
    required this.fund,
    required this.causeName,
    required this.currency,
    required this.totalCents,
    required this.gifts,
  });
  final DateTime month;
  final String fund;
  final String causeName;
  final String currency;
  final int totalCents;
  final int gifts;
}

/// Result of [DonationsRepository.give].
enum GiveResult {
  /// Paid at once (demo checkout).
  paid,

  /// Stripe's page is open; the gift shows as paid when Stripe confirms.
  checkoutOpened,
}

abstract class DonationsRepository {
  Future<DonationSettings> settings();

  /// Causes the signed-in person can give to (the Admin gets every cause).
  Future<List<DonationCause>> causes();
  Future<List<Donation>> myDonations();
  Future<GiveResult> give(GiftRequest gift);

  /// Stops one of my monthly gifts (cancels it in Stripe). Earlier gifts
  /// and their receipts stay (B-086).
  Future<void> stopMonthly(String donationId);

  // Admin
  Future<void> saveSettings(DonationSettings s);
  Future<void> saveCause(DonationCause c);
  Future<List<Donation>> allDonations();
  Future<List<DonationTotal>> totals();
}

class SupabaseDonationsRepository implements DonationsRepository {
  SupabaseDonationsRepository({this.guest = false});

  /// No one is signed in: the guest is signed in anonymously in the
  /// background before the first call (no screen is shown). Such a login is
  /// a reader that sees only its own gifts (20261262000100_guest_side.sql).
  final bool guest;

  SupabaseClient get _client => Supabase.instance.client;

  SupabaseClient get _db => _client;

  Future<void> _ready() async {
    if (guest && _client.auth.currentUser == null) await _client.auth.signInAnonymously();
  }
  static const _cols = 'id, donor_name, fund, amount_cents, currency, status, created_at, recurring, anonymous, '
      'gift_aid, message, receipt_no, paid_at, monthly_ended_at, parent_id, donation_causes(name)';

  @override
  Future<DonationSettings> settings() async {
    await _ready();
    return DonationSettings.fromJson((await _db.rpc('donation_settings') as Map).cast<String, dynamic>());
  }

  @override
  Future<List<DonationCause>> causes() async {
    await _ready();
    final rows = await _db.from('donation_causes').select().order('sort').order('name');
    final progress = await _db.rpc('donation_cause_progress') as List;
    final raised = {
      for (final p in progress.cast<Map<String, dynamic>>()) p['cause_id'] as String: (p['raised_cents'] as num).toInt(),
    };
    return [for (final r in rows) DonationCause.fromJson(r, raised: raised[r['id']] ?? 0)];
  }

  @override
  Future<List<Donation>> myDonations() async {
    await _ready();
    final uid = _db.auth.currentUser?.id;
    if (uid == null) return [];
    final rows = await _db.from('donations').select(_cols).eq('donor_id', uid).order('created_at', ascending: false);
    return rows.map(Donation.fromJson).toList();
  }

  @override
  Future<GiveResult> give(GiftRequest gift) async {
    await _ready();
    final name = gift.donorName?.trim() ?? '';
    final uid = _db.auth.currentUser?.id;
    if (name.isNotEmpty && uid != null) {
      // A guest's name for the receipt and Gift Aid (their own profile).
      await _db.from('profiles').update({'full_name': name}).eq('id', uid);
    }
    final res = await _db.functions.invoke('create-donation', method: HttpMethod.post, body: {
      'cause_id': gift.cause.id,
      'amount_cents': gift.amountCents,
      'currency': gift.currency,
      'recurring': gift.recurring,
      'anonymous': gift.anonymous,
      'message': gift.message,
      'gift_aid': gift.giftAid,
    });
    final url = (res.data as Map<String, dynamic>)['url'] as String;
    if (!await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication)) {
      throw StateError('Could not open the payment page');
    }
    return GiveResult.checkoutOpened;
  }

  @override
  Future<void> stopMonthly(String donationId) =>
      _db.functions.invoke('stop-monthly-gift', method: HttpMethod.post, body: {'donation_id': donationId});

  @override
  Future<void> saveSettings(DonationSettings s) => _db.rpc('admin_set_donation_settings', params: {
        'p_enabled': s.enabled,
        'p_zakat_enabled': s.zakatSwitch,
        'p_zakat_policy': s.zakatPolicy,
        'p_charity_number': s.charityNumber,
      });

  @override
  Future<void> saveCause(DonationCause c) => _db.rpc('admin_save_cause', params: {
        'p_id': c.id,
        'p_name': c.name,
        'p_description': c.description,
        'p_target_cents': c.targetCents,
        'p_currency': c.targetCents == null ? null : c.currency,
        'p_is_zakat': c.isZakat,
        'p_active': c.active,
        'p_sort': c.sort,
      });

  @override
  Future<List<Donation>> allDonations() async =>
      (await _db.from('donations').select(_cols).order('created_at', ascending: false).limit(1000))
          .map(Donation.fromJson)
          .toList();

  @override
  Future<List<DonationTotal>> totals() async => [
        for (final r in await _db.from('donation_totals').select().order('month', ascending: false))
          DonationTotal(
            month: DateTime.parse(r['month'] as String),
            fund: r['fund'] as String,
            causeName: r['cause_name'] as String,
            currency: r['currency'] as String,
            totalCents: (r['total_cents'] as num).toInt(),
            gifts: (r['gifts'] as num).toInt(),
          ),
      ];
}

/// Demo: same rules as the server, kept in memory. The checkout is fake: a
/// gift is paid as soon as it is given.
class DemoDonationsRepository implements DonationsRepository {
  DemoDonationsRepository(this.donorId, this.donorName, this.role);
  final String donorId;
  final String donorName;
  final AppRole role;

  static DonationSettings _settings = _seedSettings;
  static const _seedSettings = DonationSettings(enabled: true);
  static final List<DonationCause> _causes = [..._seedCauses()];
  static final List<(String donorId, Donation gift, String causeId)> _gifts = [];
  static int _next = 1;

  static List<DonationCause> _seedCauses() => const [
        DonationCause(id: 'cause-sponsor', name: 'Sponsor a learner',
            description: 'Pays a month of classes for a learner whose family cannot afford them.',
            targetCents: 100000, currency: 'GBP', sort: 1),
        DonationCause(id: 'cause-sadaqah', name: 'General Sadaqah', description: 'Used where the academy needs it most.', sort: 2),
        DonationCause(id: 'cause-zakat', name: 'Zakat',
            description: 'Given only to eligible learners, kept apart from other gifts.', isZakat: true, sort: 3),
      ];

  static void resetForTests() {
    _settings = _seedSettings;
    _causes
      ..clear()
      ..addAll(_seedCauses());
    _gifts.clear();
    _next = 1;
  }

  bool get _isAdmin => role == AppRole.admin;

  bool _visible(DonationCause c) => _isAdmin || (c.active && _settings.enabled && (!c.isZakat || _settings.zakatEnabled));

  int _raised(DonationCause c) => _gifts
      .where((g) => g.$3 == c.id && g.$2.isPaid && g.$2.currency == c.currency)
      .fold(0, (sum, g) => sum + g.$2.amountCents);

  @override
  Future<DonationSettings> settings() async => _settings;

  @override
  Future<List<DonationCause>> causes() async {
    final list = [for (final c in _causes) if (_visible(c)) c.copyWith(raisedCents: _raised(c))]
      ..sort((a, b) => a.sort != b.sort ? a.sort.compareTo(b.sort) : a.name.compareTo(b.name));
    return list;
  }

  @override
  Future<List<Donation>> myDonations() async =>
      [for (final g in _gifts.reversed) if (g.$1 == donorId) g.$2];

  @override
  Future<GiveResult> give(GiftRequest gift) async {
    DemoModuleStore.requireCurrent('donations');
    if (!_settings.enabled) throw StateError('Donations are turned off');
    if (role == AppRole.learner) throw StateError('Ask a parent to give');
    final cause = gift.cause;
    if (!cause.active || (cause.isZakat && !_settings.zakatEnabled)) throw StateError('This cause is not open for gifts');
    if (gift.amountCents < minDonationCents || gift.amountCents > maxDonationCents) {
      throw StateError('Give between 1 and 10,000');
    }
    final now = DateTime.now();
    final n = _next++;
    _gifts.add((
      donorId,
      Donation(
        id: 'demo-gift-$n',
        donorName: (gift.donorName?.trim().isNotEmpty ?? false) ? gift.donorName!.trim() : donorName,
        causeName: cause.name,
        fund: cause.isZakat ? 'zakat' : 'general',
        amountCents: gift.amountCents,
        currency: gift.currency,
        status: 'paid',
        createdAt: now,
        paidAt: now,
        recurring: gift.recurring,
        anonymous: gift.anonymous,
        giftAid: gift.giftAid && gift.currency == 'GBP' && _settings.isCharity,
        message: gift.message,
        receiptNo: 'RD-${now.year}-${n.toString().padLeft(6, '0')}',
      ),
      cause.id!,
    ));
    return GiveResult.paid;
  }

  @override
  Future<void> stopMonthly(String donationId) async {
    final i = _gifts.indexWhere((g) => g.$2.id == donationId && g.$1 == donorId);
    if (i < 0) throw StateError('No such gift');
    final g = _gifts[i].$2;
    if (!g.recurring || g.parentId != null) throw StateError('This is not a monthly gift');
    if (g.monthlyEnded) return;
    _gifts[i] = (_gifts[i].$1, g.stopped(), _gifts[i].$3);
  }

  @override
  Future<void> saveSettings(DonationSettings s) async {
    if (!_isAdmin) throw StateError('Only the Admin changes donation settings');
    if (s.zakatSwitch && s.zakatPolicy.trim().isEmpty) throw StateError('Write the Zakat policy before accepting Zakat');
    _settings = DonationSettings(
      enabled: s.enabled,
      zakatSwitch: s.zakatSwitch,
      zakatPolicy: s.zakatPolicy.trim(),
      charityNumber: s.charityNumber.trim(),
    );
  }

  @override
  Future<void> saveCause(DonationCause c) async {
    if (!_isAdmin) throw StateError('Only the Admin manages causes');
    if (c.name.trim().isEmpty) throw StateError('Give the cause a name');
    if (c.id == null) {
      _causes.add(DonationCause(
        id: 'cause-${DateTime.now().microsecondsSinceEpoch}',
        name: c.name.trim(),
        description: c.description,
        targetCents: c.targetCents,
        currency: c.targetCents == null ? null : c.currency,
        isZakat: c.isZakat,
        active: c.active,
        sort: c.sort,
      ));
    } else {
      final i = _causes.indexWhere((x) => x.id == c.id);
      if (i < 0) throw StateError('No such cause');
      _causes[i] = c;
    }
  }

  @override
  Future<List<Donation>> allDonations() async => _isAdmin ? [for (final g in _gifts.reversed) g.$2] : [];

  @override
  Future<List<DonationTotal>> totals() async {
    if (!_isAdmin) return [];
    final byKey = <String, DonationTotal>{};
    for (final (_, d, _) in _gifts) {
      if (!d.isPaid) continue;
      final m = DateTime(d.paidAt!.year, d.paidAt!.month);
      final key = '$m|${d.fund}|${d.causeName}|${d.currency}';
      final old = byKey[key];
      byKey[key] = DonationTotal(
        month: m,
        fund: d.fund,
        causeName: d.causeName,
        currency: d.currency,
        totalCents: (old?.totalCents ?? 0) + d.amountCents,
        gifts: (old?.gifts ?? 0) + 1,
      );
    }
    return byKey.values.toList()..sort((a, b) => b.month.compareTo(a.month));
  }
}

final donationsRepositoryProvider = Provider<DonationsRepository>((ref) {
  final user = ref.watch(sessionProvider);
  // A guest (Donate on the welcome screen or the free side) gives without
  // an account: on the phone in demo mode, an anonymous login on Supabase.
  if (user == null) {
    return AppConfig.hasBackend ? SupabaseDonationsRepository(guest: true) : DemoDonationsRepository(guestDonorId, '', AppRole.reader);
  }
  if (user.demo) return DemoDonationsRepository(user.id, user.name, user.role);
  return SupabaseDonationsRepository();
});

/// The demo guest's gifts (no account).
const guestDonorId = 'demo-guest';

/// Whether a guest may give: the Admin's donations switch for everyone.
final guestDonationsOpenProvider = Provider<bool>((ref) {
  if (ref.watch(sessionProvider) != null) return false;
  return ref.watch(companionProvider).value?.donations ?? false;
});

final donationSettingsProvider =
    FutureProvider<DonationSettings>((ref) => ref.watch(donationsRepositoryProvider).settings());

/// The one gate for the Donate buttons: the Admin's switch for everyone and
/// the person's `donations` module (B-068).
final donationsEnabledProvider = Provider<bool>((ref) {
  final user = ref.watch(sessionProvider);
  if (user == null || user.role == AppRole.learner) return false;
  return (ref.watch(donationSettingsProvider).value?.enabled ?? false) && ref.watch(moduleAccessProvider).on('donations');
});

final donationCausesProvider =
    FutureProvider<List<DonationCause>>((ref) => ref.watch(donationsRepositoryProvider).causes());
final myDonationsProvider = FutureProvider<List<Donation>>((ref) => ref.watch(donationsRepositoryProvider).myDonations());
final allDonationsProvider = FutureProvider<List<Donation>>((ref) => ref.watch(donationsRepositoryProvider).allDonations());
final donationTotalsProvider =
    FutureProvider<List<DonationTotal>>((ref) => ref.watch(donationsRepositoryProvider).totals());
