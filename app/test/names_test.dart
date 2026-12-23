import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/core/theme.dart';
import 'package:rattil/data/companion/content_formats.dart';
import 'package:rattil/features/companion/names_hadith_screens.dart';

void main() {
  NamesData data() => NamesData.fromList(jsonDecode(File(namesAsset).readAsStringSync()))!;

  test('the 99 Names file is the one recorded in SOURCE.md', () {
    const sum = 'b84979653b714051a853de94cc8dc09038ce44c5f7651311b55a575c0655fb38';
    expect(sha256.convert(File(namesAsset).readAsBytesSync()).toString(), sum);
    expect(File('assets/companion/SOURCE.md').readAsStringSync(), contains(sum));
  });

  test('exactly 99 names, numbered 1 to 99, each with Arabic, a transliteration and a meaning', () {
    final d = data();
    expect(d.names, hasLength(99));
    expect([for (final n in d.names) n.number], List.generate(99, (i) => i + 1));
    for (final n in d.names) {
      expect(n.arabic.trim(), isNotEmpty, reason: '${n.number}');
      expect(RegExp('[\u0600-\u06FF]').hasMatch(n.arabic), isTrue, reason: '${n.number}');
      expect(n.transliteration.trim(), isNotEmpty, reason: '${n.number}');
      expect(n.meaning.trim(), isNotEmpty, reason: '${n.number}');
    }
    expect(d.names.first.transliteration, 'Ar Rahmaan');
    expect(d.names.last.meaning, 'The Patient One');
  });

  test('search by transliteration or meaning', () {
    final d = data();
    expect(d.search('rahmaan').map((n) => n.number), contains(1));
    expect(d.search('Ar-Rahmaan').map((n) => n.number), contains(1));
    expect(d.search('merciful').map((n) => n.number), contains(2));
    expect(d.search('nothing like this'), isEmpty);
    expect(d.search(''), hasLength(99));
  });

  testWidgets('the list: name of the day, cards with the meaning, search and a detail view', (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [namesDataProvider.overrideWith((ref) async => data())],
      child: MaterialApp(theme: RattilTheme.light(), home: const NamesScreen()),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('name-of-the-day')), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('names-search')), 'beneficent');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('name-of-the-day')), findsNothing);
    expect(find.byKey(const ValueKey('name-1')), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const ValueKey('name-meaning-1'))).data, 'The Beneficent');
    await tester.tap(find.byKey(const ValueKey('name-1')));
    await tester.pumpAndSettle();
    expect(find.text('1 of 99'), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const ValueKey('name-detail-meaning'))).data, 'The Beneficent');
    expect(find.byKey(const ValueKey('name-detail-reference')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
