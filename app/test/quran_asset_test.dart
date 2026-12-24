import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rattil/data/quran_downloads.dart';
import 'package:rattil/features/reader/quran_data.dart';

/// SHA-256 of an ayah with Tanzil's optional marks (pause, sajdah, rub-el-hizb,
/// tatweel) removed, so it can be compared with the plain Tanzil download.
String _plainHash(String text) {
  final plain = text
      .replaceAll(RegExp('[\u06D6-\u06DC\u06DE\u06E9\u0640]'), '')
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .join(' ');
  return sha256.convert(utf8.encode(plain)).toString();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the bundled Quran file is the one recorded in SOURCE.md', () async {
    final bytes = (await rootBundle.load(quranAsset)).buffer.asUint8List();
    final source = File('assets/quran/SOURCE.md').readAsStringSync();
    final hash = sha256.convert(bytes).toString();
    expect(source, contains('SHA-256 | `$hash`'));
    expect(hash, '7efa51993bd5e4c21555043aadb5916ede876564a2d1bec3008b8b97e66b8d06');
  });

  test('114 surahs, 6236 ayahs, 30 juz, and the Tanzil notice', () async {
    final q = await QuranText.load(rootBundle);
    expect(q.surahs, hasLength(114));
    expect(q.ayahs, hasLength(6236));
    expect(q.surahs.fold<int>(0, (n, s) => n + s.ayahCount), 6236);
    expect(q.juzs, hasLength(30));
    expect(q.juzs.first.surah, 1);
    expect(q.juzs.last.surah, 78);
    expect(q.surah(1).name, 'Al-Faatiha');
    expect(q.surah(1).meaning, 'The Opening');
    expect(q.surah(1).makki, isTrue);
    expect(q.surah(2).ayahCount, 286);
    expect(q.surah(2).makki, isFalse);
    expect(q.surah(112).ayahCount, 4);
    expect(q.ayah(2, 255).surah, 2);
    expect(q.ayah(2, 255).number, 255);
    expect(q.textNotice, contains('Tanzil Quran Text (Uthmani, Version 1.1)'));
    expect(q.textNotice, contains('CHANGING IT IS NOT ALLOWED'));
  });

  test('known ayahs match the plain Tanzil 1.1 download (1:1, 2:255, 112:1-4)', () async {
    final q = await QuranText.load(rootBundle);
    // Hashes of the same ayahs in tanzil-uthmani-1.1.txt (see SOURCE.md).
    const expected = {
      (1, 1): 'ac1e6f8f64c2e83d0b5087625a5e1eb0067b99d4a8962d3ad30528709dcf3dd6',
      (2, 255): '62f5a575aec8d7717b175f4676fe61d14122e9e487ee94acbc713a23554cbe84',
      (112, 1): '65ab18f07109d84090950d7bce5ebd842a5be184d829de92e661796c6c111cd7',
      (112, 2): 'a30b680c0f56ff9a29c1384eac94f728f9cfd0e8f1d3798a2e4916d91e57f57e',
      (112, 3): 'fe38e7c9006a6b6032988cba2fbf80978274b83513edc6338bd33cdf8cda5e30',
      (112, 4): '501757e7e551d18bc11deafa6e6fc4e5290fc31931b59ac5d12d89716efe273d',
    };
    for (final e in expected.entries) {
      expect(_plainHash(q.ayah(e.key.$1, e.key.$2).text), e.value, reason: '${e.key.$1}:${e.key.$2}');
    }
  });

  test('search by number, name or meaning', () async {
    final q = await QuranText.load(rootBundle);
    expect(q.search('112').map((s) => s.number), [112]);
    expect(q.search('kahf').single.number, 18);
    expect(q.search('The Cave').single.number, 18);
    expect(q.search('yaseen').single.number, 36);
    expect(q.search(''), hasLength(114));
  });

  test('no translation is bundled: each is a download recorded in the manifest', () async {
    var bundled = true;
    try {
      await rootBundle.load('assets/quran/translation_en.json');
    } catch (_) {
      bundled = false;
    }
    expect(bundled, isFalse);
    final m = await QuranManifest.load(rootBundle);
    expect(m.translations.map((t) => t.language).toSet(), {'en', 'ur', 'hi'});
    for (final t in m.translations) {
      expect(m.files[t.file], isNotNull, reason: t.id);
    }
  });
}
