import 'package:rattil/core/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/config.dart';
import '../../../core/domain.dart';
import '../../../core/session.dart';
import '../../../data/catalog.dart';
import 'enrol_who.dart';
import 'learner_draft.dart';
import 'learner_form_screen.dart';
import 'onboarding_controller.dart';
import 'pricing.dart';
import '../../../shared/async_view.dart';

/// Three steps: family details → learners → review and price.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  static const _titles = ['Your family', 'Learners', 'Review'];

  @override
  void initState() {
    super.initState();
    _loadTimezone();
  }

  /// The phone's zone preselects the home zone, unless one was given already.
  Future<void> _loadTimezone() async {
    if (ref.read(onboardingProvider).phoneZone != null) return;
    String tz;
    try {
      tz = (await FlutterTimezone.getLocalTimezone()).identifier;
    } catch (_) {
      tz = clock.now().timeZoneName; // tests and unsupported platforms
    }
    if (mounted && ref.read(onboardingProvider).phoneZone == null) {
      ref.read(onboardingProvider.notifier).setPhoneZone(tz);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(onboardingProvider);
    final ctrl = ref.read(onboardingProvider.notifier);
    final catalog = ref.watch(catalogProvider);

    return PopScope(
      canPop: state.step == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) ctrl.setStep(state.step - 1);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text('Step ${state.step + 1} of 3 · ${_titles[state.step]}'),
          leading: state.step == 0 ? null : BackButton(onPressed: () => ctrl.setStep(state.step - 1)),
          actions: [
            IconButton(
              tooltip: 'Sign out',
              icon: const Icon(Icons.logout),
              onPressed: () => ref.read(sessionProvider.notifier).signOut(),
            ),
          ],
        ),
        body: catalog.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text('Could not load plans and class times.\n${friendlyError(e)}', textAlign: TextAlign.center),
                const SizedBox(height: 12),
                OutlinedButton(onPressed: () => ref.invalidate(catalogProvider), child: const Text('Try again')),
              ]),
            ),
          ),
          data: (catalog) => switch (state.step) {
            0 => _FamilyStep(state: state),
            1 => _LearnersStep(state: state, catalog: catalog),
            _ => _ReviewStep(state: state, catalog: catalog),
          },
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- step 1
class _FamilyStep extends ConsumerWidget {
  const _FamilyStep({required this.state});
  final OnboardingState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ctrl = ref.read(onboardingProvider.notifier);
    final name = ref.watch(sessionProvider)?.name ?? '';
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text('Assalamu alaikum${name.isEmpty ? '' : ', $name'}', style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: 8),
        const Text('Tell us where you live. Prices and class times are shown for your country and time zone.'),
        const SizedBox(height: 20),
        Text('Country', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        for (final c in Country.values)
          Card(
            child: ListTile(
              title: Text(c.label),
              subtitle: Text('Pay in ${c.currency}'),
              trailing: Icon(c == state.country ? Icons.check_circle : Icons.circle_outlined,
                  color: c == state.country ? Theme.of(context).colorScheme.primary : null),
              onTap: () => ctrl.setCountry(c),
            ),
          ),
        const SizedBox(height: 12),
        _HomeZoneRow(state: state),
        const SizedBox(height: 20),
        TextFormField(
          initialValue: state.phone,
          keyboardType: TextInputType.phone,
          autofillHints: const [AutofillHints.telephoneNumber],
          decoration: const InputDecoration(
            labelText: 'Mobile number (optional)',
            helperText: 'Only our office can see this. Teachers never do.',
          ),
          onChanged: ctrl.setPhone,
        ),
        const SizedBox(height: 28),
        FilledButton(onPressed: () => ctrl.setStep(1), child: const Text('Next: add learners')),
      ],
    );
  }
}

/// "Home time zone" with the place and Change (R5-11): class times use it.
class _HomeZoneRow extends ConsumerWidget {
  const _HomeZoneRow({required this.state});
  final OnboardingState state;

  Future<void> _change(BuildContext context, WidgetRef ref) async {
    final zones = zoneChoices(state.country, state.phoneZone);
    final picked = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text('Home time zone', style: Theme.of(c).textTheme.titleLarge),
            ),
            for (final z in zones)
              ListTile(
                key: ValueKey('zone-${z.id}'),
                title: Text(z.region.isEmpty ? z.place : '${z.place} (${z.region})'),
                trailing: Icon(z.id == state.timezone ? Icons.check_circle : Icons.circle_outlined,
                    color: z.id == state.timezone ? Theme.of(c).colorScheme.primary : null),
                onTap: () => Navigator.pop(c, z.id),
              ),
          ]),
        ),
      ),
    );
    if (picked != null) ref.read(onboardingProvider.notifier).setTimezone(picked);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Home time zone', style: text.titleSmall),
            const SizedBox(height: 2),
            Text(zonePlace(state.timezone), key: const ValueKey('home-zone-place')),
          ]),
        ),
        TextButton(onPressed: () => _change(context, ref), child: const Text('Change')),
      ]),
      if (state.zoneNeedsCheck)
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Text('Check this is where you live. Class times use it.', style: text.bodySmall),
        ),
    ]);
  }
}

// ---------------------------------------------------------------- step 2
class _LearnersStep extends ConsumerWidget {
  const _LearnersStep({required this.state, required this.catalog});
  final OnboardingState state;
  final Catalog catalog;

  Future<void> _edit(BuildContext context, WidgetRef ref, [int? index, LearnerDraft? prefill]) async {
    final result = await Navigator.of(context).push<LearnerDraft>(MaterialPageRoute(
      builder: (_) => LearnerFormScreen(
        catalog: catalog,
        country: state.country,
        initial: index == null ? null : state.learners[index],
        prefill: prefill,
      ),
    ));
    if (result == null) return;
    final ctrl = ref.read(onboardingProvider.notifier);
    index == null ? ctrl.addLearner(result) : ctrl.updateLearner(index, result);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final quote = PriceQuote.of(catalog, state.country.currency, state.learners);
    final slots = {for (final s in catalog.slots) s.id: s};
    // "Who is learning?" from Enrol: the person's own learner comes first.
    final who = ref.watch(enrolWhoProvider);
    final myName = ref.watch(sessionProvider)?.name ?? '';
    final addMe = (who?.includesMe ?? false) && state.learners.isEmpty;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(switch (who) {
          EnrolWho.myself => 'Add yourself as the learner.',
          EnrolWho.both => 'Add yourself first, then each child.',
          _ => 'Add each child who will learn. You can add yourself too.',
        }),
        const SizedBox(height: 16),
        for (var i = 0; i < state.learners.length; i++)
          Card(
            child: ListTile(
              title: Text(state.learners[i].fullName),
              subtitle: Text([
                state.learners[i].course.label,
                '${state.learners[i].classMinutes} min',
                if (state.learners[i].teacherGender case final g?) '${g.label} teacher',
                if (slots[state.learners[i].preferredSlotId] case final s?) s.localLabel(),
              ].join(' · ')),
              onTap: () => _edit(context, ref, i),
              trailing: IconButton(
                tooltip: 'Remove ${state.learners[i].fullName}',
                icon: const Icon(Icons.delete_outline),
                onPressed: () => ref.read(onboardingProvider.notifier).removeLearner(i),
              ),
            ),
          ),
        const SizedBox(height: 8),
        if (addMe) ...[
          FilledButton.icon(
            key: const ValueKey('add-myself'),
            icon: const Icon(Icons.person_outline),
            label: const Text('Add myself'),
            onPressed: () => _edit(context, ref, null, selfLearnerDraft(myName)),
          ),
          const SizedBox(height: 8),
        ],
        if (who != EnrolWho.myself || state.learners.isNotEmpty || !addMe)
          OutlinedButton.icon(
            icon: const Icon(Icons.person_add_alt),
            label: Text(state.learners.isEmpty
                ? (addMe ? 'Add a child' : 'Add a learner')
                : (who == EnrolWho.both ? 'Add a child' : 'Add another learner')),
            onPressed: state.learners.length >= maxLearnersPerFamily ? null : () => _edit(context, ref),
          ),
        if (state.learners.length >= maxLearnersPerFamily)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text('A family account can have up to $maxLearnersPerFamily learners.'),
          ),
        if (state.learners.length > 1 && catalog.siblingDiscountPct > 0)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text('Siblings get ${catalog.siblingDiscountPct}% off.'),
          ),
        const SizedBox(height: 28),
        if (state.learners.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text('Monthly total: ${quote.format(quote.total)}', style: Theme.of(context).textTheme.titleMedium),
          ),
        FilledButton(
          onPressed: state.learners.isEmpty ? null : () => ref.read(onboardingProvider.notifier).setStep(2),
          child: const Text('Next: review'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- step 3
class _ReviewStep extends ConsumerStatefulWidget {
  const _ReviewStep({required this.state, required this.catalog});
  final OnboardingState state;
  final Catalog catalog;

  @override
  ConsumerState<_ReviewStep> createState() => _ReviewStepState();
}

class _ReviewStepState extends ConsumerState<_ReviewStep> {
  bool _busy = false;
  String? _error;

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(onboardingProvider.notifier).submit();
      // Team first, then pay (B-013): nothing is paid now.
      messenger.showSnackBar(const SnackBar(
        content: Text('Saved. A coordinator finds your Teacher and QC. We tell you when your team is ready, then you pay to start.'),
      ));
    } on PostgrestException catch (e) {
      setState(() => _error = userMessage(e));
    } catch (_) {
      setState(() => _error = 'Could not save. Check your connection and try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final ctrl = ref.read(onboardingProvider.notifier);
    final quote = PriceQuote.of(widget.catalog, state.country.currency, state.learners);
    final text = Theme.of(context).textTheme;

    Widget row(String label, String amount, {TextStyle? style}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(children: [Expanded(child: Text(label, style: style)), Text(amount, style: style)]),
        );

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text('Monthly price', style: text.titleLarge),
        const SizedBox(height: 4),
        const Text('Nothing to pay now. A coordinator holds a Teacher and QC for you, then you pay to start: monthly in advance. The first class is an assessment.'),
        const SizedBox(height: 16),
        for (final line in quote.lines)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(line.learner.fullName, style: text.titleMedium),
                const SizedBox(height: 6),
                row('${line.learner.classMinutes}-minute classes, 5 days a week', quote.format(line.base)),
                if (line.femalePremium > 0) row('Female teacher', quote.format(line.femalePremium)),
                if (line.recording > 0) row('Class recordings', quote.format(line.recording)),
                if (line.siblingDiscount > 0)
                  row('Sibling discount', '−${quote.format(line.siblingDiscount)}'),
              ]),
            ),
          ),
        const Divider(height: 32),
        row('Total per month', quote.format(quote.total), style: text.titleLarge),
        const SizedBox(height: 20),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          value: state.acceptedTerms,
          onChanged: (v) => ctrl.setAcceptedTerms(v ?? false),
          title: const Text('I agree to the terms and privacy policy, and I give consent for my children\'s details to be used for their classes.'),
          subtitle: Text('Privacy policy version ${widget.catalog.policyVersion}. You can withdraw consent later in Account.'),
        ),
        Wrap(spacing: 4, children: [
          TextButton(onPressed: () => _readPolicy(context, terms: true), child: const Text('Read the terms')),
          TextButton(onPressed: () => _readPolicy(context, terms: false), child: const Text('Read the privacy policy')),
        ]),
        if (state.anyRecording)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: state.acceptedRecording,
            onChanged: (v) => ctrl.setAcceptedRecording(v ?? false),
            title: const Text('I consent to classes being recorded. Recordings are kept for 1 month and shown only to me, the QC and the academy.'),
          ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
        ],
        const SizedBox(height: 20),
        FilledButton(
          onPressed: state.canSubmit && !_busy ? _submit : null,
          child: _busy
              ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : const Text('Save and send to a coordinator'),
        ),
      ],
    );
  }
}

/// The terms or privacy policy before agreeing: the website's full text when
/// the build has its link, else the key points the app itself enforces.
Future<void> _readPolicy(BuildContext context, {required bool terms}) async {
  final url = terms ? AppConfig.termsUrl : AppConfig.privacyUrl;
  if (url.isNotEmpty && await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication)) return;
  if (!context.mounted) return;
  final points = terms
      ? const [
          'Classes are paid monthly in advance and renew on the 1st. You get a reminder 7 days before.',
          'Cancel a class 12 or more hours ahead for a makeup class (up to 2 a month). Later, it counts as taken.',
          'If we cancel, or a Teacher or QC is absent, you get a makeup within 7 days or a credit.',
          'Cancel the subscription in Account at any time; it ends at the end of the paid month.',
          'UK and Ireland: 14 days to change your mind from sign-up.',
          'Price changes come with 30 days\' notice and the option to cancel.',
        ]
      : const [
          'We keep only what classes need: your contact details and each learner\'s name, age, level and goals.',
          'A Teacher and a QC are in every class; the QC sends you a report after each one.',
          'Classes are recorded only if you add recording and agree; recordings are deleted after 30 days.',
          'Learners see only their own classes, homework and reports, and message only their Teacher and QC.',
          'You can withdraw consent, download your data or delete the account in Account.',
        ];
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 10, children: [
          Text(terms ? 'Terms: the key points' : 'Privacy: the key points', style: Theme.of(c).textTheme.titleLarge),
          for (final p in points) Text('• $p'),
          Text('The full text is on the academy\'s website.', style: Theme.of(c).textTheme.bodySmall),
        ]),
      ),
    ),
  );
}
