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
