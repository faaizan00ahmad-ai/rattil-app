import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/session.dart';
import '../data/modules_repository.dart';
import '../features/donations/donate_screen.dart';
import '../data/notifications_repository.dart';
import '../features/reader/reader_home_screen.dart';
import 'notifications_screen.dart';

class ShellTab {
  const ShellTab({required this.label, required this.icon, required this.body, this.modules = const []});
  final String label;
  final IconData icon;
  final Widget body;

  /// The modules (B-068) behind this tab: shown while any of them is on for
  /// the signed-in person. Empty: always shown.
  final List<String> modules;
}

/// Common frame for every role's app: title bar, sign-out, bottom tabs.
class RoleShell extends ConsumerStatefulWidget {
  const RoleShell({
    super.key,
    required this.title,
    required this.tabs,
    this.actions = const [],
    this.onExit,
    this.exitLabel,
    this.showNotifications = true,
  });
  final String title;
  final List<ShellTab> tabs;

  /// Extra app bar buttons, e.g. the parent's Learner view.
  final List<Widget> actions;

  /// When set, the last button leaves this view (e.g. back to the parent)
  /// instead of signing out.
  final VoidCallback? onExit;
  final String? exitLabel;

  /// Free reading accounts get no notices, so no bell.
  final bool showNotifications;

  @override
  ConsumerState<RoleShell> createState() => _RoleShellState();
}

class _RoleShellState extends ConsumerState<RoleShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(sessionProvider);
    final unread = ref.watch(unreadNotificationsProvider);
    final access = ref.watch(moduleAccessProvider);
    final tabs = [for (final t in widget.tabs) if (t.modules.isEmpty || access.any(t.modules)) t];
    final index = tabs.isEmpty ? 0 : _index.clamp(0, tabs.length - 1);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
          // Quran, Adhkar and Tasbeeh, when the Admin has them on.
          const ReadShortcutButton(),
          if (widget.showNotifications)
            IconButton(
              tooltip: 'Notifications',
              icon: Badge(
                isLabelVisible: unread > 0,
                label: Text('$unread'),
                child: const Icon(Icons.notifications_none),
              ),
              onPressed: () => NotificationsScreen.open(context),
            ),
          ...widget.actions,
          // Donate (when the Admin has turned donations on); not in a
          // parent's Learner view.
          if (widget.onExit == null) const DonateAction(),
          if (widget.onExit != null)
            TextButton.icon(
              onPressed: widget.onExit,
              icon: const Icon(Icons.swap_horiz),
              label: Text(widget.exitLabel ?? 'Back'),
            )
          else
            IconButton(
              tooltip: 'Sign out',
              icon: const Icon(Icons.logout),
              onPressed: () => ref.read(sessionProvider.notifier).signOut(),
            ),
        ],
      ),
      body: Column(
        children: [
          if (user?.demo ?? false)
            Container(
              width: double.infinity,
              color: Theme.of(context).colorScheme.secondaryContainer,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: const Text('Demo mode: sample data, nothing is saved'),
            ),
          Expanded(child: tabs.isEmpty ? const NothingSwitchedOn() : tabs[index].body),
        ],
      ),
      bottomNavigationBar: tabs.length < 2
          ? null
          : NavigationBar(
              selectedIndex: index,
              onDestinationSelected: (i) => setState(() => _index = i),
              destinations: [
                for (final t in tabs) NavigationDestination(icon: Icon(t.icon), label: t.label),
              ],
            ),
    );
  }
}

/// Shown when the Admin has switched off every tab for this person.
class NothingSwitchedOn extends StatelessWidget {
  const NothingSwitchedOn({super.key});

  @override
  Widget build(BuildContext context) => const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('Nothing is switched on for your account yet.\nPlease contact the academy.', textAlign: TextAlign.center),
        ),
      );
}

/// Placeholder body for a screen that is planned but not built yet.
class ComingSoon extends StatelessWidget {
  const ComingSoon(this.what, {super.key});
  final String what;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('$what\n\nComing soon', textAlign: TextAlign.center),
        ),
      );
}
