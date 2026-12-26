import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

import '../core/demo_people.dart';
import '../core/error_reporting.dart';
import '../core/live_data.dart';
import '../core/roles.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../data/donations_repository.dart';
import '../data/modules_repository.dart';
import '../features/donations/donate_screen.dart';
import '../data/notifications_repository.dart';
import '../features/companion/companion_spaces.dart';
import 'my_pay_screen.dart';
import '../features/safeguarding/safeguarding_screens.dart';
import 'notifications_screen.dart';
import 'pill_nav_bar.dart';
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

/// B-105: asks first, for every role. R5-12: never shows an error; sign-out
/// always ends on the Welcome screen (offline too).
Future<void> confirmSignOut(BuildContext context, WidgetRef ref) async {
  final sure = await confirmAction(context,
      title: 'Sign out of Rattil?', message: 'You can sign in again at any time.', confirm: 'Sign out');
  if (!sure) return;
  try {
    await ref.read(sessionProvider.notifier).signOut();
  } catch (e, s) {
    reportError(e, s, where: 'confirmSignOut');
  }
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
///
/// Staff (Teacher, QC, Coordinator, Admin, Scholar) keep their work as the
/// front; while the companion is on for them a book button in the app bar
/// (tooltip "Quran, Prayer and Dhikr") opens the Quran, Prayer and Dhikr spaces, with "‹ Back to work". For a Parent, Learner
/// or Reader this is the Classes space inside [HomeFront] ([onHome] set).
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
    this.onHome,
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

  /// Set when this is the Classes space of a Home front: a "‹ Home" pill
  /// takes the place of the title.
  final VoidCallback? onHome;

  @override
  ConsumerState<RoleShell> createState() => _RoleShellState();
}

class _RoleShellState extends ConsumerState<RoleShell> {
  int _index = 0;

  /// Staff only: the Quran and Dhikr spaces are open.
  bool _companion = false;
  bool _companionBuilt = false;
  final _companionKey = GlobalKey<StaffCompanionState>();

  @override
  void initState() {
    super.initState();
    // A notice tapped before this shell was built (the Classes space opens
    // for it) still picks its tab.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final labels = ref.read(shellTabRequestProvider);
      if (labels != null) _openTab(labels);
    });
  }

  List<ShellTab> _visibleTabs() {
    final access = ref.read(moduleAccessProvider);
    return [for (final t in widget.tabs) if (t.modules.isEmpty || access.any(t.modules)) t];
  }

  void _openTab(List<String> labels) {
    final tabs = _visibleTabs();
    for (final l in labels) {
      final i = tabs.indexWhere((t) => t.label == l);
      if (i >= 0) {
        setState(() {
          _index = i;
          _companion = false;
        });
        break;
      }
    }
    ref.read(shellTabRequestProvider.notifier).clear();
  }

  static bool _isStaff(AppRole? role) =>
      role != null && role != AppRole.parent && role != AppRole.learner && role != AppRole.reader;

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
      if (labels != null) _openTab(labels);
    });
    final staff = user != null && (user.role == AppRole.teacher || user.role == AppRole.qc);
    final team = staff ? ref.watch(staffTeamNameProvider).value : null;
    // B-105: staff see who they are: "Ustadha Amina · Team Amina".
    final title = staff ? [user.name, ?team].join(' · ') : widget.title;
    // Staff with the companion on get the "Quran, Prayer and Dhikr" button.
    final offer = _isStaff(user?.role) && widget.onHome == null
        ? (ref.watch(companionOfferProvider).value ?? CompanionOffer.none)
        : CompanionOffer.none;
    final inSpace = widget.onHome != null;
    final work = Scaffold(
      appBar: AppBar(
        leadingWidth: inSpace ? 128 : null,
        leading: inSpace
            ? Padding(
                padding: const EdgeInsets.only(left: 12),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: GlassPill(key: const ValueKey('space-home'), label: 'Home', back: true, strong: true, onTap: widget.onHome!),
                ),
              )
            : null,
        // Long titles ("Assalamu alaikum, Aisha") shrink to fit beside the
        // buttons instead of being cut off.
        title: inSpace ? null : FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(title)),
        actions: [
          // B-280: staff open Quran, Prayer and Dhikr from here, before the bell.
          if (offer.any)
            IconButton(
              key: const ValueKey('staff-companion-button'),
              tooltip: 'Quran, Prayer and Dhikr',
              icon: const Icon(Icons.menu_book_outlined),
              onPressed: () => setState(() {
                _companion = true;
                _companionBuilt = true;
              }),
            ),
          if (widget.showNotifications) NotificationsBell(unread: unread),
          ...widget.actions,
          if (widget.onExit != null)
            TextButton.icon(
              onPressed: widget.onExit,
              icon: const Icon(Icons.swap_horiz),
              label: Text(widget.exitLabel ?? 'Back'),
            )
          else
            // B-105: My pay, Learner view, Donate and Sign out live here.
            ProfileButton(name: user?.name ?? '', team: team, entries: widget.menu),
          const SizedBox(width: 4),
        ],
      ),
      body: Column(
        children: [
          if (user?.demo ?? false) const DemoBanner(),
          // B-026: the named safeguarding lead and deputy open concerns here.
          if (widget.onExit == null) const SafeguardingLeadBar(),
          Expanded(child: tabs.isEmpty ? const NothingSwitchedOn() : tabs[index].body),
        ],
      ),
      bottomNavigationBar: tabs.length < 2
          ? null
          : PillNavBar(
              items: [for (final t in tabs) PillNavItem(label: t.label, icon: t.icon)],
              selected: index,
              onSelect: (i) => setState(() => _index = i),
            ),
    );
    if (!_isStaff(user?.role) || inSpace) return work;
    final open = _companion && offer.any && _companionBuilt;
    return PopScope(
      canPop: !open,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        final c = _companionKey.currentState;
        if (c != null && c.canPopInner) {
          c.popInner();
        } else {
          setState(() => _companion = false);
        }
      },
      // Heroes (a message's own) fly only on the side on screen.
      child: IndexedStack(index: open ? 1 : 0, children: [
        HeroMode(enabled: !open, child: work),
        HeroMode(
          enabled: open,
          child: offer.any && _companionBuilt
              ? StaffCompanion(key: _companionKey, offer: offer, onBack: () => setState(() => _companion = false))
              : const SizedBox.shrink(),
        ),
      ]),
    );
  }
}

/// Staff's Quran, Prayer and Dhikr spaces, opened from the app-bar book button:
/// "‹ Back to work" on the left, Quran | Prayer | Dhikr on the right.
class StaffCompanion extends StatefulWidget {
  const StaffCompanion({super.key, required this.offer, required this.onBack});
  final CompanionOffer offer;
  final VoidCallback onBack;

  @override
  State<StaffCompanion> createState() => StaffCompanionState();
}

class StaffCompanionState extends State<StaffCompanion> {
  CompanionSpaceKind? _kind;
  final _built = <CompanionSpaceKind>{};
  final _keys = {for (final k in CompanionSpaceKind.values) k: GlobalKey<CompanionSpaceState>()};

  CompanionSpaceKind get _current {
    final kinds = _kinds;
    return kinds.contains(_kind) ? _kind! : kinds.first;
  }

  List<CompanionSpaceKind> get _kinds => [
        for (final k in CompanionSpaceKind.values)
          if (widget.offer.has(k)) k,
      ];

  bool get canPopInner => _keys[_current]?.currentState?.canPopInner ?? false;
  void popInner() => _keys[_current]?.currentState?.popInner();

  @override
  Widget build(BuildContext context) {
    final kinds = _kinds;
    if (kinds.isEmpty) return const SizedBox.shrink();
    final kind = _current;
    _built.add(kind);
    Widget header() => SpaceHeader(
          back: GlassPill(key: const ValueKey('back-to-work'), label: 'Back to work', back: true, onTap: widget.onBack),
          trailing: kinds.length < 2
              ? null
              : SegmentedButton<CompanionSpaceKind>(
                  key: const ValueKey('staff-space-switch'),
                  segments: [
                    for (final k in kinds)
                      ButtonSegment(
                        value: k,
                        label: Text(switch (k) {
                          CompanionSpaceKind.quran => 'Quran',
                          CompanionSpaceKind.prayer => 'Prayer',
                          CompanionSpaceKind.dhikr => 'Dhikr',
                        }),
                      ),
                  ],
                  selected: {kind},
                  showSelectedIcon: false,
                  onSelectionChanged: (v) => setState(() => _kind = v.first),
                ),
        );
    return IndexedStack(index: kinds.indexOf(kind), children: [
      for (final k in kinds)
        HeroMode(
          enabled: k == kind,
          child: _built.contains(k) ? CompanionSpace(key: _keys[k], kind: k, header: header()) : const SizedBox.shrink(),
        ),
    ]);
  }
}

/// The notifications bell with the unread count.
class NotificationsBell extends StatelessWidget {
  const NotificationsBell({super.key, required this.unread});
  final int unread;

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: 'Notifications',
        icon: Badge(
          isLabelVisible: unread > 0,
          label: Text('$unread'),
          child: const Icon(Icons.notifications_none),
        ),
        onPressed: () => NotificationsScreen.open(context),
      );
}

/// "Demo: sample data, nothing is saved", on one line on every role's front.
class DemoBanner extends StatelessWidget {
  const DemoBanner({super.key, this.margin = const EdgeInsets.fromLTRB(12, 0, 12, 4)});
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        margin: margin,
        decoration: BoxDecoration(
          color: const Color(0x80FFFFFF),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: RattilColors.glassEdge),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        child: Text('Demo: sample data, nothing is saved',
            maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
      );
}

/// The avatar that opens the profile menu (B-105).
class ProfileButton extends ConsumerWidget {
  const ProfileButton({super.key, required this.name, required this.team, required this.entries, this.radius = 16});
  final String name;
  final double radius;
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
          radius: radius,
          backgroundColor: RattilColors.ink,
          child: Text(initials(name),
              style: TextStyle(fontFamily: rattilFont, color: Colors.white, fontSize: radius > 16 ? 15 : 13, fontWeight: FontWeight.w600)),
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
