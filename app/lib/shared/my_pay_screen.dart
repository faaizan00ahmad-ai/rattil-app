import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/admin_repository.dart';
import 'async_view.dart';
import '../core/formats.dart';
import 'info_button.dart';
import 'payslip_screen.dart';

/// Teacher or QC: this month so far, then approved and draft pay by month.
class MyPayScreen extends ConsumerWidget {
  const MyPayScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => AsyncView(
        value: ref.watch(myPayProvider),
        onRetry: () => ref.invalidate(myPayProvider),
        builder: (data) {
          final (lines, now) = data;
          return RefreshIndicator(
            onRefresh: () => ref.refresh(myPayProvider.future),
            child: ListView(padding: const EdgeInsets.all(12), children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Text('This month so far', style: Theme.of(context).textTheme.titleMedium)),
                      const InfoButton(
                        title: 'How pay works',
                        text: 'An absence of yours that is not made up can reduce monthly pay, by the rule the admin set for you. '
                            'A learner who does not show up never reduces your pay.',
                      ),
                    ]),
                    const SizedBox(height: 8),
                    Wrap(spacing: 24, runSpacing: 8, children: [
                      _Stat('Classes taken', '${now['classes_taken']}'),
                      _Stat('Absences', '${now['absences']}'),
                      _Stat('Makeups', '${now['makeups']}'),
                    ]),
                  ]),
                ),
              ),
              const SizedBox(height: 8),
              if (lines.isEmpty) const ListTile(title: Text('No payslips yet')),
              for (final l in lines)
                Card(
                  child: ListTile(
                    title: Text(monthYear(l.month)),
                    subtitle: Text([
                      '${plural(l.classesTaken, 'class', 'classes')} · ${plural(l.absences, 'absence')} · ${plural(l.makeups, 'makeup')}',
                      if (l.deductionCents > 0) 'Missed classes −${money(l.deductionCents, payCurrency)}',
                      if (l.adjustmentCents != 0)
                        '${l.adjustmentCents > 0 ? 'Bonus +' : 'Deduction −'}${money(l.adjustmentCents.abs(), payCurrency)}',
                    ].join('\n')),
                    isThreeLine: l.deductionCents > 0 || l.adjustmentCents != 0,
                    trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                      Text(money(l.amountCents, payCurrency), style: Theme.of(context).textTheme.titleMedium),
                      Text(l.status == 'approved' ? 'Approved' : 'Draft'),
                    ]),
                    // B-168: the month opens its payslip.
                    onTap: () => PayslipScreen.open(context, l),
                  ),
                ),
            ]),
          );
        },
      );
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(value, style: Theme.of(context).textTheme.headlineSmall),
        Text(label, style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 12)),
      ]);
}
