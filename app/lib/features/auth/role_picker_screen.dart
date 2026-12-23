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
    final text = Theme.of(context).textTheme;
    return Scaffold(
      body: Stack(
        children: [
          // The big faint word behind the glass, as in the design.
          Positioned.fill(
            child: Align(
              alignment: const Alignment(0, -0.35),
              child: FittedBox(
                child: Text('RATTIL',
                    style: TextStyle(fontSize: 120, fontWeight: FontWeight.w800, letterSpacing: 6, color: Colors.white.withValues(alpha: .6))),
              ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Spacer(),
                  const Text('رتّل',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontFamily: 'AmiriQuran', fontSize: 56, color: RattilColors.ink, height: 2.1)),
                  const SizedBox(height: 4),
                  Text('Rattil', textAlign: TextAlign.center, style: text.headlineMedium),
                  const SizedBox(height: 6),
                  Text('Live 1-on-1 Quran classes', textAlign: TextAlign.center, style: text.bodyMedium?.copyWith(color: RattilColors.ink2)),
                  const Spacer(),
                  Glass(
                    padding: const EdgeInsets.all(14),
                    radius: 30,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _EntryButton(label: 'I am a Parent', entry: LoginEntry.parent, primary: true),
                        const SizedBox(height: 10),
                        _EntryButton(label: 'I am a Learner', entry: LoginEntry.learner),
                        const SizedBox(height: 10),
                        Row(children: [
                          Expanded(child: _EntryButton(label: 'Staff', entry: LoginEntry.staff)),
                          const SizedBox(width: 10),
                          Expanded(child: _EntryButton(label: 'Admin', entry: LoginEntry.admin)),
                        ]),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextButton.icon(
                    onPressed: () => context.push('/login/${LoginEntry.reader.name}'),
                    icon: const Icon(Icons.menu_book_outlined),
                    label: const Text('Read Quran free'),
                  ),
                  const _ExploreButton(),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ),
        ],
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
    // The theme's one pill height, a little taller here as the page's only actions.
    const size = Size.fromHeight(RattilType.buttonHeight + 4);
    return primary
        ? FilledButton(style: FilledButton.styleFrom(minimumSize: size), onPressed: go, child: Text(label))
        : OutlinedButton(style: OutlinedButton.styleFrom(minimumSize: size), onPressed: go, child: Text(label));
  }
}
