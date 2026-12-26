import 'dart:async';

import 'package:rattil/core/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/class_item.dart';
import '../core/domain.dart';
import '../data/classes_repository.dart';
import '../data/class_link_repository.dart';
import '../core/theme.dart';
import 'async_view.dart';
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
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    // Every 30 seconds: re-check which classes the QC has started, so Join
    // turns on without pulling to refresh.
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) ref.invalidate(classLinkProvider);
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final actionLabel = widget.actionLabel, onAction = widget.onAction;
    final secondaryLabel = widget.secondaryLabel, onSecondary = widget.onSecondary;
    final classes = ref.watch(todayClassesProvider);
    final text = Theme.of(context).textTheme;
    final now = clock.now();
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
        data: (items) => ListView(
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
                actionLabel: actionLabel,
                onAction: onAction,
                secondaryLabel: secondaryLabel,
                onSecondary: onSecondary,
              ),
          ],
        ),
      ),
    );
  }
}

/// One of today's classes: when, whether it has started, and the action.
/// The action is the main black button once the class has started (or its
/// in-app room is open); before that it is a lighter button, and tapping it
/// says when the class opens.
class _TodayClassCard extends ConsumerWidget {
  const _TodayClassCard({required this.item, required this.actionLabel, this.onAction, this.secondaryLabel, this.onSecondary});
  final ClassItem item;
  final String actionLabel;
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
    final ready = (link?.started ?? false) || (link != null && !link.isMeet && link.canJoin);
    final mins = c.startsAt.difference(now).inMinutes;
    final (status, color) = over
        ? ('Finished', RattilColors.ink2)
        : link?.started ?? false
            ? ('Started · join now', RattilColors.good)
            : ready
                ? ('Class room open · join now', RattilColors.good)
                : mins > 60
                    ? ('Starts in ${mins ~/ 60} h ${mins % 60} min', RattilColors.ink2)
                    : mins > 0
                        ? ('Starts in $mins min', RattilColors.ink2)
                        : ('Waiting for the QC to start', RattilColors.warn);
    final action = onAction == null ? null : () => onAction!(context, c);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(c.studentName, style: text.titleMedium),
          Text('${courseLabel(c.course)} · ${time.format(c.startsAt.toLocal())} – ${time.format(c.endsAt.toLocal())}', style: text.bodySmall),
          const SizedBox(height: 2),
          Text(status, style: text.bodySmall?.copyWith(color: color, fontWeight: FontWeight.w500)),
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
                child: ready
                    ? FilledButton.icon(onPressed: action, icon: const Icon(Icons.videocam), label: Text(actionLabel))
                    : OutlinedButton.icon(onPressed: action, icon: const Icon(Icons.videocam_outlined), label: Text(actionLabel)),
              ),
            ]),
          ],
        ]),
      ),
    );
  }
}

