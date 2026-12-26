import 'package:rattil/core/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/class_item.dart';
import '../core/domain.dart';
import '../data/classes_repository.dart';
import '../data/class_link_repository.dart';
import '../core/theme.dart';
import 'async_view.dart';
import 'join_state.dart';
import '../core/formats.dart';

/// Today's classes in the user's local time, with one action per card
/// (Join for parents, Start for teachers, Report for QC).
class TodayClassesList extends ConsumerStatefulWidget {
  const TodayClassesList({
    super.key,
    required this.actionLabel,
    this.onAction,
    this.secondaryLabel,
    this.onSecondary,
    this.empty,
  });
  /// The button's name; the Join rule (R5-6) names it "Join class" or
  /// "Waiting for the QC".
  final String actionLabel;
  final void Function(BuildContext context, ClassItem item)? onAction;

  /// Optional second button, e.g. the Teacher's lesson log next to Join.
  final String? secondaryLabel;
  final void Function(BuildContext context, ClassItem item)? onSecondary;

  /// Shown instead of "No classes today" (a family waiting for a team).
  final Widget? empty;

  @override
  ConsumerState<TodayClassesList> createState() => _TodayClassesListState();
}

class _TodayClassesListState extends ConsumerState<TodayClassesList> {
  @override
  Widget build(BuildContext context) {
    final onAction = widget.onAction;
    final secondaryLabel = widget.secondaryLabel, onSecondary = widget.onSecondary;
    final classes = ref.watch(todayClassesProvider);
    final text = Theme.of(context).textTheme;
    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(classLinkProvider);
        final _ = await ref.refresh(todayClassesProvider.future);
      },
      child: classes.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ListView(children: [
          Padding(padding: const EdgeInsets.all(24), child: Text('Could not load classes. ${friendlyError(e)}')),
          Center(child: OutlinedButton(onPressed: () => ref.invalidate(todayClassesProvider), child: const Text('Try again'))),
        ]),
        // R5-6: the list re-reads the links when the QC starts a class,
        // rebuilds every minute and refetches on app resume, so Join turns
        // black by itself.
        data: (items) => JoinRefresher(
          sessionIds: [for (final c in items) c.id],
          onResume: () => ref.invalidate(todayClassesProvider),
          builder: (context) {
            // Only the live or next class (the first that has not ended)
            // may have the black button.
            final now = clock.now();
            final main = items.where((c) => !c.isNotRunning && c.endsAt.isAfter(now)).firstOrNull;
            return ListView(
              padding: const EdgeInsets.only(top: 8, bottom: 16),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(dayFormat.format(now), style: text.headlineMedium),
                    Text('Times are in your time zone (${zoneTag(now)}).', style: text.bodySmall),
                  ]),
                ),
                if (items.isEmpty && widget.empty != null)
                  widget.empty!
                else if (items.isEmpty)
                  const Card(
                    child: ListTile(
                      leading: Icon(Icons.event_available),
                      title: Text('No classes today'),
                      subtitle: Text('Your next classes are in the Timetable tab.'),
                    ),
                  ),
                for (final c in items)
                  _TodayClassCard(
                    item: c,
                    main: c.id == main?.id,
                    onAction: onAction,
                    secondaryLabel: secondaryLabel,
                    onSecondary: onSecondary,
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// One of today's classes: when, whether it has started, and the action
/// (R5-6: the same Join rule as Home, from [joinStateFor]). The live or next
/// class ([main]) gets the black button once it can be joined; while the QC
/// has not started it the button is disabled and says why; before Join
/// opens a tonal button says when it opens.
class _TodayClassCard extends ConsumerWidget {
  const _TodayClassCard({required this.item, required this.main, this.onAction, this.secondaryLabel, this.onSecondary});
  final ClassItem item;
  final bool main;
  final void Function(BuildContext context, ClassItem item)? onAction;
  final String? secondaryLabel;
  final void Function(BuildContext context, ClassItem item)? onSecondary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    const time = timeFormat;
    final now = clock.now();
    final c = item;
    // B-144 / B-037: a class that will not run stays, greyed, with what
    // happens next, and nothing to join.
    final off = c.notRunningLabel;
    if (off != null) {
      return Opacity(
        opacity: 0.55,
        child: Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(c.studentName, style: text.titleMedium),
              Text('${courseLabel(c.course)} · ${time.format(c.startsAt.toLocal())} – ${time.format(c.endsAt.toLocal())}',
                  style: text.bodySmall),
              const SizedBox(height: 2),
              Text(off, style: text.bodySmall?.copyWith(color: RattilColors.ink, fontWeight: FontWeight.w500)),
            ]),
          ),
        ),
      );
    }
    final over = !c.endsAt.isAfter(now);
    final link = over ? null : ref.watch(classLinkProvider(c.id)).value;
    final join = joinStateFor(c, link, now);
    final action = onAction == null ? null : () => onAction!(context, c);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(c.studentName, style: text.titleMedium),
          Text('${courseLabel(c.course)} · ${time.format(c.startsAt.toLocal())} – ${time.format(c.endsAt.toLocal())}', style: text.bodySmall),
          const SizedBox(height: 2),
          JoinStatusText(key: ValueKey('today-status-${c.id}'), state: join),
          if (!over) ...[
            const SizedBox(height: 10),
            Row(children: [
              if (secondaryLabel != null) ...[
                Expanded(
                  child: OutlinedButton(onPressed: onSecondary == null ? null : () => onSecondary!(context, c), child: Text(secondaryLabel!)),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: JoinButton(
                  state: join,
                  main: main,
                  onJoin: action,
                  buttonKey: ValueKey('today-join-${c.id}'),
                  hintKey: ValueKey('today-hint-${c.id}'),
                ),
              ),
            ]),
          ],
        ]),
      ),
    );
  }
}

