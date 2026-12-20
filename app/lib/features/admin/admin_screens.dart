import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../data/admin_repository.dart';
import '../../shared/async_view.dart';
import '../../shared/text_dialog.dart';

String _errorText(Object e) => e is PostgrestException
    ? e.message
    : e is FunctionException
        ? '${e.details ?? e.reasonPhrase ?? e.status}'
        : e is StateError
            ? e.message
            : '$e';

// ------------------------------------------------------------------ Dashboard
class AdminDashboardScreen extends ConsumerWidget {
  const AdminDashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => AsyncView(
        value: ref.watch(dashboardProvider),
        onRetry: () => ref.invalidate(dashboardProvider),
        builder: (d) {
          final revenue = (d['revenue_this_month'] as Map?) ?? const {};
          final capacity = (d['free_capacity'] as List?) ?? const [];
          return RefreshIndicator(
            onRefresh: () => ref.refresh(dashboardProvider.future),
            child: ListView(padding: const EdgeInsets.all(12), children: [
              Wrap(spacing: 8, runSpacing: 8, children: [
                _Tile('Active learners', '${d['active_learners']}'),
                _Tile('Waiting for a team', '${d['awaiting_team']}'),
                _Tile('Paused', '${d['paused_learners']}'),
                _Tile('Classes today', '${d['classes_today']}'),
                _Tile('Attendance, 30 days', d['attendance_pct_30d'] == null ? '–' : '${d['attendance_pct_30d']}%'),
                _Tile('Overdue families', '${d['overdue_families']}', warn: (d['overdue_families'] as num? ?? 0) > 0),
                _Tile('Open complaints', '${d['open_complaints']}', warn: (d['open_complaints'] as num? ?? 0) > 0),
              ]),
              const SizedBox(height: 16),
              Text('Revenue this month', style: Theme.of(context).textTheme.titleMedium),
              if (revenue.isEmpty) const ListTile(title: Text('No payments yet')),
              for (final e in revenue.entries)
                ListTile(dense: true, title: Text(e.key as String), trailing: Text(money((e.value as num).toInt(), e.key as String))),
              const SizedBox(height: 8),
              Text('Free slots by shift', style: Theme.of(context).textTheme.titleMedium),
              for (final c in capacity.cast<Map>())
                ListTile(
                  dense: true,
                  title: Text('${c['shift']} · ${c['teacher_gender'] == 'female' ? 'Female' : 'Male'} teachers'),
                  subtitle: LinearProgressIndicator(
                    value: (c['total_slots'] as num) == 0 ? 0 : 1 - (c['free_slots'] as num) / (c['total_slots'] as num),
                  ),
                  trailing: Text('${c['free_slots']} of ${c['total_slots']} free'),
                ),
            ]),
          );
        },
      );
}

class _Tile extends StatelessWidget {
  const _Tile(this.label, this.value, {this.warn = false});
  final String label;
  final String value;
  final bool warn;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: 160,
      child: Card(
        color: warn ? scheme.errorContainer : null,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(value, style: Theme.of(context).textTheme.headlineSmall),
            Text(label),
          ]),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ Staff and teams
class StaffScreen extends ConsumerWidget {
  const StaffScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final staff = ref.watch(staffProvider);
    final teams = ref.watch(teamsProvider);
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _invite(context, ref),
        icon: const Icon(Icons.person_add_alt),
        label: const Text('Invite staff'),
      ),
      body: AsyncView(
        value: staff,
        onRetry: () => ref.invalidate(staffProvider),
        builder: (people) => ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 88), children: [
          Row(children: [
            Expanded(child: Text('Teams', style: Theme.of(context).textTheme.titleMedium)),
            TextButton.icon(onPressed: () => _newTeam(context, ref, people), icon: const Icon(Icons.add), label: const Text('New team')),
          ]),
          ...teams.maybeWhen(
            data: (list) => [
              for (final t in list)
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.groups_outlined),
                    title: Text(t.name),
                    subtitle: Text('${t.teacherName} (teacher) · ${t.qcName} (QC)'),
                    trailing: Text('${t.learners} learners'),
                  ),
                ),
            ],
            orElse: () => [const LinearProgressIndicator()],
          ),
          const SizedBox(height: 12),
          Text('Staff', style: Theme.of(context).textTheme.titleMedium),
          for (final s in people)
            ListTile(
              leading: CircleAvatar(child: Text(s.name.isEmpty ? '?' : s.name[0])),
              title: Text(s.name),
              subtitle: Text([
                _roleLabel(s.role),
                s.gender == 'female' ? 'Female' : 'Male',
                s.teamName ?? 'No team',
              ].join(' · ')),
              trailing: s.payRateCents == null
                  ? null
                  : Text('${money(s.payRateCents!, payCurrency)}${s.payType == 'per_class' ? ' / class' : ' / month'}'),
            ),
        ]),
      ),
    );
  }

  static String _roleLabel(String r) => const {'teacher': 'Teacher', 'qc': 'QC', 'coordinator': 'Coordinator', 'admin': 'Admin'}[r] ?? r;

  Future<void> _invite(BuildContext context, WidgetRef ref) async {
    final result = await showDialog<_Invite>(context: context, builder: (_) => const _InviteDialog());
    if (result == null || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(adminRepositoryProvider).inviteStaff(
            email: result.email,
            name: result.name,
            role: result.role,
            gender: result.gender,
            payType: result.payType,
            payRateCents: result.payCents,
          );
      ref.invalidate(staffProvider);
      showMessage(messenger, 'Invite sent to ${result.email}.');
    } catch (e) {
      showMessage(messenger, 'Could not invite: ${_errorText(e)}');
    }
  }

  Future<void> _newTeam(BuildContext context, WidgetRef ref, List<StaffMember> people) async {
    final teachers = people.where((s) => s.role == 'teacher').toList();
    final qcs = people.where((s) => s.role == 'qc').toList();
    final messenger = ScaffoldMessenger.of(context);
    if (teachers.isEmpty || qcs.isEmpty) {
      showMessage(messenger, 'Invite at least one teacher and one QC first.');
      return;
    }
    final result = await showDialog<(String, String, String)>(
      context: context,
      builder: (_) => _TeamDialog(teachers: teachers, qcs: qcs),
    );
    if (result == null) return;
    try {
      await ref.read(adminRepositoryProvider).createTeam(result.$1, result.$2, result.$3);
      ref.invalidate(teamsProvider);
      ref.invalidate(staffProvider);
      showMessage(messenger, 'Team ${result.$1} created.');
    } catch (e) {
      showMessage(messenger, 'Could not create the team: ${_errorText(e)}');
    }
  }
}

class _Invite {
  const _Invite(this.email, this.name, this.role, this.gender, this.payType, this.payCents);
  final String email;
  final String name;
  final String role;
  final String gender;
  final String payType;
  final int payCents;
}

class _InviteDialog extends StatefulWidget {
  const _InviteDialog();

  @override
  State<_InviteDialog> createState() => _InviteDialogState();
}

class _InviteDialogState extends State<_InviteDialog> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _name = TextEditingController();
  final _pay = TextEditingController(text: '250');
  var _role = 'teacher';
  var _gender = 'male';
  var _payType = 'monthly';

  @override
  void dispose() {
    _email.dispose();
    _name.dispose();
    _pay.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Invite staff'),
        content: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextFormField(
                controller: _name,
                decoration: const InputDecoration(labelText: 'Full name'),
                validator: (v) => (v ?? '').trim().length < 2 ? 'Enter a name' : null,
              ),
              TextFormField(
                controller: _email,
                decoration: const InputDecoration(labelText: 'Email'),
                keyboardType: TextInputType.emailAddress,
                validator: (v) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch((v ?? '').trim()) ? null : 'Enter an email',
              ),
              DropdownButtonFormField<String>(
                initialValue: _role,
                decoration: const InputDecoration(labelText: 'Role'),
                items: const [
                  DropdownMenuItem(value: 'teacher', child: Text('Teacher')),
                  DropdownMenuItem(value: 'qc', child: Text('QC')),
                  DropdownMenuItem(value: 'coordinator', child: Text('Coordinator')),
                ],
                onChanged: (v) => setState(() => _role = v!),
              ),
              DropdownButtonFormField<String>(
                initialValue: _gender,
                decoration: const InputDecoration(labelText: 'Gender'),
                items: const [
                  DropdownMenuItem(value: 'male', child: Text('Male')),
                  DropdownMenuItem(value: 'female', child: Text('Female')),
                ],
                onChanged: (v) => setState(() => _gender = v!),
              ),
              DropdownButtonFormField<String>(
                initialValue: _payType,
                decoration: const InputDecoration(labelText: 'Pay'),
                items: const [
                  DropdownMenuItem(value: 'monthly', child: Text('Monthly salary')),
                  DropdownMenuItem(value: 'per_class', child: Text('Per class')),
                ],
                onChanged: (v) => setState(() => _payType = v!),
              ),
              TextFormField(
                controller: _pay,
                decoration: const InputDecoration(labelText: 'Amount (US\$)', prefixText: r'$'),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                validator: (v) => (double.tryParse((v ?? '').trim()) ?? -1) < 0 ? 'Enter an amount' : null,
              ),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              if (!_form.currentState!.validate()) return;
              Navigator.pop(
                context,
                _Invite(_email.text.trim(), _name.text.trim(), _role, _gender, _payType, (double.parse(_pay.text.trim()) * 100).round()),
              );
            },
            child: const Text('Send invite'),
          ),
        ],
      );
}

class _TeamDialog extends StatefulWidget {
  const _TeamDialog({required this.teachers, required this.qcs});
  final List<StaffMember> teachers;
  final List<StaffMember> qcs;

  @override
  State<_TeamDialog> createState() => _TeamDialogState();
}

class _TeamDialogState extends State<_TeamDialog> {
  final _name = TextEditingController();
  late String _teacher = widget.teachers.first.id;
  late String _qc = widget.qcs.first.id;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('New team'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: _name, decoration: const InputDecoration(labelText: 'Team name')),
          DropdownButtonFormField<String>(
            initialValue: _teacher,
            decoration: const InputDecoration(labelText: 'Teacher'),
            items: [for (final t in widget.teachers) DropdownMenuItem(value: t.id, child: Text(t.name))],
            onChanged: (v) => setState(() => _teacher = v!),
          ),
          DropdownButtonFormField<String>(
            initialValue: _qc,
            decoration: const InputDecoration(labelText: 'QC'),
            items: [for (final q in widget.qcs) DropdownMenuItem(value: q.id, child: Text(q.name))],
            onChanged: (v) => setState(() => _qc = v!),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              if (_name.text.trim().isEmpty) return;
              Navigator.pop(context, (_name.text.trim(), _teacher, _qc));
            },
            child: const Text('Create'),
          ),
        ],
      );
}

// ------------------------------------------------------------------ Finance: payroll
class FinanceScreen extends ConsumerStatefulWidget {
  const FinanceScreen({super.key});

  @override
  ConsumerState<FinanceScreen> createState() => _FinanceScreenState();
}

class _FinanceScreenState extends ConsumerState<FinanceScreen> {
  late DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  var _busy = false;

  @override
  Widget build(BuildContext context) {
    final lines = ref.watch(payrollProvider(_month));
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
        child: Row(children: [
          IconButton(
            tooltip: 'Previous month',
            onPressed: () => setState(() => _month = DateTime(_month.year, _month.month - 1)),
            icon: const Icon(Icons.chevron_left),
          ),
          Expanded(child: Text('Payroll · ${DateFormat('MMMM y').format(_month)}', textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium)),
          IconButton(
            tooltip: 'Next month',
            onPressed: () => setState(() => _month = DateTime(_month.year, _month.month + 1)),
            icon: const Icon(Icons.chevron_right),
          ),
        ]),
      ),
      Expanded(
        child: AsyncView(
          value: lines,
          onRetry: () => ref.invalidate(payrollProvider(_month)),
          builder: (items) {
            final status = items.isEmpty ? 'none' : items.first.status;
            final total = items.fold<int>(0, (a, l) => a + l.amountCents);
            return ListView(padding: const EdgeInsets.all(12), children: [
              Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Chip(label: Text(switch (status) { 'approved' => 'Approved', 'draft' => 'Draft', _ => 'Not built' })),
                if (status != 'approved')
                  FilledButton.tonal(onPressed: _busy ? null : _build, child: Text(status == 'none' ? 'Build payroll' : 'Rebuild')),
                if (status == 'draft') FilledButton(onPressed: _busy ? null : _approve, child: const Text('Approve')),
                if (items.isNotEmpty) OutlinedButton.icon(onPressed: () => _copyCsv(items), icon: const Icon(Icons.copy), label: const Text('Copy CSV')),
              ]),
              if (items.isNotEmpty) ListTile(title: const Text('Total'), trailing: Text(money(total, payCurrency), style: Theme.of(context).textTheme.titleMedium)),
              if (items.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('Build the payroll to work out each teacher and QC\'s pay from attendance. '
                      'You can rebuild it until you approve it.'),
                ),
              for (final l in items)
                ListTile(
                  title: Text(l.name),
                  subtitle: Text('${l.role == 'qc' ? 'QC' : 'Teacher'} · ${l.classesTaken} classes · ${l.absences} absences · ${l.makeups} makeups'),
                  trailing: Text(money(l.amountCents, payCurrency)),
                ),
            ]);
          },
        ),
      ),
    ]);
  }

  Future<void> _run(Future<void> Function() action, String done) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await action();
      ref.invalidate(payrollProvider(_month));
      showMessage(messenger, done);
    } catch (e) {
      showMessage(messenger, _errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _build() => _run(() => ref.read(adminRepositoryProvider).buildPayroll(_month), 'Payroll built. Check it, then approve.');

  Future<void> _approve() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Approve payroll?'),
        content: const Text('Staff will see these amounts. An approved month cannot be rebuilt.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Approve')),
        ],
      ),
    );
    if (ok == true) await _run(() => ref.read(adminRepositoryProvider).approvePayroll(_month), 'Payroll approved.');
  }

  Future<void> _copyCsv(List<PayLine> items) async {
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: payrollCsv(items)));
    showMessage(messenger, 'CSV copied. Paste it into a spreadsheet.');
  }
}

String payrollCsv(List<PayLine> items) {
  String q(String s) => s.contains(RegExp('[",\n]')) ? '"${s.replaceAll('"', '""')}"' : s;
  return [
    'month,name,role,classes_taken,absences,makeups,amount_usd,status',
    for (final l in items)
      [
        DateFormat('yyyy-MM').format(l.month),
        q(l.name),
        l.role,
        l.classesTaken,
        l.absences,
        l.makeups,
        (l.amountCents / 100).toStringAsFixed(2),
        l.status,
      ].join(','),
  ].join('\n');
}

// ------------------------------------------------------------------ Settings
const settingLabels = {
  'cancel_notice_hours': 'Hours notice to cancel without losing the class',
  'grace_days': 'Days to pay before classes pause',
  'late_after_minutes': 'Minutes after start that count as late',
  'absent_after_minutes': 'Minutes after start that count as absent',
  'makeup_credits_per_month': 'Makeup classes per learner per month',
  'time_changes_per_month': 'Class time changes per month',
  'sibling_discount_pct': 'Sibling discount (%)',
  'reminder_minutes_before': 'Reminder, minutes before class',
  'recording_retention_days': 'Days to keep recordings',
  'max_learners_per_team_shift': 'Learners per team per shift',
  'payroll_classes_per_month': 'Classes per month for pay deductions',
};

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => AsyncView(
        value: ref.watch(settingsProvider),
        onRetry: () => ref.invalidate(settingsProvider),
        builder: (items) => ListView(padding: const EdgeInsets.all(12), children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text('These rules apply to everyone at once. Plan prices are changed in Stripe and the plans table.'),
          ),
          for (final s in items)
            ListTile(
              title: Text(settingLabels[s.key] ?? s.key),
              subtitle: settingLabels.containsKey(s.key) ? null : const Text('Advanced'),
              trailing: Text('${s.value}', style: Theme.of(context).textTheme.titleMedium),
              onTap: s.value is num ? () => _edit(context, ref, s) : null,
            ),
        ]),
      );

  Future<void> _edit(BuildContext context, WidgetRef ref, SettingItem s) async {
    final messenger = ScaffoldMessenger.of(context);
    final result = await showTextDialog<bool>(
      context,
      title: settingLabels[s.key] ?? s.key,
      label: 'Now ${s.value}',
      hint: 'New value',
      actions: const [('Save', true)],
    );
    if (result == null) return;
    final value = int.tryParse(result.$2.trim());
    if (value == null || value < 0) {
      showMessage(messenger, 'Enter a whole number.');
      return;
    }
    try {
      await ref.read(adminRepositoryProvider).saveSetting(s.key, value);
      ref.invalidate(settingsProvider);
      showMessage(messenger, 'Saved.');
    } catch (e) {
      showMessage(messenger, 'Could not save: ${_errorText(e)}');
    }
  }
}
