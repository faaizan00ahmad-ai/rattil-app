// R5-9 (B-033): Parent › Account › Delete account says what is erased and
// what the academy keeps, before the red confirm, and fits small phones.
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/core/theme.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';

import 'shell_helpers.dart';

const _subtitle = "Cancels billing and erases your family's names and messages";
const _message = "Your subscription is cancelled. Your name, your learners' names and details, and your messages "
    'are erased. We keep payments, notices, consents, attendance and any safeguarding record without your '
    'names, because the law and staff pay need them. This cannot be undone.';

void main() {
  for (final (size, scale) in [(const Size(360, 780), 1.0), (const Size(320, 640), 1.3)]) {
    testWidgets('Delete account copy at ${size.width.toInt()} x ${size.height.toInt()}, text ${scale}x',
        (tester) async {
      // Sign in on a 360 x 780 phone, then look at the screen at the size and
      // text scale under test.
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await tester.pumpWidget(ProviderScope(
        overrides: [appDatabaseProvider.overrideWithValue(db)],
        child: const RattilApp(),
      ));
      await tapWelcome(tester, 'I am a Parent');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue as Parent'));
      await tester.pumpAndSettle();
      await enterClasses(tester);
      tester.view.physicalSize = size;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      await tester.pumpAndSettle();
      await tester.tap(find.text('Account'));
      await tester.pumpAndSettle();

      // The row says names and messages are erased.
      await tester.scrollUntilVisible(find.text(_subtitle), 200, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      expect(find.text(_subtitle), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Delete account'));
      await tester.pumpAndSettle();
      expect(find.text('Delete account?'), findsOneWidget);
      expect(find.text(_message), findsOneWidget);
      expect(find.text('Type DELETE in capital letters.'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // The red confirm stays off until DELETE is typed in capitals.
      FilledButton confirm() => tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Delete account'));
      expect(confirm().onPressed, isNull);
      expect(confirm().style?.backgroundColor?.resolve({}), RattilColors.bad);
      await tester.enterText(find.byType(TextField), 'delete');
      await tester.pump();
      expect(confirm().onPressed, isNull);
      await tester.enterText(find.byType(TextField), 'DELETE');
      await tester.pump();
      expect(confirm().onPressed, isNotNull);
      expect(tester.takeException(), isNull);

      // Cancel leaves the account alone.
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text(_message), findsNothing);
      expect(find.text(_subtitle), findsOneWidget);
    });
  }
}
