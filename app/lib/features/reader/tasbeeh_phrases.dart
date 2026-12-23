/// The Tasbeeh phrases, their voice matching and the sound-burst counter.
///
/// Nobody typed any Arabic here: each phrase is copied exactly from a
/// bundled, sourced adhkar file (see assets/adhkar/SOURCE.md), and
/// test/tasbeeh_test.dart checks that each one is found in those files.
/// The [TasbeehPhrase.spoken] spellings are only used to recognise what the
/// person says; they are never shown as dhikr text.
library;

class TasbeehPhrase {
  const TasbeehPhrase({required this.id, required this.label, required this.arabic, this.spoken = const [], this.spokenArabic = const []});
  final String id;

  /// The English transliteration shown under the Arabic.
  final String label;
  final String arabic;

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
    spoken: ["subhanallah"],
    spokenArabic: [],
  ),
  TasbeehPhrase(
    id: 'alhamdulillah',
    label: 'Alhamdulillah',
    // dhikr-after-salah 'Tahmid'
    arabic: 'الْحَمْدُ لِلَّهِ',
    spoken: ["alhamdulillah"],
    spokenArabic: [],
  ),
  TasbeehPhrase(
    id: 'allahuakbar',
    label: 'Allahu Akbar',
    // dhikr-after-salah 'Takbir'
    arabic: 'اللهُ أَكْبَرُ',
    spoken: ["allahu akbar", "allah akbar"],
    spokenArabic: [],
  ),
  TasbeehPhrase(
    id: 'astaghfirullah',
    label: 'Astaghfirullah',
    // dhikr-after-salah 'Istighfar' (Muslim 591)
    arabic: 'أَسْتَغْفِرُ اللَّهَ',
    spoken: ["astaghfirullah"],
    spokenArabic: [],
  ),
  TasbeehPhrase(
    id: 'lailahaillallah',
    label: 'La ilaha illallah',
    // morning_evening_en.json, the start of the tahlil dhikr
    arabic: 'لاَ إِلَهَ إِلاَّ اللَّهُ',
    spoken: ["la ilaha illallah"],
    spokenArabic: [],
  ),
  TasbeehPhrase(
    id: 'subhanallahiwabihamdihi',
    label: 'SubhanAllahi wa bihamdihi',
    // morning-dhikr 'Daily Tasbih and Tahmid' (Muslim 2691)
    arabic: 'سُبْحَانَ اللَّهِ وَبِحَمْدِهِ',
    spoken: ["subhanallahi wa bihamdihi"],
    spokenArabic: [],
  ),
  TasbeehPhrase(
    id: 'salawat',
    label: 'Salawat',
    // morning_evening_en.json, the salawat said 10 times
    arabic: 'اللَّهُمَّ صَلِّ وَسَلِّمْ عَلَى نَبَيِّنَا مُحَمَّدٍ',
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
int countPhrase(String heard, List<String> keys) {
  var best = 0;
  for (final k in keys) {
    if (k.isEmpty) continue;
    final arabic = _arabicLetter.hasMatch(k);
    final h = voiceKey(arabic ? heard : heard.replaceAll(RegExp('[\u0600-\u06FF]'), ''));
    var n = 0, at = 0;
    while (true) {
      final i = h.indexOf(k, at);
      if (i < 0) break;
      n++;
      at = i + k.length;
    }
    if (n > best) best = n;
  }
  return best;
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
  BurstCounter({this.margin = 4, this.minSpeech = const Duration(milliseconds: 250), this.minPause = const Duration(milliseconds: 450)});
  final double margin;
  final Duration minSpeech;
  final Duration minPause;

  double? _floor;
  bool _speaking = false;
  DateTime? _start, _lastLoud;

  /// Feeds one level at time [t]; true when a phrase has just ended.
  bool add(double level, DateTime t) {
    final floor = _floor ??= level;
    if (level < floor) {
      _floor = level;
    } else if (!_speaking) {
      _floor = floor + (level - floor) * 0.02;
    }
    final loud = level > (_floor ?? level) + margin;
    if (loud) {
      if (!_speaking) {
        _speaking = true;
        _start = t;
      }
      _lastLoud = t;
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
