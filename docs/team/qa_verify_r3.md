# QA verify, round 3: B-008 to B-018, B-020, B-021

QA engineer, 2026-12-22, main checkout at HEAD 8a50895 (not committed).

## Checks run

| Check | Result |
|---|---|
| `flutter analyze` | No issues |
| `flutter test` (real clock) | 211 passed |
| `RATTIL_TEST_CLOCK=2027-02-28T23:30:00Z flutter test` (last day of Feb, 23:30 UTC) | 211 passed |
| `RATTIL_TEST_CLOCK=2027-03-28T00:59:00Z flutter test` (one minute before the BST change) | 211 passed |
| `bash docs/team/db_checks.sh` | every check PASSED, `ONE-FILE INSTALL PASSED (58 tables)`, `DB CHECKS OK` |
| New `supabase/tests/qa_verify_r3_probe.sql` | **fails with 13 holes** (listed below). It is not in `db_checks.sh` or `ci.yml` because it fails on today's code. Wire it in once every hole is fixed. |
| New `app/test/qa_verify_r3_test.dart` | 1 passed, 1 skipped. The skipped test exposes QA-R3-01; remove `skip` once that is fixed. |

Run the probe with: `psql -h /var/tmp/rattilpg -p 54329 -U postgres -d ci -v ON_ERROR_STOP=1 -f supabase/tests/qa_verify_r3_probe.sql`. It needs the `ci` database that `db_checks.sh` leaves behind, with demo people loaded. Each probe states the correct behaviour, and the run rolls back.

I checked pro rata by hand against `private.checkout_plan` (Khan family, Europe/London, monthly 27200). All six cases are correct:

| Instant (UTC) | Local start | Days charged | Anchor |
|---|---|---|---|
| 2027-02-28 23:30 | 28 Feb | 1/28 | 1 Mar 00:00 GMT |
| 2027-03-28 00:30 (BST day) | 28 Mar | 4/31 | 31 Mar 23:00 UTC, which is 1 Apr 00:00 BST |
| 2027-03-31 23:30 | 1 Apr (already BST) | 30/30 | 30 Apr 23:00 UTC |
| 2027-10-31 00:30 (GMT day) | 31 Oct | 1/31 | 1 Nov 00:00 UTC |
| 2028-02-29 12:00 (leap day) | 29 Feb | 1/29 | 1 Mar |
| 2026-12-31 23:50 | 31 Dec | 1/31 | 1 Jan |

Each learner's line is rounded on its own, so a family total can differ by a penny from the app rounding the total.

## Verdicts

| Item | Verdict | Status set |
|---|---|---|
| B-008 Recordings off and not charged | **VERIFIED** | verified |
| B-009 Meet room per family | **FAILED** (QA-R3-01) | todo |
| B-010 Consents stored, required, visible | **VERIFIED**. Every acceptance criterion holds. The ways the records can be changed come from B-017 and B-020 and are filed there. | verified |
| B-011 Girls 10+ and women choose the team | **VERIFIED** | verified |
| B-012 Payroll evidence flags | **VERIFIED** | verified |
| B-013 Team first, then pay | **VERIFIED** against its criteria. New P1 QA-R3-04 (a parent can pay twice) and P2 QA-R3-09 (charged after the held seat was lost) are in its files and need new items. | verified |
| B-014 Waiting learners not charged | **VERIFIED** | verified |
| B-015 Pay follows who taught | **VERIFIED** (P3 QA-R3-15 note) | verified |
| B-016 Cancel at period end | **PARTIAL**: the flow works, but a late or retried Stripe event undoes a cancellation (QA-R3-06) and staff can write the subscription row directly (QA-R3-07) | todo |
| B-017 Summary before payment | **FAILED** (QA-R3-08: the stored agreement is overwritten after payment; P3 QA-R3-14: the amount can change at midnight) | todo |
| B-018 In-app notices | **FAILED** (QA-R3-10: a price that comes back is not told again; QA-R3-11: only the 5 newest notices can be opened) | todo |
| B-020 Express start (GB, IE) | **FAILED** (QA-R3-12: the express-start record can be withdrawn after use; QA-R3-13: the parent can change the country that decides the cooling-off right) | todo |
| B-021 Cooling-off refund | **FAILED** (P1 QA-R3-02, QA-R3-03, QA-R3-05) | todo |

Because B-016, B-017 and B-021 are reopened, the backlog's rule still applies: **the app should not take UK payments yet**.

### B-008 (VERIFIED)
- `recordings_enabled` defaults to false. `quote_family` charges 0 for recording while `private.recording_charged` is false. `submit_onboarding` stores the add-on only while it is on. Billing shows "Recording: coming soon, not charged". The Admin switch is there. The pricing test covers both states. Shown by `r1_compliance_check.sql` and `r1_compliance_test.dart`.
- P3: the demo Khan totals (£244, no recordings) disagree with `quote_family` on the demo database (£272). The demo renewal notice keeps saying £244 when recordings are switched on (`billing_repository.dart` `DemoBillingStore.noticesFor`).

### B-009 (FAILED)
The rule compares the link text exactly, so the same room spelled differently passes. Repro is probe HOLE 1, and the demo has the same bug (QA-R3-01).

### B-010, B-011, B-012 (VERIFIED)
- Every criterion is shown by `r1_compliance_check.sql`, `rls_check.sql` and `r1_compliance_test.dart`. I re-read the code.
- B-010 is append-only for parents and staff: there are no direct writes (`revoke all`), and only the RPCs write. Exceptions:
  - QA-R3-08 and QA-R3-12 below.
  - P3 QA-R3-16: deleting a learner (an Admin can do this with `delete from students`, even an active learner) cascades and removes the learner's consents and contract record (`20261252000300_consents.sql:27`). Only the audit row remains.

### B-013, B-014 (VERIFIED against criteria)
- The hold, queue, release job, no classes before payment, quote of held and active learners only, and checkout refusal are shown by `r2_billing_check.sql`.
- A parent cannot extend a hold: RLS gives 0 rows (probe ok).
- A Coordinator can still `update enrollments set team_held_until = …` directly. The "office edits enrollment" policy allows it, so holds can be stretched without limit. P3.
- See QA-R3-04 and QA-R3-09.

### B-015 (VERIFIED)
- The class-level `teacher_id` and `qc_id` are filled by a trigger. A team change moves only classes that start after now. Payroll is split by class (shown by the Kareem swap in `r2_billing_check.sql`).

### B-016 (PARTIAL, reopened)
What works:
- Two taps from Billing.
- "Ends on" and Keep my subscription.
- `cancel_at` is stored, and no classes are made from it.
- The reason makes a request.

What failed:
- QA-R3-06: an old or retried event restores a cancelled subscription, or clears `cancel_at`, which brings classes back and stores a "Subscription kept" notice while Stripe still cancels.
- QA-R3-07: staff can change the status directly.

### B-017 (FAILED, reopened)
- The summary content and Agree and pay are correct and fit 360 x 780.
- But the stored agreement is not a record: QA-R3-08.

### B-018 (FAILED, reopened)
- Renewal notices are not duplicated. Failed payment, cancellation and refund each store a notice. The PDF works.
- Failures: QA-R3-10 and QA-R3-11.
- Also P2: `quote_family` reads `plans.prices` at once. After a price change, the Billing card and the next "Renewal on …: £X" notice (`20261253000300_cancel_and_notices.sql:270`) show the new price before the date the notice promised, while Stripe keeps charging the old one (B-024).

### B-020 (FAILED, reopened)
- The choice is required for GB/IE and hidden for US/CA. "After 14 days" starts classes 14 days after payment.
- Failures: QA-R3-12 and QA-R3-13.

### B-021 (FAILED, reopened)
- The rule 3 of 20 at £80 gives £68.
- Another family cannot read or ask for the refund (probe ok). Only the webhook writes refund status: no direct writes (probe ok), and `refund_to_issue`, `refund_not_sent` and `stripe_refund_changed` are service_role only.
- An Admin's recomputed amount can only fall (`least`), and Stripe caps the total refunded at the charge.
- Failures: QA-R3-02, QA-R3-03 and QA-R3-05 (all P1), and P2 QA-R3-17.
- "The payment list … shows the refund": there is no payments list. The Refunds list (status Refunded), the refund notice and the dashboard net revenue show it, which I accept.

## Findings

### P1

**QA-R3-01 (P1, safeguarding). The Meet room rule is bypassed by a query string or capitals.**
- Where:
  - `supabase/migrations/20261252000200_meet_room_family.sql:31` (`cs.meet_url = p_url`)
  - `set_class_link` in `20261232000100_video_options.sql` allows `?…` and mixed case
  - demo `app/lib/data/class_link_repository.dart:89` (`cleanMeetLink`) and `:296`
- Repro: as QC Sana, set `https://meet.google.com/qa-khan-room` on Aisha's class. Then on an Ibrahim (Rahman) class set `https://meet.google.com/qa-khan-room?pli=1` or `https://meet.google.com/QA-KHAN-ROOM`.
- Expected: "This room belongs to another family." Actual: accepted. Both open the same Meet room. (Probe HOLE 1; skipped app test QA-R3-01.)
- Fix: store and compare the canonical room (lower-cased meeting code, no query).

**QA-R3-02 (P1, money). After the subscription ends, the refund ignores the classes taken, and the family can ask again.**
- Where: `20261253000400_cooling_off_refunds.sql:103` (classes are counted only for learners in `quote_family`, which drops ended enrollments) and `:143` (only a requested or pending refund blocks a new one).
- Repro (probe HOLE 10 and HOLE 11):
  1. A GB family paid £40 five days ago and has taken 3 classes.
  2. They ask, and the Admin issues £29.57.
  3. Stripe ends the subscription (as `billing-portal` does at once).
  4. `cooling_off_refund` now says charge 0, refund £40.00.
  5. `request_cooling_off_refund` stores a second refund of £40.00.
- The same happens after a refund that **failed** (status failed). The new request then refunds the full payment with no classes deducted, and Stripe will pay it because nothing was refunded before.
- Expected: one refund per payment (unless the earlier one failed), and classes taken always charged.

**QA-R3-03 (P1, money: double refund). A refund can be issued twice.**
- Where: `supabase/functions/billing-portal/index.ts:44-53` and `refund_not_sent` in `20261253000400_cooling_off_refunds.sql`.
- Repro (code read):
  1. Admin taps Issue refund.
  2. `refunds.create` succeeds.
  3. `subscriptions.cancel` then throws, for example because the subscription was already cancelled, or on a network error.
  4. The catch calls `refund_not_sent`. That puts the row back to `requested` because `refund.created` has not arrived yet (`stripe_refund_id is null`).
  5. The Admin taps Issue refund again, and a second Stripe refund is made. There is no idempotency key, so up to the whole payment can be refunded.
- Expected: once Stripe has been asked, the row is never reset blindly. Use `idempotencyKey: refund_id`, and handle a cancel failure separately from a refund failure.

**QA-R3-04 (P1, money: charged twice). A parent can pay twice.**
- Where: `supabase/functions/create-checkout/index.ts:45` checks only the stored status. Every call makes a new Checkout Session, and `stripe_subscription_changed` upserts on `family_id` (`20261253000300_cancel_and_notices.sql:147`).
- Repro:
  1. Account → Pay to start → Agree and pay. The Stripe page opens.
  2. Come back before the webhook arrives (or open the page twice) and tap Agree and pay again.
  3. Pay both pages.
- Two Stripe subscriptions charge the family. The second replaces the first in `subscriptions`. Every later `invoice.paid` of the first raises "unknown subscription" (probe HOLE 7), so Stripe retries for 3 days, the payment is never recorded, and the family is charged twice each month.
- Expected: one open checkout per family (reuse or expire the previous session; idempotency key), and the webhook refuses or alerts on a second subscription for a paying family.

**QA-R3-05 (P1, law and money). The renewal on the 1st ends the 14-day cooling-off early, and only the first (part-month) payment is ever refunded.**
- Where: `20261253000400_cooling_off_refunds.sql:83-87`.
- Repro (probe HOLE 8): a GB family pays on 25 January (7 days pro rata). The full month is taken on 1 February. On 3 February (day 9) `cooling_off_refund` gives `eligible: false`.
- Every family that pays after about the 18th of a month loses the right before day 14. Even when eligible, the refund is capped at the first, part-month payment.
- The same check also gives a returning GB family no cooling-off at all, because their old payments stay on the same subscription row.
- Expected: eligible for 14 days from the contract, with the refund computed over all payments made in those 14 days.

### P2

**QA-R3-06 (P2). Stale or retried Stripe events reverse a cancellation.**
- Where: `stripe-webhook/index.ts:120-139` uses the event payload as is, without checking `event.created` or re-reading the subscription. `stripe_invoice_paid` sets `status = 'active'` unconditionally (`20261220000500_billing.sql:147`).
- Repro (probe HOLE 12):
  - After `customer.subscription.deleted`, a retried `invoice.paid` or a late `customer.subscription.updated` (active) sets the subscription back to active. Then `create-checkout` refuses with "Already subscribed", and the Billing card shows active.
  - In the same way, a late `updated` event with no `cancel_at` clears the cancellation, remakes classes and stores "Subscription kept".
- Stripe does not guarantee event order. Expected: re-retrieve the subscription from Stripe (as `checkout.session.completed` already does), or ignore events older than the stored state.

**QA-R3-07 (P2). Staff can change subscription status directly.**
- Where: policy "office edits subscription" (`20261219000100_security.sql:267`) and the default table grants.
- Repro (probe HOLE 5): as the Coordinator or the Admin, `update subscriptions set status='active', cancel_at=null`. It succeeds, and nothing calls Stripe.
- Expected: only the webhook (service_role) writes `subscriptions` and `payments`.

**QA-R3-08 (P2, legal record). The stored payment agreement is overwritten after payment.**
- Where: `agree_to_pay`, `20261253000100_team_first_then_pay.sql:561`.
- Repro (probe HOLE 3): a paying parent calls `agree_to_pay(false)` (an RPC open to them while they have active learners). The `contract_summary` `given_at`, `policy_version` and `app_version` move to now, so the record of what was agreed when paying is lost (only the audit log keeps it).
- Expected: a new agreement adds a row, and the one linked to the payment is kept.

**QA-R3-09 (P2). A family can be charged for a held seat that went to someone else.**
- Where: `create-checkout/index.ts:105` keeps the page open at least 31 minutes, even if the hold ends sooner. Seats free up as soon as the hold ends, and `start_held_classes` then sends the learner back to the queue after payment.
- Repro:
  1. A hold ends at 12:00. The parent opens checkout at 11:55 and pays at 12:20.
  2. Meanwhile the Coordinator gives the seat to another learner at 12:10.
- The family pays the pro rata and the monthly subscription for a learner with no classes. They are told "A coordinator will confirm a new time very soon", and no refund or pause follows.
- Expected: the seat stays held while a checkout is open, or the payment is refunded or the subscription paused automatically.

**QA-R3-10 (P2). A price change is not told when a price comes back.**
- Where: `20261253000300_cancel_and_notices.sql:345`, where the dedupe key is `md5(prices || premium)`.
- Repro (probe HOLE 13): change the price 80→85, 85→80, then 80→85. The Khan family gets 2 notices, not 3; the second rise is silent.
- Expected: one notice per change (for example, key on the change time).

**QA-R3-11 (P2). Only the 5 newest notices can be opened.**
- Where: `app/lib/features/parent/billing_screens.dart:309` (`notices.take(5)`, with no "See all").
- Older renewal, price-change and cancellation notices cannot be read or saved as PDF in the app, and notices are not in Copy my data (`export_my_data`). Together these weaken the "durable" record (D5).

**QA-R3-12 (P2). The express-start request can be withdrawn after classes ran.**
- Where: `withdraw_consent` blocks only `contract_summary` (`20261253000100_team_first_then_pay.sql:596`), and `agree_to_pay(false)` also withdraws it (`:571`).
- Repro (probe HOLE 2): a paying GB parent calls `withdraw_consent(<express_start id>)`. It is withdrawn.
- Expected: kept as a record once a class has run under it, because it is what lets the academy charge for those classes.

**QA-R3-13 (P2, money). The parent controls the country that decides the cooling-off right.**
- Where: `grant update (country) on families` with policy "parent or office edits family" (`20261219000100_security.sql:193`, `:224`). `has_cooling_off` reads `families.country`.
- Repro (probe HOLE 4): a parent runs `update families set country='US'` and it succeeds. A US or CA family can set GB to gain a 14-day refund right. The app never writes this column.
- Expected: no parent write, or the right fixed at payment.

**QA-R3-17 (P2). The refund shown can shrink, and missed classes are charged.**
- After "Cancel now with a £X refund", classes go on until the Admin issues it. `refund_to_issue` recomputes the amount with `least(...)`, so the family can get less than the amount they confirmed.
- `taken` counts `missed` classes and classes still `scheduled` that have started (`20261253000400_cooling_off_refunds.sql:99`).
- Expected: stop classes, or freeze the amount, at the request, and count only classes that were held.

### P3

**QA-R3-14 (P3). The summary amount and the charged amount can differ at midnight.**
- `agreeAndPay` (`app/lib/data/billing_repository.dart:400`) ignores the plan that `agree_to_pay` returns, and `create-checkout` recomputes it.
- Repro: open the summary at 23:59 on 31 January. It shows 1/31 of a month. Tap Agree and pay at 00:00:30. Checkout charges 28/28 of February.
- The Stripe page shows the real amount, but it differs from the agreed summary. Expected: `create-checkout` charges the agreed plan, or refuses when it changed.

**QA-R3-15 (P3). Payroll months are UTC months.**
- `staff_month_activity` uses `date_trunc('month', cs.starts_at)` in UTC.
- A Toronto class on the evening of the 31st is paid in the next month. This was there before; it is not caused by B-015.

**QA-R3-16 (P3). Deleting a learner deletes their consent and agreement records.**
- See B-010 above.

**QA-R3-18 (P3).** Demo/Supabase disagreements in billing: the demo "period end" is now + 6 or 20 days, not the 1st; the demo Khan total is £244 against £272 on the server; and the demo refund counts weekdays rather than classes.

## Webhook review (signature, idempotency)
- Signature: `constructEventAsync` on the raw body with `STRIPE_WEBHOOK_SECRET`. A missing or bad signature gets 400. Good.
- Duplicates: there is no event-id store. Most handlers are still idempotent:
  - `payments` upsert on `stripe_invoice_id`
  - notices dedupe keys
  - `cancel_at` compared with `is distinct from`
  - `stripe_refund_changed` keeps the first refund id
- Not safe: ordering and staleness (QA-R3-06), and a second subscription per family (QA-R3-04).
- An error returns 500 so Stripe retries. That is correct, but with QA-R3-04 it makes the retries endless.
- Needs the owner: `invoice.payment_intent` and `invoice.charge` (used by the refund) are gone in Stripe API versions from 2025-03-31. The pinned `stripe@17.7.0` still has them, so check before upgrading.
