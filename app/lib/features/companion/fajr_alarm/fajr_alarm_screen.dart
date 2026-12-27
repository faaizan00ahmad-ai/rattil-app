import 'dart:async';
import 'dart:io' show Platform;

import 'dart:io' show Directory, File;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show MethodChannel;
import 'package:path_provider/path_provider.dart';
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

/// Android 14+: whether the alarm may open its screen over the lock screen
/// (Settings, "Full-screen notifications"), and the page that allows it.
abstract class LockScreenAccess {
  Future<bool> allowed();
  Future<void> openSettings();
}

class _AndroidLockScreenAccess implements LockScreenAccess {
  static const _channel = MethodChannel('rattil/alarm');
  @override
  Future<bool> allowed() async {
    try {
      return await _channel.invokeMethod<bool>('canUseFullScreenIntent') ?? true;
    } catch (_) {
      return true;
    }
  }

  @override
  Future<void> openSettings() async {
    try {
      await _channel.invokeMethod<bool>('openFullScreenIntentSettings');
    } catch (_) {
      await openAppSettings();
    }
  }
}

class AlwaysAllowedLockScreen implements LockScreenAccess {
  const AlwaysAllowedLockScreen();
  @override
  Future<bool> allowed() async => true;
  @override
  Future<void> openSettings() async {}
}

final lockScreenAccessProvider = Provider<LockScreenAccess>(
  (ref) => !kIsWeb && Platform.isAndroid ? _AndroidLockScreenAccess() : const AlwaysAllowedLockScreen(),
);

final lockScreenAllowedProvider = FutureProvider<bool>((ref) => ref.watch(lockScreenAccessProvider).allowed());

/// Lets the person choose a sound file on the phone (an adhan, say) and
/// copies it into the app's own storage, where the alarm can play it with
/// the app closed. Returns the copy's path relative to the documents
/// folder and the file's name, or null if nothing was chosen.
typedef PickAlarmSound = Future<({String path, String name})?> Function();

Future<({String path, String name})?> _pickOnPhone() async {
  final picked = await FilePicker.pickFiles(type: FileType.audio);
  if (picked.isEmpty) return null;
  final from = picked.single.path;
  if (from == null) return null;
  final name = picked.single.name;
  final dot = name.lastIndexOf('.');
  final ext = dot > 0 ? name.substring(dot).toLowerCase() : '.mp3';
  final docs = await getApplicationDocumentsDirectory();
  final dir = Directory('${docs.path}/alarm_sounds');
  if (dir.existsSync()) dir.deleteSync(recursive: true);
  dir.createSync(recursive: true);
  // A new name each time, so the alarm never keeps an old copy cached.
  final rel = 'alarm_sounds/my_sound_${DateTime.now().millisecondsSinceEpoch}$ext';
  await File(from).copy('${docs.path}/$rel');
  return (path: rel, name: name);
}

final pickAlarmSoundProvider = Provider<PickAlarmSound>((ref) => _pickOnPhone);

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

const _iphoneNote = 'On iPhone the alarm is a notification with a short sound (apps cannot ring like the Clock app). Open it to stop with your photo. To be safe, also set a Clock alarm.';

const _howItWorks = 'At the alarm time the phone rings until you stop it. With "Tap Stop" you tap Stop on '
    'the alarm screen or on its notification. With "Take a wake-up photo" it stops only when you show the '
    'camera the object you photographed (your basin, for example), so you have to get up. The photos stay '
    'on this phone: only a list of numbers made from them is kept, and nothing is uploaded.\n\nIf the photo '
    'will not match, after 3 tries or 2 minutes you can type a 12-letter code instead.\n\nThe adhan sound is '
    'the opening of the adhan. After 2 minutes a soft chime takes over until you stop it.';

const _lockScreenHelp = 'For the alarm to open over the lock screen, allow "Full-screen notifications" for '
    'Rattil (Android 14 and later). On some phones (Xiaomi, Redmi, Oppo, Vivo, Realme, Infinix, Tecno) also '
    'allow "Show on lock screen", "Display pop-up windows" and "Autostart" for Rattil in the app settings, '
    'and set battery use to "No restrictions".\n\nIf the screen does not open, the alarm still shows a '
    'notification: with Tap Stop it has a Stop button.';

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
      subtitle: Text(a.settings.armed && next != null ? 'On · ${whenLabel(next)}' : 'Off'),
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
      if (on && !canArm(s, a.photo)) {
        showMessage(messenger, 'Set and test your wake-up photo first, or choose Tap Stop.');
        return;
      }
      if (on) await ref.read(fajrPermissionsProvider)();
      await ctrl.setArmed(on);
      if (on) ref.invalidate(lockScreenAllowedProvider);
    }

    Future<void> setStop(StopMode m) async {
      final messenger = ScaffoldMessenger.of(context);
      if (m == StopMode.photo && !a.photo.verified && s.armed) {
        showMessage(messenger, 'The alarm is off until your wake-up photo is set and tested below.');
      }
      await ctrl.update(s.copyWith(stopMode: m, armed: m == StopMode.photo && !a.photo.verified ? false : s.armed));
    }

    Widget step(String title, {String? hint}) => Padding(
          padding: const EdgeInsets.fromLTRB(4, 18, 4, 6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: text.titleLarge),
            if (hint != null) Text(hint, style: text.bodySmall),
          ]),
        );

    // When it would ring next, on or off (off: what turning it on gives).
    final preview = next ??
        nextRings(
          s,
          latitude: prefs.place.latitude,
          longitude: prefs.place.longitude,
          prayer: prefs.settings,
          now: now,
        ).firstOrNull;
    final rule = s.timing == AlarmTiming.fajr
        ? offsetLabel(s.offsetMinutes)
        : 'Fixed time';

    return Scaffold(
      appBar: AppBar(
        title: const Text('Fajr alarm'),
        actions: [
          InfoButton(title: trueAlarm ? 'Fajr alarm' : 'Fajr alarm on iPhone', text: trueAlarm ? _howItWorks : '$_howItWorks\n\n$_iphoneNote'),
        ],
      ),
      body: GutterList(top: 0, children: [
        // The answer first: when it rings, and on or off.
        Glass(
          key: const ValueKey('fajr-armed-card'),
          padding: const EdgeInsets.fromLTRB(20, 16, 12, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    preview == null ? '--:--' : localTime(preview),
                    key: const ValueKey('fajr-time'),
                    style: text.displaySmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: s.armed ? RattilColors.ink : RattilColors.ink2,
                    ),
                  ),
                  Text(
                    s.armed && next != null
                        ? 'Rings ${whenLabel(next)} · $rule'
                        : canArm(s, a.photo)
                            ? 'Off · $rule'
                            : 'Off · set your wake-up photo first',
                    key: const ValueKey('fajr-next'),
                    style: text.bodyMedium,
                  ),
                ]),
              ),
              Transform.scale(
                scale: 1.15,
                child: Switch(key: const ValueKey('fajr-armed'), value: s.armed, onChanged: arm),
              ),
            ]),
            const SizedBox(height: 4),
            Text(
              s.needsPhoto ? 'To stop it, show the camera your wake-up photo.' : 'To stop it, tap Stop on the alarm or its notification.',
              key: const ValueKey('fajr-stop-hint'),
              style: text.bodySmall,
            ),
          ]),
        ),
        if (trueAlarm && ref.watch(lockScreenAllowedProvider).value == false)
          Padding(
            key: const ValueKey('lock-screen-refused'),
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
            child: Row(children: [
              const Icon(Icons.lock_outline, size: 18, color: RattilColors.warn),
              const SizedBox(width: 6),
              Expanded(child: Text('The alarm cannot open over the lock screen.', style: text.bodySmall)),
              TextButton(
                onPressed: () async {
                  await ref.read(lockScreenAccessProvider).openSettings();
                  ref.invalidate(lockScreenAllowedProvider);
                },
                child: const Text('Allow'),
              ),
            ]),
          ),
        if (trueAlarm)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
            child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text('Alarm not showing on the lock screen?', style: text.bodySmall),
              const InfoButton(title: 'Over the lock screen', text: _lockScreenHelp),
              TextButton(
                key: const ValueKey('lock-screen-app-settings'),
                onPressed: () => openAppSettings(),
                child: const Text('App settings'),
              ),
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
        if (!trueAlarm)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
            child: Row(children: [
              Expanded(child: Text('On iPhone this is a notification, not a ringing alarm.', style: text.bodySmall)),
              const InfoButton(title: 'Fajr alarm on iPhone', text: _iphoneNote),
            ]),
          ),

        step('1. Time'),
        Glass(
          padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 8, children: [
              PillChoice(
                key: const ValueKey('timing-fajr'),
                label: 'Before Fajr',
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
              Row(children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(left: 4),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(offsetLabel(s.offsetMinutes), key: const ValueKey('fajr-offset'), style: text.titleMedium),
                      if (fajrNext != null) Text('Fajr is at ${localTime(fajrNext)}', style: text.bodySmall),
                    ]),
                  ),
                ),
                IconButton.outlined(
                  key: const ValueKey('offset-earlier'),
                  tooltip: '5 minutes earlier',
                  icon: const Icon(Icons.remove),
                  onPressed: s.offsetMinutes <= -maxOffsetMinutes ? null : () => set(s.copyWith(offsetMinutes: s.offsetMinutes - 5)),
                ),
                IconButton.outlined(
                  key: const ValueKey('offset-later'),
                  tooltip: '5 minutes later',
                  icon: const Icon(Icons.add),
                  onPressed: s.offsetMinutes >= maxOffsetMinutes ? null : () => set(s.copyWith(offsetMinutes: s.offsetMinutes + 5)),
                ),
              ])
            else
              ListTile(
                key: const ValueKey('fixed-time'),
                contentPadding: const EdgeInsets.only(left: 4, right: 8),
                title: Text(clockTime(DateTime(2000, 1, 1, s.fixedMinutes ~/ 60, s.fixedMinutes % 60)), style: text.titleMedium),
                subtitle: const Text('Tap to change'),
                trailing: const Icon(Icons.schedule),
                onTap: () async {
                  final t = await showTimePicker(
                    context: context,
                    initialTime: TimeOfDay(hour: s.fixedMinutes ~/ 60, minute: s.fixedMinutes % 60),
                  );
                  if (t != null) set(s.copyWith(fixedMinutes: t.hour * 60 + t.minute));
                },
              ),
            const Divider(height: 20),
            _DayPicker(days: s.days, onChanged: (d) => set(s.copyWith(days: d))),
          ]),
        ),

        step('2. To stop the alarm'),
        Glass(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 8, runSpacing: 6, children: [
              for (final m in StopMode.values)
                PillChoice(
                  key: ValueKey('stop-${m.name}'),
                  label: m.label,
                  selected: s.stopMode == m,
                  onSelected: () => setStop(m),
                ),
            ]),
            const SizedBox(height: 6),
            Text(
              s.needsPhoto
                  ? 'You have to get up: it stops when the camera sees your wake-up photo. If it will not match, a code works after 3 tries or 2 minutes.'
                  : 'A Stop button on the alarm screen and on its notification, even with the phone locked.',
              style: text.bodySmall,
            ),
          ]),
        ),

        if (s.needsPhoto) ...[
          step('3. Wake-up photo', hint: 'Photograph something away from your bed, like the basin.'),
          _PhotoCard(photo: a.photo),
        ],

        if (canArm(s, a.photo)) ...[
          const SizedBox(height: 12),
          OutlinedButton.icon(
            key: const ValueKey('fajr-test-ring'),
            icon: const Icon(Icons.notifications_active_outlined),
            onPressed: () async {
              final messenger = ScaffoldMessenger.of(context);
              if (await ctrl.testRing()) showMessage(messenger, 'The alarm rings in 10 seconds.');
            },
            label: const Text('Test the alarm (rings in 10 seconds)'),
          ),
        ],
        if (a.lastStop != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
            child: Text(
              'Last: ${a.lastStop!.how} · ${whenLabel(a.lastStop!.at)}',
              key: const ValueKey('fajr-last-stop'),
              style: text.bodySmall,
            ),
          ),

        const SizedBox(height: 12),
        Glass(
          padding: EdgeInsets.zero,
          child: Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              key: const ValueKey('fajr-more'),
              tilePadding: const EdgeInsets.symmetric(horizontal: 18),
              childrenPadding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
              expandedCrossAxisAlignment: CrossAxisAlignment.start,
              title: const Text('More options'),
              subtitle: Text(
                '${s.sound.label} · ${s.vibrate ? 'vibrate' : 'no vibrate'} · ${s.snooze ? 'snooze' : 'no snooze'}${s.needsPhoto ? ' · ${s.strictness.label.toLowerCase()} check' : ''}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              children: [
                Text('Sound', style: text.titleSmall),
                const SizedBox(height: 6),
                if (s.sound == AlarmSound.adhan)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text('The opening of the adhan, then a soft chime after 2 minutes.', key: const ValueKey('sound-adhan-note'), style: text.bodySmall),
                  ),
                Wrap(spacing: 8, runSpacing: 6, children: [
                  for (final x in AlarmSound.values)
                    PillChoice(
                      key: ValueKey('sound-${x.name}'),
                      label: x.label,
                      selected: s.sound == x,
                      onSelected: () async {
                        if (x != AlarmSound.mine || s.customSound != null) return set(s.copyWith(sound: x));
                        final f = await ref.read(pickAlarmSoundProvider)();
                        if (f != null) set(s.copyWith(sound: x, customSound: f.path, customSoundName: f.name));
                      },
                    ),
                ]),
                if (s.sound == AlarmSound.mine && s.customSoundName != null)
                  Row(children: [
                    const Icon(Icons.music_note, size: 18),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(s.customSoundName!,
                          key: const ValueKey('sound-mine-name'), maxLines: 1, overflow: TextOverflow.ellipsis, style: text.bodyMedium),
                    ),
                    TextButton(
                      key: const ValueKey('sound-mine-change'),
                      onPressed: () async {
                        final f = await ref.read(pickAlarmSoundProvider)();
                        if (f != null) set(s.copyWith(sound: AlarmSound.mine, customSound: f.path, customSoundName: f.name));
                      },
                      child: const Text('Change'),
                    ),
                  ])
                else
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('My sound: choose any sound file on your phone, like an adhan you have.', style: text.bodySmall),
                  ),
                const SizedBox(height: 12),
                Text('Gets louder over', style: text.titleSmall),
                const SizedBox(height: 6),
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
                  title: const Text('Snooze once, 5 minutes'),
                  value: s.snooze,
                  onChanged: (v) => set(s.copyWith(snooze: v)),
                ),
                if (s.needsPhoto) ...[
                  const SizedBox(height: 4),
                  Text('Photo check', style: text.titleSmall),
                  const SizedBox(height: 6),
                  Wrap(spacing: 8, children: [
                    for (final x in WakeStrictness.values)
                      PillChoice(key: ValueKey('strict-${x.name}'), label: x.label, selected: s.strictness == x, onSelected: () => set(s.copyWith(strictness: x))),
                  ]),
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      switch (s.strictness) {
                        WakeStrictness.easy => 'Matches from further away and in poor light.',
                        WakeStrictness.normal => 'The same object, from about where you took the photos.',
                        WakeStrictness.strict => 'Close to the photos, held steady a little longer.',
                      },
                      style: text.bodySmall,
                    ),
                  ),
                ],
              ],
            ),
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
              if (photo.complete) ...[
                FilledButton(
                  key: const ValueKey('wake-photo-test'),
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const WakePhotoScreen())),
                  child: const Text('Test photo'),
                ),
                TextButton(
                  key: const ValueKey('wake-photo-set'),
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const WakePhotoScreen(retake: true))),
                  child: const Text('Retake'),
                ),
              ] else
                FilledButton(
                  key: const ValueKey('wake-photo-set'),
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const WakePhotoScreen())),
                  child: const Text('Set my wake-up photo'),
                ),
              if (photo.refs.isNotEmpty)
                TextButton(
                  key: const ValueKey('wake-photo-remove'),
                  onPressed: () async {
                    final ok = await confirmAction(
                      context,
                      title: 'Remove the wake-up photo?',
                      message: 'The alarm goes on, stopped with Tap Stop.',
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
