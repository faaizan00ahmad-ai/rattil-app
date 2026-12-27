import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The surahs' transliterated names, 1 to 114, read from the bundled
/// assets/quran/surah_names_en.json (quran-meta, MIT; the same names as the
/// Quran screen). Small, so the ayah range picker does not load the whole
/// Quran text. Never typed in code.
const surahNamesFile = 'assets/quran/surah_names_en.json';

final surahNamesProvider = FutureProvider<List<String>>((ref) async {
  final raw = utf8.decode((await rootBundle.load(surahNamesFile)).buffer.asUint8List());
  final names = (jsonDecode(raw) as Map<String, dynamic>)['names'] as List;
  return [for (final n in names) (n as List).first as String];
});

/// A surah's name from [names], or "Surah 3" when the names are not loaded.
String surahLabel(List<String>? names, int surah) =>
    names != null && surah >= 1 && surah <= names.length ? names[surah - 1] : 'Surah $surah';
