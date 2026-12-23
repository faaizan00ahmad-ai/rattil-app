import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';

import '../../data/consents_repository.dart';
import '../../shared/async_view.dart';
import '../parent/consents_card.dart';

/// Consents whose learner or family matches [query] (any case), and with
/// [withdrawnOnly] only withdrawn ones (B-185).
List<Consent> filterConsents(List<Consent> items, String query, {bool withdrawnOnly = false}) {
  final q = query.trim().toLowerCase();
  return [
    for (final c in items)
      if ((!withdrawnOnly || !c.live) && (q.isEmpty || c.learner.toLowerCase().contains(q) || c.family.toLowerCase().contains(q))) c,
  ];
}

/// B-010: every learner's consents for the office, with the date and the
/// policy version, and whether they were withdrawn. B-185: search and a
/// "Withdrawn" filter.
class ConsentsAdminScreen extends ConsumerStatefulWidget {
  const ConsentsAdminScreen({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ConsentsAdminScreen()));

  @override
  ConsumerState<ConsentsAdminScreen> createState() => _ConsentsAdminScreenState();
}

class _ConsentsAdminScreenState extends ConsumerState<ConsentsAdminScreen> {
  final _search = TextEditingController();
  var _withdrawnOnly = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Consent records')),
        body: AsyncView(
          value: ref.watch(allConsentsProvider),
          onRetry: () => ref.invalidate(allConsentsProvider),
          builder: (items) {
            if (items.isEmpty) return const Center(child: Text('No consents recorded yet.'));
            final shown = filterConsents(items, _search.text, withdrawnOnly: _withdrawnOnly);
            final byLearner = <String, List<Consent>>{};
            for (final c in shown) {
              byLearner.putIfAbsent(c.learner, () => []).add(c);
            }
            return GutterList(children: [
              TextField(
                key: const Key('consents-search'),
                controller: _search,
                decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search learner or family', isDense: true),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 8),
              Wrap(spacing: 6, children: [
                ChoiceChip(label: const Text('All'), selected: !_withdrawnOnly, onSelected: (_) => setState(() => _withdrawnOnly = false)),
                ChoiceChip(
                  key: const Key('consents-withdrawn'),
                  label: Text('Withdrawn (${items.where((c) => !c.live).length})'),
                  selected: _withdrawnOnly,
                  onSelected: (_) => setState(() => _withdrawnOnly = true),
                ),
              ]),
              const SizedBox(height: 8),
              if (byLearner.isEmpty)
                const Padding(padding: EdgeInsets.all(24), child: Text('No consents match.', textAlign: TextAlign.center)),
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
                              color: c.live ? RattilColors.good : RattilColors.bad),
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
