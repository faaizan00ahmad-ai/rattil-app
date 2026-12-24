import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../data/companion/companion_prefs.dart';
import '../../data/companion/companion_repository.dart';
import '../../data/companion/prayer.dart';
import '../../data/companion/prayer_alerts.dart';
import '../../shared/pill_nav_bar.dart';
import '../reader/adhkar_screens.dart';
import '../reader/quran_screens.dart';
import '../reader/tasbeeh_screen.dart';
import 'about_content_screen.dart';
import 'hijri_screen.dart';
import 'hadith_library_screen.dart';
import 'names_hadith_screens.dart';
import 'prayer_screen.dart';
import 'qibla_screen.dart';
import 'quran_extras.dart';
import 'zakat_screen.dart';

/// The companion spaces a signed-in person can enter: Quran (read, listen,
/// saved, search), Prayer (times, qibla, alerts, Hijri) and Dhikr (tasbeeh,
/// adhkar, 99 Names, hadith, more).
enum CompanionSpaceKind { quran, prayer, dhikr }

/// One place in a space's bottom bar.
class SpaceTab {
  const SpaceTab(this.label, this.icon, this.root);
  final String label;
  final IconData icon;

  /// The first page of the tab; pages opened from it stay inside the tab.
  final Widget root;
}

/// What the companion offers this person, from the Admin's switches and
/// their modules (B-068): which spaces and which tabs in each.
class CompanionOffer {
  const CompanionOffer(this.companion);
  final Companion companion;

  static const none = CompanionOffer(Companion.off);

  List<SpaceTab> get quranTabs {
    final side = companion.readSide;
    return [
      if (side.quran) const SpaceTab('Read', Icons.menu_book_outlined, _Titled('Quran', QuranTab(inSpace: true))),
      if (side.audio) const SpaceTab('Listen', Icons.headphones_outlined, ListenScreen()),
      if (side.quran) const SpaceTab('Saved', Icons.bookmark_border, SavedScreen()),
      if (side.quran) const SpaceTab('Search', Icons.search, QuranSearchScreen()),
    ];
  }

  /// More holds Zakat, the 99 Names (also a tab) and About the content.
  bool get more => [CompanionSection.zakat, CompanionSection.names].any(companion.on);

  List<SpaceTab> get prayerTabs => [
        if (companion.on(CompanionSection.prayer)) const SpaceTab('Times', Icons.access_time, PrayerTimesScreen()),
        if (companion.on(CompanionSection.qibla)) const SpaceTab('Qibla', Icons.explore_outlined, QiblaScreen()),
        if (companion.on(CompanionSection.prayer))
          const SpaceTab('Alerts', Icons.notifications_active_outlined, PrayerAlertsScreen()),
        if (companion.on(CompanionSection.hijri)) const SpaceTab('Hijri', Icons.calendar_month_outlined, HijriCalendarScreen()),
      ];

  List<SpaceTab> get dhikrTabs {
    final side = companion.readSide;
    return [
      if (side.tasbeeh) const SpaceTab('Tasbeeh', Icons.touch_app_outlined, _Titled('Tasbeeh', TasbeehTab(footer: RandomDhikrCard()))),
      if (side.adhkar) const SpaceTab('Adhkar', Icons.wb_twilight_outlined, _Titled('Adhkar', AdhkarTab())),
      if (companion.on(CompanionSection.names)) const SpaceTab('99 Names', Icons.star_outline, NamesScreen()),
      if (companion.on(CompanionSection.hadith)) const SpaceTab('Hadith', Icons.library_books_outlined, HadithLibraryScreen()),
      if (more) const SpaceTab('More', Icons.more_horiz, DhikrMoreScreen()),
    ];
  }

  bool get quran => quranTabs.isNotEmpty;
  bool get prayerSpace => prayerTabs.isNotEmpty;
  bool get dhikr => dhikrTabs.isNotEmpty;
  bool get any => quran || prayerSpace || dhikr;
  bool get prayer => companion.on(CompanionSection.prayer);
  bool get qibla => companion.on(CompanionSection.qibla);

  bool has(CompanionSpaceKind kind) => tabsOf(kind).isNotEmpty;

  List<SpaceTab> tabsOf(CompanionSpaceKind kind) => switch (kind) {
        CompanionSpaceKind.quran => quranTabs,
        CompanionSpaceKind.prayer => prayerTabs,
        CompanionSpaceKind.dhikr => dhikrTabs,
      };
}

/// What the companion offers the signed-in person; none while loading or
/// on error (the classes still open).
final companionOfferProvider = Provider<AsyncValue<CompanionOffer>>(
    (ref) => ref.watch(myCompanionProvider).whenData(CompanionOffer.new));

/// A page title for a tab whose body has no bar of its own.
class _Titled extends StatelessWidget {
  const _Titled(this.title, this.body);
  final String title;
  final Widget body;

  @override
  Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: Text(title)), body: body);
}

/// Bookmarks and notes, side by side.
class SavedScreen extends StatefulWidget {
  const SavedScreen({super.key});

  @override
  State<SavedScreen> createState() => _SavedScreenState();
}

class _SavedScreenState extends State<SavedScreen> {
  bool _notes = false;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Saved')),
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(pageGutter, 4, pageGutter, 8),
            child: SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('Bookmarks')),
                ButtonSegment(value: true, label: Text('Notes')),
              ],
              selected: {_notes},
              showSelectedIcon: false,
              onSelectionChanged: (v) => setState(() => _notes = v.first),
            ),
          ),
          Expanded(child: IndexedStack(index: _notes ? 1 : 0, children: const [BookmarksList(), NotesList()])),
        ]),
      );
}

/// Zakat and the 99 Names (whichever are on), and About the content.
class DhikrMoreScreen extends ConsumerWidget {
  const DhikrMoreScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ref.watch(myCompanionProvider).value ?? Companion.off;
    void go(Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
    final rows = [
      if (c.on(CompanionSection.zakat)) ('Zakat', Icons.calculate_outlined, const ZakatScreen() as Widget),
      if (c.on(CompanionSection.names)) ('99 Names of Allah', Icons.star_outline, const NamesScreen()),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('More')),
      body: GutterList(children: [
        if (rows.isNotEmpty)
        Card(
          child: Column(children: [
            for (final (i, (label, icon, page)) in rows.indexed) ...[
              if (i > 0) const Divider(indent: 56),
              ListTile(
                key: ValueKey('more-$label'),
                leading: Icon(icon),
                title: Text(label),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => go(page),
              ),
            ],
          ]),
        ),
        ListTile(
          leading: const Icon(Icons.info_outline),
          title: const Text('About the content'),
          onTap: () => go(const AboutContentScreen()),
        ),
      ]),
    );
  }
}

/// A Quran, Prayer or Dhikr space: a header row (the way back: "‹ Home" or
/// "‹ Back to work"), the tabs, each with its own pages, and the space's
/// own pill bar. Each tab keeps its pages, so leaving the space and coming
/// back finds the same surah and ayah.
class CompanionSpace extends ConsumerStatefulWidget {
  const CompanionSpace({super.key, required this.kind, required this.header, this.initialTab});
  final CompanionSpaceKind kind;

  /// The row at the top: the way back, and for staff the Quran | Prayer | Dhikr switch.
  final Widget header;
  final String? initialTab;

  @override
  ConsumerState<CompanionSpace> createState() => CompanionSpaceState();
}

class CompanionSpaceState extends ConsumerState<CompanionSpace> {
  final _navs = <String, GlobalKey<NavigatorState>>{};
  final _visited = <String>{};
  String? _tab;
  final _observers = <String, NavigatorObserver>{};

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab;
  }

  /// Opens [label] if this space has it.
  void openTab(String label) => setState(() => _tab = label);

  NavigatorState? get _current => _tab == null ? null : _navs[_tab]?.currentState;

  /// Whether a page is open on top of the current tab's first page.
  bool get canPopInner => _current?.canPop() ?? false;
  void popInner() => _current?.maybePop();

  @override
  Widget build(BuildContext context) {
    final offer = ref.watch(companionOfferProvider).value ?? CompanionOffer.none;
    final tabs = offer.tabsOf(widget.kind);
    if (tabs.isEmpty) {
      return Scaffold(
        body: SafeArea(child: Column(children: [widget.header, const Expanded(child: NothingSwitchedOnHere())])),
      );
    }
    var index = tabs.indexWhere((t) => t.label == _tab);
    if (index < 0) index = 0;
    _tab = tabs[index].label;
    _visited.add(_tab!);
    for (final t in tabs) {
      _navs.putIfAbsent(t.label, () => GlobalKey<NavigatorState>(debugLabel: '${widget.kind.name}-${t.label}'));
    }
    return PopScope(
      canPop: !canPopInner,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) popInner();
      },
      child: Scaffold(
        body: SafeArea(
          bottom: false,
          child: Column(children: [
            widget.header,
            Expanded(
              child: MediaQuery.removePadding(
                context: context,
                removeTop: true,
                child: IndexedStack(
                  index: index,
                  children: [
                    // A tab is built when first opened and then kept; only
                    // the open one animates.
                    for (final t in tabs)
                      if (!_visited.contains(t.label))
                        const SizedBox.shrink()
                      else
                        TickerMode(
                          enabled: t.label == _tab,
                          child: Navigator(
                            key: _navs[t.label],
                            observers: [
                              _observers.putIfAbsent(t.label, () => _TabObserver(() {
                                    if (mounted) setState(() {});
                                  })),
                            ],
                            onGenerateRoute: (_) => MaterialPageRoute<void>(builder: (_) => t.root),
                          ),
                        ),
                  ],
                ),
              ),
            ),
          ]),
        ),
        bottomNavigationBar: tabs.length < 2
            ? null
            : PillNavBar(
                items: [for (final t in tabs) PillNavItem(label: t.label, icon: t.icon)],
                selected: index,
                onSelect: (i) {
                  if (i == index) {
                    // Tapping the open tab again goes back to its first page.
                    _navs[tabs[i].label]?.currentState?.popUntil((r) => r.isFirst);
                  }
                  setState(() => _tab = tabs[i].label);
                },
              ),
      ),
    );
  }
}

/// Tells the space when a tab opens or closes a page (for the back button).
class _TabObserver extends NavigatorObserver {
  _TabObserver(this.onChange);
  final VoidCallback onChange;

  void _later() => WidgetsBinding.instance.addPostFrameCallback((_) => onChange());

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => _later();
  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => _later();
  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) => _later();
}

/// The row at the top of a space: the way back on the left.
class SpaceHeader extends StatelessWidget {
  const SpaceHeader({super.key, required this.back, this.trailing});
  final Widget back;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
        child: SizedBox(
          height: 48,
          child: Row(children: [
            // The way back gives up room first (its label ends in ...).
            Expanded(child: Align(alignment: AlignmentDirectional.centerStart, child: back)),
            if (trailing != null) ...[const SizedBox(width: 8), trailing!],
          ]),
        ),
      );
}

/// A space with nothing switched on (the Admin turned it off meanwhile).
class NothingSwitchedOnHere extends StatelessWidget {
  const NothingSwitchedOnHere({super.key});

  @override
  Widget build(BuildContext context) => const Center(
        child: Padding(padding: EdgeInsets.all(24), child: Text('Nothing is open here yet.', textAlign: TextAlign.center)),
      );
}

/// The Prayer space's Alerts tab: an alert switch for each prayer and the
/// calculation settings. The adhan settings (modes and sounds) join this
/// tab once they are built.
class PrayerAlertsScreen extends ConsumerWidget {
  const PrayerAlertsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(companionPrefsProvider);
    final ctrl = ref.read(companionPrefsProvider.notifier);
    final closed = ref.watch(prayerAlertSchedulerProvider).worksWhenClosed;
    return Scaffold(
      appBar: AppBar(title: const Text('Alerts')),
      body: GutterList(children: [
        Text(closed ? 'An alert comes at each prayer you turn on.' : 'Alerts show while the app is open.',
            style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 8),
        Card(
          child: Column(children: [
            for (final (i, p) in [for (final p in Prayer.values) if (p != Prayer.sunrise) p].indexed) ...[
              if (i > 0) const Divider(indent: 16),
              SwitchListTile(
                key: ValueKey('alert-${p.name}'),
                title: Text(p.label),
                value: prefs.alerts.contains(p),
                onChanged: (on) => ctrl.setAlert(p, on),
              ),
            ],
          ]),
        ),
        ListTile(
          key: const ValueKey('alerts-settings'),
          leading: const Icon(Icons.tune),
          title: const Text('Prayer time settings'),
          subtitle: const Text('Method, Asr and high latitudes'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => showModalBottomSheet<void>(
              context: context, isScrollControlled: true, showDragHandle: true, builder: (_) => const PrayerSettingsSheet()),
        ),
      ]),
    );
  }
}
