import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/theme.dart';
import '../../data/ayah_range.dart';
import '../../data/reader_repository.dart';
import '../../data/surah_names.dart';
import 'quran_audio.dart';
import 'quran_data.dart';

/// R6-2: the Memorise player, one sheet used everywhere (the Quran page's
/// ayah menu, and the lesson and homework ranges a Teacher or QC records).
/// It plays [AyahRange] through the one Quran player, so the bar, the
/// phone's notification, phone-call pause and Stop keep working.

/// "Repeat the range" choices; 0 is "Until I stop".
const memoriseLoopChoices = [1, 3, 5, 10, 0];

/// "Repeat each ayah" choices.
const memoriseEachChoices = [1, 2, 3, 5];

/// "Pause between repeats" choices, in seconds.
const memoriseGapChoices = [0, 2, 5];

const _loopsKey = 'memorise.loops';
const _eachKey = 'memorise.each';

/// The last "repeat the range" and "repeat each ayah" choices (speed and
/// the pause are kept by the player itself).
class MemoriseChoices extends Notifier<({int loops, int each})> {
  @override
  ({int loops, int each}) build() {
    unawaited(SharedPreferences.getInstance().then((p) {
      final loops = p.getInt(_loopsKey), each = p.getInt(_eachKey);
      if (!ref.mounted) return;
      state = (
        loops: loops != null && memoriseLoopChoices.contains(loops) ? loops : state.loops,
        each: each != null && memoriseEachChoices.contains(each) ? each : state.each,
      );
    }));
    return (loops: 3, each: 1);
  }

  Future<void> setLoops(int loops) async {
    state = (loops: loops, each: state.each);
    await (await SharedPreferences.getInstance()).setInt(_loopsKey, loops);
  }

  Future<void> setEach(int each) async {
    state = (loops: state.loops, each: each);
    await (await SharedPreferences.getInstance()).setInt(_eachKey, each);
  }
}

final memoriseChoicesProvider = NotifierProvider<MemoriseChoices, ({int loops, int each})>(MemoriseChoices.new);

/// Whether listening is on for this person (the Admin's Read side switch,
/// narrowed by their modules). Listen buttons show only when it is.
bool listeningOn(WidgetRef ref) => ref.watch(readSideProvider).value?.audio ?? false;

/// Opens the Memorise player for [range]. With [adjustable] the last ayah
/// can be moved (from the Quran page's "Memorise from here…").
///
/// Callers hide their button when [listeningOn] is false; the sheet says
/// listening is off if it is opened anyway.
Future<void> showMemoriseSheet(BuildContext context, AyahRange range, {bool adjustable = false}) =>
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      builder: (_) => MemoriseSheet(range: range, adjustable: adjustable),
    );

/// "▶ Listen and memorise" for a range; nothing when listening is off.
class MemoriseButton extends ConsumerWidget {
  const MemoriseButton({super.key, required this.range, this.label = 'Listen and memorise'});
  final AyahRange range;
  final String label;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!listeningOn(ref)) return const SizedBox.shrink();
    return FilledButton.icon(
      key: ValueKey('memorise-${range.label}'),
      onPressed: () => showMemoriseSheet(context, range),
      icon: const Icon(Icons.play_arrow),
      label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
    );
  }
}

/// "Aal-i-Imraan 3:12–3:21", or "Al-Baqara 2:280 – Aal-i-Imraan 3:5"
/// across surahs. Names come from the bundled surah names.
String ayahRangeTitle(AyahRange r, List<String>? names) => r.fromSurah == r.toSurah
    ? '${surahLabel(names, r.fromSurah)} ${r.label}'
    : '${surahLabel(names, r.fromSurah)} ${r.fromRef} – ${surahLabel(names, r.toSurah)} ${r.toRef}';

/// R6-3: a lesson's and its homework's ayahs, each as a line of text
/// ("Lesson ayahs: Aal-i-Imraan 3:12–3:21") with "▶ Listen and memorise"
/// under it. One line when both are the same range. The text shows even
/// when listening is off; only the button hides. Nothing when neither is set.
class LessonRanges extends ConsumerWidget {
  const LessonRanges({super.key, this.lesson, this.homework, this.padding = EdgeInsets.zero});
  final AyahRange? lesson;
  final AyahRange? homework;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = lesson, h = homework;
    if (l == null && h == null) return const SizedBox.shrink();
    final names = ref.watch(surahNamesProvider).value;
    final rows = <(String, AyahRange)>[
      if (l != null && l == h) ('Lesson and homework ayahs', l) else ...[
        if (l != null) ('Lesson ayahs', l),
        if (h != null) ('Homework ayahs', h),
      ],
    ];
    final on = listeningOn(ref);
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: padding,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        for (final (what, r) in rows) ...[
          Text('$what: ${ayahRangeTitle(r, names)}', key: ValueKey('ayah-range-${r.label}'), style: text.bodyMedium),
          if (on)
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 4),
              child: MemoriseButton(range: r),
            ),
        ],
      ]),
    );
  }
}

class MemoriseSheet extends ConsumerStatefulWidget {
  const MemoriseSheet({super.key, required this.range, this.adjustable = false});
  final AyahRange range;
  final bool adjustable;

  @override
  ConsumerState<MemoriseSheet> createState() => _MemoriseSheetState();
}

class _MemoriseSheetState extends ConsumerState<MemoriseSheet> {
  late AyahRange _range = widget.range;

  bool _mine(QuranAudioState a) => a.active && a.span == _range;

  Future<void> _play(QuranAudioState audio) async {
    final ctrl = ref.read(quranAudioProvider.notifier);
    if (_mine(audio)) return ctrl.togglePause();
    final c = ref.read(memoriseChoicesProvider);
    await ctrl.playRange(_range, loops: c.loops, each: c.each);
  }

  @override
  Widget build(BuildContext context) {
    final side = ref.watch(readSideProvider).value;
    final text = Theme.of(context).textTheme;
    final quran = ref.watch(quranProvider).value;
    final r = _range;
    String name(int s) => quran?.surah(s).name ?? 'Surah $s';
    final title = r.fromSurah == r.toSurah ? '${name(r.fromSurah)} ${r.label}' : '${name(r.fromSurah)} – ${name(r.toSurah)} · ${r.label}';
    final body = side == null || !side.audio
        ? [
            Padding(
              key: const ValueKey('memorise-off'),
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Text(
                side == null ? 'Loading...' : 'Listening is not open yet. The ranges still show as text.',
                textAlign: TextAlign.center,
              ),
            ),
          ]
        : _controls(context, side, quran);
    return SafeArea(
      child: SingleChildScrollView(
        key: const ValueKey('memorise-sheet'),
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Listen and memorise', style: text.titleMedium),
            const SizedBox(height: 2),
            Text(title, key: const ValueKey('memorise-range'), style: text.bodyMedium?.copyWith(color: RattilColors.ink2)),
            ...body,
          ],
        ),
      ),
    );
  }

  List<Widget> _controls(BuildContext context, ReadSide side, QuranText? quran) {
    final audio = ref.watch(quranAudioProvider);
    final choices = ref.watch(memoriseChoicesProvider);
    final ctrl = ref.read(quranAudioProvider.notifier);
    final text = Theme.of(context).textTheme;
    final mine = _mine(audio);
    final reciters = side.reciters;
    final reciter = reciters.where((r) => r.id == audio.reciterId).firstOrNull ?? reciters.firstOrNull;

    Widget heading(String s) => Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 4),
          child: Text(s, style: text.labelLarge),
        );
    Widget chips<T>(String key, List<T> values, T selected, String Function(T) label, ValueChanged<T> pick) => Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            for (final v in values)
              ChoiceChip(
                key: ValueKey('memorise-$key-$v'),
                label: Text(label(v)),
                selected: v == selected,
                showCheckmark: false,
                onSelected: (_) => pick(v),
              ),
          ],
        );

    final pill = IconButton.styleFrom(backgroundColor: RattilColors.ink, foregroundColor: Colors.white);
    final status = mine
        ? audio.label
        : audio.active
            ? 'Another recitation is playing. Play starts this range instead.'
            : 'Ready: ayah ${_range.fromSurah}:${_range.fromAyah}';
    final last = quran?.surah(_range.toSurah).ayahCount ?? _range.toAyah;
    final minEnd = _range.toSurah == _range.fromSurah ? _range.fromAyah : 1;

    return [
      if (widget.adjustable)
        Row(children: [
          Expanded(child: Text('To ayah ${_range.toSurah}:${_range.toAyah}', key: const ValueKey('memorise-to'))),
          IconButton(
            tooltip: 'One ayah less',
            icon: const Icon(Icons.remove),
            onPressed: _range.toAyah > minEnd ? () => setState(() => _range = _withEnd(_range.toAyah - 1)) : null,
          ),
          IconButton(
            tooltip: 'One ayah more',
            icon: const Icon(Icons.add),
            onPressed: _range.toAyah < last ? () => setState(() => _range = _withEnd(_range.toAyah + 1)) : null,
          ),
        ]),
      const SizedBox(height: 8),
      Text(status, key: const ValueKey('memorise-status'), style: text.bodyMedium, maxLines: 2, overflow: TextOverflow.ellipsis),
      const SizedBox(height: 6),
      Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
        IconButton(
          key: const ValueKey('memorise-previous'),
          tooltip: 'Previous ayah',
          icon: const Icon(Icons.skip_previous),
          onPressed: mine ? ctrl.previous : null,
        ),
        IconButton.filled(
          key: const ValueKey('memorise-play'),
          tooltip: mine && audio.playing ? 'Pause' : 'Play',
          style: pill,
          iconSize: 28,
          icon: Icon(mine && audio.playing ? Icons.pause : Icons.play_arrow, color: Colors.white),
          onPressed: () => _play(audio),
        ),
        IconButton(
          key: const ValueKey('memorise-next'),
          tooltip: 'Next ayah',
          icon: const Icon(Icons.skip_next),
          onPressed: mine ? ctrl.next : null,
        ),
        IconButton(
          key: const ValueKey('memorise-stop'),
          tooltip: 'Stop',
          icon: const Icon(Icons.stop),
          onPressed: mine ? ctrl.stop : null,
        ),
      ]),
      if (reciters.length > 1)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: PopupMenuButton<String>(
            key: const ValueKey('memorise-reciter'),
            tooltip: 'Choose the reciter',
            onSelected: ctrl.chooseReciter,
            itemBuilder: (_) => [
              for (final r in reciters) CheckedPopupMenuItem(value: r.id, checked: r.id == reciter?.id, child: Text(r.name)),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.record_voice_over_outlined, size: 18, color: RattilColors.ink),
                const SizedBox(width: 6),
                Flexible(child: Text(reciter?.name ?? 'Reciter', maxLines: 1, overflow: TextOverflow.ellipsis)),
                const Icon(Icons.expand_more, size: 18),
              ]),
            ),
          ),
        ),
      heading('Repeat the range'),
      chips('loops', memoriseLoopChoices, choices.loops, (v) => v == 0 ? 'Until I stop' : '$v×', (v) {
        unawaited(ref.read(memoriseChoicesProvider.notifier).setLoops(v));
        if (mine) ctrl.setLoops(v);
      }),
      heading('Repeat each ayah'),
      chips('each', memoriseEachChoices, choices.each, (v) => '$v×', (v) {
        unawaited(ref.read(memoriseChoicesProvider.notifier).setEach(v));
        if (mine) ctrl.setRepeat(v);
      }),
      heading('Speed'),
      chips('speed', memoriseSpeeds, audio.speed, speedLabel, (v) => unawaited(ctrl.setSpeed(v))),
      heading('Pause between repeats'),
      chips('gap', memoriseGapChoices, audio.gap, (v) => '$v s', (v) => unawaited(ctrl.setGap(v))),
    ];
  }

  AyahRange _withEnd(int ayah) =>
      AyahRange(fromSurah: _range.fromSurah, fromAyah: _range.fromAyah, toSurah: _range.toSurah, toAyah: ayah);
}
