import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/core/theme.dart';

/// B-276: Style A has no yellow, amber, orange or gold. "Needs you" is ink.
void main() {
  Future<void> pumpPill(WidgetTester tester, StatusPill pill) async {
    await tester.pumpWidget(MaterialApp(
        theme: RattilTheme.light(),
        home: Scaffold(body: Center(child: pill))));
  }

  test('warn is charcoal, not orange', () {
    expect(RattilColors.warn, RattilColors.ink2);
    expect(StatusPill.colorOf(PillTone.warn), RattilColors.ink);
  });

  testWidgets('the warn pill is ink with a dot', (tester) async {
    await pumpPill(tester, const StatusPill('To accept', tone: PillTone.warn));
    final text = tester.widget<Text>(find.text('To accept'));
    expect(text.style!.color, RattilColors.ink);
    expect(text.style!.fontWeight, FontWeight.w700);
    expect(text.style!.fontSize, 12);
    final dot = tester.widget<Icon>(find.byIcon(Icons.circle));
    expect(dot.size, 7);
    expect(dot.color, RattilColors.ink);
    final box = tester.widget<Container>(
        find.ancestor(of: find.text('To accept'), matching: find.byType(Container)).first);
    final deco = box.decoration! as BoxDecoration;
    expect(deco.color, const Color(0x14000000));
    final border = deco.border! as Border;
    expect(border.top.color, const Color(0x8C000000));
    expect(border.top.width, 1.2);

    // A pill with its own icon shows that icon in ink instead of the dot.
    await pumpPill(tester, const StatusPill('Not submitted', tone: PillTone.warn, icon: Icons.warning_amber_rounded));
    expect(find.byIcon(Icons.circle), findsNothing);
    final icon = tester.widget<Icon>(find.byIcon(Icons.warning_amber_rounded));
    expect(icon.color, RattilColors.ink);
    expect(icon.size, 13);
  });

  testWidgets('neutral, bad and good pills have no dot', (tester) async {
    for (final t in [PillTone.neutral, PillTone.bad, PillTone.good]) {
      await pumpPill(tester, StatusPill('Pill', tone: t));
      expect(find.byIcon(Icons.circle), findsNothing, reason: '$t');
      expect(tester.widget<Text>(find.text('Pill')).style!.fontWeight, FontWeight.w600, reason: '$t');
    }
  });

  test('no pill tone except bad and good has an orange hue', () {
    for (final t in PillTone.values.where((t) => t != PillTone.bad && t != PillTone.good)) {
      final c = StatusPill.colorOf(t);
      expect(c.r - c.b, lessThan(0.15), reason: '$t');
    }
    expect(RattilColors.warn.r - RattilColors.warn.b, lessThan(0.15));
  });

  test('the warn pill text keeps 4.5:1 on white', () {
    expect(_contrast(StatusPill.colorOf(PillTone.warn), Colors.white), greaterThanOrEqualTo(4.5));
    expect(_contrast(RattilColors.warn, Colors.white), greaterThanOrEqualTo(4.5));
  });
}

double _lum(Color c) {
  double ch(double v) => v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * ch(c.r) + 0.7152 * ch(c.g) + 0.0722 * ch(c.b);
}

double _contrast(Color a, Color b) {
  final la = _lum(a), lb = _lum(b);
  return (la > lb ? la + 0.05 : lb + 0.05) / (la > lb ? lb + 0.05 : la + 0.05);
}
