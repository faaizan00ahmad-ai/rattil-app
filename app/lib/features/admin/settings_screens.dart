part of 'admin_screens.dart';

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

/// B-111: the unit shown after each number.
String settingUnit(String key) => key.endsWith('_hours')
    ? 'hours'
    : key.endsWith('_days')
        ? 'days'
        : key.endsWith('_minutes') || key.endsWith('_minutes_before')
            ? 'min'
            : key.endsWith('_pct')
                ? '%'
                : key == 'max_learners_per_team_shift' || key == 'max_learners_per_family'
                    ? 'learners'
                    : key.endsWith('_per_month')
                        ? 'a month'
                        : '';

/// One line of help under a setting (B-172: the two "late" settings).
const settingHelp = {
  'late_after_minutes': 'Joins this many minutes after the start are marked Late.',
  'late_start_minutes': 'Not started this many minutes in: Late start, and the Coordinator is told.',
};

/// A group of settings on its own page (B-170).
enum SettingsGroup {
  classes('Classes', Icons.video_call_outlined, 'Google Meet or in-app video, class recordings'),
  money('Money', Icons.payments_outlined, 'Plans and prices, refunds, donations'),
  people('People and access', Icons.admin_panel_settings_outlined, 'Safeguarding lead, modules and permissions, consent records, sign-in codes'),
  quran('Quran and companion', Icons.menu_book_outlined, 'Read side, Islamic companion, scholars'),
  rules('Rules', Icons.rule_outlined, 'Lateness, cancelling, makeups, complaints and other numbers');

  const SettingsGroup(this.title, this.icon, this.summary);
  final String title;
  final IconData icon;
  final String summary;
}

/// Every setting by title, with its group: the search finds them, and a
/// test checks each one is on its group's page (B-170).
const settingsIndex = <String, SettingsGroup>{
  'How classes run': SettingsGroup.classes,
  'Google Meet': SettingsGroup.classes,
  'In-app video': SettingsGroup.classes,
  'Class recordings': SettingsGroup.classes,
  'Plans and prices': SettingsGroup.money,
  'Refunds': SettingsGroup.money,
  'Donations': SettingsGroup.money,
  'Safeguarding lead': SettingsGroup.people,
  'Modules & permissions': SettingsGroup.people,
  'Consent records': SettingsGroup.people,
  'Office sign-in needs a code': SettingsGroup.people,
  'Read side (free Quran, Adhkar, Tasbeeh)': SettingsGroup.quran,
  'Islamic companion': SettingsGroup.quran,
  'Scholars': SettingsGroup.quran,
};

/// The group a numeric setting sits in: all on Rules.
SettingsGroup groupOfSetting(String key) => SettingsGroup.rules;

/// Titles matching every word of [query] (case ignored), with their group.
List<(String, SettingsGroup)> searchSettings(String query, Iterable<String> numberKeys) {
  final words = query.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return const [];
  bool hit(String title) => words.every(title.toLowerCase().contains);
  return [
    for (final e in settingsIndex.entries) if (hit(e.key)) (e.key, e.value),
    for (final k in numberKeys)
      if (hit(settingLabels[k] ?? k)) (settingLabels[k] ?? k, groupOfSetting(k)),
  ];
}

/// B-104: Settings opens from the Admin's profile menu as its own page.
class AdminSettingsPage {
  static void open(BuildContext context) => Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => Scaffold(appBar: AppBar(title: const Text('Settings')), body: const SettingsScreen())));
}

/// Settings home (B-170): five groups, each its own page, and a search box.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final numbers = [for (final s in ref.watch(settingsProvider).value ?? const <SettingItem>[]) if (_isRuleNumber(s)) s.key];
    final found = searchSettings(_query.text, numbers);
    return ListView(padding: const EdgeInsets.all(12), children: [
      const Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: Text('Applies to everyone. Pay is set per person in Staff.', style: TextStyle(color: RattilColors.ink2, fontSize: 13)),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
        child: TextField(
          key: const Key('settings-search'),
          controller: _query,
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search),
            hintText: 'Find a setting',
            suffixIcon: _query.text.isEmpty
                ? null
                : IconButton(tooltip: 'Clear', icon: const Icon(Icons.close), onPressed: () => setState(_query.clear)),
          ),
          onChanged: (_) => setState(() {}),
        ),
      ),
      if (_query.text.trim().isNotEmpty) ...[
        if (found.isEmpty)
          const Padding(padding: EdgeInsets.all(16), child: Text('No setting has those words. Try another word.')),
        for (final (title, group) in found)
          ListTile(
            leading: Icon(group.icon),
            title: Text(title),
            subtitle: Text(group.title),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => SettingsGroupScreen.open(context, group),
          ),
      ] else
        for (final g in SettingsGroup.values)
          Card(
            child: ListTile(
              key: ValueKey('settings-${g.name}'),
              leading: Icon(g.icon),
              title: Text(g.title),
              subtitle: Text(g.summary),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => SettingsGroupScreen.open(context, g),
            ),
          ),
    ]);
  }
}

/// Scholar hours are set under Scholars; the Hijri correction under Islamic
/// companion. Every other number is a rule.
bool _isRuleNumber(SettingItem s) => s.value is num && !s.key.startsWith('scholar_') && s.key != hijriAdjustKey;

/// One group's settings (B-170).
class SettingsGroupScreen extends ConsumerWidget {
  const SettingsGroupScreen({super.key, required this.group});
  final SettingsGroup group;

  static Future<void> open(BuildContext context, SettingsGroup group) => Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => Scaffold(appBar: AppBar(title: Text(group.title)), body: SettingsGroupScreen(group: group))));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    switch (group) {
      case SettingsGroup.classes:
        return ListView(padding: const EdgeInsets.all(12), children: const [
          VideoSettingsCard(),
          SizedBox(height: 8),
          RecordingsSwitch(),
        ]);
      case SettingsGroup.money:
        final plans = ref.watch(plansProvider);
        return ListView(padding: const EdgeInsets.all(12), children: [
          ListTile(
            leading: const Icon(Icons.currency_exchange),
            title: const Text('Refunds'),
            subtitle: const Text('Cancellations within 14 days: refund less classes taken'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => RefundsScreen.open(context),
          ),
          ListTile(
            leading: const Icon(Icons.volunteer_activism_outlined),
            title: const Text('Donations'),
            subtitle: const Text('Funds, gifts, monthly gifts and payments'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => DonationsAdminScreen.open(context),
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
              // One line; the rule is behind the "i".
              const Padding(
                padding: EdgeInsets.only(left: 16),
                child: Row(children: [
                  Expanded(child: Text('New prices are for new sign-ups first.', style: TextStyle(color: RattilColors.ink2, fontSize: 13))),
                  InfoButton(
                    title: 'Price changes',
                    text: 'Families already paying get a notice and pay the new price from their first renewal '
                        '30 or more days later.',
                  ),
                ]),
              ),
            ],
          ),
        ]);
      case SettingsGroup.people:
        return ListView(padding: const EdgeInsets.all(12), children: [
          // B-026: who reads reported concerns.
          const SafeguardingSettingsCard(),
          // R5-7: office accounts sign in with a code.
          const OfficeCodeSwitch(),
          ListTile(
            leading: const Icon(Icons.toggle_on_outlined),
            title: const Text('Modules & permissions'),
            subtitle: const Text('Switch each part of the app for everyone, a role or one person'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => ModulesScreen.open(context),
          ),
          ListTile(
            leading: const Icon(Icons.verified_user_outlined),
            title: const Text('Consent records'),
            subtitle: const Text('Each learner\'s consents, with date and policy version'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => ConsentsAdminScreen.open(context),
          ),
        ]);
      case SettingsGroup.quran:
        return ListView(padding: const EdgeInsets.all(12), children: [
          const ReadSideSettingsCard(),
          const SizedBox(height: 16),
          const CompanionSettingsCard(),
          const SizedBox(height: 8),
          ListTile(
            leading: const Icon(Icons.mosque_outlined),
            title: const Text('Scholars'),
            subtitle: const Text('Ask a scholar, calls, library, scholars and concerns'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => ScholarsAdminScreen.open(context),
          ),
        ]);
      case SettingsGroup.rules:
        return AsyncView(
          value: ref.watch(settingsProvider),
          onRetry: () => ref.invalidate(settingsProvider),
          builder: (items) {
            final numbers = items.where(_isRuleNumber).toList();
            // B-172: the two "late" settings side by side.
            final lateStart = numbers.where((s) => s.key == 'late_start_minutes').firstOrNull;
            if (lateStart != null && numbers.any((s) => s.key == 'late_after_minutes')) {
              numbers.remove(lateStart);
              numbers.insert(numbers.indexWhere((s) => s.key == 'late_after_minutes') + 1, lateStart);
            }
            return ListView(padding: const EdgeInsets.all(12), children: [
              Text('  Class and payment rules', style: text.titleMedium),
              for (final s in numbers)
                ListTile(
                  title: Text(settingLabels[s.key] ?? s.key),
                  subtitle: settingHelp[s.key] == null ? null : Text(settingHelp[s.key]!, maxLines: 2),
                  trailing: Text('${s.value} ${settingUnit(s.key)}'.trim(), style: text.titleMedium),
                  onTap: () => _edit(context, ref, s),
                ),
            ]);
          },
        );
    }
  }

  Future<void> _save(BuildContext context, WidgetRef ref, String key, Object value) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(adminRepositoryProvider).saveSetting(key, value);
      ref.invalidate(settingsProvider);
      showMessage(messenger, 'Saved.');
    } catch (e) {
      showMessage(messenger, 'Could not save: ${userMessage(e)}');
    }
  }

  /// B-111: a number sheet with the current value, its unit and its range.
  Future<void> _edit(BuildContext context, WidgetRef ref, SettingItem s) async {
    final value = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      builder: (_) => SettingNumberSheet(settingKey: s.key, current: (s.value as num?)?.toInt()),
    );
    if (value == null || !context.mounted) return;
    await _save(context, ref, s.key, value);
  }

  Future<void> _editPlan(BuildContext context, WidgetRef ref, Plan plan) async {
    final messenger = ScaffoldMessenger.of(context);
    final result = await showDialog<(Map<String, int>, Map<String, int>)>(context: context, builder: (_) => _PlanDialog(plan: plan));
    if (result == null || !context.mounted) return;
    int families;
    try {
      families = await ref.read(adminRepositoryProvider).planFamilies(plan.id);
    } catch (_) {
      families = -1;
    }
    if (!context.mounted) return;
    final ok = await confirmAction(
      context,
      title: 'Change the prices of ${plan.name}?',
      message: planChangeText(families, clock.now()),
      confirm: 'Save prices',
    );
    if (!ok) return;
    try {
      await ref.read(adminRepositoryProvider).savePlanPrices(plan.id, result.$1, result.$2);
      ref.invalidate(plansProvider);
      showMessage(messenger, 'Prices for ${plan.name} saved.');
    } catch (e) {
      showMessage(messenger, 'Could not save: ${userMessage(e)}');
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

/// B-171: "New price for new sign-ups now. 2 families get a notice and pay
/// it from their renewal on or after Fri 22 Jan." [families] below 0: the
/// count could not be loaded.
String planChangeText(int families, DateTime now) {
  final from = dayDate(now.add(const Duration(days: 30)));
  final who = families < 0
      ? 'Families already paying get a notice'
      : families == 0
          ? 'No family is paying for this plan yet'
          : '${plural(families, 'family', 'families')} already paying ${families == 1 ? 'gets' : 'get'} a notice';
  return families == 0
      ? 'New price for new sign-ups now. $who.'
      : 'New price for new sign-ups now. $who and pay it from their renewal on or after $from.';
}

/// B-111: one number on one line, with the number keyboard, its unit, its
/// range under the field and the current value filled in.
class SettingNumberSheet extends StatefulWidget {
  const SettingNumberSheet({super.key, required this.settingKey, this.current});
  final String settingKey;
  final int? current;

  @override
  State<SettingNumberSheet> createState() => _SettingNumberSheetState();
}

class _SettingNumberSheetState extends State<SettingNumberSheet> {
  final _form = GlobalKey<FormState>();
  late final _value = TextEditingController(text: widget.current?.toString() ?? '');

  @override
  void dispose() {
    _value.dispose();
    super.dispose();
  }

  (int, int) get _range => settingRanges[widget.settingKey] ?? (0, 100000);

  @override
  Widget build(BuildContext context) {
    final (lo, hi) = _range;
    final unit = settingUnit(widget.settingKey);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 20, 20, 12 + MediaQuery.viewInsetsOf(context).bottom),
        child: Form(
          key: _form,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, spacing: 12, children: [
            Text(settingLabels[widget.settingKey] ?? widget.settingKey, style: Theme.of(context).textTheme.titleLarge),
            TextFormField(
              key: const Key('setting-value'),
              controller: _value,
              autofocus: true,
              maxLines: 1,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              decoration: InputDecoration(
                labelText: 'Value',
                suffixText: unit.isEmpty ? null : unit,
                helperText: 'From $lo to $hi',
              ),
              validator: (v) {
                final n = int.tryParse((v ?? '').trim());
                return n == null || n < lo || n > hi ? 'Enter a whole number from $lo to $hi' : null;
              },
            ),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                onPressed: () {
                  if (_form.currentState!.validate()) Navigator.pop(context, int.parse(_value.text.trim()));
                },
                child: const Text('Save'),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
