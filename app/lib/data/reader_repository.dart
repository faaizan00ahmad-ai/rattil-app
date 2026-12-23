import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/session.dart';
import 'modules_repository.dart';
import 'companion/companion_repository.dart';

/// A reciter whose recitation is streamed per ayah. [urlPattern] has
/// placeholders: {sss} surah as 3 digits, {aaa} ayah as 3 digits, {surah},
/// {ayah}, and {n} the ayah's number in the whole Quran (1-6236).
class Reciter {
  const Reciter({required this.id, required this.name, required this.urlPattern});
  final String id;
  final String name;
  final String urlPattern;

  String urlFor(int surah, int ayah, int n) => urlPattern
      .replaceAll('{sss}', surah.toString().padLeft(3, '0'))
      .replaceAll('{aaa}', ayah.toString().padLeft(3, '0'))
      .replaceAll('{surah}', '$surah')
      .replaceAll('{ayah}', '$ayah')
      .replaceAll('{n}', '$n');

  Map<String, String> toJson() => {'id': id, 'name': name, 'url_pattern': urlPattern};

  static List<Reciter> listFrom(Object? json) => [
        if (json is List)
          for (final r in json)
            if (r is Map && r['url_pattern'] is String && (r['url_pattern'] as String).startsWith('https://'))
              Reciter(id: '${r['id']}', name: '${r['name']}', urlPattern: r['url_pattern'] as String),
      ];
}

/// The reciters the database starts with (same as the migration). Their
/// host's terms must be confirmed before launch: see assets/quran/SOURCE.md.
const defaultReciters = [
  Reciter(id: 'alafasy', name: 'Mishary Rashid Alafasy', urlPattern: 'https://everyayah.com/data/Alafasy_128kbps/{sss}{aaa}.mp3'),
  Reciter(id: 'husary', name: 'Mahmoud Khalil Al-Husary', urlPattern: 'https://everyayah.com/data/Husary_128kbps/{sss}{aaa}.mp3'),
  Reciter(
      id: 'abdulbasit',
      name: 'Abdul Basit Abdus Samad (Murattal)',
      urlPattern: 'https://everyayah.com/data/Abdul_Basit_Murattal_192kbps/{sss}{aaa}.mp3'),
];

/// More well-known reciters on everyayah.com that the Admin can add with one
/// tap (Settings, Read side). The Admin's phone checks each address against
/// Al-Faatiha 1:1 before it is added, because everyayah.com could not be
/// reached when this list was written (see assets/quran/SOURCE.md).
const wellKnownReciters = [
  Reciter(id: 'sudais', name: 'Abdul Rahman Al-Sudais', urlPattern: 'https://everyayah.com/data/Abdurrahmaan_As-Sudais_192kbps/{sss}{aaa}.mp3'),
  Reciter(id: 'shuraim', name: 'Saud Al-Shuraim', urlPattern: 'https://everyayah.com/data/Saood_ash-Shuraym_128kbps/{sss}{aaa}.mp3'),
  Reciter(id: 'muaiqly', name: 'Maher Al-Muaiqly', urlPattern: 'https://everyayah.com/data/MaherAlMuaiqly128kbps/{sss}{aaa}.mp3'),
  Reciter(id: 'ghamdi', name: 'Saad Al-Ghamdi', urlPattern: 'https://everyayah.com/data/Ghamadi_40kbps/{sss}{aaa}.mp3'),
  Reciter(id: 'shatri', name: 'Abu Bakr Al-Shatri', urlPattern: 'https://everyayah.com/data/Abu_Bakr_Ash-Shaatree_128kbps/{sss}{aaa}.mp3'),
  Reciter(id: 'minshawi', name: 'Muhammad Siddiq Al-Minshawi (Murattal)', urlPattern: 'https://everyayah.com/data/Minshawy_Murattal_128kbps/{sss}{aaa}.mp3'),
  Reciter(id: 'alijaber', name: 'Ali Jaber', urlPattern: 'https://everyayah.com/data/Ali_Jaber_64kbps/{sss}{aaa}.mp3'),
  Reciter(id: 'rifai', name: 'Hani Ar-Rifai', urlPattern: 'https://everyayah.com/data/Hani_Rifai_192kbps/{sss}{aaa}.mp3'),
];

/// Demo mode offers all of them.
const demoReciters = [...defaultReciters, ...wellKnownReciters];

/// Which parts of the free Read side are on (app_settings: the global gates;
/// [readSideProvider] narrows them per person with the Modules system). Reading and listening are on only when
/// their switch is on AND a qualified Teacher's name is recorded as having
/// reviewed the text. The tasbeeh counter (no religious text) needs only its
/// switch. Demo mode has no server: everything is on there.
class ReadSide {
  const ReadSide({
    required this.quranSwitch,
    required this.adhkarSwitch,
    this.audioSwitch = false,
    this.audioPermission = false,
    this.tasbeeh = false,
    this.reviewedBy,
    this.reviewedAt,
    this.reciters = const [],
    this.mushafBaseUrl = '',
  });

  final bool quranSwitch;
  final bool adhkarSwitch;
  final bool audioSwitch;

  /// B-249: the Admin has the recitation host's permission on file (Q-03).
  /// Listening stays off in a live build until this is ticked.
  final bool audioPermission;
  final bool tasbeeh;
  final String? reviewedBy;
  final DateTime? reviewedAt;
  final List<Reciter> reciters;

  /// Where the printed mushaf pages and translations download from; empty
  /// means the project's own storage bucket (Admin, Settings, Read side).
  final String mushafBaseUrl;

  bool get reviewed => (reviewedBy ?? '').trim().isNotEmpty;
  bool get quran => quranSwitch && reviewed;
  bool get adhkar => adhkarSwitch && reviewed;

  /// Listening needs the Quran text on too (the playing ayah is shown).
  bool get audio => audioSwitch && audioPermission && quran && reciters.isNotEmpty;
  bool get any => quran || adhkar || tasbeeh;

  static const off = ReadSide(quranSwitch: false, adhkarSwitch: false);

  /// Narrowed by the person's modules (B-068) on top of the global switches.
  ReadSide narrow(ModuleAccess m) => ReadSide(
        quranSwitch: quranSwitch && m.on('read_quran'),
        adhkarSwitch: adhkarSwitch && m.on('read_adhkar'),
        audioSwitch: audioSwitch && m.on('quran_audio'),
        audioPermission: audioPermission,
        tasbeeh: tasbeeh && m.on('tasbeeh'),
        reviewedBy: reviewedBy,
        reviewedAt: reviewedAt,
        reciters: reciters,
        mushafBaseUrl: mushafBaseUrl,
      );

  /// Demo default: everything on. Content review is recorded on a real server only.
  static const demoDefault = ReadSide(
      quranSwitch: true, adhkarSwitch: true, audioSwitch: true, audioPermission: true, tasbeeh: true,
      reviewedBy: 'Demo (not a real review)', reciters: demoReciters);

  /// The app_settings keys this reads.
  static const keys = [
    'read_quran_enabled', 'read_adhkar_enabled', 'quran_audio_enabled', 'tasbeeh_enabled',
    'content_reviewed_by', 'content_reviewed_at', 'quran_audio_sources', mushafBaseUrlKey, audioPermissionKey,
  ];

  factory ReadSide.fromSettings(Map<String, Object?> s) {
    String? text(Object? v) => (v is String && v.trim().isNotEmpty) ? v.trim() : null;
    return ReadSide(
      quranSwitch: s['read_quran_enabled'] == true,
      adhkarSwitch: s['read_adhkar_enabled'] == true,
      audioSwitch: s['quran_audio_enabled'] == true,
      audioPermission: s[audioPermissionKey] == true,
      tasbeeh: s['tasbeeh_enabled'] == true,
      reviewedBy: text(s['content_reviewed_by']),
      reviewedAt: DateTime.tryParse(text(s['content_reviewed_at']) ?? ''),
      reciters: Reciter.listFrom(s['quran_audio_sources']),
      mushafBaseUrl: text(s[mushafBaseUrlKey]) ?? '',
    );
  }
}

/// app_settings key for [ReadSide.mushafBaseUrl].
const mushafBaseUrlKey = 'quran_mushaf_base_url';

/// app_settings key for [ReadSide.audioPermission].
const audioPermissionKey = 'quran_audio_host_permission';

/// A place in the Quran: surah 1-114, ayah from 1.
class AyahRef {
  const AyahRef(this.surah, this.ayah);
  final int surah;
  final int ayah;

  @override
  bool operator ==(Object other) => other is AyahRef && other.surah == surah && other.ayah == ayah;
  @override
  int get hashCode => Object.hash(surah, ayah);
  @override
  String toString() => '$surah:$ayah';

  static AyahRef? parse(String? s) {
    final parts = (s ?? '').split(':');
    if (parts.length != 2) return null;
    final a = int.tryParse(parts[0]), b = int.tryParse(parts[1]);
    return a == null || b == null ? null : AyahRef(a, b);
  }
}

/// The Admin's switches, in the order shown.
const switchKeys = ['read_quran_enabled', 'quran_audio_enabled', audioPermissionKey, 'read_adhkar_enabled', 'tasbeeh_enabled'];

/// Switches that show religious text or recitation (need the review).
const reviewedSwitches = {'read_quran_enabled', 'read_adhkar_enabled', 'quran_audio_enabled'};

abstract class ReaderRepository {
  Future<ReadSide> readSide();

  /// Newest first.
  Future<List<AyahRef>> bookmarks();
  Future<void> setBookmark(AyahRef ref, bool on);

  /// Where the person stopped reading, or null.
  Future<AyahRef?> place();
  Future<void> savePlace(AyahRef ref);

  /// Admin: who reviewed the text ('' clears it and turns both parts off).
  Future<void> setContentReview(String reviewedBy);

  /// Admin: turn a switch on or off ([switchKeys]). Reading and listening
  /// are refused until the text is reviewed.
  Future<void> setSwitch(String key, bool on);

  /// Admin: the reciters offered for listening.
  Future<void> setReciters(List<Reciter> reciters);

  /// Admin: where mushaf pages and translations download from ('' is the
  /// project's own storage). Must start with https://.
  Future<void> setMushafBaseUrl(String url);
}

/// The reading place is also kept on the phone, so "Continue reading" works
/// offline and the server is only a copy.
String _placeKey(String userId) => 'reader.$userId.place';

/// After the account is deleted: removes what this phone keeps for the
/// person (reading place, bookmarks and notes in demo mode, Tasbeeh counts).
Future<void> forgetReadingOnPhone(String userId) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    for (final k in prefs.getKeys().toList()) {
      if (k.startsWith('reader.$userId.') || k.startsWith('tasbeeh.$userId.') || k.startsWith('companion.$userId.')) {
        await prefs.remove(k);
      }
    }
  } catch (_) {
    // Nothing kept on this phone.
  }
}

class SupabaseReaderRepository implements ReaderRepository {
  SupabaseReaderRepository(this.userId);
  final String userId;
  SupabaseClient get _db => Supabase.instance.client;

  @override
  Future<ReadSide> readSide() async {
    final rows = await _db.from('app_settings').select('key, value').inFilter('key', ReadSide.keys);
    return ReadSide.fromSettings({for (final r in rows) r['key'] as String: r['value']});
  }

  @override
  Future<List<AyahRef>> bookmarks() async =>
      (await _db.from('reader_bookmarks').select('surah, ayah').order('created_at', ascending: false))
          .map((r) => AyahRef((r['surah'] as num).toInt(), (r['ayah'] as num).toInt()))
          .toList();

  @override
  Future<void> setBookmark(AyahRef ref, bool on) async {
    if (on) {
      await _db.from('reader_bookmarks').upsert(
        {'user_id': userId, 'surah': ref.surah, 'ayah': ref.ayah},
        onConflict: 'user_id,surah,ayah',
        ignoreDuplicates: true,
      );
    } else {
      await _db.from('reader_bookmarks').delete().match({'user_id': userId, 'surah': ref.surah, 'ayah': ref.ayah});
    }
  }

  @override
  Future<AyahRef?> place() async {
    final prefs = await SharedPreferences.getInstance();
    try {
      final r = await _db.from('reader_progress').select('surah, ayah').maybeSingle();
      if (r != null) {
        final ref = AyahRef((r['surah'] as num).toInt(), (r['ayah'] as num).toInt());
        await prefs.setString(_placeKey(userId), ref.toString());
        return ref;
      }
    } catch (_) {
      // Offline: use the copy on the phone.
    }
    return AyahRef.parse(prefs.getString(_placeKey(userId)));
  }

  @override
  Future<void> savePlace(AyahRef ref) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_placeKey(userId), ref.toString());
    try {
      await _db.from('reader_progress').upsert({
        'user_id': userId,
        'surah': ref.surah,
        'ayah': ref.ayah,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      });
    } catch (_) {
      // Offline: saved on the phone, sent next time.
    }
  }

  @override
  Future<void> setContentReview(String reviewedBy) =>
      _db.rpc('set_content_review', params: {'p_reviewed_by': reviewedBy});

  @override
  Future<void> setSwitch(String key, bool on) => _db
      .from('app_settings')
      .update({'value': on, 'updated_at': DateTime.now().toUtc().toIso8601String()}).eq('key', key);

  @override
  Future<void> setReciters(List<Reciter> reciters) => _db.from('app_settings').update({
        'value': [for (final r in reciters) r.toJson()],
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }).eq('key', 'quran_audio_sources');

  @override
  Future<void> setMushafBaseUrl(String url) => _db.from('app_settings').update({
        'value': url.trim(),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }).eq('key', mushafBaseUrlKey);
}

/// Demo mode: everything is kept on the phone (SharedPreferences), so it
/// survives closing the app, as the real server does.
class DemoReaderRepository implements ReaderRepository {
  DemoReaderRepository(this.userId);
  final String userId;

  static const _settingsKey = 'reader.demo.settings';
  String get _bookmarksKey => 'reader.$userId.bookmarks';

  Future<Map<String, Object?>> _settings() async {
    final raw = (await SharedPreferences.getInstance()).getString(_settingsKey);
    if (raw == null) {
      return {
        'read_quran_enabled': true,
        'read_adhkar_enabled': true,
        'quran_audio_enabled': true,
        audioPermissionKey: true,
        'tasbeeh_enabled': true,
        'content_reviewed_by': ReadSide.demoDefault.reviewedBy,
        'quran_audio_sources': [for (final r in demoReciters) r.toJson()],
      };
    }
    return (jsonDecode(raw) as Map).cast<String, Object?>();
  }

  Future<void> _saveSettings(Map<String, Object?> s) async =>
      (await SharedPreferences.getInstance()).setString(_settingsKey, jsonEncode(s));

  @override
  Future<ReadSide> readSide() async => ReadSide.fromSettings(await _settings());

  @override
  Future<List<AyahRef>> bookmarks() async => [
        for (final s in (await SharedPreferences.getInstance()).getStringList(_bookmarksKey) ?? const <String>[])
          ?AyahRef.parse(s),
      ];

  @override
  Future<void> setBookmark(AyahRef ref, bool on) async {
    if (on) DemoModuleStore.requireCurrent('read_quran');
    if (on && !(await readSide()).quran) throw StateError('Quran reading is turned off.');
    final prefs = await SharedPreferences.getInstance();
    final list = [...prefs.getStringList(_bookmarksKey) ?? const <String>[]]..remove(ref.toString());
    if (on) list.insert(0, ref.toString());
    await prefs.setStringList(_bookmarksKey, list);
  }

  @override
  Future<AyahRef?> place() async => AyahRef.parse((await SharedPreferences.getInstance()).getString(_placeKey(userId)));

  @override
  Future<void> savePlace(AyahRef ref) async =>
      (await SharedPreferences.getInstance()).setString(_placeKey(userId), ref.toString());

  @override
  Future<void> setContentReview(String reviewedBy) async {
    final s = await _settings();
    final name = reviewedBy.trim();
    if (name.isEmpty) {
      for (final k in reviewedSwitches) {
        s[k] = false;
      }
    }
    s['content_reviewed_by'] = name;
    s['content_reviewed_at'] = name.isEmpty ? '' : DateTime.now().toUtc().toIso8601String();
    await _saveSettings(s);
  }

  @override
  Future<void> setSwitch(String key, bool on) async {
    final s = await _settings();
    if (on && reviewedSwitches.contains(key) && !ReadSide.fromSettings(s).reviewed) {
      throw StateError('A qualified Teacher must review the Quran and Adhkar text before the Read side is turned on.');
    }
    s[key] = on;
    await _saveSettings(s);
  }

  @override
  Future<void> setReciters(List<Reciter> reciters) async {
    final s = await _settings();
    s['quran_audio_sources'] = [for (final r in reciters) r.toJson()];
    await _saveSettings(s);
  }

  @override
  Future<void> setMushafBaseUrl(String url) async {
    final u = url.trim();
    if (u.isNotEmpty && (!u.startsWith('https://') || u.contains(' '))) {
      throw StateError('The address must start with https:// and have no spaces.');
    }
    final s = await _settings();
    s[mushafBaseUrlKey] = u;
    await _saveSettings(s);
  }
}

final readerRepositoryProvider = Provider<ReaderRepository>((ref) {
  final user = ref.watch(sessionProvider);
  final id = user?.id ?? 'nobody';
  return (user?.demo ?? true) ? DemoReaderRepository(id) : SupabaseReaderRepository(id);
});

/// The Admin's global Read side switches (Settings, "Read side"; Modules).
final readSideSettingsProvider = FutureProvider<ReadSide>((ref) async {
  final user = ref.watch(sessionProvider);
  // Guests (Explore Islam free, B-078) get the same switches through the
  // companion settings.
  if (user == null) return (await ref.watch(companionProvider.future)).readSide;
  return ref.watch(readerRepositoryProvider).readSide();
});

/// The one place the app asks whether the Read side (Quran, Adhkar) is on
/// for the signed-in person: the global switches narrowed by their modules
/// (`read_quran`, `quran_audio`, `read_adhkar`, `tasbeeh`).
final readSideProvider = FutureProvider<ReadSide>((ref) async {
  final side = await ref.watch(readSideSettingsProvider.future);
  return side.narrow(await ref.watch(myModulesProvider.future));
});

final bookmarksProvider = FutureProvider<List<AyahRef>>((ref) => ref.watch(readerRepositoryProvider).bookmarks());
final readingPlaceProvider = FutureProvider<AyahRef?>((ref) => ref.watch(readerRepositoryProvider).place());
