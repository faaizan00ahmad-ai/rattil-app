import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/clock.dart';
import '../core/domain.dart';
import '../core/formats.dart';
import '../core/theme.dart';
import '../data/account_repository.dart';
import '../data/class_item.dart';
import '../data/class_link_repository.dart';
import '../data/classes_repository.dart';
import 'join_class.dart';

/// What the Home "Next class" card says, worked out from the classes and
/// the clock (kept apart from the widget so it can be tested at any time).
class NextClassView {
  const NextClassView({required this.title, required this.when, this.item, this.more = 0, this.canJoin = false, this.opensAt});

  /// "Aisha · Noorani Qaida", "No class today", "Waiting for a team".
  final String title;

  /// "Tonight 7:30 PM", "in 25 min", "Next Thu 7:30 PM", or a short line.
  final String when;

  /// Today's soonest class, when there is one (the Join action's class).
  final ClassItem? item;

  /// How many more classes today ("+1 more today").
  final int more;

  /// Join is allowed now (the same rule as Classes · Today).
  final bool canJoin;

  /// When Join opens, while it is not open yet.
  final DateTime? opensAt;

  static NextClassView of(List<ClassItem> items, DateTime now, {bool own = false, bool waiting = false, bool started = false}) {
    final coming = [for (final c in items) if (!c.isNotRunning && c.endsAt.isAfter(now)) c]
      ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
    if (coming.isEmpty) {
      return waiting
          ? const NextClassView(title: 'Waiting for a team', when: 'We are matching a Teacher and QC. You will be told.')
          : const NextClassView(title: 'No class booked', when: 'Your classes show here once they are set.');
    }
    final local = now.toLocal();
    bool today(ClassItem c) {
      final l = c.startsAt.toLocal();
      return l.year == local.year && l.month == local.month && l.day == local.day;
    }

    final first = coming.first;
    if (!today(first) && first.startsAt.isAfter(now)) {
      return NextClassView(
        title: 'No class today',
        when: 'Next ${weekdayName(first.startsAt, short: true)} ${localTime(first.startsAt)}',
      );
    }
    final who = own ? courseLabel(first.course) : '${first.studentName.split(' ').first} · ${courseLabel(first.course)}';
    final mins = first.startsAt.difference(now).inMinutes;
    final String when;
    if (!first.startsAt.isAfter(now)) {
      when = 'Now · until ${localTime(first.endsAt)}';
    } else if (mins < 60) {
      when = 'in ${mins < 1 ? 1 : mins} min';
    } else {
      when = '${first.startsAt.toLocal().hour >= 17 ? 'Tonight' : 'Today'} ${localTime(first.startsAt)}';
    }
    final open = started || linkOpenFor('family', first.startsAt, now);
    return NextClassView(
      title: who,
      when: when,
      item: first,
      more: coming.skip(1).where(today).length,
      canJoin: open,
      opensAt: open ? null : first.startsAt.subtract(const Duration(minutes: 10)),
    );
  }
}

/// Home's "Next class" card for a Parent or Learner: the soonest class with
/// a black "Join class" pill when joining is allowed (the same action as
/// Classes · Today), "Join opens at …" before that, or the next day with a
/// class. "+1 more today" opens the Classes space.
class NextClassCard extends ConsumerWidget {
  const NextClassCard({super.key, this.own = false, required this.onClasses});

  /// The learner's own classes (the course is named, not the learner).
  final bool own;
  final VoidCallback onClasses;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(upcomingClassesProvider).value;
    if (items == null) return const SizedBox.shrink();
    final now = clock.now();
    final learners = own ? const <MyLearner>[] : ref.watch(myLearnersProvider).value ?? const <MyLearner>[];
    final waiting = learners.isNotEmpty && learners.every((l) => !l.isActive);
    var v = NextClassView.of(items, now, own: own, waiting: waiting);
    final item = v.item;
    if (item != null && !v.canJoin) {
      // The QC started early: Join opens at once, as on Classes · Today.
      final link = ref.watch(classLinkProvider(item.id)).value;
      if (link?.started ?? false) v = NextClassView.of(items, now, own: own, waiting: waiting, started: true);
    }
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Glass(
        key: const ValueKey('home-next-class'),
        padding: EdgeInsets.zero,
        radius: 24,
        child: InkWell(
          onTap: onClasses,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Next class', style: text.bodySmall),
              const SizedBox(height: 2),
              Text(v.title, key: const ValueKey('next-class-title'), style: text.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
              Text(v.when, key: const ValueKey('next-class-when'), style: text.bodySmall, maxLines: 2, overflow: TextOverflow.ellipsis),
              if (item != null) ...[
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                    child: v.canJoin
                        ? FilledButton.icon(
                            key: const ValueKey('next-class-join'),
                            onPressed: () => joinClass(context, item),
                            icon: const Icon(Icons.videocam),
                            label: const Text('Join class'),
                          )
                        : Text('Join opens at ${localTime(v.opensAt!)}',
                            key: const ValueKey('next-class-opens'), style: text.bodyMedium?.copyWith(color: RattilColors.ink2)),
                  ),
                  if (v.more > 0)
                    Flexible(
                      child: TextButton(
                        key: const ValueKey('next-class-more'),
                        onPressed: onClasses,
                        child: Text('+${v.more} more today', maxLines: 2, textAlign: TextAlign.center),
                      ),
                    ),
                ]),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}
