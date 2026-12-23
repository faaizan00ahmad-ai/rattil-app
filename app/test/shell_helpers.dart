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

/// A Parent, Learner or Reader opens on Home: tap a tile to enter a space.
/// Does nothing when the app opened straight on the classes (companion off).
Future<void> enterSpace(WidgetTester tester, String space) async {
  final tile = find.byKey(ValueKey('home-tile-$space'));
  if (tile.evaluate().isEmpty) return;
  await tester.ensureVisible(tile);
  await tester.tap(tile);
  await tester.pumpAndSettle();
}

/// From Home into the Classes space (the role's own tabs).
Future<void> enterClasses(WidgetTester tester) => enterSpace(tester, 'classes');

/// Back to Home with the "‹ Home" pill.
Future<void> goHome(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('space-home')));
  await tester.pumpAndSettle();
}

/// Home greets the person by first name ("Assalamu alaikum" over "Aisha");
/// goes Home to check and comes back into Classes.
Future<void> expectHomeGreets(WidgetTester tester, String firstName) async {
  await goHome(tester);
  expect(find.text('Assalamu alaikum'), findsOneWidget);
  expect(tester.widget<Text>(find.byKey(const ValueKey('home-name'))).data, firstName);
  await enterClasses(tester);
}
