/// The Tasbeeh phrases, their voice matching and the sound-burst counter.
///
/// Nobody typed any Arabic here: each phrase is copied exactly from a
/// bundled, sourced adhkar file (see assets/adhkar/SOURCE.md), and
/// test/tasbeeh_test.dart checks that each one is found in those files.
/// The [TasbeehPhrase.spoken] spellings are only used to recognise what the
/// person says; they are never shown as dhikr text.
library;

import 'dart:math' as math;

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

/// Counts new matches as a recogniser's words grow ("subhanallah" then
/// "subhanallah subhanallah" is +1 then +1).
///
/// Recognisers often rewrite a partial result shorter ("سبحان الله سبحان الله"
/// then "سبحان الله") before it grows again: what was counted stays counted,
/// and only matches past the most seen are new. Each listening session (an
/// [utterance]) keeps its own place, so a late result from the session that
/// just ended is still counted once, and [total] carries on across sessions.
class PhraseMatcher {
  PhraseMatcher(this.keys);
  List<String> keys;
  final _seen = <int, int>{};

  /// Every match counted since the start (or the last [restart]).
  int total = 0;

  /// The words so far in listening session [utterance]; returns how many
  /// new matches. A final result ([done]) ends that session's words.
  int heard(String words, {bool done = false, int utterance = 0}) {
    final n = countPhrase(words, keys);
    final seen = _seen[utterance] ?? 0;
    final added = n > seen ? n - seen : 0;
    _seen[utterance] = done ? 0 : math.max(n, seen);
    // Only this session and the one before it can still send words.
    _seen.removeWhere((k, _) => k < utterance - 1);
    total += added;
    return added;
  }

  /// A new phrase to listen for: start from nothing.
  void restart() {
    _seen.clear();
    total = 0;
  }
}

// ------------------------------------------------------------------ bursts

/// Counts phrases by sound. Levels are the recogniser's microphone levels
/// (any scale); the quiet level ("floor") is learnt as it goes.
///
/// A phrase ends at a pause, or, when phrases are said fast with no real
/// pause, at a clear dip: the level stays below the midpoint between the
/// floor and the recent peak for [minPause]. A phrase must have at least
/// [minSpeech] of voice, so a click or a cough is not one.
class BurstCounter {
  BurstCounter({
    this.margin = 4,
    this.minSpeech = const Duration(milliseconds: 150),
    this.minPause = const Duration(milliseconds: 110),
    this.maxSpeech = const Duration(seconds: 6),
    this.peakHalfLife = const Duration(milliseconds: 1200),
  });

  /// How far above the floor counts as voice at all.
  final double margin;
  final Duration minSpeech;

  /// A pause or a dip this long ends a phrase: short, so a fast
  /// "Alhamdulillah, Alhamdulillah" counts each one.
  final Duration minPause;

  /// Voice that goes on longer than this with no pause or dip is talk in
  /// the room (a TV, people chatting), not one phrase, and is not counted.
  final Duration maxSpeech;

  /// The recent peak falls back towards the floor this fast, so a quieter
  /// voice after a loud one still has its dips seen.
  final Duration peakHalfLife;

  double? _floor;
  double _peak = double.negativeInfinity;
  bool _speaking = false;
  DateTime? _start, _lastLoud, _lastT;

  /// Where the last counted phrase started and ended.
  DateTime? lastStart, lastEnd;

  /// B-398: true when the phrase that just ended is the second half of the
  /// one before ("Subhaan … Allah" said slowly, with a real pause inside).
  /// It is still reported, so a caller counting bursts can join the two.
  bool lastJoined = false;

  /// A pause inside one slow phrase is at least this long; fast dhikr has
  /// shorter dips between phrases, so it is never joined.
  static const joinMinGap = Duration(milliseconds: 250);

  /// The pause must also be long next to the part before it (at least
  /// [joinRatio] of it): phrases said at an even pace (560 ms of voice,
  /// 280 ms apart) keep shorter pauses than that.
  static const joinRatio = 0.7;

  /// And no longer than this: past it, it is a new phrase.
  static const joinMaxGap = Duration(milliseconds: 600);

  /// Feeds one level at time [t]; true when a phrase has just ended.
  bool add(double level, DateTime t) {
    final floor = _floor ??= level;
    if (_peak < floor) _peak = floor;
    final last = _lastT;
    if (last != null && t.isAfter(last)) {
      final dt = t.difference(last).inMicroseconds / peakHalfLife.inMicroseconds;
      _peak = floor + (_peak - floor) * math.pow(0.5, dt);
    }
    _lastT = t;
    if (level < floor) {
      _floor = level;
    } else if (!_speaking && level <= floor + margin) {
      // The quiet level follows steady room noise up, so a hum or far-off
      // voices stop looking like speech.
      _floor = floor + (level - floor) * 0.05;
    }
    final f = _floor!;
    if (level > _peak) _peak = level;
    final mid = f + (_peak - f) / 2;
    final loud = level > f + margin && level >= mid;
    if (loud) {
      if (!_speaking) {
        _speaking = true;
        _start = t;
      }
      _lastLoud = t;
      if (t.difference(_start!) > maxSpeech) {
        // Constant noise: learn it as the new quiet level.
        _floor = level;
        _peak = level;
        _speaking = false;
        _start = _lastLoud = null;
      }
      return false;
    }
    if (_speaking && t.difference(_lastLoud!) >= minPause) {
      _speaking = false;
      if (_lastLoud!.difference(_start!) < minSpeech) return false;
      // B-398: a long pause right after a short part joins the two parts.
      final prevStart = lastStart, prevEnd = lastEnd;
      var joined = false;
      if (!lastJoined && prevStart != null && prevEnd != null) {
        final gap = _start!.difference(prevEnd);
        final part = prevEnd.difference(prevStart);
        joined = gap >= joinMinGap && gap <= joinMaxGap && gap.inMicroseconds >= part.inMicroseconds * joinRatio;
      }
      lastJoined = joined;
      lastStart = joined ? prevStart : _start;
      lastEnd = _lastLoud;
      return true;
    }
    return false;
  }

  void reset() {
    _speaking = false;
    _start = _lastLoud = _lastT = null;
    lastStart = lastEnd = null;
    lastJoined = false;
    _peak = double.negativeInfinity;
  }
}

/// Counting by words and by sound together, for fast dhikr.
///
/// The recogniser is sure of the words but, at a fast pace, often writes
/// three quick "SubhanAllah"s as one, or drops words while it restarts.
/// The sound bursts keep up with any pace but cannot tell one phrase from
/// another. So a burst counts only once the recogniser writes the chosen
/// phrase after it (B-398: a match before it is not enough, so talk just
/// after the dhikr, "OK, done", is not counted), within [confirmWindow]
/// ("confirmed"). A burst waits that long for such a match, and is dropped
/// without it. The count is the larger of the word matches and the
/// confirmed bursts, so a phrase heard both ways counts once, and words
/// that catch up later add nothing twice.
class DhikrTally {
  DhikrTally({this.confirmWindow = const Duration(seconds: 4)});
  final Duration confirmWindow;

  /// A match this soon before a burst ends still confirms it: the
  /// recogniser can write a phrase just before its last sound fades.
  static const matchGrace = Duration(milliseconds: 300);

  int _words = 0, _bursts = 0, _given = 0;
  final _waiting = <DateTime>[];

  /// What has been counted so far.
  int get count => _given;

  /// Word matches so far, and confirmed bursts so far (for tests).
  int get words => _words;
  int get bursts => _bursts;

  /// [added] new word matches at [now]; returns how many to count now.
  int heardWords(int added, DateTime now) {
    if (added <= 0) return 0;
    _words += added;
    _lastMatch = now;
    // Bursts waiting for the words are confirmed by them.
    _bursts += _waiting.where((t) => now.difference(t) <= confirmWindow && !t.isAfter(now.add(matchGrace))).length;
    _waiting.clear();
    return _settle();
  }

  DateTime? _lastMatch;

  /// A phrase of voice that ended at [end] (seen at [now]); returns how
  /// many to count now. A burst that ends just after a match is confirmed
  /// by it; any later one waits for the next match.
  int heardBurst(DateTime end, DateTime now) {
    drop(now);
    final m = _lastMatch;
    if (m != null && !end.isAfter(m.add(matchGrace)) && m.difference(end) <= confirmWindow) {
      _bursts++;
      return _settle();
    }
    _waiting.add(end);
    return 0;
  }

  /// B-398: the burst that ended at [end] is the second half of the one
  /// before (see [BurstCounter.lastJoined]): it is not another phrase. A
  /// half still waiting for the words now ends at [end].
  void joinedBurst(DateTime end, DateTime now) {
    drop(now);
    if (_waiting.isNotEmpty) _waiting.last = end;
  }

  /// Drops bursts that waited too long for the words.
  void drop(DateTime now) => _waiting.removeWhere((t) => now.difference(t) > confirmWindow);

  /// A new phrase to listen for.
  void reset() {
    _words = _bursts = _given = 0;
    _lastMatch = null;
    _waiting.clear();
  }

  int _settle() {
    final n = math.max(_words, _bursts);
    final add = n - _given;
    if (add <= 0) return 0;
    _given = n;
    return add;
  }
}
