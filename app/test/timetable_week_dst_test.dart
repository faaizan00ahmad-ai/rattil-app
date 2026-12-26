// B-277: the Timetable's weeks move by calendar days, not 7 x 24 hours, so
// "Next week" and "Previous week" land on the right Monday across a clock
// change, and the week's classes run to next Monday's local midnight (a
// Sunday 23:00-24:00 class is in its week).
//
// The bug only showed in a zone with daylight saving (UK, IE, US, CA). CI
// runs this file under TZ=Europe/London as well as the default zone:
//   TZ=Europe/London flutter test test/timetable_week_dst_test.dart
import 'package:clock/clock.dart' as package_clock;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rattil/core/clock.dart';
import 'package:rattil/core/roles.dart';
import 'package:rattil/core/session.dart';
import 'package:rattil/data/class_item.dart';
import 'package:rattil/data/classes_repository.dart';
import 'package:rattil/shared/timetable_list.dart';

/// Records the range asked of [between]; returns no classes.
class _RecordingRepo implements ClassesRepository {
  DateTime? from;
  DateTime? to;

  @override
  Future<List<ClassItem>> between(DateTime from, DateTime to) async {
    this.from = from;
    this.to = to;
    return const [];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  package_clock.Clock? saved;
  setUp(() => saved = debugClockOverride);
  tearDown(() => debugSetClock(saved));

  const parent = AppUser(id: 'demo-parent', name: 'Ahmed Khan', role: AppRole.parent, demo: true);

  Future<void> pumpTimetable(WidgetTester tester, DateTime nowUtc) async {
    debugSetClock(package_clock.Clock.fixed(nowUtc));
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        initialUserProvider.overrideWithValue(parent),
        weekClassesProvider.overrideWith((ref, monday) async => const <ClassItem>[]),
      ],
      child: const MaterialApp(home: Scaffold(body: TimetableList())),
    ));
    await tester.pumpAndSettle();
  }

  /// The date shown on the week strip's Monday pill.
  String mondayShown(WidgetTester tester) => (tester
          .widgetList<Text>(find.descendant(of: find.byKey(const ValueKey('day-1')), matching: find.byType(Text)))
          .elementAt(1))
      .data!;

  testWidgets('Next week moves on a week across the autumn clock change', (tester) async {
    // Monday 25 Oct 2027, noon UTC. UK clocks go back on Sunday 31 Oct.
    await pumpTimetable(tester, DateTime.utc(2027, 10, 25, 12));
    expect(mondayShown(tester), '25');
    await tester.tap(find.byTooltip('Next week'));
    await tester.pumpAndSettle();
    expect(mondayShown(tester), '1', reason: 'Next week stayed on the week of 25 Oct (local zone: ${DateTime(2027, 10, 25).timeZoneName})');
  });

  testWidgets('Previous week goes back one week across the spring clock change', (tester) async {
    // Monday 29 Mar 2027, noon UTC. UK clocks went forward on Sunday 28 Mar.
    await pumpTimetable(tester, DateTime.utc(2027, 3, 29, 12));
    expect(mondayShown(tester), '29');
    await tester.tap(find.byTooltip('Previous week'));
    await tester.pumpAndSettle();
    expect(mondayShown(tester), '22', reason: 'Previous week skipped a week (local zone: ${DateTime(2027, 3, 29).timeZoneName})');
  });

  test("the week's classes end at next Monday's midnight across the clock change", () async {
    debugSetClock(package_clock.Clock.fixed(DateTime.utc(2027, 10, 25, 12)));
    final repo = _RecordingRepo();
    final container = ProviderContainer(overrides: [
      initialUserProvider.overrideWithValue(parent),
      classesRepositoryProvider.overrideWithValue(repo),
    ]);
    addTearDown(container.dispose);
    await container.read(weekClassesProvider(DateTime(2027, 10, 25)).future);
    expect(repo.from, DateTime(2027, 10, 25));
    expect(repo.to, DateTime(2027, 11, 1),
        reason: 'the week ended at ${repo.to} (local zone: ${DateTime(2027, 10, 31).timeZoneName})');
    expect(repo.to!.hour, 0);
  });
}
