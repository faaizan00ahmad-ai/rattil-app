import 'package:rattil/core/clock.dart';
import '../../core/formats.dart';
import '../reader/admin_read_side_card.dart';
import '../companion/admin_companion_card.dart';
import '../../data/companion/companion_repository.dart' show hijriAdjustKey;
import '../../shared/complaints_screen.dart';
import '../qc/team_attendance_screen.dart';
import '../coordinator/allotment_screen.dart';
import '../coordinator/slots_overdue_screens.dart' show OverdueScreen;
import '../../data/oversight_repository.dart';
import '../../data/class_flow_repository.dart' show lateStartMinutesProvider;
import '../../shared/role_shell.dart' show shellTabRequestProvider;
import '../office/oversight_screens.dart';
import '../../data/qc_repository.dart';
import '../donations/donations_admin_screen.dart';
import 'refunds_screen.dart';
import 'consents_screen.dart';
import 'modules_screen.dart';
import 'staff_person_screen.dart';
import 'recordings_switch.dart';
import 'video_settings_card.dart';
import '../scholars/scholars_admin_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../data/admin_repository.dart';
import '../../data/catalog.dart';
import '../../shared/async_view.dart';
import '../../shared/info_button.dart';
import '../../shared/text_dialog.dart';

part 'settings_screens.dart';

String _errorText(Object e) => e is PostgrestException
    ? e.message
    : e is FunctionException
        ? '${e.details ?? e.reasonPhrase ?? e.status}'
        : e is StateError
            ? e.message
            : friendlyError(e);

// ------------------------------------------------------------------ Dashboard
/// B-181: six tiles in two equal columns, each opening its list; money per
/// currency; free slots per shift. B-243: the counts are the lists' own.
class AdminDashboardScreen extends ConsumerWidget {
  const AdminDashboardScreen({super.key});

  static void _page(BuildContext context, String title, Widget body) => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => Scaffold(appBar: AppBar(title: Text(title)), body: body)));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = clock.now();
    final today = DateTime(now.year, now.month, now.day);
    final classes = ref.watch(monitorProvider(today)).value;
    final lateAfter = ref.watch(lateStartMinutesProvider);
    final money = ref.watch(moneySummaryProvider).value ?? const <MoneySummary>[];
    return AsyncView(
      value: ref.watch(dashboardProvider),
      onRetry: () => ref.invalidate(dashboardProvider),
      builder: (d) {
        final capacity = ((d['free_capacity'] as List?) ?? const []).cast<Map>();
        int n(String k) => (d[k] as num?)?.toInt() ?? 0;
        final nowUtc = now.toUtc();
        final late = classes?.where((c) => needsAttention(c.stage(nowUtc, lateMinutes: lateAfter))).length;
        final text = Theme.of(context).textTheme;
        Widget tile(String key, String label, int value, VoidCallback onTap, {bool warn = false}) => CountTile(
              key: ValueKey('dash-$key'),
              label: label,
              value: value,
              color: warn && value > 0 ? RattilColors.bad : null,
              onTap: onTap,
            );
        final tiles = [
          tile('classes', 'Classes today', classes?.length ?? n('classes_today'),
              () => ref.read(shellTabRequestProvider.notifier).open(['Classes'])),
          tile('late', 'Late or missed', late ?? 0, () => ClassMonitorScreen.open(context, filter: MonitorFilter.lateOrMissed),
              warn: true),
          tile('complaints', 'Open complaints', n('open_complaints'),
              () => _page(context, 'Complaints', const ComplaintsScreen()), warn: true),
          tile('overdue', 'Overdue families', n('overdue_families'),
              () => _page(context, 'Overdue families', const OverdueScreen()), warn: true),
          tile('waiting', 'Waiting for a team', n('awaiting_team'),
              () => _page(context, 'Allotment', const AllotmentQueueScreen())),
          tile('learners', 'Active learners', n('active_learners'),
              () => ref.read(shellTabRequestProvider.notifier).open(['Staff'])),
        ];
        return RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(monitorProvider(today));
            ref.invalidate(moneySummaryProvider);
            final _ = await ref.refresh(dashboardProvider.future);
          },
          child: GutterList(children: [
            for (var i = 0; i < tiles.length; i += 2) ...[
              IntrinsicHeight(
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Expanded(child: tiles[i]),
                  const SizedBox(width: 8),
                  Expanded(child: tiles[i + 1]),
                ]),
              ),
              const SizedBox(height: 8),
            ],
            Text(
              [
                if (d['attendance_pct_30d'] != null) 'Attendance ${d['attendance_pct_30d']}% in 30 days',
                '${n('paused_learners')} paused',
              ].join(' · '),
              style: text.bodySmall,
            ),
            const SizedBox(height: 8),
            Card(
              child: Column(children: [
                if (n('refunds_to_issue') > 0)
                  ListTile(
                    leading: const Icon(Icons.currency_exchange, color: RattilColors.warn),
                    title: Text('${plural(n('refunds_to_issue'), 'refund')} to issue'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => RefundsScreen.open(context),
                  ),
                ListTile(
                  leading: const Icon(Icons.description_outlined),
                  title: const Text('Reports'),
                  subtitle: const Text('Daily, weekly and assessment'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => OfficeReportsScreen.open(context),
                ),
                ListTile(
                  leading: const Icon(Icons.fact_check_outlined),
                  title: const Text('Attendance sheets'),
                  subtitle: const Text('What each QC submitted'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => TeamAttendanceScreen.openForAdmin(context),
                ),
              ]),
            ),
            const SizedBox(height: 12),
            Text('Money, less refunds', style: text.titleMedium),
            if (money.isEmpty) const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('No payments yet.')),
            for (final m in money) MoneyCard(summary: m),
            const SizedBox(height: 12),
            Text('Free slots', style: text.titleMedium),
            for (final shift in {for (final c in capacity) c['shift'] as String})
              FreeSlotsRow(shift: shift, rows: [for (final c in capacity) if (c['shift'] == shift) c]),
          ]),
        );
      },
    );
  }
}

/// One currency: this month, last month and failed payments (B-181).
class MoneyCard extends StatelessWidget {
  const MoneyCard({super.key, required this.summary});
  final MoneySummary summary;

  @override
  Widget build(BuildContext context) {
    final m = summary;
    final text = Theme.of(context).textTheme;
    Widget row(String label, String value, {Color? color}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(children: [
            Expanded(child: Text(label, style: text.bodyMedium)),
            Text(value, style: text.bodyMedium?.copyWith(color: color, fontFeatures: const [FontFeature.tabularFigures()])),
          ]),
        );
    return Card(
      key: ValueKey('money-${m.currency}'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(m.currency, style: text.titleSmall),
          const SizedBox(height: 4),
          row('This month', money(m.thisMonth, m.currency)),
          row('Last month', money(m.lastMonth, m.currency)),
          row('Failed payments', '${m.failed}', color: m.failed > 0 ? RattilColors.bad : null),
        ]),
      ),
    );
  }
}

/// One shift's free slots with a bar, and the hire hint (B-181).
class FreeSlotsRow extends StatelessWidget {
  const FreeSlotsRow({super.key, required this.shift, required this.rows});
  final String shift;
  final List<Map> rows;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    int sum(String k) => rows.fold<int>(0, (t, r) => t + (r[k] as num).toInt());
    final free = sum('free_slots'), total = sum('total_slots');
    String g(Map r) => r['teacher_gender'] == 'female' ? 'female' : 'male';
    final full = [for (final r in rows) if ((r['free_slots'] as num) == 0) g(r)];
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(shift, style: text.titleSmall)),
            Text('$free of $total free', style: text.bodyMedium),
          ]),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(value: total == 0 ? 0 : 1 - free / total, minHeight: 8),
          ),
          const SizedBox(height: 4),
          Text(
            [
              for (final r in rows) '${g(r) == 'female' ? 'Female' : 'Male'} teachers ${r['free_slots']} of ${r['total_slots']}',
              for (final x in full) 'hire a $x Teacher',
            ].join(' · '),
            style: text.bodySmall?.copyWith(color: full.isEmpty ? null : RattilColors.warn),
          ),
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
    final accounts = ref.watch(staffAccountsProvider).value;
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
                if (accounts?[s.id]?.state == 'invited') 'Invited',
                _roleLabel(s.role),
                s.gender == 'female' ? 'Female' : 'Male',
                s.teamName ?? 'No team',
                if (s.isPaidStaff) payRuleText(s),
              ].join(' · ')),
              trailing: s.payRateCents == null
                  ? null
                  : Text('${money(s.payRateCents!, payCurrency)}${s.payType == 'per_class' ? ' / class' : ' / month'}'),
              // B-120: every staff row opens the person's page.
              onTap: s.role == 'scholar' ? null : () => StaffPersonScreen.open(context, s),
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
      ref.invalidate(staffAccountsProvider);
      showMessage(messenger, 'Invite sent to ${result.email}.');
    } catch (e) {
      showMessage(messenger, 'Could not invite: ${_errorText(e)}');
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
      builder: (_) => _TeamDialog(teachers: teachers, qcs: qcs, initial: team, teams: ref.read(teamsProvider).value ?? const []),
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
      builder: (_) => _TeamDialog(teachers: teachers, qcs: qcs, teams: ref.read(teamsProvider).value ?? const []),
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
                isExpanded: true,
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
                isExpanded: true,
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
                isExpanded: true,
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

/// The other team a Teacher teaches or a QC checks, if any (B-176).
String? otherTeamOf(StaffMember s, List<TeamInfo> teams, {String? exceptTeamId}) => teams
    .where((t) => t.id != exceptTeamId && (s.role == 'teacher' ? t.teacherId == s.id : t.qcId == s.id))
    .firstOrNull
    ?.name;

class _TeamDialog extends StatefulWidget {
  const _TeamDialog({required this.teachers, required this.qcs, this.initial, this.teams = const []});
  final List<StaffMember> teachers;
  final List<StaffMember> qcs;
  final TeamInfo? initial;

  /// Every team, to mark staff already in another one (B-176).
  final List<TeamInfo> teams;

  @override
  State<_TeamDialog> createState() => _TeamDialogState();
}

class _TeamDialogState extends State<_TeamDialog> {
  late final _name = TextEditingController(text: widget.initial?.name ?? '');
  // A Teacher teaches one team: one already in another team cannot be
  // picked (the server refuses it too). A QC may check more than one team, so
  // their team is shown but they stay pickable.
  String? _busyIn(StaffMember s) => otherTeamOf(s, widget.teams, exceptTeamId: widget.initial?.id);
  late final List<StaffMember> _freeTeachers = [for (final t in widget.teachers) if (_busyIn(t) == null) t];
  late String? _teacher = widget.teachers.any((t) => t.id == widget.initial?.teacherId)
      ? widget.initial!.teacherId
      : _freeTeachers.firstOrNull?.id;
  late String _qc = widget.qcs.any((q) => q.id == widget.initial?.qcId) ? widget.initial!.qcId : widget.qcs.first.id;

  Widget _person(StaffMember s, {required bool enabled}) {
    final team = _busyIn(s);
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Text(s.name, style: enabled ? null : TextStyle(color: muted)),
      Flexible(
        child: Text(' · ${s.gender == 'female' ? 'Female' : 'Male'}${team == null ? '' : ' · In $team'}',
            overflow: TextOverflow.ellipsis, style: TextStyle(color: muted)),
      ),
    ]);
  }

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
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Teacher'),
            items: [
              for (final t in widget.teachers)
                DropdownMenuItem(value: t.id, enabled: _busyIn(t) == null, child: _person(t, enabled: _busyIn(t) == null)),
            ],
            onChanged: (v) => setState(() => _teacher = v),
          ),
          DropdownButtonFormField<String>(
            initialValue: _qc,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'QC'),
            items: [for (final q in widget.qcs) DropdownMenuItem(value: q.id, child: _person(q, enabled: true))],
            onChanged: (v) => setState(() => _qc = v!),
          ),
          if (_teacher == null)
            const Text('Every Teacher is in a team. Invite a Teacher or move one off their team first.'),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              if (_name.text.trim().isEmpty || _teacher == null) return;
              Navigator.pop(context, (_name.text.trim(), _teacher!, _qc));
            },
            child: Text(widget.initial == null ? 'Create' : 'Save'),
          ),
        ],
      );
}

// ------------------------------------------------------------------ Finance: payroll
/// "Salary $250.00 · 2 missed × $1.14 = −$2.27", or "18 classes × $10.00 =
/// $180.00" (B-166): how a pay line was worked out.
String payLineWorking(PayLine l) {
  String m(int c) => money(c, payCurrency);
  if (l.payType == 'per_class') return '${plural(l.classesTaken, 'class', 'classes')} × ${m(l.rateCents)} = ${m(l.baseCents)}';
  final salary = 'Salary ${m(l.baseCents)}';
  if (l.deductionCents == 0) return salary;
  return '$salary · ${l.missedNotMadeUp} missed × ${m(l.perMissedCents)} = −${m(l.deductionCents)}';
}

/// "Draft, built 9:01 PM", "Approved Fri 2 Jan", "Not built yet" (B-166).
String payrollStatusText(List<PayLine> items) {
  if (items.isEmpty) return 'Not built yet';
  final l = items.first;
  if (l.status == 'draft') return l.builtAt == null ? 'Draft' : 'Draft, built ${whenLabel(l.builtAt!)}';
  return l.approvedAt == null ? 'Approved' : 'Approved ${dayDate(l.approvedAt!)}';
}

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
    final text = Theme.of(context).textTheme;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
        child: Row(children: [
          IconButton(
            tooltip: 'Previous month',
            onPressed: () => setState(() => _month = DateTime(_month.year, _month.month - 1)),
            icon: const Icon(Icons.chevron_left),
          ),
          Expanded(child: Text('Payroll · ${monthYear(_month)}', textAlign: TextAlign.center, style: text.titleMedium)),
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
            return GutterList(top: 4, children: [
              if (status != 'approved') _SheetsReadiness(month: _month),
              _EvidenceFlags(month: _month),
              // B-166: the status is text; Approve is the one black button.
              Row(children: [
                Expanded(child: Text(payrollStatusText(items), key: const Key('payroll-status'), style: text.bodyMedium)),
                const InfoButton(
                  title: 'Payroll',
                  text: 'Pay is worked out from the attendance sheets each QC submits. Build the payroll, check each '
                      'line, then approve. You can rebuild until you approve; an approved month cannot change.',
                ),
              ]),
              const SizedBox(height: 4),
              Wrap(spacing: 8, runSpacing: 8, children: [
                if (status == 'draft') FilledButton(onPressed: _busy ? null : _approve, child: const Text('Approve')),
                if (status != 'approved')
                  OutlinedButton(onPressed: _busy ? null : _build, child: Text(status == 'none' ? 'Build payroll' : 'Rebuild')),
                if (items.isNotEmpty)
                  TextButton.icon(onPressed: () => _copyCsv(items), icon: const Icon(Icons.copy, size: 18), label: const Text('Copy CSV')),
              ]),
              if (items.isNotEmpty)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Total'),
                  trailing: Text(money(total, payCurrency), style: text.titleMedium),
                ),
              for (final l in items)
                Card(
                  child: ListTile(
                    title: Text(l.name),
                    // B-162: the class count is the team's attendance sheet's.
                    subtitle: Text('${l.role == 'qc' ? 'QC' : 'Teacher'} · ${plural(l.sheetClasses, 'class', 'classes')} on the sheet\n'
                        '${payLineWorking(l)}'
                        '${l.adjustmentCents == 0 ? '' : ' · ${l.adjustmentCents > 0 ? '+' : '−'}${money(l.adjustmentCents.abs(), payCurrency)}'}'),
                    isThreeLine: true,
                    trailing: Text(money(l.amountCents, payCurrency), style: text.titleSmall),
                    onTap: () => _details(l, status),
                  ),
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
    return Card(
      child: ExpansionTile(
        leading: const Icon(Icons.report_problem_outlined, color: RattilColors.warn),
        title: Text('${plural(classes, 'class', 'classes')} with no join record'),
        subtitle: const Text('Check before you approve.'),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Marked present, but nobody tapped Join class and no Meet link was set.'),
          for (final f in flags)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Text('${dateTime(f.startsAt)} · ${f.teamName} · ${f.learner}\n'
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
      data: (all) {
        final items = [for (final s in all) if (s.classes > 0 || s.submitted) s];
        if (items.isEmpty) return const SizedBox.shrink();
        final done = items.where((s) => s.submitted).length;
        return Card(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ListTile(
              title: Text('Attendance sheets: $done of ${items.length} submitted'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => TeamAttendanceScreen.openForAdmin(context),
            ),
            // B-161: every team with classes this month. B-101: the warn pill.
            for (final s in items)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text('${s.teamName} · ${plural(s.classes, 'class', 'classes')}'),
                  s.submitted
                      ? StatusPill('Submitted ${shortDate(s.submittedAt!)}', tone: PillTone.good)
                      : StatusPill('Not submitted${s.unmarked > 0 ? ' · ${s.unmarked} unmarked' : ''}',
                          tone: PillTone.warn, icon: Icons.warning_amber_rounded),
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
          Text('${plural(current.sheetClasses, 'class', 'classes')} on the sheet', style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 8),
          // B-166: what the base is, and what one missed class costs.
          if (current.payType == 'per_class')
            _row('${plural(current.classesTaken, 'class', 'classes')} × ${m(current.rateCents)}', m(current.baseCents))
          else
            _row('Salary', m(current.baseCents)),
          if (current.deductionCents > 0)
            _row('${current.missedNotMadeUp} missed × ${m(current.perMissedCents)}', '−${m(current.deductionCents)}'),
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
            OutlinedButton.icon(
              onPressed: () => _add(context, ref),
              icon: const Icon(Icons.add),
              label: const Text('Bonus or deduction'),
            )
          else
            const Text('This month is approved, so it cannot be changed.'),
        ]),
      ),
    );
  }

  Widget _row(String label, String value, {bool bold = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          Expanded(child: Text(label, style: bold ? const TextStyle(fontWeight: FontWeight.w600) : null)),
          Text(value, style: bold ? const TextStyle(fontWeight: FontWeight.w600) : null),
        ]),
      );

  /// B-166: one sheet with the kind, the amount and the reason.
  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final result = await showModalBottomSheet<(int, String)>(
      context: context,
      isScrollControlled: true,
      builder: (_) => AdjustmentSheet(name: line.name),
    );
    if (result == null) return;
    await _change(messenger, ref, () => ref.read(adminRepositoryProvider).addAdjustment(month, line.staffId, result.$1, result.$2));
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

/// Bonus or deduction: amount (in $, 0.01 to 10,000) and a reason, in one
/// sheet (B-166, B-111). Returns the signed cents and the reason.
class AdjustmentSheet extends StatefulWidget {
  const AdjustmentSheet({super.key, required this.name});
  final String name;

  static const maxCents = 1000000;

  @override
  State<AdjustmentSheet> createState() => _AdjustmentSheetState();
}

class _AdjustmentSheetState extends State<AdjustmentSheet> {
  final _form = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _reason = TextEditingController();
  var _sign = 1;

  @override
  void dispose() {
    _amount.dispose();
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, 20, 20, 12 + MediaQuery.viewInsetsOf(context).bottom),
          child: Form(
            key: _form,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, spacing: 12, children: [
              Text('Bonus or deduction for ${widget.name}', style: Theme.of(context).textTheme.titleLarge),
              SegmentedButton<int>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 1, label: Text('Bonus')),
                  ButtonSegment(value: -1, label: Text('Deduction')),
                ],
                selected: {_sign},
                onSelectionChanged: (v) => setState(() => _sign = v.first),
              ),
              TextFormField(
                key: const Key('adjustment-amount'),
                controller: _amount,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
                decoration: const InputDecoration(labelText: 'Amount', prefixText: r'$ ', helperText: r'From $0.01 to $10,000'),
                validator: (v) {
                  final d = double.tryParse((v ?? '').trim());
                  if (d == null || d <= 0) return 'Enter an amount above 0';
                  if ((d * 100).round() > AdjustmentSheet.maxCents) return r'At most $10,000';
                  return null;
                },
              ),
              TextFormField(
                key: const Key('adjustment-reason'),
                controller: _reason,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                    labelText: 'Reason', hintText: _sign > 0 ? 'e.g. Covered extra classes' : 'e.g. Late without notice'),
                validator: (v) => (v ?? '').trim().length < 2 ? 'Write a short reason, so they can see why' : null,
              ),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(
                  onPressed: () {
                    if (!_form.currentState!.validate()) return;
                    Navigator.pop(context, (_sign * (double.parse(_amount.text.trim()) * 100).round(), _reason.text.trim()));
                  },
                  child: const Text('Save'),
                ),
              ),
            ]),
          ),
        ),
      );
}

String payrollCsv(List<PayLine> items) {
  String q(String s) => s.contains(RegExp('[",\n]')) ? '"${s.replaceAll('"', '""')}"' : s;
  return [
    'month,name,role,classes_taken,absences,makeups,base_usd,deduction_usd,adjustment_usd,amount_usd,status',
    for (final l in items)
      [
        fileDate(l.month).substring(0, 7),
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

