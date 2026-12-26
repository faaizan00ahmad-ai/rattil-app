import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/formats.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/clock.dart';
import '../../core/theme.dart';
import '../../data/admin_repository.dart';
import '../../data/modules_repository.dart' show ModulePerson;
import '../../shared/async_view.dart';
import '../../shared/text_dialog.dart';
import 'admin_screens.dart' show PayDialog, payRuleText, staffStateTone;
import 'modules_screen.dart' show PersonModulesScreen;
import 'staff_checks_screen.dart';

const staffRoleLabels = {'teacher': 'Teacher', 'qc': 'QC', 'coordinator': 'Coordinator', 'admin': 'Admin', 'scholar': 'Scholar'};

/// One staff member (B-120): status, role, team, pay, their modules, and the
/// Admin's actions, including ending employment (B-030).
class StaffPersonScreen extends ConsumerWidget {
  const StaffPersonScreen({super.key, required this.staffId});
  final String staffId;

  static Future<void> open(BuildContext context, StaffMember s) => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => StaffPersonScreen(staffId: s.id)));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final staff = ref.watch(staffProvider);
    final accounts = ref.watch(staffAccountsProvider);
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Staff member')),
      body: AsyncView(
        value: staff,
        onRetry: () => ref.invalidate(staffProvider),
        builder: (people) {
          final s = people.where((p) => p.id == staffId).firstOrNull;
          if (s == null) return const Center(child: Text('This person is no longer on the staff list.'));
          final account = accounts.value?[s.id];
          final state = account?.state;
          return ListView(padding: const EdgeInsets.all(16), children: [
            Row(children: [
              Expanded(child: Text(s.name, style: text.titleLarge)),
              if (account != null) StatusPill(account.stateLabel, tone: staffStateTone(account.state)),
            ]),
            const SizedBox(height: 4),
            Text([staffRoleLabels[s.role] ?? s.role, s.gender == 'female' ? 'Female' : 'Male', s.teamName ?? 'No team'].join(' · ')),
            if (accounts.hasError) Text('Could not load the sign-in state. ${friendlyError(accounts.error!)}'),
            const SizedBox(height: 12),
            Card(
              child: Column(children: [
                if (account?.email != null)
                  ListTile(leading: const Icon(Icons.mail_outline), title: Text(account!.email!), subtitle: const Text('Sign-in email')),
                if (state == 'invited')
                  ListTile(
                    leading: const Icon(Icons.schedule_send_outlined),
                    title: const Text('Has not signed in yet'),
                    subtitle: account?.invitedAt == null ? null : Text('Invited ${shortDate(account!.invitedAt!, year: true)}'),
                  ),
                if (state == 'active' && account?.lastSignInAt != null)
                  ListTile(
                    leading: const Icon(Icons.login),
                    title: Text('Last signed in ${whenLabel(account!.lastSignInAt!)}'),
                  ),
                ListTile(
                  leading: const Icon(Icons.groups_outlined),
                  title: Text(s.teamName ?? 'No team'),
                  subtitle: const Text('Team'),
                ),
                if (s.isPaidStaff)
                  ListTile(
                    key: const Key('person-pay'),
                    leading: const Icon(Icons.payments_outlined),
                    title: Text(s.payRateCents == null
                        ? 'Pay not set'
                        : '${money(s.payRateCents!, payCurrency)}${s.payType == 'per_class' ? ' / class' : ' / month'}'),
                    subtitle: Text(payRuleText(s)),
                    trailing: const Text('Edit pay'),
                    onTap: () => _editPay(context, ref, s),
                  ),
                ListTile(
                  leading: const Icon(Icons.toggle_on_outlined),
                  title: const Text('Modules for this person'),
                  subtitle: const Text('What parts of the app they can use'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => PersonModulesScreen.open(
                      context, ModulePerson(id: DemoAdminRepository.personIdFor(s.id) ?? s.id, name: s.name, role: s.role)),
                ),
                // R4-12 (B-028): the safer-hiring checks of a Teacher or QC.
                if (s.isPaidStaff)
                  ListTile(
                    key: const Key('person-checks'),
                    leading: const Icon(Icons.verified_user_outlined),
                    title: const Text('Checks'),
                    subtitle: Text(ref.watch(staffChecksProvider(s.id)).when(
                          data: (c) => c.summary(clock.now()),
                          loading: () => 'Loading…',
                          error: (_, _) => 'Could not load the checks',
                        )),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => StaffChecksScreen.open(context, s.id),
                  ),
              ]),
            ),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              if (state == 'invited' && account?.email != null)
                FilledButton.tonalIcon(
                  onPressed: () => _resend(context, ref, s, account!.email!),
                  icon: const Icon(Icons.send_outlined),
                  label: const Text('Resend invite'),
                ),
              if (s.role != 'scholar' && state != 'ended')
                OutlinedButton.icon(
                  onPressed: () => _changeRole(context, ref, s),
                  icon: const Icon(Icons.swap_horiz),
                  label: const Text('Change role'),
                ),
              if (state == 'ended')
                OutlinedButton.icon(
                  onPressed: () => _setActive(context, ref, s, true),
                  icon: const Icon(Icons.restart_alt),
                  label: const Text('Reactivate'),
                )
              else if (account != null)
                TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: RattilColors.bad),
                  onPressed: () => _setActive(context, ref, s, false),
                  icon: const Icon(Icons.person_off_outlined),
                  label: const Text('End employment'),
                ),
            ]),
            if (state == 'ended') ...[
              const SizedBox(height: 8),
              Text('${s.name} cannot sign in. Past classes and pay stay on record.', style: text.bodySmall),
            ],
          ]);
        },
      ),
    );
  }

  Future<void> _editPay(BuildContext context, WidgetRef ref, StaffMember s) async {
    final messenger = ScaffoldMessenger.of(context);
    final pay = await showDialog<StaffPay>(context: context, builder: (_) => PayDialog(member: s));
    if (pay == null) return;
    try {
      await ref.read(adminRepositoryProvider).setStaffPay(s.id, pay);
      ref.invalidate(staffProvider);
      showMessage(messenger, 'Pay for ${s.name} saved. It applies from the next payroll you build.');
    } catch (e) {
      showMessage(messenger, 'Could not save: ${_error(e)}');
    }
  }

  Future<void> _resend(BuildContext context, WidgetRef ref, StaffMember s, String email) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(adminRepositoryProvider).resendInvite(s, email);
      showMessage(messenger, 'Invite sent again to $email.');
    } catch (e) {
      showMessage(messenger, 'Could not resend: ${_error(e)}');
    }
  }

  Future<void> _changeRole(BuildContext context, WidgetRef ref, StaffMember s) async {
    final messenger = ScaffoldMessenger.of(context);
    final role = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text('Change ${s.name}\'s role'),
        children: [
          for (final r in const ['teacher', 'qc', 'coordinator', 'admin'])
            if (r != s.role)
              SimpleDialogOption(onPressed: () => Navigator.pop(context, r), child: Text(staffRoleLabels[r]!)),
        ],
      ),
    );
    if (role == null || !context.mounted) return;
    final ok = await confirmAction(
      context,
      title: 'Make ${s.name} ${role == 'admin' ? 'an' : 'a'} ${staffRoleLabels[role]}?',
      message: '${s.name} sees the ${staffRoleLabels[role]} screens from their next sign-in. '
          '${role == 'admin' ? 'An Admin can change pay, prices and every setting.' : ''}',
      confirm: 'Change role',
    );
    if (!ok) return;
    try {
      await ref.read(adminRepositoryProvider).setStaffRole(s.id, role);
      ref.invalidate(staffProvider);
      ref.invalidate(staffAccountsProvider);
      showMessage(messenger, '${s.name} is now ${role == 'admin' ? 'an' : 'a'} ${staffRoleLabels[role]}.');
    } catch (e) {
      showMessage(messenger, 'Could not change the role: ${_error(e)}');
    }
  }

  /// B-030: ending employment signs the person out for good and keeps
  /// their history; it is refused while they are on a team.
  Future<void> _setActive(BuildContext context, WidgetRef ref, StaffMember s, bool active) async {
    final messenger = ScaffoldMessenger.of(context);
    if (!active && s.teamName != null) {
      showMessage(messenger, 'Move ${s.name} off ${s.teamName} first (Staff, tap the team).');
      return;
    }
    final ok = await confirmAction(
      context,
      title: active ? 'Reactivate ${s.name}?' : 'End ${s.name}\'s employment?',
      message: active
          ? '${s.name} can sign in again with the same email.'
          : '${s.name} is signed out and cannot sign in. Past classes, reports and pay stay on record.',
      confirm: active ? 'Reactivate' : 'End employment',
    );
    if (!ok) return;
    try {
      await ref.read(adminRepositoryProvider).setStaffActive(s.id, active);
      ref.invalidate(staffAccountsProvider);
      ref.invalidate(staffProvider);
      showMessage(messenger, active ? '${s.name} can sign in again.' : '${s.name}\'s employment has ended.');
    } catch (e) {
      showMessage(messenger, 'Could not change this: ${_error(e)}');
    }
  }

  static String _error(Object e) => e is PostgrestException ? e.message : e is StateError ? e.message : friendlyError(e);
}
