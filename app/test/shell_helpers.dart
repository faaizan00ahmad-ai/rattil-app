import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// B-105: Sign out, Donate, My pay and Learner view live in the profile menu.

/// Opens the profile menu and taps [label].
Future<void> tapProfileItem(WidgetTester tester, String label) async {
  await tester.tap(find.byTooltip('Profile'));
  await tester.pumpAndSettle();
  await tester.tap(find.descendant(of: find.byType(PopupMenuItem<void Function()>), matching: find.text(label)).last);
  await tester.pumpAndSettle();
}

/// Signs out through the profile menu and its "Sign out of Rattil?" check.
Future<void> signOut(WidgetTester tester) async {
  await tapProfileItem(tester, 'Sign out');
  expect(find.text('Sign out of Rattil?'), findsOneWidget);
  await tester.tap(find.widgetWithText(FilledButton, 'Sign out'));
  await tester.pumpAndSettle();
}

/// Whether the profile menu offers [label] (the menu is closed again).
Future<bool> profileMenuHas(WidgetTester tester, String label) async {
  await tester.tap(find.byTooltip('Profile'));
  await tester.pumpAndSettle();
  final has = find.descendant(of: find.byType(PopupMenuItem<void Function()>), matching: find.text(label)).evaluate().isNotEmpty;
  await tester.tapAt(const Offset(5, 400));
  await tester.pumpAndSettle();
  return has;
}
