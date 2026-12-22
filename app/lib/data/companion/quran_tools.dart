import '../../features/reader/quran_data.dart';

/// Pages (Madinah mushaf numbering from Tanzil metadata, 1 to 604) and
/// searching the bundled Arabic text. Nothing here changes the text: search
/// compares a folded copy and always shows the original ayah.

const quranPages = 604;

List<Ayah> ayahsOnPage(QuranText quran, int page) => [
  for (final a in quran.ayahs)
    if (a.page == page) a,
];

/// Folds Arabic for searching: drops harakat, Quranic marks and tatweel, and
/// treats the alif forms, alif maqsura and ta marbuta as their plain letters.
String foldArabic(String s) {
  final out = StringBuffer();
  for (final c in s.runes) {
    if ((c >= 0x0610 && c <= 0x061A) || (c >= 0x064B && c <= 0x065F) || c == 0x0670 || (c >= 0x06D6 && c <= 0x06ED) || c == 0x0640) {
      continue;
    }
    final mapped = switch (c) {
      0x0671 || 0x0622 || 0x0623 || 0x0625 => 0x0627,
      0x0649 => 0x064A,
      0x0629 => 0x0647,
      _ => c,
    };
    out.writeCharCode(mapped);
  }
  return out.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
}

bool _hasArabic(String s) => s.runes.any((c) => c >= 0x0600 && c <= 0x06FF);

/// Ayahs for a search: "2:255" (or "2 255") goes to that ayah; Arabic words
/// search the text. At most [limit] results.
List<Ayah> searchAyahs(QuranText quran, String query, {int limit = 50}) {
  final q = query.trim();
  if (q.isEmpty) return const [];
  final ref = RegExp(r'^(\d{1,3})\s*[:\s.]\s*(\d{1,3})$').firstMatch(q);
  if (ref != null) {
    final s = int.parse(ref[1]!), a = int.parse(ref[2]!);
    if (s < 1 || s > 114 || a < 1 || a > quran.surah(s).ayahCount) return const [];
    return [quran.ayah(s, a)];
  }
  if (!_hasArabic(q)) return const [];
  final f = foldArabic(q);
  if (f.isEmpty) return const [];
  final out = <Ayah>[];
  for (final a in quran.ayahs) {
    if (foldArabic(a.text).contains(f)) {
      out.add(a);
      if (out.length >= limit) break;
    }
  }
  return out;
}
