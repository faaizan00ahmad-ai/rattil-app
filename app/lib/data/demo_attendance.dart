import 'package:rattil/core/clock.dart';

import '../core/demo_people.dart';
import 'sample_data.dart';

/// Demo mode: months whose attendance a team's QC has submitted (locked
/// until the Admin reopens them), per team as on the server.
class DemoAttendanceMonths {
  static final _submitted = <String, DateTime>{};

  /// The signed-in person's team (Team Amina unless they are on Team Bilal).
  static String get myTeamId => DemoWorld.isBilal ? 'tm2' : 'tm1';

  /// The team that teaches a demo learner.
  static String teamOfLearner(String name) => SampleData.isBilalLearner(name) ? 'tm2' : 'tm1';

  static String _key(DateTime month, String? teamId) => '${teamId ?? myTeamId}|${month.year}-${month.month}';

  static bool isLocked(DateTime when, {String? teamId}) => _submitted.containsKey(_key(when.toUtc(), teamId));
  static DateTime? submittedAt(DateTime month, {String? teamId}) => _submitted[_key(month, teamId)];
  static void submit(DateTime month, {String? teamId}) => _submitted[_key(month, teamId)] = clock.now().toUtc();
  static void reopen(DateTime month, {String? teamId}) => _submitted.remove(_key(month, teamId));
  static void resetForTests() => _submitted.clear();
}
