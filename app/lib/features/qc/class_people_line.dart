import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../data/class_item.dart';
import '../../data/teacher_repository.dart';

/// B-132: "Teacher: accepted · joined 2:06" and "Learner joined 2:07".
class ClassPeopleLine extends ConsumerWidget {
  const ClassPeopleLine({super.key, required this.item});
  final ClassItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accepted = ref.watch(acceptedAtProvider(item.id)).value;
    final (teacherJoined, learnerJoined) = joinTimes(ref.watch(checkInsProvider(item.id)).value ?? const []);
    final hm = DateFormat.jm();
    final teacher = accepted == null
        ? 'Teacher: not accepted'
        : 'Teacher: accepted · ${teacherJoined == null ? 'not joined' : 'joined ${hm.format(teacherJoined.toLocal())}'}';
    final learner = learnerJoined == null ? 'Learner not joined' : 'Learner joined ${hm.format(learnerJoined.toLocal())}';
    final small = Theme.of(context).textTheme.bodySmall;
    Widget part(String label, bool ok) => Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(ok ? Icons.check_circle : Icons.radio_button_unchecked, size: 14, color: ok ? RattilColors.good : RattilColors.ink2),
          const SizedBox(width: 3),
          Flexible(child: Text(label, style: small?.copyWith(color: ok ? RattilColors.ink : RattilColors.ink2))),
        ]);
    return Wrap(spacing: 10, runSpacing: 2, children: [
      part(teacher, accepted != null && teacherJoined != null),
      part(learner, learnerJoined != null),
    ]);
  }
}
