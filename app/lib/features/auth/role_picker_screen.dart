import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/roles.dart';
import '../../core/theme.dart';
import '../../data/companion/companion_repository.dart';

class RolePickerScreen extends StatelessWidget {
  const RolePickerScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: RattilColors.emerald,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Spacer(),
              const Text('رتّل',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 64, color: RattilColors.gold, fontWeight: FontWeight.bold)),
              const Text('Rattil',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 28, color: Colors.white, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              const Text('Live 1-on-1 Quran classes',
                  textAlign: TextAlign.center, style: TextStyle(color: Colors.white70)),
              const Spacer(),
              _EntryButton(label: 'I am a Parent', entry: LoginEntry.parent, primary: true),
              const SizedBox(height: 12),
              _EntryButton(label: 'I am a Learner', entry: LoginEntry.learner),
              const SizedBox(height: 12),
              _EntryButton(label: 'Staff', entry: LoginEntry.staff),
              const SizedBox(height: 12),
              _EntryButton(label: 'Admin', entry: LoginEntry.admin),
              const SizedBox(height: 12),
              TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: RattilColors.gold),
                onPressed: () => context.push('/login/${LoginEntry.reader.name}'),
                icon: const Icon(Icons.menu_book_outlined),
                label: const Text('Read Quran free'),
              ),
              const _ExploreButton(),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Explore Islam free": the Islamic companion without an account (B-078),
/// while the Admin has it on.
class _ExploreButton extends ConsumerWidget {
  const _ExploreButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(companionProvider).value?.guest != true) return const SizedBox.shrink();
    return TextButton.icon(
      style: TextButton.styleFrom(foregroundColor: RattilColors.gold),
      onPressed: () => context.push('/explore'),
      icon: const Icon(Icons.explore_outlined),
      label: const Text('Explore Islam free'),
    );
  }
}

class _EntryButton extends StatelessWidget {
  const _EntryButton({required this.label, required this.entry, this.primary = false});
  final String label;
  final LoginEntry entry;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    void go() => context.push('/login/${entry.name}');
    const pad = EdgeInsets.symmetric(vertical: 16);
    return primary
        ? FilledButton(
            style: FilledButton.styleFrom(backgroundColor: RattilColors.gold, foregroundColor: RattilColors.emeraldDark, padding: pad),
            onPressed: go,
            child: Text(label))
        : OutlinedButton(
            style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: const BorderSide(color: Colors.white54), padding: pad),
            onPressed: go,
            child: Text(label));
  }
}
