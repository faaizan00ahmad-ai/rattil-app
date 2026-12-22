import 'package:rattil/core/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/domain.dart';
import '../core/session.dart';
import 'modules_repository.dart';

class Plan {
  const Plan({
    required this.id,
    required this.name,
    required this.category,
    required this.classMinutes,
    required this.prices,
    required this.femalePremium,
  });

  final String id;
  final String name;
  final LearnerCategory category;
  final int classMinutes;
  final Map<String, int> prices; // currency -> cents
  final Map<String, int> femalePremium;

  factory Plan.fromJson(Map<String, dynamic> j) => Plan(
        id: j['id'] as String,
        name: j['name'] as String,
        category: LearnerCategory.values.byName(j['category'] as String),
        classMinutes: (j['class_minutes'] as num).toInt(),
        prices: _cents(j['prices']),
        femalePremium: _cents(j['female_premium']),
      );
}

/// A school-style timetable slot, e.g. 17:00 London time on weekdays.
/// [nextStart] is its next weekday start as a UTC instant, worked out by the
/// server so daylight saving is right; it is shown in the phone's local time.
class Slot {
  const Slot({required this.id, required this.shiftName, required this.region, required this.nextStart});
  final String id;
  final String shiftName;
  final String region; // uk_ie | north_america | adult_day
  final DateTime nextStart;

  String localLabel() => DateFormat.jm().format(nextStart.toLocal());

  /// UK and Ireland families get the UK shift; USA and Canada the North America shift.
  bool suits(Country country) => switch (country) {
        Country.gb || Country.ie => region != 'north_america',
        Country.us || Country.ca => region != 'uk_ie',
      };

  factory Slot.fromJson(Map<String, dynamic> j) => Slot(
        id: j['id'] as String,
        shiftName: j['shift_name'] as String? ?? '',
        region: j['region'] as String? ?? '',
        nextStart: DateTime.parse(j['next_start_at'] as String).toUtc(),
      );
}

/// Next weekday at [hour]:[minute] UTC. Demo data only.
DateTime nextWeekdayUtc(int hour, int minute, [DateTime? now]) {
  final n = (now ?? clock.now()).toUtc();
  var d = DateTime.utc(n.year, n.month, n.day, hour, minute);
  while (d.isBefore(n) || d.weekday > DateTime.friday) {
    d = d.add(const Duration(days: 1));
  }
  return d;
}

class Catalog {
  const Catalog({
    required this.plans,
    required this.slots,
    required this.siblingDiscountPct,
    required this.recordingPrices,
    this.recordingsEnabled = false,
    this.policyVersion = demoPolicyVersion,
  });

  final List<Plan> plans;
  final List<Slot> slots;
  final int siblingDiscountPct;
  final Map<String, int> recordingPrices;

  /// B-008: the "Record classes" add-on is offered and charged only while
  /// the Admin has Class recordings on (and on for this parent).
  final bool recordingsEnabled;

  /// The privacy policy version the consents are stored with (B-010). Kept
  /// in one place: the `policy_version` setting.
  final String policyVersion;

  Catalog withRecordings(bool on) => Catalog(
        plans: plans,
        slots: slots,
        siblingDiscountPct: siblingDiscountPct,
        recordingPrices: recordingPrices,
        recordingsEnabled: on,
        policyVersion: policyVersion,
      );

  /// The monthly premium for a female Teacher, for this learner's plan.
  int femalePremium(LearnerCategory category, int minutes, String currency) =>
      planFor(category, minutes)?.femalePremium[currency] ?? 0;

  Plan? planFor(LearnerCategory category, int minutes) {
    for (final p in plans) {
      if (p.category == category && p.classMinutes == minutes) return p;
    }
    return null;
  }

  /// Same values as supabase/seed.sql, for demo mode and tests. Class
  /// recordings follow the demo Admin's switch (off at first).
  static Catalog get sample => Catalog(
    plans: [
      for (final c in LearnerCategory.values)
        for (final m in const [30, 45])
          Plan(
            id: 'plan-${c.name}-$m',
            name: '${c.label} · $m min · 5 days',
            category: c,
            classMinutes: m,
            prices: m == 30
                ? const {'GBP': 8000, 'EUR': 9000, 'USD': 10000, 'CAD': 13500}
                : const {'GBP': 10000, 'EUR': 11500, 'USD': 12500, 'CAD': 17000},
            femalePremium: const {'GBP': 1000, 'EUR': 1200, 'USD': 1500, 'CAD': 2000},
          ),
    ],
    slots: [
      for (final h in const [16, 17, 18, 19])
        Slot(id: 'slot-uk-$h', shiftName: 'UK/Ireland evening', region: 'uk_ie', nextStart: nextWeekdayUtc(h, 0)),
      for (final h in const [21, 22, 23])
        Slot(id: 'slot-na-$h', shiftName: 'North America evening', region: 'north_america', nextStart: nextWeekdayUtc(h, 0)),
    ],
    siblingDiscountPct: 10,
    recordingPrices: const {'GBP': 3000, 'EUR': 3500, 'USD': 3800, 'CAD': 5200},
    recordingsEnabled: DemoRecordingStore.enabled,
  );
}

/// The policy version in demo mode (the server's `policy_version` setting).
const demoPolicyVersion = '2026-12-01';

/// Demo mode: the Admin's Class recordings switch (B-008), for the whole run.
class DemoRecordingStore {
  static bool enabled = false;
  static void resetForTests() => enabled = false;
}

Map<String, int> _cents(Object? json) =>
    (json as Map? ?? const {}).map((k, v) => MapEntry(k as String, (v as num).toInt()));

final catalogProvider = FutureProvider<Catalog>((ref) async {
  final user = ref.watch(sessionProvider);
  // The parent's own Class recordings module (B-068), as the server prices it.
  final access = user == null ? ModuleAccess.all : await ref.watch(myModulesProvider.future);
  if (user == null || user.demo) {
    final sample = Catalog.sample;
    return sample.withRecordings(sample.recordingsEnabled && access.on(recordingsModule));
  }

  final db = Supabase.instance.client;
  final results = await Future.wait([
    db.from('plans').select().eq('active', true).eq('is_family_package', false),
    db.from('slot_options').select().order('next_start_at'),
    db.from('app_settings').select().inFilter(
        'key', ['sibling_discount_pct', 'recording_addon_prices', recordingsSetting, 'policy_version']),
  ]);
  final settings = {for (final r in results[2]) r['key'] as String: r['value']};
  return Catalog(
    plans: results[0].map(Plan.fromJson).toList(),
    slots: results[1].map(Slot.fromJson).toList(),
    siblingDiscountPct: (settings['sibling_discount_pct'] as num?)?.toInt() ?? 0,
    recordingPrices: _cents(settings['recording_addon_prices']),
    recordingsEnabled: settings[recordingsSetting] == true && access.on(recordingsModule),
    policyVersion: '${settings['policy_version'] ?? 'unversioned'}',
  );
});

/// B-008: the module and its switch for everyone.
const recordingsModule = 'class_recordings';
const recordingsSetting = 'recordings_enabled';

/// The Admin's Class recordings switch (for everyone).
final recordingsSwitchProvider = FutureProvider<bool>((ref) async {
  final user = ref.watch(sessionProvider);
  if (user == null || user.demo) return DemoRecordingStore.enabled;
  final row = await Supabase.instance.client.from('app_settings').select('value').eq('key', recordingsSetting).maybeSingle();
  return row?['value'] == true;
});
