import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/domain.dart';
import '../../core/session.dart';
import '../../data/account_repository.dart';
import '../../data/classes_repository.dart';
import '../../shared/text_dialog.dart';

String _errorText(Object e) => switch (e) {
      PostgrestException(:final message) => message,
      StateError(:final message) => message,
      _ => 'Something went wrong. Please try again.',
    };

/// Parent's learners with class time, and the actions from the spec:
/// change time (twice a month), cancel a class, raise a complaint.
class AccountScreen extends ConsumerWidget {
  const AccountScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final learners = ref.watch(myLearnersProvider);
    final user = ref.watch(sessionProvider);
    final text = Theme.of(context).textTheme;
    return RefreshIndicator(
      onRefresh: () => ref.refresh(myLearnersProvider.future),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(user?.name ?? '', style: text.titleLarge),
          const SizedBox(height: 12),
          ...learners.when(
            loading: () => [const Center(child: CircularProgressIndicator())],
            error: (e, _) => [Text('Could not load learners: $e')],
            data: (items) => [
              for (final l in items) _LearnerCard(learner: l),
              if (items.isEmpty) const Text('No learners yet.'),
            ],
          ),
        ],
      ),
    );
  }
}

class _LearnerCard extends ConsumerWidget {
  const _LearnerCard({required this.learner});
  final MyLearner learner;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = learner;
    final time = l.nextSlotStart == null ? null : DateFormat.jm().format(l.nextSlotStart!.toLocal());
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(l.fullName, style: Theme.of(context).textTheme.titleMedium),
          Text(courseLabel(l.course)),
          const SizedBox(height: 4),
          Text(l.isActive
              ? 'Weekdays at ${time ?? '—'}'
              : 'Waiting for a coordinator to confirm the team${time == null ? '' : ' (asked for $time)'}'),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            if (l.isActive)
              OutlinedButton(
                onPressed: l.timeChangesLeft == 0 ? null : () => _changeTime(context, ref),
                child: Text('Change time (${l.timeChangesLeft} left)'),
              ),
            if (l.isActive) OutlinedButton(onPressed: () => _cancelClass(context, ref), child: const Text('Cancel a class')),
            OutlinedButton(onPressed: () => _complain(context, ref), child: const Text('Raise a complaint')),
          ]),
        ]),
      ),
    );
  }

  Future<void> _changeTime(BuildContext context, WidgetRef ref) async {
    final repo = ref.read(accountRepositoryProvider);
    final messenger = ScaffoldMessenger.of(context);
    final slots = await repo.availableSlots(learner.enrollmentId);
    if (!context.mounted) return;
    final chosen = await showModalBottomSheet<SlotChoice>(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(16), children: [
          Text('New time for ${learner.fullName}', style: Theme.of(context).textTheme.titleMedium),
          const Text('Applies to all remaining classes this month and next month.'),
          const SizedBox(height: 8),
          if (slots.isEmpty) const Padding(padding: EdgeInsets.all(12), child: Text('No other times are free right now.')),
          for (final s in slots)
            ListTile(
              title: Text('Weekdays at ${DateFormat.jm().format(s.nextStart.toLocal())}'),
              subtitle: Text(s.sameTeam ? 'Same teacher and QC' : 'A different teacher and QC'),
              onTap: () => Navigator.of(context).pop(s),
            ),
        ]),
      ),
    );
    if (chosen == null) return;
    try {
      await repo.changeTime(learner.enrollmentId, chosen.slotId);
      ref.invalidate(myLearnersProvider);
      ref.invalidate(upcomingClassesProvider);
      ref.invalidate(todayClassesProvider);
      showMessage(messenger, '${learner.fullName}\'s class time is changed. The teacher and QC are told.');
    } catch (e) {
      showMessage(messenger, _errorText(e));
    }
  }

  Future<void> _cancelClass(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final upcoming = (await ref.read(upcomingClassesProvider.future))
        .where((c) => c.studentId == learner.studentId && c.startsAt.isAfter(DateTime.now()))
        .take(10)
        .toList();
    if (!context.mounted) return;
    final format = DateFormat('EEE d MMM, h:mm a');
    final chosen = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(16), children: [
          Text('Cancel a class for ${learner.fullName}', style: Theme.of(context).textTheme.titleMedium),
          const Text('12 or more hours\' notice gives a makeup class (up to 2 a month). Later cancellations count as taken.'),
          const SizedBox(height: 8),
          if (upcoming.isEmpty) const Padding(padding: EdgeInsets.all(12), child: Text('No upcoming classes.')),
          for (final c in upcoming)
            ListTile(title: Text(format.format(c.startsAt.toLocal())), onTap: () => Navigator.of(context).pop(c.id)),
        ]),
      ),
    );
    if (chosen == null) return;
    try {
      final result = await ref.read(accountRepositoryProvider).cancelClass(chosen, '');
      ref.invalidate(upcomingClassesProvider);
      ref.invalidate(todayClassesProvider);
      showMessage(
          messenger,
          result == 'makeup_credit'
              ? 'Class cancelled. A coordinator will book a makeup class.'
              : 'Class cancelled. With less than 12 hours\' notice it counts as taken.');
    } catch (e) {
      showMessage(messenger, _errorText(e));
    }
  }

  Future<void> _complain(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final result = await showTextDialog<bool>(
      context,
      title: 'Complaint about ${learner.fullName}\'s classes',
      hint: 'What went wrong?',
      actions: const [('Send', true)],
    );
    final details = result?.$2;
    if (details == null || details.isEmpty) return;
    try {
      await ref.read(accountRepositoryProvider).raiseComplaint(learner.studentId, details);
      showMessage(messenger, 'Complaint sent. The QC will reply here.');
    } catch (e) {
      showMessage(messenger, _errorText(e));
    }
  }
}
