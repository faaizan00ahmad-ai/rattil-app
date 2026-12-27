# QA verify, round 5

## R5-0: re-verify and owner requests (2026-12-26)

Prompt: `dev_prompts/R5-0-qa.md`. Run beside Batch 1. At the start the tree was clean (commit f2cb5bd); while I worked, the Batch 1 developers changed `attendance_sheet.dart`, `reports_repository.dart`, `oversight_screens.dart`, `office_time.dart`, `qc_reports_lists.dart`, `weekly_report_screen.dart`, `ci.yml` (a new DB check step), a migration and some tests. None of the items below lives in those files; the B-279 and B-037 tests were run again on the changed tree at the end and still pass. (Written here, not in `qa_verify_r4.md`, as the lead asked.)

### Verdicts

| Item | Verdict |
|---|---|
| B-279 (R4-6) attendance sheets, QA-R4F-02 | **Verified.** The Team screen takes the month in UTC (`team_attendance_screen.dart:41,166-167`), as the server and demo lock it. `TZ=Asia/Karachi` R4-6 passes; every criterion holds at 360 x 780 and 320 x 640 at 1.3x. One wording nit, QA-R5-01 (P3). |
| B-037 (R4-11) Learner's Today, QA-R4F-01 | **Verified.** `learner_tabs.dart:105-122` never picks a class that will not run, and shows it greyed with "Cancelled by the academy · free makeup". Now true on every role's Today (Parent, Learner, Teacher, QC) and Timetable; new strict tests for the Learner (both phone sizes) and the QC. |
| B-284 (R4-13) empty demo chat | **Verified.** Messages › Maryam (no messages) › Back, twice, keeps the list with no "No element", as the Parent, the Teacher and the QC (Inbox). |
| B-286 (R4-15) CI concurrency and paths-ignore | **Verified.** `concurrency: ci-${{ github.ref }}`, `cancel-in-progress: true`; `paths-ignore: ['docs/**', '**/*.md', '.claude/**']` on push and pull_request; the file parses (also after the R5-1 developer's added step). |
| B-396 one Quran player | **Verified (code and tests; phone check with the owner).** Notification has Previous, Play/Pause, Next and Stop (✕); Stop resets the player, which sends `show(null)` (idle), so the notification goes. Bar on Listen, Saved and Search (new test), ⏯, ✕, tap opens Read at the ayah, fits 320 x 640 at 1.3x. Manifest service, `AudioServiceActivity`, `FOREGROUND_SERVICE_MEDIA_PLAYBACK`, iOS `audio` background mode and both drawables are in place. Phone steps: checklist R5.1. Phone-call gap left to R5-10 (B-408) as instructed. |
| B-398 fast dhikr | **Reopened (todo).** Fast counting itself is right, but a phrase with a gap inside counts twice and talk just after the dhikr is counted: QA-R5-02 (P2). |
| B-399 Fajr alarm card | **Verified.** Card under the next prayer (Today) and after the view (Week, Ramadan); words, black "Set it up" pill or "On · tomorrow 5:12 AM"; opens the alarm; only `RattilColors.ink`, `ink2` and white; home badge and hint, close remembered in SharedPreferences; fits 320 x 640 at 1.3x. |
| B-400 adhan inside the app | **Verified.** Files, hashes and licence match `SOURCE.md`; assets declared (chime too); only Gentle chime and Aaqib Azeez offered; Azeez is the default; ▶ plays `assets/adhan/adhan_azeez_short.mp3` with no download; the Android channel uses the raw sound and `keep.xml` keeps both; Fajr alarm offers "Adhan"; no generated religious text. Stale wording: QA-R5-03 (P3). Owner question: QA-R5-04. Phone steps: checklist R5.4. |

No P0 or P1 found.

### Commands and results

| Command | Result |
|---|---|
| `flutter analyze` (start, and again at the end on the developers' changed tree) | No issues found |
| `ls test/*_test.dart \| xargs -n 10 flutter test -j 1` (78 files, before my new files) | 8 groups, all passed: 761 passed, 1 skipped (R4-6 needs a clock ahead of UTC) |
| `TZ=Asia/Karachi flutter test test/qa_verify_r4_final_test.dart` (start and end) | 6 passed (R4-6 and R4-11 included) |
| `flutter test test/qa_verify_r4_final_test.dart` (UTC) | 5 passed, R4-6 skipped as designed |
| `TZ=Asia/Karachi flutter test -j 1 attendance_sheets_test qc_workspace_test admin_flow_test office_batch1_test` | 42 passed, 1 failed: `attendance_sheets_test.dart` "class rows name both marks" (the known UTC assumption, R5-10's job) |
| `flutter test -j 1` on `quran_player_bar_test companion_flow_test fast_dhikr_test tasbeeh_test fajr_highlight_test home_front_test prayer_place_alerts_test islamic_companion_test attendance_sheets_test academy_missed_test` | 154 passed |
| `flutter test -j 1` on `qa_verify_r4_final_test attendance_sheets_test qc_workspace_test admin_flow_test office_batch1_test learning_walk_test academy_missed_test oversight_test qa_verify_r5_adhan_test` (end, changed tree) | 78 passed, 1 skipped |
| `flutter test test/qa_verify_r5_test.dart` (new) | 7 passed, 2 failed (both B-398, QA-R5-02; listed) |
| `flutter test test/qa_verify_r5_adhan_test.dart` (new) | 4 passed |
| `python3 -I -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" .github/workflows/ci.yml` | parses |
| `sha256sum`, `ffprobe` on `app/assets/adhan/adhan_azeez*.mp3` | hashes equal SOURCE.md; 86.5 s and 27.6 s, mono, 64 kbps; raw copies identical |
| `RATTIL_CI_DB=ci_qa_r5 bash docs/team/db_checks.sh` | `DB CHECKS OK` |

New test files (tests only):
- `app/test/qa_verify_r5_test.dart`: B-284 for Parent, Teacher, QC; B-037 Learner's Today and Timetable (360 x 780, 320 x 640 at 1.3x) and QC Today; B-396 bar on Listen, Saved, Search; two B-398 probes (**failing, QA-R5-02**).
- `app/test/qa_verify_r5_adhan_test.dart`: B-400 voices offered and default; assets declared, raw copies identical and kept; SOURCE.md; preview plays the asset with no download.

### Findings

#### QA-R5-01 (P3) Before 5 AM on the 1st in Pakistan, the card says Submit opens "on 1 January" when it already is 1 January
- Where: `app/lib/features/qc/team_attendance_screen.dart:129-131`.
- Steps: phone in Pakistan time; 1 January 00:30 PKT (31 December 19:30 UTC); QC › Team. The screen (correctly) shows December as the current month.
- Expected: the time it opens in the phone's time, as QA-R4F-02 suggested, e.g. "Submit opens at 5:00 AM."
- Actual: "Submit opens on 1 January." on 1 January. Nothing is wrong with the lock or the data; only the words. Not a reopen reason.

#### QA-R5-02 (P2) Dhikr by voice: a phrase with a gap inside counts twice, and talk just after the dhikr counts
- Where: `app/lib/features/reader/tasbeeh_phrases.dart:383-391` (`DhikrTally.heardBurst`), `:404-410` (`_settle`); `BurstCounter` `minPause` 110 ms (`:260`); called from `voice_counter.dart:261`.
- Steps: `cd app && flutter test test/qa_verify_r5_test.dart --plain-name B-398`.
  1. A slow "Subhaan … Allah": 400 ms of voice, a 300 ms gap, 400 ms of voice; the recogniser writes the phrase once.
  2. Three "SubhanAllah" at a normal pace, written as three; half a second later two short words of other talk that the recogniser never writes as the phrase.
- Expected: 1; 3. (Backlog B-398, phone criterion: "a slow 'Subhaan ... Allah' with a gap inside is not counted twice".)
- Actual: 2; 5. Any dip of 110 ms or more inside one phrase makes two bursts, and every burst within 4 s of a word match is confirmed, so bursts can run ahead of the words. The 110 ms is what makes fast counting work, so tuning it on the phone will not fix this; the tally needs a limit (e.g. a burst counts only while the words also grow, or bursts confirmed by one match are capped). Reopened B-398.

#### QA-R5-03 (P3) Adhan wording still says the adhan is not in the app
- Where: `app/assets/adhan/SOURCE.md:9-10` (the chime "is the closed-app sound for 'Full adhan' and 'Short adhan' on Android") and `:30` ("No adhan recording is bundled or uploaded yet"); `app/lib/features/companion/adhan_settings_screen.dart:42` ("With the app closed the phone plays the bundled adhan sound. A downloaded voice plays in full while Rattil is open.") and `:126` ("App open: the full downloaded voice.").
- Steps: Prayer › Alerts › the ⓘ button, and the line under the alert modes, on Android.
- Expected: with Aaqib Azeez (the default) the closed-app sound is the adhan itself, with nothing to download.
- Actual: the screen and the source note talk about a "bundled sound" and a "downloaded voice", which no longer matches the default. Words only.

#### QA-R5-04 (P3, owner question) Fajr plays the normal adhan
- Where: `app/lib/data/companion/prayer_adhan.dart:83` (`inAppFajr = null`); `fajr_alarm.dart:37` (the alarm's "Adhan" is `adhan_azeez.mp3`).
- Expected/actual: by design until a Fajr recording is bundled, Fajr in "Full adhan" and the Fajr alarm's "Adhan" play the normal adhan, without "As-salatu khayrun min an-nawm". Put on the owner's checklist (R5.4.6) so the owner can decide; not a defect.

Note on B-400 "each voice row can be tapped to preview it": a row tap chooses the voice and the ▶ button on the row previews it. I took that as meeting the criterion.

### Phone checklist
`docs/team/phone_test_checklist.md`, new section "Round 5: owner requests of 26 Dec": R5.1 (B-396, 10 steps incl. Home, lock, notification ⏮ ⏯ ⏭ ✕, headset, a phone call, swiping the app away), R5.2 (B-398: 33 SubhanAllah and 34 Allahu Akbar fast, slow "Subhaan … Allah" expected 1, talk after, TV expected 0), R5.3 (B-399 card and hint), R5.4 (B-400: adhan at a prayer time with the app closed, silent mode, the Fajr alarm's "Adhan", iPhone).

## Verification: R5-3 to R5-12 (batches 2 to 6), 2026-12-26

Tree: commit ed0c0fd (branch claude/blissful-heisenberg-nf6p0b), clean at the start. Prompts: `dev_prompts/R5-3.md` to `R5-12.md`. I read the code of each item against its criteria, ran every check, and added probes where a criterion was not tested. Tests only; no product code changed.

### Verdicts

| Item | Backlog | Verdict |
|---|---|---|
| R5-3 failure alerts | B-301 | **Verified.** `_shared/log.ts` writes one JSON line (`level`, `fn`, `event_id`, `status`, `error`), strips emails, bearer tokens, key-like runs and card-like numbers, cuts at 300; used in every catch of `stripe-webhook`, `pk-webhook`, `livekit-webhook`, `push-dispatch` and on a non-2xx FCM reply. `run_health_check()` (security definer, service role only) opens one row and one notice per Admin per problem, updates `last_seen` quietly, clears and re-alerts; `cron.*`, `net.*` and `auth.audit_log_entries` are behind `to_regclass`. RLS: Admin select only. Wired in `db_checks.sh` and `ci.yml`; `dist/` rebuilt (a fresh build is byte-identical); go-live and README lines present. `deno check */index.ts` clean; `deno test _shared/` 22 passed. Gaps: QA-R5-06, QA-R5-07 (P3). |
| R5-4 plain errors, one destructive style | B-313, B-311 | **Verified.** `userMessage` maps by code only (42501, 23505/23P01, 22023/P0001/P0002, 40001, other → generic; `FunctionException` short `error`); `friendlyError` hides "No element", "Too many elements", "Bad state"; `LoadError` adds "If this keeps happening, tell the academy."; the `_errorText` copies and the copied `e.message` lines are gone (every `on PostgrestException` now calls `userMessage`); `requests_screen.dart:98` matches `e.code == '23P01'`. Red filled confirm on Delete account (`mustType: 'DELETE'`), Withdraw consent, End employment (`destructive: !active`), Cancel class, Cancel with refund, and the Cancel subscription page button; triggers are red text. Gap: two Admin cards still print the raw error, QA-R5-05 (P3). |
| R5-5 payroll reason, complaint actions | B-290 (closes B-167), B-306 | **Verified.** SQL `approve_payroll(p_month, p_reason)`: Admin only, 22023 without a 3+ character reason while a team with classes has no sheet, reason stored in `approve_reason` (check 3 to 200), readable by the Admin only (column grants plus `private.payroll_approve_reason` in `payroll_sheet`). App: black "Build payroll"; draft with a missing sheet: black "Approve anyway", the hint line, outlined "Rebuild"; the reason dialog refuses under 3 characters after the dialog (the prompt's allowed fallback: `mustType` is an exact match, not a length rule); status "Approved {day}" plus `payroll-reason`. Demo mirrors the server. Complaint page: one full-width black next step, left-aligned `Wrap` of text buttons, "Escalate to Admin" for the Coordinator, family words and no owner/due pills, Admin tab "Escalated (n)". |
| R5-6 Join shows the real state | B-302, B-129 (copy) | **Verified.** One `joinStateFor` on Home (`NextClassCard`) and Today; waiting is a disabled "Waiting for the QC" with "Opens when the QC starts the class.", `RattilColors.ink` and a 7 px dot (no warn colour); only the first not-finished class is black; later tap shows "{Name}'s class starts at … Join opens 10 minutes before."; `JoinRefresher` listens to `liveTickProvider('class_sessions')`, ticks every minute and refetches on resume. Dialogs: "Not started yet" (family and learner copy), "Not open yet" for in-app; no "Check again". `join_state_test.dart` passes in 5 time zones. |
| R5-7 office sign-in codes | B-299 (part 1) | **Verified (code, tests and DB check; live enrolment on the owner's checklist R5.7).** `session_aal()` reads `request.jwt.claims`; `is_office()`/`is_admin()` need `office_mfa_ok()`; setting off by default; `meeting_rooms` direct check fixed; `billing-portal` and `invite-staff` refuse a session without the code. App: `secondStepFor` (Admin, Coordinator only), router keeps them on `/second-step`, enrol/verify screens with the exact words, Settings switch with "Turn on sign-in codes?" and "Not used in the demo."; `mfaChallengeVerified` re-reads the level; `config.toml` has the MFA sections; go-live has the three lines. Gap: QA-R5-07 (P3). |
| R5-8 reports in pages, child chips | B-304, B-149 (chips) | **Reopened (todo).** Pages of 30 (cap 50), month headings, "Show older reports" / "That's every report.", chips, scoped homework marks and the one-row last-homework query all hold, but the page cursor is `starts_at < oldest loaded`, so a report that shares its start time with the last row of a page is never loaded: QA-R5-09 (P2). Fails "Nothing older than 30 days is lost". |
| R5-9 parent erase keeps records | B-033 | **Verified (code and DB check; the live deletion is on the owner's checklist R5.9).** `erase_parent` anonymises learners, blanks the profile, chat text "(deleted)", free text; keeps payments, refunds, notices (names replaced), consents, attendance, safeguarding; `parent_id = null`, `erased_at`, one `audit_log` row without personal data; the check loops every text/json column of every public table for the Khan family's names, email, phone and dates of birth after deleting the learners' and parent's logins. `delete-account` keeps the Stripe customer and logs each failure. App copy word for word, DELETE gate. `account_deletion_check.sql` passes. Design #782 stays open for B-034. |
| R5-10 homework this week; carried fixes | B-199, B-406, B-407, B-408 | **Verified.** Week = Monday 00:00 to Sunday 24:00 local, by calendar days; "This week: n of m done", "No homework this week yet.", buttons only this week, a collapsed read-only "Earlier homework (n)" that is closed each time; Home's card shows this week's newest or "No homework this week. Well done!". B-406: `attendance_sheets_test.dart` passes with no TZ, Asia/Karachi, Europe/London (also Dublin, Los Angeles, Toronto). B-407: one `_teacherMainAction` for the card and the hero (`hero-*` keys, FittedBox, no Join before the start). B-408: `playingChanged` from `playerStateStream`, ignored while loading or after completion; bar and media session follow; tests with a fake player pass. Phone call: checklist R5.1.9 updated. |
| R5-11 server input checks | B-404, B-377, B-402 | **Verified.** `canonical_tz` maps the US, Canada, GB/Eire and Kiev names; onboarding stores the mapped zone, unknown falls back; minutes: column check 0-300, `send_daily_report` accepts null and refuses outside 1-180 with the message, "Send after" uses `time_for`; text limits on names, lesson log, QC notes, complaint/request text and concern context (`input_limits_check.sql`). App: "Home time zone · place · Change", country zone lists, check line, digits only (3), "1 to 180 minutes", "Use 1 to 180 minutes." with Send disabled, empty sends null, no "0 minutes taught". New gap in the agreed design: QA-R5-08 (P2). |
| R5-12 errors, safe sign-out, chat offline | B-327, B-326, B-382 | **Verified (code and tests; offline steps on the owner's checklist R5.12).** `setUpErrorHandlers()` first in `main()`; ring buffer of 20 with type, where, time only; release `ErrorWidget` card. `signOut()` never throws, falls back to a local sign-out, clears the drift copy and the three draft prefixes (they match `class_report_screen.dart:27`, `lesson_log_screen.dart:32`, `answer_composer_screen.dart:24`), ends on Welcome; `sessionEnded()` runs once (`_ending` guard). Chat: `markRead` errors reported, participants failure gives "Academy", the live-stream error keeps the list with "Offline. Showing saved messages." The dev log's one departure (an offline token refresh does not sign out) is reasonable and noted. |
| B-398 fast dhikr (QA-R5-02 fix) | B-398 | **Verified (code and tests; phone check with the owner, R5.2).** QA's two B-398 tests now pass; new probes: even paces (560/280, 500/400, 440/360, 600/500, 400/400 ms) still give 33 bursts for 33 phrases, so the slow-phrase join does not merge normal repetitions. |

### Re-check of QA-R5-01 to QA-R5-04

| Finding | Now |
|---|---|
| QA-R5-01 (P3) "Submit opens on 1 January" on 1 January before 5 AM PKT | **Still open** (`team_attendance_screen.dart:129-131` unchanged). Words only. |
| QA-R5-02 (P2) dhikr gap and talk after | **Fixed** (B-398 above). |
| QA-R5-03 (P3) adhan wording | **Fixed in the app** (`adhan_settings_screen.dart:42`, `:126` now say the adhan is inside the app). Left in `SOURCE.md:52-60`: the download table still lists `madinah.mp3` "to be supplied", next to the bundled Madinah; see QA-R5-10. |
| QA-R5-04 (owner question) Fajr plays the normal adhan | **Still open**: `inAppFajr = null`; with Madinah as the default, Fajr plays the Madinah adhan without "As-salatu khayrun min an-nawm". Owner checklist R5.4.6. |

### Adhan files (commit f1eddfb)

`sha256sum` of every `app/assets/adhan/*.mp3` equals the SHA-256 in `SOURCE.md` (Madinah, Madinah short, Calm adhan, Calm adhan short, Aaqib Azeez, Aaqib Azeez short, the chime), and each Android `res/raw` copy is byte-identical. Durations (`ffprobe`): Madinah 185.6 s / 35.0 s, Calm 153.2 s / 16.5 s, Azeez 86.5 s / 27.6 s, all mono 64 kbps, as `SOURCE.md` says. All six are declared in `pubspec.yaml` and kept by `keep.xml`. Madinah is the default (`defaultMuezzinId = 'madinah_nabawi'`), and the CC BY 3.0 author is credited under the voice in the app. New test: `qa_verify_r5_batches_test.dart` "B-400 SOURCE.md lists every in-app adhan file with its real SHA-256". Note: the Madinah and Calm files come through a third-party trimmed copy; `SOURCE.md` gives that copy's SHA-256, not the Commons original's SHA-1 as for Azeez, so the chain to Commons is by licence check only (part of QA-R5-10).

### Commands and results

| Command | Result |
|---|---|
| `flutter analyze` (start, and after the new tests) | No issues found |
| `ls test/*_test.dart \| xargs -n 10 flutter test -j 1` (93 files, before my new file) | 10 groups, all passed: 924 passed, 1 skipped (R4-6 needs a clock ahead of UTC) |
| `flutter test -j 1 test/qa_verify_r5_batches_test.dart test/qa_verify_r5_adhan_test.dart test/qa_verify_r5_test.dart` | 19 passed, 4 failed (listed below) |
| `TZ=<zone> flutter test -j 1` on `attendance_sheets_test homework_this_week_test join_state_test reports_paging_test payroll_actions_test onboarding_zone_test minutes_taught_test teacher_card_actions_test qa_verify_r4_final_test qa_verify_r5_test`, zone = Asia/Karachi, Europe/London, Europe/Dublin, America/Los_Angeles, America/Toronto | All passed in each zone (105 in Karachi; 104 + 1 skipped elsewhere) |
| `RATTIL_CI_DB=ci_qa bash docs/team/db_checks.sh` | `DB CHECKS OK`, with HEALTH ALERTS, PAYROLL REASON, OFFICE MFA, PARENT ERASE and INPUT LIMITS CHECK PASSED; one-file install 69 tables |
| `scripts/build_database_file.sh <scratch file>` then `cmp` with `dist/rattil_database.sql` | identical (dist is up to date) |
| `cd supabase/functions && deno check */index.ts` | clean |
| `deno test _shared/` | 22 passed |
| `sha256sum`, `ffprobe` on `app/assets/adhan/*.mp3` and `res/raw/*.mp3` | as above |

New and changed test files (tests only):
- New `app/test/qa_verify_r5_batches_test.dart`: B-400 SHA-256 of every in-app sound against `SOURCE.md`; B-398 even-pace probes (5); R5-8 page boundary (**fails, QA-R5-09**); R5-11 valid phone zone outside the list (**fails, QA-R5-08**); R5-4 Admin companion and Read side cards (**2 fail, QA-R5-05**).
- `app/test/qa_verify_r5_adhan_test.dart`: the first test's title now says Madinah is the default (its expectations were already updated in f1eddfb).

Failing on purpose (4), each listed:
1. `qa_verify_r5_batches_test.dart` "R5-8 reports in pages two classes at the same time on a page boundary are both reached with Show older reports" (QA-R5-09, P2, reopens R5-8).
2. `qa_verify_r5_batches_test.dart` "R5-11 a valid phone zone outside the list preselects a zone with the same time" (QA-R5-08, P2, design change asked; not a reopen).
3. `qa_verify_r5_batches_test.dart` "R5-4 Admin settings cards never show a database error Islamic companion card" (QA-R5-05, P3).
4. `qa_verify_r5_batches_test.dart` "R5-4 Admin settings cards never show a database error Read side card" (QA-R5-05, P3).

### Findings

#### QA-R5-09 (P2) Reports paging skips a report that starts at the same time as the last row of a page
- Where: `app/lib/data/reports_repository.dart:260` (`q.lt('starts_at', before)`), `:593` (Demo `isBefore(before)`), cursor at `:791` and `:802` (`_oldest = …last.startsAt`).
- Steps: `cd app && flutter test test/qa_verify_r5_batches_test.dart --plain-name "R5-8"`. 29 reports on separate days, then two that start at the same moment (two children of one family, or two learners of one QC, at 5:00 PM), then 5 older. Load the first page, then "Show older reports" until the end.
- Expected: all 36 reports, both of the same-time pair.
- Actual: 35; `same-b` is never loaded. The first page ends on one of the pair; the next page asks for `starts_at < that time`, so its twin is skipped. Parents with siblings in the same slot and QCs with parallel classes lose reports silently, which is what R5-8 set out to stop.
- Fix idea: ask `starts_at <= before` (the pager already drops rows it has seen by `sessionId`), or use the pair (`starts_at`, `session_id`) as the cursor.

#### QA-R5-08 (P2) A valid US or Canadian phone zone outside the short list is replaced by the country's first zone
- Where: `app/lib/features/parent/onboarding/onboarding_controller.dart:81` (`zoneFor`: not in the list → `list.first.id`); lists at `:18` and `:27`.
- Steps: `flutter test test/qa_verify_r5_batches_test.dart --plain-name "R5-11"`. Or phone zone America/Moncton (New Brunswick), country Canada; or America/Boise (Idaho), country United States.
- Expected: the zone in the list with the same time now (Halifax; Denver), or the phone's own valid zone kept, as before R5-11.
- Actual: St. John's (Newfoundland, 30 minutes off) and New York (2 hours off), with only "Check this is where you live." Before R5-11 these valid zones were sent and stored as they are, so this is a regression for those families (also America/Detroit, Indiana, Kentucky, Whitehorse, Glace_Bay …; Detroit and Indiana happen to match New York). The prompt asked for "the first zone", so this is a design change to decide (PM), not a developer reopen. Toronto would also be a safer Canadian fallback than St. John's.

#### QA-R5-05 (P3) Two Admin settings cards still print the raw error
- Where: `app/lib/features/companion/admin_companion_card.dart:20` ("Could not save: $e") and `:32` ("Could not load the companion settings: $e"); `app/lib/features/reader/admin_read_side_card.dart:44` ("Could not load the Read side: $e").
- Steps: `flutter test test/qa_verify_r5_batches_test.dart --plain-name "R5-4"`, or Admin › Settings offline (phone R5.13.5).
- Expected: `userMessage(e)` / `LoadError.reason(e)`, a plain sentence.
- Actual: `PostgrestException(message: relation "public.app_settings" does not exist, code: 42P01, details: null, hint: null)` on screen. Admin only, so P3; R5-4's literal criterion (`e.message`) holds, which is why it is not a reopen.

#### QA-R5-06 (P3) Push failures inside a 200 reply do not raise a health alert
- Where: `supabase/functions/push-dispatch/index.ts:109-119` (counts `failed` and returns 200); `claim_pushes` (`supabase/migrations/20261220000800_notifications_privacy.sql:69`) sets `pushed_at` before the send.
- Steps: FCM refuses every message with 401/403/500 (for example the FCM API turned off, or a sender mismatch) while the OAuth token still works.
- Expected: "Push messages are failing" for the Admin.
- Actual: each failure is logged (good), but the reply is 200 so `net._http_response` has no 4xx/5xx, and the notices already have `pushed_at`, so neither `push_http_errors` nor `notifications_stuck` fires. A broken key that fails at the token step does give a 500 and is caught. Fix idea: answer 502 when `failed > 0 && sent == 0`, or keep `pushed_at` null for failed sends.

#### QA-R5-07 (P3) Two office Edge Functions ignore the code rule
- Where: `supabase/functions/payment-status/index.ts:15` and `supabase/functions/livekit-token/index.ts:49` (`check: true`) check the role with the service role, without `officeCodeMissing()` (which `billing-portal` and `invite-staff` use).
- Steps: with `office_mfa_required` on, an Admin session at `aal1` calls `payment-status`.
- Expected: 403, as the other office functions.
- Actual: the Admin's payment set-up (which secrets are set, key mode, webhook URLs; "Test connection") is returned. No secret values leak, so P3.

#### QA-R5-10 (P3) `SOURCE.md` still lists a downloadable "Madinah" to be supplied
- Where: `app/assets/adhan/SOURCE.md:55` (`madinah.mp3 … to be supplied`) and `app/lib/data/companion/prayer_adhan.dart` (`Muezzin(id: 'madinah', …)`, not offered).
- Expected: one Madinah, the bundled one; the download table without it (or renamed if a Fajr recording is planned). Also record the Commons original's checksum for the Madinah and Calm files, as for Azeez.
- Actual: two "Madinah" entries; words only, nothing reaches the user (unlicensed voices are not offered).

No P0 or P1 found.

### Not in this pass
R5-1 (B-288, B-378, B-403, B-405) and R5-2 (B-289, B-312, B-315, B-317) are still **done**, not verified: the R5-0 pass above checked the R4 fixes and the owner's requests, not the Batch 1 tasks. They need their own verify pass.

## Verification: R5-1 and R5-2 (Batch 1), 2026-12-27

Prompts: `dev_prompts/R5-1.md`, `dev_prompts/R5-2.md`; process `dev_prompts/R5-0-qa.md`. Tree: commit ed0c0fd plus the working-tree changes of the developer fixing QA-R5-05/08/09 (none of them in the R5-1 or R5-2 files except `reports_repository.dart`, where `recordClassAttendance` was read as it is now). Tests only; no product code changed.

### Verdicts

| Item | Backlog | Verdict |
|---|---|---|
| R5-1 attendance sheet hints | B-288 | **Verified.** `learnerHint()` (`attendance_sheet.dart`): "Joined 4:47 PM · left 5:15 PM" / "Joined 4:47 PM" when a time is set, "Tapped Join class at …" when only the learner's own Join exists, "Has not tapped Join class in the app" only when neither. Buttons "In 4:47 PM" / "Out 5:15 PM" ("In" / "Out" with no time), `maxLines: 1` in a `FittedBox(scaleDown)`; one line at 360 x 780 and 320 x 640 at 1.3x (the sheet now scrolls). `teacherJoinLine(chosen: …)`: "Suggested: Absent (not joined 20 min after start)" (and Late, Present) only while the QC has not chosen; then only the facts, no "→ Absent". `if (!mounted) return;` before every `setState` after an `await` (`_pickTime`, the three catch blocks, `finally` checks `mounted`). Chips, Save and title unchanged. Colours: `RattilColors.warn` is `ink2`, no amber. |
| R5-1 one call | B-378 | **Verified.** `public.record_class_attendance` (security definer, `search_path = ''`, revoked from public/anon, granted to authenticated/service_role) runs `record_attendance` for the learner, then the Teacher: one transaction. Checked by `attendance_one_call_check.sql` (both saved; Teacher part forced to fail leaves every row unchanged and no credit; Teacher, parent and learner get 42501) and by my extra probe: QC of the other team (Bilal's QC …22) gets 42501; a submitted month refuses with 42501 and nothing changes; null learner mark gives 22023 "Mark the learner first"; anon gets "permission denied". The office is still allowed by `is_class_qc` (unchanged rule since R4). The sheet makes one call (`attendance_sheet_hints_test` counts it). Supabase sends UTC ISO times; the demo checks start, month lock and leave-before-join first, then saves both (new QA tests: a submitted month saves neither; no Teacher mark keeps the earlier one, as the server). |
| R5-1 probe 27 | B-403 | **Verified.** `qa_verify_r2_probe.sql` moves `aisha_class` an hour into the past; a copy of the probe that prints the caught error shows `P27 caught: This feature is turned off for your account`; no `inconclusive 27`. |
| R5-1 assessments | B-405 | **Verified** (owner question Q5-6 on payroll/refund still open, as the backlog says). An assessment gets no `makeup_credits` row, either missed by `mark_academy_missed()` or with an absent/excused Teacher; the parent and the learner login get "Assessment class did not run" with the exact body; each Coordinator gets "Book a new assessment time" (time via `time_for`); once per class by the `assessment_misses` primary key; a second run sends nothing; no "free makeup" notice; `cancel_by_academy` raises 22023 with the exact words and the app hides the button (`canCancelByAcademy`: `!c.isAssessment`). `assessment_misses` has RLS, office read only, clients cannot write. The app shows such a class as "Assessment", never "free makeup". |
| R5-2 QC detail | B-289 | **Verified.** Rows' first line "Wed 23 Dec · 3:15 PM" (`oversight_screens.dart:789`), the learner on the line under it (the prompt's allowed form); `showRemind: false` on this page; app bar "Remind Usman"; "score" under the number (bodySmall, ink2). Fits 320 x 640 at 1.3x. Note QA-R5-12. |
| R5-2 dates in lists | B-312 | **Verified.** Daily rows and "To score" rows use `dateTime()`; no Today/Yesterday in any row. The Admin's Reports page is the same `ReportsList(forParent: false)`, so the Admin sees the same rows. Note QA-R5-13 (scored assessment rows have no date; outside the R5-2 files). |
| R5-2 Write pill, weekly heading | B-315 | **Verified.** `WritePill`: `RattilColors.ink` fill, white w600, radius 999, 10 x 4; 44 px target where it is the action (Weekly). The old `StatusPill('Write', warn)` and the tonal button are gone. "Week of 21 Dec – 27 Dec" on its own line with no-break spaces inside each date, the switch below it; the last line is never a lone word at 320 x 640, 1.3x. |
| R5-2 tiles and time menu | B-317 | **Verified.** Tiles "Classes", "Live", "Late", "Done", one line (`maxLines: 1`, `softWrap: false`, `FittedBox`), also the Admin dashboard and Requests tiles; Late empty text kept. Menu: heading "Show first", "Automatic" / "Pakistan time first" / "Family's time first", tooltip "Which time shows first", stored keys kept. Cards keep "8:05 PM UK · 1:05 AM PKT" (each time names its place). The backlog line for B-317 says "8:05 PM your time"; the R5-2 prompt (later, from the PM) says keep the place names, so I checked against the prompt. The Admin dashboard tile still says "Late or missed" (QA-R5-14, P3). |

R5-1 and R5-2 are **verified**. Nothing reopened. No P0 or P1 found.

### Commands and results

| Command | Result |
|---|---|
| `flutter analyze` | No issues found |
| `flutter test -j 1 attendance_sheet_hints_test teaching_fixes_test attendance_rules_test qc_workspace_test ux_batch2_test academy_missed_test learning_walk_test` | 97 passed |
| `flutter test -j 1 office_dates_test oversight_test office_ux_test admin_flow_test coordinator_flow_test nav_large_text_test` | 77 passed |
| `flutter test test/qa_verify_r5_batch1_test.dart` (new) | 4 passed |
| `TZ=<zone> flutter test -j 1 attendance_sheet_hints_test office_dates_test qa_verify_r5_batch1_test teaching_fixes_test`, zones Asia/Karachi, Europe/London, Europe/Dublin, America/Los_Angeles, America/Toronto | London, Dublin: 51 passed. Karachi, Los Angeles, Toronto: 50 passed, 1 failed: `teaching_fixes_test.dart` "B-139 choosing Late for the learner asks the join time and shows the minutes" (QA-R5-11; test-only, pre-existing) |
| `TZ=<zone> flutter test -j 1 attendance_rules qc_workspace ux_batch2 academy_missed oversight office_ux admin_flow coordinator_flow teacher_workspace`, Asia/Karachi and America/Toronto | 88 passed in each |
| `RATTIL_CI_DB=ci_qa bash docs/team/db_checks.sh` | `ATTENDANCE ONE CALL CHECK PASSED`, `QA VERIFY R2 PROBES PASSED`, `ONE-FILE INSTALL PASSED (69 tables)`, `DB CHECKS OK` |
| r2 probe run alone on `ci_qa` (and a scratch copy printing probe 27's error) | no `inconclusive 27`; "This feature is turned off for your account" |
| Scratch SQL probe (other-team QC, submitted month, null mark, anon) on `ci_qa`, rolled back | 42501, 42501 with rows unchanged and no credit, 22023, permission denied |
| `scripts/build_database_file.sh <scratch>` then `cmp` with `dist/rattil_database.sql` | identical |
| `python3 -I -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" .github/workflows/ci.yml` | parses; step "Check attendance is saved in one call (R5-1)" present |
| `ls test/*_test.dart \| xargs -n 10 flutter test -j 1` (95 files, my new file included, on the tree with the other developer's in-progress fixes) | 10 groups, all passed: 940 passed, 1 skipped (R4-6 needs a clock ahead of UTC) |

New test file (tests only): `app/test/qa_verify_r5_batch1_test.dart`: R5-1 demo refuses a submitted month and saves neither mark; R5-1 demo keeps the earlier Teacher mark when none is sent; R5-1 closing the sheet during a slow save leaves the page under it and throws nothing; R5-2 `WritePill` is black with white w600 text. All pass.

### Findings

#### QA-R5-11 (P3) The B-139 sheet test fails in Pakistan, US and Canadian time zones
- Where: `app/lib/features/qc/attendance_sheet.dart:93` (`initial: _selfJoined?.toLocal() ?? clock.now()`) and `:62` (`?? clock.now()`), read by `TimeOfDay.fromDateTime`; test `app/test/teaching_fixes_test.dart:155-166`.
- Steps: `cd app && TZ=Asia/Karachi flutter test test/teaching_fixes_test.dart --plain-name "B-139 choosing Late"` (also America/Los_Angeles, America/Toronto).
- Expected: passes in every zone (CHARTER: tests do not depend on the time; R5-10 did this for `attendance_sheets_test`).
- Actual: "Bad state: No element" at line 164: no `learner-late` text. The test clock is UTC, so the picker opens at the UTC hour and `_onClassDay` reads it as local time: the join lands hours before the class. On a phone `clock.now()` is already local, so users are not affected. Pre-existing since B-139 (the same lines are in 5817657), not an R5-1 reopen. Fix idea: `clock.now().toLocal()` in both places.

#### QA-R5-12 (P3) The QC detail rows give the time without saying whose time
- Where: `app/lib/features/office/oversight_screens.dart:789`.
- Steps: Coordinator with a UK phone › QCs › Usman.
- Expected (R5-2 goal "the time does not say whose time it is"): a place, as on the monitor ("3:15 PM UK · 8:15 PM PKT").
- Actual: "Wed 23 Dec · 3:15 PM", the phone's time, no place. This is what the prompt asked for, so not a reopen; a later polish item.

#### QA-R5-13 (P3) Scored assessment rows have no date
- Where: `app/lib/shared/reports_list.dart:338-341` (`_AssessmentList`: title the learner, subtitle level · course · Sent/Draft).
- Steps: QC Sana › Reports › Assessment (also the Admin's Reports page).
- Expected: the class day, as every other report row ("Thu 24 Dec, 4:00 PM").
- Actual: no date, so two assessments of one learner cannot be told apart. Outside the R5-2 files.

#### QA-R5-14 (P3) The Admin dashboard tile still reads "Late or missed"
- Where: `app/lib/features/admin/admin_screens.dart:75`.
- Steps: Admin › Home: the tile reads "Late or missed"; tap it: the monitor opens on its "Late" tile.
- Expected: one word for one filter ("Late"), as R5-2 renamed it on the monitor.
- Actual: two names for the same filter. It fits (one line, scaled), so B-317's criterion holds. Words only.

### Phone checklist
New section "Round 5: Batch 1 (QA verify, 27 Dec)" in `phone_test_checklist.md`: R5.14 (the QC's attendance sheet, R5-1) and R5.15 (dates and times in office and QC lists, R5-2).
