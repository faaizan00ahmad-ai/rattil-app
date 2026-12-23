import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/app.dart';
import 'package:rattil/core/demo_people.dart';
import 'package:rattil/core/domain.dart';
import 'package:rattil/core/roles.dart';
import 'package:rattil/core/session.dart';
import 'package:rattil/data/account_repository.dart';
import 'package:rattil/data/admin_repository.dart';
import 'package:rattil/data/catalog.dart';
import 'package:rattil/data/class_link_repository.dart';
import 'package:rattil/data/consents_repository.dart';
import 'package:rattil/data/local/app_database.dart';
import 'package:rattil/data/local/database_provider.dart';
import 'package:rattil/data/sample_data.dart';
import 'package:rattil/features/parent/onboarding/learner_draft.dart';
import 'package:rattil/features/parent/onboarding/learner_form_screen.dart';
import 'package:rattil/features/qc/start_class_sheet.dart';
import 'shell_helpers.dart';

/// Round 1 items B-008 to B-012 in the app: recordings off and not charged,
/// a Meet room for one family, consents, the required team choice for girls
/// 10+ and women, and payroll's evidence flags. 360 x 780; nothing depends
/// on the time of day (today's demo classes are built around the app clock).
void main() {
  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<void> startAs(WidgetTester tester, String personId) async {
    phone(tester);
    final p = demoPersonById(personId)!;
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        initialUserProvider.overrideWithValue(AppUser(id: p.id, name: p.name, role: p.role, demo: true)),
      ],
      child: const RattilApp(),
    ));
    await tester.pumpAndSettle();
    await enterClasses(tester);
  }

  Future<void> scrollTo(WidgetTester tester, Finder target, {bool up = false}) async {
    await tester.dragUntilVisible(target, find.byType(Scrollable).first, Offset(0, up ? 250 : -250));
    await tester.pumpAndSettle();
  }

  /// The learner form, opened from a host page so the saved draft comes back.
  Future<List<LearnerDraft?>> openForm(WidgetTester tester, Catalog catalog) async {
    phone(tester);
    final saved = <LearnerDraft?>[];
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () async => saved.add(await Navigator.of(context).push<LearnerDraft>(MaterialPageRoute(
                builder: (_) => LearnerFormScreen(catalog: catalog, country: Country.gb),
              ))),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return saved;
  }

  Future<void> fillBasics(WidgetTester tester, {required String age, LearnerCategory? category}) async {
    if (category == LearnerCategory.adult) {
      await tester.tap(find.text('An adult (or me)'));
      await tester.pumpAndSettle();
    }
    await tester.enterText(find.widgetWithText(TextFormField, 'Name'), 'Sara');
    await tester.enterText(find.widgetWithText(TextFormField, 'Age'), age);
    await tester.pumpAndSettle();
  }

  Future<void> pickSlotAndSave(WidgetTester tester) async {
    await scrollTo(tester, find.text('Preferred class time (your local time)'));
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -150));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(ChoiceChip).first);
    await tester.pumpAndSettle();
    await scrollTo(tester, find.text('Save learner'));
    await tester.tap(find.text('Save learner'));
    await tester.pumpAndSettle();
  }

  group('B-008 recordings', () {
    testWidgets('off by default: no Record classes option', (tester) async {
      expect(DemoRecordingStore.enabled, isFalse);
      await openForm(tester, Catalog.sample);
      await scrollTo(tester, find.text('Save learner'));
      expect(find.text('Record classes'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('switched on, the learner form offers Record classes', (tester) async {
      await openForm(tester, Catalog.sample.withRecordings(true));
      await scrollTo(tester, find.text('Save learner'));
      expect(find.text('Record classes'), findsOneWidget);
    });

    testWidgets('Admin Settings has a Class recordings switch', (tester) async {
      await startAs(tester, 'demo-admin');
      await tapProfileItem(tester, 'Settings'); // B-104: Settings is in the profile menu
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('settings-classes'))); // B-170: settings in groups
      await tester.pumpAndSettle();
      await scrollTo(tester, find.text('Class recordings'));
      expect(find.textContaining('Off: not offered and not charged'), findsOneWidget);
      await tester.tap(find.text('Class recordings'));
      await tester.pumpAndSettle();
      expect(DemoRecordingStore.enabled, isTrue);
      expect(Catalog.sample.recordingsEnabled, isTrue);
      expect(find.textContaining('On: families can add'), findsOneWidget);
      await tester.tap(find.text('Class recordings'));
      await tester.pumpAndSettle();
      expect(DemoRecordingStore.enabled, isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the Billing card says a requested recording is not charged while off', (tester) async {
      await startAs(tester, 'demo-parent');
      await tester.tap(find.text('Account'));
      await tester.pumpAndSettle();
      await scrollTo(tester, find.text('Recording: coming soon, not charged'));
      expect(find.text('Recording: coming soon, not charged'), findsOneWidget);
      expect(find.text('£244.00'), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('switched on, the same learner is charged', (tester) async {
      DemoRecordingStore.enabled = true;
      await startAs(tester, 'demo-parent');
      await tester.tap(find.text('Account'));
      await tester.pumpAndSettle();
      await scrollTo(tester, find.text('Includes recording £30.00'));
      expect(find.text('Recording: coming soon, not charged'), findsNothing);
      expect(find.text('£274.00'), findsWidgets);
    });
  });

  group('B-009 a Meet room belongs to one family', () {
    const x = 'https://meet.google.com/khan-room-one';

    test('another family is not offered the room and cannot use it; the same family can', () async {
      final sana = DemoClassLinkRepository('qc');
      await sana.setLink('today-Aisha', x);
      expect(await sana.lastLink('today-Ibrahim'), isNull);
      expect(await sana.lastLink('today-Yusuf'), x);
      expect(() => DemoClassLinkRepository('qc').setLink('today-Ibrahim', x),
          throwsA(isA<StateError>().having((e) => e.message, 'message', meetRoomOtherFamily)));
      expect(await sana.setLink('today-Yusuf', x), x);
    });

    testWidgets('Start class: admit checklist, no Khan room for Ibrahim, pasting it is refused', (tester) async {
      await DemoClassLinkRepository('qc').setLink('today-Aisha', x); // Sana, earlier
      await startAs(tester, 'demo-qc-usman');
      final ibrahim = SampleData.todayClasses().firstWhere((c) => c.studentName == 'Ibrahim');
      StartClassSheet.open(tester.element(find.byType(Scaffold).first), ibrahim);
      await tester.pumpAndSettle();
      expect(find.text(meetAdmitChecklist), findsOneWidget);
      expect(find.textContaining('Use the last meeting again'), findsNothing);
      await tester.enterText(find.widgetWithText(TextField, 'Google Meet link'), x);
      await scrollTo(tester, find.text('Start class with this link'));
      await tester.tap(find.text('Start class with this link'));
      await tester.pumpAndSettle();
      expect(find.text(meetRoomOtherFamily), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('B-010 consents', () {
    testWidgets('Account shows each consent with date and version, and it can be withdrawn', (tester) async {
      await startAs(tester, 'demo-parent');
      await tester.tap(find.text('Account'));
      await tester.pumpAndSettle();
      final aisha = find.text('Aisha · ${ConsentKind.label(ConsentKind.dataProcessing)}');
      await scrollTo(tester, aisha);
      expect(find.textContaining('policy $demoPolicyVersion'), findsWidgets);
      final withdraw = find.descendant(of: find.ancestor(of: aisha, matching: find.byType(ListTile)), matching: find.text('Withdraw'));
      await tester.tap(withdraw);
      await tester.pumpAndSettle();
      expect(find.text('Withdraw consent?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Withdraw'));
      await tester.pumpAndSettle();
      expect(find.textContaining('withdrawn'), findsWidgets);
      expect(DemoConsentStore.forParent('demo-parent').where((c) => !c.live).single.learner, 'Aisha');
      expect(tester.takeException(), isNull);
    });

    test('Copy my data includes the consents', () async {
      final json = jsonDecode(await DemoAccountRepository().exportMyData()) as Map<String, dynamic>;
      expect(json, contains('consents'));
    });

    test('a parent withdraws only their own; the office sees everyone\'s', () async {
      final khan = DemoConsentsRepository('demo-parent', AppRole.parent);
      final rahman = DemoConsentsRepository('demo-parent-rahman', AppRole.parent);
      final aisha = (await khan.mine()).firstWhere((c) => c.learner == 'Aisha');
      expect((await rahman.mine()).map((c) => c.learner), unorderedEquals(['Ibrahim', 'Zaid']));
      expect(() => rahman.withdraw(aisha.id), throwsStateError);
      expect(() => khan.all(), throwsStateError);
      final all = await DemoConsentsRepository('demo-admin', AppRole.admin).all();
      expect(all.map((c) => c.learner).toSet(), {'Aisha', 'Yusuf', 'Maryam', 'Ibrahim', 'Zaid'});
      expect(ConsentKind.all, contains(ConsentKind.expressStart));
    });

    testWidgets('Admin consent records list each learner with date and version', (tester) async {
      await startAs(tester, 'demo-admin');
      await tapProfileItem(tester, 'Settings'); // B-104: Settings is in the profile menu
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('settings-people'))); // B-170: settings in groups
      await tester.pumpAndSettle();
      await scrollTo(tester, find.text('Consent records'));
      await tester.tap(find.text('Consent records'));
      await tester.pumpAndSettle();
      expect(find.text('Aisha'), findsOneWidget);
      expect(find.textContaining('policy $demoPolicyVersion'), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });

  group('B-011 the team choice', () {
    testWidgets('a new learner has no gender and cannot be saved without one', (tester) async {
      final saved = await openForm(tester, Catalog.sample);
      await fillBasics(tester, age: '8');
      await pickSlotAndSave(tester);
      expect(saved, isEmpty);
      await scrollTo(tester, find.text("Choose the learner's gender"), up: true);
      expect(find.text("Choose the learner's gender"), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    for (final (label, age, category) in [('girl of 12', '12', LearnerCategory.child), ('woman', '34', LearnerCategory.adult)]) {
      testWidgets('$label: nothing preselected, female team recommended first with its price', (tester) async {
        final saved = await openForm(tester, Catalog.sample);
        await fillBasics(tester, age: age, category: category);
        await tester.tap(find.text('Female').first);
        await tester.pumpAndSettle();
        final female = find.text('Female team (recommended) · +£10 a month');
        await scrollTo(tester, female);
        expect(female, findsOneWidget);
        expect(tester.getTopLeft(female).dy, lessThan(tester.getTopLeft(find.text('Male team')).dy));
        // Can't be saved until a team is picked.
        await pickSlotAndSave(tester);
        expect(saved, isEmpty);
        await scrollTo(tester, find.text('Choose a Teacher and QC'), up: true);
        expect(find.text('Choose a Teacher and QC'), findsOneWidget);
        await scrollTo(tester, female, up: true);
        await tester.tap(female);
        await tester.pumpAndSettle();
        await scrollTo(tester, find.text('Save learner'));
        await tester.tap(find.text('Save learner'));
        await tester.pumpAndSettle();
        expect(saved.single?.teacherGender, Gender.female);
        expect(saved.single?.qcGender, Gender.female);
        expect(tester.takeException(), isNull);
      });
    }

    for (final (label, gender, age) in [('boy', 'Male', '12'), ('girl under 10', 'Female', '8')]) {
      testWidgets('$label: male stays preselected, female shows its premium', (tester) async {
        final saved = await openForm(tester, Catalog.sample);
        await fillBasics(tester, age: age);
        await tester.tap(find.text(gender).first);
        await tester.pumpAndSettle();
        expect(find.textContaining('Female team (recommended)'), findsNothing);
        await scrollTo(tester, find.text('Female (+£10)'));
        expect(find.text('Female (+£10)'), findsOneWidget);
        await pickSlotAndSave(tester);
        expect(saved.single?.teacherGender, Gender.male);
        expect(saved.single?.qcGender, Gender.male);
        expect(tester.takeException(), isNull);
      });
    }

    test('the rule and the price follow D1', () {
      expect(femaleTeamRecommended(gender: Gender.female, category: LearnerCategory.child, age: 10), isTrue);
      expect(femaleTeamRecommended(gender: Gender.female, category: LearnerCategory.child, age: 9), isFalse);
      expect(femaleTeamRecommended(gender: Gender.female, category: LearnerCategory.adult, age: null), isTrue);
      expect(femaleTeamRecommended(gender: Gender.male, category: LearnerCategory.adult, age: 30), isFalse);
      expect(const LearnerDraft().gender, isNull);
      expect(const LearnerDraft().toJson()['gender'], isNull);
      expect(Catalog.sample.femalePremium(LearnerCategory.child, 30, 'GBP'), 1000);
    });
  });

  group('B-012 payroll evidence', () {
    testWidgets('Admin Payroll flags a class marked present with no join record', (tester) async {
      await startAs(tester, 'demo-admin');
      await tester.tap(find.text('Payroll'));
      await tester.pumpAndSettle();
      final flag = find.text('1 class marked present with no join record');
      await scrollTo(tester, flag);
      await tester.tap(flag);
      await tester.pumpAndSettle();
      expect(find.textContaining('Teacher Ustadh Bilal marked present'), findsOneWidget);
      expect(find.textContaining('Team Bilal · Ibrahim'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    test('the demo flags one class in any month', () async {
      final flags = await DemoAdminRepository().evidenceFlags(DateTime(2026, 12));
      expect(flags.single.who, 'Teacher');
    });
  });
}
