import 'package:rattil/core/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/demo_people.dart';
import '../core/session.dart';
import 'catalog.dart';

/// One learner's share of the family's monthly bill.
class BillingLine {
  const BillingLine({
    required this.learner,
    required this.description,
    required this.totalCents,
    this.discountCents = 0,
    this.recordingRequested = false,
    this.recordingCents = 0,
  });
  final String learner;
  final String description;
  final int totalCents;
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
  });

  final List<BillingLine> lines;
  final String currency;
  final String? status; // null = never paid; incomplete | active | past_due | paused | cancelled
  final int? monthlyTotalCents;
  final DateTime? periodEnd;
  final DateTime? graceUntil;
  final DateTime? lastPaidAt;

  bool get needsPayment => status == null || status == 'incomplete' || status == 'cancelled';
  bool get isOverdue => status == 'past_due';

  factory BillingOverview.fromJson(Map<String, dynamic> j, {List<BillingLine> lines = const []}) {
    DateTime? t(String k) => j[k] == null ? null : DateTime.parse(j[k] as String);
    return BillingOverview(
      lines: lines,
      currency: j['currency'] as String,
      status: j['status'] as String?,
      monthlyTotalCents: (j['monthly_total_cents'] as num?)?.toInt(),
      periodEnd: t('current_period_end'),
      graceUntil: t('grace_until'),
      lastPaidAt: t('last_paid_at'),
    );
  }
}

/// Billing through Stripe. The app never handles card details: it opens
/// Stripe's own pages in the browser, and Stripe tells the server (webhook).
abstract class BillingRepository {
  Future<BillingOverview?> overview();

  /// Opens Stripe Checkout for the first payment.
  Future<void> startCheckout();

  /// Opens Stripe's portal to change card, see invoices or cancel.
  Future<void> openPortal();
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
    return BillingOverview.fromJson(row, lines: [
      for (final q in quote)
        BillingLine(
          learner: q['student_name'] as String,
          description: q['description'] as String,
          totalCents: (q['total_cents'] as num).toInt(),
          discountCents: (q['discount_cents'] as num).toInt(),
          recordingRequested: asked.contains(q['enrollment_id']),
          recordingCents: (q['recording_cents'] as num?)?.toInt() ?? 0,
        ),
    ]);
  }

  Future<void> _open(String function) async {
    final res = await _db.functions.invoke(function, method: HttpMethod.post);
    final url = (res.data as Map<String, dynamic>)['url'] as String;
    if (!await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication)) {
      throw StateError('Could not open the payment page');
    }
  }

  @override
  Future<void> startCheckout() => _open('create-checkout');

  @override
  Future<void> openPortal() => _open('billing-portal');
}

class DemoBillingRepository implements BillingRepository {
  @override
  Future<BillingOverview?> overview() async => DemoWorld.family == 'rahman'
      ? BillingOverview(
          currency: 'GBP',
          status: 'active',
          monthlyTotalCents: 14400,
          lines: const [
            BillingLine(learner: 'Ibrahim', description: 'Ibrahim: Nazra, 30 min, 5 days a week', totalCents: 7200, discountCents: 800),
            BillingLine(learner: 'Zaid', description: 'Zaid: Noorani Qaida, 30 min, 5 days a week', totalCents: 7200, discountCents: 800),
          ],
          periodEnd: clock.now().add(const Duration(days: 20)),
          lastPaidAt: clock.now().subtract(const Duration(days: 10)),
        )
      : BillingOverview(
        currency: 'GBP',
        status: 'active',
        // Maryam asked for recordings: charged only while Class recordings is on (B-008).
        monthlyTotalCents: 24400 + _demoRecording,
        lines: [
          BillingLine(learner: 'Maryam', description: 'Maryam: Tajweed, 45 min, 5 days a week', totalCents: 10000 + _demoRecording,
              recordingRequested: true, recordingCents: _demoRecording),
          BillingLine(learner: 'Aisha', description: 'Aisha: Noorani Qaida, 30 min, 5 days a week', totalCents: 7200, discountCents: 800),
          BillingLine(learner: 'Yusuf', description: 'Yusuf: Nazra, 30 min, 5 days a week', totalCents: 7200, discountCents: 800),
        ],
        periodEnd: clock.now().add(const Duration(days: 12)),
        lastPaidAt: clock.now().subtract(const Duration(days: 18)),
      );

  static int get _demoRecording => DemoRecordingStore.enabled ? 3000 : 0;

  @override
  Future<void> startCheckout() async => throw StateError('Payments work once the app is connected to the server.');

  @override
  Future<void> openPortal() async => throw StateError('Payments work once the app is connected to the server.');
}

final billingRepositoryProvider = Provider<BillingRepository>((ref) {
  final user = ref.watch(sessionProvider);
  return (user?.demo ?? true) ? DemoBillingRepository() : SupabaseBillingRepository();
});

final billingOverviewProvider = FutureProvider<BillingOverview?>((ref) => ref.watch(billingRepositoryProvider).overview());
