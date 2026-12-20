import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/session.dart';

class BillingOverview {
  const BillingOverview({
    required this.currency,
    this.status,
    this.monthlyTotalCents,
    this.periodEnd,
    this.graceUntil,
    this.lastPaidAt,
  });

  final String currency;
  final String? status; // null = never paid; incomplete | active | past_due | paused | cancelled
  final int? monthlyTotalCents;
  final DateTime? periodEnd;
  final DateTime? graceUntil;
  final DateTime? lastPaidAt;

  bool get needsPayment => status == null || status == 'incomplete' || status == 'cancelled';
  bool get isOverdue => status == 'past_due';

  factory BillingOverview.fromJson(Map<String, dynamic> j) {
    DateTime? t(String k) => j[k] == null ? null : DateTime.parse(j[k] as String);
    return BillingOverview(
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
    return row == null ? null : BillingOverview.fromJson(row);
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
  Future<BillingOverview?> overview() async => BillingOverview(
        currency: 'GBP',
        status: 'active',
        monthlyTotalCents: 16200,
        periodEnd: DateTime.now().add(const Duration(days: 12)),
        lastPaidAt: DateTime.now().subtract(const Duration(days: 18)),
      );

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
