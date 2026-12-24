import 'dart:ui' show PlatformDispatcher;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/clock.dart';
import '../core/config.dart';
import '../core/roles.dart';
import '../core/session.dart';
import 'modules_repository.dart';

/// Donations (B-070, donations v2). The Admin switches them on, writes the
/// Zakat policy and the charity number, keeps the funds (causes) and the
/// payment settings. Gifts are paid on the gateway's own page (Stripe, or
/// Safepay for PKR); only the server (a webhook) marks a gift paid. Guests
/// give without an account: the app signs them in anonymously only at the
/// moment of payment.

/// Every currency a gift can be in. PKR goes through the Pakistani gateway.
const donationCurrencies = ['GBP', 'EUR', 'USD', 'CAD', 'PKR'];

/// Gateways: Stripe takes the first four currencies, the Pakistani gateway PKR.
const stripeGateway = 'stripe';
const pkGateway = 'pk';
const stripeCurrencies = ['GBP', 'EUR', 'USD', 'CAD'];

String gatewayForCurrency(String currency) => currency == 'PKR' ? pkGateway : stripeGateway;

String gatewayLabel(String id) => id == pkGateway ? 'Safepay (Pakistan)' : 'Stripe';

/// Amount chips when the fund has no suggested amounts, in minor units.
List<int> defaultPresets(String currency) =>
    currency == 'PKR' ? const [100000, 250000, 500000, 1000000] : const [1000, 2500, 5000, 10000];

/// The chip picked first: the second one (for example £25).
int defaultPreset(List<int> presets) => presets.length > 1 ? presets[1] : presets.first;

/// Smallest and largest gift, in minor units (the database checks the same).
int minDonationFor(String currency) => currency == 'PKR' ? 10000 : 100;
int maxDonationFor(String currency) => currency == 'PKR' ? 100000000 : 1000000;

/// Kept for older callers: the limits in pounds, euros and dollars.
const minDonationCents = 100;
const maxDonationCents = 1000000;

const _symbols = {'GBP': '£', 'EUR': '€', 'USD': r'$', 'CAD': r'CA$', 'PKR': 'Rs '};

/// A gift amount: "£25", "£12.50", "Rs 2,500".
String giftMoney(int cents, String currency) {
  final symbol = _symbols[currency] ?? '$currency ';
  final whole = (cents ~/ 100).toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
  final part = cents % 100;
  return part == 0 ? '$symbol$whole' : '$symbol$whole.${part.toString().padLeft(2, '0')}';
}

/// The currency people in [country] usually give in.
String donationCurrencyForCountry(String? country) => switch (country?.toUpperCase()) {
      'GB' || 'IM' || 'JE' || 'GG' => 'GBP',
      'US' => 'USD',
      'CA' => 'CAD',
      'PK' => 'PKR',
      'IE' || 'DE' || 'FR' || 'NL' || 'BE' || 'ES' || 'IT' || 'PT' || 'AT' || 'FI' || 'GR' || 'LU' || 'MT' || 'CY' ||
      'SK' || 'SI' || 'EE' || 'LV' || 'LT' || 'HR' =>
        'EUR',
      _ => 'GBP',
    };

/// Which gateways are on, and the Admin's per-country choices.
class PaymentOptions {
  const PaymentOptions({this.gatewaysOn = const {stripeGateway: true}, this.routes = const {}});
  final Map<String, bool> gatewaysOn;
  final Map<String, String> routes;

  bool gatewayOn(String id) => gatewaysOn[id] ?? false;
  bool currencyOpen(String currency) => gatewayOn(gatewayForCurrency(currency));
  List<String> get currencies => [for (final c in donationCurrencies) if (currencyOpen(c)) c];

  /// The gateway a donor in [country] starts with: the Admin's choice, else
  /// Pakistan -> pk and everyone else Stripe; an off gateway falls back.
  String? gatewayForCountry(String? country) {
    final code = (country ?? '').toUpperCase();
    final chosen = routes[code] ?? (code == 'PK' ? pkGateway : stripeGateway);
    if (gatewayOn(chosen)) return chosen;
    final other = chosen == pkGateway ? stripeGateway : pkGateway;
    return gatewayOn(other) ? other : null;
  }

  /// The currency the Donate page starts in for [country].
  String defaultCurrency(String? country) {
    final gateway = gatewayForCountry(country);
    if (gateway == pkGateway) return 'PKR';
    final c = donationCurrencyForCountry(country);
    return c == 'PKR' ? 'USD' : c;
  }

  factory PaymentOptions.fromJson(Map<String, dynamic> j) => PaymentOptions(
        gatewaysOn: {for (final e in ((j['gateways'] as Map?) ?? {}).entries) '${e.key}': e.value == true},
        routes: {for (final e in ((j['routes'] as Map?) ?? {}).entries) '${e.key}': '${e.value}'},
      );
}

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

/// Monochrome icons the Admin can pick for a fund.
const fundIcons = ['heart', 'hands', 'well', 'mosque', 'meal', 'water', 'quran', 'student', 'teacher', 'coins', 'star'];

/// A fund (stored as a "cause") the Admin set up.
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
    this.icon = 'heart',
    this.impactLine = '',
    this.suggestedAmounts = const {},
    this.currencies = const [],
    this.gateways = const [],
    this.archived = false,
  });
  final String? id;
  final String name;

  /// The one short line on the card.
  final String description;
  final int? targetCents;
  final String? currency;
  final bool isZakat;
  final bool active;
  final int sort;

  /// Paid gifts in the target's currency.
  final int raisedCents;
  final String icon;

  /// An optional line the Admin types (no impact claims are made up).
  final String impactLine;

  /// Optional amount chips per currency, in minor units.
  final Map<String, List<int>> suggestedAmounts;

  /// Currencies and gateways the fund takes; empty means all.
  final List<String> currencies;
  final List<String> gateways;
  final bool archived;

  bool takes(String currency) =>
      (currencies.isEmpty || currencies.contains(currency)) &&
      (gateways.isEmpty || gateways.contains(gatewayForCurrency(currency)));

  List<int> presetsFor(String currency) {
    final own = suggestedAmounts[currency];
    return own == null || own.isEmpty ? defaultPresets(currency) : own;
  }

  DonationCause copyWith({bool? active, int? raisedCents, int? sort, bool? archived}) => DonationCause(
        id: id,
        name: name,
        description: description,
        targetCents: targetCents,
        currency: currency,
        isZakat: isZakat,
        active: active ?? this.active,
        sort: sort ?? this.sort,
        raisedCents: raisedCents ?? this.raisedCents,
        icon: icon,
        impactLine: impactLine,
        suggestedAmounts: suggestedAmounts,
        currencies: currencies,
        gateways: gateways,
        archived: archived ?? this.archived,
      );

  factory DonationCause.fromJson(Map<String, dynamic> j, {int? raised}) => DonationCause(
        id: j['id'] as String,
        name: j['name'] as String,
        description: (j['description'] as String?) ?? '',
        targetCents: (j['target_cents'] as num?)?.toInt(),
        currency: j['currency'] as String?,
        isZakat: j['is_zakat'] == true,
        active: j['active'] != false,
        sort: (j['sort'] as num?)?.toInt() ?? 0,
        raisedCents: raised ?? (j['raised_cents'] as num?)?.toInt() ?? 0,
        icon: (j['icon'] as String?) ?? 'heart',
        impactLine: (j['impact_line'] as String?) ?? '',
        suggestedAmounts: {
          for (final e in ((j['suggested_amounts'] as Map?) ?? {}).entries)
            '${e.key}': [for (final a in (e.value as List)) (a as num).toInt()],
        },
        currencies: [for (final c in (j['currencies'] as List?) ?? []) '$c'],
        gateways: [for (final g in (j['gateways'] as List?) ?? []) '$g'],
        archived: j['archived_at'] != null,
      );
}

/// What the Donate page needs: settings, open funds and payment options.
class DonationCatalog {
  const DonationCatalog({required this.settings, required this.funds, required this.options});
  final DonationSettings settings;
  final List<DonationCause> funds;
  final PaymentOptions options;

  factory DonationCatalog.fromJson(Map<String, dynamic> j) => DonationCatalog(
        settings: DonationSettings.fromJson(((j['settings'] as Map?) ?? {}).cast<String, dynamic>()),
        funds: [for (final f in (j['funds'] as List? ?? [])) DonationCause.fromJson((f as Map).cast<String, dynamic>())],
        options: PaymentOptions.fromJson(j),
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
    this.email,
    this.inNameOf,
    this.country,
    this.giftAidName,
    this.giftAidAddress,
    this.giftAidPostcode,
  });
  final DonationCause cause;
  final int amountCents;
  final String currency;
  final bool recurring;
  final bool anonymous;
  final String? message;
  final bool giftAid;

  /// Where the receipt goes (asked of guests).
  final String? email;

  /// "Give in someone's name".
  final String? inNameOf;
  final String? country;
  final String? giftAidName;
  final String? giftAidAddress;
  final String? giftAidPostcode;

  String get gateway => gatewayForCurrency(currency);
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
    this.gateway = stripeGateway,
    this.inNameOf,
    this.receiptEmail,
    this.guest = false,
    this.providerStatus,
    this.giftAidName,
    this.giftAidAddress,
    this.giftAidPostcode,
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
  final String gateway;
  final String? inNameOf;
  final String? receiptEmail;

  /// Given without an account (an anonymous login).
  final bool guest;

  /// What the gateway last reported, as it said it.
  final String? providerStatus;
  final String? giftAidName;
  final String? giftAidAddress;
  final String? giftAidPostcode;

  /// The first gift of a monthly series that is still running: the donor
  /// can stop it (B-086).
  bool get canStopMonthly => recurring && parentId == null && !monthlyEnded && status != 'failed';

  Donation copyWith({bool? monthlyEnded, String? status}) => Donation(
        id: id,
        donorName: donorName,
        causeName: causeName,
        fund: fund,
        amountCents: amountCents,
        currency: currency,
        status: status ?? this.status,
        createdAt: createdAt,
        recurring: recurring,
        anonymous: anonymous,
        giftAid: giftAid,
        message: message,
        receiptNo: receiptNo,
        paidAt: paidAt,
        monthlyEnded: monthlyEnded ?? this.monthlyEnded,
        parentId: parentId,
        gateway: gateway,
        inNameOf: inNameOf,
        receiptEmail: receiptEmail,
        guest: guest,
        providerStatus: providerStatus,
        giftAidName: giftAidName,
        giftAidAddress: giftAidAddress,
        giftAidPostcode: giftAidPostcode,
      );

  Donation stopped() => copyWith(monthlyEnded: true);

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
        gateway: (j['gateway'] as String?) ?? stripeGateway,
        inNameOf: j['in_name_of'] as String?,
        receiptEmail: j['receipt_email'] as String?,
        guest: j['guest_id'] != null,
        providerStatus: j['provider_status'] as String?,
        giftAidName: j['gift_aid_name'] as String?,
        giftAidAddress: j['gift_aid_address'] as String?,
        giftAidPostcode: j['gift_aid_postcode'] as String?,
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

  /// The gateway's page is open; the gift shows as paid when it confirms.
  checkoutOpened,
}

/// A gift that was started: how, and its id (for the thank-you page).
class GiftStarted {
  const GiftStarted(this.result, this.donationId);
  final GiveResult result;
  final String donationId;
}

/// One gateway in the Admin's Payment settings.
class GatewaySetting {
  const GatewaySetting({required this.id, required this.name, required this.currencies, this.enabled = false, this.mode = 'test'});
  final String id;
  final String name;
  final List<String> currencies;
  final bool enabled;
  final String mode; // test | live

  factory GatewaySetting.fromJson(Map<String, dynamic> j) => GatewaySetting(
        id: j['id'] as String,
        name: (j['name'] as String?) ?? gatewayLabel(j['id'] as String),
        currencies: [for (final c in (j['currencies'] as List?) ?? []) '$c'],
        enabled: j['enabled'] == true,
        mode: (j['mode'] as String?) ?? 'test',
      );
}

class PaymentSettings {
  const PaymentSettings({required this.gateways, this.routes = const {}});
  final List<GatewaySetting> gateways;
  final Map<String, String> routes;
}

/// What the payment-status function says about a gateway's keys. Never a key.
class GatewayKeyStatus {
  const GatewayKeyStatus({
    required this.id,
    required this.keySet,
    this.secrets = const {},
    this.webhookUrl,
    this.keyMode,
    this.testOk,
    this.testDetail,
  });
  final String id;
  final bool keySet;
  final Map<String, bool> secrets;
  final String? webhookUrl;
  final String? keyMode;
  final bool? testOk;
  final String? testDetail;

  factory GatewayKeyStatus.fromJson(Map<String, dynamic> j) => GatewayKeyStatus(
        id: j['id'] as String,
        keySet: j['key_set'] == true,
        secrets: {for (final s in (j['secrets'] as List? ?? [])) '${(s as Map)['name']}': s['set'] == true},
        webhookUrl: j['webhook_url'] as String?,
        keyMode: j['key_mode'] as String?,
        testOk: (j['test'] as Map?)?['ok'] as bool?,
        testDetail: (j['test'] as Map?)?['detail'] as String?,
      );
}

abstract class DonationsRepository {
  Future<DonationSettings> settings();

  /// The Donate page: open funds and payment options (guests too).
  Future<DonationCatalog> catalog();

  /// Funds the signed-in person can give to (the Admin gets every fund,
  /// archived ones too).
  Future<List<DonationCause>> causes();
  Future<List<Donation>> myDonations();
  Future<GiftStarted> give(GiftRequest gift);

  /// One of my gifts (the thank-you page reads it again after paying).
  Future<Donation?> donation(String id);

  /// The person's country (family or profile), if known.
  Future<String?> myCountry();

  /// Stops a monthly gift (cancels it in Stripe): the donor's own, or any
  /// one for the Admin. Earlier gifts and their receipts stay (B-086).
  Future<void> stopMonthly(String donationId);

  // Admin
  Future<void> saveSettings(DonationSettings s);
  Future<void> saveCause(DonationCause c);
  Future<void> archiveCause(String id, bool archived);
  Future<void> orderCauses(List<String> ids);
  Future<List<Donation>> allDonations();
  Future<List<DonationTotal>> totals();
  Future<PaymentSettings> paymentSettings();
  Future<void> setGateway(String id, {required bool enabled, required String mode});
  Future<void> setRoute(String country, String? gateway);

  /// Which keys are set (never their values); with [test], a connection test.
  Future<List<GatewayKeyStatus>> keyStatus({String? test});
}

class SupabaseDonationsRepository implements DonationsRepository {
  SupabaseClient get _db => Supabase.instance.client;
  static const _cols = 'id, donor_name, fund, amount_cents, currency, status, created_at, recurring, anonymous, '
      'gift_aid, message, receipt_no, paid_at, monthly_ended_at, parent_id, gateway, in_name_of, receipt_email, '
      'guest_id, provider_status, gift_aid_name, gift_aid_address, gift_aid_postcode, donation_causes(name)';

  @override
  Future<DonationSettings> settings() async {
    if (_db.auth.currentUser == null) return (await catalog()).settings;
    return DonationSettings.fromJson((await _db.rpc('donation_settings') as Map).cast<String, dynamic>());
  }

  @override
  Future<DonationCatalog> catalog() async =>
      DonationCatalog.fromJson((await _db.rpc('donation_catalog') as Map).cast<String, dynamic>());

  @override
  Future<List<DonationCause>> causes() async {
    if (_db.auth.currentUser == null) return (await catalog()).funds;
    final rows = await _db.from('donation_causes').select().order('sort').order('name');
    final progress = await _db.rpc('donation_cause_progress') as List;
    final raised = {
      for (final p in progress.cast<Map<String, dynamic>>()) p['cause_id'] as String: (p['raised_cents'] as num).toInt(),
    };
    return [for (final r in rows) DonationCause.fromJson(r, raised: raised[r['id']] ?? 0)];
  }

  @override
  Future<List<Donation>> myDonations() async {
    final user = _db.auth.currentUser;
    if (user == null) return [];
    final rows = await _db
        .from('donations')
        .select(_cols)
        .or('donor_id.eq.${user.id},guest_id.eq.${user.id}')
        .order('created_at', ascending: false);
    return rows.map(Donation.fromJson).toList();
  }

  @override
  Future<Donation?> donation(String id) async {
    final row = await _db.from('donations').select(_cols).eq('id', id).maybeSingle();
    return row == null ? null : Donation.fromJson(row);
  }

  @override
  Future<String?> myCountry() async {
    final uid = _db.auth.currentUser?.id;
    if (uid == null) return null;
    final family = await _db.from('families').select('country').eq('parent_id', uid).maybeSingle();
    if (family?['country'] != null) return family!['country'] as String;
    final profile = await _db.from('profiles').select('country').eq('id', uid).maybeSingle();
    return profile?['country'] as String?;
  }

  @override
  Future<GiftStarted> give(GiftRequest gift) async {
    // Guests: an anonymous login only now, at the moment of payment, so the
    // database's rules (and "see only your own gift") still apply.
    if (_db.auth.currentUser == null) await _db.auth.signInAnonymously();
    final res = await _db.functions.invoke('create-donation', method: HttpMethod.post, body: {
      'cause_id': gift.cause.id,
      'amount_cents': gift.amountCents,
      'currency': gift.currency,
      'recurring': gift.recurring,
      'anonymous': gift.anonymous,
      'message': gift.message,
      'gift_aid': gift.giftAid,
      'email': gift.email,
      'in_name_of': gift.inNameOf,
      'country': gift.country,
      'gift_aid_name': gift.giftAidName,
      'gift_aid_address': gift.giftAidAddress,
      'gift_aid_postcode': gift.giftAidPostcode,
    });
    final data = res.data as Map<String, dynamic>;
    if (!await launchUrl(Uri.parse(data['url'] as String), mode: LaunchMode.externalApplication)) {
      throw StateError('Could not open the payment page');
    }
    return GiftStarted(GiveResult.checkoutOpened, data['donation_id'] as String);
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
  Future<void> saveCause(DonationCause c) => _db.rpc('admin_save_fund', params: {
        'p_id': c.id,
        'p_name': c.name,
        'p_description': c.description,
        'p_icon': c.icon,
        'p_impact_line': c.impactLine,
        'p_suggested_amounts': c.suggestedAmounts,
        'p_currencies': c.currencies,
        'p_gateways': c.gateways,
        'p_target_cents': c.targetCents,
        'p_currency': c.targetCents == null ? null : c.currency,
        'p_is_zakat': c.isZakat,
        'p_active': c.active,
      });

  @override
  Future<void> archiveCause(String id, bool archived) =>
      _db.rpc('admin_archive_fund', params: {'p_id': id, 'p_archived': archived});

  @override
  Future<void> orderCauses(List<String> ids) => _db.rpc('admin_order_funds', params: {'p_ids': ids});

  @override
  Future<List<Donation>> allDonations() async =>
      (await _db.from('donations').select(_cols).order('created_at', ascending: false).limit(2000))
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

  @override
  Future<PaymentSettings> paymentSettings() async {
    final j = (await _db.rpc('admin_payment_settings') as Map).cast<String, dynamic>();
    return PaymentSettings(
      gateways: [for (final g in (j['gateways'] as List? ?? [])) GatewaySetting.fromJson((g as Map).cast<String, dynamic>())],
      routes: {for (final e in ((j['routes'] as Map?) ?? {}).entries) '${e.key}': '${e.value}'},
    );
  }

  @override
  Future<void> setGateway(String id, {required bool enabled, required String mode}) =>
      _db.rpc('admin_set_gateway', params: {'p_id': id, 'p_enabled': enabled, 'p_mode': mode});

  @override
  Future<void> setRoute(String country, String? gateway) =>
      _db.rpc('admin_set_route', params: {'p_country': country, 'p_gateway': gateway});

  @override
  Future<List<GatewayKeyStatus>> keyStatus({String? test}) async {
    final res = await _db.functions.invoke('payment-status', method: HttpMethod.post, body: {'test': ?test});
    return [
      for (final g in ((res.data as Map)['gateways'] as List? ?? []))
        GatewayKeyStatus.fromJson((g as Map).cast<String, dynamic>()),
    ];
  }
}

/// Demo: same rules as the server, kept in memory. The checkout is fake: a
/// gift is paid as soon as it is given. Both gateways are on (the Pakistani
/// one in test mode) so the PKR page can be tried; a real project starts
/// with it off.
class DemoDonationsRepository implements DonationsRepository {
  DemoDonationsRepository(this.donorId, this.donorName, this.role, {this.guest = false});
  final String donorId;
  final String donorName;
  final AppRole role;

  /// A guest (no account) on the Donate page.
  final bool guest;

  static DonationSettings _settings = _seedSettings;
  static const _seedSettings = DonationSettings(enabled: true);
  static final List<DonationCause> _causes = [...seedFunds()];
  static final List<(String donorId, Donation gift, String causeId)> _gifts = [];
  static final Map<String, GatewaySetting> _gateways = {for (final g in _seedGateways) g.id: g};
  static final Map<String, String> _routes = {};
  static int _next = 1;

  static const _seedGateways = [
    GatewaySetting(id: stripeGateway, name: 'Stripe', currencies: stripeCurrencies, enabled: true),
    GatewaySetting(id: pkGateway, name: 'Safepay (Pakistan)', currencies: ['PKR'], enabled: true),
  ];

  /// The owner's default funds (the same as the database's
  /// private.seed_default_funds), with a demo target on Sponsor a student.
  static List<DonationCause> seedFunds() => const [
        DonationCause(id: 'fund-jariyah', name: 'Sadaqah Jariyah', description: 'Ongoing charity', icon: 'hands', sort: 1),
        DonationCause(id: 'fund-well', name: 'Build a water well', description: 'Help build a water well', icon: 'well', sort: 2),
        DonationCause(id: 'fund-masjid', name: 'Masjid', description: 'Support a masjid', icon: 'mosque', sort: 3),
        DonationCause(id: 'fund-meal', name: 'Feed the poor', description: 'Give a meal to someone in need', icon: 'meal', sort: 4),
        DonationCause(id: 'fund-water', name: 'Give water', description: 'Clean water for a family', icon: 'water', sort: 5),
        DonationCause(id: 'fund-quran', name: 'Gift a Quran', description: 'A copy of the Quran for someone', icon: 'quran', sort: 6),
        DonationCause(
            id: 'fund-student',
            name: 'Sponsor a student',
            description: "A student's Quran learning",
            icon: 'student',
            sort: 7,
            targetCents: 100000,
            currency: 'GBP'),
        DonationCause(
            id: 'fund-teach', name: 'Help teach the Quran', description: 'Support teachers and the academy', icon: 'teacher', sort: 8),
        DonationCause(id: 'fund-sadaqah', name: 'General Sadaqah', description: 'Used where it is needed most', icon: 'heart', sort: 9),
        DonationCause(
            id: 'fund-zakat',
            name: 'Zakat',
            description: 'Kept apart, given only to those eligible',
            icon: 'coins',
            isZakat: true,
            sort: 10),
      ];

  /// Adds the default funds only while there are none (like the database).
  static void seedDefaultFundsIfEmpty() {
    if (_causes.isEmpty) _causes.addAll(seedFunds());
  }

  static void resetForTests() {
    _settings = _seedSettings;
    _causes
      ..clear()
      ..addAll(seedFunds());
    _gifts.clear();
    _gateways
      ..clear()
      ..addAll({for (final g in _seedGateways) g.id: g});
    _routes.clear();
    _next = 1;
  }

  /// Test only: start with no funds.
  static void clearFundsForTests() => _causes.clear();

  bool get _isAdmin => !guest && role == AppRole.admin;

  void _adminOnly([String what = 'Only the Admin manages funds']) {
    if (!_isAdmin) throw StateError(what);
  }

  bool _open(DonationCause c) => c.active && !c.archived && _settings.enabled && (!c.isZakat || _settings.zakatEnabled);
  bool _visible(DonationCause c) => _isAdmin || _open(c);

  int _raised(DonationCause c) => _gifts
      .where((g) => g.$3 == c.id && g.$2.isPaid && g.$2.currency == c.currency)
      .fold(0, (sum, g) => sum + g.$2.amountCents);

  PaymentOptions get _options => PaymentOptions(
        gatewaysOn: {for (final g in _gateways.values) g.id: g.enabled},
        routes: Map.of(_routes),
      );

  List<DonationCause> _sorted(Iterable<DonationCause> list) =>
      list.toList()..sort((a, b) => a.sort != b.sort ? a.sort.compareTo(b.sort) : a.name.compareTo(b.name));

  @override
  Future<DonationSettings> settings() async => _settings;

  @override
  Future<DonationCatalog> catalog() async => DonationCatalog(
        settings: _settings,
        funds: _sorted([for (final c in _causes) if (_open(c)) c.copyWith(raisedCents: _raised(c))]),
        options: _options,
      );

  @override
  Future<List<DonationCause>> causes() async =>
      _sorted([for (final c in _causes) if (_visible(c)) c.copyWith(raisedCents: _raised(c))]);

  @override
  Future<List<Donation>> myDonations() async =>
      [for (final g in _gifts.reversed) if (g.$1 == donorId) g.$2];

  @override
  Future<Donation?> donation(String id) async =>
      _gifts.where((g) => g.$2.id == id && (g.$1 == donorId || _isAdmin)).map((g) => g.$2).firstOrNull;

  @override
  Future<String?> myCountry() async => !guest && (role == AppRole.parent || role == AppRole.learner) ? 'GB' : null;

  @override
  Future<GiftStarted> give(GiftRequest gift) async {
    if (!guest) DemoModuleStore.requireCurrent('donations');
    if (!_settings.enabled) throw StateError('Donations are turned off');
    if (!guest && role == AppRole.learner) throw StateError('Ask a parent to give');
    final cause = _causes.where((c) => c.id == gift.cause.id).firstOrNull ?? gift.cause;
    if (!_open(cause)) throw StateError('This cause is not open for gifts');
    final gateway = gatewayForCurrency(gift.currency);
    if (!donationCurrencies.contains(gift.currency)) throw StateError('Choose a currency');
    if (!(_gateways[gateway]?.enabled ?? false) || !cause.takes(gift.currency)) {
      throw StateError('Gifts in ${gift.currency} are not open for this cause');
    }
    if (gift.recurring && gateway == pkGateway) {
      throw StateError('Monthly gifts in PKR are not available yet. Give once instead.');
    }
    if (gift.amountCents < minDonationFor(gift.currency) || gift.amountCents > maxDonationFor(gift.currency)) {
      throw StateError('Give between ${giftMoney(minDonationFor(gift.currency), gift.currency)} and '
          '${giftMoney(maxDonationFor(gift.currency), gift.currency)}');
    }
    final email = gift.email?.trim() ?? '';
    if (guest && !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
      throw StateError('Enter your email for the receipt');
    }
    final giftAid = gift.giftAid && gift.currency == 'GBP' && _settings.isCharity;
    if (giftAid &&
        guest &&
        [gift.giftAidName, gift.giftAidAddress, gift.giftAidPostcode].any((v) => (v ?? '').trim().isEmpty)) {
      throw StateError('Gift Aid needs your full name, home address and postcode');
    }
    final now = clock.now();
    final n = _next++;
    final id = 'demo-gift-$n';
    _gifts.add((
      donorId,
      Donation(
        id: id,
        donorName: guest ? (giftAid ? gift.giftAidName!.trim() : '') : donorName,
        causeName: cause.name,
        fund: cause.isZakat ? 'zakat' : 'general',
        amountCents: gift.amountCents,
        currency: gift.currency,
        status: 'paid',
        createdAt: now,
        paidAt: now,
        recurring: gift.recurring,
        anonymous: gift.anonymous,
        giftAid: giftAid,
        message: gift.message,
        receiptNo: 'RD-${now.year}-${n.toString().padLeft(6, '0')}',
        gateway: gateway,
        inNameOf: (gift.inNameOf ?? '').trim().isEmpty ? null : gift.inNameOf!.trim(),
        receiptEmail: email.isEmpty ? null : email.toLowerCase(),
        guest: guest,
        providerStatus: 'paid',
        giftAidName: giftAid ? gift.giftAidName?.trim() : null,
        giftAidAddress: giftAid ? gift.giftAidAddress?.trim() : null,
        giftAidPostcode: giftAid ? gift.giftAidPostcode?.trim().toUpperCase() : null,
      ),
      cause.id!,
    ));
    return GiftStarted(GiveResult.paid, id);
  }

  @override
  Future<void> stopMonthly(String donationId) async {
    final i = _gifts.indexWhere((g) => g.$2.id == donationId && (g.$1 == donorId || _isAdmin));
    if (i < 0) throw StateError('No such gift');
    final g = _gifts[i].$2;
    if (!g.recurring || g.parentId != null) throw StateError('This is not a monthly gift');
    if (g.monthlyEnded) return;
    _gifts[i] = (_gifts[i].$1, g.stopped(), _gifts[i].$3);
  }

  /// Demo stand-in for the gateway reporting a refund.
  static void markRefundedForDemo(String donationId) {
    final i = _gifts.indexWhere((g) => g.$2.id == donationId);
    if (i >= 0) _gifts[i] = (_gifts[i].$1, _gifts[i].$2.copyWith(status: 'refunded'), _gifts[i].$3);
  }

  @override
  Future<void> saveSettings(DonationSettings s) async {
    _adminOnly('Only the Admin changes donation settings');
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
    _adminOnly();
    if (c.name.trim().isEmpty) throw StateError('Give the fund a name');
    if (!fundIcons.contains(c.icon)) throw StateError('Choose an icon from the list');
    if (c.impactLine.length > 120) throw StateError('Keep the impact line under 120 letters');
    for (final e in c.suggestedAmounts.entries) {
      if (!donationCurrencies.contains(e.key) || e.value.length > 6 || e.value.any((a) => a <= 0 || a % 100 != 0)) {
        throw StateError('Suggested amounts are up to 6 whole amounts per currency');
      }
    }
    if (c.id == null) {
      final sort = _causes.fold(0, (m, x) => x.sort > m ? x.sort : m) + 1;
      _causes.add(DonationCause(
        id: 'fund-${clock.now().microsecondsSinceEpoch}',
        name: c.name.trim(),
        description: c.description.trim(),
        targetCents: c.targetCents,
        currency: c.targetCents == null ? null : c.currency,
        isZakat: c.isZakat,
        active: c.active,
        sort: sort,
        icon: c.icon,
        impactLine: c.impactLine.trim(),
        suggestedAmounts: c.suggestedAmounts,
        currencies: c.currencies,
        gateways: c.gateways,
      ));
    } else {
      final i = _causes.indexWhere((x) => x.id == c.id);
      if (i < 0) throw StateError('No such fund');
      final old = _causes[i];
      if (old.isZakat != c.isZakat && _gifts.any((g) => g.$3 == c.id)) {
        throw StateError('This fund already has gifts; make a new fund instead of changing Zakat');
      }
      _causes[i] = DonationCause(
        id: old.id,
        name: c.name.trim(),
        description: c.description.trim(),
        targetCents: c.targetCents,
        currency: c.targetCents == null ? null : c.currency,
        isZakat: c.isZakat,
        active: c.active,
        sort: old.sort,
        icon: c.icon,
        impactLine: c.impactLine.trim(),
        suggestedAmounts: c.suggestedAmounts,
        currencies: c.currencies,
        gateways: c.gateways,
        archived: old.archived,
      );
    }
  }

  @override
  Future<void> archiveCause(String id, bool archived) async {
    _adminOnly();
    final i = _causes.indexWhere((x) => x.id == id);
    if (i < 0) throw StateError('No such fund');
    _causes[i] = _causes[i].copyWith(archived: archived);
  }

  @override
  Future<void> orderCauses(List<String> ids) async {
    _adminOnly();
    final ordered = _sorted(_causes)
      ..sort((a, b) {
        final ia = ids.indexOf(a.id!), ib = ids.indexOf(b.id!);
        return (ia < 0 ? 1000000 + a.sort : ia).compareTo(ib < 0 ? 1000000 + b.sort : ib);
      });
    _causes
      ..clear()
      ..addAll([for (var i = 0; i < ordered.length; i++) ordered[i].copyWith(sort: i + 1)]);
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

  @override
  Future<PaymentSettings> paymentSettings() async {
    _adminOnly('Only the Admin sees payment settings');
    return PaymentSettings(gateways: [_gateways[stripeGateway]!, _gateways[pkGateway]!], routes: Map.of(_routes));
  }

  @override
  Future<void> setGateway(String id, {required bool enabled, required String mode}) async {
    _adminOnly('Only the Admin changes payment settings');
    final g = _gateways[id];
    if (g == null) throw StateError('No such gateway');
    if (mode != 'test' && mode != 'live') throw StateError('Mode is test or live');
    _gateways[id] = GatewaySetting(id: g.id, name: g.name, currencies: g.currencies, enabled: enabled, mode: mode);
  }

  @override
  Future<void> setRoute(String country, String? gateway) async {
    _adminOnly('Only the Admin changes payment settings');
    final code = country.trim().toUpperCase();
    if (!RegExp(r'^[A-Z]{2}$').hasMatch(code)) throw StateError('Use the two-letter country code, for example PK');
    if (gateway == null) {
      _routes.remove(code);
    } else {
      _routes[code] = gateway;
    }
  }

  @override
  Future<List<GatewayKeyStatus>> keyStatus({String? test}) async {
    _adminOnly('Only the Admin sees payment settings');
    // Demo: no keys are set on a phone.
    return [
      for (final id in [stripeGateway, pkGateway])
        GatewayKeyStatus(
          id: id,
          keySet: false,
          secrets: {
            for (final s in id == stripeGateway
                ? const ['STRIPE_SECRET_KEY', 'STRIPE_WEBHOOK_SECRET']
                : const ['PK_GATEWAY_MERCHANT_ID', 'PK_GATEWAY_SECRET', 'PK_GATEWAY_WEBHOOK_SECRET'])
              s: false,
          },
          webhookUrl: 'https://<project>.supabase.co/functions/v1/${id == stripeGateway ? 'stripe-webhook' : 'pk-webhook'}',
          testOk: test == id ? false : null,
          testDetail: test == id ? 'Demo: no keys are set. Set them as Supabase function secrets.' : null,
        ),
    ];
  }
}

final donationsRepositoryProvider = Provider<DonationsRepository>((ref) {
  final user = ref.watch(sessionProvider);
  if (user == null) {
    // A guest on the Donate page.
    return AppConfig.hasBackend
        ? SupabaseDonationsRepository()
        : DemoDonationsRepository(guestDonorId, '', AppRole.reader, guest: true);
  }
  if (user.demo) return DemoDonationsRepository(user.id, user.name, user.role);
  return SupabaseDonationsRepository();
});

/// The demo guest's gifts (no account).
const guestDonorId = 'demo-guest';

/// Whether a guest (signed out) may give: the Admin's donations switch,
/// read from the public catalog.
final guestDonationsOpenProvider = Provider<bool>((ref) {
  if (ref.watch(sessionProvider) != null) return false;
  return ref.watch(donationCatalogProvider).value?.settings.enabled ?? false;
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

final donationCatalogProvider =
    FutureProvider<DonationCatalog>((ref) => ref.watch(donationsRepositoryProvider).catalog());

/// The donor's country: family or profile, else the phone's region.
final donationCountryProvider = FutureProvider<String?>((ref) async {
  String? country;
  try {
    country = await ref.watch(donationsRepositoryProvider).myCountry();
  } catch (_) {
    country = null;
  }
  return country ?? PlatformDispatcher.instance.locale.countryCode;
});

final donationCausesProvider =
    FutureProvider<List<DonationCause>>((ref) => ref.watch(donationsRepositoryProvider).causes());
final myDonationsProvider = FutureProvider<List<Donation>>((ref) => ref.watch(donationsRepositoryProvider).myDonations());
final allDonationsProvider = FutureProvider<List<Donation>>((ref) => ref.watch(donationsRepositoryProvider).allDonations());
final donationTotalsProvider =
    FutureProvider<List<DonationTotal>>((ref) => ref.watch(donationsRepositoryProvider).totals());
final paymentSettingsProvider =
    FutureProvider<PaymentSettings>((ref) => ref.watch(donationsRepositoryProvider).paymentSettings());
final gatewayKeyStatusProvider =
    FutureProvider<List<GatewayKeyStatus>>((ref) => ref.watch(donationsRepositoryProvider).keyStatus());
