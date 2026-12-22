import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/donations_repository.dart';
import '../../shared/async_view.dart';
import '../../shared/text_dialog.dart';
import 'donate_screen.dart' show donationErrorText;

/// Admin: switch donations on, Zakat policy, charity number, causes, totals.
class DonationsAdminScreen extends ConsumerWidget {
  const DonationsAdminScreen({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const DonationsAdminScreen()));

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
        appBar: AppBar(title: const Text('Donations')),
        body: AsyncView(
          value: ref.watch(donationSettingsProvider),
          onRetry: () => ref.invalidate(donationSettingsProvider),
          builder: (s) => ListView(padding: const EdgeInsets.all(12), children: [
            _SettingsCard(key: ValueKey(s), settings: s),
            const SizedBox(height: 12),
            const _CausesSection(),
            const SizedBox(height: 12),
            const _TotalsSection(),
          ]),
        ),
      );
}

String _fundLabel(String fund) => fund == 'zakat' ? 'Zakat' : 'General';

class _SettingsCard extends ConsumerStatefulWidget {
  const _SettingsCard({super.key, required this.settings});
  final DonationSettings settings;

  @override
  ConsumerState<_SettingsCard> createState() => _SettingsCardState();
}

class _SettingsCardState extends ConsumerState<_SettingsCard> {
  late bool _enabled = widget.settings.enabled;
  late bool _zakat = widget.settings.zakatSwitch;
  late final _policy = TextEditingController(text: widget.settings.zakatPolicy);
  late final _charity = TextEditingController(text: widget.settings.charityNumber);
  bool _busy = false;

  @override
  void dispose() {
    _policy.dispose();
    _charity.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final messenger = ScaffoldMessenger.of(context);
    if (_zakat && _policy.text.trim().isEmpty) {
      showMessage(messenger, 'Write the Zakat policy before accepting Zakat.');
      return;
    }
    setState(() => _busy = true);
    try {
      await ref.read(donationsRepositoryProvider).saveSettings(DonationSettings(
            enabled: _enabled,
            zakatSwitch: _zakat,
            zakatPolicy: _policy.text,
            charityNumber: _charity.text,
          ));
      ref.invalidate(donationSettingsProvider);
      ref.invalidate(donationCausesProvider);
      showMessage(messenger, 'Saved.');
    } catch (e) {
      showMessage(messenger, 'Could not save: ${donationErrorText(e)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Accept donations'),
              subtitle: const Text('Shows Donate to parents and staff (not to learners)'),
              value: _enabled,
              onChanged: (v) => setState(() => _enabled = v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('We can accept Zakat'),
              subtitle: const Text('Zakat causes show only with a written policy. Zakat is totalled apart.'),
              value: _zakat,
              onChanged: (v) => setState(() => _zakat = v),
            ),
            if (_zakat)
              TextField(
                controller: _policy,
                minLines: 2,
                maxLines: 5,
                decoration: const InputDecoration(
                  labelText: 'Zakat policy',
                  hintText: 'Who receives Zakat and how it is kept apart',
                ),
              ),
            const SizedBox(height: 8),
            TextField(
              controller: _charity,
              decoration: const InputDecoration(
                labelText: 'Registered charity number (optional)',
                helperText: 'Leave empty if the academy is not a charity: receipts then say "Not tax deductible" and Gift Aid is hidden.',
                helperMaxLines: 3,
              ),
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(onPressed: _busy ? null : _save, child: const Text('Save donation settings')),
            ),
          ]),
        ),
      );
}

class _CausesSection extends ConsumerWidget {
  const _CausesSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: Text('Causes', style: text.titleMedium)),
        TextButton.icon(
          onPressed: () => _edit(context, ref, null),
          icon: const Icon(Icons.add),
          label: const Text('New cause'),
        ),
      ]),
      ...ref.watch(donationCausesProvider).when(
            loading: () => [const LinearProgressIndicator()],
            error: (e, _) => [Text('Could not load causes. ${friendlyError(e)}')],
            data: (list) => [
              if (list.isEmpty) const Padding(padding: EdgeInsets.all(8), child: Text('No causes yet.')),
              for (final c in list)
                Card(
                  child: ListTile(
                    title: Text(c.name),
                    subtitle: Text([
                      if (c.isZakat) 'Zakat',
                      c.active ? 'Open' : 'Closed',
                      if (c.targetCents != null && c.currency != null)
                        '${money(c.raisedCents, c.currency!)} of ${money(c.targetCents!, c.currency!)}',
                    ].join(' · ')),
                    trailing: const Icon(Icons.edit_outlined),
                    onTap: () => _edit(context, ref, c),
                  ),
                ),
            ],
          ),
    ]);
  }

  Future<void> _edit(BuildContext context, WidgetRef ref, DonationCause? cause) async {
    final messenger = ScaffoldMessenger.of(context);
    final result = await showDialog<DonationCause>(context: context, builder: (_) => CauseDialog(cause: cause));
    if (result == null) return;
    try {
      await ref.read(donationsRepositoryProvider).saveCause(result);
      ref.invalidate(donationCausesProvider);
      showMessage(messenger, 'Cause saved.');
    } catch (e) {
      showMessage(messenger, 'Could not save: ${donationErrorText(e)}');
    }
  }
}

/// New or edited cause.
class CauseDialog extends StatefulWidget {
  const CauseDialog({super.key, this.cause});
  final DonationCause? cause;

  @override
  State<CauseDialog> createState() => _CauseDialogState();
}

class _CauseDialogState extends State<CauseDialog> {
  late final _name = TextEditingController(text: widget.cause?.name ?? '');
  late final _description = TextEditingController(text: widget.cause?.description ?? '');
  late final _target = TextEditingController(
      text: widget.cause?.targetCents == null ? '' : (widget.cause!.targetCents! ~/ 100).toString());
  late String _currency = widget.cause?.currency ?? 'GBP';
  late bool _zakat = widget.cause?.isZakat ?? false;
  late bool _active = widget.cause?.active ?? true;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _target.dispose();
    super.dispose();
  }

  void _done() {
    final target = _target.text.trim();
    final whole = target.isEmpty ? null : int.tryParse(target);
    if (_name.text.trim().isEmpty) {
      setState(() => _error = 'Give the cause a name.');
      return;
    }
    if (target.isNotEmpty && (whole == null || whole <= 0)) {
      setState(() => _error = 'The target is a whole number, or leave it empty.');
      return;
    }
    final c = widget.cause;
    Navigator.of(context).pop(DonationCause(
      id: c?.id,
      name: _name.text.trim(),
      description: _description.text.trim(),
      targetCents: whole == null ? null : whole * 100,
      currency: whole == null ? null : _currency,
      isZakat: _zakat,
      active: _active,
      sort: c?.sort ?? 0,
    ));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.cause == null ? 'New cause' : 'Edit cause'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: _name, decoration: const InputDecoration(labelText: 'Name')),
            TextField(controller: _description, maxLines: 3, minLines: 1, decoration: const InputDecoration(labelText: 'Description')),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _target,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Target (optional)'),
                ),
              ),
              const SizedBox(width: 8),
              DropdownButton<String>(
                value: _currency,
                items: [for (final c in donationCurrencies) DropdownMenuItem(value: c, child: Text(c))],
                onChanged: (v) => setState(() => _currency = v ?? 'GBP'),
              ),
            ]),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Zakat cause'),
              value: _zakat,
              onChanged: (v) => setState(() => _zakat = v ?? false),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Open for gifts'),
              value: _active,
              onChanged: (v) => setState(() => _active = v),
            ),
            if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
          FilledButton(onPressed: _done, child: const Text('Save')),
        ],
      );
}

class _TotalsSection extends ConsumerWidget {
  const _TotalsSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final month = DateFormat('MMMM yyyy');
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: Text('Totals', style: text.titleMedium)),
        TextButton.icon(onPressed: () => _copyCsv(context, ref), icon: const Icon(Icons.copy), label: const Text('Copy CSV')),
      ]),
      ...ref.watch(donationTotalsProvider).when(
            loading: () => [const LinearProgressIndicator()],
            error: (e, _) => [Text('Could not load totals. ${friendlyError(e)}')],
            data: (list) {
              if (list.isEmpty) return [const Padding(padding: EdgeInsets.all(8), child: Text('No paid gifts yet.'))];
              // Each fund on its own: Zakat is never added to general gifts.
              final byFund = <String, Map<String, int>>{};
              for (final t in list) {
                final f = byFund.putIfAbsent(t.fund, () => {});
                f[t.currency] = (f[t.currency] ?? 0) + t.totalCents;
              }
              return [
                for (final f in byFund.entries)
                  ListTile(
                    dense: true,
                    title: Text('${_fundLabel(f.key)} fund, all time'),
                    trailing: Text(f.value.entries.map((e) => money(e.value, e.key)).join(' · '), style: text.titleSmall),
                  ),
                const Divider(),
                for (final t in list)
                  ListTile(
                    dense: true,
                    title: Text('${t.causeName} · ${_fundLabel(t.fund)}'),
                    subtitle: Text('${month.format(t.month)} · ${t.gifts} ${t.gifts == 1 ? 'gift' : 'gifts'}'),
                    trailing: Text(money(t.totalCents, t.currency)),
                  ),
              ];
            },
          ),
    ]);
  }

  Future<void> _copyCsv(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final gifts = await ref.read(allDonationsProvider.future);
      await Clipboard.setData(ClipboardData(text: donationsCsv(gifts)));
      showMessage(messenger, 'Copied ${gifts.length} gifts as CSV.');
    } catch (e) {
      showMessage(messenger, 'Could not copy: ${donationErrorText(e)}');
    }
  }
}

/// Every gift, one row each, for a spreadsheet.
String donationsCsv(List<Donation> gifts) {
  String cell(Object? v) {
    final s = '${v ?? ''}';
    return s.contains(RegExp(r'[",\n]')) ? '"${s.replaceAll('"', '""')}"' : s;
  }

  final rows = [
    ['receipt', 'date', 'donor', 'anonymous', 'cause', 'fund', 'amount', 'currency', 'monthly', 'gift_aid', 'status'],
    for (final d in gifts)
      [
        d.receiptNo,
        DateFormat('yyyy-MM-dd').format((d.paidAt ?? d.createdAt).toLocal()),
        d.donorName,
        d.anonymous ? 'yes' : 'no',
        d.causeName,
        d.fund,
        (d.amountCents / 100).toStringAsFixed(2),
        d.currency,
        d.recurring ? 'yes' : 'no',
        d.giftAid ? 'yes' : 'no',
        d.status,
      ],
  ];
  return rows.map((r) => r.map(cell).join(',')).join('\n');
}
