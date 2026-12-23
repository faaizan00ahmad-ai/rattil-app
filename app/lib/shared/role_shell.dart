import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

import '../core/demo_people.dart';
import '../core/live_data.dart';
import '../core/roles.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../data/donations_repository.dart';
import '../data/modules_repository.dart';
import '../features/donations/donate_screen.dart';
import '../data/notifications_repository.dart';
import '../features/reader/reader_home_screen.dart';
import 'my_pay_screen.dart';
import 'notifications_screen.dart';
import 'text_dialog.dart';

/// A notice asks the shell to open a tab: the first of these labels that the
/// person has. RoleShell clears it once done.
class ShellTabRequest extends Notifier<List<String>?> {
  @override
  List<String>? build() => null;
  void open(List<String> labels) => state = labels;
  void clear() => state = null;
}

final shellTabRequestProvider = NotifierProvider<ShellTabRequest, List<String>?>(ShellTabRequest.new);

/// B-105: the signed-in Teacher's or QC's team name ("Team Amina"), or null.
final staffTeamNameProvider = FutureProvider<String?>((ref) async {
  final user = ref.watch(sessionProvider);
  if (user == null || (user.role != AppRole.teacher && user.role != AppRole.qc)) return null;
  if (user.demo) return DemoWorld.teamName;
  try {
    final row = await Supabase.instance.client
        .from('teams')
        .select('name')
        .or('teacher_id.eq.${user.id},qc_id.eq.${user.id}')
        .eq('active', true)
        .limit(1)
        .maybeSingle();
    return row?['name'] as String?;
  } catch (_) {
    return null;
  }
});

/// B-105: one entry in the profile menu (e.g. the parent's Learner view).
class ProfileMenuEntry {
  const ProfileMenuEntry({required this.label, required this.icon, required this.onTap});
  final String label;
  final IconData icon;
  final void Function(BuildContext context) onTap;
}

/// B-105: asks first, for every role.
Future<void> confirmSignOut(BuildContext context, WidgetRef ref) async {
  final sure = await confirmAction(context,
      title: 'Sign out of Rattil?', message: 'You can sign in again at any time.', confirm: 'Sign out');
  if (sure) await ref.read(sessionProvider.notifier).signOut();
}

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
    this.menu = const [],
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

  /// B-105: role entries for the profile menu (Learner view, Settings...),
  /// shown above Donate and Sign out.
  final List<ProfileMenuEntry> menu;

  @override
  ConsumerState<RoleShell> createState() => _RoleShellState();
}

class _RoleShellState extends ConsumerState<RoleShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(sessionProvider);
    final unread = ref.watch(unreadNotificationsProvider);
    // B-156: the bell follows new notices (Realtime, or every 30 seconds).
    if (widget.showNotifications) ref.listen(liveTickProvider('notifications'), (_, _) => ref.invalidate(notificationsProvider));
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
    final staff = user != null && (user.role == AppRole.teacher || user.role == AppRole.qc);
    final team = staff ? ref.watch(staffTeamNameProvider).value : null;
    // B-105: staff see who they are: "Ustadha Amina · Team Amina".
    final title = staff ? [user.name, ?team].join(' · ') : widget.title;
    return Scaffold(
      appBar: AppBar(
        // Long titles ("Assalamu alaikum, Aisha") shrink to fit beside the
        // buttons instead of being cut off.
        title: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(title)),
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
          if (widget.onExit != null)
            TextButton.icon(
              onPressed: widget.onExit,
              icon: const Icon(Icons.swap_horiz),
              label: Text(widget.exitLabel ?? 'Back'),
            )
          else
            // B-105: My pay, Learner view, Donate and Sign out live here.
            _ProfileButton(name: user?.name ?? '', team: team, entries: widget.menu),
          const SizedBox(width: 4),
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
                    // Six or more tabs: 11 px labels (never smaller, B-103).
                    data: tabs.length < 6
                        ? NavigationBarTheme.of(context)
                        : NavigationBarTheme.of(context).copyWith(
                            labelTextStyle: WidgetStateProperty.resolveWith((s) => TextStyle(
                                  fontFamily: rattilFont,
                                  fontSize: 11,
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

class _ProfileButton extends ConsumerWidget {
  const _ProfileButton({required this.name, required this.team, required this.entries});
  final String name;
  final String? team;
  final List<ProfileMenuEntry> entries;

  static String initials(String name) {
    final words = name.split(' ').where((w) => w.isNotEmpty && w[0].toUpperCase() != w[0].toLowerCase()).toList();
    if (words.isEmpty) return '?';
    // "Ustadha Amina" → "A": titles are skipped.
    const titles = {'ustadha', 'ustadh', 'shaykh', 'sheikh', 'dr', 'mr', 'mrs', 'ms'};
    final real = words.where((w) => !titles.contains(w.toLowerCase())).toList();
    final use = real.isEmpty ? words : real;
    return (use.first[0] + (use.length > 1 ? use.last[0] : '')).toUpperCase();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final role = ref.watch(sessionProvider)?.role;
    final donate = ref.watch(donationsEnabledProvider);
    final access = ref.watch(moduleAccessProvider);
    final pay = (role == AppRole.teacher && access.on('teacher_pay')) || role == AppRole.qc;
    final text = Theme.of(context).textTheme;
    return PopupMenuButton<void Function()>(
      tooltip: 'Profile',
      position: PopupMenuPosition.under,
      onSelected: (go) => go(),
      itemBuilder: (menuContext) => [
        PopupMenuItem<void Function()>(
          enabled: false,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name, style: text.titleSmall?.copyWith(color: RattilColors.ink)),
            if (team != null) Text(team!, style: text.bodySmall),
          ]),
        ),
        const PopupMenuDivider(),
        for (final e in entries)
          PopupMenuItem(value: () => e.onTap(context), child: ListTile(leading: Icon(e.icon), title: Text(e.label), contentPadding: EdgeInsets.zero)),
        if (pay)
          PopupMenuItem(
            value: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => Scaffold(appBar: AppBar(title: const Text('My pay')), body: const MyPayScreen()))),
            child: const ListTile(leading: Icon(Icons.payments_outlined), title: Text('My pay'), contentPadding: EdgeInsets.zero),
          ),
        if (donate)
          PopupMenuItem(
            value: () => DonateScreen.open(context),
            child: const ListTile(leading: Icon(Icons.volunteer_activism_outlined), title: Text('Donate'), contentPadding: EdgeInsets.zero),
          ),
        PopupMenuItem(
          value: () => confirmSignOut(context, ref),
          child: const ListTile(leading: Icon(Icons.logout), title: Text('Sign out'), contentPadding: EdgeInsets.zero),
        ),
      ],
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: CircleAvatar(
          radius: 16,
          backgroundColor: RattilColors.ink,
          child: Text(initials(name), style: const TextStyle(fontFamily: rattilFont, color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600)),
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
