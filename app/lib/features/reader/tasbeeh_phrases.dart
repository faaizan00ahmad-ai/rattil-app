/// The Tasbeeh phrases, their voice matching and the sound-burst counter.
///
/// Nobody typed any Arabic here: each phrase is copied exactly from a
/// bundled, sourced adhkar file (see assets/adhkar/SOURCE.md), and
/// test/tasbeeh_test.dart checks that each one is found in those files.
/// The [TasbeehPhrase.spoken] spellings are only used to recognise what the
/// person says; they are never shown as dhikr text.
library;

class TasbeehPhrase {
  const TasbeehPhrase({required this.id, required this.label, required this.arabic, this.meaning = '', this.spoken = const [], this.spokenArabic = const []});
  final String id;

  /// The English transliteration shown under the Arabic.
  final String label;
  final String arabic;

  /// The English meaning, copied exactly from the same sourced adhkar file
  /// as [arabic] (checked by test/tasbeeh_test.dart).
  final String meaning;

  /// Ways the phrase is written by a speech recogniser in Latin letters.
  final List<String> spoken;

  /// Extra Arabic spellings a recogniser may write (matching only).
  final List<String> spokenArabic;

  /// The keys an utterance is matched against (see [voiceKey]).
  List<String> get keys => {for (final s in [arabic, ...spokenArabic, ...spoken, label]) voiceKey(s)}.where((k) => k.length >= 2).toList();
}

/// The phrases in the picker, in order. "Custom" is the person's own.
const tasbeehPhrases = [
  TasbeehPhrase(
    id: 'subhanallah',
    label: 'SubhanAllah',
    // dhikr-after-salah 'Tasbih'
    arabic: 'سُبْحَانَ اللهِ',
    meaning: 'Glory be to Allah',
    spoken: ["subhanallah"],
    spokenArabic: [],
  ),
  TasbeehPhrase(
    id: 'alhamdulillah',
    label: 'Alhamdulillah',
    // dhikr-after-salah 'Tahmid'
    arabic: 'الْحَمْدُ لِلَّهِ',
    meaning: 'All praise is for Allah',
    spoken: ["alhamdulillah"],
    spokenArabic: [],
  ),
  TasbeehPhrase(
    id: 'allahuakbar',
    label: 'Allahu Akbar',
    // dhikr-after-salah 'Takbir'
    arabic: 'اللهُ أَكْبَرُ',
    meaning: 'Allah is the Greatest',
    spoken: ["allahu akbar", "allah akbar"],
    spokenArabic: [],
  ),
  TasbeehPhrase(
    id: 'astaghfirullah',
    label: 'Astaghfirullah',
    // dhikr-after-salah 'Istighfar' (Muslim 591)
    arabic: 'أَسْتَغْفِرُ اللَّهَ',
    meaning: 'I seek forgiveness from Allah.',
    spoken: ["astaghfirullah"],
    spokenArabic: [],
  ),
  TasbeehPhrase(
    id: 'lailahaillallah',
    label: 'La ilaha illallah',
    // morning_evening_en.json, the start of the tahlil dhikr
    arabic: 'لاَ إِلَهَ إِلاَّ اللَّهُ',
    meaning: 'None has the right to be worshipped except Allah',
    spoken: ["la ilaha illallah"],
    spokenArabic: [],
  ),
  TasbeehPhrase(
    id: 'subhanallahiwabihamdihi',
    label: 'SubhanAllahi wa bihamdihi',
    // morning-dhikr 'Daily Tasbih and Tahmid' (Muslim 2691)
    arabic: 'سُبْحَانَ اللَّهِ وَبِحَمْدِهِ',
    meaning: 'Glory be to Allah, and praise be to Him.',
    spoken: ["subhanallahi wa bihamdihi"],
    spokenArabic: [],
  ),
  TasbeehPhrase(
    id: 'salawat',
    label: 'Salawat',
    // morning_evening_en.json, the salawat said 10 times
    arabic: 'اللَّهُمَّ صَلِّ وَسَلِّمْ عَلَى نَبَيِّنَا مُحَمَّدٍ',
    meaning: 'O Allaah, send prayers and peace upon our Prophet Muhammad.',
    spoken: ["allahumma salli ala muhammad", "allahumma salli wa sallim ala nabiyyina muhammad"],
    spokenArabic: ["اللهم صل على محمد"],
  ),
];

const customPhraseId = 'custom';

TasbeehPhrase? phraseById(String id) => tasbeehPhrases.where((p) => p.id == id).firstOrNull;

/// Tasbeeh Fatimah: 33 SubhanAllah, 33 Alhamdulillah, 34 Allahu Akbar.
const fatimahSteps = [('subhanallah', 33), ('alhamdulillah', 33), ('allahuakbar', 34)];

/// Targets offered in Customize (any other number is "Custom").
const tasbeehTargets = [33, 99, 100, 1000];

// ------------------------------------------------------------------ matching

final _harakat = RegExp('[\u0610-\u061A\u064B-\u065F\u0670\u06D6-\u06ED\u0640]');
final _arabicLetter = RegExp('[\u0621-\u064A]');

/// A spelling-tolerant key for comparing what was said with a phrase.
/// Arabic: no harakat, one alef, no spaces ("سبحان الله" and "سُبْحَانَ اللهِ"
/// give the same key). Latin: the consonants only, with doubled letters
/// once, so "subhanallah", "subhan allah" and "Subhaan Allaah" match.
String voiceKey(String text) {
  if (_arabicLetter.hasMatch(text)) {
    return text
        .replaceAll(_harakat, '')
        .replaceAll(RegExp('[\u0622\u0623\u0625\u0671]'), '\u0627')
        .replaceAll('\u0649', '\u064A')
        .replaceAll('\u0629', '\u0647')
        .replaceAll(RegExp('[^\u0621-\u064A]'), '');
  }
  var s = text.toLowerCase().replaceAll(RegExp('[^a-z]'), '');
  s = s.replaceAll('gh', 'g').replaceAll('kh', 'k').replaceAll('dh', 'd').replaceAll('th', 't').replaceAll('q', 'k');
  s = s.replaceAll(RegExp('[aeiouy]'), '');
  return s.replaceAllMapped(RegExp(r'(.)\1+'), (m) => m[1]!);
}

/// How many times any of [keys] occurs in [heard] (not overlapping).
///
/// Arabic keys of 7 letters or more also match with one letter wrong,
/// missing or extra (two for 10 or more), because a recogniser in a noisy
/// room or at a fast pace often mishears one letter ("الحمد الله").
int countPhrase(String heard, List<String> keys) {
  var best = 0;
  for (final k in keys) {
    if (k.isEmpty) continue;
    final arabic = _arabicLetter.hasMatch(k);
    final h = voiceKey(arabic ? heard : heard.replaceAll(RegExp('[\u0600-\u06FF]'), ''));
    final slack = !arabic || k.length < 7 ? 0 : (k.length >= 10 ? 2 : 1);
    final n = slack == 0 ? _exactCount(h, k) : _nearCount(h, k, slack);
    if (n > best) best = n;
  }
  return best;
}

int _exactCount(String h, String k) {
  var n = 0, at = 0;
  while (true) {
    final i = h.indexOf(k, at);
    if (i < 0) return n;
    n++;
    at = i + k.length;
  }
}

/// Left to right, the first stretch within [slack] edits of [k] counts, and
/// the search goes on after it.
int _nearCount(String h, String k, int slack) {
  var n = 0, at = 0;
  final lengths = [k.length, for (var d = 1; d <= slack; d++) ...[k.length - d, k.length + d]];
  while (at <= h.length - (k.length - slack)) {
    final exact = h.indexOf(k, at);
    var matched = false;
    // Look for a near match only before the next exact one.
    final end = exact < 0 ? h.length : exact;
    for (var i = at; i < end && !matched; i++) {
      for (final len in lengths) {
        if (i + len > h.length) continue;
        if (_editDistance(h.substring(i, i + len), k, slack) <= slack) {
          n++;
          at = i + len;
          matched = true;
          break;
        }
      }
    }
    if (matched) continue;
    if (exact < 0) break;
    n++;
    at = exact + k.length;
  }
  return n;
}

/// Levenshtein distance, giving up (returning max + 1) once over [max].
int _editDistance(String a, String b, int max) {
  if ((a.length - b.length).abs() > max) return max + 1;
  var prev = List<int>.generate(b.length + 1, (j) => j);
  for (var i = 1; i <= a.length; i++) {
    final cur = List<int>.filled(b.length + 1, 0)..[0] = i;
    var rowMin = cur[0];
    for (var j = 1; j <= b.length; j++) {
      final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
      final v = [prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost].reduce((x, y) => x < y ? x : y);
      cur[j] = v;
      if (v < rowMin) rowMin = v;
    }
    if (rowMin > max) return max + 1;
    prev = cur;
  }
  return prev[b.length];
}

/// Counts new matches as a recogniser's words for one listening session
/// grow ("subhanallah" then "subhanallah subhanallah" is +1 then +1).
class PhraseMatcher {
  PhraseMatcher(this.keys);
  List<String> keys;
  int _seen = 0;

  /// The words so far in this session; returns how many new matches.
  int heard(String words, {bool done = false}) {
    final n = countPhrase(words, keys);
    final added = n > _seen ? n - _seen : 0;
    _seen = done ? 0 : (n > _seen ? n : _seen);
    return added;
  }

  void restart() => _seen = 0;
}

// ------------------------------------------------------------------ bursts

/// Counts phrases by sound: a stretch of voice followed by a short pause is
/// one phrase. Levels are the recogniser's microphone levels (any scale);
/// the quiet level is learnt as it goes.
class BurstCounter {
  BurstCounter({
    this.margin = 4,
    this.minSpeech = const Duration(milliseconds: 180),
    this.minPause = const Duration(milliseconds: 260),
    this.maxSpeech = const Duration(seconds: 6),
  });
  final double margin;
  final Duration minSpeech;

  /// A gap this long ends a phrase: short, so a fast "Alhamdulillah,
  /// Alhamdulillah" counts each one.
  final Duration minPause;

  /// Voice that goes on longer than this with no pause is talk in the room
  /// (a TV, people chatting), not one phrase, and is not counted.
  final Duration maxSpeech;

  double? _floor;
  bool _speaking = false;
  DateTime? _start, _lastLoud;

  /// Feeds one level at time [t]; true when a phrase has just ended.
  bool add(double level, DateTime t) {
    final floor = _floor ??= level;
    if (level < floor) {
      _floor = level;
    } else if (!_speaking) {
      // The quiet level follows steady room noise up, so a hum or far-off
      // voices stop looking like speech.
      _floor = floor + (level - floor) * 0.05;
    }
    final loud = level > (_floor ?? level) + margin;
    if (loud) {
      if (!_speaking) {
        _speaking = true;
        _start = t;
      }
      _lastLoud = t;
      if (t.difference(_start!) > maxSpeech) {
        // Constant noise: learn it as the new quiet level.
        _floor = level;
        _speaking = false;
        _start = _lastLoud = null;
      }
      return false;
    }
    if (_speaking && t.difference(_lastLoud!) >= minPause) {
      _speaking = false;
      return _lastLoud!.difference(_start!) >= minSpeech;
    }
    return false;
  }

  void reset() {
    _speaking = false;
    _start = _lastLoud = null;
  }
}
