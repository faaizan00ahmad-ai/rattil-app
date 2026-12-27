# Rattil UX build backlog (from the four UX reviews)

Prepared by the project manager on 22 Dec 2026. Inputs: UX review 1 Families (Parent and Learner), review 2 Teaching (Teacher and QC), review 3 Office (Coordinator and Admin), review 4 Public (Reader, Explore, Scholar). Context: `docs/team/backlog.md` (B-001 to B-098), `docs/team/CHARTER.md`, `docs/03-business-rules-and-compliance.md`.

Owner questions are in `owner_questions.md` (Q-01 to Q-42). This file does not change `docs/team/backlog.md`; the lead copies these items in when the owner accepts them.

## How to read this

- **Ids.** New items are B-099 to B-245 (the old backlog ends at B-098). Where a finding is already an old item, the old id is kept and listed under "Existing items these reviews touch" instead of making a duplicate.
- **Source.** R1 = review 1 Families, R2 = review 2 Teaching, R3 = review 3 Office, R4 = review 4 Public, then the section (R1 uses section numbers, R2 the finding ids such as X1 or DR1, R3 the page name, R4 the section letters).
- **Priority.** The highest that any report gave. P0 broken, P1 business-critical, P2 important, P3 nice.
- **Size.** S is half a day or less, M about a day. The only L is blocked and will be split once the owner decides.
- **Status.** `todo`; `in progress (…)` for work already started; `done`. On 2026-12-23 the owner decided every open question (`owner_questions.md`), so every former `blocked: Q-x` is now `todo (unblocked: Q-x decided)` and its decision is the first acceptance line, marked "Decision (2026-12-23, …)".
- **New on 2026-12-23.** The owner's new features are B-246 to B-271 ("Theme 12"), B-272 comes from Q-24 and B-273 from the go-live review. The Batch 4 plan is below Batch 3. What is needed from outside before launch is in `docs/team/go_live_checklist.md`.
- **Proof.** Unless an item says otherwise, every item is tested in demo mode (no Supabase config, the demo people in `lib/core/demo_people.dart`) at 390 x 844 and 360 x 740 with no overflow, `flutter analyze && flutter test` stays green, and items that touch the database also pass `docs/team/db_checks.sh` (ends with `DB CHECKS OK`).
- **Paths** are under `app/lib/` unless they start with `supabase/`.

## Totals

| Priority | New items | In progress (screen auditor) | In progress (companion dev) | Blocked on the owner | Open, no decision needed |
|---|---|---|---|---|---|
| P0 | 2 | 1 | 0 | 0 | 1 |
| P1 | 40 | 9 | 5 | 1 | 25 |
| P2 | 93 | 1 | 3 | 14 | 75 |
| P3 | 12 | 0 | 0 | 5 | 7 |
| **Total** | **147** (B-099 to B-245) | **11** | **8** | **20** | **108** |

Totals as of 22 Dec. On 23 Dec all 20 blocked items were unblocked (B-186 split into seven), and B-246 to B-273 were added (28 items).

Existing items changed by these reviews: B-038 and B-051 raised from P2 to P1, B-086 raised from P2 to P1 (B-051 is in progress with the screen auditor, so the screen auditor has 12 items in all). Sizes of the new items: 90 S, 56 M, 1 L (blocked, split once decided).

## Build batches

Dev A and Dev B are the two developers who are now on the screen auditor and companion dev work; each finishes the in-progress items first. Estimates count S as half a day and M as one day.

### Batch 1: P0 and P1 that need no decision (about 23 dev-days, about 11 to 12 each)

**Dev A: class flow, night shift, time zones, live data.** Main files: `data/classes_repository.dart`, `data/class_item.dart`, `core/clock.dart`, `features/teacher/teacher_today_screen.dart`, `features/teacher/lesson_log_screen.dart`, `data/teacher_repository.dart`, `features/qc/qc_today_screen.dart`, `features/qc/start_class_sheet.dart`, `features/qc/class_report_screen.dart`, `features/qc/meeting_links_screen.dart`, `data/class_link_repository.dart`, `shared/chat_screens.dart` (header), a new live-data provider, `features/office/oversight_screens.dart` (time and live parts only).

| Order | Id | Title | Pri | Size |
|---|---|---|---|---|
| 1 | B-122 | Teacher and QC "Today" is tonight's shift, with "Still to do" | P0 | M |
| 2 | B-124 | Staff see the family's local time | P1 | M |
| 3 | B-130 | Joining a class accepts it | P1 | S |
| 4 | B-132 | QC card shows the Teacher's and learner's status | P1 | S |
| 5 | B-038 | Teacher not joined: Start class warning and Coordinator alert (existing, now P1) | P1 | S |
| 6 | B-172 | Rename the two "late" settings (labels only; B-133 reads the same key) | P1 | S |
| 7 | B-133 | Late start state and Coordinator alert | P1 | M |
| 8 | B-131 | A waiting Teacher can remind the QC; the class opens when it starts | P1 | M |
| 9 | B-134 | Daily report only after the class, with remarks and ratings checked | P1 | M |
| 10 | B-135 | Remarks start from "Last time" | P1 | M |
| 11 | B-138 | Start with the Team room | P1 | M |
| 12 | B-156 | Office screens update by themselves (builds the live layer B-157 reuses) | P1 | M |
| 13 | B-125 | Office times show the family time and Pakistan time (uses B-124's helper) | P1 | M |

About 11 days.

**Dev B: accounts, office tools, payroll, scholars, donations, demo.** Main files: `features/auth/*`, `core/router.dart`, `core/session.dart`, `features/reader/enroll_screen.dart`, `features/parent/onboarding/onboarding_controller.dart`, `features/admin/admin_screens.dart`, `data/admin_repository.dart`, `data/oversight_repository.dart`, `features/coordinator/allotment_screen.dart`, `features/coordinator/requests_screen.dart`, `features/coordinator/slots_overdue_screens.dart`, `features/scholars/*`, `data/scholars_repository.dart`, `features/donations/*`, `data/donations_repository.dart`, `data/sample_data.dart`, `core/demo_people.dart`, new files in `supabase/migrations` and `supabase/functions`.

| Order | Id | Title | Pri | Size |
|---|---|---|---|---|
| 1 | B-241 | Demo: a new family sees its own "waiting for a team" state | P1 | S |
| 2 | B-114 | Forgot password for parents and readers | P1 | M |
| 3 | B-118 | Enrol keeps the reader's tabs until onboarding is finished | P1 | M |
| 4 | B-161 | Attendance-sheets card lists every team | P1 | S |
| 5 | B-162 | Pay lines count the same classes as the attendance sheet | P1 | M |
| 6 | B-163 | QC scores agree with their class lists | P1 | M |
| 7 | B-170 | Settings split into groups (after the screen auditor's B-171 confirmations land in the same file) | P1 | M |
| 8 | B-174 | Allot sheet shows payment trouble | P1 | S |
| 9 | B-176 | Team editor offers only free staff and shows gender | P1 | S |
| 10 | B-173 | Coordinator books makeups from the team's free slots | P1 | M |
| 11 | B-233 | Full-screen answer composer for scholars | P1 | M |
| 12 | B-234 | Scholar "About me" and call length are separate | P1 | S |
| 13 | B-235 | A call with no Meet link is flagged | P1 | M |
| 14 | B-086 | A donor can stop a monthly gift (existing, now P1) | P1 | M |
| 15 | B-120 | Staff person page (needs B-030 from the R3 plan; if B-030 is not done, move to Batch 2) | P1 | M |

About 12.5 days. B-023 (Add a learner) stays in the R3 plan where it already sits.

Overlap to watch: `features/admin/admin_screens.dart` is touched by the screen auditor (B-100, B-171), Dev B (B-170, B-176, B-120) and Dev A (B-172 labels). Order: B-171 and B-100 first, then B-172 (small), then B-170 splits the file. `features/office/oversight_screens.dart`: Dev A only in Batch 1.

### Batch 2: unblocked P1 items, then P2 items with the most value (about 36 dev-days, about 18 each)

Blocked items join this batch as soon as their question is answered: B-148 (Q-25) and B-165 (Q-17) go to Dev A; B-115 (Q-28), B-195 (Q-33), B-203 (Q-30) go to Dev B. (All answered on 2026-12-23; these items now sit in Batch 4.)

**Dev A: design system and staff screens.** Main files: `core/theme.dart`, `shared/role_shell.dart`, `shared/async_view.dart`, new `core/formats.dart`, `features/qc/qc_home_screen.dart`, `features/admin/admin_home_screen.dart` (tabs only), `shared/timetable_list.dart`, `shared/report_pdf.dart`, `shared/notice_pdf.dart`, `features/teacher/*`, `features/qc/*`.

B-109 (first, so everyone uses the new formatter), B-108, B-101, B-102, B-103, B-104, B-105, B-107, B-113, B-123, B-157, B-136, B-137, B-139, B-143, B-144, B-145, B-146, B-152, B-158. About 16.5 days, plus B-148 and B-165 when unblocked.

**Dev B: family, office, public and scholars.** Main files: `features/parent/account_screen.dart`, `shared/today_classes_list.dart`, `shared/reports_list.dart`, `features/learner/learner_tabs.dart`, `features/parent/onboarding/*`, `features/coordinator/*`, `features/office/oversight_screens.dart`, `shared/complaints_screen.dart`, `shared/my_pay_screen.dart`, `features/admin/*` (not `admin_home_screen.dart`), `features/reader/*`, `features/companion/prayer_screen.dart`, `features/scholars/*`, `data/sample_data.dart`.

B-111, B-119, B-126, B-149, B-159, B-160, B-166, B-168, B-175, B-177, B-179, B-180, B-181, B-189, B-191, B-193, B-196, B-199, B-217, B-221, B-223, B-231, B-236, B-238, B-242, B-243. About 19.5 days, plus B-115, B-195, B-203 when unblocked.

Overlap to watch: B-105 (Dev A, profile menu in `shared/role_shell.dart`) links to B-193 and B-221 (Dev B, the Account pages); Dev B keeps the old Account entry points until B-105 lands. B-104 (Dev A) touches `features/admin/admin_home_screen.dart` and `features/qc/qc_home_screen.dart`; Dev B does not edit those two files in this batch. B-143 (Dev A) and B-144 both live in `shared/timetable_list.dart`, so both stay with Dev A.

### Batch 3: P2 polish and P3 (about 21 dev-days, about 10 to 11 each)

**Dev A: staff, family and sign-in polish.** B-112, B-116, B-117, B-127, B-140, B-141, B-142, B-147, B-150, B-194, B-197, B-198 (now in progress with the Families/Welcome developer), B-200, B-201, B-202, B-244. About 8.5 days. The formerly blocked B-106, B-151, B-164, B-167, B-169, B-245 moved to Batch 4.

**Dev B: office and public polish.** B-121, B-178, B-182, B-184, B-185, B-211, B-212, B-214, B-215, B-216, B-218, B-219, B-222, B-225, B-226, B-227, B-228, B-230, B-232, B-237. About 12 days. The formerly blocked B-183, B-186 (split first), B-187, B-213, B-220, B-224, B-229, B-239, B-240 moved to Batch 4.


### Batch 4: items unblocked by the owner's decisions of 2026-12-23 (about 19.5 dev-days, S = half a day, M = one day)

Every question in `owner_questions.md` was decided on 2026-12-23. These are the items that were waiting on a decision. Developers are not assigned here; the lead assigns them. Do the P1 items first (B-148, B-273), then money and pay (B-165, B-167, B-164), then the rest in the order listed. The new owner features (B-246 to B-271) are already in progress with their area developers and are not part of this batch.

**Teaching**
- B-148 (P1, M) Who scores the placement assessment: Q-25 says the Teacher, as docs/03; it shapes every new learner's first class.
- B-272 (P2, S, new from Q-24) Unaccepted classes alert the Coordinator 30 minutes before: closes the gap where nobody notices a class no Teacher accepted.
- B-151 (P2, M) Course-aware remarks picker: Q-29 yes; makes progress and weekly reports reliable.
- B-169 (P3, S) What "Excused" means for pay: Q-27 paid, no deduction, makeup within 7 days.
- B-245 (P3, S) Weekly report day in the copy: Q-26 Monday to Sunday, sent by Monday evening.

**Pay and scores**
- B-165 (P2, S) Pay in US dollars: Q-17; every Teacher and QC sees it monthly.
- B-167 (P2, S) "Approve anyway" asks why: Q-20; an audit trail for paying without sheets.
- B-164 (P2, S) "How the score works": Q-21 weights 40/30/30 minus 10 per overdue complaint.

**Office**
- B-203 (P2, S) Complaint routing: Q-30; billing and complaints about staff stop landing with the Teacher's partner.
- B-187 (P3, S) Free slots by market: Q-23 two groups in one shift.
- B-186a to B-186g (P2, 4 M and 3 S) Style A Office on wide screens: Q-14; the office works on a computer all day. Do B-186a and B-186b first.

**Accounts and families**
- B-273 (P1, S, new) iOS opens rattil:// links: without it the reset email and the Stripe return do nothing on iPhones.
- B-115 (P2, S) Staff forgot password: Q-28 email reset plus the Admin button; built now, live sending at volume with the email account.
- B-019 (P1, M, reopened) Legal notices by email: Q-06 Resend (EU); built against a test key, live once the account exists.
- B-195 (P2, S) Download my data as a JSON file: Q-33; stops personal data going to the clipboard.
- B-220 (P2, S) Learn "How it works" and FAQ: Q-32, Q-42; no free-class promise, our drafted course lines.
- B-240 (P3, S) Age for free accounts: Q-34 16+, under-18s through a parent.

**Public side and content**
- B-229 (P2, S) Review step before a live donation: Q-39; pairs with the donations work (B-269).
- B-224 (P2, S) Default prayer method per country: Q-35 asks the mosque timetable, Karachi/Hanafi for PK and IN, MWL elsewhere.
- B-213 (P2, S) Copy and Share an ayah: Q-40 Arabic with reference and source.
- B-183 (P2, S) Read-side review record: Q-05; the lock that keeps unreviewed text out of live builds.
- B-076 (P2, S, `backlog.md`) Basmala decision recorded with the review: Q-05 header approved.
- B-094 (P3, S, `backlog.md`) Reviewer's name hidden from guests: Q-02.
- B-106 (P3, S) Hide Donate for staff: Q-31.

**Scholars**
- B-239 (P2, M) Scholar time off and no-shows; moves and cancels via the Admin: Q-38.

Not in Batch 4: B-066 (LiveKit) is closed for launch by Q-13 (stay on Meet).

---

## Existing items these reviews touch

No new id is made for these. The reviews add acceptance criteria or raise the priority.

| Id | Title (old backlog) | What the reviews add | Change |
|---|---|---|---|
| B-023 | Add a learner after sign-up | R1 §10 P1: the "Add a learner" button under the learner cards, behind the `parent_add_learner` module, opens the same form and the price review. | Add that criterion. Stays in the R3 plan. |
| B-025 | Stop classes for one learner at month end | R1 §12 asks "stop one learner" (owner question in R1). docs/03 already covers it via B-025; not a new question. | None. |
| B-031 | Reason when attendance differs from the join record | R2 A3. | None (already P2, R3 plan). |
| B-038 | Teacher not joined alerts | R2 Q1, SC2: warn on Start class "Ustadha Amina has not accepted / joined". | **P2 to P1** (R2 gave Q1 P1). Batch 1, Dev A. |
| B-039 | Makeup credits expire sensibly and parents book them | R1 §11 (credits left shown), R3 Requests (book from free slots). Coordinator booking is the new B-173; the parent side stays B-039. | None. |
| B-044 | Pause for travel | R1 §12 asks for "pause for holidays". docs/03 rule: pause up to 1 month a year. | None. |
| B-046 | Allotment queue ageing and Offer another time | R3 Allotment: "Waiting 2 of 7 days", warn at 5, bad at 7, oldest first. | Add that criterion. |
| B-048 | QC rates the Teacher in the weekly report | R2 RP3. | None. |
| B-051 | Late means 10 minutes | R2 A1 P1: the attendance sheet suggests Late at 5 minutes; must use 10 (Late) and 20 (Absent) from the Admin setting and show the minutes. | **P2 to P1; in progress (screen auditor).** Criteria below. |
| B-052 | Daily report overdue after 2 hours | R2 Q8: countdown on cards is B-137. | None. |
| B-053 | Join class says why it can't open | R1 §5: early-join copy. Done inside B-129. | Close together with B-129. |
| B-062 | Homework tab shows all homework | R1 §17 wants only this week actionable. B-199 replaces the display; all homework stays reachable under "Earlier". | Superseded by B-199. |
| B-076 | Basmala display decision | R4 D. The display switch is B-210 (OFF by default); turning it on needs Q-05. | None. |
| B-083 | Prayer-time notifications | R4 Q asks for prayer reminders: already this item. | None. |
| B-086 | A donor can stop a monthly gift in the app | R4 J, O P1: the delete dialog says gifts stop but the donor cannot stop one. | **P2 to P1.** Batch 1, Dev B. |
| B-089 | Demo billing numbers match the server | R3 demo dashboard numbers. B-243 covers the dashboard. | None. |

### B-051 · P1 · S · done (teaching dev: values from the Admin setting, minutes shown) — Late after 10 minutes, Absent after 20, shown with the minutes
- Source: R2 A1 (P1); old B-051, D3. Roles: QC, Teacher (pay), Admin (payroll). Decision: none (docs/03 and D3).
- Files: `features/qc/attendance_sheet.dart`, `data/qc_repository.dart`, settings read, new migration if the seed still says 15.
- Acceptance:
  - [ ] Demo, QC Sana, attendance sheet: Teacher joined 8 minutes after start shows "Joined 2:13 · 8 min after start → Present"; at 11 minutes it suggests Late; with no join by 20 minutes it suggests Absent.
  - [ ] The values come from the Admin setting (Late 10, Absent 20 by default), not from constants; changing the setting in demo changes the suggestion.
  - [ ] SQL: `late_after_minutes` is 10 in a fresh database; a check-in at +11 minutes counts as late (old B-051 criterion).
  - [ ] Widget test covers 8, 11 and 21 minutes.

---

## Theme 1: Shared design system

### B-099 · P0 · S · in progress (screen auditor) — Selected chips are readable
- Source: R1 §3 Add a learner, §15 Donate (P0); R3 Across, Allotment (P1); R4 A, H, M, N, O (P1). Roles: all. Decision: none.
- Files: `core/theme.dart`, a widget test.
- Acceptance:
  - [ ] A selected ChoiceChip shows a white label on the black pill (contrast at least 4.5:1) on: onboarding class time, Donate amount, Allotment time chips, Modules role filter, Tasbeeh target, Book a call day, Q&A Library topic.
  - [ ] Unselected chips keep ink text on glass.
  - [ ] A widget test pumps one selected ChoiceChip and checks its label colour is white.

### B-100 · P1 · M · in progress (screen auditor) — Dialogs and sheets are solid; form fields do not collide
- Source: R3 Across (dialogs, form fields), Staff (Pay, Invite, Change team), Settings (Plan prices). Roles: Coordinator, Admin; all roles see dialogs. Decision: none.
- Files: `core/theme.dart` (dialog and bottom sheet themes), `features/admin/admin_screens.dart`, `shared/text_dialog.dart`.
- Acceptance:
  - [ ] Every dialog and bottom sheet uses a near-solid surface (white 92 to 96 percent, blur) with a darker scrim; text behind does not show through (check Remind QC, Pay, Invite staff, Change team, Plan prices, Bonus, pay-line sheet).
  - [ ] Fields in dialogs have a 12 px gap and the label sits above the field; no label touches the field above; "Female teacher extra" is not cut.
  - [ ] Plan prices opens as a small table: one row per currency, columns "Price" and "Female teacher extra".
  - [ ] Cards elsewhere keep the clear glass.

### B-101 · P2 · M · done (Dev A, Batch 2; office dev: admin staff, payroll sheet, monitor and QC issue pills use StatusPill) — One set of status colours
- Source: R2 X4, TT2, C2, SC3; R3 Across (status pills), Complaints (due time), Payroll (mint warning); R1 §6 (purple Assessment). Roles: all staff, Parent. Decision: none.
- Files: `core/theme.dart` (status pill styles), `features/teacher/teacher_today_screen.dart`, `shared/timetable_list.dart`, `shared/complaints_screen.dart`, `features/qc/start_class_sheet.dart`, `features/admin/admin_screens.dart`.
- Acceptance:
  - [ ] Four pill styles only: neutral (ink on white), warn, bad, good (good only for finished things).
  - [ ] No mint, purple or blue fills remain: the "classes to accept" banner, the Meet "Admit only" notice, the Assessment chip, course stripes and the payroll "not submitted" note use glass with ink, or the warn style.
  - [ ] Due chips use one rule everywhere (QC and office complaints, reports): neutral when more than 24 hours away, warn under 24 hours, bad when overdue.
  - [ ] "With QC" is neutral, not green.

### B-102 · P2 · S · done (Dev A, Batch 2; office dev: Staff, Teams, payroll, monitor, Overdue and Consents use GutterList) — Theme polish: letter spacing, segmented buttons, one page gutter
- Source: R2 X5, X6; R3 Across (card edges); R1 §3 (segmented ticks). Roles: all. Decision: none.
- Files: `core/theme.dart`, list padding in shared list widgets.
- Acceptance:
  - [ ] bodyLarge, bodyMedium, bodySmall, labelLarge and labelMedium use letter spacing 0.
  - [ ] Segmented buttons show no tick when selected (black fill only), on Male/Female, "A child", "30 minutes" and every other segmented control.
  - [ ] Headings and cards line up on a 16 px page gutter on Teacher Today, QC Today, Staff, Teams and Account (cards have 0 horizontal margin inside padded lists).

### B-103 · P2 · S · done (Dev A, Batch 2; Hijri numbers left: companion file) — Contrast and smallest text size
- Source: R1 §4 (tab labels), §3 (disabled submit); R2 T5 (step row); R4 S (Hijri numbers). Roles: all. Decision: none.
- Files: `shared/role_shell.dart`, `features/teacher/teacher_today_screen.dart`, `features/companion/hijri_screen.dart`, `core/theme.dart`.
- Acceptance:
  - [ ] Unselected tab labels are 12 px in a colour with at least 4.5:1 contrast on the bar.
  - [ ] Teacher card steps not yet done ("You joined", "Learner joined") use ink2 at 13 px.
  - [ ] Hijri calendar Gregorian numbers use ink2 at 11 px.
  - [ ] No text in the app is smaller than 11 px (checked on QC and Admin tab bars after B-104).

### B-104 · P2 · M · done (Dev A, Batch 2 QC; office dev: Admin has five tabs, Settings in the profile menu) — Five tabs at most on QC and Admin
- Source: R2 X12; R3 Across (Admin tabs, P3). Roles: QC, Admin. Decision: none.
- Files: `features/qc/qc_home_screen.dart`, `features/admin/admin_home_screen.dart`, `shared/role_shell.dart`.
- Acceptance:
  - [ ] QC tabs: Today, Timetable, Reports, Team, Inbox; Inbox has two segments, Messages and Complaints, each with its unread count.
  - [ ] Admin has at most five tabs; Settings opens from the profile menu (B-105).
  - [ ] Tab labels are at least 11 px at 360 px wide.

### B-105 · P2 · M · done (Dev A, Batch 2; Settings entry for Admin and reader Scholars left) — App bar with a profile menu; sign out asks first
- Source: R1 §4; R2 X8, TM4; R3 Across (app bar); R4 A, J, W. Roles: all. Decision: Donate for staff is Q-31 (separate item B-106).
- Files: `shared/role_shell.dart`, `shared/my_pay_screen.dart` (link only).
- Acceptance:
  - [ ] The app bar shows at most the bell, one role shortcut (Quran for families and readers) and a profile button.
  - [ ] The profile menu shows the person's name and team, and holds My pay (Teacher and QC), Settings (Admin), Learner view (Parent), Donate, Scholars (reader), Sign out.
  - [ ] Sign out asks "Sign out of Rattil?" with Cancel and Sign out, for every role.
  - [ ] Staff title reads "Ustadha Amina · Team Amina" (demo).

### B-106 · P3 · S · todo (unblocked: Q-31 decided) — Hide Donate for staff roles
- Source: R2 X9; R4 O, W. Roles: Teacher, QC, Scholar, Coordinator, Admin. Decision: Q-31.
- Acceptance:
  - [ ] Decision (2026-12-23, Q-31): Donate is not shown in the Teacher, QC, Scholar, Coordinator and Admin work screens or in their Quran & Dhikr spaces. Parent, Learner and Reader Home keep the Donate tile, and the Welcome screen's Donate (no sign-in) stays for everyone (widget test per role).
  - [ ] If the owner says no: Donate is not shown anywhere for staff roles in demo; families and readers still see it.

### B-107 · P2 · S · done (Dev A, Batch 2) — Friendly error messages everywhere
- Source: R2 X11. Roles: all. Decision: none.
- Files: `shared/async_view.dart` and the screens that print `$e`.
- Acceptance:
  - [ ] No screen shows a raw exception; a failed load says "Could not load your classes. Check your internet." with Retry (wording per screen).
  - [ ] A test forces a repository error on Teacher Today and QC Today and finds the friendly text and Retry.

### B-108 · P2 · S · done (Dev A, Batch 2) — Correct plurals
- Source: R2 P2; R3 Across. Roles: all. Decision: none.
- Files: new helper in `core/formats.dart`; every count label.
- Acceptance:
  - [ ] "1 absence", "1 makeup", "1 learner", "1 late start", "1 report overdue", "1 complaint overdue"; plural for 0 and 2+.
  - [ ] Unit test of the helper; grep finds no `'1 ' +` style hand plurals left in the changed screens.

### B-109 · P2 · M · done (Dev A, Batch 2; office dev: admin, office and coordinator files use core/formats.dart) — One date and time format
- Source: R1 §9, §12, §14; R2 X7, N3; R3 Across (formats, pickers), Payroll (no-join flag), Notifications; R4 A, H, W. Roles: all. Decision: Q-16 sets only the staff default (the formatter has one switch), so not blocked.
- Files: new `core/formats.dart`, notifications, chat, payroll flag, Tasbeeh history, scholar profile, app locale en_GB.
- Acceptance:
  - [ ] Decision (2026-12-23, Q-16): 12-hour times for staff too; the staff switch defaults to 12-hour.
  - [ ] Times are 12-hour ("9:00 PM") and dates "Tue 22 Dec" everywhere, including notifications, chat, the payroll no-join flag and the scholar profile; lists use "Today", "Yesterday", then "Mon 21 Dec".
  - [ ] The app locale is en_GB, so any remaining date picker starts on Monday.
  - [ ] A notification about a class shows the same time as the class card (demo: Yusuf's reminder matches Today).
  - [ ] One switch for staff 24-hour time exists in code, default off until Q-16 is answered.

### B-110 · P1 · S · in progress (companion dev) — One money format and friendly time zone names
- Source: R4 A, O, T (money), A (time zone name); R1 §3 (recording price "+5 GBP"). Roles: Parent, Reader, Admin. Decision: none.
- Acceptance:
  - [ ] Money shows symbol, thousands separator and no pence for whole amounts: "£1,000", "£12,200", "CA$135", "£305"; pence kept when not whole ("£10.50").
  - [ ] The recording add-on shows "£5 a month" like other prices.
  - [ ] Time zones show a short name ("UK time (GMT)", "Ireland time", "New York time (EST)"), never "Coordinated Universal Time" or a raw code.
  - [ ] Unit tests of both formatters.

### B-111 · P2 · S · done (office dev) — Number inputs with units and limits
- Source: R3 Across (number inputs), Settings (no units; sibling discount 500 percent accepted). Roles: Admin. Decision: none.
- Files: `features/admin/admin_screens.dart`, `shared/text_dialog.dart`.
- Acceptance:
  - [ ] Setting edits and the bonus amount open a one-line field with a number keyboard, the current value filled in, the unit as suffix (hours, minutes, %, currency) and the allowed range under it.
  - [ ] Percentages outside 0 to 100 and negative minutes are refused with a message; SQL check constraint or RPC refuses them too.

### B-112 · P2 · S · done (teaching dev: QC Today tiles and timetable rows; office dev: QC score cards, dashboard and monitor tiles, monitor rows) — Tappable cards are announced as buttons
- Source: R3 Across (QC score cards). Roles: all (screen readers). Decision: none.
- Acceptance:
  - [ ] QC score cards, dashboard tiles and timetable rows that open something have a button role and a label (a widget test finds them with `find.bySemanticsLabel`).

### B-113 · P2 · S · done (Dev A, Batch 2) — PDFs work offline and match Style A
- Source: R1 §8 (fonts downloaded each time, old green); R2 DR5 (Arabic in notes, P3). Roles: Parent, QC. Decision: none.
- Files: `shared/report_pdf.dart`, `shared/notice_pdf.dart`, `shared/donation_receipt_pdf.dart`, `pubspec.yaml` assets.
- Acceptance:
  - [ ] Noto Sans and an Arabic font are bundled and loaded with rootBundle; a PDF made with the network off shows Arabic letters.
  - [ ] Headings use ink #1D1D1F with a thin grey rule; no green.
  - [ ] Arabic letters in QC notes show in the Arabic font at about 1.2x in the app report view.

## Theme 2: Auth and accounts

### B-114 · P1 · M · done — Forgot password for parents and readers
- Source: R1 §2 (P1); R4 B (P1). Roles: Parent, Reader. Decision: none to build. Live sending at volume needs an email provider (Q-06); the Supabase built-in sender works for testing.
- Files: `features/auth/login_screen.dart`, a new reset screen, `core/router.dart`.
- Acceptance:
  - [x] "Forgot password?" under the password field on parent and reader sign in; it asks for the email and calls the Supabase reset.
  - [x] It always says "If this email has an account, we have sent a link to reset your password." (no account check leak).
  - [x] The link opens a "Set a new password" screen (8+ characters, shown twice) that signs the person in.
  - [x] Demo mode shows the same message without sending.

### B-115 · P2 · S · todo (unblocked: Q-28 decided) — Staff forgot password
- Source: R2 L1. Roles: Teacher, QC, Coordinator, Admin, Scholar. Decision: Q-28.
- Acceptance:
  - [ ] Decision (2026-12-23, Q-28): both. Staff sign-in has "Forgot password?" with the same email flow and wording as B-114, and the staff person page (B-120) has "Send password reset" for the Admin (demo: shows "Reset link sent to …"). Live sending at volume needs the email account (go-live checklist).
  - [ ] Staff sign in has "Forgot password?": either the reset email (as B-114) or "Ask your Admin to reset it", per Q-28.
  - [ ] If Admin reset: the person page (B-120) has "Send password reset".

### B-116 · P2 · S · todo — Sign-in form polish
- Source: R1 §2 (empty fields, eye); R2 L2, L3; R4 B (reader title, eye). Roles: all. Decision: none.
- Files: `features/auth/login_screen.dart`.
- Acceptance:
  - [ ] Empty fields show "Enter your email" / "Enter your password" under each field, not "Wrong email or password".
  - [ ] Every password field has a show/hide eye.
  - [ ] Reader sign in is titled "Sign in" with "Your free Quran reading account" under it.
  - [ ] Staff sign in shows the wordmark and a small "Staff" chip; demo cards line up with the fields.

### B-117 · P2 · S · todo — Sign-up says what happens next and links the terms
- Source: R1 §2; R4 B. Roles: Parent, Reader. Decision: the age statement waits on Q-34 (not part of this item).
- Files: `features/auth/signup_screen.dart`, `features/reader/reader_signup_screen.dart`.
- Acceptance:
  - [ ] Decision (2026-12-23, Q-34): reader sign-up states "Free accounts are for people aged 16 and over" (B-240 adds the under-18 rule).
  - [ ] Parent sign up: "Next: tell us about your learners. You pay nothing until your Teacher and QC are ready."
  - [ ] Reader sign up: "By creating an account you agree to our Terms and Privacy notice" with both links (same targets as B-192).

### B-118 · P1 · M · done — Enrol keeps the reader's tabs until onboarding is finished
- Source: R4 I (P1). Roles: Reader, Parent. Decision: none (the role still changes; only when).
- Files: `features/reader/enroll_screen.dart`, `features/parent/onboarding/onboarding_controller.dart`, `core/session.dart`, server role change RPC.
- Acceptance:
  - [x] Demo reader taps Learn, then Continue: onboarding opens, and step 1 has "Back to reading"; the Quran, Adhkar and Tasbeeh tabs come back after it.
  - [x] The role becomes parent only when onboarding is submitted; a reader who stops keeps reading tabs, bookmarks and notes.
  - [x] SQL: before submit the profile role is still reader.

### B-119 · P2 · M · todo — "Your details": edit name, email, phone, time zone, password
- Source: R1 §10 (P3); R4 J (P2). Roles: Parent, Reader. Decision: none.
- Files: `features/parent/account_screen.dart`, reader account, `data/account_repository.dart`.
- Acceptance:
  - [ ] Account has "Your details" with Edit for name, phone, time zone (parent) and name (reader).
  - [ ] Email change sends a confirmation through Supabase; Change password asks for the new one twice.
  - [ ] Demo: the edits show at once and survive a restart of the demo session.

### B-120 · P1 · M · done (office dev: End employment and Reactivate added with B-030) — Staff person page
- Source: R3 Staff (P1, staff lifecycle). Roles: Admin. Depends on B-030 (deactivate). Decision: none.
- Files: `features/admin/admin_screens.dart`, `data/admin_repository.dart`.
- Acceptance:
  - [ ] Tapping a staff row opens a page with status (Invited / Active / Ended), role, team, pay, and a link "Modules for this person".
  - [ ] Actions: Resend invite (Invited only), Change role (confirm), End employment (confirm; calls B-030 so sign-in and data access stop; history stays).
  - [ ] Demo: ending Ustadh Bilal shows him as Ended and he no longer appears in team pickers.

### B-121 · P2 · S · done (office dev; the Team field in the Invite dialog is left out: a new Teacher joins a team from the team editor) — Staff list rows and the Invite dialog
- Source: R3 Staff (rows, avatars, Invite button, invite amount). Roles: Admin. Decision: whether Coordinators have pay follows Q-18 (not blocking: pay stays optional for Coordinators until answered).
- Acceptance:
  - [ ] Decision (2026-12-23, Q-18): Coordinators have a monthly salary line set by the Admin; Invite asks for the amount for Coordinators too.
  - [ ] Rows have two lines: "Teacher · Team Amina" and "$250 / month"; the missed-class rule moves to the pay sheet.
  - [ ] Initials skip honorifics (Ustadha Amina shows "A").
  - [ ] "Invite" sits next to the Staff heading and covers nothing.
  - [ ] Invite has an empty, required amount for Teacher and QC and a Team field.

## Theme 3: Night shift and time zones

### B-122 · P0 · M · done (Dev A, Batch 1) — Teacher and QC "Today" is tonight's shift, with "Still to do"
- Source: R2 X1 (P0). Roles: Teacher, QC. Decision: none (shift times are in docs/03).
- Files: `data/classes_repository.dart` (`today()`), `features/teacher/teacher_today_screen.dart`, `features/qc/qc_today_screen.dart`, `core/clock.dart`.
- Acceptance:
  - [ ] Staff Today covers 12:00 noon Pakistan time to 11:59 the next day, whatever the phone's zone; title "Tonight · Tue 22 → Wed 23 Dec".
  - [ ] Tests with the clock at 23:50 and 00:30 PKT show the same classes, remarks due, reports due, stats and Up next.
  - [ ] A "Still to do" group lists any class from the last 24 hours with remarks, attendance or report missing.
  - [ ] The tests do not depend on the time of day (charter rule).

### B-123 · P2 · S · done (teaching dev) — Timetable keeps the night shift together
- Source: R2 TT3. Roles: Teacher, QC. Depends on B-122. Decision: none.
- Acceptance:
  - [ ] In staff Timetable, classes from 00:00 to the shift end show under the previous evening with "after midnight".
  - [ ] The week total does not change.

### B-124 · P1 · M · done (Dev A, Batch 1) — Staff see the family's local time
- Source: R2 X2 (P1), M2, S1. Roles: Teacher, QC. Decision: none.
- Files: `data/class_item.dart` (add the learner's home zone), `data/classes_repository.dart`, Teacher and QC Today, Timetable, Students, `shared/chat_screens.dart`.
- Acceptance:
  - [ ] Under each class time on Teacher Today, QC Today, Timetable and Students: "2:05 AM · 9:05 PM Toronto" (short place or country name).
  - [ ] Chat header subtitle: "Family · Aisha · Sana (QC) · 9:14 PM in London".
  - [ ] A test with a Toronto and a London learner shows both correctly, including in a clock-change week.

### B-125 · P1 · M · done (Dev A: class monitor; office dev: allotment chips and makeup booking) — Office times show the family time and Pakistan time
- Source: R3 Across (time zones, P1), Allotment, Requests. Roles: Coordinator, Admin. Uses B-124's helper. Decision: Q-15 sets which time is shown first; until then the device's time first, both always shown. Not blocked.
- Files: `features/office/oversight_screens.dart`, `features/coordinator/allotment_screen.dart`, `features/coordinator/requests_screen.dart`.
- Acceptance:
  - [ ] Decision (2026-12-23, Q-15): both times always, the device's own time first (as built).
  - [ ] Class monitor, allotment time chips and makeup booking show "9:00 PM UK · 2:00 AM PKT".
  - [ ] A setting "Show office times in" (Pakistan / UK / this device) swaps the order.

### B-126 · P2 · S · todo — Onboarding time zone in words, changeable, checked
- Source: R1 §3. Roles: Parent. Uses B-110. Decision: none.
- Acceptance:
  - [ ] Step 1 shows "Your time zone: London (GMT)" with Change, which lists zones for the chosen country.
  - [ ] Country UK with America/Toronto shows a warning before Next.
  - [ ] Country is pre-selected from the phone locale (P3 part).

### B-127 · P2 · S · todo — Prayer breaks shown in staff Today
- Source: R2 T8. Roles: Teacher, QC. Depends on B-043 (prayer blocks). Decision: none (docs/03 prayer breaks).
- Acceptance:
  - [ ] A slim row "Fajr break 4:00 to 4:15 AM" appears in Today at the blocked time; same for Isha when inside the shift.

## Theme 4: Class flow (start, join, accept, attendance, reports)

### B-128 · P1 · S · done (teaching dev) — Nothing clipped on staff cards and headers
- Source: R2 X3 (P1), Q3, Q4 (labels), Q6, ML1, T6 (label). Roles: Teacher, QC. Decision: none.
- Acceptance:
  - [ ] Teacher status chip sits on its own line with short labels: To accept, Accepted, Waiting for QC, Join now, In class, Remarks due, Done; none cut at 390 or 360 px.
  - [ ] QC filter is a wrap of chips with counts ("All 3 · To start 2 · Live 0 · Report due 1 · Done 0"); nothing cut at 360 px.
  - [ ] QC Today date stays on one line; the Meet links button does not squeeze it.
  - [ ] Meet links buttons read "Chrome", not "Chrome in"; "Edit remarks" is not cut; stat tiles read "Live", "Due", "Complaints" at 360 px.

### B-129 · P1 · M · todo (screen auditor left it; not met: the Live now / Starts at copy is missing; not taken by the Families developer this round) — Parent Today shows each class's real status and refreshes itself
- Source: R1 §5 (P1, P2), sync table. Roles: Parent. Closes B-053's early-join part. Decision: none.
- Files: `shared/today_classes_list.dart`, `shared/join_class.dart`.
- Acceptance:
  - [ ] Each card shows "Live now · Join", "Starts in 8 min" or "Starts at 10:10 PM".
  - [ ] Join (black) shows only from 10 minutes before the start; earlier, tapping says "Maryam's class starts at 10:10 PM. Join opens 10 minutes before."
  - [ ] The list rebuilds every minute and on app resume (test with an injected clock).
  - [ ] Bold name, time on its own line, course as a small chip.
- Live now / Starts at copy and the minute refresh done in R5-6; the layout (bold name, course chip) is left.

### B-130 · P1 · S · done (Dev A, Batch 1) — Joining a class accepts it
- Source: R2 T1 (P1). Roles: Teacher. Decision: the accept deadline is Q-24 (not needed for this item).
- Files: `features/teacher/teacher_today_screen.dart`, `data/teacher_repository.dart`.
- Acceptance:
  - [ ] Join class on an unaccepted class accepts it and joins in one tap.
  - [ ] The Accept button shows only for classes more than 30 minutes away; nearer classes show Join.
  - [ ] SQL: after Join, the class has an accepted record for that Teacher.

### B-131 · P1 · M · done (Dev A, Batch 1) — A waiting Teacher can remind the QC; the class opens when it starts
- Source: R2 T2 (P1), J1. Roles: Teacher, QC. Decision: none.
- Acceptance:
  - [ ] From start time, a class the QC has not started shows "Remind QC"; tapping sends the QC a notice "Ustadha Amina is waiting for Aisha's class" (once per 5 minutes).
  - [ ] The join dialog reads "Sana hasn't started Aisha's class yet. We'll open it as soon as she does." with "Remind Sana" and "Close".
  - [ ] While the dialog is open the app checks every 10 seconds and opens the meeting when the QC starts it (demo: start as QC in a second session or via a test hook).

### B-132 · P1 · S · done (Dev A, Batch 1) — QC card shows the Teacher's and learner's status
- Source: R2 Q1 (P1), SC2. Roles: QC. Pairs with B-038. Decision: none.
- Acceptance:
  - [ ] Each QC Today card shows "Teacher: accepted · joined 2:06" (or "not accepted") and "Learner joined 2:07".
  - [ ] The Start class sheet shows the same line under its title.

### B-133 · P1 · M · done (Dev A, Batch 1) — Late start state and Coordinator alert
- Source: R2 Q2 (P1); R3 Classes monitor (late minutes). Roles: QC, Coordinator. Decision: none; uses the Admin setting "QC started the class late after" (B-172 label), not a new number.
- Files: `features/qc/qc_today_screen.dart`, `features/office/oversight_screens.dart`, alert job in `supabase/`.
- Acceptance:
  - [ ] Past the setting, an unstarted class shows "Late start · 6 min" in the bad style on QC Today and the class monitor.
  - [ ] At that point the Coordinator gets one notice for that class (SQL check of the job; no duplicate on re-run).
  - [ ] Demo shows one late class with minutes.

### B-134 · P1 · M · done (Dev A, Batch 1) — Daily report only after the class, with remarks and ratings checked
- Source: R2 DR1 (P1), DR2. Roles: QC, Teacher, Parent. Decision: none (docs/03: Teacher logs, QC sends within 2 hours).
- Files: `features/qc/class_report_screen.dart`, server send RPC.
- Acceptance:
  - [ ] Send is disabled until the class end time, with the reason shown.
  - [ ] If the Teacher has no remarks: "Ustadha Amina has not written remarks." with "Remind Teacher" (sends a notice) and "Send anyway".
  - [ ] Each of the three ratings needs a score or "Not rated" before Send.
  - [ ] SQL: the send RPC refuses a report for a class that has not ended.

### B-135 · P1 · M · done (Dev A, Batch 1) — Remarks start from "Last time"
- Source: R2 R1 (P1). Roles: Teacher. Decision: none (the course-aware picker is B-151, blocked).
- Files: `features/teacher/lesson_log_screen.dart`, `data/teacher_repository.dart`.
- Acceptance:
  - [ ] The form shows "Last time: Lesson 7, to page 15 · Homework: read page 15 twice" for that learner.
  - [ ] "From" is prefilled with the last "To".
  - [ ] Homework chips "Revise this page", "Read twice", "Learn next ayahs" fill the homework field.

### B-136 · P2 · M · done (Dev A, Batch 2) — Remarks form polish and drafts
- Source: R2 R2, R3, R4, R6, T6. Roles: Teacher. Decision: none.
- Acceptance:
  - [ ] "Write what was taught" shows under the "Lesson or surah" field and the page scrolls to it.
  - [ ] Labels "From (page or ayah)" and "To (page or ayah)".
  - [ ] Leaving and coming back keeps a local draft per class.
  - [ ] Save is pinned above the keyboard; Remarks is offered from the class start, not before.

### B-137 · P2 · M · done (Dev A, Batch 2; 2-hour default by the teaching dev, B-052) — Daily report drafts, Edit and resend, and the 2-hour countdown
- Source: R2 DR3, DR4, Q8. Roles: QC, Parent. Related B-052. Decision: none.
- Acceptance:
  - [ ] Ratings and notes survive leaving the screen (local draft).
  - [ ] A sent report has "Edit and resend"; the parent sees the latest and the history keeps both.
  - [ ] Report-due cards show "Report due · 1 h 20 m left", warn under 30 minutes.

### B-138 · P1 · M · done (Dev A, Batch 1) — Start with the Team room
- Source: R2 SC1 (P1), ML2, ML3. Roles: QC. Decision: none.
- Files: `features/qc/start_class_sheet.dart`, `features/qc/meeting_links_screen.dart`, `data/class_link_repository.dart`.
- Acceptance:
  - [ ] When a team room is saved, the first button on Start class is "Start with Team room".
  - [ ] Once per shift the QC can "Use for all tonight's classes"; all tonight's classes of that team get the link (SQL: rows for each class; B-009 one-family rule still holds).
  - [ ] Meet links order: Upcoming classes, Saved links, Test meeting (collapsed).

### B-139 · P2 · S · done (teaching dev) — Late learner: ask the join time
- Source: R2 A2. Roles: QC. Decision: none.
- Acceptance:
  - [ ] Choosing Late for a learner asks for the join time (default now) and shows "12 min late".

### B-140 · P2 · S · done (teaching dev) — Learner not joined: message the family
- Source: R2 T7. Roles: Teacher, Parent. Decision: none.
- Acceptance:
  - [ ] 5 minutes after start with no learner join, the card shows "Aisha hasn't joined · Message family"; tapping opens the chat with "Assalamu alaikum, we are waiting for Aisha in class." ready to send.

### B-141 · P2 · M · done (teaching dev; the intro and Messages rules sit behind an "i" per the owner's typography pass, not a one-time tip) — Teacher Today layout
- Source: R2 T3, T4, T9, M1. Roles: Teacher. Decision: none.
- Acceptance:
  - [ ] Accept banner is a glass card: one-line title "3 classes to accept", full-width "Accept all 3".
  - [ ] Stats row replaced by a "Next: Yusuf in 8 min · Join" hero; "Remarks due 2" opens the filtered list.
  - [ ] The intro line and the Messages rules paragraph are one-time dismissible tips.

### B-142 · P2 · S · done (teaching dev) — QC Today tiles and card actions
- Source: R2 Q4, Q5, Q7. Roles: QC. Decision: none.
- Acceptance:
  - [ ] Each stat tile sets the filter.
  - [ ] The complaints tile counts "To handle" only, or says "2 open".
  - [ ] Card actions show labelled done states: "✓ Attendance", "✓ Report sent".

### B-143 · P2 · M · done (Dev A, Batch 2) — Timetable rows open their actions
- Source: R1 §6; R2 TT1. Roles: Parent, Learner, Teacher, QC. Decision: none (12-hour rule from docs/03).
- Files: `shared/timetable_list.dart`.
- Acceptance:
  - [ ] Parent: tapping a class opens a sheet with Join (when open), "Cancel this class" (12-hour rule stated) and "See report" (when sent).
  - [ ] Teacher: Join / Remarks. QC: Start / Attendance.
  - [ ] The time is not shown twice; the space shows the family time for staff (B-124).

### B-144 · P2 · S · done (Dev A, Batch 2; staff RLS gap closed by the teaching dev) — Cancelled classes and makeups show in the Timetable
- Source: R1 §11, sync table. Roles: Parent, Teacher, QC. Related B-037, B-039. Decision: none.
- Acceptance:
  - [ ] A cancelled class stays in the Timetable greyed with "Cancelled · makeup pending", or "Cancelled · counts as taken".
  - [ ] A booked makeup shows with a "Makeup" chip.

### B-145 · P2 · M · done (Dev A, Batch 2) — Teacher Students list and detail
- Source: R2 S1, S2, S3, S4, S6. Roles: Teacher. Decision: none (placement shown whoever scores it; Q-25 is about who scores).
- Acceptance:
  - [ ] Card: "Next: Thu 9:00 PM (4:00 PM London)".
  - [ ] Detail header shows placement (course, level, starting point) from the assessment.
  - [ ] Future and running classes are hidden; past classes without remarks show "Remarks missing · Write now".
  - [ ] Marks show Present / Late / Absent; sort by next class; search when more than 8 learners.

### B-146 · P2 · S · done (Dev A, Batch 2) — QC Reports tab groups
- Source: R2 RP1, RP2, RP4. Roles: QC. Decision: none.
- Acceptance:
  - [ ] Daily: "To send (n)" for ended classes, then "Sent"; classes not yet held are hidden.
  - [ ] Weekly: learners with 0 classes that week are hidden.
  - [ ] Assessment: pending assessments listed ("Maryam · today 3:10 AM · not scored") with Score.

### B-147 · P2 · S · done (teaching dev) — Assessment screen polish
- Source: R2 AS2, AS3. Roles: QC. Decision: none.
- Acceptance:
  - [ ] Title "Maryam", subtitle "Placement assessment", nothing cut.
  - [ ] One legend: "1 Not yet · 2 Beginning · 3 Developing · 4 Good · 5 Excellent".

### B-148 · P1 · M · todo (unblocked: Q-25 decided) — Who scores the placement assessment
- Source: R2 AS1 (P1). Roles: Teacher, QC, Parent. Decision: Q-25 (docs/03 says the Teacher sets the level; the app has the QC score).
- Acceptance:
  - [ ] Decision (2026-12-23, Q-25): the Teacher scores and places the learner in the first class; the QC sees the result in Reports and explains it to the family. SQL: the class's Teacher can save the assessment; the QC, the parent and another Teacher are refused (42501).
  - [ ] The role the owner names scores and places; the other sees the result (Teacher: in Students, B-145; QC: in Reports).
  - [ ] The Teacher card for an assessment class says what the Teacher does in it.
  - [ ] SQL: only the named role can save the assessment.

### B-149 · P2 · M · todo — Parent reports: filter by child; report detail in cards with names
- Status: chips done in R5-8; the rest is B-411.
- Source: R1 §7, §8. Roles: Parent, Learner. Decision: none.
- Files: `shared/reports_list.dart`.
- Acceptance:
  - [x] Chips at the top: All · Aisha · Yusuf · Maryam. (R5-8)
  - [ ] Detail in glass cards: Attendance, How it went, Lesson and homework, From the QC.
  - [ ] "Teacher: Ustadha Amina · QC: Sana" under the date.
  - [ ] "Ask about this report" opens the child's chat with the report date filled in.

### B-150 · P3 · S · todo — Report wording
- Source: R1 §7, §8. Roles: Parent, Learner, QC. Decision: none.
- Acceptance:
  - [ ] "Reading" is used everywhere instead of "Recitation", including the PDF.
  - [ ] The list score shows "★ 4" with a label or the three scores.

### B-151 · P2 · M · todo (unblocked: Q-29 decided) — Course-aware remarks picker
- Source: R2 R5. Roles: Teacher. Decision: Q-29.
- Acceptance:
  - [ ] Decision (2026-12-23, Q-29): yes. Qaida: lesson number; Nazra and Hifz: surah and ayah range from the bundled surah list; free text stays as a fallback.
  - [ ] Qaida: lesson number; Nazra and Hifz: surah plus ayah range; free text kept as fallback.

### B-152 · P2 · M · done (Dev A, Batch 2) — Team attendance sheet adds up
- Source: R2 TM1, TM2, TM3, TM5, TM6. Roles: QC, Admin. Related B-096. Decision: none.
- Acceptance:
  - [ ] Learners table has Excused and Not marked columns, so Present + Late + Absent + Excused + Not marked = classes.
  - [ ] Header labels are 11 px; numbers right-aligned.
  - [ ] Future classes are not counted as unmarked; Submit reads "Mark 5 classes to submit" and filters to them.
  - [ ] Closed months say "18 classes"; one "Unmarked (5)" chip instead of red icons per row.

## Theme 5: Sync and notifications

### B-153 · P1 · M · done (teaching dev; a scholar answer opens the Questions tab, not the one question: scholar files) — Tapping a notification opens its screen
- Source: R1 §14, sync table; R2 N2; R3 Notifications (P1); R4 K, X. Roles: all. Decision: none.
- Files: `shared/notifications_screen.dart`, `data/notifications_repository.dart`, `core/router.dart`.
- Acceptance:
  - [ ] Class reminder opens the class card; report notice opens that report; complaint opens the complaint; payment opens Billing; chat opens the thread; scholar answer opens Scholars > Questions at that question.
  - [ ] Opening also marks it read.
  - [ ] A widget test taps one of each kind in demo.

### B-154 · P1 · M · done (screen auditor and teaching dev) — Each person sees only their own notices; Learner view bell shows only that child
- Source: R1 §13, §14; R2 N1, N3; R3 Notifications (P1). Roles: all. Decision: none.
- Acceptance:
  - [ ] Demo lists per role: Teacher sees class and remarks notices, no "Payment received"; Coordinator sees no family notices; learner sees her own class, homework and chat.
  - [ ] Learner view (from the parent) shows only that child's notices, or hides the bell.
  - [ ] Demo notice text matches the demo (Aisha's report says Noorani Qaida; class times match Today).
  - [ ] SQL: the live query returns only rows for the signed-in person.

### B-155 · P2 · S · done (screen auditor; app test added by teaching dev) — A learner opening a report keeps the parent's unread mark
- Source: R1 §13, sync table. Roles: Learner, Parent. Decision: none.
- Acceptance:
  - [ ] Demo: open a report from Learner view; back as the parent, it is still bold.
  - [ ] Only the parent opening it marks it read (test).

### B-156 · P1 · M · done (Dev A, Batch 1) — Office screens update by themselves
- Source: R3 Across (P1). Roles: Coordinator, Admin. Decision: none.
- Files: a shared live-data provider (Supabase Realtime with a 30-second refetch fallback), `features/office/oversight_screens.dart`, complaints, requests, notification badge.
- Acceptance:
  - [ ] Class monitor, complaints, requests and the bell refresh without pull-to-refresh (Realtime on sessions, requests, notifications; or refetch every 30 s while the tab is open).
  - [ ] "Updated 9:01 PM" under the date bar.
  - [ ] Demo: a QC starting a class in demo shows on the monitor within 30 s without a pull.

### B-157 · P2 · S · done (Dev A, Batch 2) — Teacher and QC Today update by themselves
- Source: R2 X10. Roles: Teacher, QC. Depends on B-156. Decision: none.
- Acceptance:
  - [ ] Class links, check-ins and reports refresh on Teacher and QC Today (Realtime, or every 15 s while a class is live); "Updated 2:14 AM" in the header.

### B-158 · P2 · S · done (Dev A, Batch 2) — The team is told when a parent cancels or changes time
- Source: R1 sync table. Roles: Parent, Teacher, QC. Decision: none.
- Acceptance:
  - [ ] Parent cancels or changes time in demo: Teacher and QC each get a notice that opens the class (via B-153).
  - [ ] SQL: the RPC writes one notice for each of the two.

### B-159 · P2 · S · done (office dev) — "Reminder sent" shows on the monitor
- Source: R3 Classes monitor (reminder, dialog). Roles: Coordinator, Admin. Decision: none.
- Acceptance:
  - [ ] After Remind QC, the card shows "Reminded 8:59 PM by Nadia" and the button is greyed for 10 minutes for everyone.
  - [ ] The dialog field is filled with the suggested text (editable); button "Send reminder".

### B-160 · P2 · S · todo — Reader sees whether their question is in the Library
- Source: R4 L, X. Roles: Reader, Admin. Decision: none.
- Acceptance:
  - [ ] Question card shows "Not in the library" with "Share without my name", "Waiting for approval", or "In the library".
  - [ ] Approval sends the reader a notice that opens the question.

## Theme 6: Payroll and scores

### B-161 · P1 · S · done (office dev, Batch 1) — Attendance-sheets card lists every team
- Source: R3 Payroll (P1). Roles: Admin, QC. Decision: none.
- Acceptance:
  - [ ] The card lists every team with classes in the month (demo: Team Amina and Team Bilal) with submitted or not.
  - [ ] Not submitted uses the warn style and icon.

### B-162 · P1 · M · done (office dev, Batch 1) — Pay lines count the same classes as the attendance sheet
- Source: R3 Payroll (P1, 66 vs 31). Roles: Admin, Teacher, QC. Related B-015, B-054. Decision: none.
- Acceptance:
  - [ ] Payroll is built from the same attendance rows as the sheet; the pay line shows the sheet's number.
  - [ ] Demo: Ustadha Amina's pay line and Team Amina's sheet show the same count.
  - [ ] SQL test: one month with a cancelled class, a learner no-show and an absent Teacher gives the same counts in both.

### B-163 · P1 · M · done (office dev, Batch 1) — QC scores agree with their class lists
- Source: R3 QCs scorecard (P1, P2). Roles: Coordinator, Admin. Decision: weights are Q-21 (not needed here).
- Acceptance:
  - [ ] The card, the detail rows and the class list come from one query for the same period.
  - [ ] Only classes whose start has passed count; the card says "3 classes so far".
  - [ ] A late start shown on the monitor counts in "Started late".
  - [ ] Under 5 classes the score shows "–"; the card shows the change from last week.

### B-164 · P2 · S · todo (unblocked: Q-21 decided) — "How the score works"
- Source: R3 QCs scorecard. Roles: Coordinator, Admin. Decision: Q-21.
- Acceptance:
  - [ ] Decision (2026-12-23, Q-21): started on time 40%, reports sent within 2 hours 30%, attendance marked 30%, minus 10 points per overdue complaint, never below 0. Unit test: 100/100/100 with 2 overdue complaints gives 80; 0/0/0 with 1 overdue gives 0.
  - [ ] A link opens a sheet with the weights the owner sets; the score uses them (unit test).

### B-165 · P2 · S · todo (unblocked: Q-17 decided) — Pay shown in the currency staff are paid in
- Source: R2 P1; R3 Staff (Pay dialog). Roles: Teacher, QC, Admin. Decision: Q-17.
- Acceptance:
  - [ ] Decision (2026-12-23, Q-17): US dollars, shown as "US$250" on Pay, My pay, payroll and the Pay dialog. No rupee estimate, so the "If both" line below does not apply.
  - [ ] Pay, My pay, payroll and the Pay dialog show the currency name, not only "$" (B-110 formatter).
  - [ ] If both: the second currency is labelled as an estimate with its date.

### B-166 · P2 · M · done (office dev) — Payroll screen clarity
- Source: R3 Payroll (status, buttons, pay line, bonus). Roles: Admin. Decision: the 220 divisor is docs/03 (Q-19 only confirms).
- Acceptance:
  - [ ] Decision (2026-12-23, Q-19): the copy keeps "salary ÷ 220 per missed class".
  - [ ] Status reads as text ("Draft, built 9:01 PM"); Approve is the black button, Rebuild outlined.
  - [ ] The pay line shows "Salary $250 · 2 missed × $1.14 = −$2.27".
  - [ ] Bonus or deduction uses one sheet with amount and reason.

### B-167 · P2 · S · done (by R5-5) — "Approve anyway" asks why
- Source: R3 Payroll. Roles: Admin. Decision: Q-20.
- Acceptance:
  - [x] Decision (2026-12-23, Q-20): yes. Approve anyway asks for a short reason (required, max 200 characters), stored with the month and shown on the month's page.
  - [x] Approving with missing sheets needs a reason, stored with the month (SQL).

### B-168 · P2 · M · done (office dev) — Payslip detail
- Source: R2 P3. Roles: Teacher, QC. Decision: none.
- Acceptance:
  - [ ] Tapping a month opens: rate × classes, deductions with dates, bonus, approved date (and paid date when recorded), and a PDF.

### B-169 · P3 · S · todo (unblocked: Q-27 decided) — What "Excused" means for pay
- Source: R2 A4. Roles: QC, Teacher. Decision: Q-27.
- Acceptance:
  - [ ] Decision (2026-12-23, Q-27): Excused is paid with no deduction. Help line under Excused: "Agreed absence. Paid, and the learner gets a makeup within 7 days." SQL: an excused Teacher class adds no deduction and gives the family a makeup credit due within 7 days.
  - [ ] One line of help under Excused; payroll treats it as the owner says (SQL test).

## Theme 7: Office tools

### B-170 · P1 · M · done (office dev, Batch 1) — Settings split into groups
- Source: R3 Settings (P1). Roles: Admin. Decision: none.
- Files: `features/admin/admin_screens.dart` (split into files per group).
- Acceptance:
  - [ ] Settings home lists Classes, Money, People and access, Quran and companion, Rules; each opens its own page.
  - [ ] A search box finds a setting by words in its title.
  - [ ] Every old setting is reachable (a test lists them).

### B-171 · P1 · M · done (office dev: team and price confirms; Meet, Read side and module confirms were already there) — Office confirmations: change team, module or Meet off, prices
- Source: R3 Settings (P1 switches, prices), Teams (P1). Roles: Admin. Decision: none.
- Acceptance:
  - [ ] Turning off Google Meet, the Read side or a module for everyone asks first and says the effect ("Turn off Google Meet? 4 classes today use it.").
  - [ ] Changing a team's Teacher or QC confirms "3 learners move to Ustadh Bilal from their next class. 2 families asked for a female teacher."; a gender mismatch is blocked unless the Admin ticks an override (B-005 rule kept).
  - [ ] A price change confirms "New price for new sign-ups now; 12 families get a notice and pay it from their renewal on or after 22 Jan." (B-018 notice still sent.)

### B-172 · P1 · S · done (Dev A, Batch 1) — Rename the two "late" settings
- Source: R3 Settings (P1). Roles: Admin. Decision: none.
- Acceptance:
  - [ ] Labels "Learner or Teacher counts as late after (min)" and "QC started the class late after (min)", side by side, each with one line of help.
  - [ ] Setting keys do not change (no data migration).

### B-173 · P1 · M · done (office dev, Batch 1) — Coordinator books makeups from the team's free slots
- Source: R3 Requests (P1). Roles: Coordinator, Parent, Teacher, QC. Related B-039. Decision: none.
- Files: `features/coordinator/requests_screen.dart`, `features/coordinator/slots_overdue_screens.dart`, booking RPC.
- Acceptance:
  - [ ] "Book" opens a sheet with that team's free slots before the Use-by date, in the family's time ("Wed 23 Dec, 5:30 PM UK"); one tap books.
  - [ ] Weekends, past times and clashes are not offered; SQL refuses a clash.
  - [ ] The family and the team get a notice.
  - [ ] The empty line under a waiting makeup reads "No other requests."

### B-174 · P1 · S · done (office dev, Batch 1) — Allot sheet shows payment trouble
- Source: R3 Allotment (P1). Roles: Coordinator. Decision: showing is not blocked; whether Hold is allowed for an overdue family is Q-22.
- Acceptance:
  - [ ] For a family on the Overdue list, the sheet shows "Family payment overdue · classes pause 25 Dec" in the bad style above the teams (demo: Zaid, Rahman family).

### B-175 · P2 · S · done (office dev) — Hold confirm and one capacity unit
- Source: R3 Allotment. Roles: Coordinator. Decision: none.
- Acceptance:
  - [ ] Decision (2026-12-23, Q-22): Hold is disabled for a family with an overdue payment, with "Payment overdue: hold once it clears"; SQL: the hold RPC refuses for that family.
  - [ ] Hold asks "Hold Team Bilal at 6:00 PM UK for 48 hours?".
  - [ ] Allotment and Free slots use the same unit ("3 of 4 slots free at 6 PM").

### B-176 · P1 · S · done (office dev, Batch 1; the one-team rule is for Teachers: no rule limits a QC to one team) — Team editor offers only free staff and shows gender
- Source: R3 Teams (P1). Roles: Admin. Decision: none.
- Acceptance:
  - [ ] The Teacher and QC pickers list only staff not in another team (or mark them "In Team Amina" and disabled), each with gender.
  - [ ] SQL: putting one Teacher in two teams is refused.

### B-177 · P2 · M · done (office dev) — Classes monitor layout
- Source: R3 Classes monitor. Roles: Coordinator, Admin. Decision: none.
- Acceptance:
  - [ ] Four equal tiles in one row: Classes, Live, Late or missed, Done; tapping a tile filters (the All / Needs attention control goes).
  - [ ] "Assessment" is its own pill; names are not cut.
  - [ ] The day label reads "Today · Tue 22 Dec" and opens a date sheet.

### B-178 · P2 · S · done (office dev) — Requests tools and Overdue families
- Source: R3 Requests. Roles: Coordinator. Decision: none.
- Acceptance:
  - [ ] Two glass tiles with counts: "Overdue families · 1", "Free slots · 4".
  - [ ] Overdue rows show amount and days overdue, "The card payment failed. We try again automatically." (no vendor name) and a Message button.

### B-179 · P2 · M · done (office dev; the QC keeps To handle / Escalated / Closed) — Complaints inbox and detail layout
- Source: R3 Complaints, Dashboard (Admin copy); R2 C2. Roles: QC, Coordinator, Admin. Decision: routing is Q-30 (separate item B-203).
- Acceptance:
  - [ ] Coordinator tabs "For me (3) · With others · Closed"; Admin "Escalated to me · All open · Closed"; the dashboard copy matches.
  - [ ] An escalation is one timeline row with the staff note under it.
  - [ ] Priority is a tappable pill "Priority: High" in the header card.

### B-180 · P2 · M · done (office dev; the lateness week shows for the Coordinator and Admin, since class_monitor is office only) — Complaint actions and evidence
- Source: R2 C1, C3. Roles: QC, Coordinator, Admin. Decision: none.
- Acceptance:
  - [ ] One primary button for the next step (Acknowledge, then Reply, then Resolve).
  - [ ] Resolve needs a reply or a note (SQL: the RPC refuses an empty resolution).
  - [ ] A lateness complaint shows the learner's classes that week with start and join times.

### B-181 · P2 · M · done (office dev) — Admin dashboard
- Source: R3 Dashboard. Roles: Admin. Decision: none.
- Acceptance:
  - [ ] Two equal columns on phones, in this order: Classes today, Late or missed, Open complaints, Overdue families, Waiting for a team, Active learners.
  - [ ] Each tile opens its list.
  - [ ] One card per currency: this month, last month, failed payments; Free slots one row per shift with a bar.

### B-182 · P2 · S · done (office dev: record icon, video copy, module words; the Zakat cause note is in donations files, not office) — Settings copy and controls
- Source: R3 Settings (recordings icon, technical copy, Modules wording, Zakat cause). Roles: Admin. Decision: none.
- Acceptance:
  - [ ] Recordings use a record icon.
  - [ ] "In-app video is not set up yet. Ask your developer." replaces the README text; reciter URL patterns sit under "Advanced".
  - [ ] Modules show "Same as everyone / On / Off" and "Everyone: on" as text in role view.
  - [ ] The Zakat cause reads "Hidden until Zakat is on" while Zakat is off.

### B-183 · P2 · S · todo (unblocked: Q-05 decided) — Read-side review record
- Source: R3 Settings (Read side). Roles: Admin. Related O5, B-076. Decision: Q-05 (who reviews, and whether switches stay off until a real review is saved).
- Acceptance:
  - [ ] Decision (2026-12-23, Q-05): the reviewer is the academy's senior Teacher. In a live build the Read switches cannot be turned on while the review says "Demo" (SQL: `admin_set_module` refuses; the card says why).
  - [ ] The review stores name, date and text version; the card shows them.
  - [ ] If the owner says so: in a live build the Read switches cannot be turned on while the review says "Demo".

### B-184 · P2 · S · todo — Zakat metal prices are dated
- Source: R3 Settings; R4 T. Roles: Admin, Reader. Decision: who updates is Q-37 (not blocking).
- Acceptance:
  - [ ] Decision (2026-12-23, Q-37): the Admin updates prices monthly; the reminder after 30 days stays.
  - [ ] Zakat shows "Prices on 22 Dec 2026"; Admin shows "Last updated" and a reminder after 30 days.

### B-185 · P3 · S · partly done (office dev: Remind in the app bar, "QCs" tab, Consents search and Withdrawn filter; Scholars admin tabs are scholars files) — Office small fixes
- Source: R3 QC detail, Classes and Quality, Scholars, Consents. Roles: Coordinator, Admin. Decision: none.
- Acceptance:
  - [ ] QC detail Remind is in the app bar, not over the list.
  - [ ] Both roles call the tab "QCs".
  - [ ] Scholars admin tabs scroll; Consents has search and a "withdrawn" filter.

### B-186 · P2 · L · todo (unblocked: Q-14 decided; split into B-186a to B-186g) — Office desktop layout ("Style A Office")
- Source: R3 Admin style and desktop layout. Roles: Coordinator, Admin. Decision: Q-14. Split into M items once decided: (a) solid office surfaces, (b) side rail and sidebar layouts at 600 and 1024 px, (c) tables with a detail panel, (d) dialogs as right drawers, (e) Settings groups on the left, (f) dashboard queue and timeline, (g) payroll table with sticky Approve.
- Acceptance (whole):
  - [ ] Decision (2026-12-23, Q-14): yes. Style A on phones for every role; "Style A Office" for Coordinator and Admin from 600 px. Built as B-186a to B-186g below; this item is done when all seven are.
  - [ ] Under 600 px nothing changes; 600 to 1024 px uses a side rail and two columns; 1024 px and up a sidebar with counts and a top bar with UK and PKT time.

#### B-186 split (Q-14 decided). Every part: at 360 and 390 px wide nothing changes (golden or widget test at 390); Teacher, QC, Parent, Learner, Reader and Scholar never get the office style; tests at 800 x 1000 and 1280 x 800.

### B-186a · P2 · M · todo (unblocked: Q-14 decided) — Office surfaces from 600 px
- Source: R3 Admin style. Roles: Coordinator, Admin. Do first: the others build on it.
- Acceptance:
  - [ ] From 600 px, Coordinator and Admin screens use solid white surfaces on a flat warm grey, dividers instead of cards, and smaller table text (13 px), with the same ink, Inter font and black buttons.
  - [ ] Under 600 px the glass Style A is unchanged (widget test reads the surface colour at both widths).

### B-186b · P2 · M · todo (unblocked: Q-14 decided) — Side rail and sidebar layouts
- Source: R3 desktop layout. After B-186a.
- Acceptance:
  - [ ] 600 to 1024 px: a side rail with the office tabs and two columns where a list has a detail.
  - [ ] 1024 px and up: a sidebar with counts (for example "Allotment 3") and a top bar with UK and PKT time.

### B-186c · P2 · M · todo (unblocked: Q-14 decided) — Tables with a detail panel
- Source: R3 Staff, Families, Classes monitor. After B-186b.
- Acceptance:
  - [ ] From 1024 px, Staff, Families and the Classes monitor show a table; tapping a row opens its detail in a right panel without leaving the table.

### B-186d · P2 · S · todo (unblocked: Q-14 decided) — Dialogs as right drawers
- Source: R3 desktop layout. After B-186a.
- Acceptance:
  - [ ] From 1024 px, office dialogs and sheets (Invite, Pay, Team edit, Hold) open as a right-hand drawer; under 600 px they stay bottom sheets.

### B-186e · P2 · S · todo (unblocked: Q-14 decided) — Settings groups on the left
- Source: R3 Settings. After B-186b.
- Acceptance:
  - [ ] From 1024 px, Settings shows the groups (B-170) in a left list and the chosen group's settings on the right.

### B-186f · P2 · M · todo (unblocked: Q-14 decided) — Dashboard queue and timeline
- Source: R3 Admin dashboard. After B-186b and B-181.
- Acceptance:
  - [ ] From 1024 px, the Overview shows a work queue (allotment, overdue families, complaints, sheets) next to tonight's class timeline in UK and PKT time; counts match the phone view (test).

### B-186g · P2 · S · todo (unblocked: Q-14 decided) — Payroll table with a sticky Approve bar
- Source: R3 Payroll. After B-186c.
- Acceptance:
  - [ ] From 1024 px, payroll is a table (person, classes, deductions, bonus, total) with an Approve bar that stays visible while scrolling; Approve anyway still asks why (B-167).

### B-187 · P3 · S · todo (unblocked: Q-23 decided) — Free slots by market
- Source: R3 Requests (Free slots). Roles: Coordinator. Decision: Q-23.
- Acceptance:
  - [ ] Decision (2026-12-23, Q-23): one night shift with two groups, "UK and Ireland" and "North America".
  - [ ] Free slots shows the groups the owner names (for example UK and Ireland, North America) within the shift.

## Theme 8: Family self-service

### B-188 · P1 · S · todo (reconciled 2026-12-24: no screen auditor work landed; no confirm text in the code. Parent files, so not the office dev) — Confirm before cancelling a class or changing the time
- Source: R1 §11 (P1), sync table. Roles: Parent. Decision: none.
- Acceptance:
  - [ ] Cancel: "Cancel Aisha's class on Wed 23 Dec, 4:00 PM? You will get a makeup class (1 of 2 this month left)." with Cancel / Cancel the class; under 12 hours it says the class counts as taken.
  - [ ] Change time: "Move Aisha to weekdays at 7:00 PM? This is a different Teacher and QC. You have 1 change left this month."
  - [ ] Nothing changes until confirmed (test).

### B-189 · P2 · S · todo — Cancel sheet shows credits left and which dates count
- Source: R1 §11. Roles: Parent. Related B-039. Decision: none.
- Acceptance:
  - [ ] Sheet header and learner card show "Makeup classes left this month: 2".
  - [ ] Dates under 12 hours away show "Counts as taken".
  - [ ] Optional reason field saved with the cancellation.

### B-190 · P1 · S · todo (reconciled 2026-12-24: the dialog copy is not in the code yet. Parent files, so not the office dev) — Correct PIN set-up copy
- Source: R1 §13 (P1). Roles: Parent, Learner. Decision: none.
- Acceptance:
  - [ ] The dialog reads "Aisha sees only her classes, homework, lessons and her chat with her Teacher and QC. You see that chat too. No billing."

### B-191 · P2 · S · todo — PIN field
- Source: R1 §13. Roles: Parent. Decision: none.
- Acceptance:
  - [ ] Single line, hidden, number keyboard, at most 12 digits; the username to be created shows before Save.

### B-192 · P1 · S · partly done (reconciled 2026-12-24: step 3 has "Read the terms" and "Read the privacy policy" buttons that open the documents, and the consent row stores the policy version; the words themselves are not links yet. Parent files) — Terms and privacy links in onboarding
- Source: R1 §3 (P1). Roles: Parent. Related B-010, B-059 (texts are Q-11). Decision: none to link.
- Acceptance:
  - [ ] "terms" and "privacy policy" in step 3 are links that open the documents.
  - [ ] The consent row stores the version opened (SQL).

### B-193 · P2 · M · todo — Parent Account as a short menu
- Source: R1 §10. Roles: Parent. Decision: none.
- Acceptance:
  - [ ] Account is a list of glass rows: Your details, Billing and invoices, Learners, Requests and complaints, Notices, Privacy and consents, Donate, Sign out; each opens its own page.
  - [ ] Every action that was on Account is still reachable (test).

### B-194 · P2 · S · todo — Learner cards name the team
- Source: R1 §10, §13. Roles: Parent. Decision: none.
- Acceptance:
  - [ ] Each learner card shows "Teacher: Ustadha Amina · QC: Sana".
  - [ ] The "Who is learning now?" sheet shows "Noorani Qaida · next class 4:00 PM".

### B-195 · P2 · S · todo (unblocked: Q-33 decided) — Download my data instead of copying it
- Source: R1 §10. Roles: Parent, Reader. Related B-077. Decision: Q-33 (format).
- Acceptance:
  - [ ] Decision (2026-12-23, Q-33): a JSON file ("rattil-my-data-2026-12-23.json") through the share sheet; nothing goes to the clipboard (widget test with a fake share). A PDF is not part of this item.
  - [ ] "Download my data" saves or shares a file through the share sheet; nothing goes to the clipboard.

### B-196 · P2 · M · todo — Parent Today: "For you today"
- Source: R1 §5. Roles: Parent. Decision: none.
- Acceptance:
  - [ ] A card above the classes with up to 3 rows (new report, homework to do, billing), each opening its screen.
  - [ ] Empty state: "No classes today. Next: Monday 4:00 PM, Aisha." with a Timetable link.

### B-197 · P2 · S · todo — Onboarding copy and the submit button
- Source: R1 §3. Roles: Parent. Decision: none (D2 team first, then pay).
- Acceptance:
  - [ ] One sentence in the learner form and review: "A coordinator finds your Teacher and QC and holds the time for you. Then you pay to start."
  - [ ] The submit button stays enabled; without the tick it scrolls to it and says "Please agree to the terms to continue."

### B-198 · P2 · S · partly done (Families/Welcome developer: the owner's order, staff icon and sheet; trust rows and the RATTIL word position left) — Welcome screen
- Source: R1 §1; R4 B. Roles: new families, readers, staff. Decision: a "first class free" line waits on Q-32 and is not part of this item.
- Acceptance:
  - [x] Decision (2026-12-23, new owner instruction): the screen shows, in this order: (1) a large card "Enrol your child or yourself" that opens "Who is learning? My child / Myself / Both" (B-250); (2) "I am a Parent" and "I am a Learner" sign-in buttons; (3) a free Islamic entry ("Quran, prayer and dhikr, free", no sign-in, with a small "Sign in" link for readers); (4) Donate (no sign-in, B-268); (5) a staff icon at the top right that opens the staff sign-in sheet. This replaces the "Staff sign in" link line below.
  - [ ] Decision (2026-12-23, Q-32): the trust rows stay; no "first class free" line; no guarantee line until B-022 is verified.
  - [ ] The faint RATTIL word does not sit behind the Arabic logo at 390 or 360 px.
  - [x] Staff and Admin become one small "Staff sign in" link that opens a sheet. (A 22 px staff icon in a glass circle at the top right, "Staff and Admin sign in", per the owner.)
  - [x] Free paths grouped under "Free for everyone" with one subtitle each. (One card: "Quran · Dhikr · Hadith · Qibla · Scholars", "Free · no account needed".)
  - [ ] Two trust rows: "Female teachers for girls and women", "For families in the UK, Ireland, US and Canada".

### B-199 · P2 · S · verified (QA R5 verify, 2026-12-26; `qa_verify_r5.md`) — Learner homework: this week first
- Source: R1 §17. Roles: Learner. Supersedes B-062's display. Decision: none. Done in R5-10 (Developer B, 2026-12-26).
- Acceptance:
  - [x] Only this week's homework has "I've done it"; older items sit under a collapsed "Earlier" without buttons.
  - [x] Counter "This week: 1 of 5 done".

### B-200 · P2 · S · todo — Learner sees her own name in the header
- Source: R1 §4. Roles: Learner. Decision: none.
- Acceptance:
  - [ ] Two-line header: small "Assalamu alaikum" over "Aisha"; nothing cut at 360 px.

### B-201 · P3 · S · todo — Learner polish
- Source: R1 §16, §18, §19. Roles: Learner. Decision: none.
- Acceptance:
  - [ ] Status line "Waiting for your QC" on one line.
  - [ ] After done, Home shows the next undone homework or "All homework done".
  - [ ] Stars 20 px on three rows; progress as a vertical stepper; stars without decimals.
  - [ ] Learner sign in: one box per PIN digit and "Your parent can find your PIN in their Account."

### B-202 · P3 · S · todo — Parent polish
- Source: R1 §3, §6, §9, §10, §11, §12. Roles: Parent. Decision: none.
- Acceptance:
  - [ ] "Female Teacher and QC" when both are female; the female-team price on its own subtitle line.
  - [ ] Weekend days dimmed when empty; one course label everywhere.
  - [ ] Parent inbox line "Each chat is with your child's Teacher and QC"; chat subtitle names Teacher and QC.
  - [ ] Recording copy "You asked for class recordings. They are not ready yet, so you are not charged."; notice sheet shows the date only; policy shown as "Privacy policy of 1 December 2026" (link).
  - [ ] Complaints "See all" past 5; optional "Which class?" date; timeline with dots and "Due by".
  - [ ] Cancel subscription: black "Keep my classes" first, red outlined cancel.

### B-203 · P2 · S · todo (unblocked: Q-30 decided) — Complaint routing
- Source: R1 §11. Roles: Parent, QC, Coordinator, Admin. Decision: Q-30.
- Acceptance:
  - [ ] Decision (2026-12-23, Q-30): Billing and "Something else" go to a Coordinator; about the Teacher or the QC go to a Coordinator; lesson and homework stay with the QC; a complaint about the QC's own team still goes to the Admin (docs/03). The success message names who replies ("A Coordinator will reply within 1 working day" / "Your QC will reply").
  - [ ] Each category goes to the first handler the owner names (SQL test per category); the success message names who replies.

## Theme 9: Public side (Reader and Explore)

### B-204 · P1 · S · done (Dhikr developer: counts live in a provider kept per category, dhikr and day; `test/islamic_companion_test.dart` checks restart and the next day with an injected clock) — Adhkar counters keep their count
- Source: R4 G (P1). Roles: Reader, Learner, Parent, guest. Decision: none.
- Acceptance:
  - [ ] Tap a dhikr to done, scroll to the end and back: still done.
  - [ ] Counts are kept per category, dhikr and day on the phone, and reset the next day (test with an injected clock).

### B-205 · P1 · S · done (Quran dev; test in test/quran_mushaf_test.dart) — Audio Play/Pause shows its icon
- Source: R4 E (P1). Roles: Reader. Decision: none.
- Acceptance:
  - [x] The play button shows a white play or pause icon on black at 390 and 360 px (widget test checks the icon colour).

### B-206 · P1 · S · done (Families/Welcome developer: the free side's "Sign in" is a theme text button in ink on the guest Home) — Explore "Sign in" is visible
- Source: R4 P (P1). Roles: guest. Decision: none.
- Acceptance:
  - [ ] Explore (signed out) shows a small black "Sign in" pill with white text; the white foreground override is gone.

### B-207 · P2 · M · done (Quran dev: saved on background added; Go to page also in the Page view) — Quran search, Go to page and last-read place
- Source: R4 C, D, F. Roles: Reader, guest. Decision: none.
- Acceptance:
  - [x] One search field: surah matches first, then "Search all ayahs for …"; ayah search runs 300 ms after typing; empty state gives examples.
  - [x] Go to page selects the current number; outside 1 to 604 says "Pages go from 1 to 604."
  - [x] Scroll Al-Baqara to 2:4 and leave: Continue reading says 2:4 (saved on dispose and on background).

### B-208 · P2 · S · in progress (companion dev) — Learn banner not on every screen
- Source: R4 P. Roles: Reader, guest. Decision: Q-41 may change where it shows; default below.
- Acceptance:
  - [ ] Decision (2026-12-23, Q-41): confirmed as below; the hub is now Home (B-252).
  - [ ] The banner shows on the Explore hub and after Zakat and Quran only; not on Prayer times, Qibla, 99 Names or Hadith.

### B-209 · P2 · S · done — Hadith "Coming soon" as one card
- Source: R4 U, P. Roles: Reader, guest. Decision: content is Q-12.
- Acceptance:
  - [ ] Decision (2026-12-23, Q-12): the nine books are B-263 to B-265. This card shows only for a book whose text is not yet licensed or downloaded.
  - [ ] Hadith shows one card "Coming soon: Bukhari, Muslim, Abu Dawud, Tirmidhi, Nasa'i, Ibn Majah"; no rows that look tappable.
  - Done (Hadith/Zakat developer): the old list is replaced by the Hadith library (`features/companion/hadith_library_screen.dart`). In a live build the library is one "Coming soon" card naming the nine books until the Admin ticks "Hadith licence on file" (Q-12); demo shows the books. The lead links Dhikr → More → Hadith to `HadithLibraryScreen`.

### B-210 · P1 · S · in progress (companion dev) — Basmala as an optional header, off by default
- Source: R4 D (P1). Roles: Reader, Learner. Related B-076. Decision: turning it on needs Q-05; the code path ships off.
- Acceptance:
  - [ ] Decision (2026-12-23, Q-05): approved. The switch is turned on when the senior Teacher records the review (B-183).
  - [ ] With the Admin switch off (default) the text shows as today.
  - [ ] With it on: surahs 2 to 114 except 9 show the Basmala as a centred header and ayah 1 without it, in the reader, Pages, Search results and Bookmarks; the Tanzil file and its SHA-256 check are unchanged.

### B-211 · P2 · S · todo — Quran tab tools
- Source: R4 C. Roles: Reader. After B-207. Decision: none.
- Acceptance:
  - [ ] Row 1 search, row 2 Surahs / Juz, row 3 Bookmarks, Notes, Pages; About the text moves to Account.
  - [ ] Meaning, ayah count and Makki/Madani on the second line; nothing cut.
  - [ ] Continue reading is the hero card with "yesterday" and a black Continue pill.

### B-212 · P2 · S · todo — Reader page chrome
- Source: R4 D. Roles: Reader. Decision: translations wait on Q-01.
- Acceptance:
  - [ ] Decision (2026-12-23, Q-01, replaced): the "Translations: coming…" line is replaced by the translation picker (English, Urdu, Hindi) from B-246; Surah | Page is B-247.
  - [ ] Bookmark icon shows only on bookmarked ayahs; a thin divider between ayahs.
  - [ ] Reading options show one line "Translations: coming once we have a licensed source." instead of disabled rows.
  - [ ] "Juz 1 · Page 3" under the title while scrolling; "Next surah" button at the end.

### B-213 · P2 · S · todo (unblocked: Q-40 decided) — Copy and Share an ayah
- Source: R4 D. Roles: Reader. Decision: Q-40.
- Acceptance:
  - [ ] Decision (2026-12-23, Q-40): yes, Arabic only with "(Quran 2:255, Tanzil text)". A translation is added to shared text only once its licence allows (B-246).
  - [ ] Ayah menu Copy and Share give the text with "(Quran 2:255, Tanzil text)".

### B-214 · P2 · S · todo — Listening: retry and typed ranges
- Source: R4 E. Roles: Reader. Decision: offline caching is Q-03 (not part of this item).
- Acceptance:
  - [ ] "Try again" next to the play error.
  - [ ] From ayah and To ayah can be typed as well as stepped.

### B-215 · P3 · S · todo — Mini player
- Source: R4 E. Roles: Reader. Decision: none.
- Acceptance:
  - [ ] While audio plays, a mini player sits above the bottom bar on other reader tabs.

### B-216 · P2 · M · todo — Search results, About the text, Pages, Bookmarks
- Source: R4 F. Roles: Reader. Decision: none (Tanzil notice stays on the page).
- Acceptance:
  - [ ] Arabic results use line height 1.8, two lines, with a fade.
  - [ ] About the text: one glass card per source first; the full Tanzil notice in an expandable "Full licence notice" on the same page.
  - [ ] Pages icons have tooltips; ayahs on a page flow as one paragraph.
  - [ ] Bookmarks: swipe to remove, grouped by surah, newest first.

### B-217 · P2 · M · todo — Adhkar page layout
- Source: R1 §20; R4 G. Roles: Reader, Learner, Parent. After B-204 (same file). Decision: other categories wait on Q-04; reminders on Q-35.
- Acceptance:
  - [ ] Decision (2026-12-23, Q-04, Q-35): the full Hisn al-Muslim set is B-260; a group whose English text is not yet licensed and reviewed stays hidden from families and readers. The daily Adhkar reminder is off by default.
  - [ ] Morning and Evening are two large glass cards; unreviewed categories are hidden from families and readers (one "Coming soon" line), visible to Admin and Scholar.
  - [ ] "5 of 26 done" with a thin ring and "Start again"; after a dhikr is done the list scrolls to the next.
  - [ ] Morning is highlighted from Fajr to noon and Evening from Asr, using the app's prayer times.
  - [ ] Arabic size follows the reader's text-size setting.

### B-218 · P2 · S · done (Dhikr developer: tap anywhere from the dhikr to the ring; light haptic per tap, stronger with a sound at the target; "Today 7", "This week", then Yesterday and dated days; "Change dhikr" in Customize) — Tasbeeh
- Source: R4 H. Roles: Reader. Decision: the after-prayer form is Q-05.
- Acceptance:
  - [ ] Decision (2026-12-23, Q-05): the after-prayer set is 33/33/34. The phrase picker and Tasbeeh Fatimah are B-258; voice counting is B-259.
  - [ ] The whole area from title to "Start again" counts a tap, light haptic each tap, stronger at the target.
  - [ ] History is one list: "Today 7", "Yesterday 99", "Mon 21 Dec 33".
  - [ ] The edit chip reads "Change dhikr".

### B-219 · P2 · S · todo — Learn page
- Source: R4 I, A (spelling). Roles: Reader. Decision: course descriptions Q-42, FAQ Q-32 (B-220).
- Acceptance:
  - [ ] Prices in the reader's own currency (phone region) with "Change currency".
  - [ ] "Enrol myself (adult)" is the Style A secondary button; course rows are not tick icons.
  - [ ] UK spelling "Enrol", "enrolment" everywhere in the app.
  - [ ] Onboarding step 1 says "About you" on the adult path.

### B-220 · P2 · S · todo (unblocked: Q-32, Q-42 decided) — Learn "How it works" and FAQ
- Source: R4 I. Roles: Reader. Decision: Q-32, Q-42.
- Acceptance:
  - [ ] Decision (2026-12-23, Q-32, Q-42): no free class. "First-week guarantee" shows only once B-022 is verified. The course lines we draft stand (owner approval given).
  - [ ] Three steps and an FAQ in the owner's words; course cards with one-line descriptions.

### B-221 · P2 · M · todo — Reader Account sections
- Source: R4 J, A. Roles: Reader. Decision: none.
- Acceptance:
  - [ ] Grouped glass sections: Profile, Reading, Prayer, Notifications, Help and legal (privacy, terms, contact, app version), Account (Sign out with confirm, Delete).
  - [ ] Delete subtitle: "Erases your login, bookmarks, notes and reading place. Records of past gifts stay in the academy's accounts without your name."; Delete is enabled only when DELETE is typed.
  - [ ] Sign out is only here (and in the profile menu, B-105).

### B-222 · P2 · M · todo — Explore home
- Source: R4 P. Roles: guest, Reader. Decision: none.
- Acceptance:
  - [ ] Decision (2026-12-23, new owner instruction): the Home tiles are now My classes, Quran, Prayer, Dhikr, Scholars and Donate (B-252), which replaces the tile line below. The guest "Create a free account" card and the next-prayer hero stay in this item.
  - [ ] Tiles: Quran (with Search, Pages, Listen inside), Prayer times, Qibla, Adhkar, Tasbeeh, Hijri, Zakat, My notes; 99 Names and Hadith hidden until ready (module switch) or one "Coming soon" row.
  - [ ] Card "Keep your bookmarks and notes safe. Create a free account" with a black pill (guests only).
  - [ ] Today card is the hero: big next-prayer time and countdown.

### B-223 · P2 · M · done, partly (prayer dev: city search, next prayer pill row, past prayers greyed; the Hijri date between the arrows is left) — Prayer times
- Source: R4 Q. Roles: Reader, guest. Decision: default method is Q-35 (B-224).
- Acceptance:
  - [ ] Decision (2026-12-23, Q-35): the default method follows B-224; adhan settings are B-253 and B-254.
  - [ ] Between the arrows: "Tue 22 Dec · 13 Rajab", with "Today" as a link back.
  - [ ] City search from an on-phone list; the place line shows "London, UK", never coordinates.
  - [ ] Next prayer in a glass pill row; past prayers greyed.

### B-224 · P2 · S · todo (unblocked: Q-35 decided) — Default prayer method per country
- Source: R4 Q. Roles: Reader. Decision: Q-35.
- Acceptance:
  - [ ] Decision (2026-12-23, Q-35): first use asks "Which mosque timetable do you follow?" (method list plus "I'm not sure"). "I'm not sure" uses the default for the person's country: Pakistan and India Karachi with Hanafi Asr; the UK, Ireland, the US, Canada and everyone else Muslim World League, standard Asr and the current high-latitude rule. Unit test per country (PK, IN, GB, IE, US, CA).
  - [ ] First use asks the country's options the owner approves; defaults per UK, IE, US, CA as decided (unit test per country).

### B-225 · P2 · M · done, waiting for the phone test (prayer dev: Kaaba marker on the ring, turn left/right, one vibration and "Facing the Qibla" within 3°, the location line before the prompt, 4,794 km; the owner tests on an Android phone) — Qibla guidance
- Source: R4 R. Roles: Reader, guest. Decision: none.
- Acceptance:
  - [ ] Kaaba marker on the ring; "Turn left" / "Turn right"; haptic tick and "Facing the Qibla" within 3 degrees.
  - [ ] Before the location prompt: "We use your location only on this phone to find the Qibla and prayer times."
  - [ ] "119°" and "4,794 km".
  - [ ] Tested on one Android phone with a compass (noted in dev_log).

### B-226 · P2 · S · todo — Hijri calendar
- Source: R4 S. Roles: Reader. Decision: naming the moon-sighting authority is Q-36 (the line is added after).
- Acceptance:
  - [ ] Decision (2026-12-23, Q-36): keep today's note under the calendar until the owner names the authority.
  - [ ] Past main dates greyed (or list starts at the next one); "Dhu al-Hijjah" spelling.
  - [ ] Tapping a day shows both dates in a small sheet.
  - [ ] (Contrast fix is in B-103.)

### B-227 · P2 · S · done — Zakat inputs
- Source: R4 T. Roles: Reader. Decision: "Pay Zakat" link is Q-37.
- Acceptance:
  - [ ] Decision (2026-12-23, Q-37): silver nisab by default with a gold switch (the calculator is B-266); "Pay Zakat" shows only when the Admin offers Zakat.
  - [ ] Gold and Silver always show "g" and the helper "Weight in grams".
  - Done (Hadith/Zakat developer): every gold and silver row shows its unit (g or tola, 1 tola = 11.664 g) or "value", with karat (gold) or fineness (silver); the "i" explains weight and purity. Pay Zakat follows Q-37 (B-266).


### B-228 · P2 · S · done (Donations v2) — Donate polish
- Source: R1 §15; R4 O. Roles: Parent, Reader. Decision: none.
- Acceptance:
  - [x] Decision (2026-12-23, new owner instruction): the funds are the ten in B-267; Pakistan sees PKR (B-269); Give works without signing in (B-268). Done; instead of preselecting General Sadaqah the page opens on the fund cards, as the owner asked.
  - [x] The main button is enabled and scrolls to the causes when none is chosen (or General Sadaqah is pre-selected). Done differently: the page opens on a grid of fund cards, and a fund is chosen by tapping one; "Continue" is always enabled on the amount step.
  - [x] Progress "£0 raised of £1,000" with a thicker bar.
  - [x] Give is pinned at the bottom at 360 px ("Continue", then "Donate £25").

### B-229 · P2 · S · done (Donations v2; Q-39 answered by the owner's request for a proper Donate page) — Review step before a live donation
- Source: R4 O. Roles: Parent, Reader. Decision: Q-39.
- Acceptance:
  - [x] Decision (2026-12-23, Q-39): the summary shows fund, amount, one-off or monthly and currency, then Stripe Checkout for GBP, EUR, USD and CAD or Safepay for PKR (B-269). Demo: the fake checkout for both.
  - [x] A review sheet (cause, amount, monthly or one-off) before the payment step the owner chooses. It is a summary step (cause, amount, how often, in whose name, Gift Aid, receipt email, which secure page) with one "Donate £25" button.

### B-230 · P2 · S · todo — Ask a scholar form
- Source: R4 L. Roles: Reader. Decision: none.
- Acceptance:
  - [ ] Decision (2026-12-23, sign-in rule): a guest can open the form and write the question; sign-in or a free account is asked only on Send, and the draft is kept through sign-in (widget test).
  - [ ] Send stays enabled; without "18 or over" it shows "Please confirm you are 18 or over" by the box.
  - [ ] Question first with the hint "For example: Can I pray sitting on a long flight?", then topic.
  - [ ] Empty Questions tab links to "See answered questions in the Library".

### B-231 · P2 · M · done (Families/Welcome developer; "Add to calendar" left: no calendar package) — Book a call
- Source: R4 M, W (Join call too early). Roles: Reader, Scholar. Decision: none.
- Acceptance:
  - [x] Decision (2026-12-23, sign-in rule): a guest can browse times and pick one; sign-in or a free account is asked only on Book, and the chosen time is kept through sign-in (widget test).
  - [x] Time chips in a 3-column grid, one style, under Morning / Afternoon / Evening.
  - [x] Before the join window: "Join opens at 9:50 AM" as disabled text. ("Add to calendar" left: no calendar package yet.)
  - [x] Topic hint "Topic (optional)" not cut.

### B-232 · P3 · S · todo — Public small fixes
- Source: R4 K, N, M; R1 §20. Roles: Reader. Decision: none.
- Acceptance:
  - [ ] Notifications empty state centred with an icon and one line.
  - [ ] Library rows show scholar, date and the first line of the answer.
  - [ ] Scholar card shows "Next free: Wed 9:00 AM".
  - [ ] Reader bottom bar uses the floating glass pill.

## Theme 10: Scholars

### B-233 · P1 · M · done — Full-screen answer composer
- Source: R4 V (P1). Roles: Scholar, Reader. Decision: none.
- Files: `features/scholars/scholar_home_screen.dart`.
- Acceptance:
  - [x] "Answer" opens a full screen: question on top, large answer field, optional References, Preview, Send answer.
  - [x] The draft autosaves; leaving and returning keeps it.
  - [x] The reader sees the answer and references (demo sync as in R4 X).

### B-234 · P1 · S · done — "About me" and call length are separate
- Source: R4 W (P1). Roles: Scholar. Decision: none.
- Acceptance:
  - [x] About me has its own Save.
  - [x] Call length is a 15 / 30 min segmented control on Profile; editing About me cannot change it (test).

### B-235 · P1 · M · done — A call with no Meet link is flagged
- Source: R4 W (P1), Top 10 #10. Roles: Scholar, Reader. Decision: an in-app room fallback needs Q-13 (not part of this item).
- Acceptance:
  - [x] A booked call with no link shows "No Meet link yet" with a black "Add link" pill.
  - [x] The scholar gets a notice 24 hours and 1 hour before a call that still has no link (SQL check of the job).
  - [x] The reader's Join, inside the window but with no link, says "Your scholar is adding the link" instead of "Please wait".

### B-236 · P2 · S · done — Female-scholar requests
- Source: R4 V. Roles: Scholar, Admin. Decision: none.
- Acceptance:
  - [x] A male scholar does not see "Take this question" on a female-scholar request; it shows "Waiting for a female scholar".
  - [x] If no female scholar is active, the Admin gets a notice.

### B-237 · P2 · S · todo — Scholar Questions list
- Source: R4 V. Roles: Scholar. Decision: none.
- Acceptance:
  - [ ] Questions tab badge with the number waiting; chips Due soon and Topic.
  - [ ] Answered items read "Your answer · 22 Dec" and "In the library" when approved.

### B-238 · P2 · M · todo — Scholar Calls and weekly times
- Source: R4 W. Roles: Scholar. Decision: none.
- Acceptance:
  - [ ] Each call shows the topic or "No topic given", the parent-present line when relevant, and a "Past calls" section.
  - [ ] Profile and Calls use the scholar's saved time zone and the B-109 format.
  - [ ] Removing a weekly time shows "Removed Mon 9:00 AM to 9:00 PM" with Undo.

### B-239 · P2 · M · todo (unblocked: Q-38 decided) — Scholar moves, cancels, time off, no-show
- Source: R4 W. Roles: Scholar, Admin, Reader. Decision: Q-38.
- Acceptance:
  - [ ] Decision (2026-12-23, Q-38): on the call card a scholar can "Block time off" and "Mark no-show"; Move and Cancel say "Ask the Admin" and the Admin does them; the reader gets a notice in their time zone for any change (SQL: a scholar calling the move or cancel RPC is refused).
  - [ ] The actions the owner gives to scholars exist on the call card; the rest go through the Admin; the reader is told of any change.

### B-240 · P3 · S · todo (unblocked: Q-34 decided) — Age for free accounts and scholar questions
- Source: R4 B, L. Roles: Reader, Parent. Decision: Q-34. (B-092 18+ proof stays rejected.)
- Acceptance:
  - [ ] Decision (2026-12-23, Q-34): sign-up says "Free accounts are for people aged 16 and over". A reader under 18 cannot send a question or book a call and sees "Please ask through a parent's account". With today's sign-in rule this shows when the account is created at the Send or Book step (B-251).
  - [ ] Sign-up states the minimum age; under-18 asking follows the owner's rule.

## Theme 11: Demo data

### B-241 · P1 · S · done — A new family sees its own "waiting for a team" state
- Source: R1 §3 (P1). Roles: Parent. Decision: none.
- Acceptance:
  - [x] Demo: sign up as a new parent, finish onboarding: Today shows "Waiting for a team" and Billing "Nothing to pay yet"; the Khan family's learners do not appear.

### B-242 · P2 · M · in progress — Demo data tells one story
- Source: R1 §7, §14, §17, §18; R2 S5, P4, N3. Roles: all. Decision: none.
- Files: `data/sample_data.dart`, `core/demo_people.dart`, `data/demo_attendance.dart`.
- Acceptance:
  - [ ] Each learner's lessons move forward in time; homework names the page ("Read page 43 twice").
  - [ ] One sent weekly report per child and a sent assessment for Maryam. (Done for Aisha, Yusuf and Ibrahim: a sent placement assessment and a sent weekly report each. Maryam starts today in the demo, so her assessment is today's class; a sent one needs her start date moved, which changes the parent story.)
  - [x] November payslip and the QC's November sheet show the same number of classes. (Office dev, Batch 1: pay lines, payslips and both teams' sheets come from the same demo rows; Team Bilal is listed.)
  - [ ] Homework-done notice goes to the parent, not the learner.

### B-243 · P2 · S · done (office dev) — Demo dashboard numbers come from the demo lists
- Source: R3 Across (demo numbers). Roles: Admin, Coordinator. Related B-089. Decision: none.
- Acceptance:
  - [ ] Open complaints, classes today and the other tiles equal the counts in their lists in demo (test).

### B-244 · P3 · S · done (teaching dev) — Chat quick replies for staff
- Source: R2 M3. Roles: Teacher, QC. Decision: none.
- Acceptance:
  - [ ] Three templates in staff chat: "Class is starting, please join", "Running 5 minutes late", "Please revise page …".


### B-245 · P3 · S · todo (unblocked: Q-26 decided) — Weekly report day in the copy
- Source: R2 Q9; R1 §7. Roles: QC, Parent. Decision: Q-26.
- Acceptance:
  - [ ] Decision (2026-12-23, Q-26): Monday to Sunday weeks, sent by Monday evening family time. The QC card and the parent's empty state say "Weekly reports arrive by Monday evening".
  - [ ] The QC "All done" card and the parent's weekly empty state name the same day, and the weekly page uses the matching week.

---

## Theme 12: Owner features (decided 2026-12-23)

Added by the project manager on 2026-12-23 from the owner's new instructions (see the decisions table in `owner_questions.md`). B-246 to B-271 are already being built by the area developers, so they start as "in progress". B-272 (from Q-24) and B-273 (found while writing the go-live checklist) are todo and sit in Batch 4.

Rules for every item here:
- Works in demo mode (no Supabase config) and against Supabase; fits 360 x 780 with no overflow; `flutter analyze && flutter test` green; items that touch the database also pass `docs/team/db_checks.sh` (ends with `DB CHECKS OK`).
- Religious text, translations, Mushaf pages and adhan audio ship only from a file whose source, version, checksum and licence are recorded in a `SOURCE.md` (never typed or generated). Where the licence is still outstanding (go-live checklist), the code, data format and download path are built and tested with small placeholder fixtures labelled "Sample", and that content stays off in a live build.
- Nothing on the phone (location, the Fajr alarm photo, voice) is sent to our server.

### Quran

### B-246 · P1 · M · in progress (Quran developer: built and tested; left: syncing the choice to the server when signed in, a Nastaliq font for Urdu (Noto Naskh now), and the owner's Tanzil terms Q-01) — Translations in English, Urdu and Hindi, chosen by location
- Source: owner instruction 2026-12-23 (replaces Q-01's "Pickthall only"). Roles: guest, Reader, Parent, Learner, staff in Quran & Dhikr.
- Acceptance:
  - [ ] Reading options has "Translation": English, Urdu, Hindi, or Off; the choice is kept on the phone (done) and, when signed in, synced with reading progress (not yet).
  - [x] First use picks the default from the person's country: the prayer place's country if set, else the phone's region. Pakistan → Urdu, India → Hindi, any other → English (unit test for PK, IN, GB, US, and a GB phone with Lahore as prayer place → Urdu). The profile's country, when signed in, comes first (lead's rule).
  - [ ] Urdu shows right to left in an Urdu Nastaliq-friendly font (Noto Naskh Arabic for now); Hindi in Devanagari; each under the Arabic ayah, at the reader's text size (done).
  - [x] English is Pickthall, recorded in `assets/quran/MUSHAF_SOURCE.md` (test: 6236 ayahs, 1:1, 2:255, 112:1). It is Tanzil's digital copy, so Q-01 still applies.
  - [x] A language with no licensed file recorded falls back to English with one line "Urdu translation coming soon" (or Hindi); test with the Urdu file absent.
  - [x] "About the text" lists each translation and its translator; the terms are in MUSHAF_SOURCE.md.

### B-247 · P1 · M · done (Quran developer; tests in test/quran_mushaf_test.dart) — Surah | Page reading mode
- Source: owner instruction 2026-12-23. Roles: as B-246. Uses B-248's downloaded pages.
- Acceptance:
  - [x] The Quran reader has a "Surah | Page" switch (inside a surah "Text | Mushaf"); the choice is remembered.
  - [x] Page mode shows one Mushaf page at a time, swiping right to left, with the page number, juz and surah name; "Go to page" and the last-read page work (test: open page 50, leave, return, still page 50).
  - [x] Switching from Surah to Page opens the page that holds the ayah being read, and back again (test with 2:255).
  - [x] Before a page is downloaded, Page mode shows "Connect to the internet once to download this page." with Retry and "Download all pages for offline", not an error (pages download one by one as opened; the owner's Option A).

### B-248 · P1 · M · in progress (Quran developer: Madani 15-line done; IndoPak blocked, no authentic licensed 16-line layout found; KFGQPC written approval recommended) — Mushaf pages downloaded once: IndoPak 16-line default, Madani 15-line option
- Source: owner instruction 2026-12-23. Database/storage: a public-read Supabase storage bucket with one folder per Mushaf and a `manifest.json` (file names, sizes, SHA-256, version).
- Acceptance:
  - [ ] Reading options → "Mushaf": IndoPak 16-line (default) or Madani 15-line. Blocked: no IndoPak page layout with a clear licence on the reachable hosts (MUSHAF_SOURCE.md); Madani 15-line only.
  - [x] Download (Madani): "Download all pages" shows the size (about 210 MB, use Wi-Fi), progress and Cancel; it resumes where it stopped (files already kept are skipped); every file is checked against the manifest's SHA-256 and a bad file is refused and fetched again next time (tests with a fake fetch).
  - [x] After download, Page mode works with the phone offline; "Remove downloaded pages" frees the space.
  - [x] Works for guests (no sign-in); the bucket is read-only to the public and writable only by the service role (`supabase/tests/quran_mushaf_check.sql` in `db_checks.sh`).
  - [ ] Demo: downloads the real pages from the pinned public copies (lead's Option A: "demo reads fixtures or downloads for real"); tests use pages 1 and 2 as fixtures. No "Sample pages" set was made.

### B-249 · P2 · S · done (Quran developer; folder names checked on the Admin's phone before adding, everyayah.com unreachable here) — More reciters from everyayah.com
- Source: owner instruction 2026-12-23; Q-03.
- Acceptance:
  - [x] Listen has a reciter picker with 11 reciters in demo (the Admin adds the 8 well-known ones with one tap in a live build), the choice remembered.
  - [x] Each reciter's ayah URL is built from one table (folder plus `SSSAAA.mp3`); a unit test checks 1:1 and 114:6 for every reciter.
  - [x] In a live build, listening stays off until the Admin ticks "Recitation host permission on file" (app_settings `quran_audio_host_permission`, Q-03); demo and test builds have it on.

### Families and Welcome

(The Welcome screen order itself is B-198, now in progress with the Families/Welcome developer.)

### B-250 · P1 · M · partly done (Families/Welcome developer: app side; the SQL self-learner link is not built) — Enrol: "Who is learning? My child / Myself / Both"
- Source: owner instruction 2026-12-23. Roles: new family, Reader enrolling.
- Acceptance:
  - [x] "Enrol your child or yourself" opens "Who is learning?" with My child, Myself, Both.
  - [x] (app) My child: today's onboarding. Myself and Both: "Add myself" first, an adult learner with the parent's own name, on the parent account; Both then "Add a child". Not built: a database link from the self learner to the parent's profile. Myself: the adult is the learner on their own parent account (no PIN login for themselves). Both: the adult plus one or more children in one onboarding, one price review and one payment.
  - [x] The female-team choice (B-011) applies to every girl 10+ and every woman, including an adult enrolling herself. (The same learner form.)
  - [ ] SQL: `submit_onboarding` accepts a self learner plus children; the self learner is linked to the parent's own profile; a second self learner is refused.
  - [ ] Demo: "Both" with one child creates two learner cards, both "waiting for a team" (B-241).

### B-251 · P1 · M · partly done (Families/Welcome developer; see the SQL note) — Sign-in only where it is needed
- Source: owner instruction 2026-12-23. Roles: all.
- Acceptance:
  - [ ] Quran, Dhikr, Hadith, Qibla, Prayer and Donate open without signing in (widget test for each from the Welcome screen).
  - [x] Scholars (Library not for guests yet): a guest can browse scholars and the Library, write a question and pick a call time; sign-in or a free account is asked only at Send or Book, and the draft or chosen time is kept (B-230, B-231).
  - [ ] Parent, Learner, Staff and Admin screens always need sign-in; a guest deep link to them opens sign-in (router test).
  - [ ] SQL: nothing new is granted to `anon`; `companion_settings()` stays the only anon function (rls_check). **Conflict, for the lead:** browsing scholars and free times without any login needs server reads. 20261262000100 opens three read-only functions to anon (`scholar_settings`, `guest_scholars`, `guest_scholar_slots`; no ids beyond the scholar's, no bookings), and rls_check lists them. The other way is an anonymous login for browsing, which the owner ruled out for Scholars.

### B-252 · P1 · M · in progress (Families/Welcome developer; the spaces, six tiles, staff switch and links are built by the Dhikr developer, see dev_log) — Home tiles; Prayer and Dhikr as separate spaces
- Source: owner instruction 2026-12-23. Roles: Parent, Learner, Reader, guest; staff through the pill. Builds on "Home front" in `dev_log.md`.
- Acceptance:
  - [ ] Home tiles, in order: My classes, Quran, Prayer, Dhikr, Scholars, Donate, each with a live line (for example Prayer "Asr 2:04 PM · in 38 min"). A Reader or guest sees "Join classes" on My classes, which opens Enrol.
  - [ ] Prayer is its own space (Times, Qibla, Hijri, Fajr alarm); Dhikr is its own space (Adhkar, Tasbeeh, 99 Names, and More: Hadith, Zakat). Each has "‹ Home".
  - [ ] A tile or tab goes when its module is off (B-068); with every companion module off the app opens on the classes (existing rule kept).
  - [ ] Staff keep their work screen first; the "Quran & Dhikr" pill opens Quran, Prayer and Dhikr with "‹ Back to work"; no Donate for staff (Q-31).
  - [ ] Links like `/parent?space=prayer&tab=Qibla` open the right tab (test).

### Prayer, Adhan and Qibla

(B-083 prayer notifications is the base; the Prayer/Adhan/Qibla developer owns it with these.)

### B-253 · P1 · M · done (Prayer/Adhan/Qibla developer; the adhan is the bundled neutral chime until licensed recordings are uploaded, see assets/adhan/SOURCE.md; iPhone uses the default sound) — Adhan at prayer times, a mode per prayer
- Source: owner instruction 2026-12-23. Builds on B-083's scheduler.
- Acceptance:
  - [ ] Prayer → Adhan: for each of Fajr, Dhuhr, Asr, Maghrib, Isha a mode: Full adhan, Short, Beep, Vibrate, Off. Every prayer starts Off until the person chooses; the first choice asks for notification permission once.
  - [ ] At the prayer time the chosen sound plays through a local notification; Vibrate has no sound; Off schedules nothing (test with the fake scheduler: London fixed date, 7 days, the right sound per prayer, at most 35 pending).
  - [ ] Android: one notification channel per sound, so changing the mode takes effect; iOS: sounds are at most 30 seconds, so "Full" plays the 30-second version on iOS (stated under the setting).
  - [ ] Changing city, method or mode reschedules; the `companion_prayer` module off cancels everything (test).
  - [ ] Demo: "Play now" previews each mode.

### B-254 · P2 · S · done, waiting for recordings (Prayer/Adhan/Qibla developer: voice list with preview and one-time download, Fajr file used for Fajr, reminder per prayer; no recording has a recorded licence yet, so a live build offers only the bundled sound) — Muezzin choice, pre-alert and the Fajr adhan
- Source: owner instruction 2026-12-23.
- Acceptance:
  - [ ] "Muezzin": a list of recordings with a preview button; the choice is used for every Full and Short adhan.
  - [ ] Fajr uses the Fajr adhan of the chosen muezzin (with "as-salatu khayrun min an-nawm") automatically.
  - [ ] "Pre-alert" per prayer: Off, 5, 10, 15 or 30 minutes before, a gentle notification "Asr in 10 minutes" (scheduler test).
  - [ ] Each recording's source and licence is in `SOURCE.md`; one without a recorded licence is not offered in a live build.

### Fajr alarm

### B-255 · P2 · M · done (two open points for the lead) — Fajr alarm that rings until stopped
- Source: owner instruction 2026-12-23. Roles: anyone (no sign-in). Lives in the Prayer space.
- Files: `data/companion/fajr_alarm*.dart`, `features/companion/fajr_alarm/*`; one line in `prayer_screen.dart` (`FajrAlarmTile`, a `ListTile` that pushes `FajrAlarmScreen`; move it into the new Prayer space when B-249 lands); `FajrAlarmGate` in `app.dart`.
- Acceptance:
  - [x] Set "At Fajr" or "N minutes before Fajr" (from the app's prayer times) or a fixed time; on or off per day of the week; follows the next day's Fajr automatically (test with a fixed clock across a date change). Also "after Fajr", up to 60 min; tests cross the UK clock change both ways.
  - [x] Android: an exact alarm with a full-screen alarm page that rings and vibrates until stopped, and is re-set after a restart of the phone; if exact alarms are refused, the page says so and offers the setting.
  - [ ] iOS: uses the system alarm service where the phone's iOS has it; on older iOS, repeated time-sensitive notifications every minute for 10 minutes, and the screen says that iOS limits app alarms. Done: the 10 notifications and the note (behind "i"). Not done: the iOS 26 system alarm service (AlarmKit) — no maintained Flutter plugin was taken in this pass.
  - [ ] Snooze is not offered (the point is to get up); the stop is B-256 or B-257. Open: the Fajr alarm brief from the lead (agreed with the owner) asks for a snooze switch, off by default, at most once for 5 minutes. Built that way; lead to confirm or remove (one switch in `fajr_alarm_screen.dart`).
  - [x] Demo: "Test alarm in 10 seconds" (shown once the photo is tested).

### B-256 · P2 · M · done — Stop the alarm by matching a saved photo
- Source: owner instruction 2026-12-23 (owner chose photo match over OCR).
- Acceptance:
  - [x] Set-up: "Take a photo of something fixed away from your bed, like the basin"; the app keeps the photo on the phone only (app storage, never uploaded; removed when the alarm is deleted). Three photos (light on, light off, another angle) are kept only as embeddings and one small picture; "Remove" deletes them.
  - [x] When ringing, "Stop" opens the camera ("I'm up"); the alarm stops only when the new photo matches the saved one, compared on the phone (behind a matcher interface: `WakeVision`, `WakeEmbedder`, `WakeMatcher`).
  - [x] Matcher test with fixture photos: the same object from a slightly different angle and light matches; a different object, a blank wall and a dark frame do not (embeddings of CC0 sample images from the bundled model, `test/fixtures/wake_embeddings.json`).
  - [x] Three failed tries say "Move closer and turn on the light"; the sound keeps going.
  - [x] iOS and Android camera permission text says why ("to stop your Fajr alarm; the photo stays on this phone"). Android has no permission text; the iOS string is updated.
  - [x] "Test it now" must match before the alarm can be turned on (test).

### B-257 · P2 · S · done (one open point for the lead) — Typed-code safety exit
- Source: owner instruction 2026-12-23.
- Acceptance:
  - [ ] After 60 seconds of ringing, or at once if the camera is not allowed or not working, "Can't take the photo?" shows a random 12-character code to type exactly; typing it stops the alarm. Done: at once with no camera (test). Open: the lead's brief says after 3 failed tries or 2 minutes of the camera, labelled "Type this code instead"; built that way (`SafetyExit.waitAllowed`), lead to pick 60 s or 2 min.
  - [x] The code changes each time; copy and paste are off for that field (widget test: wrong code keeps ringing, right code stops).
  - [x] The alarm's history shows "Stopped with photo" or "Stopped with code".

### Dhikr, Tasbeeh, Adhkar and 99 Names

### B-258 · P2 · S · done (Dhikr developer: seven sourced phrases plus Custom in a pill row, own count and target each, Tasbeeh Fatimah 33/33/34 ending on Done; the day history is the total of all phrases) — Tasbeeh phrase picker and Tasbeeh Fatimah
- Source: owner instruction 2026-12-23; Q-05 (c).
- Acceptance:
  - [ ] "Change dhikr" opens a picker of phrases from the reviewed Adhkar dataset (Arabic, transliteration, meaning) plus "Custom count"; the target is editable.
  - [ ] "Tasbeeh Fatimah" runs 33 SubhanAllah, 33 Alhamdulillah, 34 Allahu Akbar in sequence, moving on by itself with a stronger haptic at each change (widget test taps 100 times and ends on "Done").
  - [ ] Counts are kept per phrase in the history (B-218 list).

### B-259 · P2 · M · done (Dhikr developer: Arabic recogniser with transliteration accepted; stops after 2 quiet minutes or when the page is left; with no Arabic recogniser it offers "Count each phrase I say" by sound, as the owner asked, instead of hiding the button) — Tasbeeh voice counting
- Source: owner instruction 2026-12-23.
- Acceptance:
  - [ ] A microphone button starts voice counting for the chosen phrase; each time the phrase is heard the count goes up by one, with the same haptic as a tap.
  - [ ] Uses the phone's speech recogniser in Arabic (with the English transliteration also accepted); test with a fake recogniser stream: "subhanallah subhanallah alhamdulillah" adds 2 to SubhanAllah.
  - [ ] No audio is saved or sent to our server; the microphone permission text says so; if the phone has no recogniser, the button is hidden and tapping still works.
  - [ ] Voice counting stops after 2 minutes of silence or when the screen is left.

### B-260 · P1 · M · partly done (Dhikr developer: 9 categories from a licensed dataset with a reference on every item; the complete Hisn al-Muslim needs a licensed dataset with references, see assets/adhkar/SOURCE.md "What is missing") — Full Hisn al-Muslim with references and categories
- Source: owner instruction 2026-12-23; Q-04.
- Acceptance:
  - [ ] Adhkar lists all Hisn al-Muslim categories (morning, evening, after prayer, sleep, waking, home, travel, mosque, food, illness, and the rest) with Arabic, transliteration, meaning, repeat count and the hadith reference (book and number) for every entry.
  - [ ] Data from a dataset recorded in `SOURCE.md` with a checksum; asset test checks the category and entry counts and spot-checks three entries.
  - [ ] A category whose English text is not licensed and reviewed is hidden from families and readers in a live build (B-217 rule); visible with "Sample" in demo.
  - [ ] Category search ("travel") finds the category.

### B-261 · P2 · S · done (Dhikr developer: a new random item each time the page opens, as the owner asked; a dua cited by two books counts under both, so book counts can add up to more than the total) — Random dhikr card and "by hadith book" view
- Source: owner instruction 2026-12-23.
- Acceptance:
  - [ ] A "Dhikr for you" card on the Dhikr space shows a random entry (changes daily, "Another" shows a new one), with its reference; tapping opens it in its category.
  - [ ] "By hadith book" lists the books the references come from (Bukhari, Muslim, Abu Dawud, Tirmidhi, …) with counts; tapping a book lists its adhkar (test: counts add up to the total).

### B-262 · P2 · S · done for the list (Dhikr developer: 99 sourced names and English meanings, searchable, detail view; the academy's own meanings by its Teacher wait on Q-12) — 99 Names with meanings
- Source: owner instruction 2026-12-23; Q-12.
- Acceptance:
  - [ ] 99 Names shows each name in Arabic, transliteration and meaning, in a grid that opens a detail card; search by meaning or transliteration.
  - [ ] Arabic names from a recorded source; the English meanings are the academy's own, written by its Teacher, recorded in `SOURCE.md` with the reviewer and date.
  - [ ] Asset test: exactly 99 entries, numbered 1 to 99, none empty.

### Hadith and Zakat

### B-263 · P1 · M · doing — Hadith data for nine books, downloaded once per book
- Source: owner instruction 2026-12-23; Q-12. Books: Bukhari, Muslim, Abu Dawud, Tirmidhi, Nasa'i, Ibn Majah, Muwatta, Riyad as-Salihin, 40 Nawawi.
- Acceptance:
  - [ ] One data format for all nine (book, chapter, number, Arabic, English, grade where given, reference), documented in `SOURCE.md` with the source and licence of each book.
  - [ ] Each book downloads on first open from the academy's Supabase storage (manifest with SHA-256, resume, checksum check) and then works offline; guests can download (public read, service-role write).
  - [ ] Asset or import test per book: the hadith count matches the manifest; spot-check Bukhari 1 and 40 Nawawi 1 references.
  - [ ] Demo: a small placeholder set per book labelled "Sample".
  - Doing (Hadith/Zakat developer). Done: one format for all books (the dataset's edition files, joined by hadith number; book, chapter, number, Arabic, translation, grades, reference), source, licence, translators and SHA-256 in `assets/hadith/SOURCE.md`; each book downloads once (Arabic + the person's translation), checked against its SHA-256, kept on the phone; guests can download; tests check the bundled index (counts, chapters, Bukhari title and translator) and 40 Nawawi 1. Source: the public-domain hadith-api dataset at a pinned commit (lead's instruction), from its CDN with GitHub as fallback; the Admin can point at the academy's Supabase storage (`scripts/hadith_upload_storage.sh`). Left: Riyad as-Salihin (no openly licensed copy; needs sunnah.com, Q-12); download resume (a failed download starts again); the demo uses the real books, not a sample set.

### B-264 · P1 · M · done — Hadith browser
- Source: owner instruction 2026-12-23. After B-263.
- Acceptance:
  - [ ] Hadith → nine book cards (with "Download" or "Ready") → chapters → hadith list → hadith page with Arabic, English, grade and "Sahih al-Bukhari 1" style reference.
  - [ ] Copy and Share give the text with its reference and source; Next and Previous move within the chapter.
  - [ ] A book whose licence is not on file is shown as "Coming soon" in a live build (B-209 card).
  - Done (Hadith/Zakat developer): Hadith → eight books with "In the app", size or "On this phone" and a Download button, Riyad as-Salihin "Not added yet" → chapters → hadith list → page with Arabic (Amiri Quran), English or Urdu, grades with grader, "Sahih al-Bukhari 1". Copy and Share (WhatsApp, email, copy) give text, reference, grade and source; Next/Previous stay in the chapter. Live build without the licence: Coming soon card. Tests: `test/hadith_library_test.dart`.

### B-265 · P2 · S · doing — Hadith search and bookmarks
- Source: owner instruction 2026-12-23. After B-264.
- Acceptance:
  - [ ] Search in English and Arabic across downloaded books, results grouped by book; "Bukhari 52" jumps to that hadith.
  - [ ] Bookmarks for hadith sit in Saved next to ayah bookmarks; they sync when signed in (SQL: owner-only rows, like `reader_bookmarks`).
  - Doing (Hadith/Zakat developer). Done: search in a book by number ("52", "402.2") or English/Arabic words (harakat ignored); Bookmarks on the phone (app bar of Hadith). Left: search across all downloaded books grouped by book, "Bukhari 52" jump, and bookmark sync (a table like `reader_bookmarks`) and showing them in Quran → Saved (Quran developer's screen).

### B-266 · P1 · M · done — Zakat calculator: silver nisab by default, gold option
- Source: owner instruction 2026-12-23; Q-37.
- Acceptance:
  - [ ] Inputs: cash at home and in the bank, gold and silver (grams or value), business stock, money owed to you that you expect back, shares and investments, minus debts due now; each with a one-line help.
  - [ ] Nisab: silver by default, with a switch to gold; the weights are settings (default 612.36 g silver, 87.48 g gold) and the prices come from the Admin with their date (B-184).
  - [ ] Result: "Zakat due: £X (2.5% of £Y)" or "Below the nisab of £Z: no Zakat due", in the person's currency including PKR; a breakdown by input.
  - [ ] Unit tests on fixed numbers: below silver nisab, above silver but below gold, debts larger than assets, PKR.
  - [ ] "Pay Zakat" shows only when the Admin offers Zakat (Q-37); the disclaimer and "Ask a scholar" link stay.
  - Done (Hadith/Zakat developer): inputs cash, gold and silver (weight in g or tola with karat or fineness, or value), business stock, money owed, investments, pension, other, less debts and bills, each with an "i"; silver nisab by default with a note, gold switch; prices prefilled from a free CC0 source with "Price updated … · source", else the academy's, else entered; always editable. Result "Zakat due: £X (2.5% of £Y)" or "Below the nisab of £Z: no Zakat due" in GBP, EUR, USD, CAD or PKR, breakdown, hawl note with the Hijri date, Give your zakat only when the Admin offers Zakat, Ask a scholar. Unit tests in `test/zakat_test.dart`. Nisab weights are the fixed standard figures (87.48 g, 612.36 g), not Admin settings; the Admin's price date is B-184.

### Donations

### B-267 · P1 · S · done (Donations developer; see notes) — Donation funds
- Source: owner instruction 2026-12-23.
- Acceptance:
  - [x] Funds, in order: Sadaqah Jariyah, Water well, Masjid, Feed the poor, Give water, Gift a Quran, Sponsor a student, Help teach the Quran, General Sadaqah, and Zakat only when the Admin offers it; each with a one-line description and an icon.
  - [x] (Partly) A new migration seeds them only where no fund exists yet, per the lead's instruction, so a project with its own causes keeps them untouched; it does not rename "Sponsor a learner". The Admin can edit, reorder, close or archive any fund. Was: A new migration seeds them (existing causes and their gifts are kept; "Sponsor a learner" becomes "Sponsor a student"); the Admin can edit, reorder and switch any off.
  - [x] Demo has the same list; a gift to each fund shows in My donations and the Admin totals (test for two funds).

### B-268 · P1 · M · partly done (Donations developer; identity link and the full anonymous RPC sweep left) — Guest donations with Supabase anonymous sign-in
- Source: owner instruction 2026-12-23.
- Acceptance:
  - [x] A guest taps Give: the app signs in anonymously (only at payment), asks only for an email for the receipt (and a name unless "Give anonymously"), and goes to the review sheet (B-229) and checkout.
  - [x] (Partly) SQL probe (in `db_checks.sh`, `donations_v2_check.sql`): an anonymous user can create and read only their own donations, gets no profile and so no role, and is refused the Admin fund and payment RPCs. Left: a sweep of every other RPC granted to `authenticated`. Was: every other RPC granted to `authenticated` refuses or returns nothing for an anonymous user (checked through the `is_anonymous` claim), and anonymous users cannot become any other role.
  - [ ] (Left) When the guest later creates an account on the same phone, their gifts move to it (identity link test); receipts reach the email given.
  - [x] Demo: Give works signed out with the fake checkout. Go-live: anonymous sign-ins on, with CAPTCHA (checklist).

### B-269 · P1 · M · done (Donations developer) — PKR gifts: payment-gateway choice and a demo gateway
- Source: owner instruction 2026-12-23 ("a Pakistani payment gateway next to Stripe for PKR"). First of two parts.
- Acceptance:
  - [x] PKR is a currency in Donate; a person in Pakistan (prayer place or phone region) starts in PKR (B-097 rule extended); amounts and fund targets show "Rs 5,000".
  - [x] Each donation records its payment provider (`stripe` or the Pakistani gateway); `create-donation` sends PKR to the Pakistani gateway and the other currencies to Stripe (Deno test).
  - [x] PKR gifts are one-off (the page says "Monthly gifts in PKR are not available yet."); "Monthly" shows "Monthly giving in PKR is coming later".
  - [x] Demo: a fake Pakistani checkout that marks the gift paid; it shows in My donations and the Admin totals in PKR.

### B-270 · P1 · M · done against Safepay's published API, sandbox run left to the owner (Donations developer) — Pakistani gateway checkout and signed webhook
- Source: as B-269. Second part. Direction: a hosted-checkout gateway with a sandbox and signed webhooks (shortlist: Safepay, PayFast, JazzCash); the developer builds against the sandbox of the one the owner opens an account with.
- Acceptance:
  - [x] A new edge function starts the gateway's hosted checkout (`create-donation`, gateway-agnostic) for a pending PKR donation and returns the payment URL; the return goes to `rattil://app/...`.
  - [x] A webhook function (`pk-webhook`) verifies the gateway's signature, is idempotent, checks amount and currency against the stored donation, and is the only path that marks a PKR gift paid or failed (Deno tests with sample signed and tampered payloads).
  - [x] Keys only as Supabase secrets; README "Payments" section lists them and the webhook URL.

### B-271 · P2 · S · done (Donations developer) — Admin sees gifts by gateway and currency
- Source: owner instruction 2026-12-23 ("link it to the admin side").
- Acceptance:
  - [x] Admin → Donations: totals per fund per currency (PKR never added into GBP), a Provider filter (Stripe, Pakistani gateway), and the CSV has provider and currency columns (B-077 safety kept).
  - [x] (In Admin → Donations → Settings → Payment settings) Admin → Settings → Payments shows "Stripe: set up / not set up" and "Pakistani gateway: set up / not set up" from a check that returns only true or false, never a secret (Deno test).

### From the decisions and the go-live review

### B-272 · P2 · S · todo — Classes not accepted 30 minutes before start alert the Coordinator
- Source: Q-24 (decided 2026-12-23). Roles: Teacher, Coordinator.
- Acceptance:
  - [ ] Teacher Today says "Accept tonight's classes by {shift start}".
  - [ ] SQL: a class not accepted 30 minutes before its start creates one Coordinator alert (no duplicates on re-run of the job); accepting afterwards clears it.
  - [ ] Demo: an unaccepted class at +25 minutes shows the alert in the Coordinator's monitor.

### B-273 · P1 · S · todo — iPhones open rattil:// links
- Source: project manager, go-live review 2026-12-23. `app/ios/Runner/Info.plist` has no `CFBundleURLTypes`, while the reset-password email (`rattil://app/reset-password`, B-114) and the Stripe return (`rattil://app/parent`) use the scheme; Android already declares it.
- Acceptance:
  - [ ] `Info.plist` declares the `rattil` URL scheme; on an iOS simulator, `xcrun simctl openurl booted rattil://app/reset-password` opens the reset page.
  - [ ] The reset, Stripe and Pakistani-gateway returns are listed in the README with the Supabase redirect URL to add.

## Merged duplicates (for the record)

| Finding | Reports | Item |
|---|---|---|
| Selected chip black on black | R1, R3, R4 | B-099 |
| Forgot password | R1, R2, R4 | B-114 (families, readers), B-115 (staff) |
| Time zones shown to people | R1, R2, R3, R4 | B-110, B-124, B-125, B-126 |
| Date and time formats | R1, R2, R3, R4 | B-109 |
| Notifications: tap, audience, demo text | R1, R2, R3, R4 | B-153, B-154 |
| Pay currency | R2, R3 | B-165 (Q-17) |
| Auto-refresh and live data | R1, R2, R3 | B-129 (parent), B-156 (office), B-157 (staff) |
| Sign out without confirm, crowded app bar | R1, R2, R3, R4 | B-105 |
| Donate for staff | R2, R4 | B-106 (Q-31) |
| Tabs under 11 px | R2, R3 | B-104 |
| Status colours (mint, purple, grey due) | R1, R2, R3 | B-101 |
| Page gutter | R2, R3 | B-102 |
| Plurals | R2, R3 | B-108 |
| Money format | R1, R4 | B-110 |
| Unreviewed Adhkar groups | R1, R4 | B-217 |
| Stop a monthly gift | R4 (twice) | B-086 |
| Teacher status for the QC | R2 Q1, SC2 | B-132, B-038 |
| Late thresholds | R2 A1, R3 Settings | B-051 (values), B-172 (labels) |
| Makeup booking | R1, R3 | B-039 (parent), B-173 (Coordinator) |
| Weekly report day | R1, R2 | B-245 (Q-26) |

## Rejected

| Finding | Why |
|---|---|
| R1 §4 "make sure the demo banner never ships in a release build" | Already true: the banner shows only in demo mode (no Supabase config). Not a change. |
| R4 B "UK GDPR age check" as proof of age | Same as B-092: a typed age is self-declared; real checks need an outside identity service we do not have. The age statement itself is B-240. |
| R4 Q "prayer reminders" as a new item | Duplicate of B-083 (prayer-time notifications), already planned. |
| R1 §12 "stop one learner / pause" as a new item | Duplicate of B-025 and B-044; docs/03 already sets the pause rule. |
| R2 RP3 "Teacher rating in weekly report" as a new item | Duplicate of B-048. |
| R4 E "offline caching of recitations" as an item now | Needs the recitation host's licence (Q-03); raised as part of that question, no item until answered. |
| R4 W "default to the in-app room when no Meet link" | Needs a LiveKit server we do not have (Q-13). B-235 covers the warning and reminders. |
| Fajr alarm stopped by reading a shown number with OCR (2026-12-23 option) | The owner chose the photo match (B-256), which runs on the phone at no cost; OCR is not built. |
| Monthly gifts in PKR (2026-12-23) | Not at first: PKR gifts are one-off (B-269) until the chosen Pakistani gateway offers recurring card payments; reopen then. |
| B-066 self-hosted LiveKit as the default video | Q-13 decided: stay on Google Meet for launch. Reopen if the owner rents a server. |
| Copying another app's Mushaf images, translations or adhan audio | Only files whose licence is recorded in `SOURCE.md` ship (B-246, B-248, B-254, B-260, B-263); see the go-live checklist. |
