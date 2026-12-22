# Rattil backlog

Owner: project-manager. This is the single source of what to build next.
Inputs for round 1: `business_review.md` (gaps G1 to G22, risks R1 to R8, the docs/03 table) and `qa_report.md` (R1-QA-01 to R1-QA-18). No earlier backlog or `dev_log.md` existed, so every item below is new in round 1.

**Ids.** Each item has a backlog id `B-nnn`, and the charter's round id `R1-n` (the order the item was added in round 1). Later rounds keep both: new items get the next `B-nnn` and `R<round>-n`.

**Priorities.** P0 broken. P1 business-critical (security hole, money taken wrongly, safeguarding, law). P2 important. P3 nice.
**Sizes.** S is half a day or less. M is about a day. L is more than a day, so it is always split into S/M items here.
**Status.** todo / doing / done / verified / rejected (with reason). The developer sets doing and done. QA sets verified, or reopens with a reason.
**Owner.** software-developer for every item unless it says otherwise.

**Ways to prove an item (used in the acceptance criteria).**
- App: `export PATH=/opt/flutter/bin:$PATH; cd app && flutter analyze && flutter test` stays green, and the named test exists and passes.
- Database: `docs/team/db_checks.sh` ends with `DB CHECKS OK`.
- Access probes: `supabase/tests/qa_round1_probe.sql`. When an item fixes a hole, the developer turns that probe's `HOLE n` notice into a raised exception (so a regression fails the run). B-002 adds the probe file to `db_checks.sh`.
- Demo mode: the app run with no Supabase config, signed in as the demo people (`lib/core/demo_people.dart`).
- Every new migration is a new file dated after `20261222000400`, then `scripts/build_database_file.sh` is run. Applied migrations are never edited.
- Every changed screen fits 360 x 780 with no overflow (`app/test/qa_phone_fit_test.dart` or the screen's own test).

---

## This round (R1)

Do these in this order. Each one is about half a day to a day. Stop and log in `dev_log.md` if one turns out bigger.

| Order | Id | Title | Priority | Size |
|---|---|---|---|---|
| 1 | B-001 (R1-1) | Tests pass at any time of day (CI and APK unblocked) | P0 | S |
| 2 | B-002 (R1-2) | Staff and parents can't change who a learner is or which family they belong to | P1 | S |
| 3 | B-003 (R1-3) | Only the class's QC or the office writes attendance | P1 | S |
| 4 | B-004 (R1-4) | No direct writes to classes and daily reports; only the RPCs | P1 | S |
| 5 | B-005 (R1-5) | Female Teacher and QC choices are protected on every team change | P1 | S |
| 6 | B-006 (R1-6) | Complaints go only through the RPCs; a QC can't see or close complaints about herself | P1 | M |
| 7 | B-007 (R1-7) | Families and learners can't read unsent reports or early Meet links | P1 | M |
| 8 | B-008 (R1-8) | Recording add-on is off and not charged until it exists | P1 | S |
| 9 | B-009 (R1-9) | A Meet room belongs to one family | P1 | S |
| 10 | B-010 (R1-10) | Consent is stored, required and visible | P1 | M |
| 11 | B-011 (R1-11) | Girls 10+ and women: required teacher choice, female recommended | P1 | S |
| 12 | B-012 (R1-12) | Payroll flags "present" classes with no evidence | P1 | S |

Why some asked-for items are not in this round:
- **G2 (don't bill waiting learners)** is not small. Today a family must pay before a team is confirmed (`require_paid_before_allotment`), so leaving waiting learners out of `quote_family` would make a new family's first checkout £0 and block their allotment. It also needs the Stripe subscription to change after checkout (G7). It is split into B-013 and B-014 and is first in line for round 2. See Decision D2.
- **R1-QA-06 (payroll follows the current team)** is P1 but M and not a security hole; it is second in line for round 2 (B-015).
- **G5 (lawful cancellation)** is a launch blocker for UK families from 1 January 2027. It is M and split into B-016 to B-019, next after B-015. **The app should not take UK payments before B-016 and B-017 are verified.**

---

## Decisions

**D1. Female-teacher premium when a female team is recommended (G14).**
For girls aged 10+ and adult women, the form does not preselect any Teacher or QC gender. It shows "Female team (recommended)" first, with the premium amount on the same line, then "Male team", and the parent must choose one before going on. The premium applies whenever a female Teacher is chosen, as today. For every other learner the form keeps male preselected (it costs nothing extra).
Why: a choice that adds a charge must not be pre-ticked (UK Consumer Contracts Regulations reg. 40, and the same rule in Ireland), so preselecting female *and* charging for it is not allowed. Preselecting female and *waiving* the premium would give up the premium on most of the learners who want it. A required choice, with the recommendation shown and the price stated, keeps the safeguarding nudge, keeps the margin and is lawful. The Admin can still set the premium to 0 for a currency (`plans.female_premium`) if the business wants to waive it.
Follow-up: the consultant should update docs/03 ("female-only team by default") to say "female team recommended and must be chosen" (B-055).

**D2. Order of sign-up: team first, then pay (G2).**
The current order (pay, then wait for a team) is what makes families pay for a child with no classes. From round 2 the order is: the Coordinator confirms a team for an unpaid family and the slot is held for 48 hours. The parent is told "Your team is ready. Pay to start", and only learners with a held or active team are charged. Classes are generated only after payment. This replaces "no timetable before the first payment" with "no classes before the first payment". Items: B-013, B-014.

**D3. Late threshold.** docs/03 says late means 10+ minutes; seed says 15. We follow docs/03: 10 minutes (B-051).

**D4. Daily report deadline.** Overdue after 2 hours, to match the docs/03 quality target (B-052).

**D5. Email.** We have no email provider account (Resend is "planned"). Every notice the law requires (cancellation, renewal, price change) is first built as an in-app notice the family can open and download (B-018). Sending them by email is rejected until the owner provides an email account and a verified sending domain (B-019). Raise this with the owner before launch: an in-app notice alone may not count as a "durable medium" in the UK.

---

## P0: broken

### B-001 (R1-1) Tests pass at any time of day
- Source: R1-QA-01, R1-QA-15 (the "today in UTC" part). Priority P0. Size S. Status: **done**. Round: R1.
- Files: `app/lib/data/sample_data.dart`, `app/lib/data/classes_repository.dart`, `test/learner_flow_test.dart`, `test/learner_app_test.dart`, `test/demo_accounts_test.dart`, `test/class_room_test.dart`, possibly a small clock provider in `app/lib/core/`.
- Acceptance:
  - [x] Demo "today" classes are built relative to now (or an injected clock): at any moment, Aisha has one class that can be joined (started or starting within 10 minutes) and one later today.
  - [x] Demo "today" is the phone's local day, not the UTC day.
  - [x] The 4 failing tests pass with the clock set to 08:00, 16:45, 20:00 and 23:50 UTC. A new test runs the Learner Home "Join class" check at those 4 clock values.
  - [x] Demo mode, signed in as Aisha after 20:00 UTC: Learner Home shows **Join class**.
  - [x] `flutter test` is fully green when run in the evening UTC (QA reruns it after 16:30 UTC).

## P1: business-critical

### B-002 (R1-2) Staff and parents can't change who a learner is or which family they belong to
- Source: R1-QA-02 (probe HOLE 1). Priority P1. Size S. Status: **done**. Round: R1.
- Files: new migration (policy on `students` plus a column guard trigger or column grants), `supabase/tests/qa_round1_probe.sql`, `docs/team/db_checks.sh`.
- Acceptance:
  - [x] As a Teacher or QC, updating `family_id`, `full_name`, `birth_year`/date of birth, `gender`, `status` or `category` on a learner is refused. Updating `level` and `course` still works.
  - [x] As a parent, updating `family_id`, `gender`, `category` or `status` is refused. The parent can still edit the fields the Account screen edits (name, date of birth), and that screen still works in demo mode and against the database.
  - [x] The office (Coordinator, Admin) can still edit all fields.
  - [x] Probe HOLE 1 now raises an exception. `qa_round1_probe.sql` is added to `db_checks.sh`. Probes for holes not fixed yet stay as notices until their item lands.
  - [x] `db_checks.sh` ends with `DB CHECKS OK`.

### B-003 (R1-3) Only the class's QC or the office writes attendance
- Source: R1-QA-03 (HOLE 2). Priority P1. Size S. Status: **done**. Round: R1.
- Files: new migration (drop "team marks attendance" / "team edits attendance" policies on `attendance`, keep writes through `record_attendance` / `mark_attendance`), probe file.
- Acceptance:
  - [x] As the Teacher, a direct insert or update on `attendance` (own mark or the learner's) is refused.
  - [x] As the QC, a direct insert or update is refused. Marking through `record_attendance` and `mark_attendance` still works (the QC attendance sheet still saves in demo and against the database).
  - [x] Probe HOLE 2 raises an exception. `rls_check.sql` still passes.
  - [x] Existing Flutter tests for the QC attendance sheet still pass.

### B-004 (R1-4) No direct writes to classes and daily reports
- Source: R1-QA-04 (HOLES 3 and 4). Priority P1. Size S. Status: **done**. Round: R1.
- Files: new migration (replace "team or office updates session", "team writes report", "team edits report" so the team has no direct write; office keeps it), probe file. Check that the Teacher's lesson log and `accept_class` / `check_in` RPCs still work.
- Acceptance:
  - [x] As the Teacher or the QC, a direct update of `class_sessions` (`status`, `starts_at`, `ends_at`, `meet_url`) is refused.
  - [x] As the Teacher, a direct insert or update of `daily_reports` is refused. As the QC, a direct write is refused, and `send_daily_report` still works (and still requires attendance first).
  - [x] `set_class_link`, `clear_class_link`, `check_in` and the Teacher lesson log still work (their existing tests pass).
  - [x] Probes HOLE 3 and HOLE 4 raise exceptions.

### B-005 (R1-5) Female Teacher and QC choices are protected on every team change
- Source: R1-QA-07 (HOLES 10 and 11), README rule. Priority P1. Size S. Status: **done**. Round: R1.
- Files: new migration (`admin_update_team` checks `qc_gender` too; a trigger on `teams` checks every active or awaiting enrollment's `teacher_gender` and `qc_gender` against the new people, so direct updates are covered), `app/lib/features/admin/admin_screens.dart` (show the error in plain English).
- Acceptance:
  - [x] `admin_update_team` putting a male QC on a team where any learner asked for a female QC is refused with "A learner on this team asked for a female QC."
  - [x] Same for the Teacher.
  - [x] As a Coordinator, `update teams set teacher_id = <male>, qc_id = <male>` on Team Amina is refused.
  - [x] Swapping in a person of the right gender still works.
  - [x] Probes HOLE 10 and HOLE 11 raise exceptions.
  - [x] Demo mode: Admin changing Team Amina's QC to Usman shows the error message and keeps the old QC.

### B-006 (R1-6) Complaints go only through the RPCs; a QC can't see or close complaints about herself
- Source: R1-QA-05 (HOLES 5 and 6), R1-QA-10 (HOLE 9). Priority P1. Size M. Status: **done**. Round: R1.
- Files: new migration (`requests` policies: no direct insert by parent or Teacher, no direct update by QC; `request_events` staff-only notes limited to office; `request_action` refuses a QC on a complaint with category `qc` or level 2+), `app/lib/data/complaints_repository.dart` if it inserts directly, probe file.
- Acceptance:
  - [x] As a parent, a direct insert into `requests` is refused. `raise_complaint` and the other request RPCs the app uses still work (requests flow tests pass).
  - [x] As a Teacher, a direct insert into `requests` is refused.
  - [x] As the QC, a direct update of any column on `requests` is refused.
  - [x] As the QC, a complaint with category `qc` about her is not returned by `select * from requests`, and none of its `request_events` are returned. `request_action` on it is refused.
  - [x] As the QC, staff-only notes on a level 2+ complaint in her families are not returned.
  - [x] The Coordinator and Admin still see and act on all of them.
  - [x] Probes HOLE 5, HOLE 6 and HOLE 9 raise exceptions.
  - [x] Demo mode: Sana (QC) does not see Ahmed's complaint about her in her requests list.

### B-007 (R1-7) Families and learners can't read unsent reports or early Meet links
- Source: R1-QA-08 (HOLE 12), R1-QA-09 (HOLE 7), R1-QA-11 (HOLE 8). Priority P1 (QA-09 and QA-11 were P2; bundled because they are the same kind of read leak and the same migration). Size M. Status: **done**. Round: R1.
- Files: new migration (`lesson_logs` read policy: family and learner only when the class's daily report has `sent_at`; `monthly_reports` read rule uses `not in ('parent','learner')`; `meet_url` hidden from family, learner and Teacher on `class_sessions` until the `class_join_info` rule allows it, for example via a column grant plus a security-definer read function, or by moving the link to a side table), `app/lib/data/class_link_repository.dart` / `classes_repository.dart` if they read `meet_url` from the table.
- Acceptance:
  - [x] As Ahmed (parent) and as Aisha (learner), `lesson_logs` and `class_reports` rows for a class with no sent daily report are not returned. After `send_daily_report`, they are.
  - [x] As Aisha, an unsent `monthly_reports` row is not returned. A sent one is.
  - [x] As Ahmed, `meet_url` for a class more than 10 minutes away is null or not readable. The same for a paused family at any time, and for the Teacher more than 10 minutes before. The QC and office still read it at once.
  - [x] Join class still works 10 minutes before the start, in demo mode and against the database (meeting links and class room tests pass).
  - [x] Probes HOLE 7, HOLE 8 and HOLE 12 raise exceptions. All 12 probes now raise, so the probe prints no `HOLE` line.

### B-008 (R1-8) Recording add-on is off and not charged until it exists
- Source: G1, R6. Priority P1. Size S. Status: **verified** (QA verify r3). Round: R1.
- Files: new migration (`app_settings` key `recordings_enabled` = false; `quote_family` adds 0 for recording while off), `app/lib/data/catalog.dart`, `app/lib/features/parent/onboarding/learner_form_screen.dart`, `onboarding_screen.dart` (hide the recording consent box while off), `app/lib/features/parent/onboarding/pricing.dart` (same rule in the app preview), `app/lib/features/parent/account_screen.dart` (Billing card note), `app/lib/features/admin/admin_screens.dart` (setting switch), `test/pricing_test.dart`, `test/onboarding_flow_test.dart`.
- Acceptance:
  - [x] With `recordings_enabled` off (the default), the learner form has no "Record classes" option and onboarding has no recording consent box (demo and database).
  - [x] SQL: for a family with an enrollment where `recording_addon = true`, `select sum(recording_cents) from quote_family(<family>)` returns 0 while the setting is off.
  - [x] The Billing card shows "Recording: coming soon, not charged" for such a learner.
  - [x] Admin Settings has a "Class recordings" switch; turning it on brings the option back and the charge back (test covers both states).
  - [x] `pricing_test.dart` covers the app preview with the setting off and on, matching the SQL.

### B-009 (R1-9) A Meet room belongs to one family
- Source: G3, R2 (checklist part). Priority P1 (safeguarding). Size S. Status: **done** (QA-R3 fixes). Round: R1.
- QA verify r3: reopened (todo). The room check compares the link text, so `?pli=1` or capitals give the same Meet room to another family (QA-R3-01, probe HOLE 1; demo too). See docs/team/qa_verify_r3.md.
- Dev (QA-R3 fixes): links are stored as the room (`https://meet.google.com/<code>`, lower case, no query) and the trigger compares meeting codes (`private.meet_room_code`); the app's `cleanMeetLink` does the same. Probe HOLE 1 and QA's app test pass.
- Files: new migration (`last_class_link` only returns links used by the same family; `set_class_link` refuses a URL set on another family's class in the last 60 days), `app/lib/features/qc/start_class_sheet.dart`, `app/lib/features/qc/meeting_links_screen.dart`, `app/lib/data/class_link_repository.dart` (demo version applies the same rule), `test/meet_start_test.dart`, `test/meeting_links_test.dart`, a new SQL check in `rls_check.sql` (or a new `supabase/tests/meet_links_check.sql` added to `db_checks.sh`).
- Acceptance:
  - [x] SQL: after Sana sets link X on Aisha's class, `last_class_link(<Ibrahim's next class>)` does not return X; `last_class_link(<Yusuf's next class>)` (same Khan family) can.
  - [x] SQL: `set_class_link(<Ibrahim's class>, X)` raises "This room belongs to another family. Make a new meeting." A link last used by another family 61+ days ago is accepted.
  - [x] Start class shows the checklist line "Admit only the learner, parent and your Teacher."
  - [x] Demo mode: as Sana, Start class for Ibrahim does not offer the Khan family's last link, and pasting it shows the message above. (Ibrahim is on Team Bilal in the demo, so the app test does this as his QC, Usman, after Sana used the room for Aisha; the SQL check puts one Ibrahim class on Sana's team.)

### B-010 (R1-10) Consent is stored, required and visible
- Source: G4, R8 (policy version part), R3 (consent part). Priority P1 (compliance). Size M. Status: **verified** (QA verify r3). Round: R1.
- Files: new migration (`consents` table: student_id, family_id, given_by (parent id), kind (`data_processing`, `recording`, `express_start`), policy_version, app_version, given_at, withdrawn_at; RLS: parent reads own family, office reads all, no direct writes; `submit_onboarding` takes the consents and refuses without `data_processing`; a `withdraw_consent` RPC; "Copy my data" export includes consents), `app/lib/features/parent/onboarding/onboarding_screen.dart`, `onboarding_controller.dart`, `app/lib/data/account_repository.dart`, `app/lib/features/parent/account_screen.dart`, `app/lib/features/admin/admin_screens.dart` (learner view), demo repositories.
- Acceptance:
  - [x] SQL: `submit_onboarding` without data-processing consent raises an error; with it, one `consents` row per learner exists with the parent's id, `given_at`, `policy_version` and `app_version` filled.
  - [x] SQL: a parent can read only their family's consents; a Teacher reads none; a direct insert by a parent is refused.
  - [x] The policy version comes from one place (an `app_settings` key, for example `policy_version`), not typed in two places.
  - [x] The parent's "Copy my data" output includes the consents.
  - [x] Admin learner view shows each consent with date and version.
  - [x] Withdrawing recording consent sets `withdrawn_at` and turns `recording_addon` off for that learner (SQL check).
  - [x] Demo mode: onboarding can't be finished without the tick; after it, Account shows the consents.
  - [x] `express_start` is in the list of kinds but no screen asks for it yet (that is B-020).

### B-011 (R1-11) Girls 10+ and women: required teacher choice, female recommended
- Source: G14, Decision D1. Priority P1 (safeguarding). Size S. Status: **verified** (QA verify r3). Round: R1.
- Files: `app/lib/features/parent/onboarding/learner_draft.dart`, `learner_form_screen.dart`, `test/onboarding_flow_test.dart`; server: `submit_onboarding` refuses a missing learner gender (new migration).
- Acceptance:
  - [x] A new learner has no gender selected; the form can't be saved until the parent picks one.
  - [x] Female learner aged 10+ (from birth year) or category adult female: Teacher and QC gender have no preselection; "Female team (recommended)" shows first with the premium amount ("+£N a month"); the form can't be saved until one is picked.
  - [x] Male learner, or girl under 10: male stays preselected, female is shown with its premium.
  - [x] The quote preview and `quote_family` agree on the premium (pricing test).
  - [x] SQL: `submit_onboarding` with a learner with no gender raises an error.
  - [x] Test covers the three cases above; the form fits 360 x 780.

### B-012 (R1-12) Payroll flags "present" classes with no evidence
- Source: business risk R1 (first part). Priority P1 (money, staff abuse). Size S. Status: **verified** (QA verify r3). Round: R1.
- Files: new migration (function or view `attendance_evidence_flags(month)`: classes where the Teacher or learner is marked present but there is no `check_in` by that person and no `meet_url` was set; office only), `app/lib/data/admin_repository.dart`, `app/lib/features/admin/admin_screens.dart` (Payroll screen), demo data with one such class.
- Acceptance:
  - [x] SQL: a class marked Teacher-present with no Teacher `check_in` and no `meet_url` is returned by the flag function; the same class with a `check_in` is not.
  - [x] SQL: a Teacher, QC or parent calling the function is refused.
  - [x] Admin Payroll shows "N classes marked present with no join record" above the approve button, with a list (date, team, learner, who was marked).
  - [x] Demo mode: Admin Payroll shows at least one flagged class.
  - [x] Approval is not blocked (flag only); the reason-on-override part is B-031.

### B-013 (R1-13) Team first, then pay: allotment before payment with a 48-hour hold
- Source: G2 (part 1), Decision D2. Priority P1. Size M. Status: **verified** (QA verify r3). Round: R2 candidate (first).
- QA verify r3: criteria verified. New findings in its files for the PM to make items: P1 QA-R3-04 (a parent can pay twice: two Checkout Sessions, second subscription overwrites the first) and P2 QA-R3-09 (charged after the held seat went to someone else). See docs/team/qa_verify_r3.md.
- Dev (QA-R3 fixes): QA-R3-04 and QA-R3-09 fixed without new items (one checkout per family with an idempotency key; a second subscription is recorded, cancelled and refunded, never stored over the first; held seats stay held while the checkout page is open). For QA to verify with B-016 / B-021; see dev_log.
- Files: new migration (replace `require_paid_before_allotment` with "no class sessions generated before payment"; enrollment gets a `team_held_until`; a job releases holds after 48 hours), `confirm_allotment`, `create_sessions`, `quote_family` (charges only learners with a held or active team), `supabase/functions/create-checkout/index.ts`, `stripe-webhook` (on first payment, generate sessions), Coordinator allotment screen, parent Account.
- Acceptance:
  - [x] SQL: the Coordinator can confirm a team for an unpaid family; no `class_sessions` exist for it until the subscription is active.
  - [x] SQL: `quote_family` excludes learners still `awaiting_team` with no held team; a family with no held team can't start checkout ("We will tell you when your team is ready").
  - [x] SQL: after the hold time passes with no payment, the slot is free again and the learner is back in the queue.
  - [x] Parent sees "Your team is ready. Pay to start" and the checkout amount covers only those learners (demo and database).
  - [x] `rls_check.sql` and the allotment tests are updated and pass.

### B-014 (R1-14) Waiting learners shown as not charged, with a promised date
- Source: G2 (part 2). Priority P1. Size S. Depends on B-013. Status: **verified** (QA verify r3). Round: R2 candidate.
- Files: `account_screen.dart` (Billing card and learner rows), `billing_repository.dart`, `app_settings` key `team_wait_days` (default 7), Admin Settings.
- Acceptance:
  - [x] A waiting learner shows on the Billing card as "Starts when a team is confirmed, not charged yet" with £0.
  - [x] Account shows "Waiting for a team. We will tell you within N days", N from the setting.
  - [x] Demo mode: the Rahman family shows Zaid this way.
  - [ ] Adding a learner to an already-paying family's Stripe subscription on confirmation is B-024 (G7). (Not in this item: today a paying family's new learner starts at once and the Stripe subscription is not changed.)

### B-015 (R1-15) Payroll and history follow who actually taught the class
- Source: R1-QA-06. Priority P1. Size M. Status: **verified** (QA verify r3). Round: R2 candidate.
- Files: new migration (`class_sessions.teacher_id` and `qc_id` filled when sessions are created and kept for past classes; `admin_update_team` changes only future classes; `staff_month_activity` and `private.my_team_ids()` (for history) use the per-class people), payroll and history repositories.
- Acceptance:
  - [x] SQL test: mid-month, replace Amina with another Teacher; payroll for that month credits Amina with the classes before the change and the new Teacher with those after.
  - [x] Amina still sees her past classes and reports for the month; she does not see future classes.
  - [x] Existing payroll tests pass.

### B-016 (R1-16) Cancel subscription at the end of the paid month
- Source: G5 (part 1). Priority P1 (law, UK from 1 Jan 2027). Size M. Status: **done** (QA-R3 fixes). Round: R2 candidate.
- QA verify r3: reopened (todo), partial. A stale or retried Stripe event (invoice.paid, subscription.updated) restores a cancelled subscription or clears cancel_at (QA-R3-06, HOLE 12); Coordinator/Admin can update subscriptions directly (QA-R3-07, HOLE 5). See docs/team/qa_verify_r3.md.
- Dev (QA-R3 fixes): events older than the stored one (Stripe `event.created`) are ignored, a cancelled subscription is never reopened, `subscription.updated` re-reads Stripe; nobody writes `subscriptions` or `payments` directly (policy dropped, grants revoked; no Admin RPC was needed, the app never wrote them).
- Files: new edge function (or extend `billing-portal`) calling Stripe `cancel_at_period_end`, `stripe-webhook` (store `cancel_at`), `account_screen.dart`, `billing_repository.dart`, `subscriptions` column `cancel_at`, `cancel_subscription` request type.
- Acceptance:
  - [x] Account → Billing → **Cancel subscription** → confirm screen "Classes continue until {period end}. No more charges." → done in 2 taps from Billing.
  - [x] The Billing card shows "Ends on {date}" and **Keep my subscription**, which undoes it.
  - [x] SQL: the webhook function records `cancel_at`; classes after that date are not generated.
  - [x] Demo mode: the whole flow works with a fake Stripe.
  - [x] An optional reason picker (price, time, teacher, moving, other) creates a `cancel_subscription` request for the Coordinator.

### B-017 (R1-17) Pre-contract summary before payment
- Source: G5 (part 4). Priority P1 (law). Size S. Status: **done** (QA-R3 fixes; QA-R3-14, P3, left). Round: R2 candidate.
- QA verify r3: reopened (todo). agree_to_pay after payment overwrites the stored agreement (given_at, policy_version) (QA-R3-08, HOLE 3); the charged first payment can differ from the summary agreed just before midnight (QA-R3-14). See docs/team/qa_verify_r3.md.
- Dev (QA-R3 fixes): QA-R3-08 fixed (under contract the stored agreement is never changed; before a new contract a used agreement is kept, marked replaced, and a new row added). QA-R3-14 (P3) is not done.
- Files: `onboarding_screen.dart` (summary step before checkout), `test/onboarding_flow_test.dart`.
- Acceptance:
  - [x] Before checkout, a screen shows the monthly price per learner and total, the renewal date, "Cancel any time in the app; classes run to the end of the paid month", and the 14-day cooling-off terms (GB and IE).
  - [x] The parent must tap **Agree and pay** to go on; the time is stored with the consents (B-010).
  - [x] Fits 360 x 780.

### B-018 (R1-18) In-app notices for renewal, price change, cancellation and failed payment
- Source: G5 (part 3), Decision D5. Priority P1. Size M. Status: **done** (QA-R3 fixes). Round: R2 or R3.
- QA verify r3: reopened (todo). A price that comes back (80→85→80→85) gives no notice the second time: dedupe key is md5 of the prices (QA-R3-10, HOLE 13); only the 5 newest notices can be opened (QA-R3-11). See docs/team/qa_verify_r3.md.
- Dev (QA-R3 fixes): a new notice key for every price change; Account → Notices → See all notices (pages of 20, Show older notices); Copy my data includes notices and refunds.
- Files: new migration (a `notices` record per family, kept, readable by the family), a daily job (renewal in 7 days), `stripe-webhook` (payment failed, cancellation confirmed), Admin price change (30 days' notice; new price applies only from the first renewal 30+ days later), `account_screen.dart` (Notices list with download as PDF).
- Acceptance:
  - [x] SQL: a family whose renewal is in 7 days gets one "Renewal on {date}: {amount}" notice (no duplicates on rerun).
  - [x] SQL: an Admin price change creates a notice for every affected family and stores the date it applies from, at least 30 days later.
  - [x] Cancellation confirmed and payment failed each create a notice.
  - [x] Parent Account shows the notices and can save each as a PDF (demo and database).

### B-019 (R1-19) Send the legal notices by email
- Source: G5 (part 3). Priority P1. Size M. Status: **rejected (for now)**: needs an email provider account and a verified sending domain, which we do not have (Resend is only "planned"). Reopen when the owner provides them; until then B-018 stores the notices. The lead should raise this with the owner before UK launch (Decision D5).

### B-020 (R1-20) Cooling-off: express start choice for GB and IE
- Source: G6 (part 1). Priority P1 (law, money). Size S. Depends on B-010. Status: **done** (QA-R3 fixes). Round: R2 candidate.
- QA verify r3: reopened (todo). The express_start record can be withdrawn after classes ran (QA-R3-12, HOLE 2); the parent can change families.country, which decides the cooling-off right (QA-R3-13, HOLE 4). See docs/team/qa_verify_r3.md.
- Dev (QA-R3 fixes): express start cannot be withdrawn while the family is under contract or once classes ran under it (the app shows no Withdraw for it); a parent cannot change the country once billing started, the office can (audited).
- Files: `onboarding_screen.dart`, `submit_onboarding` (stores `express_start` consent), test.
- Acceptance:
  - [x] For GB and IE families, onboarding has a required choice: "Start classes now (I understand I pay for classes taken if I cancel within 14 days)" or "Start after 14 days".
  - [x] SQL: the choice is stored as a `consents` row of kind `express_start` (or its absence for "after 14 days"); with "after 14 days", the first class date is at least 14 days after payment.
  - [x] Families in US and CA do not see the choice.

### B-021 (R1-21) Cooling-off refund amount and Admin Refunds screen
- Source: G6 (part 2), G18 (refunds in payments). Priority P1. Size M. Depends on B-020. Status: **done** (QA-R3 fixes).
- QA verify r3: reopened (todo). P1: after the subscription ends the refund ignores classes taken and a second refund can be asked (QA-R3-02, HOLES 10-11); a refund can be issued twice when the Stripe cancel fails after the refund (QA-R3-03); the renewal on the 1st ends the 14 days early and only the first payment is refundable (QA-R3-05, HOLE 8). See docs/team/qa_verify_r3.md.
- Dev (QA-R3 fixes): QA-R3-02, -03, -05, -17 fixed: 14 days from the first payment of the current Stripe subscription, covering every payment in them; classes held only (done or marked present/late), at the price paid, whatever the status; one refund per payment period (unique index; a failed one can be asked again); amount fixed at the request; refund split into parts with idempotency keys, steps stored, Try again never refunds twice.
- Files: SQL function for the refund amount, new edge function to refund through Stripe, `stripe-webhook` (`charge.refunded`), Admin Refunds screen, payments list.
- Acceptance:
  - [x] SQL: refund = paid − (classes taken × monthly fee ÷ classes scheduled that month); test with 3 classes taken out of 20.
  - [x] Cancelling within 14 days shows that refund to the parent before they confirm.
  - [x] Admin → Refunds issues it; the payment list and dashboard revenue show the refund (demo with fake Stripe).

### B-022 (R1-22) First-week guarantee
- Source: G6 (part 3, docs/03 recommendation). Priority P3. Size S. Status: **todo**.
- Acceptance:
  - [ ] Cancelling within 7 days of the first class shows "Full refund minus the assessment class", and B-021 uses that amount.

### B-023 (R1-23) Add a learner after sign-up
- Source: G7 (part 1). Priority P1 (revenue). Size M. Status: **todo**.
- Files: `router.dart`, Account **Add a learner** reusing `learner_form_screen.dart`, an `add_learner` RPC (5-learner limit, consents).
- Acceptance:
  - [ ] Account → **Add a learner** opens the learner form; saving creates the student, enrollment (`awaiting_team`) and consents.
  - [ ] SQL: a sixth learner is refused.
  - [ ] The learner appears in the Coordinator allotment queue (demo and database).

### B-024 (R1-24) Keep the Stripe subscription in step with the family
- Source: G7 (part 2), R5. Priority P1. Size M. Depends on B-023 and B-013. Status: **todo**.
- Files: new edge function `sync-subscription` (Stripe subscription items with pro-rating, billing anchor on the 1st), called after allotment, learner added or stopped, plan or teacher-gender change and Admin price change (from the notice date); Billing card "Next bill: {amount} on {date}" from Stripe's upcoming invoice.
- Acceptance:
  - [ ] With Stripe test mode, confirming a second learner's team adds a pro-rated item; the upcoming invoice amount equals `quote_family` total plus the pro-rated part.
  - [ ] The Billing card shows Stripe's next bill, not our quote.
  - [ ] Demo mode shows a computed next bill.
  - [ ] New subscriptions renew on the 1st of the month.

### B-025 (R1-25) Stop classes for one learner at month end
- Source: G7 (part 3). Priority P2. Size S. Depends on B-024. Status: **todo**.
- Acceptance:
  - [ ] Account → learner → **Stop classes for this learner** sets the enrollment to end at the end of the paid month; no classes are generated after it; B-024 removes the item from the next invoice.

### B-026 (R1-26) Report a safeguarding concern
- Source: G8 (part 1), R3 (alerts part). Priority P1 (safeguarding). Size M. Status: **todo**.
- Files: new migration (`safeguarding_concerns` table and `report_concern` RPC; RLS: only the DSL and deputy read; reporter can't edit after sending; no cascade delete from families), Admin Settings (name DSL and deputy), buttons on QC Today, Teacher class card, chat menu, learner app "Tell someone you trust".
- Acceptance:
  - [ ] SQL: a QC, Teacher, Coordinator or learner can report a concern; only the DSL and deputy can read it. The family, the team, other staff and the reporter (after sending) can't read it.
  - [ ] SQL: deleting the family does not delete the concern.
  - [ ] The DSL and deputy get a notification at once.
  - [ ] Every listed button opens the form in demo mode; the form fits 360 x 780.

### B-027 (R1-27) Safeguarding case handling for the DSL
- Source: G8 (part 2). Priority P1. Size M. Depends on B-026. Status: **todo**.
- Acceptance:
  - [ ] Statuses new, in review, referred, closed, each change logged with who and when; log rows can't be edited or deleted (SQL check).
  - [ ] A concern not opened within 24 hours sends an alert to the DSL and deputy (job, SQL check).
  - [ ] The DSL screen lists concerns by status (demo and database).

### B-028 (R1-28) Staff vetting checks on record
- Source: G9 (part 1). Priority P1 (safeguarding). Size M. Status: **todo**.
- Files: new migration (`staff_checks`: ID, reference 1, reference 2, teaching test, police certificate date and expiry, safeguarding training date; probation end = start + 3 months), Admin → Staff → person → **Checks**.
- Acceptance:
  - [ ] Admin can record each check; Teachers, QCs and Coordinators can't write them (SQL check).
  - [ ] Demo people have complete checks except one demo Teacher with no training.

### B-029 (R1-29) No team placement without completed checks
- Source: G9 (part 2). Priority P1. Size S. Depends on B-028. Status: **todo**.
- Acceptance:
  - [ ] SQL: `admin_update_team`, new team creation and `confirm_allotment` refuse a Teacher or QC with any missing or expired check, with "Ustadh X has not finished safeguarding training" (names the missing check).
  - [ ] Admin dashboard lists checks expiring within 30 days.

### B-030 (R1-30) Deactivate a staff member
- Source: G20 (part 1). Priority P1 (former staff keep access to children's data). Size M. Status: **todo**.
- Files: new edge function (Supabase Auth ban, delete device tokens), Admin → Staff → **Deactivate**, replacement picker per team using the B-005 gender rule.
- Acceptance:
  - [ ] After deactivation the person can't sign in, and a direct query with their old token returns no rows (SQL: `profiles.active = false` is checked in the access helpers).
  - [ ] Deactivation can't finish until every team they are on has a replacement of the right gender.
  - [ ] Future classes move to the replacement (with B-015, past classes stay theirs); families get a notice.

### B-031 (R1-31) A reason is required when attendance differs from the join record
- Source: business risk R1 (second part), docs/03 "with a reason". Priority P2. Size S. Status: **todo**.
- Acceptance:
  - [ ] SQL: `mark_attendance` / `record_attendance` setting present with no `check_in` (or absent with one) without a reason raises an error; with a reason it stores it.
  - [ ] The QC sheet asks for the reason in that case.
  - [ ] B-012's list shows the reason.

### B-032 (R1-32) Coordinator spot-check list
- Source: business risk R1 (third part). Priority P3. Size S. Status: **todo**.
- Acceptance:
  - [ ] Each month the Coordinator sees 5 random past classes per team to check, and can mark each "checked, fine" or "raise with QC".

### B-033 (R1-33) Account deletion keeps what the academy must keep
- Source: G12 (part 1), R4. Priority P1 (law). Size M. Status: **todo**.
- Files: new migration (`erase_parent` anonymises instead of cascading: names, DOB and chat text removed; families, payments and invoices kept under the family id with no personal data; attendance totals kept; safeguarding concerns kept), `delete-account` function, `audit_log` entry.
- Acceptance:
  - [ ] SQL: after erase, no row in any table holds the parent's or learners' names, email, phone, DOB or chat text; payment rows and attendance counts remain; safeguarding concerns remain.
  - [ ] The run is logged in `audit_log`.
  - [ ] Demo and database: the Delete account screen lists what is kept and why before the confirm.

### B-034 (R1-34) Deletion takes effect at the end of the paid period
- Source: G12 (part 2). Priority P2. Size S. Depends on B-016 and B-033. Status: **todo**.
- Acceptance:
  - [ ] Delete account cancels the subscription at period end and schedules the erase for then (or at once, with the B-021 refund rule); the job runs within 30 days (SQL check of the scheduled job).

### B-035 (R1-35) Staff leave requests and Coordinator approval
- Source: G10 (part 1). Priority P1 (operations). Size M. Status: **todo**.
- Acceptance:
  - [ ] Teacher and QC: **Request leave** (dates, reason); Coordinator approves or declines; both see the status (demo and database).
  - [ ] SQL: only the person and the office see a leave request.

### B-036 (R1-36) Cover for a class
- Source: G10 (part 2). Priority P1. Size M. Depends on B-035 and B-015. Status: **todo**.
- Acceptance:
  - [ ] Coordinator **Cover** screen lists classes affected by approved leave and lets them assign a cover Teacher or QC per class, with the same gender rule (B-005).
  - [ ] SQL: the cover person can see and run that class only; payroll credits them for it (with B-015).

### B-037 (R1-37) Academy-side cancellation gives a makeup credit
- Source: G10 (part 3), docs/03 table. Priority P1 (money, trust). Size S. Status: **todo**.
- Acceptance:
  - [ ] Office **Cancel by academy** on a class creates a `makeup_credits` row with reason `academy`, expiring in 7 days, and a notice to the family (SQL check).
  - [ ] A class still Not started 20 minutes after its start is marked missed by the academy with the same credit (job, SQL check).

### B-038 (R1-38) Teacher not joined alerts
- Source: G10 (part 4), docs/03 table ("Start class warns Teacher has not joined"). Priority P2. Size S. Status: **todo**.
- Acceptance:
  - [ ] No Teacher `check_in` 10 minutes after the start sends a Coordinator alert (SQL check of the job).
  - [ ] Start class shows "Your Teacher has not joined yet" when there is no Teacher check-in.

### B-039 (R1-39) Makeup credits expire sensibly and parents book them
- Source: G11. Priority P2. Size M. Status: **todo**.
- Acceptance:
  - [ ] SQL: a parent cancelling a 2 January class on 30 December gets a credit that expires at the end of January; academy credits expire after 7 days.
  - [ ] Parent Account shows "Makeup classes to book", picks from `available_slots`, confirms; a learner can't be booked into two classes at once (SQL).
  - [ ] The family, learner and team are notified when it is booked.
  - [ ] Coordinator sees credits expiring within 3 days.

### B-040 (R1-40) Prices with VAT and tax settings
- Source: G13. Priority P2 (UK VAT applies above £90k turnover; not needed on day one). Size M. Status: **todo**. The "Stripe Tax on" option is **rejected**: Stripe Tax has to be turned on in the Stripe account, which we do not control; build a manual rate per currency.
- Acceptance:
  - [ ] Admin Settings per currency: "prices include tax" yes/no and a tax rate.
  - [ ] Quote and Billing card show subtotal, tax and total (pricing test matches SQL).
  - [ ] Admin Finance shows 12-month revenue per country against UK £90k and CA C$30k, and flags IE "from the first sale".

### B-041 (R1-41) Holidays screen
- Source: G15 (part 1). Priority P2, but needed before Ramadan (about 8 February 2027). Size M. Status: **todo**.
- Acceptance:
  - [ ] Admin → Settings → **Holidays**: add or remove a dated, named holiday (writes `academy_holidays`).
  - [ ] SQL: adding a date with classes already generated cancels them, notifies families and teams, and gives a makeup credit or a next-invoice credit as the Admin chose.

### B-042 (R1-42) Ramadan period
- Source: G15 (part 2). Priority P2. Size S. Status: **todo**.
- Acceptance:
  - [ ] Admin sets a Ramadan start and end; time changes inside it don't count towards the 2 a month (SQL check); learner and parent see a "Ramadan timetable" note.

### B-043 (R1-43) Prayer blocks and clock-change clash check
- Source: G16. Priority P2. Size M. Status: **todo**.
- Acceptance:
  - [ ] Admin sets prayer blocks per month in Pakistan time; `available_slots` and `suggest_teams` skip them (SQL check).
  - [ ] A job 14 days before each clock change lists teams whose classes will overlap or hit a prayer block and alerts the Coordinator (SQL test with a 2027 UK and US date).

### B-044 (R1-44) Pause for travel
- Source: G17. Priority P2. Size M. Status: **todo**.
- Acceptance:
  - [ ] Account → **Pause classes**: start and end date, up to the yearly limit set by Admin (default 30 days); shows whether the slot is held and the hold fee.
  - [ ] SQL: classes in the window are cancelled with no credit and resume after; the Coordinator sees paused families and return dates.
  - [ ] Stripe pause collection or hold fee via the sync function (B-024).

### B-045 (R1-45) Chargebacks
- Source: G18. Priority P2. Size M. Status: **todo**.
- Acceptance:
  - [ ] `stripe-webhook` handles `charge.dispute.created`: family marked Disputed, classes paused, Admin alerted (function test with a sample event).
  - [ ] Admin → family → **Evidence pack** PDF: consents, express start choice, classes with attendance and join times, daily reports sent.

### B-046 (R1-46) Allotment queue ageing and Offer another time
- Source: G19 (part 1). Priority P2. Size S. Status: **todo**.
- Acceptance:
  - [ ] Queue shows days waiting, amber after 3 days, red after 7 (demo and database).
  - [ ] **Offer another time** sends the parent up to 3 free times; the parent accepts one in the app, which moves the preferred slot.

### B-047 (R1-47) Shift fullness and hiring list
- Source: G19 (part 2). Priority P3. Size S. Status: **todo**.
- Acceptance:
  - [ ] Slots tab shows percent full per shift and gender and alerts at 90%; a "Hiring needed" list counts waiting learners by shift and gender.

### B-048 (R1-48) QC rates the Teacher in the weekly report
- Source: G21 (part 1). Priority P2. Size S. Status: **todo**.
- Acceptance:
  - [ ] Weekly report has 1 to 5 ratings for punctuality, teaching and manner plus a note, saved to `teacher_reviews`; the Teacher can't read other Teachers' reviews (SQL).

### B-049 (R1-49) Teacher scorecard and probation review
- Source: G21 (part 2). Priority P2. Size M. Depends on B-048 and B-028. Status: **todo**.
- Acceptance:
  - [ ] Admin → Quality → **Teachers**: on-time joins, average QC rating, complaints, shown red or green against the docs/03 targets.
  - [ ] At 3 months, a probation review shows the data with Pass / Extend / End.

### B-050 (R1-50) Mark course complete
- Source: G22. Priority P3. Size M. Status: **todo**.
- Acceptance:
  - [ ] QC **Mark course complete** records the date, updates `students.course` and `level` to the suggested next course, notifies the family, and the learner app shows the milestone; certificate PDF can be shared.

### B-051 (R1-51) Late means 10 minutes
- Source: docs/03 table, Decision D3. Priority P2. Size S. Status: **todo**.
- Acceptance:
  - [ ] New migration sets `late_after_minutes` to 10; `seed.sql` matches; a check-in at +11 minutes counts as late (SQL).

### B-052 (R1-52) Daily report overdue after 2 hours
- Source: docs/03 table, Decision D4. Priority P2. Size S. Status: **todo**.
- Acceptance:
  - [ ] The setting defaults to 2 hours; the office monitor and QC scorecard use it (SQL check on a report sent at +3 hours counts as late).

### B-053 (R1-53) Join class says why it can't open
- Source: R1-QA-12. Priority P2. Size S. Status: **todo**.
- Files: `app/lib/shared/join_class.dart`, test.
- Acceptance:
  - [ ] Paused family: "Classes are paused until the payment clears" with a link to Billing.
  - [ ] Cancelled class: "This class was cancelled." Ended class: "This class has ended."
  - [ ] "Will be started soon" only for a scheduled class not yet started; widget test covers all four.

### B-054 (R1-54) Month and week boundaries in the family's local time
- Source: R1-QA-13. Priority P2. Size M. Status: **todo**.
- Files: `reports_repository.dart`, `team_attendance_screen.dart`, `qc_repository.dart` (`mondayOf`), server `attendance_locked`, `attendance_month_status`, `weekly_report_stats`.
- Acceptance:
  - [ ] SQL and Dart tests: a Toronto class at 19:30 local on 30 November counts in November's sheet and payroll month; a Sunday-evening class in Los Angeles counts in that week.
  - [ ] Learner Home "this month" and the QC sheet give the same number.

### B-055 (R1-55) Update docs/03 to match decisions
- Source: docs/03 table (monthly report date, child logins), R3, Decision D1. Priority P3. Size S. Owner: business-consultant. Status: **todo**.
- Acceptance:
  - [ ] docs/03 says monthly reports are built on the 1st, learner logins exist with the R3 controls, and a female team is recommended and must be chosen (D1).

### B-056 (R1-56) Class times stay local for every family zone
- Source: R1-QA-14. Priority P2. Size M. Status: **todo**.
- Acceptance:
  - [ ] `confirm_allotment` uses the family's time zone; SQL test: a Regina (no DST) family's class stays at the same local time across the March and November changes.

### B-057 (R1-57) Learner chat controls for under-13s
- Source: R3. Priority P2 (safeguarding). Size S. Depends on B-010. Status: **todo**.
- Acceptance:
  - [ ] A learner under 13 has no chat unless the parent turns it on in Account (SQL: chat insert by such a learner is refused).
  - [ ] A learner login can only be created when the parent's consent is recorded.

### B-058 (R1-58) Audit log screen
- Source: R7. Priority P2. Size S. Status: **todo**.
- Acceptance:
  - [ ] Admin → **Audit log**: who, what, before and after, when; filter by person and kind; only Admin can read (SQL).

### B-059 (R1-59) Privacy notice and retention links
- Source: R8, README next step 2. Priority P2. Size S. Status: **todo**. Writing the DPIA, privacy notice and retention policy text is **rejected for the dev team**: it is legal content the owner must supply; this item only links it.
- Acceptance:
  - [ ] Sign-up and Account link to the privacy notice and retention policy URLs (from `app_settings`); the version shown matches `policy_version` (B-010).

### B-060 (R1-60) Store each QC's Workspace email
- Source: R2. Priority P3. Size S. Status: **todo**. Enforcing Workspace host controls and "domain users only" is **rejected**: it needs a Google Workspace admin account we do not have and is set outside the app.
- Acceptance:
  - [ ] Admin can set a QC's academy Google email; Start class shows "Start the meeting from {email}".

### B-061 (R1-61) Saved sign-in rereads the role
- Source: R1-QA-16. Priority P3. Size S. Status: **todo**.
- Acceptance:
  - [ ] On start, the app rereads role and onboarding state from `profiles` before routing; test with a saved role that differs from the server's.

### B-062 (R1-62) Homework tab shows all homework
- Source: R1-QA-17. Priority P3. Size S. Status: **todo**.
- Acceptance:
  - [ ] Homework and "All my lessons and reports" page back past 30 days (load more); test with a 45-day-old homework.

### B-063 (R1-63) Demo and server demo use the same class times
- Source: R1-QA-15 (remaining part after B-001). Priority P3. Size S. Status: **todo**.
- Acceptance:
  - [ ] `demo_people.sql` and the app demo describe the same weekly pattern (documented in one place), and `demo_people_check.sql` passes.

### B-064 (R1-64) Small fixes from QA
- Source: R1-QA-18. Priority P3. Size S. Status: **todo**.
- Acceptance:
  - [ ] `delete-account` tells a learner "Ask your parent to delete the account" instead of the staff message.
  - [ ] Learner sign-in locks for 15 minutes after 5 wrong PINs (function test).
  - [ ] A level-1 complaint for a learner with no active enrollment notifies the Coordinator (SQL).
  - [ ] PDFs embed a Unicode font with Arabic; the "Helvetica has no Unicode support" log is gone from the test output.

### B-065 (R1-65) Tests for edge functions
- Source: QA "untested areas". Priority P3. Size M. Status: **todo**.
- Acceptance:
  - [ ] Deno tests for `stripe-webhook` (sample events), `learner-login`, `delete-account` and `invite-staff`, run in CI.

---

## Rejected

| Id / source | Reason |
|---|---|
| B-019 (G5 email part) | Needs an email provider account and verified domain we do not have. Reopen when provided. B-018 covers the notices in the app. |
| B-040, Stripe Tax option (G13) | Needs Stripe Tax turned on in the Stripe account, outside our control. Manual rate built instead. |
| B-059, writing DPIA and privacy text (R8) | Legal content for the owner, not code. We build the links. |
| B-060, Workspace enforcement (R2) | Needs a Google Workspace admin account we do not have; set outside the app. |
| R4 (deletion evidence) | Duplicate of G12 (B-033, B-034). |
| R5 (Stripe price drift) | Duplicate of G7 (B-024). |
| R6 (store billing rules) | Covered by B-008: recordings are off and not sold. Reopen when recordings are built. |
| docs/03 table rows for G10, G11, G14, G15, G17, G5, G1/G4, R1, renewal on the 1st | Duplicates of the items already listed (B-037/B-038, B-039, B-011, B-041, B-044, B-016 to B-018, B-008/B-010, B-012/B-031, B-024). |
| Recording feature itself (README next step 1) | Not in the review as a gap to build now; out of scope until the business decides to build recordings. |

### B-066 (R1-66) · P2 · M — Self-hosted LiveKit as the default video
Source: owner discussion on free video calls (round 1).
Why: Google Meet on QCs' personal accounts gives no join/leave evidence, no recordings and weak safeguarding. LiveKit (already built) can run on one small server at no per-minute cost.
Files: README.md, docs/RELEASE.md, a new docs/video_self_host.md, admin settings screen.
Acceptance:
- [ ] docs/video_self_host.md: step-by-step LiveKit server on one VPS (Docker, TLS, TURN), secrets for the Supabase functions, webhook URL.
- [ ] Admin Settings explains Meet vs in-app video and shows whether LiveKit secrets are set before allowing the switch.
- [ ] Meet stays the default until the Admin switches.

### B-067 (R1-67) · P1 · M · VERIFIED (QA r2) — Google Meet and in-app video (LiveKit), each switchable by the Admin  ← OWNER REQUEST, this round
Source: owner request, round 1 ("both functionality should be there; Admin can turn on/off or select between both").
Today: one global `video_provider` setting, Meet or LiveKit, nothing in between.
Design:
- Settings: `video_meet_enabled` (bool, default true), `video_livekit_enabled` (bool, default false), `video_default` ('google_meet' | 'livekit'). At least one must stay on; the default must be an enabled one (enforced in a security-definer `admin_set_video_options` RPC, office/admin only). Migrate the old `video_provider` value into these; keep `private.video_provider()` returning the default for old callers.
- Per class: `class_sessions.video_provider` (nullable). Effective provider = the class's own value if that provider is still enabled, else the default. Helper `private.class_provider(session)`.
- Start class (QC sheet): when both are on, two buttons: "Start on Google Meet" (existing flow, `set_class_link` stamps google_meet) and "Start in-app video" (new RPC `start_in_app_class(p_session_id)`: QC of the class or office; stamps livekit, sets status live, notifies Teacher, learner, parent like set_class_link). When only one is on, only that one is shown. Meet links screen hidden when Meet is off.
- `class_join_info` returns the effective provider; can_join for livekit = from 10 min before start (or once started in-app); for Meet = link present. The `livekit-token` function keeps refusing non-livekit classes. `mark_no_shows` only touches livekit classes.
- Join class (Teacher, learner, parent, office observer) opens Meet or the in-app room per class.
- Admin Settings "How classes run": two switches (Google Meet / In-app video), a "Default for new classes" choice shown when both are on, plain explanation of each (Meet: QC pastes link, attendance by hand; in-app: automatic attendance from join/leave). If in-app video is turned on, show a "Check in-app video" button that calls `livekit-token` with `{check: true}` → returns `{configured: bool}` (whether LIVEKIT_URL/KEY/SECRET are set; never returns secrets), and warn if not configured.
- Demo mode: same switches stored in the demo admin settings; the in-app room in demo shows a working placeholder room (participants list, leave button) and records joins as attendance so the flow can be tried without a server.
Acceptance:
- [x] SQL check: Admin can set each combination; turning both off and a disabled default are refused; non-office refused.
- [x] SQL check: with both on, a QC can start one class on Meet and another in-app; class_join_info returns the right provider for each; livekit-token rule (provider must be livekit) holds; mark_no_shows skips Meet classes.
- [x] Flutter test: Admin switches → QC Start sheet shows only Meet / only in-app / both; learner Join opens Meet URL vs in-app room accordingly.
- [x] README and docs/RELEASE.md updated; dist/rattil_database.sql rebuilt; db_checks.sh + CI run the new check.

### B-068 (R1-68) · P1 · L · DONE (QA r2 reopen fixed: probe HOLES 20-29 closed, app/test/qa_verify_r2_test.dart passes, one switch per scholar feature; see dev_log "QA verify round 2 fixes") — Admin "Modules & permissions": switch every module on/off globally, per role, and per person  ← OWNER REQUEST, this round (after B-067)
Source: owner request, round 1 ("Admin can fully customize every module with toggles for each staff member, learner, teacher or parent; everything customizable through Admin").
Model:
- `public.modules` catalogue (key, name, description, roles it applies to, default_on, locked boolean). Locked = safety-critical and cannot be turned off (e.g. sign-in, safeguarding "Report a concern", consent, account deletion/data export, billing records). Seed it.
- `public.module_settings` rows: (module_key, scope 'global'|'role'|'person', role nullable, person_id nullable, enabled bool, updated_by, updated_at). Resolution order: person → role → global → catalogue default. Locked modules always on.
- `private.module_on(p_user uuid, p_key text) returns boolean` (security definer) and `public.my_modules()` returning the resolved map for the caller (the app loads it at sign-in and on realtime change).
- Admin RPCs `admin_set_module(key, scope, role, person_id, enabled)` and `admin_clear_module_override(...)`, office=Admin only (Coordinator read-only), audited in the existing audit/activity log if one exists, else a `module_audit` table. Direct table writes denied by RLS.
- Server enforcement: every RPC behind a module refuses with errcode 42501 "This feature is turned off for your account" when `module_on(auth.uid(), key)` is false (chat send, change-time/cancel requests, homework done, complaints create, makeup booking, video providers, learner app sign-in, Teacher remarks, QC weekly reports, payroll view for staff, etc.).
Modules (initial catalogue, grouped by role tab/feature):
- Parent: Home, Timetable, Reports, Messages, Requests (change time, cancel class — separately), Complaints, Account/Billing, Add learner, Learner app access (create PIN logins).
- Learner: Home, Homework (incl. "I've done it"), Progress, Timetable, Messages.
- Teacher: Today, Accept classes, Remarks, Students, Pay, Messages (to parent / to learner separately).
- QC: Today, Timetable, Meet links, Assessments, Daily reports, Weekly reports, Complaints, Team attendance, Messages.
- Coordinator: Allotment, Classes monitor, Requests, Complaints.
- Video: Google Meet, In-app video (B-067's switches become rows in this table; per-person/per-team override lets one family or one team use the other provider).
- Notifications: push, class reminders.
App:
- Role shells build their tabs from `my_modules()`; hidden modules also hide their buttons/cards elsewhere (e.g. Requests buttons on Timetable, Message buttons on reports). A refused RPC shows the friendly message.
- Admin tab "Modules": list by role with a global switch and a per-role switch for each module, lock icon on locked ones; search box.
- Person detail screens (Staff member, Family/parent, Learner, Teacher, QC): a "Modules for this person" section showing each module's effective state and where it comes from ("from role", "from global", "set for this person"), with a three-way control: Inherit / On / Off.
- Demo mode: same model in a static demo store with resetForTests; all demo repositories respect it.
Acceptance:
- [ ] SQL check: resolution order (person beats role beats global beats default); locked modules can't be turned off; non-Admin can't change settings (Coordinator read-only); direct writes refused; at least 5 representative RPCs refuse when their module is off and work when back on.
- [ ] Flutter tests: Admin turns "Messages" off for Learners → learner has no Messages tab; turns it on for one learner (person override) → that learner has it, another doesn't; Teacher "Pay" off for one Teacher only; a parent with "Requests" off sees no change-time buttons; locked module shows no switch.
- [ ] Fits 360x780; README section "Modules & permissions"; dist SQL rebuilt; db_checks.sh and CI run the new check.

### B-069 (R2-1) · P1 · L · DONE (merged round 1) — Free "Read" side: Quran and Adhkar for anyone who signs up, with Enroll  ← OWNER REQUEST
Source: owner request, round 1 ("a login side for Quran, Adhkar, so anyone can read Quran if they log in and wants to learn Quran; they can enroll also").
- New role `reader` (free account, email + password, also Google sign-in if already supported). Sign-up from the login screen: "Read Quran free". No payment, no team.
- Reader home tabs: **Quran**, **Adhkar**, **Learn with a teacher** (Enroll), **Account**. Existing roles (parent, learner, staff) also get Quran and Adhkar as tabs/screens, each a module in B-068 (`read_quran`, `read_adhkar`, `donations`).
- Quran: 114 surahs list (Arabic + English name, ayah count, Makki/Madani), juz list, surah reader (Uthmani script, ayah numbers, optional English translation toggle, font size), search by surah name/number, continue reading (last position), bookmarks. Works offline (bundled asset).
- Text sources (MUST be verbatim, licensed, attributed): Arabic Uthmani text from the Tanzil project (tanzil.net terms: no changes, credit Tanzil with a link). Fetch from an allowed host (an npm package or GitHub mirror that redistributes Tanzil text unchanged), record the source, version and SHA-256 in `app/assets/quran/SOURCE.md`, and a test asserting 114 surahs and 6236 ayahs and spot-check known ayahs (1:1, 2:255, 112:1-4). English translation only if public-domain or clearly licensed for redistribution (e.g. Pickthall 1930); otherwise ship Arabic only and say so. Font: Amiri Quran (SIL OFL) bundled; licence file included.
- Adhkar: morning, evening, after prayer, before sleep, waking, entering/leaving home, travel. Each: Arabic, transliteration, English meaning, repeat count with a tap counter, and the hadith source. Content from an openly licensed dataset (Hisn al-Muslim based) with source recorded in `app/assets/adhkar/SOURCE.md`. NEVER hand-type or generate Arabic religious text. An Admin flag `content_reviewed_by` / date must be set by a qualified Teacher before the Read side is turned on in production; until then the module is off by default outside demo.
- Enroll: "Learn with a teacher" explains courses and prices (from plans) and offers "Enroll my children" or "Enroll myself (adult)"; both run the existing parent onboarding, upgrading the reader account to parent (adult learner = parent account with one learner who is themselves, if onboarding already supports adults; else record a gap). Reading progress and bookmarks are kept.
- Database: role `reader` in role checks; `reader_bookmarks` (user_id, surah, ayah, created_at) and `reader_progress` (user_id, surah, ayah, updated_at) with RLS owner-only; RPC `become_parent()` for the upgrade; readers see no family/class/staff data (rls_check must prove it). Demo: a demo reader account (reader@rattil.demo / Rattil@123).
Acceptance:
- [ ] Asset tests (counts, spot checks, checksum matches SOURCE.md); licence/attribution shown on an "About the text" screen.
- [ ] SQL: reader can read/write only own bookmarks/progress; sees nothing else; become_parent works once.
- [ ] Flutter: sign up as reader → open Al-Fatiha → bookmark → reopen app continues; Adhkar counter; Enroll → onboarding → becomes parent and keeps bookmarks. 360x780.

### B-070 (R2-2) · P1 · M · DONE (merged round 1) — Donations module  ← OWNER REQUEST
Source: owner request, round 1 ("there should be a donation module also").
- Module `donations` (B-068), off by default; Admin turns it on and manages **causes** (name, description, optional target and currency, active, sort) e.g. "Sponsor a learner", "General Sadaqah", "Zakat".
- Anyone signed in (reader, parent, learner's parent, staff) sees **Donate**: pick a cause, amount presets + custom, currency per market (GBP/EUR/USD/CAD), one-off or monthly, optional anonymous and message. Payment through Stripe Checkout (new Edge Function `create-donation`, mode payment or subscription), confirmed by the existing `stripe-webhook` (new event branch) — never trust the client.
- `donations` table (donor, cause, amount, currency, recurring, stripe ids, status, anonymous, message), RLS: donor sees own; Admin sees all; no direct writes. Donor sees "My donations" with receipts (PDF via existing pdf package). Admin: totals by cause/month, export CSV, progress toward targets.
- Zakat: only shown if Admin ticks "We can accept Zakat" with a policy text; Zakat funds tracked separately and reported separately.
- UK Gift Aid / tax receipts: OFF and hidden unless Admin enters a registered charity number; no Gift Aid claim logic this round (record as a gap). Receipts say "Not tax deductible" unless a charity number is set.
- Demo: fake checkout that marks paid; Admin causes seeded.
Acceptance:
- [ ] SQL: donor isolation, Admin-only causes management, webhook-only status change, Zakat ledger separate.
- [ ] Flutter: Admin turns donations on and adds a cause → parent donates £10 one-off in demo → appears in My donations and Admin totals; module off → Donate hidden and RPC refuses.

### B-071 (R2-3) · P1 · L · VERIFIED (QA r2; new findings QA-R2-06, -07, -09) — Scholars: "Ask a scholar" and "Book a call with a scholar"  ← OWNER REQUEST (after B-067 video switches)
Source: owner request, round 1 ("schedule a call with scholar or ask scholar").
- New staff role `scholar` (Admin creates them via invite-staff, like Teacher/QC; profile: name, gender, languages, specialities, short bio, photo optional).
- **Ask a scholar**: any signed-in user (reader, parent, adult learner) submits a question (category: Quran/Tajweed, Salah, Fasting, Zakat, Family, Other; text ≤ 2000 chars; "keep my name private" option). Admin/Coordinator or a lead scholar assigns it (or scholars pick from a queue). Scholar answers; asker is notified and can ask one follow-up. Optional "publish anonymised" → Admin approves → appears in a public **Q&A library** (searchable by category). Disclaimer on every answer: general guidance, not a formal fatwa for complex personal matters. Learners under 18 can't ask directly; their parent asks.
- **Book a call**: scholars set weekly availability (time zone aware, Pakistan/UK etc.) and slot length (15/30 min); users pick a slot in their own time zone; booking confirmation, reminder 15 min before, reschedule/cancel up to N hours (Admin setting). The call uses the B-067 video system: per-call provider follows Admin settings (Meet link pasted by the scholar, or in-app LiveKit room). Price: free by default; Admin can set a price per call per currency (paid via Stripe Checkout, confirmed by webhook) — paid calls can follow in a later round if large.
- Safeguarding: under-18 calls must be booked by the parent and the parent must be present (shown on booking); female askers can request a female scholar; calls are not recorded unless both agree (recording is off until recordings are built); "Report a concern" available after every call.
- Admin: scholars list, questions queue (unanswered/overdue, Admin setting for answer due hours), bookings, publish approvals; modules `ask_scholar`, `book_scholar`, `qa_library` (B-068).
- DB: `scholar_profiles`, `scholar_availability`, `scholar_questions`, `scholar_answers`, `scholar_bookings`; RLS: asker sees own, assigned scholar sees assigned, Admin all, public sees only approved anonymised Q&A; all writes via RPCs; slot double-booking prevented by an exclusion constraint.
- Demo: demo scholar `scholar@rattil.demo` / Rattil@123 (Shaykh Hamza), a few answered Q&A, open availability.
Acceptance:
- [x] SQL: isolation, no double booking, under-18 rules, publish-only-after-approval.
- [x] Flutter: reader asks → scholar answers → reader notified and sees answer; reader books a slot in their time zone → scholar sees booking → Join works with Meet and with in-app per Admin setting; 360x780.
Done: paid calls (Stripe) not built yet; booking is refused while a price is set. See dev_log.

## From QA verify, round 1 (docs/team/qa_verify_r1.md)
### B-072 · P1 · S · VERIFIED (QA r2) — Free reader accounts can be deleted (QV-01)
Readers get "Delete my account" in Account; delete-account Edge Function accepts readers (deletes bookmarks/progress, keeps donation records as required for accounting, anonymised). GDPR erasure and store rules. Test + SQL check.
### B-073 · P1 · S · VERIFIED (QA r2) — dist/rattil_database.sql runs as one transaction (QV-11)
Fix "unsafe use of new value" (enum value added and used in the same transaction): split enum additions so the one-file install works pasted into the Supabase SQL editor; CI runs the dist file with `psql --single-transaction`.
### B-074 · P2 · S — Add supabase/tests/qa_verify_r1_probe.sql to db_checks.sh and CI (after donations).
### B-075 · P2 · M — Donation refunds recorded for one-off and monthly gifts (QV-02); donors stop a monthly gift in-app (QV-04).
### B-076 · P2 · S — Basmala display vs recitation decision for the content reviewer (QV-03); flag in Admin review card.
### B-077 · P3 · S — QV-05 currency default by market, QV-06 CSV formula escaping, QV-07 data export includes gifts and reading data, QV-08 use app clock, QV-09 parent can still open Read side, QV-10 receipt fonts for € and Arabic.

### B-078 · P1 · L · DONE (QA r2 PARTIAL fixed: hub, Search and Pages follow the person's modules; sections are B-068 modules; a guest's notes, bookmarks and place move into the account at sign-in) (translations, 99 Names, Hadith pending licensed sources; prayer notifications next) — Public Islamic companion (feature set like the big Pakistani Islamic apps, Rattil's own design)  ← OWNER REQUEST
Source: owner asked for "an exact copy of Islam 360". We do NOT copy any other app's name, branding, layout, artwork, or its own translations/tafsir/audio. We build the same kind of features in Rattil's design with content we are licensed to use.
Access: open without login (guest) from the first screen ("Explore Islam free"); signing in (free reader account, B-069) adds sync of bookmarks, notes and progress. Each section is a module (B-068) the Admin can switch off.
Sections:
1. **Quran** (extends B-069): surah/juz/page/hizb navigation, search Arabic text and surah names, tap ayah → copy/share/bookmark/note, translations panel supporting multiple languages (Urdu and English first) — ship only translations whose licence allows redistribution, record each in SOURCE.md; reading themes (light/sepia/dark), font size, last-read sync.
2. **Listen**: reciter choice (B-069 sources), whole surah playback, repeat range, sleep timer.
3. **Prayer times**: computed on the phone with the `adhan` Dart package (MIT) — location (GPS or chosen city), calculation method (Karachi default for PK, MWL/ISNA/Umm al-Qura/Moonsighting selectable), Hanafi/Shafi Asr, high-latitude rule (important for UK/IE/CA), next-prayer countdown, optional local notifications for each prayer. No network needed.
4. **Qibla**: bearing to the Kaaba computed from location; compass via a maintained sensor package; calibration hint; works offline.
5. **Hijri calendar**: today's Hijri date (with Admin ±1/2 day adjustment for local moon sighting), month view, key Islamic dates (Ramadan, Eid, Ashura, etc.).
6. **Hadith**: collections browser (Bukhari, Muslim, Abu Dawud, Tirmidhi, Nasai, Ibn Majah) with Arabic + English/Urdu, search, bookmarks — ONLY from an openly licensed dataset with source recorded; if none is licensed for redistribution, build the screens and data format and show "coming soon" (same rule as Adhkar).
7. **Duas & Adhkar** (B-069) + **Tasbeeh** (B-069).
8. **99 Names of Allah**: Arabic, transliteration, meaning — from a licensed dataset.
9. **Zakat calculator**: cash, gold, silver, business assets, debts; nisab by gold or silver with Admin-set prices per currency; disclaimer + "Ask a scholar" link (B-071).
10. **Learn with Rattil** banner on every section → enroll (B-069), and **Donate** (B-070) when on.
Rules: never hand-type or generate religious text; all Arabic/translations from verifiable licensed sources with checksums and spot-check tests; Admin "content reviewed" gate (B-069) covers Quran translations, Hadith, Duas, Names before production. Location stays on the phone (privacy notice).
Acceptance:
- [ ] Guest can open every section without an account; sign-in syncs bookmarks.
- [ ] Prayer-time tests against known reference values for London, Dublin, Toronto, New York, Karachi on fixed dates (tolerance ±2 min); high-latitude rule tested for Dublin in June.
- [ ] Qibla bearing tests for the same cities (±0.5°).
- [ ] Hijri conversion tests on known dates; Zakat calculator tests.
- [ ] Asset tests for every dataset shipped (counts, checksums, licences listed on an "About the content" screen).
- [ ] 360x780, works offline except audio.

## From QA verify, round 2 (docs/team/qa_verify_r2.md)
### B-079 · P1 · S · DONE — No function open to signed-out callers through PUBLIC (QA-R2-08)
Revoke execute from public and anon on the 27 functions that only revoked from anon (including `pause_overdue_families()`), grant to authenticated and service_role. `companion_settings()` stays the one anon function. rls_check.sql fails on any other function anon can run; the r2 probe (HOLE 30) checks it too.
### B-080 · P2 · S · DONE — A switched-off scholar loses questions and calls; their work goes back (QA-R2-06)
No questions or calls visible once inactive; unanswered questions back to the queue, booked calls cancelled with a notice to the caller (their time zone) and the Admin.
### B-081 · P2 · S · DONE — Scholar calls follow per-person video settings (QA-R2-07)
A way is used only if the caller's and the scholar's video modules allow it (global switches decide if none would be left). The scholar's buttons follow each call.
### B-082 · P3 · S · DONE — Scholar P3s (QA-R2-09, -10, -12, -13, -14, -15)
README merge break and scholar visibility text; cancel notices in each person's time zone; a deleted caller's booking tells the scholar and frees the slot; demo notes forgotten on deletion; notes use the app clock. QA-R2-09 (18+ is a tick box) recorded as a known limit in the README, not changed. QA-R2-11 (reviewer name in `companion_settings()`) and QA-R2-16 (reference independence) left for the owner / QA.
