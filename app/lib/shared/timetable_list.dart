import 'package:rattil/core/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';

import '../core/domain.dart';
import '../core/roles.dart';
import '../core/session.dart';
import '../core/time_zones.dart';
import '../data/class_item.dart';
import '../data/classes_repository.dart';
import 'async_view.dart';

/// A colour per course, so a week reads at a glance.
Color courseColor(String course) => switch (course) {
      'noorani_qaida' => RattilColors.good,
      'nazra' => const Color(0xFF3E5C8A),
      'tajweed' => const Color(0xFF6B4E8E),
      'hifz' => RattilColors.warn,
      _ => RattilColors.ink2,
    };

DateTime _mondayLocal(DateTime d) {
  final day = DateTime(d.year, d.month, d.day);
  return day.subtract(Duration(days: day.weekday - 1));
}

bool _sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

/// The timetable: a week strip with the number of classes each day, the
/// week's totals, and the chosen day's classes in time order (local time).
class TimetableList extends ConsumerStatefulWidget {
  const TimetableList({super.key});

  @override
  ConsumerState<TimetableList> createState() => _TimetableListState();
}

class _TimetableListState extends ConsumerState<TimetableList> {
  late DateTime _day = DateTime(clock.now().year, clock.now().month, clock.now().day);
  DateTime get _monday => _mondayLocal(_day);

  void _go(DateTime d) => setState(() => _day = DateTime(d.year, d.month, d.day));

  @override
  Widget build(BuildContext context) {
    final week = ref.watch(weekClassesProvider(_monday));
    final role = ref.watch(sessionProvider)?.role;
    final staff = role == AppRole.teacher || role == AppRole.qc;
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final today = clock.now();
    final items = week.value ?? const <ClassItem>[];
    final minutes = items.fold<int>(0, (s, c) => s + c.endsAt.difference(c.startsAt).inMinutes);
    final dayItems = items.where((c) => _sameDay(c.startsAt.toLocal(), _day)).toList()
      ..sort((a, b) => a.startsAt.compareTo(b.startsAt));

    return Column(children: [
      Material(
        color: Colors.transparent,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
            child: Row(children: [
              IconButton(tooltip: 'Previous week', onPressed: () => _go(_day.subtract(const Duration(days: 7))), icon: const Icon(Icons.chevron_left)),
              Expanded(child: Text(DateFormat('MMMM yyyy').format(_day), style: text.titleMedium, textAlign: TextAlign.center)),
              if (!_sameDay(_day, today)) TextButton(onPressed: () => _go(today), child: const Text('Today')),
              IconButton(tooltip: 'Next week', onPressed: () => _go(_day.add(const Duration(days: 7))), icon: const Icon(Icons.chevron_right)),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(children: [
              for (var i = 0; i < 7; i++) _dayPill(context, _monday.add(Duration(days: i)), items, today),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
            child: Row(children: [
              Icon(Icons.insights, size: 16, color: scheme.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(week.isLoading
                    ? 'Loading the week...'
                    : 'This week: ${plural(items.length, 'class', 'classes')} · ${minutes ~/ 60}h ${minutes % 60}m'),
              ),
            ]),
          ),
        ]),
      ),
      Expanded(
        child: RefreshIndicator(
          onRefresh: () => ref.refresh(weekClassesProvider(_monday).future),
          child: week.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => ListView(children: [Padding(padding: const EdgeInsets.all(24), child: Text('Could not load the timetable. ${friendlyError(e)}'))]),
            data: (_) => dayItems.isEmpty
                ? ListView(children: [
                    Padding(
                      padding: const EdgeInsets.all(32),
                      child: Column(children: [
                        Icon(Icons.event_available, size: 48, color: scheme.outline),
                        const SizedBox(height: 8),
                        Text('No classes on ${DateFormat('EEEE').format(_day)}', style: text.titleMedium),
                        if (items.isEmpty)
                          const Padding(
                            padding: EdgeInsets.only(top: 6),
                            child: Text('Classes appear here once a coordinator confirms the team and time.', textAlign: TextAlign.center),
                          ),
                      ]),
                    ),
                  ])
                : ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 24), children: [
                    Padding(
                      padding: const EdgeInsets.only(left: 4, bottom: 8),
                      child: Text(DateFormat('EEEE d MMMM').format(_day), style: text.titleMedium),
                    ),
                    for (final c in dayItems) _ClassRow(item: c, staff: staff),
                  ]),
          ),
        ),
      ),
    ]);
  }

  Widget _dayPill(BuildContext context, DateTime d, List<ClassItem> items, DateTime today) {
    final scheme = Theme.of(context).colorScheme;
    final selected = _sameDay(d, _day);
    final isToday = _sameDay(d, today);
    final n = items.where((c) => _sameDay(c.startsAt.toLocal(), d)).length;
    final fg = selected ? scheme.onPrimary : scheme.onSurface;
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2),
        child: InkWell(
          key: ValueKey('day-${d.weekday}'),
          borderRadius: BorderRadius.circular(14),
          onTap: () => _go(d),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(
              color: selected ? scheme.primary : null,
              borderRadius: BorderRadius.circular(14),
              border: isToday && !selected ? Border.all(color: scheme.primary) : null,
            ),
            child: Column(children: [
              Text(DateFormat('E').format(d).substring(0, 1), style: TextStyle(color: fg, fontSize: 12)),
              Text('${d.day}', style: TextStyle(color: fg, fontWeight: FontWeight.bold, fontSize: 16)),
              const SizedBox(height: 2),
              n == 0
                  ? const SizedBox(height: 14)
                  : Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5),
                      decoration: BoxDecoration(
                        color: selected ? scheme.onPrimary : scheme.primaryContainer,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text('$n', style: TextStyle(fontSize: 10, color: selected ? scheme.primary : scheme.onPrimaryContainer)),
                    ),
            ]),
          ),
        ),
      ),
    );
  }
}

class _ClassRow extends StatelessWidget {
  const _ClassRow({required this.item, this.staff = false});
  final ClassItem item;

  /// Staff also see the family's time (B-124).
  final bool staff;

  @override
  Widget build(BuildContext context) {
    final time = DateFormat.jm();
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final now = clock.now();
    final start = item.startsAt.toLocal();
    final end = item.endsAt.toLocal();
    final live = now.isAfter(start) && now.isBefore(end);
    final past = now.isAfter(end);
    final color = courseColor(item.course);
    final (badge, badgeColor) = switch (item.status) {
      'assessment' => ('Assessment', RattilColors.ink),
      'done' => ('Done', RattilColors.good),
      'missed' => ('Missed', scheme.error),
      'cancelled' => ('Cancelled', scheme.outline),
      _ when live => ('Now', RattilColors.ink),
      _ => ('', scheme.outline),
    };
    return Opacity(
      opacity: past && !live ? 0.6 : 1,
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          width: 64,
          child: Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(time.format(start), style: text.labelLarge),
              Text('${end.difference(start).inMinutes} min', style: text.bodySmall),
            ]),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Card(
            margin: const EdgeInsets.only(bottom: 8),
            clipBehavior: Clip.antiAlias,
            shape: live ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: const BorderSide(color: RattilColors.ink, width: 1.5)) : null,
            child: IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Container(width: 5, color: color),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        Expanded(child: Text(item.studentName, style: text.titleMedium)),
                        if (badge.isNotEmpty)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            // "Now" is a solid black pill; the others are tinted.
                            decoration: BoxDecoration(
                              color: live && badge == 'Now' ? RattilColors.ink : badgeColor.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Text(badge,
                                style: TextStyle(color: live && badge == 'Now' ? Colors.white : badgeColor, fontSize: 12, fontWeight: FontWeight.w600)),
                          ),
                      ]),
                      const SizedBox(height: 2),
                      Text('${courseLabel(item.course)} · ${time.format(start)} – ${time.format(end)}'),
                      if (staff)
                        if (familyLine(item.startsAt, item.homeZone) case final fam?) Text(fam, style: text.bodySmall),
                    ]),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}
