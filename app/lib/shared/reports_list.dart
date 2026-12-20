import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../core/domain.dart';
import '../data/reports_repository.dart';

const _markLabels = {'present': 'Present', 'late': 'Late', 'absent': 'Absent', 'excused': 'Excused'};

/// Recent class reports. Parents see sent reports; staff also see drafts.
class ReportsList extends ConsumerWidget {
  const ReportsList({super.key, required this.forParent});
  final bool forParent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reports = ref.watch(recentReportsProvider(forParent));
    final date = DateFormat('EEE d MMM');
    return RefreshIndicator(
      onRefresh: () => ref.refresh(recentReportsProvider(forParent).future),
      child: reports.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ListView(children: [Padding(padding: const EdgeInsets.all(24), child: Text('Could not load reports: $e'))]),
        data: (items) => items.isEmpty
            ? ListView(children: const [Padding(padding: EdgeInsets.all(24), child: Text('No reports yet. A report arrives here after each class.'))])
            : ListView.builder(
                padding: const EdgeInsets.all(12),
                itemCount: items.length,
                itemBuilder: (context, i) {
                  final r = items[i];
                  final unread = forParent && r.readAt == null;
                  return Card(
                    child: ListTile(
                      leading: Icon(unread ? Icons.mark_email_unread_outlined : Icons.description_outlined),
                      title: Text('${r.studentName} · ${date.format(r.startsAt.toLocal())}',
                          style: unread ? const TextStyle(fontWeight: FontWeight.bold) : null),
                      subtitle: Text([
                        _markLabels[r.studentMark] ?? 'Attendance not marked',
                        r.covered ?? courseLabel(r.course),
                        if (!forParent) r.isSent ? 'Sent' : 'Draft',
                      ].join(' · ')),
                      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                        builder: (_) => ReportDetailScreen(sessionId: r.sessionId, forParent: forParent),
                      )),
                    ),
                  );
                },
              ),
      ),
    );
  }
}

class ReportDetailScreen extends ConsumerStatefulWidget {
  const ReportDetailScreen({super.key, required this.sessionId, required this.forParent});
  final String sessionId;
  final bool forParent;

  @override
  ConsumerState<ReportDetailScreen> createState() => _ReportDetailScreenState();
}

class _ReportDetailScreenState extends ConsumerState<ReportDetailScreen> {
  @override
  void initState() {
    super.initState();
    if (widget.forParent) {
      Future.microtask(() async {
        await ref.read(reportsRepositoryProvider).markRead(widget.sessionId);
        ref.invalidate(recentReportsProvider(true));
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final report = ref.watch(reportProvider(widget.sessionId));
    final text = Theme.of(context).textTheme;
    Widget section(String title, String? body) => body == null || body.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: text.titleSmall),
              const SizedBox(height: 4),
              Text(body, style: text.bodyLarge),
            ]),
          );
    return Scaffold(
      appBar: AppBar(title: const Text('Daily report')),
      body: report.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Could not load: $e')),
        data: (r) => ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(r.studentName, style: text.headlineSmall),
            Text('${DateFormat('EEEE d MMMM, h:mm a').format(r.startsAt.toLocal())} · ${courseLabel(r.course)}'),
            const SizedBox(height: 20),
            section('Attendance', [
              _markLabels[r.studentMark] ?? 'Not marked',
              if (r.minutesTaught != null) '${r.minutesTaught} minutes taught',
            ].join(' · ')),
            section('What was covered', r.covered),
            section('To revise', r.mistakes),
            section('Homework', r.homework),
            section('From the QC', r.qcNotes),
          ],
        ),
      ),
    );
  }
}
