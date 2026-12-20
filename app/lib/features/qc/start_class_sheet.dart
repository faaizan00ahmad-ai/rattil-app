import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/class_item.dart';
import '../../data/class_link_repository.dart';
import '../../shared/join_class.dart';
import '../../shared/text_dialog.dart';

/// The QC starts the class on Google Meet:
/// 1. Open Google Meet in Chrome inside the app, signed in to their Google account, and start a meeting.
/// 2. Copy the meeting link, come back and paste it here.
/// Everyone in the class then gets Join class.
class StartClassSheet extends ConsumerStatefulWidget {
  const StartClassSheet({super.key, required this.item});
  final ClassItem item;

  static Future<void> open(BuildContext context, ClassItem item) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (_) => StartClassSheet(item: item),
      );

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
    _load();
  }

  /// Back from Chrome: if a Meet link was copied, put it in the box.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _openedMeet && _link.text.isEmpty) _paste(quiet: true);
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
    _link.dispose();
    super.dispose();
  }

  Future<void> _openMeet() async {
    _openedMeet = true;
    // Chrome Custom Tab: Chrome inside the app, with the QC's own Google login.
    final ok = await launchUrl(Uri.parse('https://meet.google.com/new'), mode: LaunchMode.inAppBrowserView);
    if (!ok && mounted) setState(() => _error = 'Could not open the browser. Install Google Chrome.');
  }

  Future<void> _paste({bool quiet = false}) async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text ?? '';
    // A copied Meet invite has more text around the link: pick the link out.
    final found = RegExp(r'(https?://)?meet\.google\.com/[A-Za-z0-9_-]+').firstMatch(text)?.group(0);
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
                  Text('1. Open Google Meet', style: text.titleSmall),
                  const Text('Chrome opens inside the app. Sign in with your Google account, tap New meeting, '
                      'then copy the meeting link.'),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(onPressed: _openMeet, icon: const Icon(Icons.open_in_browser), label: const Text('Open Google Meet')),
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
