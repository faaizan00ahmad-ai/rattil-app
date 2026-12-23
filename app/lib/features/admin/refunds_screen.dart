import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/billing_repository.dart';
import '../../shared/async_view.dart';
import '../../shared/text_dialog.dart';
import '../parent/billing_screens.dart' show billingError;
import '../../shared/info_button.dart';

/// B-021: cooling-off refunds. A GB or IE family who cancels within 14 days
/// of paying gets back what they paid less the classes taken. The Admin
/// issues it here; Stripe refunds the card and the subscription ends.
class RefundsScreen extends ConsumerWidget {
  const RefundsScreen({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const RefundsScreen()));

  static const _status = {
    'requested': 'To issue',
    'pending': 'Sent to Stripe',
    'succeeded': 'Refunded',
    'failed': 'Failed',
    'cancelled': 'Cancelled',
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
        appBar: AppBar(title: const Text('Refunds')),
        body: AsyncView(
          value: ref.watch(refundsProvider),
          onRetry: () => ref.invalidate(refundsProvider),
          builder: (items) => ListView(padding: const EdgeInsets.all(12), children: [
            Row(children: [
              Expanded(child: Text('Cancellations in the first 14 days', style: Theme.of(context).textTheme.bodySmall)),
              const InfoButton(
                title: 'How refunds are worked out',
                text: 'Refund = paid in the 14 days less the classes held (monthly price paid ÷ classes in that month, '
                    'per class; missed classes are not charged). The amount is fixed when the family confirms.',
              ),
            ]),
            if (items.isEmpty) const ListTile(title: Text('No refunds yet')),
            for (final r in items)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Text(r.family, style: Theme.of(context).textTheme.titleMedium)),
                      Text(r.needsRetry ? 'Not finished' : _status[r.status] ?? r.status),
                    ]),
                    const SizedBox(height: 4),
                    Text('Paid ${money(r.paidCents, r.currency)} · ${r.classesTaken} classes taken '
                        '${money(r.chargeCents, r.currency)} · refund ${money(r.amountCents, r.currency)}'),
                    Text('Asked ${DateFormat('d MMM yyyy, h:mm a').format(r.requestedAt.toLocal())}',
                        style: Theme.of(context).textTheme.bodySmall),
                    if (r.needsRetry)
                      Text(
                          r.refundSent
                              ? 'The refund was sent; ending the subscription did not finish.'
                              : 'Stripe did not confirm the refund was sent.',
                          style: Theme.of(context).textTheme.bodySmall),
                    if (r.toIssue || r.needsRetry)
                      Align(
                        alignment: Alignment.centerRight,
                        child: FilledButton(
                            onPressed: () => _issue(context, ref, r),
                            child: Text(r.toIssue ? 'Issue refund' : 'Try again')),
                      ),
                  ]),
                ),
              ),
          ]),
        ),
      );

  Future<void> _issue(BuildContext context, WidgetRef ref, RefundItem r) async {
    final messenger = ScaffoldMessenger.of(context);
    // Try again sends only what is left: Stripe never refunds twice.
    final ok = r.needsRetry ||
        (await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Refund ${money(r.amountCents, r.currency)}?'),
        content: Text('${r.family}\'s card is refunded and their subscription ends now.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Back')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Issue refund')),
        ],
      ),
    )) == true;
    if (!ok) return;
    try {
      await ref.read(billingRepositoryProvider).issueRefund(r.id);
      ref.invalidate(refundsProvider);
      showMessage(messenger, 'Refund sent to Stripe.');
    } catch (e) {
      // A step may have finished: the list shows what is left.
      ref.invalidate(refundsProvider);
      showMessage(messenger, billingError(e));
    }
  }
}
