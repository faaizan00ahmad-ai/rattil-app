import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/roles.dart';
import '../../core/theme.dart';
import '../../data/companion/companion_repository.dart';
import '../../data/donations_repository.dart';
import '../donations/donate_screen.dart';

/// The welcome screen. "Enrol your child or yourself" for new families;
/// sign-in only for learning ("I am a Parent", "I am a Learner"), and Staff
/// or Admin behind the small icon at the top right. Under them, one entry
/// to the free Islamic side (no account) and Donate.
class RolePickerScreen extends StatelessWidget {
  const RolePickerScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      body: Stack(
        children: [
          SafeArea(
            child: LayoutBuilder(
              builder: (context, box) => SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: box.maxHeight),
                  child: IntrinsicHeight(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Align(alignment: Alignment.centerRight, child: StaffSignInButton()),
                          const Text('رتّل',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontFamily: 'AmiriQuran', fontSize: 48, color: RattilColors.ink, height: 2.1)),
                          Text('Rattil', textAlign: TextAlign.center, style: text.headlineMedium),
                          const SizedBox(height: 4),
                          Text('Quran, prayer and live classes',
                              textAlign: TextAlign.center, style: text.bodyMedium?.copyWith(color: RattilColors.ink2)),
                          const SizedBox(height: 20),
                          // The free side first: the Quran, then its other sections.
                          const WelcomeQuranCard(),
                          const SizedBox(height: 10),
                          const WelcomeFreeTiles(),
                          const Spacer(),
                          const SizedBox(height: 16),
                          Glass(
                            padding: const EdgeInsets.all(14),
                            radius: 28,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text('Live 1-on-1 classes with a teacher', textAlign: TextAlign.center, style: text.bodySmall),
                                const SizedBox(height: 8),
                                FilledButton(
                                  key: const ValueKey('welcome-enrol'),
                                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(RattilType.buttonHeight + 4)),
                                  onPressed: () => context.push('/enrol'),
                                  child: const Text('Enrol your child or yourself'),
                                ),
                                const SizedBox(height: 12),
                                Text('Already enrolled? Sign in', textAlign: TextAlign.center, style: text.bodySmall),
                                const SizedBox(height: 6),
                                const Row(children: [
                                  Expanded(child: _EntryButton(label: 'I am a Parent', entry: LoginEntry.parent)),
                                  SizedBox(width: 10),
                                  Expanded(child: _EntryButton(label: 'I am a Learner', entry: LoginEntry.learner)),
                                ]),
                              ],
                            ),
                          ),
                          const _DonatePill(),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The small staff icon at the top right: Staff (Teacher, QC, Coordinator,
/// Scholar) and Admin sign in.
class StaffSignInButton extends StatelessWidget {
  const StaffSignInButton({super.key});

  static const label = 'Staff and Admin sign in';

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: Tooltip(
          message: label,
          child: Glass(
            padding: EdgeInsets.zero,
            radius: 20,
            blur: 12,
            child: InkWell(
              key: const ValueKey('staff-sign-in'),
              customBorder: const CircleBorder(),
              onTap: () => showModalBottomSheet<void>(context: context, builder: (_) => const StaffSignInSheet()),
              child: const SizedBox.square(
                dimension: 40,
                child: Icon(Icons.badge_outlined, size: 22, color: RattilColors.ink),
              ),
            ),
          ),
        ),
      );
}

/// Staff or Admin: each opens its existing sign-in.
class StaffSignInSheet extends StatelessWidget {
  const StaffSignInSheet({super.key});

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    void go(LoginEntry e) {
      Navigator.pop(context);
      context.push('/login/${e.name}');
    }

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: Text('Sign in for work', style: text.titleLarge)),
          const SizedBox(height: 8),
          ListTile(
            key: const ValueKey('staff-entry-staff'),
            leading: const Icon(Icons.badge_outlined),
            title: const Text('Staff'),
            subtitle: const Text('Teacher, QC, Coordinator, Scholar'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => go(LoginEntry.staff),
          ),
          ListTile(
            key: const ValueKey('staff-entry-admin'),
            leading: const Icon(Icons.admin_panel_settings_outlined),
            title: const Text('Admin'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => go(LoginEntry.admin),
          ),
        ]),
      ),
    );
  }
}

/// Opens the free side at [space] ("quran", "prayer", "dhikr", "hadith",
/// or null for its home). With the Admin's guest switch off, it opens the
/// free reading account's sign-in instead.
Future<void> openFreeSide(BuildContext context, WidgetRef ref, {String? space}) async {
  final c = ref.read(companionProvider);
  final open = c.hasValue ? c.value!.guest : (await ref.read(companionProvider.future).catchError((_) => Companion.off)).guest;
  if (!context.mounted) return;
  context.push(open ? (space == null ? '/explore' : '/explore?open=$space') : '/login/${LoginEntry.reader.name}');
}

/// The big black "Read the Quran" card on the welcome screen.
class WelcomeQuranCard extends ConsumerWidget {
  const WelcomeQuranCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final companion = ref.watch(companionProvider);
    final guest = companion.value?.guest ?? companion.isLoading;
    return Semantics(
      button: true,
      label: 'Read the Quran. ${guest ? 'Free, no account needed' : 'Free reading account'}',
      excludeSemantics: true,
      child: Material(
        color: RattilColors.ink,
        borderRadius: BorderRadius.circular(26),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const ValueKey('welcome-quran'),
          onTap: () => openFreeSide(context, ref, space: 'quran'),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 18, 16, 18),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Icon(Icons.menu_book_outlined, color: Colors.white, size: 30),
                  const SizedBox(height: 10),
                  Text('Read the Quran', style: text.titleLarge?.copyWith(color: Colors.white, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text(guest ? 'Free · no account needed' : 'Free reading account',
                      style: text.bodySmall?.copyWith(color: Colors.white.withValues(alpha: .75))),
                ]),
              ),
              Container(
                width: 44,
                height: 44,
                decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                child: const Icon(Icons.chevron_right, color: RattilColors.ink),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Prayer, Dhikr, Hadith and More: the free side's other sections.
class WelcomeFreeTiles extends ConsumerWidget {
  const WelcomeFreeTiles({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    Widget tile(String id, IconData icon, String label, String? space, {Key? key}) => Expanded(
          child: Glass(
            padding: EdgeInsets.zero,
            radius: 20,
            child: InkWell(
              key: key ?? ValueKey('welcome-$id'),
              onTap: () => openFreeSide(context, ref, space: space),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Column(children: [
                  Icon(icon, size: 24, color: RattilColors.ink),
                  const SizedBox(height: 4),
                  Text(label, style: text.labelMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
                ]),
              ),
            ),
          ),
        );
    return Row(children: [
      tile('prayer', Icons.access_time, 'Prayer', 'prayer'),
      const SizedBox(width: 8),
      tile('dhikr', Icons.wb_twilight_outlined, 'Dhikr', 'dhikr'),
      const SizedBox(width: 8),
      tile('hadith', Icons.library_books_outlined, 'Hadith', 'hadith'),
      const SizedBox(width: 8),
      // "More": the free side's home with every section (Scholars, Donate...).
      tile('more', Icons.more_horiz, 'More', null, key: const ValueKey('free-side')),
    ]);
  }
}

/// One entry to the free Islamic side: Quran, Prayer, Dhikr, Hadith and
/// Scholars without an account. With the Admin's guest switch off, it opens
/// the free reading account's sign-in instead.
class FreeSideCard extends ConsumerWidget {
  const FreeSideCard({super.key});

  static const title = 'Quran · Prayer · Dhikr · Hadith · Scholars';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    // QA-R4-08: the line follows the Admin's guest switch; while it loads,
    // the usual case (open) is shown and a tap waits for the real value.
    final companion = ref.watch(companionProvider);
    final guest = companion.value?.guest ?? companion.isLoading;
    final line = guest ? 'Free · no account needed' : 'Free reading account';
    const icons = [
      Icons.menu_book_outlined,
      Icons.access_time,
      Icons.wb_twilight_outlined,
      Icons.library_books_outlined,
      Icons.mosque_outlined,
    ];
    return Semantics(
      button: true,
      label: '$title. $line',
      excludeSemantics: true,
      child: Glass(
        padding: EdgeInsets.zero,
        radius: 24,
        child: InkWell(
          key: const ValueKey('free-side'),
          onTap: () async {
            final open = companion.hasValue ? guest : ((await ref.read(companionProvider.future).catchError((_) => Companion.off)).guest);
            if (context.mounted) context.push(open ? '/explore' : '/login/${LoginEntry.reader.name}');
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    for (final i in icons) ...[Icon(i, size: 18, color: RattilColors.ink), const SizedBox(width: 10)],
                  ]),
                  const SizedBox(height: 6),
                  Text(title, style: text.titleSmall, maxLines: 2, overflow: TextOverflow.ellipsis),
                  Text(line, style: text.bodySmall),
                ]),
              ),
              const Icon(Icons.chevron_right, color: RattilColors.ink2),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Donate without an account, while the Admin has donations on.
class _DonatePill extends ConsumerWidget {
  const _DonatePill();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(guestDonationsOpenProvider)) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Center(
        child: GlassPill(
          key: const ValueKey('welcome-donate'),
          label: 'Donate',
          icon: Icons.volunteer_activism_outlined,
          onTap: () => DonateScreen.open(context),
        ),
      ),
    );
  }
}

/// "I am a Parent" or "I am a Learner": a glass pill that opens the sign-in.
class _EntryButton extends StatelessWidget {
  const _EntryButton({required this.label, required this.entry});
  final String label;
  final LoginEntry entry;

  @override
  Widget build(BuildContext context) => OutlinedButton(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size.fromHeight(RattilType.buttonHeight),
          padding: const EdgeInsets.symmetric(horizontal: 10),
        ),
        onPressed: () => context.push('/login/${entry.name}'),
        // One line in a half-width pill, smaller if the text size is large.
        child: FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1)),
      );
}
