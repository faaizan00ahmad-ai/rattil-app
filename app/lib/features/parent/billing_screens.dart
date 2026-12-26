import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/session.dart';
import '../../data/account_repository.dart';
import '../../data/billing_repository.dart';
import '../../shared/async_view.dart';
import '../../shared/notice_pdf.dart';
import '../../shared/report_pdf.dart' show sharePdf;
import '../../shared/text_dialog.dart';
import '../../core/formats.dart';

String billingError(Object e) => switch (e) {
      PostgrestException(:final message) => message,
      FunctionException(:final details) => '${(details as Map?)?['error'] ?? 'Could not reach payments. Try again.'}',
      StateError(:final message) => message,
      _ => 'Something went wrong. Please try again.',
    };

const _day = dayYearFormat;
const _short = shortDayFormat;

void _refreshBilling(WidgetRef ref) {
  ref.invalidate(billingOverviewProvider);
  ref.invalidate(billingNoticesProvider);
  ref.invalidate(myLearnersProvider);
}

// ---------------------------------------------------------------- B-017: payment summary
/// What the parent agrees to before paying (UK pre-contract information):
/// the price per learner and in total, the first payment and what it covers,
/// the renewal date, how to cancel, and the 14-day cooling-off terms (GB, IE)
/// with the required start choice (B-020).
class PaymentSummaryScreen extends ConsumerStatefulWidget {
  const PaymentSummaryScreen({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PaymentSummaryScreen()));

  @override
  ConsumerState<PaymentSummaryScreen> createState() => _PaymentSummaryScreenState();
}

class _PaymentSummaryScreenState extends ConsumerState<PaymentSummaryScreen> {
  bool? _express;
  late Future<PaymentPlan> _plan = ref.read(billingRepositoryProvider).plan();
  bool _busy = false;

  void _choose(bool express) => setState(() {
        _express = express;
        _plan = ref.read(billingRepositoryProvider).plan(expressStart: express);
      });

  Future<void> _pay(PaymentPlan plan) async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final demo = ref.read(sessionProvider)?.demo ?? true;
    try {
      await ref.read(billingRepositoryProvider).agreeAndPay(expressStart: plan.coolingOff ? _express : null);
      _refreshBilling(ref);
      navigator.pop();
      showMessage(
          messenger,
          demo
              ? 'Paid (demo). Classes start on ${_short.format(plan.first.from)}.'
              : 'Finish paying on the Stripe page. Classes appear here once Stripe confirms the payment.');
    } catch (e) {
      showMessage(messenger, billingError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Before you pay')),
      body: FutureBuilder<PaymentPlan>(
        future: _plan,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(billingError(snap.error!))));
          final plan = snap.data;
          if (plan == null) return const Center(child: CircularProgressIndicator());
          if (plan.isEmpty) {
            return const Padding(
              padding: EdgeInsets.all(24),
              child: Text('Nothing to pay yet. We will tell you when your team is ready.'),
            );
          }
          String m(int c) => money(c, plan.currency);
          Widget row(String label, String amount, {TextStyle? style}) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: Text(label, style: style)),
                  const SizedBox(width: 8),
                  Text(amount, style: style),
                ]),
              );
          final f = plan.first;
          final canPay = !_busy && (!plan.coolingOff || _express != null);
          return ListView(padding: const EdgeInsets.all(16), children: [
            Text('Monthly price', style: text.titleMedium),
            for (final l in plan.lines) row(l.description, m(l.monthlyCents)),
            const Divider(),
            row('Total each month', m(plan.monthlyCents), style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 12),
            if (plan.coolingOff) ...[
              Text('When should classes start?', style: text.titleMedium),
              RadioGroup<bool>(
                groupValue: _express,
                onChanged: (v) => v == null ? null : _choose(v),
                child: const Column(children: [
                  RadioListTile<bool>(
                    contentPadding: EdgeInsets.zero,
                    value: true,
                    title: Text('Start classes now'),
                    subtitle: Text('I understand that if I cancel within 14 days I pay for the classes taken.'),
                  ),
                  RadioListTile<bool>(
                    contentPadding: EdgeInsets.zero,
                    value: false,
                    title: Text('Start after 14 days'),
                    subtitle: Text('Classes start once the 14 days to change your mind have passed.'),
                  ),
                ]),
              ),
              const SizedBox(height: 4),
            ],
            Text('First payment', style: text.titleMedium),
            row('Today, for ${_short.format(f.from)} to ${_short.format(f.to)} (${f.days} of ${plural(f.daysInMonth, 'day')})',
                m(plan.firstCents), style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 4),
            Text('Then ${m(plan.monthlyCents)} on the 1st of each month, from ${_day.format(f.renewsOn)}. '
                'We remind you 7 days before each payment.'),
            const SizedBox(height: 12),
            Text('Cancelling', style: text.titleMedium),
            const Text('Cancel any time in the app: Account, Billing, Cancel subscription. '
                'Classes run to the end of the paid month and no more payments are taken.'),
            if (plan.coolingOff) ...[
              const SizedBox(height: 12),
              Text('14 days to change your mind', style: text.titleMedium),
              const Text('You can cancel within 14 days of paying. If classes have not started you get all your money back; '
                  'if they have, you get back what you paid less the classes taken '
                  '(the monthly price divided by the classes in that month, for each class taken).'),
            ],
            if (plan.holdUntil case final hold?) ...[
              const SizedBox(height: 12),
              Text('We hold your Teacher, QC and class time until ${dateTime(hold.toLocal())}.'),
            ],
            const SizedBox(height: 16),
            FilledButton(
              onPressed: canPay ? () => _pay(plan) : null,
              child: _busy
                  ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                  : Text('Agree and pay ${m(plan.firstCents)}'),
            ),
            if (plan.coolingOff && _express == null)
              const Padding(padding: EdgeInsets.only(top: 6), child: Text('Choose when classes start first.')),
            const SizedBox(height: 8),
            const Text('Payments are handled by Stripe. We never see your card details.'),
          ]);
        },
      ),
    );
  }
}

// ---------------------------------------------------------------- B-016 / B-021: cancel
class CancelSubscriptionScreen extends ConsumerStatefulWidget {
  const CancelSubscriptionScreen({super.key, required this.overview});
  final BillingOverview overview;

  static Future<void> open(BuildContext context, BillingOverview overview) => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => CancelSubscriptionScreen(overview: overview)));

  @override
  ConsumerState<CancelSubscriptionScreen> createState() => _CancelSubscriptionScreenState();
}

class _CancelSubscriptionScreenState extends ConsumerState<CancelSubscriptionScreen> {
  String? _reason;
  bool _busy = false;
  late final Future<RefundQuote> _refund = ref.read(billingRepositoryProvider).refundQuote();

  String get _end => widget.overview.periodEnd == null ? 'the end of the paid month' : _day.format(widget.overview.periodEnd!.toLocal());

  Future<void> _run(Future<String> Function() action) async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      final done = await action();
      _refreshBilling(ref);
      navigator.pop();
      showMessage(messenger, done);
    } catch (e) {
      showMessage(messenger, billingError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cancel() => _run(() async {
        await ref.read(billingRepositoryProvider).cancelSubscription(reason: _reason);
        final demo = ref.read(sessionProvider)?.demo ?? true;
        return demo ? 'Cancelled. Classes continue until $_end.' : 'Cancellation sent. Billing shows the end date once Stripe confirms.';
      });

  Future<void> _cancelWithRefund(RefundQuote q) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Cancel now with a refund?'),
        content: Text('Classes stop when the refund is made. You get ${money(q.refundCents, q.currency)} back.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Back')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Cancel with refund')),
        ],
      ),
    );
    if (ok != true) return;
    await _run(() async {
      final r = await ref.read(billingRepositoryProvider).cancelWithRefund();
      if (_reason != null) {
        // The reason is for the Coordinator only; the refund request stands without it.
        try {
          await ref.read(billingRepositoryProvider).cancelSubscription(reason: _reason);
        } catch (_) {}
      }
      return 'Refund of ${money(r.refundCents, r.currency)} asked for. The office makes it within 2 working days; classes stop then.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Cancel subscription')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Text('Classes continue until $_end. No more charges.', style: text.titleMedium),
        const SizedBox(height: 8),
        const Text('You can change your mind until then with Keep my subscription.'),
        const SizedBox(height: 16),
        Text('Why are you leaving? (optional)', style: text.titleSmall),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 4, children: [
          for (final e in cancelReasons.entries)
            ChoiceChip(
              label: Text(e.value),
              selected: _reason == e.key,
              onSelected: (on) => setState(() => _reason = on ? e.key : null),
            ),
        ]),
        const SizedBox(height: 20),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error),
          onPressed: _busy ? null : _cancel,
          child: const Text('Cancel at the end of the month'),
        ),
        const SizedBox(height: 16),
        FutureBuilder<RefundQuote>(
          future: _refund,
          builder: (context, snap) {
            final q = snap.data;
            if (q == null || !q.eligible) return const SizedBox.shrink();
            return Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(q.askedAgain ? 'Your refund could not be paid' : 'Within 14 days of paying', style: text.titleMedium),
                  const SizedBox(height: 6),
                  if (q.askedAgain)
                    Text('You asked in time, but your card could not take the refund. Ask again and we will send '
                        '${money(q.refundCents, q.currency)}, the amount we confirmed then.')
                  else
                  Text('You paid ${money(q.paidCents, q.currency)}. ${plural(q.classesTaken, 'class', 'classes')} taken cost '
                      '${money(q.chargeCents, q.currency)} (${plural(q.classesInMonth, 'class')} in the month). '
                      'Cancel now and get ${money(q.refundCents, q.currency)} back'
                      '${q.deadline == null ? '' : ' (until ${_short.format(q.deadline!.toLocal())})'}.'),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: _busy ? null : () => _cancelWithRefund(q),
                    child: Text('Cancel now with a ${money(q.refundCents, q.currency)} refund'),
                  ),
                ]),
              ),
            );
          },
        ),
      ]),
    );
  }
}

// ---------------------------------------------------------------- B-018: notices
class NoticesCard extends ConsumerWidget {
  const NoticesCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notices = ref.watch(billingNoticesProvider).value ?? const <BillingNotice>[];
    if (notices.isEmpty) return const SizedBox.shrink();
    return Card(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const ListTile(
          leading: Icon(Icons.mark_email_unread_outlined),
          title: Text('Notices'),
          subtitle: Text('Renewals, price changes and cancellations. Keep a copy as a PDF.'),
        ),
        for (final n in notices.take(5)) _NoticeTile(n),
        if (notices.length > 5)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(onPressed: () => AllNoticesScreen.open(context), child: const Text('See all notices')),
          ),
      ]),
    );
  }
}

class _NoticeTile extends StatelessWidget {
  const _NoticeTile(this.n);
  final BillingNotice n;

  @override
  Widget build(BuildContext context) => ListTile(
        dense: true,
        title: Text(noticeText(n.title)),
        subtitle: Text(dayYearFormat.format(n.createdAt.toLocal())),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => showNotice(context, n),
      );
}

/// QA-R3-11: every notice the family was given, newest first, a page at a
/// time; each one can be opened and saved as a PDF.
class AllNoticesScreen extends ConsumerStatefulWidget {
  const AllNoticesScreen({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AllNoticesScreen()));

  @override
  ConsumerState<AllNoticesScreen> createState() => _AllNoticesScreenState();
}

class _AllNoticesScreenState extends ConsumerState<AllNoticesScreen> {
  final _items = <BillingNotice>[];
  var _more = true;
  var _loading = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (_loading || !_more) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await ref.read(billingRepositoryProvider).notices(offset: _items.length);
      if (!mounted) return;
      setState(() {
        _items.addAll(page);
        _more = page.length == noticePageSize;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('All notices')),
        body: ListView(padding: const EdgeInsets.symmetric(vertical: 8), children: [
          for (final n in _items) _NoticeTile(n),
          if (_error != null)
            ListTile(title: Text(billingError(_error!)), trailing: TextButton(onPressed: _load, child: const Text('Retry'))),
          if (_loading) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
          if (!_loading && _error == null && _more)
            Center(child: TextButton(onPressed: _load, child: const Text('Show older notices'))),
          if (!_loading && _items.isEmpty && _error == null) const ListTile(title: Text('No notices yet')),
        ]),
      );
}

Future<void> showNotice(BuildContext context, BillingNotice n) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(noticeText(n.title), style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(dateTimeYear(n.createdAt.toLocal()), style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 12),
            Text(noticeText(n.body)),
            const SizedBox(height: 16),
            FilledButton.icon(
              icon: const Icon(Icons.picture_as_pdf_outlined),
              label: const Text('Save as PDF'),
              onPressed: () => sharePdf(context, () => noticePdf(n), noticeFileName(n)),
            ),
          ]),
        ),
      ),
    );
