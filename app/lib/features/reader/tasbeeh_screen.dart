import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/session.dart';
import '../../core/theme.dart';
import '../../data/reader_repository.dart';
import '../../shared/async_view.dart';
import '../../shared/info_button.dart';
import '../../shared/text_dialog.dart';
import '../companion/dial_ring.dart' show PillChoice;
import '../companion/hijri_screen.dart' show weekdayDate;
import 'quran_data.dart' show arabicStyle;
import 'tasbeeh_phrases.dart';
import 'voice_counter.dart';

export 'tasbeeh_phrases.dart' show tasbeehPhrases, fatimahSteps, tasbeehTargets, customPhraseId;

/// Today's date for the counter's history. Tests fix it.
final tasbeehClockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// Plays the haptics and the sound at a target; tests count the calls.
class TasbeehFeedback {
  const TasbeehFeedback();
  void tap() => unawaited(HapticFeedback.selectionClick());
  void target() {
    unawaited(HapticFeedback.mediumImpact());
    unawaited(SystemSound.play(SystemSoundType.alert));
  }
}

final tasbeehFeedbackProvider = Provider<TasbeehFeedback>((ref) => const TasbeehFeedback());

class TasbeehState {
  const TasbeehState({
    this.phrase = 'subhanallah',
    this.counts = const {},
    this.targets = const {},
    this.custom = 'My dhikr',
    this.vibrate = true,
    this.fatimah = false,
    this.step = 0,
    this.stepCount = 0,
    this.history = const {},
  });

  /// The chosen phrase id ([customPhraseId] for the person's own).
  final String phrase;

  /// Each phrase's own count.
  final Map<String, int> counts;

  /// Each phrase's own target (33 when not set).
  final Map<String, int> targets;

  /// The words of the person's own dhikr.
  final String custom;

  /// A light vibration on each tap.
  final bool vibrate;

  /// Tasbeeh Fatimah: 33, 33, 34, moving on by itself.
  final bool fatimah;
  final int step;
  final int stepCount;

  /// Day (yyyy-mm-dd) -> taps that day.
  final Map<String, int> history;

  String get currentId => fatimah ? fatimahSteps[step].$1 : phrase;
  TasbeehPhrase? get current => phraseById(currentId);
  String get currentLabel => currentId == customPhraseId ? custom : (current?.label ?? custom);
  int get currentCount => fatimah ? stepCount : (counts[phrase] ?? 0);
  int get currentTarget => fatimah ? fatimahSteps[step].$2 : (targets[phrase] ?? 33);
  int targetOf(String id) => targets[id] ?? 33;

  /// The last Tasbeeh Fatimah step is done.
  bool get complete => fatimah && step == fatimahSteps.length - 1 && stepCount >= fatimahSteps.last.$2;
  bool get reached => currentCount >= currentTarget;

  /// What voice counting listens for.
  List<String> get voiceKeys => current?.keys ?? [voiceKey(custom)];

  TasbeehState copyWith({
    String? phrase,
    Map<String, int>? counts,
    Map<String, int>? targets,
    String? custom,
    bool? vibrate,
    bool? fatimah,
    int? step,
    int? stepCount,
    Map<String, int>? history,
  }) =>
      TasbeehState(
        phrase: phrase ?? this.phrase,
        counts: counts ?? this.counts,
        targets: targets ?? this.targets,
        custom: custom ?? this.custom,
        vibrate: vibrate ?? this.vibrate,
        fatimah: fatimah ?? this.fatimah,
        step: step ?? this.step,
        stepCount: stepCount ?? this.stepCount,
        history: history ?? this.history,
      );

  Map<String, Object> toJson() => {
        'phrase': phrase,
        'counts': counts,
        'targets': targets,
        'custom': custom,
        'vibrate': vibrate,
        'fatimah': fatimah,
        'step': step,
        'stepCount': stepCount,
      };

  TasbeehState withSaved(Map<String, dynamic> j) {
    Map<String, int> ints(Object? m) => m is Map ? {for (final e in m.entries) '${e.key}': (e.value as num).toInt()} : const {};
    final id = j['phrase'] as String? ?? phrase;
    return copyWith(
      phrase: id == customPhraseId || phraseById(id) != null ? id : phrase,
      counts: ints(j['counts']),
      targets: ints(j['targets']),
      custom: j['custom'] as String? ?? custom,
      vibrate: j['vibrate'] as bool? ?? vibrate,
      fatimah: j['fatimah'] as bool? ?? fatimah,
      step: ((j['step'] as num?)?.toInt() ?? 0).clamp(0, fatimahSteps.length - 1),
      stepCount: (j['stepCount'] as num?)?.toInt() ?? 0,
    );
  }
}

String _day(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Counts taps; keeps the counts, settings and each day's total on the
/// phone, per person.
class TasbeehController extends Notifier<TasbeehState> {
  String get _person => ref.read(sessionProvider)?.id ?? 'nobody';
  String get _key => 'tasbeeh.$_person.log';
  String get _stateKey => 'tasbeeh.$_person.state';

  @override
  TasbeehState build() {
    ref.watch(sessionProvider);
    unawaited(_load());
    return const TasbeehState();
  }

  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    if (!ref.mounted) return;
    var s = state;
    final raw = p.getString(_key);
    if (raw != null) {
      s = s.copyWith(history: {for (final e in (jsonDecode(raw) as Map).entries) e.key as String: (e.value as num).toInt()});
    }
    final saved = p.getString(_stateKey);
    if (saved != null) s = s.withSaved(jsonDecode(saved) as Map<String, dynamic>);
    state = s;
  }

  Future<void> _save({bool history = false}) async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_stateKey, jsonEncode(state.toJson()));
    if (history) {
      // Keep about a month of history.
      final keep = Map.fromEntries((state.history.entries.toList()..sort((a, b) => b.key.compareTo(a.key))).take(31));
      await p.setString(_key, jsonEncode(keep));
    }
  }

  DateTime get _now => ref.read(tasbeehClockProvider)();
  String get today => _day(_now);
  int get todayTotal => state.history[today] ?? 0;

  /// Mon to today.
  int get weekTotal {
    final now = _now;
    final monday = DateTime(now.year, now.month, now.day - (now.weekday - 1));
    var sum = 0;
    for (var d = 0; d < now.weekday; d++) {
      sum += state.history[_day(DateTime(monday.year, monday.month, monday.day + d))] ?? 0;
    }
    return sum;
  }

  Future<void> tap() async {
    final s = state;
    if (s.complete) return;
    final feedback = ref.read(tasbeehFeedbackProvider);
    final history = {...s.history, today: (s.history[today] ?? 0) + 1};
    if (s.fatimah) {
      final n = s.stepCount + 1;
      if (n >= fatimahSteps[s.step].$2) {
        feedback.target();
        state = s.step < fatimahSteps.length - 1
            ? s.copyWith(step: s.step + 1, stepCount: 0, history: history)
            : s.copyWith(stepCount: n, history: history);
      } else {
        if (s.vibrate) feedback.tap();
        state = s.copyWith(stepCount: n, history: history);
      }
    } else {
      final n = (s.counts[s.phrase] ?? 0) + 1;
      if (n == s.currentTarget) {
        feedback.target();
      } else if (s.vibrate) {
        feedback.tap();
      }
      state = s.copyWith(counts: {...s.counts, s.phrase: n}, history: history);
    }
    await _save(history: true);
  }

  void _set(TasbeehState s) {
    state = s;
    unawaited(_save());
  }

  /// Back to zero: this phrase, or Tasbeeh Fatimah from the start.
  void reset() => _set(state.fatimah ? state.copyWith(step: 0, stepCount: 0) : state.copyWith(counts: {...state.counts, state.phrase: 0}));
  void select(String id) => _set(state.copyWith(phrase: id, fatimah: false));
  void useFatimah(bool on) => _set(state.copyWith(fatimah: on, step: 0, stepCount: 0));
  void setVibrate(bool on) => _set(state.copyWith(vibrate: on));
  void setTarget(int t) => _set(state.copyWith(targets: {...state.targets, state.phrase: t.clamp(1, 100000)}));
  void setCustom(String words) => _set(state.copyWith(
        custom: words.trim().isEmpty ? 'My dhikr' : words.trim(),
        phrase: customPhraseId,
        fatimah: false,
      ));
}

final tasbeehProvider = NotifierProvider<TasbeehController, TasbeehState>(TasbeehController.new);

class TasbeehTab extends ConsumerWidget {
  const TasbeehTab({super.key, this.footer});

  /// Shown under the history (the random dhikr card).
  final Widget? footer;

  @override
  Widget build(BuildContext context, WidgetRef ref) => AsyncView(
        value: ref.watch(readSideProvider),
        onRetry: () => ref.invalidate(readSideProvider),
        builder: (side) => side.tasbeeh
            ? TasbeehCounter(footer: footer)
            : const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('The tasbeeh counter is not open yet.'))),
      );
}

const _voiceHelp = 'Turn on Count by voice and say the dhikr you picked. Each time the phone hears it, '
    'the count goes up by one.\n\n'
    'The microphone is on only while the pulsing mic shows; tap Stop to turn it off. Rattil records '
    'nothing and keeps no sound or words.\n\n'
    "Words are recognised by your phone's own speech service. Some phones do this on the phone; others "
    'send the sound to their speech service (Google or Apple) to work out the words, as they do for '
    'dictation.\n\n'
    'If your phone has no Arabic speech recognition, "Count each phrase I say" counts by sound instead: '
    'each phrase followed by a short pause is one. It does not check the words.';

class TasbeehCounter extends ConsumerStatefulWidget {
  const TasbeehCounter({super.key, this.footer});
  final Widget? footer;

  @override
  ConsumerState<TasbeehCounter> createState() => _TasbeehCounterState();
}

class _TasbeehCounterState extends ConsumerState<TasbeehCounter> {
  late final AppLifecycleListener _life;
  late final VoiceCounter _voice;

  @override
  void initState() {
    super.initState();
    _voice = ref.read(voiceCounterProvider.notifier);
    // The microphone goes off when the app is put away.
    _life = AppLifecycleListener(onHide: _stopVoice, onPause: _stopVoice);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // ... and when this page is not on screen (another tab or space).
    if (!TickerMode.valuesOf(context).enabled) _stopVoice();
  }

  void _stopVoice() {
    if (ref.read(voiceCounterProvider).on) unawaited(_voice.stop());
  }

  @override
  void dispose() {
    _life.dispose();
    unawaited(_voice.stop());
    super.dispose();
  }

  Future<void> _startVoice() async {
    final ctrl = ref.read(tasbeehProvider.notifier);
    await _voice.start(keys: ref.read(tasbeehProvider).voiceKeys, onCount: ctrl.tap);
  }

  Future<void> _reset() async {
    final s = ref.read(tasbeehProvider);
    final ok = await confirmAction(
      context,
      title: 'Start again?',
      message: s.fatimah ? 'Tasbeeh Fatimah goes back to the first step.' : 'The count for ${s.currentLabel} goes back to 0.',
      confirm: 'Start again',
    );
    if (ok) ref.read(tasbeehProvider.notifier).reset();
  }

  Future<void> _changeDhikr() async {
    final r = await showTextDialog<bool>(context,
        title: 'Your dhikr', label: 'What you are saying', hint: 'e.g. Astaghfirullah', actions: const [('Use', true)]);
    if (r != null) ref.read(tasbeehProvider.notifier).setCustom(r.$2);
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(tasbeehProvider);
    final ctrl = ref.read(tasbeehProvider.notifier);
    final voice = ref.watch(voiceCounterProvider);
    final text = Theme.of(context).textTheme;
    // The voice counter follows the phrase (a new pick or the next step).
    ref.listen(tasbeehProvider.select((s) => s.currentId), (_, _) => _voice.listenFor(ref.read(tasbeehProvider).voiceKeys));

    final today = ctrl.today;
    final days = (s.history.entries.where((e) => e.key != today).toList()..sort((a, b) => b.key.compareTo(a.key))).take(6).toList();
    final now = ref.read(tasbeehClockProvider)();
    String dayName(String key) {
      final d = DateTime.tryParse(key);
      if (d == null) return key;
      final y = DateTime(now.year, now.month, now.day - 1);
      if (d.year == y.year && d.month == y.month && d.day == y.day) return 'Yesterday';
      return weekdayDate(d);
    }

    final phrase = s.current;
    final progress = s.currentTarget == 0 ? 0.0 : (s.currentCount / s.currentTarget).clamp(0, 1).toDouble();
    return ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
      // The phrase picker.
      SingleChildScrollView(
        key: const ValueKey('tasbeeh-phrases'),
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          for (final p in tasbeehPhrases) ...[
            PillChoice(
              key: ValueKey('phrase-${p.id}'),
              label: p.label,
              selected: s.currentId == p.id,
              onSelected: () => ctrl.select(p.id),
            ),
            const SizedBox(width: 6),
          ],
          PillChoice(
            key: const ValueKey('phrase-custom'),
            label: 'Custom',
            selected: s.currentId == customPhraseId,
            onSelected: () => s.custom == 'My dhikr' ? _changeDhikr() : ctrl.select(customPhraseId),
          ),
        ]),
      ),
      // From the dhikr to the ring, one tap counts one (B-218).
      Semantics(
        button: true,
        label: 'Count ${s.currentLabel}, ${s.currentCount} of ${s.currentTarget}',
        excludeSemantics: true,
        child: GestureDetector(
          key: const ValueKey('tasbeeh-tap'),
          behavior: HitTestBehavior.opaque,
          onTap: s.complete ? null : ctrl.tap,
          child: Column(children: [
            const SizedBox(height: 12),
            if (phrase != null)
              Text(
                phrase.arabic,
                key: const ValueKey('tasbeeh-arabic'),
                textAlign: TextAlign.center,
                textDirection: TextDirection.rtl,
                style: arabicStyle(30, color: RattilColors.ink),
              ),
            if (phrase != null) const SizedBox(height: 8),
            Text(s.currentLabel,
                key: const ValueKey('tasbeeh-label'), textAlign: TextAlign.center, style: text.titleMedium, maxLines: 2, overflow: TextOverflow.ellipsis),
            if (phrase != null && phrase.meaning.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 2, 24, 0),
                child: Text(phrase.meaning,
                    key: const ValueKey('tasbeeh-meaning'),
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: text.bodyMedium?.copyWith(color: RattilColors.ink2)),
              ),
            if (s.fatimah)
              Text('Tasbeeh Fatimah · Step ${s.step + 1} of ${fatimahSteps.length}', textAlign: TextAlign.center, style: text.bodySmall),
            const SizedBox(height: 10),
            SizedBox.square(
              dimension: 220,
              // A thin dial ring round a frosted centre, as in the design.
              child: Stack(fit: StackFit.expand, children: [
                CircularProgressIndicator(value: progress, strokeWidth: 3, strokeCap: StrokeCap.round),
                Padding(
                  padding: const EdgeInsets.all(14),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: s.complete || s.reached ? const Color(0xD9FFFFFF) : const Color(0x8CFFFFFF),
                      border: Border.all(color: RattilColors.glassEdge),
                    ),
                    child: Center(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text('${s.currentCount}', key: const ValueKey('tasbeeh-count'), style: text.displayLarge?.copyWith(fontWeight: FontWeight.w300)),
                        Text(
                          s.complete ? 'Done' : (s.reached ? 'Target reached' : 'of ${s.currentTarget}'),
                          style: text.titleMedium,
                        ),
                      ]),
                    ),
                  ),
                ),
              ]),
            ),
          ]),
        ),
      ),
      const SizedBox(height: 4),
      Wrap(alignment: WrapAlignment.center, spacing: 4, children: [
        TextButton.icon(
            key: const ValueKey('tasbeeh-reset'), onPressed: _reset, icon: const Icon(Icons.restart_alt), label: const Text('Start again')),
        TextButton.icon(
          key: const ValueKey('tasbeeh-customize'),
          onPressed: () => showModalBottomSheet<void>(
              context: context, useRootNavigator: true, showDragHandle: true, isScrollControlled: true, builder: (_) => const TasbeehCustomize()),
          icon: const Icon(Icons.tune),
          label: const Text('Customize'),
        ),
        if (ref.watch(voiceSupportedProvider) && !voice.on)
          TextButton.icon(
            key: const ValueKey('tasbeeh-voice'),
            onPressed: _startVoice,
            icon: const Icon(Icons.mic_none),
            label: const Text('Voice'),
          ),
      ]),
      if (voice.on || voice.problem != VoiceProblem.none) _VoicePanel(state: voice, label: s.currentLabel),
      Glass(
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text('Today ${ctrl.todayTotal}', key: const ValueKey('tasbeeh-today'), style: text.titleMedium)),
            Text('This week ${ctrl.weekTotal}', key: const ValueKey('tasbeeh-week'), style: text.bodySmall),
          ]),
          for (final d in days)
            ListTile(dense: true, contentPadding: EdgeInsets.zero, title: Text(dayName(d.key)), trailing: Text('${d.value}')),
        ]),
      ),
      if (widget.footer != null) ...[const SizedBox(height: 12), widget.footer!],
    ]);
  }
}

/// While voice counting is on: a pulsing mic, what it listens for, Stop.
/// With a problem: what to do next.
class _VoicePanel extends ConsumerWidget {
  const _VoicePanel({required this.state, required this.label});
  final VoiceState state;
  final String label;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final voice = ref.read(voiceCounterProvider.notifier);
    final text = Theme.of(context).textTheme;
    final info = IconButton(
      tooltip: 'About voice counting',
      icon: const Icon(Icons.info_outline, size: 20),
      onPressed: () => InfoButton.show(context, title: 'Count by voice', text: _voiceHelp),
    );
    Widget card(List<Widget> children) => Glass(
          key: const ValueKey('voice-panel'),
          margin: const EdgeInsets.only(top: 4),
          padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
        );
    switch (state.problem) {
      case VoiceProblem.denied:
        return card([
          Row(children: [
            const Expanded(child: Text('Rattil needs the microphone to count by voice.')),
            info,
          ]),
          Wrap(spacing: 8, children: [
            FilledButton(
              key: const ValueKey('voice-settings'),
              onPressed: () => ref.read(openPhoneSettingsProvider)(),
              child: const Text('Open settings'),
            ),
            TextButton(onPressed: voice.dismiss, child: const Text('Not now')),
          ]),
        ]);
      case VoiceProblem.noArabic:
        return card([
          Row(children: [
            const Expanded(child: Text('This phone cannot recognise Arabic speech.')),
            info,
          ]),
          Wrap(spacing: 8, children: [
            FilledButton(
              key: const ValueKey('voice-sounds'),
              onPressed: () => voice.startSounds(onCount: ref.read(tasbeehProvider.notifier).tap),
              child: const Text('Count each phrase I say'),
            ),
            TextButton(onPressed: voice.dismiss, child: const Text('Not now')),
          ]),
        ]);
      case VoiceProblem.unavailable:
        return card([
          Row(children: [
            const Expanded(child: Text('Voice counting is not available on this phone.')),
            info,
          ]),
          TextButton(onPressed: voice.dismiss, child: const Text('OK')),
        ]);
      case VoiceProblem.none:
        final sounds = state.mode == VoiceMode.sounds;
        return card([
          Row(children: [
            const _PulsingMic(),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(state.mode == VoiceMode.starting ? 'Starting the microphone' : (sounds ? 'Counting phrases by sound' : 'Listening for $label'),
                    key: const ValueKey('voice-status'), style: text.titleSmall),
                Text(sounds ? 'Each phrase and a short pause counts one.' : 'Nothing is recorded.', style: text.bodySmall),
              ]),
            ),
            info,
          ]),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              key: const ValueKey('voice-stop'),
              onPressed: voice.stop,
              icon: const Icon(Icons.stop),
              label: const Text('Stop'),
            ),
          ),
        ]);
    }
  }
}

class _PulsingMic extends StatefulWidget {
  const _PulsingMic();

  @override
  State<_PulsingMic> createState() => _PulsingMicState();
}

class _PulsingMicState extends State<_PulsingMic> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        key: const ValueKey('voice-mic'),
        opacity: Tween(begin: .35, end: 1.0).animate(_c),
        child: const CircleAvatar(
          radius: 18,
          backgroundColor: RattilColors.ink,
          child: Icon(Icons.mic, color: Colors.white, size: 20),
        ),
      );
}

/// Target, Tasbeeh Fatimah, vibration and the person's own dhikr.
class TasbeehCustomize extends ConsumerWidget {
  const TasbeehCustomize({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(tasbeehProvider);
    final ctrl = ref.read(tasbeehProvider.notifier);
    final text = Theme.of(context).textTheme;
    final target = s.targetOf(s.phrase);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text('Customize', style: text.titleLarge),
          const SizedBox(height: 12),
          Text(s.fatimah ? 'Target (Tasbeeh Fatimah sets its own)' : 'Target for ${s.currentLabel}', style: text.titleSmall),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 4, children: [
            for (final t in tasbeehTargets)
              PillChoice(
                key: ValueKey('target-$t'),
                label: '$t',
                selected: !s.fatimah && target == t,
                onSelected: s.fatimah ? () {} : () => ctrl.setTarget(t),
              ),
            PillChoice(
              key: const ValueKey('target-custom'),
              label: tasbeehTargets.contains(target) ? 'Custom' : 'Custom: $target',
              selected: !s.fatimah && !tasbeehTargets.contains(target),
              onSelected: s.fatimah
                  ? () {}
                  : () async {
                      final r = await showTextDialog<bool>(context,
                          title: 'Target', label: 'How many times', hint: 'e.g. 500', actions: const [('Set', true)]);
                      final n = int.tryParse(r?.$2.trim() ?? '');
                      if (n != null && n > 0) ctrl.setTarget(n);
                    },
            ),
          ]),
          const SizedBox(height: 8),
          SwitchListTile(
            key: const ValueKey('customize-fatimah'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Tasbeeh Fatimah'),
            subtitle: const Text('33 SubhanAllah, 33 Alhamdulillah, 34 Allahu Akbar'),
            value: s.fatimah,
            onChanged: ctrl.useFatimah,
          ),
          SwitchListTile(
            key: const ValueKey('customize-vibrate'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Vibrate on each tap'),
            subtitle: const Text('A stronger one and a sound at the target'),
            value: s.vibrate,
            onChanged: ctrl.setVibrate,
          ),
          ListTile(
            key: const ValueKey('customize-own'),
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.edit_outlined),
            title: const Text('Change dhikr'),
            subtitle: Text('Your own: ${s.custom}', maxLines: 1, overflow: TextOverflow.ellipsis),
            onTap: () async {
              final r = await showTextDialog<bool>(context,
                  title: 'Your dhikr', label: 'What you are saying', hint: 'e.g. Astaghfirullah', actions: const [('Use', true)]);
              if (r != null) ctrl.setCustom(r.$2);
            },
          ),
        ]),
      ),
    );
  }
}
