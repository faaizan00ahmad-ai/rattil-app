import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/clock.dart';
import '../../core/roles.dart';
import '../../core/session.dart';
import '../../data/companion/companion_prefs.dart';
import '../../data/companion/companion_repository.dart';
import '../../data/companion/hijri.dart';
import '../../data/companion/prayer.dart';
import '../../shared/async_view.dart';
import '../reader/adhkar_screens.dart';
import '../reader/quran_screens.dart';
import '../reader/tasbeeh_screen.dart';
import 'about_content_screen.dart';
import 'hijri_screen.dart';
import 'learn_banner.dart';
import 'names_hadith_screens.dart';
import 'prayer_screen.dart';
import 'qibla_screen.dart';
import 'quran_extras.dart';
import 'zakat_screen.dart';

/// "Explore Islam free": the companion without an account.
class ExploreScreen extends ConsumerWidget {
  const ExploreScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    appBar: AppBar(
      title: const Text('Explore Islam'),
      actions: [
        TextButton(
          style: TextButton.styleFrom(foregroundColor: Colors.white),
          onPressed: () => context.push('/login/${LoginEntry.reader.name}'),
          child: const Text('Sign in'),
        ),
      ],
    ),
    body: const CompanionHub(),
  );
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

/// App bar button that opens the companion.
class CompanionButton extends StatelessWidget {
  const CompanionButton({super.key});

  @override
  Widget build(BuildContext context) =>
      IconButton(tooltip: 'Explore Islam', icon: const Icon(Icons.explore_outlined), onPressed: () => CompanionScreen.open(context));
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
        if (c.on(CompanionSection.hadith)) _Tile('Hadith', Icons.library_books_outlined, () => _push(context, const HadithScreen())),
        if (c.on(CompanionSection.zakat)) _Tile('Zakat', Icons.calculate_outlined, () => _push(context, const ZakatScreen())),
        if (side.quran) _Tile('My notes', Icons.sticky_note_2_outlined, () => _push(context, const NotesScreen())),
      ];
      return ListView(
        padding: const EdgeInsets.only(bottom: 8),
        children: [
          _TodayCard(companion: c),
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
              childAspectRatio: 1.05,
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
    child: InkWell(
      onTap: t.onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(t.icon, size: 30, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 6),
            Text(t.label, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis),
          ],
        ),
      ),
    ),
  );
}

class _TodayCard extends ConsumerWidget {
  const _TodayCard({required this.companion});
  final Companion companion;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = clock.now();
    final prefs = ref.watch(companionPrefsProvider);
    final text = Theme.of(context).textTheme;
    final showPrayer = companion.on(CompanionSection.prayer);
    final next = showPrayer
        ? nextPrayer(latitude: prefs.place.latitude, longitude: prefs.place.longitude, now: now, settings: prefs.settings)
        : null;
    return Card(
      margin: const EdgeInsets.all(12),
      color: Theme.of(context).colorScheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (companion.on(CompanionSection.hijri))
              Text(
                '${toHijri(now.toLocal(), adjustDays: companion.hijriAdjust)}',
                key: const ValueKey('today-hijri'),
                style: text.titleMedium,
              ),
            Text(shortDate(now.toLocal())),
            if (next != null) ...[
              const SizedBox(height: 8),
              Text(
                '${next.prayer.label} at ${hhmm(next.at)} · in ${countdown(next.at.difference(now))}',
                key: const ValueKey('today-next-prayer'),
                style: text.titleMedium,
              ),
              Text(prefs.place.name, style: text.bodySmall),
            ],
          ],
        ),
      ),
    );
  }
}
