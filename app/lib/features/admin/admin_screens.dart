import 'package:rattil/core/clock.dart';
import '../reader/admin_read_side_card.dart';
import '../companion/admin_companion_card.dart';
import '../../data/companion/companion_repository.dart' show hijriAdjustKey;
import '../../shared/complaints_screen.dart';
import '../qc/team_attendance_screen.dart';
import '../coordinator/allotment_screen.dart';
import '../office/oversight_screens.dart';
import '../../data/qc_repository.dart';
import '../donations/donations_admin_screen.dart';
import 'refunds_screen.dart';
import 'consents_screen.dart';
import 'modules_screen.dart';
import 'recordings_switch.dart';
import 'video_settings_card.dart';
import '../scholars/scholars_admin_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../data/admin_repository.dart';
import '../../data/catalog.dart';
import '../../shared/async_view.dart';
import '../../shared/text_dialog.dart';

String _errorText(Object e) => e is PostgrestException
    ? e.message
    : e is FunctionException
        ? '${e.details ?? e.reasonPhrase ?? e.status}'
        : e is StateError
            ? e.message
            : friendlyError(e);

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
              // Two even columns on a phone, so the tiles fill the width.
              LayoutBuilder(builder: (context, box) => Wrap(spacing: 8, runSpacing: 8, children: [
                for (final t in [
                _Tile('Active learners', '${d['active_learners']}'),
                _Tile('Waiting for a team', '${d['awaiting_team']}'),
                _Tile('Paused', '${d['paused_learners']}'),
                _Tile('Classes today', '${d['classes_today']}'),
                _Tile('Attendance, 30 days', d['attendance_pct_30d'] == null ? '–' : '${d['attendance_pct_30d']}%'),
                _Tile('Overdue families', '${d['overdue_families']}', warn: (d['overdue_families'] as num? ?? 0) > 0),
                _Tile('Open complaints', '${d['open_complaints']}', warn: (d['open_complaints'] as num? ?? 0) > 0),
                if ((d['refunds_to_issue'] as num? ?? 0) > 0)
                  _Tile('Refunds to issue', '${d['refunds_to_issue']}', warn: true),
                ])
                  SizedBox(width: box.maxWidth >= 560 ? (box.maxWidth - 16) / 3 : (box.maxWidth - 8) / 2, child: t),
              ])),
              const SizedBox(height: 12),
              Card(
                child: Column(children: [
                  ListTile(
                    leading: const Icon(Icons.report_outlined),
                    title: const Text('Complaints'),
                    subtitle: const Text('Escalated ones come to you after the QC and Coordinator'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                        builder: (_) => Scaffold(appBar: AppBar(title: const Text('Complaints')), body: const ComplaintsScreen()))),
                  ),
                  ListTile(
                    leading: const Icon(Icons.assignment_ind_outlined),
                    title: const Text('Allotment'),
                    subtitle: const Text('New learners waiting for a team'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                        builder: (_) => Scaffold(appBar: AppBar(title: const Text('Allotment')), body: const AllotmentQueueScreen()))),
                  ),
                  ListTile(
                    leading: const Icon(Icons.description_outlined),
                    title: const Text('Reports'),
                    subtitle: const Text('Every daily, weekly and assessment report'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => OfficeReportsScreen.open(context),
                  ),
                  ListTile(
                    leading: const Icon(Icons.fact_check_outlined),
                    title: const Text('Attendance sheets'),
                    subtitle: const Text('What each QC submitted for payroll'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => TeamAttendanceScreen.openForAdmin(context),
                  ),
                ]),
              ),
              const SizedBox(height: 16),
              Text('Revenue this month, less refunds', style: Theme.of(context).textTheme.titleMedium),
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
    return Card(
      margin: EdgeInsets.zero,
      color: warn ? scheme.errorContainer.withValues(alpha: 0.7) : null,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(value, style: Theme.of(context).textTheme.headlineSmall?.copyWith(color: warn ? RattilColors.bad : null)),
          SizedBox(height: 40, child: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis)),
        ]),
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
                    trailing: Text(plural(t.learners, 'learner')),
                    onTap: () => _editTeam(context, ref, t, people),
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
                if (s.isPaidStaff) payRuleText(s),
              ].join(' · ')),
              trailing: s.payRateCents == null
                  ? null
                  : Text('${money(s.payRateCents!, payCurrency)}${s.payType == 'per_class' ? ' / class' : ' / month'}'),
              onTap: s.isPaidStaff ? () => _editPay(context, ref, s) : null,
            ),
        ]),
      ),
    );
  }

  static String _roleLabel(String r) => const {'teacher': 'Teacher', 'qc': 'QC', 'coordinator': 'Coordinator', 'admin': 'Admin', 'scholar': 'Scholar'}[r] ?? r;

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

  Future<void> _editPay(BuildContext context, WidgetRef ref, StaffMember s) async {
    final messenger = ScaffoldMessenger.of(context);
    final pay = await showDialog<StaffPay>(context: context, builder: (_) => PayDialog(member: s));
    if (pay == null) return;
    try {
      await ref.read(adminRepositoryProvider).setStaffPay(s.id, pay);
      ref.invalidate(staffProvider);
      showMessage(messenger, 'Pay for ${s.name} saved. It applies from the next payroll you build.');
    } catch (e) {
      showMessage(messenger, 'Could not save: ${_errorText(e)}');
    }
  }

  /// Admin assigns a different Quran Teacher or QC to a team. Its learners
  /// get them from the next class.
  Future<void> _editTeam(BuildContext context, WidgetRef ref, TeamInfo team, List<StaffMember> people) async {
    final messenger = ScaffoldMessenger.of(context);
    final teachers = people.where((s) => s.role == 'teacher').toList();
    final qcs = people.where((s) => s.role == 'qc').toList();
    if (teachers.isEmpty || qcs.isEmpty) return;
    final result = await showDialog<(String, String, String)>(
      context: context,
      builder: (_) => _TeamDialog(teachers: teachers, qcs: qcs, initial: team),
    );
    if (result == null || !context.mounted) return;
    // A new Teacher or QC changes every learner's classes: say so, and warn
    // when the gender changes (families may have asked for a female teacher).
    if (result.$2 != team.teacherId || result.$3 != team.qcId) {
      StaffMember? byId(String id) => people.where((p) => p.id == id).firstOrNull;
      final changes = [
        if (result.$2 != team.teacherId) ('Teacher', byId(team.teacherId), byId(result.$2)),
        if (result.$3 != team.qcId) ('QC', byId(team.qcId), byId(result.$3)),
      ];
      final lines = [
        for (final (role, from, to) in changes)
          '$role: ${from?.name ?? 'none'} → ${to?.name ?? '?'}'
              '${from != null && to != null && from.gender != to.gender ? ' (now ${to.gender}; check families who asked for a ${from.gender} $role)' : ''}',
      ];
      final ok = await confirmAction(
        context,
        title: 'Change ${team.name}?',
        message: '${lines.join('\n')}\n\n${plural(team.learners, 'learner')} get the new staff from their next class.',
        confirm: 'Change team',
      );
      if (!ok) return;
    }
    try {
      await ref.read(adminRepositoryProvider).updateTeam(team.id, result.$1, result.$2, result.$3);
      ref.invalidate(teamsProvider);
      ref.invalidate(staffProvider);
      showMessage(messenger, '${result.$1} updated. Its learners have the new Teacher and QC from the next class.');
    } catch (e) {
      showMessage(messenger, 'Could not change the team: ${_errorText(e)}');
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


/// How absences are deducted from this person's pay, in words.
String payRuleText(StaffMember s) {
  if (s.payType == 'per_class') return 'paid per class taken';
  if (s.absenceDeductionCents != null) return '${money(s.absenceDeductionCents!, payCurrency)} off per missed class';
  if (s.classesPerMonth != null) return 'missed class = salary ÷ ${s.classesPerMonth}';
  return 'missed class = salary ÷ academy default';
}

enum _Deduction { academyDefault, divisor, fixed }

/// Admin sets one person's pay: type, amount and how a missed class is deducted.
class PayDialog extends StatefulWidget {
  const PayDialog({super.key, required this.member});
  final StaffMember member;

  @override
  State<PayDialog> createState() => _PayDialogState();
}

class _PayDialogState extends State<PayDialog> {
  final _form = GlobalKey<FormState>();
  late var _payType = widget.member.payType ?? 'monthly';
  late final _rate = TextEditingController(text: ((widget.member.payRateCents ?? 0) / 100).toStringAsFixed(2));
  late var _deduction = widget.member.absenceDeductionCents != null
      ? _Deduction.fixed
      : widget.member.classesPerMonth != null
          ? _Deduction.divisor
          : _Deduction.academyDefault;
  late final _divisor = TextEditingController(text: '${widget.member.classesPerMonth ?? 220}');
  late final _fixed = TextEditingController(
      text: widget.member.absenceDeductionCents == null ? '' : (widget.member.absenceDeductionCents! / 100).toStringAsFixed(2));

  @override
  void dispose() {
    _rate.dispose();
    _divisor.dispose();
    _fixed.dispose();
    super.dispose();
  }

  static int? _cents(String v) {
    final d = double.tryParse(v.trim());
    return d == null || d < 0 ? null : (d * 100).round();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text('Pay for ${widget.member.name}'),
        content: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, spacing: 12, children: [
              SegmentedButton<String>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 'monthly', label: Text('Monthly')),
                  ButtonSegment(value: 'per_class', label: Text('Per class')),
                ],
                selected: {_payType},
                onSelectionChanged: (v) => setState(() => _payType = v.first),
              ),
              TextFormField(
                controller: _rate,
                decoration: InputDecoration(
                  labelText: _payType == 'monthly' ? 'Monthly salary' : 'Pay per class taken',
                  prefixText: r'$',
                ),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                validator: (v) => _cents(v ?? '') == null ? 'Enter an amount' : null,
              ),
              if (_payType == 'monthly') ...[
                const Text('A missed class that is not made up deducts:'),
                RadioGroup<_Deduction>(
                  groupValue: _deduction,
                  onChanged: (v) => setState(() => _deduction = v!),
                  child: Column(children: [
                    const RadioListTile(value: _Deduction.academyDefault, title: Text('Academy default (Settings)'), dense: true),
                    const RadioListTile(value: _Deduction.divisor, title: Text('Salary ÷ number of classes'), dense: true),
                    if (_deduction == _Deduction.divisor)
                      TextFormField(
                        controller: _divisor,
                        decoration: const InputDecoration(labelText: 'Classes per month'),
                        keyboardType: TextInputType.number,
                        validator: (v) {
                          final n = int.tryParse((v ?? '').trim());
                          return n == null || n < 1 || n > 1000 ? 'Enter 1 to 1000' : null;
                        },
                      ),
                    const RadioListTile(value: _Deduction.fixed, title: Text('A fixed amount'), dense: true),
                    if (_deduction == _Deduction.fixed)
                      TextFormField(
                        controller: _fixed,
                        decoration: const InputDecoration(labelText: 'Per missed class', prefixText: r'$'),
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        validator: (v) => _cents(v ?? '') == null ? 'Enter an amount (0 for no deduction)' : null,
                      ),
                  ]),
                ),
              ] else
                const Text('Only classes taken are paid, so nothing else is deducted.'),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              if (!_form.currentState!.validate()) return;
              final monthly = _payType == 'monthly';
              Navigator.pop(
                context,
                StaffPay(
                  payType: _payType,
                  rateCents: _cents(_rate.text)!,
                  classesPerMonth: monthly && _deduction == _Deduction.divisor ? int.parse(_divisor.text.trim()) : null,
                  absenceDeductionCents: monthly && _deduction == _Deduction.fixed ? _cents(_fixed.text) : null,
                ),
              );
            },
            child: const Text('Save'),
          ),
        ],
      );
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
            // 12 between fields, so each floating label clears the field above.
            child: Column(mainAxisSize: MainAxisSize.min, spacing: 12, children: [
              const SizedBox.shrink(),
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
                  DropdownMenuItem(value: 'scholar', child: Text('Scholar')),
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
              if (_role == 'scholar')
                const Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: Text('Scholars answer questions and take calls. They are not on payroll.'),
                ),
              if (_role != 'scholar') DropdownButtonFormField<String>(
                initialValue: _payType,
                decoration: const InputDecoration(labelText: 'Pay'),
                items: const [
                  DropdownMenuItem(value: 'monthly', child: Text('Monthly salary')),
                  DropdownMenuItem(value: 'per_class', child: Text('Per class')),
                ],
                onChanged: (v) => setState(() => _payType = v!),
              ),
              if (_role != 'scholar') TextFormField(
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
                _Invite(_email.text.trim(), _name.text.trim(), _role, _gender, _payType,
                    _role == 'scholar' ? 0 : (double.parse(_pay.text.trim()) * 100).round()),
              );
            },
            child: const Text('Send invite'),
          ),
        ],
      );
}

class _TeamDialog extends StatefulWidget {
  const _TeamDialog({required this.teachers, required this.qcs, this.initial});
  final List<StaffMember> teachers;
  final List<StaffMember> qcs;
  final TeamInfo? initial;

  @override
  State<_TeamDialog> createState() => _TeamDialogState();
}

class _TeamDialogState extends State<_TeamDialog> {
  late final _name = TextEditingController(text: widget.initial?.name ?? '');
  late String _teacher =
      widget.teachers.any((t) => t.id == widget.initial?.teacherId) ? widget.initial!.teacherId : widget.teachers.first.id;
  late String _qc = widget.qcs.any((q) => q.id == widget.initial?.qcId) ? widget.initial!.qcId : widget.qcs.first.id;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.initial == null ? 'New team' : 'Change ${widget.initial!.name}'),
        content: Column(mainAxisSize: MainAxisSize.min, spacing: 12, children: [
          const SizedBox.shrink(),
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
            child: Text(widget.initial == null ? 'Create' : 'Save'),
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
  late DateTime _month = DateTime(clock.now().year, clock.now().month);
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
              if (status != 'approved') _SheetsReadiness(month: _month),
              _EvidenceFlags(month: _month),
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
                  subtitle: Text('${l.role == 'qc' ? 'QC' : 'Teacher'} · ${plural(l.classesTaken, 'class', 'classes')} · ${plural(l.absences, 'absence')} · ${plural(l.makeups, 'makeup')}'
                      '${l.adjustmentCents == 0 ? '' : ' · adjusted ${l.adjustmentCents > 0 ? '+' : '−'}${money(l.adjustmentCents.abs(), payCurrency)}'}'),
                  trailing: Text(money(l.amountCents, payCurrency)),
                  onTap: () => _details(l, status),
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

  Future<void> _details(PayLine line, String status) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (_) => PayLineSheet(line: line, month: _month, editable: status != 'approved'),
      );

  Future<void> _build() => _run(() => ref.read(adminRepositoryProvider).buildPayroll(_month), 'Payroll built. Check it, then approve.');

  Future<void> _approve() async {
    // Pay comes from attendance: each QC submits their team's sheet first.
    List<AttendanceMonth> sheets;
    try {
      sheets = await ref.read(attendanceMonthProvider(_month).future);
    } catch (_) {
      sheets = const [];
    }
    final missing = [for (final s in sheets) if (!s.submitted && s.classes > 0) s.teamName];
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Approve payroll?'),
        content: Text(missing.isEmpty
            ? 'Staff will see these amounts. An approved month cannot be rebuilt.'
            : 'Attendance not submitted yet: ${missing.join(', ')}.\n\n'
                'Pay is worked out from attendance, so it may change. Remind the QC, or approve anyway. '
                'An approved month cannot be rebuilt.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(missing.isEmpty ? 'Approve' : 'Approve anyway')),
        ],
      ),
    );
    if (ok == true) {
      await _run(() => ref.read(adminRepositoryProvider).approvePayroll(_month, force: missing.isNotEmpty), 'Payroll approved.');
    }
  }

  Future<void> _copyCsv(List<PayLine> items) async {
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: payrollCsv(items)));
    showMessage(messenger, 'CSV copied. Paste it into a spreadsheet.');
  }
}


/// B-012: classes marked present with no join record and no Meet link. A
/// flag only: approval is not blocked.
class _EvidenceFlags extends ConsumerWidget {
  const _EvidenceFlags({required this.month});
  final DateTime month;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final flags = ref.watch(evidenceFlagsProvider(month)).value ?? const <EvidenceFlag>[];
    if (flags.isEmpty) return const SizedBox.shrink();
    final classes = {for (final f in flags) f.sessionId}.length;
    final date = DateFormat('EEE d MMM, HH:mm');
    return Card(
      color: Theme.of(context).colorScheme.errorContainer,
      child: ExpansionTile(
        leading: const Icon(Icons.report_problem_outlined),
        title: Text('$classes ${classes == 1 ? 'class' : 'classes'} marked present with no join record'),
        subtitle: const Text('No Join class tap and no Meet link. Check before you approve.'),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final f in flags)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text('${date.format(f.startsAt.toLocal())} · ${f.teamName} · ${f.learner}\n'
                  '${f.who} ${f.personName} marked ${f.mark}'),
            ),
        ],
      ),
    );
  }
}

/// Which teams' attendance sheets are in for the month: payroll uses them.
class _SheetsReadiness extends ConsumerWidget {
  const _SheetsReadiness({required this.month});
  final DateTime month;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sheets = ref.watch(attendanceMonthProvider(month));
    return sheets.maybeWhen(
      data: (items) {
        if (items.isEmpty) return const SizedBox.shrink();
        final done = items.where((s) => s.submitted).length;
        final scheme = Theme.of(context).colorScheme;
        return Card(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ListTile(
              leading: Icon(done == items.length ? Icons.check_circle : Icons.pending_actions,
                  color: done == items.length ? RattilColors.good : RattilColors.warn),
              title: Text('Attendance sheets: $done of ${items.length} submitted'),
              subtitle: const Text('Each QC submits their team\'s month before you approve pay.'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => TeamAttendanceScreen.openForAdmin(context),
            ),
            for (final s in items)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Row(children: [
                  Icon(s.submitted ? Icons.check : Icons.close, size: 18, color: s.submitted ? RattilColors.good : scheme.error),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${s.teamName} · ${s.submitted ? 'submitted ${DateFormat('d MMM').format(s.submittedAt!.toLocal())}' : 'not submitted${s.unmarked > 0 ? ', ${plural(s.unmarked, 'class', 'classes')} unmarked' : ''}'}',
                    ),
                  ),
                ]),
              ),
          ]),
        );
      },
      orElse: () => const SizedBox.shrink(),
    );
  }
}

/// One person's pay for the month: how it was worked out, and bonuses or
/// deductions the admin added. Adding one rebuilds the draft payroll.
class PayLineSheet extends ConsumerWidget {
  const PayLineSheet({super.key, required this.line, required this.month, required this.editable});
  final PayLine line;
  final DateTime month;
  final bool editable;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final adjustments = ref.watch(adjustmentsProvider(month));
    final current = ref.watch(payrollProvider(month)).value?.where((l) => l.staffId == line.staffId).firstOrNull ?? line;
    String m(int c) => money(c, payCurrency);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(current.name, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          _row('Salary or classes', m(current.baseCents)),
          if (current.deductionCents > 0) _row('Missed classes not made up', '−${m(current.deductionCents)}'),
          ...adjustments.maybeWhen(
            data: (list) => [
              for (final a in list.where((a) => a.staffId == current.staffId))
                Row(children: [
                  Expanded(child: Text(a.note)),
                  Text(a.amountCents > 0 ? '+${m(a.amountCents)}' : '−${m(-a.amountCents)}'),
                  if (editable)
                    IconButton(
                      tooltip: 'Remove',
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () => _change(ScaffoldMessenger.of(context), ref, () => ref.read(adminRepositoryProvider).removeAdjustment(a.id)),
                    ),
                ]),
            ],
            orElse: () => const [LinearProgressIndicator()],
          ),
          const Divider(),
          _row('Total', m(current.amountCents), bold: true),
          const SizedBox(height: 8),
          if (editable)
            Wrap(spacing: 8, children: [
              FilledButton.tonalIcon(onPressed: () => _add(context, ref, 1), icon: const Icon(Icons.add), label: const Text('Bonus')),
              OutlinedButton.icon(onPressed: () => _add(context, ref, -1), icon: const Icon(Icons.remove), label: const Text('Deduction')),
            ])
          else
            const Text('This month is approved, so it cannot be changed.'),
        ]),
      ),
    );
  }

  Widget _row(String label, String value, {bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          Expanded(child: Text(label, style: bold ? const TextStyle(fontWeight: FontWeight.bold) : null)),
          Text(value, style: bold ? const TextStyle(fontWeight: FontWeight.bold) : null),
        ]),
      );

  Future<void> _add(BuildContext context, WidgetRef ref, int sign) async {
    final messenger = ScaffoldMessenger.of(context);
    final amount = await showTextDialog<bool>(context,
        title: sign > 0 ? 'Bonus for ${line.name}' : 'Deduction for ${line.name}',
        label: r'Amount in $',
        actions: const [('Next', true)]);
    if (amount == null || !context.mounted) return;
    final value = double.tryParse(amount.$2.trim());
    if (value == null || value <= 0) {
      showMessage(messenger, 'Enter an amount above 0.');
      return;
    }
    final note = await showTextDialog<bool>(context,
        title: 'Reason', hint: sign > 0 ? 'e.g. Covered extra classes' : 'e.g. Late without notice', actions: const [('Save', true)]);
    if (note == null) return;
    if (note.$2.trim().length < 2) {
      showMessage(messenger, 'Write a short reason, so the staff member can see why.');
      return;
    }
    await _change(messenger, ref,
        () => ref.read(adminRepositoryProvider).addAdjustment(month, line.staffId, sign * (value * 100).round(), note.$2.trim()));
  }

  Future<void> _change(ScaffoldMessengerState messenger, WidgetRef ref, Future<void> Function() action) async {
    try {
      await action();
      await ref.read(adminRepositoryProvider).buildPayroll(month);
      ref.invalidate(adjustmentsProvider(month));
      ref.invalidate(payrollProvider(month));
    } catch (e) {
      showMessage(messenger, _errorText(e));
    }
  }
}

String payrollCsv(List<PayLine> items) {
  String q(String s) => s.contains(RegExp('[",\n]')) ? '"${s.replaceAll('"', '""')}"' : s;
  return [
    'month,name,role,classes_taken,absences,makeups,base_usd,deduction_usd,adjustment_usd,amount_usd,status',
    for (final l in items)
      [
        DateFormat('yyyy-MM').format(l.month),
        q(l.name),
        l.role,
        l.classesTaken,
        l.absences,
        l.makeups,
        (l.baseCents / 100).toStringAsFixed(2),
        (l.deductionCents / 100).toStringAsFixed(2),
        (l.adjustmentCents / 100).toStringAsFixed(2),
        (l.amountCents / 100).toStringAsFixed(2),
        l.status,
      ].join(','),
  ].join('\n');
}

// ------------------------------------------------------------------ Settings
const settingLabels = {
  'cancel_notice_hours': 'Hours notice to cancel without losing the class',
  'grace_days': 'Days to pay before classes pause',
  'late_after_minutes': 'Learner or Teacher counts as late after (min)',
  'absent_after_minutes': 'Learner or Teacher counts as absent after (minutes, no join)',
  'makeup_credits_per_month': 'Makeup classes per learner per month',
  'time_changes_per_month': 'Class time changes per month',
  'sibling_discount_pct': 'Sibling discount (%)',
  'reminder_minutes_before': 'Reminder, minutes before class',
  'recording_retention_days': 'Days to keep recordings',
  'max_learners_per_team_shift': 'Learners per team per shift',
  'payroll_classes_per_month': 'Classes per month for pay deductions',
  'max_learners_per_family': 'Learners per family account',
  'complaint_ack_hours': 'Hours to acknowledge a complaint',
  'complaint_resolve_hours': 'Hours to resolve a complaint before it moves up a level',
  'complaint_reopen_days': 'Days a family can reopen a resolved complaint',
  'report_due_hours': 'Hours after class for the QC to send the daily report',
  'late_start_minutes': 'QC started the class late after (min)',
  'team_hold_hours': 'Hours a team is held for a family to pay',
  'team_wait_days': 'Days we promise to find a team in',
};

/// One line of help under a setting (B-172: the two "late" settings).
const settingHelp = {
  'late_after_minutes': 'Joins this many minutes after the start are marked Late.',
  'late_start_minutes': 'Not started this many minutes in: Late start, and the Coordinator is told.',
};

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final plans = ref.watch(plansProvider);
    return AsyncView(
      value: ref.watch(settingsProvider),
      onRetry: () => ref.invalidate(settingsProvider),
      builder: (items) {
        // Scholar hours are set under Scholars; the Hijri correction under Islamic companion.
        final numbers = items.where((s) => s.value is num && !s.key.startsWith('scholar_') && s.key != hijriAdjustKey).toList();
        // B-172: the two "late" settings side by side.
        final lateStart = numbers.where((s) => s.key == 'late_start_minutes').firstOrNull;
        final lateAfter = numbers.indexWhere((s) => s.key == 'late_after_minutes');
        if (lateStart != null && lateAfter >= 0) {
          numbers.remove(lateStart);
          numbers.insert(numbers.indexWhere((s) => s.key == 'late_after_minutes') + 1, lateStart);
        }
        return ListView(padding: const EdgeInsets.all(12), children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text('Everything here applies to everyone at once. Pay is set per person in Staff.'),
          ),
          const VideoSettingsCard(),
          const SizedBox(height: 8),
          ListTile(
            leading: const Icon(Icons.volunteer_activism_outlined),
            title: const Text('Donations'),
            subtitle: const Text('Turn on, causes, Zakat, receipts and totals'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => DonationsAdminScreen.open(context),
          ),
          ListTile(
            leading: const Icon(Icons.mosque_outlined),
            title: const Text('Scholars'),
            subtitle: const Text('Ask a scholar, calls, library, scholars and concerns'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => ScholarsAdminScreen.open(context),
          ),
          const RecordingsSwitch(),
          ListTile(
            leading: const Icon(Icons.verified_user_outlined),
            title: const Text('Consent records'),
            subtitle: const Text('Each learner\'s consents, with date and policy version'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => ConsentsAdminScreen.open(context),
          ),
          ListTile(
            leading: const Icon(Icons.currency_exchange),
            title: const Text('Refunds'),
            subtitle: const Text('Cancellations within 14 days: refund less classes taken'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => RefundsScreen.open(context),
          ),
          ListTile(
            leading: const Icon(Icons.toggle_on_outlined),
            title: const Text('Modules & permissions'),
            subtitle: const Text('Switch each part of the app for everyone, a role or one person'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => ModulesScreen.open(context),
          ),
          const SizedBox(height: 16),
          Text('  Plans and prices', style: text.titleMedium),
          ...plans.when(
            loading: () => [const LinearProgressIndicator()],
            error: (e, _) => [ListTile(title: Text('Could not load plans. ${friendlyError(e)}'))],
            data: (list) => [
              for (final p in list)
                ListTile(
                  title: Text(p.name),
                  subtitle: Text([
                    for (final c in p.prices.keys)
                      '${money(p.prices[c]!, c)}${(p.femalePremium[c] ?? 0) > 0 ? ' (+${money(p.femalePremium[c]!, c)} female)' : ''}',
                  ].join(' · ')),
                  trailing: const Icon(Icons.edit_outlined),
                  onTap: () => _editPlan(context, ref, p),
                ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: Text('New prices apply to new sign-ups and new checkouts. Families already paying get a notice '
                    'and the date the new price applies from (their first renewal 30 or more days later).'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          const ReadSideSettingsCard(),
          const SizedBox(height: 16),
          const CompanionSettingsCard(),
          const SizedBox(height: 16),
          Text('  Class and payment rules', style: text.titleMedium),
          for (final s in numbers)
            ListTile(
              title: Text(settingLabels[s.key] ?? s.key),
              subtitle: settingHelp[s.key] == null ? null : Text(settingHelp[s.key]!, maxLines: 2),
              trailing: Text('${s.value}', style: text.titleMedium),
              onTap: () => _edit(context, ref, s),
            ),
        ]);
      },
    );
  }

  Future<void> _save(BuildContext context, WidgetRef ref, String key, Object value) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(adminRepositoryProvider).saveSetting(key, value);
      ref.invalidate(settingsProvider);
      showMessage(messenger, 'Saved.');
    } catch (e) {
      showMessage(messenger, 'Could not save: ${_errorText(e)}');
    }
  }

  Future<void> _edit(BuildContext context, WidgetRef ref, SettingItem s) async {
    final messenger = ScaffoldMessenger.of(context);
    final result = await showTextDialog<bool>(
      context,
      title: settingLabels[s.key] ?? s.key,
      label: 'Now ${s.value}',
      hint: 'New value',
      actions: const [('Save', true)],
    );
    if (result == null || !context.mounted) return;
    final value = int.tryParse(result.$2.trim());
    if (value == null || value < 0) {
      showMessage(messenger, 'Enter a whole number.');
      return;
    }
    await _save(context, ref, s.key, value);
  }

  Future<void> _editPlan(BuildContext context, WidgetRef ref, Plan plan) async {
    final messenger = ScaffoldMessenger.of(context);
    final result = await showDialog<(Map<String, int>, Map<String, int>)>(context: context, builder: (_) => _PlanDialog(plan: plan));
    if (result == null || !context.mounted) return;
    final ok = await confirmAction(
      context,
      title: 'Change the prices of ${plan.name}?',
      message: 'New sign-ups pay the new price now. Families already paying get a notice and pay it from their '
          'first renewal 30 or more days later.',
      confirm: 'Save prices',
    );
    if (!ok) return;
    try {
      await ref.read(adminRepositoryProvider).savePlanPrices(plan.id, result.$1, result.$2);
      ref.invalidate(plansProvider);
      showMessage(messenger, 'Prices for ${plan.name} saved.');
    } catch (e) {
      showMessage(messenger, 'Could not save: ${_errorText(e)}');
    }
  }
}

/// Monthly price and female-teacher premium for each currency.
class _PlanDialog extends StatefulWidget {
  const _PlanDialog({required this.plan});
  final Plan plan;

  @override
  State<_PlanDialog> createState() => _PlanDialogState();
}

class _PlanDialogState extends State<_PlanDialog> {
  static const _currencies = ['GBP', 'EUR', 'USD', 'CAD'];
  final _form = GlobalKey<FormState>();
  late final _price = {
    for (final c in _currencies) c: TextEditingController(text: ((widget.plan.prices[c] ?? 0) / 100).toStringAsFixed(2)),
  };
  late final _female = {
    for (final c in _currencies) c: TextEditingController(text: ((widget.plan.femalePremium[c] ?? 0) / 100).toStringAsFixed(2)),
  };

  @override
  void dispose() {
    for (final c in [..._price.values, ..._female.values]) {
      c.dispose();
    }
    super.dispose();
  }

  static int? _cents(String v) {
    final d = double.tryParse(v.trim());
    return d == null || d < 0 ? null : (d * 100).round();
  }

  String? _check(String? v) => _cents(v ?? '') == null ? 'Amount' : null;

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.plan.name),
        content: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, spacing: 12, children: [
              const Text('A month, per learner. "Extra" is added when the family asks for a female teacher.'),
              for (final c in _currencies)
                Row(children: [
                  SizedBox(width: 48, child: Text(c)),
                  Expanded(
                    child: TextFormField(
                      controller: _price[c],
                      decoration: const InputDecoration(labelText: 'Price'),
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      validator: _check,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextFormField(
                      controller: _female[c],
                      decoration: const InputDecoration(labelText: 'Extra'),
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      validator: _check,
                    ),
                  ),
                ]),
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              if (!_form.currentState!.validate()) return;
              Navigator.pop(context, (
                {for (final c in _currencies) c: _cents(_price[c]!.text)!},
                {for (final c in _currencies) c: _cents(_female[c]!.text)!},
              ));
            },
            child: const Text('Save'),
          ),
        ],
      );
}
