import 'package:material_ui/material_ui.dart';

/// Arabic letters (with harakat and Arabic punctuation).
final _arabicRun = RegExp(r'[\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF\uFB50-\uFDFF\uFE70-\uFEFF]+(?:[\s\u060C\u061B\u061F]+[\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF\uFB50-\uFDFF\uFE70-\uFEFF]+)*');

/// How much larger Arabic shows next to English (B-113).
const arabicScale = 1.2;

/// The parts of [text]: (piece, isArabic).
List<(String, bool)> arabicRuns(String text) {
  final out = <(String, bool)>[];
  var at = 0;
  for (final m in _arabicRun.allMatches(text)) {
    if (m.start > at) out.add((text.substring(at, m.start), false));
    out.add((m.group(0)!, true));
    at = m.end;
  }
  if (at < text.length) out.add((text.substring(at), false));
  return out;
}

/// Notes in English that may quote Arabic (an ayah, a word to revise): the
/// Arabic shows in the Quran font at about 1.2x, right to left.
class ArabicAwareText extends StatelessWidget {
  const ArabicAwareText(this.text, {super.key, this.style});
  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final runs = arabicRuns(text);
    if (runs.every((r) => !r.$2)) return Text(text, style: style);
    final base = style ?? DefaultTextStyle.of(context).style;
    final size = (base.fontSize ?? 14) * arabicScale;
    return Text.rich(TextSpan(style: base, children: [
      for (final (piece, arabic) in runs)
        arabic
            ? TextSpan(text: '\u2067$piece\u2069', style: TextStyle(fontFamily: 'AmiriQuran', fontSize: size, height: 1.6))
            : TextSpan(text: piece),
    ]));
  }
}
