import 'package:intl/intl.dart';

import '../../../core/domain.dart';
import '../../../data/catalog.dart';
import 'learner_draft.dart';

class LearnerPrice {
  const LearnerPrice({
    required this.learner,
    required this.base,
    required this.femalePremium,
    required this.recording,
    required this.siblingDiscount,
  });

  final LearnerDraft learner;
  final int base;
  final int femalePremium;
  final int recording;
  final int siblingDiscount; // positive amount taken off

  int get total => base + femalePremium + recording - siblingDiscount;
}

/// Monthly price preview, in cents. Stripe charges the server's own
/// calculation; this mirrors it so parents see the total before paying.
///
/// Sibling discount: the most expensive learner pays full price; every other
/// learner gets [Catalog.siblingDiscountPct] off their lessons (base plus
/// female-teacher premium, not the recording add-on).
class PriceQuote {
  PriceQuote._(this.currency, this.lines);

  factory PriceQuote.of(Catalog catalog, String currency, List<LearnerDraft> learners) {
    final lessons = <int>[];
    final raw = <LearnerPrice>[];
    for (final l in learners) {
      final plan = catalog.planFor(l.category, l.classMinutes);
      final base = plan?.prices[currency] ?? 0;
      final premium = l.teacherGender == Gender.female ? (plan?.femalePremium[currency] ?? 0) : 0;
      // B-008: charged only while Class recordings is on (as quote_family).
      final rec = l.recordingAddon && catalog.recordingsEnabled ? (catalog.recordingPrices[currency] ?? 0) : 0;
      lessons.add(base + premium);
      raw.add(LearnerPrice(learner: l, base: base, femalePremium: premium, recording: rec, siblingDiscount: 0));
    }

    // Index of the learner who pays full price (first of the most expensive).
    var fullPrice = -1;
    for (var i = 0; i < lessons.length; i++) {
      if (fullPrice == -1 || lessons[i] > lessons[fullPrice]) fullPrice = i;
    }

    final lines = [
      for (var i = 0; i < raw.length; i++)
        LearnerPrice(
          learner: raw[i].learner,
          base: raw[i].base,
          femalePremium: raw[i].femalePremium,
          recording: raw[i].recording,
          siblingDiscount: i == fullPrice ? 0 : (lessons[i] * catalog.siblingDiscountPct / 100).round(),
        ),
    ];
    return PriceQuote._(currency, lines);
  }

  final String currency;
  final List<LearnerPrice> lines;

  int get total => lines.fold(0, (sum, l) => sum + l.total);
  int get discount => lines.fold(0, (sum, l) => sum + l.siblingDiscount);

  String format(int cents) => NumberFormat.simpleCurrency(name: currency).format(cents / 100);
}
