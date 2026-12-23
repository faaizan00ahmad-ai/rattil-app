import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config.dart';
import '../../core/session.dart';
import '../modules_repository.dart';
import '../reader_repository.dart';
import 'zakat.dart';

/// The sections of the Islamic companion the Admin can switch off. The
/// Quran, Listen, Adhkar and Tasbeeh switches are the B-069 Read side ones.
/// Each section is a B-068 module ([module]); [key] is its switch for
/// everyone.
enum CompanionSection {
  prayer('companion_prayer_enabled', 'Prayer times', 'companion_prayer'),
  qibla('companion_qibla_enabled', 'Qibla', 'companion_qibla'),
  hijri('companion_hijri_enabled', 'Hijri calendar', 'companion_hijri'),
  zakat('companion_zakat_enabled', 'Zakat calculator', 'companion_zakat'),
  names('companion_names_enabled', '99 Names', 'companion_names'),
  hadith('companion_hadith_enabled', 'Hadith', 'companion_hadith');

  const CompanionSection(this.key, this.label, this.module);
  final String key;
  final String label;
  final String module;
}

const guestKey = 'companion_guest_enabled';
const hijriAdjustKey = 'hijri_adjust_days';
const metalPricesKey = 'zakat_metal_prices';

/// What is on in the companion. One object, read through [companionProvider],
/// so the Modules system (B-068) only has to change that provider.
class Companion {
  const Companion({
    this.guest = false,
    this.sections = const {},
    this.hijriAdjust = 0,
    this.metalPrices = const {},
    this.donations = false,
    this.readSide = ReadSide.off,
  });

  /// "Explore Islam free" on the start screen.
  final bool guest;
  final Set<CompanionSection> sections;

  /// Admin's moon-sighting correction, -2 to 2 days.
  final int hijriAdjust;

  /// Per currency (GBP, EUR, USD, CAD, PKR...).
  final Map<String, MetalPrices> metalPrices;
  final bool donations;

  /// Quran, Listen, Adhkar, Tasbeeh (with the content-review rule).
  final ReadSide readSide;

  bool on(CompanionSection s) => sections.contains(s);

  static const off = Companion();

  /// For one signed-in person: each section also needs its module, and the
  /// Read side parts are the person's own ([readSideProvider]).
  Companion narrow(ModuleAccess m, ReadSide side) => Companion(
        guest: guest,
        sections: {for (final c in sections) if (m.on(c.module)) c},
        hijriAdjust: hijriAdjust,
        metalPrices: metalPrices,
        donations: donations,
        readSide: side,
      );

  static const keys = [guestKey, hijriAdjustKey, metalPricesKey, 'donations_enabled'];

  factory Companion.fromSettings(Map<String, Object?> s) {
    final prices = <String, MetalPrices>{};
    final raw = s[metalPricesKey];
    if (raw is Map) {
      for (final e in raw.entries) {
        final p = MetalPrices.fromJson(e.value);
        if (p != null) prices['${e.key}'] = p;
      }
    }
    final adj = s[hijriAdjustKey];
    return Companion(
      guest: s[guestKey] == true,
      sections: {
        for (final c in CompanionSection.values)
          if (s[c.key] == true) c,
      },
      hijriAdjust: adj is num ? adj.toInt().clamp(-2, 2) : 0,
      metalPrices: prices,
      donations: s['donations_enabled'] == true,
      readSide: ReadSide.fromSettings(s),
    );
  }

  /// Demo mode (no server): everything on, sample prices clearly marked as
  /// samples on the Zakat screen.
  static Map<String, Object?> demoSettings() => {
    guestKey: true,
    for (final c in CompanionSection.values) c.key: true,
    hijriAdjustKey: 0,
    metalPricesKey: {
      'GBP': {'gold_per_gram': 85.0, 'silver_per_gram': 1.0},
      'USD': {'gold_per_gram': 110.0, 'silver_per_gram': 1.3},
      'CAD': {'gold_per_gram': 150.0, 'silver_per_gram': 1.8},
      'EUR': {'gold_per_gram': 100.0, 'silver_per_gram': 1.2},
      'PKR': {'gold_per_gram': 30000.0, 'silver_per_gram': 350.0},
    },
    'donations_enabled': true,
    'read_quran_enabled': true,
    'read_adhkar_enabled': true,
    'quran_audio_enabled': true,
    'quran_audio_host_permission': true,
    'tasbeeh_enabled': true,
    'content_reviewed_by': ReadSide.demoDefault.reviewedBy,
    'quran_audio_sources': [for (final r in demoReciters) r.toJson()],
  };
}

abstract class CompanionRepository {
  Future<Companion> load();

  /// Admin only.
  Future<void> setSwitch(String key, bool on);
  Future<void> setHijriAdjust(int days);
  Future<void> setMetalPrices(Map<String, MetalPrices> prices);
}

/// Works for guests too: companion_settings() is the one function open to
/// anon, and gives only the non-secret switches.
class SupabaseCompanionRepository implements CompanionRepository {
  SupabaseClient get _db => Supabase.instance.client;

  @override
  Future<Companion> load() async {
    final raw = await _db.rpc('companion_settings');
    return Companion.fromSettings(raw is Map ? raw.cast<String, Object?>() : const {});
  }

  Future<void> _set(String key, Object value) =>
      _db.from('app_settings').update({'value': value, 'updated_at': DateTime.now().toUtc().toIso8601String()}).eq('key', key);

  @override
  Future<void> setSwitch(String key, bool on) => _set(key, on);
  @override
  Future<void> setHijriAdjust(int days) => _set(hijriAdjustKey, days.clamp(-2, 2));
  @override
  Future<void> setMetalPrices(Map<String, MetalPrices> prices) =>
      _set(metalPricesKey, {for (final e in prices.entries) e.key: e.value.toJson()});
}

/// Demo mode: kept on the phone. The Read side switches come from the demo
/// Read side store, so the Admin's B-069 card and this one agree.
class DemoCompanionRepository implements CompanionRepository {
  static const _key = 'companion.demo.settings';

  Future<Map<String, Object?>> _own() async {
    final raw = (await SharedPreferences.getInstance()).getString(_key);
    final base = Companion.demoSettings();
    if (raw != null) base.addAll((jsonDecode(raw) as Map).cast<String, Object?>());
    return base;
  }

  Future<void> _save(String key, Object value) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    final m = raw == null ? <String, Object?>{} : (jsonDecode(raw) as Map).cast<String, Object?>();
    m[key] = value;
    await prefs.setString(_key, jsonEncode(m));
  }

  @override
  Future<Companion> load() async {
    final s = await _own();
    final side = await DemoReaderRepository('nobody').readSide();
    final c = Companion.fromSettings(s);
    return Companion(
      guest: c.guest,
      sections: c.sections,
      hijriAdjust: c.hijriAdjust,
      metalPrices: c.metalPrices,
      donations: c.donations,
      readSide: side,
    );
  }

  @override
  Future<void> setSwitch(String key, bool on) => _save(key, on);
  @override
  Future<void> setHijriAdjust(int days) => _save(hijriAdjustKey, days.clamp(-2, 2));
  @override
  Future<void> setMetalPrices(Map<String, MetalPrices> prices) =>
      _save(metalPricesKey, {for (final e in prices.entries) e.key: e.value.toJson()});
}

final companionRepositoryProvider = Provider<CompanionRepository>((ref) {
  final user = ref.watch(sessionProvider);
  final demo = user?.demo ?? !AppConfig.hasBackend;
  return demo ? DemoCompanionRepository() : SupabaseCompanionRepository();
});

/// The Admin's switches for everyone (what guests get, and the Admin card).
final companionProvider = FutureProvider<Companion>((ref) => ref.watch(companionRepositoryProvider).load());

/// The one place the app asks what the companion shows this person: guests
/// get the switches for everyone; signed-in people are narrowed by their
/// modules (sections and the Read side, B-068).
final myCompanionProvider = FutureProvider<Companion>((ref) async {
  final c = await ref.watch(companionProvider.future);
  if (ref.watch(sessionProvider) == null) return c;
  final m = await ref.watch(myModulesProvider.future);
  final side = await ref.watch(readSideProvider.future);
  return c.narrow(m, side);
});
