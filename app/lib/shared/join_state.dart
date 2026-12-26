import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/formats.dart';
import '../core/live_data.dart';
import '../core/theme.dart';
import '../data/class_item.dart';
import '../data/class_link_repository.dart';

/// Where a class is for the family's Join button (B-302, B-129).
enum JoinKind {
  /// The class has ended.
  finished,

  /// The QC started it, or its in-app room is open: a black "Join class".
  live,

  /// A Meet class from 10 minutes before its start, not started by the QC
  /// yet: a disabled "Waiting for the QC".
  waitingForQc,

  /// More than 10 minutes before the start: a tonal "Join class" that says
  /// when Join opens.
  later,
}

/// What the Parent's and Learner's Join shows for one class, the same on
/// Home and on Today. Worked out from the class, its link and the clock.
class JoinState {
  const JoinState({required this.kind, required this.status, required this.buttonLabel, this.hint, this.tapMessage});

  final JoinKind kind;

  /// The line on the card: "Live now", "Starts in 25 min", "Waiting for the
  /// QC to start", "Finished".
  final String status;

  /// "Join class", or "Waiting for the QC" while the button is disabled.
  final String buttonLabel;

  /// The line under a disabled button.
  final String? hint;

  /// What tapping the button says before Join opens.
  final String? tapMessage;

  bool get isLive => kind == JoinKind.live;
  bool get isWaiting => kind == JoinKind.waitingForQc;
  bool get isLater => kind == JoinKind.later;
  bool get isFinished => kind == JoinKind.finished;

  /// The status colour: green when live, charcoal otherwise (never amber).
  Color get color => switch (kind) {
        JoinKind.live => RattilColors.good,
        JoinKind.waitingForQc => RattilColors.ink,
        _ => RattilColors.ink2,
      };
}

const joinWaitingLabel = 'Waiting for the QC';
const joinWaitingHint = 'Opens when the QC starts the class.';

/// One rule for the family's Join on Home and Today. [own] is the learner's
/// own class ("Your class starts at …").
JoinState joinStateFor(ClassItem item, ClassLink? link, DateTime now, {bool own = false}) {
  if (!item.endsAt.isAfter(now)) {
    return const JoinState(kind: JoinKind.finished, status: 'Finished', buttonLabel: 'Join class');
  }
  if (link?.started ?? false) {
    return const JoinState(kind: JoinKind.live, status: 'Live now', buttonLabel: 'Join class');
  }
  if (link != null && !link.isMeet && link.canJoin) {
    return const JoinState(kind: JoinKind.live, status: 'Class room open', buttonLabel: 'Join class');
  }
  if (linkOpenFor('family', item.startsAt, now)) {
    return const JoinState(
      kind: JoinKind.waitingForQc,
      status: 'Waiting for the QC to start',
      buttonLabel: joinWaitingLabel,
      hint: joinWaitingHint,
    );
  }
  final mins = item.startsAt.difference(now).inMinutes;
  final at = localTime(item.startsAt);
  final who = own ? 'Your' : '${item.studentName.split(' ').first}\'s';
  return JoinState(
    kind: JoinKind.later,
    status: mins < 60 ? 'Starts in $mins min' : 'Starts at $at',
    buttonLabel: 'Join class',
    tapMessage: '$who class starts at $at. Join opens 10 minutes before.',
  );
}

/// The status line with its colour; the waiting state has a 7 px dot.
class JoinStatusText extends StatelessWidget {
  const JoinStatusText({super.key, required this.state, this.style});
  final JoinState state;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final s = (style ?? Theme.of(context).textTheme.bodySmall)?.copyWith(color: state.color, fontWeight: FontWeight.w500);
    final line = Text(state.status, style: s, maxLines: 1, overflow: TextOverflow.ellipsis);
    if (!state.isWaiting) return line;
    return Row(children: [
      Container(width: 7, height: 7, decoration: const BoxDecoration(color: RattilColors.ink, shape: BoxShape.circle)),
      const SizedBox(width: 6),
      Flexible(child: line),
    ]);
  }
}

/// The Join button for a [JoinState]. Only the live or next class ([main])
/// may be black; every other class gets a tonal button. While waiting for
/// the QC the button is disabled, with the hint under it. Before Join opens,
/// tapping says when it opens instead of trying to join.
class JoinButton extends StatelessWidget {
  const JoinButton({super.key, required this.state, required this.onJoin, this.main = true, this.buttonKey, this.hintKey});
  final JoinState state;
  final VoidCallback? onJoin;
  final bool main;
  final Key? buttonKey;
  final Key? hintKey;

  @override
  Widget build(BuildContext context) {
    final label = FittedBox(fit: BoxFit.scaleDown, child: Text(state.buttonLabel, maxLines: 1));
    final VoidCallback? onPressed = switch (state.kind) {
      JoinKind.waitingForQc || JoinKind.finished => null,
      JoinKind.later => () => showJoinTapMessage(context, state),
      JoinKind.live => onJoin,
    };
    final Widget button;
    if (state.isWaiting) {
      button = main
          ? FilledButton(key: buttonKey, onPressed: null, child: label)
          : FilledButton.tonal(key: buttonKey, onPressed: null, child: label);
    } else if (state.isLive && main) {
      button = FilledButton.icon(key: buttonKey, onPressed: onPressed, icon: const Icon(Icons.videocam), label: label);
    } else {
      button = FilledButton.tonal(key: buttonKey, onPressed: onPressed, child: label);
    }
    if (state.hint == null) return button;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      button,
      const SizedBox(height: 4),
      Text(state.hint!, key: hintKey, style: Theme.of(context).textTheme.bodySmall, textAlign: TextAlign.center),
    ]);
  }
}

/// "Maryam's class starts at 10:10 PM. Join opens 10 minutes before."
void showJoinTapMessage(BuildContext context, JoinState state) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null || state.tapMessage == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(state.tapMessage!)));
}

/// Keeps a Join card up to date by itself: re-reads the classes' links when
/// a class changes (Realtime, or every 30 s), rebuilds every minute (so
/// "Starts in 8 min" counts down and Join opens on time) and refetches when
/// the app comes back to the front.
class JoinRefresher extends ConsumerStatefulWidget {
  const JoinRefresher({super.key, required this.sessionIds, required this.builder, this.onResume});

  /// The classes on screen, whose links are re-read.
  final List<String> sessionIds;
  final WidgetBuilder builder;

  /// More to refetch on resume (the day's classes, say).
  final VoidCallback? onResume;

  @override
  ConsumerState<JoinRefresher> createState() => _JoinRefresherState();
}

class _JoinRefresherState extends ConsumerState<JoinRefresher> {
  Timer? _minute;
  AppLifecycleListener? _life;

  @override
  void initState() {
    super.initState();
    _minute = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
    _life = AppLifecycleListener(onResume: () {
      if (!mounted) return;
      _reloadLinks();
      widget.onResume?.call();
      setState(() {});
    });
  }

  void _reloadLinks() {
    for (final id in widget.sessionIds) {
      ref.invalidate(classLinkProvider(id));
    }
  }

  @override
  void dispose() {
    _minute?.cancel();
    _life?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(liveTickProvider('class_sessions'), (_, _) => _reloadLinks());
    return widget.builder(context);
  }
}
