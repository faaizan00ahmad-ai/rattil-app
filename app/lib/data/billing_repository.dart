import 'package:rattil/core/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/config.dart';
import '../core/demo_people.dart';
import '../core/session.dart';
import 'catalog.dart';

/// One learner's share of the family's monthly bill.
class BillingLine {
  const BillingLine({
    required this.learner,
    required this.description,
    required this.totalCents,
    this.enrollmentId,
    this.discountCents = 0,
    this.recordingRequested = false,
    this.recordingCents = 0,
  });
  final String learner;
  final String description;
  final int totalCents;
  final String? enrollmentId;
  final int discountCents;

  /// The learner asked for the recording add-on (B-008).
  final bool recordingRequested;
  final int recordingCents;

  /// Asked for, but Class recordings is off: shown as not charged.
  bool get recordingNotCharged => recordingRequested && recordingCents == 0;
}

class BillingOverview {
  const BillingOverview({
    this.lines = const [],
    required this.currency,
    this.status,
    this.monthlyTotalCents,
    this.periodEnd,
    this.graceUntil,
    this.lastPaidAt,
    this.cancelAt,
    this.teamWaitDays = 7,
  });

  /// Only learners with a held or active team (B-013): waiting learners are
  /// not charged and are not in these lines.
  final List<BillingLine> lines;
  final String currency;
  final String? status; // null = never paid; incomplete | active | past_due | paused | cancelled
  final int? monthlyTotalCents;
  final DateTime? periodEnd;
  final DateTime? graceUntil;
  final DateTime? lastPaidAt;

  /// Cancelling at the end of the period (B-016): the subscription ends then.
  final DateTime? cancelAt;

  /// "We will tell you within N days" (Admin setting `team_wait_days`, B-014).
  final int teamWaitDays;

  bool get needsPayment => status == null || status == 'incomplete' || status == 'cancelled';
  bool get isOverdue => status == 'past_due';
  bool get isCancelling => cancelAt != null && !needsPayment;

  factory BillingOverview.fromJson(Map<String, dynamic> j, {List<BillingLine> lines = const [], int teamWaitDays = 7}) {
    DateTime? t(String k) => j[k] == null ? null : DateTime.parse(j[k] as String);
    return BillingOverview(
      lines: lines,
      currency: j['currency'] as String,
      status: j['status'] as String?,
      monthlyTotalCents: (j['monthly_total_cents'] as num?)?.toInt(),
      periodEnd: t('current_period_end'),
      graceUntil: t('grace_until'),
      lastPaidAt: t('last_paid_at'),
      cancelAt: t('cancel_at'),
      teamWaitDays: teamWaitDays,
    );
  }
}

// ---------------------------------------------------------------- payment summary (B-014, B-017, B-020)

/// The first, part month: from the start date to the end of its month,
/// counted in whole days (dates, not hours, so clock changes do not matter).
class FirstPeriod {
  const FirstPeriod({required this.from, required this.to, required this.days, required this.daysInMonth});
  final DateTime from;
  final DateTime to;
  final int days;
  final int daysInMonth;

  /// Renewals are on the 1st of the month after the first period.
  DateTime get renewsOn => DateTime.utc(to.year, to.month, to.day + 1);

  /// [today] is the family's local date. GB and IE families who choose to
  /// start after the 14-day cooling-off period start 14 days later.
  factory FirstPeriod.starting(DateTime today, {int delayDays = 0}) {
    final from = DateTime.utc(today.year, today.month, today.day + delayDays);
    final to = DateTime.utc(from.year, from.month + 1, 0);
    return FirstPeriod(from: from, to: to, days: to.day - from.day + 1, daysInMonth: to.day);
  }

  /// The same rounding as the server (`checkout_plan`).
  int proRata(int monthlyCents) => (monthlyCents * days / daysInMonth).round();
}

class PaymentPlanLine {
  const PaymentPlanLine({required this.learner, required this.description, required this.monthlyCents, required this.firstCents});
  final String learner;
  final String description;
  final int monthlyCents;
  final int firstCents;
}

/// What the parent agrees to before paying, and what Stripe then charges.
class PaymentPlan {
  const PaymentPlan({
    required this.currency,
    required this.lines,
    required this.first,
    required this.coolingOff,
    required this.expressStart,
    this.holdUntil,
  });
  final String currency;
  final List<PaymentPlanLine> lines;
  final FirstPeriod first;

  /// GB and IE: 14 days to cancel.
  final bool coolingOff;
  final bool expressStart;
  final DateTime? holdUntil;

  int get monthlyCents => lines.fold(0, (s, l) => s + l.monthlyCents);
  int get firstCents => lines.fold(0, (s, l) => s + l.firstCents);
  bool get isEmpty => lines.isEmpty;

  factory PaymentPlan.fromJson(Map<String, dynamic> j) {
    DateTime d(String k) {
      final p = DateTime.parse(j[k] as String);
      return DateTime.utc(p.year, p.month, p.day);
    }

    return PaymentPlan(
      currency: j['currency'] as String,
      lines: [
        for (final l in (j['lines'] as List).cast<Map<String, dynamic>>())
          PaymentPlanLine(
            learner: l['student_name'] as String,
            description: l['description'] as String,
            monthlyCents: (l['total_cents'] as num).toInt(),
            firstCents: (l['first_cents'] as num).toInt(),
          ),
      ],
      first: FirstPeriod(
        from: d('first_from'),
        to: d('first_to'),
        days: (j['first_days'] as num).toInt(),
        daysInMonth: (j['days_in_month'] as num).toInt(),
      ),
      coolingOff: j['cooling_off'] as bool? ?? false,
      expressStart: j['express_start'] as bool? ?? false,
      holdUntil: j['hold_until'] == null ? null : DateTime.parse(j['hold_until'] as String),
    );
  }
}

/// What a GB or IE family gets back if they cancel within 14 days (B-021).
class RefundQuote {
  const RefundQuote({
    required this.eligible,
    this.currency = 'GBP',
    this.paidCents = 0,
    this.chargeCents = 0,
    this.refundCents = 0,
    this.classesTaken = 0,
    this.classesInMonth = 0,
    this.deadline,
    this.askedAgain = false,
  });
  final bool eligible;
  final String currency;
  final int paidCents;
  final int chargeCents;
  final int refundCents;
  final int classesTaken;
  final int classesInMonth;
  final DateTime? deadline;

  /// QA-R4-UK-02: asked in time, but Stripe could not pay it. It can be asked
  /// again after the 14 days, for the amount fixed the first time.
  final bool askedAgain;

  factory RefundQuote.fromJson(Map<String, dynamic> j) => (j['eligible'] as bool? ?? false)
      ? RefundQuote(
          eligible: true,
          currency: j['currency'] as String,
          paidCents: (j['paid_cents'] as num).toInt(),
          chargeCents: (j['charge_cents'] as num).toInt(),
          refundCents: (j['refund_cents'] as num).toInt(),
          classesTaken: (j['classes_taken'] as num).toInt(),
          classesInMonth: (j['classes_in_month'] as num).toInt(),
          deadline: DateTime.parse(j['deadline'] as String),
          askedAgain: j['asked_again'] as bool? ?? false,
        )
      : const RefundQuote(eligible: false);
}

/// The rule (same as the server's refund_due): paid, less the classes taken
/// at the monthly fee divided by the classes in that month.
int refundDue({required int paidCents, required int monthlyCents, required int taken, required int classesInMonth}) {
  final charge = (monthlyCents * taken / (classesInMonth < 1 ? 1 : classesInMonth)).round();
  return paidCents - charge < 0 ? 0 : paidCents - charge;
}

/// Weekdays (Monday to Friday) in [day]'s month.
int weekdaysInMonth(DateTime day) {
  final last = DateTime.utc(day.year, day.month + 1, 0).day;
  var n = 0;
  for (var d = 1; d <= last; d++) {
    if (DateTime.utc(day.year, day.month, d).weekday <= DateTime.friday) n++;
  }
  return n;
}

/// Notices are read a page at a time.
const noticePageSize = 20;

/// A notice the law asks us to give (B-018): kept, and can be saved as a PDF.
class BillingNotice {
  const BillingNotice({
    required this.id,
    required this.kind,
    required this.title,
    required this.body,
    required this.createdAt,
    this.amountCents,
    this.currency,
    this.appliesOn,
  });
  final String id;
  final String kind;
  final String title;
  final String body;
  final DateTime createdAt;
  final int? amountCents;
  final String? currency;
  final DateTime? appliesOn;

  factory BillingNotice.fromJson(Map<String, dynamic> j) => BillingNotice(
        id: j['id'] as String,
        kind: j['kind'] as String,
        title: j['title'] as String,
        body: j['body'] as String,
        createdAt: DateTime.parse(j['created_at'] as String),
        amountCents: (j['amount_cents'] as num?)?.toInt(),
        currency: j['currency'] as String?,
        appliesOn: j['applies_on'] == null ? null : DateTime.parse(j['applies_on'] as String),
      );
}

/// A refund for the Admin's Refunds screen.
class RefundItem {
  const RefundItem({
    required this.id,
    required this.family,
    required this.status,
    required this.paidCents,
    required this.chargeCents,
    required this.amountCents,
    required this.currency,
    required this.classesTaken,
    required this.requestedAt,
    this.refundSent = false,
    this.subscriptionEnded = false,
  });
  final String id;
  final String family;
  final String status; // requested | pending | succeeded | failed
  final int paidCents;
  final int chargeCents;
  final int amountCents;
  final String currency;
  final int classesTaken;
  final DateTime requestedAt;

  /// QA-R3-03: issuing has two steps (refund sent, subscription ended).
  final bool refundSent;
  final bool subscriptionEnded;

  bool get toIssue => status == 'requested';

  /// Issued, but a step did not finish (Stripe could not be reached, or
  /// ending the subscription failed): Try again does only what is left.
  bool get needsRetry => status == 'pending' && (!refundSent || !subscriptionEnded);

  factory RefundItem.fromJson(Map<String, dynamic> j) => RefundItem(
        id: j['id'] as String,
        family: j['family'] as String? ?? 'Family',
        status: j['status'] as String,
        paidCents: (j['paid_cents'] as num).toInt(),
        chargeCents: (j['charge_cents'] as num).toInt(),
        amountCents: (j['amount_cents'] as num).toInt(),
        currency: j['currency'] as String,
        classesTaken: (j['classes_taken'] as num).toInt(),
        requestedAt: DateTime.parse(j['requested_at'] as String),
        refundSent: j['refund_sent_at'] != null,
        subscriptionEnded: j['subscription_ended_at'] != null,
      );

  RefundItem withStatus(String s) => RefundItem(
      id: id, family: family, status: s, paidCents: paidCents, chargeCents: chargeCents, amountCents: amountCents,
      currency: currency, classesTaken: classesTaken, requestedAt: requestedAt,
      refundSent: s != 'requested', subscriptionEnded: s != 'requested');
}

const cancelReasons = {
  'price': 'Price',
  'time': 'Class times',
  'teacher': 'Teacher or QC',
  'moving': 'Moving or travelling',
  'other': 'Something else',
};

/// Billing through Stripe. The app never handles card details: it opens
/// Stripe's own pages in the browser, and Stripe tells the server (webhook).
abstract class BillingRepository {
  Future<BillingOverview?> overview();

  /// The payment summary for learners with a held team (B-017).
  /// [expressStart]: the choice on the summary (null: the stored one).
  Future<PaymentPlan> plan({bool? expressStart});

  /// Records "Agree and pay" (and the start choice), then opens Stripe
  /// Checkout for the first payment.
  Future<void> agreeAndPay({bool? expressStart});

  /// Opens Stripe's portal to change card or see invoices.
  Future<void> openPortal();

  /// B-016: cancel at the end of the paid period, with an optional reason.
  Future<void> cancelSubscription({String? reason, String? details});

  /// B-016: undo the cancellation.
  Future<void> keepSubscription();

  /// B-021: what a cancellation within the 14 days would refund.
  Future<RefundQuote> refundQuote();

  /// B-021: cancel within the 14 days and ask for the refund.
  Future<RefundQuote> cancelWithRefund();

  /// B-018: the family's notices, newest first, a page at a time
  /// (QA-R3-11: every notice can be opened, not only the newest).
  Future<List<BillingNotice>> notices({int offset = 0, int limit = noticePageSize});

  /// Admin: refunds to issue and issued.
  Future<List<RefundItem>> refunds();

  /// Admin: refund through Stripe (ends the subscription).
  Future<void> issueRefund(String refundId);
}

class SupabaseBillingRepository implements BillingRepository {
  SupabaseClient get _db => Supabase.instance.client;

  @override
  Future<BillingOverview?> overview() async {
    final row = await _db.from('billing_overview').select().maybeSingle();
    if (row == null) return null;
    // Each learner's line, priced by the server (same as the Stripe bill).
    final quote = (await _db.rpc('quote_family', params: {'p_family_id': row['family_id']}) as List).cast<Map<String, dynamic>>();
    final ids = [for (final q in quote) q['enrollment_id'] as String];
    final asked = ids.isEmpty
        ? const <String>{}
        : {
            for (final e in await _db.from('enrollments').select('id, recording_addon').inFilter('id', ids))
              if (e['recording_addon'] == true) e['id'] as String,
          };
    final wait = await _db.from('app_settings').select('value').eq('key', 'team_wait_days').maybeSingle();
    return BillingOverview.fromJson(row, teamWaitDays: (wait?['value'] as num?)?.toInt() ?? 7, lines: [
      for (final q in quote)
        BillingLine(
          learner: q['student_name'] as String,
          description: q['description'] as String,
          totalCents: (q['total_cents'] as num).toInt(),
          enrollmentId: q['enrollment_id'] as String,
          discountCents: (q['discount_cents'] as num).toInt(),
          recordingRequested: asked.contains(q['enrollment_id']),
          recordingCents: (q['recording_cents'] as num?)?.toInt() ?? 0,
        ),
    ]);
  }

  Future<String> _familyId() async {
    final row = await _db.from('billing_overview').select('family_id').maybeSingle();
    if (row == null) throw StateError('Add your learners first');
    return row['family_id'] as String;
  }

  Future<Map<String, dynamic>> _portal(Map<String, dynamic> body) async {
    final res = await _db.functions.invoke('billing-portal', method: HttpMethod.post, body: body);
    return (res.data as Map).cast<String, dynamic>();
  }

  Future<void> _launch(String url) async {
    if (!await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication)) {
      throw StateError('Could not open the payment page');
    }
  }

  @override
  Future<PaymentPlan> plan({bool? expressStart}) async => PaymentPlan.fromJson(
      (await _db.rpc('checkout_plan', params: {'p_family_id': await _familyId(), 'p_express_start': expressStart}) as Map)
          .cast<String, dynamic>());

  @override
  Future<void> agreeAndPay({bool? expressStart}) async {
    await _db.rpc('agree_to_pay', params: {'p_express_start': expressStart, 'p_app_version': AppConfig.appVersion});
    final res = await _db.functions.invoke('create-checkout', method: HttpMethod.post);
    await _launch((res.data as Map)['url'] as String);
  }

  @override
  Future<void> openPortal() async => _launch((await _portal({'action': 'portal'}))['url'] as String);

  @override
  Future<void> cancelSubscription({String? reason, String? details}) async {
    await _portal({'action': 'cancel'});
    if (reason != null) await _db.rpc('cancel_reason', params: {'p_reason': reason, 'p_details': details});
  }

  @override
  Future<void> keepSubscription() => _portal({'action': 'keep'});

  @override
  Future<RefundQuote> refundQuote() async =>
      RefundQuote.fromJson((await _db.rpc('cooling_off_refund') as Map).cast<String, dynamic>());

  @override
  Future<RefundQuote> cancelWithRefund() async =>
      RefundQuote.fromJson((await _db.rpc('request_cooling_off_refund') as Map).cast<String, dynamic>());

  @override
  Future<List<BillingNotice>> notices({int offset = 0, int limit = noticePageSize}) async => (await _db
          .from('notices')
          .select()
          .order('created_at', ascending: false)
          .order('id')
          .range(offset, offset + limit - 1))
      .map(BillingNotice.fromJson)
      .toList();

  @override
  Future<List<RefundItem>> refunds() async =>
      (await _db.rpc('refund_list') as List).cast<Map<String, dynamic>>().map(RefundItem.fromJson).toList();

  @override
  Future<void> issueRefund(String refundId) => _portal({'action': 'refund', 'refund_id': refundId});
}

// ---------------------------------------------------------------- demo

/// Demo billing with a fake Stripe: what Stripe and its webhook would do
/// happens at once. Shared by every demo screen in the run.
class DemoBillingStore {
  /// Zaid (Rahman family): waiting -> held (the Coordinator confirmed a
  /// team) -> active (Fatima agreed and paid).
  static String zaid = 'waiting';
  static DateTime? zaidHeldUntil;
  static final cancelAt = <String, DateTime>{};
  static final ended = <String>{};
  static final _notices = <String, List<BillingNotice>>{};
  static final refunds = <RefundItem>[];
  static DateTime? agreedAt;
  static var _n = 0;

  static void reset() {
    zaid = 'waiting';
    zaidHeldUntil = null;
    cancelAt.clear();
    ended.clear();
    _notices.clear();
    refunds.clear();
    agreedAt = null;
  }

  static void holdZaid() {
    zaid = 'held';
    zaidHeldUntil = clock.now().add(const Duration(hours: 48));
  }

  static List<BillingNotice> noticesFor(String family) => _notices.putIfAbsent(family, () => [
        // The Khan family renews in 6 days: the 7-day reminder is there.
        if (family == 'khan')
          BillingNotice(
            id: 'demo-n-renewal',
            kind: 'renewal',
            title: 'Renewal on ${_day(periodEnd(family))}: £244.00',
            body: 'Your subscription renews on ${_day(periodEnd(family))} and £244.00 will be taken. '
                'To stop, open Account, Billing, Cancel subscription before then.',
            createdAt: clock.now().subtract(const Duration(hours: 20)),
            amountCents: 24400,
            currency: 'GBP',
            appliesOn: periodEnd(family),
          ),
      ]);

  static void addNotice(String family, String kind, String title, String body, {int? amountCents}) =>
      noticesFor(family).insert(
          0,
          BillingNotice(
              id: 'demo-n-${_n++}', kind: kind, title: title, body: body, createdAt: clock.now(),
              amountCents: amountCents, currency: 'GBP'));

  static DateTime periodEnd(String family) =>
      clock.now().add(Duration(days: family == 'rahman' ? 20 : 6));
  static DateTime paidAt(String family) =>
      clock.now().subtract(Duration(days: family == 'rahman' ? 10 : 24));

  static String _day(DateTime d) {
    const months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October',
      'November', 'December'];
    final l = d.toLocal();
    return '${l.day} ${months[l.month - 1]}';
  }
}

class DemoBillingRepository implements BillingRepository {
  String get _family => DemoWorld.family;

  @override
  Future<BillingOverview?> overview() async {
    final family = _family;
    final ended = DemoBillingStore.ended.contains(family);
    // A new family (B-241): nothing is charged until a team is confirmed.
    if (DemoWorld.isNewFamily) return const BillingOverview(currency: 'GBP', monthlyTotalCents: 0);
    if (family == 'rahman') {
      // Zaid is charged only once his team is held or active (B-013).
      final zaidCharged = DemoBillingStore.zaid != 'waiting';
      final lines = [
        const BillingLine(learner: 'Ibrahim', enrollmentId: 'demo-en-i', description: 'Ibrahim: Nazra, 30 min, 5 days a week',
            totalCents: 8000),
        if (zaidCharged)
          const BillingLine(learner: 'Zaid', enrollmentId: 'demo-e1', description: 'Zaid: Noorani Qaida, 30 min, 5 days a week',
              totalCents: 7200, discountCents: 800),
      ];
      return BillingOverview(
        currency: 'GBP',
        status: ended ? 'cancelled' : 'active',
        monthlyTotalCents: lines.fold<int>(0, (s, l) => s + l.totalCents),
        lines: lines,
        periodEnd: DemoBillingStore.periodEnd(family),
        lastPaidAt: DemoBillingStore.paidAt(family),
        cancelAt: ended ? null : DemoBillingStore.cancelAt[family],
      );
    }
    return BillingOverview(
      currency: 'GBP',
      status: ended ? 'cancelled' : 'active',
      // Maryam asked for recordings: charged only while Class recordings is on (B-008).
      monthlyTotalCents: 24400 + _demoRecording,
      lines: [
        BillingLine(learner: 'Maryam', enrollmentId: 'demo-en-m', description: 'Maryam: Tajweed, 45 min, 5 days a week',
            totalCents: 10000 + _demoRecording, recordingRequested: true, recordingCents: _demoRecording),
        const BillingLine(learner: 'Aisha', enrollmentId: 'demo-en-a', description: 'Aisha: Noorani Qaida, 30 min, 5 days a week',
            totalCents: 7200, discountCents: 800),
        const BillingLine(learner: 'Yusuf', enrollmentId: 'demo-en-y', description: 'Yusuf: Nazra, 30 min, 5 days a week',
            totalCents: 7200, discountCents: 800),
      ],
      periodEnd: DemoBillingStore.periodEnd(family),
      lastPaidAt: DemoBillingStore.paidAt(family),
      cancelAt: ended ? null : DemoBillingStore.cancelAt[family],
    );
  }

  static int get _demoRecording => DemoRecordingStore.enabled ? 3000 : 0;

  @override
  Future<PaymentPlan> plan({bool? expressStart}) async {
    final held = _family == 'rahman' && DemoBillingStore.zaid == 'held';
    final express = expressStart ?? true;
    final now = clock.now();
    final first = FirstPeriod.starting(DateTime(now.year, now.month, now.day), delayDays: express ? 0 : 14);
    return PaymentPlan(
      currency: 'GBP',
      lines: [
        if (held)
          PaymentPlanLine(learner: 'Zaid', description: 'Zaid: Noorani Qaida, 30 min, 5 days a week', monthlyCents: 7200,
              firstCents: first.proRata(7200)),
      ],
      first: first,
      coolingOff: true,
      expressStart: express,
      holdUntil: held ? DemoBillingStore.zaidHeldUntil : null,
    );
  }

  @override
  Future<void> agreeAndPay({bool? expressStart}) async {
    final p = await plan(expressStart: expressStart);
    if (p.isEmpty) throw StateError('We will tell you when your team is ready');
    if (p.coolingOff && expressStart == null) throw StateError('Choose when classes start');
    DemoBillingStore.agreedAt = clock.now();
    // Fake Stripe: paid at once, and the webhook starts Zaid's classes.
    DemoBillingStore.zaid = 'active';
    DemoBillingStore.zaidHeldUntil = null;
  }

  @override
  Future<void> openPortal() async => throw StateError('Payments work once the app is connected to the server.');

  @override
  Future<void> cancelSubscription({String? reason, String? details}) async {
    final family = _family;
    final end = DemoBillingStore.periodEnd(family);
    DemoBillingStore.cancelAt[family] = end;
    DemoBillingStore.addNotice(family, 'cancellation', 'Cancellation confirmed',
        'Ends on ${DemoBillingStore._day(end)}. Classes continue until then, with no more payments.');
  }

  @override
  Future<void> keepSubscription() async {
    final family = _family;
    DemoBillingStore.cancelAt.remove(family);
    DemoBillingStore.addNotice(family, 'cancellation_undone', 'Subscription kept',
        'You chose to keep your subscription. Classes and monthly payments continue as before.');
  }

  /// Rahman paid 80.00 ten days ago (GB): inside the 14 days. Khan paid 24
  /// days ago: past them.
  @override
  Future<RefundQuote> refundQuote() async {
    final family = _family;
    final paidAt = DemoBillingStore.paidAt(family);
    if (family != 'rahman') return const RefundQuote(eligible: false);
    // One refund per payment (QA-R3-02): a refund asked for or made ends it;
    // only a failed one can be asked again.
    if (DemoBillingStore.refunds.any((r) => r.status != 'failed' && r.status != 'cancelled')) {
      return const RefundQuote(eligible: false);
    }
    // QA-R4-UK-02: after a failed refund, the amount fixed the first time.
    final failed = DemoBillingStore.refunds.where((r) => r.status == 'failed').lastOrNull;
    if (failed != null) {
      return RefundQuote(
        eligible: true,
        currency: failed.currency,
        paidCents: failed.paidCents,
        chargeCents: failed.chargeCents,
        refundCents: failed.amountCents,
        classesTaken: failed.classesTaken,
        classesInMonth: weekdaysInMonth(paidAt),
        deadline: paidAt.add(const Duration(days: 14)),
        askedAgain: true,
      );
    }
    if (clock.now().difference(paidAt) > const Duration(days: 14)) return const RefundQuote(eligible: false);
    var taken = 0;
    final today = clock.now();
    for (var d = DateTime(paidAt.year, paidAt.month, paidAt.day); !d.isAfter(today); d = DateTime(d.year, d.month, d.day + 1)) {
      if (d.weekday <= DateTime.friday && d.isAfter(paidAt)) taken++;
    }
    final inMonth = weekdaysInMonth(paidAt);
    const paid = 8000;
    final refund = refundDue(paidCents: paid, monthlyCents: 8000, taken: taken, classesInMonth: inMonth);
    return RefundQuote(
      eligible: true,
      currency: 'GBP',
      paidCents: paid,
      chargeCents: paid - refund,
      refundCents: refund,
      classesTaken: taken,
      classesInMonth: inMonth,
      deadline: paidAt.add(const Duration(days: 14)),
    );
  }

  @override
  Future<RefundQuote> cancelWithRefund() async {
    final q = await refundQuote();
    if (DemoBillingStore.refunds.any((r) => r.toIssue || r.status == 'pending')) {
      throw StateError('You have already asked for a refund');
    }
    if (DemoBillingStore.refunds.any((r) => r.status == 'succeeded')) {
      throw StateError('You have already had a refund for this payment');
    }
    if (!q.eligible) throw StateError('The 14 days to cancel with a refund have passed');
    DemoBillingStore.refunds.insert(
        0,
        RefundItem(
            id: 'demo-refund-${DemoBillingStore._n++}', family: 'Fatima Rahman', status: 'requested', paidCents: q.paidCents,
            chargeCents: q.chargeCents, amountCents: q.refundCents, currency: q.currency, classesTaken: q.classesTaken,
            requestedAt: clock.now()));
    return q;
  }

  @override
  Future<List<BillingNotice>> notices({int offset = 0, int limit = noticePageSize}) async =>
      DemoBillingStore.noticesFor(_family).skip(offset).take(limit).toList();

  @override
  Future<List<RefundItem>> refunds() async => List.of(DemoBillingStore.refunds);

  @override
  Future<void> issueRefund(String refundId) async {
    final i = DemoBillingStore.refunds.indexWhere((r) => r.id == refundId);
    if (i < 0 || !(DemoBillingStore.refunds[i].toIssue || DemoBillingStore.refunds[i].needsRetry)) {
      throw StateError('This refund is not waiting to be issued');
    }
    final r = DemoBillingStore.refunds[i] = DemoBillingStore.refunds[i].withStatus('succeeded');
    // Fake Stripe: refunded, and the subscription ends at once.
    DemoBillingStore.ended.add('rahman');
    DemoBillingStore.addNotice('rahman', 'refund', 'Refund of ${_money(r.amountCents)}',
        'We have refunded ${_money(r.amountCents)} to your card: you paid ${_money(r.paidCents)}, less ${r.classesTaken} '
        'classes taken (${_money(r.chargeCents)}). It can take 5 to 10 days to show.',
        amountCents: r.amountCents);
  }

  static String _money(int cents) => '£${(cents / 100).toStringAsFixed(2)}';
}

final billingRepositoryProvider = Provider<BillingRepository>((ref) {
  final user = ref.watch(sessionProvider);
  return (user?.demo ?? true) ? DemoBillingRepository() : SupabaseBillingRepository();
});

final billingOverviewProvider = FutureProvider<BillingOverview?>((ref) => ref.watch(billingRepositoryProvider).overview());
final billingNoticesProvider = FutureProvider<List<BillingNotice>>((ref) => ref.watch(billingRepositoryProvider).notices());
final refundsProvider = FutureProvider<List<RefundItem>>((ref) => ref.watch(billingRepositoryProvider).refunds());
