import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/billing_repository.dart';
import '../../shared/async_view.dart';
import '../../shared/text_dialog.dart';
import '../parent/billing_screens.dart' show billingError;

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
            const Padding(
              padding: EdgeInsets.fromLTRB(4, 0, 4, 8),
              child: Text('Refund = paid less the classes taken (monthly price ÷ classes in that month, per class). '
                  'The amount is worked out again when you issue it.'),
            ),
            if (items.isEmpty) const ListTile(title: Text('No refunds yet')),
            for (final r in items)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Text(r.family, style: Theme.of(context).textTheme.titleMedium)),
                      Text(_status[r.status] ?? r.status),
                    ]),
                    const SizedBox(height: 4),
                    Text('Paid ${money(r.paidCents, r.currency)} · ${r.classesTaken} classes taken '
                        '${money(r.chargeCents, r.currency)} · refund ${money(r.amountCents, r.currency)}'),
                    Text('Asked ${DateFormat('d MMM yyyy, h:mm a').format(r.requestedAt.toLocal())}',
                        style: Theme.of(context).textTheme.bodySmall),
                    if (r.toIssue)
                      Align(
                        alignment: Alignment.centerRight,
                        child: FilledButton(onPressed: () => _issue(context, ref, r), child: const Text('Issue refund')),
                      ),
                  ]),
                ),
              ),
          ]),
        ),
      );

  Future<void> _issue(BuildContext context, WidgetRef ref, RefundItem r) async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Refund ${money(r.amountCents, r.currency)}?'),
        content: Text('${r.family}\'s card is refunded and their subscription ends now.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Back')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Issue refund')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(billingRepositoryProvider).issueRefund(r.id);
      ref.invalidate(refundsProvider);
      showMessage(messenger, 'Refund sent to Stripe.');
    } catch (e) {
      showMessage(messenger, billingError(e));
    }
  }
}
