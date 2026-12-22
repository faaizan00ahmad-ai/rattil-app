import 'package:rattil/core/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/admin_repository.dart';
import '../../shared/async_view.dart';

/// Team load and free slots per shift, to plan hiring and allotment.
class SlotsScreen extends ConsumerWidget {
  const SlotsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dash = ref.watch(dashboardProvider);
    return AsyncView(
      value: ref.watch(teamsProvider),
      onRetry: () {
        ref.invalidate(teamsProvider);
        ref.invalidate(dashboardProvider);
      },
      builder: (teams) => RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(dashboardProvider);
          ref.invalidate(teamsProvider);
          await ref.read(teamsProvider.future);
        },
        child: ListView(padding: const EdgeInsets.all(12), children: [
          Text('Free slots', style: Theme.of(context).textTheme.titleMedium),
          ...dash.maybeWhen(
            data: (d) => [
              for (final c in ((d['free_capacity'] as List?) ?? const []).cast<Map>())
                ListTile(
                  dense: true,
                  title: Text('${c['shift']}'),
                  subtitle: Text(c['teacher_gender'] == 'female' ? 'Female teachers' : 'Male teachers'),
                  trailing: Text('${c['free_slots']} of ${c['total_slots']} free',
                      style: TextStyle(color: (c['free_slots'] as num) == 0 ? Theme.of(context).colorScheme.error : null)),
                ),
            ],
            orElse: () => [const LinearProgressIndicator()],
          ),
          const SizedBox(height: 12),
          Text('Teams', style: Theme.of(context).textTheme.titleMedium),
          for (final t in teams)
            Card(
              child: ListTile(
                title: Text(t.name),
                subtitle: Text('${t.teacherName} · ${t.qcName} · ${t.teacherGender == 'female' ? 'female' : 'male'} teacher'),
                trailing: Text(plural(t.learners, 'learner')),
              ),
            ),
        ]),
      ),
    );
  }
}

/// Families whose payment failed: classes pause when the grace days end.
class OverdueScreen extends ConsumerWidget {
  const OverdueScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => AsyncView(
        value: ref.watch(overdueProvider),
        onRetry: () => ref.invalidate(overdueProvider),
        builder: (items) => RefreshIndicator(
          onRefresh: () => ref.refresh(overdueProvider.future),
          child: items.isEmpty
              ? ListView(children: const [ListTile(title: Text('No overdue payments'))])
              : ListView(padding: const EdgeInsets.all(12), children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: Text('Stripe retries the card. Message the parent in the app; classes pause after the grace date.'),
                  ),
                  for (final f in items)
                    Card(
                      child: ListTile(
                        leading: const Icon(Icons.warning_amber_outlined),
                        title: Text(f.parentName),
                        subtitle: Text(f.learners),
                        trailing: Text(f.graceUntil == null
                            ? 'Paused'
                            : f.graceUntil!.isBefore(clock.now())
                                ? 'Paused'
                                : 'Pauses ${DateFormat('d MMM').format(f.graceUntil!.toLocal())}'),
                      ),
                    ),
                ]),
        ),
      );
}
