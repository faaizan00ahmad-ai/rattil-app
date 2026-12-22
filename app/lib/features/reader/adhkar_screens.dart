import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:shared_preferences/shared_preferences.dart';

import '../../core/clock.dart';
import '../../core/theme.dart';
import '../../data/reader_repository.dart';
import '../../shared/async_view.dart';
import '../companion/dial_ring.dart';
import 'adhkar_data.dart';
import 'quran_data.dart';
import 'quran_screens.dart';

/// Today's taps on each dhikr ("morning:2" -> 3), kept on the phone so the
/// counters survive leaving the screen. A new day starts afresh.
class AdhkarProgress {
  const AdhkarProgress({this.day = '', this.counts = const {}});
  final String day;
  final Map<String, int> counts;

  int of(String category, int index) => counts['$category:$index'] ?? 0;

  /// Adhkar in [c] said the full number of times today.
  int doneIn(AdhkarCategory c) => [for (var i = 0; i < c.items.length; i++) if (of(c.id, i) >= c.items[i].count) i].length;
}

String _today() {
  final d = clock.now().toLocal();
  return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

const _progressKey = 'adhkar.progress';

class AdhkarProgressController extends Notifier<AdhkarProgress> {
  @override
  AdhkarProgress build() {
    unawaited(_load());
    return AdhkarProgress(day: _today());
  }

  Future<void> _load() async {
    final raw = (await SharedPreferences.getInstance()).getString(_progressKey);
    if (raw == null || !ref.mounted) return;
    try {
      final j = jsonDecode(raw) as Map;
      if (j['day'] != _today()) return;
      state = AdhkarProgress(
        day: _today(),
        counts: {...{for (final e in (j['counts'] as Map).entries) '${e.key}': (e.value as num).toInt()}, ...state.counts},
      );
    } catch (_) {}
  }

  Future<void> _save() async =>
      (await SharedPreferences.getInstance()).setString(_progressKey, jsonEncode({'day': state.day, 'counts': state.counts}));

  /// Counts one recitation of [category]'s dhikr [index], up to [target].
  Future<void> tap(String category, int index, int target) async {
    final day = _today();
    final counts = day == state.day ? {...state.counts} : <String, int>{};
    final key = '$category:$index';
    final now = counts[key] ?? 0;
    if (now >= target) return;
    counts[key] = now + 1;
    if (now + 1 == target) unawaited(HapticFeedback.mediumImpact());
    state = AdhkarProgress(day: day, counts: counts);
    await _save();
  }

  Future<void> resetOne(String category, int index) async {
    state = AdhkarProgress(day: state.day, counts: {...state.counts}..remove('$category:$index'));
    await _save();
  }

  Future<void> resetCategory(String category) async {
    state = AdhkarProgress(day: state.day, counts: {...state.counts}..removeWhere((k, _) => k.startsWith('$category:')));
    await _save();
  }
}

final adhkarProgressProvider = NotifierProvider<AdhkarProgressController, AdhkarProgress>(AdhkarProgressController.new);

/// Adhkar categories. One with no reviewed dataset says "Content pending review".
class AdhkarTab extends ConsumerWidget {
  const AdhkarTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => AsyncView(
    value: ref.watch(readSideProvider),
    onRetry: () => ref.invalidate(readSideProvider),
    builder: (side) => !side.adhkar
        ? const ReadOffNotice('Adhkar')
        : AsyncView(
            value: ref.watch(adhkarProvider),
            onRetry: () => ref.invalidate(adhkarProvider),
            builder: (adhkar) {
              final progress = ref.watch(adhkarProgressProvider);
              final text = Theme.of(context).textTheme;
              final ready = [for (final c in adhkar.categories) if (!c.pending) c];
              final waiting = [for (final c in adhkar.categories) if (c.pending) c];
              return ListView(
                padding: const EdgeInsets.symmetric(vertical: 8),
                children: [
                  for (final c in ready)
                    Card(
                      margin: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                      child: ListTile(
                        key: ValueKey('adhkar-${c.id}'),
                        contentPadding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
                        leading: DialRing(
                          progress: c.items.isEmpty ? 0 : progress.doneIn(c) / c.items.length,
                          size: 42,
                          stroke: 2.5,
                          child: Icon(c.id == 'evening' ? Icons.nights_stay_outlined : Icons.wb_twilight_outlined, size: 18),
                        ),
                        title: Text(c.title, style: text.titleMedium),
                        subtitle: Text('${c.subtitle} · ${progress.doneIn(c)} of ${c.items.length} done today'),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => Navigator.of(
                          context,
                        ).push(MaterialPageRoute<void>(builder: (_) => AdhkarCategoryScreen(category: c))),
                      ),
                    ),
                  if (waiting.isNotEmpty)
                    Glass(
                      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (final c in waiting)
                            ListTile(
                              key: ValueKey('adhkar-${c.id}'),
                              dense: true,
                              enabled: false,
                              leading: const Icon(Icons.hourglass_empty, size: 20),
                              title: Text(c.title),
                              subtitle: const Text('Content pending review'),
                            ),
                        ],
                      ),
                    ),
                  const _AdhkarSourceNote(),
                ],
              );
            },
          ),
  );
}

/// Where the adhkar come from (always shown under the lists).
class _AdhkarSourceNote extends StatelessWidget {
  const _AdhkarSourceNote();

  @override
  Widget build(BuildContext context) => Padding(
    key: const ValueKey('adhkar-source'),
    padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
    child: Text(
      'Source: "Morning and Evening Adhkar DB" by Seen Arabic (MIT licence), from Hisn al-Muslim by '
      'Sheikh Sa\'id bin Ali bin Wahf al-Qahtani. Each dhikr shows its hadith reference. '
      'Other categories wait for a licensed, reviewed source.',
      style: Theme.of(context).textTheme.bodySmall,
    ),
  );
}

class AdhkarCategoryScreen extends ConsumerWidget {
  const AdhkarCategoryScreen({super.key, required this.category});
  final AdhkarCategory category;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = ref.watch(adhkarProgressProvider);
    final done = progress.doneIn(category);
    final total = category.items.length;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        title: Text('${category.title} adhkar'),
        actions: [
          IconButton(
            key: const ValueKey('adhkar-reset'),
            tooltip: 'Start all again',
            icon: const Icon(Icons.restart_alt),
            onPressed: () => ref.read(adhkarProgressProvider.notifier).resetCategory(category.id),
          ),
        ],
      ),
      body: ListView.builder(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 16),
        itemCount: total + 2,
        itemBuilder: (_, i) {
          if (i == 0) {
            return Glass(
              key: const ValueKey('adhkar-progress'),
              margin: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              child: Row(
                children: [
                  DialRing(
                    progress: total == 0 ? 0 : done / total,
                    size: 64,
                    child: Text('$done', style: text.titleMedium),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(done == total ? 'All done today' : '$done of $total done today', style: text.titleMedium),
                        Text('${category.subtitle}. Tap the counter each time you say a dhikr.', style: text.bodySmall),
                      ],
                    ),
                  ),
                ],
              ),
            );
          }
          if (i == total + 1) return const _AdhkarSourceNote();
          final index = i - 1;
          return DhikrCard(
            key: ValueKey('dhikr-${category.id}-$index'),
            dhikr: category.items[index],
            done: progress.of(category.id, index),
            onTap: () => ref.read(adhkarProgressProvider.notifier).tap(category.id, index, category.items[index].count),
            onAgain: () => ref.read(adhkarProgressProvider.notifier).resetOne(category.id, index),
          );
        },
      ),
    );
  }
}

/// Arabic, transliteration, meaning, its source, and a tap counter.
class DhikrCard extends StatelessWidget {
  const DhikrCard({super.key, required this.dhikr, required this.done, required this.onTap, required this.onAgain});
  final Dhikr dhikr;
  final int done;
  final VoidCallback onTap;
  final VoidCallback onAgain;

  @override
  Widget build(BuildContext context) {
    final d = dhikr;
    final text = Theme.of(context).textTheme;
    final finished = done >= d.count;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              d.arabic,
              textDirection: TextDirection.rtl,
              textAlign: TextAlign.right,
              style: const TextStyle(fontFamily: quranFontFamily, fontSize: 22, height: 1.8, color: RattilColors.ink),
            ),
            if (d.transliteration.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(d.transliteration, style: text.bodyMedium?.copyWith(fontStyle: FontStyle.italic, color: RattilColors.ink2)),
            ],
            if (d.translation.isNotEmpty) ...[const SizedBox(height: 8), Text(d.translation)],
            if (d.source.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(d.source, key: const ValueKey('dhikr-source'), style: text.bodySmall),
            ],
            if (d.virtue.isNotEmpty)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                shape: const Border(),
                collapsedShape: const Border(),
                title: Text('Virtue', style: text.labelLarge),
                children: [Text(d.virtue, style: text.bodySmall)],
              ),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(child: Text(d.countLabel.isEmpty ? '${d.count} times' : d.countLabel, style: text.labelLarge)),
                if (finished) TextButton(onPressed: onAgain, child: const Text('Again')),
                FilledButton.icon(
                  onPressed: finished ? null : onTap,
                  style: finished ? FilledButton.styleFrom(disabledForegroundColor: RattilColors.good) : null,
                  icon: Icon(finished ? Icons.check : Icons.touch_app_outlined, size: 18),
                  label: Text(finished ? 'Done' : '$done / ${d.count}'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
