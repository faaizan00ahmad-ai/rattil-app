import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/clock.dart';
import '../core/error_reporting.dart';
import '../core/roles.dart';
import '../core/session.dart';
import '../core/time_zones.dart';
import '../data/chat_repository.dart';
import '../data/class_flow_repository.dart';
import '../data/notifications_repository.dart';
import 'async_view.dart';
import 'info_button.dart';
import '../core/formats.dart';
import '../features/safeguarding/safeguarding_screens.dart';

/// One conversation per learner.
class ChatInboxScreen extends ConsumerWidget {
  const ChatInboxScreen({super.key, this.forLearner = false});

  /// A learner's own app: their chat with their Teacher and QC.
  final bool forLearner;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final inbox = ref.watch(chatInboxProvider);
    final role = ref.watch(sessionProvider)?.role;
    final staff = role == AppRole.teacher || role == AppRole.qc || role == AppRole.coordinator || role == AppRole.admin;
    return RefreshIndicator(
      onRefresh: () => ref.refresh(chatInboxProvider.future),
      child: inbox.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => LoadError(what: 'messages', error: e, onRetry: () => ref.invalidate(chatInboxProvider)),
        data: (items) => items.isEmpty
            ? ListView(children: const [
                Padding(padding: EdgeInsets.all(24), child: Text('Messages open once a learner has a teacher and QC.')),
              ])
            : ListView(padding: const EdgeInsets.symmetric(vertical: 8), children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 8, 8),
                  child: forLearner
                      ? const Text('Chat with your Teacher and QC. Your parent can see these messages too.')
                      // B-141: one short line; the rules are behind the "i".
                      : Row(children: [
                          Expanded(child: Text('One chat per learner, kept in the app.', style: Theme.of(context).textTheme.bodySmall)),
                          const InfoButton(
                            title: 'Messages',
                            text: 'Messages stay in the app. Phone numbers and emails are removed automatically. '
                                'The family, the learner, the Teacher and the QC share one chat per learner.',
                          ),
                        ]),
                ),
                for (final c in items)
                  ListTile(
                    leading: CircleAvatar(child: Text(c.studentName.characters.first)),
                    title: Text(c.studentName, style: c.unread > 0 ? const TextStyle(fontWeight: FontWeight.w600) : null),
                    subtitle: Text(c.lastBody ?? 'No messages yet', maxLines: 1, overflow: TextOverflow.ellipsis),
                    trailing: c.unread > 0 ? Badge(label: Text('${c.unread}')) : null,
                    onTap: () async {
                      final navigator = Navigator.of(context);
                      final threadId = c.threadId ?? await ref.read(chatRepositoryProvider).openChat(c.studentId);
                      await navigator.push(MaterialPageRoute<void>(
                        builder: (_) => ChatScreen(threadId: threadId, title: c.studentName, studentId: staff ? c.studentId : null),
                      ));
                      // Reading the chat also clears its notifications.
                      ref.invalidate(chatInboxProvider);
                      ref.invalidate(notificationsProvider);
                    },
                  ),
              ]),
      ),
    );
  }
}

class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key, required this.threadId, required this.title, this.studentId, this.staff, this.draft});
  final String threadId;
  final String title;

  /// A message ready to send (B-140: "we are waiting for Aisha in class").
  final String? draft;

  /// The learner, so staff see the family's time in the header (B-124).
  final String? studentId;

  /// The other staff member in the chat, e.g. "Sana (QC)".
  final String? staff;

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  late final _input = TextEditingController(text: widget.draft);
  // Kept in fields: `ref` must not be used in dispose().
  late final ChatRepository _repo = ref.read(chatRepositoryProvider);
  StreamSubscription<List<ChatMessage>>? _sub;
  bool _sending = false;

  /// The last list shown. R5-12: kept when the live stream fails, so the
  /// saved messages stay on screen offline.
  List<ChatMessage>? _messages;
  Object? _error;
  bool _offline = false;

  @override
  void initState() {
    super.initState();
    _markRead();
    _sub = _repo.messages(widget.threadId).listen(
      (list) {
        if (!mounted) return;
        setState(() {
          _messages = list;
          _error = null;
          _offline = false;
        });
      },
      onError: (Object e, StackTrace s) {
        reportError(e, s, where: 'chatMessages');
        if (!mounted) return;
        setState(() {
          if (_messages == null) {
            _error = e;
          } else {
            _offline = true;
          }
        });
      },
    );
  }

  /// R5-12: never awaited, and its errors never reach the screen.
  void _markRead() {
    try {
      unawaited(_repo.markRead(widget.threadId).catchError((Object e, StackTrace s) => reportError(e, s, where: 'markRead')));
    } catch (e, s) {
      reportError(e, s, where: 'markRead');
    }
  }

  @override
  void dispose() {
    _markRead();
    _sub?.cancel();
    _input.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final body = _input.text.trim();
    if (body.isEmpty) return;
    setState(() => _sending = true);
    try {
      await _repo.send(widget.threadId, body);
      _input.clear();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text('Not sent. ${friendlyError(e)}')));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  bool get _staffViewer {
    final role = ref.read(sessionProvider)?.role;
    return role == AppRole.teacher || role == AppRole.qc;
  }

  /// "Aisha" over "Family · Aisha · Sana (QC) · 9:14 PM in London".
  Widget _header(BuildContext context) {
    final id = widget.studentId;
    if (id == null) return Text(widget.title);
    final zone = ref.watch(homeZonesProvider(zoneKey([id]))).value?[id];
    final line = [
      'Family · ${widget.title}',
      ?widget.staff,
      ?familyNowIn(zone, clock.now()),
    ].join(' · ');
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      Text(line, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    const time = Fmt(whenLabel);
    return Scaffold(
      appBar: AppBar(title: _header(context), actions: [
        // B-026: from the chat menu (always on).
        PopupMenuButton<String>(
          tooltip: 'More',
          onSelected: (_) => ReportConcernScreen.open(context,
              studentId: widget.studentId, learnerName: widget.title, source: 'chat', extra: {'thread_id': widget.threadId}),
          itemBuilder: (_) => const [PopupMenuItem(value: 'concern', child: Text('Report a concern'))],
        ),
      ]),
      body: Column(children: [
        Expanded(
          child: Builder(builder: (context) {
            final error = _error;
            if (error != null) return Center(child: Text('Could not load messages. ${LoadError.reason(error)}'));
            final shown = _messages;
            if (shown == null) return const Center(child: CircularProgressIndicator());
            final messages = shown.reversed.toList();
            if (messages.isEmpty) return const Center(child: Text('Say assalamu alaikum 👋'));
            return ListView.builder(
              reverse: true,
              padding: const EdgeInsets.all(12),
              itemCount: messages.length,
              itemBuilder: (context, i) {
                final m = messages[i];
                final mine = m.senderName == 'You';
                return Align(
                  alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
                  child: Container(
                    margin: const EdgeInsets.symmetric(vertical: 4),
                    padding: const EdgeInsets.all(12),
                    constraints: const BoxConstraints(maxWidth: 320),
                    decoration: BoxDecoration(
                      color: mine ? scheme.primaryContainer : scheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      if (!mine) Text(m.senderName, style: Theme.of(context).textTheme.labelMedium),
                      Text(m.body),
                      const SizedBox(height: 2),
                      Text(time.format(m.createdAt.toLocal()), style: Theme.of(context).textTheme.labelSmall),
                    ]),
                  ),
                );
              },
            );
          }),
        ),
        // R5-12: the live chat failed after the saved messages were shown.
        if (_offline)
          Padding(
            key: const ValueKey('chat-offline'),
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Text('Offline. Showing saved messages.',
                maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodySmall),
          ),
        // B-244: quick replies for the Teacher and the QC.
        if (_staffViewer)
          SingleChildScrollView(
            key: const ValueKey('quick-replies'),
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
            child: Row(children: [
              for (final q in staffQuickReplies)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ActionChip(
                    label: Text(q),
                    onPressed: () => setState(() {
                      _input.text = q.endsWith('…') ? q.substring(0, q.length - 1) : q;
                      _input.selection = TextSelection.collapsed(offset: _input.text.length);
                    }),
                  ),
                ),
            ]),
          ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 8, 8),
            child: Row(children: [
              Expanded(
                child: TextField(
                  controller: _input,
                  minLines: 1,
                  maxLines: 4,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(hintText: 'Write a message'),
                ),
              ),
              IconButton(
                tooltip: 'Send',
                icon: const Icon(Icons.send),
                onPressed: _sending ? null : _send,
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}

/// B-244: ready messages for staff; "…" means the staff finish the line.
const staffQuickReplies = ['Class is starting, please join', 'Running 5 minutes late', 'Please revise page …'];
