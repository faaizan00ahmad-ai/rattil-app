import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/clock.dart';
import '../../core/theme.dart';
import '../../core/roles.dart';
import '../../core/session.dart';
import '../../data/companion/companion_prefs.dart';
import '../../data/companion/companion_repository.dart';
import '../../data/companion/hijri.dart';
import '../../data/companion/prayer.dart';
import '../../data/reader_repository.dart';
import '../../shared/async_view.dart';
import '../../shared/home_front.dart';
import '../../data/scholars_repository.dart';
import '../donations/donate_screen.dart';
import '../scholars/scholars_screen.dart';
import 'companion_spaces.dart';
import '../reader/adhkar_screens.dart';
import '../reader/quran_data.dart';
import '../reader/quran_screens.dart';
import '../reader/tasbeeh_screen.dart';
import 'about_content_screen.dart';
import 'dial_ring.dart';
import 'fajr_alarm/fajr_alarm_card.dart';
import 'hijri_screen.dart';
import 'learn_banner.dart';
import 'hadith_library_screen.dart';
import 'names_hadith_screens.dart';
import 'prayer_screen.dart';
import 'qibla_screen.dart';
import 'quran_extras.dart';
import 'zakat_screen.dart';

/// The free Islamic side without an account (the welcome screen's
/// "Quran · Prayer · Dhikr · Hadith · Scholars" entry): the Home front of the
/// signed-in apps in guest mode. Quran and Dhikr open their spaces; Hadith,
/// Scholars, Donate and the whole companion ("More") open on top. Reading,
/// bookmarks, notes and counts stay on this phone; nothing asks for a
/// sign-in except sending a question or booking a scholar's call.
class ExploreScreen extends ConsumerStatefulWidget {
  const ExploreScreen({super.key, this.open});

  /// The section the welcome screen asked for: "quran", "prayer", "dhikr"
  /// (spaces) or "hadith" (opened over the home).
  final String? open;

  @override
  ConsumerState<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends ConsumerState<ExploreScreen> {
  @override
  void initState() {
    super.initState();
    if (widget.open == 'hadith') {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _push(context, const HadithLibraryScreen());
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = ref.watch(companionProvider).value ?? Companion.off;
    final scholars = ref.watch(guestScholarsOpenProvider);
    final donate = c.donations;
    return HomeFront(
      name: '',
      initialSpace: widget.open == 'hadith' ? null : widget.open,
      hasClasses: false,
      showNotifications: false,
      showProfile: false,
      classes: (_) => Scaffold(
        appBar: AppBar(title: const Text('Quran and Dhikr')),
        body: const NothingSwitchedOnHere(),
      ),
      leading: IconButton(
        key: const ValueKey('guest-back'),
        tooltip: 'Back to the welcome screen',
        icon: const Icon(Icons.arrow_back),
        onPressed: () => context.canPop() ? context.pop() : context.go('/'),
      ),
      actions: [
        // A free reading account keeps its own sign-in here.
        TextButton(
          key: const ValueKey('guest-sign-in'),
          onPressed: () => context.push('/login/${LoginEntry.reader.name}'),
          child: const Text('Sign in'),
        ),
      ],
      extraTiles: [
        if (c.on(CompanionSection.hadith))
          HomeTileSpec(
            id: 'hadith',
            icon: Icons.library_books_outlined,
            title: 'Hadith',
            line: 'Sayings of the Prophet',
            onTap: (ctx) => _push(ctx, const HadithLibraryScreen()),
          ),
        if (scholars)
          HomeTileSpec(
            id: 'scholars',
            icon: Icons.mosque_outlined,
            title: 'Scholars',
            line: 'Ask or book a call',
            onTap: (ctx) => ScholarsScreen.open(ctx),
          ),
        if (donate)
          HomeTileSpec(
            id: 'donate',
            icon: Icons.volunteer_activism_outlined,
            title: 'Donate',
            line: 'Give to a cause',
            onTap: (ctx) => DonateScreen.open(ctx),
          ),
        HomeTileSpec(
          id: 'more',
          icon: Icons.apps_outlined,
          title: 'More',
          line: 'Every section in one list',
          onTap: (ctx) => CompanionScreen.open(ctx),
        ),
      ],
    );
  }
}

/// The companion as a pushed screen for signed-in people.
class CompanionScreen extends StatelessWidget {
  const CompanionScreen({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const CompanionScreen()));

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Explore Islam')),
    body: const CompanionHub(),
  );
}

void _push(BuildContext context, Widget screen) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));

Widget _titled(String title, Widget body) => Scaffold(
  appBar: AppBar(title: Text(title)),
  body: body,
);

/// Today (Hijri date, next prayer) and every section that is on.
class CompanionHub extends ConsumerWidget {
  const CompanionHub({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => AsyncView(
    // The person's own sections and Read side (B-068); guests get the
    // switches for everyone.
    value: ref.watch(myCompanionProvider),
    onRetry: () => ref.invalidate(companionProvider),
    builder: (c) {
      final side = c.readSide;
      final guest = ref.watch(sessionProvider) == null;
      final tiles = <_Tile>[
        if (side.quran) ...[
          _Tile('Quran', Icons.menu_book_outlined, () => _push(context, _titled('Quran', const QuranTab()))),
          _Tile('Search', Icons.search, () => _push(context, const QuranSearchScreen())),
          _Tile('Pages', Icons.auto_stories_outlined, () => _push(context, const QuranPagesScreen())),
        ],
        if (side.audio) _Tile('Listen', Icons.headphones_outlined, () => _push(context, const ListenScreen())),
        if (c.on(CompanionSection.prayer)) _Tile('Prayer times', Icons.access_time, () => _push(context, const PrayerTimesScreen())),
        if (c.on(CompanionSection.qibla)) _Tile('Qibla', Icons.explore_outlined, () => _push(context, const QiblaScreen())),
        if (c.on(CompanionSection.hijri))
          _Tile('Hijri calendar', Icons.calendar_month_outlined, () => _push(context, const HijriCalendarScreen())),
        if (side.adhkar) _Tile('Adhkar', Icons.wb_twilight_outlined, () => _push(context, _titled('Adhkar', const AdhkarTab()))),
        if (side.tasbeeh) _Tile('Tasbeeh', Icons.touch_app_outlined, () => _push(context, _titled('Tasbeeh', const TasbeehTab()))),
        if (c.on(CompanionSection.names)) _Tile('99 Names', Icons.star_outline, () => _push(context, const NamesScreen())),
        if (c.on(CompanionSection.hadith)) _Tile('Hadith', Icons.library_books_outlined, () => _push(context, const HadithLibraryScreen())),
        if (c.on(CompanionSection.zakat)) _Tile('Zakat', Icons.calculate_outlined, () => _push(context, const ZakatScreen())),
        if (side.quran) _Tile('My notes', Icons.sticky_note_2_outlined, () => _push(context, const NotesScreen())),
      ];
      return ListView(
        padding: const EdgeInsets.only(bottom: 8),
        children: [
          _TodayCard(companion: c),
          if (c.on(CompanionSection.prayer)) const FajrAlarmHint(),
          if (side.quran) const _ContinueReading(),
          if (tiles.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text('Nothing is open here yet. Please check back soon.', textAlign: TextAlign.center),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: GridView.count(
              crossAxisCount: 3,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              // Taller tiles at large text, so two-line labels are never cut.
              childAspectRatio: 1.0 / MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.5),
              children: [for (final t in tiles) _TileCard(t)],
            ),
          ),
          const LearnBanner(),
          const DonateTile(),
          ListTile(
            leading: const Icon(Icons.info_outline),
            title: const Text('About the content'),
            subtitle: const Text('Sources and licences'),
            onTap: () => _push(context, const AboutContentScreen()),
          ),
          if (guest)
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text('Bookmarks and notes stay on this phone. Sign in and they move into your account.'),
            ),
        ],
      );
    },
  );
}

class _Tile {
  const _Tile(this.label, this.icon, this.onTap);
  final String label;
  final IconData icon;
  final VoidCallback onTap;
}

class _TileCard extends StatelessWidget {
  const _TileCard(this.t);
  final _Tile t;

  @override
  Widget build(BuildContext context) => Card(
    key: ValueKey('companion-${t.label}'),
    margin: const EdgeInsets.all(5),
    child: InkWell(
      onTap: t.onTap,
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: const BoxDecoration(color: RattilColors.ink, shape: BoxShape.circle),
              child: Icon(t.icon, size: 22, color: Colors.white),
            ),
            const SizedBox(height: 8),
            Text(
              t.label,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelLarge?.copyWith(fontSize: 13, height: 1.25),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Today: the Hijri and Gregorian dates and the next prayer with a ring
/// that fills as it nears. Tapping it opens prayer times.
class _TodayCard extends ConsumerStatefulWidget {
  const _TodayCard({required this.companion});
  final Companion companion;

  @override
  ConsumerState<_TodayCard> createState() => _TodayCardState();
}

class _TodayCardState extends ConsumerState<_TodayCard> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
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
    final companion = widget.companion;
    final now = clock.now();
    final prefs = ref.watch(companionPrefsProvider);
    final text = Theme.of(context).textTheme;
    final showPrayer = companion.on(CompanionSection.prayer);
    final place = prefs.place;
    final next = showPrayer
        ? nextPrayer(latitude: place.latitude, longitude: place.longitude, now: now, settings: prefs.settings)
        : null;
    final prev = showPrayer
        ? previousPrayer(latitude: place.latitude, longitude: place.longitude, now: now, settings: prefs.settings)
        : null;
    final dates = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (companion.on(CompanionSection.hijri))
          Text(
            '${toHijri(now.toLocal(), adjustDays: companion.hijriAdjust)}',
            key: const ValueKey('today-hijri'),
            style: text.titleMedium,
          ),
        Text('${weekdayDate(now.toLocal())} ${now.toLocal().year}', style: text.bodySmall),
        if (next != null) ...[
          const SizedBox(height: 10),
          Text(
            '${prayerLabel(next.prayer, next.at.toLocal())} at ${hhmm(next.at)} · in ${countdown(next.at.difference(now))}',
            key: const ValueKey('today-next-prayer'),
            style: text.titleSmall,
          ),
          Text(place.name, style: text.bodySmall),
          const FajrAlarmBadge(),
        ],
      ],
    );
    return Glass(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      padding: EdgeInsets.zero,
      child: InkWell(
        onTap: next == null ? null : () => _push(context, const PrayerTimesScreen()),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(child: dates),
              if (next != null && prev != null) ...[
                const SizedBox(width: 12),
                DialRing(
                  progress: waitProgress(from: prev.at, to: next.at, now: now),
                  size: 78,
                  stroke: 2.5,
                  child: Icon(next.prayer == Prayer.fajr ? Icons.nights_stay_outlined : Icons.access_time, size: 24),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The last place read, one tap away (bookmarks and place stay on the phone
/// for guests and move into the account on sign-in).
class _ContinueReading extends ConsumerWidget {
  const _ContinueReading();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final place = ref.watch(readingPlaceProvider).value;
    if (place == null || place.surah < 1 || place.surah > 114) return const SizedBox.shrink();
    // The text loads only once there is a place to go back to.
    final quran = ref.watch(quranProvider).value;
    if (quran == null) return const SizedBox.shrink();
    final s = quran.surah(place.surah);
    return Glass(
      key: const ValueKey('hub-continue-reading'),
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      padding: EdgeInsets.zero,
      child: ListTile(
        contentPadding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
        leading: DialRing(
          progress: place.ayah / s.ayahCount,
          size: 44,
          stroke: 2.5,
          child: const Icon(Icons.play_arrow, size: 20),
        ),
        title: const Text('Continue reading'),
        subtitle: Text('${s.name} ${place.surah}:${place.ayah}'),
        trailing: Text(s.arabicName, style: const TextStyle(fontFamily: quranFontFamily, fontSize: 20, color: RattilColors.ink)),
        onTap: () => continueReading(context, ref, place),
      ),
    );
  }
}
