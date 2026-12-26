import 'package:rattil/core/clock.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/domain.dart';
import '../../core/session.dart';
import '../../data/account_repository.dart';
import '../../data/billing_repository.dart';
import '../../data/classes_repository.dart';
import '../../data/modules_repository.dart';
import '../../shared/complaints_screen.dart';
import '../donations/donate_screen.dart';
import '../scholars/scholars_screen.dart';
import 'billing_screens.dart';
import 'consents_card.dart';
import '../../shared/text_dialog.dart';
import '../../shared/async_view.dart';
import '../../core/formats.dart';
import '../../core/theme.dart';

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
      onRefresh: () async {
        ref.invalidate(billingOverviewProvider);
        ref.invalidate(billingNoticesProvider);
        ref.invalidate(myLearnersProvider);
        ref.invalidate(makeupCreditsProvider);
        await ref.read(myLearnersProvider.future);
      },
      // B-102: cards line up with the headings on the 16 px gutter.
      child: GutterList(
        top: 16,
        children: [
          Text(user?.name ?? '', style: text.titleLarge),
          const SizedBox(height: 12),
          const _BillingCard(),
          const NoticesCard(),
          const SizedBox(height: 8),
          Text('Learners', style: text.titleMedium),
          const SizedBox(height: 4),
          ...learners.when(
            loading: () => [const Center(child: CircularProgressIndicator())],
            error: (e, _) => [Text('Could not load learners. ${friendlyError(e)}')],
            data: (items) => [
              for (final l in items) _LearnerCard(learner: l),
              if (items.isEmpty) const Text('No learners yet.'),
            ],
          ),
          if (ref.watch(moduleAccessProvider).on('parent_complaints')) const MyComplaintsCard(),
          const DonateCard(),
          const ScholarsCard(),
          const SizedBox(height: 16),
          const ConsentsCard(),
          const _PrivacyCard(),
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
    final username = ref.watch(learnerLoginsProvider).value?[l.studentId];
    final access = ref.watch(moduleAccessProvider);
    final time = l.nextSlotStart == null ? null : localTime(l.nextSlotStart!);
    final waitDays = ref.watch(billingOverviewProvider).value?.teamWaitDays ?? 7;
    // B-037: free makeups the academy owes this learner, not yet booked.
    final free = (ref.watch(makeupCreditsProvider).value ?? const <MakeupCredit>[])
        .where((k) => k.fromAcademy && (k.enrollmentId == null ? k.studentName == l.fullName : k.enrollmentId == l.enrollmentId))
        .length;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(l.fullName, style: Theme.of(context).textTheme.titleMedium),
          if (l.course.isNotEmpty) Text(courseLabel(l.course)),
          const SizedBox(height: 4),
          Text(switch (l) {
            _ when l.isActive => 'Weekdays at ${time ?? '—'}',
            _ when l.isHeld => 'Your team is ready${time == null ? '' : ' (weekdays at $time)'}. Pay to start by '
                '${dateTime(l.teamHeldUntil!.toLocal())}.',
            _ => 'Waiting for a team. We will tell you within $waitDays days${time == null ? '' : ' (asked for $time)'}.',
          }),
          if (free > 0)
            ListTile(
              key: ValueKey('free-makeups-${l.studentId}'),
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.event_available),
              title: Text('Free makeup classes to book: $free'),
              subtitle: const Text('A coordinator will book it within 7 days.'),
            ),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            if (l.isActive && access.on('parent_change_time'))
              OutlinedButton(
                onPressed: l.timeChangesLeft == 0 ? null : () => _changeTime(context, ref),
                child: Text('Change time (${l.timeChangesLeft} left)'),
              ),
            if (l.isActive && access.on('parent_cancel_class'))
              OutlinedButton(onPressed: () => _cancelClass(context, ref), child: const Text('Cancel a class')),
            if (access.on('parent_complaints'))
              OutlinedButton(onPressed: () => _complain(context, ref), child: const Text('Raise a complaint')),
          ]),
          const Divider(height: 24),
          Row(children: [
            const Icon(Icons.phone_android, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(username == null
                  ? 'No own login yet. ${l.fullName} can use this phone through Learner view.'
                  : 'Learner login: $username'),
            ),
          ]),
          if (access.on('parent_learner_logins'))
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(onPressed: () => _setPin(context, ref, username), child: Text(username == null ? 'Set up login' : 'Change PIN')),
            ),
        ]),
      ),
    );
  }

  Future<void> _setPin(BuildContext context, WidgetRef ref, String? username) async {
    final messenger = ScaffoldMessenger.of(context);
    final result = await showTextDialog<bool>(
      context,
      title: username == null ? 'Login for ${learner.fullName}' : 'New PIN for ${learner.fullName}',
      message: '${learner.fullName} signs in on their own phone or tablet with "I am a Learner", a username and this PIN. '
          'They see only their own classes, homework, lessons and reports, and can message their Teacher and QC '
          '(you see those messages too). Billing and requests stay with you.',
      label: 'PIN (6 to 12 digits)',
      actions: const [('Save', true)],
    );
    if (result == null) return;
    final pin = result.$2.trim();
    if (!RegExp(r'^[0-9]{6,12}$').hasMatch(pin)) {
      showMessage(messenger, 'The PIN must be 6 to 12 digits.');
      return;
    }
    try {
      final name = await ref.read(accountRepositoryProvider).setLearnerPin(learner.studentId, pin);
      ref.invalidate(learnerLoginsProvider);
      showMessage(messenger, username == null ? 'Login ready. Username: $name' : 'PIN changed for $name.');
    } catch (e) {
      showMessage(messenger, e is FunctionException ? '${(e.details as Map?)?['error'] ?? 'Could not save. Try again.'}' : _errorText(e));
    }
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
          Text('For the rest of this month and next. Times in your zone (${clock.now().timeZoneName}).'),
          const SizedBox(height: 8),
          if (slots.isEmpty) const Padding(padding: EdgeInsets.all(12), child: Text('No other times are free right now.')),
          for (final s in slots)
            ListTile(
              title: Text('Weekdays at ${localTime(s.nextStart)}'),
              subtitle: Text(s.sameTeam ? 'Same teacher and QC' : 'A different teacher and QC'),
              onTap: () => Navigator.of(context).pop(s),
            ),
        ]),
      ),
    );
    if (chosen == null || !context.mounted) return;
    // A change is limited each month, so a mis-tap must not use one up.
    final sure = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Change to weekdays at ${localTime(chosen.nextStart)}?'),
        content: Text('${learner.fullName}\'s classes move to this time'
            '${chosen.sameTeam ? '' : ' with a different teacher and QC'}. '
            'You have ${plural(learner.timeChangesLeft - 1, 'change')} left after this.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Keep the time')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Change time')),
        ],
      ),
    );
    if (sure != true) return;
    try {
      await repo.changeTime(learner.enrollmentId, chosen.slotId);
      ref.invalidate(myLearnersProvider);
      ref.invalidate(upcomingClassesProvider);
      ref.invalidate(todayClassesProvider);
      ref.invalidate(weekClassesProvider);
      showMessage(messenger, '${learner.fullName}\'s class time is changed. The teacher and QC are told.');
    } catch (e) {
      showMessage(messenger, _errorText(e));
    }
  }

  Future<void> _cancelClass(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final upcoming = (await ref.read(upcomingClassesProvider.future))
        .where((c) => c.studentId == learner.studentId && c.startsAt.isAfter(clock.now()))
        .take(10)
        .toList();
    if (!context.mounted) return;
    const format = Fmt(dateTime);
    final chosen = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(16), children: [
          Text('Cancel a class for ${learner.fullName}', style: Theme.of(context).textTheme.titleMedium),
          const Text('12+ hours\' notice gives a makeup class (up to 2 a month). Later counts as taken.'),
          const SizedBox(height: 8),
          if (upcoming.isEmpty) const Padding(padding: EdgeInsets.all(12), child: Text('No upcoming classes.')),
          for (final c in upcoming)
            ListTile(title: Text(format.format(c.startsAt.toLocal())), onTap: () => Navigator.of(context).pop(c.id)),
        ]),
      ),
    );
    if (chosen == null || !context.mounted) return;
    final cls = upcoming.firstWhere((c) => c.id == chosen);
    final makeup = cls.startsAt.difference(clock.now()) >= const Duration(hours: 12);
    final sure = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Cancel ${learner.fullName}\'s class on ${format.format(cls.startsAt.toLocal())}?'),
        content: Text(makeup
            ? 'With 12 or more hours\' notice a coordinator books a makeup class (up to 2 a month).'
            : 'This class is less than 12 hours away, so it counts as taken and there is no makeup.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Keep the class')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Cancel class')),
        ],
      ),
    );
    if (sure != true) return;
    try {
      final result = await ref.read(accountRepositoryProvider).cancelClass(chosen, '');
      ref.invalidate(upcomingClassesProvider);
      ref.invalidate(todayClassesProvider);
      ref.invalidate(weekClassesProvider);
      showMessage(
          messenger,
          result == 'makeup_credit'
              ? 'Class cancelled. A coordinator will book a makeup class.'
              : 'Class cancelled. With less than 12 hours\' notice it counts as taken.');
    } catch (e) {
      showMessage(messenger, _errorText(e));
    }
  }

  Future<void> _complain(BuildContext context, WidgetRef ref) =>
      raiseComplaint(context, ref, learner.studentId, learner.fullName);
}

class _BillingCard extends ConsumerWidget {
  const _BillingCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final billing = ref.watch(billingOverviewProvider);
    final learners = ref.watch(myLearnersProvider).value ?? const <MyLearner>[];
    return billing.when(
      loading: () => const Card(child: Padding(padding: EdgeInsets.all(16), child: LinearProgressIndicator())),
      error: (e, _) => Card(child: ListTile(title: const Text('Billing'), subtitle: Text('Could not load. ${friendlyError(e)}'))),
      data: (b) {
        if (b == null) return const SizedBox.shrink();
        final money = NumberFormat.simpleCurrency(name: b.currency);
        const date = shortDayFormat;
        final total = b.monthlyTotalCents == null ? '' : money.format(b.monthlyTotalCents! / 100);
        // B-013 / B-014: waiting learners are not charged; held ones pay to start.
        final waiting = [for (final l in learners) if (l.isWaiting) l];
        final heldIds = {for (final l in learners) if (l.isHeld) l.enrollmentId};
        final payToStart = b.lines.isNotEmpty && (b.needsPayment || heldIds.isNotEmpty);
        final (icon, line) = switch (b) {
          _ when b.isOverdue => (
              Icons.error_outline,
              'Payment failed. Update your card${b.graceUntil == null ? '' : ' by ${date.format(b.graceUntil!.toLocal())}'} to keep classes going.'
            ),
          _ when payToStart => (Icons.payment, 'Your team is ready. Pay to start.'),
          _ when b.needsPayment => (Icons.hourglass_empty, 'Nothing to pay yet. We will tell you when your team is ready.'),
          _ when b.status == 'paused' => (Icons.pause_circle_outline, 'Classes are paused.'),
          _ when b.isCancelling => (
              Icons.event_busy,
              'Ends on ${date.format(b.cancelAt!.toLocal())}. Classes continue until then. No more payments.'
            ),
          _ => (
              Icons.check_circle_outline,
              'Paid · $total a month${b.periodEnd == null ? '' : ' · next payment ${date.format(b.periodEnd!.toLocal())}'}'
            ),
        };
        final small = Theme.of(context).textTheme.bodySmall;
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(icon),
                const SizedBox(width: 8),
                Text('Billing', style: Theme.of(context).textTheme.titleMedium),
              ]),
              const SizedBox(height: 6),
              Text(line),
              if (b.lines.isNotEmpty || waiting.isNotEmpty) ...[
                const SizedBox(height: 8),
                for (final l in b.lines) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(children: [
                      Expanded(
                        child: Text(l.discountCents > 0
                            ? '${l.description} (sibling discount ${money.format(l.discountCents / 100)})'
                            : l.description),
                      ),
                      Text(money.format(l.totalCents / 100)),
                    ]),
                  ),
                  if (heldIds.contains(l.enrollmentId))
                    Padding(
                      padding: const EdgeInsets.only(left: 12, bottom: 2),
                      child: Text('Team held: starts after payment', style: small),
                    ),
                  if (l.recordingNotCharged)
                    Padding(
                      padding: const EdgeInsets.only(left: 12, bottom: 2),
                      child: Text('Recording: coming soon, not charged', style: small),
                    )
                  else if (l.recordingRequested)
                    Padding(
                      padding: const EdgeInsets.only(left: 12, bottom: 2),
                      child: Text('Includes recording ${money.format(l.recordingCents / 100)}', style: small),
                    ),
                ],
                for (final w in waiting)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(children: [
                      Expanded(child: Text('${w.fullName} · Starts when a team is confirmed, not charged yet')),
                      Text(money.format(0)),
                    ]),
                  ),
                const Divider(),
                Row(children: [
                  const Expanded(child: Text('Family total a month', style: TextStyle(fontWeight: FontWeight.w600))),
                  Text(total, style: const TextStyle(fontWeight: FontWeight.w600)),
                ]),
              ],
              const SizedBox(height: 12),
              Wrap(spacing: 8, runSpacing: 4, children: [
                if (payToStart)
                  FilledButton(onPressed: () => PaymentSummaryScreen.open(context), child: const Text('Pay to start')),
                if (b.isCancelling)
                  FilledButton(onPressed: () => _keep(context, ref), child: const Text('Keep my subscription')),
                if (!b.needsPayment)
                  OutlinedButton(
                    onPressed: () => _run(context, ref, (r) => r.openPortal()),
                    child: const Text('Manage card and invoices'),
                  ),
                if (!b.needsPayment && !b.isCancelling && b.status != 'cancelled')
                  TextButton(
                    onPressed: () => CancelSubscriptionScreen.open(context, b),
                    child: const Text('Cancel subscription'),
                  ),
              ]),
              const SizedBox(height: 4),
              const Text('Payments are handled by Stripe. We never see your card details.'),
            ]),
          ),
        );
      },
    );
  }

  Future<void> _keep(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final demo = ref.read(sessionProvider)?.demo ?? true;
    try {
      await ref.read(billingRepositoryProvider).keepSubscription();
      ref.invalidate(billingOverviewProvider);
      ref.invalidate(billingNoticesProvider);
      showMessage(messenger, demo ? 'Your subscription continues.' : 'Sent. Billing updates once Stripe confirms.');
    } catch (e) {
      showMessage(messenger, billingError(e));
    }
  }

  Future<void> _run(BuildContext context, WidgetRef ref, Future<void> Function(BillingRepository) action) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await action(ref.read(billingRepositoryProvider));
    } catch (e) {
      showMessage(messenger, billingError(e));
    }
  }
}

/// Data export and account deletion (UK GDPR; Play Store requires in-app deletion).
class _PrivacyCard extends ConsumerWidget {
  const _PrivacyCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) => Card(
        child: Column(children: [
          ListTile(
            leading: const Icon(Icons.privacy_tip_outlined),
            title: const Text('Your data'),
            // Only promise about recordings while the academy records classes.
            subtitle: Text('${ref.watch(moduleAccessProvider).on('class_recordings') ? 'Class recordings are deleted after 30 days. ' : 'Classes are not recorded. '}'
                'Staff never see your phone number or email.'),
          ),
          ListTile(
            leading: const Icon(Icons.download_outlined),
            title: const Text('Copy my data'),
            subtitle: const Text('Profile, learners, consents, classes, reports, messages and payments as JSON'),
            onTap: () => _export(context, ref),
          ),
          ListTile(
            leading: Icon(Icons.delete_forever_outlined, color: Theme.of(context).colorScheme.error),
            title: Text('Delete account', style: TextStyle(color: Theme.of(context).colorScheme.error)),
            subtitle: const Text('Cancels billing and erases your family\'s data'),
            onTap: () => _delete(context, ref),
          ),
        ]),
      );

  Future<void> _export(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final json = await ref.read(accountRepositoryProvider).exportMyData();
      await Clipboard.setData(ClipboardData(text: json));
      showMessage(messenger, 'Your data is copied. Paste it into an email or a note to keep it.');
    } catch (e) {
      showMessage(messenger, _errorText(e));
    }
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final result = await showTextDialog<bool>(
      context,
      title: 'Delete account?',
      message: 'Your subscription is cancelled and your learners, classes, reports and messages are erased. '
          'This cannot be undone. Type DELETE to confirm.',
      label: 'Type DELETE',
      actions: const [('Delete account', true)],
    );
    if (result == null) return;
    if (result.$2.trim() != 'DELETE') {
      showMessage(messenger, 'Not deleted: type DELETE in capitals to confirm.');
      return;
    }
    try {
      await ref.read(accountRepositoryProvider).deleteAccount();
      showMessage(messenger, 'Your account has been deleted.');
      await ref.read(sessionProvider.notifier).forgetDeletedAccount();
    } catch (e) {
      showMessage(messenger, e is FunctionException ? '${(e.details as Map?)?['error'] ?? 'Could not delete. Try again.'}' : _errorText(e));
    }
  }
}
