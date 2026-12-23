import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/roles.dart';
import '../core/session.dart';
import '../core/shift.dart';
import '../data/chat_repository.dart';
import '../data/class_item.dart';
import '../data/classes_repository.dart';
import '../data/notifications_repository.dart';
import '../data/sample_data.dart';
import 'chat_screens.dart';
import 'class_actions.dart';
import 'complaints_screen.dart';
import 'reports_list.dart';
import 'async_view.dart';
import 'role_shell.dart' show shellTabRequestProvider;
import '../features/qc/qc_inbox_screen.dart';
import '../core/formats.dart';

/// The tabs a notice opens, by kind: the first one the person has is used.
List<String> tabsForNotice(String kind) => switch (kind) {
      'class_reminder' || 'reminder' || 'class_link' || 'allotment' || 'teacher_waiting' || 'remarks_missing' || 'teacher_not_joined' ||
      'late_start' =>
        const ['Today', 'Home', 'Classes', 'Timetable'],
      // B-158: a cancelled or moved class opens the Timetable, where it stays.
      'class_cancelled' || 'time_change' || 'makeup_booked' => const ['Timetable', 'Today', 'Home'],
      'report' || 'daily_report' || 'weekly_report' || 'assessment' => const ['Reports', 'Progress', 'Today', 'Home'],
      'homework' => const ['Homework', 'Reports', 'Today'],
      'billing' || 'refund' || 'consent_withdrawn' => const ['Account', 'Overview', 'Settings'],
      'chat' => const ['Messages', 'Inbox'],
      'complaint' || 'request' || 'request_update' => const ['Complaints', 'Requests', 'Account', 'Inbox'],
      'attendance_submitted' => const ['Payroll', 'Team'],
      'scholar_question' || 'scholar_answer' => const ['Questions'],
      'scholar_call' => const ['Calls'],
      _ => const [],
    };

/// Every notice the server sent: class reminders, reports, payments, chat.
class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const NotificationsScreen()));

  static IconData iconFor(String kind) => switch (kind) {
        'class_reminder' || 'reminder' => Icons.alarm,
        'class_cancelled' => Icons.event_busy,
        'time_change' || 'makeup_booked' => Icons.event_repeat,
        'report' => Icons.fact_check_outlined,
        'billing' => Icons.credit_card,
        'chat' => Icons.chat_bubble_outline,
        'request' => Icons.inbox_outlined,
        _ => Icons.notifications_none,
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
        appBar: AppBar(title: const Text('Notifications'), actions: [
          TextButton(
            onPressed: () async {
              await ref.read(notificationsRepositoryProvider).markAllRead();
              ref.invalidate(notificationsProvider);
            },
            child: const Text('Mark all read'),
          ),
        ]),
        body: AsyncView(
          value: ref.watch(notificationsProvider),
          onRetry: () => ref.invalidate(notificationsProvider),
          builder: (items) => RefreshIndicator(
            onRefresh: () => ref.refresh(notificationsProvider.future),
            child: items.isEmpty
                ? ListView(children: const [
                    ListTile(
                      leading: Icon(Icons.notifications_none),
                      title: Text('No notifications yet'),
                      subtitle: Text('Class reminders, reports and messages from the academy show here.'),
                    ),
                  ])
                : ListView.separated(
                    itemCount: items.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, i) {
                      final n = items[i];
                      return ListTile(
                        leading: Icon(iconFor(n.kind)),
                        title: Text(noticeText(n.title), style: TextStyle(fontWeight: n.read ? FontWeight.normal : FontWeight.w600)),
                        subtitle: Text(noticeText(n.body)),
                        trailing: Text(whenLabel(n.createdAt.toLocal()), style: Theme.of(context).textTheme.bodySmall),
                        // Opens the screen the notice is about (and marks it read).
                        onTap: () => openNotice(context, ref, n),
                      );
                    },
                  ),
          ),
        ),
      );
}

/// B-153: marks [n] read and opens what it is about: the report, the chat,
/// the complaint, or the class (its tab, then the class's sheet); otherwise
/// the tab for its kind.
Future<void> openNotice(BuildContext context, WidgetRef ref, AppNotification n) async {
  final navigator = Navigator.of(context);
  if (!n.read) {
    await ref.read(notificationsRepositoryProvider).markRead(n.id);
    ref.invalidate(notificationsProvider);
  }
  final role = ref.read(sessionProvider)?.role;
  final family = role == AppRole.parent || role == AppRole.learner;
  final sid = n.sessionId;
  const reportKinds = {'report', 'daily_report'};
  // The report itself, for the family it was sent to.
  if (reportKinds.contains(n.kind) && sid != null && family) {
    await navigator.push(MaterialPageRoute<void>(builder: (_) => ReportDetailScreen(sessionId: sid, forParent: role == AppRole.parent)));
    return;
  }
  // The chat thread.
  if (n.kind == 'chat' && n.threadId != null) {
    final name = n.title.startsWith(_chatPrefix) ? n.title.substring(_chatPrefix.length) : 'Messages';
    await navigator.push(MaterialPageRoute<void>(builder: (_) => ChatScreen(threadId: n.threadId!, title: name)));
    ref.invalidate(chatInboxProvider);
    return;
  }
  // The complaint.
  if (n.kind == 'complaint' && n.requestId != null) {
    await navigator.push(MaterialPageRoute<void>(
        builder: (_) => ComplaintDetailScreen(complaintId: n.requestId!, forFamily: role == AppRole.parent)));
    return;
  }
  final tabs = tabsForNotice(n.kind);
  if (tabs.isEmpty) return;
  // B-104: the QC's Inbox opens on the right part.
  if (n.kind == 'chat') ref.read(inboxPartProvider.notifier).open(InboxPart.messages);
  if (tabs.contains('Complaints')) ref.read(inboxPartProvider.notifier).open(InboxPart.complaints);
  // A class notice also opens that class's sheet on top of its tab.
  final item = sid == null || !tabs.contains('Today') ? null : findLoadedClass(ref, sid);
  ref.read(shellTabRequestProvider.notifier).open(tabs);
  navigator.pop();
  if (item != null && navigator.mounted) await openClassActions(navigator.context, item);
}

const _chatPrefix = 'New message about ';

/// A class by id from the lists already loaded (tonight's shift, today, the
/// last shift), or in demo mode from the sample data.
ClassItem? findLoadedClass(WidgetRef ref, String id) {
  final shift = shiftAt();
  for (final list in [
    ref.read(shiftClassesProvider(shift)).value,
    ref.read(previousShiftClassesProvider(shift)).value,
    ref.read(todayClassesProvider).value,
  ]) {
    for (final c in list ?? const <ClassItem>[]) {
      if (c.id == id) return c;
    }
  }
  return (ref.read(sessionProvider)?.demo ?? false) ? SampleData.find(id) : null;
}
