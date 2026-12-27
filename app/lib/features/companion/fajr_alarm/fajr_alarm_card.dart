import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/clock.dart';
import '../../../core/formats.dart';
import '../../../core/theme.dart';
import '../../../data/companion/fajr_alarm_controller.dart';
import 'fajr_alarm_screen.dart';
import 'wake_vision.dart';

/// "tomorrow 5:12 AM", "today 5:12 AM", "Mon 4 Jan 5:12 AM".
String fajrRingLabel(DateTime ring, {DateTime? now}) {
  final day = dayLabel(ring, now: now);
  return '${day == 'Today' || day == 'Tomorrow' ? day.toLowerCase() : day} ${localTime(ring)}';
}

/// "On · tomorrow 5:12 AM" when the alarm is set, else null.
String? fajrAlarmOnLabel(FajrAlarmState a, DateTime now) {
  if (!a.settings.armed) return null;
  final next = a.next(now);
  return next == null ? 'On' : 'On · ${fajrRingLabel(next, now: now)}';
}

void openFajrAlarm(BuildContext context) =>
    unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const FajrAlarmScreen())));

/// The Fajr alarm, near the top of Prayer › Times: what it does, and when
/// it rings next, or "Set it up". Opens the Fajr alarm screen.
class FajrAlarmCard extends ConsumerWidget {
  const FajrAlarmCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(fajrAlarmSupportedProvider)) return const SizedBox.shrink();
    final a = ref.watch(fajrAlarmProvider);
    final on = fajrAlarmOnLabel(a, clock.now());
    final text = Theme.of(context).textTheme;
    final what = a.settings.needsPhoto ? 'Wakes you until you take your wake-up photo' : 'Rings for Fajr until you tap Stop';
    return Glass(
      key: const ValueKey('fajr-alarm-card'),
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      padding: EdgeInsets.zero,
      child: Semantics(
        button: true,
        label: 'Fajr alarm. $what. ${on ?? 'Off'}',
        excludeSemantics: true,
        child: InkWell(
          onTap: () => openFajrAlarm(context),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: const BoxDecoration(color: RattilColors.ink, shape: BoxShape.circle),
                  child: Icon(on == null ? Icons.alarm : Icons.alarm_on, color: Colors.white, size: 22),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Fajr alarm', style: text.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                      const SizedBox(height: 2),
                      Text(
                        what,
                        key: const ValueKey('fajr-card-what'),
                        style: text.bodySmall?.copyWith(color: RattilColors.ink2),
                      ),
                      const SizedBox(height: 8),
                      if (on != null)
                        Text(on, key: const ValueKey('fajr-card-status'), style: text.titleSmall)
                      else
                        FilledButton(
                          key: const ValueKey('fajr-card-setup'),
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 36),
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                          ),
                          onPressed: () => openFajrAlarm(context),
                          child: const Text('Set it up'),
                        ),
                    ],
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.only(top: 10),
                  child: Icon(Icons.chevron_right, color: RattilColors.ink2),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Whether the home's "Set a Fajr alarm" line was closed (null while it
/// loads, so the line does not flash).
class FajrHintHidden extends Notifier<bool?> {
  static const key = 'fajr_alarm.home_hint_hidden';

  @override
  bool? build() {
    unawaited(_load());
    return null;
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    if (ref.mounted) state = p.getBool(key) ?? false;
  }

  Future<void> hide() async {
    state = true;
    await (await SharedPreferences.getInstance()).setBool(key, true);
  }
}

final fajrHintHiddenProvider = NotifierProvider<FajrHintHidden, bool?>(FajrHintHidden.new);

/// Under the next prayer on the home: "Fajr alarm · tomorrow 5:12 AM"
/// while the alarm is on.
class FajrAlarmBadge extends ConsumerWidget {
  const FajrAlarmBadge({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(fajrAlarmSupportedProvider)) return const SizedBox.shrink();
    final a = ref.watch(fajrAlarmProvider);
    final now = clock.now();
    final next = a.next(now);
    if (!a.settings.armed || next == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        key: const ValueKey('today-fajr-alarm'),
        children: [
          const Icon(Icons.alarm_on, size: 16, color: RattilColors.ink),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              'Fajr alarm · ${fajrRingLabel(next, now: now)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelLarge,
            ),
          ),
        ],
      ),
    );
  }
}

/// On the home while the alarm is off: one line that opens it, with a
/// close button (remembered on this phone).
class FajrAlarmHint extends ConsumerWidget {
  const FajrAlarmHint({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(fajrAlarmSupportedProvider)) return const SizedBox.shrink();
    final a = ref.watch(fajrAlarmProvider);
    if (!a.loaded || a.settings.armed || ref.watch(fajrHintHiddenProvider) != false) return const SizedBox.shrink();
    final text = Theme.of(context).textTheme;
    return Glass(
      key: const ValueKey('fajr-alarm-hint'),
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      padding: EdgeInsets.zero,
      radius: 18,
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              key: const ValueKey('fajr-hint-open'),
              onTap: () => openFajrAlarm(context),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
                child: Row(
                  children: [
                    const Icon(Icons.alarm, size: 20, color: RattilColors.ink),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Wake for Fajr: an alarm before Fajr, stopped with a tap or your photo',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: text.bodyMedium,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          IconButton(
            key: const ValueKey('fajr-hint-close'),
            tooltip: 'Hide',
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            icon: const Icon(Icons.close, size: 18),
            onPressed: () => unawaited(ref.read(fajrHintHiddenProvider.notifier).hide()),
          ),
        ],
      ),
    );
  }
}
