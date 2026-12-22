import 'package:flutter_test/flutter_test.dart';
import 'package:rattil/core/domain.dart';
import 'package:rattil/data/catalog.dart';
import 'package:rattil/features/parent/onboarding/learner_draft.dart';
import 'package:rattil/features/parent/onboarding/pricing.dart';

void main() {
  // Class recordings switched on (B-008), as in rls_check.sql's price check.
  final catalog = Catalog.sample.withRecordings(true);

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

  test('matches the server price for the same family (quote_family check)', () {
    final q = PriceQuote.of(catalog, 'GBP', const [
      LearnerDraft(fullName: 'Zara', teacherGender: Gender.female, recordingAddon: true),
      LearnerDraft(fullName: 'Omar', classMinutes: 45),
      LearnerDraft(fullName: 'Mum', category: LearnerCategory.adult, teacherGender: Gender.female),
    ]);
    expect([for (final l in q.lines) l.total], [11100, 10000, 8100]);
    expect(q.total, 29200);
  });

  test('B-008: recordings off (the default) are not charged, as quote_family', () {
    final off = Catalog.sample;
    expect(off.recordingsEnabled, isFalse);
    const learners = [
      LearnerDraft(fullName: 'Zara', teacherGender: Gender.female, recordingAddon: true),
      LearnerDraft(fullName: 'Omar', classMinutes: 45),
    ];
    final q = PriceQuote.of(off, 'GBP', learners);
    expect(q.lines.first.recording, 0);
    expect(q.lines.map((l) => l.recording).fold<int>(0, (a, b) => a + b), 0);
    expect(q.lines.first.total, 8100); // 80 + 10 female, 10% sibling discount, no recording
    // Switched on: the same family pays the add-on again.
    expect(PriceQuote.of(off.withRecordings(true), 'GBP', learners).lines.first.recording, 3000);
  });

  test('currency follows the country', () {
    final q = PriceQuote.of(catalog, 'CAD', const [LearnerDraft(fullName: 'A', category: LearnerCategory.adult)]);
    expect(q.total, 13500);
    expect(q.format(q.total), contains('135'));
  });

  test('demo slots fall on the next weekday', () {
    final saturday = DateTime.utc(2027, 1, 2, 12);
    expect(nextWeekdayUtc(16, 0, saturday), DateTime.utc(2027, 1, 4, 16));
    expect(nextWeekdayUtc(16, 0, DateTime.utc(2027, 1, 4, 15)), DateTime.utc(2027, 1, 4, 16));
  });

  test('UK families see the UK shift, North American families the NA shift', () {
    final uk = Slot(id: 'a', shiftName: 'UK', region: 'uk_ie', nextStart: DateTime.utc(2027));
    final na = Slot(id: 'b', shiftName: 'NA', region: 'north_america', nextStart: DateTime.utc(2027));
    expect(uk.suits(Country.ie), isTrue);
    expect(uk.suits(Country.us), isFalse);
    expect(na.suits(Country.ca), isTrue);
    expect(na.suits(Country.gb), isFalse);
  });
}
