import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:rattil/data/chat_repository.dart';
import 'package:rattil/data/class_link_repository.dart';
import 'package:rattil/data/complaints_repository.dart';
import 'package:rattil/data/donations_repository.dart';
import 'package:rattil/data/demo_attendance.dart';
import 'package:rattil/data/homework_repository.dart';
import 'package:rattil/data/notifications_repository.dart';
import 'package:rattil/data/oversight_repository.dart';
import 'package:rattil/data/qc_repository.dart';
import 'package:rattil/data/reports_repository.dart';
import 'package:rattil/data/teacher_repository.dart';

/// Demo data lives for the whole app run (so the QC's work shows to the
/// parent). Each test starts from the seed.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    DemoReportsRepository.resetForTests();
    DemoQcRepository.resetForTests();
    DemoComplaintsRepository.resetForTests();
    DemoAttendanceMonths.resetForTests();
    DemoChatRepository.resetForTests();
    DemoClassLinkRepository.resetForTests();
    DemoOversightRepository.resetForTests();
    DemoClassCheckInRepository.resetForTests();
    DemoHomeworkRepository.resetForTests();
    DemoNotificationsRepository.resetForTests();
    DemoDonationsRepository.resetForTests();
  });
  await testMain();
}
