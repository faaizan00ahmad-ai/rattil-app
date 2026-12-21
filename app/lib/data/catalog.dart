import 'package:rattil/core/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/domain.dart';
import '../core/session.dart';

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
  });

  final List<Plan> plans;
  final List<Slot> slots;
  final int siblingDiscountPct;
  final Map<String, int> recordingPrices;

  Plan? planFor(LearnerCategory category, int minutes) {
    for (final p in plans) {
      if (p.category == category && p.classMinutes == minutes) return p;
    }
    return null;
  }

  /// Same values as supabase/seed.sql, for demo mode and tests.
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
  );
}

Map<String, int> _cents(Object? json) =>
    (json as Map? ?? const {}).map((k, v) => MapEntry(k as String, (v as num).toInt()));

final catalogProvider = FutureProvider<Catalog>((ref) async {
  final user = ref.watch(sessionProvider);
  if (user == null || user.demo) return Catalog.sample;

  final db = Supabase.instance.client;
  final results = await Future.wait([
    db.from('plans').select().eq('active', true).eq('is_family_package', false),
    db.from('slot_options').select().order('next_start_at'),
    db.from('app_settings').select().inFilter('key', ['sibling_discount_pct', 'recording_addon_prices']),
  ]);
  final settings = {for (final r in results[2]) r['key'] as String: r['value']};
  return Catalog(
    plans: results[0].map(Plan.fromJson).toList(),
    slots: results[1].map(Slot.fromJson).toList(),
    siblingDiscountPct: (settings['sibling_discount_pct'] as num?)?.toInt() ?? 0,
    recordingPrices: _cents(settings['recording_addon_prices']),
  );
});
