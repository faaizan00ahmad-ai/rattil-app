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
