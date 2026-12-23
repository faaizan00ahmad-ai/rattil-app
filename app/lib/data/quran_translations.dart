import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/content_language.dart';
import '../core/session.dart';
import '../features/reader/quran_data.dart';
import 'companion/companion_prefs.dart';
import 'companion/places.dart';
import 'quran_downloads.dart';

/// Translations under the Arabic: none, English, Urdu or Hindi. Each is a
/// download (about 1.5 to 3 MB), kept on the phone, checked against the
/// SHA-256 in the manifest; the text is never changed.

/// The translation used for each language when the person has not picked one.
const defaultTranslationFor = {
  ContentLanguage.english: 'en.pickthall',
  ContentLanguage.urdu: 'ur.jalandhry',
  ContentLanguage.hindi: 'hi.farooq',
};

const noTranslation = 'none';
const _choiceKey = 'reader.translationChoice';

/// The person's own choice: null until they pick (then the default for
/// their country applies), [noTranslation], or a translation id.
class TranslationChoice extends Notifier<String?> {
  @override
  String? build() {
    unawaited(SharedPreferences.getInstance().then((p) {
      final v = p.getString(_choiceKey);
      if (v != null && ref.mounted) state = v;
    }));
    return null;
  }

  Future<void> set(String id) async {
    state = id;
    await (await SharedPreferences.getInstance()).setString(_choiceKey, id);
  }
}

final translationChoiceProvider = NotifierProvider<TranslationChoice, String?>(TranslationChoice.new);

/// The signed-in person's profile country (parents and learners), if any.
final profileCountryProvider = FutureProvider<String?>((ref) async {
  final user = ref.watch(sessionProvider);
  if (user == null || user.demo) return null;
  try {
    final r = await Supabase.instance.client.from('profiles').select('country').eq('id', user.id).maybeSingle();
    return r?['country'] as String?;
  } catch (_) {
    return null;
  }
});

/// The phone's region (tests override it).
final phoneCountryProvider = Provider<String?>((ref) => phoneCountry());

/// The default language: profile country, then the prayer place, then the phone.
final contentLanguageProvider = Provider<ContentLanguage>((ref) {
  final prefs = ref.watch(companionPrefsProvider);
  return contentLanguageFor(contentCountry(
    profile: ref.watch(profileCountryProvider).value,
    // The place is London until the person sets one; only a chosen place counts.
    place: prefs.place == defaultPlace ? null : prefs.place.country,
    phone: ref.watch(phoneCountryProvider),
  ));
});

/// The translation to show: the person's choice, else their country's default.
final wantedTranslationProvider = Provider<String>((ref) =>
    ref.watch(translationChoiceProvider) ?? defaultTranslationFor[ref.watch(contentLanguageProvider)]!);

/// Ids of translations already on the phone (refreshed after a download).
final downloadedTranslationsProvider = FutureProvider<Set<String>>((ref) async {
  final files = await ref.watch(quranFilesProvider.future);
  return {
    for (final t in files.manifest.translations)
      if (await files.has(t.file)) t.id,
  };
});

Future<QuranTranslation> _read(QuranFiles files, TranslationInfo t) async {
  final j = jsonDecode(utf8.decode(await files.get(t.file))) as Map<String, dynamic>;
  final byAyah = <String, String>{
    for (final a in (j['quran'] as List).cast<Map>()) '${a['chapter']}:${a['verse']}': '${a['text']}',
  };
  return QuranTranslation(id: t.id, language: t.language, name: '${t.name}: ${t.by}', source: t.file, byAyah: byAyah);
}

/// Downloads a translation (from the reading options or the offer card).
Future<void> downloadTranslation(WidgetRef ref, String id) async {
  final files = await ref.read(quranFilesProvider.future);
  final t = files.manifest.translations.firstWhere((t) => t.id == id);
  await files.get(t.file);
  ref.invalidate(downloadedTranslationsProvider);
}

/// The translation shown under the Arabic: the wanted one once downloaded;
/// until then English if that is on the phone; none if the person chose none.
final shownTranslationProvider = FutureProvider<QuranTranslation?>((ref) async {
  final wanted = ref.watch(wantedTranslationProvider);
  if (wanted == noTranslation) return null;
  final files = await ref.watch(quranFilesProvider.future);
  final have = await ref.watch(downloadedTranslationsProvider.future);
  // A language with no recorded file falls back to English.
  final listed = files.manifest.translations.any((t) => t.id == wanted);
  final want = listed ? wanted : defaultTranslationFor[ContentLanguage.english]!;
  final id = have.contains(want) ? want : (have.contains('en.pickthall') ? 'en.pickthall' : null);
  if (id == null) return null;
  return _read(files, files.manifest.translations.firstWhere((t) => t.id == id));
});

/// The wanted translation when it still needs downloading (for the offer card).
final translationToOfferProvider = FutureProvider<({TranslationInfo info, int bytes})?>((ref) async {
  final wanted = ref.watch(wantedTranslationProvider);
  if (wanted == noTranslation) return null;
  final have = await ref.watch(downloadedTranslationsProvider.future);
  if (have.contains(wanted)) return null;
  final files = await ref.watch(quranFilesProvider.future);
  final t = files.manifest.translations.where((t) => t.id == wanted).firstOrNull ??
      // Not recorded: offer English instead (if it is not on the phone).
      (have.contains('en.pickthall') ? null : files.manifest.translations.where((t) => t.id == 'en.pickthall').firstOrNull);
  return t == null ? null : (info: t, bytes: files.manifest.files[t.file]?.bytes ?? 0);
});

/// "Urdu translation coming soon" when the wanted language has no recorded
/// file (English is shown instead); null otherwise.
final translationComingSoonProvider = FutureProvider<String?>((ref) async {
  final wanted = ref.watch(wantedTranslationProvider);
  if (wanted == noTranslation) return null;
  final files = await ref.watch(quranFilesProvider.future);
  if (files.manifest.translations.any((t) => t.id == wanted)) return null;
  final lang = ContentLanguage.fromCode(wanted.split('.').first) ?? ContentLanguage.english;
  return '${lang.label} translation coming soon';
});
