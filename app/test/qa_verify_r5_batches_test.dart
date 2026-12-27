// QA verify, round 5, batches 2 to 6 (docs/team/qa_verify_r5.md): probes
// for criteria the developer tests did not cover. Tests only; no product code.
import 'dart:io';

import 'package:clock/clock.dart' as package_clock;
import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/core/clock.dart';
import 'package:rattil/core/domain.dart';
import 'package:rattil/core/learner_focus.dart';
import 'package:rattil/core/theme.dart';
import 'package:rattil/data/companion/companion_repository.dart';
import 'package:rattil/data/companion/prayer_adhan.dart';
import 'package:rattil/data/reader_repository.dart';
import 'package:rattil/data/reports_repository.dart';
import 'package:rattil/features/companion/admin_companion_card.dart';
import 'package:rattil/features/parent/onboarding/onboarding_controller.dart';
import 'package:rattil/features/reader/admin_read_side_card.dart';
import 'package:rattil/features/reader/tasbeeh_phrases.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import 'fast_dhikr_test.dart' show phrases;

void main() {
  // ------------------------------------------------------------ adhan files
  test('B-400 SOURCE.md lists every in-app adhan file with its real SHA-256', () {
    final source = File('assets/adhan/SOURCE.md').readAsStringSync();
    final names = <String>{
      for (final m in muezzins.where((m) => m.inApp)) ...m.files,
      bundledSoundRaw,
    };
    expect(names, containsAll(['adhan_madinah', 'adhan_madinah_short', 'adhan_hadi', 'adhan_hadi_short', 'adhan_azeez']));
    for (final n in names) {
      final asset = File('assets/adhan/$n.mp3');
      final raw = File('android/app/src/main/res/raw/$n.mp3');
      final hash = sha256.convert(asset.readAsBytesSync()).toString();
      expect(sha256.convert(raw.readAsBytesSync()).toString(), hash, reason: '$n: the Android copy is the same file');
      final row = source.split('\n').firstWhere((l) => l.contains('`$n.mp3`'), orElse: () => '');
      expect(row, isNotEmpty, reason: '$n.mp3 has a row in SOURCE.md');
      expect(row, contains(hash), reason: '$n.mp3: SOURCE.md names its SHA-256');
    }
    // The default voice and its licence and author.
    expect(defaultMuezzinId, 'madinah_nabawi');
    expect(source, contains('CC BY 3.0'));
    expect(source, contains('ejaz215'));
    expect(muezzinById('madinah_nabawi').credit, contains('ejaz215'), reason: 'CC BY: the author is credited in the app');
  });

  // ------------------------------------------------------------ B-398 again
  // The QA-R5-02 fix joins a phrase to the one before when the pause is
  // 250 to 600 ms and at least 0.7 of the voice before it. Probe: does an
  // even pace of separate phrases still give one burst each?
  group('B-398 even paces keep every phrase (burst counter)', () {
    int run(List<double> levels) {
      final b = BurstCounter();
      final t0 = DateTime.utc(2027, 1, 1);
      var n = 0;
      for (final (i, l) in levels.indexed) {
        if (b.add(l, t0.add(Duration(milliseconds: 20 * i)))) n++;
      }
      return n;
    }

    for (final (voice, gap) in [(28, 14), (25, 20), (22, 18), (30, 25), (20, 20)]) {
      test('33 phrases of ${voice * 20} ms with ${gap * 20} ms pauses count 33', () {
        expect(run(phrases(33, voice: voice, gap: gap).$1), 33);
      });
    }
  });

  // ------------------------------------------------------------ R5-8 paging
  group('R5-8 reports in pages', () {
    final now = DateTime.utc(2026, 12, 26, 12);
    package_clock.Clock? saved;
    setUp(() {
      saved = debugClockOverride;
      debugSetClock(package_clock.Clock.fixed(now));
    });
    tearDown(() => debugSetClock(saved));

    test('two classes at the same time on a page boundary are both reached with Show older reports', () async {
      // 29 classes on separate days, then two classes that start at the same
      // time (two learners of one QC, or two children of one family, at
      // 5:00 PM), then 5 older ones: 36 reports.
      final all = <ClassReport>[
        for (var i = 0; i < 29; i++) _report('d$i', now.subtract(Duration(days: i + 1))),
        _report('same-a', now.subtract(const Duration(days: 40)), name: 'Aisha'),
        _report('same-b', now.subtract(const Duration(days: 40)), name: 'Yusuf'),
        for (var i = 0; i < 5; i++) _report('old$i', now.subtract(Duration(days: 50 + i))),
      ];
      final repo = _ServerLikeReports(all);
      final c = ProviderContainer(overrides: [
        reportsRepositoryProvider.overrideWithValue(repo),
        focusedLearnerProvider.overrideWithValue(null),
      ]);
      addTearDown(c.dispose);
      const key = (false, null);
      final sub = c.listen(reportsPagerProvider(key), (_, _) {});
      addTearDown(sub.close);
      await c.read(reportsPagerProvider(key).future);
      expect(c.read(reportsPagerProvider(key)).value!.items, hasLength(30));
      while (c.read(reportsPagerProvider(key)).value!.hasMore) {
        await c.read(reportsPagerProvider(key).notifier).loadMore();
      }
      final ids = {for (final r in c.read(reportsPagerProvider(key)).value!.items) r.sessionId};
      expect(ids, containsAll(['same-a', 'same-b']), reason: 'no report may be lost at a page boundary');
      expect(ids, hasLength(36));
    });
  });

  // ------------------------------------------------------------ R5-11 zones
  // A phone in a real zone of the country that is not in the short list
  // (New Brunswick: America/Moncton, Atlantic; Idaho: America/Boise,
  // Mountain) used to be stored as it is. Now the first zone of the list is
  // preselected (Newfoundland, New York), off by 30 minutes or 2 hours,
  // with only a line asking the parent to check (QA-R5-08).
  test('R5-11 a valid phone zone outside the list preselects a zone with the same time', () {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final ctrl = c.read(onboardingProvider.notifier);
    ctrl.setCountry(Country.ca);
    ctrl.setPhoneZone('America/Moncton');
    expect(c.read(onboardingProvider).timezone, 'America/Halifax', reason: 'Moncton keeps Atlantic time, not Newfoundland');
    ctrl.setCountry(Country.us);
    ctrl.setPhoneZone('America/Boise');
    expect(c.read(onboardingProvider).timezone, 'America/Denver', reason: 'Boise keeps Mountain time, not Eastern');
  });

  // ------------------------------------------------------------ R5-4 words
  group('R5-4 Admin settings cards never show a database error', () {
    final dbError = PostgrestException(message: 'relation "public.app_settings" does not exist', code: '42P01');

    Future<void> pump(WidgetTester tester, Widget card, List overrides) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [...overrides],
        child: MaterialApp(theme: RattilTheme.light(), home: Scaffold(body: ListView(children: [card]))),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('Islamic companion card', (tester) async {
      await pump(tester, const CompanionSettingsCard(), [companionProvider.overrideWith((ref) async => throw dbError)]);
      expect(find.textContaining('Could not load the companion settings'), findsOneWidget);
      expect(find.textContaining('PostgrestException'), findsNothing);
      expect(find.textContaining('relation'), findsNothing);
    });

    testWidgets('Read side card', (tester) async {
      await pump(tester, const ReadSideSettingsCard(), [readSideSettingsProvider.overrideWith((ref) async => throw dbError)]);
      expect(find.textContaining('Could not load the Read side'), findsOneWidget);
      expect(find.textContaining('PostgrestException'), findsNothing);
      expect(find.textContaining('relation'), findsNothing);
    });
  });
}

ClassReport _report(String id, DateTime start, {String name = 'Aisha'}) => ClassReport(
      sessionId: id,
      startsAt: start,
      endsAt: start.add(const Duration(minutes: 30)),
      studentName: name,
      course: 'nazra',
      studentMark: 'present',
      sentAt: start.add(const Duration(hours: 1)),
    );

/// Pages exactly as SupabaseReportsRepository.page asks the server:
/// starts_at <= now, starts_at < before, newest first, limit (capped at 50).
class _ServerLikeReports implements ReportsRepository {
  _ServerLikeReports(this.all);
  final List<ClassReport> all;

  @override
  Future<List<ClassReport>> page({DateTime? before, int limit = reportsPageSize, String? studentId, bool sentOnly = false}) async {
    final now = clock.now().toUtc();
    final rows = all
        .where((r) => !r.startsAt.isAfter(now) && (before == null || r.startsAt.isBefore(before)))
        .toList()
      ..sort((a, b) => b.startsAt.compareTo(a.startsAt));
    return rows.take(limit.clamp(1, reportsPageMax)).toList();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
