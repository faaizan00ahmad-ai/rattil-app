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
  // Lower tiles (past the Next class card) are built once scrolled to.
  final list = find.byType(Scrollable);
  if (tile.evaluate().isEmpty && list.evaluate().isNotEmpty && find.byKey(const ValueKey('home-tile-classes')).evaluate().isNotEmpty) {
    try {
      await tester.scrollUntilVisible(tile, 200, scrollable: list.first, maxScrolls: 15);
    } on StateError {
      // Not on this Home.
    }
  }
  if (tile.evaluate().isEmpty) return;
  // To the middle of Home, clear of the floating pill bar.
  await tester.ensureVisible(tile);
  await tester.pumpAndSettle();
  await Scrollable.ensureVisible(tester.element(tile), alignment: 0.5);
  await tester.pumpAndSettle();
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

/// Taps an entry on the welcome screen. Staff and Admin sit behind the small
/// staff icon at the top right ("Staff and Admin sign in").
Future<void> tapWelcome(WidgetTester tester, String entry) async {
  if (entry == 'Staff' || entry == 'Admin') {
    await tester.tap(find.byKey(const ValueKey('staff-sign-in')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('staff-entry-${entry.toLowerCase()}')));
  } else {
    await tester.tap(find.text(entry));
  }
  await tester.pumpAndSettle();
}

/// Opens the free side (Quran, Dhikr, Hadith, Qibla, Scholars) from the
/// welcome screen.
Future<void> openFreeSide(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('free-side')));
  await tester.pumpAndSettle();
}

/// The free reading account's sign-in: the free side's "Sign in".
Future<void> openReaderSignIn(WidgetTester tester) async {
  await openFreeSide(tester);
  final signIn = find.byKey(const ValueKey('guest-sign-in'));
  // With the guest side off, the entry opens the sign-in straight away.
  if (signIn.evaluate().isNotEmpty) {
    await tester.tap(signIn);
    await tester.pumpAndSettle();
  }
}

/// The whole companion (every section) from the free side's "More" tile.
Future<void> openGuestCompanion(WidgetTester tester) async {
  await openFreeSide(tester);
  final more = find.byKey(const ValueKey('home-tile-more'));
  await tester.ensureVisible(more);
  await tester.pumpAndSettle();
  await tester.tap(more);
  await tester.pumpAndSettle();
}
