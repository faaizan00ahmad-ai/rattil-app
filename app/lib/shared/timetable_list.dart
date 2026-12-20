import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../core/domain.dart';
import '../data/classes_repository.dart';

/// The next four weeks of classes, grouped by day, in local time.
class TimetableList extends ConsumerWidget {
  const TimetableList({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final classes = ref.watch(upcomingClassesProvider);
    final day = DateFormat('EEEE d MMMM');
    final time = DateFormat.jm();
    return RefreshIndicator(
      onRefresh: () => ref.refresh(upcomingClassesProvider.future),
      child: classes.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ListView(children: [Padding(padding: const EdgeInsets.all(24), child: Text('Could not load the timetable: $e'))]),
        data: (items) {
          if (items.isEmpty) {
            return ListView(children: const [
              Padding(
                padding: EdgeInsets.all(24),
                child: Text('No classes yet. Classes appear here once a coordinator confirms your learner\'s team and time.'),
              ),
            ]);
          }
          final children = <Widget>[];
          String? lastDay;
          for (final c in items) {
            final local = c.startsAt.toLocal();
            final label = day.format(local);
            if (label != lastDay) {
              children.add(Padding(
                padding: const EdgeInsets.fromLTRB(16, 20, 16, 6),
                child: Text(label, style: Theme.of(context).textTheme.titleSmall),
              ));
              lastDay = label;
            }
            children.add(ListTile(
              leading: SizedBox(width: 72, child: Text(time.format(local))),
              title: Text(c.studentName),
              subtitle: Text(courseLabel(c.course)),
              trailing: c.status == 'assessment' ? const Chip(label: Text('Assessment')) : null,
            ));
          }
          return ListView(padding: const EdgeInsets.only(bottom: 24), children: children);
        },
      ),
    );
  }
}
