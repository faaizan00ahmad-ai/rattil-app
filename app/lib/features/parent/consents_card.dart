import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../data/account_repository.dart';
import '../../data/billing_repository.dart';
import '../../data/consents_repository.dart';
import '../../shared/text_dialog.dart';
import '../../shared/async_view.dart';

/// The consents the parent gave at sign-up, with the policy version and the
/// date, and a way to withdraw each one (B-010).
class ConsentsCard extends ConsumerWidget {
  const ConsentsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final consents = ref.watch(myConsentsProvider);
    final text = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.verified_user_outlined),
            const SizedBox(width: 8),
            Text('Consents', style: text.titleMedium),
          ]),
          const SizedBox(height: 4),
          ...consents.when(
            loading: () => [const LinearProgressIndicator()],
            error: (e, _) => [Text('Could not load consents. ${friendlyError(e)}')],
            data: (items) => [
              if (items.isEmpty) const Text('No consents recorded yet.'),
              for (final c in items)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text('${c.learner} · ${ConsentKind.label(c.kind)}'),
                  subtitle: Text(consentLine(c)),
                  trailing: c.live && ConsentKind.canWithdraw(c.kind)
                      ? TextButton(onPressed: () => _withdraw(context, ref, c), child: const Text('Withdraw'))
                      : null,
                ),
            ],
          ),
        ]),
      ),
    );
  }

  Future<void> _withdraw(BuildContext context, WidgetRef ref, Consent c) async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Withdraw consent?'),
        content: Text(c.kind == ConsentKind.recording
            ? '${c.learner}\'s classes will not be recorded and the recording add-on is turned off.'
            : 'We need these details to teach ${c.learner}. The academy will contact you about stopping classes.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Withdraw')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(consentsRepositoryProvider).withdraw(c.id);
      ref.invalidate(myConsentsProvider);
      ref.invalidate(billingOverviewProvider);
      ref.invalidate(myLearnersProvider);
      showMessage(messenger, 'Consent withdrawn.');
    } on PostgrestException catch (e) {
      showMessage(messenger, e.message);
    } on StateError catch (e) {
      showMessage(messenger, e.message);
    }
  }
}

/// "Given 12 Dec 2026 · policy 2026-12-01" (and when it was withdrawn).
String consentLine(Consent c) {
  final date = DateFormat('d MMM y');
  return [
    'Given ${date.format(c.givenAt.toLocal())}',
    'policy ${c.policyVersion}',
    // A payment agreement is never withdrawn: a later one replaces it, and
    // both are kept (QA-R3-08).
    if (c.withdrawnAt case final w?)
      '${c.kind == ConsentKind.contractSummary ? 'replaced' : 'withdrawn'} ${date.format(w.toLocal())}',
  ].join(' · ');
}
