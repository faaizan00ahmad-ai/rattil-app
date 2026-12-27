/// A stretch of the Quran by surah and ayah numbers, e.g. 3:12 to 3:21.
///
/// Used for the lesson and homework a Teacher or QC records (R6-1) and for
/// the memorise player (R6-2): listen to the range on repeat, one ayah at a
/// time, slowed down. Holds numbers only, never Quran text.
class AyahRange {
  const AyahRange({required this.fromSurah, required this.fromAyah, required this.toSurah, required this.toAyah});

  /// One surah: [surah] from [from] to [to].
  const AyahRange.inSurah(int surah, int from, int to) : this(fromSurah: surah, fromAyah: from, toSurah: surah, toAyah: to);

  final int fromSurah;
  final int fromAyah;
  final int toSurah;
  final int toAyah;

  bool get singleAyah => fromSurah == toSurah && fromAyah == toAyah;

  /// "3:12–3:21", "3:12" for one ayah, "2:280–3:5" across surahs.
  String get label => singleAyah ? '$fromSurah:$fromAyah' : '$fromSurah:$fromAyah–$toSurah:$toAyah';

  /// From JSON columns `<prefix>surah_from`, `<prefix>ayah_from`,
  /// `<prefix>surah_to`, `<prefix>ayah_to`; null when any is missing.
  static AyahRange? fromJson(Map<String, dynamic> j, {String prefix = ''}) {
    final fs = j['${prefix}surah_from'], fa = j['${prefix}ayah_from'], ts = j['${prefix}surah_to'], ta = j['${prefix}ayah_to'];
    if (fs is! num || fa is! num || ts is! num || ta is! num) return null;
    return AyahRange(fromSurah: fs.toInt(), fromAyah: fa.toInt(), toSurah: ts.toInt(), toAyah: ta.toInt());
  }

  Map<String, dynamic> toJson({String prefix = ''}) => {
        '${prefix}surah_from': fromSurah,
        '${prefix}ayah_from': fromAyah,
        '${prefix}surah_to': toSurah,
        '${prefix}ayah_to': toAyah,
      };

  @override
  bool operator ==(Object other) =>
      other is AyahRange && other.fromSurah == fromSurah && other.fromAyah == fromAyah && other.toSurah == toSurah && other.toAyah == toAyah;

  @override
  int get hashCode => Object.hash(fromSurah, fromAyah, toSurah, toAyah);

  @override
  String toString() => 'AyahRange($label)';

  /// The old text columns' form: "3:12" and "3:21".
  String get fromRef => '$fromSurah:$fromAyah';
  String get toRef => '$toSurah:$toAyah';

  /// What is wrong with this range, or null when it is fine. [nameOf] gives
  /// a surah's name for the message ("Aal-i-Imraan has 200 ayahs.").
  String? problem({String Function(int surah)? nameOf}) =>
      ayahRangeProblem(fromSurah, fromAyah, toSurah, toAyah, nameOf: nameOf);
}

/// Ayahs in each surah, 1 to 114 (the standard Hafs count, 6,236 in all).
/// Generated from the bundled Quran data (assets/quran/quran_uthmani_v1.json;
/// test/ayah_range_test.dart checks they match). The server has the same
/// numbers (private.surah_ayah_count).
const surahAyahCounts = <int>[
  7, 286, 200, 176, 120, 165, 206, 75, 129, 109, 123, 111, 43, 52, 99, 128, 111, 110, 98,
  135, 112, 78, 118, 64, 77, 227, 93, 88, 69, 60, 34, 30, 73, 54, 45, 83, 182, 88,
  75, 85, 54, 53, 89, 59, 37, 35, 38, 29, 18, 45, 60, 49, 62, 55, 78, 96, 29,
  22, 24, 13, 14, 11, 11, 18, 12, 12, 30, 52, 52, 44, 28, 28, 20, 56, 40, 31,
  50, 40, 46, 42, 29, 19, 36, 25, 22, 17, 19, 26, 30, 20, 15, 21, 11, 8, 8,
  19, 5, 8, 8, 11, 11, 8, 3, 9, 5, 4, 7, 3, 6, 3, 5, 4, 5, 6,
];

/// The number of ayahs in [surah], or null when there is no such surah.
int? ayahCountOf(int surah) => surah >= 1 && surah <= 114 ? surahAyahCounts[surah - 1] : null;

/// What is wrong with a range, in plain words, or null when it is fine or
/// all four are empty. As the server's private.ayah_range_problem.
String? ayahRangeProblem(int? fromSurah, int? fromAyah, int? toSurah, int? toAyah, {String Function(int surah)? nameOf}) {
  final parts = [fromSurah, fromAyah, toSurah, toAyah];
  if (parts.every((p) => p == null)) return null;
  if (parts.any((p) => p == null)) return 'Choose the surah and both ayahs, or clear them.';
  final fs = fromSurah!, fa = fromAyah!, ts = toSurah!, ta = toAyah!;
  if (ayahCountOf(fs) == null || ayahCountOf(ts) == null) return 'Choose a surah from 1 to 114.';
  if (fa < 1 || ta < 1) return 'Ayahs start at 1.';
  String name(int s) => nameOf?.call(s) ?? 'Surah $s';
  if (fa > ayahCountOf(fs)!) return '${name(fs)} has ${ayahCountOf(fs)} ayahs.';
  if (ta > ayahCountOf(ts)!) return '${name(ts)} has ${ayahCountOf(ts)} ayahs.';
  if (fs > ts || (fs == ts && fa > ta)) return 'The range ends before it starts: $ts:$ta comes before $fs:$fa.';
  return null;
}

/// Courses read from the Quran (Nazra, Tajweed, Hifz), which take ayah
/// ranges; not Noorani Qaida or Islamic Studies. Takes the database name
/// ("nazra") or the label ("Nazra (reading)").
bool isQuranCourse(String course) {
  final c = course.toLowerCase();
  return c.contains('nazra') || c.contains('tajweed') || c.contains('hifz');
}
