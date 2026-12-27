import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import 'quran_audio.dart';
import 'quran_data.dart';
import 'quran_screens.dart';

/// Marks pages that already have a [QuranPlayerBar] below them (the
/// companion spaces), so a page does not add a second one.
class QuranPlayerHost extends InheritedWidget {
  const QuranPlayerHost({super.key, required super.child});

  static bool of(BuildContext context) => context.getInheritedWidgetOfExactType<QuranPlayerHost>() != null;

  @override
  bool updateShouldNotify(QuranPlayerHost oldWidget) => false;
}

/// The one Quran player, wherever you are: surah · ayah, play/pause and
/// stop (✕). Tapping it opens the text at the ayah being recited ("Read
/// along"). Shown while a recitation is loaded, playing or paused; hidden
/// while the surah being recited is open in front (its reader has the full
/// controls).
///
/// The phone shows the same player in its notification and lock screen
/// (quran_media_session.dart), so it can be stopped from outside the app.
class QuranPlayerBar extends ConsumerWidget {
  const QuranPlayerBar({super.key, this.onReadAlong, this.margin = const EdgeInsets.fromLTRB(12, 0, 12, 6)});

  /// Opens the reader at [surah] and [ayah]. By default the reader is
  /// pushed on the nearest navigator; the Quran space opens its Read tab.
  final void Function(int surah, int ayah)? onReadAlong;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final audio = ref.watch(quranAudioProvider);
    final front = ref.watch(openReadersProvider);
    if (!audio.active || front.contains(audio.surah)) return const SizedBox.shrink();
    final s = audio.surah!, a = audio.ayah!;
    final ctrl = ref.read(quranAudioProvider.notifier);
    final name = ref.watch(quranProvider).value?.surah(s).name ?? 'Surah $s';
    final text = Theme.of(context).textTheme;
    void open() {
      final go = onReadAlong;
      if (go != null) {
        go(s, a);
      } else {
        Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => SurahReaderScreen(surah: s, startAyah: a)));
      }
    }

    final pill = IconButton.styleFrom(
      backgroundColor: RattilColors.ink,
      foregroundColor: Colors.white,
      minimumSize: const Size(40, 40),
      fixedSize: const Size(40, 40),
      padding: EdgeInsets.zero,
    );
    return Glass(
      key: const ValueKey('quran-player-bar'),
      margin: margin,
      radius: 22,
      padding: const EdgeInsets.fromLTRB(4, 2, 6, 2),
      child: Row(children: [
        Expanded(
          child: Semantics(
            button: true,
            label: 'Read along: $name, ayah $a',
            excludeSemantics: true,
            child: InkWell(
              key: const ValueKey('quran-player-open'),
              borderRadius: BorderRadius.circular(18),
              onTap: open,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
                child: Row(children: [
                  Icon(audio.playing ? Icons.graphic_eq : Icons.headphones_outlined, size: 20, color: RattilColors.ink),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('$name · Ayah $a',
                          key: const ValueKey('quran-player-title'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.titleSmall?.copyWith(color: RattilColors.ink)),
                      // R6-2: while memorising, "play 2 of 3 · round 1 of 5".
                      Text(audio.error ?? audio.detail ?? 'Read along ›',
                          key: const ValueKey('quran-player-detail'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.bodySmall?.copyWith(color: audio.error == null ? RattilColors.ink2 : RattilColors.bad)),
                    ]),
                  ),
                ]),
              ),
            ),
          ),
        ),
        IconButton.filled(
          key: const ValueKey('quran-player-toggle'),
          tooltip: audio.playing ? 'Pause' : 'Play',
          style: pill,
          icon: Icon(audio.playing ? Icons.pause : Icons.play_arrow, size: 22, color: Colors.white),
          onPressed: ctrl.togglePause,
        ),
        const SizedBox(width: 6),
        IconButton.filled(
          key: const ValueKey('quran-player-stop'),
          tooltip: 'Stop',
          style: pill,
          icon: const Icon(Icons.close, size: 20, color: Colors.white),
          onPressed: ctrl.stop,
        ),
      ]),
    );
  }
}
