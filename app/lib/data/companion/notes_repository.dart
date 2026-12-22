import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/clock.dart';
import '../../core/session.dart';
import '../reader_repository.dart';

/// Private notes on ayahs. Signed in (live): saved on the server
/// (companion_notes, owner only). Guests and demo: kept on the phone.
abstract class NotesRepository {
  Future<Map<AyahRef, String>> notes();

  /// An empty [text] removes the note.
  Future<void> save(AyahRef ref, String text);
}

class SupabaseNotesRepository implements NotesRepository {
  SupabaseNotesRepository(this.userId);
  final String userId;
  SupabaseClient get _db => Supabase.instance.client;

  @override
  Future<Map<AyahRef, String>> notes() async => {
    for (final r in await _db.from('companion_notes').select('surah, ayah, note').order('updated_at', ascending: false))
      AyahRef((r['surah'] as num).toInt(), (r['ayah'] as num).toInt()): r['note'] as String,
  };

  @override
  Future<void> save(AyahRef ref, String text) async {
    final t = text.trim();
    if (t.isEmpty) {
      await _db.from('companion_notes').delete().match({'user_id': userId, 'surah': ref.surah, 'ayah': ref.ayah});
    } else {
      await _db.from('companion_notes').upsert({
        'user_id': userId,
        'surah': ref.surah,
        'ayah': ref.ayah,
        'note': t.length > 2000 ? t.substring(0, 2000) : t,
        'updated_at': clock.now().toUtc().toIso8601String(),
      });
    }
  }
}

class LocalNotesRepository implements NotesRepository {
  LocalNotesRepository(this.userId);
  final String userId;
  String get _key => 'companion.$userId.notes';

  @override
  Future<Map<AyahRef, String>> notes() async {
    final raw = (await SharedPreferences.getInstance()).getString(_key);
    if (raw == null) return {};
    return {
      for (final e in (jsonDecode(raw) as Map).entries)
        if (AyahRef.parse(e.key as String) != null) AyahRef.parse(e.key as String)!: '${e.value}',
    };
  }

  @override
  Future<void> save(AyahRef ref, String text) async {
    final all = {for (final e in (await notes()).entries) e.key.toString(): e.value};
    final t = text.trim();
    if (t.isEmpty) {
      all.remove(ref.toString());
    } else {
      all[ref.toString()] = t.length > 2000 ? t.substring(0, 2000) : t;
    }
    await (await SharedPreferences.getInstance()).setString(_key, jsonEncode(all));
  }
}

final notesRepositoryProvider = Provider<NotesRepository>((ref) {
  final user = ref.watch(sessionProvider);
  if (user == null) return LocalNotesRepository('guest');
  return user.demo ? LocalNotesRepository(user.id) : SupabaseNotesRepository(user.id);
});

final ayahNotesProvider = FutureProvider<Map<AyahRef, String>>((ref) => ref.watch(notesRepositoryProvider).notes());
