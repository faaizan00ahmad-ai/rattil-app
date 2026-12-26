import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/formats.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/clock.dart';
import '../core/session.dart';
import '../core/time_zones.dart';
import 'account_repository.dart' show MakeupCredit;
import 'classes_repository.dart' show DemoClassChanges;
import 'notifications_repository.dart';
import 'sample_data.dart';

/// A free time for a makeup class (B-173): the team and the learner are both
/// free, it is a weekday in the family's time, it has not passed, and it ends
/// before the credit's use-by date.
class MakeupSlot {
  const MakeupSlot({required this.startsAt, required this.endsAt, this.timezone});
  final DateTime startsAt;
  final DateTime endsAt;

  /// The family's time zone, to show the time as they see it.
  final String? timezone;

  factory MakeupSlot.fromJson(Map<String, dynamic> j) => MakeupSlot(
        startsAt: DateTime.parse(j['starts_at'] as String).toUtc(),
        endsAt: DateTime.parse(j['ends_at'] as String).toUtc(),
        timezone: j['timezone'] as String?,
      );
}

abstract class CoordinatorRepository {
  /// The team's free slots for a makeup credit (B-173).
  Future<List<MakeupSlot>> makeupSlots(MakeupCredit credit);
}

class SupabaseCoordinatorRepository implements CoordinatorRepository {
  SupabaseClient get _db => Supabase.instance.client;

  @override
  Future<List<MakeupSlot>> makeupSlots(MakeupCredit credit) async {
    final rows = await _db.rpc('makeup_slots', params: {'p_credit_id': credit.id}) as List;
    return rows.cast<Map<String, dynamic>>().map(MakeupSlot.fromJson).toList();
  }
}

/// Demo mode: Maryam's makeup (credit demo-c1) is on Team Amina, in London.
/// The team's slots are the UK evening ones (16:00 to 19:00), and its classes
/// are the demo timetable's (B-173).
class DemoCoordinatorRepository implements CoordinatorRepository {
  /// Makeups booked in the demo, so a second booking cannot clash.
  static final booked = <(DateTime, DateTime)>[];
  static void resetForTests() => booked.clear();

  static const _slotHoursUtc = [16, 17, 18, 19];

  /// The demo credit's learner, minutes and expiry.
  static const _credits = {'demo-c1': (learner: 'Maryam', minutes: 45)};

  /// A credit's learner and minutes: the demo credit, or a free makeup the
  /// academy owes (B-037), as long as the class it replaces.
  static ({String learner, int minutes}) _creditOf(String creditId) {
    final known = _credits[creditId];
    if (known != null) return known;
    final k = DemoClassChanges.academyCredits.where((k) => k.id == creditId).firstOrNull;
    if (k == null) return (learner: 'Maryam', minutes: 45);
    final c = SampleData.find(k.sessionId) ??
        SampleData.todayClasses(everyone: true).where((c) => c.id == k.sessionId).firstOrNull;
    return (learner: k.studentName, minutes: c == null ? 30 : c.endsAt.difference(c.startsAt).inMinutes);
  }

  /// Every free slot before [expiresAt] for a credit.
  static List<MakeupSlot> slotsFor(String creditId, DateTime expiresAt, [DateTime? now]) {
    final credit = _creditOf(creditId);
    final t = (now ?? clock.now()).toUtc();
    final team = SampleData.isBilalLearner(credit.learner) ? SampleData.teamTimesBilal : SampleData.teamTimesAmina;
    final out = <MakeupSlot>[];
    for (var day = DateTime.utc(t.year, t.month, t.day); !day.isAfter(expiresAt.toUtc()); day = day.add(const Duration(days: 1))) {
      for (final h in _slotHoursUtc) {
        final start = day.add(Duration(hours: h));
        final end = start.add(Duration(minutes: credit.minutes));
        final family = inZone(start, demoHomeZone)!;
        if (!start.isAfter(t) || end.isAfter(expiresAt.toUtc()) || family.weekday > DateTime.friday) continue;
        bool clash((DateTime, DateTime) b) => start.isBefore(b.$2) && b.$1.isBefore(end);
        // The team's daily classes, at their local times that day.
        final local = start.toLocal();
        final busy = [
          // Today's classes are where the demo timetable puts them today.
          for (final c in SampleData.todayClasses(everyone: true))
            if (SampleData.isBilalLearner(c.studentName) == SampleData.isBilalLearner(credit.learner)) (c.startsAt, c.endsAt),
          for (final (hh, mm, minutes) in team)
            (DateTime(local.year, local.month, local.day, hh, mm).toUtc(),
                DateTime(local.year, local.month, local.day, hh, mm).add(Duration(minutes: minutes)).toUtc()),
          ...booked,
        ];
        if (busy.any(clash)) continue;
        out.add(MakeupSlot(startsAt: start, endsAt: end, timezone: demoHomeZone));
      }
    }
    return out;
  }

  /// As book_makeup: refuses a past time or a clash, then tells the team and
  /// the family.
  static void book(String creditId, DateTime startsAt, DateTime expiresAt) {
    final free = slotsFor(creditId, expiresAt);
    final slot = free.where((s) => s.startsAt == startsAt.toUtc()).firstOrNull;
    if (!startsAt.toUtc().isAfter(clock.now().toUtc())) throw StateError('Pick a time that has not passed.');
    if (slot == null) throw StateError('The team has another class at that time. Pick another slot.');
    booked.add((slot.startsAt, slot.endsAt));
    final learner = _creditOf(creditId).learner;
    final when = familyDay(slot.startsAt, slot.timezone);
    final body = "$learner's makeup class is on $when.";
    DemoNotificationsRepository.addFor('demo-parent', kind: 'makeup', title: 'Makeup class booked', body: body);
    DemoNotificationsRepository.addFor('demo-teacher', kind: 'makeup', title: 'Makeup class booked', body: body);
    DemoNotificationsRepository.addFor('demo-qc', kind: 'makeup', title: 'Makeup class booked', body: body);
  }

  @override
  Future<List<MakeupSlot>> makeupSlots(MakeupCredit credit) async => slotsFor(credit.id, credit.expiresAt);
}

/// "Wed 23 Dec, 5:30 PM UK": the day and time in the family's zone (B-173).
String familyDay(DateTime utc, String? zone) {
  final local = inZone(utc, zone);
  if (local == null || zone == null) return '${_dayFormat(utc.toLocal())}, ${localTime(utc)}';
  return '${_dayFormat(local)}, ${familyTime(utc, zone, short: true)}';
}

/// "Wed 23 Dec, 5:30 PM UK · 10:30 PM PKT": the family's day, then both
/// times in the order the office picked (B-125).
String makeupSlotLabel(DateTime utc, String? zone, {String first = 'device'}) {
  final day = inZone(utc, zone) ?? utc.toLocal();
  return '${_dayFormat(day)}, ${officeClassTime(utc, zone, first: first)}';
}

String _dayFormat(DateTime d) => dayFormat.format(d);

final coordinatorRepositoryProvider = Provider<CoordinatorRepository>((ref) {
  final user = ref.watch(sessionProvider);
  return (user?.demo ?? true) ? DemoCoordinatorRepository() : SupabaseCoordinatorRepository();
});

final makeupSlotsProvider = FutureProvider.autoDispose
    .family<List<MakeupSlot>, MakeupCredit>((ref, c) => ref.watch(coordinatorRepositoryProvider).makeupSlots(c));
