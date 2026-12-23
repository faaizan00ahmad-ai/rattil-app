import 'package:rattil/core/clock.dart';
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/domain.dart';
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

String _hm(DateTime t) => DateFormat.jm().format(t.toLocal());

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

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!mounted) return;
      setState(() {});
      // See the QC start the class (Join now) without a pull.
      ref.invalidate(classLinkProvider);
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    ref.invalidate(acceptedAtProvider);
    ref.invalidate(checkInsProvider);
    ref.invalidate(classLinkProvider);
    ref.invalidate(reportProvider);
    final _ = await ref.refresh(todayClassesProvider.future);
  }

  Future<void> _acceptAll(List<ClassItem> items) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      for (final c in items) {
        await ref.read(checkInRepositoryProvider).accept(c.id);
        ref.invalidate(acceptedAtProvider(c.id));
      }
      showMessage(messenger, 'Accepted ${items.length} ${items.length == 1 ? 'class' : 'classes'}.');
    } catch (e) {
      showMessage(messenger, e is PostgrestException ? e.message : e is StateError ? e.message : friendlyError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final classes = ref.watch(todayClassesProvider);
    final text = Theme.of(context).textTheme;
    return RefreshIndicator(
      onRefresh: _refresh,
      child: classes.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ListView(children: [Padding(padding: const EdgeInsets.all(24), child: Text('Could not load classes. ${friendlyError(e)}'))]),
        data: (items) {
          final open = items.where((c) => c.status != 'cancelled').toList();
          final now = clock.now().toUtc();
          final toAccept = [
            for (final c in open)
              if (ref.watch(acceptedAtProvider(c.id)).value == null && c.endsAt.isAfter(now)) c,
          ];
          final remarksDone = open.where((c) => (ref.watch(reportProvider(c.id)).value?.lesson ?? '').isNotEmpty).length;
          return ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 24), children: [
            Text(DateFormat('EEEE d MMMM').format(clock.now()), style: text.titleLarge),
            const SizedBox(height: 4),
            Text('Accept your classes, join when the QC starts them, teach, then write your remarks. '
                'Times are in your time zone (${clock.now().timeZoneName}).',
                style: text.bodySmall),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: _Stat(Icons.event, '${open.length}', 'Classes')),
              Expanded(child: _Stat(Icons.task_alt, '${open.length - toAccept.length}', 'Accepted')),
              Expanded(child: _Stat(Icons.edit_note, '$remarksDone', 'Remarks done')),
            ]),
            if (toAccept.isNotEmpty && ref.watch(moduleAccessProvider).on('teacher_accept'))
              Card(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
                  child: Row(children: [
                    const Icon(Icons.pending_actions, color: RattilColors.warn),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${toAccept.length} ${toAccept.length == 1 ? 'class' : 'classes'} to accept', style: text.titleSmall),
                        Text('Your QC sees what you accept.', style: text.bodySmall),
                      ]),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(onPressed: () => _acceptAll(toAccept), child: const Text('Accept all')),
                  ]),
                ),
              ),
            if (open.isEmpty)
              const Padding(padding: EdgeInsets.all(24), child: Text('No classes today.', textAlign: TextAlign.center)),
            for (final c in open) TeacherClassCard(item: c, now: now),
          ]);
        },
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.icon, this.value, this.label);
  final IconData icon;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Column(children: [
            Icon(icon, size: 20, color: Theme.of(context).colorScheme.primary),
            Text(value, style: Theme.of(context).textTheme.titleLarge),
            FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1, style: Theme.of(context).textTheme.bodySmall)),
          ]),
        ),
      );
}

/// One class with its three steps: Accept, Join, Remarks.
class TeacherClassCard extends ConsumerWidget {
  const TeacherClassCard({super.key, required this.item, required this.now});
  final ClassItem item;
  final DateTime now;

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

  Future<void> _message(BuildContext context, WidgetRef ref) async {
    final navigator = Navigator.of(context);
    final threadId = await ref.read(chatRepositoryProvider).openChat(item.studentId);
    await navigator.push(MaterialPageRoute<void>(builder: (_) => ChatScreen(threadId: threadId, title: item.studentName)));
    ref.invalidate(chatInboxProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final access = ref.watch(moduleAccessProvider);
    final accepted = ref.watch(acceptedAtProvider(item.id)).value;
    final started = ref.watch(classLinkProvider(item.id)).value?.started ?? false;
    final (joined, learnerJoined) = joinTimes(ref.watch(checkInsProvider(item.id)).value ?? const []);
    final report = ref.watch(reportProvider(item.id)).value;
    final remarks = (report?.lesson ?? '').isNotEmpty;
    final ended = !item.endsAt.isAfter(now);
    final live = !now.isBefore(item.startsAt.subtract(const Duration(minutes: 10))) && !ended;
    final assessment = item.status == 'assessment';

    final String state;
    if (ended) {
      state = remarks ? 'Done' : 'Write remarks';
    } else if (accepted == null) {
      state = 'Accept';
    } else if (started) {
      state = joined == null ? 'Join now' : 'In class';
    } else {
      state = live ? 'Waiting for the QC' : 'Accepted';
    }
    final stateColor = switch (state) {
      'Done' || 'In class' => RattilColors.good,
      'Join now' => RattilColors.ink,
      // Things to do, not errors: red stays for real problems.
      'Write remarks' || 'Accept' || 'Waiting for the QC' => RattilColors.warn,
      _ => scheme.outline,
    };

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 8, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            // Shrinks rather than overflows when the times are long.
            Flexible(
              flex: 3,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text('${_hm(item.startsAt)} – ${_hm(item.endsAt)}', style: text.titleSmall),
              ),
            ),
            const SizedBox(width: 8),
            // The chip takes the room left (no Spacer sharing it), so it
            // only shortens on the narrowest phones.
            Expanded(
              flex: 4,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(color: stateColor.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
                  child: Text(state,
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: stateColor, fontWeight: FontWeight.w600, fontSize: 12)),
                ),
              ),
            ),
            if (access.on('teacher_messages'))
              IconButton(
                tooltip: 'Message ${item.studentName} and family',
                visualDensity: VisualDensity.compact,
                onPressed: () => _message(context, ref),
                icon: const Icon(Icons.chat_bubble_outline),
              ),
          ]),
          Text(item.studentName, style: text.titleMedium),
          Text('${courseLabel(item.course)}${assessment ? ' · Placement assessment with the QC' : ''}', style: text.bodySmall),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 4, children: [
            _Step('Accepted', accepted == null ? null : _hm(accepted)),
            _Step('You joined', joined == null ? null : _hm(joined)),
            _Step('Learner joined', learnerJoined == null ? null : _hm(learnerJoined)),
            _Step('Remarks written', remarks ? '' : null),
            if (report?.teacherMark != null) _Step('QC marked you', report!.teacherMark),
          ]),
          const SizedBox(height: 6),
          Row(children: [
            if (accepted == null && !ended && access.on('teacher_accept'))
              Expanded(child: FilledButton.icon(onPressed: () => _accept(context, ref), icon: const Icon(Icons.check), label: const Text('Accept')))
            else if (!ended)
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => joinClass(context, item),
                  icon: const Icon(Icons.video_call),
                  label: const Text('Join class'),
                ),
              ),
            if (!ended && access.on('teacher_remarks')) const SizedBox(width: 8),
            if (access.on('teacher_remarks'))
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => LessonLogScreen.open(context, item),
                  icon: const Icon(Icons.edit_note),
                  label: Text(remarks ? 'Edit remarks' : 'Remarks', maxLines: 1),
                ),
              ),
            const SizedBox(width: 6),
          ]),
        ]),
      ),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step(this.label, this.value);
  final String label;
  final String? value;

  @override
  Widget build(BuildContext context) {
    final done = value != null;
    final color = done ? RattilColors.good : Theme.of(context).colorScheme.outline;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(done ? Icons.check_circle : Icons.radio_button_unchecked, size: 14, color: color),
      const SizedBox(width: 3),
      // Flexible: a long step ("Learner joined 12:58 AM") wraps instead of
      // overflowing a narrow card.
      Flexible(child: Text(done && value!.isNotEmpty ? '$label $value' : label, style: TextStyle(fontSize: 12, color: color))),
    ]);
  }
}
