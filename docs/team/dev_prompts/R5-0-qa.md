# R5-0 (QA): re-verify the lead's R4 fixes and check the owner requests of 26 Dec

Runs beside Batch 1 · QA engineer (not a developer) · No product code changes

You are the QA engineer on Rattil, a Flutter + Supabase app for a Quran academy. Work in `/home/user/rattil-ui` (the repo root; the app is in `app/`). Do not commit or push; the lead does. Do not change product code in `app/lib` or `supabase/migrations`. You may add or change test files and write in `docs/team/`.

## Goal
Six things were built or fixed after your last pass and nobody has checked them: the lead's fixes of your two reopened items (B-037 and B-279), the lead's R4-13 chat fix and R4-15 CI change, and the owner's four requests of 26 Dec (the Quran player in the notification panel, fast dhikr counting, the Fajr alarm card and the adhan inside the app). The owner tests the APK on a phone, so anything that only a phone can show must go on the owner's phone checklist with exact steps.

## What to check

### 1. B-279 (R4-6) and QA-R4F-02, attendance sheets in Pakistan time
- Lead's fix: `app/lib/features/qc/team_attendance_screen.dart` takes the month in UTC (dev_log "2026-12-26 · Lead: QA-R4F-01 and QA-R4F-02 fixed").
- Run `cd /home/user/rattil-ui/app && TZ=Asia/Karachi flutter test test/qa_verify_r4_final_test.dart --plain-name R4-6` (it must now pass) and the same without `TZ`.
- Check every R4-6 criterion in `docs/team/backlog.md` (B-279) again, at 360 x 780 (1.0x) and 320 x 640 (1.3x).
- Known: `attendance_sheets_test.dart` "class rows name both marks" fails under `TZ=Asia/Karachi` because the test assumes UTC. That is R5-10's job, not a reopen reason.
- Set B-279 to **verified**, or reopen it with the reason.

### 2. B-037 (R4-11) and QA-R4F-01, the Learner's Today
- Lead's fix: `app/lib/features/learner/learner_tabs.dart` never picks a class that will not run as the next class, and shows it greyed with "Cancelled by the academy · free makeup".
- Run `flutter test test/qa_verify_r4_final_test.dart --plain-name R4-11` (must pass) and walk it in the demo: Coordinator › Classes › a late class › Cancel by academy, then sign in as the learner Aisha › Classes › Today.
- The open criterion was "such a class shows 'Cancelled by the academy · free makeup' on every role's Today and Timetable". Check all roles once more.
- Set B-037 to **verified**, or reopen it with the reason. QA-R4F-05 (assessments) is R5-1's job, not a reopen reason.

### 3. R4-13 (B-284) and R4-15 (B-286), done by the lead
- B-284: demo, Parent › Messages › Maryam (no messages) › Back: the list still shows, with no "No element" (design #312, #661, both P0). Also try it as the Teacher and the QC.
- B-286: `.github/workflows/ci.yml` has `concurrency` with `cancel-in-progress: true` and `paths-ignore: ['docs/**', '**/*.md', '.claude/**']`; it parses with `python3 -I -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))" .github/workflows/ci.yml`.
- Set each to **verified**, or reopen it.

### 4. B-396, one Quran player (commit df1638c)
- Read the B-396 criteria in `backlog.md` and the dev log entry "Developer A: B-396".
- Run `flutter test -j 1 test/quran_player_bar_test.dart test/companion_flow_test.dart`.
- In the demo: Quran › Listen › Al-Faatiha: you stay on "Choose what to hear" and the bar appears. ⏯ pauses and plays. Tapping the bar opens Read at the playing ayah. The bar shows on Listen, Saved and Search. ✕ stops and hides it. It fits 320 x 640 at 1.3x.
- Read `app/lib/features/reader/quran_media_session.dart`: the notification has Previous, Play/Pause, Next and Stop; Stop ends playback and removes the notification.
- Known gap: a phone call pauses the sound but the player still says "playing". R5-10 fixes it; do not reopen for it.
- The criterion "On a phone…" cannot be checked here. Add it to `docs/team/phone_test_checklist.md` (step 5 below). If everything else holds, mark B-396 **verified (code and tests; phone check with the owner)**.

### 5. B-398, fast dhikr, and B-399, the Fajr alarm card
- `flutter test -j 1 test/fast_dhikr_test.dart test/tasbeeh_test.dart test/fajr_highlight_test.dart test/home_front_test.dart`.
- B-399 in the demo: Prayer › Times shows the "Fajr alarm" glass card right under the next prayer, with "Wakes you until you take your wake-up photo" and "Set it up" (black pill) or "On · tomorrow 5:12 AM". It opens the Fajr alarm screen. It is monochrome, with no yellow, amber, gold or orange. It fits 320 x 640 at 1.3x. The companion home shows the hint, and its close button is remembered.
- B-398: read `app/lib/features/reader/voice_counter.dart` and `tasbeeh_phrases.dart` against the criteria (110 ms dip, 150 ms minimum, 4 s window, max of words and bursts, no double count). Speech is on a phone only.
- Mark B-399 **verified** or reopen it. Mark B-398 **verified (code and tests; phone check with the owner)** or reopen it.

### 6. The adhan inside the app (commit df1638c), new backlog item B-400
- Files: `app/assets/adhan/adhan_azeez.mp3`, `adhan_azeez_short.mp3`, `app/assets/adhan/SOURCE.md`, `app/android/app/src/main/res/raw/adhan_azeez*.mp3`, `app/android/app/src/main/res/raw/keep.xml`, `app/lib/data/companion/prayer_adhan.dart`, `app/lib/data/companion/prayer_alerts_native.dart`, `app/lib/features/companion/adhan_settings_screen.dart`, `app/lib/data/companion/fajr_alarm.dart`.
- Check:
  - [ ] `SOURCE.md` names the recording, its source page and the licence (CC0). The MP3s are the files it names (sizes match).
  - [ ] The assets are declared in `app/pubspec.yaml`, and the prayer chime is declared too.
  - [ ] Prayer › Adhan settings lists only the voices that are in the app. Aaqib Azeez is the default. Each voice row can be tapped to preview it. The preview plays the asset with no download.
  - [ ] The Android notification sound for adhan mode is the raw resource, so it plays with the app closed. `keep.xml` keeps both raw files.
  - [ ] The Fajr alarm offers an "Adhan" sound.
  - [ ] `flutter test -j 1 test/prayer_place_alerts_test.dart test/companion_flow_test.dart test/islamic_companion_test.dart` passes.
  - [ ] Nothing generates or types religious text. The adhan is a licensed recording, not made by us.
- Record the result under B-400 in `backlog.md` (verified, or reopened with the reason).

### 7. The owner's phone checklist
Add a section "Round 5: owner requests of 26 Dec" to `docs/team/phone_test_checklist.md`. Write numbered steps, each with what should happen, for:
- B-396: start a surah, press Home, then lock the phone. It keeps reciting. Use the notification's ⏮ ⏯ ⏭ ✕ and a headset button. Take a phone call during the recitation: after the call, the bar shows paused (after R5-10) and ⏯ resumes it.
- B-398: say 33 "SubhanAllah" fast and 34 "Allahu Akbar" fast. Say one slow "Subhaan … Allah" with a gap. Leave the TV on. Write the expected counts.
- B-399: the card and the hint.
- B-400: an adhan at a prayer time with the app closed. The Fajr alarm with the "Adhan" sound.

## Commands
- `export PATH=/opt/flutter/bin:$PATH; cd /home/user/rattil-ui/app && flutter analyze`
- The named test files above, each with `flutter test -j 1`.
- The whole suite in groups of 10: `cd /home/user/rattil-ui/app && ls test/*_test.dart | xargs -n 10 flutter test -j 1`
- `TZ=Asia/Karachi flutter test test/qa_verify_r4_final_test.dart`
- No database change is expected. Run `RATTIL_CI_DB=ci_qa_r5 bash /home/user/rattil-ui/docs/team/db_checks.sh` once, to confirm the base is green (`DB CHECKS OK`).

## Do not change
- Product code (`app/lib`, `supabase/migrations`, `supabase/functions`). If something is broken, reopen it with steps; do not fix it.
- Files the Batch 1 developers are changing now: `app/lib/features/qc/attendance_sheet.dart`, `app/lib/data/reports_repository.dart`, `app/lib/features/office/oversight_screens.dart`, `app/lib/core/office_time.dart`, `app/lib/features/qc/qc_reports_lists.dart`, `app/lib/features/qc/weekly_report_screen.dart` and the migrations.
- The owner's rules: Style A (frosted glass, monochrome, black or charcoal text, black pills); no yellow, amber, gold or orange; never type or generate religious text; never change Quran text or the KFGQPC fonts; no secrets in files.

## Write up
- Add a section "Round 5: re-verify and owner requests" to `docs/team/qa_verify_r4.md`. Give one verdict line per item (B-279, B-037, B-284, B-286, B-396, B-398, B-399, B-400), then the commands you ran and their results, then any new finding as `QA-R5-0n` with where, steps, expected and actual.
- Set each item's status in `docs/team/backlog.md`.
- Append a short entry at the end of `docs/team/dev_log.md`: "2026-12-xx · QA: R5-0 re-verify".
