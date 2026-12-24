import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Data formats for content that is not shipped yet because no dataset with
/// a clear redistribution licence was found (see assets/companion/SOURCE.md).
/// When a licensed file is added at the path below (and listed in pubspec
/// assets with its SOURCE.md and checksum test), the screens show it; until
/// then they say "coming soon". Nobody types or generates this text.

Future<Map<String, dynamic>?> _json(AssetBundle bundle, String key) async {
  try {
    final data = await bundle.load(key);
    return jsonDecode(utf8.decode(data.buffer.asUint8List())) as Map<String, dynamic>;
  } catch (_) {
    return null; // not bundled
  }
}

// ------------------------------------------------------------------ 99 Names
/// `assets/companion/names/99NamesOfAllah.json`, shipped exactly as
/// downloaded (see assets/companion/SOURCE.md): a list of
/// `{"name": arabic, "transliteration": ..., "number": n, "en": {"meaning": ...}}`.
const namesAsset = 'assets/companion/names/99NamesOfAllah.json';
const namesSource = '"99 Names of Allah - JSON" by Muhammad Ahsan (MIT licence); the list of '
    'Jami\' at-Tirmidhi 3507. English meanings only.';

class DivineName {
  const DivineName(this.number, this.arabic, this.transliteration, this.meaning);
  final int number;
  final String arabic;
  final String transliteration;
  final String meaning;
}

class NamesData {
  const NamesData({required this.source, required this.names});
  final String source;
  final List<DivineName> names;

  /// The shipped file's list; null when it is missing or not 99 names.
  static NamesData? fromList(Object? j) {
    if (j is! List) return null;
    final names = [
      for (final r in j.cast<Map<String, dynamic>>())
        DivineName((r['number'] as num).toInt(), '${r['name']}', '${r['transliteration']}', '${(r['en'] as Map?)?['meaning'] ?? ''}'),
    ]..sort((a, b) => a.number.compareTo(b.number));
    return names.length == 99 ? NamesData(source: namesSource, names: names) : null;
  }

  /// The earlier `{"source", "names": [[n, arabic, transliteration, meaning]]}` form.
  static NamesData? fromJson(Map<String, dynamic>? j) {
    if (j == null || j['names'] is! List) return null;
    final rows = (j['names'] as List).cast<List>();
    return NamesData(
      source: '${j['source'] ?? ''}',
      names: [for (final r in rows) DivineName((r[0] as num).toInt(), '${r[1]}', '${r[2]}', '${r[3]}')],
    );
  }

  /// Searches the transliteration (ignoring spaces and hyphens) and the meaning.
  List<DivineName> search(String q) {
    String flat(String s) => s.toLowerCase().replaceAll(RegExp(r"[\s'\-]"), '');
    final t = flat(q);
    if (t.isEmpty) return names;
    return [for (final n in names) if (flat(n.transliteration).contains(t) || flat(n.meaning).contains(t) || '${n.number}' == q.trim()) n];
  }
}

final namesDataProvider = FutureProvider<NamesData?>((ref) async {
  try {
    final data = await rootBundle.load(namesAsset);
    return NamesData.fromList(jsonDecode(utf8.decode(data.buffer.asUint8List())));
  } catch (_) {
    return null; // not bundled
  }
});

// ------------------------------------------------------------------ Hadith
/// `assets/companion/hadith/<collection>.json`:
/// `{"collection": "bukhari", "title": "...", "source": "...", "licence": "...",
///   "hadith": [[number, book, arabic, english, urdu|null, grade|null], ...]}`.
class HadithCollection {
  const HadithCollection(this.id, this.title);
  final String id;
  final String title;

  String get asset => 'assets/companion/hadith/$id.json';
}

const hadithCollections = [
  HadithCollection('bukhari', 'Sahih al-Bukhari'),
  HadithCollection('muslim', 'Sahih Muslim'),
  HadithCollection('abudawud', 'Sunan Abi Dawud'),
  HadithCollection('tirmidhi', "Jami' at-Tirmidhi"),
  HadithCollection('nasai', "Sunan an-Nasa'i"),
  HadithCollection('ibnmajah', 'Sunan Ibn Majah'),
];

class Hadith {
  const Hadith({required this.number, required this.book, required this.arabic, required this.english, this.urdu, this.grade});
  final int number;
  final String book;
  final String arabic;
  final String english;
  final String? urdu;
  final String? grade;
}

class HadithBook {
  const HadithBook({required this.collection, required this.source, required this.hadith});
  final HadithCollection collection;
  final String source;
  final List<Hadith> hadith;

  static HadithBook? fromJson(HadithCollection c, Map<String, dynamic>? j) {
    if (j == null || j['hadith'] is! List) return null;
    return HadithBook(
      collection: c,
      source: '${j['source'] ?? ''}',
      hadith: [
        for (final r in (j['hadith'] as List).cast<List>())
          Hadith(
            number: (r[0] as num).toInt(),
            book: '${r[1]}',
            arabic: '${r[2]}',
            english: '${r[3]}',
            urdu: r.length > 4 && r[4] is String ? r[4] as String : null,
            grade: r.length > 5 && r[5] is String ? r[5] as String : null,
          ),
      ],
    );
  }
}

final hadithBookProvider = FutureProvider.family<HadithBook?, HadithCollection>(
  (ref, c) async => HadithBook.fromJson(c, await _json(rootBundle, c.asset)),
);

// ------------------------------------------------------------------ translations
/// Quran translations the panel offers. Each needs a licence that allows it
/// in an app before it is bundled at `assets/quran/translations/<id>.json`
/// (same shape as quran_data.dart's translation file).
class TranslationOption {
  const TranslationOption({required this.id, required this.language, required this.title, required this.status});
  final String id;
  final String language;
  final String title;

  /// Why it is not available yet, shown in the panel.
  final String status;

  String get asset => 'assets/quran/translations/$id.json';
}

const translationOptions = [
  TranslationOption(
    id: 'en',
    language: 'English',
    title: 'English translation',
    status: 'Not included yet: we only add a translation whose licence allows it in the app.',
  ),
  TranslationOption(
    id: 'ur',
    language: 'Urdu',
    title: 'Urdu translation',
    status: 'Not included yet: we only add a translation whose licence allows it in the app.',
  ),
];
