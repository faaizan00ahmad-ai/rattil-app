import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'prayer.dart';

/// The Fajr alarm: rings at (or a few minutes around) Fajr, and stops only
/// when the camera sees the object the person photographed at setup (their
/// basin, for example), so they have to get up. Everything here is plain
/// Dart: the settings, when it rings, the photo match and the safety code.

/// When the alarm rings: following the day's Fajr, or a fixed clock time.
enum AlarmTiming { fajr, fixed }

/// How close the live camera must be to the reference photos. The scores
/// were calibrated on sample photos (see assets/models/SOURCE.md): the same
/// object in other light scores 0.64 to 0.95, other objects below 0.5.
enum WakeStrictness {
  easy('Easy', 0.62, 2),
  normal('Normal', 0.70, 3),
  strict('Strict', 0.78, 4);

  const WakeStrictness(this.label, this.threshold, this.frames);
  final String label;

  /// Lowest cosine similarity that counts as a match.
  final double threshold;

  /// Matching frames needed in a row (about three frames a second).
  final int frames;
}

/// How the person stops a ringing alarm (R6-4). [tap] is the default: a
/// Stop button on the ringing screen and on the alarm's notification, so it
/// can always be stopped, even when the screen over the lock screen does not
/// open. [photo] keeps the wake-up photo check (with its safety code).
enum StopMode {
  tap('Tap Stop'),
  photo('Take a wake-up photo');

  const StopMode(this.label);
  final String label;
}

enum AlarmSound {
  chime('Soft chime', 'assets/sounds/fajr_chime.wav'),

  /// The adhan inside the app (assets/adhan/SOURCE.md): only its opening
  /// takbir (27.6 s), never the full adhan on a loop. After
  /// [adhanRingLimit] the alarm goes on with the soft chime.
  adhan('Adhan', 'assets/adhan/adhan_azeez_short.mp3'),
  phone("Phone's alarm sound", null),

  /// A sound file the person chose on their phone (an adhan, say), copied
  /// into the app's own storage: [FajrAlarmSettings.customSound].
  mine('My sound', null);

  const AlarmSound(this.label, this.asset);
  final String label;

  /// null: the phone's own alarm sound.
  final String? asset;
}

/// The three reference photos taken at setup.
enum RefKind {
  lightOn('Light on', 'Turn the light on and fill the frame with the object.'),
  lightOff('Light off', 'Turn the light off. The torch stays on.'),
  angle('Another angle', 'Step a little to one side and take it again.');

  const RefKind(this.label, this.hint);
  final String label;
  final String hint;
}

const allDays = {1, 2, 3, 4, 5, 6, 7};
const maxOffsetMinutes = 60;
const snoozeLength = Duration(minutes: 5);

/// The short adhan plays this long at most; then the soft chime takes over
/// until the alarm is stopped.
const adhanRingLimit = Duration(minutes: 2);

class FajrAlarmSettings {
  const FajrAlarmSettings({
    this.armed = false,
    this.timing = AlarmTiming.fajr,
    this.offsetMinutes = 0,
    this.fixedMinutes = 5 * 60,
    this.days = allDays,
    this.sound = AlarmSound.chime,
    this.rampSeconds = 30,
    this.vibrate = true,
    this.snooze = false,
    this.strictness = WakeStrictness.normal,
    this.customSound,
    this.customSoundName,
    this.stopMode = StopMode.tap,
  });

  final bool armed;

  /// Tap Stop (default) or the wake-up photo.
  final StopMode stopMode;

  /// The photo check is on: arming needs a tested photo.
  bool get needsPhoto => stopMode == StopMode.photo;
  final AlarmTiming timing;

  /// Minutes after Fajr (negative: before), -60 to 60.
  final int offsetMinutes;

  /// With [AlarmTiming.fixed]: minutes after midnight on the phone's clock.
  final int fixedMinutes;

  /// Days it rings, 1 Monday to 7 Sunday (the day of that Fajr).
  final Set<int> days;
  final AlarmSound sound;

  /// The sound grows from quiet to full over this many seconds (0: full at once).
  final int rampSeconds;
  final bool vibrate;

  /// Off by default. On: one snooze of 5 minutes, once per morning.
  final bool snooze;
  final WakeStrictness strictness;

  /// With [AlarmSound.mine]: the copied file, relative to the app's
  /// documents folder ("alarm_sounds/my_sound.mp3"), and its original name.
  final String? customSound;
  final String? customSoundName;

  /// What the alarm plays: an app asset, a file in the app's storage, or
  /// null for the phone's own alarm sound.
  String? get soundPath => switch (sound) {
        AlarmSound.mine => customSound ?? AlarmSound.chime.asset,
        _ => sound.asset,
      };

  FajrAlarmSettings copyWith({
    bool? armed,
    AlarmTiming? timing,
    int? offsetMinutes,
    int? fixedMinutes,
    Set<int>? days,
    AlarmSound? sound,
    int? rampSeconds,
    bool? vibrate,
    bool? snooze,
    WakeStrictness? strictness,
    String? customSound,
    String? customSoundName,
    StopMode? stopMode,
  }) =>
      FajrAlarmSettings(
        armed: armed ?? this.armed,
        timing: timing ?? this.timing,
        offsetMinutes: (offsetMinutes ?? this.offsetMinutes).clamp(-maxOffsetMinutes, maxOffsetMinutes),
        fixedMinutes: (fixedMinutes ?? this.fixedMinutes) % (24 * 60),
        days: days ?? this.days,
        sound: sound ?? this.sound,
        rampSeconds: rampSeconds ?? this.rampSeconds,
        vibrate: vibrate ?? this.vibrate,
        snooze: snooze ?? this.snooze,
        strictness: strictness ?? this.strictness,
        customSound: customSound ?? this.customSound,
        customSoundName: customSoundName ?? this.customSoundName,
        stopMode: stopMode ?? this.stopMode,
      );

  Map<String, Object?> toJson() => {
        'armed': armed,
        'timing': timing.name,
        'offset': offsetMinutes,
        'fixed': fixedMinutes,
        'days': [...days]..sort(),
        'sound': sound.name,
        'ramp': rampSeconds,
        'vibrate': vibrate,
        'snooze': snooze,
        'strict': strictness.name,
        'stop': stopMode.name,
        if (customSound != null) 'customSound': customSound,
        if (customSoundName != null) 'customSoundName': customSoundName,
      };

  static FajrAlarmSettings fromJson(Map<String, Object?> j) {
    T pick<T extends Enum>(List<T> all, Object? name, T d) => all.where((e) => e.name == name).firstOrNull ?? d;
    const d = FajrAlarmSettings();
    return d.copyWith(
      armed: j['armed'] as bool? ?? false,
      timing: pick(AlarmTiming.values, j['timing'], d.timing),
      offsetMinutes: (j['offset'] as num?)?.toInt(),
      fixedMinutes: (j['fixed'] as num?)?.toInt(),
      days: {for (final x in (j['days'] as List?) ?? const []) if (x is int && x >= 1 && x <= 7) x},
      sound: pick(AlarmSound.values, j['sound'], d.sound),
      rampSeconds: (j['ramp'] as num?)?.toInt(),
      vibrate: j['vibrate'] as bool?,
      snooze: j['snooze'] as bool?,
      strictness: pick(WakeStrictness.values, j['strict'], d.strictness),
      customSound: j['customSound'] as String?,
      customSoundName: j['customSoundName'] as String?,
      // Saved before R6-4 (no 'stop'): Tap Stop, so the alarm can always
      // be stopped; the photo stays and can be chosen again.
      stopMode: pick(StopMode.values, j['stop'], d.stopMode),
    );
  }
}

/// "Every day", "Weekdays", "Weekends" or "Mon, Wed, Fri".
String daysLabel(Set<int> days) {
  if (days.length == 7) return 'Every day';
  if (days.isEmpty) return 'No days';
  if (days.length == 5 && days.containsAll({1, 2, 3, 4, 5})) return 'Weekdays';
  if (days.length == 2 && days.containsAll({6, 7})) return 'Weekends';
  const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
  return ([...days]..sort()).map((d) => names[d - 1]).join(', ');
}

/// "At Fajr", "20 min before Fajr", "10 min after Fajr".
String offsetLabel(int minutes) => minutes == 0
    ? 'At Fajr'
    : minutes < 0
        ? '${-minutes} min before Fajr'
        : '$minutes min after Fajr';

/// The phone's offset from UTC at an instant. Tests pass a fixed zone.
typedef OffsetAt = Duration Function(DateTime utc);

Duration deviceOffset(DateTime utc) => utc.toLocal().timeZoneOffset;

/// The next [count] times the alarm rings after [now] (UTC instants), on
/// the chosen days, looking up to five weeks ahead. Fajr comes from the
/// app's prayer times for the place; the offset is added in real minutes,
/// so a clock change overnight moves the alarm with Fajr itself.
List<DateTime> nextRings(
  FajrAlarmSettings s, {
  required double latitude,
  required double longitude,
  required DateTime now,
  PrayerSettings prayer = const PrayerSettings(),
  int count = 1,
  OffsetAt offsetAt = deviceOffset,
}) {
  final out = <DateTime>[];
  if (s.days.isEmpty) return out;
  final utcNow = now.toUtc();
  final wall = utcNow.add(offsetAt(utcNow));
  for (var add = -1; add < 36 && out.length < count; add++) {
    final day = DateTime.utc(wall.year, wall.month, wall.day + add);
    if (!s.days.contains(day.weekday)) continue;
    final DateTime at;
    if (s.timing == AlarmTiming.fajr) {
      final fajr = prayerDay(latitude: latitude, longitude: longitude, date: day, settings: prayer)[Prayer.fajr];
      at = fajr.add(Duration(minutes: s.offsetMinutes));
    } else {
      final w = day.add(Duration(minutes: s.fixedMinutes));
      // Wall time to UTC: the second pass settles the offset on a change day.
      at = w.subtract(offsetAt(w.subtract(offsetAt(w))));
    }
    if (at.isAfter(utcNow)) out.add(at);
  }
  return out;
}

double cosine(List<double> a, List<double> b) {
  var dot = 0.0, na = 0.0, nb = 0.0;
  final n = min(a.length, b.length);
  for (var i = 0; i < n; i++) {
    dot += a[i] * b[i];
    na += a[i] * a[i];
    nb += b[i] * b[i];
  }
  if (na == 0 || nb == 0) return 0;
  return dot / (sqrt(na) * sqrt(nb));
}

/// Best similarity of [v] to any of the references.
double bestScore(List<Float32List> refs, List<double> v) => refs.fold(0.0, (m, r) => max(m, cosine(r, v)));

/// Watches the live frames: a match is [WakeStrictness.frames] frames in a
/// row at or above the threshold. A frame too dark or plain to use (null)
/// breaks the run.
class WakeMatcher {
  WakeMatcher(this.refs, this.strictness);
  final List<Float32List> refs;
  final WakeStrictness strictness;
  int _run = 0;
  double lastScore = 0;

  int get run => _run;

  /// True once the object has been seen long enough.
  bool feed(List<double>? v) {
    if (v == null) {
      lastScore = 0;
      _run = 0;
      return false;
    }
    lastScore = bestScore(refs, v);
    _run = lastScore >= strictness.threshold ? _run + 1 : 0;
    return _run >= strictness.frames;
  }

  void reset() => _run = 0;
}

/// Brightness and contrast of a frame of RGB bytes, 0 to 1.
({double mean, double spread}) frameQuality(Uint8List rgb) {
  if (rgb.isEmpty) return (mean: 0, spread: 0);
  var sum = 0.0, sq = 0.0;
  final n = rgb.length ~/ 3;
  for (var i = 0; i + 2 < rgb.length; i += 3) {
    final y = (0.299 * rgb[i] + 0.587 * rgb[i + 1] + 0.114 * rgb[i + 2]) / 255;
    sum += y;
    sq += y * y;
  }
  final mean = sum / n;
  return (mean: mean, spread: sqrt(max(0, sq / n - mean * mean)));
}

/// Frames this dark or this plain match almost anything dark or plain, so
/// they are never counted.
bool usableFrame(Uint8List rgb) {
  final q = frameQuality(rgb);
  return q.mean >= 0.06 && q.spread >= 0.03;
}

/// The way out when the photo will not match: after 3 failed tries or 2
/// minutes, a random 12-character code to type exactly. Typing it takes
/// about half a minute, which is the point.
class SafetyExit {
  SafetyExit({required this.startedAt, Random? random}) : code = safetyCode(random ?? Random.secure());

  static const triesAllowed = 3;
  static const waitAllowed = Duration(minutes: 2);

  final DateTime startedAt;
  final String code;
  int failedTries = 0;

  bool offered(DateTime now) => failedTries >= triesAllowed || !now.isBefore(startedAt.add(waitAllowed));

  /// Spaces are ignored; letters are capitals only.
  bool accepts(String typed) => typed.replaceAll(RegExp(r'\s'), '').toUpperCase() == code;
}

/// No 0/O, 1/I/L: easy to read in the dark.
const safetyAlphabet = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';

String safetyCode(Random r) => String.fromCharCodes(List.generate(12, (_) => safetyAlphabet.codeUnitAt(r.nextInt(safetyAlphabet.length))));

/// "ABCD EFGH JKMN": the code in groups of four for reading.
String groupedCode(String code) => [for (var i = 0; i < code.length; i += 4) code.substring(i, min(i + 4, code.length))].join(' ');

/// One reference photo, kept only as its embedding.
class WakeReference {
  const WakeReference(this.kind, this.vector);
  final RefKind kind;
  final Float32List vector;

  Map<String, Object?> toJson() => {'kind': kind.name, 'v': base64Encode(vector.buffer.asUint8List(vector.offsetInBytes, vector.lengthInBytes))};

  static WakeReference? fromJson(Map<String, Object?> j) {
    final kind = RefKind.values.where((k) => k.name == j['kind']).firstOrNull;
    final raw = j['v'];
    if (kind == null || raw is! String) return null;
    final bytes = base64Decode(raw);
    return WakeReference(kind, Float32List.fromList(bytes.buffer.asFloat32List(bytes.offsetInBytes, bytes.length ~/ 4)));
  }
}

/// The wake-up photo: three references, a small picture for the setup
/// screen, and when a test match last passed. Stays on the phone.
class WakePhoto {
  const WakePhoto({this.refs = const [], this.thumbnail, this.verifiedAt});
  final List<WakeReference> refs;

  /// A small BMP of the light-on photo.
  final Uint8List? thumbnail;

  /// Set by a passing "Test it now"; cleared when a photo is retaken.
  final DateTime? verifiedAt;

  static const empty = WakePhoto();

  bool get complete => RefKind.values.every((k) => refs.any((r) => r.kind == k));
  bool get verified => complete && verifiedAt != null;
  List<Float32List> get vectors => [for (final r in refs) r.vector];

  WakePhoto withRef(WakeReference ref, {Uint8List? thumbnail}) => WakePhoto(
        refs: [...refs.where((r) => r.kind != ref.kind), ref],
        thumbnail: thumbnail ?? this.thumbnail,
      );

  WakePhoto verify(DateTime at) => WakePhoto(refs: refs, thumbnail: thumbnail, verifiedAt: complete ? at : null);

  Map<String, Object?> toJson() => {
        'refs': [for (final r in refs) r.toJson()],
        if (thumbnail != null) 'thumb': base64Encode(thumbnail!),
        if (verifiedAt != null) 'verified': verifiedAt!.toUtc().toIso8601String(),
      };

  static WakePhoto fromJson(Map<String, Object?> j) => WakePhoto(
        refs: [
          for (final r in (j['refs'] as List?) ?? const [])
            if (r is Map) ?WakeReference.fromJson(r.cast<String, Object?>()),
        ],
        thumbnail: j['thumb'] is String ? base64Decode(j['thumb']! as String) : null,
        verifiedAt: j['verified'] is String ? DateTime.tryParse(j['verified']! as String) : null,
      );
}

/// A square RGB picture as a 24-bit BMP, which Image.memory shows. Used for
/// the small setup-screen picture, so no image encoder is needed.
Uint8List rgbToBmp(Uint8List rgb, int size) {
  final row = (size * 3 + 3) & ~3;
  final data = row * size;
  final out = ByteData(54 + data);
  out
    ..setUint8(0, 0x42)
    ..setUint8(1, 0x4D)
    ..setUint32(2, 54 + data, Endian.little)
    ..setUint32(10, 54, Endian.little)
    ..setUint32(14, 40, Endian.little)
    ..setInt32(18, size, Endian.little)
    ..setInt32(22, size, Endian.little)
    ..setUint16(26, 1, Endian.little)
    ..setUint16(28, 24, Endian.little)
    ..setUint32(34, data, Endian.little);
  for (var y = 0; y < size; y++) {
    final dst = 54 + (size - 1 - y) * row;
    for (var x = 0; x < size; x++) {
      final s = (y * size + x) * 3;
      out
        ..setUint8(dst + x * 3, rgb[s + 2])
        ..setUint8(dst + x * 3 + 1, rgb[s + 1])
        ..setUint8(dst + x * 3 + 2, rgb[s]);
    }
  }
  return out.buffer.asUint8List();
}

/// Every other pixel of a square RGB picture, for the thumbnail.
Uint8List downscaleRgb(Uint8List rgb, int size, int factor) {
  final n = size ~/ factor;
  final out = Uint8List(n * n * 3);
  for (var y = 0; y < n; y++) {
    for (var x = 0; x < n; x++) {
      final s = ((y * factor) * size + x * factor) * 3, d = (y * n + x) * 3;
      out[d] = rgb[s];
      out[d + 1] = rgb[s + 1];
      out[d + 2] = rgb[s + 2];
    }
  }
  return out;
}
