import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../core/clock.dart';
import '../../../core/formats.dart';
import '../../../core/theme.dart';
import '../../../data/companion/companion_prefs.dart';
import '../../../data/companion/fajr_alarm.dart';
import '../../../data/companion/fajr_alarm_controller.dart';
import '../../../data/companion/fajr_alarm_ring.dart';
import '../../../data/companion/prayer.dart';
import '../../../shared/info_button.dart';
import '../../../shared/text_dialog.dart';
import '../dial_ring.dart';
import 'wake_photo_screen.dart';
import 'wake_vision.dart';

/// Asks for what a ringing alarm needs (notifications, exact alarms).
typedef AskAlarmPermissions = Future<void> Function();

Future<void> _askOnPhone() async {
  if (kIsWeb) return;
  try {
    await Permission.notification.request();
    if (Platform.isAndroid && await Permission.scheduleExactAlarm.isDenied) {
      await Permission.scheduleExactAlarm.request();
    }
  } catch (_) {}
}

final fajrPermissionsProvider = Provider<AskAlarmPermissions>((ref) => _askOnPhone);

/// Whether Android lets the app set exact alarms (Alarms & reminders).
/// Elsewhere there is nothing to allow.
final exactAlarmsAllowedProvider = FutureProvider<bool>((ref) async {
  if (kIsWeb || !Platform.isAndroid) return true;
  try {
    return await Permission.scheduleExactAlarm.isGranted;
  } catch (_) {
    return true;
  }
});

const _iphoneNote = 'iPhone does not let apps ring like the Clock app. At the alarm time you get a '
    'time-sensitive notification with a short sound. Open it to stop the alarm with your photo. '
    'Keep Focus and silent mode in mind, or also set an alarm in the Clock app.';

const _howItWorks = 'At the alarm time the phone rings until you show the camera the object you '
    'photographed (your basin, for example), so you have to get up. The photos stay on this phone: only '
    'a list of numbers made from them is kept, and nothing is uploaded.\n\nIf the photo will not match, '
    'after 3 tries or 2 minutes you can type a 12-letter code instead.';

/// One line in the Prayer tab: opens the Fajr alarm.
class FajrAlarmTile extends ConsumerWidget {
  const FajrAlarmTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(fajrAlarmSupportedProvider)) return const SizedBox.shrink();
    final a = ref.watch(fajrAlarmProvider);
    final next = a.next(clock.now());
    return ListTile(
      key: const ValueKey('fajr-alarm-tile'),
      leading: const Icon(Icons.alarm),
      title: const Text('Fajr alarm'),
      subtitle: Text(a.settings.armed && next != null ? 'On · ${whenLabel(next)}' : 'Off · wake up with a photo check'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const FajrAlarmScreen())),
    );
  }
}

class FajrAlarmScreen extends ConsumerWidget {
  const FajrAlarmScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = ref.watch(fajrAlarmProvider);
    final prefs = ref.watch(companionPrefsProvider);
    final ctrl = ref.read(fajrAlarmProvider.notifier);
    final s = a.settings;
    final now = clock.now();
    final text = Theme.of(context).textTheme;
    final trueAlarm = ref.watch(fajrRingerProvider).trueAlarm;
    void set(FajrAlarmSettings v) => unawaited(ctrl.update(v));
    final next = a.next(now);
    final fajrNext = nextRings(
      const FajrAlarmSettings(),
      latitude: prefs.place.latitude,
      longitude: prefs.place.longitude,
      prayer: prefs.settings,
      now: now,
    ).firstOrNull;

    Future<void> arm(bool on) async {
      final messenger = ScaffoldMessenger.of(context);
      if (on && !a.photo.verified) {
        showMessage(messenger, 'Set and test your wake-up photo first.');
        return;
      }
      if (on) await ref.read(fajrPermissionsProvider)();
      await ctrl.setArmed(on);
    }

    Widget section(String title) => Padding(
          padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
          child: Text(title, style: text.titleLarge),
        );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Fajr alarm'),
        actions: [
          InfoButton(title: trueAlarm ? 'Fajr alarm' : 'Fajr alarm on iPhone', text: trueAlarm ? _howItWorks : '$_howItWorks\n\n$_iphoneNote'),
        ],
      ),
      body: GutterList(top: 0, children: [
        Text('To stop it, show the camera your wake-up photo.', style: text.bodySmall),
        const SizedBox(height: 8),
        Glass(
          key: const ValueKey('fajr-armed-card'),
          padding: const EdgeInsets.fromLTRB(18, 12, 10, 12),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(s.armed ? 'On' : 'Off', style: text.titleMedium),
                Text(
                  s.armed && next != null
                      ? 'Rings ${whenLabel(next)}'
                      : a.photo.verified
                          ? 'Turn on to ring ${s.timing == AlarmTiming.fajr ? offsetLabel(s.offsetMinutes).toLowerCase() : 'at ${clockTime(DateTime(2000, 1, 1, s.fixedMinutes ~/ 60, s.fixedMinutes % 60))}'}'
                          : 'Needs a tested wake-up photo',
                  key: const ValueKey('fajr-next'),
                  style: text.bodySmall,
                ),
              ]),
            ),
            Switch(key: const ValueKey('fajr-armed'), value: s.armed, onChanged: arm),
          ]),
        ),
        if (ref.watch(exactAlarmsAllowedProvider).value == false)
          Padding(
            key: const ValueKey('exact-refused'),
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
            child: Row(children: [
              const Icon(Icons.warning_amber_rounded, size: 18, color: RattilColors.warn),
              const SizedBox(width: 6),
              Expanded(child: Text('Alarms are not allowed for Rattil, so it may ring late.', style: text.bodySmall)),
              TextButton(
                onPressed: () async {
                  await Permission.scheduleExactAlarm.request();
                  ref.invalidate(exactAlarmsAllowedProvider);
                },
                child: const Text('Allow'),
              ),
            ]),
          ),
        if (a.photo.verified || a.lastStop != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 0, 0),
            child: Row(children: [
              Expanded(
                child: Text(
                  a.lastStop == null ? '' : '${a.lastStop!.how} · ${whenLabel(a.lastStop!.at)}',
                  key: const ValueKey('fajr-last-stop'),
                  style: text.bodySmall,
                ),
              ),
              if (a.photo.verified)
                TextButton(
                  key: const ValueKey('fajr-test-ring'),
                  onPressed: () async {
                    final messenger = ScaffoldMessenger.of(context);
                    if (await ctrl.testRing()) showMessage(messenger, 'The alarm rings in 10 seconds.');
                  },
                  child: const Text('Test alarm in 10 seconds'),
                ),
            ]),
          ),
        if (!trueAlarm)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
            child: Row(children: [
              Expanded(child: Text('On iPhone this is a notification, not a ringing alarm.', style: text.bodySmall)),
              const InfoButton(title: 'Fajr alarm on iPhone', text: _iphoneNote),
            ]),
          ),
        section('Wake-up photo'),
        _PhotoCard(photo: a.photo),
        section('When'),
        Wrap(spacing: 8, children: [
          PillChoice(
            key: const ValueKey('timing-fajr'),
            label: 'Follow Fajr',
            selected: s.timing == AlarmTiming.fajr,
            onSelected: () => set(s.copyWith(timing: AlarmTiming.fajr)),
          ),
          PillChoice(
            key: const ValueKey('timing-fixed'),
            label: 'Fixed time',
            selected: s.timing == AlarmTiming.fixed,
            onSelected: () => set(s.copyWith(timing: AlarmTiming.fixed)),
          ),
        ]),
        const SizedBox(height: 8),
        if (s.timing == AlarmTiming.fajr)
          Glass(
            padding: const EdgeInsets.fromLTRB(18, 8, 8, 8),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(offsetLabel(s.offsetMinutes), key: const ValueKey('fajr-offset'), style: text.titleMedium),
                  if (fajrNext != null) Text('Next Fajr ${whenLabel(fajrNext)}', style: text.bodySmall),
                ]),
              ),
              IconButton(
                key: const ValueKey('offset-earlier'),
                tooltip: '5 minutes earlier',
                icon: const Icon(Icons.remove),
                onPressed: s.offsetMinutes <= -maxOffsetMinutes ? null : () => set(s.copyWith(offsetMinutes: s.offsetMinutes - 5)),
              ),
              IconButton(
                key: const ValueKey('offset-later'),
                tooltip: '5 minutes later',
                icon: const Icon(Icons.add),
                onPressed: s.offsetMinutes >= maxOffsetMinutes ? null : () => set(s.copyWith(offsetMinutes: s.offsetMinutes + 5)),
              ),
            ]),
          )
        else
          Glass(
            padding: EdgeInsets.zero,
            child: ListTile(
              key: const ValueKey('fixed-time'),
              title: Text(clockTime(DateTime(2000, 1, 1, s.fixedMinutes ~/ 60, s.fixedMinutes % 60))),
              subtitle: const Text('The same clock time every day'),
              trailing: const Icon(Icons.schedule),
              onTap: () async {
                final t = await showTimePicker(
                  context: context,
                  initialTime: TimeOfDay(hour: s.fixedMinutes ~/ 60, minute: s.fixedMinutes % 60),
                );
                if (t != null) set(s.copyWith(fixedMinutes: t.hour * 60 + t.minute));
              },
            ),
          ),
        section('Days'),
        _DayPicker(days: s.days, onChanged: (d) => set(s.copyWith(days: d))),
        section('Sound'),
        Glass(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 8, runSpacing: 6, children: [
              for (final x in AlarmSound.values)
                PillChoice(key: ValueKey('sound-${x.name}'), label: x.label, selected: s.sound == x, onSelected: () => set(s.copyWith(sound: x))),
            ]),
            const SizedBox(height: 10),
            Text('Gets louder over', style: text.bodySmall),
            const SizedBox(height: 4),
            Wrap(spacing: 8, children: [
              for (final r in const [0, 30, 60])
                PillChoice(
                  key: ValueKey('ramp-$r'),
                  label: r == 0 ? 'Full at once' : '$r s',
                  selected: s.rampSeconds == r,
                  onSelected: () => set(s.copyWith(rampSeconds: r)),
                ),
            ]),
            SwitchListTile(
              key: const ValueKey('fajr-vibrate'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Vibrate'),
              value: s.vibrate,
              onChanged: (v) => set(s.copyWith(vibrate: v)),
            ),
            SwitchListTile(
              key: const ValueKey('fajr-snooze'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Snooze'),
              subtitle: const Text('Once, for 5 minutes'),
              value: s.snooze,
              onChanged: (v) => set(s.copyWith(snooze: v)),
            ),
          ]),
        ),
        section('Photo check'),
        Wrap(spacing: 8, children: [
          for (final x in WakeStrictness.values)
            PillChoice(key: ValueKey('strict-${x.name}'), label: x.label, selected: s.strictness == x, onSelected: () => set(s.copyWith(strictness: x))),
        ]),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
          child: Text(
            switch (s.strictness) {
              WakeStrictness.easy => 'Matches from further away and in poor light.',
              WakeStrictness.normal => 'The same object, from about where you took the photos.',
              WakeStrictness.strict => 'Close to the photos, held steady a little longer.',
            },
            style: text.bodySmall,
          ),
        ),
      ]),
    );
  }
}

/// The wake-up photo: its picture, whether it passed the test, and the way
/// to set it up again.
class _PhotoCard extends ConsumerWidget {
  const _PhotoCard({required this.photo});
  final WakePhoto photo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final thumb = photo.thumbnail;
    return Glass(
      key: const ValueKey('wake-photo-card'),
      padding: const EdgeInsets.all(12),
      child: Row(children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: SizedBox(
            width: 64,
            height: 64,
            child: thumb == null
                ? const ColoredBox(color: Color(0x14000000), child: Icon(Icons.photo_camera_outlined, color: RattilColors.ink2))
                : Image.memory(thumb, fit: BoxFit.cover, gaplessPlayback: true),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(
              photo.verified ? 'Tested' : (photo.complete ? 'Not tested yet' : 'Not set'),
              key: const ValueKey('wake-photo-status'),
              style: text.titleMedium,
            ),
            Text(
              photo.verified
                  ? 'Matched ${dayDate(photo.verifiedAt!)}'
                  : '${photo.refs.length} of 3 photos',
              style: text.bodySmall,
            ),
            const SizedBox(height: 6),
            Wrap(spacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
              FilledButton(
                key: const ValueKey('wake-photo-set'),
                onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const WakePhotoScreen())),
                child: Text(photo.complete ? 'Retake or test' : 'Set my wake-up photo'),
              ),
              if (photo.refs.isNotEmpty)
                TextButton(
                  key: const ValueKey('wake-photo-remove'),
                  onPressed: () async {
                    final ok = await confirmAction(
                      context,
                      title: 'Remove the wake-up photo?',
                      message: 'The alarm turns off until you set a new photo.',
                      confirm: 'Remove',
                    );
                    if (ok) await ref.read(fajrAlarmProvider.notifier).forgetPhoto();
                  },
                  child: const Text('Remove'),
                ),
            ]),
          ]),
        ),
      ]),
    );
  }
}

class _DayPicker extends StatelessWidget {
  const _DayPicker({required this.days, required this.onChanged});
  final Set<int> days;
  final ValueChanged<Set<int>> onChanged;

  static const _letters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
  static const _names = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          for (var d = 1; d <= 7; d++)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Semantics(
                  label: _names[d - 1],
                  selected: days.contains(d),
                  button: true,
                  child: InkWell(
                    key: ValueKey('day-$d'),
                    customBorder: const CircleBorder(),
                    onTap: () => onChanged(days.contains(d) ? ({...days}..remove(d)) : {...days, d}),
                    child: Container(
                      height: 40,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: days.contains(d) ? RattilColors.ink : const Color(0x8CFFFFFF),
                        border: Border.all(color: days.contains(d) ? RattilColors.ink : RattilColors.glassEdge),
                      ),
                      child: ExcludeSemantics(
                        child: Text(
                          _letters[d - 1],
                          style: TextStyle(fontWeight: FontWeight.w600, color: days.contains(d) ? Colors.white : RattilColors.ink),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ]),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 6, 4, 0),
          child: Text(daysLabel(days), key: const ValueKey('days-label'), style: Theme.of(context).textTheme.bodySmall),
        ),
      ]);
}

/// Fajr on the phone's date [now] falls on: "Fajr at 5:32 AM".
DateTime todaysFajr(CompanionPrefs prefs, DateTime now) {
  final l = now.toLocal();
  return prayerDay(
    latitude: prefs.place.latitude,
    longitude: prefs.place.longitude,
    date: DateTime(l.year, l.month, l.day),
    settings: prefs.settings,
  )[Prayer.fajr];
}
