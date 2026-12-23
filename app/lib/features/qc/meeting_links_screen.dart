import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/domain.dart';
import '../../data/class_link_repository.dart';
import '../../shared/meet_start.dart';
import '../../shared/text_dialog.dart';
import '../../shared/async_view.dart';

String _err(Object e) => e is PostgrestException ? e.message : e is StateError ? e.message : friendlyError(e);

Future<void> _openLink(ScaffoldMessengerState messenger, String url) async {
  if (!await openFirstThatWorks(Uri.parse(url), const [LaunchMode.externalApplication, LaunchMode.platformDefault])) {
    showMessage(messenger, 'Could not open Google Meet. Install the Google Meet app or Chrome.');
  }
}

/// The QC's Google Meet links:
/// - Test meeting: make one any time to check Meet works (no class changes).
/// - My saved links: rooms made ahead of time, kept for classes.
/// - Upcoming classes: attach a link before the class. The family and
///   Teacher see Join class from 10 minutes before the start.
class MeetingLinksScreen extends ConsumerStatefulWidget {
  const MeetingLinksScreen({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const MeetingLinksScreen()));

  @override
  ConsumerState<MeetingLinksScreen> createState() => _MeetingLinksScreenState();
}

class _MeetingLinksScreenState extends ConsumerState<MeetingLinksScreen> with WidgetsBindingObserver {
  final _test = TextEditingController();
  bool _waiting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _test.dispose();
    super.dispose();
  }

  /// Back from Meet: put a copied link in the test box.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _waiting && _test.text.isEmpty) _pasteSoon();
  }

  Future<void> _pasteSoon() async {
    for (final wait in const [Duration(milliseconds: 300), Duration(milliseconds: 1200), Duration(milliseconds: 2500)]) {
      await Future<void>.delayed(wait);
      if (!mounted || _test.text.isNotEmpty) return;
      await _paste(quiet: true);
    }
  }

  Future<void> _paste({bool quiet = false}) async {
    String text;
    try {
      text = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    } catch (_) {
      text = '';
    }
    final found = findMeetLink(text);
    if (!mounted || (quiet && found == null)) return;
    setState(() {
      _test.text = found ?? text.trim();
      _error = found == null && text.isNotEmpty ? 'That does not look like a Google Meet link.' : null;
    });
  }

  Future<void> _make({required bool app}) async {
    setState(() {
      _waiting = true;
      _error = null;
    });
    final ok = app ? await openMeetApp() : await openMeetInBrowser();
    if (!ok && mounted) setState(() => _error = 'Could not open Google Meet. Open the Meet app yourself and copy a link.');
  }

  Future<void> _saveTest() async {
    final messenger = ScaffoldMessenger.of(context);
    final url = cleanMeetLink(_test.text);
    if (url == null) {
      setState(() => _error = 'Paste a Google Meet link, like https://meet.google.com/abc-defg-hij');
      return;
    }
    final r = await showTextDialog<bool>(context,
        title: 'Save this link', message: url, label: 'Name, e.g. "Aisha\'s room" or "Team room"', actions: const [('Save', true)]);
    if (r == null) return;
    try {
      await ref.read(classLinkRepositoryProvider).saveRoom(r.$2, url);
      ref.invalidate(meetingRoomsProvider);
      showMessage(messenger, 'Saved to your links.');
    } catch (e) {
      showMessage(messenger, _err(e));
    }
  }

  Future<void> _addRoom() async {
    final messenger = ScaffoldMessenger.of(context);
    final link = await showTextDialog<bool>(context,
        title: 'Add a Meet link', message: 'Paste a link you made in Google Meet ("Create a meeting for later").',
        label: 'Google Meet link', actions: const [('Next', true)]);
    if (link == null || !mounted) return;
    final clean = cleanMeetLink(findMeetLink(link.$2) ?? link.$2);
    if (clean == null) {
      showMessage(messenger, 'That does not look like a Google Meet link.');
      return;
    }
    final name = await showTextDialog<bool>(context, title: 'Name this link', message: clean, label: 'Name', actions: const [('Save', true)]);
    if (name == null) return;
    try {
      await ref.read(classLinkRepositoryProvider).saveRoom(name.$2, clean);
      ref.invalidate(meetingRoomsProvider);
      showMessage(messenger, 'Link saved.');
    } catch (e) {
      showMessage(messenger, _err(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final rooms = ref.watch(meetingRoomsProvider);
    final upcoming = ref.watch(upcomingLinksProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Meet links')),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(meetingRoomsProvider);
          final _ = await ref.refresh(upcomingLinksProvider.future);
        },
        child: ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 32), children: [
          // ---------------------------------------------------------- upcoming
          Text('Upcoming classes', style: text.titleMedium),
          Text('Attach a link ahead of time. The Teacher and family see Join class from 10 minutes before the start.',
              style: text.bodySmall),
          upcoming.when(
            loading: () => const LinearProgressIndicator(),
            error: (e, _) => Text('Could not load: ${_err(e)}'),
            data: (items) {
              if (items.isEmpty) return const ListTile(title: Text('No classes in the next 7 days'));
              final out = <Widget>[];
              String? day;
              for (final u in items) {
                final d = DateFormat('EEEE d MMM').format(u.item.startsAt.toLocal());
                if (d != day) {
                  day = d;
                  out.add(Padding(padding: const EdgeInsets.fromLTRB(4, 12, 4, 2), child: Text(d, style: text.labelLarge)));
                }
                out.add(_UpcomingTile(link: u, all: items));
              }
              return Column(crossAxisAlignment: CrossAxisAlignment.start, children: out);
            },
          ),
          const SizedBox(height: 12),
          // ---------------------------------------------------------- saved
          Row(children: [
            Expanded(child: Text('My saved links', style: text.titleMedium)),
            TextButton.icon(onPressed: _addRoom, icon: const Icon(Icons.add), label: const Text('Add')),
          ]),
          Text('In Google Meet, "Create a meeting for later" gives a link you can use again and again. '
              'Mark one as the Team room: Start class offers it first.', style: text.bodySmall),
          rooms.when(
            loading: () => const LinearProgressIndicator(),
            error: (e, _) => Text('Could not load: ${_err(e)}'),
            data: (items) => Column(children: [
              if (items.isEmpty) const ListTile(title: Text('No saved links yet')),
              for (final r in items) _RoomTile(room: r),
            ]),
          ),
          const SizedBox(height: 12),
          const SizedBox(height: 12),
          // ---------------------------------------------------------- test
          // B-138: rarely used, so it sits last and starts closed.
          Card(
            child: ExpansionTile(
              key: const ValueKey('test-meeting'),
              title: Text('Test meeting', style: text.titleMedium),
              subtitle: const Text('Check Google Meet works on this phone'),
              childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              shape: const Border(),
              collapsedShape: const Border(),
              children: [
                const Text('Make a meeting any time to check Google Meet works on this phone. '
                    'No class or family is affected.'),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: () => _make(app: true),
                      icon: const Icon(Icons.video_call_outlined),
                      label: const FittedBox(fit: BoxFit.scaleDown, child: Text('Meet app', maxLines: 1)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _make(app: false),
                      icon: const Icon(Icons.open_in_browser),
                      label: const FittedBox(fit: BoxFit.scaleDown, child: Text('Chrome in app', maxLines: 1)),
                    ),
                  ),
                ]),
                const SizedBox(height: 10),
                TextField(
                  controller: _test,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: 'Test meeting link',
                    hintText: 'Copied links are pasted here when you come back',
                    errorText: _error,
                    suffixIcon: IconButton(tooltip: 'Paste', icon: const Icon(Icons.content_paste), onPressed: _paste),
                  ),
                ),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: cleanMeetLink(_test.text) == null
                          ? null
                          : () => _openLink(ScaffoldMessenger.of(context), cleanMeetLink(_test.text)!),
                      icon: const Icon(Icons.login),
                      label: const Text('Open to test'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: cleanMeetLink(_test.text) == null ? null : _saveTest,
                      icon: const Icon(Icons.bookmark_add_outlined),
                      label: const Text('Save link'),
                    ),
                  ),
                ]),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}

class _RoomTile extends ConsumerWidget {
  const _RoomTile({required this.room});
  final MeetingRoom room;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Card(
        child: ListTile(
          leading: Icon(room.teamRoom ? Icons.star : Icons.meeting_room_outlined),
          title: Text(room.teamRoom ? '${room.label} · Team room' : room.label, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(room.url, maxLines: 1, overflow: TextOverflow.ellipsis),
          trailing: PopupMenuButton<String>(
            tooltip: 'Link options',
            onSelected: (v) async {
              final messenger = ScaffoldMessenger.of(context);
              switch (v) {
                case 'open':
                  await _openLink(messenger, room.url);
                case 'copy':
                  await Clipboard.setData(ClipboardData(text: room.url));
                  showMessage(messenger, 'Link copied');
                case 'team':
                  await ref.read(classLinkRepositoryProvider).setTeamRoom(room.id);
                  ref.invalidate(meetingRoomsProvider);
                  showMessage(messenger, '${room.label} is the Team room. Start class offers it first.');
                case 'delete':
                  await ref.read(classLinkRepositoryProvider).deleteRoom(room.id);
                  ref.invalidate(meetingRoomsProvider);
              }
            },
            itemBuilder: (_) => [
              if (!room.teamRoom) const PopupMenuItem(value: 'team', child: Text('Make Team room')),
              const PopupMenuItem(value: 'open', child: Text('Open')),
              const PopupMenuItem(value: 'copy', child: Text('Copy')),
              const PopupMenuItem(value: 'delete', child: Text('Delete')),
            ],
          ),
        ),
      );
}

class _UpcomingTile extends ConsumerWidget {
  const _UpcomingTile({required this.link, required this.all});
  final UpcomingLink link;
  final List<UpcomingLink> all;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = link.item;
    final time = DateFormat.jm();
    final ready = link.meetUrl != null;
    return Card(
      child: ListTile(
        leading: Icon(ready ? Icons.link : Icons.link_off, color: ready ? RattilColors.good : null),
        title: Text('${time.format(c.startsAt.toLocal())} · ${c.studentName}', maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(ready ? 'Link ready · ${link.meetUrl}' : '${courseLabel(c.course)} · No link yet',
            maxLines: 1, overflow: TextOverflow.ellipsis),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          builder: (_) => AttachLinkSheet(link: link, all: all),
        ),
      ),
    );
  }
}

/// Attach a saved or pasted link to an upcoming class (or all of that
/// learner's upcoming classes), or remove it.
class AttachLinkSheet extends ConsumerStatefulWidget {
  const AttachLinkSheet({super.key, required this.link, required this.all});
  final UpcomingLink link;
  final List<UpcomingLink> all;

  @override
  ConsumerState<AttachLinkSheet> createState() => _AttachLinkSheetState();
}

class _AttachLinkSheetState extends ConsumerState<AttachLinkSheet> {
  final _paste = TextEditingController();
  String? _chosen;
  bool _forAll = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _chosen = widget.link.meetUrl;
  }

  @override
  void dispose() {
    _paste.dispose();
    super.dispose();
  }

  List<UpcomingLink> get _targets => _forAll
      ? widget.all.where((u) => u.item.studentId == widget.link.item.studentId && u.item.studentName == widget.link.item.studentName).toList()
      : [widget.link];

  Future<void> _attach() async {
    final url = cleanMeetLink(_paste.text.trim().isNotEmpty ? (findMeetLink(_paste.text) ?? _paste.text) : (_chosen ?? ''));
    if (url == null) {
      setState(() => _error = 'Pick a saved link or paste a Google Meet link');
      return;
    }
    await _run(() async {
      final repo = ref.read(classLinkRepositoryProvider);
      for (final t in _targets) {
        await repo.setLink(t.item.id, url);
      }
    }, _targets.length == 1 ? 'Link attached.' : 'Link attached to ${_targets.length} classes.');
  }

  Future<void> _clear() => _run(() => ref.read(classLinkRepositoryProvider).clearLink(widget.link.item.id), 'Link removed.');

  Future<void> _run(Future<void> Function() action, String done) async {
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      ref.invalidate(upcomingLinksProvider);
      ref.invalidate(classLinkProvider);
      ref.invalidate(meetingRoomsProvider);
      navigator.pop();
      showMessage(messenger, done);
    } catch (e) {
      if (mounted) setState(() => _error = _err(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.link.item;
    final text = Theme.of(context).textTheme;
    final rooms = ref.watch(meetingRoomsProvider).value ?? const [];
    final count = widget.all.where((u) => u.item.studentName == c.studentName).length;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('${c.studentName} · ${DateFormat('EEE d MMM, h:mm a').format(c.startsAt.toLocal())}', style: text.titleLarge),
            const SizedBox(height: 8),
            if (rooms.isNotEmpty) ...[
              Text('Saved links', style: text.titleSmall),
              RadioGroup<String>(
                groupValue: _chosen,
                onChanged: (v) => setState(() {
                  _chosen = v;
                  _paste.clear();
                }),
                child: Column(children: [
                  for (final r in rooms)
                    RadioListTile<String>(
                      contentPadding: EdgeInsets.zero,
                      value: r.url,
                      title: Text(r.label, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(r.url, maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                ]),
              ),
            ],
            TextField(
              controller: _paste,
              keyboardType: TextInputType.url,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: rooms.isEmpty ? 'Google Meet link' : 'Or paste a link',
                hintText: 'https://meet.google.com/abc-defg-hij',
                errorText: _error,
              ),
            ),
            if (count > 1)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: _forAll,
                onChanged: (v) => setState(() => _forAll = v ?? false),
                title: Text('Use for all $count of ${c.studentName}\'s upcoming classes'),
              ),
            const SizedBox(height: 8),
            FilledButton(onPressed: _busy ? null : _attach, child: const Text('Attach link')),
            if (widget.link.meetUrl != null)
              TextButton(onPressed: _busy ? null : _clear, child: const Text('Remove link')),
          ]),
        ),
      ),
    );
  }
}
