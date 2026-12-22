import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/session.dart';
import '../core/theme.dart';
import '../data/modules_repository.dart';
import '../features/donations/donate_screen.dart';
import '../data/notifications_repository.dart';
import '../features/reader/reader_home_screen.dart';
import 'notifications_screen.dart';

/// A notice asks the shell to open a tab: the first of these labels that the
/// person has. RoleShell clears it once done.
class ShellTabRequest extends Notifier<List<String>?> {
  @override
  List<String>? build() => null;
  void open(List<String> labels) => state = labels;
  void clear() => state = null;
}

final shellTabRequestProvider = NotifierProvider<ShellTabRequest, List<String>?>(ShellTabRequest.new);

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
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    // The bell's count follows new notices without a restart.
    _tick = Timer.periodic(const Duration(seconds: 60), (_) {
      if (mounted && widget.showNotifications) ref.invalidate(notificationsProvider);
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(sessionProvider);
    final unread = ref.watch(unreadNotificationsProvider);
    final access = ref.watch(moduleAccessProvider);
    final tabs = [for (final t in widget.tabs) if (t.modules.isEmpty || access.any(t.modules)) t];
    final index = tabs.isEmpty ? 0 : _index.clamp(0, tabs.length - 1);
    ref.listen(shellTabRequestProvider, (_, labels) {
      if (labels == null) return;
      for (final l in labels) {
        final i = tabs.indexWhere((t) => t.label == l);
        if (i >= 0) {
          setState(() => _index = i);
          break;
        }
      }
      ref.read(shellTabRequestProvider.notifier).clear();
    });
    return Scaffold(
      appBar: AppBar(
        // Long titles ("Assalamu alaikum, Aisha") shrink to fit beside the
        // buttons instead of being cut off.
        title: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(widget.title)),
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
              margin: const EdgeInsets.fromLTRB(12, 0, 12, 4),
              decoration: BoxDecoration(
                color: const Color(0x80FFFFFF),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: RattilColors.glassEdge),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              child: Text('Demo mode: sample data, nothing is saved', style: Theme.of(context).textTheme.bodySmall),
            ),
          Expanded(child: tabs.isEmpty ? const NothingSwitchedOn() : tabs[index].body),
        ],
      ),
      // A floating frosted pill, like the tab bars in the design.
      bottomNavigationBar: tabs.length < 2
          ? null
          : SafeArea(
              minimum: const EdgeInsets.fromLTRB(14, 0, 14, 10),
              child: Glass(
                radius: 36,
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: MediaQuery.removePadding(
                  context: context,
                  removeBottom: true,
                  child: NavigationBarTheme(
                    // Six or more tabs: a smaller label so none wraps.
                    data: tabs.length < 6
                        ? NavigationBarTheme.of(context)
                        : NavigationBarTheme.of(context).copyWith(
                            labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(
                                  fontFamily: rattilFont,
                                  fontSize: 9.5,
                                  letterSpacing: -0.2,
                                  fontWeight: s.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
                                  color: s.contains(WidgetState.selected) ? RattilColors.ink : RattilColors.ink2,
                                )),
                          ),
                    child: NavigationBar(
                    selectedIndex: index,
                    onDestinationSelected: (i) => setState(() => _index = i),
                    destinations: [
                      for (final t in tabs) NavigationDestination(icon: Icon(t.icon), label: t.label),
                    ],
                  ),
                  ),
                ),
              ),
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
