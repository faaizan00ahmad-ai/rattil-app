import 'package:rattil/core/clock.dart';

/// Demo mode: months whose attendance the QC has submitted (locked until
/// the Admin reopens them).
class DemoAttendanceMonths {
  static final _submitted = <String, DateTime>{};

  static String _key(DateTime month) => '${month.year}-${month.month}';

  static bool isLocked(DateTime when) => _submitted.containsKey(_key(when.toUtc()));
  static DateTime? submittedAt(DateTime month) => _submitted[_key(month)];
  static void submit(DateTime month) => _submitted[_key(month)] = clock.now().toUtc();
  static void reopen(DateTime month) => _submitted.remove(_key(month));
  static void resetForTests() => _submitted.clear();
}
