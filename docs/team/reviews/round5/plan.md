# Round 5 plan

By the project manager, 2026-12-26.

The owner asked: "start the next round with the open checklist items."

**Inputs:**
- `reviews/round4/checklist_summary.md`: 282 open gaps from the owner's two 1000-item checklists;
- the round 4 reviews (`ui_ux.md`, `code.md`, `tech_stack.md`, `product.md`) and `reviews/round4/plan.md`;
- `qa_verify_r4.md`, `dev_log.md` and `backlog.md`.

The items, with their acceptance criteria, are in `docs/team/backlog.md`: "This round (R5)" at the top, and "Round 5 items" near the end. There is one prompt per task in `docs/team/dev_prompts/R5-<n>.md`.

## How it was chosen
1. Every open **P1** checklist gap that a developer can close now comes first. The P0 gaps (design #312, #661) were fixed by the lead in R4 (R4-13); QA re-verifies them in Batch 0.
2. Then the **P2** gaps, by how much they help the people who use the app every day: Parent, Learner, Teacher, QC. Then the office.
3. Related gaps are grouped into tasks of a few hours to about a day, one developer each. Each task names the checklist items it closes.
4. The carry-overs the lead listed are all in:
   - QA re-verifies B-037 and B-279 (Batch 0);
   - QA-R4F-03 and -05 are in R5-1; QA-R4F-04 is in R5-11;
   - the Pakistan-time attendance test and the Teacher "Next" Join are in R5-10;
   - the Coordinator tiles at 1.3x are in R5-2;
   - the Quran player's phone-call pause is in R5-10;
   - QA checks B-396, B-398, B-399 and the in-app adhan (Batch 0).
5. Anything that needs the owner is a question below, not a task.

## How the batches work
- Two developers work at once.
  - **Developer A** takes the task that changes the database, and is the only one who edits `supabase/`, `docs/team/db_checks.sh`, `.github/workflows/ci.yml` and `dist/rattil_database.sql`.
  - **Developer B** takes the app-only task.
- In each batch the two tasks touch **no file in common**. Each prompt lists the other developer's files as out of bounds.
- There is at most one migration per batch, numbered in batch order after the latest one (`20261270000400_staff_checks.sql`).
- Both developers append to `docs/team/dev_log.md`, at the end only. The lead resolves any clash there when merging.
- After each batch the lead merges it and runs:
  - `flutter analyze`;
  - the whole suite in groups of 10 (`cd app && ls test/*_test.dart | xargs -n 10 flutter test -j 1`);
  - `bash docs/team/db_checks.sh`;
  - a look at 360 x 780 (1.0x) and 320 x 640 (1.3x).
  Then the lead starts the next batch.
- Run the batches in order. Later tasks build on earlier ones:
  - R5-4's `userMessage` and destructive dialogs are used by R5-5 and R5-9;
  - R5-3's `_shared/log.ts` is used by R5-9;
  - R5-7's sign-in changes come before R5-12's sign-out changes (`session.dart`, `app.dart`);
  - R5-8's homework calls come before R5-10's homework list.

## Batches in order

### Batch 0: QA, beside Batch 1 (no product code)
- Prompt: `dev_prompts/R5-0-qa.md`.
- Re-verifies:
  - B-279 (R4-6 + QA-R4F-02) and B-037 (R4-11 + QA-R4F-01), fixed by the lead;
  - B-284 (R4-13, design #312 and #661, both P0) and B-286 (R4-15).
- Checks the owner's requests of 26 Dec:
  - B-396 (the Quran player in the notification panel);
  - B-398 (fast dhikr);
  - B-399 (the Fajr alarm card);
  - B-400 (the adhan inside the app, commit df1638c).
- Adds the phone-only steps to `docs/team/phone_test_checklist.md`.

| Batch | Developer A (database lane) | Developer B (app lane) | Checklist items closed |
|---|---|---|---|
| 1 | **R5-1** The QC's attendance sheet tells the truth, and saves both marks at once (B-288, B-378, B-403, B-405). Migration `…0500` | **R5-2** Dates and times that say which day and whose time (B-289, B-312, B-315, B-317) | code #96, #436; design #393 (P1), #394, #67 |
| 2 | **R5-3** The Admin is told when payments, pushes or jobs fail (B-301). Migration `…0600` | **R5-4** Plain error messages; one style for actions that cannot be undone (B-313, B-311) | code #614, #615, #623 (P1), #701, #702, #703, #714 (P1), #715 (P1), #721 (P1), #38, #155; design #304 (P1, with R5-1), #314, #324, #84 (P1) |
| 3 | **R5-5** One main action: Admin Payroll and the complaint page (B-290 closing B-167, B-306). Migration `…0700` | **R5-6** Join class shows the real state, the same on Home and Today (B-302, B-129 copy) | design #101 (P1), #253 (P1), #261, #384, #260 (P1), #387 |
| 4 | **R5-7** Office accounts sign in with an authenticator code (B-299 part 1). Migration `…0800` | **R5-8** Reports load in pages, with month headings and a chip per child (B-304, B-149 chips) | design #764 (P1), #201, #212, #213; code #507, #158, #160, #431, #449 |
| 5 | **R5-9** Deleting a parent account keeps the records the academy must keep (B-033). Migration `…0900` | **R5-10** Homework: this week first; carried fixes (B-199, B-406, B-407, B-408) | design #142 (P1), #19 (P1, with R5-8) |
| 6 | **R5-11** The server checks time zones, minutes and text lengths (B-404, B-377, B-402). Migration `…1000` | **R5-12** Error handlers, safe sign-out, chat offline (B-327, B-326, B-382) | code #407 (P1), #380 (P1), #382, #72, #84 (with R5-4), #213 (P1), #87, #88, #89, #337, #187, #517 |

Migrations, in full:
- `20261270000500_attendance_one_call.sql`
- `20261270000600_health_alerts.sql`
- `20261270000700_payroll_approve_reason.sql`
- `20261270000800_office_mfa.sql`
- `20261270000900_parent_erase_keeps_records.sql`
- `20261270001000_input_limits.sql`

### Files per batch

- **Batch 1**
  - A (R5-1):
    - new migration `…0500`;
    - new `supabase/tests/attendance_one_call_check.sql`;
    - `supabase/tests/qa_verify_r2_probe.sql`;
    - `docs/team/db_checks.sh`, `.github/workflows/ci.yml`, `dist/rattil_database.sql`;
    - `app/lib/features/qc/attendance_sheet.dart`;
    - `app/lib/data/reports_repository.dart`;
    - new `app/test/attendance_sheet_hints_test.dart`.
  - B (R5-2):
    - `app/lib/features/office/oversight_screens.dart`;
    - `app/lib/core/office_time.dart`;
    - `app/lib/features/qc/qc_reports_lists.dart`;
    - `app/lib/features/qc/weekly_report_screen.dart`;
    - new `app/test/office_dates_test.dart`;
    - office test updates (`oversight_test.dart`, `office_ux_test.dart`, `coordinator_flow_test.dart`).
- **Batch 2**
  - A (R5-3):
    - new migration `…0600`;
    - new `supabase/tests/health_alerts_check.sql`;
    - new `supabase/functions/_shared/log.ts` and `log_test.ts`;
    - `stripe-webhook`, `pk-webhook`, `livekit-webhook` and `push-dispatch` `index.ts`;
    - `db_checks.sh`, `ci.yml`, `dist/…`;
    - `go_live_checklist.md`, `README.md`.
  - B (R5-4):
    - `app/lib/shared/text_dialog.dart`, `app/lib/shared/async_view.dart`;
    - every app screen with a copied error mapping (`account_screen.dart`, `modules_screen.dart`, `admin_screens.dart`, `learner_tabs.dart`, `teacher_today_screen.dart`, `requests_screen.dart`, `complaints_screen.dart`, …);
    - `consents_card.dart`, `staff_person_screen.dart`, `class_actions.dart`, `billing_screens.dart`;
    - new `app/test/error_messages_test.dart`.
    - Developer A changes no Dart file in this batch.
- **Batch 3**
  - A (R5-5):
    - new migration `…0700`;
    - new `supabase/tests/payroll_reason_check.sql`;
    - `db_checks.sh`, `ci.yml`, `dist/…`;
    - `app/lib/features/admin/admin_screens.dart`, `app/lib/data/admin_repository.dart`, `app/lib/shared/complaints_screen.dart`;
    - new `payroll_actions_test.dart` and `complaint_actions_test.dart`;
    - office test updates.
  - B (R5-6):
    - new `app/lib/shared/join_state.dart`;
    - `join_class.dart`, `today_classes_list.dart`, `next_class_card.dart`, `home_front.dart`;
    - `learner_tabs.dart`, `parent_home_screen.dart`;
    - new `app/test/join_state_test.dart`;
    - family test updates.
- **Batch 4**
  - A (R5-7):
    - new migration `…0800`;
    - new `supabase/tests/office_mfa_check.sql`;
    - `supabase/config.toml`;
    - `db_checks.sh`, `ci.yml`, `dist/…`, `go_live_checklist.md`;
    - `app/lib/core/session.dart`, `router.dart`, `app.dart`;
    - new `app/lib/features/auth/second_step_screen.dart`;
    - `settings_screens.dart`;
    - new `second_step_test.dart`.
  - B (R5-8):
    - `app/lib/data/reports_repository.dart`, `homework_repository.dart`;
    - `app/lib/shared/reports_list.dart`, `app/lib/features/qc/qc_reports_lists.dart`;
    - new `reports_paging_test.dart`.
- **Batch 5**
  - A (R5-9):
    - new migration `…0900`;
    - new `supabase/tests/parent_erase_check.sql`;
    - `supabase/functions/delete-account/index.ts`;
    - `db_checks.sh`, `ci.yml`, `dist/…`;
    - `app/lib/features/parent/account_screen.dart`, `account_repository.dart`;
    - new `delete_account_copy_test.dart`.
  - B (R5-10):
    - `app/lib/features/learner/learner_tabs.dart`;
    - `app/lib/features/teacher/teacher_today_screen.dart`;
    - `app/lib/features/reader/quran_audio.dart` (and `quran_media_session.dart` if needed);
    - `app/test/attendance_sheets_test.dart`;
    - new `homework_this_week_test.dart`;
    - `teacher_card_actions_test.dart`, `quran_player_bar_test.dart`.
- **Batch 6**
  - A (R5-11):
    - new migration `…1000`;
    - new `supabase/tests/input_limits_check.sql`;
    - `db_checks.sh`, `ci.yml`, `dist/…`;
    - `app/lib/features/parent/onboarding/onboarding_screen.dart` and `onboarding_controller.dart`;
    - `app/lib/features/qc/class_report_screen.dart`, `app/lib/data/reports_repository.dart`;
    - new `onboarding_zone_test.dart` and `minutes_taught_test.dart`.
  - B (R5-12):
    - `app/lib/main.dart`, `app/lib/app.dart`, `app/lib/core/session.dart`;
    - new `app/lib/core/error_reporting.dart` and `local_drafts.dart`;
    - `app/lib/shared/role_shell.dart`;
    - `app/lib/shared/chat_screens.dart`, `app/lib/data/chat_repository.dart`;
    - new `reliability_test.dart`.

## Count

**This round closes 49 checklist gaps, 19 design and 30 code, of the 282 open.**

| | Closed this round |
|---|---|
| Design (19) | #19, #67, #84, #101, #142, #201, #212, #213, #253, #260, #261, #304, #314, #324, #384, #387, #393, #394, #764 |
| Code (30) | #38, #72, #84, #87, #88, #89, #96, #155, #158, #160, #187, #213, #337, #380, #382, #407, #431, #436, #449, #507, #517, #614, #615, #623, #701, #702, #703, #714, #715, #721 |

- **P1 among them: 16.** Design #19, #84, #101, #142, #253, #260, #304, #393, #764. Code #213, #380, #407, #623, #714, #715, #721.
- **Started but not closed:**
  - design #782 (B-033 now; B-034 in R6);
  - design #765 (recovery codes, B-401 in R6);
  - code #717 and #718 (the handlers are R5-12; the crash tool waits for Q5-2).
- **Re-verified by QA in Batch 0** (already counted as fixed in R4): design #10, #367 and code #342 (B-279); design #312 and #661 (B-284).
- **The two gaps with no backlog item now have one, for R6:**
  - B-409: code #225, a race-condition stress test pattern;
  - B-410: code #846, a CI check that no applied migration is edited, after the merge to `main`.
- **After R5:** 233 open gaps.
  - 32 wait for the owner or the lead (listed in `checklist_summary.md`).
  - The rest are in the backlog.

## Stays for R6
**First in line, in this order:**
1. B-034, deletion at the end of the paid period. It closes design #782 with B-033.
2. B-401, office recovery codes. It closes design #765.
3. B-242, demo data tells one story. It closes design #396 with R5-1.
4. B-041 and B-042, holidays and Ramadan. They must be built and verified before 1 Feb 2027, and wait only for Q5-1.
5. The non-checklist P1 product items carried from R4:
   - B-023, then B-024: add a learner;
   - B-029: placement gate;
   - B-027: safeguarding case handling;
   - B-296: a parent reports a concern from Account;
   - B-297: one adult only;
   - B-295: the team is told on pause or stop;
   - B-300: Play alarm permission;
   - B-035 and B-036: leave and cover.
6. B-043, the prayer blocks and clock-change check (before 28 Feb 2027).

**Then the P2 checklist tasks, in this order:**
1. B-321 (R4-50), offline is said: #336, #652, #654, #76, #141, #452, #789.
2. B-320 (R4-49), drafts and a leave check: #285, #322, #611, #664.
3. B-310 (R4-39), one empty state: #20, #334, #894.
4. B-319 (R4-48), number keyboard and checks: #288, #303.
5. B-324 (R4-53), accessibility checks: #547, #972, #989, #990, code #786.
6. B-309 and B-308 (R4-38, R4-37), gutter and safeguarding band: #1, #3, #6, #25, #27, #40, #161, #565, #979.
7. B-334 (R4-63), former staff lose the chat: code #541.
8. B-322 (R4-51), stars read as one sentence: #541, #550.
9. B-328 (R4-57), learner PIN: #763, #769, code #506, #509.

**Then the rest of the round 4 P2 and P3 items**, and B-411 (report detail cards, the rest of B-149).

## Questions for the owner

Short answers are enough. Until an item is answered, it is not scheduled.

- **Q5-1 (urgent, was Q4-2): holidays and Ramadan.**
  - Which days does the academy close (Eid and other holidays)?
  - In Ramadan, do class times move, and for whom?
  - B-041 and B-042 must be live before 1 Feb 2027 and cannot start without this.
- **Q5-2 (was Q4-26): crash reports.**
  - May we use Firebase Crashlytics (the Firebase project already exists) or Sentry?
  - It needs a line in the privacy notice.
  - R5-12 gets the app ready, so the tool is one change. This closes code #717, #718, #869, #895 and #896.
- **Q5-3: the email account.**
  - Please create the email account you chose (Resend, EU region) and give the lead a test key.
  - The legal notices and receipts by email (B-019, design #429 and #841, both P1) cannot be built and tested without it. Live sending also needs the `mail.` subdomain records.
- **Q5-4: how long we keep a deleted family's records.**
  - After R5-9, a deleted family's payments, notices, consents and attendance are kept with no names. How long?
  - For example, 6 years for payments, as UK accounting rules usually expect. Please check with the lawyer.
  - Until you say, nothing is purged.
- **Q5-5: office sign-in codes.**
  - R5-7 asks the Admin and the Coordinators for an authenticator code at sign-in.
  - The server rule that refuses office actions without the code ships switched **off**. The Admin turns it on in Settings once everyone has set it up. Is that all right?
  - Until recovery codes exist (B-401, R6), a lost phone is reset by you in Supabase. This changes B-299's earlier wording ("on by default in live").
- **Q5-6: a placement assessment that does not run.**
  - R5-1 gives no makeup credit for it. The family and the Coordinator are told, and the Coordinator books a new assessment time. Is that right?
  - We are going ahead with it unless you say otherwise.
- **Still open from round 4.** These block backlog items, not this round:
  - Q4-1 one adult per family;
  - Q4-3 staff pay when classes do not run;
  - Q4-4 seat while paused;
  - Q4-5 consent withdrawn;
  - Q4-6 third time change;
  - Q4-7 currency after a move;
  - Q4-8 course complete;
  - Q4-9 monthly report timing;
  - Q4-10 plan change timing;
  - Q4-11 old homework;
  - Q4-12 credit and refund limits;
  - Q4-13 Coordinator contact details;
  - Q4-14 save offers;
  - Q4-15 Admin writes QC reports;
  - Q4-16 QC targets (design #484);
  - Q4-17 parent ratings;
  - Q4-18 Meet links;
  - Q4-19 early weekly report;
  - Q4-20 "Reading" or "Recitation" (design #382);
  - Q4-21 "Placement class";
  - Q4-22 Donate and Scholars on Account;
  - Q4-23 Urdu screens (design #424);
  - Q4-24 in-app video in the launch build (code #996);
  - Q4-25 CAPTCHA;
  - Q4-27 usage counts (design #250, #450).
  - The texts are in `reviews/round4/plan.md`.

**For the owner (accounts and money, unchanged from round 4):**
- MFA and a second admin on every account (code #611, #974);
- who may reach production (#873);
- the religious-content licences (#994);
- budget alerts (#674);
- branch protection and a staging project (#612, #843, #239, #851, #872);
- a pen test (#604, #605);
- Supabase network restrictions (#610);
- a security contact (#619, design #799);
- domain auto-renew (#697);
- an uptime monitor (#719);
- the Stripe payment methods (design #831, #833);
- a cheap-phone pass (#626, #783).
- See "For the owner" in `reviews/round4/plan.md`.
