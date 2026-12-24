import 'dart:convert';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'adhkar_data.dart';

/// The adhkar and dua library: the morning and evening file and the
/// `assets/adhkar/library/` files (see assets/adhkar/SOURCE.md), used
/// exactly as downloaded. Here they are only sorted into categories and
/// hadith books; no text is changed.
const libraryFolder = 'assets/adhkar/library/';
const libraryFiles = ['morning-dhikr', 'evening-dhikr', 'dhikr-after-salah', 'daily-dua', 'selected-dua'];

/// An ayah range a Quranic dua is quoted from ("QS. Al-Baqarah: 201").
typedef AyahRange = ({int surah, int from, int to});

class LibraryDua {
  const LibraryDua({
    required this.id,
    required this.title,
    required this.arabic,
    required this.transliteration,
    required this.translation,
    required this.count,
    required this.countLabel,
    required this.source,
    required this.benefit,
    required this.file,
    this.ayahs,
  });

  final String id;
  final String title;

  /// The file's Arabic. For a Quranic dua the app shows the Tanzil text of
  /// [ayahs] instead.
  final String arabic;
  final String transliteration;
  final String translation;
  final int count;
  final String countLabel;

  /// The hadith or ayah reference.
  final String source;
  final String benefit;
  final String file;
  final AyahRange? ayahs;

  bool get quranic => ayahs != null;

  /// The hadith books named in [source].
  List<String> get books => hadithBooksIn(source);

  String get searchText => '$title $transliteration $translation $source'.toLowerCase();
}

/// "Read 3x", "Recite 100x a day" -> 3, 100; anything else is once.
int repeatCount(String? notes) {
  final m = RegExp(r'(\d+)\s*x', caseSensitive: false).allMatches(notes ?? '').toList();
  if (m.isEmpty) return 1;
  // "Recite 1x or 10x in the morning, Recite 100x a day": the first number.
  return int.parse(m.first.group(1)!).clamp(1, 1000);
}

/// The surahs the library's Quranic duas are quoted from, by the names the
/// file uses.
const _surahNames = {'al-baqarah': 2, 'ali imran': 3, 'ibrahim': 14, "al-mu'minun": 23};

/// "QS. Al-Mu'minun: 97-98" -> (23, 97, 98); null when it is not an ayah.
AyahRange? ayahRangeIn(String source) {
  final m = RegExp(r"QS\.\s*([A-Za-z' -]+):\s*(\d+)(?:\s*-\s*(\d+))?").firstMatch(source);
  if (m == null) return null;
  final surah = _surahNames[m.group(1)!.trim().toLowerCase()];
  if (surah == null) return null;
  final from = int.parse(m.group(2)!);
  return (surah: surah, from: from, to: int.tryParse(m.group(3) ?? '') ?? from);
}

/// The hadith books (and the Quran) a reference names, in a fixed order.
const hadithBooks = ['Quran', 'Bukhari', 'Muslim', 'Abu Dawud', 'Tirmidhi', "Nasa'i", 'Ibn Majah', 'Ahmad'];

final _bookPatterns = <String, RegExp>{
  'Quran': RegExp(r'\bQS\.|\bQuran\b|\bQur.an\b', caseSensitive: false),
  'Bukhari': RegExp(r'bu(k|kh)ar', caseSensitive: false),
  'Muslim': RegExp(r'\bmuslim\b', caseSensitive: false),
  'Abu Dawud': RegExp(r'abu\s*da(w|u)u?d', caseSensitive: false),
  'Tirmidhi': RegExp(r'tirmi(dh|dz|z)i', caseSensitive: false),
  "Nasa'i": RegExp(r"nasa.?i\b", caseSensitive: false),
  'Ibn Majah': RegExp(r'ibnu?\s*majah', caseSensitive: false),
  'Ahmad': RegExp(r'\bahmad\b', caseSensitive: false),
};

List<String> hadithBooksIn(String source) => [for (final b in hadithBooks) if (_bookPatterns[b]!.hasMatch(source)) b];

class LibraryCategory {
  const LibraryCategory(this.id, this.title, this.items);
  final String id;
  final String title;
  final List<LibraryDua> items;
}

/// Which category a dua goes in, from its file and title.
String categoryOf(String file, String title, String source) {
  if (ayahRangeIn(source) != null) return 'quranic';
  if (file == 'morning-dhikr' || file == 'evening-dhikr') return file == 'morning-dhikr' ? 'morning' : 'evening';
  if (file == 'dhikr-after-salah') return 'after_prayer';
  if (file == 'selected-dua') {
    return RegExp('debt|affliction|anxiety', caseSensitive: false).hasMatch(title) ? 'distress' : 'prophetic';
  }
  bool has(String p) => RegExp(p, caseSensitive: false).hasMatch(title);
  if (has('sleep|waking')) return 'sleep';
  if (has('house|travel|vehicle|mosque')) return 'home_travel';
  if (has('eating|meal|fast')) return 'food';
  if (has('sick|illness|pain')) return 'illness';
  if (has('calamity|debt|sad|ease|anxiety|distress|grief')) return 'distress';
  if (has('forgiv|istighfar')) return 'forgiveness';
  return 'daily';
}

/// The categories shown under Morning and Evening, in order.
const libraryCategories = [
  ('after_prayer', 'After prayer'),
  ('sleep', 'Sleeping and waking'),
  ('home_travel', 'Home and travel'),
  ('food', 'Food'),
  ('illness', 'Illness and visiting the sick'),
  ('distress', 'Distress and anxiety'),
  ('forgiveness', 'Forgiveness'),
  ('prophetic', 'Prophetic duas'),
  ('quranic', 'Quranic duas'),
  ('daily', 'Daily life'),
];

class DuaLibrary {
  DuaLibrary(this.items);

  /// Every item with a reference (the morning and evening file's and the
  /// library's).
  final List<LibraryDua> items;

  /// Categories that have items (Morning and Evening are listed apart).
  List<LibraryCategory> get categories => [
        for (final (id, title) in libraryCategories)
          if (items.any((d) => d.file != _seen && categoryOf(d.file, d.title, d.source) == id && !_isMorningEvening(d)))
            LibraryCategory(id, title, [
              for (final d in items)
                if (d.file != _seen && !_isMorningEvening(d) && categoryOf(d.file, d.title, d.source) == id) d,
            ]),
      ];

  /// The category ids with no items yet (owner list, no sourced text).
  List<String> get missing => [for (final (id, title) in libraryCategories) if (!categories.any((c) => c.id == id)) title];

  /// Books with how many items name each.
  Map<String, List<LibraryDua>> get byBook => {
        for (final b in hadithBooks)
          if (items.any((d) => d.books.contains(b))) b: [for (final d in items) if (d.books.contains(b)) d],
      };

  List<LibraryDua> search(String q) {
    final t = q.trim().toLowerCase();
    if (t.isEmpty) return const [];
    return [for (final d in items) if (d.searchText.contains(t) || d.arabic.contains(q.trim())) d];
  }

  /// Short items for the random card: an ayah dua or one with a hadith
  /// reference, short enough to fit.
  List<LibraryDua> get short => [for (final d in items) if (d.source.isNotEmpty && d.arabic.length <= 120 && d.translation.length <= 220) d];

  LibraryDua random(Random r) {
    final s = short;
    return s[r.nextInt(s.length)];
  }

  static bool _isMorningEvening(LibraryDua d) => d.file == 'morning-dhikr' || d.file == 'evening-dhikr';
  static const _seen = 'morning_evening';

  static Future<DuaLibrary> load(AssetBundle bundle, Adhkar adhkar) async {
    final out = <LibraryDua>[];
    // The morning and evening file (Hisn al-Muslim, with references).
    for (final c in adhkar.categories.where((c) => c.id == 'morning')) {
      for (final (i, d) in c.items.indexed) {
        out.add(LibraryDua(
          id: 'me:$i',
          title: d.type == 2 ? 'Evening' : (d.type == 1 ? 'Morning' : 'Morning and evening'),
          arabic: d.arabic,
          transliteration: d.transliteration,
          translation: d.translation,
          count: d.count,
          countLabel: d.countLabel,
          source: d.source,
          benefit: d.virtue,
          file: _seen,
        ));
      }
    }
    for (final e in adhkar.categories.where((c) => c.id == 'evening').expand((c) => c.items).where((d) => d.type == 2).indexed) {
      final d = e.$2;
      out.add(LibraryDua(
        id: 'me-e:${e.$1}',
        title: 'Evening',
        arabic: d.arabic,
        transliteration: d.transliteration,
        translation: d.translation,
        count: d.count,
        countLabel: d.countLabel,
        source: d.source,
        benefit: d.virtue,
        file: _seen,
      ));
    }
    for (final f in libraryFiles) {
      final rows = (jsonDecode(utf8.decode((await bundle.load('$libraryFolder$f.en.json')).buffer.asUint8List())) as List)
          .cast<Map<String, dynamic>>();
      for (final (i, j) in rows.indexed) {
        final source = (j['source'] as String? ?? '').trim();
        // Without a reference an item is not shown (the 33s after prayer
        // are the Tasbeeh counter's).
        if (source.isEmpty) continue;
        final ayahs = ayahRangeIn(source);
        out.add(LibraryDua(
          id: '$f:$i',
          title: (j['title'] as String? ?? '').trim(),
          arabic: j['arabic'] as String? ?? '',
          transliteration: j['latin'] as String? ?? '',
          translation: j['translation'] as String? ?? '',
          count: repeatCount(j['notes'] as String?),
          countLabel: j['notes'] as String? ?? '',
          source: source,
          benefit: (j['benefits'] ?? j['fawaid'] ?? '') as String,
          file: f,
          ayahs: ayahs,
        ));
      }
    }
    return DuaLibrary(out);
  }
}

final duaLibraryProvider = FutureProvider<DuaLibrary>((ref) async => DuaLibrary.load(rootBundle, await ref.watch(adhkarProvider.future)));

/// The random dhikr card's dice; tests fix the seed.
final adhkarRandomProvider = Provider<Random>((ref) => Random());
