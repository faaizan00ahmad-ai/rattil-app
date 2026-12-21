# QA report: round 1 (audit)

Date: 2026-12-21 (checks run at about 20:00 UTC)
Mode: AUDIT. No product code was changed. Two test files were added (listed at the end).

## Check results

| Check | Result |
|---|---|
| `flutter analyze` | Passed, no issues |
| `flutter test` | **Failed: 60 passed, 4 failed** (run at 20:00 UTC; see R1-QA-01) |
| `docs/team/db_checks.sh` | Passed: ALL ACCESS CHECKS, DEMO PEOPLE CHECKS, LEARNER APP CHECKS, DB CHECKS OK |
| New `supabase/tests/qa_round1_probe.sql` | 12 of 12 probes find an access hole (prints `HOLE n`, does not fail the run) |
| New `app/test/qa_phone_fit_test.dart` | Passed: Parent, Admin and Coordinator tabs fit 360 x 780 |

How to run the probe (after `db_checks.sh`, which leaves the `ci` database with the demo people loaded):

```bash
psql -h /var/tmp/rattilpg -p 54329 -U postgres -q -d ci -f supabase/tests/qa_round1_probe.sql 2>&1 | grep NOTICE
```

Every probe runs as the real person (`set role authenticated` plus their user id), in its own sub-transaction that rolls back.

---

## P0: broken

### R1-QA-01 Four Flutter tests fail every evening (UTC), so CI is red and no APK is built
- **Where:** `app/lib/data/sample_data.dart:8-15` (demo classes fixed at 15:15 to 18:15 UTC), `app/lib/data/classes_repository.dart:20`. Failing tests: `test/learner_flow_test.dart:29`, `test/learner_app_test.dart:53`, `test/demo_accounts_test.dart:196`, `test/class_room_test.dart:125`.
- **Steps:** Run `flutter test` after about 16:30 UTC (Aisha's demo class 16:00 to 16:30 UTC has ended).
- **Expected:** Tests pass at any time of day. The charter requires this ("Tests must not depend on the time of day").
- **Actual:** `Found 0 widgets with text "Join class"` in all four tests. Learner Home only shows **Join class** for a class today that has not ended yet. After 16:30 UTC, Aisha's next class is tomorrow, so the card has no Join button. In `.github/workflows/ci.yml`, `flutter test` runs before "Build release APK". So any push between about 16:30 and 24:00 UTC builds **no rattil-apk artifact**. That window is the whole US and Canada working day.
- **Fix idea:** Build demo "today" classes relative to `now` (for example, one class running now and one later), or inject a clock into `SampleData`, and make the tests use it.

---

## P1: business-critical (permission and data holes, each confirmed by the probe)

### R1-QA-02 A Teacher can move a learner into another family
- **Where:** `supabase/migrations/20261221000100_learners.sql:78` (policy "parent, team or office edits learner": no column limit, and `with check` is `can_see_student`, which stays true for the team through the enrollment).
- **Steps:** Sign in as Ustadha Amina and run `update students set family_id = '<Rahman family>' where id = '<Aisha>'` (probe HOLE 1).
- **Expected:** Staff cannot change which family a learner belongs to. Teachers and QCs should at most edit level and course.
- **Actual:** The update succeeds. Aisha now shows in Fatima Rahman's account (classes, reports, chat) and disappears from Ahmed Khan's. A Teacher can also rename learners and change their date of birth, gender, status and category. Parents can change `gender`, `category` and `status` (`category` affects the price).

### R1-QA-03 A Teacher can write their own attendance mark, which payroll uses
- **Where:** `20261219000100_security.sql:302-305` (policies "team marks attendance" and "team edits attendance" allow any team member). Payroll reads these marks in `20261220000700_admin.sql:83` (`staff_month_activity`).
- **Steps:** As the Teacher, upsert `attendance(session_id, 'teacher', 'present')` for a class they missed (HOLE 2).
- **Expected:** Only the class's QC (or the office) marks attendance, as `record_attendance` enforces and the README says ("The QC's marks stay what payroll uses").
- **Actual:** A direct insert or update by the Teacher succeeds. This hides an absence from payroll, and for per-class pay it adds a paid class. The Teacher can also change the learner's mark. The monthly lock (`guard_attendance_lock`) only applies after the QC submits.

### R1-QA-04 A Teacher can cancel, move or re-link a class, and send a daily report
- **Where:** `20261219000100_security.sql:293` ("team or office updates session": all columns) and `:318-321` ("team writes report" / "team edits report").
- **Steps:** As the Teacher, run `update class_sessions set status='cancelled', starts_at=starts_at+'1 hour', meet_url='https://meet.google.com/zzz-zzzz-zzz'` (HOLE 3). Then insert `daily_reports(..., sent_at = now())` (HOLE 4).
- **Expected:** Only office staff move or cancel classes. Only the QC sets the Meet link (`set_class_link`) and sends reports (`send_daily_report`).
- **Actual:** All of these succeed. The parent sees a report the QC never wrote. A cancelled or rescheduled class also frees the team's slot in the no-double-booking constraint. The QC can do the same direct updates, skipping the rules in the RPCs (attendance before report, notifications).

### R1-QA-05 The QC can close a complaint about herself, and read the staff notes about it
- **Where:** `20261219000100_security.sql:338` ("staff handles request": QC may update any column of any request in her families) and `20261222000000_qc_workspace.sql:400` (request timeline: staff-only notes are visible to every non-parent who can see the family).
- **Steps:** Ahmed raises a complaint with category `qc` (level 2, Coordinator). As Sana, `select * from request_events` shows the Coordinator's private note (HOLE 5). Then `update requests set level=1, status='resolved', resolution='all fine'` succeeds (HOLE 6).
- **Expected:** A complaint about the QC is invisible to that QC (or at least her notes are) and only `request_action` changes it, with the level check.
- **Actual:** The QC can de-escalate and resolve it silently, with no timeline event and no notice to the family. Teachers are kept out by role, but QCs are not. `request_action('reply'/'note')` also lets a QC reply at any level, including on complaints about herself.

### R1-QA-06 Payroll and history follow the team's *current* Teacher and QC
- **Where:** `20261220000700_admin.sql:83-95` (`staff_month_activity` joins `teams.teacher_id/qc_id` as they are now). Also `private.my_team_ids()` in `20261219000100_security.sql:39`.
- **Steps:** Mid-month, Admin runs `admin_update_team` to replace Ustadha Amina with another Teacher. Then build payroll for that month.
- **Expected:** Classes taught (or missed) before the change count for Amina.
- **Actual:** Every class of the month, past ones too, is credited to the new Teacher. Amina's activity for the month is 0, and her past classes, reports and payslip detail disappear from her app. Classes store only `team_id`, not who taught them. Found by reading the code; no probe.

### R1-QA-07 A learner can end up with male staff after asking for female staff
- **Where:** `20261221000200_google_meet.sql:144` (`admin_update_team` checks `teacher_gender` only, never `qc_gender`) and `20261219000100_security.sql:247` ("office manages teams": a Coordinator can update `teams` directly with no gender check).
- **Steps:** As Admin, `admin_update_team(Team Amina, null, Amina, Usman)` puts a male QC on a team where every learner asked for a female QC (HOLE 11). As Nadia (Coordinator), `update teams set teacher_id = Bilal, qc_id = Usman where id = Team Amina` (HOLE 10).
- **Expected:** Both are refused (README: "never moving a learner who asked for a female teacher to a male one"). The female QC choice should be protected the same way.
- **Actual:** Both succeed.

### R1-QA-08 Families read the Teacher's remarks before the QC has checked and sent the report
- **Where:** `20261219000100_security.sql:307` ("see lesson log" uses `can_see_session`, which includes family and learner). This shows through the `class_reports` view (`20261222000000_qc_workspace.sql`).
- **Steps:** The Teacher saves a lesson log with mistakes and notes. Before the QC sends the report, Ahmed selects from `lesson_logs` or `class_reports` (HOLE 12).
- **Expected:** README: "They see a daily report only after the QC sends it". The app filters with `_sent()`, so the database should too.
- **Actual:** `mistakes`, `teacher_notes`, homework and lesson are readable at once. The app hides them, but any client using the anon key can read them.

---

## P2: important

### R1-QA-09 A learner can read draft (unsent) monthly reports
- **Where:** `20261219000100_security.sql:323` (`sent_at is not null or my_role() <> 'parent'`). The `learner` role was added later and passes the `<> 'parent'` test. Weekly reports and assessments were done correctly with `not in ('parent','learner')`.
- **Steps:** Insert an unsent `monthly_reports` row for Aisha. As Aisha, select it (HOLE 7).
- **Expected:** Not visible. **Actual:** Visible.

### R1-QA-10 Parents can raise complaints by direct insert, bypassing the rules
- **Where:** `20261219000100_security.sql:336` ("parent or staff raises request") and the `requests_due` trigger (`qc_workspace.sql`), which only sets `due_at` when it is null.
- **Steps:** As Ahmed, `insert into requests(type='complaint', level=3, due_at=now()+'50 years')` (HOLE 9).
- **Expected:** Complaints only go through `raise_complaint` (sets level, notifies the QC).
- **Actual:** The insert is accepted. Nobody is notified, and it never auto-escalates. A Teacher can also insert requests for any family they teach.

### R1-QA-11 Paused (unpaid) families and Teachers can read a prepared Meet link early
- **Where:** `class_sessions.meet_url` is readable through "see session" (`20261219000100_security.sql:291`). `class_join_info` (`20261222000300_meeting_links.sql`) hides it until 10 minutes before the start and when the enrollment is paused, but the table does not.
- **Steps:** The QC attaches a link to tomorrow's class. Ahmed selects `meet_url` from `class_sessions` (HOLE 8).
- **Expected:** The same rule as Join class. **Actual:** The link is readable at once, including by a family whose classes are paused for non-payment.

### R1-QA-12 Join class tells a paused family "the class will be started soon"
- **Where:** `app/lib/shared/join_class.dart:52`.
- **Steps:** The family's enrollment is paused (payment overdue past grace). Tap Join class while the QC has started the Meet.
- **Expected:** "Classes are paused until the payment clears" with a link to Billing.
- **Actual:** "Please wait … will be started soon", with **Check again** that never works. The same message appears for a cancelled class or one that has ended.

### R1-QA-13 Month and day boundaries use UTC, which misplaces US and Canada evening classes
- **Where:** `app/lib/data/reports_repository.dart:270-271` (QC month sheet and reports), `app/lib/features/qc/team_attendance_screen.dart:28`, `app/lib/data/qc_repository.dart:189` (`mondayOf` in UTC); server `attendance_locked`, `attendance_month_status`, `weekly_report_stats` (`qc_workspace.sql`, all UTC).
- **Steps:** A Toronto learner has a class at 19:30 local on 30 November (00:30 UTC, 1 December).
- **Expected:** It counts in November's sheet and week, as the family and QC see it.
- **Actual:** It lands in December's attendance sheet and payroll month. A class on Sunday evening in North America (Monday UTC) would land in the next weekly report. Learner Home's "this month" uses local time, so the numbers disagree with the QC sheet.

### R1-QA-14 Shift time zone is used instead of the family's
- **Where:** `20261220000100_allotment.sql` (`confirm_allotment` uses `shifts.timezone`).
- **Steps:** A family in Saskatchewan or Arizona (no daylight saving) joins the North America shift.
- **Expected:** README: "Class times stay at the same local time for families through daylight saving".
- **Actual:** Their class moves by one hour twice a year. Families in a different US zone from the shift's zone are also only correct relative to that zone. Read in code; not run.

---

## P3: nice to fix

### R1-QA-15 Demo and server demo disagree on class times
- `app/lib/data/sample_data.dart:8-15`: Aisha 16:00, Yusuf 16:45, Maryam 17:30, Ibrahim 15:15 (UTC, every day including weekends).
- `supabase/demo_people.sql`: Aisha 16:00, Yusuf 17:00, Maryam 18:00, Ibrahim 17:00 (UK local, Monday to Friday; in summer that is an hour earlier in UTC).
- Demo "today" is the UTC day, not the phone's local day (`sample_data.dart:55`). Someone trying the demo APK in the US afternoon sees every class "ended".

### R1-QA-16 Saved sign-in restores a stale role
- **Where:** `app/lib/core/session.dart:65` (`restoreSavedUser` trusts the role and `needs_onboarding` saved on the phone).
- **Steps:** Admin changes a person's role (or a parent finishes onboarding on another phone). Reopen the app.
- **Expected:** The role is reread from `profiles`. **Actual:** The old home screen shows until the person signs out. The server still enforces the real role.

### R1-QA-17 Learner Homework tab only shows the last 30 days
- **Where:** `app/lib/data/reports_repository.dart:217-222` (`recent()` is limited to 30 days and 100 rows), used by Learner Home, Homework and Progress.
- **Expected:** README: "Homework: every homework". **Actual:** Older homework, and "All my lessons and reports", stop at 30 days.

### R1-QA-18 Smaller notes
- `supabase/functions/delete-account/index.ts`: a learner calling it gets "Staff accounts are removed by the admin" (wrong wording; learners are not staff).
- Learner PINs are 6 digits and usernames are guessable (`name` + 4 digits, `learner-login/index.ts`). This relies only on Supabase Auth rate limits. Consider a longer PIN or a lockout.
- `notify_level(…, 1, …)` notifies nobody when the learner has no active or paused enrollment (for example, ended), so a level-1 complaint sits unseen until it auto-escalates.
- PDF export logs "Helvetica has no Unicode support". Arabic surah names or non-Latin names in reports will not render (seen in the test output for `qc_workspace_test.dart`).

---

## Untested areas
- No database test covers the direct-table paths above. `rls_check.sql` tests the RPCs and reads, not direct `insert/update` by Teacher, QC or Coordinator.
- No test covers a team's Teacher or QC changing mid-month (payroll attribution).
- No time-zone tests for US and Canada families (month and week boundaries, no-DST zones).
- Parent, Admin and Coordinator phone-size tests did not exist; they are added now and pass.
- Edge functions (Stripe webhook, learner-login, delete-account, invite-staff) have no automated tests.

## Tests added by QA (round 1)
| File | What it does | Status |
|---|---|---|
| `supabase/tests/qa_round1_probe.sql` | 12 access probes for R1-QA-02 to 05, 07 to 11. Prints `HOLE n` or `OK n`, then rolls back. Not wired into `db_checks.sh` or CI. | 12 holes found |
| `app/test/qa_phone_fit_test.dart` | Parent, Admin and Coordinator tabs at 360 x 780 with no overflow | Passes |

The developer should turn each `HOLE` notice into a raised exception once its fix lands, and then add the file to `db_checks.sh` and CI.
