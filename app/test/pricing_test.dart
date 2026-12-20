import 'package:flutter_test/flutter_test.dart';
import 'package:rattil/core/domain.dart';
import 'package:rattil/data/catalog.dart';
import 'package:rattil/features/parent/onboarding/learner_draft.dart';
import 'package:rattil/features/parent/onboarding/pricing.dart';

void main() {
  final catalog = Catalog.sample;

  test('one child, 30 min, male teacher: base price only', () {
    final q = PriceQuote.of(catalog, 'GBP', const [LearnerDraft(fullName: 'A')]);
    expect(q.total, 8000);
    expect(q.discount, 0);
  });

  test('female teacher premium and recording add-on', () {
    final q = PriceQuote.of(catalog, 'USD', const [
      LearnerDraft(fullName: 'A', teacherGender: Gender.female, recordingAddon: true),
    ]);
    expect(q.lines.single.base, 10000);
    expect(q.lines.single.femalePremium, 1500);
    expect(q.lines.single.recording, 3800);
    expect(q.total, 15300);
  });

  test('sibling discount: most expensive pays full, others get 10% off lessons only', () {
    final q = PriceQuote.of(catalog, 'GBP', const [
      LearnerDraft(fullName: 'Small', recordingAddon: true), // 8000 lessons + 3000 recording
      LearnerDraft(fullName: 'Big', classMinutes: 45, teacherGender: Gender.female), // 11000 lessons
      LearnerDraft(fullName: 'Third'), // 8000
    ]);
    expect(q.lines[1].siblingDiscount, 0);
    expect(q.lines[0].siblingDiscount, 800); // not on the recording
    expect(q.lines[2].siblingDiscount, 800);
    expect(q.total, (8000 + 3000 - 800) + 11000 + (8000 - 800));
  });

  test('currency follows the country', () {
    final q = PriceQuote.of(catalog, 'CAD', const [LearnerDraft(fullName: 'A', category: LearnerCategory.adult)]);
    expect(q.total, 13500);
    expect(q.format(q.total), contains('135'));
  });

  test('slot shows the next weekday', () {
    const slot = Slot(id: 's', shiftName: 'x', startUtc: '16:00:00');
    final saturday = DateTime.utc(2027, 1, 2, 12);
    expect(slot.nextLocalStart(saturday).toUtc(), DateTime.utc(2027, 1, 4, 16));
  });
}
