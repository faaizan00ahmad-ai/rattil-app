import 'package:rattil/core/clock.dart';
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../safeguarding/safeguarding_screens.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/domain.dart';
import '../../core/live_data.dart';
import '../../core/shift.dart';
import '../../core/time_zones.dart';
import '../../data/chat_repository.dart';
import '../../data/class_item.dart';
import '../../data/class_link_repository.dart';
import '../../data/classes_repository.dart';
import '../../data/modules_repository.dart';
import '../../data/reports_repository.dart';
import '../../data/teacher_repository.dart';
import '../../shared/chat_screens.dart';
import '../../shared/join_class.dart';
import '../../shared/text_dialog.dart';
import 'lesson_log_screen.dart';
import '../../shared/async_view.dart';
import '../../core/formats.dart';
import '../../shared/info_button.dart';
import '../qc/qc_today_screen.dart' show untilText;

String _hm(DateTime t) => localTime(t);

/// The Quran Teacher's day. For each class: Accept it, Join when the QC has
/// started the meeting (the join is recorded as the Teacher's side of
/// attendance), teach, then write the class remarks.
class TeacherTodayScreen extends ConsumerStatefulWidget {
  const TeacherTodayScreen({super.key});

  @override
  ConsumerState<TeacherTodayScreen> createState() => _TeacherTodayScreenState();
}

class _TeacherTodayScreenState extends ConsumerState<TeacherTodayScreen> {
  Timer? _tick;
  var _ticks = 0;

  /// B-141: "Remarks due" shows only the classes still needing remarks.
  var _remarksOnly = false;
  late DateTime _updatedAt = clock.now();

  @override
  void initState() {
    super.initState();
    // B-157: every 15 seconds while a class is live (else every 30), the
    // class links, check-ins and reports load again: the Teacher sees the
    // QC start the class (Join now) without a pull.
    _tick = Timer.periodic(liveClassRefetch, (_) {
      if (!mounted) return;
      _ticks++;
      final items = ref.read(shiftClassesProvider(shiftAt())).value ?? const <ClassItem>[];
      if (anyClassLive(items, clock.now()) || _ticks.isEven) {
        _reload();
      } else {
        setState(() {});
      }
    });
  }

  /// Fetches what changes during a class, and says when.
  void _reload() {
    ref.invalidate(classLinkProvider);
    ref.invalidate(checkInsProvider);
    ref.invalidate(reportProvider);
    ref.invalidate(acceptedAtProvider);
    setState(() => _updatedAt = clock.now());
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    setState(() => _updatedAt = clock.now());
    ref.invalidate(acceptedAtProvider);
    ref.invalidate(checkInsProvider);
    ref.invalidate(classLinkProvider);
    ref.invalidate(reportProvider);
    final shift = shiftAt();
    ref.invalidate(previousShiftClassesProvider(shift));
    final _ = await ref.refresh(shiftClassesProvider(shift).future);
  }

  Future<void> _acceptAll(List<ClassItem> items) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      for (final c in items) {
        await ref.read(checkInRepositoryProvider).accept(c.id);
        ref.invalidate(acceptedAtProvider(c.id));
      }
      showMessage(messenger, 'Accepted ${plural(items.length, 'class')}.');
    } catch (e) {
      showMessage(messenger, e is PostgrestException ? e.message : e is StateError ? e.message : friendlyError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    // B-122: "Today" is tonight's shift (noon to noon, Pakistan time), so
    // classes after midnight stay here.
    final shift = shiftAt();
    final classes = ref.watch(shiftClassesProvider(shift));
    // B-157: Realtime changes to classes reload at once.
    ref.listen(liveTickProvider('class_sessions'), (_, _) => _reload());
    final earlier = ref.watch(previousShiftClassesProvider(shift)).value ?? const <ClassItem>[];
    final text = Theme.of(context).textTheme;
    return RefreshIndicator(
      onRefresh: _refresh,
      child: classes.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => LoadError(what: 'your classes', error: e, onRetry: _refresh),
        data: (items) {
          final open = items.where((c) => !c.isNotRunning).toList();
          final now = clock.now().toUtc();
          final toAccept = [
            for (final c in open)
              if (ref.watch(acceptedAtProvider(c.id)).value == null && c.endsAt.isAfter(now)) c,
          ];
          final stillToDo = [
            for (final c in earlier)
              if (!c.endsAt.isAfter(now) && teacherRemarksMissing(ref.watch(reportProvider(c.id)).value)) c,
          ];
          // B-141: classes of tonight that ended without remarks.
          final remarksDue = [
            for (final c in open)
              if (!c.endsAt.isAfter(now) && teacherRemarksMissing(ref.watch(reportProvider(c.id)).value)) c,
          ];
          final dueCount = remarksDue.length + stillToDo.length;
          final next = open.where((c) => c.endsAt.isAfter(now)).firstOrNull;
          final shown = _remarksOnly ? remarksDue : open;
          final canAccept = ref.watch(moduleAccessProvider).on('teacher_accept');
          return GutterList(children: [
            Row(children: [
              Expanded(child: Text(shift.title, style: text.titleLarge, maxLines: 1, overflow: TextOverflow.ellipsis)),
              const InfoButton(
                title: 'Your classes',
                text: 'Accept your classes, join when the QC starts them, teach, then write your remarks. '
                    'Times are in your time zone; the family\'s time is under each class.',
              ),
            ]),
            // One short line: when it was updated, and whose times these are.
            Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text('Updated ${localTime(_updatedAt)}', key: const ValueKey('updated-at'), style: text.bodySmall),
              const ZoneTag(family: true),
            ]),
            const SizedBox(height: 10),
            // B-141: what is next, in place of the stat tiles.
            if (next != null) _NextHero(item: next, now: now),
            if (dueCount > 0 || _remarksOnly)
              Wrap(spacing: 6, runSpacing: 6, children: [
                FilterChip(
                  key: const ValueKey('remarks-due'),
                  avatar: const Icon(Icons.edit_note, size: 18),
                  label: Text('Remarks due $dueCount'),
                  tooltip: 'Show only the classes that need remarks',
                  selected: _remarksOnly,
                  onSelected: (v) => setState(() => _remarksOnly = v),
                ),
              ]),
            if (toAccept.isNotEmpty && canAccept && !_remarksOnly)
              Card(
                key: const ValueKey('accept-banner'),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text('${plural(toAccept.length, 'class', 'classes')} to accept',
                        style: text.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
                    Text('Your QC sees what you accept.', style: text.bodySmall),
                    const SizedBox(height: 10),
                    FilledButton(
                        key: const ValueKey('accept-all'),
                        onPressed: () => _acceptAll(toAccept),
                        child: Text(toAccept.length == 1 ? 'Accept this class' : 'Accept all ${toAccept.length}')),
                  ]),
                ),
              ),
            if (open.isEmpty)
              const Padding(padding: EdgeInsets.all(24), child: Text('No classes tonight.', textAlign: TextAlign.center)),
            if (_remarksOnly && remarksDue.isEmpty && stillToDo.isEmpty)
              const Padding(padding: EdgeInsets.all(24), child: Text('All remarks are written.', textAlign: TextAlign.center)),
            for (final c in shown) TeacherClassCard(item: c, now: now),
            // B-037: tonight's classes the academy cancelled stay, greyed.
            if (!_remarksOnly)
              for (final c in items.where((c) => c.status == 'cancelled_academy'))
                Opacity(
                  key: ValueKey('not-running-${c.id}'),
                  opacity: 0.55,
                  child: Card(
                    child: ListTile(
                      title: Text(c.studentName, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text('${_hm(c.startsAt)} · ${c.notRunningLabel}'),
                    ),
                  ),
                ),
            if (stillToDo.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text('Still to do', style: text.titleMedium),
              Text('From the last shift: ${plural(stillToDo.length, 'class', 'classes')} without remarks.', style: text.bodySmall),
              for (final c in stillToDo) TeacherClassCard(item: c, now: now, showDay: true),
            ],
          ]);
        },
      ),
    );
  }
}

/// B-141: "Next: Yusuf in 8 min" with Join, or the class running now.
class _NextHero extends ConsumerWidget {
  const _NextHero({required this.item, required this.now});
  final ClassItem item;
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final running = !now.isBefore(item.startsAt);
    final accepted = ref.watch(acceptedAtProvider(item.id)).value != null;
    final title = running ? 'Now: ${item.studentName}' : 'Next: ${item.studentName} ${untilText(item.startsAt, now)}';
    return Card(
      key: const ValueKey('next-hero'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: text.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
              Text('${courseLabel(item.course)} · ${_hm(item.startsAt)}', style: text.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
            ]),
          ),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: () => TeacherClassCard(item: item, now: now).join(context, ref, accepted: accepted),
            child: const Text('Join'),
          ),
        ]),
      ),
    );
  }
}

/// One class with its three steps: Accept, Join, Remarks.
class TeacherClassCard extends ConsumerWidget {
  const TeacherClassCard({super.key, required this.item, required this.now, this.showDay = false});
  final ClassItem item;
  final DateTime now;

  /// Show the class's day (a class from the last shift, in "Still to do").
  final bool showDay;

  /// B-130: Accept is offered only for classes more than this far away;
  /// nearer classes show Join class, which accepts on the way in.
  static const acceptAhead = Duration(minutes: 30);

  /// B-140: how long after the start a missing learner is pointed out.
  static const learnerWait = Duration(minutes: 5);

  /// Join class accepts the class first (B-130), then joins.
  Future<void> join(BuildContext context, WidgetRef ref, {required bool accepted}) async {
    final container = ProviderScope.containerOf(context);
    if (!accepted && container.read(moduleAccessProvider).on('teacher_accept')) {
      try {
        await container.read(checkInRepositoryProvider).accept(item.id);
      } catch (_) {
        // Joining matters more: the server accepts on check-in too.
      }
    }
    if (context.mounted) await joinClass(context, item);
    container.invalidate(acceptedAtProvider(item.id));
  }

  Future<void> _accept(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(checkInRepositoryProvider).accept(item.id);
      ref.invalidate(acceptedAtProvider(item.id));
      showMessage(messenger, 'Accepted ${item.studentName}\'s class.');
    } catch (e) {
      showMessage(messenger, e is PostgrestException ? e.message : e is StateError ? e.message : friendlyError(e));
    }
  }

  Future<void> _message(BuildContext context, WidgetRef ref, {String? draft}) async {
    final navigator = Navigator.of(context);
    final threadId = await ref.read(chatRepositoryProvider).openChat(item.studentId);
    final qc = ref.read(reportProvider(item.id)).value?.qcName;
    await navigator.push(MaterialPageRoute<void>(
        builder: (_) => ChatScreen(
            threadId: threadId,
            title: item.studentName,
            studentId: item.studentId,
            staff: qc == null ? null : '$qc (QC)',
            draft: draft)));
    ref.invalidate(chatInboxProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final access = ref.watch(moduleAccessProvider);
    final accepted = ref.watch(acceptedAtProvider(item.id)).value;
    final started = ref.watch(classLinkProvider(item.id)).value?.started ?? false;
    final (joined, learnerJoined) = joinTimes(ref.watch(checkInsProvider(item.id)).value ?? const []);
    final report = ref.watch(reportProvider(item.id)).value;
    final remarks = (report?.lesson ?? '').isNotEmpty;
    final ended = !item.endsAt.isAfter(now);
    final live = !now.isBefore(item.startsAt.subtract(const Duration(minutes: 10))) && !ended;
    final waiting = !ended && !started && !now.isBefore(item.startsAt);
    final offerAccept = accepted == null && !ended && item.startsAt.difference(now) > acceptAhead && access.on('teacher_accept');
    final qcName = report?.qcName ?? 'the QC';
    final assessment = item.status == 'assessment';
    final remarksOpen = access.on('teacher_remarks') && !now.isBefore(item.startsAt);
    // B-140: the class is on, 5 minutes in, and the learner has not joined.
    final learnerMissing = started &&
        !ended &&
        learnerJoined == null &&
        !now.isBefore(item.startsAt.add(learnerWait)) &&
        access.on('teacher_messages');

    final String state;
    // B-128: short labels, on their own line.
    if (ended) {
      state = remarks ? 'Done' : 'Remarks due';
    } else if (started) {
      state = joined == null ? 'Join now' : 'In class';
    } else if (accepted == null) {
      // Join accepts too (B-130), so the chip names the step, not a button.
      state = 'To accept';
    } else {
      state = live ? 'Waiting for QC' : 'Accepted';
    }
    // B-101: things to do are warn, not errors (bad stays for real
    // problems); good only for a finished class.
    final tone = switch (state) {
      'Done' => PillTone.good,
      'Remarks due' || 'To accept' || 'Waiting for QC' => PillTone.warn,
      _ => PillTone.neutral,
    };

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 8, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            // The phone's time; the family's is on its own line below
            // (B-124), so the row fits the narrowest phones at any hour.
            Expanded(
              child: Text('${showDay ? '${weekdayName(item.startsAt, short: true)} ' : ''}${_hm(item.startsAt)}',
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: text.titleSmall),
            ),
            const Spacer(),
            // B-026: always on (the safeguarding module is locked).
            ReportConcernButton(studentId: item.studentId, learnerName: item.studentName, source: 'teacher_class'),
            if (access.on('teacher_messages'))
              IconButton(
                tooltip: 'Message ${item.studentName} and family',
                visualDensity: VisualDensity.compact,
                onPressed: () => _message(context, ref),
                icon: const Icon(Icons.chat_bubble_outline),
              ),
          ]),
          // B-128: the status on its own line, never cut.
          StatusPill(state, tone: tone),
          const SizedBox(height: 4),
          Text(item.studentName, style: text.titleMedium),
          Text('${courseLabel(item.course)} · ${_hm(item.startsAt)} – ${_hm(item.endsAt)}'
              '${assessment ? ' · Placement assessment with the QC' : ''}', style: text.bodySmall),
          if (staffFamilyLine(item) case final fam?) Text(fam, style: text.bodySmall),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 4, children: [
            _Step('Accepted', accepted == null ? null : _hm(accepted)),
            _Step('You joined', joined == null ? null : _hm(joined)),
            _Step('Learner joined', learnerJoined == null ? null : _hm(learnerJoined)),
            _Step('Remarks written', remarks ? '' : null),
            if (report?.teacherMark != null) _Step('QC marked you', report!.teacherMark),
          ]),
          if (learnerMissing)
            Row(key: const ValueKey('learner-missing'), children: [
              const Icon(Icons.person_off_outlined, size: 16, color: RattilColors.warn),
              const SizedBox(width: 6),
              Expanded(child: Text('${item.studentName} hasn\'t joined', style: text.bodySmall, maxLines: 2)),
              TextButton.icon(
                onPressed: () => _message(context, ref, draft: waitingForLearnerMessage(item.studentName)),
                icon: const Icon(Icons.chat_bubble_outline, size: 18),
                label: const Text('Message family'),
              ),
            ]),
          if (waiting)
            // B-131: from the start time, remind a QC who has not started.
            Row(children: [
              const Icon(Icons.hourglass_top, size: 16, color: RattilColors.warn),
              const SizedBox(width: 6),
              Expanded(
                child: Text('${qcName[0].toUpperCase()}${qcName.substring(1)} has not started the class yet.',
                    style: text.bodySmall, maxLines: 2),
              ),
              TextButton.icon(
                onPressed: () => remindQcToStart(context, ref, item, qcName),
                icon: const Icon(Icons.notifications_active_outlined, size: 18),
                label: const Text('Remind QC'),
              ),
            ])
          else
            const SizedBox(height: 6),
          Row(children: [
            if (offerAccept)
              Expanded(child: FilledButton.icon(onPressed: () => _accept(context, ref), icon: const Icon(Icons.check), label: const Text('Accept')))
            else if (!ended)
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => join(context, ref, accepted: accepted != null),
                  icon: const Icon(Icons.video_call),
                  label: const Text('Join class', maxLines: 1),
                ),
              ),
            // B-136: Remarks from the class start, not before.
            if (!ended && remarksOpen) const SizedBox(width: 8),
            if (remarksOpen)
              Expanded(
                // B-128: "Edit remarks" without the icon, so it is never cut.
                child: remarks
                    ? OutlinedButton(onPressed: () => LessonLogScreen.open(context, item), child: const Text('Edit remarks', maxLines: 1))
                    : OutlinedButton.icon(
                        onPressed: () => LessonLogScreen.open(context, item),
                        icon: const Icon(Icons.edit_note),
                        label: const Text('Remarks', maxLines: 1),
                      ),
              ),
            const SizedBox(width: 6),
          ]),
        ]),
      ),
    );
  }
}

/// B-140: the message ready to send when the learner has not joined.
String waitingForLearnerMessage(String name) => 'Assalamu alaikum, we are waiting for $name in class.';

/// True when the Teacher still owes remarks for a class that ran (B-122
/// "Still to do"): none written, and the learner was not marked absent.
bool teacherRemarksMissing(ClassReport? r) =>
    r != null && (r.lesson ?? '').isEmpty && r.studentMark != 'absent' && r.studentMark != 'excused';

class _Step extends StatelessWidget {
  const _Step(this.label, this.value);
  final String label;
  final String? value;

  @override
  Widget build(BuildContext context) {
    final done = value != null;
    // B-103: steps not done yet in ink2 at 13 px, readable on glass.
    final color = done ? RattilColors.good : RattilColors.ink2;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(done ? Icons.check_circle : Icons.radio_button_unchecked, size: 14, color: color),
      const SizedBox(width: 3),
      // Flexible: a long step ("Learner joined 12:58 AM") wraps instead of
      // overflowing a narrow card.
      Flexible(child: Text(done && value!.isNotEmpty ? '$label $value' : label, style: TextStyle(fontSize: 13, color: color))),
    ]);
  }
}

/// "9:05 PM Toronto for the family" (B-124), or null.
String? staffFamilyLine(ClassItem item) => familyLine(item.startsAt, item.homeZone);
