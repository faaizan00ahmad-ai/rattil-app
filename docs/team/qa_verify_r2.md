# QA verify, round 2

Owner: qa-engineer. Checked at HEAD 5be8be0 (after the three parallel branches met: scholars + deletion + install, modules, companion).

## Checks run

| Check | Result |
|---|---|
| `flutter analyze` | No issues |
| `flutter test` (real clock) | 166 passed |
| `flutter test --dart-define=RATTIL_TEST_CLOCK=2026-12-21T07:55:00Z` (winter morning) | 166 passed |
| `flutter test --dart-define=RATTIL_TEST_CLOCK=2026-06-26T23:50:00Z` (BST, Friday, just before midnight) | 166 passed |
| `RATTIL_CI_DB=qa_r2 docs/team/db_checks.sh` | every check PASSED, `ONE-FILE INSTALL PASSED (55 tables)`, `DB CHECKS OK` |
| New: `app/test/qa_verify_r2_test.dart` | 3 tests, **all 3 fail on purpose** (QA-R2-01, -02, -03 below) |
| New: `supabase/tests/qa_verify_r2_probe.sql` | **fails on purpose**: HOLES 7 8 20 21 22 23 24 25 26 27 28 29 30. **Not wired into db_checks.sh** (wire it in once it passes) |

The new probe also passes these checks: no double booking across time zones (one instant written as London, New York and Karachi times); slots follow the scholar's zone across the BST change on 2027-03-28; a child learner can't ask or book; only the Admin can publish to the library, and an unapproved answer never shows; another family's class video options, module map and person settings are private.

## Verdicts

| Item | Verdict |
|---|---|
| B-067 video switches + leftovers | **VERIFIED** |
| B-068 Modules & permissions | **FAILED** (reopen: todo) |
| B-071 Scholars | **VERIFIED**, with new findings QA-R2-06 and -07 (new items, not a reopen) |
| B-072 Reader deletion | **VERIFIED** (P3 notes QA-R2-12 and -13) |
| B-073 One-transaction install | **VERIFIED** |
| B-078 Public companion | **PARTIAL** |

### B-067: VERIFIED
- Every combination, refusals and non-office refusal: `video_check.sql` passes. A QC can start one class on Meet and one in the app; `class_join_info`, the livekit-token provider rule and `mark_no_shows` (in-app only) are checked there.
- Flutter: `video_options_test.dart` (Start sheet shows Meet only / in-app only / both; Join opens Meet or the in-app room; 360 x 780). The leftovers (monitor "started", learner Home wording) have 3 tests there too, and `monitor_in_app_start` is covered in `video_check.sql`.
- README, RELEASE, the dist rebuild and CI are all in place. The livekit-webhook ignores `scholar-*` rooms, so scholar calls don't write class attendance.

### B-068: FAILED (reopen)
The listed checks pass (`modules_check.sql`, 11 tests in `modules_test.dart`). But the item's model says "every RPC behind a module refuses", and the owner asked for every module to be switchable. Several switches the Admin can flip in Modules & permissions do nothing, on the server, in the app, or in both. Repro for each: `supabase/tests/qa_verify_r2_probe.sql` (HOLE n) and `app/test/qa_verify_r2_test.dart`.
1. **Scholar modules have no effect anywhere** (HOLES 20 to 22, 24 to 26; QA-R2-01, -02). Steps: Admin, then Modules, then Readers: Ask a scholar, Book a call and Q&A library Off. The reader still has the Scholars button with all three tabs, and `ask_scholar`, `book_scholar_call` and `qa_library()` all work. The same happens with Ask a scholar Off for **everyone**: Modules writes `module_settings`, but the RPCs read only `ask_scholar_enabled` (`supabase/migrations/20261233000100_scholars.sql:418`, `:714`, `:652`). The app reads only `scholarSettingsProvider` (`app/lib/data/scholars_repository.dart:1233-1237`, `app/lib/features/scholars/scholars_screen.dart:83-87`). With Answer questions / Calls Off, a scholar still answers and edits call settings (`:535`, `:336`). The demo repository doesn't refuse either. The result is two switches for one feature (Settings, Scholars, and Modules) that disagree. The merge commit says "scholar tabs follow their modules", and only the scholar's own two tabs do. The README still says these modules "work once the Scholar role exists" (`README.md:205-207`).
2. **Learner app logins Off is bypassed through the Edge Function** (HOLE 28). The guard is a trigger on `students.user_id`, but `learner-login` links the login as service_role, and `private.require_module` returns early when `auth.uid()` is null (`supabase/migrations/20261241000100_modules.sql:206-208`, `:467-469`; `supabase/functions/learner-login/index.ts:54`). PIN resets never touch the database. Steps: Learner app logins Off for Ahmed, then POST `learner-login` `{student_id, pin}` with Ahmed's token: the login is created. Expected: 403 "turned off".
3. **Read Quran Off for a person: they can still save notes** (HOLE 23). The `companion_notes` policies check only the global `read_side_on('quran')` (`supabase/migrations/20261250000100_companion.sql:93-96`), while bookmarks are refused (the trigger).
4. **Team attendance (QC) and Learn with a teacher (reader) aren't enforced** (HOLES 27, 29): `record_attendance` and `become_parent` work with the module Off. The dev log lists some read-only modules as "app only". These two write.
5. **Merge regression (B-068 x B-078)**: the Explore Islam hub decides Quran, Search, Pages, Listen, Adhkar, Tasbeeh and My notes from the **global** switches (`app/lib/features/companion/companion_home_screen.dart:84`, `c.readSide` from `companionProvider`), not `readSideProvider`. A person with Read Quran Off still gets the tiles. Search and Pages (`app/lib/features/companion/quran_extras.dart:205`, `:276`) show the full text with no gate. QA-R2-03 fails.

To reopen as done: probe HOLES 20 to 29 closed (each refuses 42501), the three Flutter tests pass, one switch per scholar feature (or Settings, Scholars writes the module's global switch, as the Read side does), README corrected.

### B-071: VERIFIED
- SQL: `scholars_check.sql` passes, and the new probe confirms isolation, no double booking (exclusion constraint, also across zones and the BST change), under-18 rules, and publishing only by the Admin after approval (the Scholar, Coordinator and asker are all refused).
- Flutter: `scholars_flow_test.dart` (4 tests at 360 x 780).
- "Can a scholar see questions not assigned to them?" Yes, by design: the open queue for any active scholar, and **every** question for a lead scholar, including the bodies of "keep my name private" questions (names are hidden only in `scholar_questions_list`, but a direct `select` on `scholar_questions` returns `asker_id`). Documented in the dev log; the README understates it (QA-R2-10).
- New findings below (QA-R2-06, -07, -09). They are not acceptance failures.

### B-072: VERIFIED
`erase_reader` (service_role only, refuses non-readers) and `account_deletion_check.sql` pass. Readers have "Delete my account" (`reader_flow_test.dart`). Companion notes, scholar questions and bookings go with the profile through `on delete cascade`. P3 notes: QA-R2-12, QA-R2-13.

### B-073: VERIFIED
`db_checks.sh` rebuilds dist to a temp file, fails if it is out of date, and loads it with `--single-transaction` into a fresh database ("ONE-FILE INSTALL PASSED (55 tables)"). CI does the same (`.github/workflows/ci.yml:104-113`).

### B-078: PARTIAL
Passes:
- A guest opens every section (`companion_flow_test.dart`).
- Prayer, Qibla, Hijri, Zakat and asset tests pass at 360 x 780.
- `companion_check.sql` passes, and `companion_settings()` is the only new anon grant.

**Reference independence.** I recomputed with my own solar code (NOAA equations, not the adhan algorithm):
- **Qibla:** all five bearings match to 0.001 degrees.
- **Angle-based prayer times** (Dublin, Toronto, New York, Karachi; Dhuhr, sunrise, Maghrib and Asr everywhere): within 1.5 minutes.
- **Dublin in June:** the high-latitude values follow by arithmetic from sunset 20:57 and sunrise 03:57.
- **Not independent:** London uses the Moonsighting Committee method, whose seasonal Fajr and Isha come only from npm adhan, the same library family as the Dart port. The cross-check with praytimes can't cover it.
- **Dublin in March:** Fajr 04:47 and Isha 20:19 are the one-seventh "safe" bounds that adhan applies, not the 18 and 17 degree angles (04:29 and 20:30). That is correct for the chosen rule, but the test comment presents them as angle results.

Not met or not done:
- Sections are not B-068 modules (the spec says "each section is a module"). The hub ignores the person's Read side modules (B-068 point 5 above).
- "Sign-in syncs bookmarks": a guest's notes and bookmarks are not carried into a new account (dev log "Left").
- Prayer notifications, hizb, translations, 99 Names and Hadith are pending, as the item title says.

## New findings

| Id | P | Where | Finding |
|---|---|---|---|
| QA-R2-01 | P1 | `scholars_repository.dart:1233`, `scholars_screen.dart:83`, `scholars.sql:418,652,714` | Scholar modules ignored by app and server (see B-068 point 1). Test QA-R2-01, probe 20 to 22, 24 |
| QA-R2-02 | P2 | `scholars_repository.dart:790` (demo `ask`) | Demo repository doesn't refuse with ask_scholar off (test QA-R2-02). Demo and Supabase should both refuse |
| QA-R2-03 | P2 | `companion_home_screen.dart:84`, `quran_extras.dart:205,276` | Companion hub and Search/Pages ignore the person's Read side modules (test QA-R2-03) |
| QA-R2-04 | P2 | `modules.sql:206-208,467-469`; `functions/learner-login/index.ts` | Learner app logins Off bypassed through the Edge Function (probe 28) |
| QA-R2-05 | P2 | `companion.sql:93-96`; `record_attendance`; `reader.sql:122` | Notes, QC attendance and become_parent ignore their modules (probe 23, 27, 29) |
| QA-R2-06 | P2 | `scholars.sql:210-217, 229-230, 825-865` | A **deactivated** scholar still reads the questions given to them (with asker names unless private) and their booked calls (booker names, topics), and can still set Meet links or cancel. Steps: Admin, Scholars: switch the scholar off; sign in as them; `select * from scholar_questions`, `scholar_bookings`. Expected: nothing once inactive (probe 7, 8). Their booked calls are also left in place with no notice to callers |
| QA-R2-07 | P2 | `scholars.sql:829-834, 853` (`call_provider`, `set_scholar_call_link`, `start_scholar_call_in_app`) | Scholar calls follow only the global video switches. That's correct for readers, but a parent with Google Meet Off for their family (B-068 per person) still gets a Meet call. Decide whether per-person video applies to calls |
| QA-R2-08 | P2 | many round-0/1 migrations, e.g. `20261220000500_billing.sql:190` | Functions are revoked `from anon` but not `from public`, so anon can still execute them through PUBLIC (probe 30 lists 27). I ran each as anon: all refuse except `pause_overdue_families()` (anon can trigger the pause job: it pauses families already past grace, so the effect is early timing only) and harmless ones (`currency_for_country`, `time_changes_left` returns a count, `chat_participants` and `suggest_teams` return nothing, `mark_*_read` touch nothing). Fix: `revoke ... from public, anon` everywhere (the charter rule) |
| QA-R2-09 | P3 | `scholars.sql:406` | Readers prove they are 18+ only by ticking a box; an under-18 with a reader account can ask and book alone. Consider a date of birth, or say this in the safeguarding notes |
| QA-R2-10 | P3 | `README.md:233-235` | README merge: a blank line splits the "Who can see what" list; the scholars line omits that lead scholars and the Coordinator see every question |
| QA-R2-11 | P3 | `companion.sql:69` | `companion_settings()` gives anon `content_reviewed_by` (a Teacher's name). Fine if it is meant for the About screen; confirm with the owner |
| QA-R2-12 | P3 | `reader_repository.dart:173-178` | Merge gap B-072 x B-078: `forgetReadingOnPhone` doesn't clear `companion.<id>.notes` (demo/local notes stay on the phone after deletion) |
| QA-R2-13 | P3 | `delete-account` + `scholar_bookings on delete cascade` | A reader with a booked call deletes the account: the booking disappears and the scholar isn't told |
| QA-R2-14 | P3 | `scholars.sql:786` | Cancel notice says the time in UTC ("... 18:00 UTC"); families in UK/IE/US/CA should see their own time (or no time) |
| QA-R2-15 | P3 | `notes_repository.dart:41` | `DateTime.now()` instead of `clock.now()` (charter, QV-08) |
| QA-R2-16 | P3 | `companion_logic_test.dart` | London (Moonsighting) Fajr and Isha references are not independent of the library; Dublin March values are safe-bound values (see B-078) |

## Merge review (reader_repository.dart, reader_home_screen.dart, admin_screens.dart, README)
- `reader_repository.dart`: the guest fallback correctly moved into `readSideSettingsProvider`, and `readSideProvider` narrows it by the person's modules. But the companion hub never uses `readSideProvider` (QA-R2-03).
- `reader_home_screen.dart`: both app-bar actions kept (Explore Islam and Scholars); the bell is on for readers. Correct.
- `admin_screens.dart`: the number list hides both `scholar_*` and the Hijri correction. Correct. Settings now has Video, Donations, Scholars, Modules, Read side and Islamic companion. Scholars and Modules both have Ask/Book/Library switches that don't talk to each other (QA-R2-01).
- README: blank line in the list, and the stale "work once the Scholar role exists" text (QA-R2-10, B-068 point 1).

## New files
- `app/test/qa_verify_r2_test.dart`: 3 deliberately failing tests (QA-R2-01, -02, -03).
- `supabase/tests/qa_verify_r2_probe.sql`: probes; fails with HOLES 7 8 20 21 22 23 24 25 26 27 28 29 30. Not in `db_checks.sh` or CI until it passes.
