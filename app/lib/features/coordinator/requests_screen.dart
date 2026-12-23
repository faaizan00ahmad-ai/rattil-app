import 'package:rattil/core/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/live_data.dart';
import '../../data/account_repository.dart';
import '../../shared/request_inbox.dart';
import 'slots_overdue_screens.dart';
import '../../shared/async_view.dart';

/// Makeup classes to book, then every request.
class CoordinatorRequestsScreen extends ConsumerWidget {
  const CoordinatorRequestsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final credits = ref.watch(makeupCreditsProvider);
    // B-156: new requests show without a pull.
    ref.listen(liveTickProvider('requests'), (_, _) => ref.invalidate(makeupCreditsProvider));
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: Wrap(spacing: 8, runSpacing: 8, children: [
          ActionChip(
            avatar: const Icon(Icons.grid_view, size: 18),
            label: const Text('Free slots'),
            onPressed: () => _push(context, 'Free slots', const SlotsScreen()),
          ),
          ActionChip(
            avatar: const Icon(Icons.warning_amber_outlined, size: 18),
            label: const Text('Overdue families'),
            onPressed: () => _push(context, 'Overdue families', const OverdueScreen()),
          ),
        ]),
      ),
      credits.when(
        loading: () => const LinearProgressIndicator(),
        error: (e, _) => Padding(padding: const EdgeInsets.all(12), child: Text('Could not load makeups. ${friendlyError(e)}')),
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

  static void _push(BuildContext context, String title, Widget body) => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => Scaffold(appBar: AppBar(title: Text(title)), body: body)));

  Future<void> _book(BuildContext context, WidgetRef ref, MakeupCredit c) async {
    final messenger = ScaffoldMessenger.of(context);
    final now = clock.now();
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
