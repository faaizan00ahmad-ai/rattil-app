import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/clock.dart';
import '../../core/roles.dart';
import '../../core/session.dart';
import '../../core/theme.dart';
import '../../data/account_repository.dart';
import '../../data/class_item.dart';
import '../../data/scholars_repository.dart';
import '../../data/video_repository.dart';
import '../../shared/async_view.dart';
import '../../shared/text_dialog.dart';
import '../class_room/class_room_screen.dart';
import '../class_room/live_room.dart';
import 'answer_composer_screen.dart';
import 'guest_scholars.dart';
import '../../data/safeguarding_repository.dart' show concernSentMessage;

/// Plain-English text for an error from the server or the demo.
String scholarError(Object e) => switch (e) {
      PostgrestException(:final message) => message,
      StateError(:final message) => message,
      FunctionException(:final details) => details is Map && details['error'] is String ? details['error'] as String : 'Please try again.',
      _ => 'Something went wrong. Please try again.',
    };

final _dayFmt = DateFormat('EEE d MMM');
final _timeFmt = DateFormat.jm();

/// "Mon 22 Dec, 10:00 AM" in the phone's own time zone.
String callWhen(DateTime t) => '${_dayFmt.format(t.toLocal())}, ${_timeFmt.format(t.toLocal())}';

/// The phone's time zone, for "times are in your time zone".
String myZone() => clock.now().timeZoneName;

// =================================================================== entry points

/// App bar button for readers, while the Admin has any part of Scholars on.
class ScholarsAction extends ConsumerWidget {
  const ScholarsAction({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(scholarsOpenProvider)) return const SizedBox.shrink();
    return IconButton(
      tooltip: 'Scholars',
      icon: const Icon(Icons.mosque_outlined),
      onPressed: () => ScholarsScreen.open(context),
    );
  }
}

/// Card for the parent's Account tab (and the reader's Learn tab).
class ScholarsCard extends ConsumerWidget {
  const ScholarsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(scholarsOpenProvider)) return const SizedBox.shrink();
    return Card(
      child: ListTile(
        leading: const Icon(Icons.mosque_outlined),
        title: const Text('Scholars'),
        subtitle: const Text('Ask a scholar, book a call, or read answers'),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => ScholarsScreen.open(context),
      ),
    );
  }
}

// =================================================================== the asker's screen

/// Ask a scholar, book a call and the Q&A library, as the Admin has them on.
class ScholarsScreen extends ConsumerWidget {
  const ScholarsScreen({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ScholarsScreen()));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // A guest gets the switches for everyone, without the library.
    final s = ref.watch(askerScholarSettingsProvider).value ?? const ScholarSettings();
    final tabs = [
      if (s.askEnabled) const (Tab(text: 'Questions'), MyQuestionsTab()),
      if (s.bookEnabled) const (Tab(text: 'Calls'), MyCallsTab()),
      if (s.libraryEnabled) const (Tab(text: 'Library'), LibraryTab()),
    ];
    if (tabs.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Scholars')),
        body: const Center(child: Text('Scholars are not open at the moment.')),
      );
    }
    return DefaultTabController(
      length: tabs.length,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Scholars'),
          bottom: TabBar(tabs: [for (final t in tabs) t.$1]),
        ),
        body: TabBarView(children: [for (final t in tabs) t.$2]),
      ),
    );
  }
}

/// The asker's questions and the Ask button.
class MyQuestionsTab extends ConsumerWidget {
  const MyQuestionsTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(sessionProvider) == null) {
      return const _GuestStart(
        button: 'Ask a question',
        icon: Icons.edit_outlined,
        line: 'Ask about the Quran, prayer, fasting, Zakat or family life. Write it first; you sign in only to send it.',
        call: false,
      );
    }
    return AsyncView(
        value: ref.watch(scholarQuestionsProvider),
        onRetry: () => ref.invalidate(scholarQuestionsProvider),
        builder: (all) {
          final mine = all.where((q) => q.askedByMe).toList();
          return ListView(padding: const EdgeInsets.all(12), children: [
            FilledButton.icon(
              onPressed: () => AskQuestionScreen.open(context),
              icon: const Icon(Icons.edit_outlined),
              label: const Text('Ask a question'),
            ),
            const SizedBox(height: 8),
            if (mine.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('Ask about the Quran, prayer, fasting, Zakat or family life. A scholar answers here.'),
              ),
            for (final q in mine) QuestionCard(question: q, all: all),
          ]);
        },
      );
  }
}

/// A guest's Questions or Calls tab: the button, one line, and a draft
/// that is waiting for a sign-in.
class _GuestStart extends StatelessWidget {
  const _GuestStart({required this.button, required this.icon, required this.line, required this.call});
  final String button;
  final IconData icon;
  final String line;
  final bool call;

  @override
  Widget build(BuildContext context) => FutureBuilder<ScholarDraft?>(
        future: ScholarDraft.load(),
        builder: (context, snap) {
          final draft = snap.data;
          final waiting = draft != null && draft.isCall == call;
          return ListView(padding: const EdgeInsets.all(12), children: [
            FilledButton.icon(
              onPressed: () => call ? BookCallScreen.open(context) : AskQuestionScreen.open(context),
              icon: Icon(icon),
              label: Text(button),
            ),
            Padding(padding: const EdgeInsets.all(16), child: Text(line)),
            if (waiting)
              Card(
                key: const ValueKey('guest-draft'),
                child: ListTile(
                  leading: const Icon(Icons.schedule_send_outlined),
                  title: Text(call ? 'Call at ${callWhen(draft.startsAt!)}' : 'Your question'),
                  subtitle: Text(call ? 'With ${draft.scholarName}. Sign in to book it.' : '${draft.body}\nSign in to send it.',
                      maxLines: 3, overflow: TextOverflow.ellipsis),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => signInToSend(context, draft),
                ),
              ),
          ]);
        },
      );
}

/// One question with its answer, the disclaimer and the asker's actions.
class QuestionCard extends ConsumerWidget {
  const QuestionCard({super.key, required this.question, required this.all});
  final ScholarQuestion question;
  final List<ScholarQuestion> all;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final q = question;
    final text = Theme.of(context).textTheme;
    final followUp = all.where((f) => f.parentId == q.id).firstOrNull;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(q.isFollowUp ? 'Follow-up · ${q.topicLabel}' : q.topicLabel, style: text.labelLarge),
          Text(q.answered ? 'Answered' : 'Waiting for a scholar',
              style: text.bodySmall?.copyWith(color: q.answered ? Theme.of(context).colorScheme.primary : null)),
          const SizedBox(height: 4),
          Text(q.body),
          if (q.answered) ...[
            const Divider(),
            AnswerView(scholarName: q.scholarName ?? 'Scholar', answer: q.answer ?? '', references: q.references),
          ],
          if (followUp != null) ...[
            const Divider(),
            Text('Your follow-up', style: text.labelLarge),
            Text(followUp.body),
            if (followUp.answered) ...[
              const SizedBox(height: 4),
              Text(followUp.answer ?? ''),
            ] else
              Text('Waiting for the answer', style: text.bodySmall),
          ],
          if (q.askedByMe && !q.isFollowUp)
            Wrap(spacing: 4, children: [
              if (q.canFollowUp)
                TextButton.icon(
                  onPressed: () => _followUp(context, ref),
                  icon: const Icon(Icons.reply_outlined),
                  label: const Text('Ask a follow-up'),
                ),
              TextButton(
                onPressed: () => _publish(context, ref, !q.allowPublish),
                child: Text(q.allowPublish ? 'Keep out of the library' : 'Allow in the library'),
              ),
            ]),
        ]),
      ),
    );
  }

  Future<void> _followUp(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final r = await showTextDialog<bool>(context,
        title: 'Ask a follow-up', message: 'One follow-up per question, to the same scholar.', label: 'Your follow-up',
        actions: const [('Send', true)]);
    if (r == null) return;
    try {
      await ref.read(scholarsRepositoryProvider).followUp(question.id, r.$2);
      refreshScholars(ref);
      showMessage(messenger, 'Follow-up sent.');
    } catch (e) {
      showMessage(messenger, scholarError(e));
    }
  }

  Future<void> _publish(BuildContext context, WidgetRef ref, bool allow) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(scholarsRepositoryProvider).setPublish(question.id, allow);
      refreshScholars(ref);
      showMessage(messenger, allow ? 'The Admin may publish it without your name.' : 'It stays out of the library.');
    } catch (e) {
      showMessage(messenger, scholarError(e));
    }
  }
}

/// The question form.
class AskQuestionScreen extends ConsumerStatefulWidget {
  const AskQuestionScreen({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AskQuestionScreen()));

  @override
  ConsumerState<AskQuestionScreen> createState() => _AskQuestionScreenState();
}

class _AskQuestionScreenState extends ConsumerState<AskQuestionScreen> {
  final _body = TextEditingController();
  String _topic = 'salah';
  bool _private = false;
  bool _female = false;
  bool _publish = false;
  bool _adult = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    // A guest's saved question comes back as it was typed.
    if (ref.read(sessionProvider) == null) {
      ScholarDraft.load().then((d) {
        if (!mounted || d == null || d.isCall) return;
        setState(() {
          _body.text = d.body ?? '';
          _topic = scholarTopics.containsKey(d.category) ? d.category! : _topic;
          _private = d.keepPrivate;
          _female = d.preferFemale;
          _publish = d.allowPublish;
          _adult = d.adult;
        });
      });
    }
  }

  @override
  void dispose() {
    _body.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    if (ref.read(sessionProvider) == null) {
      if (_body.text.trim().isEmpty) {
        showMessage(messenger, 'Write your question');
        return;
      }
      // Sign-in is the last step; the question is kept until then.
      await signInToSend(
        context,
        ScholarDraft.question(
          category: _topic,
          body: _body.text.trim(),
          keepPrivate: _private,
          preferFemale: _female,
          allowPublish: _publish,
          adult: _adult,
        ),
      );
      return;
    }
    setState(() => _busy = true);
    try {
      await ref.read(scholarsRepositoryProvider).ask(
            category: _topic,
            body: _body.text,
            keepPrivate: _private,
            preferFemale: _female,
            allowPublish: _publish,
            adult: _adult,
          );
      refreshScholars(ref);
      showMessage(messenger, 'Your question is sent. You will be told when a scholar answers.');
      nav.pop();
    } catch (e) {
      showMessage(messenger, scholarError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // A guest signs in with a free reading account, so the same 18+ box.
    final user = ref.watch(sessionProvider);
    final reader = user == null || user.role == AppRole.reader;
    final due = ref.watch(scholarSettingsProvider).value?.answerDueHours ?? 72;
    return Scaffold(
      appBar: AppBar(title: const Text('Ask a scholar')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        DropdownButtonFormField<String>(
          isExpanded: true,
          initialValue: _topic,
          decoration: const InputDecoration(labelText: 'Topic'),
          items: [for (final t in scholarTopics.entries) DropdownMenuItem(value: t.key, child: Text(t.value))],
          onChanged: (v) => setState(() => _topic = v!),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const ValueKey('question-body'),
          controller: _body,
          minLines: 4,
          maxLines: 8,
          maxLength: maxQuestionLength,
          decoration: const InputDecoration(labelText: 'Your question', border: OutlineInputBorder()),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Keep my name private'),
          subtitle: const Text('The scholar does not see your name'),
          value: _private,
          onChanged: (v) => setState(() => _private = v),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('A female scholar, please'),
          value: _female,
          onChanged: (v) => setState(() => _female = v),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Allow in the Q&A library'),
          subtitle: const Text('Without your name, if the Admin approves'),
          value: _publish,
          onChanged: (v) => setState(() => _publish = v),
        ),
        if (reader)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('I am 18 or over'),
            subtitle: const Text('Under-18s: please ask a parent to ask for you'),
            value: _adult,
            onChanged: (v) => setState(() => _adult = v ?? false),
          ),
        const SizedBox(height: 8),
        Text('A scholar usually answers within $due hours. Answers are general guidance, not a formal fatwa.',
            style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _busy || (reader && !_adult) ? null : _send,
          child: const Text('Send question'),
        ),
      ]),
    );
  }
}

// =================================================================== calls (asker)

/// The asker's calls and Book a call.
class MyCallsTab extends ConsumerWidget {
  const MyCallsTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(sessionProvider) == null) {
      return const _GuestStart(
        button: 'Book a call',
        icon: Icons.event_available_outlined,
        line: 'Book a short call with a scholar. Calls are free and are not recorded. Pick a time first; you sign in only to book it.',
        call: true,
      );
    }
    return AsyncView(
        value: ref.watch(scholarCallsProvider),
        onRetry: () => ref.invalidate(scholarCallsProvider),
        builder: (all) {
          final mine = all.where((c) => c.mine).toList();
          return ListView(padding: const EdgeInsets.all(12), children: [
            FilledButton.icon(
              onPressed: () => BookCallScreen.open(context),
              icon: const Icon(Icons.event_available_outlined),
              label: const Text('Book a call'),
            ),
            const SizedBox(height: 8),
            if (mine.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('Book a short call with a scholar. Calls are free and are not recorded.'),
              ),
            for (final c in mine) CallCard(call: c),
          ]);
        },
      );
  }
}

/// One call: when, with whom, how it runs, and the actions for the caller
/// or the scholar.
class CallCard extends ConsumerWidget {
  const CallCard({super.key, required this.call, this.scholarActions = const []});
  final ScholarCall call;
  final List<Widget> scholarActions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = call;
    final now = clock.now().toUtc();
    final text = Theme.of(context).textTheme;
    final over = c.over(now);
    final begun = !now.isBefore(c.startsAt);
    // Join opens 10 minutes before (or once the scholar starts it in the app).
    final joinOpens = c.startsAt.subtract(const Duration(minutes: 10));
    final canJoinNow = !now.isBefore(joinOpens) || (c.inApp && c.started);
    // B-235: a Meet call with no link yet is flagged to its scholar.
    final noLink = c.iAmScholar && !c.cancelled && !over && !c.inApp && !c.started;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(callWhen(c.startsAt), style: text.titleMedium),
          Text(c.iAmScholar ? 'With ${c.callerLabel}' : 'With ${c.scholarName}${c.studentName == null ? '' : ' · for ${c.studentName}'}'),
          if (c.topic.isNotEmpty) Text(c.topic, maxLines: 2, overflow: TextOverflow.ellipsis),
          Text(
            c.cancelled
                ? 'Cancelled${c.cancelReason == null ? '' : ': ${c.cancelReason}'}'
                : over
                    ? 'Finished'
                    : '${c.inApp ? 'In the app' : 'Google Meet'}${c.started ? ' · started' : ''} · not recorded',
            style: text.bodySmall,
          ),
          if (c.parentPresent) Text('A parent is present for the whole call', style: text.bodySmall),
          if (noLink)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(children: [
                const Icon(Icons.link_off, size: 16, color: RattilColors.warn),
                const SizedBox(width: 6),
                Expanded(
                  child: Text('No Meet link yet', style: text.labelLarge?.copyWith(color: RattilColors.warn)),
                ),
              ]),
            ),
          if (!c.cancelled && !over && !canJoinNow)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('Join opens at ${_timeFmt.format(joinOpens.toLocal())}', style: text.bodySmall),
            ),
          Wrap(spacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
            if (!c.cancelled && !over && canJoinNow)
              TextButton.icon(
                onPressed: () => joinScholarCall(context, c),
                icon: const Icon(Icons.video_call_outlined),
                label: const Text('Join call'),
              ),
            if (c.mine && c.canChange) ...[
              TextButton(onPressed: () => _move(context, ref), child: const Text('Move')),
              TextButton(onPressed: () => _cancel(context, ref), child: const Text('Cancel call')),
            ],
            ...scholarActions,
            if (!c.cancelled && begun)
              TextButton(onPressed: () => reportCallConcern(context, ref, c), child: const Text('Report a concern')),
          ]),
        ]),
      ),
    );
  }

  Future<void> _cancel(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final r = await showTextDialog<bool>(context,
        title: 'Cancel this call?', label: 'Reason (optional)', actions: const [('Cancel call', true)]);
    if (r == null) return;
    try {
      await ref.read(scholarsRepositoryProvider).cancel(call.id, r.$2);
      refreshScholars(ref);
      showMessage(messenger, 'Call cancelled.');
    } catch (e) {
      showMessage(messenger, scholarError(e));
    }
  }

  Future<void> _move(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final slot = await showModalBottomSheet<CallSlot>(
      context: context,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(c).height * 0.7,
          child: SlotPicker(scholarId: call.scholarId, onPick: (s) => Navigator.pop(c, s)),
        ),
      ),
    );
    if (slot == null) return;
    try {
      await ref.read(scholarsRepositoryProvider).reschedule(call.id, slot.startsAt);
      refreshScholars(ref);
      showMessage(messenger, 'Moved to ${callWhen(slot.startsAt)}.');
    } catch (e) {
      showMessage(messenger, scholarError(e));
    }
  }
}

/// "Report a concern" after a call: goes to the safeguarding lead (B-026).
Future<void> reportCallConcern(BuildContext context, WidgetRef ref, ScholarCall call) async {
  final messenger = ScaffoldMessenger.of(context);
  final r = await showTextDialog<bool>(context,
      title: 'Report a concern',
      message: 'Tell us what worried you. It goes only to the academy\'s safeguarding lead and deputy. '
          'You will not be able to open it again after sending.',
      label: 'What happened',
      actions: const [('Send to the safeguarding lead', true)]);
  if (r == null) return;
  try {
    await ref.read(scholarsRepositoryProvider).reportConcern(call.id, r.$2);
    showMessage(messenger, concernSentMessage);
  } catch (e) {
    showMessage(messenger, scholarError(e));
  }
}

/// Join call for the caller, the scholar or the office: Google Meet (the
/// scholar's link) or the in-app room, as the Admin's switches say.
Future<void> joinScholarCall(BuildContext context, ScholarCall call) async {
  final container = ProviderScope.containerOf(context);
  final messenger = ScaffoldMessenger.of(context);
  final CallJoin info;
  try {
    info = await container.read(scholarsRepositoryProvider).joinInfo(call.id);
  } catch (e) {
    showMessage(messenger, scholarError(e));
    return;
  }
  if (!context.mounted) return;
  Future<void> wait(String message) => showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          icon: const Icon(Icons.hourglass_top),
          title: const Text('Almost time'),
          content: Text(message),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
        ),
      );
  if (!info.isMeet) {
    if (!info.canJoin) {
      await wait('The call opens 10 minutes before the start, or as soon as the scholar starts it.');
      return;
    }
    ScholarCallRoomScreen.open(context, call);
    return;
  }
  final url = info.meetUrl;
  if (url == null) {
    final inWindow = !clock.now().toUtc().isBefore(call.startsAt.subtract(const Duration(minutes: 10)));
    await wait(info.role == 'scholar'
        ? 'Add the Google Meet link first.'
        : inWindow
            // B-235: inside the window but no link yet.
            ? 'Your scholar is adding the link. Try Join call again in a moment.'
            : 'The scholar shares the Google Meet link before the call. Join call opens it from 10 minutes before.');
    return;
  }
  if (!await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication)) {
    showMessage(messenger, 'Could not open Google Meet. Install the Google Meet app or Chrome.');
  }
}

/// The in-app room for a call: LiveKit on a real server, a stand-in in the demo.
class ScholarCallRoomScreen extends ConsumerStatefulWidget {
  const ScholarCallRoomScreen({super.key, required this.call});
  final ScholarCall call;

  static void open(BuildContext context, ScholarCall call) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ScholarCallRoomScreen(call: call)));

  @override
  ConsumerState<ScholarCallRoomScreen> createState() => _ScholarCallRoomScreenState();
}

class _ScholarCallRoomScreenState extends ConsumerState<ScholarCallRoomScreen> {
  late final Future<RoomTicket?> _ticket = ref.read(videoRepositoryProvider).callTicket(widget.call.id);
  bool _mic = true;
  bool _camera = true;

  String get _title => widget.call.iAmScholar ? 'Call with ${widget.call.callerLabel}' : 'Call with ${widget.call.scholarName}';

  @override
  Widget build(BuildContext context) => FutureBuilder<RoomTicket?>(
        future: _ticket,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            return Scaffold(appBar: AppBar(title: Text(_title)), body: const Center(child: CircularProgressIndicator()));
          }
          if (snap.hasError) {
            return Scaffold(
              appBar: AppBar(title: Text(_title)),
              body: Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('${snap.error}', textAlign: TextAlign.center))),
            );
          }
          final ticket = snap.data;
          final c = widget.call;
          if (ticket != null) {
            return LiveRoom(
              item: ClassItem(id: c.id, studentName: _title, course: '', startsAt: c.startsAt, endsAt: c.endsAt, status: 'live'),
              ticket: ticket,
            );
          }
          final other = c.iAmScholar ? c.callerLabel : c.scholarName;
          return RoomFrame(
            title: _title,
            banner: 'Demo mode: video connects in the live app. This call is not recorded.',
            tiles: [const PlaceholderTile(name: 'You'), PlaceholderTile(name: other)],
            mic: _mic,
            camera: _camera,
            onMic: () => setState(() => _mic = !_mic),
            onCamera: () => setState(() => _camera = !_camera),
            onLeave: () => Navigator.of(context).pop(),
          );
        },
      );
}

// =================================================================== booking

/// The parts of the day the free times are grouped under (local hours).
const slotParts = [('Morning', 0, 12), ('Afternoon', 12, 17), ('Evening', 17, 24)];

/// "Morning", "Afternoon" or "Evening" for a time, in the phone's zone.
String slotPartOf(DateTime t) {
  final h = t.toLocal().hour;
  return slotParts.firstWhere((p) => h >= p.$2 && h < p.$3).$1;
}

/// Free times of one scholar, by day, in the phone's own time zone.
class SlotPicker extends ConsumerStatefulWidget {
  const SlotPicker({super.key, required this.scholarId, required this.onPick});
  final String scholarId;
  final ValueChanged<CallSlot> onPick;

  @override
  ConsumerState<SlotPicker> createState() => _SlotPickerState();
}

class _SlotPickerState extends ConsumerState<SlotPicker> {
  DateTime? _day;

  @override
  Widget build(BuildContext context) => AsyncView(
        value: ref.watch(scholarSlotsProvider(widget.scholarId)),
        onRetry: () => ref.invalidate(scholarSlotsProvider(widget.scholarId)),
        builder: (slots) {
          if (slots.isEmpty) {
            return const Padding(padding: EdgeInsets.all(16), child: Text('No free times in the next two weeks.'));
          }
          DateTime dayOf(CallSlot s) {
            final l = s.startsAt.toLocal();
            return DateTime(l.year, l.month, l.day);
          }

          final days = <DateTime>{for (final s in slots) dayOf(s)}.toList()..sort();
          final day = _day != null && days.contains(_day) ? _day! : days.first;
          final times = slots.where((s) => dayOf(s) == day).toList();
          return ListView(padding: const EdgeInsets.all(12), children: [
            Text('Times are in your time zone (${myZone()}).', style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 8),
            SizedBox(
              height: 40,
              child: ListView(scrollDirection: Axis.horizontal, children: [
                for (final d in days)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(_dayFmt.format(d)),
                      selected: d == day,
                      onSelected: (_) => setState(() => _day = d),
                    ),
                  ),
              ]),
            ),
            // B-231: the times in a 3-column grid, under Morning, Afternoon
            // and Evening (the phone's own time).
            for (final (part, _, _) in slotParts)
              if (times.where((s) => slotPartOf(s.startsAt) == part).toList() case final inPart when inPart.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(part, key: ValueKey('slot-part-$part'), style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 6),
                GridView.count(
                  crossAxisCount: 3,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  childAspectRatio: 2.6,
                  children: [
                    for (final s in inPart)
                      ActionChip(
                        key: ValueKey('slot-${s.startsAt.toIso8601String()}'),
                        label: SizedBox(
                          width: double.infinity,
                          child: Text(_timeFmt.format(s.startsAt.toLocal()), textAlign: TextAlign.center, maxLines: 1),
                        ),
                        onPressed: () => widget.onPick(s),
                      ),
                  ],
                ),
              ],
          ]);
        },
      );
}

/// Pick a scholar, then a time, then confirm.
class BookCallScreen extends ConsumerStatefulWidget {
  const BookCallScreen({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const BookCallScreen()));

  @override
  ConsumerState<BookCallScreen> createState() => _BookCallScreenState();
}

class _BookCallScreenState extends ConsumerState<BookCallScreen> {
  Scholar? _scholar;

  @override
  Widget build(BuildContext context) {
    final scholar = _scholar;
    return Scaffold(
      appBar: AppBar(title: Text(scholar == null ? 'Book a call' : 'Call with ${scholar.name}')),
      body: scholar == null
          ? AsyncView(
              value: ref.watch(scholarsListProvider),
              onRetry: () => ref.invalidate(scholarsListProvider),
              builder: (list) => ListView(padding: const EdgeInsets.all(12), children: [
                const Text('Pick a scholar.'),
                for (final s in list.where((s) => s.active))
                  Card(
                    child: ListTile(
                      leading: CircleAvatar(child: Text(s.name.isEmpty ? '?' : s.name.characters.first)),
                      title: Text(s.name),
                      subtitle: Text([
                        if (s.bio.isNotEmpty) s.bio,
                        [s.gender == 'female' ? 'Female' : 'Male', ...s.languages].join(' · '),
                        '${s.slotMinutes}-minute calls',
                      ].join('\n')),
                      isThreeLine: true,
                      onTap: () => setState(() => _scholar = s),
                    ),
                  ),
              ]),
            )
          : SlotPicker(scholarId: scholar.id, onPick: (slot) => _confirm(scholar, slot)),
    );
  }

  Future<void> _confirm(Scholar scholar, CallSlot slot) async {
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    final request = await showModalBottomSheet<CallRequest>(
      context: context,
      isScrollControlled: true,
      builder: (_) => ConfirmCallSheet(scholar: scholar, slot: slot),
    );
    if (request == null) return;
    if (ref.read(sessionProvider) == null) {
      if (!mounted) return;
      // Sign-in is the last step; the time and topic are kept until then.
      await signInToSend(
        context,
        ScholarDraft.call(
          scholarId: scholar.id,
          scholarName: scholar.name,
          startsAt: slot.startsAt,
          slotMinutes: scholar.slotMinutes,
          topic: request.topic,
          adult: request.adult,
        ),
      );
      return;
    }
    try {
      await ref.read(scholarsRepositoryProvider).book(request);
      refreshScholars(ref);
      showMessage(messenger, 'Booked: ${callWhen(slot.startsAt)} with ${scholar.name}.');
      nav.pop();
    } catch (e) {
      showMessage(messenger, scholarError(e));
      ref.invalidate(scholarSlotsProvider(scholar.id));
    }
  }
}

/// Topic, who the call is for, and the safeguarding confirmations.
class ConfirmCallSheet extends ConsumerStatefulWidget {
  const ConfirmCallSheet({super.key, required this.scholar, required this.slot});
  final Scholar scholar;
  final CallSlot slot;

  @override
  ConsumerState<ConfirmCallSheet> createState() => _ConfirmCallSheetState();
}

class _ConfirmCallSheetState extends ConsumerState<ConfirmCallSheet> {
  final _topic = TextEditingController();
  String? _studentId; // null: the parent or reader themselves
  bool _present = false;
  bool _adult = false;

  @override
  void dispose() {
    _topic.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(sessionProvider);
    final role = user?.role;
    final parent = role == AppRole.parent;
    // A guest books with a free reading account: the same 18+ box.
    final reader = user == null || role == AppRole.reader;
    final learners = parent ? ref.watch(myLearnersProvider).value ?? const <MyLearner>[] : const <MyLearner>[];
    final ok = (!reader || _adult) && (_studentId == null || _present);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('${callWhen(widget.slot.startsAt)} (your time)', style: Theme.of(context).textTheme.titleMedium),
            Text('${widget.scholar.slotMinutes} minutes with ${widget.scholar.name}'),
            const SizedBox(height: 12),
            TextField(
              controller: _topic,
              maxLength: 500,
              // B-231: a short label that is never cut.
              decoration: const InputDecoration(labelText: 'Topic (optional)', hintText: 'What would you like to talk about?'),
            ),
            if (parent && learners.isNotEmpty)
              DropdownButtonFormField<String?>(
                isExpanded: true,
                initialValue: _studentId,
                decoration: const InputDecoration(labelText: 'Who is the call for?'),
                items: [
                  const DropdownMenuItem<String?>(value: null, child: Text('Me')),
                  for (final l in learners) DropdownMenuItem<String?>(value: l.studentId, child: Text(l.fullName)),
                ],
                onChanged: (v) => setState(() => _studentId = v),
              ),
            if (_studentId != null)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('I will be present for the whole call'),
                subtitle: const Text('A parent must be with a learner on every call'),
                value: _present,
                onChanged: (v) => setState(() => _present = v ?? false),
              ),
            if (reader)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('I am 18 or over'),
                subtitle: const Text('Under-18s: a parent books the call and is present'),
                value: _adult,
                onChanged: (v) => setState(() => _adult = v ?? false),
              ),
            const SizedBox(height: 4),
            Text('Calls are free and are not recorded. You can move or cancel up to '
                '${ref.watch(scholarSettingsProvider).value?.cancelHours ?? 12} hours before.',
                style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: ok
                  ? () => Navigator.pop(
                        context,
                        CallRequest(
                          scholarId: widget.scholar.id,
                          startsAt: widget.slot.startsAt,
                          topic: _topic.text,
                          studentId: _studentId,
                          parentPresent: _present,
                          adult: _adult,
                        ),
                      )
                  : null,
              child: const Text('Book this call'),
            ),
          ]),
        ),
      ),
    );
  }
}

// =================================================================== library

/// Approved, anonymised questions and answers, by topic and search.
class LibraryTab extends ConsumerStatefulWidget {
  const LibraryTab({super.key});

  @override
  ConsumerState<LibraryTab> createState() => _LibraryTabState();
}

class _LibraryTabState extends ConsumerState<LibraryTab> {
  String? _topic;
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final key = (_topic, _search);
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
        child: TextField(
          decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search the answers', isDense: true),
          onSubmitted: (v) => setState(() => _search = v.trim()),
        ),
      ),
      SizedBox(
        height: 48,
        child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6), children: [
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: ChoiceChip(label: const Text('All'), selected: _topic == null, onSelected: (_) => setState(() => _topic = null)),
          ),
          for (final t in scholarTopics.entries)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ChoiceChip(label: Text(t.value), selected: _topic == t.key, onSelected: (_) => setState(() => _topic = t.key)),
            ),
        ]),
      ),
      Expanded(
        child: AsyncView(
          value: ref.watch(scholarLibraryProvider(key)),
          onRetry: () => ref.invalidate(scholarLibraryProvider(key)),
          builder: (list) => list.isEmpty
              ? const Padding(padding: EdgeInsets.all(24), child: Text('No answers here yet.'))
              : ListView(padding: const EdgeInsets.symmetric(horizontal: 12), children: [
                  for (final l in list)
                    Card(
                      child: ExpansionTile(
                        title: Text(l.question, maxLines: 3, overflow: TextOverflow.ellipsis),
                        subtitle: Text(l.topicLabel),
                        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                        expandedCrossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(l.answer),
                          const SizedBox(height: 6),
                          Text(answerDisclaimer, style: Theme.of(context).textTheme.bodySmall),
                        ],
                      ),
                    ),
                ]),
        ),
      ),
    ]);
  }
}
