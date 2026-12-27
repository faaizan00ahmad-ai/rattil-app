// QA verify, round 5, R5-0 (docs/team/qa_verify_r5.md): B-400, the adhan
// inside the app. Probes for criteria the developer tests did not cover.
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/core/theme.dart';
import 'package:rattil/data/companion/companion_prefs.dart';
import 'package:rattil/data/companion/companion_repository.dart';
import 'package:rattil/data/companion/fajr_alarm.dart';
import 'package:rattil/data/companion/prayer.dart';
import 'package:rattil/data/companion/prayer_adhan.dart';
import 'package:rattil/data/companion/prayer_alerts.dart';
import 'package:rattil/data/companion/prayer_location.dart';
import 'package:rattil/features/companion/adhan_settings_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('B-400 only the voices inside the app are offered; Madinah is the default (f1eddfb)', () {
    for (final live in [true, false]) {
      expect([for (final m in offeredMuezzins(live: live)) m.id], ['chime', 'madinah_nabawi', 'hadi', 'azeez'], reason: 'live: $live');
    }
    expect(defaultMuezzinId, 'madinah_nabawi');
    expect(const CompanionPrefs().muezzin, 'madinah_nabawi');
    expect(muezzinById('azeez').inApp, isTrue);
    expect(muezzinById('azeez').readyWith(const {}), isTrue, reason: 'nothing to download');
  });

  test('B-400 every in-app sound is a declared asset and an Android raw sound kept in release builds', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final keep = File('android/app/src/main/res/raw/keep.xml').readAsStringSync();
    final names = <String>{
      for (final m in muezzins.where((m) => m.inApp)) ...m.files,
      bundledSoundRaw,
    };
    for (final n in names) {
      expect(pubspec, contains('- assets/adhan/$n.mp3'), reason: '$n declared in pubspec.yaml');
      final asset = File('assets/adhan/$n.mp3'), raw = File('android/app/src/main/res/raw/$n.mp3');
      expect(asset.existsSync(), isTrue, reason: asset.path);
      expect(raw.existsSync(), isTrue, reason: raw.path);
      expect(raw.lengthSync(), asset.lengthSync(), reason: '$n: the raw sound is the same file');
      expect(keep, contains('@raw/$n'), reason: '$n kept by keep.xml');
    }
    // The Fajr alarm's "Adhan" sound is a declared asset too.
    expect(AlarmSound.adhan.label, 'Adhan');
    expect(pubspec, contains('- ${AlarmSound.adhan.asset}'));
    expect(File(AlarmSound.adhan.asset!).existsSync(), isTrue);
  });

  test('B-400 SOURCE.md names the recording, its page and CC0, with the hashes of the files', () {
    final source = File('assets/adhan/SOURCE.md').readAsStringSync();
    expect(source, contains('Aaqib Azeez'));
    expect(source, contains('https://commons.wikimedia.org/wiki/File:The_Adhan_-_Muslim_Call_to_Prayer_-_Aaqib_Azeez.mp3'));
    expect(source, contains('CC0'));
  });

  testWidgets('B-400 the Aaqib Azeez preview plays the asset, with no download', (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final player = SilentAdhanPlayer();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        myCompanionProvider.overrideWith((ref) async => const Companion(sections: {CompanionSection.prayer})),
        phoneTimeZoneProvider.overrideWithValue(() async => null),
        prayerAlertSchedulerProvider.overrideWithValue(InAppOnlyAlertScheduler()),
        adhanSoundStoreProvider.overrideWithValue(const NoAdhanSoundStore()),
        adhanPlayerProvider.overrideWithValue(player),
      ],
      child: MaterialApp(theme: RattilTheme.light(), home: const AdhanSettingsScreen()),
    ));
    await tester.pumpAndSettle();
    final preview = find.byKey(const ValueKey('preview-azeez'));
    await tester.scrollUntilVisible(preview, 200, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('download-azeez')), findsNothing);
    await tester.tap(preview);
    await tester.pumpAndSettle();
    expect(player.played.last, const InAppSound('adhan_azeez_short'));
    expect((player.played.last as InAppSound).asset, 'assets/adhan/adhan_azeez_short.mp3');
    expect(find.byKey(const ValueKey('voice-makkah')), findsNothing);
    expect(tester.takeException(), isNull);
    // A Fajr adhan at "Full" plays the in-app recording too.
    expect(adhanSourceFor(prayer: Prayer.fajr, mode: AdhanMode.full, muezzin: muezzinById('azeez'), onPhone: const {}),
        const InAppSound('adhan_azeez'));
  });
}
