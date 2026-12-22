// QA verify, round 3 (docs/team/qa_verify_r3.md). Tests that expose open
// findings are marked skip with the finding id, so the suite stays green;
// remove the skip when the finding is fixed.
import 'package:flutter_test/flutter_test.dart';
import 'package:rattil/data/billing_repository.dart';
import 'package:rattil/data/class_link_repository.dart';

void main() {
  group('QA-R3-01 a Meet room is one room whatever the spelling', () {
    test('a query string or capitals give the same room', () {
      final room = cleanMeetLink('https://meet.google.com/abc-defg-hij');
      expect(cleanMeetLink('https://meet.google.com/abc-defg-hij?pli=1'), room);
      expect(cleanMeetLink('meet.google.com/ABC-DEFG-HIJ'), room);
    });
  });

  group('pro rata (checked against the server at the same instants)', () {
    // Server: private.checkout_plan at 2027-02-28 23:30Z, 2027-03-28 00:30Z,
    // 2028-02-29 12:00Z (Europe/London) gives 1/28, 4/31 and 1/29. (The
    // server rounds each learner's line, so a family total can differ by a
    // penny from rounding the total; these are single lines.)
    test('February, the BST change day and a leap day', () {
      expect(FirstPeriod.starting(DateTime(2027, 2, 28)).days, 1);
      expect(FirstPeriod.starting(DateTime(2027, 2, 28)).daysInMonth, 28);
      expect(FirstPeriod.starting(DateTime(2027, 3, 28)).days, 4);
      expect(FirstPeriod.starting(DateTime(2028, 2, 29)).daysInMonth, 29);
      expect(FirstPeriod.starting(DateTime(2027, 2, 28)).proRata(27200), 971);
      expect(FirstPeriod.starting(DateTime(2027, 3, 28)).proRata(27200), 3510);
    });
  });
}
