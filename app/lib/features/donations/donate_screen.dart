import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config.dart';
import '../../core/session.dart';
import '../../data/donations_repository.dart';
import '../../shared/async_view.dart';
import '../../shared/donation_receipt_pdf.dart';
import '../../shared/report_pdf.dart' show pdfName, sharePdf;
import '../../shared/text_dialog.dart';

String donationErrorText(Object e) => switch (e) {
      PostgrestException(:final message) => message,
      FunctionException(:final details) => '${(details as Map?)?['error'] ?? 'Could not start the payment. Try again.'}',
      StateError(:final message) => message,
      _ => 'Something went wrong. Please try again.',
    };

/// App bar button that opens Donate, shown only while donations are on.
/// Not shown to learners (children) or inside a parent's Learner view.
class DonateAction extends ConsumerWidget {
  const DonateAction({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(donationsEnabledProvider)) return const SizedBox.shrink();
    return IconButton(
      tooltip: 'Donate',
      icon: const Icon(Icons.volunteer_activism_outlined),
      onPressed: () => DonateScreen.open(context),
    );
  }
}

/// Card for the parent's Account tab.
class DonateCard extends ConsumerWidget {
  const DonateCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(donationsEnabledProvider)) return const SizedBox.shrink();
    return Card(
      child: ListTile(
        leading: const Icon(Icons.volunteer_activism_outlined),
        title: const Text('Donate'),
        subtitle: const Text('Give to a cause, and see your gifts and receipts'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => DonateScreen.open(context),
      ),
    );
  }
}

/// Give to a cause, and My donations with receipts.
class DonateScreen extends ConsumerWidget {
  const DonateScreen({super.key, this.initialTab = 0});
  final int initialTab;

  static Future<void> open(BuildContext context, {int tab = 0}) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => DonateScreen(initialTab: tab)));

  @override
  Widget build(BuildContext context, WidgetRef ref) => DefaultTabController(
        length: 2,
        initialIndex: initialTab,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Donate'),
            bottom: const TabBar(tabs: [Tab(text: 'Give'), Tab(text: 'My donations')]),
          ),
          body: const TabBarView(children: [GiveTab(), MyDonationsTab()]),
        ),
      );
}

class GiveTab extends ConsumerStatefulWidget {
  const GiveTab({super.key});

  @override
  ConsumerState<GiveTab> createState() => _GiveTabState();
}

class _GiveTabState extends ConsumerState<GiveTab> {
  String? _causeId;
  String _currency = 'GBP';
  int? _preset = 1000;
  final _other = TextEditingController();
  final _message = TextEditingController();
  bool _monthly = false;
  bool _anonymous = false;
  bool _giftAid = false;
  bool _busy = false;
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _other.dispose();
    _message.dispose();
    super.dispose();
  }

  int? get _amount {
    if (_preset != null) return _preset;
    final v = double.tryParse(_other.text.trim().replaceAll(',', ''));
    return v == null ? null : (v * 100).round();
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(donationSettingsProvider);
    final causes = ref.watch(donationCausesProvider);
    return AsyncView(
      value: settings,
      onRetry: () => ref.invalidate(donationSettingsProvider),
      builder: (s) {
        if (!s.enabled) {
          return const Center(
            child: Padding(padding: EdgeInsets.all(24), child: Text('Donations are not open right now.', textAlign: TextAlign.center)),
          );
        }
        return AsyncView(
          value: causes,
          onRetry: () => ref.invalidate(donationCausesProvider),
          builder: (list) => _form(context, s, list),
        );
      },
    );
  }

  Widget _form(BuildContext context, DonationSettings s, List<DonationCause> list) {
    final text = Theme.of(context).textTheme;
    final open = list.where((c) => c.active && (!c.isZakat || s.zakatEnabled)).toList();
    if (open.isEmpty) {
      return const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('No causes are open for gifts yet.')));
    }
    final cause = open.where((c) => c.id == _causeId).firstOrNull;
    final amount = _amount;
    final user = ref.watch(sessionProvider);
    final demo = user?.demo ?? !AppConfig.hasBackend;
    final guest = user == null;
    final needsName = guest && _giftAid;
    return ListView(padding: const EdgeInsets.all(16), children: [
      Text('Choose a cause', style: text.titleMedium),
      const SizedBox(height: 4),
      for (final c in open) _CauseTile(cause: c, selected: c.id == _causeId, onTap: () => setState(() => _causeId = c.id)),
      if (cause?.isZakat ?? false)
        Card(
          color: Theme.of(context).colorScheme.secondaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Our Zakat policy', style: text.titleSmall),
              const SizedBox(height: 4),
              Text(s.zakatPolicy),
            ]),
          ),
        ),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(child: Text('Amount', style: text.titleMedium)),
        DropdownButton<String>(
          value: _currency,
          items: [for (final c in donationCurrencies) DropdownMenuItem(value: c, child: Text(c))],
          onChanged: (v) => setState(() {
            _currency = v ?? 'GBP';
            if (_currency != 'GBP') _giftAid = false;
          }),
        ),
      ]),
      Wrap(spacing: 8, runSpacing: 4, children: [
        for (final p in donationPresets)
          ChoiceChip(
            label: Text(money(p, _currency)),
            selected: _preset == p,
            onSelected: (_) => setState(() => _preset = p),
          ),
        ChoiceChip(label: const Text('Other'), selected: _preset == null, onSelected: (_) => setState(() => _preset = null)),
      ]),
      if (_preset == null)
        TextField(
          controller: _other,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: 'Amount in $_currency', hintText: 'For example 15'),
          onChanged: (_) => setState(() {}),
        ),
      const SizedBox(height: 12),
      SegmentedButton<bool>(
        showSelectedIcon: false,
        segments: const [
          ButtonSegment(value: false, label: Text('One-off')),
          ButtonSegment(value: true, label: Text('Monthly')),
        ],
        selected: {_monthly},
        onSelectionChanged: (v) => setState(() => _monthly = v.first),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Give anonymously'),
        subtitle: const Text('Your name is not shown with the gift'),
        value: _anonymous,
        onChanged: (v) => setState(() => _anonymous = v),
      ),
      if (s.isCharity && _currency == 'GBP')
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Add Gift Aid'),
          subtitle: const Text('I am a UK taxpayer and understand that if I pay less Income Tax and/or Capital Gains Tax '
              'than the Gift Aid claimed on all my donations in that tax year, I must pay the difference.'),
          value: _giftAid,
          onChanged: (v) => setState(() => _giftAid = v ?? false),
        ),
      // A guest has no account name: Gift Aid needs it (HMRC).
      if (needsName && s.isCharity && _currency == 'GBP')
        TextField(
          key: const ValueKey('gift-aid-name'),
          controller: _name,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Your full name (for Gift Aid)'),
          onChanged: (_) => setState(() {}),
        ),
      TextField(
        controller: _message,
        maxLength: 500,
        maxLines: 2,
        decoration: const InputDecoration(labelText: 'Message (optional)'),
      ),
      const SizedBox(height: 8),
      FilledButton(
        onPressed: _busy || cause == null || amount == null || (needsName && _currency == 'GBP' && s.isCharity && _name.text.trim().isEmpty)
            ? null
            : () => _give(cause, amount),
        child: Text(cause == null
            ? 'Choose a cause'
            : amount == null
                ? 'Enter an amount'
                : 'Donate ${money(amount, _currency)}${_monthly ? ' a month' : ''}'),
      ),
      const SizedBox(height: 8),
      Text(
        demo
            ? 'Demo: no money is taken. The gift is marked paid at once.'
            : guest
                ? 'You pay on Stripe\'s secure page and get your receipt by email. No account needed.'
                : 'You pay on Stripe\'s secure page. Your receipt appears in My donations once the payment goes through.',
        style: text.bodySmall,
      ),
      if (!s.isCharity) Text('Gifts are not tax deductible.', style: text.bodySmall),
    ]);
  }

  Future<void> _give(DonationCause cause, int amount) async {
    final messenger = ScaffoldMessenger.of(context);
    if (amount < minDonationCents || amount > maxDonationCents) {
      showMessage(messenger, 'Give between ${money(minDonationCents, _currency)} and ${money(maxDonationCents, _currency)}.');
      return;
    }
    setState(() => _busy = true);
    try {
      final result = await ref.read(donationsRepositoryProvider).give(GiftRequest(
            cause: cause,
            amountCents: amount,
            currency: _currency,
            recurring: _monthly,
            anonymous: _anonymous,
            message: _message.text.trim().isEmpty ? null : _message.text.trim(),
            giftAid: _giftAid,
            donorName: _name.text.trim().isEmpty ? null : _name.text.trim(),
          ));
      ref.invalidate(myDonationsProvider);
      ref.invalidate(donationCausesProvider);
      ref.invalidate(donationTotalsProvider);
      ref.invalidate(allDonationsProvider);
      _message.clear();
      showMessage(
        messenger,
        result == GiveResult.paid
            ? 'Thank you. Your gift of ${money(amount, _currency)} is paid.'
            : 'Finish paying on Stripe\'s page. Your gift shows in My donations once it goes through.',
      );
    } catch (e) {
      showMessage(messenger, 'Could not give: ${donationErrorText(e)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}

class _CauseTile extends StatelessWidget {
  const _CauseTile({required this.cause, required this.selected, required this.onTap});
  final DonationCause cause;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final target = cause.targetCents;
    return Card(
      shape: selected
          ? RoundedRectangleBorder(
              side: BorderSide(color: Theme.of(context).colorScheme.primary, width: 2),
              borderRadius: BorderRadius.circular(12),
            )
          : null,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(selected ? Icons.radio_button_checked : Icons.radio_button_unchecked),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(cause.name, style: Theme.of(context).textTheme.titleSmall),
                if (cause.description.isNotEmpty) Text(cause.description),
                if (target != null && cause.currency != null) ...[
                  const SizedBox(height: 6),
                  LinearProgressIndicator(value: (cause.raisedCents / target).clamp(0, 1).toDouble()),
                  const SizedBox(height: 2),
                  Text('${money(cause.raisedCents, cause.currency!)} of ${money(target, cause.currency!)}',
                      style: Theme.of(context).textTheme.bodySmall),
                ],
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class MyDonationsTab extends ConsumerWidget {
  const MyDonationsTab({super.key});

  static const _status = {'pending': 'Waiting for payment', 'paid': 'Paid', 'failed': 'Not paid', 'refunded': 'Refunded'};

  @override
  Widget build(BuildContext context, WidgetRef ref) => AsyncView(
        value: ref.watch(myDonationsProvider),
        onRetry: () => ref.invalidate(myDonationsProvider),
        builder: (list) => RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(myDonationsProvider);
            await ref.read(myDonationsProvider.future);
          },
          child: ListView(padding: const EdgeInsets.all(12), children: [
            if (list.isEmpty)
              const Padding(padding: EdgeInsets.all(24), child: Text('No gifts yet.', textAlign: TextAlign.center)),
            for (final d in list)
              Card(
                child: ListTile(
                  title: Text('${money(d.amountCents, d.currency)} · ${d.causeName}'),
                  subtitle: Text([
                    DateFormat('d MMM yyyy').format((d.paidAt ?? d.createdAt).toLocal()),
                    _status[d.status] ?? d.status,
                    if (d.isZakat) 'Zakat',
                    if (d.recurring) d.monthlyEnded ? 'Monthly · Stopped' : 'Monthly',
                    if (d.anonymous) 'Anonymous',
                  ].join(' · ')),
                  trailing: d.isPaid || d.status == 'refunded'
                      ? IconButton(
                          tooltip: 'Receipt',
                          icon: const Icon(Icons.receipt_long_outlined),
                          onPressed: () async {
                            final s = await ref.read(donationSettingsProvider.future);
                            if (!context.mounted) return;
                            await sharePdf(context, () => donationReceiptPdf(d, s),
                                pdfName('Receipt', d.receiptNo ?? 'gift', d.paidAt ?? d.createdAt));
                          },
                        )
                      : null,
                ),
              ),
            // B-086: the donor stops a monthly gift here.
            for (final d in list.where((d) => d.canStopMonthly))
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
                child: OutlinedButton.icon(
                  key: ValueKey('stop-monthly-${d.id}'),
                  onPressed: () => _stopMonthly(context, ref, d),
                  icon: const Icon(Icons.stop_circle_outlined),
                  label: Text('Stop this monthly gift: ${money(d.amountCents, d.currency)} · ${d.causeName}',
                      maxLines: 2, overflow: TextOverflow.ellipsis),
                ),
              ),
          ]),
        ),
      );

  Future<void> _stopMonthly(BuildContext context, WidgetRef ref, Donation d) async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await confirmAction(context,
        title: 'Stop monthly gift?',
        message: 'Your monthly gift of ${money(d.amountCents, d.currency)} to ${d.causeName} stops now. '
            'Nothing more is taken. Your earlier gifts and receipts stay.',
        confirm: 'Stop gift',
        cancel: 'Keep giving');
    if (!ok) return;
    try {
      await ref.read(donationsRepositoryProvider).stopMonthly(d.id);
      ref.invalidate(myDonationsProvider);
      showMessage(messenger, 'Monthly gift stopped. JazakAllahu khayran for your support.');
    } catch (e) {
      showMessage(messenger, 'Could not stop the gift: ${donationErrorText(e)}');
    }
  }
}
