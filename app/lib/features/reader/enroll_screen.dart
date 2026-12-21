import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/domain.dart';
import '../../core/session.dart';
import '../../data/catalog.dart';
import '../../shared/async_view.dart';
import '../../shared/text_dialog.dart';
import '../parent/onboarding/learner_draft.dart';
import '../parent/onboarding/onboarding_controller.dart';

/// "Learn with a teacher": courses and prices, then Enroll. Enrolling turns
/// the reading account into a parent account (same login, so bookmarks and
/// the reading place stay) and opens the normal onboarding. An adult
/// enrolling themselves is a parent account with one adult learner: them.
class LearnWithTeacherTab extends ConsumerWidget {
  const LearnWithTeacherTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    return AsyncView(
      value: ref.watch(catalogProvider),
      onRetry: () => ref.invalidate(catalogProvider),
      builder: (catalog) => ListView(padding: const EdgeInsets.all(16), children: [
        Text('Live 1-on-1 Quran classes', style: text.titleLarge),
        const SizedBox(height: 8),
        const Text('A qualified teacher teaches each learner on video, five days a week, at a time that suits your family. '
            'A QC checks every class and sends you a short report.'),
        const SizedBox(height: 16),
        Text('Courses', style: text.titleMedium),
        for (final c in Course.values) ListTile(dense: true, leading: const Icon(Icons.check_circle_outline), title: Text(c.label)),
        const SizedBox(height: 8),
        Text('Monthly prices', style: text.titleMedium),
        for (final p in catalog.plans)
          ListTile(
            title: Text(p.name),
            subtitle: Text([for (final c in p.prices.keys) money(p.prices[c]!, c)].join(' · ')),
          ),
        if (catalog.siblingDiscountPct > 0)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text('Brothers and sisters get ${catalog.siblingDiscountPct}% off.'),
          ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: () => _enroll(context, ref, adult: false),
          icon: const Icon(Icons.family_restroom),
          label: const Text('Enroll my children'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () => _enroll(context, ref, adult: true),
          icon: const Icon(Icons.person_outline),
          label: const Text('Enroll myself (adult)'),
        ),
        const SizedBox(height: 8),
        const Text('Your account becomes a parent account. Your bookmarks and reading place stay.'),
      ]),
    );
  }

  Future<void> _enroll(BuildContext context, WidgetRef ref, {required bool adult}) async {
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(adult ? 'Enroll yourself' : 'Enroll your children'),
        content: const Text('Your reading account becomes a parent account, then you add the family details and learners. '
            'Your bookmarks and reading place stay.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Continue')),
        ],
      ),
    );
    if (ok != true) return;
    final name = ref.read(sessionProvider)?.name ?? '';
    try {
      final onboarding = ref.read(onboardingProvider.notifier);
      if (adult && ref.read(onboardingProvider).learners.isEmpty) {
        onboarding.addLearner(LearnerDraft(fullName: name, category: LearnerCategory.adult, level: 'Reads slowly'));
      }
      await ref.read(sessionProvider.notifier).becomeParent();
    } on PostgrestException catch (e) {
      showMessage(messenger, e.message);
    } on StateError catch (e) {
      showMessage(messenger, e.message);
    } catch (_) {
      showMessage(messenger, 'Could not continue. Check your connection and try again.');
    }
  }
}
