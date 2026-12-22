import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../companion/dial_ring.dart';
import '../companion/hijri_screen.dart' show weekdayDate;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/session.dart';
import '../../data/reader_repository.dart';
import '../../shared/async_view.dart';
import '../../shared/text_dialog.dart';

/// The common tasbeeh after prayer, as one sequence. Labels are
/// transliterations only: no Arabic is typed here (the Adhkar dataset has
/// no entry for these three on their own).
const afterPrayerSequence = [('SubhanAllah', 33), ('Alhamdulillah', 33), ('Allahu Akbar', 34)];
const tasbeehTargets = [33, 34, 99, 100];

/// Today's date for the counter's history. Tests fix it.
final tasbeehClockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

class TasbeehState {
  const TasbeehState({
    this.sequence = true,
    this.step = 0,
    this.label = 'SubhanAllah',
    this.target = 33,
    this.count = 0,
    this.complete = false,
    this.history = const {},
  });

  /// After-prayer sequence, or the person's own dhikr.
  final bool sequence;
  final int step;
  final String label;
  final int target;
  final int count;

  /// Reached the target (and, in the sequence, the last step).
  final bool complete;

  /// Day (yyyy-mm-dd) -> taps that day.
  final Map<String, int> history;

  String get currentLabel => sequence ? afterPrayerSequence[step].$1 : label;
  int get currentTarget => sequence ? afterPrayerSequence[step].$2 : target;

  TasbeehState copyWith({bool? sequence, int? step, String? label, int? target, int? count, bool? complete, Map<String, int>? history}) =>
      TasbeehState(
        sequence: sequence ?? this.sequence,
        step: step ?? this.step,
        label: label ?? this.label,
        target: target ?? this.target,
        count: count ?? this.count,
        complete: complete ?? this.complete,
        history: history ?? this.history,
      );
}

String _day(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Counts taps; keeps each day's total on the phone, per person.
class TasbeehController extends Notifier<TasbeehState> {
  String get _key => 'tasbeeh.${ref.read(sessionProvider)?.id ?? 'nobody'}.log';

  @override
  TasbeehState build() {
    ref.watch(sessionProvider);
    unawaited(_load());
    return const TasbeehState();
  }

  Future<void> _load() async {
    final raw = (await SharedPreferences.getInstance()).getString(_key);
    if (raw == null || !ref.mounted) return;
    state = state.copyWith(history: {for (final e in (jsonDecode(raw) as Map).entries) e.key as String: (e.value as num).toInt()});
  }

  String get today => _day(ref.read(tasbeehClockProvider)());
  int get todayTotal => state.history[today] ?? 0;

  Future<void> tap() async {
    if (state.complete) return;
    final history = {...state.history, today: (state.history[today] ?? 0) + 1};
    final count = state.count + 1;
    if (count >= state.currentTarget) {
      unawaited(HapticFeedback.vibrate());
      unawaited(HapticFeedback.heavyImpact());
      if (state.sequence && state.step < afterPrayerSequence.length - 1) {
        state = state.copyWith(step: state.step + 1, count: 0, history: history);
      } else {
        state = state.copyWith(count: count, complete: true, history: history);
      }
    } else {
      state = state.copyWith(count: count, history: history);
    }
    // Keep about a month of history.
    final keep = Map.fromEntries((history.entries.toList()..sort((a, b) => b.key.compareTo(a.key))).take(31));
    await (await SharedPreferences.getInstance()).setString(_key, jsonEncode(keep));
  }

  void reset() => state = state.copyWith(step: 0, count: 0, complete: false);
  void useSequence(bool on) => state = state.copyWith(sequence: on, step: 0, count: 0, complete: false);
  void setTarget(int t) => state = state.copyWith(target: t.clamp(1, 100000), count: 0, complete: false);
  void setLabel(String l) => state = state.copyWith(label: l.trim().isEmpty ? 'My dhikr' : l.trim(), count: 0, complete: false);
}

final tasbeehProvider = NotifierProvider<TasbeehController, TasbeehState>(TasbeehController.new);

class TasbeehTab extends ConsumerWidget {
  const TasbeehTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => AsyncView(
        value: ref.watch(readSideProvider),
        onRetry: () => ref.invalidate(readSideProvider),
        builder: (side) => side.tasbeeh
            ? const TasbeehCounter()
            : const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('The tasbeeh counter is not open yet.'))),
      );
}

class TasbeehCounter extends ConsumerWidget {
  const TasbeehCounter({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(tasbeehProvider);
    final ctrl = ref.read(tasbeehProvider.notifier);
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final today = ctrl.today;
    // Earlier days (today is the total above), newest first.
    final days = (s.history.entries.where((e) => e.key != today).toList()..sort((a, b) => b.key.compareTo(a.key))).take(6).toList();
    final now = ref.read(tasbeehClockProvider)();
    String dayName(String key) {
      final d = DateTime.tryParse(key);
      if (d == null) return key;
      final y = DateTime(now.year, now.month, now.day - 1);
      if (d.year == y.year && d.month == y.month && d.day == y.day) return 'Yesterday';
      return weekdayDate(d);
    }
    return ListView(padding: const EdgeInsets.all(16), children: [
      SegmentedButton<bool>(
        segments: const [
          ButtonSegment(value: true, label: Text('After prayer')),
          ButtonSegment(value: false, label: Text('My own dhikr')),
        ],
        selected: {s.sequence},
        showSelectedIcon: false,
        onSelectionChanged: (v) => ctrl.useSequence(v.first),
      ),
      if (!s.sequence) ...[
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
          ActionChip(
            avatar: const Icon(Icons.edit_outlined, size: 18),
            label: Text('Change dhikr: ${s.label}'),
            onPressed: () async {
              final r = await showTextDialog<bool>(context,
                  title: 'Your dhikr', label: 'What you are saying', hint: 'e.g. Astaghfirullah', actions: const [('Use', true)]);
              if (r != null) ctrl.setLabel(r.$2);
            },
          ),
          for (final t in tasbeehTargets)
            PillChoice(label: '$t', selected: s.target == t, onSelected: () => ctrl.setTarget(t)),
          PillChoice(
            label: tasbeehTargets.contains(s.target) ? 'Custom' : 'Custom: ${s.target}',
            selected: !tasbeehTargets.contains(s.target),
            onSelected: () async {
              final r = await showTextDialog<bool>(context, title: 'Target', label: 'How many times', hint: 'e.g. 500', actions: const [('Set', true)]);
              final n = int.tryParse(r?.$2.trim() ?? '');
              if (n != null && n > 0) ctrl.setTarget(n);
            },
          ),
        ]),
      ],
      const SizedBox(height: 16),
      Text(s.currentLabel, textAlign: TextAlign.center, style: text.headlineSmall),
      if (s.sequence)
        Text('Step ${s.step + 1} of ${afterPrayerSequence.length}', textAlign: TextAlign.center),
      const SizedBox(height: 12),
      Center(
        child: SizedBox.square(
          dimension: 240,
          // A thin dial ring round a frosted button, as in the design.
          child: Stack(fit: StackFit.expand, children: [
            CircularProgressIndicator(
              value: s.currentTarget == 0 ? 0 : (s.count / s.currentTarget).clamp(0, 1).toDouble(),
              strokeWidth: 3,
              strokeCap: StrokeCap.round,
            ),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Material(
                key: const ValueKey('tasbeeh-tap'),
                shape: const CircleBorder(side: BorderSide(color: RattilColors.glassEdge)),
                color: s.complete ? scheme.tertiaryContainer : const Color(0x8CFFFFFF),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: s.complete ? null : ctrl.tap,
                  child: Center(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text('${s.count}', style: text.displayLarge?.copyWith(fontWeight: FontWeight.w300)),
                      Text(s.complete ? 'Complete' : 'of ${s.currentTarget}', style: text.titleMedium),
                    ]),
                  ),
                ),
              ),
            ),
          ]),
        ),
      ),
      const SizedBox(height: 8),
      Center(child: TextButton.icon(onPressed: ctrl.reset, icon: const Icon(Icons.restart_alt), label: const Text('Start again'))),
      Glass(
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Today: ${ctrl.todayTotal}', style: text.titleMedium),
          for (final d in days)
            ListTile(dense: true, contentPadding: EdgeInsets.zero, title: Text(dayName(d.key)), trailing: Text('${d.value}')),
        ]),
      ),
    ]);
  }
}
