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

/// A school-style timetable slot. [startUtc] is "HH:MM" or "HH:MM:SS" in UTC.
class Slot {
  const Slot({required this.id, required this.shiftName, required this.startUtc});
  final String id;
  final String shiftName;
  final String startUtc;

  /// The slot's start on the next weekday, in the phone's local time.
  /// Uses a real date so daylight saving is applied correctly.
  DateTime nextLocalStart([DateTime? now]) {
    final parts = startUtc.split(':');
    var d = (now ?? DateTime.now()).toUtc();
    var start = DateTime.utc(d.year, d.month, d.day, int.parse(parts[0]), int.parse(parts[1]));
    while (start.isBefore(d) || start.weekday > DateTime.friday) {
      start = start.add(const Duration(days: 1));
    }
    return start.toLocal();
  }

  String localLabel([DateTime? now]) => DateFormat.jm().format(nextLocalStart(now));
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
  static final sample = Catalog(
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
    slots: const [
      Slot(id: 'slot-16', shiftName: 'UK/Ireland evening', startUtc: '16:00'),
      Slot(id: 'slot-17', shiftName: 'UK/Ireland evening', startUtc: '17:00'),
      Slot(id: 'slot-18', shiftName: 'UK/Ireland evening', startUtc: '18:00'),
      Slot(id: 'slot-19', shiftName: 'UK/Ireland evening', startUtc: '19:00'),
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
    db.from('slots').select('id, start_time_utc, shifts(name)').order('start_time_utc'),
    db.from('app_settings').select().inFilter('key', ['sibling_discount_pct', 'recording_addon_prices']),
  ]);
  final settings = {for (final r in results[2]) r['key'] as String: r['value']};
  return Catalog(
    plans: results[0].map(Plan.fromJson).toList(),
    slots: results[1]
        .map((r) => Slot(
              id: r['id'] as String,
              shiftName: (r['shifts'] as Map?)?['name'] as String? ?? '',
              startUtc: r['start_time_utc'] as String,
            ))
        .toList(),
    siblingDiscountPct: (settings['sibling_discount_pct'] as num?)?.toInt() ?? 0,
    recordingPrices: _cents(settings['recording_addon_prices']),
  );
});
