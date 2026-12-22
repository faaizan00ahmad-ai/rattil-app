# Developer log

Owner: software-developer. One entry per backlog item: what changed, files, how it was verified, anything left.

## Round 1

Checks after the round: `flutter analyze` clean; `flutter test` 80 passed (also with the clock faked to 08:00, 16:45, 20:00 and 23:50 UTC, to a Saturday, to Friday 23:50 UTC, and in the America/Toronto time zone); `docs/team/db_checks.sh` ends with `DB CHECKS OK` (now including `QA ROUND 1 PROBES PASSED`); `scripts/build_database_file.sh` rerun.

### B-001 (R1-1) Tests pass at any time of day: done
- What: the app reads the time through one clock (`clock.now()` from `lib/core/clock.dart`, a thin wrapper over `package:clock`) instead of `DateTime.now()`, so tests can move it. Demo "today" classes are now built around the current time: Aisha's (and Ibrahim's) class started 5 minutes ago and can be joined, Yusuf's opens within 10 minutes, Maryam's assessment is an hour later. They stay on the phone's local today (clamped before midnight). Other days keep weekday classes at fixed **local** times; demo days, past classes and "tomorrow" use the phone's local day, not the UTC day. The Timetable shows the same today classes as Home.
- Run the suite at another time: `flutter test --dart-define=RATTIL_TEST_CLOCK=2026-12-21T20:00:00Z` (set in `test/flutter_test_config.dart`).
- Files: `app/lib/core/clock.dart` (new), `app/lib/data/sample_data.dart`, `app/lib/data/class_link_repository.dart`, every `lib` file that read `DateTime.now()` (now `clock.now()`), `app/pubspec.yaml` (`clock` as a direct dependency, already in the lock file), `app/test/flutter_test_config.dart`, `app/test/any_time_of_day_test.dart` (new: today's classes and Learner Home "Join class" at 08:00, 16:45, 20:00 and 23:50 UTC, checking the app really used the faked time), and tests that read `DateTime.now()` (`demo_accounts`, `teacher_workspace`, `meeting_links`, `class_room`). `coordinator_flow_test` "parent timetable" no longer assumes today is Monday or a weekday.
- Faking the clock found two more hidden time dependencies (tests reading the real time next to the app's, and the timetable test assuming Monday); both fixed.
- Demo: sign in as Aisha at any hour; Learner Home shows **Join class**.

### B-002 (R1-2) Staff and parents can't change who a learner is: done
- What: trigger `students_guard_fields` (migration `20261223000000_learner_record_guard.sql`). Direct updates from the app: a Teacher or QC may change only `level` and `course`; a parent may not change `family_id`, `gender`, `category` or `status` (name, birth year and date of birth are fine); the office may change everything. Security-definer RPCs (for example `save_assessment`) and the service role are not limited.
- The Account screen does not edit learner fields today (only learner logins), so no app change was needed.
- Verified: probes HOLE 1 and 1b to 1g raise; positive checks (Teacher sets level and course, parent edits name and age, Coordinator edits all) in `qa_round1_probe.sql`.

### B-003 (R1-3) Only the class's QC or the office writes attendance: done
- What: migration `20261223000100_attendance_qc_only.sql` drops "team marks/edits attendance"; only the office writes the table directly. `mark_attendance` and `record_attendance` are now security definer and allow only the class's QC or the office (`private.is_class_qc`); before, `mark_attendance` let the Teacher mark too.
- Verified: probes HOLE 2, 2b to 2e; QC marks through both RPCs; `rls_check.sql` passes; Flutter QC attendance sheet tests pass.

### B-004 (R1-4) No direct writes to classes and daily reports: done
- What: migration `20261223000200_class_and_report_writes.sql`: only the office updates `class_sessions` and writes `daily_reports` directly. `send_daily_report` and `send_class_report` are security definer with the same checks (QC of the class or office; attendance first).
- `rls_check.sql`: the QC section used a direct update to "send" a report; it now asserts that this is refused and sets the report as the database owner (the real RPC is tested in the class-day section).
- Verified: probes HOLE 3, 3b, 4, 4b, 4c; `accept_class`, `save_lesson_log`, `set_class_link`, `clear_class_link` and `send_class_report` still work in the probe; existing Flutter tests pass.

### B-005 (R1-5) Female Teacher and QC choices are protected on every team change: done
- What: migration `20261223000300_team_gender_guard.sql`: trigger `teams_guard_genders` refuses a non-female Teacher or QC on a team with an active, paused or held learner who asked for a female Teacher or QC ("A learner on this team asked for a female Teacher." / "... female QC."). It covers `admin_update_team` and direct updates by a Coordinator. `admin_update_team` now relies on the trigger (same message).
- App: the demo Admin repository applies the same rule for the Teacher and the QC; the error shows as "Could not change the team: A learner on this team asked for a female QC." and the old QC stays.
- `rls_check.sql`: one step moved Zara (female QC asked) to a male QC and expected success; it now expects the refusal.
- Verified: probes HOLE 10, 11, 11b; right-gender swaps still work; `admin_flow_test` covers the QC case in demo mode (Team Amina, QC Usman refused, Sana kept).

### B-006 (R1-6) Complaints only through the RPCs; a QC can't see or close complaints about herself: done
- What: migration `20261223000400_complaint_access.sql`: no direct insert into `requests` except by the office; no direct update except by the office. A QC does not see requests with category `qc` or their timeline. Staff-only notes are shown to the office, and to the QC only while the complaint is level 1 and not about the QC (the Teacher and family see public events only). `request_action` and `handle_request` (now security definer) refuse a QC on a complaint about the QC or above level 1, including reply and note.
- App: `Complaint.canWrite` / `showsStaffNotes` mirror the rule; the complaint screen hides Reply and Note for a QC who cannot write, and says "The office handles it from here". The demo has a new complaint from Ahmed about the QC (level 2): Sana does not see it, Nadia does.
- Verified: probes HOLE 5, 5b to 5d, 6, 6b to 6d, 9, 9b; `raise_complaint` still works; the Coordinator sees and resolves the complaint about the QC; new test in `requests_flow_test.dart`.
- Left: complaints about the Teacher (category `teacher`) are still readable by that Teacher (public events only). Not in the acceptance; worth a follow-up item.

### B-007 (R1-7) Families and learners can't read unsent reports or early Meet links: done
- What: migration `20261223000500_report_and_link_reads.sql`:
  - `lesson_logs`: the team and office read all; the family and learner only once the class's daily report is sent. `class_reports` returns a class to the family and learner only once its report is sent.
  - `monthly_reports`: drafts hidden from `parent` and `learner`.
  - `class_sessions.meet_url` is no longer readable from the table by signed-in users (column grants on every other column). `class_join_info` (now security definer, checks `can_see_session`) keeps the Join rule; `last_class_link` is security definer for the class's QC and office. The QC and office still read links at once through `class_join_info`, `upcoming_class_links` and `class_monitor`.
- Note for later migrations: a new column on `class_sessions` must be granted (`grant select (col) on public.class_sessions to authenticated`).
- Side effect: in live mode the learner's "This month: X of Y classes" now counts classes with a sent report (the family no longer gets rows for unreported classes).
- Verified: probes HOLE 7, 8, 8b, 8c, 12, 12b, 12c; after `send_class_report` the parent reads the log and report; `rls_check.sql` Join-class checks (link 10 minutes before) pass; meeting-link and class room Flutter tests pass.
- Each of the six migrations was checked to be needed: with any one left out, `qa_round1_probe.sql` fails on that item's HOLE.

### Database checks wiring
- `supabase/tests/qa_round1_probe.sql` rewritten: every probe raises `HOLE n` (fails the run), positive checks next to them, ends with `QA ROUND 1 PROBES PASSED`. Added to `docs/team/db_checks.sh` and to the database job in `.github/workflows/ci.yml`.

## B-069 · Free "Read" side: Quran (read and listen), Adhkar, Tasbeeh, Enroll

**What changed**
- New role `reader` (free account). Start screen: "Read Quran free" → sign in, or "Create a free reading account" (sign-up data `account_type: reader`; the sign-up trigger makes a reader, anything else is still a parent).
- Reader app tabs: Quran, Adhkar, Tasbeeh, Learn, Account. Parents, learners and staff get the same screens from a book button in their app bar ("Quran and Adhkar"), shown while any part is on.
- Quran: 114 surahs (Arabic and English name, ayah count, Makki/Madani), juz list, search by name/number/meaning, reader in Amiri Quran with ayah numbers, text size, bookmarks per ayah, "Continue reading" (place saved on opening and on scrolling, also kept on the phone for offline), Bookmarks screen, "About the text" (Tanzil notice verbatim, link to tanzil.net, all credits). Works offline: text bundled.
- Listening: per-ayah streaming (just_audio) from an Admin-set reciter list; play from a surah or any ayah, play/pause, next/previous, repeat each ayah 1/3/5/10/20 times, reciter choice, the playing ayah is highlighted and followed.
- Adhkar: morning and evening (34 adhkar from an MIT dataset) with Arabic, transliteration, meaning, count with a tap counter, and the hadith source. After prayer, before sleep, waking, home and travel show "Content pending review".
- Tasbeeh: big tap target, after-prayer sequence 33/33/34 (transliterated labels, no Arabic typed), own dhikr with target 33/34/99/100/custom, vibration at the target, today's total and 7-day history kept on the phone per person.
- Learn with a teacher: courses and prices, "Enroll my children" / "Enroll myself (adult)" → `become_parent()` → the normal onboarding (adult pre-filled as an adult learner). Bookmarks and place are kept (same login).
- Admin, Settings, "Read side": who reviewed the text, four switches, reciters (add/remove).
- Gate: `readSideProvider` (lib/data/reader_repository.dart) is the one place that reads `read_quran_enabled`, `quran_audio_enabled`, `read_adhkar_enabled`, `tasbeeh_enabled`, `content_reviewed_by/at`, `quran_audio_sources`. Demo mode: all on. Server: all off; reading, listening and Adhkar cannot be turned on until `content_reviewed_by` is set (trigger), and clearing it turns them off.

**Database**: `20261230000000_reader_role.sql` (enum value), `20261230000100_reader.sql` (settings, guard trigger, `set_content_review`, sign-up trigger, `become_parent`, `reader_bookmarks`, `reader_progress` with owner-only RLS and ayah range checks; saving needs the Quran part on). Check: `supabase/tests/reader_check.sql` (in db_checks.sh and CI): sign-up roles, switches and review, own bookmarks only, every public table and view is empty for a reader except reference data, class/admin functions give nothing, become_parent once then onboarding works, review cleared turns it off. `docs/team/db_checks.sh` takes `RATTIL_CI_DB` so two people can run it at once.

**Files**: lib/features/reader/* (new), lib/data/reader_repository.dart (new), assets/quran, assets/adhkar, assets/fonts (new, each with SOURCE.md/licences); small edits to roles.dart, session.dart, router.dart, demo_people.dart, role_picker_screen.dart, login_screen.dart, role_shell.dart, admin_screens.dart, pubspec.yaml (assets, font, just_audio, crypto for tests), demo_people.sql, demo_people_check.sql (14 logins), README.md. Tests: quran_asset_test, adhkar_asset_test, reader_flow_test (fake audio player, fixed clock, 360x780).

**See it in the demo**: start screen → "Read Quran free" → tap the Hamza account (reader@rattil.demo / Rattil@123) → Sign in.

**Left**
- No English translation (no clearly public-domain copy found on the allowed hosts); the format and toggle are ready.
- Adhkar categories other than morning/evening: no properly licensed dataset found; pending.
- everyayah.com terms not confirmed (host not reachable here): owner must confirm before turning listening on.
- No background playback/lock-screen controls (would need audio_service); no offline audio download.
- Tasbeeh history is on the phone only (no tasbeeh_log table).
- The demo_people.sql guard stops it re-running on a server that already has the demo people, so the reader account must be added by hand there.
- Pre-existing, not from this change: 4 tests that need a class "today" fail in the evening UTC (class_room_test, demo_accounts_test Meet test, learner_app_test, learner_flow_test); they fail the same on a9ed11a.

## B-070 · Donations (merged from a parallel branch)
- Migration 20261231000100_donations.sql (causes, donations, Zakat fund kept separate, Gift Aid only with a charity number; status changes only through service-role functions called by stripe-webhook).
- Edge Function create-donation; stripe-webhook donation branch keyed by metadata kind=donation.
- App: donations_repository (gate `donationsEnabledProvider` reads app_settings `donations_enabled`), Donate screen, Admin Donations screen, PDF receipts; Donate in the app bar (never for learners) and a card on the parent Account screen.
- Checks: supabase/demo_donations.sql + supabase/tests/donations_check.sql in db_checks.sh and CI; app/test/donations_test.dart (6 tests at 360x780).
- Not done: Gift Aid claims (HMRC), stopping a monthly gift in the app, new Stripe events must be ticked in the dashboard (see README).

## B-067 · Google Meet and in-app video (LiveKit), each switchable by the Admin

**What changed**
- Settings: the single `video_provider` became `video_meet_enabled`, `video_livekit_enabled` and `video_default` (the old value is migrated: Meet → Meet only; LiveKit → in-app only; the old row is removed). At least one stays on and the default is an enabled one: enforced by `admin_set_video_options(p_meet, p_livekit, p_default)` (office only) and, for direct writes by the Admin, a deferred constraint trigger; the three rows can't be deleted. `video_options()` gives the switches to anyone signed in. `private.video_provider()` still answers the default for old callers.
- Per class: `class_sessions.video_provider` (granted column by column, as B-007 requires). `private.class_provider(session)` = the class's own value while it is still on, else the default. `set_class_link` stamps `google_meet` (refused while Meet is off); new `start_in_app_class(p_session_id)` (QC of the class or office, from 30 minutes before the start to the end) stamps `livekit`, sets the class live and notifies the Teacher, learner and parent. `class_join_info` now gives the class's own provider and a new `started` column; in-app Join opens 10 minutes before the start or once started in the app; the Meet link is given only for a Meet class. `mark_no_shows` only touches in-app classes.
- `livekit-token`: `{check: true}` (office only) returns `{configured}` from LIVEKIT_URL/KEY/SECRET, never their values; a token is refused when LiveKit is not configured, and (as before) for a class whose provider is not livekit. `deno check` passes.
- App: one provider, `videoOptionsProvider` (lib/data/video_repository.dart), reads the switches (ready to move into B-068 modules). Admin Settings "How classes run" (`VideoSettingsCard`): two switches with plain explanations, "Default for new classes" when both are on, "Check in-app video" when in-app is on (warns when not configured). QC Start sheet: both on → "Start on Google Meet" (existing steps) or "Start in-app video"; one on → only that one; started in the app → "Join class" and "Use Google Meet instead"; on Meet → "Move to in-app video". Meet links button hidden while Meet is off. QC Today, Teacher Today and the learner's Home read `ClassLink.started` instead of "has a Meet link". Join class opens Meet or the in-app room per class, and says "please wait" when the in-app room is not open yet.
- Demo: the switches live in `DemoVideoStore` (starts Meet only, like a new server); the stand-in room lists who joined (from Join class), has Leave, and records joins and leaves as attendance like `record_video_presence` (present/late after 15 minutes; a QC's mark is kept).

**Files**: supabase/migrations/20261232000100_video_options.sql (new), supabase/tests/video_check.sql (new; in db_checks.sh and CI), supabase/tests/rls_check.sql and reader_check.sql (use the new settings), supabase/functions/livekit-token/index.ts, dist/rattil_database.sql; app/lib/data/video_repository.dart, class_link_repository.dart, reports_repository.dart, teacher_repository.dart, admin_repository.dart; app/lib/features/admin/video_settings_card.dart (new), admin_screens.dart; app/lib/features/qc/start_class_sheet.dart, qc_today_screen.dart; app/lib/features/class_room/class_room_screen.dart; app/lib/shared/join_class.dart; learner_tabs.dart, teacher_today_screen.dart; tests app/test/video_options_test.dart (new, 360 x 780), admin_flow_test.dart, flutter_test_config.dart; README.md, docs/RELEASE.md.

**Checks**: `flutter analyze` clean; `flutter test` 107 passed, also with `RATTIL_TEST_CLOCK=2026-12-21T23:50:00Z`; `docs/team/db_checks.sh` → `VIDEO CHECKS PASSED` … `DB CHECKS OK` (all QA round 1 probes still pass; `qa_verify_r1_probe.sql` also passes).

**See it in the demo**: Admin → Settings → How classes run → switch In-app video on (and tap Check in-app video). Sign in as the QC → Today → Start class: "Start on Google Meet" or "Start in-app video". Start in the app, then sign in as Aisha (learner) → Join class: the stand-in room with "In the room: You", Leave; the QC's attendance sheet shows Aisha present.

**Left**
- The office class monitor (`class_monitor`) still counts a class as started only when it has a Meet link, so an in-app class can show "Late start"; it needs `started`/provider from the server (small follow-up).
- The learner Home still says "Your QC will start it" before an in-app class (in-app Join opens 10 minutes before on its own).
- `dart format` reflowed start_class_sheet.dart, class_room_screen.dart and join_class.dart (line width 140), so their diffs are larger than the change.

## B-078 · Public Islamic companion (Explore Islam free)

**What changed**
- Start screen: "Explore Islam free" (while the Admin has it on) opens the companion at `/explore` without an account. Readers get it from a compass button in their app bar; parents, learners and staff from the same button in the Quran and Adhkar screen.
- Hub: today's Hijri date and next prayer with a countdown, then a tile per section that is on: Quran, Search, Pages, Listen, Prayer times, Qibla, Hijri calendar, Adhkar, Tasbeeh, 99 Names, Hadith, Zakat, My notes. "Learn with Rattil" (guests: create an account; readers: enrol) and Donate (when on; guests sign in first) on the hub and at the foot of each section; "About the content" lists every source and licence.
- Prayer times: `adhan` (MIT) on the phone. City list or "Use my location" (coarse, stays on the phone). Method (Karachi, MWL, ISNA, Umm al-Qura, Moonsighting, Egyptian), Asr Standard/Hanafi, high-latitude rule (automatic = one-seventh above 48 degrees, middle of the night, one-seventh, twilight angle). Country defaults: Karachi + Hanafi for PK, ISNA for US/CA, MWL otherwise. Previous/next day.
- Qibla: own great-circle bearing and distance; compass from `sensors_plus` (tilt-compensated), corrected to true north with the World Magnetic Model 2025 (`geomag`, MIT). Without a compass it says the bearing to face. Calibration hint.
- Hijri calendar: Umm al-Qura (`hijri`, BSD-2), month grid with Gregorian days, main dates of the year, Admin correction -2 to +2 days.
- Zakat: cash, gold and silver grams, business stock, money owed, debts; nisab by silver or gold at Admin-set prices per currency; disclaimer (rulings differ, ask a scholar).
- Quran (small additions to the B-069 screens): Search (Arabic text with harakat and marks folded, surah names, "2:255"), Pages (604 pages, swipe right to left, go to page), notes on any ayah (shown under the ayah, My notes list), Reading options sheet (text size, light/sepia/dark theme, translations panel showing English and Urdu as "not included yet").
- Listen: every surah with a play button (whole surah, ayah by ayah); in the audio bar a new sheet to repeat a range of ayahs N times and a sleep timer (15/30/60 minutes or at the end).
- 99 Names and Hadith: screens, data formats and the six collections are ready; they show "coming soon" (see Left).
- Admin, Settings, "Islamic companion": Explore without an account, a switch per section, Hijri correction, gold/silver prices (GBP, EUR, USD, CAD, PKR). One provider, `companionProvider` (lib/data/companion/companion_repository.dart), is the gate, ready to move into B-068 modules. Quran, Listen, Adhkar and Tasbeeh keep the B-069 switches and content-review rule; `readSideProvider` now answers guests from the same settings.

**Database**: `20261250000100_companion.sql`: settings rows (guest, prayer, qibla, hijri on; zakat, names, hadith off; correction 0; no prices), a guard trigger on their shapes (booleans, correction in -2..2, prices positive per 3-letter currency), `companion_settings()` (security definer, a fixed list of non-secret keys; the one function granted to anon, so guests can see the switches; documented in the migration), `companion_notes` (owner-only RLS, ayah range check, saving needs the Quran part on). Check: `supabase/tests/companion_check.sql` (in db_checks.sh and CI). `reader_check.sql` now ignores the new `companion_*_enabled` rows when counting the Read side switches.

**Files**: new app/lib/data/companion/* (prayer, qibla, places, hijri, zakat, companion_repository, companion_prefs, notes_repository, quran_tools, content_formats), app/lib/features/companion/* (companion_home_screen, prayer_screen, qibla_screen, hijri_screen, zakat_screen, names_hadith_screens, quran_extras, place_picker, learn_banner, admin_companion_card, about_content_screen), app/assets/companion/SOURCE.md (not bundled), tests companion_logic_test.dart and companion_flow_test.dart. Small edits: router.dart (`/explore`), role_picker_screen.dart (button), reader_repository.dart (guest Read side), reader_home_screen.dart (compass button), quran_screens.dart (Search/Pages/Notes buttons, note in ayah menu and tile, reading options, theme, audio bar button; the old text-size sheet folded into Reading options), quran_audio.dart (range and sleep timer), admin_screens.dart (card; Hijri correction kept out of the number list), pubspec (adhan, hijri, geomag, sensors_plus, geolocator), AndroidManifest (coarse location), Info.plist (location reason), README, ci.yml, db_checks.sh, dist/rattil_database.sql.

**Tests**: prayer times for London (Moonsighting), Dublin (MWL), Toronto and New York (ISNA), Karachi (Karachi, Hanafi) on 2026-03-20 and 2026-12-21, all six times within 2 minutes of the npm `adhan` 4.4.6 reference (cross-checked with npm `praytimes`); Dublin on 2026-06-21 with each high-latitude rule; Qibla bearings within 0.5 degrees; nine Hijri dates both ways against node's ICU umalqura calendar and the correction; Zakat; pages (604, all 6236 ayahs) and search using a word taken from the text itself; SOURCE.md hashes against pubspec.lock; no unlicensed file bundled. Flow tests at 360x780: a guest uses every section, reads, notes, searches, pages; listening with range and sleep timer; the Admin card; Explore hidden when off.

**Checks**: `flutter analyze` clean; `flutter test` 147 passed, also with `RATTIL_TEST_CLOCK=2026-12-21T23:50:00Z`; `RATTIL_CI_DB=ci_public docs/team/db_checks.sh` → `COMPANION CHECKS PASSED` … `DB CHECKS OK`; `scripts/build_database_file.sh` rerun.

**See it in the demo**: start screen → Explore Islam free. Admin → Settings → Islamic companion to switch sections, set the Hijri correction and prices (the demo starts with sample prices, marked as such).

**Left**
- No translation, 99 Names or Hadith data: none found on the allowed hosts with a licence that clearly allows it in a paid academy's app (Tanzil translations are non-commercial; MIT npm hadith packages bundle publishers' translations). Pickthall's English is public domain in all our markets; the owner could approve a non-Tanzil source. Details in app/assets/companion/SOURCE.md.
- Prayer notifications not built (flutter_local_notifications needs Android desugaring and exact-alarm setup; a separate step).
- Hizb navigation not offered: the rub-el-hizb marks in the text give 199 quarters, not 240, so a correct hizb list needs Tanzil's metadata file.
- Guest bookmarks and notes stay on the phone; they are not copied into an account when the guest signs up.
- Hadith search/bookmarks exist only as the format; "Ask a scholar" on Zakat is text until B-071 lands.
- Times show in the phone's time zone even when another city is chosen.
- A parent or staff member reaches the companion only through the Quran and Adhkar button, which shows while a Read side part is on.
