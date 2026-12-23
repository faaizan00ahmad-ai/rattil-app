import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/roles.dart';
import '../../core/theme.dart';
import '../../data/chat_repository.dart';
import '../../data/complaints_repository.dart';
import '../../data/modules_repository.dart';
import '../../shared/chat_screens.dart';
import '../../shared/complaints_screen.dart';

/// Which part of the QC's Inbox is open (a notice can pick it, B-104).
enum InboxPart { messages, complaints }

class InboxPartRequest extends Notifier<InboxPart?> {
  @override
  InboxPart? build() => null;
  void open(InboxPart part) => state = part;
}

final inboxPartProvider = NotifierProvider<InboxPartRequest, InboxPart?>(InboxPartRequest.new);

/// B-104: the QC's Messages and Complaints in one tab, each with its count
/// (unread messages, complaints to handle), so the QC has five tabs.
class QcInboxScreen extends ConsumerStatefulWidget {
  const QcInboxScreen({super.key});

  @override
  ConsumerState<QcInboxScreen> createState() => _QcInboxScreenState();
}

class _QcInboxScreenState extends ConsumerState<QcInboxScreen> {
  InboxPart? _part;

  @override
  Widget build(BuildContext context) {
    final access = ref.watch(moduleAccessProvider);
    final parts = [
      if (access.on('qc_messages')) InboxPart.messages,
      if (access.on('qc_complaints')) InboxPart.complaints,
    ];
    ref.listen(inboxPartProvider, (_, p) {
      if (p != null && parts.contains(p)) setState(() => _part = p);
    });
    if (parts.isEmpty) return const Center(child: Text('Nothing is switched on here.'));
    final part = parts.contains(_part ?? ref.read(inboxPartProvider)) ? (_part ?? ref.read(inboxPartProvider))! : parts.first;
    final unread = ref.watch(chatInboxProvider).value?.fold<int>(0, (s, c) => s + c.unread) ?? 0;
    final toHandle = ref.watch(complaintsProvider).value?.where((c) => c.canAct(AppRole.qc)).length ?? 0;
    String label(String name, int n) => n == 0 ? name : '$name ($n)';
    return Column(children: [
      if (parts.length > 1)
        Padding(
          padding: const EdgeInsets.fromLTRB(pageGutter, 10, pageGutter, 0),
          child: SizedBox(
            width: double.infinity,
            child: SegmentedButton<InboxPart>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: InboxPart.messages, label: Text(label('Messages', unread), key: const ValueKey('inbox-messages'))),
                ButtonSegment(value: InboxPart.complaints, label: Text(label('Complaints', toHandle), key: const ValueKey('inbox-complaints'))),
              ],
              selected: {part},
              onSelectionChanged: (s) => setState(() => _part = s.first),
            ),
          ),
        ),
      Expanded(child: part == InboxPart.messages ? const ChatInboxScreen() : const ComplaintsScreen()),
    ]);
  }
}
