import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/formats.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/live_data.dart';
import '../../core/office_time.dart';
import '../../data/coordinator_repository.dart';
import '../../shared/text_dialog.dart' show showMessage;
import '../../data/account_repository.dart';
import '../../shared/request_inbox.dart';
import 'slots_overdue_screens.dart';
import '../../core/theme.dart' show RattilColors;
import '../../data/admin_repository.dart' show overdueProvider, dashboardProvider;
import '../office/oversight_screens.dart' show CountTile;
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
        // B-178: two tiles with their counts.
        child: Row(children: [
          Expanded(
            child: CountTile(
              key: const ValueKey('tile-overdue'),
              label: 'Overdue families',
              value: ref.watch(overdueProvider).value?.length ?? 0,
              color: (ref.watch(overdueProvider).value?.isNotEmpty ?? false) ? RattilColors.bad : null,
              onTap: () => _push(context, 'Overdue families', const OverdueScreen()),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: CountTile(
              key: const ValueKey('tile-slots'),
              label: 'Free slots',
              value: freeSlotsTotal(ref.watch(dashboardProvider).value),
              onTap: () => _push(context, 'Free slots', const SlotsScreen()),
            ),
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
                      subtitle: Text('Use by ${shortDate(c.expiresAt)}'),
                      trailing: FilledButton(onPressed: () => _book(context, ref, c), child: const Text('Book')),
                    ),
                ]),
              ),
      ),
      // Complaints have their own tab, with levels and deadlines.
      Expanded(
        child: RequestInbox(
          excludeType: 'complaint',
          emptyText: (credits.value ?? const []).isEmpty ? null : 'No other requests.',
        ),
      ),
    ]);
  }

  static void _push(BuildContext context, String title, Widget body) => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => Scaffold(appBar: AppBar(title: Text(title)), body: body)));

  /// B-173: the team's free slots before the use-by date, in the family's
  /// time and Pakistan time (B-125); one tap books.
  Future<void> _book(BuildContext context, WidgetRef ref, MakeupCredit c) async {
    final messenger = ScaffoldMessenger.of(context);
    final slot = await showModalBottomSheet<MakeupSlot>(
      context: context,
      isScrollControlled: true,
      builder: (_) => MakeupSlotsSheet(credit: c),
    );
    if (slot == null) return;
    try {
      await ref.read(accountRepositoryProvider).bookMakeup(c.id, slot.startsAt);
      ref.invalidate(makeupCreditsProvider);
      showMessage(messenger, 'Makeup booked for ${c.studentName}: ${familyDay(slot.startsAt, slot.timezone)}. '
          'The family and the team are told.');
    } on PostgrestException catch (e) {
      showMessage(messenger, e.message.contains('overlap') ? 'The team is busy then. Pick another time.' : e.message);
    } on StateError catch (e) {
      showMessage(messenger, e.message);
    } catch (e) {
      showMessage(messenger, 'Could not book. ${friendlyError(e)}');
    }
  }
}

/// The free slots for one makeup credit (B-173).
class MakeupSlotsSheet extends ConsumerWidget {
  const MakeupSlotsSheet({super.key, required this.credit});
  final MakeupCredit credit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final slots = ref.watch(makeupSlotsProvider(credit));
    final first = ref.watch(officeTimeFirstProvider);
    final text = Theme.of(context).textTheme;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 4),
            child: Text('Book ${credit.studentName}\'s makeup', style: text.titleLarge),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text('The team\'s free times before ${shortDate(credit.expiresAt)}, '
                'Monday to Friday in the family\'s time. Tap one to book.'),
          ),
          Flexible(
            child: AsyncView(
              value: slots,
              onRetry: () => ref.invalidate(makeupSlotsProvider(credit)),
              builder: (items) => items.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(20),
                      child: Text('The team has no free time before the use-by date. Ask the Admin about extending it.'),
                    )
                  : ListView(shrinkWrap: true, children: [
                      for (final s in items)
                        ListTile(
                          leading: const Icon(Icons.event_available_outlined),
                          title: Text(makeupSlotLabel(s.startsAt, s.timezone, first: first)),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => Navigator.pop(context, s),
                        ),
                    ]),
            ),
          ),
        ]),
      ),
    );
  }
}
