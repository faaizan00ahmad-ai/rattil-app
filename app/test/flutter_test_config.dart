import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:rattil/core/clock.dart';
import 'package:rattil/data/admin_repository.dart';
import 'package:rattil/data/catalog.dart';
import 'package:rattil/data/chat_repository.dart';
import 'package:rattil/data/class_flow_repository.dart';
import 'package:rattil/data/class_link_repository.dart';
import 'package:rattil/data/classes_repository.dart';
import 'package:rattil/data/complaints_repository.dart';
import 'package:rattil/data/consents_repository.dart';
import 'package:rattil/data/donations_repository.dart';
import 'package:rattil/data/demo_attendance.dart';
import 'package:rattil/data/coordinator_repository.dart';
import 'package:rattil/data/homework_repository.dart';
import 'package:rattil/data/modules_repository.dart';
import 'package:rattil/data/notifications_repository.dart';
import 'package:rattil/data/oversight_repository.dart';
import 'package:rattil/data/qc_repository.dart';
import 'package:rattil/data/reports_repository.dart';
import 'package:rattil/data/safeguarding_repository.dart';
import 'package:rattil/data/teacher_repository.dart';
import 'package:rattil/data/scholars_repository.dart';
import 'package:rattil/data/video_repository.dart';

/// Run the whole suite at another time of day, to check nothing depends on
/// it: `flutter test --dart-define=RATTIL_TEST_CLOCK=2026-12-21T20:00:00Z`.
/// The app reads the time through `clock.now()`, so it sees this time (still
/// ticking forward from the given instant).
const _fakeClock = String.fromEnvironment('RATTIL_TEST_CLOCK');

/// Demo data lives for the whole app run (so the QC's work shows to the
/// parent). Each test starts from the seed.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  final fake = DateTime.tryParse(_fakeClock);
  if (fake != null) {
    final started = DateTime.now();
    debugSetClock(Clock(() => fake.add(DateTime.now().difference(started)).toLocal()));
  }
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    DemoReportsRepository.resetForTests();
    DemoQcRepository.resetForTests();
    DemoComplaintsRepository.resetForTests();
    DemoAttendanceMonths.resetForTests();
    DemoCoordinatorRepository.resetForTests();
    DemoChatRepository.resetForTests();
    DemoClassLinkRepository.resetForTests();
    DemoClassFlowRepository.resetForTests();
    DemoOversightRepository.resetForTests();
    DemoClassCheckInRepository.resetForTests();
    DemoHomeworkRepository.resetForTests();
    DemoNotificationsRepository.resetForTests();
    DemoDonationsRepository.resetForTests();
    DemoVideoStore.resetForTests();
    DemoScholarStore.resetForTests();
    DemoModuleStore.resetForTests();
    DemoRecordingStore.resetForTests();
    DemoConsentStore.resetForTests();
    DemoClassChanges.resetForTests();
    DemoAdminRepository.resetForTests();
    DemoSafeguardingStore.resetForTests();
  });
  await testMain();
}
