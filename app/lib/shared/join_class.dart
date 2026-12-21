import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/class_item.dart';
import '../data/class_link_repository.dart';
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
    showMessage(messenger, e.message);
    return;
  } catch (e) {
    showMessage(messenger, 'Could not open the class. Check your connection and try again.');
    return;
  }
  if (!context.mounted) return;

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
          title: const Text('Please wait'),
          content: Text(
            '${item.studentName}\'s class room opens 10 minutes before the start, '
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
  if (url == null) {
    final again = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        icon: const Icon(Icons.hourglass_top),
        title: const Text('Please wait'),
        content: Text(
          '${item.studentName}\'s class will be started soon. '
          'The Join class button opens it as soon as the QC starts the meeting.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('OK')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Check again')),
        ],
      ),
    );
    if (again == true && context.mounted) await joinClass(context, item);
    return;
  }
  await checkIn();
  // externalApplication: Android opens the Google Meet app if installed,
  // otherwise Chrome.
  if (!await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication)) {
    showMessage(messenger, 'Could not open Google Meet. Install the Google Meet app or Chrome.');
  }
}
