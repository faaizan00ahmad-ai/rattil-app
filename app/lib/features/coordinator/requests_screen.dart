import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../data/account_repository.dart';
import '../../shared/request_inbox.dart';

/// Makeup classes to book, then every request.
class CoordinatorRequestsScreen extends ConsumerWidget {
  const CoordinatorRequestsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final credits = ref.watch(makeupCreditsProvider);
    return Column(children: [
      credits.when(
        loading: () => const LinearProgressIndicator(),
        error: (e, _) => Padding(padding: const EdgeInsets.all(12), child: Text('Could not load makeups: $e')),
        data: (items) => items.isEmpty
            ? const SizedBox.shrink()
            : Card(
                margin: const EdgeInsets.all(12),
                child: Column(children: [
                  ListTile(title: Text('${items.length} makeup ${items.length == 1 ? 'class' : 'classes'} to book')),
                  for (final c in items)
                    ListTile(
                      title: Text(c.studentName),
                      subtitle: Text('Use by ${DateFormat('d MMM').format(c.expiresAt.toLocal())}'),
                      trailing: FilledButton(onPressed: () => _book(context, ref, c), child: const Text('Book')),
                    ),
                ]),
              ),
      ),
      // Complaints have their own tab, with levels and deadlines.
      const Expanded(child: RequestInbox(excludeType: 'complaint')),
    ]);
  }

  Future<void> _book(BuildContext context, WidgetRef ref, MakeupCredit c) async {
    final messenger = ScaffoldMessenger.of(context);
    final now = DateTime.now();
    final day = await showDatePicker(context: context, firstDate: now, lastDate: c.expiresAt.toLocal(), initialDate: now);
    if (day == null || !context.mounted) return;
    final time = await showTimePicker(context: context, initialTime: const TimeOfDay(hour: 17, minute: 0));
    if (time == null) return;
    final start = DateTime(day.year, day.month, day.day, time.hour, time.minute);
    try {
      await ref.read(accountRepositoryProvider).bookMakeup(c.id, start);
      ref.invalidate(makeupCreditsProvider);
      messenger.showSnackBar(SnackBar(content: Text('Makeup booked for ${c.studentName}.')));
    } on PostgrestException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message.contains('overlap') ? 'The team is busy then. Pick another time.' : e.message)));
    }
  }
}
