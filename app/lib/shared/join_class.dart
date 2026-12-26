import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'dart:async';

import '../core/clock.dart';
import '../core/roles.dart';
import '../core/session.dart';
import '../data/class_flow_repository.dart';
import '../data/class_item.dart';
import '../data/class_link_repository.dart';
import '../data/reports_repository.dart';
import '../data/teacher_repository.dart';
import '../features/class_room/class_room_screen.dart';
import 'text_dialog.dart';

/// The Join class button for the Teacher, learner, parent and office.
/// Opens the Google Meet link the QC pasted (in the Meet app, or Chrome), or
/// says the class will start soon if there is no link yet.
Future<void> joinClass(BuildContext context, ClassItem item) async {
  final container = ProviderScope.containerOf(context);
  final messenger = ScaffoldMessenger.of(context);
  final ClassLink link;
  try {
    link = await container.read(classLinkRepositoryProvider).info(item.id);
  } on PostgrestException catch (e) {
    showMessage(messenger, userMessage(e));
    return;
  } catch (e) {
    showMessage(messenger, 'Could not open the class. Check your connection and try again.');
    return;
  }
  if (!context.mounted) return;
  // The learner's own class reads in the second person.
  final own = container.read(sessionProvider)?.role == AppRole.learner;

  // Record the join (the Teacher's and learner's side of attendance).
  Future<void> checkIn() async {
    try {
      await container.read(checkInRepositoryProvider).checkIn(item.id).timeout(const Duration(seconds: 3));
      container.invalidate(checkInsProvider(item.id));
      container.invalidate(classLinkProvider(item.id));
    } catch (_) {}
  }

  if (!link.isMeet) {
    // In-app video: the room opens 10 minutes before the start, or as soon
    // as the QC starts it.
    if (!link.canJoin) {
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          icon: const Icon(Icons.hourglass_top),
          title: const Text('Not open yet'),
          content: Text(
            '${own ? 'Your' : '${item.studentName}\'s'} class room opens 10 minutes before the start, '
            'or as soon as the QC starts the class.',
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
        ),
      );
      return;
    }
    await checkIn();
    if (!context.mounted) return;
    ClassRoomScreen.open(context, item);
    return;
  }
  final url = link.meetUrl;
  if (url == null && container.read(sessionProvider)?.role == AppRole.teacher) {
    // B-131: the Teacher waits here; the meeting opens when the QC starts it.
    String qc = 'The QC';
    try {
      qc = (await container.read(reportProvider(item.id).future).timeout(const Duration(seconds: 3))).qcName ?? qc;
    } catch (_) {}
    if (!context.mounted) return;
    final started = await showDialog<bool>(
      context: context,
      builder: (_) => TeacherWaitingDialog(item: item, qcName: qc),
    );
    if (started == true && context.mounted) await joinClass(context, item);
    return;
  }
  if (url == null) {
    // R5-6: Join is disabled until the QC starts the class, so this shows
    // only if someone still reaches it (from the Timetable sheet, say).
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        icon: const Icon(Icons.hourglass_top),
        title: const Text('Not started yet'),
        content: Text(own
            ? 'Your class starts soon. The Join class button works as soon as your QC opens the class.'
            : '${item.studentName.split(' ').first}\'s class starts soon. '
                'The Join class button works as soon as the QC opens the class.'),
        actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('OK'))],
      ),
    );
    return;
  }
  await checkIn();
  // externalApplication: Android opens the Google Meet app if installed,
  // otherwise Chrome.
  if (!await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication)) {
    showMessage(messenger, 'Could not open Google Meet. Install the Google Meet app or Chrome.');
  }
}

/// How often the Teacher's waiting dialog checks whether the QC started.
const teacherWaitPoll = Duration(seconds: 10);

/// B-131: "Sana hasn't started Aisha's class yet." The dialog checks every
/// 10 seconds and closes with true once the QC starts the class; from the
/// start time the Teacher can remind the QC.
class TeacherWaitingDialog extends ConsumerStatefulWidget {
  const TeacherWaitingDialog({super.key, required this.item, required this.qcName});
  final ClassItem item;
  final String qcName;

  @override
  ConsumerState<TeacherWaitingDialog> createState() => _TeacherWaitingDialogState();
}

class _TeacherWaitingDialogState extends ConsumerState<TeacherWaitingDialog> {
  Timer? _poll;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _poll = Timer.periodic(teacherWaitPoll, (_) => _check());
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _check() async {
    if (_checking) return;
    _checking = true;
    try {
      final link = await ref.read(classLinkRepositoryProvider).info(widget.item.id);
      if (mounted && (link.meetUrl != null || (!link.isMeet && link.canJoin))) Navigator.of(context).pop(true);
    } catch (_) {
      // Offline for a moment: try again at the next tick.
    } finally {
      _checking = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final qc = widget.qcName;
    final canRemind = !clock.now().toUtc().isBefore(widget.item.startsAt);
    return AlertDialog(
      icon: const Icon(Icons.hourglass_top),
      title: const Text('Please wait'),
      content: Text('$qc hasn\'t started ${widget.item.studentName}\'s class yet. '
          'We\'ll open it as soon as $qc does.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Close')),
        if (canRemind)
          FilledButton(
            onPressed: () => remindQcToStart(context, ref, widget.item, qc),
            child: Text('Remind $qc', maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
      ],
    );
  }
}

/// The Teacher reminds the QC to start [item] (at most once every 5 minutes).
Future<void> remindQcToStart(BuildContext context, WidgetRef ref, ClassItem item, String qcName) async {
  final messenger = ScaffoldMessenger.of(context);
  try {
    final sent = await ref.read(classFlowRepositoryProvider).remindQc(item);
    showMessage(messenger, sent ? 'Reminder sent to $qcName.' : 'You reminded $qcName less than 5 minutes ago.');
  } on PostgrestException catch (e) {
    showMessage(messenger, userMessage(e));
  } on StateError catch (e) {
    showMessage(messenger, userMessage(e));
  } catch (e) {
    showMessage(messenger, 'Could not send the reminder. Check your connection and try again.');
  }
}
