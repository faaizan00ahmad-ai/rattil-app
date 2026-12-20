import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../data/notifications_repository.dart';
import 'async_view.dart';

/// Every notice the server sent: class reminders, reports, payments, chat.
class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const NotificationsScreen()));

  static IconData iconFor(String kind) => switch (kind) {
        'class_reminder' => Icons.alarm,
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
                ? ListView(children: const [ListTile(title: Text('Nothing yet'))])
                : ListView.separated(
                    itemCount: items.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, i) {
                      final n = items[i];
                      return ListTile(
                        leading: Icon(iconFor(n.kind)),
                        title: Text(n.title, style: TextStyle(fontWeight: n.read ? FontWeight.normal : FontWeight.bold)),
                        subtitle: Text(n.body),
                        trailing: Text(DateFormat('d MMM, HH:mm').format(n.createdAt.toLocal())),
                        onTap: n.read
                            ? null
                            : () async {
                                await ref.read(notificationsRepositoryProvider).markRead(n.id);
                                ref.invalidate(notificationsProvider);
                              },
                      );
                    },
                  ),
          ),
        ),
      );
}
