import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/clock.dart';
import '../../core/formats.dart';
import '../../core/theme.dart';
import '../../data/donations_repository.dart';
import '../../shared/async_view.dart';
import '../../shared/donation_receipt_pdf.dart';
import '../../shared/info_button.dart';
import '../../shared/report_pdf.dart' show pdfName, sharePdf;
import '../../shared/text_dialog.dart';
import 'donate_screen.dart' show donationErrorText, donationStatusLabel, fundIcon;

/// Admin: funds, gifts (filters, totals, CSV, receipts), monthly gifts, and
/// settings (donations on, Zakat, charity number, payment gateways).
class DonationsAdminScreen extends ConsumerWidget {
  const DonationsAdminScreen({super.key, this.initialTab = 0});
  final int initialTab;

  static Future<void> open(BuildContext context, {int tab = 0}) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => DonationsAdminScreen(initialTab: tab)));

  @override
  Widget build(BuildContext context, WidgetRef ref) => DefaultTabController(
        length: 4,
        initialIndex: initialTab,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Donations'),
            bottom: const TabBar(
              // Four short labels fit a 360 px phone with tighter padding.
              labelPadding: EdgeInsets.symmetric(horizontal: 4),
              tabs: [Tab(text: 'Funds'), Tab(text: 'Gifts'), Tab(text: 'Monthly'), Tab(text: 'Settings')],
            ),
          ),
          body: const TabBarView(children: [_FundsTab(), _GiftsTab(), _MonthlyTab(), _SettingsTab()]),
        ),
      );
}

String _fundLabel(String fund) => fund == 'zakat' ? 'Zakat' : 'General';

// ================================================================ funds
class _FundsTab extends ConsumerWidget {
  const _FundsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(donationSettingsProvider).value;
    return AsyncView(
      value: ref.watch(donationCausesProvider),
      onRetry: () => ref.invalidate(donationCausesProvider),
      builder: (all) {
        final live = all.where((c) => !c.archived).toList();
        final archived = all.where((c) => c.archived).toList();
        return GutterList(children: [
          Row(children: [
            Expanded(child: Text('Funds on the Donate page', style: Theme.of(context).textTheme.titleLarge)),
            TextButton.icon(
              key: const ValueKey('new-fund'),
              onPressed: () => _edit(context, ref, null),
              icon: const Icon(Icons.add),
              label: const Text('New fund'),
            ),
          ]),
          if (live.isEmpty) const Padding(padding: EdgeInsets.all(8), child: Text('No funds yet.')),
          for (var i = 0; i < live.length; i++)
            _FundRow(
              fund: live[i],
              status: _status(live[i], settings),
              onTap: () => _edit(context, ref, live[i]),
              onUp: i == 0 ? null : () => _move(context, ref, live, i, -1),
              onDown: i == live.length - 1 ? null : () => _move(context, ref, live, i, 1),
            ),
          if (archived.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text('Archived', style: Theme.of(context).textTheme.titleMedium),
            for (final f in archived)
              Card(
                child: ListTile(
                  leading: Icon(fundIcon(f.icon)),
                  title: Text(f.name),
                  subtitle: const Text('Not on the Donate page. Gifts and totals are kept.'),
                  trailing: TextButton(
                    onPressed: () => _archive(context, ref, f, false),
                    child: const Text('Restore'),
                  ),
                ),
              ),
          ],
        ]);
      },
    );
  }

  (String, PillTone) _status(DonationCause c, DonationSettings? s) {
    if (!c.active) return ('Closed', PillTone.neutral);
    if (c.isZakat && !(s?.zakatEnabled ?? false)) return ('Hidden until Zakat is on', PillTone.warn);
    return ('Open', PillTone.good);
  }

  Future<void> _move(BuildContext context, WidgetRef ref, List<DonationCause> live, int i, int by) async {
    final messenger = ScaffoldMessenger.of(context);
    final ids = [for (final c in live) c.id!];
    final id = ids.removeAt(i);
    ids.insert(i + by, id);
    try {
      await ref.read(donationsRepositoryProvider).orderCauses(ids);
      ref.invalidate(donationCausesProvider);
      ref.invalidate(donationCatalogProvider);
    } catch (e) {
      showMessage(messenger, 'Could not move it: ${donationErrorText(e)}');
    }
  }

  Future<void> _edit(BuildContext context, WidgetRef ref, DonationCause? fund) async {
    final messenger = ScaffoldMessenger.of(context);
    final result = await Navigator.of(context).push<_FundEdit>(
      MaterialPageRoute(builder: (_) => FundEditorScreen(fund: fund)),
    );
    if (result == null) return;
    try {
      if (result.archive) {
        await ref.read(donationsRepositoryProvider).archiveCause(fund!.id!, true);
      } else {
        await ref.read(donationsRepositoryProvider).saveCause(result.fund!);
      }
      ref.invalidate(donationCausesProvider);
      ref.invalidate(donationCatalogProvider);
      showMessage(messenger, result.archive ? 'Fund archived.' : 'Fund saved.');
    } catch (e) {
      showMessage(messenger, 'Could not save: ${donationErrorText(e)}');
    }
  }

  Future<void> _archive(BuildContext context, WidgetRef ref, DonationCause f, bool archived) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(donationsRepositoryProvider).archiveCause(f.id!, archived);
      ref.invalidate(donationCausesProvider);
      ref.invalidate(donationCatalogProvider);
      showMessage(messenger, archived ? 'Fund archived.' : 'Fund restored.');
    } catch (e) {
      showMessage(messenger, 'Could not change it: ${donationErrorText(e)}');
    }
  }
}

class _FundRow extends StatelessWidget {
  const _FundRow({required this.fund, required this.status, required this.onTap, this.onUp, this.onDown});
  final DonationCause fund;
  final (String, PillTone) status;
  final VoidCallback onTap;
  final VoidCallback? onUp;
  final VoidCallback? onDown;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final target = fund.targetCents;
    return Card(
      key: ValueKey('admin-fund-${fund.id}'),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
          child: Row(children: [
            Icon(fundIcon(fund.icon), color: RattilColors.ink),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(fund.name, style: text.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
                const SizedBox(height: 4),
                Wrap(spacing: 6, runSpacing: 4, children: [
                  StatusPill(status.$1, tone: status.$2),
                  if (fund.isZakat) const StatusPill('Zakat'),
                  if (fund.currencies.isNotEmpty) StatusPill(fund.currencies.join(' ')),
                ]),
                if (target != null && fund.currency != null) ...[
                  const SizedBox(height: 4),
                  Text('${giftMoney(fund.raisedCents, fund.currency!)} raised of ${giftMoney(target, fund.currency!)}',
                      style: text.bodySmall),
                ],
              ]),
            ),
            Column(mainAxisSize: MainAxisSize.min, children: [
              IconButton(
                  tooltip: 'Move up',
                  visualDensity: VisualDensity.compact,
                  onPressed: onUp,
                  icon: const Icon(Icons.keyboard_arrow_up)),
              IconButton(
                  tooltip: 'Move down',
                  visualDensity: VisualDensity.compact,
                  onPressed: onDown,
                  icon: const Icon(Icons.keyboard_arrow_down)),
            ]),
          ]),
        ),
      ),
    );
  }
}

class _FundEdit {
  const _FundEdit.save(this.fund) : archive = false;
  const _FundEdit.archive()
      : fund = null,
        archive = true;
  final DonationCause? fund;
  final bool archive;
}

/// Whole amounts typed as "10, 25, 50" -> minor units; null if not valid.
List<int>? parseSuggested(String text) {
  final parts = text.split(RegExp(r'[,\s]+')).where((p) => p.isNotEmpty).toList();
  final out = <int>[];
  for (final p in parts) {
    final n = int.tryParse(p);
    if (n == null || n <= 0) return null;
    out.add(n * 100);
  }
  return out.length > 6 ? null : out;
}

/// New or edited fund.
class FundEditorScreen extends StatefulWidget {
  const FundEditorScreen({super.key, this.fund});
  final DonationCause? fund;

  @override
  State<FundEditorScreen> createState() => _FundEditorScreenState();
}

class _FundEditorScreenState extends State<FundEditorScreen> {
  late final DonationCause? f = widget.fund;
  late final _name = TextEditingController(text: f?.name ?? '');
  late final _line = TextEditingController(text: f?.description ?? '');
  late final _impact = TextEditingController(text: f?.impactLine ?? '');
  late final _target = TextEditingController(text: f?.targetCents == null ? '' : (f!.targetCents! ~/ 100).toString());
  late final Map<String, TextEditingController> _amounts = {
    for (final c in donationCurrencies)
      c: TextEditingController(text: (f?.suggestedAmounts[c] ?? const []).map((a) => a ~/ 100).join(', ')),
  };
  late String _icon = f?.icon ?? 'heart';
  late String _targetCurrency = f?.currency ?? 'GBP';
  late final Set<String> _currencies = {...?f?.currencies};
  late final Set<String> _gateways = {...?f?.gateways};
  late bool _zakat = f?.isZakat ?? false;
  late bool _active = f?.active ?? true;
  String? _error;

  @override
  void dispose() {
    for (final c in [_name, _line, _impact, _target, ..._amounts.values]) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    final target = _target.text.trim();
    final whole = target.isEmpty ? null : int.tryParse(target);
    String? error;
    final suggested = <String, List<int>>{};
    for (final e in _amounts.entries) {
      final parsed = parseSuggested(e.value.text);
      if (parsed == null) {
        error = 'Suggested amounts in ${e.key}: up to 6 whole amounts, for example 10, 25, 50.';
        break;
      }
      if (parsed.isNotEmpty) suggested[e.key] = parsed;
    }
    if (_name.text.trim().isEmpty) error = 'Give the fund a name.';
    if (target.isNotEmpty && (whole == null || whole <= 0)) error = 'The target is a whole number, or leave it empty.';
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.of(context).pop(_FundEdit.save(DonationCause(
      id: f?.id,
      name: _name.text.trim(),
      description: _line.text.trim(),
      icon: _icon,
      impactLine: _impact.text.trim(),
      suggestedAmounts: suggested,
      currencies: [for (final c in donationCurrencies) if (_currencies.contains(c)) c],
      gateways: [for (final g in [stripeGateway, pkGateway]) if (_gateways.contains(g)) g],
      targetCents: whole == null ? null : whole * 100,
      currency: whole == null ? null : _targetCurrency,
      isZakat: _zakat,
      active: _active,
      sort: f?.sort ?? 0,
    )));
  }

  Future<void> _archive() async {
    final navigator = Navigator.of(context);
    final ok = await confirmAction(context,
        title: 'Archive this fund?',
        message: 'It leaves the Donate page. Its gifts, receipts and totals are kept, and you can restore it.',
        confirm: 'Archive');
    if (ok) navigator.pop(const _FundEdit.archive());
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: Text(f == null ? 'New fund' : 'Edit fund')),
      body: Column(children: [
        Expanded(
          child: GutterList(children: [
            TextField(controller: _name, maxLength: 80, decoration: const InputDecoration(labelText: 'Name')),
            TextField(
              controller: _line,
              maxLength: 60,
              decoration: const InputDecoration(labelText: 'Short line', hintText: 'For example Clean water for a family'),
            ),
            const SizedBox(height: 8),
            Text('Icon', style: text.titleSmall),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final i in fundIcons)
                ChoiceChip(
                  key: ValueKey('icon-$i'),
                  label: Icon(fundIcon(i), size: 20, color: _icon == i ? Colors.white : RattilColors.ink),
                  selected: _icon == i,
                  onSelected: (_) => setState(() => _icon = i),
                ),
            ]),
            const SizedBox(height: 8),
            TextField(
              controller: _impact,
              maxLength: 120,
              decoration: const InputDecoration(
                labelText: 'Impact line (optional)',
                helperText: 'Shown under the fund. Only what the academy can stand behind.',
                helperMaxLines: 2,
              ),
            ),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: Text('Suggested amounts', style: text.titleSmall)),
              const InfoButton(
                title: 'Suggested amounts',
                text: 'Whole amounts separated by commas, up to six per currency. Leave a currency empty to use '
                    '10, 25, 50, 100 (or Rs 1,000, 2,500, 5,000, 10,000 in PKR).',
              ),
            ]),
            for (final c in donationCurrencies)
              TextField(
                key: ValueKey('suggested-$c'),
                controller: _amounts[c],
                keyboardType: TextInputType.text,
                decoration: InputDecoration(labelText: 'In $c', hintText: c == 'PKR' ? '1000, 2500, 5000' : '10, 25, 50'),
              ),
            const SizedBox(height: 12),
            Text('Currencies it takes', style: text.titleSmall),
            Text(_currencies.isEmpty ? 'All' : 'Only the ones ticked', style: text.bodySmall),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final c in donationCurrencies)
                FilterChip(
                  key: ValueKey('takes-$c'),
                  label: Text(c),
                  selected: _currencies.contains(c),
                  onSelected: (v) => setState(() => v ? _currencies.add(c) : _currencies.remove(c)),
                ),
            ]),
            const SizedBox(height: 12),
            Text('Payment gateways', style: text.titleSmall),
            Text(_gateways.isEmpty ? 'All' : 'Only the ones ticked', style: text.bodySmall),
            Wrap(spacing: 6, runSpacing: 6, children: [
              for (final g in [stripeGateway, pkGateway])
                FilterChip(
                  key: ValueKey('gateway-$g'),
                  label: Text(gatewayLabel(g)),
                  selected: _gateways.contains(g),
                  onSelected: (v) => setState(() => v ? _gateways.add(g) : _gateways.remove(g)),
                ),
            ]),
            const SizedBox(height: 12),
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
                value: _targetCurrency,
                items: [for (final c in donationCurrencies) DropdownMenuItem(value: c, child: Text(c))],
                onChanged: (v) => setState(() => _targetCurrency = v ?? 'GBP'),
              ),
            ]),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Zakat fund'),
              subtitle: const Text('Shown only with a Zakat policy. Totalled apart.'),
              value: _zakat,
              onChanged: (v) => setState(() => _zakat = v ?? false),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Open for gifts'),
              value: _active,
              onChanged: (v) => setState(() => _active = v),
            ),
            if (f != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const ValueKey('archive-fund'),
                  onPressed: _archive,
                  icon: const Icon(Icons.archive_outlined),
                  label: const Text('Archive'),
                ),
              ),
            if (_error != null) Text(_error!, style: const TextStyle(color: RattilColors.bad)),
          ]),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(pageGutter, 8, pageGutter, 12),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(key: const ValueKey('save-fund'), onPressed: _save, child: const Text('Save')),
            ),
          ),
        ),
      ]),
    );
  }
}

// ================================================================ gifts
/// The Admin's filters on the gifts list.
class DonationFilter {
  const DonationFilter({this.fund, this.currency, this.gateway, this.status, this.since});
  final String? fund; // cause name
  final String? currency;
  final String? gateway;
  final String? status;
  final DateTime? since;

  bool matches(Donation d) =>
      (fund == null || d.causeName == fund) &&
      (currency == null || d.currency == currency) &&
      (gateway == null || d.gateway == gateway) &&
      (status == null || d.status == status) &&
      (since == null || !(d.paidAt ?? d.createdAt).isBefore(since!));

  DonationFilter copy({
    String? Function()? fund,
    String? Function()? currency,
    String? Function()? gateway,
    String? Function()? status,
    DateTime? Function()? since,
  }) =>
      DonationFilter(
        fund: fund == null ? this.fund : fund(),
        currency: currency == null ? this.currency : currency(),
        gateway: gateway == null ? this.gateway : gateway(),
        status: status == null ? this.status : status(),
        since: since == null ? this.since : since(),
      );
}

/// Paid totals per fund and currency, and per month and currency. Zakat is
/// its own fund, never added to general gifts.
({Map<String, Map<String, int>> byFund, Map<DateTime, Map<String, int>> byMonth}) donationTotalsOf(List<Donation> gifts) {
  final byFund = <String, Map<String, int>>{};
  final byMonth = <DateTime, Map<String, int>>{};
  for (final d in gifts.where((d) => d.isPaid)) {
    final f = byFund.putIfAbsent('${d.causeName}${d.isZakat ? ' (Zakat)' : ''}', () => {});
    f[d.currency] = (f[d.currency] ?? 0) + d.amountCents;
    final when = (d.paidAt ?? d.createdAt).toLocal();
    final m = byMonth.putIfAbsent(DateTime(when.year, when.month), () => {});
    m[d.currency] = (m[d.currency] ?? 0) + d.amountCents;
  }
  return (byFund: byFund, byMonth: byMonth);
}

String _sums(Map<String, int> byCurrency) => byCurrency.entries.map((e) => giftMoney(e.value, e.key)).join(' · ');

class _GiftsTab extends ConsumerStatefulWidget {
  const _GiftsTab();

  @override
  ConsumerState<_GiftsTab> createState() => _GiftsTabState();
}

class _GiftsTabState extends ConsumerState<_GiftsTab> {
  DonationFilter _filter = const DonationFilter();
  String _period = 'All time';

  DateTime? _since(String period) {
    final now = clock.now();
    return switch (period) {
      'This month' => DateTime(now.year, now.month),
      'Last 3 months' => DateTime(now.year, now.month - 2),
      'This year' => DateTime(now.year),
      _ => null,
    };
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return AsyncView(
      value: ref.watch(allDonationsProvider),
      onRetry: () => ref.invalidate(allDonationsProvider),
      builder: (all) {
        final shown = all.where(_filter.matches).toList();
        final totals = donationTotalsOf(shown);
        final funds = {for (final d in all) d.causeName}.toList()..sort();
        Widget pick<T>(String label, String key, T? value, List<(T?, String)> options, void Function(T?) set) =>
            DropdownButton<T?>(
              key: ValueKey('filter-$key'),
              value: value,
              isDense: true,
              hint: Text(label),
              items: [for (final (v, l) in options) DropdownMenuItem<T?>(value: v, child: Text(l))],
              onChanged: (v) => setState(() => set(v)),
            );
        return GutterList(children: [
          Wrap(spacing: 12, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
            pick<String>('Fund', 'fund', _filter.fund, [(null, 'All funds'), for (final f in funds) (f, f)],
                (v) => _filter = _filter.copy(fund: () => v)),
            pick<String>('Currency', 'currency', _filter.currency,
                [(null, 'All currencies'), for (final c in donationCurrencies) (c, c)],
                (v) => _filter = _filter.copy(currency: () => v)),
            pick<String>('Gateway', 'gateway', _filter.gateway,
                [(null, 'All gateways'), (stripeGateway, 'Stripe'), (pkGateway, 'Safepay')],
                (v) => _filter = _filter.copy(gateway: () => v)),
            pick<String>('Status', 'status', _filter.status,
                [(null, 'Any status'), for (final s in ['paid', 'pending', 'failed', 'refunded']) (s, donationStatusLabel(s))],
                (v) => _filter = _filter.copy(status: () => v)),
            pick<String>('When', 'when', _period,
                [for (final p in ['All time', 'This month', 'Last 3 months', 'This year']) (p, p)], (v) {
              _period = v ?? 'All time';
              _filter = _filter.copy(since: () => _since(_period));
            }),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: Text('Totals (paid)', style: text.titleLarge)),
            TextButton.icon(
              key: const ValueKey('copy-csv'),
              onPressed: () => _copyCsv(shown),
              icon: const Icon(Icons.copy),
              label: const Text('Copy CSV'),
            ),
          ]),
          if (totals.byFund.isEmpty) const Padding(padding: EdgeInsets.all(8), child: Text('No paid gifts yet.')),
          if (totals.byFund.isNotEmpty)
            Card(
              child: Column(children: [
                for (final e in totals.byFund.entries)
                  ListTile(dense: true, title: Text(e.key), trailing: Text(_sums(e.value), style: text.titleSmall)),
                const Divider(height: 1),
                for (final e in totals.byMonth.entries.toList()..sort((a, b) => b.key.compareTo(a.key)))
                  ListTile(dense: true, title: Text(monthYear(e.key)), trailing: Text(_sums(e.value))),
              ]),
            ),
          const SizedBox(height: 8),
          Text(plural(shown.length, 'gift'), style: text.titleMedium),
          for (final d in shown)
            Card(
              child: ListTile(
                key: ValueKey('gift-${d.id}'),
                title: Text('${giftMoney(d.amountCents, d.currency)} · ${d.causeName}', maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text([
                  shortDate(d.paidAt ?? d.createdAt, year: true),
                  d.anonymous ? 'Anonymous' : (d.donorName.isEmpty ? (d.guest ? 'Guest' : 'Donor') : d.donorName),
                  if (d.gateway == pkGateway) 'Safepay',
                  if (d.recurring) 'Monthly',
                ].join(' · ')),
                trailing: StatusPill(donationStatusLabel(d.status), tone: _tone(d.status)),
                onTap: () => _detail(context, d),
              ),
            ),
        ]);
      },
    );
  }

  Future<void> _copyCsv(List<Donation> gifts) async {
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: donationsCsv(gifts)));
    showMessage(messenger, 'Copied ${plural(gifts.length, 'gift')} as CSV.');
  }

  Future<void> _detail(BuildContext context, Donation d) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (c) => DonationDetailSheet(donation: d),
      );
}

PillTone _tone(String status) => switch (status) {
      'paid' => PillTone.good,
      'failed' => PillTone.bad,
      'refunded' => PillTone.warn,
      _ => PillTone.neutral,
    };

/// One gift: its receipt, Gift Aid and what the gateway reported.
class DonationDetailSheet extends ConsumerWidget {
  const DonationDetailSheet({super.key, required this.donation});
  final Donation donation;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = donation;
    final text = Theme.of(context).textTheme;
    final settings = ref.watch(donationSettingsProvider).value;
    final rows = <(String, String)>[
      ('Receipt', d.receiptNo ?? 'Not paid yet'),
      ('Date', dateTime(d.paidAt ?? d.createdAt, year: true)),
      ('Donor', d.donorName.isEmpty ? (d.guest ? 'Guest' : '-') : d.donorName),
      if (d.receiptEmail != null) ('Receipt email', d.receiptEmail!),
      if (d.anonymous) ('Shown as', 'Anonymous'),
      if (d.inNameOf != null) ('In the name of', d.inNameOf!),
      ('Cause', '${d.causeName} · ${_fundLabel(d.fund)} fund'),
      ('Amount', giftMoney(d.amountCents, d.currency)),
      ('How often', d.recurring ? (d.monthlyEnded ? 'Monthly, stopped' : 'Monthly') : 'One-off'),
      ('Paid through', gatewayLabel(d.gateway)),
      ('Status', donationStatusLabel(d.status)),
      if (d.status == 'refunded') ('Refund', 'Reported by ${gatewayLabel(d.gateway)}'),
      if (d.providerStatus != null && d.providerStatus != d.status) ('Gateway says', d.providerStatus!),
      if (settings?.isCharity ?? false)
        ('Gift Aid', d.giftAid ? 'Declared${d.giftAidPostcode == null ? '' : ' · ${d.giftAidPostcode}'}' : 'Not declared'),
      if (d.giftAid && d.giftAidAddress != null) ('Home address', d.giftAidAddress!),
      if (d.message != null) ('Message', d.message!),
    ];
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(pageGutter, 0, pageGutter, 16),
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Gift', style: text.titleLarge),
            const SizedBox(height: 8),
            for (final (k, v) in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  SizedBox(width: 116, child: Text(k, style: text.bodySmall)),
                  Expanded(child: Text(v)),
                ]),
              ),
            const SizedBox(height: 8),
            if (d.isPaid || d.status == 'refunded')
              OutlinedButton.icon(
                onPressed: () async {
                  final s = await ref.read(donationSettingsProvider.future);
                  if (!context.mounted) return;
                  await sharePdf(context, () => donationReceiptPdf(d, s), pdfName('Receipt', d.receiptNo ?? 'gift', d.paidAt ?? d.createdAt));
                },
                icon: const Icon(Icons.receipt_long_outlined),
                label: const Text('Receipt'),
              ),
          ]),
        ),
      ),
    );
  }
}

// ================================================================ monthly
class _MonthlyTab extends ConsumerWidget {
  const _MonthlyTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) => AsyncView(
        value: ref.watch(allDonationsProvider),
        onRetry: () => ref.invalidate(allDonationsProvider),
        builder: (all) {
          final series = all.where((d) => d.recurring && d.parentId == null).toList()
            ..sort((a, b) => (a.monthlyEnded ? 1 : 0).compareTo(b.monthlyEnded ? 1 : 0));
          return GutterList(children: [
            Text('Monthly gifts', style: Theme.of(context).textTheme.titleLarge),
            if (series.isEmpty) const Padding(padding: EdgeInsets.all(8), child: Text('No monthly gifts yet.')),
            for (final d in series)
              Card(
                child: ListTile(
                  title: Text('${giftMoney(d.amountCents, d.currency)} a month · ${d.causeName}',
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                  subtitle: Text('${d.anonymous ? 'Anonymous' : d.donorName} · since ${shortDate(d.createdAt, year: true)}'),
                  trailing: d.canStopMonthly
                      ? TextButton(
                          key: ValueKey('admin-stop-${d.id}'),
                          onPressed: () => _stop(context, ref, d),
                          child: const Text('Stop'),
                        )
                      : StatusPill(d.monthlyEnded ? 'Stopped' : donationStatusLabel(d.status)),
                ),
              ),
          ]);
        },
      );

  Future<void> _stop(BuildContext context, WidgetRef ref, Donation d) async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await confirmAction(context,
        title: 'Stop this monthly gift?',
        message: 'No more months are taken for ${giftMoney(d.amountCents, d.currency)} to ${d.causeName}. '
            'Earlier gifts and receipts stay. Tell the donor.',
        confirm: 'Stop gift');
    if (!ok) return;
    try {
      await ref.read(donationsRepositoryProvider).stopMonthly(d.id);
      ref.invalidate(allDonationsProvider);
      showMessage(messenger, 'Monthly gift stopped.');
    } catch (e) {
      showMessage(messenger, 'Could not stop it: ${donationErrorText(e)}');
    }
  }
}

// ================================================================ settings
class _SettingsTab extends ConsumerWidget {
  const _SettingsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) => AsyncView(
        value: ref.watch(donationSettingsProvider),
        onRetry: () => ref.invalidate(donationSettingsProvider),
        builder: (s) => GutterList(children: [
          _SettingsCard(key: ValueKey(s), settings: s),
          const SizedBox(height: 16),
          const PaymentSettingsSection(),
        ]),
      );
}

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
      ref.invalidate(donationCatalogProvider);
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
              subtitle: const Text('Shows Donate to guests, families and staff (not to learners)'),
              value: _enabled,
              onChanged: (v) => setState(() => _enabled = v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('We can accept Zakat'),
              subtitle: const Text('Zakat funds show only with a written policy. Zakat is totalled apart.'),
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

/// Payment settings: which gateway is on, test or live, whether its keys are
/// set (never the keys), a connection test, and routing by country.
class PaymentSettingsSection extends ConsumerStatefulWidget {
  const PaymentSettingsSection({super.key});

  @override
  ConsumerState<PaymentSettingsSection> createState() => _PaymentSettingsSectionState();
}

class _PaymentSettingsSectionState extends ConsumerState<PaymentSettingsSection> {
  final Map<String, GatewayKeyStatus> _tested = {};
  String? _testing;

  Future<void> _set(GatewaySetting g, {bool? enabled, String? mode}) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(donationsRepositoryProvider).setGateway(g.id, enabled: enabled ?? g.enabled, mode: mode ?? g.mode);
      ref.invalidate(paymentSettingsProvider);
      ref.invalidate(donationCatalogProvider);
    } catch (e) {
      showMessage(messenger, 'Could not save: ${donationErrorText(e)}');
    }
  }

  Future<void> _test(String id) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _testing = id);
    try {
      final all = await ref.read(donationsRepositoryProvider).keyStatus(test: id);
      final s = all.where((x) => x.id == id).firstOrNull;
      if (s != null && mounted) setState(() => _tested[id] = s);
    } catch (e) {
      showMessage(messenger, 'Could not test: ${donationErrorText(e)}');
    } finally {
      if (mounted) setState(() => _testing = null);
    }
  }

  Future<void> _addRoute() async {
    final messenger = ScaffoldMessenger.of(context);
    final result = await showDialog<(String, String)>(context: context, builder: (_) => const _RouteDialog());
    if (result == null) return;
    try {
      await ref.read(donationsRepositoryProvider).setRoute(result.$1, result.$2);
      ref.invalidate(paymentSettingsProvider);
      ref.invalidate(donationCatalogProvider);
    } catch (e) {
      showMessage(messenger, 'Could not save: ${donationErrorText(e)}');
    }
  }

  Future<void> _removeRoute(String country) async {
    await ref.read(donationsRepositoryProvider).setRoute(country, null);
    ref.invalidate(paymentSettingsProvider);
    ref.invalidate(donationCatalogProvider);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final keys = {for (final k in ref.watch(gatewayKeyStatusProvider).value ?? const <GatewayKeyStatus>[]) k.id: k};
    return AsyncView(
      value: ref.watch(paymentSettingsProvider),
      onRetry: () => ref.invalidate(paymentSettingsProvider),
      builder: (p) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text('Payment settings', style: text.titleLarge)),
          const InfoButton(
            title: 'Payment settings',
            text: 'Keys are never stored in the app or the database. The owner sets them as Supabase function '
                'secrets; this page only shows whether each one is set. PKR gifts go through Safepay and are '
                'one-off only; every other currency goes through Stripe.',
          ),
        ]),
        for (final g in p.gateways)
          Card(
            key: ValueKey('gateway-card-${g.id}'),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(g.name, style: text.titleMedium),
                      Text(g.currencies.join(', '), style: text.bodySmall),
                    ]),
                  ),
                  Switch(key: ValueKey('gateway-on-${g.id}'), value: g.enabled, onChanged: (v) => _set(g, enabled: v)),
                ]),
                const SizedBox(height: 8),
                SegmentedButton<String>(
                  key: ValueKey('gateway-mode-${g.id}'),
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: 'test', label: Text('Test')),
                    ButtonSegment(value: 'live', label: Text('Live')),
                  ],
                  selected: {g.mode},
                  onSelectionChanged: (v) => _set(g, mode: v.first),
                ),
                const SizedBox(height: 8),
                _KeyLine(status: _tested[g.id] ?? keys[g.id]),
                const SizedBox(height: 8),
                Row(children: [
                  OutlinedButton(
                    key: ValueKey('test-${g.id}'),
                    onPressed: _testing == null ? () => _test(g.id) : null,
                    child: Text(_testing == g.id ? 'Testing...' : 'Test connection'),
                  ),
                ]),
                if (_tested[g.id]?.testDetail != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    _tested[g.id]!.testDetail!,
                    style: text.bodySmall?.copyWith(color: _tested[g.id]!.testOk == true ? RattilColors.good : RattilColors.bad),
                  ),
                ],
              ]),
            ),
          ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: Text('Routing by country', style: text.titleMedium)),
          TextButton.icon(
            key: const ValueKey('add-route'),
            onPressed: _addRoute,
            icon: const Icon(Icons.add),
            label: const Text('Add'),
          ),
        ]),
        Text('Pakistan uses Safepay and everyone else Stripe, unless you choose here.', style: text.bodySmall),
        for (final e in p.routes.entries)
          Card(
            child: ListTile(
              title: Text('${e.key} → ${gatewayLabel(e.value)}'),
              trailing: IconButton(
                tooltip: 'Remove',
                icon: const Icon(Icons.close),
                onPressed: () => _removeRoute(e.key),
              ),
            ),
          ),
      ]),
    );
  }
}

class _KeyLine extends StatelessWidget {
  const _KeyLine({required this.status});
  final GatewayKeyStatus? status;

  @override
  Widget build(BuildContext context) {
    final s = status;
    final text = Theme.of(context).textTheme;
    if (s == null) return Text('Key status: checking...', style: text.bodySmall);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(spacing: 6, runSpacing: 4, children: [
        StatusPill(s.keySet ? 'Key set ✓' : 'Key not set', tone: s.keySet ? PillTone.good : PillTone.warn),
        if (s.keyMode != null) StatusPill('Key is ${s.keyMode}'),
      ]),
      if (s.webhookUrl != null) ...[
        const SizedBox(height: 4),
        SelectableText('Webhook: ${s.webhookUrl}', style: text.bodySmall),
      ],
    ]);
  }
}

class _RouteDialog extends StatefulWidget {
  const _RouteDialog();

  @override
  State<_RouteDialog> createState() => _RouteDialogState();
}

class _RouteDialogState extends State<_RouteDialog> {
  final _country = TextEditingController();
  String _gateway = stripeGateway;
  String? _error;

  @override
  void dispose() {
    _country.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Route a country'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            key: const ValueKey('route-country'),
            controller: _country,
            maxLength: 2,
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(labelText: 'Country code', hintText: 'For example PK'),
          ),
          DropdownButton<String>(
            value: _gateway,
            isExpanded: true,
            items: [for (final g in [stripeGateway, pkGateway]) DropdownMenuItem(value: g, child: Text(gatewayLabel(g)))],
            onChanged: (v) => setState(() => _gateway = v ?? stripeGateway),
          ),
          if (_error != null) Text(_error!, style: const TextStyle(color: RattilColors.bad)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              final code = _country.text.trim().toUpperCase();
              if (!RegExp(r'^[A-Z]{2}$').hasMatch(code)) {
                setState(() => _error = 'Use the two-letter country code.');
                return;
              }
              Navigator.of(context).pop((code, _gateway));
            },
            child: const Text('Save'),
          ),
        ],
      );
}

/// Every gift, one row each, for a spreadsheet. A cell that a spreadsheet
/// would run as a formula (=, +, -, @) starts with ' (B-077).
String donationsCsv(List<Donation> gifts) {
  String cell(Object? v) {
    var s = '${v ?? ''}';
    if (s.isNotEmpty && '=+-@'.contains(s[0])) s = "'$s";
    return s.contains(RegExp(r'[",\n]')) ? '"${s.replaceAll('"', '""')}"' : s;
  }

  final rows = [
    [
      'receipt', 'date', 'donor', 'anonymous', 'cause', 'fund', 'amount', 'currency', 'monthly', 'gift_aid', 'status',
      'gateway', 'in_name_of', 'gift_aid_name', 'gift_aid_postcode',
    ],
    for (final d in gifts)
      [
        d.receiptNo,
        fileDate(d.paidAt ?? d.createdAt),
        d.donorName,
        d.anonymous ? 'yes' : 'no',
        d.causeName,
        d.fund,
        (d.amountCents / 100).toStringAsFixed(2),
        d.currency,
        d.recurring ? 'yes' : 'no',
        d.giftAid ? 'yes' : 'no',
        d.status,
        d.gateway,
        d.inNameOf,
        d.giftAidName,
        d.giftAidPostcode,
      ],
  ];
  return rows.map((r) => r.map(cell).join(',')).join('\n');
}
