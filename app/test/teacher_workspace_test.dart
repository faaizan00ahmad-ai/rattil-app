import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:rattil/core/clock.dart';
import 'package:rattil/app.dart';
import 'package:rattil/core/roles.dart';
import 'package:rattil/core/session.dart';
import 'package:rattil/data/class_flow_repository.dart';
import 'package:rattil/data/class_item.dart';
import 'package:rattil/data/class_link_repository.dart';
import 'package:rattil/data/classes_repository.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/data/teacher_repository.dart';
import 'package:rattil/features/qc/attendance_sheet.dart';
import 'package:rattil/shared/join_class.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import 'shell_helpers.dart';

class _Launcher extends Fake with MockPlatformInterfaceMixin implements UrlLauncherPlatform {
  final opened = <String>[];
  @override
  LinkDelegate? get linkDelegate => null;
  @override
  Future<bool> canLaunch(String url) async => true;
  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    opened.add(url);
    return true;
  }

  @override
  Future<bool> supportsMode(PreferredLaunchMode mode) async => true;
  @override
  Future<bool> supportsCloseForMode(PreferredLaunchMode mode) async => false;
}

void main() {
  late _Launcher launcher;
  setUp(() {
    launcher = _Launcher();
    UrlLauncherPlatform.instance = launcher;
  });

  // Aisha's class, on now, whatever the time of day.
  ClassItem aisha() {
    final now = clock.now().toUtc();
    return ClassItem(
      id: 'today-Aisha',
      studentId: 'demo-Aisha',
      studentName: 'Aisha',
      course: 'Noorani Qaida',
      startsAt: now.subtract(const Duration(minutes: 5)),
      endsAt: now.add(const Duration(minutes: 25)),
      status: 'scheduled',
    );
  }

  Future<void> start(WidgetTester tester, AppUser user, {Size size = const Size(1200, 2600), double ratio = 1}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = ratio;
    addTearDown(tester.view.reset);
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        initialUserProvider.overrideWithValue(user),
        todayClassesProvider.overrideWith((ref) async => [aisha()]),
        shiftClassesProvider.overrideWith((ref, shift) async => [aisha()]),
        previousShiftClassesProvider.overrideWith((ref, shift) async => const []),
      ],
      child: const RattilApp(),
    ));
    await tester.pumpAndSettle();
    await enterClasses(tester);
  }

  const teacher = AppUser(id: 'demo-teacher', name: 'Demo Teacher', role: AppRole.teacher, demo: true);
  const learner = AppUser(id: 'demo-learner', name: 'Aisha', role: AppRole.learner, demo: true);

  testWidgets('teacher accepts, waits for the QC, joins and writes remarks; the QC sees both sides', (tester) async {
    await start(tester, teacher);
    expect(find.text('1 class to accept'), findsOneWidget);
    // B-283: the QC has not started the class, so the card's one main
    // button is Accept, and Remind names the QC.
    expect(find.byKey(const ValueKey('main-accept')), findsOneWidget);
    // B-407: the Next card offers the same Accept, never Join.
    expect(find.byKey(const ValueKey('hero-accept')), findsOneWidget);
    expect(find.text('Join class'), findsNothing);
    expect(find.text('Remind Sana'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('main-accept')));
    await tester.pumpAndSettle();
    expect(DemoClassCheckInRepository.acceptedFor('today-Aisha'), isNotNull);

    // Before the QC starts the meeting: the Next card shows a disabled
    // "Waiting for Sana" (B-407). Joining from elsewhere (the Timetable
    // sheet) says please wait, and no join is recorded.
    expect(tester.widget<FilledButton>(find.byKey(const ValueKey('hero-waiting'))).onPressed, isNull);
    expect(find.descendant(of: find.byKey(const ValueKey('next-hero')), matching: find.textContaining('Join')), findsNothing);
    unawaited(joinClass(tester.element(find.byKey(const ValueKey('next-hero'))), aisha()));
    await tester.pumpAndSettle();
    expect(find.text('Please wait'), findsOneWidget);
    expect(find.text('Sana hasn\'t started Aisha\'s class yet. We\'ll open it as soon as Sana does.'), findsOneWidget);
    // B-131: remind the QC from the dialog (once per 5 minutes).
    final remindInDialog = find.descendant(of: find.byType(Dialog), matching: find.text('Remind Sana'));
    await tester.tap(remindInDialog);
    await tester.pumpAndSettle();
    expect(find.text('Reminder sent to Sana.'), findsOneWidget);
    expect(DemoClassFlowRepository.sentAt('teacher_waiting', 'today-Aisha'), isNotNull);
    await tester.tap(remindInDialog);
    await tester.pumpAndSettle();
    expect(find.text('You reminded Sana less than 5 minutes ago.'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(DemoClassCheckInRepository.joinedFor('today-Aisha', 'teacher'), isNull);
    // B-283: the pill and the disabled main button both name the QC.
    expect(find.text('Waiting for Sana'), findsNWidgets(3)); // pill, card and Next card
    expect(tester.widget<FilledButton>(find.byKey(const ValueKey('main-waiting'))).onPressed, isNull);

    // The QC starts it; the Teacher joins and the join is recorded.
    await DemoClassLinkRepository('qc').setLink('today-Aisha', 'https://meet.google.com/abc-defg-hij');
    await tester.drag(find.byType(ListView).first, const Offset(0, 300));
    await tester.pumpAndSettle();
    // The screen reloads class links every 15 seconds (B-157).
    await tester.pump(const Duration(seconds: 31));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('hero-join')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('main-join')));
    await tester.pumpAndSettle();
    expect(launcher.opened.last, 'https://meet.google.com/abc-defg-hij');
    expect(DemoClassCheckInRepository.joinedFor('today-Aisha', 'teacher'), isNotNull);
    expect(find.textContaining('You joined'), findsOneWidget);
    expect(find.text('In class'), findsOneWidget);

    await tester.tap(find.text('Remarks'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Lesson or surah'), 'Qaida lesson 8');
    await tester.enterText(find.widgetWithText(TextField, 'Your remarks on today\'s class'), 'Aisha read well.');
    // Save is pinned at the bottom (B-136): clear the last message first.
    ScaffoldMessenger.of(tester.element(find.text('Save remarks'))).removeCurrentSnackBar();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save remarks'));
    await tester.pumpAndSettle();
    expect(find.text('Edit remarks'), findsOneWidget);

    // The QC's attendance sheet shows the Teacher's accept and join, and
    // suggests Present for them.
    await signOut(tester);
    await tester.pumpAndSettle();
    await tapWelcome(tester, 'Staff');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue as QC'));
    await tester.pumpAndSettle();
    AttendanceSheet.open(tester.element(find.byType(NavigationBar)), 'today-Aisha', 'Aisha');
    await tester.pumpAndSettle();
    final sheet = find.byType(AttendanceSheet);
    expect(find.descendant(of: sheet, matching: find.textContaining('Accepted ')), findsOneWidget);
    // R5-1: until the QC chooses, the Teacher's line is the suggestion.
    expect(find.descendant(of: sheet, matching: find.textContaining(RegExp(r'^Suggested: (Present|Late) \(joined'))),
        findsOneWidget);
    // B-132: QC Today's card shows the same, behind the sheet.
    expect(find.textContaining('Teacher: accepted · joined'), findsWidgets);
    expect(find.text('Has not tapped Join class in the app'), findsOneWidget);
    // (The demo report keeps the sample class time, so the suggestion may be Late.)
    bool chosen(String mark) => tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, mark).last).selected;
    expect(chosen('Present') || chosen('Late'), isTrue);
  });

  testWidgets('learner chats with their Teacher and QC', (tester) async {
    await start(tester, learner);
    await tester.tap(find.text('Messages'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Your parent can see these messages too'), findsOneWidget);
    expect(find.text('Yusuf'), findsNothing);
    await tester.tap(find.text('Aisha'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'I finished my homework');
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();
    expect(find.text('I finished my homework'), findsOneWidget);
  });

  testWidgets('teacher screens fit a phone', (tester) async {
    await start(tester, teacher, size: const Size(1080, 2340), ratio: 2.75);
    for (final t in ['Timetable', 'Students', 'Messages', 'Today']) {
      await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text(t)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: t);
    }
    await tester.ensureVisible(find.byKey(const ValueKey('accept-all')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('accept-all')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'after accept');
  });
}
