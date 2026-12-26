# QA verify, round 4: after the merge round (welcome and free side, Prayer and Dhikr spaces, Quran, Donations v2, staff and Office redesign, B-026)

QA engineer, 2026-12-24, worktree `/home/user/rattil-ui` at HEAD b4dd0dd (95398a6 plus the phone checklist; no app code changed since 95398a6). Nothing committed.

**Summary: `flutter analyze` clean; 606/606 Flutter tests pass at real time and at `RATTIL_TEST_CLOCK=2027-03-28T00:59:00Z`; DB checks 30/30 PASSED + `ONE-FILE INSTALL PASSED (66 tables)` + `DB CHECKS OK` (run twice, 17:55 and 18:11 UTC). Findings: 0 P0, 3 P1, 5 P2, 5 P3. New probes: `app/test/qa_verify_r4_test.dart` (1 failing by design, 2 passing) and `supabase/tests/qa_verify_r4_probe.sql` (fails with 3 holes by design).**

## Checks run

| Check | Result |
|---|---|
| `flutter analyze` | No issues |
| `flutter test` in batches of 10 files, `-j 1`, real clock | 606 passed (53 + 112 + 110 + 100 + 108 + 123) |
| Same at `--dart-define=RATTIL_TEST_CLOCK=2027-03-28T00:59:00Z` | 606 passed |
| `bash docs/team/db_checks.sh` (with `RATTIL_CI_DB`) | 30 checks PASSED, `ONE-FILE INSTALL PASSED (66 tables)`, `DB CHECKS OK`, both runs |
| RPC names: every `.rpc('…')` in `app/lib` (120 names) against the last `create`/`drop function` in the migrations | all exist, none dropped |
| RPC parameters: keys sent by the app against the function arguments | all match (one false alarm in `core/push.dart:73`) |
| Tables: every `.from('…')` (43 names) | all exist |
| RLS: tables without RLS; security-definer functions that `anon` can run; rows `anon` can read; rows an anonymous (guest donor) login can read | none without RLS; `private` schema has no `anon` usage, so the listed private helpers cannot be called; the only public definer functions open to `anon` are `scholar_settings`, `companion_settings`, `guest_scholars`, `guest_scholar_slots`, `donation_catalog` (meant for guests, no private data); `anon` reads 0 rows anywhere; an anonymous login reads only `slot_options` and `donation_causes` besides the open lookup tables |
| Leftovers: `HadithScreen`, `scholar_call_concerns`, old Qibla tile | `HadithScreen` gone; `scholar_call_concerns` only in its original migration and in the check that it is dropped; **old companion hub with its Qibla tile still reachable** (QA-R4-07) |
| New `app/test/qa_verify_r4_test.dart` | 2 passed (welcome and guest side fit 360 x 780 at text scale 1.0 and 1.3), **1 failing by design** (QA-R4-05). Not part of the 606 above |
| New `supabase/tests/qa_verify_r4_probe.sql` | **fails with 3 holes by design** (QA-R4-02). Not in `db_checks.sh`. Run it on the `ci` database that `db_checks.sh` leaves: `psql -h /var/tmp/rattilpg -p 54329 -U postgres -d ci -f supabase/tests/qa_verify_r4_probe.sql` |

## P0: blocks launch

None found.

## P1: must fix

### QA-R4-01 `rls_check.sql` will fail every run from 4 Jan 2027 16:30 UTC (11 days away)

**Fixed:** the class is moved to 2099 before the "report before the class ended" check, so the date no longer matters.
- **Where:** `supabase/tests/rls_check.sql:61-62` (classes a5 and b5 fixed at `2027-01-04 16:00Z`), `:381` (expects "report sent before the class ended" to be refused), also `:67` (recording expires `2027-02-04`) and `:394`.
- **What happens:** the check assumes class a5 is still in the future. Once that date passes, `send_daily_report(a5, 'Too early')` succeeds, so the check raises `FAIL: report sent before the class ended`, and `db_checks.sh` (and CI) goes red for everyone.
- **Reproduced:** I copied `rls_check.sql` with every fixed date moved 14 days earlier (the same as running it on 7 Jan 2027) and ran it on a fresh database (stub, migrations, seed). It stopped at line 385: `ERROR: FAIL: report sent before the class ended`.
- **Fix:** build a5/b5 relative to `now()` (for example `date_trunc('day', now()) + interval '10 days 16 hours'`), and the recording expiry relative to that. Keep the two London DST asserts at `:319-320` as they are (they are pure date maths). Then sweep the other checks for fixed future dates. The others I found (`r2_billing_check.sql`, `qa_verify_r2_probe.sql`, `office_check.sql`) only pass dates into pure functions or use past dates, so they are safe.

### QA-R4-02 B-026: a safeguarding lead whose account is ended keeps the concerns, and new concerns reach nobody active

**Fixed** (migration `20261269000200_safeguarding_active_leads.sql`): only an active account is lead or deputy; an ended lead reads nothing and new concerns go to every active Admin; the Admin can name only current staff; ending someone's employment takes them off the role (the deputy steps up) and tells the Admins; ended accounts see no concern rows. The probe passes and runs in `db_checks.sh` and CI.
- **Where:** `supabase/migrations/20261269000100_safeguarding.sql:56-59` (`is_safeguarding_lead` does not check `status`), `:91-96` (`admin_set_safeguarding_leads` checks the role but not the status), `:160-167` (`report_concern` notifies only the named ids), `safeguarding_concerns` has no `ended accounts see nothing` restrictive policy (it is the only table with user data besides `profiles` and the gateway tables that lacks it). `public.admin_set_staff_active` (`supabase/migrations/20261264000100_office_ux.sql:269`) ends an account without touching `safeguarding_lead_id` or `safeguarding_deputy_id`.
- **What happens:** the Admin names Nadia lead, and later Nadia leaves (Staff, Deactivate). Every new concern is "sent to the safeguarding lead", but the only notice goes to the ended account. The Admin gets no "Name a safeguarding lead" notice because a lead is still named, and Settings still shows "Lead: Nadia". With a token that has not expired yet (the login ban stops new tokens only), the ended account can still read every concern. The Admin can also name an already-inactive account as lead.
- **Reproduce:** `supabase/tests/qa_verify_r4_probe.sql` reports 3 holes: (1) an inactive lead still reads every concern, (2) no active person is told, (3) an inactive account can be named lead. Related, a variant I ran by hand: if the lead id points to a profile that no longer exists (account removed in the Supabase dashboard), `report_concern` raises a foreign-key error from `notifications_user_id_fkey`, and the concern is lost (rolled back). Reachability of that variant is to confirm; staff are normally deactivated, not deleted.
- **Fix:** in `safeguarding_lead_ids()`, keep only profiles that exist and are `status <> 'inactive'`. When that list is empty, fall through to the "every Admin is told" branch. Add the restrictive `ended accounts see nothing` policy to `safeguarding_concerns`. In `admin_set_safeguarding_leads`, refuse inactive accounts. In `admin_set_staff_active(false)`, either refuse while the person is lead or deputy ("Name another safeguarding lead first"), or clear the setting and tell the Admins. Wire the probe into `db_checks.sh` once it passes.

### QA-R4-03 A guest's monthly gift cannot be stopped by the guest

**Fixed:** guests give once only. The app disables Monthly for a guest ("Monthly gifts need a free account, so you can stop them any time.") and the database refuses a new monthly gift without a donor account (migration `20261269000300_guest_gifts_one_off.sql`, checked in `guest_check.sql`).
- **Where:** `app/lib/features/donations/donate_screen.dart:297` (Monthly is offered to guests), `:89-98` (guests get only the Give tab, with no "My donations" and no Stop button), `supabase/migrations/20261268000200_donations_v2.sql:269` (a guest gift stores `donor_id = null`, `guest_id = auth.uid()`), `supabase/functions/stop-monthly-gift/check.ts:21` (refuses unless `gift.donor_id === userId`; `guest_id` is not even selected in `index.ts`).
- **What happens:** a guest on the welcome screen taps Donate, chooses Monthly and pays in Stripe Checkout. Nothing in the app lets them stop it. Even with the same anonymous session, `stop-monthly-gift` answers 404 "No such gift". The anonymous session is also replaced as soon as the person signs in or reinstalls. Only the Admin can stop it (Admin, Donations, Monthly gifts). Taking money every month with no self-serve stop is a consumer-protection and trust problem in the UK, IE, US and CA. The demo repository behaves the same (the guest has no list), so the demo does not show the gap either.
- **Reproduce:** read the code path above. In the app: log out, Welcome, Donate, Monthly, give. There is no "My donations" tab afterwards.
- **Fix (pick one):** offer only One-off to guests ("Create a free account to give monthly"), or let `decideStop` accept `guest_id === userId`, show the guest's gifts, and put a stop link in the receipt email (Stripe customer portal or a signed link).

## P2: should fix

### QA-R4-04 `rls_check.sql` fails if it runs between 17:20 and 18:00 London time on a weekday

**Fixed:** the two remaining near-now inserts on Zara's team first clear her team's other classes in that half hour.
- **Where:** `supabase/tests/rls_check.sql:663` (class d5 placed at now-20..now+10 min) and `:809` (class d7 moved to now+10..now+40 min) on Zara's team (Team 2). Zara's allotment at `:289` creates her Monday to Friday 18:00 London classes from today, for every class still to come. Commit 95398a6 cleared the team for `:733` and `:1393` only.
- **What happens:** run inside those windows, the insert or update meets Zara's 18:00 class and fails `class_sessions_no_team_overlap`: 17:50-18:00 London fails at `:663`, 17:20-17:50 London fails at `:809`. In summer these are an hour earlier in UTC.
- **Reproduced** on a fresh database by moving one of Zara's classes to where it sits at those times:
  - now+5 min: `rls_check.sql:666 ERROR: conflicting key value violates exclusion constraint "class_sessions_no_team_overlap"`
  - now+15 min: the same error at `:811`
- **Fix:** before each, delete Zara's team's classes (not the `00000000-…` fixtures) that overlap the new range, as 95398a6 did for `:733`.
- **Full list, other near-now inserts/moves without a clear before them, checked one by one and safe:**
  - `class_flow_check.sql:116`: its team was cleared at `:24`.
  - `qa_round1_probe.sql:270`: moved into the past, and generated classes all start after the check began.
  - `qa_verify_r3_probe.sql:24`, `r1_compliance_check.sql:18,22,220`, `r3_fixes_check.sql:34`: 03:00-04:00 UTC, never a demo class time.
  - `r3_fixes_check.sql:247`: in the past, with `on conflict do nothing`.
  - `ux_batch2_check.sql:67`: 3 days ago, before any demo class.
  - `video_check.sql:231,282`: inside the ±2 h cleared at `:31`.
  - `rls_check.sql:387,715`: Team 1 or own class only.
  - `rls_check.sql:1384`: in the past, but it meets the fixed b5 on 4 Jan 2027 only (QA-R4-01).

### QA-R4-05 A Parent who browses Scholars as a guest is turned away at "Sign in and send"

**Fixed:** the sign-in sheet accepts a Parent's account too, and the Parent's Home sends the saved question or call. `qa_verify_r4_test.dart` passes.
- **Where:** `app/lib/features/scholars/guest_scholars.dart:64,66` (`LoginEntry.reader` only), `app/lib/core/session.dart:287` (reader entry allows only the reader role), `app/lib/features/reader/reader_home_screen.dart:53` (the draft is sent only from the reading Home).
- **What happens:** an enrolled parent opens the free side, Scholars, writes a question (or picks a call time), then taps Send and types their parent email and password. The answer is "This account cannot sign in as reader." They are signed out again. The server allows parents to ask and book (`private.check_scholar_user` accepts parent, reader and learner), and the sheet says nothing about which account to use. The draft stays on the phone and is sent only if a reading account signs in later. That could be a different person on a shared phone.
- **Reproduce:** `app/test/qa_verify_r4_test.dart`, test "a Parent can sign in at the guest Scholars sheet" (fails: finds "This account cannot sign in as reader.").
- **Fix:** let the sheet accept parent accounts too (try `LoginEntry.parent` when the role is parent), and send the draft from the parent shell as well (`ScholarDraftSender` in Parent Home). Or say plainly "Sign in with your free reading account, or as a Parent".

### QA-R4-06 Concern linked to the wrong or no learner (chat menu, learner app)

**Fixed:** the chat passes the learner's id; the learner's card passes the learner's own name and id and shows only to the learner's own sign-in (not in a Parent's view as the learner).
- **Where:**
  - `app/lib/shared/chat_screens.dart:161-162` passes `learnerName: widget.title` but not `studentId`, although `widget.studentId` is set for staff.
  - `app/lib/features/learner/learner_tabs.dart:122` passes neither `studentId` nor a name. The form hides the learner field when `forLearner`.
- **What happens:**
  - Chat concerns are stored with `student_id`/`family_id` null, so the lead cannot see which family it is.
  - A learner's "Tell someone you trust" shows to the lead as "No learner named". The reporter line does carry the learner's name.
  - In the Parent's "view as learner" (`/parent/learner`), the same card sends as the Parent with source "Learner app", which reads as if the child reported.
- **Fix:** pass `studentId: widget.studentId` from the chat. From the learner app, pass the learner's own student id. Hide the card, or change the source, when `fromParent` is true.

### QA-R4-07 Guest "More" opens the old companion hub (with the old Qibla tile); the welcome card names Qibla but not Prayer

**Partly fixed:** the welcome card reads "Quran · Prayer · Dhikr · Hadith · Scholars", the More tile reads "Every section in one list" and the unused `CompanionButton` is gone. The old hub stays for now (about a dozen tests walk through it); replacing it with the Dhikr More page is left.
- **Where:**
  - `app/lib/features/companion/companion_home_screen.dart:99-105`: the guest "More" tile, labelled "Hijri, 99 Names, Zakat", opens `CompanionScreen`, titled "Explore Islam".
  - `:154-170`: that screen's `CompanionHub` still lists Quran, Search, Pages, Listen, Prayer times, Qibla, Hijri, Adhkar, Tasbeeh, 99 Names, Hadith, Zakat. These are all duplicates of the new Quran, Prayer and Dhikr spaces.
  - `:126-132`: `CompanionButton` is no longer used anywhere.
  - `app/lib/features/auth/role_picker_screen.dart:177`: the card title is "Quran · Dhikr · Hadith · Qibla · Scholars".
- **What happens:**
  - A guest who taps More gets a second, older menu with different names ("Prayer times", "Qibla") than the Prayer space.
  - The More tile shows even when 99 Names and Zakat are off, which is the default (`companion_names_enabled` and `companion_zakat_enabled` are false in seed). It then offers mostly duplicates.
  - The welcome card names Qibla, which now lives inside Prayer, and does not name Prayer.
- **Fix:**
  - Point the guest More tile at the Dhikr space's More (`DhikrMoreScreen`), or drop it when `CompanionOffer.more` is false.
  - Delete `CompanionButton`, and either delete `CompanionHub` or trim it to the More items.
  - Retitle the welcome card "Quran · Prayer · Dhikr · Hadith · Scholars".

### QA-R4-08 Welcome "Free · no account needed" leads to a sign-in when the guest switch is off (or still loading)

**Fixed:** with the guest switch off the card reads "Free reading account"; while the switch loads, a tap waits for its value.
- **Where:** `app/lib/features/auth/role_picker_screen.dart:182,199,210`.
- **What happens:**
  - With `companion_guest_enabled` off, the card still says "Free · no account needed" but opens the reading sign-in.
  - While `companionProvider` is still loading (a slow first start), `guest` reads false, so a quick tap also goes to the sign-in even when guests are allowed.
- **Fix:** when the switch is off, change the subtitle to "Free reading account". While loading, wait for the value (or show a spinner) instead of treating it as off.

## P3: small

- **QA-R4-09 Demo and Supabase disagree on the safeguarding lead.**
  - `app/lib/data/safeguarding_repository.dart:149`: demo makes the demo Admin the lead "as in the demo data".
  - `supabase/demo_people.sql` names no lead, and `r3_safeguarding_check.sql` relies on that.
  - Testers on a real backend see "Not named yet" where the demo shows the Admin as lead.
  - Fix: align the comment and behaviour, or name the Admin in `demo_people.sql` and adjust the check.
- **QA-R4-10 A guest donor's anonymous login lingers on the phone** (`app/lib/data/donations_repository.dart:587`).
  - It is not signed out after the checkout opens.
  - Possible effect: `setNewPassword` (`app/lib/core/session.dart:173`) checks only that *a* session exists. With an expired reset link on a phone that donated as a guest, it would call `updateUser` on the anonymous login, and then fail reading its (absent) profile. To confirm on a device.
  - Fix: sign the anonymous session out locally once the gift is started, and check `user.isAnonymous` in `setNewPassword`.
- **QA-R4-11 Staff timetable "after midnight" uses the phone's zone** (`app/lib/shared/timetable_list.dart:133`), while days come from the Pakistan shift (`shiftDayOf`).
  - Correct on a phone set to Pakistan time. A staff member whose phone is in another zone (travelling) sees the marker on the wrong rows.
  - Fix: compare in PKT.
- **QA-R4-12 Next class card says "Next Thu 7:30 PM" for a class more than a week away** (`app/lib/shared/next_class_card.dart:52-56`), for example after a hold or holiday.
  - Add the date when the class is 7 or more days ahead.
- **QA-R4-13 The safeguarding notice has no route.** The lead's "New safeguarding concern" notification carries only `concern_id` (`20261269000100_safeguarding.sql:161-163`), so tapping it opens nothing. The lead has to find the bar at the top of Home.
  - Fix: add the role's home path, and let the bar or notification open `ConcernsScreen`.

## Not findings (checked)
- **pk-webhook:** HMAC signature checked with a constant-time compare, then the amount is confirmed with Safepay before recording. `verify_jwt = false` is set only for webhooks. Monthly PKR gifts are refused in the UI and in `start_donation`.
- **Payroll and attendance months:** both use UTC months, consistently. The night shift (21:00-04:15 PKT) falls in one UTC day in winter.
- **Guest RPCs:** `guest_scholars` and `guest_scholar_slots` expose no email, bookings or availability rows.
- **Learner and Parent next-class card:** uses the phone's zone for "today" and "Tonight", which is correct for families in the UK, IE, US and CA. Staff screens use the noon-to-noon Pakistan shift.
- **Fajr alarm:** uses the device offset per day, including the change day, and Fajr from the place.

## UK payment gate (round 4)

QA engineer, 2026-12-25, worktree `/home/user/rattil-ui`. Nothing committed. Re-verify of the six items that decide whether we may take UK payments from 1 Jan 2027, against their acceptance criteria and the QA-R3 findings they fixed.

**Result: 4 verified (B-009, B-017, B-018, B-020), 1 verified with a new P2 finding (B-021), 1 reopened (B-016). B-016 blocks UK payments until QA-R4-UK-01 is fixed.**

### Verdicts

| Item | Verdict | Reason / repro |
|---|---|---|
| B-009 Meet room per family | **verified** | Every criterion holds (SQL and demo). QA-R3-01 repro: `?pli=1`, `QA-KHAN-ROOM`, leading/trailing spaces are all refused with "This room belongs to another family. Make a new meeting."; `last_class_link` gives Ibrahim nothing and Yusuf (same family) the room; 61+ days old is accepted; `use_room_for_classes` goes through `set_class_link`. New P3 QA-R4-UK-03 and an open question QA-R4-UK-04 below. |
| B-016 Cancel at period end | **reopened (todo)** | QA-R4-UK-01 (P1): the QA-R3-06 fix drops a cancellation or a Keep when an invoice event with a later time was stored first. Probe HOLE 1. QA-R3-07 (staff write subscriptions) is fixed: Coordinator and Admin updates, inserts and deletes are refused. |
| B-017 Summary before payment | **verified** | Summary content, required start choice, Agree and pay, 360 x 780 (`r2_billing_test.dart`). QA-R3-08 repro: `agree_to_pay(true)` and `agree_to_pay(false)` while paying leave `given_at` and `app_version` of the contract and start-choice rows unchanged; withdrawing the contract row and direct writes to `consents` are refused. QA-R3-14 (P3) is B-087, not part of this item. |
| B-018 In-app notices | **verified** | Renewal notice once (no duplicate on rerun), price change 30+ days ahead on a renewal date, cancellation and failed payment notices (`r2_billing_check.sql`). QA-R3-10 repro: 80 to 85 to 80 to 85 gives 3 notices. QA-R3-11: See all notices, pages of 20, Show older notices, oldest opens and saves as PDF (`r3_fixes_test.dart`); Supabase reads pages with `range`; Copy my data has notices and refunds. |
| B-020 Express start (GB, IE) | **verified** | QA-R3-12 repro: withdrawing the express-start row is refused while paying and also after the subscription was cancelled once a class ran; `agree_to_pay(false)` does not withdraw it. QA-R3-13 repro: a parent cannot change `families.country` after billing started, even with the subscription cancelled; submitting onboarding again as US leaves the family GB; the office can change it and it is audited. New `app/test/qa_verify_r4_uk_test.dart`: a US/CA plan (cooling_off false) shows no start choice and no 14-day terms and Agree and pay is enabled; GB must choose first. |
| B-021 Cooling-off refund | **verified** (new P2 QA-R4-UK-02 for the PM) | 3 of 20 at £80 gives £68. QA-R3-02: classes still counted after the enrollment and subscription end, second refund refused ("You have already had a refund for this payment"). QA-R3-03: refund parts with idempotency keys, `refund_not_sent` never resets once Stripe was asked, Try again only ends the subscription. QA-R3-05: a renewal on the 1st inside the 14 days keeps the right and both payments are covered. QA-R3-17: missed and unmarked classes not charged, amount fixed at the request. Demo: refund shown before confirm, Admin Refunds issues it, dashboard revenue net of it. |

### Findings

**QA-R4-UK-01 (P1, money and law; reopens B-016). A cancellation or a Keep is lost when events arrive out of order.**
- Where: `supabase/migrations/20261254000100_qa_r3_fixes.sql:418-419` (`p_event_at < v_old.stripe_event_at` returns `stale`), with `stripe_event_at` also moved forward by `stripe_invoice_paid` (`:524`) and `stripe_invoice_failed` (`:567`). `supabase/functions/stripe-webhook/index.ts:175-196` re-reads the subscription, so that call carries the current state, but passes the old `event.created`.
- Repro (probe HOLE 1, `supabase/tests/qa_verify_r4_uk_probe.sql`):
  1. A past-due Khan family. The parent taps Cancel; `customer.subscription.updated` is made at T1 but its delivery fails and is retried later.
  2. Stripe retries the past-due invoice at T2 > T1; `invoice.payment_failed` (or `invoice.paid`) is delivered first and stores `stripe_event_at = T2`.
  3. The retried update arrives: `stripe_subscription_changed(..., cancel_at, T1)` returns `stale`.
  4. Same with Keep my subscription after a stored cancellation, then Stripe renews: `invoice.paid` makes it active but `cancel_at` stays set.
- Expected: the cancellation is stored (Ends on, Cancellation confirmed notice); after Keep, `cancel_at` is cleared and classes are made again.
- Actual: cancel: no `cancel_at`, no notice, the app shows no "Ends on". Keep: Stripe charges the next month while the app still says "Ends on {date}", no classes are generated after that date, and the family gets no price-change notices (they skip families with `cancel_at`).
- Fix idea: keep a separate time for subscription events, or skip the stale check for `customer.subscription.updated` (the state was re-read from Stripe).

**QA-R4-UK-02 (P2, money and law; B-021). A refund asked in time, which Stripe then fails, cannot be asked again after day 14.**
- Where: `20261254000100_qa_r3_fixes.sql:750` (`paid_at <= p_now - 14 days` makes it not eligible) is checked before the earlier failed refund; `request_cooling_off_refund` (`:808`) then refuses.
- Repro (probe HOLE 2): GB family paid 13 days ago and asks for the refund (in time). The Admin issues it two days later and Stripe fails the refund (for example a closed card). The parent asks again, as the app allows after a failed refund.
- Expected: allowed (the right was used in time), for the amount fixed at the first request.
- Actual: "The 14 days to cancel with a refund have passed". Also, a re-ask inside the 14 days recounts classes up to now, so it is smaller than the amount first confirmed.
- Related P3: if one refund part succeeds and another fails, the refund stays `pending` with both steps done; Try again is refused and the family cannot ask again (code read: `refund_to_issue` and `stripe_refund_changed` in the same migration). The Admin has to refund the rest in Stripe by hand.

**QA-R4-UK-03 (P3, B-009). The room rule does not cover a new class written with a room.** The trigger is `before update of meet_url` only (`20261252000200_meet_room_family.sql:46`). As the Coordinator, `insert into class_sessions (..., meet_url)` with the Khan room on a Rahman class succeeds (probe HOLE 3). No app path does this today.

**QA-R4-UK-04 (P2 if confirmed, B-009). Meet codes without dashes.** Google Meet is believed to open `meet.google.com/abcdefghij` as the same room as `abc-defg-hij`. `private.meet_room_code` and `cleanMeetLink` keep the dashes, so they treat these as two rooms. I could not reach meet.google.com from here; check on a phone. If it is the same room, drop dashes when comparing and B-009 reopens.

### Commands and results

| Command | Result |
|---|---|
| `export PATH=/opt/flutter/bin:$PATH; cd app && flutter analyze` | No issues found |
| `flutter test -j 1 test/qa_verify_r3_test.dart test/r2_billing_test.dart test/onboarding_flow_test.dart test/meet_start_test.dart test/meeting_links_test.dart test/r3_fixes_test.dart` | 31 passed |
| `flutter test -j 1 test/qa_verify_r4_uk_test.dart` (new) | 2 passed |
| `RATTIL_CI_DB=ci_qa bash docs/team/db_checks.sh` (the lead gave `ci_qa` for this run, not `ci_qa_uk`) | every check PASSED, including `QA VERIFY R3 PROBES PASSED` and `R3 FIXES CHECKS PASSED`; `ONE-FILE INSTALL PASSED (66 tables)`; `DB CHECKS OK` |
| `psql -h /var/tmp/rattilpg -p 54329 -U postgres -d ci_qa -v ON_ERROR_STOP=1 -f supabase/tests/qa_verify_r4_uk_probe.sql` (new, not in `db_checks.sh`) | **fails by design**: HOLE 1 (x2), HOLE 2, HOLE 3; no other error |
| Extra SQL repros (B-009 spellings, `last_class_link`, 61 days; B-017/B-020 records and country) on `ci_qa`, rolled back | all as expected, except the office INSERT (QA-R4-UK-03) |

## Round 4 verification

QA engineer, 2026-12-26, worktree `/home/user/rattil-ui` at HEAD f9c19c4 (round 4 batches 1 to 6). Nothing committed. Product code not changed. One new test file: `app/test/qa_verify_r4_final_test.dart`.

**Result: 12 verified (B-274, B-275, B-276, B-277, B-278, B-280, B-281, B-282, B-283, B-028, B-016, and the B-021 and B-009 follow-ups), 2 reopened (B-279, B-037). No P0 or P1 found. The UK payment gate (B-016, B-017, B-018, B-020, B-021, B-009) is now all verified on the database side; the owner's Stripe test-mode runs (O8) and the lawyer review (O9) are still needed before 1 Jan 2027.**

### Checks run

| Check | Result |
|---|---|
| `export PATH=/opt/flutter/bin:$PATH; cd app && flutter analyze` | No issues found |
| `flutter test -j 1` on the 30 files named in this round's criteria (class sheet, no amber, DST, attendance rules and sheets, nav at large text, QC Today cards, Teacher card actions, academy missed, staff checks, UK billing r4, the UK gate probe, ux_batch2, batch1_class_flow, learner_flow, teacher/qc workspace, admin_flow, office_batch1, learning_walk, home_front, qa_phone_fit, any_time_of_day, oversight, class_day_flow, r2_billing, r3_fixes, meet_start, meeting_links, onboarding_flow) | 259 passed |
| `flutter test -j 2` (whole suite) | 718 passed, 0 failed (before my new file) |
| `TZ=Europe/London flutter test -j 1 test/timetable_week_dst_test.dart test/any_time_of_day_test.dart` | 11 passed (`TZ=America/Toronto` on the DST file: 3 passed) |
| `RATTIL_CI_DB=ci_qa bash docs/team/db_checks.sh` | every check PASSED, including `FAMILY TIMEZONE`, `ATTENDANCE MONTH`, `UK BILLING R4`, `ACADEMY MISSED`, `STAFF CHECKS`; `ONE-FILE INSTALL PASSED (67 tables)`; `DB CHECKS OK` |
| My UK gate probe from round 4 (`qa_verify_r4_uk_probe.sql`, read from git history, run on `ci_qa`) | HOLE 2 and HOLE 3 closed. HOLE 1 still printed for the Keep case, but that case was my own bad fixture (see B-016 below); the realistic order passes |
| `SHOTS=1 ... learning_walk_test.dart` | 12 passed, 64 shots; looked at QC Today and Coordinator home at 320 px 1.3x |
| Both workflow files through `yaml.safe_load`; step names compared with 1903bcc | parse; `permissions: contents: read` in both; only three steps added, none renamed |
| New `app/test/qa_verify_r4_final_test.dart` | 4 passed (R4-1 Timetable pill, Write remarks, Start class, Attendance from the sheet), **1 failing by design** (R4-11 Learner Today), 1 skipped unless `TZ=Asia/Karachi`, where it **fails by design** (R4-6) |

### Verdicts

| Item | Verdict | Notes |
|---|---|---|
| R4-1 B-274 class sheet Cancel and Join | **verified** | All five criteria hold. My new tests cover the two the developer left untested: after Cancel class the Timetable shows "Cancelled · makeup pending", and Write remarks (Teacher), Start class and Attendance (QC) open from the page under the closed sheet. No "Using ref" text. |
| R4-2 B-275 family time zone | **verified** | Check passes. Extra probes: `valid_tz` matches exactly what this server accepts (`'europe/london'`, `' Europe/London'` false; `UTC`, `GMT`, `America/Montreal`, `Europe/Kyiv` true). No other path writes `profiles.timezone`. P3 QA-R4F-04 below. |
| R4-3 B-276 no amber | **verified** | `0xFFB0531F`, `Colors.amber/orange/yellow` are nowhere in `app/lib`. The only warm colour left is the lamp glow (kept on purpose). The shots show charcoal pills. |
| R4-4 B-277 weeks across clock changes | **verified** | Three tests pass under London, Toronto and the default zone. Only `calendarDays` is used on local dates; `today()` was fixed too. |
| R4-5 B-278 attendance month rules | **verified** | Check passes. B-068 still holds: with Team attendance off for Sana, a past class is refused ("This feature is turned off for your account"); with it on, it marks. P3 QA-R4F-03 (a stale r2 probe). The PKT month edge is filed under R4-6. |
| R4-6 B-279 attendance sheets | **reopened (todo)** | QA-R4F-02 (P2). The rest holds: one card per team, the heading, the `team_id` filter (column present in `class_reports`), "Mark N classes", the table at 320 x 640 1.3x, both marks named, the lazy list. |
| R4-7 B-280 bottom bar and header | **verified** | Tests pass; shots: whole labels at 320 px 1.3x, book button before the bell, no pill row, one-line banner. The Coordinator's stats tiles ("Classe/s", "Late star…") still break, as the developer said: that is the class monitor's row, not this item. |
| R4-8 B-281 QC Today cards | **verified** | Tests pass. Tonight's academy-cancelled classes are greyed with the label, with no buttons. |
| R4-9 B-282 release workflow | **verified** | Every criterion holds. The app reads `RATTIL_APP_VERSION` and `LEARNER_EMAIL_DOMAIN`. The checklist's demo query counts only `@rattil.demo` (the 5 demo learners use `learners.rattil.app`), which is enough to show `demo_people.sql` ran. |
| R4-10 B-283 Teacher Today | **verified** | 13 new tests and the four named files pass. |
| R4-11 B-037 academy-side misses | **reopened (todo)** | QA-R4F-01 (P2): the one open criterion. Everything else holds (SQL check, demo, Parent, Teacher and QC Today, every Timetable, Account line). P3 QA-R4F-05. |
| R4-12 B-028 staff checks | **verified** | Check passes. Extra probes on `ci_qa`: a parent reads 0 rows, the QC only their own row, the Coordinator all 4; the Coordinator calling the RPC gets 42501; the Admin's direct update is refused; a future date gets 22023; a parent id gets P0002; anon has no access. |
| B-016 rework (QA-R4-UK-01) | **verified** | See below. |
| B-021 follow-up (QA-R4-UK-02) | **verified** | My HOLE 2 is closed. The re-ask on day 15 after a failed timely refund is the first amount (a class held in between is not counted). A first ask after day 14 is refused. One open refund at a time. The app's "could not be paid" card is tested in `uk_billing_r4_test.dart`. The related P3 (one part succeeded, another failed) is still open, as the developer said. |
| B-009 follow-up (QA-R4-UK-03) | **verified** | My HOLE 3 is closed: an insert with another family's room is refused in any spelling. Your own room and no room are allowed. QA-R4-UK-04 (codes without dashes) still needs a phone check. |

### B-016 against my UK gate repros

- **1a, lost cancel.** An invoice event 10 min ago, then a re-read cancel from 30 min ago. Result: `applied`, `cancel_at` set, "Cancellation confirmed" notice. Passes in my probe and in `uk_billing_r4_check.sql`.
- **1b, lost Keep.** My round-4 fixture stored the cancel with an event time of now-5 min (to get past the old shared check) and then sent a Keep from now-30 min. That Keep really is older than the stored cancel, so `stale` is correct. The probe was wrong, not the code.
  - Re-run in the real order:
    1. Cancel at -40 min.
    2. Invoice failed at -10 min.
    3. Keep at -30 min.
    4. Renewal paid now.
  - Result: Keep `applied` and `cancel_at` cleared; the renewal leaves the subscription active with no end date; 33 classes after the old end date are made again; notices are Cancellation confirmed, Payment failed and Subscription kept.
- **Old events.**
  - An older subscription event is still `stale`.
  - An older `invoice.paid` still does not make a past-due subscription active.
  - A late `canceled` is always applied. This is right: Stripe never reopens a subscription, and `deleted` and re-reads carry a real end.
- **Not a finding (noted for the PM):** a narrow race. A `subscription.updated` re-read made just before an `invoice.paid` can be stored after it, which puts `past_due` back. The later `subscription.updated` that Stripe sends for the status change has a newer time and fixes it. The same race existed before.

### Findings

**QA-R4F-01 (P2, reopens B-037). The Learner's Today offers Join class for a class the academy cancelled.**
- Where: `app/lib/features/learner/learner_tabs.dart:102-107`. `LearnerHomeTab` takes today's first class that has not ended without checking `isNotRunning`. The learner's `NextClassCard` then shows "Today, 4:00 PM" with **Join class**. A class the parent cancelled shows the same way.
- Steps: demo, Coordinator › Classes › a late class › Cancel by academy, then sign in as the learner (Aisha) › Classes › Today. Test: `flutter test test/qa_verify_r4_final_test.dart --plain-name R4-11`.
- Expected: "Cancelled by the academy · free makeup" (no Join), or the next class that will run.
- Actual: the cancelled class with Join class. The dev log says the card "skips them"; it does not.

**QA-R4F-02 (P2, reopens B-279). In Pakistan time, Submit shows for a month the server will not take yet.**
- Where: `app/lib/features/qc/team_attendance_screen.dart:40,165-166`. The screen's month and `isCurrent` come from the phone's clock. The server (`submit_attendance_month`, `date_trunc('month', now() at time zone 'UTC')`) and the demo (`DemoQcRepository.submitMonth`) use UTC months.
- Steps:
  1. A QC (phone in PKT, UTC+5) finishes the night shift at 00:30 on 1 January.
  2. Team › Previous month (December): every class is marked, and Submit is shown.
  3. Tap Submit.
  - Test: `TZ=Asia/Karachi flutter test test/qa_verify_r4_final_test.dart --plain-name R4-6`.
- Expected: no Submit until the server opens the month, with the time shown in the phone's zone ("Submit opens at 5:00 AM").
- Actual: "This month can be submitted from 1 January.", shown on 1 January. The window is 00:00 to 05:00 PKT on every 1st, which is during the night shift. Payroll is not harmed: the month can be submitted after 05:00.

**QA-R4F-03 (P3, test only). `qa_verify_r2_probe.sql` probe 27 no longer tests B-068.**
- R4-5 put the start-time check first, so the probe's future class now stops at "Mark attendance once the class starts." `db_checks.sh` prints `inconclusive 27`, and no other check covers attendance with Team attendance off.
- I checked by hand that the rule still holds (see R4-5).
- Fix: move the probe's `aisha_class` into the past first, as R4-5 did for the other checks.

**QA-R4F-04 (P3, B-275). For US and CA, an unknown zone falls back to Eastern time.**
- `private.country_timezone` maps US to `America/New_York` and CA to `America/Toronto`.
- If a phone in California or British Columbia sends a name this server does not know, the family is stored as Eastern time, 3 hours off. That affects allotment times and notice wording. The server here has no legacy names (`US/Pacific`, `Canada/Pacific`, `GB`, `Eire`, `Europe/Kiev` are all unknown).
- Most Android phones send canonical names, so this is rare.
- Fix idea: let the parent pick or confirm the zone in onboarding (PM4-04).

**QA-R4F-05 (P3, B-037). Assessment classes get an academy makeup credit.**
- `cancel_by_academy` and `mark_academy_missed` (`20261270000300_academy_missed_class.sql`) do not skip `is_assessment` classes. The app's `canCancelByAcademy` does.
- A placement assessment that never started becomes `missed`, with a "free makeup class" credit and an apology to the family.
- Fix: skip assessments in both, or give a new assessment time instead.

### Files

- New: `app/test/qa_verify_r4_final_test.dart` (4 passing; R4-11 failing by design; R4-6 skipped unless `TZ=Asia/Karachi`, where it fails by design).
- Updated: `docs/team/backlog.md`. B-274 to B-278, B-280 to B-283, B-028 and B-016 marked verified. B-279 and B-037 reopened (todo) with the reason. The QA-R4-UK-02 and -03 follow-ups marked verified.
