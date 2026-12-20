import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../data/class_item.dart';
import '../../data/class_link_repository.dart';
import '../../shared/join_class.dart';
import '../../shared/meet_start.dart';
import '../../shared/text_dialog.dart';

/// The QC starts the class on Google Meet:
/// 1. Open the Google Meet app (or Chrome on top of Rattil), signed in to
///    their own Google account, and make a meeting.
/// 2. Copy the meeting link and come back: Rattil pastes it.
/// Everyone in the class then gets Join class.
///
/// The class being started is saved on the phone, so if Android closes
/// Rattil while the QC is in Meet, the sheet opens again when they return.
class StartClassSheet extends ConsumerStatefulWidget {
  const StartClassSheet({super.key, required this.item, this.resumed = false});
  final ClassItem item;

  /// Opened again after the QC came back from Google Meet.
  final bool resumed;

  /// True while a sheet is on screen, so it is not opened twice.
  static bool isOpen = false;

  static Future<void> open(BuildContext context, ClassItem item, {bool resumed = false}) async {
    if (isOpen) return;
    isOpen = true;
    try {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (_) => StartClassSheet(item: item, resumed: resumed),
      );
    } finally {
      isOpen = false;
    }
  }

  /// If the QC left to Google Meet to start a class, opens its sheet again.
  static Future<void> resumePending(BuildContext context) async {
    if (isOpen) return;
    final item = await PendingMeetStart.load();
    if (item == null || !context.mounted || isOpen) return;
    await open(context, item, resumed: true);
  }

  @override
  ConsumerState<StartClassSheet> createState() => _StartClassSheetState();
}

class _StartClassSheetState extends ConsumerState<StartClassSheet> with WidgetsBindingObserver {
  final _link = TextEditingController();
  String? _current;
  String? _last;
  bool _loading = true;
  bool _saving = false;
  bool _openedMeet = false;
  bool _fromClipboard = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _openedMeet = widget.resumed;
    _load();
    if (widget.resumed) _pasteSoon();
  }

  /// Back from Google Meet: if a Meet link was copied, put it in the box.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _openedMeet && _link.text.isEmpty) _pasteSoon();
  }

  /// Android lets an app read the clipboard only once its window has focus,
  /// which comes a moment after it resumes: try now and again shortly.
  Future<void> _pasteSoon() async {
    for (final wait in const [Duration(milliseconds: 300), Duration(milliseconds: 1200), Duration(milliseconds: 2500)]) {
      await Future<void>.delayed(wait);
      if (!mounted || _link.text.isNotEmpty) return;
      await _paste(quiet: true);
    }
  }

  Future<void> _load() async {
    final repo = ref.read(classLinkRepositoryProvider);
    try {
      final info = await repo.info(widget.item.id);
      final last = await repo.lastLink(widget.item.id);
      if (!mounted) return;
      setState(() {
        _current = info.meetUrl;
        _last = last;
        _loading = false;
      });
    } catch (e) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    // Closed on purpose (or started): don't open it again on return.
    // If Android closes the whole app instead, dispose does not run and the
    // saved class reopens the sheet next time.
    PendingMeetStart.clear();
    _link.dispose();
    super.dispose();
  }

  Future<void> _openMeet({required bool app}) async {
    setState(() {
      _openedMeet = true;
      _error = null;
    });
    await PendingMeetStart.save(widget.item);
    final ok = app ? await openMeetApp() : await openMeetInBrowser();
    if (!ok && mounted) {
      setState(() => _error = app
          ? 'Could not open Google Meet. Try "Chrome in the app", or open the Meet app yourself.'
          : 'Could not open a browser. Try the Google Meet app, or install Chrome.');
    }
  }

  Future<void> _paste({bool quiet = false}) async {
    String text;
    try {
      text = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    } catch (_) {
      text = '';
    }
    // A copied Meet invite has more text around the link: pick the link out.
    final found = findMeetLink(text);
    if (!mounted || (quiet && found == null)) return;
    setState(() {
      _fromClipboard = quiet;
      _link.text = found ?? text.trim();
      _error = found == null && text.isNotEmpty ? 'That does not look like a Google Meet link.' : null;
    });
  }

  Future<void> _save(String raw) async {
    final clean = cleanMeetLink(raw);
    if (clean == null) {
      setState(() => _error = 'Paste a Google Meet link, like https://meet.google.com/abc-defg-hij');
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final saved = await ref.read(classLinkRepositoryProvider).setLink(widget.item.id, clean);
      if (!mounted) return;
      setState(() => _current = saved);
      await PendingMeetStart.clear();
      ref.invalidate(classLinkProvider(widget.item.id));
      showMessage(messenger, 'Class started. The Teacher, learner and parent can join now.');
    } on PostgrestException catch (e) {
      setState(() => _error = e.message);
    } on StateError catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final item = widget.item;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: _loading
            ? const SizedBox(height: 120, child: Center(child: CircularProgressIndicator()))
            : Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('${item.studentName} · ${DateFormat.jm().format(item.startsAt.toLocal())}', style: text.titleLarge),
                const SizedBox(height: 12),
                if (_current != null) ...[
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.check_circle, color: Colors.green),
                    title: const Text('Class started'),
                    subtitle: Text(_current!),
                  ),
                  Row(children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () => joinClass(context, item),
                        icon: const Icon(Icons.video_call),
                        label: const Text('Join class'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: () async {
                        final messenger = ScaffoldMessenger.of(context);
                        await Clipboard.setData(ClipboardData(text: _current!));
                        showMessage(messenger, 'Link copied');
                      },
                      icon: const Icon(Icons.copy),
                      label: const Text('Copy link'),
                    ),
                  ]),
                  const SizedBox(height: 8),
                  const Text('To use a different meeting, paste the new link below.'),
                  const SizedBox(height: 8),
                ] else ...[
                  Text('1. Make a Google Meet', style: text.titleSmall),
                  const Text('In Meet tap New meeting, then "Get a meeting link to share" (or Create), and Copy the link.'),
                  const SizedBox(height: 8),
                  Row(children: [
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: () => _openMeet(app: true),
                        icon: const Icon(Icons.video_call_outlined),
                        label: const Text('Meet app', maxLines: 1),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _openMeet(app: false),
                        icon: const Icon(Icons.open_in_browser),
                        label: const Text('Chrome in app', maxLines: 1),
                      ),
                    ),
                  ]),
                  if (_openedMeet && _link.text.isEmpty)
                    Container(
                      margin: const EdgeInsets.only(top: 8),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.secondaryContainer,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Text('Waiting for your link. Copy it in Meet and come back to Rattil: '
                          'it is pasted here for you. Rattil remembers this class even if the phone closes it.'),
                    )
                  else
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text('Nothing opens? Open the Google Meet app from your home screen, make a meeting, '
                          'copy the link and come back here.', style: text.bodySmall),
                    ),
                  const SizedBox(height: 16),
                  Text('2. Paste the link here', style: text.titleSmall),
                  const SizedBox(height: 8),
                ],
                TextField(
                  controller: _link,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  decoration: InputDecoration(
                    labelText: 'Google Meet link',
                    hintText: 'https://meet.google.com/abc-defg-hij',
                    errorText: _error,
                    suffixIcon: IconButton(tooltip: 'Paste', icon: const Icon(Icons.content_paste), onPressed: _paste),
                  ),
                ),
                if (_fromClipboard)
                  const Padding(
                    padding: EdgeInsets.only(top: 4),
                    child: Text('Link found from what you copied. Check it and start the class.'),
                  ),
                const SizedBox(height: 8),
                FilledButton(
                  onPressed: _saving ? null : () => _save(_link.text),
                  child: Text(_current == null ? 'Start class with this link' : 'Use this link instead'),
                ),
                ...[
                  for (final r in (ref.watch(meetingRoomsProvider).value ?? const <MeetingRoom>[]).where((r) => r.url != _current))
                    TextButton.icon(
                      onPressed: _saving ? null : () => _save(r.url),
                      icon: const Icon(Icons.bookmark_outline, size: 18),
                      label: Text('Use saved link: ${r.label}', maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                ],
                if (_current == null && _last != null) ...[
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: _saving ? null : () => _save(_last!),
                    child: Text('Use the last meeting again ($_last)'),
                  ),
                ],
              ]),
      ),
    );
  }
}
