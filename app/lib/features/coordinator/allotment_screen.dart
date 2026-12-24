import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/formats.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/domain.dart';
import '../../data/catalog.dart';
import 'allotment_repository.dart';
import '../../core/office_time.dart';
import '../../core/theme.dart';
import '../../core/time_zones.dart';
import '../../data/admin_repository.dart' show OverdueFamily, dashboardProvider, overdueProvider, settingsProvider, teamsProvider;
import '../../shared/text_dialog.dart' show confirmAction;
import 'slots_overdue_screens.dart' show slotsFreeText;
import 'package:rattil/core/clock.dart';
import '../../shared/async_view.dart';

/// Learners waiting for a team. Tap one to pick a time and a team.
class AllotmentQueueScreen extends ConsumerWidget {
  const AllotmentQueueScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final queue = ref.watch(allotmentQueueProvider);
    final catalog = ref.watch(catalogProvider).value;
    final slots = {for (final s in catalog?.slots ?? const <Slot>[]) s.id: s};
    final first = ref.watch(officeTimeFirstProvider);
    return RefreshIndicator(
      onRefresh: () => ref.refresh(allotmentQueueProvider.future),
      child: queue.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ListView(children: [Padding(padding: const EdgeInsets.all(24), child: Text('Could not load the queue. ${friendlyError(e)}'))]),
        data: (items) => items.isEmpty
            ? ListView(children: const [Padding(padding: EdgeInsets.all(24), child: Text('Nobody is waiting. Every learner has a team.'))])
            : ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: items.length + 1,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, i) {
                  if (i == 0) {
                    return Text('${items.length} waiting for a team', style: Theme.of(context).textTheme.titleMedium);
                  }
                  final q = items[i - 1];
                  final slot = slots[q.preferredSlotId];
                  return Card(
                    child: ListTile(
                      title: Text(q.fullName),
                      subtitle: Text([
                        '${q.category.label} · ${courseLabel(q.course)} · ${q.classMinutes} min',
                        '${q.teacherGender.label} teacher, ${q.qcGender.label} QC · ${q.country}',
                        if (slot != null) 'Wants ${officeClassTime(slot.nextStart, q.zone, first: first)} (${slot.shiftName})',
                        if (!q.paid) 'Not paid yet: team first, then pay',
                      ].join('\n')),
                      isThreeLine: true,
                      trailing: const Icon(Icons.chevron_right),
                      onTap: catalog == null
                          ? null
                          : () => showModalBottomSheet<void>(
                                context: context,
                                isScrollControlled: true,
                                builder: (_) => _AllotSheet(item: q, catalog: catalog),
                              ),
                    ),
                  );
                },
              ),
      ),
    );
  }
}

class _AllotSheet extends ConsumerStatefulWidget {
  const _AllotSheet({required this.item, required this.catalog});
  final QueueItem item;
  final Catalog catalog;

  @override
  ConsumerState<_AllotSheet> createState() => _AllotSheetState();
}

class _AllotSheetState extends ConsumerState<_AllotSheet> {
  late String? _slotId = widget.item.preferredSlotId ?? _slots.firstOrNull?.id;
  Future<List<TeamSuggestion>>? _suggestions;
  bool _busy = false;
  String? _error;

  List<Slot> get _slots {
    final country = Country.values.where((c) => c.code == widget.item.country).firstOrNull ?? Country.gb;
    return widget.catalog.slots.where((s) => s.suits(country)).toList();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final slot = _slotId;
    _suggestions = slot == null ? Future.value(const []) : ref.read(allotmentRepositoryProvider).suggest(widget.item.enrollmentId, slot);
  }

  /// The chosen time in the family's zone and Pakistan's (B-125).
  String _slotTime() {
    final slot = _slots.where((s) => s.id == _slotId).firstOrNull;
    return slot == null ? '' : officeClassTime(slot.nextStart, widget.item.zone, first: ref.read(officeTimeFirstProvider));
  }

  Future<void> _confirm(TeamSuggestion team) async {
    // B-175: a hold asks first, with the team, the time and how long.
    if (!widget.item.paid) {
      final hours = (ref.read(settingsProvider).value?.where((s) => s.key == 'team_hold_hours').firstOrNull?.value as num?)?.toInt() ?? 48;
      final ok = await confirmAction(
        context,
        title: holdQuestion(team.teamName, _slotTime(), hours),
        message: 'The family is asked to pay. Classes are made after payment.',
        confirm: 'Hold',
      );
      if (!ok || !mounted) return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      final n = await ref.read(allotmentRepositoryProvider).confirm(widget.item.enrollmentId, team.teamId, _slotId!);
      ref.invalidate(allotmentQueueProvider);
      // Waiting-for-a-team counts and team sizes change too.
      ref.invalidate(dashboardProvider);
      ref.invalidate(teamsProvider);
      navigator.pop();
      messenger.showSnackBar(SnackBar(
          content: Text(widget.item.paid
              ? '${widget.item.fullName} joined ${team.teamName}. $n classes created.'
              : '${team.teamName} is held for ${widget.item.fullName} for 48 hours. The family is asked to pay; '
                  'classes are made after payment.')));
    } on PostgrestException catch (e) {
      setState(() => _error = e.message);
    } catch (e) {
      setState(() => _error = 'Could not confirm. ${friendlyError(e)}');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final waited = dateTime(widget.item.waitingSince);
    // B-174: the family is on the Overdue list (whether a hold is allowed then is Q-22).
    final overdue = (ref.watch(overdueProvider).value ?? const <OverdueFamily>[])
        .where((f) => f.isFamilyOf(familyId: widget.item.familyId, fullName: widget.item.fullName))
        .firstOrNull;
    return SafeArea(
      // Scrolls on a small phone: the overdue line and the teams fit (B-174).
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Allot ${widget.item.fullName}', style: text.titleLarge),
            Text('Waiting since $waited · ${widget.item.level ?? ''}'),
            const SizedBox(height: 16),
            Text('Class time (Monday to Friday)', style: text.titleSmall),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final s in _slots)
                ChoiceChip(
                  // B-125: the family's time and Pakistan time.
                  label: Text('${officeClassTime(s.nextStart, widget.item.zone, first: ref.watch(officeTimeFirstProvider))}'
                      '${s.id == widget.item.preferredSlotId ? ' ★' : ''}'),
                  selected: s.id == _slotId,
                  onSelected: (_) => setState(() {
                    _slotId = s.id;
                    _load();
                  }),
                ),
            ]),
            const SizedBox(height: 4),
            const Text('★ the family\'s preferred time'),
            const SizedBox(height: 16),
            if (overdue != null) ...[
              OverdueBanner(family: overdue),
              const SizedBox(height: 12),
            ],
            Text('Teams free at this time', style: text.titleSmall),
            FutureBuilder<List<TeamSuggestion>>(
              future: _suggestions,
              builder: (context, snap) {
                if (snap.connectionState != ConnectionState.done) {
                  return const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()));
                }
                if (snap.hasError) return Text('Could not load teams: ${snap.error}');
                final teams = snap.data ?? const [];
                if (teams.isEmpty) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text('No team with the right teacher and QC is free at this time. Try another time, or hire for this slot.'),
                  );
                }
                return Column(children: [
                  for (final t in teams)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('${t.teamName}${t.hasSibling ? ' · teaches a sibling' : ''}'),
                      // B-175: the same unit as Free slots.
                      subtitle: Text('${t.teacherName} + ${t.qcName} · ${slotsFreeText(t.capacity - t.learners, t.capacity)}'),
                      trailing: FilledButton(
                        onPressed: _busy ? null : () => _confirm(t),
                        child: Text(widget.item.paid ? 'Confirm' : 'Hold'),
                      ),
                    ),
                ]);
              },
            ),
            if (!widget.item.paid)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text('Not paid yet: Hold keeps the team and time while the family pays.'),
              ),
            if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
        ),
      ),
    );
  }
}

/// "Family payment overdue · classes pause 25 Dec" in the bad style (B-174).
class OverdueBanner extends StatelessWidget {
  const OverdueBanner({super.key, required this.family});
  final OverdueFamily family;

  static String label(OverdueFamily f, [DateTime? now]) {
    final grace = f.graceUntil;
    if (grace == null || !grace.isAfter(now ?? clock.now())) return 'Family payment overdue · classes paused';
    return 'Family payment overdue · classes pause ${shortDate(grace)}';
  }

  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: RattilColors.bad.withValues(alpha: 0.10),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: RattilColors.bad.withValues(alpha: 0.35)),
        ),
        child: Row(children: [
          const Icon(Icons.error_outline, color: RattilColors.bad, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(label(family),
                style: const TextStyle(color: RattilColors.bad, fontWeight: FontWeight.w500)),
          ),
        ]),
      );
}

/// "Hold Team Bilal at 6:00 PM UK · 11:00 PM PKT for 48 hours?" (B-175).
String holdQuestion(String team, String time, int hours) =>
    'Hold $team${time.isEmpty ? '' : ' at $time'} for ${plural(hours, 'hour')}?';
