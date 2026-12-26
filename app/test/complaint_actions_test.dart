// R5-5 (B-306, design #101, #253, #261, #384): the complaint page has one
// black button for the next step and the other actions as text buttons in
// one left-aligned row; families see plain words. Nothing here depends on
// the time of day: the demo complaints are made relative to now.
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/core/roles.dart';
import 'package:rattil/data/complaints_repository.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/shared/complaints_screen.dart';

import 'shell_helpers.dart';

void main() {
  Future<void> signIn(WidgetTester tester, String entry, String role,
      {Size size = const Size(1200, 3000), double scale = 1.0}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(ProviderScope(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
      child: const RattilApp(),
    ));
    await tapWelcome(tester, entry);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue as $role'));
    await tester.pumpAndSettle();
    await enterClasses(tester);
  }

  Finder nav(String t) => find.descendant(of: find.byType(NavigationBar), matching: find.text(t));

  /// The QC's complaints inbox, opened on Aisha's new lateness complaint.
  Future<void> openAsQc(WidgetTester tester, {Size size = const Size(1200, 3000), double scale = 1.0}) async {
    await signIn(tester, 'Staff', 'QC', size: size, scale: scale);
    await tester.tap(nav('Inbox'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('inbox-complaints')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Aisha · Class time or lateness'));
    await tester.pumpAndSettle();
  }

  Finder main() => find.byKey(const Key('complaint-main-action'));
  Finder more() => find.byKey(const Key('complaint-more-actions'));
  String mainLabel(WidgetTester tester) =>
      (tester.widget<Text>(find.descendant(of: main(), matching: find.byType(Text)))).data!;
  List<String> moreLabels(WidgetTester tester) => [
        for (final b in tester.widgetList<TextButton>(find.descendant(of: more(), matching: find.byType(TextButton))))
          ((b.child as Text).data!),
      ];

  test('words: the family status, the Coordinator\'s Escalate and the Admin\'s tabs', () {
    expect(complaintStatusText('escalated', forFamily: true), 'With a senior team member');
    expect(complaintStatusText('escalated'), 'Escalated');
    expect(complaintStatusText('open', forFamily: true), 'New');
    expect(complaintActionText('auto_escalated', forFamily: true), 'With a senior team member');
    final c = Complaint(id: 'x', status: 'escalated', category: 'other', priority: 'normal', level: 2, createdAt: DateTime(2026, 12, 23));
    expect(complaintEscalateLabel(AppRole.coordinator, c), 'Escalate to Admin');
    expect(complaintEscalateLabel(AppRole.qc, c.copyWith(level: 1)), 'Escalate');
    expect(complaintBoxLabels(AppRole.admin, 2).$1, 'Escalated (2)');
  });

  testWidgets('QC: one filled button, Acknowledge, then Reply', (tester) async {
    await openAsQc(tester);
    expect(find.byType(FilledButton), findsOneWidget);
    expect(find.byType(OutlinedButton), findsNothing);
    expect(mainLabel(tester), 'Acknowledge');
    // The main button spans the width of the bar.
    expect(tester.getSize(main()).width, greaterThan(1000));
    await tester.tap(main());
    await tester.pumpAndSettle();
    expect(find.text('Acknowledged'), findsOneWidget);
    expect(find.byType(FilledButton), findsOneWidget);
    expect(mainLabel(tester), 'Reply');
    expect(moreLabels(tester), ['Note', 'Escalate', 'Resolve']);
  });

  testWidgets('the other actions are text buttons in one left-aligned row', (tester) async {
    await openAsQc(tester);
    expect(moreLabels(tester), ['Reply', 'Note', 'Escalate', 'Resolve']);
    final wrap = tester.widget<Wrap>(more());
    expect(wrap.alignment, WrapAlignment.start);
    // One row, starting at the left edge of the main button.
    final buttons = find.descendant(of: more(), matching: find.byType(TextButton));
    final tops = {for (final e in buttons.evaluate()) tester.getTopLeft(find.byWidget(e.widget)).dy};
    expect(tops, hasLength(1));
    expect(tester.getTopLeft(buttons.first).dx, closeTo(tester.getTopLeft(main()).dx, 1));
    // Each keeps its dialog: Escalate asks why.
    await tester.tap(find.widgetWithText(TextButton, 'Escalate'));
    await tester.pumpAndSettle();
    expect(find.text('Escalate to the Coordinator'), findsOneWidget);
    expect(find.text('Why does it need escalating?'), findsOneWidget);
  });

  testWidgets('Coordinator sees Escalate to Admin', (tester) async {
    await signIn(tester, 'Staff', 'Coordinator');
    await tester.tap(nav('Complaints'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Yusuf · Connection or app'));
    await tester.pumpAndSettle();
    expect(find.byType(FilledButton), findsOneWidget);
    expect(mainLabel(tester), 'Reply'); // acknowledged already
    expect(moreLabels(tester), ['Note', 'Escalate to Admin', 'Resolve']);
  });

  testWidgets('parent sees With a senior team member and no Due pill', (tester) async {
    await signIn(tester, 'I am a Parent', 'Parent');
    await tester.tap(find.text('Account'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.textContaining('sound kept cutting out'), 200);
    expect(find.text('With a senior team member'), findsWidgets);
    expect(find.text('Escalated'), findsNothing);
    expect(find.textContaining(RegExp(r'^(Due in|Overdue) ')), findsNothing);
    expect(find.textContaining(RegExp(r'^With (QC|Coordinator|Admin)$')), findsNothing);
    await tester.tap(find.textContaining('sound kept cutting out'));
    await tester.pumpAndSettle();
    expect(find.text('With a senior team member'), findsWidgets);
    expect(find.text('Escalated'), findsNothing);
    expect(find.textContaining(RegExp(r'^(Due in|Overdue) ')), findsNothing);
    expect(find.textContaining(RegExp(r'^With (QC|Coordinator|Admin)')), findsNothing);
    expect(find.byKey(const Key('complaint-main-action')), findsNothing);
  });

  testWidgets('Admin\'s first tab is Escalated', (tester) async {
    await signIn(tester, 'Admin', 'Admin');
    await tester.tap(find.byKey(const ValueKey('dash-complaints')));
    await tester.pumpAndSettle();
    expect(find.textContaining(RegExp(r'^Escalated \(\d+\)$')), findsOneWidget);
    expect(find.textContaining('Escalated to me'), findsNothing);
    final segments = tester.widget<SegmentedButton<Object>>(find.byWidgetPredicate((w) => w is SegmentedButton)).segments;
    expect([for (final s in segments) (s.label as Text).data], [startsWith('Escalated ('), 'All open', 'Closed']);
  });

  testWidgets('fits 320 x 640 at 1.3x', (tester) async {
    await openAsQc(tester, size: const Size(320, 640), scale: 1.3);
    expect(tester.takeException(), isNull);
    expect(mainLabel(tester), 'Acknowledge');
    // The bar's text buttons stay on screen.
    for (final label in ['Reply', 'Note', 'Escalate', 'Resolve']) {
      expect(tester.getBottomLeft(find.widgetWithText(TextButton, label)).dy, lessThanOrEqualTo(640));
      expect(tester.getTopRight(find.widgetWithText(TextButton, label)).dx, lessThanOrEqualTo(320));
    }
    await tester.tap(main());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
