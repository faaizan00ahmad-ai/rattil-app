import 'package:material_ui/material_ui.dart';

import '../core/clock.dart';
import '../core/formats.dart';
import '../core/theme.dart';

/// A small "i" that opens a longer explanation, so a page keeps at most one
/// short helper line.
class InfoButton extends StatelessWidget {
  const InfoButton({super.key, required this.title, required this.text});
  final String title;
  final String text;

  static Future<void> show(BuildContext context, {required String title, required String text}) =>
      showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        showDragHandle: true,
        builder: (c) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: Theme.of(c).textTheme.titleLarge),
              const SizedBox(height: 8),
              Text(text),
            ]),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: 'About $title',
        visualDensity: VisualDensity.compact,
        iconSize: RattilType.buttonIcon,
        color: RattilColors.ink2,
        icon: const Icon(Icons.info_outline),
        onPressed: () => show(context, title: title, text: text),
      );
}

/// "PKT": a small tag saying which time zone the times are in. [family]
/// adds that the family's own time shows under each class.
class ZoneTag extends StatelessWidget {
  const ZoneTag({super.key, this.family = false});
  final bool family;

  @override
  Widget build(BuildContext context) {
    final zone = zoneTag();
    final long = clockZoneName();
    return Tooltip(
      message: family ? 'Times are yours ($long); the family\'s time is under each class' : 'Times are yours ($long)',
      child: StatusPill(zone, icon: Icons.schedule),
    );
  }
}

/// The phone's own name for its time zone ("Pakistan Standard Time").
String clockZoneName() => clock.now().timeZoneName;
