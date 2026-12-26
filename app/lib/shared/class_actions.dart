import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/clock.dart';
import '../core/domain.dart';
import '../core/formats.dart';
import '../core/roles.dart';
import '../core/session.dart';
import '../core/theme.dart';
import '../core/time_zones.dart';
import '../data/account_repository.dart';
import '../data/class_item.dart';
import '../data/classes_repository.dart';
import '../data/modules_repository.dart';
import '../data/reports_repository.dart';
import '../features/qc/attendance_sheet.dart';
import '../features/qc/start_class_sheet.dart';
import '../features/teacher/lesson_log_screen.dart';
import 'async_view.dart';
import 'join_class.dart';
import 'reports_list.dart';
import 'text_dialog.dart';

/// Hours of notice that turn a parent's cancellation into a makeup (docs/03).
const cancelNoticeHours = 12;


/// B-143: tapping a timetable class opens what can be done with it, by role:
/// families Join, Cancel this class and See report; the Teacher Join and
/// Remarks; the QC Start and Attendance.
Future<void> openClassActions(BuildContext context, ClassItem item) => showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => ClassActionsSheet(item: item),
    );

class ClassActionsSheet extends ConsumerWidget {
  const ClassActionsSheet({super.key, required this.item});
  final ClassItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final role = ref.watch(sessionProvider)?.role ?? AppRole.parent;
    final access = ref.watch(moduleAccessProvider);
    final now = clock.now();
    final staff = role == AppRole.teacher || role == AppRole.qc;
    final ended = !item.endsAt.isAfter(now);
    final joinOpen = !now.isBefore(item.startsAt.subtract(const Duration(minutes: 10))) && !ended;
    final off = item.notRunningLabel;
    final report = ref.watch(reportProvider(item.id)).value;
    final sent = report?.isSent ?? false;
    final canCancel = role == AppRole.parent && off == null && item.status != 'assessment' && item.startsAt.isAfter(now) && access.on('parent_cancel_class');
    final hoursAway = item.startsAt.difference(now).inMinutes / 60;
    void close() => Navigator.of(context).pop();
    // The actions run after the sheet closes, so they use what outlives it:
    // the provider container and the navigator's context under the sheet.
    final container = ProviderScope.containerOf(context, listen: false);
    final host = Navigator.of(context).context;

    final actions = <Widget>[
      if (off == null && (role == AppRole.parent || role == AppRole.learner || role == AppRole.teacher) && !ended)
        FilledButton.icon(
          onPressed: joinOpen
              ? () {
                  close();
                  joinClass(host, item);
                }
              : null,
          icon: const Icon(Icons.video_call),
          label: Text(joinOpen ? 'Join class' : 'Join opens at ${localTime(item.startsAt.subtract(const Duration(minutes: 10)))}'),
        ),
      if (role == AppRole.teacher && off == null && !now.isBefore(item.startsAt) && access.on('teacher_remarks'))
        OutlinedButton.icon(
          onPressed: () {
            close();
            LessonLogScreen.open(host, item);
          },
          icon: const Icon(Icons.edit_note),
          label: Text((report?.lesson ?? '').isEmpty ? 'Write remarks' : 'Edit remarks'),
        ),
      if (role == AppRole.qc && off == null && !ended)
        FilledButton.icon(
          onPressed: () {
            close();
            StartClassSheet.open(host, item);
          },
          icon: const Icon(Icons.video_call),
          label: const Text('Start class'),
        ),
      if (role == AppRole.qc && off == null && !now.isBefore(item.startsAt.subtract(const Duration(minutes: 15))))
        OutlinedButton.icon(
          onPressed: () {
            close();
            AttendanceSheet.open(host, item.id, item.studentName);
          },
          icon: const Icon(Icons.how_to_reg),
          label: const Text('Attendance'),
        ),
      if (!staff && sent)
        OutlinedButton.icon(
          onPressed: () {
            close();
            Navigator.of(host).push(MaterialPageRoute<void>(
                builder: (_) => ReportDetailScreen(sessionId: item.id, forParent: role == AppRole.parent)));
          },
          icon: const Icon(Icons.description_outlined),
          label: const Text('See report'),
        ),
      if (canCancel)
        TextButton.icon(
          // Red text: cancelling cannot be undone (B-311).
          style: TextButton.styleFrom(foregroundColor: RattilColors.bad),
          onPressed: () async {
            close();
            await cancelOneClass(host, container, item);
          },
          icon: const Icon(Icons.event_busy),
          label: const Text('Cancel this class'),
        ),
    ];

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(pageGutter, 0, pageGutter, 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(item.studentName, style: text.titleLarge),
          Text('${courseLabel(item.course)} · ${dayLabel(item.startsAt)}, ${localTime(item.startsAt)} to ${localTime(item.endsAt)}'),
          if (staff)
            if (familyLine(item.startsAt, item.homeZone) case final fam?) Text(fam, style: text.bodySmall),
          if (off != null) ...[const SizedBox(height: 8), Align(alignment: Alignment.centerLeft, child: StatusPill(off))],
          if (canCancel) ...[
            const SizedBox(height: 8),
            Text(
                hoursAway >= cancelNoticeHours
                    ? 'Cancel $cancelNoticeHours+ hours before for a makeup class (up to 2 a month).'
                    : 'Less than $cancelNoticeHours hours away: cancelling counts as taken, no makeup.',
                style: text.bodySmall),
          ],
          const SizedBox(height: 12),
          if (actions.isEmpty)
            Text(off != null ? 'This class will not run.' : ended ? 'This class has ended.' : 'Nothing to do yet.', style: text.bodyMedium)
          else
            for (final a in actions) Padding(padding: const EdgeInsets.only(bottom: 8), child: a),
        ]),
      ),
    );
  }
}

/// Cancels one class for a parent, saying first what happens (the 12-hour
/// rule), then what did happen. [context] and [container] must outlive the
/// class sheet (the navigator under it), as the sheet is closed by then.
Future<void> cancelOneClass(BuildContext context, ProviderContainer container, ClassItem item) async {
  final messenger = ScaffoldMessenger.of(context);
  final makeup = item.startsAt.difference(clock.now()) >= const Duration(hours: cancelNoticeHours);
  final sure = await confirmAction(
    context,
    title: 'Cancel ${item.studentName}\'s class on ${dateTime(item.startsAt)}?',
    message: makeup
        ? 'With $cancelNoticeHours+ hours\' notice a coordinator books a makeup (up to 2 a month).'
        : 'Less than $cancelNoticeHours hours away: it counts as taken, no makeup.',
    confirm: 'Cancel class',
    cancel: 'Keep the class',
    destructive: true,
  );
  if (!sure) return;
  try {
    final result = await container.read(accountRepositoryProvider).cancelClass(item.id, '');
    container.invalidate(upcomingClassesProvider);
    container.invalidate(todayClassesProvider);
    container.invalidate(weekClassesProvider);
    showMessage(
        messenger,
        result == 'makeup_credit'
            ? 'Class cancelled. A coordinator will book a makeup class.'
            : 'Class cancelled. With less than $cancelNoticeHours hours\' notice it counts as taken.');
  } catch (e) {
    showMessage(messenger, friendlyError(e));
  }
}
