import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rattil/features/reader/adhkar_data.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the bundled Adhkar dataset is the one recorded in SOURCE.md', () async {
    final bytes = (await rootBundle.load('${adhkarFolder}morning_evening_en.json')).buffer.asUint8List();
    final hash = sha256.convert(bytes).toString();
    expect(File('assets/adhkar/SOURCE.md').readAsStringSync(), contains('SHA-256 | `$hash`'));
  });

  test('morning and evening have adhkar with counts and sources; the rest are pending review', () async {
    final a = await Adhkar.load(rootBundle);
    expect(a.categories.map((c) => c.id),
        ['morning', 'evening', 'after_prayer', 'before_sleep', 'waking', 'home', 'travel']);
    final morning = a.byId('morning'), evening = a.byId('evening');
    expect(morning.items.length, greaterThan(10));
    expect(evening.items.length, greaterThan(10));
    expect(morning.items.every((d) => d.type != 2), isTrue);
    expect(evening.items.every((d) => d.type != 1), isTrue);
    for (final d in [...morning.items, ...evening.items]) {
      expect(d.arabic, isNotEmpty);
      expect(d.translation, isNotEmpty);
      expect(d.transliteration, isNotEmpty);
      expect(d.source, isNotEmpty);
      expect(d.count, greaterThanOrEqualTo(1));
    }
    expect(a.categories.where((c) => c.pending).map((c) => c.id), ['after_prayer', 'before_sleep', 'waking', 'home', 'travel']);
  });
}
