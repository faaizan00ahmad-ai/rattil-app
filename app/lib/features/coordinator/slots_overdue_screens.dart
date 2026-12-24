import 'package:rattil/core/clock.dart';
import '../../core/formats.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/admin_repository.dart';
import '../../core/theme.dart';
import '../../shared/async_view.dart';
import '../../shared/text_dialog.dart';

/// Free slots over every shift, from the dashboard numbers (B-178).
int freeSlotsTotal(Map<String, dynamic>? d) =>
    ((d?['free_capacity'] as List?) ?? const []).cast<Map>().fold<int>(0, (t, c) => t + (c['free_slots'] as num).toInt());

/// B-175: one capacity unit for Allotment and Free slots: "3 of 4 slots free".
String slotsFreeText(num free, num total) => '$free of $total ${total == 1 ? 'slot' : 'slots'} free';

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
                  // B-175: the same unit as Allotment.
                  trailing: Text(slotsFreeText(c['free_slots'] as num, c['total_slots'] as num),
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

/// "£144.00 · 2 days overdue" (B-178).
String overdueLine(OverdueFamily f, DateTime now) {
  final days = f.daysOverdue(now);
  return [
    if (f.amountCents != null && f.currency != null) money(f.amountCents!, f.currency!),
    if (days != null) days == 0 ? 'failed today' : '${plural(days, 'day')} overdue',
  ].join(' · ');
}

/// Families whose payment failed: classes pause when the grace days end.
class OverdueScreen extends ConsumerWidget {
  const OverdueScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => AsyncView(
        value: ref.watch(overdueProvider),
        onRetry: () => ref.invalidate(overdueProvider),
        builder: (items) {
          final now = clock.now();
          return RefreshIndicator(
            onRefresh: () => ref.refresh(overdueProvider.future),
            child: items.isEmpty
                ? ListView(children: const [ListTile(title: Text('No overdue payments'))])
                : GutterList(children: [
                    // B-178: no vendor name; one line.
                    Text('The card payment failed. We try again automatically.', style: Theme.of(context).textTheme.bodySmall),
                    const SizedBox(height: 8),
                    for (final f in items)
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Row(children: [
                              Expanded(child: Text(f.parentName, style: Theme.of(context).textTheme.titleMedium)),
                              StatusPill(
                                f.graceUntil == null || f.graceUntil!.isBefore(now) ? 'Paused' : 'Pauses ${shortDate(f.graceUntil!)}',
                                tone: PillTone.bad,
                              ),
                            ]),
                            Text(f.learners),
                            if (overdueLine(f, now).isNotEmpty)
                              Text(overdueLine(f, now), key: ValueKey('overdue-line-${f.familyId}'),
                                  style: Theme.of(context).textTheme.bodySmall),
                            if (f.familyId != null)
                              Align(
                                alignment: Alignment.centerRight,
                                child: TextButton.icon(
                                  onPressed: () => _message(context, ref, f),
                                  icon: const Icon(Icons.chat_bubble_outline, size: 18),
                                  label: const Text('Message'),
                                ),
                              ),
                          ]),
                        ),
                      ),
                  ]),
          );
        },
      );

  Future<void> _message(BuildContext context, WidgetRef ref, OverdueFamily f) async {
    final messenger = ScaffoldMessenger.of(context);
    final r = await showTextDialog<bool>(
      context,
      title: 'Message ${f.parentName}',
      message: 'They see it in Account, Notices, and get a notification.',
      label: 'Message',
      initial: 'Assalamu alaikum. Your last payment did not go through. Please update your card in Account '
          '${f.graceUntil == null ? 'so classes can continue' : 'before ${shortDate(f.graceUntil!)} so classes continue'}.',
      actions: const [('Send', true)],
    );
    if (r == null) return;
    try {
      await ref.read(adminRepositoryProvider).messageOverdueFamily(f.familyId!, r.$2);
      showMessage(messenger, 'Message sent to ${f.parentName}.');
    } catch (e) {
      showMessage(messenger, 'Could not send: ${friendlyError(e)}');
    }
  }
}
