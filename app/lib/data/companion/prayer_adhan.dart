import '../../core/config.dart';
import 'prayer.dart';

/// What happens when a prayer begins, chosen per prayer.
enum AdhanMode {
  full('Full adhan'),
  short('Short adhan'),
  beep('Notification sound'),
  vibrate('Vibrate only'),
  off('Off');

  const AdhanMode(this.label);
  final String label;

  /// Plays the muezzin's recording (or the bundled sound).
  bool get adhan => this == full || this == short;

  static AdhanMode byName(Object? name, AdhanMode fallback) => values.where((m) => m.name == name).firstOrNull ?? fallback;
}

/// A reminder this many minutes before each prayer (0: none).
const preAlertChoices = [0, 5, 10, 15, 30];

/// A voice for the adhan. In-app voices ([inApp]) are bundled recordings
/// with a free licence (assets/adhan/SOURCE.md): they play offline and with
/// the app closed. Others are a one-time download from the academy's storage
/// ([adhanBucket]); the owner uploads them with scripts/upload_adhan_audio.sh
/// once a recording with a clear licence is in hand.
class Muezzin {
  const Muezzin({
    required this.id,
    required this.name,
    this.full,
    this.short,
    this.fajr,
    this.licensed = false,
    this.inApp = false,
    this.credit,
  });
  final String id;
  final String name;

  /// The recordings are inside the app: [full], [short] and [fajr] name a
  /// Flutter asset `assets/adhan/<name>.mp3` and the Android sound
  /// `res/raw/<name>.mp3`. Nothing to download.
  final bool inApp;

  /// Who recorded it and its licence, shown under the voice.
  final String? credit;

  /// Its source and licence are recorded in assets/adhan/SOURCE.md. A voice
  /// without one is not offered in a live build (B-254).
  final bool licensed;

  /// File names in the bucket's adhan/ folder; null when there is none.
  final String? full;
  final String? short;

  /// The Fajr adhan, with "As-salatu khayrun min an-nawm".
  final String? fajr;

  /// The bundled chime (no recording at all).
  bool get bundled => !inApp && full == null && short == null && fajr == null;

  /// Ready to play: bundled, inside the app, or every file downloaded.
  bool readyWith(Set<String> onPhone) => bundled || inApp || files.every(onPhone.contains);

  /// Every file this voice can play.
  List<String> get files => [?full, ?short, ?fajr];
}

/// The bundled sound: a short neutral chime (generated for Rattil, see
/// assets/adhan/SOURCE.md). It plays offline and is the closed-app sound.
const bundledMuezzin = Muezzin(id: 'chime', name: 'Gentle chime');

/// Flutter asset and Android raw resource (res/raw/prayer_chime.mp3).
const bundledSoundAsset = 'assets/adhan/prayer_chime.mp3';
const bundledSoundRaw = 'prayer_chime';

/// The Fajr adhan inside the app (with "As-salatu khayrun min an-nawm"),
/// for in-app voices that have no Fajr recording of their own.
/// Null until one is bundled: Fajr then plays the voice's full adhan.
const String? inAppFajr = null;

/// The voice a new person starts with: an adhan inside the app.
const defaultMuezzinId = 'madinah_nabawi';

const muezzins = <Muezzin>[
  bundledMuezzin,
  Muezzin(
    id: 'madinah_nabawi',
    name: 'Madinah · Masjid an-Nabawi',
    full: 'adhan_madinah',
    short: 'adhan_madinah_short',
    inApp: true,
    licensed: true,
    credit: 'In the app · CC BY 3.0, recorded by ejaz215',
  ),
  Muezzin(
    id: 'hadi',
    name: 'Calm adhan',
    full: 'adhan_hadi',
    short: 'adhan_hadi_short',
    inApp: true,
    licensed: true,
    credit: 'In the app · free licence (CC0)',
  ),
  Muezzin(
    id: 'azeez',
    name: 'Aaqib Azeez',
    full: 'adhan_azeez',
    short: 'adhan_azeez_short',
    inApp: true,
    licensed: true,
    credit: 'In the app · free licence (CC0)',
  ),
  Muezzin(id: 'makkah', name: 'Makkah', full: 'makkah.mp3', short: 'makkah_short.mp3', fajr: 'makkah_fajr.mp3'),
  Muezzin(id: 'madinah', name: 'Madinah', full: 'madinah.mp3', short: 'madinah_short.mp3', fajr: 'madinah_fajr.mp3'),
  Muezzin(id: 'alafasy', name: 'Mishary Alafasy', full: 'alafasy.mp3', short: 'alafasy_short.mp3', fajr: 'alafasy_fajr.mp3'),
  Muezzin(id: 'abdulbasit', name: 'Abdul Basit', full: 'abdulbasit.mp3', short: 'abdulbasit_short.mp3'),
];

/// The voices to offer: the bundled chime and voices with a recorded
/// licence (in the app, or uploaded). A voice not uploaded yet is never
/// listed (it would only say "not uploaded yet").
List<Muezzin> offeredMuezzins({required bool live}) => [for (final m in muezzins) if (m.bundled || m.licensed) m];

Muezzin muezzinById(String? id) => muezzins.where((m) => m.id == id).firstOrNull ?? bundledMuezzin;

/// The public storage bucket and folder the recordings live in.
const adhanBucket = 'companion-audio';
const adhanFolder = 'adhan';

/// Where a recording downloads from, or null in demo mode (no server).
String? adhanUrl(String file) =>
    AppConfig.hasBackend ? '${AppConfig.supabaseUrl}/storage/v1/object/public/$adhanBucket/$adhanFolder/$file' : null;

/// What to play: a downloaded file of the muezzin, or the bundled sound.
sealed class AdhanSource {
  const AdhanSource();
}

class BundledSound extends AdhanSource {
  const BundledSound();
  @override
  bool operator ==(Object other) => other is BundledSound;
  @override
  int get hashCode => 0;
}

/// A recording inside the app: Flutter asset and Android raw sound [name].
class InAppSound extends AdhanSource {
  const InAppSound(this.name);
  final String name;
  String get asset => 'assets/adhan/$name.mp3';
  @override
  bool operator ==(Object other) => other is InAppSound && other.name == name;
  @override
  int get hashCode => name.hashCode;
}

class DownloadedSound extends AdhanSource {
  const DownloadedSound(this.file);
  final String file;
  @override
  bool operator ==(Object other) => other is DownloadedSound && other.file == file;
  @override
  int get hashCode => file.hashCode;
}

/// The sound for [prayer] in [mode] with [muezzin], given the files already
/// on the phone ([onPhone]). Fajr uses the Fajr adhan where the voice has
/// one; "Short" uses the takbir-only file, else the full one. A file that
/// is not on the phone (offline, never downloaded) falls back to the bundled
/// sound, so an alert always makes a sound. Null: the mode plays nothing.
AdhanSource? adhanSourceFor({
  required Prayer prayer,
  required AdhanMode mode,
  required Muezzin muezzin,
  required Set<String> onPhone,
}) {
  if (!mode.adhan) return null;
  if (muezzin.bundled) return const BundledSound();
  if (muezzin.inApp) {
    final fajr = muezzin.fajr ?? inAppFajr;
    if (mode == AdhanMode.full && prayer == Prayer.fajr && fajr != null) return InAppSound(fajr);
    return InAppSound((mode == AdhanMode.short ? muezzin.short : null) ?? muezzin.full!);
  }
  final wanted = <String?>[
    if (mode == AdhanMode.full && prayer == Prayer.fajr) muezzin.fajr,
    if (mode == AdhanMode.full) muezzin.full,
    if (mode == AdhanMode.short) muezzin.short,
    if (mode == AdhanMode.short) muezzin.full,
  ];
  for (final f in wanted) {
    if (f != null && onPhone.contains(f)) return DownloadedSound(f);
  }
  return const BundledSound();
}

/// Downloaded recordings on this phone.
abstract class AdhanSoundStore {
  /// File names already downloaded.
  Future<Set<String>> onPhone();

  /// Downloads [file] once; true when it is on the phone afterwards.
  Future<bool> download(String file);

  /// The local path of a downloaded file, for the player.
  Future<String?> pathOf(String file);
}

/// No downloads (web and tests).
class NoAdhanSoundStore implements AdhanSoundStore {
  const NoAdhanSoundStore();
  @override
  Future<Set<String>> onPhone() async => const {};
  @override
  Future<bool> download(String file) async => false;
  @override
  Future<String?> pathOf(String file) async => null;
}

/// Plays a sound inside the app (preview and the in-app alert).
abstract class AdhanPlayer {
  Future<void> play(AdhanSource source, {String? path});
  Future<void> stop();
}

class SilentAdhanPlayer implements AdhanPlayer {
  final played = <AdhanSource>[];
  @override
  Future<void> play(AdhanSource source, {String? path}) async => played.add(source);
  @override
  Future<void> stop() async {}
}
