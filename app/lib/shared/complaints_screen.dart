import 'package:rattil/core/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/live_data.dart';
import '../core/roles.dart';
import '../core/session.dart';
import '../data/complaints_repository.dart';
import 'text_dialog.dart';
import 'async_view.dart';
import '../data/admin_repository.dart' show dashboardProvider;
import '../data/oversight_repository.dart' show MonitorClass, oversightRepositoryProvider;
import '../core/formats.dart';

/// Complaints, handled in three levels:
///   1. the team's QC acknowledges, replies and resolves;
///   2. a Coordinator takes what the QC escalates (or what is about the QC);
///   3. the Admin takes the rest.
/// Each level has a deadline (48 hours by default, shorter for high and
/// urgent). Past it, the complaint moves up a level by itself. Families see
/// the replies and can reopen an answer they are not happy with, which
/// sends it a level higher.

String dueText(Complaint c, {DateTime? now}) {
  if (c.isClosed || c.dueAt == null) return '';
  final d = c.dueAt!.difference(now ?? clock.now());
  String span(Duration x) => x.inHours >= 24 ? '${x.inDays}d ${x.inHours % 24}h' : x.inHours >= 1 ? '${x.inHours}h' : '${x.inMinutes}m';
  return d.isNegative ? 'Overdue ${span(-d)}' : 'Due in ${span(d)}';
}

/// B-101: urgent is bad, high is warn, the rest neutral.
PillTone priorityTone(String p) => switch (p) {
      'urgent' => PillTone.bad,
      'high' => PillTone.warn,
      _ => PillTone.neutral,
    };

/// B-101: the one due rule (neutral over 24 hours, warn under, bad overdue).
PillTone complaintDueTone(Complaint c, {DateTime? now}) =>
    c.dueAt == null ? PillTone.neutral : dueTone(c.dueAt!, now ?? clock.now());

class _Pill extends StatelessWidget {
  const _Pill(this.text, [this.tone = PillTone.neutral]);
  final String text;
  final PillTone tone;

  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.only(right: 6, top: 4), child: StatusPill(text, tone: tone));
}

enum _Box { mine, escalated, closed }

/// B-179: the inbox tabs by role. Coordinator "For me (3) · With others ·
/// Closed"; Admin "Escalated (1) · All open · Closed" (B-306); the QC keeps
/// "To handle · Escalated · Closed".
(String, String, String) complaintBoxLabels(AppRole role, int mine) => switch (role) {
      AppRole.coordinator => ('For me ($mine)', 'With others', 'Closed'),
      AppRole.admin => ('Escalated ($mine)', 'All open', 'Closed'),
      _ => ('To handle', 'Escalated', 'Closed'),
    };

/// One timeline row: an event, and for an escalation the staff note that
/// went with it (B-179: one row, the note under it).
typedef TimelineRow = ({ComplaintEvent event, String? staffNote});

List<TimelineRow> timelineRows(List<ComplaintEvent> events) {
  final rows = <TimelineRow>[];
  for (final e in events) {
    final last = rows.isEmpty ? null : rows.last;
    final isEscalation = e.action == 'escalated' || e.action == 'auto_escalated';
    if (isEscalation && last != null && last.event.action == e.action && last.staffNote == null &&
        e.at.difference(last.event.at).abs() < const Duration(minutes: 2) && last.event.isPublic != e.isPublic) {
      // Keep the public row; put the staff note under it.
      final public = e.isPublic ? e : last.event;
      final staff = e.isPublic ? last.event : e;
      rows[rows.length - 1] = (event: public, staffNote: staff.note);
    } else {
      rows.add((event: e, staffNote: null));
    }
  }
  return rows;
}

/// B-306 (design #384): a complaint's status in words. Families see plain
/// words, not the office's ("Escalated").
String complaintStatusText(String status, {bool forFamily = false}) =>
    forFamily && status == 'escalated' ? 'With a senior team member' : complaintStatuses[status] ?? status;

/// A timeline row's words; for families an escalation is "With a senior team
/// member" too.
String complaintActionText(String action, {bool forFamily = false}) =>
    forFamily && (action == 'escalated' || action == 'auto_escalated')
        ? 'With a senior team member'
        : complaintActionLabels[action] ?? action;

/// B-306: the Escalate button's words. The Coordinator's next level is the
/// Admin, so it says so.
String complaintEscalateLabel(AppRole role, Complaint c) =>
    role == AppRole.coordinator && c.level == 2 ? 'Escalate to Admin' : 'Escalate';

/// B-180: the one next step: Acknowledge, then Reply, then Resolve.
String complaintNextStep(Complaint c, List<ComplaintEvent> events) {
  if (c.acknowledgedAt == null) return 'acknowledge';
  if (!events.any((e) => e.action == 'replied')) return 'reply';
  return 'resolve';
}

/// B-180: a lateness complaint's week, Monday to Sunday of when it was raised.
(DateTime, DateTime) complaintWeek(DateTime raised) {
  final d = raised.toLocal();
  final monday = DateTime(d.year, d.month, d.day - (d.weekday - 1));
  return (monday, monday.add(const Duration(days: 7)));
}

/// The learner's classes that week, for a complaint about time or lateness.
final complaintWeekClassesProvider = FutureProvider.family<List<MonitorClass>, (String, DateTime)>((ref, key) async {
  final (studentId, raised) = key;
  final (from, to) = complaintWeek(raised);
  final list = await ref.watch(oversightRepositoryProvider).classes(from, to);
  return [for (final c in list) if (c.studentId == studentId) c];
});

/// The staff inbox (QC, Coordinator, Admin).
class ComplaintsScreen extends ConsumerStatefulWidget {
  const ComplaintsScreen({super.key});

  @override
  ConsumerState<ComplaintsScreen> createState() => _ComplaintsScreenState();
}

class _ComplaintsScreenState extends ConsumerState<ComplaintsScreen> {
  var _box = _Box.mine;

  @override
  Widget build(BuildContext context) {
    final role = ref.watch(sessionProvider)?.role ?? AppRole.qc;
    final all = ref.watch(complaintsProvider);
    // B-156: new complaints show without a pull.
    ref.listen(liveTickProvider('requests'), (_, _) => ref.invalidate(complaintsProvider));
    final items = all.value ?? const <Complaint>[];
    final mine = items.where((c) => c.canAct(role)).length;
    final labels = complaintBoxLabels(role, mine);
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
        child: SegmentedButton<_Box>(
          showSelectedIcon: false,
          segments: [
            ButtonSegment(value: _Box.mine, label: Text(labels.$1, maxLines: 1, overflow: TextOverflow.ellipsis)),
            ButtonSegment(value: _Box.escalated, label: Text(labels.$2, maxLines: 1, overflow: TextOverflow.ellipsis)),
            ButtonSegment(value: _Box.closed, label: Text(labels.$3)),
          ],
          selected: {_box},
          onSelectionChanged: (s) => setState(() => _box = s.first),
        ),
      ),
      Expanded(
        child: RefreshIndicator(
          onRefresh: () => ref.refresh(complaintsProvider.future),
          child: all.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => LoadError(what: 'complaints', error: e, onRetry: () => ref.invalidate(complaintsProvider)),
            data: (items) {
              final shown = items.where((c) => switch (_box) {
                    _Box.mine => c.canAct(role),
                    // B-179: the Admin's middle tab is every open complaint.
                    _Box.escalated => !c.isClosed && (role == AppRole.admin || !c.canAct(role)),
                    _Box.closed => c.isClosed,
                  }).toList()
                ..sort((a, b) {
                  int rank(Complaint c) => const ['urgent', 'high', 'normal', 'low'].indexOf(c.priority);
                  final r = rank(a).compareTo(rank(b));
                  return r != 0 ? r : (a.dueAt ?? a.createdAt).compareTo(b.dueAt ?? b.createdAt);
                });
              if (shown.isEmpty) {
                return ListView(children: [
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(switch (_box) {
                      _Box.mine => 'Nothing to handle. All clear.',
                      _Box.escalated => role == AppRole.admin ? 'No open complaints.' : 'Nothing with others.',
                      _Box.closed => 'No closed complaints yet.',
                    }),
                  ),
                ]);
              }
              return ListView(padding: const EdgeInsets.all(12), children: [for (final c in shown) ComplaintCard(complaint: c)]);
            },
          ),
        ),
      ),
    ]);
  }
}

class ComplaintCard extends StatelessWidget {
  const ComplaintCard({super.key, required this.complaint, this.forFamily = false});
  final Complaint complaint;
  final bool forFamily;

  @override
  Widget build(BuildContext context) {
    final c = complaint;
    final due = dueText(c);
    return Card(
      child: InkWell(
        onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => ComplaintDetailScreen(complaintId: c.id, forFamily: forFamily))),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: Text('${c.studentName ?? 'Family'} · ${complaintCategories[c.category]}',
                    style: Theme.of(context).textTheme.titleSmall),
              ),
              Text(shortDayFormat.format(c.createdAt.toLocal()), style: Theme.of(context).textTheme.bodySmall),
            ]),
            const SizedBox(height: 4),
            Text(c.details ?? '', maxLines: 2, overflow: TextOverflow.ellipsis),
            Wrap(children: [
              _Pill(complaintStatusText(c.status, forFamily: forFamily), c.isClosed ? PillTone.good : PillTone.neutral),
              if (!forFamily) _Pill(complaintPriorities[c.priority]!, priorityTone(c.priority)),
              if (!forFamily && !c.isClosed) _Pill('With ${complaintLevels[c.level]}'),
              if (!forFamily && due.isNotEmpty) _Pill(due, complaintDueTone(c)),
              if (c.reopenedCount > 0) _Pill('Reopened', PillTone.warn),
            ]),
          ]),
        ),
      ),
    );
  }
}

class ComplaintDetailScreen extends ConsumerWidget {
  const ComplaintDetailScreen({super.key, required this.complaintId, this.forFamily = false});
  final String complaintId;
  final bool forFamily;

  Future<void> _act(BuildContext context, WidgetRef ref, String action, {String? title, String? label, bool needsText = true, String? priority}) async {
    final messenger = ScaffoldMessenger.of(context);
    String? note;
    if (needsText) {
      final result = await showTextDialog<bool>(context, title: title ?? action, label: label, actions: const [('Save', true)]);
      note = result?.$2;
      if (note == null || note.isEmpty) return;
    }
    try {
      await ref.read(complaintsRepositoryProvider).act(complaintId, action, note: note, priority: priority);
      ref.invalidate(complaintsProvider);
      ref.invalidate(dashboardProvider); // the Admin's open complaints
      ref.invalidate(complaintEventsProvider(complaintId));
      showMessage(messenger, switch (action) {
        'acknowledge' => 'Acknowledged. The family is told.',
        'reply' => 'Reply sent to the family.',
        'note' => 'Note saved (staff only).',
        'escalate' => 'Escalated to the senior team.',
        'resolve' => 'Resolved. The family is told.',
        'reject' => 'Closed. The family is told.',
        _ => 'Saved.',
      });
    } on PostgrestException catch (e) {
      showMessage(messenger, userMessage(e));
    } on StateError catch (e) {
      showMessage(messenger, userMessage(e));
    } catch (e) {
      showMessage(messenger, 'Could not update. ${friendlyError(e)}');
    }
  }

  Future<void> _reopen(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final result = await showTextDialog<bool>(context,
        title: 'Not happy with the answer?', label: 'What is still wrong?', actions: const [('Reopen', true)]);
    final reason = result?.$2;
    if (reason == null || reason.isEmpty) return;
    try {
      await ref.read(complaintsRepositoryProvider).reopen(complaintId, reason);
      ref.invalidate(complaintsProvider);
      ref.invalidate(dashboardProvider); // the Admin's open complaints
      ref.invalidate(complaintEventsProvider(complaintId));
      showMessage(messenger, 'Reopened. Our senior team will reply.');
    } on PostgrestException catch (e) {
      showMessage(messenger, userMessage(e));
    } on StateError catch (e) {
      showMessage(messenger, userMessage(e));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final role = ref.watch(sessionProvider)?.role ?? AppRole.parent;
    final c = ref.watch(complaintsProvider).value?.where((x) => x.id == complaintId).firstOrNull;
    final events = ref.watch(complaintEventsProvider(complaintId));
    final text = Theme.of(context).textTheme;
    const when = Fmt(whenLabel);
    if (c == null) return Scaffold(appBar: AppBar(), body: const Center(child: CircularProgressIndicator()));
    final canAct = !forFamily && c.canAct(role);
    final canWrite = !forFamily && c.canWrite(role);
    return Scaffold(
      appBar: AppBar(title: Text('Complaint · ${c.studentName ?? 'Family'}')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 140), children: [
        ComplaintCard(complaint: c, forFamily: forFamily),
        // B-179: priority is a pill in the header; tap to change it.
        if (canAct)
          Align(
            alignment: Alignment.centerLeft,
            child: PopupMenuButton<String>(
              key: const Key('complaint-priority'),
              tooltip: 'Change priority',
              onSelected: (p) => _act(context, ref, 'priority', needsText: false, priority: p),
              itemBuilder: (_) => [for (final p in complaintPriorities.entries) PopupMenuItem(value: p.key, child: Text(p.value))],
              child: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: StatusPill('Priority: ${complaintPriorities[c.priority]}', tone: priorityTone(c.priority), icon: Icons.expand_more),
              ),
            ),
          ),
        if (!forFamily && c.category == 'timing' && c.studentId != null && (role == AppRole.coordinator || role == AppRole.admin))
          _WeekClasses(studentId: c.studentId!, raised: c.createdAt),
        if (!forFamily && !c.isClosed && !c.canAct(role))
          Card(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            child: ListTile(
              leading: const Icon(Icons.info_outline),
              title: Text('With the ${complaintLevels[c.level]} now'),
              subtitle: Text(c.canWrite(role)
                  ? 'You can still add a staff note or reply to the family.'
                  : 'The office handles it from here. You see what the family sees.'),
            ),
          ),
        const SizedBox(height: 10),
        Text('Timeline', style: text.titleMedium),
        const SizedBox(height: 6),
        ...events.when(
          loading: () => [const LinearProgressIndicator()],
          error: (e, _) => [Text('Could not load. ${friendlyError(e)}')],
          data: (list) => [
            for (final (:event, :staffNote) in timelineRows(list))
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(switch (event.action) {
                  'raised' => Icons.report_outlined,
                  'acknowledged' => Icons.visibility_outlined,
                  'replied' => Icons.reply,
                  'note' => Icons.sticky_note_2_outlined,
                  'escalated' || 'auto_escalated' => Icons.trending_up,
                  'resolved' => Icons.check_circle_outline,
                  'reopened' => Icons.replay,
                  'priority' => Icons.flag_outlined,
                  _ => Icons.circle_outlined,
                }),
                title: Text([complaintActionText(event.action, forFamily: forFamily), if (!event.isPublic) '(staff only)'].join(' ')),
                subtitle: Text([
                  if (event.note != null) event.note!,
                  if (staffNote != null && !forFamily) 'Staff note: $staffNote',
                  [if (event.by != null) event.by!, when.format(event.at.toLocal())].join(' · '),
                ].join('\n')),
              ),
          ],
        ),
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
          child: forFamily
              ? (c.isClosed
                  ? OutlinedButton.icon(onPressed: () => _reopen(context, ref), icon: const Icon(Icons.replay), label: const Text('Not resolved? Reopen'))
                  : const SizedBox.shrink())
              : !canWrite
                  ? const SizedBox.shrink()
                  : Builder(builder: (context) {
                      // B-306 (design #101, #253, #261): one black button for the
                      // next step, the other actions as text buttons under it.
                      final next = canAct ? complaintNextStep(c, events.value ?? const []) : 'reply';
                      void reply() => _act(context, ref, 'reply', title: 'Reply to the family', label: 'The family sees this');
                      void resolve() => _act(context, ref, 'resolve', title: 'Resolve', label: 'What was done (the family sees this)');
                      final (mainLabel, mainAction) = switch (next) {
                        'acknowledge' => ('Acknowledge', () => _act(context, ref, 'acknowledge', needsText: false)),
                        'resolve' => ('Resolve', resolve),
                        _ => ('Reply', reply),
                      };
                      return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        FilledButton(key: const Key('complaint-main-action'), onPressed: mainAction, child: Text(mainLabel)),
                        const SizedBox(height: 4),
                        Wrap(key: const Key('complaint-more-actions'), alignment: WrapAlignment.start, spacing: 4, children: [
                          if (next != 'reply') TextButton(onPressed: reply, child: const Text('Reply')),
                          TextButton(
                              onPressed: () => _act(context, ref, 'note', title: 'Staff note', label: 'Only staff see this'),
                              child: const Text('Note')),
                          if (canAct && c.level < 3)
                            TextButton(
                                onPressed: () => _act(context, ref, 'escalate',
                                    title: 'Escalate to the ${complaintLevels[c.level + 1]}', label: 'Why does it need escalating?'),
                                child: Text(complaintEscalateLabel(role, c))),
                          if (canAct && next != 'resolve') TextButton(onPressed: resolve, child: const Text('Resolve')),
                        ]),
                      ]);
                    }),
        ),
      ),
    );
  }
}

/// A family raises a complaint: what it is about, then what went wrong.
Future<void> raiseComplaint(BuildContext context, WidgetRef ref, String studentId, String name) async {
  final messenger = ScaffoldMessenger.of(context);
  final category = await showModalBottomSheet<String>(
    context: context,
    builder: (c) => SafeArea(
      child: ListView(shrinkWrap: true, padding: const EdgeInsets.all(16), children: [
        Text('What is the complaint about?', style: Theme.of(c).textTheme.titleMedium),
        const SizedBox(height: 6),
        for (final e in complaintCategories.entries) ListTile(title: Text(e.value), onTap: () => Navigator.pop(c, e.key)),
      ]),
    ),
  );
  if (category == null || !context.mounted) return;
  final result = await showTextDialog<bool>(context,
      title: 'Complaint about $name\'s classes', hint: 'What went wrong?', actions: const [('Send', true)]);
  final details = result?.$2;
  if (details == null || details.isEmpty) return;
  try {
    await ref.read(complaintsRepositoryProvider).raise(studentId, details, category);
    ref.invalidate(complaintsProvider);
    ref.invalidate(dashboardProvider);
    showMessage(messenger, category == 'qc'
        ? 'Complaint sent to a Coordinator. You will get a reply within 48 hours.'
        : 'Complaint sent. The QC will reply within 48 hours.');
  } on PostgrestException catch (e) {
    showMessage(messenger, userMessage(e));
  } catch (e) {
    showMessage(messenger, 'Could not send. ${friendlyError(e)}');
  }
}

/// The family's complaints and their status.
class MyComplaintsCard extends ConsumerWidget {
  const MyComplaintsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(complaintsProvider).value ?? const <Complaint>[];
    if (list.isEmpty) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 12, 4, 4),
        child: Text('Complaints', style: Theme.of(context).textTheme.titleMedium),
      ),
      for (final c in list.take(5)) ComplaintCard(complaint: c, forFamily: true),
    ]);
  }
}

/// B-180: the learner's classes the week of a lateness complaint, with
/// when each started and when the Teacher and learner joined.
class _WeekClasses extends ConsumerWidget {
  const _WeekClasses({required this.studentId, required this.raised});
  final String studentId;
  final DateTime raised;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(complaintWeekClassesProvider((studentId, raised))).value;
    if (list == null || list.isEmpty) return const SizedBox.shrink();
    final text = Theme.of(context).textTheme;
    String t(DateTime? x) => x == null ? '–' : localTime(x);
    return Card(
      key: const Key('complaint-week'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Classes that week', style: text.titleSmall),
          const SizedBox(height: 4),
          for (final c in list)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Text(
                '${dayDate(c.startsAt)} ${t(c.startsAt)} · started ${t(c.startedAt ?? c.meetUrlSetAt)} · '
                'Teacher joined ${t(c.teacherCheckinAt)} · learner joined ${t(c.studentCheckinAt)}',
                style: text.bodySmall,
              ),
            ),
        ]),
      ),
    );
  }
}
