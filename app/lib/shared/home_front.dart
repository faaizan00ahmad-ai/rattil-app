import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/clock.dart';
import '../core/formats.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../data/account_repository.dart';
import '../data/class_item.dart';
import '../data/classes_repository.dart';
import '../data/companion/companion_prefs.dart';
import '../data/companion/prayer.dart';
import '../data/companion/qibla.dart';
import '../data/notifications_repository.dart';
import '../data/quran_mushaf.dart';
import '../data/reader_repository.dart';
import '../features/companion/companion_spaces.dart';
import '../data/donations_repository.dart';
import '../data/scholars_repository.dart';
import '../features/companion/prayer_screen.dart' show hhmm;
import '../features/donations/donate_screen.dart';
import '../features/scholars/scholars_screen.dart';
import '../features/reader/adhkar_data.dart';
import '../features/reader/adhkar_screens.dart';
import '../features/reader/quran_data.dart';
import '../features/scholars/guest_scholars.dart';
import 'next_class_card.dart';
import 'pill_nav_bar.dart';
import 'role_shell.dart';

/// The spaces of a Parent's, Learner's or Reader's app.
enum HomeSpace { home, classes, quran, prayer, dhikr }

/// "Aisha · 7:30 PM tonight": the next class that has not ended, or null.
/// [own]: the learner's own classes, so the course is named, not the learner.
String? nextClassLine(List<ClassItem> items, DateTime now, {bool own = false}) {
  final coming = [for (final c in items) if (!c.isNotRunning && c.endsAt.isAfter(now)) c]
    ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
  if (coming.isEmpty) return null;
  final c = coming.first;
  final who = own ? c.course : c.studentName.split(' ').first;
  if (!c.startsAt.isAfter(now)) return '$who · now';
  final local = c.startsAt.toLocal();
  final today = now.toLocal();
  final day = DateTime(local.year, local.month, local.day);
  final d0 = DateTime(today.year, today.month, today.day);
  final when = day == d0
      ? (local.hour >= 17 ? 'tonight' : 'today')
      : day == DateTime(d0.year, d0.month, d0.day + 1)
          ? 'tomorrow'
          : weekdayName(local, short: true);
  return '$who · ${localTime(c.startsAt)} $when';
}

/// "Call Thu 10:00 AM": the person's next booked scholar call, or null.
String? nextCallLine(List<ScholarCall> calls, DateTime now) {
  final coming = [for (final c in calls) if (c.mine && c.status == 'booked' && c.endsAt.isAfter(now)) c]
    ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
  if (coming.isEmpty) return null;
  final c = coming.first;
  final local = c.startsAt.toLocal();
  final today = now.toLocal();
  final same = local.year == today.year && local.month == today.month && local.day == today.day;
  return 'Call ${same ? 'today' : weekdayName(local, short: true)} ${localTime(c.startsAt)}';
}

/// "Evening · 8 left": the adhkar of this part of the day, or null.
String? adhkarLine(Adhkar adhkar, AdhkarProgress progress, DateTime now) {
  final id = now.toLocal().hour < 12 ? 'morning' : 'evening';
  final c = [for (final c in adhkar.categories) if (c.id == id && !c.pending) c];
  if (c.isEmpty) return null;
  final left = c.first.items.length - progress.doneIn(c.first);
  return '${c.first.title.split(' ').first} · ${left <= 0 ? 'all done' : '$left left'}';
}

/// An extra tile on Home (the guest page's Hadith, Scholars, Donate, More).
class HomeTileSpec {
  const HomeTileSpec({required this.id, required this.icon, required this.title, required this.line, required this.onTap});

  /// The tile's key is `home-tile-<id>`.
  final String id;
  final IconData icon;
  final String title;
  final String line;
  final void Function(BuildContext context) onTap;
}

/// A Parent's, Learner's or Reader's app: a calm Home (greeting, the next
/// prayer, and a tile for each space) and the spaces it opens: Classes
/// (the role's own tabs), Quran, Prayer and Dhikr; Scholars and Donate
/// tiles open their screens. Each space keeps its place while
/// the person is elsewhere. With the companion off, the classes open
/// straight away, as before.
class HomeFront extends ConsumerStatefulWidget {
  const HomeFront({
    super.key,
    required this.name,
    required this.classes,
    this.hasClasses = true,
    this.classesTitle = 'My classes',
    this.classesIcon = Icons.school_outlined,
    this.classesLine,
    this.ownClasses = false,
    this.actions = const [],
    this.menu = const [],
    this.onExit,
    this.exitLabel,
    this.showNotifications = true,
    this.initialSpace,
    this.initialTab,
    this.leading,
    this.showProfile = true,
    this.extraTiles = const [],
    this.greeting = 'Assalamu alaikum',
  });

  /// The person's name; Home greets them by their first name.
  final String name;

  /// The Classes space: the role's shell, with "‹ Home" when [onHome] is
  /// set (null: there is no Home, the shell is the front).
  final Widget Function(VoidCallback? onHome) classes;

  /// Whether any class tab is on for this person.
  final bool hasClasses;
  final String classesTitle;
  final IconData classesIcon;

  /// A fixed line for the classes tile (the Reader's "Join classes").
  final String? classesLine;
  final bool ownClasses;

  /// Extra buttons beside the bell (the Reader's Scholars).
  final List<Widget> actions;
  final List<ProfileMenuEntry> menu;
  final VoidCallback? onExit;
  final String? exitLabel;
  final bool showNotifications;

  /// A deep link's space ("classes", "quran", "prayer", "dhikr") and tab.
  final String? initialSpace;
  final String? initialTab;

  /// Before the greeting (the guest page's way back to the welcome screen).
  final Widget? leading;

  /// The profile button at the top right (guests have no profile).
  final bool showProfile;

  /// More tiles after the spaces' tiles.
  final List<HomeTileSpec> extraTiles;

  /// The small line above the name.
  final String greeting;

  @override
  ConsumerState<HomeFront> createState() => _HomeFrontState();
}

class _HomeFrontState extends ConsumerState<HomeFront> {
  HomeSpace _space = HomeSpace.home;
  final _built = <HomeSpace>{HomeSpace.home};
  final _quranKey = GlobalKey<CompanionSpaceState>();
  final _prayerKey = GlobalKey<CompanionSpaceState>();
  final _dhikrKey = GlobalKey<CompanionSpaceState>();
  String? _quranTab, _prayerTab, _dhikrTab;

  @override
  void initState() {
    super.initState();
    _applyLink(widget.initialSpace, widget.initialTab);
    // A notice tapped while this app is open opens its tab in Classes.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ref.read(shellTabRequestProvider) != null && widget.hasClasses) _go(HomeSpace.classes);
    });
  }

  @override
  void didUpdateWidget(HomeFront old) {
    super.didUpdateWidget(old);
    if (old.initialSpace != widget.initialSpace || old.initialTab != widget.initialTab) {
      _applyLink(widget.initialSpace, widget.initialTab);
    }
  }

  void _applyLink(String? space, String? tab) {
    // Older links: Prayer, Qibla and Hijri were tabs of Dhikr.
    if (space == 'dhikr' && const {'Prayer', 'Qibla', 'Hijri', 'Hijri calendar'}.contains(tab)) {
      space = 'prayer';
      tab = switch (tab) { 'Prayer' => 'Times', 'Hijri calendar' => 'Hijri', _ => tab };
    }
    final s = HomeSpace.values.where((s) => s.name == space).firstOrNull;
    if (s == null) return;
    _go(s, tab: tab, rebuild: false);
  }

  void _go(HomeSpace s, {String? tab, bool rebuild = true}) {
    void apply() {
      _space = s;
      _built.add(s);
      if (tab != null && s == HomeSpace.quran) _quranTab = tab;
      if (tab != null && s == HomeSpace.prayer) _prayerTab = tab;
      if (tab != null && s == HomeSpace.dhikr) _dhikrTab = tab;
    }

    if (rebuild) {
      setState(apply);
    } else {
      apply();
    }
    if (tab != null) {
      final key = switch (s) {
        HomeSpace.quran => _quranKey,
        HomeSpace.prayer => _prayerKey,
        HomeSpace.dhikr => _dhikrKey,
        _ => null,
      };
      key?.currentState?.openTab(tab);
    }
  }

  void _home() => setState(() => _space = HomeSpace.home);

  CompanionSpaceState? get _inner => switch (_space) {
        HomeSpace.quran => _quranKey.currentState,
        HomeSpace.prayer => _prayerKey.currentState,
        HomeSpace.dhikr => _dhikrKey.currentState,
        _ => null,
      };

  @override
  Widget build(BuildContext context) {
    ref.listen(shellTabRequestProvider, (_, labels) {
      if (labels != null && widget.hasClasses) _go(HomeSpace.classes);
    });
    final offerValue = ref.watch(companionOfferProvider);
    if (offerValue.isLoading && !offerValue.hasValue) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final offer = offerValue.value ?? CompanionOffer.none;
    // Only the classes are on: they are the front, as before.
    if (!offer.any) return widget.classes(null);

    final spaces = [
      HomeSpace.home,
      if (widget.hasClasses) HomeSpace.classes,
      if (offer.quran) HomeSpace.quran,
      if (offer.prayerSpace) HomeSpace.prayer,
      if (offer.dhikr) HomeSpace.dhikr,
    ];
    final space = spaces.contains(_space) ? _space : HomeSpace.home;
    final bar = [
      (HomeSpace.home, 'Home', Icons.home_outlined),
      if (offer.quran) (HomeSpace.quran, 'Quran', Icons.menu_book_outlined),
      if (offer.prayerSpace) (HomeSpace.prayer, 'Prayer', Icons.access_time),
      if (offer.dhikr) (HomeSpace.dhikr, 'Dhikr', Icons.wb_twilight_outlined),
      if (widget.hasClasses) (HomeSpace.classes, 'Classes', widget.classesIcon),
    ];
    Widget header() => SpaceHeader(back: GlassPill(key: const ValueKey('space-home'), label: 'Home', back: true, strong: true, onTap: _home));
    Widget page(HomeSpace s) {
      if (!_built.contains(s)) return const SizedBox.shrink();
      return switch (s) {
        HomeSpace.home => Scaffold(
            body: SafeArea(bottom: false, child: _HomeBody(widget: widget, offer: offer, open: _go)),
            bottomNavigationBar: PillNavBar(
              items: [for (final b in bar) PillNavItem(label: b.$2, icon: b.$3)],
              selected: 0,
              onSelect: (i) => _go(bar[i].$1),
            ),
          ),
        HomeSpace.classes => widget.classes(_home),
        HomeSpace.quran =>
          CompanionSpace(key: _quranKey, kind: CompanionSpaceKind.quran, header: header(), initialTab: _quranTab),
        HomeSpace.prayer =>
          CompanionSpace(key: _prayerKey, kind: CompanionSpaceKind.prayer, header: header(), initialTab: _prayerTab),
        HomeSpace.dhikr =>
          CompanionSpace(key: _dhikrKey, kind: CompanionSpaceKind.dhikr, header: header(), initialTab: _dhikrTab),
      };
    }

    return PopScope(
      canPop: space == HomeSpace.home,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        final inner = _inner;
        if (inner != null && inner.canPopInner) {
          inner.popInner();
        } else {
          _home();
        }
      },
      child: Stack(children: [
        IndexedStack(
          index: spaces.indexOf(space),
          // Every space shows the app's messages; heroes (a message's own)
          // fly only in the space on screen.
          children: [
            for (final s in spaces)
              HeroMode(key: ValueKey('space-${s.name}'), enabled: s == space, child: page(s)),
          ],
        ),
        // QA-R4-05: a question or call written on the free side is sent once
        // a Parent or reader is signed in (nothing for a guest).
        const ScholarDraftSender(),
      ]),
    );
  }
}

class _HomeBody extends ConsumerStatefulWidget {
  const _HomeBody({required this.widget, required this.offer, required this.open});
  final HomeFront widget;
  final CompanionOffer offer;
  final void Function(HomeSpace space, {String? tab}) open;

  @override
  ConsumerState<_HomeBody> createState() => _HomeBodyState();
}

class _HomeBodyState extends ConsumerState<_HomeBody> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    // "in 38 min" and the next class keep up with the clock.
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.widget;
    final offer = widget.offer;
    final user = ref.watch(sessionProvider);
    final text = Theme.of(context).textTheme;
    final now = clock.now();
    final prefs = ref.watch(companionPrefsProvider);
    final first = w.name.trim().split(' ').where((p) => p.isNotEmpty).firstOrNull ?? '';

    // The tiles, each with a live line.
    String classesLine() {
      if (w.classesLine != null) return w.classesLine!;
      final items = ref.watch(upcomingClassesProvider).value;
      if (items == null) return ' ';
      final line = nextClassLine(items, now, own: w.ownClasses);
      if (line != null) return line;
      if (!w.ownClasses) {
        // B-241: a family still waiting for a team is told so.
        final learners = ref.watch(myLearnersProvider).value ?? const <MyLearner>[];
        if (learners.isNotEmpty && learners.every((l) => !l.isActive)) return 'Waiting for a team';
      }
      return 'No class booked';
    }

    String quranLine() {
      final place = ref.watch(readingPlaceProvider).value;
      if (place == null || place.surah < 1 || place.surah > 114) return 'Start reading';
      final quran = ref.watch(quranProvider).value;
      // Page mode: the last printed page read.
      final page = ref.watch(readingModeProvider) == ReadingMode.mushaf ? ref.watch(mushafPlaceProvider) : null;
      if (page != null) return quran == null ? 'Page $page' : 'Page $page · ${quran.surah(place.surah).name}';
      return quran == null ? 'Ayah ${place.ayah}' : '${quran.surah(place.surah).name} · Ayah ${place.ayah}';
    }

    String dhikrLine() {
      if (offer.companion.readSide.adhkar) {
        final adhkar = ref.watch(adhkarProvider).value;
        final line = adhkar == null ? null : adhkarLine(adhkar, ref.watch(adhkarProgressProvider), now);
        if (line != null) return line;
      }
      return offer.companion.readSide.tasbeeh ? 'Tasbeeh and more' : 'Names and more';
    }

    String prayerLine() {
      if (offer.prayer) {
        final place = prefs.place;
        final next = nextPrayer(latitude: place.latitude, longitude: place.longitude, now: now, settings: prefs.settings);
        return '${prayerLabel(next.prayer, next.at.toLocal())} ${hhmm(next.at)} · in ${countdown(next.at.difference(now))}';
      }
      if (offer.qibla) return 'Qibla ${qiblaBearing(prefs.place.latitude, prefs.place.longitude).round()}° from North';
      return 'Hijri calendar';
    }

    String scholarsLine() {
      final calls = ref.watch(scholarCallsProvider).value ?? const <ScholarCall>[];
      final line = nextCallLine(calls, now);
      return line ?? 'Ask a question or book a call';
    }

    final tiles = <Widget>[
      if (w.hasClasses)
        _Tile(
          key: const ValueKey('home-tile-classes'),
          icon: w.classesIcon,
          title: w.classesTitle,
          line: classesLine(),
          onTap: () => widget.open(HomeSpace.classes),
        ),
      if (offer.quran)
        _Tile(
          key: const ValueKey('home-tile-quran'),
          icon: Icons.menu_book_outlined,
          title: 'Quran',
          line: quranLine(),
          onTap: () => widget.open(HomeSpace.quran),
        ),
      if (offer.prayerSpace)
        _Tile(
          key: const ValueKey('home-tile-prayer'),
          icon: Icons.access_time,
          title: 'Prayer',
          line: prayerLine(),
          onTap: () => widget.open(HomeSpace.prayer),
        ),
      if (offer.dhikr)
        _Tile(
          key: const ValueKey('home-tile-dhikr'),
          icon: Icons.wb_twilight_outlined,
          title: 'Dhikr',
          line: dhikrLine(),
          onTap: () => widget.open(HomeSpace.dhikr),
        ),
      if (ref.watch(scholarsOpenProvider))
        _Tile(
          key: const ValueKey('home-tile-scholars'),
          icon: Icons.mosque_outlined,
          title: 'Scholars',
          line: scholarsLine(),
          onTap: () => ScholarsScreen.open(context),
        ),
      if (ref.watch(donationsEnabledProvider))
        _Tile(
          key: const ValueKey('home-tile-donate'),
          icon: Icons.volunteer_activism_outlined,
          title: 'Donate',
          line: 'Sadaqah, water, feed the poor',
          onTap: () => DonateScreen.open(context),
        ),
      for (final t in w.extraTiles)
        _Tile(key: ValueKey('home-tile-${t.id}'), icon: t.icon, title: t.title, line: t.line, onTap: () => t.onTap(context)),
    ];

    final unread = ref.watch(unreadNotificationsProvider);
    return ListView(
      padding: const EdgeInsets.fromLTRB(pageGutter, 8, pageGutter, 24),
      children: [
        Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          if (w.leading != null) ...[w.leading!, const SizedBox(width: 8)],
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(w.greeting, style: text.bodySmall),
              Text(first.isEmpty ? 'Welcome' : first,
                  key: const ValueKey('home-name'), style: text.headlineMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
            ]),
          ),
          ...w.actions,
          if (w.showNotifications) NotificationsBell(unread: unread),
          if (w.onExit != null)
            TextButton.icon(onPressed: w.onExit, icon: const Icon(Icons.swap_horiz), label: Text(w.exitLabel ?? 'Back'))
          else if (w.showProfile)
            ProfileButton(name: user?.name ?? w.name, team: null, entries: w.menu, radius: 20),
        ]),
        if (user?.demo ?? false) ...[
          const SizedBox(height: 8),
          const DemoBanner(margin: EdgeInsets.zero),
        ],
        const SizedBox(height: 14),
        if (offer.prayer) ...[
          _NextPrayerCard(now: now, prefs: prefs, onTap: () => widget.open(HomeSpace.prayer, tab: 'Times')),
          const SizedBox(height: 10),
        ],
        if (w.hasClasses && w.classesLine == null) NextClassCard(own: w.ownClasses, onClasses: () => widget.open(HomeSpace.classes)),
        for (var i = 0; i < tiles.length; i += 2) ...[
          IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Expanded(child: tiles[i]),
              const SizedBox(width: 10),
              Expanded(child: i + 1 < tiles.length ? tiles[i + 1] : const SizedBox.shrink()),
            ]),
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }
}

/// "Next prayer · London", "Maghrib 4:02 PM", "in 0:38:12" (ticking). After
/// Isha it shows tomorrow's Fajr; before a place is chosen it shows the
/// default for the phone's time zone with "Set your location".
class _NextPrayerCard extends StatefulWidget {
  const _NextPrayerCard({required this.now, required this.prefs, required this.onTap});
  final DateTime now;
  final CompanionPrefs prefs;
  final VoidCallback onTap;

  @override
  State<_NextPrayerCard> createState() => _NextPrayerCardState();
}

class _NextPrayerCardState extends State<_NextPrayerCard> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final prefs = widget.prefs;
    final place = prefs.place;
    final now = clock.now();
    final next = nextPrayer(latitude: place.latitude, longitude: place.longitude, now: now, settings: prefs.settings);
    final local = next.at.toLocal(), today = now.toLocal();
    final tomorrow = DateTime(local.year, local.month, local.day) == DateTime(today.year, today.month, today.day + 1);
    return Glass(
      key: const ValueKey('home-next-prayer'),
      padding: EdgeInsets.zero,
      radius: 24,
      child: InkWell(
        onTap: widget.onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Next prayer · ${place.name}', style: text.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text('${prayerLabel(next.prayer, local)} ${hhmm(next.at)}${tomorrow ? ' tomorrow' : ''}',
                  key: const ValueKey('home-next-prayer-time'), style: text.headlineMedium),
            ),
            Text('in ${clockCountdown(next.at.difference(now))}',
                key: const ValueKey('home-next-prayer-countdown'),
                style: text.bodySmall?.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
            if (prefs.loaded && !prefs.placeChosen)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(children: [
                  const Icon(Icons.place_outlined, size: 16),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text('Set your location', key: const ValueKey('home-set-location'),
                        style: text.bodySmall?.copyWith(color: RattilColors.ink, fontWeight: FontWeight.w600)),
                  ),
                ]),
              ),
          ]),
        ),
      ),
    );
  }
}

/// A large glass tile on Home: an icon, the space's name and a live line.
class _Tile extends StatelessWidget {
  const _Tile({super.key, required this.icon, required this.title, required this.line, required this.onTap});
  final IconData icon;
  final String title;
  final String line;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      label: '$title, $line',
      excludeSemantics: true,
      child: Glass(
        padding: EdgeInsets.zero,
        radius: 24,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(icon, size: 24, color: RattilColors.ink),
              const SizedBox(height: 12),
              Text(title, style: text.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 2),
              Text(line, style: text.bodySmall, maxLines: 2, overflow: TextOverflow.ellipsis),
            ]),
          ),
        ),
      ),
    );
  }
}
