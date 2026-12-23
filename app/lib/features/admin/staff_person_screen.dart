import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/theme.dart';
import '../../data/admin_repository.dart';
import '../../data/modules_repository.dart' show ModulePerson;
import '../../shared/async_view.dart';
import '../../shared/text_dialog.dart';
import 'admin_screens.dart' show PayDialog, payRuleText;
import 'modules_screen.dart' show PersonModulesScreen;

const staffRoleLabels = {'teacher': 'Teacher', 'qc': 'QC', 'coordinator': 'Coordinator', 'admin': 'Admin', 'scholar': 'Scholar'};

/// One staff member (B-120): status, role, team, pay, their modules, and the
/// Admin's actions. End employment waits for B-030 (deactivating a login).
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
              Expanded(child: Text(s.name, style: text.headlineSmall)),
              if (account != null) _StateChip(account),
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
                    subtitle: account?.invitedAt == null ? null : Text('Invited ${DateFormat('d MMM y').format(account!.invitedAt!.toLocal())}'),
                  ),
                if (state == 'active' && account?.lastSignInAt != null)
                  ListTile(
                    leading: const Icon(Icons.login),
                    title: Text('Last signed in ${DateFormat('d MMM, h:mm a').format(account!.lastSignInAt!.toLocal())}'),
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
              if (s.role != 'scholar')
                OutlinedButton.icon(
                  onPressed: () => _changeRole(context, ref, s),
                  icon: const Icon(Icons.swap_horiz),
                  label: const Text('Change role'),
                ),
            ]),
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

  static String _error(Object e) => e is PostgrestException ? e.message : e is StateError ? e.message : friendlyError(e);
}

class _StateChip extends StatelessWidget {
  const _StateChip(this.account);
  final StaffAccount account;

  @override
  Widget build(BuildContext context) {
    final color = switch (account.state) { 'invited' => RattilColors.warn, 'ended' => RattilColors.bad, _ => RattilColors.good };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
      child: Text(account.stateLabel, style: TextStyle(color: color, fontWeight: FontWeight.w600)),
    );
  }
}
