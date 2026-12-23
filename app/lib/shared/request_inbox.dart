import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../data/account_repository.dart';
import 'text_dialog.dart';
import 'async_view.dart';

const _statusLabels = {
  'open': 'Open',
  'in_progress': 'In progress',
  'resolved': 'Resolved',
  'escalated': 'Escalated',
  'rejected': 'Rejected',
};

/// Complaints and other requests for QC and office staff to handle.
class RequestInbox extends ConsumerWidget {
  const RequestInbox({super.key, this.type, this.excludeType, this.emptyText});
  final String? type;
  final String? excludeType;

  /// The line when there are no requests (default: none from families).
  final String? emptyText;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final requests = ref.watch(requestsProvider(type));
    final date = DateFormat('d MMM, h:mm a');
    return RefreshIndicator(
      onRefresh: () => ref.refresh(requestsProvider(type).future),
      child: requests.whenData((all) => [for (final r in all) if (r.type != excludeType) r]).when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ListView(children: [Padding(padding: const EdgeInsets.all(24), child: Text('Could not load. ${friendlyError(e)}'))]),
        data: (items) => items.isEmpty
            ? ListView(children: [
                Padding(padding: const EdgeInsets.all(24), child: Text(emptyText ?? 'No requests from families right now.')),
              ])
            : ListView.builder(
                padding: const EdgeInsets.all(12),
                itemCount: items.length,
                itemBuilder: (context, i) {
                  final r = items[i];
                  final open = r.status == 'open' || r.status == 'in_progress' || r.status == 'escalated';
                  return Card(
                    child: ListTile(
                      leading: Icon(open ? Icons.report_outlined : Icons.check_circle_outline),
                      title: Text('${r.studentName ?? 'Family'} · ${_statusLabels[r.status] ?? r.status}'),
                      subtitle: Text([
                        r.details ?? r.type,
                        if (r.resolution != null) 'Reply: ${r.resolution}',
                        date.format(r.createdAt.toLocal()),
                      ].join('\n')),
                      isThreeLine: true,
                      onTap: open ? () => _handle(context, ref, r) : null,
                    ),
                  );
                },
              ),
      ),
    );
  }

  Future<void> _handle(BuildContext context, WidgetRef ref, RequestItem r) async {
    final messenger = ScaffoldMessenger.of(context);
    final result = await showTextDialog<String>(
      context,
      title: 'Reply about ${r.studentName ?? 'this family'}',
      message: r.details,
      label: 'Reply to the family',
      actions: const [('Escalate', 'escalated'), ('Resolve', 'resolved')],
    );
    if (result == null) return;
    final (status, reply) = result;
    try {
      await ref.read(accountRepositoryProvider).handleRequest(r.id, status, reply);
      ref.invalidate(requestsProvider);
      showMessage(messenger, status == 'resolved' ? 'Resolved. The family is told.' : 'Escalated to the office.');
    } catch (e) {
      showMessage(messenger, 'Could not update. ${friendlyError(e)}');
    }
  }
}
