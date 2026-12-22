import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The bundled Quran text (Tanzil Uthmani 1.1, verbatim; see
/// assets/quran/SOURCE.md). It is read from the file as is and never
/// changed by the app.
const quranAsset = 'assets/quran/quran_uthmani_v1.json';
const surahNamesAsset = 'assets/quran/surah_names_en.json';

/// Optional English translation, same shape as the ayahs:
/// `{"name": ..., "source": ..., "ayahs": [[surah, ayah, "text"], ...]}`.
/// None is shipped yet (see SOURCE.md); the toggle shows when one is added.
const translationAsset = 'assets/quran/translation_en.json';

/// Reads a bundled text file. (AssetBundle.loadString hands big files to
/// another isolate, which widget tests never finish.)
Future<String> _text(AssetBundle bundle, String key) async =>
    utf8.decode((await bundle.load(key)).buffer.asUint8List());

const quranFontFamily = 'AmiriQuran';

class Surah {
  const Surah({
    required this.number,
    required this.arabicName,
    required this.name,
    required this.meaning,
    required this.ayahCount,
    required this.makki,
    required this.firstIndex,
  });

  final int number;
  final String arabicName;

  /// Transliterated, e.g. "Al-Faatiha".
  final String name;

  /// English meaning, e.g. "The Opening".
  final String meaning;
  final int ayahCount;
  final bool makki;

  /// Index of this surah's first ayah in [QuranText.ayahs].
  final int firstIndex;

  String get place => makki ? 'Makki' : 'Madani';
}

class Ayah {
  const Ayah({required this.surah, required this.number, required this.page, required this.juz, required this.text});
  final int surah;
  final int number;
  final int page;
  final int juz;
  final String text;
}

class Juz {
  const Juz({required this.number, required this.surah, required this.ayah});
  final int number;
  final int surah;
  final int ayah;
}

class QuranText {
  QuranText({required this.surahs, required this.ayahs, required this.textNotice, required this.metadataNotice, required this.source})
      : juzs = _juzs(ayahs);

  final List<Surah> surahs;
  final List<Ayah> ayahs;

  /// The Tanzil copyright notice, verbatim. Shown on "About the text".
  final String textNotice;
  final String metadataNotice;
  final String source;
  final List<Juz> juzs;

  Surah surah(int number) => surahs[number - 1];

  List<Ayah> ayahsOf(int surah) {
    final s = this.surah(surah);
    return ayahs.sublist(s.firstIndex, s.firstIndex + s.ayahCount);
  }

  Ayah ayah(int surah, int ayah) => ayahs[this.surah(surah).firstIndex + ayah - 1];

  static List<Juz> _juzs(List<Ayah> ayahs) {
    final out = <Juz>[];
    for (final a in ayahs) {
      if (out.isEmpty || out.last.number != a.juz) out.add(Juz(number: a.juz, surah: a.surah, ayah: a.number));
    }
    return out;
  }

  /// Surahs matching a search: number, name, meaning or Arabic name.
  List<Surah> search(String query) {
    final q = _fold(query);
    if (q.isEmpty) return surahs;
    final n = int.tryParse(q);
    if (n != null) return [for (final s in surahs) if ('${s.number}'.startsWith(q)) s];
    return [
      for (final s in surahs)
        if (_fold(s.name).contains(q) || _fold(s.meaning).contains(q) || s.arabicName.contains(query.trim())) s,
    ];
  }

  static String _fold(String s) => s.toLowerCase().replaceAll(RegExp(r"[^a-z0-9]"), '');

  /// Builds the text from the bundled JSON. [names] is surah_names_en.json.
  factory QuranText.fromJson(Map<String, dynamic> j, Map<String, dynamic> names) {
    final en = (names['names'] as List).cast<List>();
    final rawAyahs = (j['ayahs'] as List).cast<List>();
    final ayahs = [
      for (final a in rawAyahs)
        Ayah(
          surah: (a[0] as num).toInt(),
          number: (a[1] as num).toInt(),
          page: (a[2] as num).toInt(),
          juz: (a[3] as num).toInt(),
          text: a[4] as String,
        ),
    ];
    var first = 0;
    final surahs = <Surah>[];
    final raw = (j['surahs'] as List).cast<List>();
    for (var i = 0; i < raw.length; i++) {
      final s = raw[i];
      final count = (s[2] as num).toInt();
      surahs.add(Surah(
        number: i + 1,
        arabicName: s[0] as String,
        name: s[1] as String,
        meaning: en[i][1] as String,
        ayahCount: count,
        makki: s[3] == 'M',
        firstIndex: first,
      ));
      first += count;
    }
    return QuranText(
      surahs: surahs,
      ayahs: ayahs,
      textNotice: j['textNotice'] as String? ?? '',
      metadataNotice: j['metadataNotice'] as String? ?? '',
      source: j['source'] as String? ?? '',
    );
  }

  static Future<QuranText> load(AssetBundle bundle) async {
    final text = jsonDecode(await _text(bundle, quranAsset)) as Map<String, dynamic>;
    final names = jsonDecode(await _text(bundle, surahNamesAsset)) as Map<String, dynamic>;
    return QuranText.fromJson(text, names);
  }
}

/// An English translation, if one with a clear licence is bundled.
class QuranTranslation {
  const QuranTranslation({required this.name, required this.source, required this.byAyah});
  final String name;
  final String source;
  final Map<String, String> byAyah; // "surah:ayah" -> text

  String? of(int surah, int ayah) => byAyah['$surah:$ayah'];

  static Future<QuranTranslation?> load(AssetBundle bundle) async {
    try {
      final j = jsonDecode(await _text(bundle, translationAsset)) as Map<String, dynamic>;
      return QuranTranslation(
        name: j['name'] as String? ?? 'English',
        source: j['source'] as String? ?? '',
        byAyah: {for (final a in (j['ayahs'] as List).cast<List>()) '${a[0]}:${a[1]}': a[2] as String},
      );
    } catch (_) {
      return null; // not bundled
    }
  }
}

final quranProvider = FutureProvider<QuranText>((ref) => QuranText.load(rootBundle));
final translationProvider = FutureProvider<QuranTranslation?>((ref) => QuranTranslation.load(rootBundle));

/// Arabic-Indic digits for ayah numbers.
String arabicNumber(int n) => n.toString().split('').map((d) => String.fromCharCode(0x0660 + int.parse(d))).join();

/// For the optional Basmala header (display only, off by default; the owner
/// and the checking teacher decide). In the Tanzil text the Basmala is the
/// start of ayah 1 of every surah but Al-Fatiha (where it is ayah 1) and
/// At-Tawbah (which has none). This cuts ayah 1's own text after its first
/// four words, the Basmala, and returns both parts exactly as in the file:
/// nothing is typed or changed, and `basmala + ' ' + rest` is the ayah.
/// Returns null when the surah has no Basmala to separate, or when the
/// first four words are not the Basmala of 1:1 (compared ignoring the
/// shadda some surahs carry on the first letter).
({String basmala, String rest})? splitBasmala(QuranText quran, int surah) {
  if (surah <= 1 || surah == 9 || surah > quran.surahs.length) return null;
  final text = quran.ayah(surah, 1).text;
  final words = text.split(' ');
  if (words.length < 5) return null;
  final basmala = words.take(4).join(' ');
  String plain(String s) => s.replaceAll('\u0651', '');
  if (plain(basmala) != plain(quran.ayah(1, 1).text)) return null;
  return (basmala: basmala, rest: words.skip(4).join(' '));
}
