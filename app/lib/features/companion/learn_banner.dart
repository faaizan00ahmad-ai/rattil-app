import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/roles.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../data/companion/companion_repository.dart';
import '../../data/donations_repository.dart';
import '../donations/donate_screen.dart';
import '../reader/enroll_screen.dart';

/// "Learn with Rattil" at the foot of every companion section: guests are
/// asked to create an account, free readers go to enrolment. Families and
/// staff (already with us) do not see it.
class LearnBanner extends ConsumerWidget {
  const LearnBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(sessionProvider);
    if (user != null && user.role != AppRole.reader) return const SizedBox.shrink();
    return Card(
      color: RattilColors.emerald,
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 12),
      child: ListTile(
        key: const ValueKey('learn-with-rattil'),
        leading: const Icon(Icons.school_outlined, color: RattilColors.gold),
        title: const Text(
          'Learn with Rattil',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
        ),
        subtitle: const Text('Live 1-on-1 Quran classes with a qualified teacher', style: TextStyle(color: Colors.white70)),
        trailing: const Icon(Icons.chevron_right, color: Colors.white),
        onTap: () => openLearn(context, ref),
      ),
    );
  }
}

void openLearn(BuildContext context, WidgetRef ref) {
  if (ref.read(sessionProvider) == null) {
    context.push('/signup');
  } else {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('Learn with Rattil')),
          body: const LearnWithTeacherTab(),
        ),
      ),
    );
  }
}

/// Donate, while the Admin has donations on. Guests sign in first.
class DonateTile extends ConsumerWidget {
  const DonateTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(sessionProvider);
    if (user?.role == AppRole.learner) return const SizedBox.shrink();
    final on = user == null ? (ref.watch(companionProvider).value?.donations ?? false) : ref.watch(donationsEnabledProvider);
    if (!on) return const SizedBox.shrink();
    return ListTile(
      leading: const Icon(Icons.volunteer_activism_outlined),
      title: const Text('Donate'),
      subtitle: Text(user == null ? 'Sign in to give to a cause' : 'Give to a cause'),
      onTap: () => user == null ? context.push('/login/${LoginEntry.parent.name}') : DonateScreen.open(context),
    );
  }
}
