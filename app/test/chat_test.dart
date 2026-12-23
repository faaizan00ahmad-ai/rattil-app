import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/data/chat_repository.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'shell_helpers.dart';

void main() {
  test('contact details are removed like the server does', () {
    expect(scrubContactDetails('Call +44 7700 900123 or mum@example.com'),
        'Call [contact details removed] or [contact details removed]');
    expect(scrubContactDetails('Page 15, ayah 3 to 10'), 'Page 15, ayah 3 to 10');
  });

  testWidgets('parent opens a chat, reads and replies', (tester) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(ProviderScope(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
      child: const RattilApp(),
    ));
    await tester.tap(find.text('I am a Parent'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue as Parent'));
    await tester.pumpAndSettle();
    await enterClasses(tester);
    await tester.tap(find.text('Messages'));
    await tester.pumpAndSettle();

    expect(find.descendant(of: find.byType(ListView), matching: find.byType(Badge)), findsOneWidget);
    await tester.tap(find.text('Aisha'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Aisha did very well today'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'JazakAllah khair! My number is 07700 900123');
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();
    expect(find.text('JazakAllah khair! My number is [contact details removed]'), findsOneWidget);
  });
}
