# Rattil backlog

Owner: project-manager. This is the single source of what to build next.
Inputs for round 1: `business_review.md` (gaps G1 to G22, risks R1 to R8, the docs/03 table) and `qa_report.md` (R1-QA-01 to R1-QA-18). Round 3 adds QA verify r1 to r3 (`qa_verify_r1.md`, `qa_verify_r2.md`, `qa_verify_r3.md`) and `dev_log.md`; its new items are B-083 to B-098 (R3-1 to R3-16), and its plan is kept as "Round 3 plan" below. Round 4 adds the four reviews in `reviews/round4/` (UI/UX, code, tech stack, product, each with a checklist audit); its items are B-274 to B-395 (R4-1 to R4-124) in "Round 4 items" near the end, and its plan is "Round 4 plan (kept for the record)" below. Round 5 works on the open gaps of the owner's two checklists (`reviews/round4/checklist_summary.md`); its tasks R5-0 to R5-12 and new items B-400 to B-411 are in "Round 5 items" near the end, and its plan is "This round (R5)" just below.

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
- Every new migration is a new file dated after the newest one in `supabase/migrations` (`20261254000100` at the start of R3), then `scripts/build_database_file.sh` is run. Applied migrations are never edited.
- Every changed screen fits 360 x 780 with no overflow (`app/test/qa_phone_fit_test.dart` or the screen's own test).

---

## Round 6

The owner's requests of 27 Dec 2026 (listen to memorise); the plan is `reviews/round6/plan.md`.

| Id | Title | Priority | Size | Batch | Developer | Status |
|---|---|---|---|---|---|---|
| R6-1 | The lesson and homework as ayah ranges (3:12 to 3:21): migration `20261270001100_lesson_ayah_ranges.sql`, repository fields, the range picker in the Teacher's lesson log and the QC's daily report, demo data, DB check | P1 | M | 1 | A | **done** (Developer A, 2026-12-27) |
| R6-2 | The Memorise player (speed, repeat the range, repeat each ayah, pause), listening on the Quran page (`quran_listen_plan.md`), the Listen tab removed, and the Search screen cut-off fix | P1 | L | 1 | B | **done** (Developer B, 2026-12-27) |
| R6-3 | "▶ Listen and memorise" wherever a lesson or homework range is shown: learner Home, Homework, Progress, the parent's reports and report detail (and the Learner view), the Teacher's Students, the staff report view | P1 | M | 2 | B | **done** (Developer B, 2026-12-27) |
| R6-4 | The alarm can always be stopped (Tap Stop by default, Stop on the notification, over the lock screen), a short adhan with a 2-minute limit, Stop on adhan alerts; prayer times from aladhan.com kept on the phone with the phone's calculation as fallback, any city, Qibla from a chosen city | P1 | L | 1 | C | **done** (Developer C, 2026-12-27) |

### R6-1 The lesson and homework as ayah ranges
- `lesson_logs` gains the lesson range (`surah_from`, `ayah_from`, `surah_to`, `ayah_to`) and the homework range (`hw_…`), all four or none, checked against each surah's ayah count; plain messages for a bad range ("Lesson ayahs: Aal-i-Imraan has 200 ayahs."). An empty From / To becomes "3:12" / "3:21", an empty homework "Ayahs 3:12–3:21".
- `save_lesson_log` and `send_class_report` take the ranges (optional, `p_set_ayahs` to change them); `class_reports`, `student_progress` and `export_my_data` return them. RLS unchanged.
- App: `AyahRange` on `ClassReport` and `StudentProgress` (`lessonRange`, `homeworkRange`); `AyahRangeField` (surah picker with names from the bundled data, from / to ayah, ends in another surah, Clear) in the Teacher's lesson log and the QC's daily report, Quran courses only.
- Proof: `supabase/tests/lesson_ayah_ranges_check.sql` (`LESSON AYAH RANGES CHECK PASSED`), `app/test/ayah_range_test.dart`.
- Status: **done** (Developer A, 2026-12-27).

### R6-2 The Memorise player, listening on the Quran page, the Search fix
- Search cut off: in the Quran space the keyboard was taken off twice (the space's page and the Search tab's page both kept clear of it), so the field was squeezed into a sliver. The space now hands its tabs no keyboard inset; the field stays at the top while the results scroll under it.
- Memorise player (`app/lib/features/reader/memorise_sheet.dart`, `showMemoriseSheet(context, AyahRange)`): reciter, repeat the range 1/3/5/10/until I stop, repeat each ayah 1/2/3/5, speed 0.5×/0.75×/1× (pitch kept), pause between repeats 0/2/5 s, ⏮ ⏯ ⏭ Stop, "Ayah 3:14 · play 2 of 3 · round 1 of 5". Choices remembered; the bar and the notification show the state.
- Quran page: surah card (Listen to the surah / Continue from ayah N, reciter, repeat and sleep, Memorise); grey ▶ on each ayah (that ayah only); ayah menu: Play this ayah, Play from here to the end, Repeat 3/5/10, Memorise from here…; the playing ayah followed and highlighted (text and printed page); ▶ on each surah in the list. Listen tab and Listen tile removed (old links open Read). All hidden when listening is off.
- Proof: `app/test/memorise_test.dart`, `app/test/quran_search_layout_test.dart`.
- Status: **done** (Developer B, 2026-12-27).

### R6-3 Listen and memorise wherever a range is shown
- `LessonRanges(lesson:, homework:)` (in `memorise_sheet.dart`): "Lesson ayahs: Aal-i-Imraan 3:12–3:21" (one line "Lesson and homework ayahs" when both match; names from the bundled surah names) with "▶ Listen and memorise" under each, opening the Memorise player. The text always shows; the button hides when listening is off.
- Where: learner Home (My homework card; the newest lesson in the Last class card), Homework (this week and Earlier), Progress (current lesson), the parent's Reports list and the report detail (also the staff's read-only report view and the parent's Learner view, which use the same screens), the Teacher's Students list and a learner's history.
- Proof: `app/test/memorise_buttons_test.dart` (Yusuf at 360 x 780 and 320 x 640 1.3x, Aisha none, listening off, the parent, the Teacher).
- Status: **done** (Developer B, 2026-12-27).

### R6-4 Stop the alarm; a short adhan; exact prayer times for every city
Owner, 27 Dec, on a real Android phone: "the alarm has no way to stop it", "the adhan in the alarm should not play so long", "Qibla and prayer timings are not fetching; find an API with each city's exact timings".
- Causes found: the Fajr alarm could only be stopped with the wake-up photo, and its notification had no Stop (a swipe brought it back). When the screen did not open over the lock screen (Android 14+ "full-screen notifications" not allowed, or Xiaomi/Oppo/Vivo "Show on lock screen" off), nothing could stop it. Prayer adhan notifications had no Stop either, and the alarm's "Adhan" looped the 86 s full adhan. Prayer times were only worked out on the phone; the city sheet with the keyboard open was taller than the screen (search box cut off); the city list was short; the Qibla said "No compass" before the compass had started.
- Alarm: "To stop the alarm: Tap Stop (default) / Take a wake-up photo". Tap Stop needs no photo; Stop on the ringing screen and on the notification (a swipe stops it too). The photo check keeps its safety code, and without a tested photo the ring screen shows Stop. Stopped from the notification: the ring screen closes and "Stopped from the notification" is recorded. Over the lock screen: the ring intent opens MainActivity, which shows over the lock screen while the alarm's own notification is up; Android 14+ "Allow" for full-screen notifications; help for OEM lock-screen settings.
- Adhan: the alarm plays the short adhan (opening takbir, bundled `adhan_azeez_short.mp3`), then the soft chime after 2 minutes. Prayer alerts keep Full/Short; adhan notifications have Stop (removes the notification, silencing it); the in-app banner's Stop silences the notification too; Android no longer plays the adhan twice with the app open.
- Prayer times: aladhan.com calendar per month (method by country as before, Hanafi/Standard Asr, night rule), only the position rounded to 2 decimals is sent; kept on the phone (this and next month) and used offline; phone calculation as fallback; "From aladhan.com · …" / "Worked out on this phone" under the date; "Use online timings" switch (on) with the privacy line in Prayer time settings. Cities: about 60 more; "Find '…' online" for a town not in the list (only the name is sent). Location: a GPS try after a slow network fix. Qibla: "Starting the compass…" first, "No compass" after 5 s; works from any chosen city.
- Proof: `app/test/alarm_stop_test.dart`, `app/test/prayer_times_api_test.dart` (fake HTTP client, sample JSON in `test/fixtures/aladhan/`); real-phone steps R6.4 in `phone_test_checklist.md`.
- Status: **done** (Developer C, 2026-12-27).

---

## This round (R5)

Updated by the project manager on 2026-12-26. The owner asked: "start the next round with the open checklist items." The inputs are:
- `reviews/round4/checklist_summary.md`: 282 open gaps from the owner's two 1000-item checklists;
- the round 4 reviews;
- `qa_verify_r4.md` and `dev_log.md`.

The plan is in `reviews/round5/plan.md`. There is one prompt per task in `dev_prompts/R5-<n>.md`. Each R5 task bundles backlog items; the tasks and the new items B-400 to B-411 are in "Round 5 items" near the end.

**Rules for every task.**
- Style A: frosted glass, monochrome, black or charcoal text, black pills.
- No yellow, amber, gold or orange.
- Never type or generate religious text. Never change Quran text or the KFGQPC fonts.
- No secrets in files.
- Developers never commit.
- Screens fit 360 x 780 (1.0x) and 320 x 640 (1.3x).

**Batch 0 (QA, beside Batch 1):** R5-0. QA re-verifies:
- B-279 and B-037 (the lead's QA-R4F-02 and -01 fixes);
- B-284 (design #312 and #661, both P0) and B-286;
- the owner's requests of 26 Dec: B-396, B-398, B-399 and B-400 (the adhan inside the app).

The phone-only steps go into `phone_test_checklist.md`.

| Order | Id | Title | Priority | Size | Batch | Developer | Backlog items | Checklist items closed |
|---|---|---|---|---|---|---|---|---|
| 1 | R5-1 | The QC's attendance sheet tells the truth, and saves both marks at once | P1 | M | 1 | A (migration …0500) | B-288, B-378, B-403, B-405 | code #96, #436 (#304 with R5-4) |
| 2 | R5-2 | Dates and times that say which day and whose time | P1 | M | 1 | B | B-289, B-312, B-315, B-317 | design #393, #394, #67 |
| 3 | R5-3 | The Admin is told when payments, pushes or jobs fail | P1 | M | 2 | A (…0600) | B-301 | code #614, #615, #623, #701, #702, #703, #714, #715, #721 |
| 4 | R5-4 | Plain error messages; one style for actions that cannot be undone | P1 | M | 2 | B | B-313, B-311 | design #304, #314, #324, #84; code #38, #155 (#84 with R5-11) |
| 5 | R5-5 | One main action: Admin Payroll and the complaint page | P1 | M | 3 | A (…0700) | B-290 (closes B-167), B-306 | design #101, #253, #261, #384 (#260 with R5-6) |
| 6 | R5-6 | Join class shows the real state, the same on Home and Today | P2 | M | 3 | B | B-302, B-129 (copy) | design #260, #387 |
| 7 | R5-7 | Office accounts sign in with an authenticator code | P1 | M | 4 | A (…0800) | B-299 (part 1) | design #764; code #507 |
| 8 | R5-8 | Reports load in pages, with month headings and a chip per child | P2 | M | 4 | B | B-304, B-149 (chips) | design #201, #212, #213; code #158, #160, #431, #449 (#19 with R5-10) |
| 9 | R5-9 | Deleting a parent account keeps the records the academy must keep | P1 | M | 5 | A (…0900) | B-033 | starts design #782 (B-034 in R6) |
| 10 | R5-10 | Homework: this week first; carried fixes (Pakistan-time test, Teacher Next card, phone-call pause) | P1 | M | 5 | B | B-199, B-406, B-407, B-408 | design #142, #19 |
| 11 | R5-11 | The server checks time zones, minutes taught and text lengths | P1 | M | 6 | A (…1000) | B-404, B-377, B-402 | code #407, #380, #382, #72, #84 |
| 12 | R5-12 | Error handlers, safe sign-out, chat offline | P1 | M | 6 | B | B-327, B-326, B-382 | code #213, #87, #88, #89, #337, #187, #517 |

**Batches.** In each batch the two tasks touch no file in common. Only Developer A edits `supabase/`, `docs/team/db_checks.sh`, `.github/workflows/ci.yml` and `dist/rattil_database.sql`. There is at most one migration per batch: `20261270000500` to `20261270001000`, in batch order.
- Batch 1: R5-1 (A) and R5-2 (B).
- Batch 2: R5-3 (A) and R5-4 (B).
- Batch 3: R5-5 (A) and R5-6 (B).
- Batch 4: R5-7 (A) and R5-8 (B).
- Batch 5: R5-9 (A) and R5-10 (B).
- Batch 6: R5-11 (A) and R5-12 (B).

The files of each batch are listed in `reviews/round5/plan.md`.

**Count.** This round closes **49 checklist gaps** (19 design, 30 code) of the 282 open, 16 of them P1. It starts three more:
- design #782 (with B-034);
- design #765 (B-401);
- code #717 and #718 (waiting for the crash tool, Q5-2).

After R5, 233 gaps are open; 32 of them wait for the owner or the lead.

**Still open P1 checklist gaps, and why.**
- Design #396: B-242, the demo data.
- Design #429 and #841: B-019 needs the email account (Q5-3).
- Design #765: B-401, recovery codes.
- Design #782: B-034, deletion at the end of the paid period.
- Code #674: budget alerts (owner) and B-385.
- Code #717, #718 and #869: the crash tool (Q5-2).
- Code #611, #873, #974 and #994: owner accounts and licences.

**First in line for R6:** see "Stays for R6" in `reviews/round5/plan.md`. It starts with B-034, B-401, B-242, B-041 and B-042 (before 1 Feb 2027, waiting for Q5-1), then the non-checklist P1 product items carried from R4.

---

## Round 4 plan (kept for the record)

Updated by the project manager on 2026-12-25. Inputs: the four round 4 reviews of the learning side (`reviews/round4/ui_ux.md` X-1 to X-14 and G-1 to G-16, `code.md` F-01 to F-43, `tech_stack.md` sections 1 to 8 and A1 to A11, `product.md` PM4-01 to PM4-35), each with its "Checklist audit" against the owner's two 1000-item checklists, plus `qa_verify_r4.md` and `dev_log.md`. The new items are B-274 to B-395 (R4-1 to R4-124; R4-11 and R4-12 are the earlier B-037 and B-028), in "Round 4 items" near the end. The plan is in `reviews/round4/plan.md`; one prompt per item is in `dev_prompts/R4-<n>.md`.

**Deadline: the UK subscription rules start on 1 Jan 2027 (7 days away).** So, before any developer batch:
- **Batch 0 (QA, not a developer item):** QA re-verifies B-009, B-016, B-017, B-018, B-020 and B-021 (fixed after QA verify r3, never re-verified), using `dev_prompts/R4-0-qa-uk-gate.md`. Each is marked verified or reopened with the reason by 29 Dec.
- R4-2 (an unknown time zone breaks `checkout_plan` and the Stripe webhooks for that family) is in Batch 1.
- **No real UK payment** until Batch 0 passes and the owner's Stripe test-mode runs (O8) are done. The live Stripe keys are the gate; no switch is built for it (see Rejected).

**Already done by the lead this round** (not scheduled; listed as done in "Round 4 items"): R4-13 the demo chat crash after an empty thread (`.lastOrNull` in `chat_repository.dart`); R4-14 the iPhone `NSAppleMusicUsageDescription`; R4-15 CI `cancel-in-progress` and the docs-only skip (part of tech A2); R4-16 the small-phone overflows found by `app/test/learning_walk_test.dart`.

**Order and batches.** Two developers work at once: Developer A takes the item that changes the database (or the workflows), Developer B takes the app-only item. In each batch the two items touch different files. Only Developer A edits `docs/team/db_checks.sh`, `.github/workflows/ci.yml` and `dist/rattil_database.sql`, and at most one migration is written per batch. Every developer adds a line to `docs/team/dev_log.md` (append only, at the end).

| Order | Id | Title | Priority | Size | Batch | Developer | Source |
|---|---|---|---|---|---|---|---|
| 1 | R4-1 (B-274) | "Cancel this class" and "Join class" work from the class sheet | P0 | S | 1 | B | code F-01, F-02 (#213, #788, #880) |
| 2 | R4-2 (B-275) | A family's time zone is always one the server knows | P1 | S | 1 | A | code F-07 (#36, #380, #407); product PM4-04 (part) |
| 3 | R4-5 (B-278) | Attendance month rules on the server: no early submit, no marks before class, QC change mid-month | P1 | M | 2 | A | code F-04, F-05, F-06 (#36, #529, #541, #756) |
| 4 | R4-3 (B-276) | No amber: the "needs you" pill and marks turn ink | P1 | S | 2 | B | ui_ux X-1 (design #76, #77, #84); owner rule |
| 5 | R4-9 (B-282) | Release workflow level with CI; DST test step; go-live checklist fixes | P1 | S | 3 | A | tech 7.2, 5.6, 6.1, 6.2, A1 (#623, #867, #960); code F-03 CI step (#793) |
| 6 | R4-4 (B-277) | Timetable weeks move by calendar days across clock changes | P1 | S | 3 | B | code F-03 (#62, #793) |
| 7 | R4-11 (B-037, extended) | A class the academy misses gives a makeup credit and tells the family | P1 | M | 4 | A | product PM4-02 (part), PM4-05; backlog B-037, B-169 (Q-27) |
| 8 | R4-8 (B-281) | QC Today cards: the main button is never cut, and the counts include "Still to do" | P1 | S | 4 | B | ui_ux QC Today (design #66, #205, #206, #341, #371), X-9 (QC part); product PM4-26 (part); B-245 copy |
| 9 | R4-12 (B-028) | Staff vetting checks on record | P1 | M | 5 | A | product PM4-07; backlog B-028 (G9) |
| 10 | R4-7 (B-280) | Bottom bar and staff header fit at large text | P1 | M | 5 | B | ui_ux X-2, X-3, X-4 (part) (design #65, #75, #161, #162, #272, #551, #686) |
| 11 | R4-6 (B-279) | Attendance sheets: one per team for the Admin, no Submit before the month ends, a table that fits | P1 | M | 6 | A | code F-19, F-04 (app part), #342; ui_ux Admin › Attendance sheets, QC › Team (design #10, #134, #367) |
| 12 | R4-10 (B-283) | Teacher Today: one main action per card | P1 | S | 6 | B | ui_ux Teacher › Today (design #253, #254, #255), X-9 (Teacher part); code #214 |

In Batch 6 neither item changes the database; R4-6 is called Developer A only so the two lanes stay the same.

About 9 developer-days. If time runs short, R4-10 moves to R5 first, then R4-7.

**Checklist P1 gaps covered this round:** design #76/#77/#84 (R4-3), #65/#75/#551/#686 and #162/#272 (R4-7), #66/#371 and #205/#341 (R4-8), #253 (R4-10), #134/#367 (R4-6); code #213 (R4-1), #36/#380/#407 (R4-2, R4-5), #793 (R4-4, R4-9), tech #623 and #867 (R4-9). The remaining checklist P1 gaps are first in line for R5 (below) or need the owner (#611, #873, #974, #994, #429/#841, #717/#718/#869: see "For the owner" in `plan.md`).

**First in line for R5** (in this order): R4-17 QC attendance hints (P1), R4-18 Coordinator QC detail dates (P1), R4-19 Admin Payroll actions (P1, with B-167), B-199 learner homework this week first (raised to P1), B-023 then B-024 add a learner (PM4-01), B-029 placement gate (after R4-12), B-027 safeguarding case handling (PM4-13), R4-25 parent "Report a concern" in Account (PM4-08), R4-26 one-adult flag (PM4-10), R4-24 the team is told when classes pause or stop (PM4-06), R4-28 office MFA (#764, #765, F-37), R4-29 Play alarm permission (tech 7.1), R4-30 failure alerts (tech 8.2), B-035 and B-036 leave and cover (PM4-02, PM4-11). B-041 and B-042 (holidays, Ramadan) must land before 1 Feb 2027 and wait only for the owner's answer to Q4-2.

---

## Owner decisions (2026-12-23)

The owner approved every open question and asked us to apply our recommendations. All of O1 to O11 below, and Q-01 to Q-42 in `docs/team/reviews/owner_questions.md`, are **DECIDED (2026-12-23)**: the recommended default, or the owner's newer instruction of the same day where there is one. Things only a third party can give (licences, a lawyer, accounts) are listed there under "Still needed from outside" and in the owner's checklist `docs/team/go_live_checklist.md`. No licence is marked as granted.

What changed in this file: B-076 and B-094 are unblocked; B-019 is reopened (built with a test key, live once the email account exists); B-066 is closed for launch (stay on Meet); B-083 is the base of the adhan work; D3 (Late after 10 minutes) is confirmed. The UX items, the Batch 4 plan and the new owner features are in `docs/team/reviews/backlog_ux.md`:

| Id | Title | Priority | Size | Status |
|---|---|---|---|---|
| B-246 | Translations in English, Urdu and Hindi, chosen by location | P1 | M | in progress (Quran developer) |
| B-247 | Surah \| Page reading mode | P1 | M | in progress (Quran developer) |
| B-248 | Mushaf pages downloaded once: IndoPak 16-line default, Madani 15-line option | P1 | M | in progress (Quran developer) |
| B-249 | More reciters from everyayah.com | P2 | S | in progress (Quran developer) |
| B-198 | Welcome screen in the owner's order (existing item, criteria changed) | P2 | S | in progress (Families/Welcome developer) |
| B-250 | Enrol: "Who is learning? My child / Myself / Both" | P1 | M | in progress (Families/Welcome developer) |
| B-251 | Sign-in only where it is needed | P1 | M | in progress (Families/Welcome developer) |
| B-252 | Home tiles; Prayer and Dhikr as separate spaces | P1 | M | in progress (Families/Welcome developer) |
| B-253 | Adhan at prayer times, a mode per prayer | P1 | M | done (Prayer/Adhan/Qibla developer) |
| B-254 | Muezzin choice, pre-alert and the Fajr adhan | P2 | S | done, waiting for licensed recordings (Prayer/Adhan/Qibla developer) |
| B-255 | Fajr alarm that rings until stopped | P2 | M | in progress (Fajr alarm developer) |
| B-256 | Stop the alarm by matching a saved photo | P2 | M | in progress (Fajr alarm developer) |
| B-257 | Typed-code safety exit | P2 | S | in progress (Fajr alarm developer) |
| B-258 | Tasbeeh phrase picker and Tasbeeh Fatimah | P2 | S | in progress (Dhikr/Tasbeeh/Adhkar/99 Names developer) |
| B-259 | Tasbeeh voice counting | P2 | M | in progress (Dhikr/Tasbeeh/Adhkar/99 Names developer) |
| B-260 | Full Hisn al-Muslim with references and categories | P1 | M | in progress (Dhikr/Tasbeeh/Adhkar/99 Names developer) |
| B-261 | Random dhikr card and "by hadith book" view | P2 | S | in progress (Dhikr/Tasbeeh/Adhkar/99 Names developer) |
| B-262 | 99 Names with meanings | P2 | S | in progress (Dhikr/Tasbeeh/Adhkar/99 Names developer) |
| B-263 | Hadith data for nine books, downloaded once per book | P1 | M | doing: eight of nine done (Riyad as-Salihin has no licensed source; download resume left) |
| B-264 | Hadith browser | P1 | M | done |
| B-265 | Hadith search and bookmarks | P2 | S | doing: search in a book and bookmarks on the phone done; search across books and bookmark sync left |
| B-266 | Zakat calculator: silver nisab by default, gold option | P1 | M | done |
| B-267 | Donation funds | P1 | S | done (Donations developer) |
| B-268 | Guest donations with Supabase anonymous sign-in | P1 | M | partly done (identity link left) |
| B-269 | PKR gifts: payment-gateway choice and a demo gateway | P1 | M | done (Donations developer) |
| B-270 | Pakistani gateway checkout and signed webhook | P1 | M | done; sandbox run left to the owner |
| B-271 | Admin sees gifts by gateway and currency | P2 | S | done (Donations developer) |
| B-272 | Classes not accepted 30 minutes before start alert the Coordinator (Q-24) | P2 | S | todo (Batch 4) |
| B-273 | iPhones open rattil:// links (reset email, Stripe return) | P1 | S | todo (Batch 4) |

---

## Round 3 plan (kept for the record)

Updated by the project manager on 2026-12-22, at HEAD 04da5d4. Inputs: `business_review.md` (G1 to G22, R1 to R8), `qa_verify_r1.md`, `qa_verify_r2.md`, `qa_verify_r3.md` and `dev_log.md` (up to "QA verify round 3 fixes").

**Before the developer starts, QA re-verifies** the items fixed after its last pass: B-009, B-016, B-017, B-018, B-020, B-021 (QA-R3 fixes), B-068 and B-078 (QA-R2 fixes), and B-079 to B-082. These are not developer work, so they are not counted below. **The app must not take UK payments until B-016, B-017 and B-021 are verified** and the owner has done the Stripe test-mode runs listed under "Needs the owner".

The developer builds these in this order. There are no open P0 items. The list puts safeguarding first (children are taught by staff with no vetting gate and no way to report a concern), then revenue (a paying family cannot add a child), then law and money. Each item is one sitting (S is half a day, M is about a day). If an item turns out bigger, stop, log it in `dev_log.md` and go on to the next one.

| Order | Id | Title | Priority | Size | Source |
|---|---|---|---|---|---|
| 1 | B-026 (R1-26) | Report a safeguarding concern, to a named lead | P1 | M | Consultant G8 |
| 2 | B-028 (R1-28) | Staff vetting checks on record | P1 | M | Consultant G9 |
| 3 | B-029 (R1-29) | No team placement without completed checks | P1 | S | Consultant G9 |
| 4 | B-030 (R1-30) | Deactivate a staff member: sign-in and data access stop | P1 | M | Consultant G20 |
| 5 | B-023 (R1-23) | Add a learner after sign-up | P1 | M | Consultant G7 |
| 6 | B-024 (R1-24) | A new learner of a paying family joins the Stripe subscription | P1 | M | Consultant G7, R5 |
| 7 | B-033 (R1-33) | Account deletion keeps invoices and records the academy must keep | P1 | M | Consultant G12 |
| 8 | B-037 (R1-37) | Academy-side cancellation gives a makeup credit | P1 | S | Consultant G10 |
| 9 | B-031 (R1-31) | A reason is required when attendance differs from the join record | P2 | S | Consultant R1 |
| 10 | B-083 (R3-1) | Prayer-time notifications | P2 | M | Owner request (B-078) |

That is about 8.5 days of work. If time runs short, B-083 moves to R4 first, then B-031.

**First in line for R4** (in this order): B-027 safeguarding case handling, B-098 deactivation hands teams to a replacement, B-035 and B-036 staff leave and cover, B-084 next bill from Stripe, B-085 price change reaches Stripe on its date, B-039 makeup credits, B-041 holidays (needed before Ramadan, about 8 February 2027), B-034 deletion at period end, B-044 pause for travel, B-040 VAT.

Why some candidates are not in R3:
- **G10 leave and cover (B-035, B-036)** are two M items that depend on each other. B-037 (academy cancellation credit) is in R3, so a family that loses a class to staff absence is made whole now; cover comes next round.
- **G11 makeup booking (B-039)** is P2 and M. B-037 gives the credit; parents booking it themselves can wait a round.
- **G13 VAT (B-040)** is not needed until UK turnover nears £90k.
- **G17 pause for travel (B-044)** changes the Stripe subscription, so it waits for B-024's sync function.
- **G20 replacement step (B-098)** is split out of B-030. Until it lands, the Admin moves a leaver off their teams with the existing team edit, then deactivates.

---

## Needs the owner (all decided 2026-12-23)

These are decisions or accounts only the owner can give. Each blocks the item named. The lead should raise them all at once.

| # | Decision | Blocks | What we need | Decided (2026-12-23) |
|---|---|---|---|---|
| O1 | **Pickthall English translation: yes or no.** Pickthall (1930) is public domain in the UK, IE, US and CA. Tanzil's translations are non-commercial only. | B-078 (translations panel) | Yes or no. If yes, the source file to use (not from Tanzil) is recorded in `app/assets/companion/SOURCE.md`. | Q-01, replaced by the owner's newer instruction: English (Pickthall), Urdu and Hindi, default by location (PK Urdu, IN Hindi, else English), changeable (B-246). Outside: licensed Urdu and Hindi files. |
| O2 | **Reviewer's name shown publicly: yes or no.** `companion_settings()` gives signed-out guests the name in `content_reviewed_by` (QA-R2-11). | B-094 | Yes (keep), or no (show "Reviewed by a qualified teacher" and the date only). | Q-02: no name; "Reviewed by a qualified teacher" and the date (B-094). |
| O3 | **everyayah.com terms.** Listening streams recitations from everyayah.com. Its terms could not be checked from here. | B-069 listening (keep it off in production until confirmed) | Confirmation that streaming in a paid academy's app is allowed, or another source. | Q-03: use everyayah.com with more reciters (B-249); on in a live build once its written OK is on file; no offline saving yet. Outside: everyayah.com's OK. |
| O4 | **Adhkar English source.** Only morning and evening adhkar ship (MIT dataset). After prayer, before sleep, waking, home and travel show "Content pending review". | B-069 Adhkar | A licensed dataset (Arabic, transliteration, English, hadith source) the owner approves. | Q-04, owner's instruction: the full Hisn al-Muslim with references (B-260, B-261). Outside: the English text licence. |
| O5 | **Content reviewer sign-off.** A qualified Teacher must set `content_reviewed_by` before the Read side is on in production, and decide how the Basmala shows on ayah 1 (QV-03). | B-076, Read side in production | The reviewer's name, and the Basmala decision. | Q-05: the senior Teacher reviews; Basmala header yes; 33/33/34; Read switches locked until a real review (B-076, B-183). Outside: the review itself (academy). |
| O6 | **Email provider and sending domain.** In-app notices alone may not count as a durable medium in the UK (D5). | B-019 | An email provider account and a verified sending domain. | Q-06: Resend, EU region, a `mail.` subdomain with SPF, DKIM, DMARC; also Supabase Auth SMTP. B-019 reopened. Outside: the account and DNS. |
| O7 | **Stripe dashboard webhook events.** The endpoint must also send `customer.subscription.updated`, `refund.created`, `refund.updated` and `checkout.session.expired` (and the donation events listed in the README). | B-016, B-018, B-021, B-070, QA-R3-04 fix | Tick them on the webhook endpoint, test mode first. | Q-07: yes, test mode now, live at launch. Outside: the owner ticks them. |
| O8 | **Stripe test-mode runs** (from `dev_log.md`), before any real payment: (a) one checkout, to confirm the one-off first-period line with `billing_cycle_anchor` / `trial_end`; (b) the duplicate flow end to end: two Checkout pages paid, the second subscription cancelled and refunded; (c) a multi-part refund (the first payment plus the renewal on the 1st); (d) `refunds.list` by `payment_intent` returns the earlier attempt's metadata; (e) when B-024 lands, adding a learner to a live test subscription. | B-013, B-016, B-021, B-024, UK launch | The runs done, and the results sent to the lead. Also: do not upgrade the `stripe` package past 17.7.0 before B-095 (newer API versions remove `invoice.payment_intent` and `invoice.charge`). | Q-08: yes, before any real payment; stay on stripe 17.7.0. Outside: the owner runs them. |
| O9 | **Lawyer review of the legal wording**: the pre-contract summary, the cancel and refund screens, the notices, the express-start choice. | UK launch (B-016 to B-021) | A lawyer's (or the owner's) sign-off, or changed wording. | Q-09: lawyer review before the UK launch; today's wording until then. Outside: the lawyer. |
| O10 | **Gift Aid.** Gift Aid shows only with a registered charity number, and no HMRC claim is built. | B-070 Gift Aid | Is the academy (or a linked charity) registered? If yes, the number; Gift Aid claims would then be a new item. | Q-10: Gift Aid off, "not tax deductible", until a charity number is given. Outside: the number, if registered. |
| O11 | Also still open: the privacy notice, retention policy and DPIA text (B-059); licensed Hadith and 99 Names sources (B-078); whether to rent a server for in-app video (B-066). | B-059, B-078, B-066 | The texts, the sources, a yes or no. | Q-11: we link the texts the owner supplies (outside: lawyer or adviser). Q-12: nine Hadith books from sunnah.com first (B-263 to B-265; outside: permission); 99 Names meanings by our Teacher (B-262). Q-13: stay on Meet; B-066 closed for launch. |

---

## Status at the start of R3

| Status | Items |
|---|---|
| verified | B-001 to B-008, B-010 to B-015 (QA verify r1 and r3); B-067, B-070, B-071, B-072, B-073 (QA verify r1 and r2) |
| done, waiting for QA re-verify | B-009, B-016, B-017, B-018, B-020, B-021 (after QA verify r3); B-068, B-078 (after QA verify r2); B-074 (wired into `db_checks.sh` and CI); B-079, B-080, B-081, B-082 |
| done, partly | B-069 (QA r1 partial: translation, other Adhkar and listening wait on O1, O3, O4); B-078 (translations, Names and Hadith wait on O1 and O11; prayer notifications are B-083) |
| rejected | B-019 (O6), B-092 (see the Rejected table) |
| todo | everything else |

Round 1 built B-001 to B-007 and the owner requests B-067 to B-073. Round 2 built B-008 to B-021 and B-078 to B-082. The round-1 plan table is kept in git history.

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
- Source: R1-QA-01, R1-QA-15 (the "today in UTC" part). Priority P0. Size S. Status: **verified** (QA verify r1). Round: R1.
- Files: `app/lib/data/sample_data.dart`, `app/lib/data/classes_repository.dart`, `test/learner_flow_test.dart`, `test/learner_app_test.dart`, `test/demo_accounts_test.dart`, `test/class_room_test.dart`, possibly a small clock provider in `app/lib/core/`.
- Acceptance:
  - [x] Demo "today" classes are built relative to now (or an injected clock): at any moment, Aisha has one class that can be joined (started or starting within 10 minutes) and one later today.
  - [x] Demo "today" is the phone's local day, not the UTC day.
  - [x] The 4 failing tests pass with the clock set to 08:00, 16:45, 20:00 and 23:50 UTC. A new test runs the Learner Home "Join class" check at those 4 clock values.
  - [x] Demo mode, signed in as Aisha after 20:00 UTC: Learner Home shows **Join class**.
  - [x] `flutter test` is fully green when run in the evening UTC (QA reruns it after 16:30 UTC).

## P1: business-critical

### B-002 (R1-2) Staff and parents can't change who a learner is or which family they belong to
- Source: R1-QA-02 (probe HOLE 1). Priority P1. Size S. Status: **verified** (QA verify r1). Round: R1.
- Files: new migration (policy on `students` plus a column guard trigger or column grants), `supabase/tests/qa_round1_probe.sql`, `docs/team/db_checks.sh`.
- Acceptance:
  - [x] As a Teacher or QC, updating `family_id`, `full_name`, `birth_year`/date of birth, `gender`, `status` or `category` on a learner is refused. Updating `level` and `course` still works.
  - [x] As a parent, updating `family_id`, `gender`, `category` or `status` is refused. The parent can still edit the fields the Account screen edits (name, date of birth), and that screen still works in demo mode and against the database.
  - [x] The office (Coordinator, Admin) can still edit all fields.
  - [x] Probe HOLE 1 now raises an exception. `qa_round1_probe.sql` is added to `db_checks.sh`. Probes for holes not fixed yet stay as notices until their item lands.
  - [x] `db_checks.sh` ends with `DB CHECKS OK`.

### B-003 (R1-3) Only the class's QC or the office writes attendance
- Source: R1-QA-03 (HOLE 2). Priority P1. Size S. Status: **verified** (QA verify r1). Round: R1.
- Files: new migration (drop "team marks attendance" / "team edits attendance" policies on `attendance`, keep writes through `record_attendance` / `mark_attendance`), probe file.
- Acceptance:
  - [x] As the Teacher, a direct insert or update on `attendance` (own mark or the learner's) is refused.
  - [x] As the QC, a direct insert or update is refused. Marking through `record_attendance` and `mark_attendance` still works (the QC attendance sheet still saves in demo and against the database).
  - [x] Probe HOLE 2 raises an exception. `rls_check.sql` still passes.
  - [x] Existing Flutter tests for the QC attendance sheet still pass.

### B-004 (R1-4) No direct writes to classes and daily reports
- Source: R1-QA-04 (HOLES 3 and 4). Priority P1. Size S. Status: **verified** (QA verify r1). Round: R1.
- Files: new migration (replace "team or office updates session", "team writes report", "team edits report" so the team has no direct write; office keeps it), probe file. Check that the Teacher's lesson log and `accept_class` / `check_in` RPCs still work.
- Acceptance:
  - [x] As the Teacher or the QC, a direct update of `class_sessions` (`status`, `starts_at`, `ends_at`, `meet_url`) is refused.
  - [x] As the Teacher, a direct insert or update of `daily_reports` is refused. As the QC, a direct write is refused, and `send_daily_report` still works (and still requires attendance first).
  - [x] `set_class_link`, `clear_class_link`, `check_in` and the Teacher lesson log still work (their existing tests pass).
  - [x] Probes HOLE 3 and HOLE 4 raise exceptions.

### B-005 (R1-5) Female Teacher and QC choices are protected on every team change
- Source: R1-QA-07 (HOLES 10 and 11), README rule. Priority P1. Size S. Status: **verified** (QA verify r1). Round: R1.
- Files: new migration (`admin_update_team` checks `qc_gender` too; a trigger on `teams` checks every active or awaiting enrollment's `teacher_gender` and `qc_gender` against the new people, so direct updates are covered), `app/lib/features/admin/admin_screens.dart` (show the error in plain English).
- Acceptance:
  - [x] `admin_update_team` putting a male QC on a team where any learner asked for a female QC is refused with "A learner on this team asked for a female QC."
  - [x] Same for the Teacher.
  - [x] As a Coordinator, `update teams set teacher_id = <male>, qc_id = <male>` on Team Amina is refused.
  - [x] Swapping in a person of the right gender still works.
  - [x] Probes HOLE 10 and HOLE 11 raise exceptions.
  - [x] Demo mode: Admin changing Team Amina's QC to Usman shows the error message and keeps the old QC.

### B-006 (R1-6) Complaints go only through the RPCs; a QC can't see or close complaints about herself
- Source: R1-QA-05 (HOLES 5 and 6), R1-QA-10 (HOLE 9). Priority P1. Size M. Status: **verified** (QA verify r1). Round: R1.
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
- Source: R1-QA-08 (HOLE 12), R1-QA-09 (HOLE 7), R1-QA-11 (HOLE 8). Priority P1 (QA-09 and QA-11 were P2; bundled because they are the same kind of read leak and the same migration). Size M. Status: **verified** (QA verify r1). Round: R1.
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
- Source: G3, R2 (checklist part). Priority P1 (safeguarding). Size S. Status: **verified** (QA verify r4 UK gate). Round: R1.
- QA verify r4 UK gate: verified; QA-R3-01 repro passes. P3 QA-R4-UK-03 (an INSERT with another family's room is not checked) and QA-R4-UK-04 (Meet codes without dashes, check on a phone) for the PM. See docs/team/qa_verify_r4.md.
- Dev follow-up QA-R4-UK-03: **verified** (QA verify r4, final; was done 2026-12-26 with the B-016 rework): the room rule also runs after insert of a class with a room. QA-R4-UK-04 is not done (needs a phone check first).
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
  - Not in this item (moved, not a failure): adding a learner to an already-paying family's Stripe subscription on confirmation is B-023 and B-024 (G7), both in R3. Until then a paying family's new learner starts at once and Stripe is not changed.

### B-015 (R1-15) Payroll and history follow who actually taught the class
- Source: R1-QA-06. Priority P1. Size M. Status: **verified** (QA verify r3). Round: R2 candidate.
- Files: new migration (`class_sessions.teacher_id` and `qc_id` filled when sessions are created and kept for past classes; `admin_update_team` changes only future classes; `staff_month_activity` and `private.my_team_ids()` (for history) use the per-class people), payroll and history repositories.
- Acceptance:
  - [x] SQL test: mid-month, replace Amina with another Teacher; payroll for that month credits Amina with the classes before the change and the new Teacher with those after.
  - [x] Amina still sees her past classes and reports for the month; she does not see future classes.
  - [x] Existing payroll tests pass.

### B-016 (R1-16) Cancel subscription at the end of the paid month
- Source: G5 (part 1). Priority P1 (law, UK from 1 Jan 2027). Size M. Status: **verified** (QA verify r4, final: QA-R4-UK-01 fixed). Round: R2 candidate.
- QA verify r4 (final): verified. Lost cancel, lost Keep then renewal (classes made again, "Subscription kept" notice), an older subscription event still stale, an older invoice event still ignored, an old end always applied: all pass (`uk_billing_r4_check.sql` and my own repro in the realistic order). My old probe's Keep case stored the cancel with a later time than the Keep, so `stale` is right there; see qa_verify_r4.md.
- Dev (B-016 rework, 2026-12-26): QA-R4-UK-01 fixed in `20261270000150_uk_billing_gate_r4.sql`: subscription events keep their own time (`subscriptions.stripe_subscription_event_at`) and are compared only with each other; invoice events still compare with `stripe_event_at`; an end (canceled) is always applied. Lost cancel and lost Keep repros pass in `supabase/tests/uk_billing_r4_check.sql` (replaces the probe). See dev_log.
- QA verify r4 UK gate: reopened (todo). QA-R4-UK-01 (P1): a cancellation or Keep re-read from Stripe is answered `stale` when an invoice event with a later time was stored first, so cancel_at is lost or never cleared (probe HOLE 1, supabase/tests/qa_verify_r4_uk_probe.sql). QA-R3-07 is fixed. See docs/team/qa_verify_r4.md.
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
- Source: G5 (part 4). Priority P1 (law). Size S. Status: **verified** (QA verify r4 UK gate; QA-R3-14, P3, is now B-087). Round: R2 candidate.
- QA verify r4 UK gate: verified; QA-R3-08 repro passes.
- QA verify r3: reopened (todo). agree_to_pay after payment overwrites the stored agreement (given_at, policy_version) (QA-R3-08, HOLE 3); the charged first payment can differ from the summary agreed just before midnight (QA-R3-14). See docs/team/qa_verify_r3.md.
- Dev (QA-R3 fixes): QA-R3-08 fixed (under contract the stored agreement is never changed; before a new contract a used agreement is kept, marked replaced, and a new row added). QA-R3-14 (P3) is not done.
- Files: `onboarding_screen.dart` (summary step before checkout), `test/onboarding_flow_test.dart`.
- Acceptance:
  - [x] Before checkout, a screen shows the monthly price per learner and total, the renewal date, "Cancel any time in the app; classes run to the end of the paid month", and the 14-day cooling-off terms (GB and IE).
  - [x] The parent must tap **Agree and pay** to go on; the time is stored with the consents (B-010).
  - [x] Fits 360 x 780.

### B-018 (R1-18) In-app notices for renewal, price change, cancellation and failed payment
- Source: G5 (part 3), Decision D5. Priority P1. Size M. Status: **verified** (QA verify r4 UK gate). Round: R2 or R3.
- QA verify r4 UK gate: verified; QA-R3-10 and QA-R3-11 repros pass.
- QA verify r3: reopened (todo). A price that comes back (80→85→80→85) gives no notice the second time: dedupe key is md5 of the prices (QA-R3-10, HOLE 13); only the 5 newest notices can be opened (QA-R3-11). See docs/team/qa_verify_r3.md.
- Dev (QA-R3 fixes): a new notice key for every price change; Account → Notices → See all notices (pages of 20, Show older notices); Copy my data includes notices and refunds.
- Files: new migration (a `notices` record per family, kept, readable by the family), a daily job (renewal in 7 days), `stripe-webhook` (payment failed, cancellation confirmed), Admin price change (30 days' notice; new price applies only from the first renewal 30+ days later), `account_screen.dart` (Notices list with download as PDF).
- Acceptance:
  - [x] SQL: a family whose renewal is in 7 days gets one "Renewal on {date}: {amount}" notice (no duplicates on rerun).
  - [x] SQL: an Admin price change creates a notice for every affected family and stores the date it applies from, at least 30 days later.
  - [x] Cancellation confirmed and payment failed each create a notice.
  - [x] Parent Account shows the notices and can save each as a PDF (demo and database).

### B-019 (R1-19) Send the legal notices by email
- Source: G5 (part 3). Priority P1. Size M. Status: **todo (reopened 2026-12-23: Q-06 decided: Resend, EU region, `mail.` subdomain)**. Batch 4. Build and test against the provider's API with a test key; live sending waits on the account and DNS (go-live checklist). Until then B-018 stores the notices. Was rejected for want of a provider (Decision D5).

### B-020 (R1-20) Cooling-off: express start choice for GB and IE
- Source: G6 (part 1). Priority P1 (law, money). Size S. Depends on B-010. Status: **verified** (QA verify r4 UK gate). Round: R2 candidate.
- QA verify r4 UK gate: verified; QA-R3-12 and QA-R3-13 repros pass; US/CA hiding now tested (app/test/qa_verify_r4_uk_test.dart).
- QA verify r3: reopened (todo). The express_start record can be withdrawn after classes ran (QA-R3-12, HOLE 2); the parent can change families.country, which decides the cooling-off right (QA-R3-13, HOLE 4). See docs/team/qa_verify_r3.md.
- Dev (QA-R3 fixes): express start cannot be withdrawn while the family is under contract or once classes ran under it (the app shows no Withdraw for it); a parent cannot change the country once billing started, the office can (audited).
- Files: `onboarding_screen.dart`, `submit_onboarding` (stores `express_start` consent), test.
- Acceptance:
  - [x] For GB and IE families, onboarding has a required choice: "Start classes now (I understand I pay for classes taken if I cancel within 14 days)" or "Start after 14 days".
  - [x] SQL: the choice is stored as a `consents` row of kind `express_start` (or its absence for "after 14 days"); with "after 14 days", the first class date is at least 14 days after payment.
  - [x] Families in US and CA do not see the choice.

### B-021 (R1-21) Cooling-off refund amount and Admin Refunds screen
- Source: G6 (part 2), G18 (refunds in payments). Priority P1. Size M. Depends on B-020. Status: **verified** (QA verify r4 UK gate).
- QA verify r4 UK gate: verified; QA-R3-02, -03, -05, -17 repros pass. New P2 for the PM, QA-R4-UK-02: a refund asked in time that Stripe fails cannot be asked again after day 14 (probe HOLE 2). See docs/team/qa_verify_r4.md.
- Dev follow-up QA-R4-UK-02: **verified** (QA verify r4, final; was done 2026-12-26 with the B-016 rework). A refund asked in the 14 days whose Stripe refund failed can be asked again after day 14, for the amount fixed at the first request (classes not counted again, also inside the 14 days); a first ask after day 14 is still refused. The app shows "Your refund could not be paid" for it. The related P3 (one part succeeded, another failed: stays pending, Try again refused) is NOT done.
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
- Source: G7 (part 1). Priority P1 (revenue). Size M. Status: **todo**. Round: R3 (5).
- Files: `router.dart`, Account **Add a learner** reusing `learner_form_screen.dart`, a new `add_learner` RPC (new migration), demo account repository. Module `parent_add_learner` already exists in the B-068 catalogue.
- Acceptance:
  - [ ] Account → **Add a learner** opens the learner form with the onboarding rules: learner gender required, the D1 team choice for girls 10+ and women, data-processing consent required, and for GB and IE families the express-start choice for this learner (B-020).
  - [ ] SQL: `add_learner` creates the student, an `awaiting_team` enrollment and the consents rows. It refuses a sixth learner, a caller who is not the family's parent, a missing consent, and (42501) a parent with `parent_add_learner` off.
  - [ ] The new learner is in the Coordinator allotment queue (demo and database).
  - [ ] The Billing card shows the new learner as "Starts when a team is confirmed, not charged yet" with £0 (B-014 rule).
  - [ ] SQL: for a family that has not paid yet, the learner follows the normal team-first-then-pay flow (B-013).
  - [ ] SQL: for a family already paying, confirming the new learner's team holds the seat and generates **no** classes; B-024 starts them. (Today such a learner starts at once and is never charged; this item must close that.)
  - [ ] With `parent_add_learner` off, the button is not shown. The form fits 360 x 780.

### B-024 (R1-24) A new learner of a paying family joins the Stripe subscription
- Source: G7 (part 2), R5. Priority P1 (revenue). Size M. Depends on B-023 and B-013. Status: **todo**. Round: R3 (6).
- Split in R3: this item adds a held learner to a paying family's subscription. "Next bill" on the Billing card is now B-084, and price changes reaching Stripe are B-085. Stopping one learner stays B-025.
- Files: new migration (`subscription_changes` outbox: family, enrollment, kind, amount, status, Stripe ids; service role writes only), new edge function `sync-subscription` (Stripe subscription item with `proration_behavior: always_invoice`, `billing_cycle_anchor` unchanged, `idempotencyKey: sub-change-<id>`), `stripe-webhook` (proration invoice paid or failed), `confirm_allotment`, Billing card text, demo fake Stripe.
- Acceptance:
  - [ ] SQL: confirming a team for a learner of an active family writes one pending `subscription_changes` row with that learner's monthly line from `quote_family`, keeps the seat held, and generates no classes.
  - [ ] SQL: a parent, Teacher, QC or Coordinator cannot read another family's rows or write any row directly.
  - [ ] Deno test with a mocked Stripe: a pending change adds one subscription item with pro-rating; running it twice makes one item (idempotency key); a Stripe error leaves the row pending with the error stored.
  - [ ] SQL: when the proration invoice is paid (webhook function called with a sample event), the learner's classes are generated from the next free day; when it fails, the hold is released as today and the parent gets a notice.
  - [ ] Subscriptions still renew on the 1st: met by B-013's checkout anchor (QA verify r3 pro-rata table) and not changed by this item.
  - [ ] Demo: as a paying demo parent, add a learner (B-023); as the Coordinator, confirm a team; the parent sees "Added to your plan: £X now for the rest of this month, then £Y a month" and the learner's classes appear.
  - [ ] The Stripe test-mode run is O8 (e) under "Needs the owner".

### B-025 (R1-25) Stop classes for one learner at month end
- Source: G7 (part 3). Priority P2. Size S. Depends on B-024. Status: **todo**.
- Acceptance:
  - [ ] Account → learner → **Stop classes for this learner** sets the enrollment to end at the end of the paid month; no classes are generated after it; B-024 removes the item from the next invoice.

### B-026 (R1-26) Report a safeguarding concern, to a named lead
- Source: G8 (part 1), R3 (alerts part). Priority P1 (safeguarding). Size M. Status: **done**. Round: R3 (1).
- Files: new migration (`safeguarding_concerns` table, `report_concern` RPC, `app_settings` keys for the DSL and deputy; RLS: only the DSL and deputy read; no direct writes; no cascade delete from families or students; the existing `scholar_call_concerns` rows copied in and the scholar call's Report a concern switched to `report_concern`), Admin Settings (name the DSL and deputy), buttons on QC Today, the Teacher class card, the chat menu, the learner app ("Tell someone you trust") and the scholar call screen. The `safeguarding` module stays locked (B-068).
- Acceptance:
  - [x] SQL: a QC, Teacher, Coordinator, scholar, parent, learner and reader can each call `report_concern` (learner optional, what was seen, when). The row stores the reporter and the time.
  - [x] SQL: only the named DSL and deputy can read concerns. The family, the team, other staff (the Admin too, unless named) and the reporter after sending get 0 rows. Direct insert, update and delete are refused for every signed-in role.
  - [x] SQL: deleting the family or the learner does not delete the concern; the concern keeps the learner's name as written at the time.
  - [x] SQL: with no DSL named, the concern is still stored and every Admin is told "A concern was reported. Name a safeguarding lead in Settings." The Admin dashboard shows "Name a safeguarding lead" until one is set.
  - [x] The DSL and deputy get a notification at once. Its text names no learner ("New safeguarding concern"), because it shows on a lock screen.
  - [x] Demo: every listed button opens the form; after sending, the reporter sees "Sent to the safeguarding lead" and cannot open it again; signed in as the demo DSL (the demo Admin is named DSL in demo data), the concern is listed. Old scholar call concerns are in the same list, and the old Admin list of scholar concerns is gone.
  - [x] The form fits 360 x 780.

### B-027 (R1-27) Safeguarding case handling for the DSL
- Source: G8 (part 2). Priority P1. Size M. Depends on B-026. Status: **todo**.
- Acceptance:
  - [ ] Statuses new, in review, referred, closed, each change logged with who and when; log rows can't be edited or deleted (SQL check).
  - [ ] A concern not opened within 24 hours sends an alert to the DSL and deputy (job, SQL check).
  - [ ] The DSL screen lists concerns by status (demo and database).

### B-028 (R1-28) Staff vetting checks on record
- Source: G9 (part 1). Priority P1 (safeguarding). Size M. Status: **done (R4-12)**. Round: R3 (2), not built; **built in R4 as R4-12** (Batch 5; see "Round 4 items").
- Files: new migration (`staff_checks`: ID seen, reference 1, reference 2, teaching test, police certificate issue date and expiry, safeguarding training date and expiry, each with who recorded it and when; probation end = start + 3 months; the old `staff_profiles.vetting_checked_at` and `vetting_notes` moved in, so there is one place), `admin_save_staff_checks` RPC, Admin → Staff → person → **Checks**, `demo_people.sql`, demo people.
- Acceptance:
  - [x] Admin can record each check and sees the probation end date (demo and database).
  - [x] SQL: only the Admin writes, through the RPC. Direct writes are refused for everyone; a Coordinator, Teacher or QC calling the RPC is refused. A staff member reads only their own checks; the Coordinator reads all (needed for B-029 messages); parents, learners and readers read none.
  - [x] Demo and `demo_people.sql`: every demo Teacher and QC has complete checks except one demo Teacher with no safeguarding training, chosen so the demo teams keep working. `demo_people_check.sql` passes.
  - [x] The Checks screen fits 360 x 780.

### B-029 (R1-29) No team placement without completed checks
- Source: G9 (part 2). Priority P1. Size S. Depends on B-028. Status: **todo**. Round: R3 (3).
- Acceptance:
  - [ ] SQL: `admin_update_team`, new team creation and `confirm_allotment` refuse a Teacher or QC with a missing or expired check, with a message that names the person and the check ("Ustadh X has not finished safeguarding training").
  - [ ] SQL: a team whose person's check expires later keeps running (classes are not cancelled); the check applies to placements only.
  - [ ] Admin dashboard lists "Checks expiring within 30 days" and "Expired checks" (demo and database).
  - [ ] Demo: Admin putting the untrained demo Teacher on a team shows the message and keeps the old Teacher.
  - [ ] Note for B-036: cover assignment must use the same check.

### B-030 (R1-30) Deactivate a staff member: sign-in and data access stop
- Source: G20 (part 1). Priority P1 (former staff keep access to children's data). Size M. Status: **done** (office dev, UX pass; the UI says "End employment", and the refusal names the team: "Move them off Team Bilal first."). Round: R3 (4).
- Split in R3: this item blocks access. Choosing replacements in the same step is B-098. Until B-098, a person still on a team can't be deactivated ("Move them off their teams first"), and the Admin uses the existing team edit. Scholars already have their own switch-off (B-080).
- Files: new migration (`profiles.active`, checked in the `private` access helpers and `my_team_ids`; `admin_set_staff_active` RPC, Admin only, audited), new edge function `deactivate-staff` (Supabase Auth ban through the admin API, delete device tokens; service role), Admin → Staff → **Deactivate** / **Reactivate**, sign-in message.
- Acceptance:
  - [ ] SQL: with `active = false`, the person's existing token returns 0 rows from learners, classes, attendance, reports, complaints and chats, and their RPCs refuse.
  - [ ] SQL: deactivating someone who is still the Teacher or QC of a team is refused with "Move them off their teams first". A Coordinator calling it is refused. Each change is in `audit_log`.
  - [ ] Deno test with a mocked admin API: the function bans the user and deletes their device tokens; reactivating lifts the ban.
  - [ ] Payroll for that month still shows the classes they taught (B-015); nothing after.
  - [ ] Demo: Admin deactivates a demo Teacher with no team; signing in as that person shows "This account is turned off. Contact the academy." Reactivate brings them back.

### B-031 (R1-31) A reason is required when attendance differs from the join record
- Source: business risk R1 (second part), docs/03 "with a reason". Priority P2. Size S. Status: **todo**. Round: R3 (9).
- Acceptance:
  - [ ] SQL: `mark_attendance` / `record_attendance` setting present with no `check_in` by that person (or absent with one), without a reason, raises an error; with a reason it is stored with the mark.
  - [ ] The QC attendance sheet asks for the reason in that case (demo and database), and fits 360 x 780.
  - [ ] B-012's Admin Payroll list shows the reason next to each flagged class.
  - [ ] Demo: as the QC of Ibrahim's flagged class, marking the Teacher present asks for a reason.

### B-032 (R1-32) Coordinator spot-check list
- Source: business risk R1 (third part). Priority P3. Size S. Status: **todo**.
- Acceptance:
  - [ ] Each month the Coordinator sees 5 random past classes per team to check, and can mark each "checked, fine" or "raise with QC".

### B-033 (R1-33) Account deletion keeps invoices and records the academy must keep
- Source: G12 (part 1), R4. Priority P1 (law). Size M. Status: **verified (code and DB check; live check R5.9; #782 needs B-034)** (QA R5 verify, 2026-12-26) (was: **done**) (R5-9, 2026-12-26). Round: R3 (7). Scheduled in R5-9 (`dev_prompts/R5-9.md`). Design #782 stays open until B-034 (R6).
- Files: new migration (`erase_parent` anonymises instead of cascading: names, DOB, email, phone and chat text removed; families, payments, refunds, notices, consents and contract records kept under the family id with no personal data; attendance kept; safeguarding concerns kept), `delete-account` function, `audit_log` entry, Delete account screen. Related: B-088 (QA-R3-16) fixes the same loss when the Admin deletes a learner; do it in the same migration if there is time.
- Acceptance:
  - [x] SQL: after erase, no text column in any public table holds the parent's or the learners' names, email, phone or date of birth, or any chat text (the check loops over every text column for the demo values).
  - [x] SQL: payments, refunds, notices (amounts and dates), consents and contract records (with personal fields removed), attendance and safeguarding concerns remain. Gifts follow the existing donations rule (donor set to null).
  - [x] The run is in `audit_log` with who and when, and the log row holds no personal data.
  - [x] The Stripe customer is not deleted (needed for refunds and disputes).
  - [x] Demo and database: the Delete account screen lists what is kept and why before the confirm, and fits 360 x 780.
  - [x] Readers' deletion (`erase_reader`) is unchanged: `account_deletion_check.sql` passes.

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
- Source: G10 (part 3), docs/03 table. Priority P1 (money, trust). Size S. Status: **done (R4-11)**. Round: R3 (8), not built; **scheduled in R4 as R4-11** (Batch 4), size M, with new criteria in "Round 4 items" that replace the ones below.
- Acceptance:
  - [ ] SQL: office **Cancel by academy** on a class creates a `makeup_credits` row with reason `academy`, expiring in 7 days, and a notice to the family. Teachers, QCs and parents can't call it.
  - [ ] SQL: a class still not started 20 minutes after its start (no Meet link and not started in the app) is marked missed by the academy with the same credit (job, SQL check). A class that started is not touched.
  - [ ] SQL: an academy-cancelled class is not paid in payroll and is not counted as taken in a cooling-off refund (B-021).
  - [ ] Demo: Coordinator → class → Cancel by academy; the parent's Account shows the credit and the notice.

### B-038 (R1-38) Teacher not joined alerts
- Source: G10 (part 4), docs/03 table ("Start class warns Teacher has not joined"). Priority P2. Size S. Status: **done** (Dev A, UX Batch 1: Start class warning, `alert_late_classes` job).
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
- Source: docs/03 table, Decision D3 (confirmed by the owner 2026-12-23: Late after 10 minutes). Priority P1 (raised by the UX reviews). Size S. Status: **todo**; in progress with the screen auditor as the UX B-051 item.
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
- Source: R1-QA-13, QA-R3-15 (payroll months are UTC months; same fix). Priority P2. Size M. Status: **todo**.
- Files: `reports_repository.dart`, `team_attendance_screen.dart`, `qc_repository.dart` (`mondayOf`), server `attendance_locked`, `attendance_month_status`, `weekly_report_stats`, `staff_month_activity` (QA-R3-15: uses `date_trunc('month', cs.starts_at)` in UTC).
- Acceptance:
  - [ ] SQL and Dart tests: a Toronto class at 19:30 local on 30 November counts in November's sheet and payroll month; a Sunday-evening class in Los Angeles counts in that week.
  - [ ] SQL: `staff_month_activity` puts a Toronto class on the evening of the 31st in that month's payroll (QA-R3-15).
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

### B-066 (R1-66) · P2 · M · rejected for launch (Q-13 decided 2026-12-23: stay on Google Meet; reopen if the owner rents a server) — Self-hosted LiveKit as the default video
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

### B-068 (R1-68) · P1 · L · DONE, awaiting QA re-verify (QA r2 reopen fixed: probe HOLES 20-29 closed, app/test/qa_verify_r2_test.dart passes, one switch per scholar feature; see dev_log "QA verify round 2 fixes") — Admin "Modules & permissions": switch every module on/off globally, per role, and per person  ← OWNER REQUEST, this round (after B-067)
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

### B-069 (R2-1) · P1 · L · DONE, partly (QA r1 PARTIAL: the 3 acceptance boxes pass; QV-01 became B-072, verified; translation, other Adhkar and listening wait on the owner, O1, O3, O4; QV-03 is B-076; the owner decided O1, O3, O4 on 2026-12-23: the remaining parts are B-246, B-249, B-260) — Free "Read" side: Quran and Adhkar for anyone who signs up, with Enroll  ← OWNER REQUEST
Source: owner request, round 1 ("a login side for Quran, Adhkar, so anyone can read Quran if they log in and wants to learn Quran; they can enroll also").
- New role `reader` (free account, email + password, also Google sign-in if already supported). Sign-up from the login screen: "Read Quran free". No payment, no team.
- Reader home tabs: **Quran**, **Adhkar**, **Learn with a teacher** (Enroll), **Account**. Existing roles (parent, learner, staff) also get Quran and Adhkar as tabs/screens, each a module in B-068 (`read_quran`, `read_adhkar`, `donations`).
- Quran: 114 surahs list (Arabic + English name, ayah count, Makki/Madani), juz list, surah reader (Uthmani script, ayah numbers, optional English translation toggle, font size), search by surah name/number, continue reading (last position), bookmarks. Works offline (bundled asset).
- Text sources (MUST be verbatim, licensed, attributed): Arabic Uthmani text from the Tanzil project (tanzil.net terms: no changes, credit Tanzil with a link). Fetch from an allowed host (an npm package or GitHub mirror that redistributes Tanzil text unchanged), record the source, version and SHA-256 in `app/assets/quran/SOURCE.md`, and a test asserting 114 surahs and 6236 ayahs and spot-check known ayahs (1:1, 2:255, 112:1-4). English translation only if public-domain or clearly licensed for redistribution (e.g. Pickthall 1930); otherwise ship Arabic only and say so. Font: Amiri Quran (SIL OFL) bundled; licence file included.
- Adhkar: morning, evening, after prayer, before sleep, waking, entering/leaving home, travel. Each: Arabic, transliteration, English meaning, repeat count with a tap counter, and the hadith source. Content from an openly licensed dataset (Hisn al-Muslim based) with source recorded in `app/assets/adhkar/SOURCE.md`. NEVER hand-type or generate Arabic religious text. An Admin flag `content_reviewed_by` / date must be set by a qualified Teacher before the Read side is turned on in production; until then the module is off by default outside demo.
- Enroll: "Learn with a teacher" explains courses and prices (from plans) and offers "Enroll my children" or "Enroll myself (adult)"; both run the existing parent onboarding, upgrading the reader account to parent (adult learner = parent account with one learner who is themselves, if onboarding already supports adults; else record a gap). Reading progress and bookmarks are kept.
- Database: role `reader` in role checks; `reader_bookmarks` (user_id, surah, ayah, created_at) and `reader_progress` (user_id, surah, ayah, updated_at) with RLS owner-only; RPC `become_parent()` for the upgrade; readers see no family/class/staff data (rls_check must prove it). Demo: a demo reader account (reader@rattil.demo / Rattil@123).
Acceptance:
- [x] Asset tests (counts, spot checks, checksum matches SOURCE.md); licence/attribution shown on an "About the text" screen.
- [x] SQL: reader can read/write only own bookmarks/progress; sees nothing else; become_parent works once.
- [x] Flutter: sign up as reader → open Al-Fatiha → bookmark → reopen app continues; Adhkar counter; Enroll → onboarding → becomes parent and keeps bookmarks. 360x780.

### B-070 (R2-2) · P1 · M · VERIFIED (QA r1; follow-ups B-075, B-077, B-086, B-097) — Donations module  ← OWNER REQUEST
Source: owner request, round 1 ("there should be a donation module also").
- Module `donations` (B-068), off by default; Admin turns it on and manages **causes** (name, description, optional target and currency, active, sort) e.g. "Sponsor a learner", "General Sadaqah", "Zakat".
- Anyone signed in (reader, parent, learner's parent, staff) sees **Donate**: pick a cause, amount presets + custom, currency per market (GBP/EUR/USD/CAD), one-off or monthly, optional anonymous and message. Payment through Stripe Checkout (new Edge Function `create-donation`, mode payment or subscription), confirmed by the existing `stripe-webhook` (new event branch) — never trust the client.
- `donations` table (donor, cause, amount, currency, recurring, stripe ids, status, anonymous, message), RLS: donor sees own; Admin sees all; no direct writes. Donor sees "My donations" with receipts (PDF via existing pdf package). Admin: totals by cause/month, export CSV, progress toward targets.
- Zakat: only shown if Admin ticks "We can accept Zakat" with a policy text; Zakat funds tracked separately and reported separately.
- UK Gift Aid / tax receipts: OFF and hidden unless Admin enters a registered charity number; no Gift Aid claim logic this round (record as a gap). Receipts say "Not tax deductible" unless a charity number is set.
- Demo: fake checkout that marks paid; Admin causes seeded.
Acceptance:
- [x] SQL: donor isolation, Admin-only causes management, webhook-only status change, Zakat ledger separate.
- [x] Flutter: Admin turns donations on and adds a cause → parent donates £10 one-off in demo → appears in My donations and Admin totals; module off → Donate hidden and RPC refuses.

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
### B-074 · P2 · S · DONE (QA to confirm) — Add supabase/tests/qa_verify_r1_probe.sql to db_checks.sh and CI (after donations).
PM check at 04da5d4: it runs in `docs/team/db_checks.sh` (line 27) and `.github/workflows/ci.yml`, after `donations_check.sql`.

### B-075 (R1 QV-02) Donation refunds are recorded for one-off and monthly gifts
- Source: QA verify r1 QV-02. Priority P2 (money: totals, Zakat totals and receipts overstate). Size S. Status: **todo**.
- Split in R3: stopping a monthly gift (QV-04) is now B-086.
- Files: `supabase/functions/stripe-webhook/index.ts` (`charge.refunded` for donations), `stripe_donation_renewed` and `stripe_donation_refunded` (new migration).
- Acceptance:
  - [ ] SQL: rows for later months of a monthly gift store the invoice's `payment_intent`; `stripe_donation_refunded` finds a gift by payment intent or invoice, whatever the charge's metadata.
  - [ ] SQL: a full refund sets the row `refunded`; a partial refund stores the refunded amount; Admin totals, cause progress and Zakat totals use the amount kept.
  - [ ] Deno test with sample events: a refund of the second month's charge of a £10 monthly gift marks that month's row refunded.
  - [ ] Demo: Admin → Donations → a gift → Mark refunded (fake Stripe) drops it from the totals; the donor's receipt for it says "Refunded".

### B-076 · P2 · S · todo (unblocked: Q-05 decided) — Basmala display vs recitation decision for the content reviewer (QV-03); flag in Admin review card.
Acceptance:
- [ ] Decision (2026-12-23, Q-05): the Basmala shows as a header line above ayah 1 of every surah except 1 and 9, display only; the senior Teacher records it with the review (B-183), and the B-210 switch turns on then.
- [ ] The Admin Read side card shows "Basmala display: decision needed" until the reviewer records a choice; the choice is stored with the reviewer and date.
- [ ] The reader follows the choice (for example, the Basmala as a header line above ayah 1 of every surah but 1 and 9), with the text kept verbatim; `quran_asset_test.dart` still passes.

### B-077 (R1 QV-06, QV-07) Donations CSV is safe, and Copy my data includes gifts and reading
- Source: QA verify r1 QV-06, QV-07. Priority P3. Size S. Status: **partly done** (Donations v2: the CSV part; Copy my data still todo).
- Split in R3: QV-05, QV-08, QV-09 and QV-10 are now B-097.
- Acceptance:
  - [x] The Admin donations CSV prefixes any cell starting with `=`, `+`, `-` or `@` with `'` (test with a donor named `=HYPERLINK("http://x","click")`).
  - [ ] SQL: `export_my_data()` includes the person's donations, `reader_bookmarks`, `reader_progress` and `companion_notes` (it already has notices and refunds). Demo Copy my data matches.

### B-078 · P1 · L · DONE, partly, awaiting QA re-verify (prayer notifications are now B-083; QA r2 PARTIAL fixed: hub, Search and Pages follow the person's modules; sections are B-068 modules; a guest's notes, bookmarks and place move into the account at sign-in) (translations, 99 Names, Hadith pending licensed sources; prayer notifications next; decided 2026-12-23: the remaining parts are B-246 to B-266) — Public Islamic companion (feature set like the big Pakistani Islamic apps, Rattil's own design)  ← OWNER REQUEST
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
### B-079 · P1 · S · DONE, awaiting QA verify — No function open to signed-out callers through PUBLIC (QA-R2-08)
Revoke execute from public and anon on the 27 functions that only revoked from anon (including `pause_overdue_families()`), grant to authenticated and service_role. `companion_settings()` stays the one anon function. rls_check.sql fails on any other function anon can run; the r2 probe (HOLE 30) checks it too.
### B-080 · P2 · S · DONE, awaiting QA verify — A switched-off scholar loses questions and calls; their work goes back (QA-R2-06)
No questions or calls visible once inactive; unanswered questions back to the queue, booked calls cancelled with a notice to the caller (their time zone) and the Admin.
### B-081 · P2 · S · DONE, awaiting QA verify — Scholar calls follow per-person video settings (QA-R2-07)
A way is used only if the caller's and the scholar's video modules allow it (global switches decide if none would be left). The scholar's buttons follow each call.
### B-082 · P3 · S · DONE, awaiting QA verify — Scholar P3s (QA-R2-09, -10, -12, -13, -14, -15)
README merge break and scholar visibility text; cancel notices in each person's time zone; a deleted caller's booking tells the scholar and frees the slot; demo notes forgotten on deletion; notes use the app clock. QA-R2-09 (18+ is a tick box) recorded as a known limit in the README, not changed. QA-R2-11 (reviewer name in `companion_settings()`) and QA-R2-16 (reference independence) left for the owner / QA.

## Round 3 items (added 2026-12-22 from QA verify r1 to r3, dev_log and the consultant's gaps)

### B-083 (R3-1) Prayer-time notifications
- Source: owner request (B-078 section 3, "optional local notifications for each prayer"; dev_log B-078 "Left"). Priority P2. Size M. Status: **done** (Prayer/Adhan/Qibla developer, the base of B-253 and B-254; see dev_log "Prayer: location, next prayer, alerts, adhan, Qibla"; alerts start on for the five prayers as before; the text is "Maghrib · 4:02 PM — time to pray" as the owner asked). Round: R3 (10).
- Files: `pubspec.yaml` (`flutter_local_notifications`, `timezone`), Android desugaring and the exact-alarm permission (with an inexact fallback when it is refused), a notification scheduler behind an interface (a fake in tests and demo), Prayer times screen (a switch per prayer), `companion_prayer` module.
- Acceptance:
  - [ ] Prayer times → **Notifications**: one switch per prayer (Fajr, Dhuhr, Asr, Maghrib, Isha), off by default; turning one on asks for permission once.
  - [ ] Test with the fake scheduler and a fixed clock: for London on a fixed date, the scheduled times equal the times the Prayer screen shows (same method, Asr rule and high-latitude rule), for the next 7 days, at most 35 pending (under the iOS limit of 64).
  - [ ] Changing city, method or Asr rule, or a new day, reschedules; turning a prayer off cancels only that prayer's notifications (test).
  - [ ] With `companion_prayer` off for the person, or the section off for everyone, nothing is scheduled and existing notifications are cancelled (test).
  - [ ] Notification text is plain ("Asr in London: 14:02"); location stays on the phone (nothing is sent to the server).
  - [ ] Demo: the switches work and a "Scheduled" list shows the next notifications. `flutter build apk --debug` still builds. Fits 360 x 780.
  - Not in this item: adhan audio (now B-253, B-254), times in another city's zone (dev_log B-078 "Left").

### B-084 (R3-2) The Billing card shows Stripe's next bill
- Source: G7, R5 (split from B-024). Priority P2. Size S. Depends on B-024. Status: **todo**.
- Acceptance:
  - [ ] The Billing card shows "Next bill: {amount} on {date}" from Stripe's upcoming invoice (through `billing-portal`, service role), and falls back to the quote with "estimate" when Stripe can't be reached.
  - [ ] Deno test with a mocked Stripe upcoming invoice; demo mode shows a computed next bill.

### B-085 (R3-3) A price change reaches Stripe on its date, and the app shows the old price until then
- Source: QA verify r3, B-018 P2 note (`quote_family` reads the new price at once, so the Billing card and the "Renewal on …" notice show it before the date the notice promised, while Stripe keeps charging the old price); R5. Priority P2 (money, trust). Size M. Depends on B-024. Status: **todo**.
- Acceptance:
  - [ ] SQL: after an Admin price change, `quote_family` and the renewal notice use the old price until the date stored in the price-change notice, then the new one (test both sides of the date).
  - [ ] On that date a job writes a `subscription_changes` row per affected family, and `sync-subscription` (B-024) changes the Stripe item price with no pro-rating (Deno test with a mocked Stripe).
  - [ ] Demo: change a price as the Admin; the Khan family's Billing card keeps the old price and shows "From {date}: £N".

### B-086 (R3-4) A donor can stop a monthly gift in the app
- Source: QA verify r1 QV-04 (split from B-075). Priority P1 (UX batch 1). Size M. Status: **done** (Dev B, UX batch 1).
- Files: `create-donation` (create or reuse a Stripe customer for the donor), new action in an edge function (service role) that cancels the donor's own donation subscription, `stripe-webhook` (`customer.subscription.deleted` for donations), My donations.
- Acceptance:
  - [x] My donations → a monthly gift → **Stop this monthly gift** → confirm → status "Stopped"; no later month is charged.
  - [x] SQL: only the webhook (service role) changes the gift's status; a donor can stop only their own gift (another donor's id is refused by the function).
  - [x] Deno test with sample events; demo mode with the fake Stripe. Fits 360 x 780.
  - [x] Donations v2: the Admin can also stop any monthly gift (Admin → Donations → Monthly → Stop).

### B-087 (R3-5) The charged first payment equals the agreed summary
- Source: QA-R3-14. Priority P3. Size S. Status: **todo**.
- Acceptance:
  - [ ] `create-checkout` charges the plan stored by `agree_to_pay`, or refuses with "The price changed. Check the summary again." when the plan changed (for example at midnight); the app then reopens the summary.
  - [ ] Test with the clock at 23:59:50 on 31 January and checkout at 00:00:30 on 1 February (SQL and app).

### B-088 (R3-6) Deleting a learner keeps their consent and contract records
- Source: QA-R3-16. Priority P3. Size S. Status: **todo**. Can be done in the B-033 migration.
- Acceptance:
  - [ ] SQL: `delete from students` (as the Admin) on a learner with consents does not delete the consents or the contract summary (no cascade; learner id set to null and the name kept as written); deleting an active learner is refused ("Stop classes first").
  - [ ] The deletion is in `audit_log`.

### B-089 (R3-7) Demo billing numbers match the server
- Source: QA-R3-18, QA verify r3 B-008 P3 note. Priority P3. Size S. Status: **todo**.
- Acceptance:
  - [ ] The demo Khan family's monthly total equals `quote_family` on the demo database (QA saw £244 against £272), documented in one place, with a test that compares them.
  - [ ] The demo renewal notice follows the recordings switch, the demo "period end" is the 1st of next month, and the demo cooling-off refund counts held classes as the server does (B-021 rule), not weekdays.

### B-090 (R3-8) Seat holds change only through the system
- Source: QA verify r3 (B-013/B-014 P3 note: a Coordinator can `update enrollments set team_held_until = …` directly, so holds can be stretched without limit); dev_log "QA verify round 3 fixes", Left. Priority P3. Size S. Status: **todo**.
- Acceptance:
  - [ ] SQL: a direct update of `team_held_until` by the Coordinator or Admin is refused; `confirm_allotment`, `checkout_reserve` and the release job still set it.
  - [ ] SQL: an office RPC `extend_hold(enrollment)` adds 24 hours once per hold, is audited and tells the parent; a second call is refused.
  - [ ] Demo: Coordinator → Holds → **Give 24 more hours** works once.

### B-091 (R3-9) A Teacher can't read complaints about herself
- Source: QA verify r1 (B-006 follow-up) and dev_log B-006 "Left": complaints with category `teacher` are still readable by that Teacher (public events). Priority P2 (same rule as the QC in B-006). Size S. Status: **todo**.
- Acceptance:
  - [ ] SQL: as the Teacher, a complaint with category `teacher` about her, and its events, are not returned; `request_action` on it is refused. Coordinator and Admin still see and act on it.
  - [ ] A probe in `qa_round1_probe.sql` (or a new check) raises if it comes back.
  - [ ] Demo: the demo Teacher does not see a complaint about her.

### B-092 (R3-10) Readers prove they are 18+ before asking or booking a scholar
- Source: QA-R2-09. Priority P3. Status: **rejected**. A typed date of birth is as self-declared as the tick box, so it adds no assurance; real age checks need an outside identity service we do not have. The README records the limit (B-082). Reopen if the owner wants age verification.

### B-093 (R3-11) Independent references for London and Dublin prayer times
- Source: QA-R2-16. Priority P3. Size S. Owner: **qa-engineer**. Status: **todo**.
- Acceptance:
  - [ ] The London (Moonsighting Committee) Fajr and Isha references in `companion_logic_test.dart` come from a source independent of the adhan library (for example the published Moonsighting Committee timetable), noted in the test.
  - [ ] The Dublin March test comment says its Fajr and Isha are the one-seventh safe bounds, not the 18 and 17 degree angles.

### B-094 (R3-12) The reviewer's name shown to guests follows the owner's choice
- Source: QA-R2-11. Priority P3. Size S. Status: **todo (unblocked: Q-02 decided)**. Batch 4.
- Decision (2026-12-23, Q-02): no. The first criterion below applies; the second does not.
- Acceptance:
  - [ ] If the owner says no: `companion_settings()` returns only whether the text was reviewed and the date; the About screen says "Reviewed by a qualified teacher on {date}"; signed-in readers see the same. SQL check as anon.
  - [ ] If the owner says yes: close this item with the decision recorded in the README.

### B-095 (R3-13) Guard against a Stripe API upgrade breaking refunds
- Source: QA verify r3, webhook review ("`invoice.payment_intent` and `invoice.charge` are gone in Stripe API versions from 2025-03-31; the pinned `stripe@17.7.0` still has them"). Priority P3. Size S. Status: **todo**.
- Acceptance:
  - [ ] The edge functions pin the Stripe API version explicitly, and the README (Stripe section) says which fields the refund and donation code depends on.
  - [ ] A Deno test fails if the pinned package or API version changes without that note being updated.

### B-096 (R3-14) Unmarked classes are chased
- Source: dev_log "QA verify round 3 fixes" (an unmarked class is free in a cooling-off refund, so QCs must mark attendance). Priority P2 (money). Size S. Status: **todo**.
- Acceptance:
  - [ ] SQL: classes that ended more than 2 hours ago with no learner attendance mark are listed for the class's QC (QC Today, "Mark attendance") and for the office (class monitor), and the QC gets one reminder.
  - [ ] Admin → Refunds shows "N classes not marked" for a family with a refund to issue.
  - [ ] Demo: QC Today shows a past class to mark.

### B-097 (R3-15) Read side and donation small fixes
- Source: QA verify r1 QV-05, QV-08, QV-09, QV-10 (split from B-077). Priority P3. Size S. Status: **partly done** (Donations v2: QV-05; QV-08 to QV-10 still todo).
- Acceptance:
  - [x] QV-05 (also PKR for Pakistan, through Safepay): Donate starts in the currency of the person's market (family country, else the phone's region): USD, CAD, EUR or GBP (test per market).
  - [ ] QV-08: no `DateTime.now()` left in `app/lib` (today: `reader_repository.dart` and the Tasbeeh clock provider); a test greps for it.
  - [ ] QV-09: a reader who became a parent and left onboarding half done can sign in through "Read Quran free" (or is told to use the Parent sign-in) and can open Quran and Adhkar without finishing onboarding (test).
  - [ ] QV-10: donation receipts use a bundled font, so € and Arabic names print offline; the "Helvetica has no Unicode support" log is gone.

### B-098 (R3-16) Deactivation hands teams to a replacement
- Source: G20 (part 1, second half; split from B-030). Priority P1. Size S. Depends on B-030, B-029. Status: **todo**. First in line for R4.
- Acceptance:
  - [ ] Admin → Staff → **Deactivate** on someone on teams asks for a replacement per team; the step can't finish until each has one.
  - [ ] SQL: a replacement of the wrong gender for the team's learners (B-005 rule) or with missing checks (B-029) is refused.
  - [ ] Future classes move to the replacement and past classes stay with the leaver (B-015); each affected family gets a notice "Your Teacher has changed" (or QC).
  - [ ] Demo: deactivate a demo Teacher on a team, pick a replacement; the family's timetable shows the new Teacher.

## Round 4 items (added 2026-12-25 from the round 4 reviews of the learning side)

Sources: `reviews/round4/ui_ux.md` (UI), `code.md` (CODE), `tech_stack.md` (TECH), `product.md` (PM). "#n" is the owner's checklist item: "design #n" from `checklists/design_1000.txt`, "code #n" or a bare "#n" from a code or tech finding from `checklists/code_1000.txt`. Questions "Q4-n" are in `reviews/round4/plan.md`.

Ids: R4-1 to R4-10 are B-274 to B-283. R4-11 is B-037 and R4-12 is B-028 (earlier items, scheduled now with their criteria extended here). R4-13 to R4-16 are B-284 to B-287. From R4-17 on, R4-n is B-(n+271).

### Scheduled this round

### B-274 (R4-1) "Cancel this class" and "Join class" work from the class sheet
- Source: CODE F-01, F-02 (code #213, #788, #880). Priority **P0** (raised from the reviewer's P1: both buttons are broken today, in demo and live). Size S. Status: **verified** (QA verify r4, final). Round: R4, Batch 1, Developer B. Prompt: `dev_prompts/R4-1.md`.
- Files: `app/lib/shared/class_actions.dart` (`ClassActionsSheet.build`, `cancelOneClass`); `app/test/zz_review_code_class_sheet_test.dart` renamed to `app/test/class_sheet_actions_test.dart`.
- Acceptance:
  - [x] Demo, Parent › Classes › Timetable › a class 12+ hours away › **Cancel this class** › **Cancel class**: the class shows "Cancelled · makeup pending" and the message "Class cancelled. A coordinator will book a makeup class." appears. No text starting "Using "ref"" appears anywhere.
  - [x] **Join class** in the class sheet still opens the class (Meet, the class room, or the "Please wait" dialog) when the server answers after 800 ms (the slow fake server in the test).
  - [x] **Start class** and **Attendance** (QC) and **Write remarks** (Teacher) in the same sheet open from the page under the sheet, not from the closed sheet's context.
  - [x] `app/test/class_sheet_actions_test.dart` passes (2 tests); `app/test/zz_review_code_class_sheet_test.dart` no longer exists.
  - [x] `flutter analyze` is clean; `ux_batch2_test.dart`, `batch1_class_flow_test.dart`, `learner_flow_test.dart` and `teacher_workspace_test.dart` pass.

### B-275 (R4-2) A family's time zone is always one the server knows
- Source: CODE F-07 (code #36, #380, #407; probe hole 4); PM PM4-04 (part: the guard a zone change will need). Priority P1 (an unknown zone stops payment, the Stripe webhooks, allotment and makeups for that family; UK payments start 1 Jan). Size S. Status: **verified** (QA verify r4, final). Round: R4, Batch 1, Developer A. Prompt: `dev_prompts/R4-2.md`.
- Files: new migration `supabase/migrations/20261270000100_family_timezone_guard.sql`; `supabase/tests/zz_review_code_learning.sql` (hole 4 moves out); new `supabase/tests/family_timezone_check.sql`; `docs/team/db_checks.sh`; `.github/workflows/ci.yml`; `dist/rattil_database.sql`.
- Acceptance:
  - [x] SQL: `private.valid_tz(text)` is true for `Europe/London`, `Europe/Dublin`, `America/New_York`, `America/Toronto`, `Asia/Karachi`, and false for `Not/AZone` and `''`.
  - [x] SQL: as Parent Ahmed, `update public.profiles set timezone = 'Not/AZone'` raises SQLSTATE 22023 with the message "Unknown time zone."; a known zone is saved (the column stays `not null`, default `Europe/London`).
  - [x] SQL: `submit_onboarding_checked` with an unknown zone saves the country's zone instead: GB `Europe/London`, IE `Europe/Dublin`, US `America/New_York`, CA `America/Toronto`; it does not fail.
  - [x] SQL: `private.family_timezone` returns the same country zone when the stored value is unknown, and the migration replaces any unknown value already stored with that zone; `checkout_plan` then works for that family.
  - [x] `supabase/tests/family_timezone_check.sql` (hole 4 of the code review probe, plus the checks above) prints `FAMILY TIMEZONE CHECK PASSED` and runs in `db_checks.sh` and `ci.yml`. The hole 4 block is gone from `zz_review_code_learning.sql`.
  - [x] `bash docs/team/db_checks.sh` ends with `DB CHECKS OK`; `dist/rattil_database.sql` is rebuilt.

### B-276 (R4-3) No amber: the "needs you" pill and marks turn ink
- Source: UI X-1 (design #76, #77, #84); owner rule (Style A: no yellow, amber or gold). Priority P1. Size S. Status: **verified** (QA verify r4, final). Round: R4, Batch 2, Developer B. Prompt: `dev_prompts/R4-3.md`.
- Files: `app/lib/core/theme.dart` (`RattilColors.warn`, `StatusPill`); `app/test/ux_batch2_test.dart` (the pill colour test, unchanged: it still passes); new `app/test/no_amber_test.dart`.
- Acceptance:
  - [x] `RattilColors.warn` is `RattilColors.ink2` (#5C5C61); `0xFFB0531F` is nowhere in `app/lib`.
  - [x] A `PillTone.warn` pill has ink text (`RattilColors.ink`), fill `0x14000000`, a 1.2 px border `0x8C000000`, w700 text and a leading 7 px ink dot (`Icons.circle`); a pill given its own icon shows that icon in ink instead of the dot.
  - [x] Neutral, bad (red) and good (green) pills look as before.
  - [x] Demo: QC Today "Start now", Teacher "To accept" and "Remarks due", Admin Payroll "Not submitted", the QC card stripe, the office bars and the Parent "Waiting for the QC to start" line show in ink or charcoal, never orange (check with `SHOTS=1` on `learning_walk_test.dart`).
  - [x] `no_amber_test.dart` (warn equals ink2; every pill tone except bad and good has no orange hue; the warn pill's text is ink with 4.5:1 on white), `ux_batch2_test.dart`, `office_batch1_test.dart` and `learning_walk_test.dart` pass.

### B-277 (R4-4) Timetable weeks move by calendar days across clock changes
- Source: CODE F-03 (code #62, #793). Priority P1 (UK, IE, US and CA families meet it twice a year; next on 14 and 28 Mar 2027). Size S. Status: **verified** (QA verify r4, final). Round: R4, Batch 3, Developer B. Prompt: `dev_prompts/R4-4.md`.
- Files: `app/lib/shared/timetable_list.dart` (Previous week, Next week, the seven day pills); `app/lib/data/classes_repository.dart` (`weekClassesProvider`, `staffWeekClassesProvider`, `upcomingClassesProvider`); `app/test/zz_review_code_timetable_dst_test.dart` renamed to `app/test/timetable_week_dst_test.dart`. The CI step is added by R4-9 in the same batch.
- Acceptance:
  - [x] Under `TZ=Europe/London`, Next week across the autumn change lands on the next Monday, and Previous week across the spring change lands on the Monday one week back (the two tests of the renamed file pass).
  - [x] The week's classes include a class on Sunday from 23:00 to 24:00 local time in the week of a clock change (a third test).
  - [x] All three tests pass with and without `TZ=Europe/London`; `zz_review_code_timetable_dst_test.dart` no longer exists.
  - [x] No `add(const Duration(days: 7))` or `add(Duration(days: i))` on a local-midnight date is left in the two files; a calendar-day helper is used.
  - [x] `any_time_of_day_test.dart`, `ux_batch2_test.dart` and `learning_walk_test.dart` pass; `flutter analyze` is clean.

### B-278 (R4-5) Attendance month rules on the server
- Source: CODE F-04, F-05, F-06 (code #36, #529, #541, #756; probe holes 1, 2, 2b, 3). Priority P1 (payroll; a QC can lock December before it ends). Size M. Status: **verified** (QA verify r4, final). Round: R4, Batch 2, Developer A. Prompt: `dev_prompts/R4-5.md`.
- Files: new migration `supabase/migrations/20261270000200_attendance_month_rules.sql`; `supabase/tests/zz_review_code_learning.sql` renamed to `supabase/tests/attendance_month_check.sql`; existing checks that mark future classes; `docs/team/db_checks.sh`; `.github/workflows/ci.yml`; `dist/rattil_database.sql`; the demo rules in `app/lib/data/reports_repository.dart` (demo `recordAttendance`) and `app/lib/data/qc_repository.dart` (demo `submitMonth`).
- Acceptance:
  - [x] SQL: `record_attendance` and `mark_attendance` more than 15 minutes before the class starts raise 22023 "Mark attendance once the class starts."; from 15 minutes before they work as today.
  - [x] SQL: `submit_attendance_month` for the current or a later month raises 22023 "This month can be submitted from 1 January." (the first day of the next month, written as "1 {Month}"); a past month with every class marked still submits.
  - [x] SQL: after the Admin moves a team to a new QC mid-month, the team's past classes in months not yet submitted that have no learner mark move to the new QC (`class_sessions.qc_id`), so the new QC can mark them and submit the month once it ends; classes with a learner mark stay with the old QC.
  - [x] `supabase/tests/attendance_month_check.sql` (holes 1 to 3 of the code review probe) prints `ATTENDANCE MONTH CHECK PASSED` and runs in `db_checks.sh` and `ci.yml`; `zz_review_code_learning.sql` no longer exists.
  - [x] Every existing check still passes; where one marked a future class, the class is moved into the past first (the rule is not loosened). `db_checks.sh` ends with `DB CHECKS OK`; `dist/rattil_database.sql` is rebuilt.
  - [x] Demo: the demo repositories refuse the same two things with the same messages (test in `attendance_rules_test.dart`).

### B-279 (R4-6) Attendance sheets: one per team for the Admin, no early Submit, a table that fits
- Source: CODE F-19, F-04 (app part), code #342; UI Admin › Attendance sheets (design #134, #367), QC › Team (design #10, #367, P2 and P3 rows). Priority P1 (payroll figures). Size M. Status: **verified** (QA R5-0, 2026-12-26; reopened by QA verify r4, final, then fixed by the lead). Round: R4, Batch 6, Developer A. Prompt: `dev_prompts/R4-6.md`.
- Files: `app/lib/features/qc/team_attendance_screen.dart`; `app/lib/data/reports_repository.dart` (`month()` with a team, `ClassReport.teamId`); `app/lib/data/qc_repository.dart` (`monthSheetProvider` key); new `app/test/attendance_sheets_test.dart`; `qc_workspace_test.dart`, `admin_flow_test.dart` and `office_batch1_test.dart` if their texts change.
- QA verify r4 (final): reopened. The Team screen picks the current month from the phone's clock (`team_attendance_screen.dart:40,165-166`), while the server and the demo refuse a month until it ends in UTC (`submit_attendance_month`, `DemoQcRepository.submitMonth`). A QC in Pakistan finishing the night shift between 00:00 and 05:00 PKT on the 1st sees Submit for the month just ended; tapping it gives "This month can be submitted from 1 January." on 1 January. Repro: `TZ=Asia/Karachi flutter test test/qa_verify_r4_final_test.dart --plain-name R4-6` (fails). Fix: use UTC months on the screen (as the lock does), and say when Submit opens in the phone's time ("Submit opens at 5:00 AM"). Everything else verified. See docs/team/qa_verify_r4.md, Round 4 verification.
- Acceptance:
  - [x] Admin › Overview › Attendance sheets lists one card per team; tapping a card opens that team's sheet with the heading "Team Amina · December 2026"; its Learners table and Every class list hold only that team's classes (demo, and `month(month, teamId:)` filters on `team_id` against Supabase).
  - [x] QC › Team in the current month shows no Submit; the card says "Submit opens on 1 January." (the next month's name). "Mark 7 classes" still shows while classes are unmarked. Past months submit as today. (Tapping "Mark N classes" now also scrolls to Every class, which is lower on the page since the table rows got a second line.)
  - [x] Learners table columns: Learner, Classes, Present, Late, Absent; "Excused 1 · Not marked 2" on a second line under each name; nothing is cut at 360 x 780 (1.0x) or 320 x 640 (1.3x).
  - [x] Class rows read "Learner: Present · Teacher: not marked" (never a lone "-").
  - [x] "Every class" is built lazily (a builder), not all at once.
  - [x] `attendance_sheets_test.dart`, `qc_workspace_test.dart`, `admin_flow_test.dart`, `office_batch1_test.dart` and `learning_walk_test.dart` pass.

### B-280 (R4-7) Bottom bar and staff header fit at large text
- Source: UI X-2, X-3, X-4 (part) (design #65, #75, #161, #162, #272, #551, #686). Priority P1. Size M. Status: **verified** (QA verify r4, final). Round: R4, Batch 5, Developer B. Prompt: `dev_prompts/R4-7.md`.
- Files: `app/lib/shared/pill_nav_bar.dart` (`fit()`, the `NavigationBar`); `app/lib/shared/role_shell.dart` (the companion pill row, app-bar actions, `DemoBanner`); `app/test/home_front_test.dart`; new `app/test/nav_large_text_test.dart`.
- Acceptance:
  - [x] At 320 x 640 with 1.3x text, every role's bottom-bar labels show whole words on one line (no "Timetab/le", "Messag/es", "Allotmen/t"); the test checks each label of each role.
  - [x] `fit()` measures with the phone's text scale; the bar clamps text scale at 1.15; if labels still do not fit at 11 px, only the selected label shows. (Before hiding labels the bar first tries their text at 1.1x, 1.05x and 1x; only if none fits does only the selected label show. Learner and Coordinator at 320 px need this.)
  - [x] Teacher, QC, Coordinator and Admin have no "Quran · Prayer · Dhikr" pill row. An app-bar icon button (`Icons.menu_book_outlined`, tooltip "Quran, Prayer and Dhikr") before the bell opens the same space, shown under the same rule as the pill.
  - [x] The demo banner is one line: "Demo: sample data, nothing is saved" (`maxLines: 1`, ellipsis).
  - [x] `nav_large_text_test.dart`, `home_front_test.dart`, `qa_phone_fit_test.dart` and `learning_walk_test.dart` pass.

### B-281 (R4-8) QC Today cards: the main button is never cut, and the counts include "Still to do"
- Source: UI QC › Today (design #66, #205, #206, #341, #371, P2 and P3 rows), X-9 (QC part: design #254, #255); PM PM4-26 (part); B-245 (Q-26 copy). Priority P1. Size S. Status: **verified** (QA verify r4, final). Round: R4, Batch 4, Developer B. Prompt: `dev_prompts/R4-8.md`.
- Files: `app/lib/features/qc/qc_today_screen.dart`; new `app/test/qc_today_cards_test.dart`; `qc_workspace_test.dart` if its texts change.
- Acceptance:
  - [x] Each class card's main button ("Start class", "Write report", "Class link", "Class room", "Assessment") is on its own full-width row and its label is never cut at 360 x 780 (1.0x) or 320 x 640 (1.3x).
  - [x] Under it, one left-aligned row of icon buttons (Attendance, Report, Message family, Report a concern), each at least 44 x 44.
  - [x] The "Reports" tile (was "Due") and the "Report due" chip count tonight's classes with a report due plus the "Still to do" classes whose report is not sent; the chip shows those cards. An empty filter says "No classes in this list right now."
  - [x] Tile labels are "Classes", "Live", "Reports", "Complaints", all at 12 px.
  - [x] A "Still to do" card shows "Attendance marked" or "Attendance not marked" in place of the Teacher and learner join line.
  - [x] When tonight is done: "Send last week's weekly reports by Monday evening." (was "Remember the weekly reports on Friday.").
  - [x] `qc_today_cards_test.dart`, `qc_workspace_test.dart`, `ux_batch2_test.dart` and `learning_walk_test.dart` pass.
  - [x] (Lead, mid-task) `class_day_flow_test.dart` taps the Reports tab inside the nav bar; tonight's academy-cancelled classes show greyed on QC Today with `notRunningLabel` and no buttons (as on Teacher Today).

### B-282 (R4-9) Release workflow level with CI; DST test step; go-live checklist fixes
- Source: TECH 7.2, 5.6, 6.1 (dev part), 6.2 (checklist part), A1 (checklist part) (code #623, #867, #849, #960); CODE F-03 CI step (#793). Priority P1 (consents in Play builds store the wrong version; the checklist's CAPTCHA line would stop every sign-in). Size S. Status: **verified** (QA verify r4, final). Round: R4, Batch 3, Developer A. Prompt: `dev_prompts/R4-9.md`.
- Files: `.github/workflows/release.yml`; `.github/workflows/ci.yml`; `docs/team/go_live_checklist.md`.
- Acceptance:
  - [x] `release.yml` frees disk space as `ci.yml` does, runs `flutter analyze` before `flutter test`, and passes `RATTIL_APP_VERSION` (`<version>+<run number>`), `RATTIL_TERMS_URL`, `RATTIL_PRIVACY_URL` and `LEARNER_EMAIL_DOMAIN` from repository variables; it stops early with "Set the repository variable <NAME> before a Play build." when one is empty. It has `permissions: contents: read`.
  - [x] `ci.yml` passes `LEARNER_EMAIL_DOMAIN` to the APK build only when the variable is set, and runs `TZ=Europe/London flutter test test/timetable_week_dst_test.dart test/any_time_of_day_test.dart` after `flutter test`; it has `permissions: contents: read`. The database steps are unchanged.
  - [x] `go_live_checklist.md`: the CAPTCHA line says to keep CAPTCHA off until the app sends CAPTCHA tokens; a line forbids running `supabase/demo_people.sql` on the live project, with the check query that must return 0; the deploy list has `deactivate-staff`, `payment-status` and `pk-webhook`; a line sets the learner login domain (an academy-owned subdomain with a null MX) in the `learner-login` secret and the `LEARNER_EMAIL_DOMAIN` variable.
  - [x] Both workflow files parse as YAML (`python3 -I -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" <file>`), and job and step names that exist today are unchanged.

### B-283 (R4-10) Teacher Today: one main action per card
- Source: UI Teacher › Today (design #253, P1, P2 and P3 rows), X-9 (Teacher part: design #254, #255); CODE code #214 (`_acceptAll`). Keeps B-130 (joining accepts). Priority P1. Size S. Status: **verified** (QA verify r4, final). Round: R4, Batch 6, Developer B. Prompt: `dev_prompts/R4-10.md`.
- Files: `app/lib/features/teacher/teacher_today_screen.dart`; new `app/test/teacher_card_actions_test.dart`; `teacher_workspace_test.dart`, `batch1_class_flow_test.dart`, `any_time_of_day_test.dart` if their texts change.
- Acceptance:
  - [x] Each class card has one filled main button: "Accept" (not accepted, and the class is more than 30 minutes away or the QC has not started it); "Accept and join" (not accepted and the QC has started it; it accepts, then joins, as B-130); a disabled "Waiting for Sana" (accepted, the QC has not started), with a "Remind Sana" text button from the start time; "Join class" (accepted and started); "Remarks" or "Edit remarks" (after the class). During the class the outlined "Remarks" button stays beside the main one (B-136).
  - [x] The pill agrees with the button: "To accept" shows only with "Accept" or "Accept and join".
  - [x] Every "Remind QC" label reads "Remind {QC's name}".
  - [x] The card's icon buttons (Report a concern, Message) are at least 44 x 44.
  - [x] "Accept all N" accepts each class even if one fails, then says "Accepted 4 of 5. Aisha's class could not be accepted." (or "Accepted 5 classes.").
  - [x] `teacher_card_actions_test.dart`, `teacher_workspace_test.dart`, `batch1_class_flow_test.dart`, `any_time_of_day_test.dart` and `learning_walk_test.dart` pass.

### B-037 (R4-11) A class the academy misses gives a makeup credit and tells the family
- See B-037 above for the round 1 criteria; these replace them. Source: B-037 (G10), PM PM4-02 (part), PM4-05; B-169 and Q-27 (Excused means a makeup within 7 days). Priority P1. Size M. Status: **verified** (QA R5-0, 2026-12-26; reopened by QA verify r4, final, then fixed by the lead). Round: R4, Batch 4, Developer A. Prompt: `dev_prompts/R4-11.md`.
- QA verify r4 (final): reopened for the one open criterion. QC Today now shows tonight's academy-cancelled classes greyed (R4-8), but the Learner's Today does not skip them, as the dev log says: `LearnerHomeTab` (`learner_tabs.dart:102-107`) takes today's first class that has not ended whatever its status, so the learner's card shows the cancelled class as a normal class with **Join class**. Repro: `flutter test test/qa_verify_r4_final_test.dart --plain-name R4-11` (fails). Fix: skip `isNotRunning` classes there, or show the label as on Parent Today. All SQL criteria (cancel_by_academy, the job, Teacher Excused/Absent, payroll, refund), the Coordinator/Admin button, Parent/Teacher/QC Today, every Timetable and the Account line verified.
- Files: new migration `supabase/migrations/20261270000300_academy_missed_class.sql`; new `supabase/tests/academy_missed_check.sql`; `docs/team/db_checks.sh`; `.github/workflows/ci.yml`; `dist/rattil_database.sql`; `app/lib/data/oversight_repository.dart`; `app/lib/features/office/oversight_screens.dart`; `app/lib/data/class_item.dart`; `app/lib/data/classes_repository.dart` (`classStatusOf`, `DemoClassChanges`); `app/lib/features/parent/account_screen.dart`; `app/lib/data/account_repository.dart`; demo data in `app/lib/data/sample_data.dart` if needed; new `app/test/academy_missed_test.dart`.
- Acceptance:
  - [x] SQL: `cancel_by_academy(p_session_id uuid, p_reason text)` (Coordinator and Admin only; 42501 for Teacher, QC, parent and learner) sets a scheduled or live class to cancelled (no new enum value: the one-file install runs in one transaction) and marks it as the academy's in `class_cancel_outcomes`, adds one `makeup_credits` row with reason `academy_cancelled` that expires 7 days later, and notifies the family and the team.
  - [x] SQL: a job marks a class that reached its end with no start (no Meet link, not started in the app, still `scheduled`) as missed by the academy (the same way), with the same credit and notices, once; a class that started is never touched; a second run adds nothing.
  - [x] SQL: when the QC marks the Teacher Excused or Absent, the family gets the same credit and notice once (Q-27). Teacher pay rules are unchanged.
  - [x] SQL: classes cancelled or missed by the academy are not paid in payroll and not counted as taken in a cooling-off refund (B-021).
  - [x] App: Coordinator and Admin › Classes › a card that is late, not started or without the Teacher shows **Cancel by academy**; the confirm and messages use the words in the prompt.
  - [x] App: such a class shows "Cancelled by the academy · free makeup" on every role's Today and Timetable. (QA R5-0: the Learner's Today now shows it greyed under the next class, and the QC's Today shows it; `qa_verify_r5_test.dart`.)
    - Before the lead's fix: met for the Parent Today, the Teacher Today and every role's Timetable. Not on the QC's Today (`qc_today_screen.dart` hides classes that will not run and was Developer B's in this batch) or the Learner's Today (its next-class card skips them); small follow-ups.
  - [x] Parent › Account › learner card shows "Free makeup classes to book: 1" while an academy credit is unused (demo and database).
  - [x] The late alert (`alert_late_classes`) no longer says "Send a cover QC"; it says "Remind the QC, or cancel by the academy."
  - [x] `academy_missed_check.sql` prints `ACADEMY MISSED CHECK PASSED` and runs in `db_checks.sh` and `ci.yml`; `academy_missed_test.dart`, `oversight_test.dart` and `learning_walk_test.dart` pass; fits 360 x 780.

### B-028 (R4-12) Staff vetting checks on record
- See B-028 above; scheduled now with the criteria below (unchanged, plus the screen words). Source: B-028 (G9); PM PM4-07. Priority P1 (safeguarding). Size M. Status: **verified** (QA verify r4, final). Round: R4, Batch 5, Developer A. Prompt: `dev_prompts/R4-12.md`. B-029 (the placement gate) follows in R5.
- Files: new migration `supabase/migrations/20261270000400_staff_checks.sql`; new `supabase/tests/staff_checks_check.sql`; `docs/team/db_checks.sh`; `.github/workflows/ci.yml`; `dist/rattil_database.sql`; `supabase/demo_people.sql`; `supabase/tests/demo_people_check.sql`; `app/lib/data/admin_repository.dart`; `app/lib/features/admin/staff_person_screen.dart`; new `app/lib/features/admin/staff_checks_screen.dart`; `app/lib/core/demo_people.dart` (not needed: the demo checks live in `DemoAdminRepository`); new `app/test/staff_checks_test.dart`.
- Acceptance:
  - [x] Admin › Staff › a person › **Checks** records each check (ID seen, reference 1, reference 2, teaching test, police certificate with issue and expiry dates, safeguarding training with date and expiry), each with who recorded it and when, and shows "Probation ends {date}" (start + 3 months) (demo and database).
  - [x] SQL: only the Admin writes, through `admin_save_staff_checks`. Direct writes are refused for everyone; a Coordinator, Teacher or QC calling the RPC is refused (42501). A staff member reads only their own checks; the Coordinator reads all; parents, learners and readers read none.
  - [x] SQL: the old `staff_profiles.vetting_checked_at` and `vetting_notes` values are moved into the new table, so there is one place.
  - [x] Demo and `demo_people.sql`: every demo Teacher and QC has complete checks except one demo Teacher with no safeguarding training, chosen so the demo teams keep working. `demo_people_check.sql` passes.
  - [x] The Checks screen fits 360 x 780; `staff_checks_check.sql` prints `STAFF CHECKS CHECK PASSED` and runs in `db_checks.sh` and `ci.yml`; `staff_checks_test.dart` and `admin_flow_test.dart` pass.

### Done by the lead this round

### B-284 (R4-13) Demo Messages works after opening an empty chat
- Source: UI X-12 (design #312, #661). Priority P0. Size S. Status: **verified** (QA R5-0, 2026-12-26: Parent, Teacher and QC, `qa_verify_r5_test.dart`) (lead: `.lastOrNull` in `DemoChatRepository.inbox()`, `app/lib/data/chat_repository.dart`).
- Acceptance:
  - [x] Demo, Parent › Messages › Maryam (no messages) › Back: the list still shows; no "No element".

### B-285 (R4-14) iPhone music library usage text
- Source: TECH 7.4 (part). Priority P1 (iPhone). Size S. Status: **done** (lead, commit 9a8899b: `NSAppleMusicUsageDescription` in `app/ios/Runner/Info.plist`).
- Acceptance:
  - [x] `Info.plist` has `NSAppleMusicUsageDescription` in plain English.

### B-286 (R4-15) CI cancels superseded runs and skips docs-only pushes
- Source: TECH A2 (part) (#674). Priority P1 (GitHub minutes). Size S. Status: **verified** (QA R5-0, 2026-12-26; the file parses) (lead: `concurrency` with `cancel-in-progress: true`, `paths-ignore` for docs, `*.md` and `.claude`). The rest of A2 is R4-114 and the owner's budget alerts.
- Acceptance:
  - [x] `ci.yml` has `concurrency` with `cancel-in-progress: true` and `paths-ignore: ['docs/**', '**/*.md', '.claude/**']`.

### B-287 (R4-16) Small-phone overflows on the learning tabs
- Source: lead's walk (`app/test/learning_walk_test.dart`, 320 x 640 at 1.3x). Priority P1. Size S. Status: **done** (lead).
- Acceptance:
  - [x] `learning_walk_test.dart` passes on every tab of every learning role at 360 x 780 and at 320 x 640 with 1.3x text.

### Later rounds: P1

### B-288 (R4-17) The QC attendance sheet hints match what was recorded
- Source: UI QC › Attendance (design #304, #396; P1, plus the P3 "In/Out" labels); CODE F-25 (attendance sheet part). Priority P1 (pay comes from these marks). Size S. Status: **verified** (QA R5 verify of R5-1 and R5-2, 2026-12-27; `qa_verify_r5.md`) (was: **done**) (Developer A, 2026-12-26, in R5-1). Scheduled in R5-1 (`dev_prompts/R5-1.md`).
- Files: `app/lib/features/qc/attendance_sheet.dart`.
- Acceptance:
  - [x] When join or leave times exist, the sheet shows "Joined 4:47 PM · left 5:15 PM" and not "Has not tapped Join class in the app"; that hint shows only when no time is recorded.
  - [x] The Teacher hint reads "Suggested: Absent (not joined 20 min after start)" and shows only while no mark is chosen.
  - [x] Time buttons read "In 4:47 PM" and "Out 5:15 PM" and do not wrap at 360 px; `if (!mounted) return;` before each `setState` after an `await`.

### B-289 (R4-18) Coordinator QC detail: class rows show the day
- Source: UI Coordinator › QCs (design #393, P1; P3 score label and Remind). Priority P1. Size S. Status: **verified** (QA R5 verify of R5-1 and R5-2, 2026-12-27; `qa_verify_r5.md`; QA-R5-12 (P3) left) (was: **done**) (R5-2, Developer B, 2026-12-26). Scheduled in R5-2 (`dev_prompts/R5-2.md`).
- Files: `app/lib/features/office/oversight_screens.dart`.
- Acceptance:
  - [x] Each class row on the QC detail page reads "Wed 23 Dec · 3:15 PM · Ibrahim".
  - [x] The score circle has a small "score" label under the number; only the app-bar "Remind {QC}" remains on that page.

### B-290 (R4-19) Admin Payroll: Build is the main button; "Approve anyway" asks why
- Source: UI Admin › Payroll (design #101, #260; P1); B-167 (Q-20 decided: approval is allowed with a reason). Priority P1. Size S. Status: **verified** (QA R5 verify, 2026-12-26; `qa_verify_r5.md`) (was: **done**) (Developer A, 2026-12-26, in R5-5; see dev_log). Closes B-167. Scheduled in R5-5 (`dev_prompts/R5-5.md`).
- Files: `app/lib/features/admin/admin_screens.dart` (Payroll), the B-167 RPC change.
- Acceptance:
  - [x] "Build payroll" is a black filled button.
  - [x] After building, while any sheet is not submitted, the main button is "Approve anyway", with the line "Approve after both QCs submit their sheets, or give a reason." It asks for a reason, which is stored (B-167 criteria).

### B-291 (R4-20) Families: search and a family page (read only)
- Source: PM PM4-03 (part 1; reviewer's P0, judged P1: a new screen, not a broken one). Priority P1. Size M. Status: **todo**. Depends on Q4-13 for contact details (until then none are shown).
- Files: new `app/lib/features/office/families_screen.dart`, a new RPC `office_family(p_family_id)` and `office_family_search(p_query)`, office repositories, demo data, a check file.
- Acceptance:
  - [ ] Coordinator and Admin: **Families** (profile menu or a Requests tile) searches by parent or learner name and opens a family page.
  - [ ] The family page shows each learner's team, class times (family time and PKT), status, makeup credits and time changes left; billing state (paid, overdue with the grace date, held, cancelling with the end date); notices, open requests and complaints; consents; and "Open chat" per learner. No phone or email.
  - [ ] SQL: only office roles can call the RPCs (access probe). Demo works; fits 360 x 780.

### B-292 (R4-21) Family page actions: book a makeup, message the family
- Source: PM PM4-03 (part 2). Priority P1. Size S. Depends on R4-20. Status: **todo**.
- Acceptance:
  - [ ] On the family page, **Book makeup** opens the existing makeup booking for that learner; **Message** opens the learner's chat. Both work in demo and against Supabase.

### B-293 (R4-22) A family can change its home time zone
- Source: PM PM4-04 (extends B-056, B-119); needs R4-2. Priority P1. Size M. Status: **todo**. The currency question is Q4-7.
- Acceptance:
  - [ ] Parent › Account › Your details › **Home time zone**: a change asks "Keep classes at {local time} in {new zone}?" and shows the new PKT time; if the team has no free slot at that time it becomes a request to the Coordinator.
  - [ ] SQL: patterns store the family's zone, not the shift's (B-056); clock changes keep the local time.
  - [ ] When the phone's zone differs from home, Today shows "Home time: 6:00 PM London (you are in Lahore: 11:00 PM)".

### B-294 (R4-23) Credits and goodwill refunds from the family page
- Source: PM PM4-12. Priority P1. Size M. Status: **todo, needs the owner (Q4-12)**. Depends on R4-20.
- Acceptance:
  - [ ] Family page: **Give a credit** (classes, or an amount off the next invoice) and **Refund** (up to the last payment, with a reason), within the limits the owner sets; both stored, shown in payments and on the parent's Billing card, and audited with who and why.

### B-295 (R4-24) The team is told when a learner's classes pause, resume or end
- Source: PM PM4-06. Priority P1. Size S. Status: **todo**. The seat-release rule is Q4-4.
- Acceptance:
  - [ ] SQL: `pause_family`, `resume_family` and the end of a cancelled subscription notify the learner's Teacher and QC: "Aisha's classes are paused from {date}.", "… resume on {date}.", "… end on {date}." No payment detail.
  - [ ] Parent › Today while paused for non-payment: "Classes are paused: the payment failed. Update your card." in place of "No classes today".

### B-296 (R4-25) A parent can report a concern from Account
- Source: PM PM4-08 (extends B-026). Priority P1 (safeguarding). Size S. Status: **todo**.
- Acceptance:
  - [ ] Parent › Account has a "Report a concern" card that opens the B-026 form with no learner chosen and a picker of the family's learners; sending says "Sent to the safeguarding lead". Fits 360 x 780.

### B-297 (R4-26) One adult only: flag and alert
- Source: PM PM4-10. Priority P1 (safeguarding). Size S. Status: **todo**. What happens next is Q4-1.
- Acceptance:
  - [ ] When a class has been live 5 minutes with only one of the Teacher or QC checked in, the QC card, the Teacher card and the monitor show "One adult only"; the Coordinator gets one alert; the case is logged for the safeguarding lead.

### B-298 (R4-27) Consent withdrawn: what stops
- Source: PM PM4-14. Priority P1. Size S. Status: **todo, needs the owner (Q4-5)**.
- Acceptance:
  - [ ] Withdrawing "Terms, privacy and use of details" for a learner does what the owner decides (classes stop at once, at month end, or after the Admin's call), and the team is told in neutral words.

### B-299 (R4-28) Office accounts sign in with two factors
- Source: CODE F-37 (code #507); PM checklist design #764, #765. Priority P1. Size M. Status: **verified, part 1 (code, tests and DB check; live check R5.7); recovery codes are B-401** (QA R5 verify, 2026-12-26) (was: **done (part 1; recovery codes are B-401)**) (Supabase TOTP has no cost). Part 1 done in R5-7 (`dev_prompts/R5-7.md`); recovery codes are B-401.
- Acceptance:
  - [ ] Admin and Coordinator must set up an authenticator app at their next sign-in and enter a code at each sign-in; recovery codes are shown once.
  - [ ] SQL: `private.is_office()` also needs `aal2` once the switch `office_mfa_required` is on (default on in live, off in demo).

### B-300 (R4-29) Play alarm permission policy
- Source: TECH 7.1. Priority P1 (Play review). Size S. Status: **todo**. The Play Console declarations are the owner's.
- Acceptance:
  - [ ] `USE_EXACT_ALARM` is removed; `SCHEDULE_EXACT_ALARM` stays; an "Allow alarms" step opens the system page when exact alarms are not allowed, and alarms fall back to inexact timing with a note.

### B-301 (R4-30) Failure alerts
- Source: TECH 8.2, A1 (check part) (#614, #615, #701 to #703, #714, #715, #721). Priority P1. Size M. Status: **verified** (QA R5 verify, 2026-12-26; `qa_verify_r5.md`) (was: **done**) (Developer A, 2026-12-26, in R5-3; see dev_log). Scheduled in R5-3 (`dev_prompts/R5-3.md`).
- Acceptance:
  - [x] Each webhook and push catch logs one JSON line `{fn, event_id, status, error}`.
  - [x] A job every 15 minutes notifies Admins once per problem about failed cron runs, push calls with status 400 or more in the last hour, notifications unpushed for over 10 minutes, more than 20 failed sign-ins in 15 minutes, and any `@rattil.demo` account (SQL check).

### Later rounds: P2

### B-302 (R4-31) Waiting for the QC: Join shows the real state on Home and Today
- Source: PM PM4-16 (extends B-129); UI Parent › Today (design #260, P2 rows), Learner › Today (design #387). Priority P2. Size M. Status: **verified** (QA R5 verify, 2026-12-26; `qa_verify_r5.md`) (was: **done**) (R5-6). Pairs with B-129. Scheduled in R5-6 (`dev_prompts/R5-6.md`).
- Files: `app/lib/shared/join_class.dart`, `app/lib/shared/today_classes_list.dart`, `app/lib/shared/next_class_card.dart`, `app/lib/shared/home_front.dart`.
- Acceptance:
  - [x] While waiting for the QC: a disabled button "Waiting for the QC" with "Opens when the QC starts the class." under it; it turns into a black "Join class" by itself when the class starts. Home and Today show the same state (a test compares them).
  - [x] Only the live or next class has the black button; later ones are tonal.
  - [x] The learner's waiting dialog says "Not started yet" / "Your class starts soon. The Join class button works as soon as your QC opens the class."

### B-303 (R4-32) Per-child progress and monthly reports for parents
- Source: PM PM4-17 (extends B-149). Priority P2. Size M. Status: **todo**. Timing is Q4-9.
- Acceptance:
  - [ ] Parent › Reports › a child opens the same Progress page the learner sees (journey, level, "Up to", stars, last weekly, assessment).
  - [ ] A **Monthly** switch lists the built monthly reports with a PDF.

### B-304 (R4-33) Reports load in pages; homework checks are scoped
- Source: CODE F-16 (code #158, #160, #431, #449); UI Parent › Reports (paging, month headings). Priority P2. Size M. Status: **done** (QA-R5-09 fixed, Developer, 2026-12-27; see dev_log) (was: **todo**, reopened by QA R5 verify, 2026-12-26) (R5-8). The child chips are B-149. Scheduled in R5-8 (`dev_prompts/R5-8.md`).
- QA R5 verify: reopened with R5-8, QA-R5-09 (a report at the same start time as the last row of a page is skipped). See R5-8.
- Acceptance:
  - [ ] `recent()` pages by `starts_at` with "Show older"; the list has month headings ("December 2026").
  - [ ] `checks()` asks only for the classes on screen; the QC's "last homework" has its own one-row query.

### B-305 (R4-34) Parent Account is shorter
- Source: UI Parent › Account (design #132, #133, #143, #604; P2 and P3 rows). Priority P2. Size M. Status: **todo**. Removing Donate and Scholars from Account waits for Q4-22.
- Acceptance:
  - [ ] Order: Billing, Learners, Complaints, Notices, then one "Privacy and data" card that opens Consents, Copy my data and Delete account.
  - [ ] Learner actions are list rows with icons: "Change class time" (subtitle "2 changes left this month"), "Cancel a class", "Raise a complaint".
  - [ ] "Withdraw" is a small red text button; the "Login for Aisha" dialog uses the UI review's copy.

### B-306 (R4-35) Complaint page: one main action; family words
- Source: UI QC › Inbox, Parent › Account, Coordinator › Complaints, Admin › Overview (design #253, #261, #384). Priority P2. Size S. Status: **verified** (QA R5 verify, 2026-12-26; `qa_verify_r5.md`) (was: **done**) (Developer A, 2026-12-26, in R5-5; see dev_log). Scheduled in R5-5 (`dev_prompts/R5-5.md`).
- Files: `app/lib/shared/complaints_screen.dart`.
- Acceptance:
  - [x] One black main button for the next step ("Acknowledge" when new, then "Reply"); under it one left-aligned row of text buttons "Note", "Escalate", "Resolve"; for the Coordinator "Escalate to Admin".
  - [x] Parents see "With a senior team member" in place of "Escalated", and no "With …" owner or "Due in …" pill. Admin's first tab is "Escalated".

### B-307 (R4-36) Chat header names who is in it; learner titles
- Source: UI Parent › Messages (design #796), Learner › Timetable, Learner › Messages. Priority P2. Size S. Status: **todo**.
- Acceptance:
  - [ ] Chat app bar subtitle: "With Ustadha Amina (Teacher) and Sana (QC)".
  - [ ] Learner Timetable card and sheet title "Noorani Qaida", subtitle "with Ustadha Amina"; the learner's only chat row is "My Teacher and QC", and with one chat it opens straight away.

### B-308 (R4-37) Safeguarding band on Admin Overview only
- Source: UI X-5 (design #3, #25). Priority P2. Size S. Status: **todo**.
- Acceptance:
  - [ ] The band shows only on Admin › Overview, as the first glass card row "Safeguarding: no open concerns" (or "Safeguarding: 2 open concerns" with the number in red), with a chevron; it is gone from other tabs.

### B-309 (R4-38) One card gutter and named spacing
- Source: UI X-6, G-10 (design #1, #3, #27, #40, #565, #979). Priority P2. Size M. Status: **todo**.
- Acceptance:
  - [ ] `RattilSpace { xs 4, s 8, m 12, l 16, xl 24 }` in `theme.dart`; the eight screens listed in X-6 line their cards up with the 16 px headings (`GutterList` or no extra margin).

### B-310 (R4-39) One empty-state widget
- Source: UI X-7 (design #20, #334, #894). Priority P2. Size S. Status: **todo**.
- Acceptance:
  - [ ] `EmptyState(icon, title, hint)` in `shared/async_view.dart` is used by every empty list, with the X-7 table's copy.

### B-311 (R4-40) One destructive button style
- Source: UI X-8 (design #37, #84). Priority P2. Size S. Status: **verified** (QA R5 verify, 2026-12-26; `qa_verify_r5.md`) (was: **done**) (R5-4, Developer B, 2026-12-26). Scheduled in R5-4 (`dev_prompts/R5-4.md`).
- Acceptance:
  - [x] `confirmDialog`/`showTextDialog` take `destructive: true` (red filled confirm), used for Delete account, Withdraw consent, End employment and Cancel a class; Delete stays disabled until "DELETE" is typed.

### B-312 (R4-41) Dates in lists use one format
- Source: UI X-11 (design #393, #394). Priority P2. Size S. Status: **verified** (QA R5 verify of R5-1 and R5-2, 2026-12-27; `qa_verify_r5.md`; QA-R5-13 (P3) left) (was: **done**) (R5-2, Developer B, 2026-12-26). Scheduled in R5-2 (`dev_prompts/R5-2.md`).
- Acceptance:
  - [x] QC and Admin report rows always read "Thu 24 Dec, 4:00 PM"; "Today" and "Yesterday" appear only as section headings.

### B-313 (R4-42) Plain error messages, chosen by error code
- Source: UI X-13 (design #304, #314, #324); CODE F-40 (code #38, #84, #155). Priority P2. Size S. Status: **verified** (QA R5 verify, 2026-12-26; `qa_verify_r5.md`); QA-R5-05 (P3) left, now **done** (Developer, 2026-12-27) (was: **done**) (R5-4, Developer B, 2026-12-26). Scheduled in R5-4 (`dev_prompts/R5-4.md`).
- Acceptance:
  - [x] One `userMessage(Object e)` maps `42501`, `23505`/`23P01` and `22023`, and otherwise returns `friendlyError`; it never shows "No element", "Bad state" or a Postgres internal; `LoadError` adds "If this keeps happening, tell the academy."; `requests_screen.dart` matches `e.code`, not text.

### B-314 (R4-43) Teacher remarks name the class; "Remarks due" counts every missing remark
- Source: UI Teacher › Today › Remarks and Teacher › Today (P2 rows). Priority P2. Size S. Status: **todo**.
- Acceptance:
  - [ ] The Remarks page title is "Remarks · Yusuf" with "Thu 24 Dec, 4:45 PM · Nazra" under it; the note about the family moves under "Last time".
  - [ ] "Remarks due N" and "Still to do" count every class without remarks, newest first.

### B-315 (R4-44) QC Reports: one "Write" pill; weekly heading fits
- Source: UI QC › Reports (P2, P3). Priority P2. Size S. Status: **verified** (QA R5 verify of R5-1 and R5-2, 2026-12-27; `qa_verify_r5.md`) (was: **done**) (R5-2, Developer B, 2026-12-26). Scheduled in R5-2 (`dev_prompts/R5-2.md`).
- Acceptance:
  - [x] Daily and Weekly use one small black "Write" pill; the Last week / This week switch sits on its own line under "Week of …".

### B-316 (R4-45) Coordinator class card opens a class sheet
- Source: UI Coordinator › Classes (design #262). Priority P2. Size M. Status: **todo**.
- Acceptance:
  - [ ] Tapping a monitor card opens a sheet with times, people and facts, plus "Message Sana (QC)" and, while live, "Observe".

### B-317 (R4-46) Coordinator times say whose time; tiles fit at large text
- Source: UI Coordinator › Classes (P2 rows). Priority P2. Size S. Status: **verified** (QA R5 verify of R5-1 and R5-2, 2026-12-27; `qa_verify_r5.md`; QA-R5-14 (P3) left) (was: **done**) (R5-2, Developer B, 2026-12-26; the card keeps "8:05 PM UK · 1:05 AM PKT" as the R5-2 prompt says: each time names its place). Scheduled in R5-2 (`dev_prompts/R5-2.md`).
- Acceptance:
  - [x] The first time on a card names its place ("8:05 PM your time · 1:05 AM PKT") to match the time menu; tile labels "Classes", "Live", "Late", "Done" break only between words at 1.3x.

### B-318 (R4-47) Admin Staff small fixes
- Source: UI Admin › Staff (P2, P3 rows), G-11 (design #247); Q-17 (US dollars). Priority P2. Size S. Status: **todo**.
- Acceptance:
  - [ ] New team: when no Teacher is free, the message "Every Teacher is already in a team. Invite a Teacher first, or move one out of their team." shows first and Create is disabled.
  - [ ] Staff rows show "US$250.00 a month" only; the selected Teacher shows the name only; the Invite salary field has the prefix "US$"; above "Send invite": "They get an email with a link to set their password."

### B-319 (R4-48) Number keyboard and checks in text dialogs
- Source: UI G-1 (design #288, #303). Priority P2. Size S. Status: **todo**.
- Acceptance:
  - [ ] `showTextDialog` takes `keyboardType` and `validator`; the learner PIN uses the number keyboard and shows "Use 6 to 12 digits." (or the R4-57 rule) under the field; Save is disabled until it matches.

### B-320 (R4-49) Drafts and a leave check for QC reports and complaint replies
- Source: UI G-2 (design #285, #322, #611, #664). Priority P2. Size M. Status: **todo**.
- Acceptance:
  - [ ] Daily report, Weekly report, complaint Reply and Note keep a draft (the `RemarksDrafts` pattern); Back with changes asks "Leave this report?" / "Your changes are kept on this phone until you send." / "Keep writing" / "Leave".

### B-321 (R4-50) Offline is said, and only real offline uses the phone's copy
- Source: UI G-3 (design #336, #652, #654); CODE F-14 (code #76, #141, #182, #789); TECH 2.1 (#452). Priority P2. Size M. Status: **todo**.
- Acceptance:
  - [ ] `ClassesRepository.between` falls back to the SQLite copy only on no connection or a timeout, and rethrows other errors; it returns whether the list came from the copy.
  - [ ] Today and Timetable then show "Offline · last updated 10:42 PM"; every role tab shows "Offline. Showing what was saved on this phone." until the next good refresh (test with a server that throws `SocketException`).

### B-322 (R4-51) Stars are read as one sentence
- Source: UI G-4 (design #541, #550). Priority P2. Size S. Status: **todo**.
- Acceptance:
  - [ ] Each star row is announced as one label, e.g. "Reading: 4 of 5, Good" (semantics test).

### B-323 (R4-52) The QC's report calls them the Teacher's remarks
- Source: UI G-6 (design #382). Priority P2. Size S. Status: **todo**.
- Acceptance:
  - [ ] QC daily report: heading "Teacher's remarks"; empty "The Teacher has not written remarks for this class yet."; dialog "The family sees the Teacher's remarks in the report. Ask for them, or send without them."

### B-324 (R4-53) Accessibility checks in the walk test
- Source: UI G-15 (design #547, #972, #989, #990); TECH #786. Priority P2. Size S. Status: **todo**.
- Acceptance:
  - [ ] `learning_walk_test.dart` checks `androidTapTargetGuideline`, `labeledTapTargetGuideline` and `textContrastGuideline` on every tab of every role at 360 px, with a skip list of known failures recorded in the test.

### B-325 (R4-54) The cancel rule comes from Settings; the demo follows it
- Source: CODE F-08, F-09 (code #8, #177). Priority P2. Size S. Status: **todo**.
- Acceptance:
  - [ ] `cancelRulesProvider` reads `cancel_notice_hours` and `makeup_credits_per_month`; the class sheet, Account and `cancelOneClass` use it; the `cancelNoticeHours` constant is gone.
  - [ ] The demo gives a makeup only with enough notice and under the monthly cap per learner (test).

### B-326 (R4-55) Sign-out always clears the phone; an expired session signs out
- Source: CODE F-11, F-43 (code #76, #187, #517). Priority P2. Size S. Status: **verified** (QA R5 verify, 2026-12-26; `qa_verify_r5.md`); phone R5.12 (was: **done**) (R5-12). Scheduled in R5-12 (`dev_prompts/R5-12.md`).
- Acceptance:
  - [ ] Sign-out clears the local database, report drafts and the session even when the server call fails offline (test with a throwing auth client).
  - [ ] A `signedOut` auth event for a live session returns to the Welcome screen.

### B-327 (R4-56) Global error handlers, ready for crash reports
- Source: CODE F-13 (code #88, #89, #337, #895, #896); TECH 8.1 (handlers part). Priority P2. Size S. Status: **verified** (QA R5 verify, 2026-12-26; `qa_verify_r5.md`) (was: **done**) (R5-12; handlers only). The crash tool is Q4-26. Scheduled in R5-12 (`dev_prompts/R5-12.md`).
- Acceptance:
  - [ ] `FlutterError.onError` and `PlatformDispatcher.instance.onError` call one `reportError(e, st)` (a stub that logs in debug), set in `main()`.

### B-328 (R4-57) Learner PIN: 8 digits for new PINs and a lockout
- Source: CODE F-29 (code #506, #509); TECH 6.3; PM design #763, #769. Priority P2 (children's accounts). Size M. Status: **todo**.
- Acceptance:
  - [ ] New PINs need 8 to 12 digits (form and `learner-login` function).
  - [ ] After 5 wrong PINs a learner username is locked for 15 minutes (server counter) and the parent is told; existing 6-digit PINs still work.

### B-329 (R4-58) Learner view filters by learner id
- Source: CODE F-15. Priority P2. Size S. Status: **todo**.
- Acceptance:
  - [ ] `LearnerFocus` holds the learner id and name; classes, reports, chat and QC lists filter on the id (test with two learners of the same name).

### B-330 (R4-59) Polling pauses in the background
- Source: TECH 2.2; CODE F-17 (part). Priority P2. Size S. Status: **todo**.
- Acceptance:
  - [ ] The Today, JoinClass and live-tick timers stop on `AppLifecycleState.paused` and refetch on `resumed` (test).

### B-331 (R4-60) One shift-board request for Teacher and QC Today
- Source: CODE F-17 (code #428, #207); TECH #643. Priority P2. Size M. Status: **todo**.
- Acceptance:
  - [ ] RPC `my_shift_board(p_from, p_to)` returns each class with accepted time, check-ins, link state and the remarks and report flags; Teacher and QC Today use one provider keyed by shift (one request per refresh).

### B-332 (R4-61) Realtime ticks are coalesced
- Source: CODE F-18; TECH 3.3 (#644). Priority P2. Size S. Status: **todo**.
- Acceptance:
  - [ ] Ticks within 3 seconds become one refresh; one Realtime channel per table is shared (test).

### B-333 (R4-62) Homework done notices once a day
- Source: CODE F-20 (code #575). Priority P2. Size S. Status: **todo**.
- Acceptance:
  - [ ] SQL: toggling "I've done it" / "Undo" ten times sends the notices once in 24 hours, and the first `done_at` is kept.

### B-334 (R4-63) Former staff lose the family chat
- Source: CODE F-21 (code #541). Priority P2 (safeguarding). Size S. Status: **todo**.
- Acceptance:
  - [ ] SQL: after a learner moves team, the old Teacher and QC cannot read or post in the learner's chat; the new team can; reports keep the wider rule.

### B-335 (R4-64) The Requests inbox follows the complaint rules and logs events
- Source: CODE F-22 (code #23, #484). Priority P2. Size S. Status: **todo**.
- Acceptance:
  - [ ] Escalate and Resolve in the Requests inbox go through `request_action` with a required note; `handle_request` refuses complaints and writes a `request_events` row for other types; an empty reply is refused.

### B-336 (R4-65) The monitor and the scorecard credit the people who ran each class
- Source: CODE F-28. Priority P2. Size S. Status: **todo**.
- Acceptance:
  - [ ] SQL: `class_monitor` and `qc_scorecard` use the per-class Teacher and QC; after a staff change, last week's late starts stay with the old QC.

### B-337 (R4-66) Reading a safeguarding concern is logged
- Source: CODE F-36 (code #500). Priority P2. Size S. Status: **todo**. Pairs with B-027.
- Acceptance:
  - [ ] SQL: concerns are read only through RPCs that write an `audit_log` row (`action = 'read'`); the direct select policy is gone.

### B-338 (R4-67) Old app versions are asked to update
- Source: CODE F-38; TECH A5 (#861, #866, #899). Priority P2. Size S. Status: **todo**.
- Acceptance:
  - [ ] `app_settings.min_app_version`; an older app shows a blocking "Please update Rattil" page with the store link (test).

### B-339 (R4-68) Database housekeeping
- Source: CODE F-42 (code #414, #416); TECH 5.2, 5.3, 5.4. Priority P2. Size S. Status: **todo**.
- Acceptance:
  - [ ] Migration: drop `class_sessions_enrollment_id_starts_at_idx`; add a partial index on `class_sessions (starts_at) where status in ('scheduled','live')`; daily jobs delete `cron.job_run_details` older than 7 days, read notifications older than 90 days, and anonymous users with no gifts after 30 days (SQL check).

### B-340 (R4-69) Every server call has a deadline
- Source: CODE code #90; TECH A6 (#681, #788). Priority P2. Size S. Status: **todo**.
- Acceptance:
  - [ ] `Supabase.initialize` gets an HTTP client with a 20 s timeout; loading states always end with an error and Retry (test with a server that never answers).

### B-341 (R4-70) Chat loads the last 100 messages
- Source: TECH 2.3 (#461, #639). Priority P2. Size M. Status: **todo**.
- Acceptance:
  - [ ] The chat stream is limited to 100 messages with "Load older"; only new rows are written to the phone's copy.

### B-342 (R4-71) The APK size is measured in CI
- Source: TECH 4 (#231). Priority P2. Size S. Status: **todo**.
- Acceptance:
  - [ ] CI runs `--analyze-size` and keeps the JSON as an artifact; the size is recorded in `docs/RELEASE.md` (target under 22 MB arm64).

### B-343 (R4-72) Auth settings and function versions as code
- Source: TECH 5.5, 1.3 (#226, #227, #853, #855). Priority P2. Size S. Status: **todo**.
- Acceptance:
  - [ ] `supabase/config.toml` holds the auth settings (password length, rate limits, redirect URLs, SMTP placeholders, CAPTCHA off); `supabase/functions` has a `deno.json` and lock; CI pins Deno and Postgres versions.

### B-344 (R4-73) Supply-chain checks in CI
- Source: TECH A7 (#233, #235, #603, #606, #613, #830, #838). Priority P2. Size S. Status: **todo**.
- Acceptance:
  - [ ] `.github/dependabot.yml` (pub, actions, gradle; weekly, grouped; `stripe` held at 17.7.0); an `osv-scanner` step on `app/pubspec.lock`; actions pinned to commit SHAs with the tag as a comment.

### B-345 (R4-74) Incident runbook
- Source: TECH A8. Priority P2. Size M. Status: **todo** (the owner fills in names and contacts).
- Acceptance:
  - [ ] `docs/team/runbook.md`: who leads, severity levels, pausing payments and modules, rotating each secret, restoring a backup, the 72-hour breach report, vendor contacts.

### B-346 (R4-75) End-to-end test against the local backend
- Source: TECH A10 (#776). Priority P2. Size M. Status: **todo**.
- Acceptance:
  - [ ] One `integration_test` run against the local Postgres with the demo people: Parent signs in → Today → Join; QC → Start class → report; the Parent sees the report.

### B-347 (R4-76) Threat model
- Source: TECH A11 (document part) (#601). Priority P2. Size S. Status: **todo**. The external test is the owner's.
- Acceptance:
  - [ ] `docs/team/threat_model.md` covers learner logins, guest sign-ins, webhooks, service-role functions and safeguarding data, on one page.

### B-348 (R4-77) iPhone readiness without an Apple account
- Source: TECH 7.4 (rest). Priority P2. Size M. Status: **todo**. B-273 is the URL scheme.
- Acceptance:
  - [ ] `Info.plist`: `UIBackgroundModes` (`remote-notification`, `audio`), portrait only; `FirebaseOptions` has iOS values (`iosBundleId`, its own app id) from defines.

### B-349 (R4-78) Payment failed shows on Home and Today
- Source: PM PM4-18; design #840. Priority P2. Size S. Status: **todo**.
- Acceptance:
  - [ ] While overdue, Home and Today show "Payment failed. Update your card by {date} to keep classes."; the Billing card puts **Update card** first and gives the reason in plain words.

### B-350 (R4-79) "Your data" says only what is true
- Source: PM PM4-19; design #783 (part). Priority P2. Size S. Status: **todo**.
- Acceptance:
  - [ ] The recordings line shows only when recordings are on (B-008 setting), not when the module is on.

### B-351 (R4-80) A third time change goes to the Coordinator
- Source: PM PM4-20. Priority P2. Size S. Status: **todo, needs the owner (Q4-6)**.
- Acceptance:
  - [ ] With 0 changes left, "Ask the Coordinator" sends a request with the wanted slot; the Coordinator approves or declines.

### B-352 (R4-81) "I'm on it" for late-class alerts
- Source: PM PM4-21. Priority P2. Size S. Status: **todo**.
- Acceptance:
  - [ ] A Coordinator can take a late-class alert; the others see "Nadia is on it" and get no second alert for that class.

### B-353 (R4-82) Coordinators on payroll
- Source: PM PM4-23 (Q-18 decided). Priority P2. Size M. Status: **todo**.
- Acceptance:
  - [ ] Coordinators have a monthly salary, a payroll line and My pay, like Teachers and QCs.

### B-354 (R4-83) Complaint and Change time from the class
- Source: PM PM4-24. Priority P2. Size S. Status: **todo**.
- Acceptance:
  - [ ] Parent › Timetable class sheet and Today card offer "Raise a complaint" and "Change class time" for that learner.

### B-355 (R4-84) Weekly reports that stop are seen
- Source: PM PM4-26 (part). Priority P2. Size S. Status: **todo**.
- Acceptance:
  - [ ] The monitor and the QC's Reports tab list learners with no weekly report for over 8 days.

### B-356 (R4-85) "Your first steps" for new families
- Source: PM design #233. Priority P2. Size S. Status: **todo**.
- Acceptance:
  - [ ] Until the first report is sent, Parent Today shows ticks for Details sent, Team chosen, Pay to start, Assessment class {date}, First report.

### B-357 (R4-86) Ask for notifications at a useful moment
- Source: PM design #238, #427. Priority P2. Size S. Status: **todo**.
- Acceptance:
  - [ ] Parents are asked after "Save and send to a coordinator", with "Allow notifications so we can tell you when your team is ready"; staff at the first sign-in; a refused person sees "Turn on notifications" in the bell screen.

### B-358 (R4-87) Onboarding draft kept on the phone
- Source: PM design #241. Priority P2. Size S. Status: **todo**.
- Acceptance:
  - [ ] The onboarding step, country and learners are saved after each change and restored on reopen; cleared on submit or sign-out.

### B-359 (R4-88) Help pages for families and staff
- Source: PM design #402, #403, #422, #243. Priority P2. Size M. Status: **todo** (we draft, Q-42; no religious text).
- Acceptance:
  - [ ] Account › Help (families) and profile › Help (staff) with search and the task articles listed in the product review; "Questions?" on each onboarding step.

### B-360 (R4-89) "Contact the academy"
- Source: PM design #407. Priority P2. Size S. Status: **todo**.
- Acceptance:
  - [ ] Parent › Account › Contact the academy (Billing, Classes, Something else) creates a request routed per Q-30, with the reply time.

### B-361 (R4-90) Parents rate a class
- Source: PM design #420. Priority P2. Size M. Status: **todo** (for the QC's follow-up only until Q4-17).
- Acceptance:
  - [ ] After a sent report: "How was today's class?" (1 to 5, optional note); 1 or 2 opens a request to the QC.

### B-362 (R4-91) Notification settings per type
- Source: PM design #428, #430. Priority P2. Size M. Status: **todo**.
- Acceptance:
  - [ ] profile › Notifications: on/off per type; billing, legal notices and safeguarding are "Always on"; `private.notify` skips pushes that are off and keeps the in-app row.

### B-363 (R4-92) Quiet hours for staff pushes
- Source: PM design #431. Priority P2. Size S. Status: **todo**.
- Acceptance:
  - [ ] Default 9 AM to 5 PM PKT, changeable; non-urgent pushes wait; class-now alerts never wait.

### B-364 (R4-93) Chat pushes carry no message text
- Source: PM design #437. Priority P2 (child privacy on lock screens). Size S. Status: **todo**.
- Acceptance:
  - [ ] SQL: a chat push body is "New message about {learner}", with no message text.

### B-365 (R4-94) Re-check the password before destructive actions
- Source: PM design #787. Priority P2. Size S. Status: **todo**.
- Acceptance:
  - [ ] Delete account, End employment, Change role and Save prices ask for the account password first.

### B-366 (R4-95) Change plan as a request
- Source: PM design #857. Priority P2. Size S. Status: **todo, needs the owner (Q4-10)**.
- Acceptance:
  - [ ] Account › learner › Change plan (class length, teacher gender) shows the new monthly price and sends a request to the Coordinator.

### B-367 (R4-96) Admin sees "Not sent" on QC reports
- Source: UI Admin › Reports (P2). Priority P2. Size S. Status: **todo, needs the owner (Q4-15)**.
- Acceptance:
  - [ ] For the Admin, unsent reports show a neutral "Not sent" pill and no Write action (if the owner says the Admin may not write them).

### B-368 (R4-97) One name for the first star
- Source: UI X-10 (design #382). Priority P2. Size S. Status: **todo, needs the owner (Q4-20)**.
- Acceptance:
  - [ ] The owner's word is used in reports, PDFs, the QC form, Learner Today and Progress.

### Later rounds: P3

### B-369 (R4-98) Small copy fixes on the family side
- Source: UI G-14, G-16, Parent › Home, Today, Timetable and Reports P3 rows, Learner › Today, Homework, Progress P3 rows. Priority P3. Size S. Status: **todo**.
- Acceptance:
  - [ ] "Classes" tile title; "+2 more today" is a button to Classes › Today; Join labels do not wrap at 1.3x; "Times are UK time."; no "Lesson: Lesson…"; no own name in the learner's report rows; "marked by the family"; the QC explained once ("The QC starts each class and writes the daily report."); the Timetable sheet's Cancel is red text; the Reports switch label scales down rather than wrap.

### B-370 (R4-99) Theme polish: drag handles, motion, high contrast, number columns
- Source: UI G-5, G-7, G-8 (design #61, #98, #353, #357, #553, #554, #877, #891, #893). Priority P3. Size S. Status: **todo**.
- Acceptance:
  - [ ] Sheets show a drag handle from the theme; motion is 200 ms and none with "Remove animations"; glass is solid with high contrast; number cells use tabular figures.

### B-371 (R4-100) Loading placeholders
- Source: UI G-12 (design #328). Priority P3. Size S. Status: **todo**.
- Acceptance:
  - [ ] List screens show three grey placeholder cards while loading instead of a centred spinner.

### B-372 (R4-101) QC Start class sheet copy
- Source: UI G-9 (design #297), QC › Today P3. Priority P3. Size S. Status: **todo**.
- Acceptance:
  - [ ] The link field has the helper "Like meet.google.com/abc-defg-hij"; buttons read "Open Meet app" and "Open in Chrome".

### B-373 (R4-102) Teacher Students and timetable sheet polish
- Source: UI Teacher › Students, header and Timetable P3 rows; PM PM4-32 (part). Priority P3. Size S. Status: **todo**.
- Acceptance:
  - [ ] Student names in `titleMedium`; a live class shows "Now: Fri 8:05 PM"; the title is "Ustadha Amina" (team in the menu); the class sheet adds "Remarks" and "Message family".

### B-374 (R4-103) Notification rows in glass
- Source: UI Parent › Notifications (P3). Priority P3. Size S. Status: **todo**.
- Acceptance:
  - [ ] Glass rows with the time under the body.

### B-375 (R4-104) Coordinator polish
- Source: UI Coordinator › Allotment and Requests (P3). Priority P3. Size S. Status: **todo**.
- Acceptance:
  - [ ] "Hold team" with its line above it; chevrons on the Requests tiles; no gap in the makeup card.

### B-376 (R4-105) Code tidy: deep links, mounted checks, split the admin file
- Source: CODE F-31, F-25 (rest), F-39 (code #47, #107, #108, #890); PM design #761. Priority P3. Size S. Status: **todo**.
- Acceptance:
  - [ ] A bad `/login/<x>` link opens the Parent sign-in; a signed-out deep link returns to its target after sign-in; `mounted` checks after awaits; `admin_screens.dart` split into four files with no behaviour change.

### B-377 (R4-106) Daily report minutes and local time
- Source: CODE F-23, F-24 (code #72, #84, #407). Priority P3. Size S. Status: **verified** (QA R5 verify, 2026-12-26; `qa_verify_r5.md`) (was: **done**) (Developer A, 2026-12-26, in R5-11). Scheduled in R5-11 (`dev_prompts/R5-11.md`).
- Acceptance:
  - [x] Empty minutes are sent as null; the form allows 1 to 180; the column checks 0 to 300; "Send after" uses the QC's time.

### B-378 (R4-107) Attendance marks in one call
- Source: CODE F-26 (code #96, #436). Priority P3. Size S. Status: **verified** (QA R5 verify of R5-1 and R5-2, 2026-12-27; `qa_verify_r5.md`) (was: **done**) (Developer A, 2026-12-26, in R5-1). Scheduled in R5-1 (`dev_prompts/R5-1.md`).
- Acceptance:
  - [x] RPC `record_class_attendance` saves the learner's and the Teacher's marks in one transaction.

### B-379 (R4-108) Onboarding is sent once; the phone number is checked
- Source: CODE F-27, F-33 (code #486, #946). Priority P3. Size S. Status: **todo**.
- Acceptance:
  - [ ] A retried submit with the same request id adds no learners; the phone matches `^\+?[0-9 ()-]{7,20}$` and is stored with the country code.

### B-380 (R4-109) Remarks saves don't overwrite each other
- Source: CODE F-32 (code #206). Priority P3. Size S. Status: **todo**.
- Acceptance:
  - [ ] A save with an old `updated_at` is refused with "Someone changed these remarks. Reload." and the form reloads.

### B-381 (R4-110) Small server fixes
- Source: CODE F-34, F-35, F-41, code #543. Priority P3. Size S. Status: **todo**. The text limits are B-402, in R5-11; the rest stays. Text limits done in R5-11 (B-402); the rest is left.
- Acceptance:
  - [ ] Makeup slots skip academy holidays and use the shift's weekday; Admin "Classes today" is the PKT shift; free text has length limits; permission denials are logged.

### B-382 (R4-111) Chat survives offline
- Source: CODE F-30 (code #87). Priority P3. Size S. Status: **verified** (QA R5 verify, 2026-12-26; `qa_verify_r5.md`); phone R5.12 (was: **done**) (R5-12). Scheduled in R5-12 (`dev_prompts/R5-12.md`).
- Acceptance:
  - [ ] `markRead` errors are caught; a participants error keeps the cached thread with the name "Academy".

### B-383 (R4-112) Secure storage for the session
- Source: CODE F-12 (code #883); TECH 2.5 judged it acceptable, so P3. Priority P3. Size S. Status: **todo**.
- Acceptance:
  - [ ] The Supabase session is kept with `flutter_secure_storage` (package approved by tech-stack).

### B-384 (R4-113) Phone cache housekeeping
- Source: TECH 2.4 (#453, #462, #470, #475). Priority P3. Size S. Status: **todo**.
- Acceptance:
  - [ ] drift has an upgrade step (drop and recreate); the three unused tables are gone; cached classes and messages older than 60 days are deleted at start.

### B-385 (R4-114) Faster start and CI tidy
- Source: TECH 3.2, 7.5, 7.6, 1.2, A2 (rest) (#832 to #834). Priority P3. Size S. Status: **todo**.
- Acceptance:
  - [ ] Firebase starts after the first frame; `cupertino_icons` is gone; CI test and build jobs run in parallel with a Gradle cache; the APK builds only on `main`, `workflow_dispatch` or app changes; the duplicate `pull_request` trigger and the duplicate desugaring line are gone.

### B-386 (R4-115) Docs and setup catch-up
- Source: TECH #236, #240, #245, #250, #651, #825, #848, #857, #954, #956, #965, #997, #819. Priority P3. Size S. Status: **todo**.
- Acceptance:
  - [ ] README "Checks" and "Build settings"; `.env.example` and `dart_defines.example.json`; `scripts/setup.sh`; a definition of done in `CHARTER.md`; `CHANGELOG.md`; staged rollout in `docs/RELEASE.md`; a flaky-tests list in `qa_report.md`.

### B-387 (R4-116) Version on screen, disk-full message, load and smoke scripts
- Source: TECH #868, #695, #652, #794. Priority P3. Size S. Status: **todo**.
- Acceptance:
  - [ ] The profile sheet shows the app version; a full disk during a Quran download says "Not enough space on this phone"; `supabase/tests/load_check.sql` and `scripts/smoke_live.sh` exist and are run by hand.

### B-388 (R4-117) Admin notice banner and "What's new"
- Source: PM design #414, #418. Priority P3. Size S. Status: **todo**.
- Acceptance:
  - [ ] Admin › Settings › Notice banner (on/off, text) shows on Home and Today for every role; a one-time "What's new" sheet of up to 3 lines after an update.

### B-389 (R4-118) Report a problem; card expiring notice
- Source: PM design #412, #423, #860. Priority P3. Size S. Status: **todo**.
- Acceptance:
  - [ ] profile › Report a problem (text, optional screenshot and app details) reaches the Admin as a request; a card expiring in 14 days gets a notice and a push with "Update card".

### B-390 (R4-119) Signed-in devices
- Source: PM design #766 to #768. Priority P3. Size S. Status: **todo**.
- Acceptance:
  - [ ] profile › Signed-in devices lists them, with "Sign out other devices".

### B-391 (R4-120) Admin numbers: renewals, cancellations, complaints by category
- Source: PM PM4-34, design #425. Priority P3. Size S. Status: **todo**.
- Acceptance:
  - [ ] Admin Overview shows renewals due and their amount, families cancelling this month, learners lost this month, and complaints this month by category.

### B-392 (R4-121) Breach notice template
- Source: PM design #800. Priority P3. Size S. Status: **todo** (the wording is the owner's and the lawyer's).
- Acceptance:
  - [ ] An Admin legal-notice template with four headings that can be sent to chosen families (B-018 notices).

### B-393 (R4-122) Reminders in 12-hour time; one reminder for siblings
- Source: PM design #432, #433. Priority P3. Size S. Status: **todo**.
- Acceptance:
  - [ ] Reminder titles use "6:00 PM" (Q-16); siblings in back-to-back slots get one reminder naming all of them.

### B-394 (R4-123) Old Meet links are offered as a new meeting
- Source: PM design #795 (extends B-009). Priority P3. Size S. Status: **todo** (after QA re-verifies B-009).
- Acceptance:
  - [ ] A saved link older than the Admin setting `meet_link_max_days` (default 30) is offered only as "Make a new meeting".

### B-395 (R4-124) Golden screenshots of five key screens
- Source: TECH #785. Priority P3. Size S. Status: **todo**.
- Acceptance:
  - [ ] Goldens for Parent Home, Teacher Today, QC Start class, Billing and Chat, run on Linux only.

### B-396 One Quran player: background recitation, phone controls and the player bar
- Source: the owner (2026-12-26): "Listening and reading feel like two separate things, and when I leave the screen while it recites I cannot stop it." Priority P1. Size M. Status: **verified (code and tests; phone check with the owner)** (QA R5-0, 2026-12-26; Developer A; phone steps in `phone_test_checklist.md`, R5.1).
- Acceptance:
  - [x] Recitation goes on when the app is left or the phone locks; the media notification (and lock screen, headset and Bluetooth buttons) shows the surah, "Ayah N" and the reciter, with Previous ayah, Play/Pause, Next ayah and Stop (✕), which ends it and removes the notification. Monochrome icons. (audio_service 0.18.19; `quran_media_session.dart`.)
  - [x] `QuranPlayerBar` (`lib/features/reader/quran_player_bar.dart`): surah · ayah, ⏯ and ✕, Style A; tapping it opens Read at the playing ayah. On every page of the spaces while a recitation is loaded, playing or paused; it steps aside while that surah's reader is in front.
  - [x] Listen is "Choose what to hear" (reciter and surah, with a help line); Play stays there and shows the bar.
  - [x] `test/quran_player_bar_test.dart`: the bar appears after start, ⏯ toggles, ✕ stops and hides, tapping opens Read at that ayah (alone and in the Quran space), fits 320x640 at 1.3x, the notification's buttons drive the player.
  - [ ] On a phone (Android and iPhone): leave the app and lock the phone while it recites; use the notification's buttons and a headset button.
  - Note: the phone-call pause is followed (B-408).

### Owner requests 2026-12-26 (Developer B)

### B-398 Dhikr voice counting keeps up with fast repetition
- Source: owner ("if I say SubhanAllah SubhanAllah SubhanAllah quickly it doesn't count"). Priority P2. Size M. Status: **verified (code and tests; phone check with the owner, R5.2)** (QA R5 verify, 2026-12-26) (was: **done**) (reopened by QA R5-0, 2026-12-26; fixed by Developer B in Round 5 Batch 1, QA-R5-02; see below).
- QA R5-0: reopened. A phrase said with a gap inside it counts twice: the level splits it at any dip of 110 ms or more into two bursts, and one word match within 4 s confirms both (the count is the larger of words and confirmed bursts). The same window counts other talk just after the dhikr. Repro: `flutter test test/qa_verify_r5_test.dart --plain-name B-398` (two fail): a slow "Subhaan ... Allah" (400 ms, a 300 ms gap, 400 ms) written once counts 2, not 1; 3 SubhanAllah then two short words of other talk half a second later count 5, not 3. Expected: a burst counts only when the words also grow (or the bursts confirmed by one match are capped, e.g. by the phrase's length in syllables), so bursts never outrun the words by more than the recogniser can lag. Everything else verified (code and tests: the 110 ms dip, 150 ms minimum, 6 s noise limit, 4 s window, max of words and bursts, partials, late finals, restarts, sounds-only). See docs/team/qa_verify_r5.md, QA-R5-02.
- Fix (R5 Batch 1, Developer B): a burst now counts only when the chosen phrase is written after it (within 4 s, or up to 300 ms before it ends), so talk after the last match is never confirmed; and `BurstCounter` joins the second half of a slow phrase (a pause of 250 to 600 ms that is at least 0.7 of the part before it) to the first, in both voice modes. Fast counting (dips of 110 ms) is unchanged. QA's two B-398 tests and all of `fast_dhikr_test.dart` pass.
- Acceptance:
  - [x] Counting by words also listens to the microphone level; a phrase ends at a pause or a clear dip (below the midpoint between the quiet level and the recent peak) of 110 ms; a phrase has at least 150 ms of voice; 6 s of voice with no break is room noise and is not counted.
  - [x] A burst counts only within 4 s of the recogniser hearing the chosen phrase; earlier bursts wait 4 s for a match, else are dropped. The count is the larger of word matches and confirmed bursts, so nothing counts twice.
  - [x] Partials rewritten shorter lose nothing; a late result from the session that just ended counts once; the word count carries over across restarts; the recogniser restarts at once (200 ms after a session that failed at once) and listens for up to 10 minutes.
  - [x] Sounds-only mode uses the same boundaries.
  - [x] `app/test/fast_dhikr_test.dart`: 33 at about 1.2, 2 and 3 a second count 33 exactly; 3 bursts written once count 3; a TV, talk and other words count 0; rewritten partials and late finals count once. `tasbeeh_test.dart` unchanged and passing.
  - [x] QA-R5-02: a slow "Subhaan ... Allah" (400 ms, 300 ms gap, 400 ms) written once counts 1; 3 SubhanAllah then two words of other talk 0.5 s later count 3 (`qa_verify_r5_test.dart`, B-398). A burst is confirmed only by a match written after it.
  - [ ] On a phone (Android and iPhone): 33 SubhanAllah and 34 Allahu Akbar said fast count right; a slow "Subhaan ... Allah" with a gap inside is not counted twice; the TV on counts nothing. Tune the 110 ms dip, 150 ms minimum and 4 s window if not.

### B-399 The Fajr photo alarm stands out
- Source: owner ("the Fajr alarm that stops only with the picture is good; make it highlighted"). Priority P2. Size S. Status: **verified** (QA R5-0, 2026-12-26; Developer B).
- Acceptance:
  - [x] Prayer › Times: a glass card right under the next prayer (Today view; after the view in Week and Ramadan): "Fajr alarm", "Wakes you until you take your wake-up photo", and "On · tomorrow 5:12 AM" when on, or a black "Set it up" pill when off. It opens the Fajr alarm screen. Monochrome; no yellow, amber, gold or orange.
  - [x] Companion home: "Fajr alarm · tomorrow 5:12 AM" under the next prayer when on; when off, a one-line hint that opens the alarm, with a close button remembered on the phone.
  - [x] `app/test/fajr_highlight_test.dart`: off and on, tap opens the alarm screen, home badge and hint, fits 320 x 640 at 1.3x.

### Round 4 changes to earlier items

| Item | Change in R4 | Source |
|---|---|---|
| B-023, B-024 | Still todo; first in line for R5 (Developer A), B-023 then B-024. The reviewer's P0 is kept at P1 (a missing feature, not a broken one). Add to B-024: the Billing card says "You pay {amount} now for the rest of {month}, then {monthly} from {date}" (design #858). | PM PM4-01; design #857, #858 |
| B-027 | Still todo; first in line for R5. Pairs with R4-66 (reads are logged). | PM PM4-13 |
| B-028 | Scheduled as R4-12 (Batch 5). | PM PM4-07 |
| B-029 | Still todo; follows R4-12 in R5. | PM PM4-07 |
| B-035 | Raised to "next"; add a same-night form: profile › **I can't make it** (tonight or dates, reason) goes to every Coordinator and marks the person's classes "Needs cover" on the monitor. Approved-leave pay waits for Q4-3. | PM PM4-11, PM4-02 |
| B-036 | Raised to "next"; the monitor's late card gets **Assign cover** (same gender rule, B-005; same checks, B-029). | PM PM4-02 |
| B-037 | Scheduled as R4-11 (Batch 4); the R4-11 criteria replace the old ones. | PM PM4-02, PM4-05 |
| B-039 | Add CODE F-10: a credit from a late-month cancel lasts at least `makeup_min_days` (default 14) days, in the family's month. | CODE F-10; PM PM4-28 |
| B-041, B-042 | Raised to P1: must be built and verified before 1 Feb 2027 (Ramadan about 8 Feb, Eid ul-Fitr about 9 Mar). The credit rule and the 2027 dates wait for Q4-2. | PM PM4-09 |
| B-043 | Must land before 28 Feb 2027 (14 days before the US change on 14 Mar). | PM PM4-31 |
| B-044 | Carried (P2). | PM PM4-29 |
| B-050 | Raised from P3 to P2; who marks a course complete is Q4-8. | PM PM4-27 |
| B-019 | Add to its criteria: one-click unsubscribe for non-legal mail, narrow-screen layout, a plain-text part, a dark-mode check, one action per email, sender name "Rattil Academy". | PM design #429, #440, #442 to #446, #841 |
| B-033 | Carried at P1 (design #782). | PM checklist |
| B-058 | Carried (design #798). | PM checklist |
| B-115, B-119 | B-119 also lets a parent edit a learner's name and level, and an email change is confirmed from the new address. | PM design #246, #760, #774 |
| B-129 | Its "Live now / Starts at" copy is done together with R4-31. | PM PM4-16 |
| B-148 | Carried (P1, Q-25 decided). | PM PM4-30 |
| B-149 | Child chips "All · Aisha · Yusuf · Maryam" stay here; paging is R4-33; per-child progress is R4-32. | UI Parent › Reports; PM PM4-17 |
| B-151 | Course-aware ratings too: no "Tajweed" stars for Noorani Qaida learners. | PM PM4-33 |
| B-167 | Closed by R4-19 when it is built. | UI Admin › Payroll |
| B-169 | The family credit for an Excused or Absent Teacher is in R4-11; the pay part stays here. | PM PM4-05 |
| B-189 | Carried (design #862). | PM checklist |
| B-194 | Today also shows what to have ready (page and homework from the last report). | PM PM4-35 |
| B-195 | Carried (design #781). | PM checklist |
| B-199 | Raised from P2 to P1; first in line for R5. Display only: older homework is read-only under "Earlier homework (32)"; "This week: 1 of 5 done". Closing old homework on the server waits for Q4-11. | UI Learner › Homework; PM PM4-25 |
| B-242 | Add the UI X-14 and PM PM4-32 contradictions (Aisha's class time, Yusuf "No lessons logged", 38 vs 37 classes, Lesson 7 going backwards). | UI X-14; PM PM4-32 |
| B-245 | The QC Today copy is done in R4-8; any other copy stays here. | Q-26 |
| B-273 | Carried (P1 for iPhone); the rest of the iPhone work is R4-77. | TECH 7.4 |

---

## Round 5 items (added 2026-12-26 from the open checklist gaps)

Source: `reviews/round4/checklist_summary.md` (the owner's two 1000-item checklists: "design #n" from `checklists/design_1000.txt`, "code #n" from `checklists/code_1000.txt`), the round 4 reviews, `qa_verify_r4.md` (QA-R4F-01 to -05) and `dev_log.md`. The plan is in `reviews/round5/plan.md`.

Each R5 task bundles backlog items that touch the same screens. Each task has one prompt, `dev_prompts/R5-<n>.md`. Each bundled item keeps its id. Its status follows the task, and the task's criteria replace or extend the item's.

The new items B-400 to B-411 are below the tasks.

### R5-0 (QA) Re-verify the lead's R4 fixes and check the owner requests of 26 Dec
- Source: `qa_verify_r4.md` (QA-R4F-01, -02), `dev_log.md` (lead's fixes, B-396, B-398, B-399), commit df1638c (adhan). Priority P1. Size S. Owner: qa-engineer. Round: R5, Batch 0 (beside Batch 1). Prompt: `dev_prompts/R5-0-qa.md`. Status: **done** (QA, 2026-12-26; results in `qa_verify_r5.md`; B-398 reopened).
- Files: `docs/team/qa_verify_r4.md`, `docs/team/phone_test_checklist.md`, `docs/team/backlog.md`, and test files only.
- Acceptance:
  - [x] B-279 and B-037: verified or reopened with the reason. `TZ=Asia/Karachi flutter test test/qa_verify_r4_final_test.dart` passes.
  - [x] B-284 (design #312, #661) and B-286: verified or reopened.
  - [x] B-396, B-398, B-399, B-400: verified on code and tests, or reopened. The phone-only steps are in `phone_test_checklist.md` under "Round 5: owner requests of 26 Dec".
  - [x] The whole suite passes in groups of 10. `DB CHECKS OK` on the base.

### R5-1 The QC's attendance sheet tells the truth, and saves both marks at once
- Source: B-288 (R4-17; UI QC › Attendance; code F-25), B-378 (R4-107; code F-26), B-403 (QA-R4F-03), B-405 (QA-R4F-05). Priority P1 (pay comes from these marks). Size M. Round: R5, Batch 1, Developer A. Prompt: `dev_prompts/R5-1.md`. Status: **verified** (QA R5 verify of R5-1 and R5-2, 2026-12-27; `qa_verify_r5.md`; QA-R5-11 (P3, test only) left) (was: **done**) (Developer A, 2026-12-26).
- Checklist: closes code #96 and #436; closes design #304 together with R5-4.
- Files:
  - new `supabase/migrations/20261270000500_attendance_one_call.sql`;
  - new `supabase/tests/attendance_one_call_check.sql`;
  - `supabase/tests/qa_verify_r2_probe.sql`;
  - `docs/team/db_checks.sh`, `.github/workflows/ci.yml`, `dist/rattil_database.sql`;
  - `app/lib/features/qc/attendance_sheet.dart`, `app/lib/data/reports_repository.dart`;
  - new `app/test/attendance_sheet_hints_test.dart`.
- Acceptance:
  - [x] When join or leave times exist, the sheet shows "Joined 4:47 PM · left 5:15 PM" and not "Has not tapped Join class in the app". That hint shows only when no time is recorded.
  - [x] The Teacher hint reads "Suggested: Absent (not joined 20 min after start)" and shows only while no mark is chosen.
  - [x] The time buttons read "In 4:47 PM" / "Out 5:15 PM" and do not wrap at 360 px. There is an `if (!mounted) return;` before each `setState` after an `await`.
  - [x] SQL: `record_class_attendance` saves both marks in one transaction (neither when one fails). 42501 for anyone but the class's QC. The sheet makes one call. The demo is the same.
  - [x] SQL: an assessment class that is missed, or whose Teacher is absent, gets no makeup credit. The family and the Coordinators are told once to book a new time. `cancel_by_academy` refuses an assessment with 22023.
  - [x] `qa_verify_r2_probe.sql` probe 27 tests B-068 again (no `inconclusive 27`).
  - [x] `attendance_one_call_check.sql` passes in `db_checks.sh` and `ci.yml`. `DB CHECKS OK`. `attendance_sheet_hints_test.dart` passes. It fits 360 x 780 and 320 x 640 at 1.3x.

### R5-2 Dates and times that say which day and whose time
- Source: B-289 (R4-18), B-312 (R4-41; UI X-11), B-315 (R4-44), B-317 (R4-46, with the carried-over "Coordinator Classes tiles break mid-word at 320 px/1.3x" from `qa_verify_r4.md` R4-7). Priority P1. Size M. Round: R5, Batch 1, Developer B. Prompt: `dev_prompts/R5-2.md`. Status: **verified** (QA R5 verify of R5-1 and R5-2, 2026-12-27; `qa_verify_r5.md`; QA-R5-12 to QA-R5-14 (P3) left) (was: **done**) (Developer B, 2026-12-26; see dev_log).
- Checklist: closes design #393 (P1), #394 and #67.
- Files:
  - `app/lib/features/office/oversight_screens.dart`, `app/lib/core/office_time.dart`;
  - `app/lib/features/qc/qc_reports_lists.dart`, `app/lib/features/qc/weekly_report_screen.dart`;
  - new `app/test/office_dates_test.dart`.
- Acceptance:
  - [x] Coordinator › QCs › a QC: class rows read "Wed 23 Dec · 3:15 PM · Ibrahim". The score circle has a "score" label. Only the app-bar "Remind {QC}" remains.
  - [x] QC and Admin report rows always read "Thu 24 Dec, 4:00 PM" (never "Today"/"Yesterday" in a row).
  - [x] Daily and Weekly use one small black "Write" pill. The week switch sits on its own line under "Week of …", and the heading never ends with a lone word at 320 x 640 with 1.3x text.
  - [x] Monitor tiles read "Classes", "Live", "Late", "Done", whole on one line at 320 x 640 with 1.3x text (and the shared tiles on Admin and Requests). The time menu reads "Show first: Automatic / Pakistan time first / Family's time first".
  - [x] `office_dates_test.dart` and the office tests pass. `flutter analyze` is clean.

### R5-3 The Admin is told when payments, pushes or jobs fail
- Source: B-301 (R4-30; tech 8.2, A1). Priority P1. Size M. Round: R5, Batch 2, Developer A. Prompt: `dev_prompts/R5-3.md`. Status: **verified** (QA R5 verify, 2026-12-26; `qa_verify_r5.md`) (was: **done**) (Developer A, 2026-12-26; see dev_log).
- Checklist: closes code #614, #615, #623 (the rest), #701, #702, #703, #714, #715 and #721.
- Files:
  - new `supabase/migrations/20261270000600_health_alerts.sql`;
  - new `supabase/tests/health_alerts_check.sql`;
  - new `supabase/functions/_shared/log.ts` and `log_test.ts`;
  - `supabase/functions/{stripe-webhook,pk-webhook,livekit-webhook,push-dispatch}/index.ts`;
  - `db_checks.sh`, `ci.yml`, `dist/…`;
  - `go_live_checklist.md`, `README.md`.
- Acceptance:
  - [x] Each webhook and push catch logs one JSON line `{level, fn, event_id, status, error}`, with no email or token (`log_test.ts`).
  - [x] `run_health_check()` runs every 15 minutes (when `pg_cron` exists) and notifies Admins once per problem about: failed cron runs, push calls with status 400 or more in the last hour, notices unpushed for over 10 minutes, more than 20 failed sign-ins in 15 minutes, and any `@rattil.demo` account. A cleared problem that comes back alerts again.
  - [x] Only Admins read `health_alerts`. Only the service role runs the check. It works without `pg_cron`, `pg_net` or the auth audit log.
  - [x] `health_alerts_check.sql` passes in `db_checks.sh` and `ci.yml`. `DB CHECKS OK`.

### R5-4 Plain error messages; one style for actions that cannot be undone
- Source: B-313 (R4-42; UI X-13; code F-40), B-311 (R4-40; UI X-8). Priority P1. Size M. Round: R5, Batch 2, Developer B. Prompt: `dev_prompts/R5-4.md`. Status: **verified** (QA R5 verify, 2026-12-26; `qa_verify_r5.md`); QA-R5-05 (P3) left, now **done** (Developer, 2026-12-27) (was: **done**) (Developer B, 2026-12-26; see dev_log).
- Checklist: closes design #304 (with R5-1), #314, #324 and #84 (the rest); code #38 and #155; code #84 together with R5-11. Also the conflict item design #37.
- Files:
  - `app/lib/shared/text_dialog.dart`, `app/lib/shared/async_view.dart`;
  - the screens with copied error mapping;
  - `consents_card.dart`, `staff_person_screen.dart`, `class_actions.dart`, `account_screen.dart`, `billing_screens.dart`, `requests_screen.dart`;
  - new `app/test/error_messages_test.dart`.
- Acceptance:
  - [x] One `userMessage(Object e)` maps `42501`, `23505`/`23P01`, `22023`/`P0001`/`P0002` and `40001`, and otherwise returns `friendlyError`. It never shows "No element", "Bad state" or a Postgres internal.
  - [x] `LoadError` adds "If this keeps happening, tell the academy." `requests_screen.dart` matches `e.code`. The `_errorText` copies are gone.
  - [x] `confirmAction`/`showTextDialog` take `destructive: true` (red filled confirm), used for Delete account, Withdraw consent, End employment, Cancel a class and Cancel subscription. Delete stays disabled until "DELETE" is typed.
  - [x] `error_messages_test.dart` and the named tests pass. `flutter analyze` is clean.

### R5-5 One main action: Admin Payroll and the complaint page
- Source: B-290 (R4-19; closes B-167, Q-20), B-306 (R4-35). Priority P1. Size M. Round: R5, Batch 3, Developer A. Prompt: `dev_prompts/R5-5.md`. Status: **verified** (QA R5 verify, 2026-12-26; `qa_verify_r5.md`) (was: **done**) (Developer A, 2026-12-26; see dev_log).
- Checklist: closes design #101, #253 (the rest), #261 and #384; design #260 together with R5-6.
- Files:
  - new `supabase/migrations/20261270000700_payroll_approve_reason.sql`;
  - new `supabase/tests/payroll_reason_check.sql`;
  - `db_checks.sh`, `ci.yml`, `dist/…`;
  - `app/lib/features/admin/admin_screens.dart`, `app/lib/data/admin_repository.dart`, `app/lib/shared/complaints_screen.dart`;
  - new `payroll_actions_test.dart` and `complaint_actions_test.dart`.
- Acceptance:
  - [x] "Build payroll" is a black filled button. While a sheet is missing, the main button is "Approve anyway", with the line "Approve after both QCs submit their sheets, or give a reason." The reason (3 to 200 characters) is required, stored in `payroll_runs.approve_reason` and shown on the month's page.
  - [x] SQL: `approve_payroll(p_month, p_reason)` is Admin only (42501), and raises 22023 without a reason while a sheet is missing. `payroll_reason_check.sql` passes.
  - [x] The complaint page has one black main button for the next step ("Acknowledge", then "Reply"), and under it one left-aligned row of text buttons "Note", "Escalate", "Resolve". The Coordinator sees "Escalate to Admin".
  - [x] Parents see "With a senior team member" in place of "Escalated", and no "With …" or "Due in …" pill. The Admin's first tab is "Escalated".
  - [x] The new tests pass. Both screens fit 360 x 780 and 320 x 640 at 1.3x.

### R5-6 Join class shows the real state, the same on Home and Today
- Source: B-302 (R4-31; PM4-16), B-129 (the "Live now / Starts at" copy and the minute refresh). Priority P2. Size M. Round: R5, Batch 3, Developer B. Prompt: `dev_prompts/R5-6.md`. Status: **verified** (QA R5 verify, 2026-12-26; `qa_verify_r5.md`) (was: **done**).
- Checklist: closes design #387; design #260 (P1) together with R5-5.
- Files:
  - new `app/lib/shared/join_state.dart`;
  - `join_class.dart`, `today_classes_list.dart`, `next_class_card.dart`, `home_front.dart`;
  - `learner_tabs.dart`, `parent_home_screen.dart`;
  - new `app/test/join_state_test.dart`.
- Acceptance:
  - [x] While waiting for the QC: a disabled "Waiting for the QC" with "Opens when the QC starts the class." under it. It turns into a black "Join class" by itself. Home and Today agree (a test compares them).
  - [x] Only the live or next class has the black button. Later ones are tonal.
  - [x] "Live now", "Starts in 8 min", "Starts at 10:10 PM". Before Join opens, a tap says "Maryam's class starts at 10:10 PM. Join opens 10 minutes before." The list rebuilds every minute and on resume.
  - [x] The learner's dialog reads "Not started yet" / "Your class starts soon. The Join class button works as soon as your QC opens the class." No warn colour on the waiting state.
  - [x] `join_state_test.dart` and the family tests pass. It fits both sizes.

### R5-7 Office accounts sign in with an authenticator code
- Source: B-299 (R4-28; code F-37; design #764, #765), part 1. Recovery codes are B-401. Priority P1. Size M. Round: R5, Batch 4, Developer A. Prompt: `dev_prompts/R5-7.md`. Status: **verified (code, tests and DB check; live enrolment on the owner's checklist R5.7)** (QA R5 verify, 2026-12-26) (was: **done**) (Developer A, 2026-12-26).
- Checklist: closes design #764 and code #507.
- Files:
  - new `supabase/migrations/20261270000800_office_mfa.sql`;
  - new `supabase/tests/office_mfa_check.sql`;
  - `supabase/config.toml`;
  - `db_checks.sh`, `ci.yml`, `dist/…`, `go_live_checklist.md`;
  - `app/lib/core/session.dart`, `router.dart`, `app.dart`;
  - new `app/lib/features/auth/second_step_screen.dart`;
  - `settings_screens.dart`;
  - new `second_step_test.dart`.
- Acceptance:
  - [x] Live mode: the Admin and the Coordinators set up an authenticator app at their next sign-in, and enter a code at each sign-in after that. Until then the app shows only the second-step screen (with Sign out). No other role is asked.
  - [x] SQL: `private.is_office()` and `private.is_admin()` also need `aal2` once `office_mfa_required` is on. It is **off by default** (the owner is asked to confirm, Q5-5); the Admin turns it on in Settings, with a confirm.
  - [x] The go-live checklist explains setup, the switch, and how the owner resets a lost phone until B-401.
  - [x] `office_mfa_check.sql` and `second_step_test.dart` pass. `DB CHECKS OK`.

### R5-8 Reports load in pages, with month headings and a chip per child
- Source: B-304 (R4-33; code F-16), B-149 (the child chips only; the rest is B-411). Priority P2. Size M. Round: R5, Batch 4, Developer B. Prompt: `dev_prompts/R5-8.md`. Status: **done** (QA-R5-09 fixed, Developer, 2026-12-27; see dev_log) (was: **todo**, reopened by QA R5 verify, 2026-12-26).
- QA R5 verify: reopened. The page cursor is `starts_at < oldest loaded` (`reports_repository.dart:260`, Demo `:593`, pager `:791`, `:802`), so a report that starts at the same moment as the last row of a page is never loaded (two children in the same slot, two learners of one QC). Repro: `cd app && flutter test test/qa_verify_r5_batches_test.dart --plain-name "R5-8"`: 36 reports with a same-time pair across the boundary load 35, not 36. Expected: every report is reached ("Nothing older than 30 days is lost"). Fix idea: `starts_at <= before` (the pager already drops seen `sessionId`s) or a (`starts_at`, `session_id`) cursor. Everything else holds (pages of 30, cap 50, month headings, end text, chips, scoped homework marks, one-row last homework). QA-R5-09 in `qa_verify_r5.md`.
- Checklist: closes design #201, #212 and #213; code #158, #160, #431 and #449; design #19 together with R5-10.
- Files:
  - `app/lib/data/reports_repository.dart`, `homework_repository.dart`;
  - `app/lib/shared/reports_list.dart`, `app/lib/features/qc/qc_reports_lists.dart`;
  - new `reports_paging_test.dart`.
- Acceptance:
  - [x] Pages of 30 (never more than 50) by `starts_at`, with "Show older reports" and month headings. Nothing older than 30 days is lost. (QA-R5-09: a report at the same moment as the last row of a page is now loaded.)
  - [ ] Homework marks are asked only for the rows on screen. The QC's "last homework" has its own one-row query.
  - [ ] Parents with two or more learners see chips "All · Aisha · Yusuf · Maryam" that filter the list.
  - [ ] `reports_paging_test.dart` passes. It fits both sizes.

### R5-9 Deleting a parent account keeps the records the academy must keep
- Source: B-033 (G12; design #782). Priority P1 (law). Size M. Round: R5, Batch 5, Developer A. Prompt: `dev_prompts/R5-9.md`. Status: **verified (code and DB check; live deletion on the owner's checklist R5.9)** (QA R5 verify, 2026-12-26) (was: **done**) (2026-12-26; #782 needs B-034 in R6). B-088 not done here (see the dev log).
- Checklist: starts design #782 (it closes with B-034 in R6).
- Files:
  - new `supabase/migrations/20261270000900_parent_erase_keeps_records.sql`;
  - new `supabase/tests/parent_erase_check.sql`;
  - `supabase/functions/delete-account/index.ts`;
  - `db_checks.sh`, `ci.yml`, `dist/…`;
  - `account_screen.dart`, `account_repository.dart`;
  - new `delete_account_copy_test.dart`.
- Acceptance: the criteria of B-033 (see B-033 above), plus:
  - [x] `families.parent_id` is set to null on erase, with `erased_at` set. The check loops over every text column for the demo names, email, phone and dates of birth.
  - [x] The Delete account dialog says what is erased and what is kept, word for word as in the prompt. `parent_erase_check.sql` passes. `account_deletion_check.sql` still passes.

### R5-10 Homework: this week first; carried fixes
- Source: B-199 (UI Learner › Homework; PM4-25), B-406, B-407, B-408. Priority P1 (B-199). Size M. Round: R5, Batch 5, Developer B. Prompt: `dev_prompts/R5-10.md`. Status: **verified** (QA R5 verify, 2026-12-26; `qa_verify_r5.md`) (was: **done**) (Developer B, 2026-12-26).
- Checklist: closes design #142; design #19 together with R5-8.
- Files:
  - `app/lib/features/learner/learner_tabs.dart`;
  - `app/lib/features/teacher/teacher_today_screen.dart`;
  - `app/lib/features/reader/quran_audio.dart`;
  - `app/test/attendance_sheets_test.dart`;
  - new `homework_this_week_test.dart`;
  - `teacher_card_actions_test.dart`, `quran_player_bar_test.dart`.
- Acceptance:
  - [x] B-199: only this week's homework has "I've done it". Older items sit under a collapsed "Earlier homework (32)" with no buttons. The counter reads "This week: 1 of 5 done".
  - [x] B-406, B-407, B-408: see their items below.
  - [x] The named tests pass with no `TZ`, with `TZ=Asia/Karachi` and with `TZ=Europe/London`.

### R5-11 The server checks time zones, minutes taught and text lengths
- Source: B-404 (QA-R4F-04), B-377 (R4-106; code F-23, F-24), B-402 (F-41). Priority P1. Size M. Round: R5, Batch 6, Developer A. Prompt: `dev_prompts/R5-11.md`. Status: **verified** (QA R5 verify, 2026-12-26; `qa_verify_r5.md`); QA-R5-08 (P2) asks a design change, now **done** (Developer, 2026-12-27; see dev_log) (was: **done**) (Developer A, 2026-12-26).
- Checklist: closes code #407 (the rest), #380 (the rest), #382 and #72; code #84 together with R5-4.
- Files:
  - new `supabase/migrations/20261270001000_input_limits.sql`;
  - new `supabase/tests/input_limits_check.sql`;
  - `db_checks.sh`, `ci.yml`, `dist/…`;
  - `onboarding_screen.dart`, `onboarding_controller.dart`;
  - `class_report_screen.dart`, `reports_repository.dart`;
  - new `onboarding_zone_test.dart` and `minutes_taught_test.dart`.
- Acceptance:
  - [x] B-404, B-377 and B-402: see their items. `input_limits_check.sql` passes. `DB CHECKS OK`. Both sizes fit.

### R5-12 Error handlers, safe sign-out, chat offline
- Source: B-327 (R4-56; code F-13), B-326 (R4-55; code F-11, F-43), B-382 (R4-111; code F-30). Priority P1 (code #213). Size M. Round: R5, Batch 6, Developer B. Prompt: `dev_prompts/R5-12.md`. Status: **verified (code and tests; offline steps on the owner's checklist R5.12)** (QA R5 verify, 2026-12-26) (was: **done**).
- Checklist: closes code #213 (the rest), #87, #88, #89, #337, #187 and #517. It builds the code part of #717 and #718 (the tool waits for Q5-2).
- Files:
  - `app/lib/main.dart`, `app/lib/app.dart`, `app/lib/core/session.dart`;
  - new `app/lib/core/error_reporting.dart` and `local_drafts.dart`;
  - `role_shell.dart`, `chat_screens.dart`, `chat_repository.dart`;
  - new `reliability_test.dart`.
- Acceptance:
  - [x] `FlutterError.onError` and `PlatformDispatcher.instance.onError` call one `reportError(e, st)`, set in `main()`. It keeps the last 20 errors, without their message text.
  - [x] Sign-out clears the local database, the report, remarks and answer drafts, and the session, even when the server call fails offline. A `signedOut` event for a live session returns to Welcome, once.
  - [x] `markRead` errors are caught. A participants error keeps the cached thread, with the name "Academy".
  - [x] `reliability_test.dart` and the named tests pass.

### New items (B-400 to B-411)

### B-400 Adhan inside the app
- Source: the owner (26 Dec: "fetch it and put the adhan inside, already in"). Done by the lead in commit df1638c: Aaqib Azeez (Wikimedia Commons, CC0), full and short, as a Flutter asset and an Android raw sound; the default voice; an "Adhan" Fajr alarm sound. Priority P1. Size S. Status: **verified** (QA R5-0, 2026-12-26; the closed-app sound on a phone is on the owner's checklist, R5.4).
- Acceptance:
  - [x] `app/assets/adhan/SOURCE.md` names the recording, its source and the CC0 licence; the files match.
  - [x] Adhan settings list only the voices in the app; Aaqib Azeez is the default; the preview plays the asset with no download.
  - [x] The adhan plays at a prayer time with the app closed (Android raw sound; on a phone, owner checklist). (QA R5-0: the alert's Android channel uses the raw sound `adhan_azeez`, kept by `keep.xml`; the phone check is `phone_test_checklist.md` R5.4.)
  - [x] The Fajr alarm offers "Adhan". Nothing generates religious text.

### B-401 Office recovery codes (split from B-299)
- Source: B-299 (design #765). Priority P1. Size M. Status: **todo (R6, first in line)**.
- Acceptance:
  - [ ] After setting up codes, the Admin or Coordinator sees 8 one-time recovery codes once, with "Copy" and "I have saved them".
  - [ ] SQL: the codes are stored hashed (pgcrypto). A new Edge Function `mfa-recover` takes a code from an `aal1` session, marks it used, and removes the person's TOTP factor through the admin API, so they set up again. Wrong codes are rate-limited (5 per hour).
  - [ ] A check file proves a code works once and a wrong code does nothing.

### B-402 Free text limits on the server (split from B-381)
- Source: code F-41 (code #380, #382). Priority P1 (closes the rest of #380). Size S. Round: R5-11. Status: **verified** (QA R5 verify, 2026-12-26; `qa_verify_r5.md`) (was: **done**) (Developer A, 2026-12-26).
- Acceptance:
  - [x] Names are at most 120 characters. Refs are at most 200. Lesson notes, QC notes, and complaint and request text are at most 4000. Homework is at most 2000. The concern context is under 8 KB with "Please keep this under 8,000 characters." These are checked on the server (`input_limits_check.sql`).

### B-403 The r2 probe tests B-068 again (QA-R4F-03)
- Source: QA-R4F-03. Priority P3. Size S. Round: R5-1. Status: **verified** (QA R5 verify of R5-1 and R5-2, 2026-12-27; `qa_verify_r5.md`) (was: **done**) (Developer A, 2026-12-26).
- Acceptance:
  - [x] `qa_verify_r2_probe.sql` probe 27 uses a class in the past and catches `insufficient_privilege`; `db_checks.sh` prints no `inconclusive 27`.

### B-404 US and Canadian families get the right time zone (QA-R4F-04)
- Source: QA-R4F-04 (B-275). Priority P2 (raised from P3: a US Pacific family would be 3 hours off). Size S. Round: R5-11. Status: **verified** (QA R5 verify, 2026-12-26; `qa_verify_r5.md`); QA-R5-08 (P2) asks a design change, now **done** (Developer, 2026-12-27; see dev_log) (was: **done**) (Developer A, 2026-12-26).
- Acceptance:
  - [x] SQL: `private.canonical_tz` maps the old names (`US/*`, `Canada/*`, `GB`, `GB-Eire`, `Eire`, `Europe/Kiev`) to real zones. Onboarding stores the mapped zone, and an unknown one still falls back to the country zone.
  - [x] Onboarding shows "Home time zone · {place} · Change", with the country's zones. A phone zone outside the list is flagged with "Check this is where you live. Class times use it."

### B-405 Assessment classes get no academy makeup credit (QA-R4F-05)
- Source: QA-R4F-05 (B-037). Priority P3. Size S. Round: R5-1. Status: **verified** (QA R5 verify of R5-1 and R5-2, 2026-12-27; `qa_verify_r5.md`; owner question Q5-6 still open) (was: **done**) (Developer A, 2026-12-26; the owner's answer to Q5-6 is still open). Lead decision: a missed assessment is kept in `public.assessment_misses`, and `private.academy_missed()` reads it, so payroll does not count it as taught and the cooling-off refund does not count it as held. The owner is asked to confirm (Q5-6).
- Acceptance:
  - [x] SQL: a missed assessment, or one with an absent Teacher, gets no credit. The family gets "{Learner}'s assessment class on {day, time} did not run. We're sorry. A coordinator will book a new time with you." The Coordinators get "Book a new assessment time". Each is sent once. `cancel_by_academy` refuses an assessment (22023).

### B-406 The attendance sheets test passes in Pakistan time
- Source: dev_log (lead, 26 Dec). Priority P3. Size S. Round: R5-10. Status: **verified** (QA R5 verify, 2026-12-26; `qa_verify_r5.md`) (was: **done**) (Developer B, 2026-12-26).
- Acceptance:
  - [x] `attendance_sheets_test.dart` "class rows name both marks" passes with no `TZ`, with `TZ=Asia/Karachi` and with `TZ=Europe/London`. The screen is unchanged.

### B-407 Teacher Today's Next card matches the class card
- Source: dev_log R4-10 "Left". Priority P2. Size S. Round: R5-10. Status: **verified** (QA R5 verify, 2026-12-26; `qa_verify_r5.md`) (was: **done**) (Developer B, 2026-12-26).
- Acceptance:
  - [x] The Next card shows the same main action as the class card ("Accept", "Accept and join", a disabled "Waiting for Sana", "Join class"). It never shows an enabled Join before the QC starts (`teacher_card_actions_test.dart`).

### B-408 The Quran player follows a phone call
- Source: dev_log B-396 "Left"; the owner's report of 26 Dec. Priority P2. Size S. Round: R5-10. Status: **verified (code and tests; phone check R5.1.9)** (QA R5 verify, 2026-12-26) (was: **done**) (Developer B, 2026-12-26; on a phone, on the owner's checklist).
- Acceptance:
  - [x] When the phone takes the sound, the player bar and the notification show paused, and one tap on ⏯ resumes. When the sound comes back by itself, they show playing (`quran_player_bar_test.dart` with a fake player). On a phone, this is on the owner's checklist.

### B-409 A pattern for race-condition tests
- Source: checklist code #225 (had no backlog item). Priority P3. Size S. Status: **todo (R6 or later)**.
- Acceptance:
  - [ ] A short section in `docs/team/review_kit.md` describes the slow-fake-server pattern (`class_sheet_actions_test.dart`). One more screen with an async action (QC Start class) has such a test.

### B-410 CI refuses edits to applied migrations
- Source: checklist code #846 (had no backlog item). Priority P3. Size S. Status: **todo (after the lead merges to `main`, tech A4)**.
- Acceptance:
  - [ ] A CI step compares `supabase/migrations/` with `origin/main`, and fails when a file that exists on `main` was changed or deleted.

### B-411 Parent report detail in cards with names (the rest of B-149)
- Source: B-149 (split: the chips are in R5-8). Priority P2. Size S. Status: **todo**.
- Acceptance:
  - [ ] The detail is in glass cards: Attendance, How it went, Lesson and homework, From the QC.
  - [ ] "Teacher: Ustadha Amina · QC: Sana" shows under the date.
  - [ ] "Ask about this report" opens the child's chat with the report date filled in.

### Round 5 changes to earlier items

| Item | Change in R5 | Source |
|---|---|---|
| B-279, B-037 | Re-verified by QA in R5-0 (the lead's QA-R4F-02 and -01 fixes). | qa_verify_r4.md |
| B-284, B-286 | QA-verified in R5-0. | checklist_summary.md |
| B-396, B-398, B-399 | QA-checked in R5-0, and the phone steps go on the owner's checklist. B-396's phone-call gap is B-408. | dev_log |
| B-288, B-378 | Scheduled in R5-1. | |
| B-289, B-312, B-315, B-317 | Scheduled in R5-2. B-317 also covers the monitor tiles at 1.3x carried from R4-7. | qa_verify_r4.md |
| B-301 | Done in R5-3 (Developer A, 2026-12-26). | dev_log |
| B-313, B-311 | Scheduled in R5-4. | |
| B-290, B-167 | Done in R5-5 (Developer A, 2026-12-26). B-167 is closed by it. | dev_log |
| B-306 | Done in R5-5 (Developer A, 2026-12-26). | dev_log |
| B-302, B-129 | Scheduled in R5-6. Only B-129's copy and refresh are done there; its layout (bold name, course chip) stays. | |
| B-299 | Split: part 1 (setup, the code at sign-in, the server rule off by default) in R5-7; recovery codes are B-401. The criterion "default on in live" becomes "off by default; the Admin turns it on", pending Q5-5. | Q5-5 |
| B-304, B-149 | B-304 in R5-8. B-149 split: the chips in R5-8, the rest is B-411. | |
| B-033 | Scheduled in R5-9. B-034 is first in line for R6 (it closes design #782 with B-033). B-088 only if it fits in the same migration. | |
| B-199 | Scheduled in R5-10. | |
| B-377 | Scheduled in R5-11. | |
| B-381 | Split: the text limits are B-402 (R5-11). The rest (makeup slots skip holidays, Admin "Classes today" in PKT, denials logged, code #543) stays. | |
| B-326, B-327, B-382 | Scheduled in R5-12. B-327's crash tool waits for Q5-2. | |
| B-019 | Still waiting for the email account (Q5-3). | |
| B-041, B-042 | Still waiting for Q5-1. They must be live before 1 Feb 2027. | |

---

### QA R5 verify findings fixed (Developer, 2026-12-27)
- QA-R5-05 (P3) Admin companion and Read side cards: plain sentence (`userMessage`). Status: **done**.
- QA-R5-06 (P3) push-dispatch answers 502 when FCM refused every message, so `push_http_errors` raises "Push messages are failing". Status: **done**.
- QA-R5-07 (P3) `payment-status` and `livekit-token` (check) give the 403 "Enter your sign-in code first". Status: **done**.
- QA-R5-08 (P2) onboarding keeps a same-time zone (see R5-11). Status: **done**.
- QA-R5-09 (P2) report paging (see R5-8). Status: **done**.
- QA-R5-10 (P3) `SOURCE.md`: stale Madinah download row removed. Status: **done**, except the Commons SHA-1 of the Madinah and Calm originals (Commons answered 429; a note in `SOURCE.md` says how to fill them in).

## Rejected

| Id / source | Reason |
|---|---|
| B-019 (G5 email part) | **Reopened 2026-12-23** (Q-06 decided). Kept here for the record: it was rejected while there was no provider. |
| B-066 self-hosted LiveKit as default | Q-13 decided 2026-12-23: stay on Google Meet for launch. Reopen if the owner rents a server. |
| B-040, Stripe Tax option (G13) | Needs Stripe Tax turned on in the Stripe account, outside our control. Manual rate built instead. |
| B-059, writing DPIA and privacy text (R8) | Legal content for the owner, not code (O11). We build the links. |
| B-060, Workspace enforcement (R2) | Needs a Google Workspace admin account we do not have; set outside the app. |
| B-092 (QA-R2-09, reader 18+ proof) | A typed date of birth is still self-declared; real age checks need an outside identity service we do not have. Known limit in the README. |
| R4 (deletion evidence) | Duplicate of G12 (B-033, B-034). |
| R5 (Stripe price drift) | Duplicate of G7 (B-024, B-084, B-085). |
| R6 (store billing rules) | Covered by B-008: recordings are off and not sold. Reopen when recordings are built. |
| docs/03 table rows for G10, G11, G14, G15, G17, G5, G1/G4, R1, renewal on the 1st | Duplicates of the items already listed (B-037/B-038, B-039, B-011, B-041, B-044, B-016 to B-018, B-008/B-010, B-012/B-031, B-024). |
| QA-R3-15 (payroll months in UTC) as its own item | Duplicate of B-054, which now names it and has a criterion for `staff_month_activity`. |
| Recording feature itself (README next step 1) | Not in the review as a gap to build now; out of scope until the business decides to build recordings. |
| Gift Aid claims to HMRC (B-070) | Needs a registered charity number and an HMRC charities account (O10). Reopen when provided. |
| Paid scholar calls (B-071) | Not asked for this round; booking is refused while a price is set, so nothing is charged wrongly. Reopen when the owner wants paid calls. |
| PM4-15 "Take UK payments" switch, off by default (round 4) | Not needed: no live payment can happen before the owner sets the live Stripe keys, and the owner sets them only after QA's Batch 0 gate and the O8 test runs. Recorded under "For the owner" in `reviews/round4/plan.md`. |
| UI Q1 (colours), Q2 (approve payroll before the sheets), Q7 (staff pay currency) as owner questions (round 4) | Already decided: the charter's Style A rule (no amber), Q-20 (approve anyway with a reason, B-167 / R4-19) and Q-17 (US dollars, R4-47). |
| UI X-4 (too much header) as its own item | Duplicate: fixed by R4-7 (pill and banner) and R4-37 (safeguarding band). |
| UI X-9 (40 px icon buttons) as its own item | Merged into R4-8 (QC) and R4-10 (Teacher). |
| UI G-13 (target tick on the QC bars) | Waits for the owner's target (Q4-16); becomes an item when it is given. |
| UI language items (design #576 to #586) and PM #424 | Not applicable while the UI is English only by the owner's rule; asked as Q4-23. |
| TECH 1.1 / 4.1 remove LiveKit from the launch build | Not scheduled: in-app video is the owner's request B-067 (verified). Asked as Q4-24. |
| TECH 6.2 CAPTCHA tokens in the app | Needs a CAPTCHA provider account and the owner's choice (Q4-25). The checklist part is in R4-9. |
| TECH 8.1 Crashlytics wiring | Needs the owner's tool choice and a privacy-notice line (Q4-26). The handlers are R4-56. |
| TECH 5.1, 6.1 (domain), 6.4, 6.6, A3, A4 (branch protection), A9, A11 (pen test), #610, #619, #697, #719, #783 (phone pass), 7.3 (tester note) | Need the owner's accounts, money, a device or a decision. Listed under "For the owner" in `reviews/round4/plan.md`. |
| TECH A4 merging to `main` and tagging releases | The lead's job (commits and pushes), not a developer task. Listed for the lead in `plan.md`. |
| TECH 1.4, 5.7 | No action needed (the reviewer's own conclusion: keep as is). |
| TECH 8.3 usage analytics | Not needed at launch (reviewer's P3); any usage counting waits for Q4-27. |
| PM Q-O16 (Stripe payment methods and receipts), #799 (security address) | Owner settings, not code. Listed under "For the owner". |
| PM4-31 as its own item | Duplicate of B-043; the date is added there. |
