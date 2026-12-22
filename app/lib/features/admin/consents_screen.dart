import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';

import '../../data/consents_repository.dart';
import '../../shared/async_view.dart';
import '../parent/consents_card.dart';

/// B-010: every learner's consents for the office, with the date and the
/// policy version, and whether they were withdrawn.
class ConsentsAdminScreen extends ConsumerWidget {
  const ConsentsAdminScreen({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ConsentsAdminScreen()));

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
        appBar: AppBar(title: const Text('Consent records')),
        body: AsyncView(
          value: ref.watch(allConsentsProvider),
          onRetry: () => ref.invalidate(allConsentsProvider),
          builder: (items) {
            if (items.isEmpty) return const Center(child: Text('No consents recorded yet.'));
            final byLearner = <String, List<Consent>>{};
            for (final c in items) {
              byLearner.putIfAbsent(c.learner, () => []).add(c);
            }
            return ListView(padding: const EdgeInsets.all(12), children: [
              for (final e in byLearner.entries)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      ListTile(
                        title: Text(e.key, style: Theme.of(context).textTheme.titleMedium),
                        subtitle: e.value.first.family.isEmpty ? null : Text(e.value.first.family),
                      ),
                      for (final c in e.value)
                        ListTile(
                          dense: true,
                          leading: Icon(c.live ? Icons.check_circle_outline : Icons.remove_circle_outline,
                              color: c.live ? RattilColors.good : Theme.of(context).colorScheme.error),
                          title: Text(ConsentKind.label(c.kind)),
                          subtitle: Text('${consentLine(c)}${c.appVersion == null ? '' : ' · app ${c.appVersion}'}'),
                        ),
                    ]),
                  ),
                ),
            ]);
          },
        ),
      );
}
