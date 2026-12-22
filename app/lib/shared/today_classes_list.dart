import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../data/class_item.dart';
import '../core/domain.dart';
import '../data/classes_repository.dart';

/// Today's classes in the user's local time, with one action per card
/// (Join for parents, Start for teachers, Report for QC).
class TodayClassesList extends ConsumerWidget {
  const TodayClassesList({
    super.key,
    required this.actionLabel,
    this.onAction,
    this.secondaryLabel,
    this.onSecondary,
    this.empty,
  });
  final String actionLabel;
  final void Function(BuildContext context, ClassItem item)? onAction;

  /// Optional second button, e.g. the Teacher's lesson log next to Join.
  final String? secondaryLabel;
  final void Function(BuildContext context, ClassItem item)? onSecondary;

  /// Shown instead of "No classes today" (a family waiting for a team).
  final Widget? empty;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final classes = ref.watch(todayClassesProvider);
    final time = DateFormat.jm();
    return RefreshIndicator(
      onRefresh: () => ref.refresh(todayClassesProvider.future),
      child: classes.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => ListView(children: [Padding(padding: const EdgeInsets.all(24), child: Text('Could not load classes: $e'))]),
        data: (items) => items.isEmpty
            ? ListView(children: [empty ?? const Padding(padding: EdgeInsets.all(24), child: Text('No classes today'))])
            : ListView.separated(
                padding: const EdgeInsets.all(16),
                itemCount: items.length,
                separatorBuilder: (_, _) => const SizedBox(height: 12),
                itemBuilder: (context, i) {
                  final c = items[i];
                  return Card(
                    child: ListTile(
                      title: Text(c.studentName),
                      subtitle: Text('${courseLabel(c.course)} · ${time.format(c.startsAt.toLocal())} – ${time.format(c.endsAt.toLocal())}'),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        if (secondaryLabel != null) ...[
                          OutlinedButton(
                            onPressed: onSecondary == null ? null : () => onSecondary!(context, c),
                            child: Text(secondaryLabel!),
                          ),
                          const SizedBox(width: 8),
                        ],
                        FilledButton(
                          onPressed: onAction == null ? null : () => onAction!(context, c),
                          child: Text(actionLabel),
                        ),
                      ]),
                    ),
                  );
                },
              ),
      ),
    );
  }
}

