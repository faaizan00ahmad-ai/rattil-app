import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/clock.dart';
import '../../core/formats.dart';
import '../../core/theme.dart';
import '../../data/companion/companion_prefs.dart';
import '../../data/companion/companion_repository.dart';
import '../../data/companion/hijri.dart';
import '../../data/companion/zakat.dart';
import '../../data/companion/zakat_form.dart';
import '../../data/companion/zakat_prices.dart';
import '../../data/donations_repository.dart';
import '../../shared/info_button.dart';
import '../../shared/text_dialog.dart';
import '../../data/scholars_repository.dart';
import '../donations/donate_screen.dart';
import '../scholars/scholars_screen.dart';
import 'learn_banner.dart';

/// "£1,250", "£12.50", "CA$135", "Rs 30,000" (core/formats.dart).
String amount(double v, String currency) => moneyAmount(v, currency);

String _num(double v) => v == v.roundToDouble() ? v.toStringAsFixed(0) : '$v';

double _parse(String s) => double.tryParse(s.replaceAll(',', '').trim()) ?? 0;

const _nisabHelp =
    'The nisab is the least wealth on which zakat is due: the value of 612.36 g of silver or 87.48 g of gold. '
    'Silver gives a lower threshold, so more people pay; it is the more cautious choice, used by many scholars and '
    'the Hanafi school. Others use gold. Ask a scholar which to follow.';

/// Cash, gold and silver (by weight and purity, or by value), business stock,
/// money owed, investments, pensions and other wealth, less debts and bills
/// due now; nisab by silver or gold at today's prices. Arithmetic only, with
/// a note to ask a scholar. Everything stays on the phone.
class ZakatScreen extends ConsumerStatefulWidget {
  const ZakatScreen({super.key});

  @override
  ConsumerState<ZakatScreen> createState() => _ZakatScreenState();
}

class _ZakatScreenState extends ConsumerState<ZakatScreen> {
  ZakatForm _form = const ZakatForm();
  bool _loaded = false;
  bool _fetching = false;

  /// Bumped by Clear all and by new prices, so the fields rebuild with the
  /// form's values.
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final saved = await loadZakatForm();
    if (!mounted) return;
    setState(() {
      _form = saved ?? const ZakatForm();
      _loaded = true;
    });
    if (!_form.hasPrices) await _fillPrices();
  }

  String get _currency => _form.currency ?? currencyForCountry(ref.read(companionPrefsProvider).place.country);

  /// Today's price from the live source, else the academy's, else empty
  /// (the person enters it).
  Future<void> _fillPrices({bool refresh = false}) async {
    setState(() => _fetching = true);
    if (refresh) ref.invalidate(liveMetalPricesProvider);
    LiveMetalPrices? live;
    try {
      live = await ref.read(liveMetalPricesProvider.future);
    } catch (_) {
      live = null;
    }
    if (!mounted) return;
    final cur = _currency;
    final p = live?.prices[cur];
    ZakatForm next;
    if (p != null) {
      next = _form.withPrices(_round(p.goldPerGram), _round(p.silverPerGram), 'Price updated ${dateTime(live!.fetchedAt)} · $metalPriceSourceName');
    } else {
      Map<String, MetalPrices> academy = const {};
      try {
        academy = (await ref.read(companionProvider.future)).metalPrices;
      } catch (_) {}
      if (!mounted) return;
      final a = academy[cur];
      final demo = ref.read(companionProvider).value?.readSide.reviewedBy?.startsWith('Demo') ?? false;
      next = a != null
          ? _form.withPrices(a.goldPerGram, a.silverPerGram, demo ? 'Demo sample prices: enter today\'s price' : 'Price set by the academy')
          : _form.withPrices(null, null, null);
    }
    setState(() {
      _fetching = false;
      _generation++;
      _form = next;
    });
    await saveZakatForm(next);
    if (refresh && p == null && mounted) {
      showMessage(ScaffoldMessenger.of(context), 'Could not get today\'s price. Enter it yourself.');
    }
  }

  static double _round(double v) => (v * 100).roundToDouble() / 100;

  void _update(ZakatForm f) {
    setState(() => _form = f);
    saveZakatForm(f);
  }

  Future<void> _clearAll() async {
    final ok = await confirmAction(
      context,
      title: 'Clear all?',
      message: 'This removes every amount you entered from this phone.',
      confirm: 'Clear all',
    );
    if (!ok || !mounted) return;
    await clearZakatForm();
    setState(() {
      _form = const ZakatForm();
      _generation++;
    });
    await _fillPrices();
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(companionPrefsProvider);
    final cur = _currency;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Zakat calculator'),
        actions: [
          IconButton(
            key: const ValueKey('zakat-clear'),
            tooltip: 'Clear all',
            icon: const Icon(Icons.delete_sweep_outlined),
            onPressed: _loaded ? _clearAll : null,
          ),
        ],
      ),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              key: const ValueKey('zakat-list'),
              padding: const EdgeInsets.fromLTRB(pageGutter, 4, pageGutter, 24),
              children: [
                Text('A guide only: ask a scholar about your own situation.', style: text.bodySmall),
                _section(context, 'Today\'s prices'),
                _prices(context, cur),
                _section(context, 'What you own'),
                Glass(
                  padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
                  child: Column(children: [
                    _money(ZakatField.cash, cur),
                    _metal(context, cur, gold: true),
                    _metal(context, cur, gold: false),
                    for (final f in [ZakatField.business, ZakatField.owed, ZakatField.investments, ZakatField.pension, ZakatField.other])
                      _money(f, cur),
                  ]),
                ),
                _section(context, 'Take away'),
                Glass(
                  padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
                  child: Column(children: [_money(ZakatField.debts, cur), _money(ZakatField.bills, cur)]),
                ),
                _section(context, 'Nisab', info: const InfoButton(title: 'Nisab', text: _nisabHelp)),
                _nisab(context),
                _section(context, 'Result'),
                _result(context, cur),
                const LearnBanner(),
              ],
            ),
    );
  }

  Widget _section(BuildContext context, String title, {Widget? info}) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 18, 0, 6),
    child: Row(children: [
      Expanded(child: Text(title, style: const TextStyle(fontSize: RattilType.section, fontWeight: FontWeight.w600))),
      ?info,
    ]),
  );

  Widget _prices(BuildContext context, String cur) {
    final text = Theme.of(context).textTheme;
    final f = _form;
    return Glass(
      key: const ValueKey('zakat-prices'),
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Text('Currency'),
          const SizedBox(width: 12),
          DropdownButton<String>(
            key: const ValueKey('zakat-currency'),
            value: cur,
            items: [for (final x in zakatCurrencies) DropdownMenuItem(value: x, child: Text(x))],
            onChanged: (v) {
              if (v == null || v == cur) return;
              setState(() => _form = _form.copyWith(currency: v).withPrices(null, null, null));
              _fillPrices();
            },
          ),
          const Spacer(),
          if (_fetching)
            const Padding(padding: EdgeInsets.all(12), child: SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)))
          else
            IconButton(
              key: const ValueKey('zakat-refresh'),
              tooltip: 'Get today\'s price',
              icon: const Icon(Icons.refresh),
              onPressed: () => _fillPrices(refresh: true),
            ),
        ]),
        Row(children: [
          Expanded(
            child: _NumberField(
              key: ValueKey('zakat-gold-price-$_generation'),
              fieldKey: const ValueKey('zakat-gold-price'),
              initial: f.goldPrice,
              label: 'Gold, 24 karat',
              suffix: '$cur/g',
              onChanged: (v) => _update(_form.withPrices(v > 0 ? v : null, _form.silverPrice, 'Entered by you')),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _NumberField(
              key: ValueKey('zakat-silver-price-$_generation'),
              fieldKey: const ValueKey('zakat-silver-price'),
              initial: f.silverPrice,
              label: 'Silver, pure',
              suffix: '$cur/g',
              onChanged: (v) => _update(_form.withPrices(_form.goldPrice, v > 0 ? v : null, 'Entered by you')),
            ),
          ),
          const SizedBox(width: 8),
        ]),
        const SizedBox(height: 6),
        if (f.hasPrices)
          Text(f.priceNote ?? 'Entered by you', key: const ValueKey('zakat-price-note'), style: text.bodySmall)
        else
          Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text('Enter today\'s price per gram.', key: const ValueKey('zakat-price-note'), style: text.bodySmall),
            TextButton(
              onPressed: () => launchUrl(Uri.parse(metalPriceCheckUrl), mode: LaunchMode.externalApplication),
              child: const Text('Check today\'s price'),
            ),
          ]),
      ]),
    );
  }

  Widget _money(ZakatField f, String cur) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(children: [
      Expanded(
        child: _NumberField(
          key: ValueKey('zakat-${f.name}-$_generation'),
          fieldKey: ValueKey('zakat-${f.name}'),
          initial: _form.values[f],
          label: f.label,
          suffix: cur,
          onChanged: (v) => _update(_form.copyWith(values: {..._form.values, f: v})),
        ),
      ),
      InfoButton(title: f.label, text: f.help),
    ]),
  );

  Widget _metal(BuildContext context, String cur, {required bool gold}) {
    final list = gold ? _form.gold : _form.silver;
    final name = gold ? 'Gold' : 'Silver';
    void set(List<MetalHolding> l) => _update(gold ? _form.copyWith(gold: l) : _form.copyWith(silver: l));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: Text(name, style: const TextStyle(fontSize: RattilType.cardTitle, fontWeight: FontWeight.w600))),
        InfoButton(
          title: name,
          text: gold
              ? 'Enter each piece or group by weight (grams or tola; 1 tola = 11.664 g) with its karat, or by its value. '
                    'Only the pure gold counts: 22 karat is 22/24 gold. Scholars differ on jewellery that is worn; ask a scholar.'
              : 'Enter silver by weight (grams or tola) with its fineness (sterling is 925), or by its value. Only the pure silver counts.',
        ),
      ]),
      for (final (i, h) in list.indexed)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(children: [
            Expanded(
              child: _NumberField(
                key: ValueKey('zakat-$name-$i-${h.byValue}-$_generation'),
                fieldKey: ValueKey('zakat-${name.toLowerCase()}-$i'),
                initial: h.amount,
                label: h.byValue ? 'Value' : 'Weight',
                suffix: h.byValue ? cur : h.unit.label,
                onChanged: (v) => set([...list]..[i] = h.copyWith(amount: v)),
              ),
            ),
            const SizedBox(width: 6),
            DropdownButton<String>(
              key: ValueKey('zakat-${name.toLowerCase()}-$i-unit'),
              value: h.byValue ? 'value' : h.unit.name,
              items: [
                for (final u in WeightUnit.values) DropdownMenuItem(value: u.name, child: Text(u.label)),
                const DropdownMenuItem(value: 'value', child: Text('value')),
              ],
              onChanged: (v) {
                if (v == null) return;
                setState(() => _generation++);
                set([...list]..[i] = v == 'value'
                    ? h.copyWith(byValue: true, amount: 0)
                    : h.copyWith(byValue: false, unit: WeightUnit.values.byName(v), amount: h.byValue ? 0 : null));
              },
            ),
            if (!h.byValue) ...[
              const SizedBox(width: 6),
              DropdownButton<int>(
                key: ValueKey('zakat-${name.toLowerCase()}-$i-purity'),
                value: h.purity == 0 ? (gold ? 24 : 999) : h.purity,
                items: [
                  for (final p in gold ? goldKarats : silverFineness)
                    DropdownMenuItem(value: p, child: Text(gold ? '${p}k' : '$p')),
                ],
                onChanged: (v) => set([...list]..[i] = h.copyWith(purity: v)),
              ),
            ],
            if (list.length > 1)
              IconButton(
                tooltip: 'Remove',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.close, size: 18),
                onPressed: () {
                  setState(() => _generation++);
                  set([...list]..removeAt(i));
                },
              )
            else
              const SizedBox(width: 8),
          ]),
        ),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: ValueKey('zakat-add-${name.toLowerCase()}'),
          onPressed: () => set([...list, const MetalHolding()]),
          icon: const Icon(Icons.add, size: 18),
          label: Text('Add ${name.toLowerCase()}'),
        ),
      ),
    ]);
  }

  Widget _nisab(BuildContext context) => Glass(
    padding: const EdgeInsets.all(12),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(
        width: double.infinity,
        child: SegmentedButton<NisabBasis>(
          key: const ValueKey('zakat-basis'),
          segments: const [
            ButtonSegment(value: NisabBasis.silver, label: Text('Silver')),
            ButtonSegment(value: NisabBasis.gold, label: Text('Gold')),
          ],
          selected: {_form.basis},
          onSelectionChanged: (v) => _update(_form.copyWith(basis: v.first)),
        ),
      ),
      const SizedBox(height: 8),
      Text(
        _form.basis == NisabBasis.silver
            ? 'Silver (612.36 g) is the default: more cautious, used by many scholars and the Hanafi school. Ask a scholar.'
            : 'Gold (87.48 g) gives a higher threshold; silver is the more cautious view. Ask a scholar.',
        key: const ValueKey('zakat-basis-note'),
        style: Theme.of(context).textTheme.bodySmall,
      ),
    ]),
  );

  Widget _result(BuildContext context, String cur) {
    final text = Theme.of(context).textTheme;
    final r = _form.result();
    if (r == null) {
      return Glass(
        child: Text(
          'Enter today\'s gold and silver prices above to see the result.',
          key: const ValueKey('zakat-result'),
          style: text.bodyMedium,
        ),
      );
    }
    final adjust = ref.watch(companionProvider).value?.hijriAdjust ?? 0;
    final today = clock.now();
    final h = toHijri(today, adjustDays: adjust);
    final nextYear = h.year + 1;
    final next = fromHijri(nextYear, h.month, h.day.clamp(1, hijriMonthLength(nextYear, h.month)), adjustDays: adjust);
    Widget line(String label, String value, {bool strong = false, Key? key}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: Text(label, style: strong ? const TextStyle(fontWeight: FontWeight.w600) : null)),
        const SizedBox(width: 8),
        Text(value, key: key, style: strong ? const TextStyle(fontWeight: FontWeight.w600) : null),
      ]),
    );
    return Glass(
      key: const ValueKey('zakat-result-card'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
          r.payable
              ? 'Zakat due: ${amount(r.due, cur)} (2.5% of ${amount(r.wealth, cur)})'
              : 'Below the nisab of ${amount(r.nisab, cur)}: no Zakat due',
          key: const ValueKey('zakat-result'),
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: RattilColors.ink),
        ),
        const SizedBox(height: 8),
        line('Total zakatable wealth', amount(r.wealth, cur), strong: true, key: const ValueKey('zakat-wealth')),
        line('Nisab (${_form.basis == NisabBasis.silver ? '612.36 g silver' : '87.48 g gold'})', amount(r.nisab, cur), key: const ValueKey('zakat-nisab')),
        if (r.lines.isNotEmpty) ...[
          const Divider(height: 20),
          Text('Breakdown', style: text.labelLarge),
          for (final l in r.lines) line(l.label, l.amount < 0 ? '− ${amount(-l.amount, cur)}' : amount(l.amount, cur)),
        ],
        const Divider(height: 20),
        Text(
          'Zakat is due once your wealth has stayed at or above the nisab for one lunar year (hawl). '
          'Today is $h; if this is your zakat date, the next is ${h.day} ${h.monthName} $nextYear AH (about ${dayDate(next, year: true)}).',
          key: const ValueKey('zakat-hawl'),
          style: text.bodySmall,
        ),
        if (r.payable) const _GiveZakat(),
        if (ref.watch(scholarsOpenProvider))
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const ValueKey('zakat-ask-scholar'),
              onPressed: () => ScholarsScreen.open(context),
              icon: const Icon(Icons.mosque_outlined, size: RattilType.buttonIcon),
              label: const Text('Ask a scholar'),
            ),
          ),
      ]),
    );
  }
}

/// "Give your zakat" to the academy's Zakat cause, only when Donate is on,
/// the Admin accepts Zakat (with a policy) and the cause is listed.
class _GiveZakat extends ConsumerWidget {
  const _GiveZakat();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(donationsEnabledProvider)) return const SizedBox.shrink();
    final settings = ref.watch(donationSettingsProvider).value;
    final causes = ref.watch(donationCausesProvider).value ?? const [];
    if (settings == null || !settings.zakatEnabled || !causes.any((c) => c.isZakat && c.active)) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: FilledButton.icon(
        key: const ValueKey('zakat-give'),
        onPressed: () => DonateScreen.open(context),
        icon: const Icon(Icons.volunteer_activism_outlined),
        label: const Text('Give your zakat'),
      ),
    );
  }
}

/// A number field that keeps its own text while typing; the parent rebuilds
/// it with a new key to reset it.
class _NumberField extends StatefulWidget {
  const _NumberField({super.key, required this.fieldKey, required this.initial, required this.label, required this.suffix, required this.onChanged});
  final Key fieldKey;
  final double? initial;
  final String label;
  final String suffix;
  final ValueChanged<double> onChanged;

  @override
  State<_NumberField> createState() => _NumberFieldState();
}

class _NumberFieldState extends State<_NumberField> {
  late final _c = TextEditingController(text: (widget.initial ?? 0) > 0 ? _num(widget.initial!) : '');

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    key: widget.fieldKey,
    controller: _c,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
    decoration: InputDecoration(labelText: widget.label, suffixText: widget.suffix, isDense: true),
    onChanged: (s) => widget.onChanged(_parse(s)),
  );
}
