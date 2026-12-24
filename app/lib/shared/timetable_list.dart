import 'package:rattil/core/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';

import '../core/domain.dart';
import '../core/roles.dart';
import '../core/session.dart';
import '../core/time_zones.dart';
import '../data/class_item.dart';
import '../data/classes_repository.dart';
import 'async_view.dart';
import 'class_actions.dart';
import '../core/formats.dart';


DateTime _mondayLocal(DateTime d) {
  final day = DateTime(d.year, d.month, d.day);
  return day.subtract(Duration(days: day.weekday - 1));
}

DateTime _dateOf(DateTime d) => DateTime(d.year, d.month, d.day);

bool _sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

/// The timetable: a week strip with the number of classes each day, the
/// week's totals, and the chosen day's classes in time order (local time).
class TimetableList extends ConsumerStatefulWidget {
  const TimetableList({super.key});

  @override
  ConsumerState<TimetableList> createState() => _TimetableListState();
}

class _TimetableListState extends ConsumerState<TimetableList> {
  late DateTime _day = _today();
  DateTime get _monday => _mondayLocal(_day);

  bool get _staff {
    final role = ref.read(sessionProvider)?.role;
    return role == AppRole.teacher || role == AppRole.qc;
  }

  /// Today; for staff after midnight, tonight's shift (B-123).
  DateTime _today() => _staff ? shiftDayOf(clock.now()) : _dateOf(clock.now());

  void _go(DateTime d) => setState(() => _day = DateTime(d.year, d.month, d.day));

  /// The week's classes: for staff, by night shift (B-123).
  FutureProvider<List<ClassItem>> _weekProvider(bool staff) =>
      staff ? staffWeekClassesProvider(_monday) : weekClassesProvider(_monday);

  @override
  Widget build(BuildContext context) {
    final role = ref.watch(sessionProvider)?.role;
    final staff = role == AppRole.teacher || role == AppRole.qc;
    final week = ref.watch(_weekProvider(staff));
    // B-123: staff see a class under its night shift's evening.
    DateTime dayOf(ClassItem c) => staff ? shiftDayOf(c.startsAt) : _dateOf(c.startsAt.toLocal());
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final today = _today();
    final all = week.value ?? const <ClassItem>[];
    // Cancelled and moved classes stay on the day (B-144) but not in the totals.
    final items = all.where((c) => !c.isNotRunning).toList();
    final minutes = items.fold<int>(0, (s, c) => s + c.endsAt.difference(c.startsAt).inMinutes);
    final dayItems = all.where((c) => _sameDay(dayOf(c), _day)).toList()
      ..sort((a, b) => a.startsAt.compareTo(b.startsAt));

    return Column(children: [
      Material(
        color: Colors.transparent,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
            child: Row(children: [
              IconButton(tooltip: 'Previous week', onPressed: () => _go(_day.subtract(const Duration(days: 7))), icon: const Icon(Icons.chevron_left)),
              Expanded(child: Text(monthYear(_day), style: text.titleMedium, textAlign: TextAlign.center)),
              if (!_sameDay(_day, today)) TextButton(onPressed: () => _go(today), child: const Text('Today')),
              IconButton(tooltip: 'Next week', onPressed: () => _go(_day.add(const Duration(days: 7))), icon: const Icon(Icons.chevron_right)),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(children: [
              for (var i = 0; i < 7; i++) _dayPill(context, _monday.add(Duration(days: i)), items, today, dayOf),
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
          onRefresh: () => ref.refresh(_weekProvider(staff).future),
          child: week.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => LoadError(what: 'the timetable', error: e, onRetry: () => ref.invalidate(_weekProvider(staff))),
            data: (_) => dayItems.isEmpty
                ? ListView(children: [
                    Padding(
                      padding: const EdgeInsets.all(32),
                      child: Column(children: [
                        Icon(Icons.event_available, size: 48, color: scheme.outline),
                        const SizedBox(height: 8),
                        Text('No classes on ${weekdayName(_day)}', style: text.titleMedium),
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
                      child: Text(dayFormat.format(_day), style: text.titleMedium),
                    ),
                    for (final c in dayItems)
                      _ClassRow(item: c, staff: staff, afterMidnight: staff && !_sameDay(c.startsAt.toLocal(), _day)),
                  ]),
          ),
        ),
      ),
    ]);
  }

  Widget _dayPill(BuildContext context, DateTime d, List<ClassItem> items, DateTime today, DateTime Function(ClassItem) dayOf) {
    final scheme = Theme.of(context).colorScheme;
    final selected = _sameDay(d, _day);
    final isToday = _sameDay(d, today);
    final n = items.where((c) => _sameDay(dayOf(c), d)).length;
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
              Text(weekdayName(d, short: true).substring(0, 1), style: TextStyle(color: fg, fontSize: 12)),
              Text('${d.day}', style: TextStyle(color: fg, fontWeight: FontWeight.w600, fontSize: 16)),
              const SizedBox(height: 2),
              n == 0
                  ? const SizedBox(height: 14)
                  : Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5),
                      decoration: BoxDecoration(
                        color: selected ? scheme.onPrimary : scheme.primaryContainer,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text('$n', style: TextStyle(fontSize: 11, color: selected ? scheme.primary : scheme.onPrimaryContainer)),
                    ),
            ]),
          ),
        ),
      ),
    );
  }
}

class _ClassRow extends StatelessWidget {
  const _ClassRow({required this.item, this.staff = false, this.afterMidnight = false});
  final ClassItem item;

  /// B-123: the class is after midnight, in the evening's shift.
  final bool afterMidnight;

  /// Staff also see the family's time (B-124).
  final bool staff;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final now = clock.now();
    final start = item.startsAt.toLocal();
    final end = item.endsAt.toLocal();
    final live = now.isAfter(start) && now.isBefore(end);
    final past = now.isAfter(end);
    final off = item.notRunningLabel;
    // B-101: one set of status styles; no colour per course.
    final (badge, tone) = switch (item.status) {
      _ when off != null => (off, PillTone.neutral),
      'assessment' => ('Assessment', PillTone.neutral),
      'makeup' => ('Makeup', PillTone.neutral),
      'done' => ('Done', PillTone.good),
      'missed' => ('Missed', PillTone.bad),
      _ when live => ('Now', PillTone.neutral),
      _ => ('', PillTone.neutral),
    };
    return Opacity(
      // B-144: a class that will not run stays, greyed.
      opacity: off != null ? 0.55 : past && !live ? 0.7 : 1,
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          width: 68,
          child: Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(clockTime(start),
                  style: text.labelLarge?.copyWith(decoration: off != null ? TextDecoration.lineThrough : null), maxLines: 1),
              Text('${end.difference(start).inMinutes} min', style: text.bodySmall),
              if (afterMidnight)
                Text('after midnight', key: const ValueKey('after-midnight'), style: text.bodySmall, textAlign: TextAlign.end),
            ]),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Card(
            margin: const EdgeInsets.only(bottom: 8),
            shape: live && off == null
                ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: const BorderSide(color: RattilColors.ink, width: 1.5))
                : null,
            // B-143: the row opens what can be done with the class.
            child: InkWell(
              onTap: () => openClassActions(context, item),
              child: Semantics(
                button: true,
                label: '${item.studentName}, ${clockTime(start)}, open actions',
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Text(item.studentName, style: text.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis)),
                      const Icon(Icons.chevron_right, size: 20, color: RattilColors.ink2),
                    ]),
                    const SizedBox(height: 2),
                    // The time is in the left column; staff see the family's
                    // time here instead (B-124).
                    Text(courseLabel(item.course), style: text.bodyMedium),
                    if (staff)
                      if (familyLine(item.startsAt, item.homeZone) case final fam?) Text(fam, style: text.bodySmall),
                    if (badge.isNotEmpty) ...[const SizedBox(height: 6), StatusPill(badge, tone: tone)],
                  ]),
                ),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}
