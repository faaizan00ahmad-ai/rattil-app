import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/domain.dart';
import '../../data/reports_repository.dart';

/// A Teacher's or QC's learners with their latest lesson.
class StudentsScreen extends ConsumerWidget {
  const StudentsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final students = ref.watch(studentProgressProvider);
    return RefreshIndicator(
      onRefresh: () => ref.refresh(studentProgressProvider.future),
      child: students.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ListView(children: [Padding(padding: const EdgeInsets.all(24), child: Text('Could not load learners: $e'))]),
        data: (items) => items.isEmpty
            ? ListView(children: const [Padding(padding: EdgeInsets.all(24), child: Text('No learners are allotted to your team yet.'))])
            : ListView.builder(
                padding: const EdgeInsets.all(12),
                itemCount: items.length,
                itemBuilder: (context, i) {
                  final s = items[i];
                  return Card(
                    child: ListTile(
                      title: Text(s.name),
                      subtitle: Text([
                        '${courseLabel(s.course)}${s.level == null ? '' : ' · ${s.level}'}',
                        if (s.lesson != null) 'Last: ${s.lesson}${s.toRef == null ? '' : ' (to ${s.toRef})'}'
                        else 'No lessons logged yet',
                        if (s.homework != null) 'Homework: ${s.homework}',
                        if (s.lastClassAt != null) DateFormat('EEE d MMM').format(s.lastClassAt!.toLocal()),
                      ].join('\n')),
                      isThreeLine: true,
                    ),
                  );
                },
              ),
      ),
    );
  }
}
