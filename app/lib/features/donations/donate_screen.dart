import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/formats.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../data/donations_repository.dart';
import '../../shared/async_view.dart';
import '../../shared/donation_receipt_pdf.dart';
import '../../shared/info_button.dart';
import '../../shared/report_pdf.dart' show pdfName, sharePdf;
import '../../shared/text_dialog.dart';

/// The Donate page's route. Works signed in or not (guests give without an
/// account); signed-in screens can also use [DonateScreen.open].
const donatePath = '/donate';

String donationErrorText(Object e) => switch (e) {
      PostgrestException(:final message) => message,
      FunctionException(:final details) => '${(details as Map?)?['error'] ?? 'Could not start the payment. Try again.'}',
      AuthException() => 'Could not start the payment. Try again.',
      StateError(:final message) => message,
      _ => 'Something went wrong. Please try again.',
    };

/// The monochrome icon for a fund's icon key.
IconData fundIcon(String key) => switch (key) {
      'hands' => Icons.volunteer_activism_outlined,
      'well' => Icons.water,
      'mosque' => Icons.mosque_outlined,
      'meal' => Icons.restaurant_outlined,
      'water' => Icons.water_drop_outlined,
      'quran' => Icons.menu_book_outlined,
      'student' => Icons.school_outlined,
      'teacher' => Icons.co_present_outlined,
      'coins' => Icons.savings_outlined,
      'star' => Icons.star_border,
      _ => Icons.favorite_border,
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

/// Give to a fund, and (signed in) My donations with receipts. Guests see
/// only the giving steps.
class DonateScreen extends ConsumerWidget {
  const DonateScreen({super.key, this.initialTab = 0});
  final int initialTab;

  static Future<void> open(BuildContext context, {int tab = 0}) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => DonateScreen(initialTab: tab)));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final signedIn = ref.watch(sessionProvider) != null;
    final back = Navigator.of(context).canPop()
        ? null
        : IconButton(
            tooltip: 'Back',
            icon: const Icon(Icons.arrow_back),
            onPressed: () => GoRouter.maybeOf(context)?.go('/'),
          );
    if (!signedIn) {
      return Scaffold(appBar: AppBar(leading: back, title: const Text('Donate')), body: const GiveTab());
    }
    return DefaultTabController(
      length: 2,
      initialIndex: initialTab,
      child: Scaffold(
        appBar: AppBar(
          leading: back,
          title: const Text('Donate'),
          bottom: const TabBar(tabs: [Tab(text: 'Give'), Tab(text: 'My donations')]),
        ),
        body: const TabBarView(children: [GiveTab(), MyDonationsTab()]),
      ),
    );
  }
}

enum _Step { funds, amount, summary }

class GiveTab extends ConsumerStatefulWidget {
  const GiveTab({super.key});

  @override
  ConsumerState<GiveTab> createState() => _GiveTabState();
}

class _GiveTabState extends ConsumerState<GiveTab> {
  _Step _step = _Step.funds;
  String? _fundId;
  String? _currency;
  int? _preset;
  final _other = TextEditingController();
  final _message = TextEditingController();
  final _email = TextEditingController();
  final _inNameOf = TextEditingController();
  final _gaName = TextEditingController();
  final _gaAddress = TextEditingController();
  final _gaPostcode = TextEditingController();
  bool _monthly = false;
  bool _anonymous = false;
  bool _giftAid = false;
  bool _inName = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_other, _message, _email, _inNameOf, _gaName, _gaAddress, _gaPostcode]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _guest => ref.read(sessionProvider) == null;

  int? get _amount {
    if (_preset != null) return _preset;
    final v = double.tryParse(_other.text.trim().replaceAll(',', ''));
    return v == null ? null : (v * 100).round();
  }

  @override
  Widget build(BuildContext context) {
    final catalog = ref.watch(donationCatalogProvider);
    final country = ref.watch(donationCountryProvider);
    return AsyncView(
      value: catalog,
      onRetry: () => ref.invalidate(donationCatalogProvider),
      builder: (c) {
        if (!c.settings.enabled) {
          return const Center(
            child: Padding(padding: EdgeInsets.all(24), child: Text('Donations are not open right now.', textAlign: TextAlign.center)),
          );
        }
        if (c.funds.isEmpty || c.options.currencies.isEmpty) {
          return const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('No causes are open for gifts yet.')));
        }
        // Waits for the country once, then starts in that country's currency.
        if (_currency == null && country.isLoading) return const Center(child: CircularProgressIndicator());
        _currency ??= c.options.defaultCurrency(country.value);
        if (!c.options.currencyOpen(_currency!)) _currency = c.options.currencies.first;
        final fund = c.funds.where((f) => f.id == _fundId).firstOrNull;
        if (fund == null || _step == _Step.funds) return _fundsPage(context, c);
        return _step == _Step.amount ? _amountPage(context, c, fund) : _summaryPage(context, c, fund);
      },
    );
  }

  // ------------------------------------------------------------ 1. funds
  Widget _fundsPage(BuildContext context, DonationCatalog c) {
    final text = Theme.of(context).textTheme;
    return GutterList(children: [
      Glass(
        key: const ValueKey('donate-hero'),
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
        child: Row(children: [
          const Icon(Icons.volunteer_activism_outlined, size: 30, color: RattilColors.ink),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Support Quran teaching', style: text.titleLarge),
              const SizedBox(height: 2),
              Text('Choose where your gift goes.', style: text.bodySmall),
            ]),
          ),
        ]),
      ),
      const SizedBox(height: 16),
      LayoutBuilder(builder: (context, box) {
        const gap = 10.0;
        final width = (box.maxWidth - gap) / 2;
        return Wrap(spacing: gap, runSpacing: gap, children: [
          for (final f in c.funds)
            SizedBox(width: width, child: _FundCard(fund: f, onTap: () => _chooseFund(c, f))),
        ]);
      }),
      const SizedBox(height: 12),
      if (!c.settings.isCharity) Text('Gifts are not tax deductible.', style: text.bodySmall),
    ]);
  }

  void _chooseFund(DonationCatalog c, DonationCause f) {
    setState(() {
      _fundId = f.id;
      _step = _Step.amount;
      _error = null;
      final open = [for (final cur in c.options.currencies) if (f.takes(cur)) cur];
      if (open.isNotEmpty && !open.contains(_currency)) _currency = open.first;
      _preset = defaultPreset(f.presetsFor(_currency!));
      _other.clear();
      if (_currency == 'PKR') _monthly = false;
    });
  }

  // ------------------------------------------------------------ 2. amount
  Widget _amountPage(BuildContext context, DonationCatalog c, DonationCause fund) {
    final text = Theme.of(context).textTheme;
    final s = c.settings;
    final currency = _currency!;
    final currencies = [for (final cur in c.options.currencies) if (fund.takes(cur)) cur];
    final presets = fund.presetsFor(currency);
    final pkr = gatewayForCurrency(currency) == pkGateway;
    final target = fund.targetCents;
    return _WithButton(
      button: FilledButton(
        key: const ValueKey('donate-continue'),
        onPressed: () => _toSummary(c, fund),
        child: const Text('Continue'),
      ),
      error: _error,
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: GlassPill(label: 'All causes', back: true, onTap: () => setState(() => _step = _Step.funds)),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(fundIcon(fund.icon), size: 28, color: RattilColors.ink),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(fund.name, style: text.titleMedium),
                  if (fund.description.isNotEmpty) Text(fund.description, style: text.bodyMedium),
                  if (fund.impactLine.isNotEmpty) ...[const SizedBox(height: 4), Text(fund.impactLine, style: text.bodySmall)],
                  if (target != null && fund.currency != null) ...[
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                          minHeight: 6, value: (fund.raisedCents / target).clamp(0, 1).toDouble()),
                    ),
                    const SizedBox(height: 4),
                    Text('${giftMoney(fund.raisedCents, fund.currency!)} raised of ${giftMoney(target, fund.currency!)}',
                        style: text.bodySmall),
                  ],
                ]),
              ),
            ]),
          ),
        ),
        if (fund.isZakat && s.zakatPolicy.isNotEmpty)
          Card(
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
        SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: [
            const ButtonSegment(value: false, label: Text('One-off')),
            ButtonSegment(value: true, label: const Text('Monthly'), enabled: !pkr && !_guest),
          ],
          selected: {_monthly && !pkr && !_guest},
          onSelectionChanged: (v) => setState(() => _monthly = v.first),
        ),
        if (pkr) ...[
          const SizedBox(height: 4),
          Text('Monthly gifts in PKR are not available yet.', style: text.bodySmall),
        ],
        // QA-R4-03: a monthly gift needs an account, so the giver can stop it.
        if (_guest && !pkr) ...[
          const SizedBox(height: 4),
          Text('Monthly gifts need a free account, so you can stop them any time.', style: text.bodySmall),
        ],
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: Text('Amount', style: text.titleMedium)),
          if (currencies.length > 1)
            DropdownButton<String>(
              key: const ValueKey('donate-currency'),
              value: currency,
              underline: const SizedBox.shrink(),
              items: [for (final cur in currencies) DropdownMenuItem(value: cur, child: Text(cur))],
              onChanged: (v) => setState(() {
                _currency = v ?? currency;
                _preset = defaultPreset(fund.presetsFor(_currency!));
                _other.clear();
                if (_currency != 'GBP') _giftAid = false;
                if (_currency == 'PKR') _monthly = false;
              }),
            )
          else
            Text(currency, style: text.bodySmall),
        ]),
        const SizedBox(height: 4),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final p in presets)
            ChoiceChip(
              label: Text(giftMoney(p, currency)),
              selected: _preset == p,
              onSelected: (_) => setState(() => _preset = p),
            ),
          ChoiceChip(label: const Text('Other'), selected: _preset == null, onSelected: (_) => setState(() => _preset = null)),
        ]),
        if (_preset == null)
          TextField(
            key: const ValueKey('donate-other'),
            controller: _other,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: 'Amount in $currency', hintText: 'For example 15'),
            onChanged: (_) => setState(() {}),
          ),
        const SizedBox(height: 8),
        if (_guest)
          TextField(
            key: const ValueKey('donate-email'),
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            decoration: const InputDecoration(labelText: 'Email for your receipt'),
          ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text("Give in someone's name"),
          value: _inName,
          onChanged: (v) => setState(() => _inName = v),
        ),
        if (_inName)
          TextField(
            key: const ValueKey('donate-in-name-of'),
            controller: _inNameOf,
            maxLength: 80,
            decoration: const InputDecoration(labelText: 'Their name', hintText: 'For example my late father'),
          ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Give anonymously'),
          subtitle: const Text('Your name is not shown with the gift'),
          value: _anonymous,
          onChanged: (v) => setState(() => _anonymous = v),
        ),
        if (s.isCharity && currency == 'GBP') ...[
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            title: Row(children: [
              const Expanded(child: Text('Add Gift Aid')),
              InfoButton(
                title: 'Gift Aid',
                text: 'I am a UK taxpayer and understand that if I pay less Income Tax and/or Capital Gains Tax '
                    'than the Gift Aid claimed on all my donations in that tax year, I must pay the difference.',
              ),
            ]),
            subtitle: const Text('UK taxpayers only'),
            value: _giftAid,
            onChanged: (v) => setState(() => _giftAid = v ?? false),
          ),
          if (_giftAid) ...[
            TextField(
                key: const ValueKey('gift-aid-name'),
                controller: _gaName,
                decoration: const InputDecoration(labelText: 'Full name')),
            TextField(
                key: const ValueKey('gift-aid-address'),
                controller: _gaAddress,
                decoration: const InputDecoration(labelText: 'Home address')),
            TextField(
                key: const ValueKey('gift-aid-postcode'),
                controller: _gaPostcode,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(labelText: 'Postcode')),
          ],
        ],
        TextField(
          controller: _message,
          maxLength: 500,
          maxLines: 2,
          decoration: const InputDecoration(labelText: 'Message (optional)'),
        ),
      ],
    );
  }

  String? _check(DonationCatalog c, DonationCause fund) {
    final currency = _currency!;
    final amount = _amount;
    if (amount == null) return 'Enter an amount.';
    if (amount < minDonationFor(currency) || amount > maxDonationFor(currency)) {
      return 'Give between ${giftMoney(minDonationFor(currency), currency)} and ${giftMoney(maxDonationFor(currency), currency)}.';
    }
    if (_guest && !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(_email.text.trim())) {
      return 'Enter your email for the receipt.';
    }
    if (_inName && _inNameOf.text.trim().isEmpty) return "Enter the name you are giving in, or turn it off.";
    if (_giftAidOn(c) && [_gaName, _gaAddress, _gaPostcode].any((t) => t.text.trim().isEmpty)) {
      return 'Gift Aid needs your full name, home address and postcode.';
    }
    return null;
  }

  bool _giftAidOn(DonationCatalog c) => _giftAid && _currency == 'GBP' && c.settings.isCharity;

  void _toSummary(DonationCatalog c, DonationCause fund) {
    final error = _check(c, fund);
    setState(() {
      _error = error;
      if (error == null) _step = _Step.summary;
    });
  }

  // ------------------------------------------------------------ 3. summary
  Widget _summaryPage(BuildContext context, DonationCatalog c, DonationCause fund) {
    final text = Theme.of(context).textTheme;
    final currency = _currency!;
    final amount = _amount!;
    final monthly = _monthly && currency != 'PKR' && !_guest;
    final demo = ref.read(donationsRepositoryProvider) is DemoDonationsRepository;
    final where = gatewayForCurrency(currency) == pkGateway ? "Safepay's secure page" : "Stripe's secure page";
    final rows = <(String, String)>[
      ('Cause', fund.name),
      ('Amount', giftMoney(amount, currency)),
      ('How often', monthly ? 'Every month' : 'One-off'),
      if (_inName && _inNameOf.text.trim().isNotEmpty) ('In the name of', _inNameOf.text.trim()),
      if (_anonymous) ('Your name', 'Not shown'),
      if (_giftAidOn(c)) ('Gift Aid', 'Yes'),
      if (_guest) ('Receipt to', _email.text.trim()),
      ('Paid on', where),
    ];
    final label = 'Donate ${giftMoney(amount, currency)}${monthly ? ' a month' : ''}';
    return _WithButton(
      button: FilledButton(
        key: const ValueKey('donate-pay'),
        onPressed: _busy ? null : () => _give(c, fund, amount, monthly),
        child: Text(label),
      ),
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: GlassPill(label: 'Change', back: true, onTap: () => setState(() => _step = _Step.amount)),
        ),
        const SizedBox(height: 12),
        Text('Your gift', style: text.titleLarge),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
            child: Column(children: [
              for (final (k, v) in rows)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    SizedBox(width: 112, child: Text(k, style: text.bodySmall)),
                    Expanded(child: Text(v, style: text.bodyMedium)),
                  ]),
                ),
            ]),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          demo ? 'Demo: no money is taken. The gift is marked paid at once.' : 'Your receipt shows here once the payment goes through.',
          style: text.bodySmall,
        ),
      ],
    );
  }

  Future<void> _give(DonationCatalog c, DonationCause fund, int amount, bool monthly) async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    setState(() => _busy = true);
    final country = ref.read(donationCountryProvider).value;
    try {
      final started = await ref.read(donationsRepositoryProvider).give(GiftRequest(
            cause: fund,
            amountCents: amount,
            currency: _currency!,
            recurring: monthly,
            anonymous: _anonymous,
            message: _message.text.trim().isEmpty ? null : _message.text.trim(),
            giftAid: _giftAidOn(c),
            email: _email.text.trim().isEmpty ? null : _email.text.trim(),
            inNameOf: _inName && _inNameOf.text.trim().isNotEmpty ? _inNameOf.text.trim() : null,
            country: country,
            giftAidName: _giftAidOn(c) ? _gaName.text.trim() : null,
            giftAidAddress: _giftAidOn(c) ? _gaAddress.text.trim() : null,
            giftAidPostcode: _giftAidOn(c) ? _gaPostcode.text.trim() : null,
          ));
      ref.invalidate(myDonationsProvider);
      ref.invalidate(donationCatalogProvider);
      ref.invalidate(donationCausesProvider);
      ref.invalidate(donationTotalsProvider);
      ref.invalidate(allDonationsProvider);
      _message.clear();
      if (mounted) setState(() => _step = _Step.funds);
      await navigator.push(MaterialPageRoute<void>(
        builder: (_) => ThankYouScreen(donationId: started.donationId, opened: started.result == GiveResult.checkoutOpened),
      ));
    } catch (e) {
      showMessage(messenger, 'Could not give: ${donationErrorText(e)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}

/// A scrolling page with one button pinned at the bottom.
class _WithButton extends StatelessWidget {
  const _WithButton({required this.children, required this.button, this.error});
  final List<Widget> children;
  final Widget button;

  /// Shown just above the button, so it is never scrolled out of sight.
  final String? error;

  @override
  Widget build(BuildContext context) => Column(children: [
        Expanded(child: GutterList(children: children)),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(pageGutter, 8, pageGutter, 12),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(error!, key: const ValueKey('donate-error'), style: const TextStyle(color: RattilColors.bad)),
                ),
              SizedBox(width: double.infinity, child: button),
            ]),
          ),
        ),
      ]);
}

class _FundCard extends StatelessWidget {
  const _FundCard({required this.fund, required this.onTap});
  final DonationCause fund;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card(
      key: ValueKey('fund-${fund.id}'),
      margin: EdgeInsets.zero,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: SizedBox(
          height: 138,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(fundIcon(fund.icon), size: 26, color: RattilColors.ink),
              const SizedBox(height: 8),
              Text(fund.name, style: text.titleMedium, maxLines: 2, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 2),
              Expanded(
                child: Text(fund.description, style: text.bodySmall, maxLines: 2, overflow: TextOverflow.ellipsis),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// After giving: thanks, and the receipt once the payment went through.
class ThankYouScreen extends ConsumerStatefulWidget {
  const ThankYouScreen({super.key, required this.donationId, this.opened = false});
  final String donationId;

  /// The gateway's page was opened; the gift may still be pending.
  final bool opened;

  @override
  ConsumerState<ThankYouScreen> createState() => _ThankYouScreenState();
}

class _ThankYouScreenState extends ConsumerState<ThankYouScreen> {
  late Future<Donation?> _gift = ref.read(donationsRepositoryProvider).donation(widget.donationId);

  void _reload() => setState(() => _gift = ref.read(donationsRepositoryProvider).donation(widget.donationId));

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Thank you')),
      body: FutureBuilder<Donation?>(
        future: _gift,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
          final d = snap.data;
          final paid = d != null && (d.isPaid || d.status == 'refunded');
          return GutterList(children: [
            Glass(
              key: const ValueKey('thank-you'),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(paid ? Icons.check_circle_outline : Icons.hourglass_empty, size: 32, color: RattilColors.ink),
                const SizedBox(height: 8),
                Text(paid ? 'JazakAllahu khayran' : 'Almost done', style: text.headlineSmall),
                const SizedBox(height: 4),
                Text(
                  paid
                      ? 'Your gift of ${giftMoney(d.amountCents, d.currency)} to ${d.causeName} is paid.'
                      : 'Finish paying on the payment page. Your receipt shows here once it goes through.',
                  style: text.bodyMedium,
                ),
              ]),
            ),
            const SizedBox(height: 12),
            if (d != null) ...[
              Card(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
                  child: Column(children: [
                    for (final (k, v) in [
                      ('Receipt', d.receiptNo ?? 'After payment'),
                      ('Date', shortDate(d.paidAt ?? d.createdAt, year: true)),
                      ('Cause', d.causeName),
                      ('Amount', giftMoney(d.amountCents, d.currency)),
                      ('How often', d.recurring ? 'Every month' : 'One-off'),
                      if (d.inNameOf != null) ('In the name of', d.inNameOf!),
                      if (d.giftAid) ('Gift Aid', 'Declared'),
                      ('Status', donationStatusLabel(d.status)),
                    ])
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          SizedBox(width: 112, child: Text(k, style: text.bodySmall)),
                          Expanded(child: Text(v)),
                        ]),
                      ),
                  ]),
                ),
              ),
              const SizedBox(height: 8),
              if (paid)
                FilledButton.icon(
                  key: const ValueKey('download-receipt'),
                  onPressed: () async {
                    final s = await ref.read(donationSettingsProvider.future);
                    if (!context.mounted) return;
                    await sharePdf(context, () => donationReceiptPdf(d, s), pdfName('Receipt', d.receiptNo ?? 'gift', d.paidAt ?? d.createdAt));
                  },
                  icon: const Icon(Icons.receipt_long_outlined),
                  label: const Text('Download receipt'),
                )
              else
                OutlinedButton(onPressed: _reload, child: const Text('Check again')),
            ],
            const SizedBox(height: 8),
            TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Done')),
          ]);
        },
      ),
    );
  }
}

String donationStatusLabel(String status) =>
    const {'pending': 'Waiting for payment', 'paid': 'Paid', 'failed': 'Not paid', 'refunded': 'Refunded'}[status] ?? status;

class MyDonationsTab extends ConsumerWidget {
  const MyDonationsTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => AsyncView(
        value: ref.watch(myDonationsProvider),
        onRetry: () => ref.invalidate(myDonationsProvider),
        builder: (list) => RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(myDonationsProvider);
            await ref.read(myDonationsProvider.future);
          },
          child: GutterList(children: [
            if (list.isEmpty)
              const Padding(padding: EdgeInsets.all(24), child: Text('No gifts yet.', textAlign: TextAlign.center)),
            for (final d in list)
              Card(
                child: ListTile(
                  title: Text('${giftMoney(d.amountCents, d.currency)} · ${d.causeName}'),
                  subtitle: Text([
                    shortDate(d.paidAt ?? d.createdAt, year: true),
                    donationStatusLabel(d.status),
                    if (d.isZakat) 'Zakat',
                    if (d.recurring) d.monthlyEnded ? 'Monthly · Stopped' : 'Monthly',
                    if (d.anonymous) 'Anonymous',
                    if (d.inNameOf != null) 'For ${d.inNameOf}',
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
                padding: const EdgeInsets.fromLTRB(0, 8, 0, 0),
                child: OutlinedButton.icon(
                  key: ValueKey('stop-monthly-${d.id}'),
                  onPressed: () => _stopMonthly(context, ref, d),
                  icon: const Icon(Icons.stop_circle_outlined),
                  label: Text('Stop this monthly gift: ${giftMoney(d.amountCents, d.currency)} · ${d.causeName}',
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
        message: 'Your monthly gift of ${giftMoney(d.amountCents, d.currency)} to ${d.causeName} stops now. '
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
