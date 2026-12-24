import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/domain.dart';
import '../../../core/theme.dart';
import 'learner_draft.dart';

/// "Who is learning?", asked once when someone enrols from the welcome
/// screen. It only shapes the Learners step of the onboarding: the account
/// is always a parent (family) account, and an adult learner is a learner
/// of that family ("An adult (or me)" in the learner form).
enum EnrolWho {
  children('My child / children', 'Children learn; you manage the account', Icons.child_care_outlined),
  myself('Myself', 'An adult learning for yourself', Icons.person_outline),
  both('Both', 'You and your children', Icons.groups_outlined);

  const EnrolWho(this.label, this.line, this.icon);
  final String label;
  final String line;
  final IconData icon;

  /// Whether the person learns too (their own learner is offered first).
  bool get includesMe => this != EnrolWho.children;
}

class EnrolWhoController extends Notifier<EnrolWho?> {
  @override
  EnrolWho? build() => null;

  void choose(EnrolWho? who) => state = who;
}

/// The answer, kept while the person signs up and fills the onboarding.
final enrolWhoProvider = NotifierProvider<EnrolWhoController, EnrolWho?>(EnrolWhoController.new);

/// The person's own learner, filled from their name: an adult. They still
/// choose gender, course and class time.
LearnerDraft selfLearnerDraft(String name) => LearnerDraft(fullName: name.trim(), category: LearnerCategory.adult);

/// The first step of "Enrol your child or yourself": who is learning. Then
/// the parent sign-up, onboarding (learners), price review and payment.
class EnrolWhoScreen extends ConsumerWidget {
  const EnrolWhoScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Enrol')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(pageGutter, 4, pageGutter, 24),
        children: [
          Text('Who is learning?', style: text.headlineMedium),
          Text('Live 1-on-1 Quran classes with a teacher', style: text.bodySmall),
          const SizedBox(height: 16),
          for (final w in EnrolWho.values) ...[
            Glass(
              padding: EdgeInsets.zero,
              radius: 22,
              child: InkWell(
                key: ValueKey('enrol-who-${w.name}'),
                onTap: () {
                  ref.read(enrolWhoProvider.notifier).choose(w);
                  context.push('/signup');
                },
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
                  child: Row(children: [
                    Icon(w.icon, size: 24, color: RattilColors.ink),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(w.label, style: text.titleMedium),
                        Text(w.line, style: text.bodySmall),
                      ]),
                    ),
                    const Icon(Icons.chevron_right, color: RattilColors.ink2),
                  ]),
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
          Text('Next: create your account, add the learners, check the price and pay.', style: text.bodySmall),
        ],
      ),
    );
  }
}
