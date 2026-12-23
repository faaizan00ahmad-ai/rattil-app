import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/clock.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../data/scholars_repository.dart';
import '../../data/video_repository.dart';
import '../../shared/async_view.dart';
import '../../shared/meet_start.dart';
import '../../shared/role_shell.dart';
import '../../shared/text_dialog.dart';
import 'answer_composer_screen.dart';
import 'scholars_screen.dart';

/// The scholar's home: questions to answer, booked calls, and their weekly
/// times and profile.
class ScholarHomeScreen extends StatelessWidget {
  const ScholarHomeScreen({super.key});

  @override
  Widget build(BuildContext context) => const RoleShell(
        title: 'Rattil Scholar',
        tabs: [
          ShellTab(modules: ['scholar_questions'], label: 'Questions', icon: Icons.question_answer_outlined, body: ScholarQuestionsTab()),
          ShellTab(modules: ['scholar_calls'], label: 'Calls', icon: Icons.video_call_outlined, body: ScholarCallsTab()),
          ShellTab(label: 'Profile', icon: Icons.person_outline, body: ScholarProfileTab()),
        ],
      );
}

// =================================================================== questions

class ScholarQuestionsTab extends ConsumerWidget {
  const ScholarQuestionsTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(sessionProvider)?.id;
    final myGender = ref.watch(scholarsListProvider).value?.where((s) => s.id == me).firstOrNull?.gender;
    return AsyncView(
      value: ref.watch(scholarQuestionsProvider),
      onRetry: () => ref.invalidate(scholarQuestionsProvider),
      builder: (all) {
        final now = clock.now().toUtc();
        final mine = all.where((q) => q.scholarId == me && !q.answered).toList()..sort((a, b) => a.dueAt.compareTo(b.dueAt));
        final open = all.where((q) => q.status == 'open').toList()..sort((a, b) => a.dueAt.compareTo(b.dueAt));
        final done = all.where((q) => q.scholarId == me && q.answered).toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt));
        Widget head(String t) => Padding(
              padding: const EdgeInsets.fromLTRB(4, 16, 4, 4),
              child: Text(t, style: Theme.of(context).textTheme.titleMedium),
            );
        return ListView(padding: const EdgeInsets.all(12), children: [
          head('Waiting for your answer (${mine.length})'),
          if (mine.isEmpty) const Padding(padding: EdgeInsets.all(8), child: Text('Nothing waiting. JazakAllahu khayran.')),
          for (final q in mine) _ScholarQuestionCard(question: q, now: now, action: 'Answer'),
          head('Open questions (${open.length})'),
          if (open.isEmpty) const Padding(padding: EdgeInsets.all(8), child: Text('No open questions.')),
          // B-236: a female-only question is not offered to a male scholar.
          for (final q in open)
            q.preferFemale && myGender != 'female'
                ? _ScholarQuestionCard(question: q, now: now, note: 'Waiting for a female scholar')
                : _ScholarQuestionCard(question: q, now: now, action: 'Take this question'),
          if (done.isNotEmpty) ...[
            head('Answered'),
            for (final q in done.take(20)) _ScholarQuestionCard(question: q, now: now),
          ],
        ]);
      },
    );
  }
}

class _ScholarQuestionCard extends ConsumerWidget {
  const _ScholarQuestionCard({required this.question, required this.now, this.action, this.note});
  final ScholarQuestion question;
  final DateTime now;
  final String? action;

  /// Shown instead of an action (a question this scholar cannot take).
  final String? note;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final q = question;
    final text = Theme.of(context).textTheme;
    final overdue = q.overdue(now);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${q.isFollowUp ? 'Follow-up · ' : ''}${q.topicLabel} · ${q.askerName ?? 'Name kept private'}', style: text.labelLarge),
          if (q.preferFemale) Text('Asked for a female scholar', style: text.bodySmall),
          const SizedBox(height: 4),
          Text(q.body),
          if (q.answered) ...[
            const Divider(),
            Text(q.answer ?? ''),
            if (q.references.isNotEmpty) Text('References: ${q.references}', style: text.bodySmall),
          ] else
            Text(
              overdue ? 'Overdue: answer due ${callWhen(q.dueAt)}' : 'Answer by ${callWhen(q.dueAt)}',
              style: text.bodySmall?.copyWith(color: overdue ? Theme.of(context).colorScheme.error : null),
            ),
          if (action != null)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(onPressed: () => _act(context, ref), child: Text(action!)),
            )
          else if (note != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(children: [
                const Icon(Icons.hourglass_empty, size: 16, color: RattilColors.ink2),
                const SizedBox(width: 6),
                Expanded(child: Text(note!, style: text.bodySmall?.copyWith(color: RattilColors.ink2))),
              ]),
            ),
        ]),
      ),
    );
  }

  Future<void> _act(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final repo = ref.read(scholarsRepositoryProvider);
    try {
      if (question.status == 'open') {
        await repo.claim(question.id);
        refreshScholars(ref);
        showMessage(messenger, 'The question is yours to answer.');
        return;
      }
      // B-233: the full-screen answer editor, with a draft that saves itself.
      messenger.hideCurrentSnackBar();
      await AnswerComposerScreen.open(context, question);
    } catch (e) {
      showMessage(messenger, scholarError(e));
    }
  }
}

// =================================================================== calls

class ScholarCallsTab extends ConsumerWidget {
  const ScholarCallsTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final video = ref.watch(videoOptionsProvider).value ?? const VideoOptions();
    return AsyncView(
      value: ref.watch(scholarCallsProvider),
      onRetry: () => ref.invalidate(scholarCallsProvider),
      builder: (all) {
        final now = clock.now().toUtc();
        final calls = all.where((c) => c.iAmScholar && !c.cancelled && !c.over(now)).toList()
          ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
        return ListView(padding: const EdgeInsets.all(12), children: [
          Text('Times are in your time zone (${myZone()}). Calls are not recorded.', style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 8),
          if (calls.isEmpty) const Padding(padding: EdgeInsets.all(8), child: Text('No calls booked yet.')),
          for (final c in calls)
            CallCard(call: c, scholarActions: [
              // Each call's own ways: the caller's and scholar's video
              // settings narrow the switches (QA-R2-07).
              // B-235: no link yet is the main action, as a black pill.
              if ((c.meetOn ?? video.meetEnabled) && !c.inApp && !c.started)
                FilledButton(onPressed: () => addCallMeetLink(context, ref, c), child: const Text('Add link'))
              else if (c.meetOn ?? video.meetEnabled)
                TextButton(onPressed: () => addCallMeetLink(context, ref, c), child: const Text('Change Meet link')),
              if ((c.inAppOn ?? video.inAppEnabled) && !(c.inApp && c.started))
                TextButton(onPressed: () => _startInApp(context, ref, c), child: const Text('Start in the app')),
            ]),
        ]);
      },
    );
  }

  Future<void> _startInApp(BuildContext context, WidgetRef ref, ScholarCall c) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(scholarsRepositoryProvider).startInApp(c.id);
      refreshScholars(ref);
      if (context.mounted) ScholarCallRoomScreen.open(context, c);
    } catch (e) {
      showMessage(messenger, scholarError(e));
    }
  }
}

/// Lets the scholar make a Meet link and paste it in, with the same checks
/// as a class link.
Future<void> addCallMeetLink(BuildContext context, WidgetRef ref, ScholarCall call) async {
  final messenger = ScaffoldMessenger.of(context);
  final link = await showDialog<String>(context: context, builder: (_) => const _MeetLinkDialog());
  if (link == null) return;
  try {
    await ref.read(scholarsRepositoryProvider).setCallLink(call.id, link);
    refreshScholars(ref);
    showMessage(messenger, 'Meet link saved. The caller can join from 10 minutes before.');
  } catch (e) {
    showMessage(messenger, scholarError(e));
  }
}

class _MeetLinkDialog extends StatefulWidget {
  const _MeetLinkDialog();

  @override
  State<_MeetLinkDialog> createState() => _MeetLinkDialogState();
}

class _MeetLinkDialogState extends State<_MeetLinkDialog> {
  final _controller = TextEditingController();

  @override
  void initState() {
    super.initState();
    // A Meet link already copied is filled in.
    Clipboard.getData(Clipboard.kTextPlain).then((d) {
      final found = findMeetLink(d?.text);
      if (mounted && found != null && _controller.text.isEmpty) _controller.text = found;
    }, onError: (_) {});
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Google Meet link'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Make a meeting in Google Meet, copy its link, then paste it here.'),
            TextButton.icon(
              onPressed: () => openMeetInBrowser(),
              icon: const Icon(Icons.open_in_new),
              label: const Text('Open Google Meet'),
            ),
            TextField(
              key: const ValueKey('call-meet-link'),
              controller: _controller,
              decoration: const InputDecoration(labelText: 'Meet link', hintText: 'https://meet.google.com/abc-defg-hij'),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
            // A whole Meet invite can be pasted: the link is picked out of it.
            onPressed: () => Navigator.pop(context, findMeetLink(_controller.text) ?? _controller.text.trim()),
            child: const Text('Save link'),
          ),
        ],
      );
}

// =================================================================== profile

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

class ScholarProfileTab extends ConsumerWidget {
  const ScholarProfileTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(sessionProvider);
    final profile = ref.watch(scholarsListProvider).value?.where((s) => s.id == me?.id).firstOrNull;
    return AsyncView(
      value: ref.watch(myAvailabilityProvider),
      onRetry: () => ref.invalidate(myAvailabilityProvider),
      builder: (windows) => ListView(padding: const EdgeInsets.all(12), children: [
        ListTile(
          leading: const CircleAvatar(child: Icon(Icons.person)),
          title: Text(me?.name ?? 'Scholar'),
          subtitle: Text(profile == null
              ? 'Scholar'
              : '${profile.slotMinutes}-minute calls · ${profile.timezone}${profile.isLead ? ' · Lead scholar' : ''}'),
        ),
        if (profile != null) ...[
          // B-234: About me and the call length are saved separately.
          ListTile(
            leading: const Icon(Icons.edit_outlined),
            title: const Text('About me'),
            subtitle: Text(profile.bio.isEmpty ? 'Add a short introduction for callers' : profile.bio, maxLines: 3, overflow: TextOverflow.ellipsis),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _editAbout(context, ref, profile),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text('Call length', style: Theme.of(context).textTheme.titleMedium),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SegmentedButton<int>(
              key: const ValueKey('call-length'),
              segments: const [
                ButtonSegment(value: 15, label: Text('15 min')),
                ButtonSegment(value: 30, label: Text('30 min')),
              ],
              selected: {profile.slotMinutes},
              showSelectedIcon: false,
              onSelectionChanged: (v) => _saveProfile(context, ref, profile, slotMinutes: v.first, done: 'Calls are now ${v.first} minutes.'),
            ),
          ),
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Text('Weekly times for calls', style: Theme.of(context).textTheme.titleMedium),
        ),
        if (windows.isEmpty) const Padding(padding: EdgeInsets.symmetric(horizontal: 16), child: Text('No times yet: nobody can book you.')),
        for (final w in windows)
          ListTile(
            dense: true,
            title: Text('${_weekdays[w.weekday - 1]}  ${AvailabilityWindow.hm(w.startMinute)} to ${AvailabilityWindow.hm(w.endMinute)}'),
            trailing: IconButton(
              tooltip: 'Remove',
              icon: const Icon(Icons.close),
              onPressed: () => _save(context, ref, [...windows]..remove(w)),
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => _addWindow(context, ref, windows),
            icon: const Icon(Icons.add),
            label: const Text('Add a time'),
          ),
        ),
      ]),
    );
  }

  Future<void> _save(BuildContext context, WidgetRef ref, List<AvailabilityWindow> windows) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(scholarsRepositoryProvider).setAvailability(windows);
      refreshScholars(ref);
    } catch (e) {
      showMessage(messenger, scholarError(e));
    }
  }

  Future<void> _addWindow(BuildContext context, WidgetRef ref, List<AvailabilityWindow> windows) async {
    var day = 1;
    var start = const TimeOfDay(hour: 9, minute: 0);
    var end = const TimeOfDay(hour: 12, minute: 0);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => AlertDialog(
          title: const Text('Add a time'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            DropdownButtonFormField<int>(
              initialValue: day,
              decoration: const InputDecoration(labelText: 'Day'),
              items: [for (var i = 1; i <= 7; i++) DropdownMenuItem(value: i, child: Text(_weekdays[i - 1]))],
              onChanged: (v) => set(() => day = v!),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('From'),
              trailing: Text(start.format(c)),
              onTap: () async {
                final t = await showTimePicker(context: c, initialTime: start);
                if (t != null) set(() => start = t);
              },
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('To'),
              trailing: Text(end.format(c)),
              onTap: () async {
                final t = await showTimePicker(context: c, initialTime: end);
                if (t != null) set(() => end = t);
              },
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Add')),
          ],
        ),
      ),
    );
    if (ok != true || !context.mounted) return;
    final s = start.hour * 60 + start.minute;
    final e = end.hour * 60 + end.minute;
    if (e <= s) {
      showMessage(ScaffoldMessenger.of(context), 'The end must be after the start.');
      return;
    }
    await _save(context, ref, [...windows, AvailabilityWindow(day, s, e)]);
  }

  Future<void> _editAbout(BuildContext context, WidgetRef ref, Scholar profile) async {
    final r = await showTextDialog<bool>(context,
        title: 'About me',
        message: 'A short introduction callers see (up to 600 characters).',
        label: 'About me',
        initial: profile.bio,
        actions: const [('Save', true)]);
    if (r == null || !context.mounted) return;
    final bio = r.$2.trim();
    if (bio.length > 600) {
      showMessage(ScaffoldMessenger.of(context), 'Keep About me under 600 characters.');
      return;
    }
    await _saveProfile(context, ref, profile, bio: bio, done: 'About me saved.');
  }

  /// Saves one part of the profile and keeps the rest as it is.
  Future<void> _saveProfile(BuildContext context, WidgetRef ref, Scholar profile,
      {String? bio, int? slotMinutes, required String done}) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(scholarsRepositoryProvider).saveMyProfile(
            bio: bio ?? profile.bio,
            languages: profile.languages,
            specialities: profile.specialities,
            slotMinutes: slotMinutes ?? profile.slotMinutes,
            timezone: profile.timezone,
          );
      refreshScholars(ref);
      showMessage(messenger, done);
    } catch (e) {
      showMessage(messenger, scholarError(e));
    }
  }
}
