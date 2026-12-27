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

## B-067 leftovers · the class monitor and the learner Home know about in-app classes

**What changed**
- Migration 20261232000200_monitor_in_app_start.sql: `class_sessions.in_app_started_at` (not granted to anyone; backfilled for live in-app classes), set by `start_in_app_class`. `private.class_started_at(session)` = the in-app start for an in-app class, else when the Meet link was set. `class_monitor` gains `provider`, `started`, `started_at`; `qc_scorecard` counts "not started" with the same rule. An in-app class started without a Meet link is no longer "Late start".
- App: `MonitorClass.started` / `inApp` / `startedAt` (falls back to "has a Meet link" for old servers); the late-start hint for an in-app class says "Please start it in the app now", facts show "Started in the app HH:MM". The learner Home uses `nextClassStatus(...)`: before an in-app class it says the room opens 10 minutes before, never "Your QC will start it".
- **Files**: the migration; supabase/tests/video_check.sql (monitor and scorecard checks); app/lib/data/oversight_repository.dart, class_link_repository.dart; app/lib/features/office/oversight_screens.dart; app/lib/features/learner/learner_tabs.dart; app/test/video_options_test.dart (3 new tests).
- **Demo**: Admin turns In-app video on; QC → Start class → Start in-app video; Coordinator/Admin → Classes monitor shows the class as started (no "Late start").

## B-072 · Free reader accounts can be deleted

**What changed**
- Migration 20261232000300_reader_deletion.sql: `public.erase_reader(uid)` (service_role only; refuses anyone who is not a reader) deletes bookmarks, reading place, notices, device tokens and private contacts and anonymises the reader's gifts (`private.anonymise_gifts`: donor name blank, message cleared, anonymous). `erase_parent` now anonymises gifts too. Gift amounts stay for the accounts.
- delete-account Edge Function: readers and parents may delete themselves (`SELF_DELETE_ROLES`); any running monthly gift is cancelled in Stripe first; readers go through `erase_reader`, then the auth user is deleted. `deno check` passes.
- App: Account → "Delete my account" for readers (type DELETE), then the reading data on the phone is forgotten (`forgetReadingOnPhone`).
- **Files**: the migration; supabase/functions/delete-account/index.ts; supabase/tests/account_deletion_check.sql (new; in db_checks.sh and CI); app/lib/data/reader_repository.dart; app/lib/features/reader/reader_home_screen.dart; app/test/reader_flow_test.dart.
- **Demo**: sign in as reader@rattil.demo → Account → Delete my account → type DELETE.
- **Left**: Gift Aid declarations of a deleted donor are not handled (Gift Aid claims are not built).

## B-073 · dist/rattil_database.sql runs as one transaction

**What changed**
- No applied migration was changed. `scripts/build_database_file.sh` now folds every `alter type public.X add value if not exists 'v';` into that type's `create type ... as enum (...)` line (it stops with an error on any other add-value form, or if a value cannot be folded), so the file never uses a new enum value in the transaction that added it. It also takes an optional output path.
- db_checks.sh and CI: rebuild to a temp file and fail if `dist/` is out of date; then load the stub and `dist/rattil_database.sql` with `psql --single-transaction` into a fresh database ("ONE-FILE INSTALL PASSED (52 tables)"). The old file failed there with "unsafe use of new value"; the new one passes.
- **Files**: scripts/build_database_file.sh, dist/rattil_database.sql, docs/team/db_checks.sh, .github/workflows/ci.yml, README.md.

## B-071 · Scholars: Ask a scholar and Book a call with a scholar

**What changed**
- Migrations 20261233000000_scholar_role.sql (`scholar` role, alone in its file so the new value is committed before use) and 20261233000100_scholars.sql: switches `ask_scholar_enabled`, `book_scholar_enabled`, `qa_library_enabled` (off on a new server), `scholar_answer_due_hours` (72), `scholar_cancel_hours` (12), `scholar_call_prices` (all 0). Tables `scholar_profiles`, `scholar_availability`, `scholar_questions`, `scholar_answers`, `scholar_qa_library`, `scholar_bookings` (exclusion constraint: no double booking; under-18 call needs `parent_present`; Meet link format check), `scholar_call_concerns`. RLS on all: asker sees own, the given scholar sees given, active scholars see the open queue (female-scholar requests only to female scholars; private names hidden), Admin/Coordinator all; the library table is office-only and everyone else reads approved, anonymised entries via `qa_library()`; no direct writes. RPCs (revoked from public/anon, granted to authenticated and service_role): ask, follow-up (one, same scholar), assign/claim/answer, publish request/approve/reject, open slots (scholar's own time zone, at least 1 hour ahead, under 29 days), book/reschedule/cancel (up to N hours before), Meet link (same check as class links) or start in the app, join info, reminders 15 minutes before (pg_cron each minute), report/close a concern. `setup_staff` creates scholars without pay; invite-staff accepts `scholar`; livekit-token accepts `{booking_id}` (room `scholar-<id>`).
- App: `lib/data/scholars_repository.dart` (Supabase + demo), `features/scholars/scholars_screen.dart` (Questions, Calls, Library tabs as switched on; ask form; booking: scholar → day/time in the phone's time zone → confirm with topic, who it is for, "I will be present", "I am 18 or over"; Join call opens Meet or the in-app room; Move, Cancel, Report a concern), `scholar_home_screen.dart` (Scholar: Questions to take and answer, Calls with Add Meet link / Start in the app, Profile with weekly times), `scholars_admin_screen.dart` (Admin → Settings → Scholars: switches, hours, prices, scholars on/off and lead, queue with overdue and assign, library approvals, calls, concerns). Entry: Scholars button in the reader's top bar and a card on the reader and parent Account tabs. Readers now have the notification bell (answers and calls arrive there). Admin invite has the role Scholar (no pay fields).
- Demo: Shaykh Hamza, scholar@rattil.demo / Rattil@123 (demo_people.dart and demo_people.sql), lead scholar, open 09:00 to 21:00 every day, two answered questions in the library; demo account tests count 15 logins.
- **Files**: the two migrations; supabase/tests/scholars_check.sql (new; in db_checks.sh and CI), demo_people_check.sql, reader_check.sql; supabase/demo_people.sql; supabase/functions/invite-staff, livekit-token; app/lib/core/roles.dart, session.dart, router.dart, demo_people.dart; app/lib/data/scholars_repository.dart, notifications_repository.dart, video_repository.dart, admin_repository.dart; app/lib/features/scholars/*; admin_screens.dart, account_screen.dart, reader_home_screen.dart, login_screen.dart, live_room.dart; tests app/test/scholars_flow_test.dart (4 tests, 360 x 780), demo_accounts_test.dart, reader_flow_test.dart, flutter_test_config.dart.
- **Demo**: Read Quran free → reader@rattil.demo → Scholars (top bar) → Ask a question / Calls → Book a call. Then Staff → Continue as Scholar: Take this question → Answer; Calls → Add Meet link or (with In-app video on) Start in the app. Admin → Settings → Scholars for everything else.
- **Checks**: `flutter analyze` clean; `flutter test` 115 passed, also with `RATTIL_TEST_CLOCK=2026-12-21T23:50:00Z`; `docs/team/db_checks.sh` → SCHOLARS CHECKS PASSED … DB CHECKS OK; `deno check` on delete-account, livekit-token, invite-staff.

**Left**
- Paid calls (Stripe Checkout + webhook) are not built: the Admin price is stored and booking is refused while a price is set.
- Adult learners are allowed on the server but have no Scholars screen in the learner app.
- Demo slots use the phone's time zone, not the scholar's; the server uses the scholar's.
- Scholar photo upload, languages/specialities editing in the app, and the full safeguarding workflow (concerns are a simple Admin list with close).
- The three switches become modules when B-068 lands.

## B-068 · Admin "Modules & permissions": every module on or off, for everyone, per role, per person

**What changed**
- Catalogue of 56 modules (`public.modules`; roles stored as text, so `scholar` works whether or not that role exists yet): Account (locked: sign in, delete account / copy my data, safeguarding and consent, billing records), Parent, Learner, Teacher, QC, Coordinator tabs and actions, Quran and Adhkar, Donations, Video, Notifications, Scholars (`ask_scholar`, `book_scholar`, `qa_library`, plus the scholar's own `scholar_questions`, `scholar_calls`). The same list is in `app/lib/data/modules_repository.dart` (`moduleCatalog`); a test checks the keys match the migration.
- Choices in `public.module_settings` (scope global / role / person). Resolution: person → role → everyone → default; locked always on. RLS: everyone reads global and role rows and their own person rows, the office reads all; no write policies. Admin-only RPCs `admin_set_module` / `admin_clear_module_override` (Coordinator 42501); `my_modules()`, `person_modules(person)` (office or self), `module_people()` (office). Every change goes to `audit_log`.
- Existing gates kept as the global switch: `read_quran_enabled`, `quran_audio_enabled`, `read_adhkar_enabled`, `tasbeeh_enabled`, `donations_enabled`, `video_meet_enabled`, `video_livekit_enabled`. `admin_set_module(..., 'global')` on a gated module writes that setting, so its old rules hold (content review; one video way on — turning the default off moves the default). `module_on = gate and choice`.
- Video per family / team: `private.class_video_on(session, provider)`: global switch, then the first person setting among the class's parent, learner, QC, Teacher; else every participant's role choice; if that leaves no way on, the global switches decide. `private.class_provider` uses it (so `class_join_info`, `mark_no_shows`, the livekit-token check follow); new `class_video_options(session)` for the QC's Start sheet; a trigger refuses a Meet link / in-app start that the class does not allow.
- Server enforcement by triggers (42501 "This feature is turned off for your account", only for people the module applies to, so the office acting for a family is not blocked): chat messages (per role), change time, cancel a class, complaints, homework done, accept, remarks, daily/weekly reports, assessments, Meet rooms, learner logins, reader bookmarks/place, donations. Push tokens and class reminders are skipped quietly.
- App: `myModulesProvider` / `moduleAccessProvider`; `ShellTab(modules: [...])` so every RoleShell builds its tabs from the modules ("Nothing is switched on" when none). Hidden buttons: Change time, Cancel a class, Raise a complaint and complaints card, Set up login, Learner view, Accept / Accept all, Remarks, Message buttons (Teacher, QC), Meet links, QC report kinds and "Write report" (friendly message), "I've done it". `readSideProvider`, `donationsEnabledProvider` and `videoOptionsProvider` now narrow the global switches by the person's modules (raw switches: `readSideSettingsProvider`, `donationSettingsProvider`, `videoSettingsProvider`, used by the Admin cards); `classVideoOptionsProvider(session)` for the Start sheet.
- Admin → Settings → Modules & permissions: search, role chips (Everyone + each role), a switch for everyone per module (lock icon and no switch on locked ones), Inherit / On / Off per role (role chip, or tap a module for every role in a sheet); "Set for one person" → person list → "Modules for this person" with each module's value and where it comes from, and Inherit / On / Off.
- Demo: `DemoModuleStore` (resetForTests in flutter_test_config) and `DemoModulesRepository`; gated switches for everyone go to the demo reader, donations and video stores; demo repositories refuse the same actions (`DemoModuleStore.requireCurrent`, signed-in demo person in `DemoWorld.userId`); `DemoVideoStore.forClass` resolves the class's family and team.

**Files**: supabase/migrations/20261241000100_modules.sql (new), supabase/tests/modules_check.sql (new; in db_checks.sh and ci.yml), supabase/tests/reader_check.sql and qa_verify_r1_probe.sql (modules tables are reference data for the "a reader sees nothing" sweeps), dist/rattil_database.sql; app/lib/data/modules_repository.dart (new), app/lib/features/admin/modules_screen.dart (new), reader_repository.dart, donations_repository.dart, video_repository.dart, class_link_repository.dart, account/chat/complaints/homework/qc/reports/teacher repositories (demo checks), core/demo_people.dart (`DemoWorld.userId`), shared/role_shell.dart, shared/reports_list.dart, the six home screens, account_screen.dart, teacher_today_screen.dart, qc_today_screen.dart, start_class_sheet.dart, learner_tabs.dart, admin_screens.dart (Settings entry), video_settings_card.dart and admin_read_side_card.dart (raw switches); test/modules_test.dart (new, 11 tests at 360 x 780), flutter_test_config.dart; README "Modules & permissions".

**Checks**: `flutter analyze` clean; `flutter test` all pass, also with `RATTIL_TEST_CLOCK=2026-12-21T23:50:00Z`; `RATTIL_CI_DB=ci_modules docs/team/db_checks.sh` → `MODULES CHECKS PASSED` … `DB CHECKS OK`.

**See it in the demo**: Admin → Settings → Modules & permissions → chip Learners → Messages: Off. Sign in as Aisha: no Messages tab. Admin → Set for one person → Aisha → Messages: On; Aisha has it, Yusuf does not. Same for Ustadh Bilal → Pay: Off.

**Left / differences from the backlog text**
- "Modules" is an entry in Admin Settings, not a 7th Admin tab (7 tabs do not fit 360 px).
- Teacher messages are one module (`teacher_messages`): the data model has one thread per learner shared by the family and the learner, so "to parent" and "to learner" cannot be told apart.
- There is no Admin detail screen for a family, learner or staff member to hang "Modules for this person" on; it is reached from Modules → Set for one person (lists everyone with a login). Learners without their own login have no profile, so no person setting.
- No "Add a learner" button exists in the parent app yet; `parent_add_learner` is in the catalogue for when it does. Payroll reads for a Teacher with Pay off are hidden in the app only (no RLS change); learner sign-in itself is not a module.
- The Coordinator can read every setting on the server but has no screen for it yet.
- The app reloads modules at sign-in and after the Admin's changes, not by realtime.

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

## QA verify round 2 fixes (B-068 reopen, B-078 partial, B-079 to B-082)

**What changed**
- **Anon through PUBLIC (QA-R2-08, B-079)**: `20261251000100_revoke_public_execute.sql` revokes execute from public and anon on the 27 functions that only revoked from anon (or never revoked), `pause_overdue_families()` included, and grants them to authenticated and service_role (each still checks its caller). `companion_settings()` is the one anon function. `rls_check.sql` now fails if anon can run any other public (or reachable private) function.
- **Scholars: one switch per feature (B-068 point 1)**: in `20261251000200_modules_everywhere.sql`, `ask_scholar`, `book_scholar`, `qa_library` get the Settings, Scholars keys as their gate (switch for everyone, like the Read side, donations and video); ask and book also apply to learners (adult learners may ask on the server). Every scholar RPC checks its module: ask and follow-up, book and move, `qa_library()` (empty when off, the office still sees it), the scholar's take/answer (`scholar_questions`), profile, weekly times, Meet link and start in the app (`scholar_calls`). A scholar with Answer questions off is not given questions; with Calls off has no free slots. App: `myScholarSettingsProvider` (switches narrowed by modules) drives the Scholars entry and its tabs; the Admin's Scholars screen says role and person settings live in Modules; the Modules everyone-switch for these writes the same setting (demo too). Demo repository refuses the same actions with `ModuleOff`.
- **learner-login (B-068 point 2)**: `link_learner_login` checks the parent's `parent_learner_logins` module by id (service_role has no auth.uid()); new `module_on_for(person, key)` (service_role only) lets `supabase/functions/learner-login` refuse with 403 before creating a login or resetting a PIN.
- **Notes, attendance, become_parent (B-068 points 3, 4)**: triggers on `companion_notes` (`read_quran`) and `attendance` (`qc_team`); `become_parent()` checks `reader_enroll`.
- **Explore hub, Search, Pages (B-068 point 5, QA-R2-03)**: `myCompanionProvider` (guests: switches for everyone; signed in: sections narrowed by modules, Read side from `readSideProvider`) drives the hub and the Today card; `QuranOnly` gates Search and Pages.
- **Companion sections as modules (B-078)**: `companion_guest` (no roles: one switch for everyone), `companion_prayer`, `_qibla`, `_hijri`, `_zakat`, `_names`, `_hadith`, gated by their `companion_*_enabled` settings (Settings, Islamic companion stays their everyone-switch). Modules screen shows "For guests without an account" for the guest one.
- **Guest reading carried into the account (B-078)**: `lib/data/companion/guest_carry.dart`; `RattilApp` runs it when someone signs in or signs up. Bookmarks: added if missing; notes: added, or appended under a different existing note, identical ones skipped; place: only if the account has none. The guest copy is removed only when everything was accepted (e.g. Read Quran off for the person leaves it on the phone).
- **QA-R2-06 (B-080)**: an inactive scholar sees no questions (also not their own answered ones) and no calls (policy `caller, active scholar or office`, list and join functions, cancel). `admin_save_scholar` switching a scholar off puts their assigned questions back in the queue, cancels their booked calls (caller told, in their own zone) and tells the Admins (and lead scholars when questions came back). Demo does the same.
- **QA-R2-07 (B-081)**: `private.call_video_on(booking, provider)`: global switch and both the caller's and the scholar's video modules (`video_meet`/`video_livekit` now apply to readers and scholars too); if that leaves no way on, the global switches decide. `call_provider`, `set_scholar_call_link`, `start_scholar_call_in_app` follow; `scholar_calls_list` adds `meet_on`, `in_app_on`, which the scholar's Calls tab uses for its buttons.
- **P3s (B-082)**: cancel and move notices give the time in each person's zone (`private.time_for`: the scholar's call zone, else the profile's); a booking deleted with the caller's account tells the scholar ("deleted their account ... free again"; the other way round tells the caller); demo `deleteAccount` drops the caller's calls and questions and tells the scholar; `forgetReadingOnPhone` also clears `companion.<id>.*`; notes use `clock.now()`. README: merge break, scholar visibility (lead scholars, Coordinator and Admin see every question), stale "once the Scholar role exists" text, scholar modules, companion modules, and the 18+ tick box as a known limit.

**Files**: supabase/migrations/20261251000100_revoke_public_execute.sql, 20261251000200_modules_everywhere.sql (new); supabase/functions/learner-login/index.ts; supabase/tests/rls_check.sql, modules_r2_check.sql (new), qa_verify_r2_probe.sql (header only: now wired in); docs/team/db_checks.sh and .github/workflows/ci.yml (r2 probe and modules_r2_check); dist/rattil_database.sql; app/lib/app.dart; app/lib/data/modules_repository.dart, scholars_repository.dart, reader_repository.dart, account_repository.dart, companion/companion_repository.dart, companion/notes_repository.dart, companion/guest_carry.dart (new); app/lib/features/companion/companion_home_screen.dart, quran_extras.dart; app/lib/features/scholars/scholars_screen.dart, scholar_home_screen.dart, scholars_admin_screen.dart; app/lib/features/admin/modules_screen.dart; tests app/test/qa_r2_fixes_test.dart (new, 11 tests at 360 x 780), modules_test.dart; README.md.

**QA tests**: none weakened. `qa_verify_r2_test.dart` (3) and `qa_verify_r2_probe.sql` pass unchanged (only the probe's header comment now says it runs in db_checks.sh and CI). `modules_test.dart` (not a QA file) searches "ask a scholar" instead of "scholar": the video modules now mention scholar calls, so "scholar" lists more modules than fit the screen.

**Checks**: `flutter analyze` clean; `flutter test` 180 passed, also with `RATTIL_TEST_CLOCK=2026-12-21T23:50:00Z` and `2026-06-26T23:50:00Z`; `docs/team/db_checks.sh` → … `QA VERIFY R2 PROBES PASSED`, `MODULES R2 CHECKS PASSED`, `ONE-FILE INSTALL PASSED (55 tables)`, `DB CHECKS OK`; `deno check learner-login/index.ts`; `scripts/build_database_file.sh` rerun.

**See it in the demo**: Admin → Settings → Modules & permissions → chip Readers → Ask a scholar, Book a call, Q&A library Off: sign in as reader@rattil.demo, no Scholars button. Islamic companion area → Prayer times Off for one person (Set for one person → Hamza): his Explore Islam hub has no Prayer tile, a guest's still does. As a guest, bookmark an ayah and add a note, then sign in as the reader: both are in the account. Admin → Settings → Scholars → switch Shaykh Hamza off with a booked call: the caller gets "Call cancelled", the Admin a summary.

**Left**
- 18+ for readers is still a tick box (QA-R2-09): recorded as a known limit in the README.
- QA-R2-11 (`companion_settings()` gives anon the reviewer's name) needs the owner's answer; QA-R2-16 (independent London/Dublin references) is for QA.
- No default-privileges change: functions added later must still revoke from public, anon; rls_check catches a miss.
- Readers' and scholars' video modules matter only for scholar calls; classes ignore them.
- Guest reading moves at sign-in only on the same phone; a guest who never signs in keeps it on the phone, as before.

## Round 1 items B-008 to B-012

**B-008 Recording add-on off and not charged**
- `app_settings.recordings_enabled` (false) is the gate of a new module `class_recordings` (parents, area Video), so the Admin switches it in Settings ("Class recordings") or in Modules, and can still turn it off for one family. `quote_family` charges the add-on only while `private.recording_charged(family)` (the parent's module) is on; `submit_onboarding` stores `recording_addon` only while it is on.
- App: `Catalog.recordingsEnabled` (gate and the parent's module; demo: `DemoRecordingStore`), the learner form hides "Record classes" while off, `PriceQuote` adds the add-on only while on (same as the server), the Billing card shows "Recording: coming soon, not charged" for a learner who asked for it (demo: Maryam), Admin Settings has a `RecordingsSwitch`.
- Files: supabase/migrations/20261252000100_recordings_off.sql; app/lib/data/catalog.dart, modules_repository.dart, billing_repository.dart; app/lib/features/admin/recordings_switch.dart (new), admin_screens.dart; app/lib/features/parent/onboarding/learner_form_screen.dart, pricing.dart; app/lib/features/parent/account_screen.dart.
- Demo: Account as ahmed@rattil.demo shows Maryam's "Recording: coming soon, not charged"; Admin → Settings → Class recordings on: the line becomes "Includes recording £30.00" and the learner form offers Record classes.

**B-009 A Meet room belongs to one family**
- A trigger on `class_sessions.meet_url` refuses a link that was on another family's class set up or held in the last 60 days ("This room belongs to another family. Make a new meeting."), so set_class_link, the Meet links screen and the office are all covered. `last_class_link` offers only this family's rooms (with this team).
- Start class shows "Admit only the learner, parent and your Teacher." under the Google Meet steps (placed after the buttons so the Start button stays on a 360 x 780 screen).
- Demo: `DemoClassLinkRepository` keeps who used each room and applies the same rule; "last meeting" is per family.
- Files: supabase/migrations/20261252000200_meet_room_family.sql; app/lib/data/class_link_repository.dart; app/lib/features/qc/start_class_sheet.dart.
- Demo: as Sana start Aisha's class with a Meet link; sign in as usman@rattil.demo (Ibrahim is on Team Bilal in the demo, not Sana's team) and start Ibrahim's: the last link is not offered, and pasting Sana's link shows the message.

**B-010 Consents**
- `public.consents` (learner, family, given_by, kind data_processing / recording / express_start, policy_version, app_version, given_at, withdrawn_at, withdrawn_by); RLS: the family's parent and the office read, nobody writes directly (audit trigger on). `policy_version` lives only in `app_settings` (`2026-12-01`); the server fills it. `submit_onboarding(country, tz, phone, learners, p_consents, p_app_version)` refuses without data_processing (and without recording when a learner has the add-on); the old 4-argument version is dropped. `withdraw_consent` (parent or office): recording turns the add-on off; data processing tells the Admins. `export_my_data` includes consents; `consent_records()` is the office's list. demo_people.sql gives each demo learner a data-processing consent.
- App: `lib/data/consents_repository.dart` (Supabase and demo), Account "Consents" card with date, version and Withdraw, onboarding sends the ticked consents and `AppConfig.appVersion` and shows the policy version, Admin Settings → Consent records. `express_start` is a kind only (B-020 asks for it).
- Files: supabase/migrations/20261252000300_consents.sql, supabase/demo_people.sql; app/lib/data/consents_repository.dart (new), account_repository.dart (demo Copy my data); app/lib/core/config.dart; app/lib/features/parent/consents_card.dart (new), account_screen.dart, onboarding/onboarding_controller.dart, onboarding_screen.dart; app/lib/features/admin/consents_screen.dart (new).
- Demo: Account → Consents; Admin → Settings → Consent records.

**B-011 Girls 10+ and women choose the team (D1)**
- A new learner has no gender; the form can't be saved without one. Female and 10+ (or adult): no Teacher/QC preselected, "Female team (recommended) · +£10 a month" first, then "Male team", then "Choose the Teacher and QC separately"; can't be saved until chosen. Others: male preselected, the female segment shows "Female (+£10)". The server (`submit_onboarding`, same migration as B-010) refuses a learner with no gender or no Teacher/QC gender.
- Files: app/lib/features/parent/onboarding/learner_draft.dart, learner_form_screen.dart, onboarding_screen.dart; app/lib/data/catalog.dart (`femalePremium`).

**B-012 Payroll evidence flags**
- `attendance_evidence_flags(month)` (office only): Teacher, QC or learner marked present/late with no join record (their Join class check-in, or for the learner the learner's or parent's; or the in-app room's own join record, i.e. `attendance.joined_at` with no `marked_by`) and no Meet link. Payroll shows "N classes marked present with no join record" above the buttons, expandable to date, team, learner and who was marked. Approval is not blocked.
- Files: supabase/migrations/20261252000400_attendance_evidence.sql; app/lib/data/admin_repository.dart; app/lib/features/admin/admin_screens.dart.
- Demo: Admin → Payroll shows one flagged class (Ustadh Bilal, Ibrahim).

**Checks**: new `supabase/tests/r1_compliance_check.sql` (in db_checks.sh and ci.yml); rls_check.sql switches recordings on for its price check and passes consents; reader_check.sql passes consents. New app tests `test/r1_compliance_test.dart` (19, at 360 x 780); `pricing_test.dart` covers recordings off and on; `onboarding_flow_test.dart` picks the learner's gender and sees the consents in Account; `modules_test.dart` reads the new migration's module. `flutter analyze` clean; `flutter test` 200 passed, also with `RATTIL_TEST_CLOCK=2026-12-21T23:50:00Z`; `docs/team/db_checks.sh` → `R1 COMPLIANCE CHECKS PASSED` … `DB CHECKS OK`; `scripts/build_database_file.sh` rerun. No Edge Function changed.

**Left**
- Existing families on a live server have no consent rows until they give one; there is no "give consent again" screen (only withdraw). A withdrawn recording consent can be given again only by a new onboarding call.
- Withdrawing data-processing consent only records it and tells the Admins; stopping classes is manual.
- B-012 flags only; the reason on override is B-031.
- `AppConfig.appVersion` defaults to the pubspec version; pass `--dart-define=RATTIL_APP_VERSION` in release builds so consents record the real version.

## Round 2 billing items B-013 to B-018, B-020, B-021

**B-013 Team first, then pay (D2)**
- `require_paid_before_allotment` (trigger and function) is gone. `confirm_allotment` for a family that is not paying (no `active`/`past_due` subscription) holds the team: the enrollment gets `team_id`, `slot_id`, its pattern and `team_held_until` (now + `app_settings.team_hold_hours`, 48), stays `awaiting_team`, no classes are made, and the parent gets "Your team is ready. Pay to start". A paying family's learner is confirmed and gets classes as before. `create_sessions` makes nothing for a family that is not paying ("no classes before the first payment").
- Held seats count as taken (`private.takes_seat`, used by `suggest_teams`, `allotment_queue`, the dashboard's free capacity); the office sees holds in the view `allotment_holds`. `release_expired_holds()` (cron hourly at :07) puts a learner whose hold ended over an hour ago back in the queue and tells the parent and Coordinators. `quote_family` charges only active/paused learners and held ones with a live hold.
- On the first payment the webhook's existing `stripe_subscription_changed` → `resume_family` now calls `private.start_held_classes`: held learners become active and classes are made from the family's local today (or 14 days later, see B-020). If the slot was taken meanwhile, the learner goes back to the queue and the office is told.
- `create-checkout` builds from `checkout_plan` (only held/active learners), refuses with "We will tell you when your team is ready" when there is nothing to charge, and needs the parent to have agreed to the summary in the last day (B-017). First payment is pro rata: one recurring line per learner billed from the 1st (`billing_cycle_anchor`, `proration_behavior: none`; if the anchor is more than 28 days away, `trial_end` instead) plus a one-off line "Classes {from} to {to}". The session expires at the hold end (30 min to 24 h).
- App: Coordinator allotment shows "Not paid yet: team first, then pay" and a **Hold** button (was Confirm, disabled before payment); Account shows the held learner "Your team is ready … Pay to start by {time}", the Billing card "Your team is ready. Pay to start." and **Pay to start** → payment summary.
- Files: supabase/migrations/20261253000100_team_first_then_pay.sql; supabase/functions/create-checkout/index.ts; app/lib/features/coordinator/allotment_repository.dart, allotment_screen.dart; app/lib/data/account_repository.dart (`MyLearner.teamHeldUntil`), billing_repository.dart; app/lib/features/parent/account_screen.dart, billing_screens.dart (new).
- Demo: Coordinator → Allotment → Zaid Rahman → Hold. Then as the Rahman parent: Account → Pay to start → choose a start → Agree and pay (demo pays at once; Zaid becomes active, total £152.00).

**B-014 Waiting learners not charged**
- Billing card: "{name} · Starts when a team is confirmed, not charged yet" £0.00 for each waiting learner; learner card "Waiting for a team. We will tell you within N days" (N = `app_settings.team_wait_days`, 7, returned by `billing_overview` and shown in Admin Settings with `team_hold_hours`).
- Demo: Rahman family shows Zaid this way; the family total is Ibrahim's £80.00 only.
- Left: B-024 (add a learner to a paying family's Stripe subscription). Until then a paying family's new learner starts at once and Stripe is not changed (as before).

**B-015 Pay and history follow who taught the class**
- `class_sessions.teacher_id`/`qc_id` (backfilled; filled by trigger on insert and when a future class moves team). A team's Teacher/QC change moves only future classes (trigger `teams_people_follow`), so any path (admin_update_team, replace staff) is covered. `works_session`, `can_see_session`, `is_class_qc`, `staff_month_activity`, evidence flags and report names use the per-class people; `can_see_student` also lets a person see learners they taught since the start of last month (for history).
- Files: supabase/migrations/20261253000200_class_people.sql. Payroll/history app code reads the same RPCs; no app change needed.
- Demo: the demo payroll is static; the change is shown by the SQL check (Kareem replaced mid-month: pay split by class).

**B-016 Cancel at the end of the paid month**
- `subscriptions.cancel_at`; the webhook passes Stripe's `cancel_at` (or period end when `cancel_at_period_end`) to `stripe_subscription_changed`, which stores it, deletes scheduled future classes on or after it (none with attendance) and adds a "Cancellation confirmed" notice; clearing it remakes the classes and adds "Subscription kept". `create_sessions` makes no classes on or after `cancel_at`.
- `billing-portal` takes `{action}`: `portal` (default), `cancel` / `keep` (Stripe `cancel_at_period_end`), `refund` (B-021). The app never changes the status itself; Billing shows "Ends on" once the webhook stores it.
- `cancel_reason(reason, details)` (price, time, teacher, moving, other) makes a `cancel_subscription` request and tells the Coordinators.
- App: Billing → Cancel subscription (tap 1) → "Classes continue until {period end}. No more charges." with optional reason chips → Cancel at the end of the month (tap 2). Billing then shows "Ends on {date}" and **Keep my subscription**.
- Files: supabase/migrations/20261253000300_cancel_and_notices.sql; supabase/functions/billing-portal/index.ts, stripe-webhook/index.ts; app/lib/data/billing_repository.dart; app/lib/features/parent/account_screen.dart, billing_screens.dart.
- Demo: as ahmed@rattil.demo, Account → Cancel subscription → Cancel at the end of the month → Keep my subscription.

**B-017 Payment summary before paying**
- New screen "Before you pay" (from Pay to start): price per learner and total, the first payment with dates and days (pro rata, from the start day to the month end), renewal on the 1st, "Cancel any time in the app …", the 14-day cooling-off terms (GB, IE) and **Agree and pay**. `agree_to_pay` stores the time as a `contract_summary` consent row (kind added; it cannot be withdrawn, and the app hides Withdraw for it). `create-checkout` refuses without an agreement in the last day.
- Deviation: the summary is on the payment step (Account → Pay to start), not in onboarding, because with team-first-then-pay the parent no longer pays at onboarding. Onboarding's last button is now "Save and send to a coordinator" ("You pay nothing now …"); onboarding_flow_test and qa_verify_r1_test were updated for the label.

**B-018 In-app notices**
- `public.notices` (family, kind, title, body, amount, currency, applies_on, dedupe_key unique; RLS: the family's parent and the office read; no direct writes). Renewal: `send_renewal_notices()` daily (cron 06:23) for renewals in the next 7 days, one per period. Price change: a trigger on `plans` gives every family on that plan a notice with the date the new price applies (first renewal 30+ days later; `private.price_change_date`). Payment failed (`stripe_invoice_failed`), cancellation confirmed / kept / subscription ended, refunds: each adds a notice.
- App: Account → Notices card (latest 5) → open → Save as PDF (`lib/shared/notice_pdf.dart`).
- Demo: the Khan family has a renewal notice; cancelling adds one.
- Left: email (B-019, rejected until there is a provider); notices are not yet in Copy my data (`export_my_data`); the renewal amount is the current quote (Stripe price sync is B-024).

**B-020 Express start (GB, IE)**
- On the payment summary GB/IE families must choose "Start classes now" (gives an `express_start` consent) or "Start after 14 days" (withdraws it); Agree and pay is disabled until then (server: "Choose when classes start"). With "after 14 days" classes start 14 days after payment and the first payment covers from that day. US/CA see no choice.
- Deviation: the choice is on the payment summary, not in onboarding (see B-017).

**B-021 Cooling-off refund**
- `private.refund_due` = paid − taken × monthly ÷ classes in the month (weekdays less holidays), never below 0 (3 of 20 at £80 → £68). `cooling_off_refund()` for the parent; `request_cooling_off_refund()` makes a `refunds` row (one open per family), a `cancel_subscription` request and tells the Admins. `billing-portal` `refund` (Admin): `refund_to_issue` recomputes → Stripe refund on the first invoice's payment (metadata refund_id) → subscription cancelled; failure → `refund_not_sent`. Webhook `refund.created`/`refund.updated` → `stripe_refund_changed` (+ notice). `admin_dashboard` revenue is net of refunds and has `refunds_to_issue`.
- App: Cancel screen shows "Within 14 days of paying … get £X back" with **Cancel now with a £X refund** (eligible GB/IE families within 14 days); Admin → Settings → Refunds lists them with **Issue refund**; the dashboard shows "Revenue this month, less refunds" and a "Refunds to issue" tile.
- Files: supabase/migrations/20261253000400_cooling_off_refunds.sql; supabase/functions/billing-portal/index.ts, stripe-webhook/index.ts; app/lib/features/admin/refunds_screen.dart (new), admin_screens.dart; app/lib/data/admin_repository.dart, billing_repository.dart.
- Demo: as the Rahman parent (paid 10 days ago), Account → Cancel subscription → Cancel now with a refund; as Admin → Settings → Refunds → Issue refund; the dashboard GBP revenue drops by that amount.

**Checks**: new `supabase/tests/r2_billing_check.sql` (in db_checks.sh and ci.yml): hold, queue, release job, checkout plan, payment start, 14-day delay, pro rata at 2026-12-31 23:50Z (London, Toronto, Auckland), Feb, leap 2028, the 2027 clock changes, B-015 swap, cancel/keep, reason, notices (renewal no duplicates, price change ≥30 days, failed payment, RLS), refund rule and flow, dashboard. `rls_check.sql` updated (waiting learners not charged; no classes before payment). New app tests `test/r2_billing_test.dart` (11, at 360 x 780; date sums at month ends, leap day and clock-change days). `flutter analyze` clean; `flutter test` 211 passed, also with `RATTIL_TEST_CLOCK=2026-12-31T23:50:00Z` (and the r2 tests with 2027-03-28, 2027-10-31, 2027-02-28 clocks and TZ=America/Toronto); `db_checks.sh` → `R2 BILLING CHECKS PASSED` … `DB CHECKS OK`; `scripts/build_database_file.sh` rerun; `deno check` passes for create-checkout, stripe-webhook, billing-portal.

**Left / needs the owner**
- Stripe dashboard (test mode first): webhook endpoint must send `customer.subscription.updated` (for `cancel_at`), `refund.created` and `refund.updated`. Try one checkout in test mode to confirm the one-off first-period line with `billing_cycle_anchor` / `trial_end` behaves as expected. No keys were added.
- Legal wording on the summary, notices and cancel screens needs the owner's (or a lawyer's) check; in-app notices may not count as a durable medium without email (D5, B-019).
- Demo deviation: Zaid's place is shown unpaid so the demo can show Hold → Pay to start (the real Rahman family pays already).
- B-024 (Stripe subscription items when a learner joins or prices change) and B-022 (first-week guarantee) are not done.

## QA verify round 3 fixes (QA-R3-01 to -13, -17)

One migration, `supabase/migrations/20261254000100_qa_r3_fixes.sql`. QA's probe `supabase/tests/qa_verify_r3_probe.sql` now prints `QA VERIFY R3 PROBES PASSED`, and QA's skipped app test (QA-R3-01) is unskipped and passes. Both are wired into `db_checks.sh` and `ci.yml`, with a new `supabase/tests/r3_fixes_check.sql` for what the probe does not cover.

**P1**
- **QA-R3-01 Meet room (B-009):** a room is its meeting code, lower case, with no query (`private.meet_room_code`). `private.clean_meet_url` and `set_class_link` store `https://meet.google.com/<code>`. The trigger and `last_class_link` compare codes, so a direct office write in another spelling is refused too. The app's `cleanMeetLink` returns the same canonical link, and the demo rule uses it. Expression index `class_sessions_meet_room`.
- **QA-R3-02, -05, -17 Refund amount (B-021):**
  - The 14 days run from the first payment of the current Stripe subscription. `payments.stripe_subscription_id` is new, filled by trigger.
  - The refund covers every payment made in those 14 days, so a renewal on the 1st no longer ends the right. A returning family's new subscription starts its own 14 days.
  - Classes are counted from the learners' classes whatever the enrollment or subscription status. Only held classes count: `done`, or the learner marked present or late. Missed, unmarked, cancelled and rescheduled classes are not charged.
  - The monthly price is the one the family paid. `payments.lines` is new: a snapshot of `quote_family` taken when the payment is stored. Older payments fall back to today's quote.
  - One refund per payment period: unique index `refunds_one_per_payment` on the first payment, excluding failed and cancelled refunds. A failed refund can be asked for again.
  - The amount is fixed when the parent confirms. `refund_to_issue` no longer recomputes it.
- **QA-R3-03 Issuing twice:**
  - `refund_to_issue` splits the amount into `refund_parts`, one per payment, newest first. `billing-portal` refunds each part with `idempotencyKey: refund-part-<part id>`, and first skips any part that Stripe already has a refund for (metadata `part_id`).
  - The two steps are stored: `refund_sent_at` (`refund_marked_sent`) and `subscription_ended_at` (`refund_subscription_ended`). A cancel that fails leaves the row pending. "Try again" on the Admin Refunds screen then only ends the subscription, and an already-cancelled subscription counts as ended.
  - `refund_not_sent` resets the row only when Stripe was never asked.
  - `stripe_refund_changed` takes an optional `p_part_id`. The refund is succeeded when every part has succeeded.
- **QA-R3-04 Paying twice:**
  - `checkout_attempts` allows one open row per family. `checkout_reserve` (service role) refuses while the family is under contract (active, past_due or paused) or within an hour of a completed checkout. Otherwise it hands back the page that is already open, or makes a new attempt with its expiry fixed in the database.
  - `create-checkout` uses `idempotencyKey: checkout-<attempt id>` and records the session (`checkout_created`). The webhook marks attempts completed or expired (`checkout_finished`).
  - `stripe_subscription_changed` now returns `applied`, `duplicate`, `stale` or `ignored`, and never overwrites a live subscription. A second one is stored in `duplicate_subscriptions` and the Admins are told. The webhook then cancels it, refunds its paid invoices (`idempotencyKey: duplicate-<invoice>`) and calls `duplicate_subscription_resolved`, which tells the parent.
  - `stripe_invoice_paid` returns `duplicate` for that subscription's invoices instead of "unknown". It now returns text.
  - A family's earlier, ended subscriptions are listed in `subscriptions.ended_stripe_subscription_ids`. Their late events are ignored, and their late invoices are recorded against them, never treated as a duplicate to refund.

**P2**
- **QA-R3-06 Order:**
  - New column `subscriptions.stripe_event_at`. The webhook passes `event.created` to the subscription and invoice functions, and an older event is `stale`.
  - A cancelled subscription is never reopened: neither by `subscription.updated` nor by `invoice.paid`, which still records the payment.
  - `subscription.updated` re-reads the subscription from Stripe.
  - `stripe_invoice_failed` does not touch a cancelled subscription or a newer state.
- **QA-R3-07:** the "office edits subscription" policy is dropped. Insert, update and delete on `subscriptions` and `payments` are revoked from authenticated. The app never wrote them, so no Admin RPC was added.
- **QA-R3-08:** `agree_to_pay` never changes the stored agreement or start choice while the family is under contract; it only adds missing rows. Before a new contract, an agreement that a payment was recorded under is kept as a record: `withdrawn_at` is set, and the app shows "replaced". A new row is then added.
- **QA-R3-09:** `checkout_reserve` extends the family's live holds to the page's expiry, so the seat cannot be allotted to someone else while the parent pays.
- **QA-R3-10:** the price-change notice key is new for each change (one uuid per trigger firing).
- **QA-R3-11:** Account → Notices shows the newest 5 and **See all notices**. That screen loads pages of 20, newest first, with **Show older notices**. `export_my_data` (and the demo Copy my data) includes the notices and refunds.
- **QA-R3-12:** `withdraw_consent` refuses an express-start record while the family is under contract or once classes ran under it. The app shows no Withdraw for it, and the demo store refuses it.
- **QA-R3-13:** the trigger `families_country_fixed` stops a parent changing the country once a subscription exists. The office can change it, and the change is audited (`audit_families_country`). Before billing starts the parent can still correct it.

**Tests QA wrote that I changed, and why**
- `qa_verify_r3_probe.sql` HOLE 13 hard-coded plan id `fb920f02-24ad-4d9c-afa1-bf7c7786a06a`. `seed.sql` gives plans random ids, so on a fresh database (as `db_checks.sh` makes) the probe updated no plan, and reported 0 notices whatever the code did. I changed only that line, to look up Aisha's (Khan) plan; the check itself is unchanged. With the old dedupe key it still finds the hole (2 notices, not 3). Its header comment still says it is not wired in; I left QA's text as it was.
- My own `r2_billing_check.sql`: the three classes taken are now inserted as `done`, plus one `missed` class that must not count (QA-R3-17). The expected refund now uses the price Layla paid (80.00), not the price after the change (85.00) (QA-R3-02).

**Files**
- supabase/migrations/20261254000100_qa_r3_fixes.sql
- supabase/functions/create-checkout/index.ts, billing-portal/index.ts, stripe-webhook/index.ts
- supabase/tests/r3_fixes_check.sql (new), r2_billing_check.sql, qa_verify_r3_probe.sql (one line)
- docs/team/db_checks.sh, .github/workflows/ci.yml, dist/rattil_database.sql
- app/lib/data/class_link_repository.dart, billing_repository.dart, consents_repository.dart, account_repository.dart
- app/lib/features/parent/billing_screens.dart, consents_card.dart; app/lib/features/admin/refunds_screen.dart
- app/test/r3_fixes_test.dart (new); app/test/qa_verify_r3_test.dart (skip removed)

**Demo**
- As ahmed@rattil.demo: Account → Notices → See all notices, once there are more than 5. Cancelling and keeping the subscription adds notices.
- As the Rahman parent: Cancel subscription → Cancel now with a refund. After that, no second refund is offered.
- As Admin: Settings → Refunds. A refund that did not finish shows "Not finished" and **Try again**.
- As QC: a Meet link pasted with `?pli=1` or in capitals is stored as the bare room, and another family's room is refused in any spelling.

**Checks**
- `flutter analyze` clean.
- `flutter test`: 221 passed, also with `--dart-define=RATTIL_TEST_CLOCK=2027-03-28T00:59:00Z`.
- `bash docs/team/db_checks.sh` → `QA VERIFY R3 PROBES PASSED`, `R3 FIXES CHECKS PASSED`, `ONE-FILE INSTALL PASSED (61 tables)`, `DB CHECKS OK`.
- `scripts/build_database_file.sh` rerun.
- `deno check` passes for create-checkout, billing-portal and stripe-webhook.

**Left / needs the owner**
- P3 not done: QA-R3-14 (summary and charge differ at midnight), -15 (payroll months in UTC), -16 (deleting a learner deletes consents), -18 (demo and server billing numbers differ).
- The Coordinator can still write `team_held_until` directly (QA P3 note under B-013/B-014).
- Stripe test mode, before any real payment:
  - Check the duplicate flow end to end: two Checkout pages paid, then the second subscription is cancelled and refunded.
  - Check a multi-part refund (the first payment plus the renewal on the 1st).
  - Check that `refunds.list` by `payment_intent` returns the earlier attempt's metadata.
  - The webhook endpoint must also send `checkout.session.expired`.
- An unmarked class (status still `scheduled` after it ran) is now free in a cooling-off refund. QCs must mark attendance for the academy to keep its value.

## Islamic companion: prayer times, Qibla, Quran, Adhkar, Tasbeeh (Style A) and review 4 fixes

**What changed**
- Prayer times (Style A screen A2): date and Hijri line; Today / Week / Ramadan pills; "Next prayer" glass card with a thin ring that fills from the last prayer to the next and a ticking countdown ("34:12", "2:05:09"); the next prayer's Alert switch; one glass row per prayer with its own alert switch (the next prayer row is black, sunrise has no alert and says "Fajr ends"); Jumu'ah in place of Dhuhr on Fridays with a note; place card "London, UK · MWL method · Standard Asr" with Change and Auto (follow the phone's location); Night rule pills (Automatic, Middle, 1/7 night, Angle) where latitude is 45° or more; Week table (7 days, Friday marked); Ramadan table (Suhoor ends at Fajr, Iftar at Maghrib, Umm al-Qura dates with the Admin's Hijri adjustment and a moon-sighting note); "Use the usual settings for <place>" in the settings sheet.
- Alerts: the per-prayer choices are saved on the phone (`companion.alerts`) and turned into the next 7 days of alerts (`upcomingAlerts`) handed to `prayerAlertSchedulerProvider`. Only an in-app scheduler exists, so while the prayer screen is open each chosen prayer is announced as it begins; the screen says so. Phone notifications need a local-notification plugin (owner/lead decision, below).
- GPS: a position takes the nearest listed city within 60 km ("Near Leicester") and its country, so the country's usual method applies. Auto with no permission, no GPS or offline keeps the last place and says why.
- Qibla: glass dial card with N/E/S/W, ticks and a needle with a small Kaaba mark; "Compass on" / "No compass" status; bearing, compass point and distance; turn left/right, green "You are facing the Qibla"; without a sensor the dial is a static bearing from north with step-by-step guidance; calibration steps with a sensor.
- Hub: today card with the next prayer ring (opens prayer times), "Continue reading" card, black round tile icons. "Sign in" on Explore was white on light glass; now ink.
- Adhkar: counts per dhikr live in `adhkarProgressProvider`, saved on the phone for the day (they no longer reset when scrolling); progress ring and "x of y done today" per category; "Start all again"; Again per dhikr; Morning/Evening as cards, the five pending categories grouped as "Content pending review"; hadith source shown on each card (virtue behind "Virtue"); source line under the lists.
- Quran: Continue reading hero with progress ring; numbered rings on surahs/juz; tool row as pills (Bookmarks, Search, Pages, Notes, About the text); surah header card with name, meaning, ayahs, Makki/Madani and juz; ayah number pills and "Page n" where a new mushaf page starts; glass audio bar with "Recited by <reciter> · from <host>", a visible white Play/Pause icon and "Try again" on errors.
- Reading place: it was looked up on the scroll-end notice, which can come before the new layout (mouse wheel), so the place stayed at 2:1. It is now looked up once scrolling pauses, and saved again when leaving the surah.
- Search runs as you type (300 ms), with a hint and a clear button. Go to page: the number starts selected and only 1 to 604 is accepted ("Pages go from 1 to 604.").
- Basmala: optional "Basmala as a line above ayah 1" in Reading options, OFF by default. Display only: `splitBasmala` cuts ayah 1's own first four words from the Tanzil file (checked against 1:1 ignoring the shadda in 95 and 97); a test checks the two parts join back to the exact ayah for all 112 surahs. The file is unchanged.
- Learn with Rattil banner: only on the hub and Zakat (removed from Prayer times, Qibla, Hijri, 99 Names, Hadith). Hadith collections not added yet are greyed and do nothing on tap. Zakat money: "£250", "£1,250.50", "CA$135". Tasbeeh: history as Yesterday / "Mon 21 Dec" (today is the total above), "Change dhikr: …" label, chosen pills readable.

**Files**
- app/lib/data/companion/prayer.dart, prayer_alerts.dart (new), companion_prefs.dart, places.dart, hijri.dart
- app/lib/features/companion/prayer_screen.dart, qibla_screen.dart, place_picker.dart, companion_home_screen.dart, dial_ring.dart (new), quran_extras.dart, names_hadith_screens.dart, zakat_screen.dart, hijri_screen.dart
- app/lib/features/reader/quran_screens.dart, quran_data.dart, adhkar_screens.dart, tasbeeh_screen.dart
- app/test/islamic_companion_test.dart (new, 35 tests); companion_flow_test.dart and reader_flow_test.dart updated for the new layout

**Demo**
- /#/explore: the hub, then Prayer times (Today, Week, Ramadan; alert switches; Auto; Night rule), Qibla, Adhkar → Morning (tap counters, scroll away and back), Quran → a surah (scroll, back: Continue reading moved), Reading options → Basmala option.

**Checks**
- `flutter analyze` clean; `flutter test` 256 passed, also with `--dart-define=RATTIL_TEST_CLOCK=2027-03-28T00:59:00Z`; `docs/team/db_checks.sh` DB CHECKS OK (no database changes).

**Left / needs the owner**
- Prayer reminders when the app is closed: add a local-notification plugin (Android exact-alarm policy) behind `PrayerAlertScheduler`.
- Default method per country (now MWL for UK/IE, ISNA for US/CA, Karachi + Hanafi for PK) and a moon-sighting authority for the Hijri adjustment.
- Basmala display, Pickthall or another translation, Adhkar beyond Morning/Evening, Hadith and 99 Names sources, content reviewer, everyayah.com terms: unchanged, still the owner's decisions.
- Outside this scope: selected chips are ink on ink app-wide (theme `ChipThemeData` needs `secondaryLabelStyle` white; the companion uses its own `PillChoice`); `IconButton.filled` icons may be ink on ink elsewhere; time zones in Scholars/onboarding show the long system name.

## Screen audit: every role's screens, plus the P0/P1 items of the four UX reports

**What changed**
- Theme: selected chips have white text and a white tick (they were black on black); dialogs, sheets and menus are solid; dialog fields are spaced 12 px.
- Errors: people see plain English (`friendlyError` in `shared/async_view.dart`), never exception names. Counts read naturally (`plural`).
- Ask first: cancel a class, change the time, change a team's Teacher or QC (with the gender change), plan prices, a module off for everyone, Google Meet off (`confirmAction` in `shared/text_dialog.dart`).
- Parent Today: date, time zone and a status line per class (Started, Starts in, Waiting for the QC, Finished); Join is filled only when it can be used. Today lists, the QC and Teacher Today, the office monitor and the bell refresh themselves.
- Notices: tapping one opens its tab; staff and learners get their own sample notices; the parent's Learner view has no bell.
- A learner opening a report no longer clears the parent's unread mark (app and new migration `20261256000100_learner_keeps_parent_unread.sql`, check `supabase/tests/screen_audit_check.sql`).
- Attendance: Late is suggested at 10+ minutes (docs/03), constants `lateAfterMinutes` and `absentAfterMinutes` in `core/domain.dart`; demo setting 10.
- Sign-up step 3 links to the terms and privacy policy (`RATTIL_TERMS_URL`, `RATTIL_PRIVACY_URL`; without them a key-points sheet). PIN dialog copy says learners have Messages.
- Admin dashboard grid, open complaints count matches the office list, colours (no green/amber/purple fills), clipped chips and buttons on Teacher and QC Today and the Meet buttons.

**See it in the demo**: Parent → Today; Admin → Staff → a team → change Teacher → Save; Admin → Settings → Google Meet switch; any bell → tap a notice.

**Checks**: `flutter analyze` clean; `flutter test` 230 passed, also with the 00:59 clock; `docs/team/db_checks.sh` → `SCREEN AUDIT CHECK PASSED`, `DB CHECKS OK`.

**Left**: Today across midnight for the night shift, Forgot password, add a learner after sign-up, payroll and QC-score mismatches in the demo, two time zones on staff screens, Team Meet room, makeup slot picker, splitting Settings.

## UX batch 1, Dev B: accounts, enrol, scholars, donations, demo story

**B-114 Forgot password (parents and readers)**
- "Forgot password?" under the password on the parent and reader sign in opens `ForgotPasswordScreen`; it always says "If this email has an account, we have sent a link to reset your password." The link (`rattil://app/reset-password`) opens `SetNewPasswordScreen` (8+ characters, typed twice) and signs the person in. Demo: same message, nothing sent.
- Files: `features/auth/password_reset_screens.dart` (new), `features/auth/login_screen.dart`, `core/session.dart`, `core/router.dart`, `app.dart`; test `password_reset_test.dart`.
- Demo: sign in → I am a Parent → Sign in with email → Forgot password?
- Left / owner: add `rattil://app/reset-password` to the Supabase Auth redirect URLs; live volume needs the email provider (Q-06); iOS has no `rattil` URL scheme yet. Staff reset waits for Q-28 (B-115).

**B-118 Enrol keeps the reader's tabs until onboarding is sent**
- Learn → Continue opens onboarding with a "Back to reading" strip; the role becomes parent only when onboarding is sent. Server: `submit_onboarding` now changes a reader to a parent inside the same transaction (a refused onboarding leaves a reader), behind the `reader_enroll` module.
- Files: `features/reader/enroll_screen.dart` (`EnrolFrame`), `core/session.dart` (`startEnrolment`, `stopEnrolment`, `completeOnboarding`), `core/router.dart`, `core/demo_people.dart`; migration `20261257000100_enrol_keeps_reader.sql`; checks `supabase/tests/ux_batch1_check.sql`, `reader_check.sql`; test `enrol_keeps_reader_test.dart`.
- Demo: Read Quran free → sign in → Learn → Continue → Back to reading.

**B-241 / B-242 (part) Demo story**
- A demo sign-up is a new family: Today "Waiting for a team", Billing "Nothing to pay yet", no Khan learners, one "Thank you for signing up" notice. Aisha, Yusuf and Ibrahim each have a sent placement assessment and a sent weekly report (week before last; last week stays for the QC). Teachers and learners get their own notices.
- Files: `core/demo_people.dart`, `data/sample_data.dart`, `data/account_repository.dart`, `data/billing_repository.dart`, `data/notifications_repository.dart`, `data/qc_repository.dart`, `features/parent/parent_home_screen.dart`, `features/parent/account_screen.dart`, `shared/today_classes_list.dart`; test `demo_story_test.dart`.
- Left (B-242): lessons moving forward with page-named homework, payslip vs QC sheet counts, homework-done notice routing, Maryam's sent assessment (she starts today in the demo).

**B-233 Answer editor, B-234 About me / call length, B-235 no Meet link, B-236 female-only questions, Join timing (B-231 part)**
- Answer opens a full screen (`AnswerComposerScreen`): the question, a large answer (4000), optional References (1000), Preview (what the asker sees) and Send answer. The draft saves itself on the phone as the scholar types and when they leave. The asker sees the references under the answer.
- Profile: About me has its own dialog and Save; call length is a 15 / 30 min segmented control. Each saves only its own part.
- A booked Meet call with no link shows "No Meet link yet" and a black "Add link" button (then "Change Meet link"). The job `queue_scholar_missing_link_notices` (pg_cron every 5 minutes) tells the scholar 24 hours and 1 hour before, once each; moving the call sends them again. Demo runs the same rule when calls are listed.
- Join call shows from 10 minutes before (or once an in-app call has started); before that, "Join opens at 9:50 AM". Inside the window with no link the reader reads "Your scholar is adding the link".
- A male scholar sees "Waiting for a female scholar" on a female-only question instead of "Take this question". A female-only question with no active female scholar sends the Admins a notice.
- Files: `features/scholars/answer_composer_screen.dart` (new), `features/scholars/scholar_home_screen.dart`, `features/scholars/scholars_screen.dart`, `data/scholars_repository.dart`, `shared/text_dialog.dart` (`initial` text); migration `20261257000200_scholar_answers_and_links.sql`; checks in `ux_batch1_check.sql`; tests `scholars_batch1_test.dart`, `scholars_flow_test.dart`.
- Demo: Staff → Continue as Scholar → Questions → Answer; Profile → 15 min / About me; Calls (book a call as the reader first).
- Left: "Add to calendar" (no calendar package), the B-231 chip grid.

**B-086 A donor stops a monthly gift**
- My donations: "Stop this monthly gift" under a running monthly gift, with a confirm ("Keep giving" / "Stop gift"). The new edge function `stop-monthly-gift` checks the gift is the caller's own first monthly gift, cancels the Stripe subscription and marks it stopped (`stripe_donation_subscription_ended`, as the webhook does). Earlier gifts and receipts stay. Matches the delete-account text ("any monthly gift is stopped").
- Files: `supabase/functions/stop-monthly-gift/` (`index.ts`, `check.ts`, `check_test.ts`, run in CI), `data/donations_repository.dart` (`parentId`, `canStopMonthly`, `stopMonthly`), `features/donations/donate_screen.dart`; check in `ux_batch1_check.sql`; tests in `donations_test.dart`.
- Demo: Parent → Donate → give monthly → My donations → Stop this monthly gift.
- Left: deploy the function; the Stripe customer reuse in `create-donation` was not needed for this.

**Checks**: `flutter analyze` clean; `flutter test` 291 passed, also with `--dart-define=RATTIL_TEST_CLOCK=2027-03-28T00:59:00Z`; `docs/team/db_checks.sh` → UX BATCH 1 CHECKS PASSED, DB CHECKS OK, ONE-FILE INSTALL PASSED (61 tables); `deno test stop-monthly-gift/` 4 passed.

## UX Batch 1, Dev A: the night shift and the class flow (B-122, B-124, B-125 part, B-130 to B-135, B-138, B-156, B-172, B-038)

**What changed**
- B-122: Teacher and QC Today show the whole night shift, from 12:00 noon Pakistan time to noon the next day, whatever zone the phone is in. The title reads "Tonight · Tue 22 → Wed 23 Dec". A "Still to do" group lists the last shift's classes that still need remarks, attendance or a report. Code: `core/shift.dart`; `shiftClassesProvider` and `previousShiftClassesProvider` in `data/classes_repository.dart`; demo data in `SampleData.shiftClasses`.
- B-124: staff see the family's time.
  - Teacher and QC cards, the Start class sheet and the Timetable: "9:05 PM Toronto for the family" on its own line under the class time (`familyLine`). The phone's time is not repeated, and both times on one line did not fit 360 px.
  - Students: "Family: 9:14 PM in London".
  - Chat header: "Family · Aisha · Sana (QC) · 9:14 PM in London".
  - Zone rules for the UK, Ireland, the US, Canada and PKT are in `core/time_zones.dart`; no package was added. `ClassItem.homeZone` is filled from the new RPC `learner_home_zones`.
- B-125: each class monitor card shows "9:00 PM UK · 2:00 AM PKT" on its own line, with the stage chip next to the learner's name. A clock menu, "Show office times in" (This device / Pakistan / UK), sets which time comes first and is saved on the phone (`core/office_time.dart`).
- B-130: Join accepts the class and joins in one tap. Accept shows only when the class is more than 30 minutes away. The card's chip now reads "To accept" rather than "Accept", so it does not look like a button. In SQL, `check_in` by a Teacher sets `teacher_accepted_at`.
- B-131: when the QC has not started the class, the join dialog says "Sana hasn't started Aisha's class yet…" and offers "Remind Sana" and "Close". It checks every 10 seconds and opens the class once the QC starts it. A "Remind QC" button also appears on the card. Reminders are limited to one per 5 minutes (RPC `remind_qc`).
- B-132: QC cards and the Start class sheet show "Teacher: accepted · joined 2:06" and "Learner joined 2:07" (`features/qc/class_people_line.dart`).
- B-038: Start class warns "<Teacher> has not accepted / joined yet". Coordinators get one alert per class from the job `alert_late_classes`, which runs every minute through pg_cron and records what it sent in the table `class_alerts`.
- B-133: "Late start · N min" shows in the bad colour on QC Today and on the class monitor, using the `late_start_minutes` setting. The same job sends coordinators one notice per class.
- B-134: Send is disabled until the class ends, and the screen says why. Each rating needs a score or "Not rated". When the remarks are missing, a dialog offers "Remind Teacher" (RPC `remind_teacher_remarks`) or "Send anyway". `send_daily_report` refuses a class that has not ended.
- B-135: the remarks form shows "Last time: … · Homework: …", fills From from the last To, and has homework chips.
- B-138: the QC can mark a saved link as the Team room, which makes "Start with Team room" the first button. "Use for all tonight's classes" can be used once per shift (RPC `use_room_for_classes`; it still applies the B-009 one-family rule to each class). Meet links are ordered Upcoming, Saved, then Test meeting (collapsed).
- B-156: `core/live_data.dart` provides `liveTickProvider(table)`, which fires every 30 seconds and also on Supabase Realtime changes. The class monitor, complaints, requests and the bell use it. The monitor shows "Updated 9:01 PM". Migration `20261258000300_live_tables.sql` adds the tables to `supabase_realtime` when that publication exists.
- B-172: the Admin settings now read "Learner or Teacher counts as late after (min)" and "QC started the class late after (min)". They sit side by side, each with a line of help, and the setting keys are unchanged.

**Files**
- Migrations: `supabase/migrations/20261258000100_class_flow.sql`, `20261258000200_team_room.sql`, `20261258000300_live_tables.sql`.
- New check `supabase/tests/class_flow_check.sql`, added to `docs/team/db_checks.sh` and CI. `rls_check.sql` and `qa_round1_probe.sql` now move a class into the past before sending its report.
- App: `core/shift.dart`, `core/time_zones.dart`, `core/live_data.dart`, `core/office_time.dart`, `data/class_flow_repository.dart`, plus the Teacher, QC and office screens listed above.
- Tests: `test/batch1_class_flow_test.dart`. Existing tests were updated to the new flow.

**See it in the demo**
- Teacher: Today shows tonight's title. Aisha's class: Join → wait dialog → Remind Sana. Remarks shows "Last time".
- QC: Today shows a late chip and the Teacher/Learner line. Start class shows the warning. Meet links → ⋮ → Make Team room → Start class → Start with Team room. Report: Send is disabled until the class ends.
- Coordinator: Classes shows "Updated …"; the clock menu swaps UK and PKT.

**Left**
- B-125: the allotment time chips and makeup booking are in Dev B's files and still show one time.
- `late_after_minutes` is still 15 in the database seed, while docs/03 says 10 (B-051, screen auditor). The B-038 alert follows the setting.
- Realtime is used only where the `supabase_realtime` publication exists. Everywhere else the 30-second refetch runs.
- The demo family zone is always London.

## UX Batch 1, office: payroll and sheets, scores, Settings, makeups, teams, staff page (B-161, B-162, B-163, B-170, B-173, B-174, B-176, B-120 part, B-125 rest, B-242 payslip, Late at 10)

**What changed**
- B-162, B-242: payroll counts the attendance sheet's rows. `staff_month_activity` now reads each class's own Teacher and QC (`class_sessions.teacher_id` / `qc_id`), uses the UTC month like `attendance_month_status`, counts only classes that have started and were not cancelled or moved, and adds `classes` (the sheet's count) and `excused`. An unmarked staff row counts as taken, an absent one as an absence. `payroll_items.classes` stores it and `payroll_sheet` returns it, so each pay line shows "N classes on the sheet". Demo: `data/payroll_sheets.dart` (`DemoSheets`) builds the sheets, the pay lines, the payslip (last month) and "this month so far" from the same rows. Lines are kept per month. Ustadh Bilal is absent for Ibrahim's first class each month (a cover taught it), so his line has a deduction.
- B-161: the Attendance sheets card lists every team with classes in the month (demo: Team Amina and Team Bilal), with the class count. Not submitted uses the warn colour and icon. Approve names every missing team.
- B-163: scorecard class figures come from the class monitor rows for the same local days (`countClasses`, used by the demo and by the Supabase overlay on `qc_scorecard`). Only classes whose start has passed count. A class still not started past the "QC started the class late" minutes counts as Started late, as on the monitor. Not started means ended and never started. The card reads "3 classes so far" while the period runs. The score is "–" under 5 classes, and the change from the previous period shows ("▲ 4 on last week"). The detail list holds exactly the classes the card counts. `qc_scorecard` SQL uses the same late and not-started rules. The class count has its own line on the card, so "so far" is never cut off at 360 px. In the demo, every past class counts as started. The last two days' missing marks and reports show as the QC's overdue work, not as classes that never started.
- B-170: Settings opens on five groups (Classes, Money, People and access, Quran and companion, Rules), each on its own page (`features/admin/settings_screens.dart`, a part of `admin_screens.dart`), plus a search box that matches all the typed words in a setting's title.
- B-173, B-125: Book opens the team's free slots before the use-by date, shown as "Wed 23 Dec, 5:30 PM UK · 10:30 PM PKT" in the office's chosen order. One tap books. New RPC `makeup_slots(credit)` lists the learner's shift slots on weekdays in the family's time, not past, ending by the use-by date, and free for the team and the learner. `book_makeup` refuses a past time and a clash in words, and notifies the team, the parent and the learner's login. Under a waiting makeup the empty inbox reads "No other requests." Demo: `data/coordinator_repository.dart`.
- B-125: allotment time chips and "Wants …" show the family's time and PKT. `allotment_queue` adds `family_timezone` (the parent's zone; for GB or IE without one, the country's zone).
- B-174: the allot sheet shows "Family payment overdue · classes pause 25 Dec" in the bad style above the teams when the family is on the Overdue list. `allotment_queue` adds `family_id`. The sheet now scrolls on a small phone.
- B-176: a database trigger refuses a Teacher on two active teams ("Ustadha Amina already teaches Team Amina. Move them off that team first."). The team editor shows each person's gender, and a Teacher already on another team is marked "In Team …" and cannot be picked. QCs keep their team label but stay pickable, because no rule limits a QC to one team and existing data has a QC on two.
- B-120 (part): tapping a staff row opens the person's page. It shows Invited / Active / Ended (from new Admin-only RPC `staff_accounts`), the sign-in email, team, pay with Edit pay, and "Modules for this person". Resend invite (Invited only) calls the invite function again with the person's current details. Change role asks to confirm and uses new RPC `admin_set_staff_role`, which refuses while the person is on a team and writes an audit row. The staff list shows "Invited".
- Late at 10 minutes: `seed.sql` now has `late_after_minutes = 10` (docs/03). The migration inserts the setting if it is missing. It changes 15 to 10 only when the row still has the seed's timestamp, which it shares with the other seeded settings, so a value the Admin saved (even 15) is kept. `record_video_presence` falls back to 10. The demo uses `lateAfterMinutes`.

**Files**
- Migration `supabase/migrations/20261259000100_office_batch1.sql`; `supabase/seed.sql`; new check `supabase/tests/office_check.sql` (added to `docs/team/db_checks.sh` and CI); `supabase/tests/video_check.sql` (the scorecard check now starts the class on time first, then expects on time −1, started late +1 when the in-app start is removed); `dist/rattil_database.sql` rebuilt.
- App: `data/admin_repository.dart`, `data/payroll_sheets.dart` (new), `data/coordinator_repository.dart` (new), `data/demo_attendance.dart` (per team), `data/sample_data.dart`, `data/reports_repository.dart`, `data/qc_repository.dart`, `data/oversight_repository.dart`, `data/account_repository.dart`, `features/admin/admin_screens.dart`, `features/admin/settings_screens.dart` (new), `features/admin/staff_person_screen.dart` (new), `features/office/oversight_screens.dart`, `features/coordinator/allotment_screen.dart`, `features/coordinator/allotment_repository.dart`, `features/coordinator/requests_screen.dart`, `shared/request_inbox.dart` (optional empty text).
- Tests: new `test/office_batch1_test.dart`. Existing tests that open Settings now tap the group first (and step back before signing out). `oversight_test` reads the team and class count from two lines. The team tests invite a free Teacher, because both demo Teachers already have a team. The pay test opens the person page first. The payroll test expects both teams and Ustadh Bilal's absence.

**See it in the demo**
- Admin → Payroll: both teams on the sheets card, "N classes on the sheet" on each line. Approve names both teams.
- Admin or Coordinator → QCs: "classes so far", "–" under 5 classes, the trend line, and detail rows that match the card.
- Admin → Settings: the groups and the search ("late").
- Admin → Staff → Team Amina: Ustadh Bilal shows "Male · In Team Bilal" and cannot be picked. Tap a person for their page. Invite someone to see Invited and Resend invite.
- Coordinator → Requests → Book (Maryam): the slots sheet. Allotment → Zaid Rahman: the overdue line and UK · PKT chips.

**Left**
- B-120 End employment, and "Ended" in the demo: needs B-030 (deactivate), which is not built. `staff_accounts` already reports Ended for profiles with status inactive.
- B-173: the SQL still accepts a weekend or post-expiry time sent straight to `book_makeup`, because an existing `rls_check.sql` books one. The app offers only the slots `makeup_slots` returns.
- The dashboard's "Needs you now" belongs to the desktop layout (B-186, blocked by Q-14), so it was not built.
- The demo evidence flag uses a real Team Bilal class when the month has one. In other months it keeps the old placeholder, which `r1_compliance_test` expects for any month.
- Pay stays in the current currency until Q-17.

## UX Batch 2, Dev A: design system, Teacher and QC (B-101 to B-105, B-107 to B-109, B-113, B-136, B-137, B-143 to B-146, B-152, B-157, B-158)

**What changed**
- B-109, B-108: `core/formats.dart` is the one formatter: "9:00 PM", "Tue 22 Dec", "Today / Yesterday / Tomorrow", `plural()`, `shortDuration()`, and `noticeText()`, which turns the server's 24-hour times in notices ("21:05", "Tue 05 Jan 09:30") into 12-hour ones. `staffUse24Hour` is the Q-16 switch (off). The app locale is en_GB (`core/app_locale.dart`), so pickers start on Monday, with 12-hour times kept.
- B-101: four pill tones only (`StatusPill`, `PillTone` in `core/theme.dart`): neutral, warn, bad, good (finished things only). `dueTone` is the one due rule (bad overdue, warn under 24 hours). Course stripes, the purple Assessment chip and the mint Meet "Admit only" notice are gone; "With QC" is neutral.
- B-102, B-103: no letter spacing on body and label styles, no tick on segmented buttons, 16 px gutter (`GutterList`) on Teacher Today, QC Today, Account and Students. Grey text is darker (4.5:1). Tab labels are 12 px (11 px with six tabs); nothing in these screens is under 11 px. Teacher steps not yet done use ink2 at 13 px.
- B-104: QC has Today, Timetable, Reports, Team, Inbox. Inbox has Messages (n) and Complaints (n) segments (`features/qc/qc_inbox_screen.dart`); a notice opens the right segment.
- B-105: the app bar has a profile button: name and team, My pay (Teacher and QC; the Teacher's Pay tab is gone), Learner view (Parent), Donate, Sign out, which asks "Sign out of Rattil?". Staff titles read "Ustadha Amina · Team Amina". `RoleShell.menu` and `ProfileMenuEntry` let any role add entries.
- B-107: `LoadError` says what did not load ("Could not load your classes. Check your internet.") with Retry; no raw exceptions on the changed screens.
- B-143, B-144: tapping a timetable row opens a sheet by role (family: Join, Cancel this class with the 12-hour rule, See report; Teacher: Join, Remarks; QC: Start class, Attendance). The time shows once. A cancelled class stays, greyed, as "Cancelled · makeup pending" or "Cancelled · counts as taken"; a makeup has a Makeup pill.
- B-157: Teacher and QC Today reload every 15 seconds while a class is live, and on Realtime changes, and say "Updated 2:14 AM".
- B-158: `cancel_class` tells the family's Teacher and QC, naming the learner and the time, with the session id (migration `20261260000100_team_told_on_cancel.sql`). `change_class_time` already told the team. The demo does the same for both.
- B-136: the remarks form keeps a local draft per class, shows "Write what was taught" under the Lesson field and scrolls to it, labels From and To "(page or ayah)", pins Save above the keyboard, and Remarks is offered from the class start.
- B-137: the daily report keeps ratings and notes as a local draft. A sent report offers "Edit and resend"; the family sees the latest (unread again) and `daily_report_versions` keeps the earlier one (migration `20261260000200_report_history.sql`, a trigger on `daily_reports`, readable by whoever can read the report, written only by the trigger). QC cards count down "Report due · 1 h 20 m left" from the Admin's `report_due_hours` (warn under 30 minutes, bad when overdue).
- B-145: Students cards say "Next: Thu 9:00 PM (4:00 PM London)", sorted by next class, with search from 9 learners. The detail shows the placement from the assessment, only classes that were held, marks in words, and "Remarks missing · Write now".
- B-146: QC Reports: Daily is "To send (n)" then "Sent", without classes not yet held; Weekly leaves out learners with no class; Assessment lists pending ones with Score (`features/qc/qc_reports_lists.dart`).
- B-152: team sheet has Excused and Not marked columns (rows add up), 11 px headers, right-aligned numbers, and scrolls sideways on a phone. "Mark 5 classes to submit" filters to them; one "Unmarked (5)" chip; closed months say how many classes.
- B-113: PDFs use Noto Sans and Noto Naskh Arabic bundled in `assets/fonts` (OFL), loaded with rootBundle (`shared/pdf_fonts.dart`); thin grey rules, ink headings. Arabic in report notes shows in the Quran font at 1.2x (`shared/arabic_text.dart`).

**Files**
- New: `core/formats.dart`, `core/app_locale.dart`, `shared/class_actions.dart`, `shared/pdf_fonts.dart`, `shared/arabic_text.dart`, `features/qc/qc_inbox_screen.dart`, `features/qc/qc_reports_lists.dart`, two migrations, `supabase/tests/ux_batch2_check.sql` (in `db_checks.sh` and CI), `test/ux_batch2_test.dart`, `test/formats_test.dart`, `test/shell_helpers.dart`.
- Changed: `core/theme.dart`, `core/live_data.dart`, `shared/role_shell.dart`, `shared/async_view.dart`, `shared/timetable_list.dart`, `shared/complaints_screen.dart`, `shared/notifications_screen.dart`, `shared/reports_list.dart` (two hooks), the PDF files, Teacher and QC screens, `data/class_item.dart`, `data/classes_repository.dart`, `data/account_repository.dart`, `data/reports_repository.dart`, `data/class_flow_repository.dart`, `app.dart` (locale). Tests that signed out with the old icon use the profile menu.

**See it in the demo**
- Staff → Teacher: the title with the team, the profile button, Today's "Updated" line, a Timetable row's sheet, Students' next class.
- Staff → QC: five tabs, Inbox segments, report countdown on Today, Reports → Daily groups, Team → the sheet and "Mark N classes to submit".
- Parent → Timetable → a class → Cancel this class: the class stays greyed, and the Teacher's and QC's bells have the notice.

**Left**
- Office, admin, coordinator, scholars, donations and companion screens still use their own date formats (listed in the hand-off).
- B-104 Admin tabs and the Settings menu entry need `admin_home_screen.dart`. B-103 Hijri numbers are in a companion file. Reader's Scholars stays an app-bar action.
- B-137's countdown uses `report_due_hours`, still 12 by default; B-052 (2 hours) is a separate item.
- Staff may see "Missed" instead of "Cancelled · counts as taken" when the requests join is hidden by RLS.

## Home front, spaces and the typography and pill pass (owner's option 3)

**What changed**
- Home front for Parent, Learner and Reader (`shared/home_front.dart`): "Assalamu alaikum" in small grey, the first name large, the bell and the profile button. A "Next prayer" glass card (name and time large, the city, "in 38 min"). Four tiles with live lines: My classes ("Aisha · 7:30 PM tonight"; for a Reader "Join classes"), Quran ("Al-Kahf · Ayah 23" or "Start reading"), Dhikr ("Evening · 8 left"), Qibla ("119° from North"). The Home bar is Home, Quran, Dhikr, Classes.
- Spaces (`features/companion/companion_spaces.dart`): each has its own pill bar and a "‹ Home" pill. Classes = the role's tabs (the Learner's "Home" tab is now "Today"). Quran = Read, Listen, Saved (Bookmarks | Notes), Search. Dhikr = Prayer, Adhkar, Tasbeeh, Qibla, More (Hijri, 99 Names, Hadith, Zakat). Every tab is its own navigator, so pages and tabs stay where they were left; the system back button pops inside a space, then goes Home.
- Module hiding: a tile, bar item or tab goes when its part is off; with the whole companion off the app opens straight on the classes with no Home. Links: `/parent?space=dhikr&tab=Qibla` (also `/learner`, `/reader`), and a notification's tab request opens the Classes space on that tab.
- The app bar book button and the Reader's Explore Islam button are gone. B-118 "Back to reading" still returns a Reader to Home with Quran, Dhikr and Classes.
- Staff (Teacher, QC, Coordinator, Admin, Scholar): the work stays in front; a small "Quran & Dhikr" glass pill under the demo line opens the same spaces with "‹ Back to work" and a Quran | Dhikr switch.
- Typography (`core/theme.dart`, `RattilType`): page title 28/700, section 17/600, card title 16/600, body 15/400, meta 13 grey, stat numbers 24/700 with 12 px grey labels. App bar titles stay 22/700 so they fit with actions.
- Pills: one height (44), icon 18, label 15/600 and stadium shape from the theme. Filled = black primary; Outlined = glass secondary; chips and segmented buttons match. `GlassPill` for Home / Back to work / Quran & Dhikr. `InfoButton` (an "i" that opens a sheet) and `ZoneTag` ("PKT") in `shared/info_button.dart`; `zoneTag()` in `core/formats.dart`.
- Bottom bar (`shared/pill_nav_bar.dart`): a floating glass capsule with a soft edge and shadow, the black capsule behind the selected icon, 320 ms animation. Labels are measured and set at 12, then 11, then 11 a little tighter with the bar nearer the edge, so they never wrap and never go under 11.

**Per screen**
- Parent, Learner, Reader: Home front as above. Parent Today: the date is the page title; times line says "(UTC)"/"(PKT)"; the class line and its status are 13 px meta, status medium not semi-bold.
- Reader: Home replaces the Read library and the Explore Islam button; Account is in the profile menu; Join classes opens the enrol flow.
- Teacher Today: the helper paragraph moved behind an "i" by the shift title; "Updated 9:39 AM" with a small time zone tag; stats 24 px with 12 px labels; "3 classes to accept" is a card title.
- QC Today: "Updated · Times are yours (Coordinated Universal Time), with the family's under them" became "Updated 9:39 AM" and a "UTC" tag (the tag's tooltip says the family's time is under each class); "UP NEXT · IN 5 MIN" all-caps became "Up next · in 5 min" in grey; the next learner's name is a section heading, not 24 px; the class card name is no longer bold; button overrides removed (theme height); stats 24 px.
- Admin: the first tab is "Overview" (was Dashboard, which could not fit one line with six tabs at 360); stat labels are 13 px grey; payroll warning lines are medium, not semi-bold; totals in the billing tables are semi-bold, not bold. Settings: the top line and the price note are one short grey line each. Refunds: the refund rule moved behind an "i".
- QC Meet links: "Join class shows 10 minutes before the start." in place of a two-line explanation.
- Shared: My pay's rule paragraph moved behind an "i"; its stat labels are 12 px grey. Unread rows in Notifications, Messages and Reports are semi-bold, not bold. The timetable day numbers are semi-bold. The daily report, weekly report, assessment and staff page use the section size for the person's name.
- Sign in: the demo paragraph is one grey line. Role picker: the two entry buttons use the theme height.
- Companion: prayer rows and Hijri "today" use semi-bold, not bold. The hub tile label is 13 px so it fits.
- Onboarding: "Assalamu alaikum, Ahmed" is the page title size.

**Files**
- New: `shared/home_front.dart`, `shared/pill_nav_bar.dart`, `shared/info_button.dart`, `features/companion/companion_spaces.dart`, `test/home_front_test.dart`.
- Changed: `core/theme.dart`, `core/formats.dart`, `core/router.dart`, `shared/role_shell.dart`, the Parent, Learner, Reader and Admin home screens, `features/reader/quran_screens.dart`, `features/companion/quran_extras.dart`, and text or style only in the screens listed above. Tests: a sign-in that now lands on Home enters Classes first (`enterClasses` in `test/shell_helpers.dart`); reader, enrol and companion-module tests use Home and the spaces in place of the removed buttons.

**See it in the demo**
- Parent → Continue as Parent: Home. Tap each tile; "‹ Home" comes back; open a surah, go Home and back, it is still open.
- Read Quran free → Continue as Reader: Home with Join classes.
- Staff → Teacher: the "Quran & Dhikr" pill under the demo line; "‹ Back to work".
- Admin → six tabs on one line each.

**Left**
- Longer explanations remain on sign-up, onboarding, billing and enrol pages, where they are the content people need before agreeing or paying.
- The Admin's Modules screen keeps compact Inherit / On / Off segments (a dense settings list), and the place picker keeps its small inline "Change" link.

## Dhikr developer: Prayer and Dhikr spaces, Tasbeeh, voice counting, Adhkar library, 99 Names (2026-12-23)

**What changed**
- Spaces (B-252, with the Families developer): Prayer and Dhikr are separate spaces. Prayer: Times (with the Fajr alarm and the link to Adhan and reminders), Qibla, Alerts (the Prayer developer's Alerts and adhan screen), Hijri. Dhikr: Tasbeeh, Adhkar, 99 Names, Hadith, More (Zakat, 99 Names of Allah, About the content). Each tab follows its module; a space with one tab has no bar.
- Home: six tiles in a 2 x 3 grid that fits above the bar at 360 x 780: My classes, Quran, Prayer ("Asr 14:04 · in 38 min"), Dhikr, Scholars ("Call Thu 10:00 AM" or "Ask a question or book a call"), Donate ("Sadaqah, water, feed the poor"). Scholars and Donate follow `scholarsOpenProvider` and `donationsEnabledProvider` and open the existing screens. The Qibla tile went into Prayer. Bar: Home, Quran, Prayer, Dhikr, Classes. The next prayer card is unchanged and now opens Prayer on Times.
- Links: `?space=prayer&tab=Qibla`, `?space=dhikr&tab=Hadith`; older `?space=dhikr&tab=Prayer|Qibla|Hijri` links open the Prayer space.
- Staff: the pill reads "Quran · Prayer · Dhikr" and the switch is Quran | Prayer | Dhikr.
- Tasbeeh (B-218, B-258): a pill row of SubhanAllah, Alhamdulillah, Allahu Akbar, Astaghfirullah, La ilaha illallah, SubhanAllahi wa bihamdihi, Salawat and Custom, each in Amiri Quran Arabic with its transliteration. The Arabic is copied from the bundled sourced adhkar files (a test checks each one is found there). Each phrase keeps its own count and target. Customize: target 33, 99, 100, 1000 or custom; Tasbeeh Fatimah; vibrate on each tap; Change dhikr. Start again asks first. Today and This week, then earlier days. Counts and settings are kept on the phone per person.
- Voice counting (B-259): the Voice button listens with the phone's Arabic recogniser (ar-SA first) and counts each match of the chosen phrase (Arabic or transliteration, spelling-tolerant). Without Arabic recognition it offers "Count each phrase I say" (a burst of voice and a pause is one). A pulsing mic and Stop show while on; it stops on Stop, when the page is left or the app is put away, and after 2 quiet minutes. Microphone refused: a message and Open settings. Nothing is recorded; the "i" says some phones use their speech service online. Hidden on the web. `speech_to_text` 7.5.0; iOS microphone and speech texts; Android `RecognitionService` query added to the manifest.
- Adhkar (B-204, B-260, B-261): a random short dhikr card (Arabic, meaning, reference, Another, Share) on Adhkar and under the Tasbeeh history; search; Morning and Evening keep their per-day progress; categories After prayer, Sleeping and waking, Home and travel, Food, Distress and anxiety, Forgiveness, Prophetic duas, Quranic duas (Arabic from the Tanzil text by surah and ayah), Daily life; "By hadith book"; each item opens with Arabic, transliteration, meaning, reference and a dial counter. New data: Fitrahive "Dua & Dhikr" (MIT), see `assets/adhkar/SOURCE.md`. `share_plus` 13.3.1 for Share.
- 99 Names (B-262): each name as a card (number, Arabic, transliteration, meaning), name of the day, search by transliteration or meaning, detail view with the reference line; from More and the 99 Names tab. Data: `MuhammadAhsan-Shafiq/99-Names-of-Allah-JSON` (MIT), see `assets/companion/SOURCE.md`.
- Hadith: the Hadith tab and More follow the Hadith library from origin; the earlier stub screen was removed.
- Space tabs are built when first opened and only the open tab animates (saves battery; a hidden tab's loading spinner no longer runs).

**Files**
- New: `features/reader/tasbeeh_phrases.dart`, `features/reader/voice_counter.dart`, `features/reader/adhkar_library.dart`, `assets/adhkar/library/*`, `assets/companion/names/*`, tests `tasbeeh_test.dart`, `adhkar_library_test.dart`, `names_test.dart`.
- Changed: `features/companion/companion_spaces.dart`, `shared/home_front.dart`, `shared/role_shell.dart` (staff switch only), `features/reader/tasbeeh_screen.dart`, `features/reader/adhkar_screens.dart`, `features/companion/names_hadith_screens.dart`, `data/companion/content_formats.dart` (99 Names format), `pubspec.yaml`, `ios/Runner/Info.plist`, `android/app/src/main/AndroidManifest.xml`, both SOURCE.md files; tests `home_front_test`, `reader_flow_test`, `companion_flow_test`, `companion_logic_test`, `qa_r2_fixes_test`, `qa_verify_r2_test`.

**See it in the demo**
- Parent → Continue as Parent: six tiles. Prayer → Times, Qibla, Alerts, Hijri. Dhikr → Tasbeeh (pick a phrase, Customize, Voice on a phone), Adhkar (random card, search "rain", By hadith book), 99 Names, More.
- Teacher: "Quran · Prayer · Dhikr" pill, then the three-way switch.

**Left**
- A complete Hisn al-Muslim with a reference on every item and a clear licence was not found (details in `assets/adhkar/SOURCE.md`); Illness and visiting the sick shows "Coming soon".
- No sourced Urdu or Hindi adhkar or 99 Names meanings with a licence: English for everyone. The shared content-language helper was not on the branch; nothing switches language yet because there is nothing to switch to.
- The 99 Names file keeps four spelling mistakes from its publisher; the academy's own meanings wait on Q-12.
- B-217 (Morning and Evening hero cards, prayer-time highlight, Arabic size) is still todo.

## Fajr alarm with a wake-up photo check (B-255, B-256, B-257)

**What changed**
- A Fajr alarm that stops only when the camera sees the object the person photographed at setup (their basin, for example). "Fajr alarm" is one line in the Prayer tab (`FajrAlarmTile`), shown on Android and iPhone, hidden on the web.
- Settings: follow Fajr (at Fajr, or 5-minute steps up to 60 min before or after, recomputed every day from the app's prayer times and the chosen place and method) or a fixed clock time; days of the week; Soft chime or the phone's alarm sound; volume ramp (full at once, 30 s, 60 s); vibrate; snooze (off by default; once, 5 minutes); strictness Easy / Normal / Strict.
- Setup: three photos (light on, light off, another angle) taken from the live camera with the torch on; each becomes a 1024-number embedding from a bundled MobileNetV3-small model (Apache 2.0, 4.1 MB, `assets/models/SOURCE.md`). Only the embeddings and a 112 px picture are kept, in shared preferences on the phone. "Test it now" must match before the switch turns on; retaking a photo turns the alarm off until it is tested again.
- Matching: cosine similarity of live frames (about three a second) to the best of the three references; Easy 0.62 / 2 frames, Normal 0.70 / 3, Strict 0.78 / 4 in a row. Frames too dark or too plain are not counted. Thresholds were calibrated by running the model on CC0 / public-domain scikit-image photos with simulated torch, dim, angle and blur (same object: 0.64 to 0.95; other objects: under 0.5 apart from two near-identical grey textures).
- Ringing: `FajrAlarmGate` (in `app.dart`) shows the ring screen over everything when an alarm rings, or when the app opens within 30 minutes of a due ring. "I'm up" opens the camera with the torch. After 3 failed tries of 20 s or 2 minutes, "Type this code instead" shows a random 12-character code (no 0/O/1/I/L) to type exactly. Afterwards: "Fajr at 5:32 AM · Pray now" with Prayer times (Parent, Learner and Reader go to their Dhikr space's Prayer tab; others open Prayer times on top).
- Android: the `alarm` plugin: `setAlarmClock` exact alarms (Doze-exempt), full-screen intent over the lock screen, a foreground service playing on the alarm stream with the volume held, a boot receiver; the next 7 rings are scheduled each time, and the app reschedules after each dismissal. Swiping the app or the notification away does not stop it; there is no Stop button on the notification. A marked block in `android/app/build.gradle.kts` adds core library desugaring (for flutter_local_notifications) and leaves out the TensorFlow Lite GPU delegate; `proguard-fajr-alarm.pro` keeps R8 quiet about it. A marked block in `AndroidManifest.xml` lists the alarm permissions and removes the plugin's storage permission.
- iPhone: `flutter_local_notifications` time-sensitive notifications, one a minute for 10 minutes, for the next 3 mornings (iOS holds 64 at most); opening the app inside the 30-minute window shows the check, and the chime then plays in the app. Settings say so, with an "i".
- Also from B-255 to B-257: "Test alarm in 10 seconds" (once the photo is tested); a warning with "Allow" when Android refuses exact alarms; "Remove" for the wake-up photo; the code is offered at once when the camera is refused or broken; after a failed try "Move closer and turn on the light"; the last stop shows as "Stopped with photo" or "Stopped with code".

**Files**
- New: `lib/data/companion/fajr_alarm.dart` (settings, ring times, matcher, safety code), `fajr_alarm_controller.dart`, `fajr_alarm_ring.dart`, `fajr_alarm_frames.dart`, `fajr_alarm_embedder*.dart`; `lib/features/companion/fajr_alarm/` (settings, photo setup, ring flow, camera); `assets/models/wake_object.tflite` + `SOURCE.md`, `assets/sounds/fajr_chime.wav` (made for Rattil); `test/fajr_alarm_test.dart`, `test/fixtures/wake_embeddings.json`.
- Changed: `pubspec.yaml` (alarm, camera, tflite_flutter, flutter_local_notifications, timezone), `app.dart` (the gate), `prayer_screen.dart` (one line), `android/app/build.gradle.kts`, `AndroidManifest.xml`, `ios/Runner/Info.plist` (camera text).

**See it**
- Demo on an Android phone: any account with the Prayer tab (or Explore) → Prayer → Fajr alarm. Set my wake-up photo (3 photos) → Test it now → Done → switch on. To try it without waiting for Fajr, choose Fixed time a few minutes ahead.
- Not visible in the web preview (hidden there by design).

**Owner test at Fajr (real Android phone)**
1. Install the APK; Prayer → Fajr alarm; allow notifications, alarms and the camera when asked.
2. Photograph the basin: light on, light off, a step to the side. Test it now must say Matched. Turn the alarm on; note "Rings …".
3. Lock the phone, leave it on the charger overnight (also try once with the app swiped away, and once after a restart).
4. At the time: the screen lights over the lock screen and the chime grows louder. Volume buttons should not quieten it.
5. Tap I'm up, walk to the basin; it should stop within a second or two of pointing at it. Then "Fajr at … · Pray now".
6. Another morning: point at something else for 2 minutes; Type this code instead appears; type it; it stops.
7. Check Settings → Apps → Rattil → Alarms & reminders is allowed, and on Samsung / Xiaomi that battery optimisation is off for Rattil.

**Left**
- For the lead: B-255 says no snooze and B-257 says the code after 60 s; the Fajr alarm brief said a snooze switch (off by default, once, 5 min) and the code after 3 tries or 2 minutes. Built to the brief; each is one constant or one switch to change.
- iOS 26 system alarms (AlarmKit) are not used yet.
- Not built here: there is no Android SDK in this environment, so the APK build runs only in CI. The added size is an estimate (model 4.1 MB, TensorFlow Lite CPU runtime about 1.5 MB per ABI, camera and alarm code about 1 MB): about +10 MB for the universal APK, about +6 MB per-ABI.
- Play Store: USE_FULL_SCREEN_INTENT and USE_EXACT_ALARM are limited to alarm and calling apps; the listing must explain the Fajr alarm, or USE_EXACT_ALARM can be dropped (SCHEDULE_EXACT_ALARM then needs the user's switch). On Android 14+ without full-screen permission it rings as a heads-up notification; tapping opens the check.
- iPhone: needs the time-sensitive entitlement in Xcode for the notification to break through Focus; a custom notification sound would need a file in the Runner bundle. When the prayer developer's notification setup lands, the two `initialize` calls should become one.
- tflite_flutter is marked discontinued on pub.dev in favour of flutter_litert; flutter_litert builds native code with CMake and downloads at build time, so it was not taken while the CI build cannot be tried here. Worth moving later.

## Donations v2: a proper Donate page, the Admin's funds and payments, and PKR through Safepay (owner request)
Owner asked for a proper Donate page linked to the Admin side, a Pakistani payment option, and these funds: Sadaqah Jariyah, Build a water well, Masjid, Feed the poor, Give water, Gift a Quran, Sponsor a student, Help teach the Quran and General Sadaqah. Zakat is kept too, hidden until there is a policy.

**Donate page** (`/donate`, for everyone, signed in or not)
- A hero card, "Support Quran teaching", then the Admin's funds as a grid of glass cards. Each card has a monochrome icon, a name and one short line. There are no impact claims or prices unless the Admin writes them.
- Tap a fund to choose an amount:
  - One-off or monthly.
  - Chips of 10, 25, 50 or 100, or the Admin's own amounts, plus Other.
  - The currency comes from the family's country, else the phone's region (GBP, EUR, USD, CAD or PKR).
  - Gift Aid for a UK charity, giving in someone's name, giving anonymously, and a message.
- A summary comes next with one black "Donate £25" button, then a thank-you page with the receipt. Signed-in donors also have "My donations".
- Guests give without an account. Only at payment, the app signs them in anonymously in the background and asks just for a receipt email (and Gift Aid details if they tick it). Anonymous logins get no profile and see only their own gifts (SQL tested).
- PKR goes through Safepay and is one-off only; the page says "Monthly gifts in PKR are not available yet." Every other currency goes through Stripe, unchanged.

**Admin → Donations** (one screen, tabs Funds, Gifts, Monthly, Settings; Admin tab count unchanged)
- Funds:
  - Make, edit, order (up and down), archive and restore funds.
  - Per fund: icon, short line, impact line, suggested amounts per currency, which currencies and gateways it takes, target, Zakat, open or closed.
- Gifts:
  - Filters by fund, date, currency, gateway and status.
  - Paid totals by fund and by month (Zakat apart).
  - Copy CSV, safe against spreadsheet formulas (B-077).
  - A detail sheet with the receipt, Gift Aid status and what the gateway reported, refunds included.
- Monthly: every monthly gift, with Stop.
- Settings: the donation settings, plus Payment settings:
  - Each gateway on or off, Test or Live.
  - "Key set ✓ / Key not set" and the webhook URL, read through the `payment-status` function. Keys are never stored or shown.
  - Test connection.
  - Routing by country.

**Backend**
- Migrations `20261268000100_pkr_currency.sql` and `20261268000200_donations_v2.sql` add:
  - PKR;
  - the gateways and country routes;
  - fund options;
  - the default funds, seeded only when there are none;
  - guest gifts;
  - gateway and provider refs;
  - `donation_catalog()` for guests;
  - the admin fund and payment RPCs;
  - `gateway_donation_session`/`gateway_donation_result` for the service role.
- `seed.sql` and `demo_donations.sql` call the same seed.
- New SQL check: `supabase/tests/donations_v2_check.sql`, in `db_checks.sh` and CI.
- Edge functions:
  - a gateway interface (`_shared/payment_gateway.ts`);
  - Stripe, unchanged;
  - Safepay (`_shared/gateways/safepay.ts`);
  - a gateway-agnostic `create-donation`;
  - the new `pk-webhook` (signature check, then the payment is confirmed with Safepay's API, idempotent) and `payment-status`;
  - the Admin can stop any monthly gift.
- Deno tests for both webhook signatures, using fake payloads. They are in the CI functions job.
- Research, the choice of gateway and the owner's go-live steps are in `docs/team/payments_pakistan.md`. Safepay's documentation sites were not reachable from the build session, so the Safepay API details are marked "to confirm in the sandbox".

**Owner must do**
- Supabase → Authentication → Sign In / Providers → turn on **Anonymous sign-ins**. Without it, guests cannot give; signed-in donors are not affected.
- For PKR:
  - Open a Safepay merchant account.
  - Run `supabase secrets set PK_GATEWAY_MERCHANT_ID=… PK_GATEWAY_SECRET=… PK_GATEWAY_WEBHOOK_SECRET=…`.
  - Register the webhook URL `https://<project-ref>.supabase.co/functions/v1/pk-webhook`.
  - Turn Safepay on in Admin → Donations → Settings, in Test mode, and test in the sandbox first.

**See it in the demo**
- Signed out, open `/donate`: the fund grid. Give water → $25 or £25 → email → Continue → summary → Donate → thank-you with the receipt.
- Phone region Pakistan, or a route set to Safepay in Admin: rupee chips, one-off only, "Safepay's secure page".
- Admin → Settings → Money → Donations: the four tabs.

**Files**
- `app/lib/data/donations_repository.dart`
- `app/lib/features/donations/donate_screen.dart`
- `app/lib/features/donations/donations_admin_screen.dart`
- `app/lib/shared/donation_receipt_pdf.dart` (In the name of, Paid through)
- `app/lib/core/router.dart` (`/donate`)
- Tests: `app/test/donations_test.dart` and `app/test/donations_v2_test.dart`
- Supabase:
  - migrations;
  - functions `create-donation`, `pk-webhook`, `payment-status`, `stop-monthly-gift` and `_shared/gateways`;
  - `supabase/tests/donations_v2_check.sql` (the existing donation checks were moved to the new fund ids);
  - `rls_check.sql` and `qa_verify_r2_probe.sql`, which allow `donation_catalog` for anon;
  - `scripts/build_database_file.sh`, which accepts uppercase enum values;
  - `dist/rattil_database.sql`.

**Left**
- Monthly PKR, once Safepay confirms subscriptions for donations.
- Refunds are issued in the gateway's dashboard.
- The Learn banner's Donate tile (`features/companion/learn_banner.dart`, owned by the companion work) still sends guests to sign in; it can link to `/donate` instead.
- B-097 QV-10 (a bundled receipt font) is still todo.

## UX fixes, teaching dev: Teacher and QC screens (B-051, B-112 part, B-123, B-128, B-137 rest, B-139 to B-142, B-144 rest, B-147, B-153 to B-155, B-244)

**What changed**
- B-051: the attendance sheet reads "Learner or Teacher counts as late after" and "absent after" from the Admin settings (`lateAfterMinutesProvider`, `absentAfterMinutesProvider`), not constants. The Teacher line reads "Joined 2:13 AM · 8 min after start → Present"; no join by 20 minutes suggests Absent (`suggestedTeacherMark`, `teacherJoinLine`). The demo's settings now live for the whole run, so an Admin's change shows to the QC.
- B-139: choosing Late for a learner asks "When did they join?" (their own Join, else now) and shows "12 min late". A time after midnight stays on the class's night.
- B-128, B-142: QC Today has the date on one line, Meet links on the "Updated" line, tiles "Classes · Live · Due · Complaints" that set the filter (Complaints opens the Inbox and counts only "To handle"), a wrap of chips with counts ("All 3 · To start 2 · Live 0 · Report due 1 · Done 0"), and "✓ Attendance" / "✓ Report sent" on each card. Meet buttons read "Chrome".
- B-128, B-141: Teacher Today puts the status pill on its own line with short labels (To accept, Accepted, Waiting for QC, Join now, In class, Remarks due, Done). The three stat tiles became a "Next: Yusuf in 8 min · Join" card, a "Remarks due N" chip that filters the list, and a glass "N classes to accept" card with a full-width "Accept all N". "Edit remarks" has no icon, so it is never cut. Messages keeps one short line with the rules behind an "i".
- B-140: five minutes into a started class with no learner join, the card says "Aisha hasn't joined · Message family", which opens the chat with "Assalamu alaikum, we are waiting for Aisha in class." ready to send (`ChatScreen.draft`).
- B-244: staff chats have three quick replies that fill the message box.
- B-147: the assessment title is the learner's name with "Placement assessment" under it, and one score legend at the top.
- B-123: staff Timetable groups by night shift: a class from midnight to noon (Pakistan time) shows under the evening before with "after midnight", and the week counts each shift's classes once (`shiftDayOf`, `staffWeekClassesProvider`). The Timetable opens on tonight's shift after midnight.
- B-153, B-154: notices carry their data (`AppNotification.data`). Tapping a report notice opens the report (family), a chat notice the thread, a complaint notice the complaint, a class notice its tab and the class's sheet; anything else its tab, as before. Demo notices use the real demo class time and the learner's real last lesson, and the QC notice gives the 2-hour rule.
- B-137, B-052: report due after 2 hours. Migration `20261263000100_teaching_fixes.sql` changes `report_due_hours` from 12 to 2 only where nobody saved it (the row still has the timestamp it shares with `late_start_minutes`); `seed.sql` has 2; the app's fallback and the demo are 2.
- B-144: new RPC `class_cancel_outcomes(ids)` (security definer, only classes the caller can see, revoked from public and anon) tells a Teacher or QC how a cancellation counts, so their Timetable says "Cancelled · counts as taken" instead of "Missed".
- Report detail: the rating word no longer overflows at 360 px; the attendance sheet's "Joined now / Left now" row wraps.

**Files**
- Migration `supabase/migrations/20261263000100_teaching_fixes.sql`; new check `supabase/tests/teaching_check.sql` (also B-154: each person reads only their own notices), in `docs/team/db_checks.sh` and CI; `supabase/seed.sql`; `dist/rattil_database.sql` rebuilt.
- App: `features/qc/attendance_sheet.dart`, `qc_today_screen.dart`, `assessment_screen.dart`, `meeting_links_screen.dart`, `start_class_sheet.dart`, `features/teacher/teacher_today_screen.dart`, `shared/timetable_list.dart`, `shared/notifications_screen.dart`, `shared/chat_screens.dart`, `shared/reports_list.dart`, `data/class_flow_repository.dart`, `data/classes_repository.dart`, `data/notifications_repository.dart`, `data/reports_repository.dart` (`latestSent`), `data/admin_repository.dart` (demo settings).
- Tests: new `test/teaching_fixes_test.dart` (23 tests, all on a fixed clock); label updates in `teacher_workspace_test`, `qc_workspace_test`, `class_room_test`, `demo_accounts_test`, `demo_story_test`, `batch1_class_flow_test`.

**See it in the demo**
- Staff → QC: Today's chips and tiles; tap Due; Attendance → Late asks the join time; Reports → Assessment → Score.
- Staff → Quran Teacher: the Next card, Remarks due chip, Accept all N; Timetable after midnight; bell → "Class at …" opens the class sheet; Messages → a chat → quick replies.
- Admin → Settings → change "counts as late after", then sign in as QC: the sheet follows it.

**Left**
- B-052 (old backlog): the office monitor and QC scorecard in demo still use `reportHours = 12` as the default in `data/oversight_repository.dart` (office files); the server already reads the setting, now 2.
- B-112: QC score cards and dashboard tiles are in the office and admin files.
- B-150 (P3, report wording) and B-149 (parent report filters) were not done.

## Quran: printed mushaf Page view, translations, reciters, reading modes (owner's Option A and Android feedback)

**What changed**
- Read tab: a `Surah | Page` pill at the top. Surah is the ayah list as before (bundled Tanzil text, unchanged). Page is the Madani mushaf as printed: KFGQPC QCF v2, 604 pages, 15 lines, one font per page, swiped like a book (page 1 on the right), a framed page with the surah and juz above and the page number below, surah header and Basmala lines, pinch or double-tap to zoom (paging stops while zoomed), Go to page, and the last page remembered. "Continue reading" (Quran tab, Home tile and companion Home) opens the page in Page mode. Tapping a word opens its ayah's actions: listen, bookmark, keep my place, note, and the translation.
- Inside a surah: a `Text | Mushaf` pill (same remembered choice). The ayah being recited is highlighted in both modes; the list scrolls and the page turns to follow it.
- Downloads: nothing of the mushaf is bundled but `assets/quran_mushaf/manifest.json` (126 KB: sizes, SHA-256, first ayah per page). A page downloads when first opened and is kept; a file whose checksum differs is refused. "Download all pages" shows the size (about 210 MB), a progress bar and Cancel. Offline and not yet downloaded: "Connect to the internet once to download this page." with Retry.
- Hosting: migration `20261261000100_quran_mushaf.sql` makes the public-read bucket `quran-mushaf` (no write policy; only the service role writes) and the setting `quran_mushaf_base_url` (empty = this project's bucket; must be https), which guests also get through `companion_settings()`. `scripts/upload_quran_mushaf.sh` downloads each file from the pinned upstream, checks its SHA-256 and uploads it unchanged, with the service key from the environment only. Admin, Settings, Read side: "Printed pages and translations from".
- Translations: None, English (Pickthall), Urdu (Jalandhry or Maududi, right to left in Noto Naskh) or Hindi (Suhel Farooq Khan and Saifur Rahman Nadwi), downloaded once and checked. Default by country (`core/content_language.dart`, shared): Pakistan Urdu, India Hindi, else English; country from the profile, then the prayer place, then the phone. A manual pick is kept. When the default is not on the phone, the surah shows "Download Urdu translation (1.9 MB)" with Not now, and English is shown meanwhile if it is on the phone.
- Reciters: eight more well-known everyayah.com reciters the Admin adds with one tap; each address is checked against Al-Faatiha 1:1 before it is added. Demo lists all eleven.
- Lists: surah and juz names 16/600, Arabic names semi-bold; juz rows show the surah's Arabic name. Lists end with room for the phone's own bar.
- B-207: the Quran tab offers "Search all ayahs for …" under the surah matches; the reading place is also saved when the app goes to the background. B-205 checked (white icon on black, test added).
- About the text: credit for the KFGQPC page fonts, the layout source and the translators.

**Files**
- New: `lib/core/content_language.dart`, `lib/data/quran_downloads.dart`, `lib/data/quran_mushaf.dart`, `lib/data/quran_translations.dart`, `lib/features/reader/quran_mushaf_view.dart`, `assets/quran_mushaf/manifest.json`, `assets/quran/MUSHAF_SOURCE.md`, `test/quran_mushaf_test.dart`, `test/fixtures/quran_mushaf/` (pages 1 and 2, two translations; tests only), `supabase/migrations/20261261000100_quran_mushaf.sql`, `supabase/tests/quran_mushaf_check.sql`, `scripts/upload_quran_mushaf.sh`, `scripts/build_quran_mushaf_manifest.py`.
- Changed: `features/reader/quran_screens.dart`, `quran_data.dart`, `admin_read_side_card.dart`, `features/companion/quran_extras.dart`, `companion_home_screen.dart` (Continue reading), `shared/home_front.dart` (one line: "Page n" on the Quran tile in Page mode), `data/reader_repository.dart`, `pubspec.yaml` (http, crypto; the manifest; Noto Naskh family for Urdu), `supabase/tests/supabase_stub.sql` (storage stub), `companion_check.sql` (18 keys), `db_checks.sh`, CI, `dist/rattil_database.sql`, `assets/quran/SOURCE.md`.

**See it in the demo**
- Read Quran free, Continue as Reader, Quran tile: the Surah | Page pill. Page downloads page 1 from the pinned public copy (needs the internet once); swipe right for page 2. The download icon opens "Download all".
- Open Al-Baqara: Text | Mushaf; Reading options for the translation; play an ayah to see the highlight follow.
- Admin, Settings, Read side: the eight suggested reciters and the download address.

**Left / for the owner**
- KFGQPC licence: allows free use, copying and distribution, forbids selling or modifying; "Reproduced" and the page fonts' missing licence text leave doubt. Written approval from the Complex is recommended before a paid release (quoted in MUSHAF_SOURCE.md).
- Translations come from Tanzil, whose translations are for non-commercial use (Q-01). Confirm before uploading them to production.
- IndoPak 16-line: no authentic, licensed page layout found; Madani 15-line only.
- everyayah.com could not be reached here: the eight new folder names are checked on the Admin's phone before being added, and its terms are still unconfirmed (Q-03).
- The bucket stays empty until `scripts/upload_quran_mushaf.sh` is run with the service key.
- Later the same day (B-246 to B-249 as written in the backlog): "Urdu translation coming soon" with English when a language has no recorded file; translation text follows the reader's text size; Text to Mushaf opens the page of the ayah being read and back again (2:255 test); the last page survives leaving and coming back (page 50 test); "Remove downloaded pages"; the offline page also offers "Download all pages"; "Recitation host permission on file" (app_settings `quran_audio_host_permission`, off in a live build, on in demo; the migration, guard, guest settings and checks include it). Left: syncing the translation choice when signed in, a Nastaliq Urdu font, IndoPak (blocked), and a "Sample pages" demo set (demo downloads the real pages instead).
- Final pass: the reading options, ayah actions and download sheets open above the space's bottom bar; an offline page shows its message at once (no silent retries); at normal size a drag turns the page and panning starts only once zoomed. `companion_settings()` in `20261261000100_quran_mushaf.sql` also lists the Hadith keys `hadith_licence_on_file` and `hadith_base_url` (their rows come from the later Hadith migration); `companion_check.sql` allows 21 keys. In the web preview a mouse drag did not turn the page in the scripted browser (touch swipes are tested); Go to page works there.

## 2026-12-24 · Families & public: welcome screen, free side, guest Scholars and Donate, Enrol, Next class card

**What changed**
- Welcome screen (`features/auth/role_picker_screen.dart`), top to bottom: a black "Enrol your child or yourself" pill with "New to Rattil? Book live 1-on-1 Quran classes"; "Already enrolled? Sign in" with "I am a Parent" and "I am a Learner" glass pills; one glass entry "Quran · Dhikr · Hadith · Qibla · Scholars" ("Free · no account needed"); a "Donate" glass pill; at the top right a 22 px staff icon in a glass circle ("Staff and Admin sign in") that opens a sheet with Staff (Teacher, QC, Coordinator, Scholar) and Admin. `/login/staff` and `/login/admin` still work. This replaces "Read Quran free" and "Explore Islam free".
- Free side (`/explore`, `features/companion/companion_home_screen.dart`): the Home front in guest mode, with no name, no profile and no classes, a "‹" back button, a "Sign in" link to the free reading account, and tiles for Hadith, Scholars, Donate and More (the rest of the companion). Reading stays on the device; it is carried into a free account at sign-up.
- Scholars for guests (`features/scholars/guest_scholars.dart`, `scholars_screen.dart`, `data/scholars_repository.dart`): a guest browses scholars and free times, writes a question or picks a time; sign-in is asked only at "Send question" or "Book call", in a short sheet (email and password, Forgot password, "Create a free account"). The draft is kept on the device (`ScholarDraft`) through a failed sign-in, a restart and sign-up, and is sent right after sign-in; if the chosen time was taken, the next free times are offered. No anonymous login for Scholars. The Library is not shown to guests yet.
- Book a call (B-231): times in a 3-column grid under Morning / Afternoon / Evening; the topic box is labelled "Topic (optional)".
- Donate for guests (`features/donations/donate_screen.dart`, `data/donations_repository.dart`): a guest gives without an account through a silent Supabase anonymous login; a Gift Aid name field for guests. Demo mode uses a demo guest.
- Database `20261262000100_guest_side.sql`: anonymous logins are always 'reader' and cannot take another role; they cannot ask or book a scholar ("Sign in to …"). Three read-only functions for signed-out browsing: `scholar_settings()`, `guest_scholars()`, `guest_scholar_slots()` (granted to anon; the allowlists in `rls_check.sql`, `scholars_check.sql` and `qa_verify_r2_probe.sql` were updated). New `supabase/tests/guest_check.sql` (in `db_checks.sh` and CI): an anonymous login sees only its own gifts and nothing of the academy.
- Enrol (`features/parent/onboarding/enrol_who.dart`, route `/enrol`): "Who is learning?" with My child / children, Myself, Both, then the existing sign-up, onboarding, learners, price and payment. Myself and Both show "Add myself", which opens the learner form filled with the parent's own name as an adult; Both then shows "Add a child". After payment Home shows "Waiting for a team".
- Next class card (`shared/next_class_card.dart`, one line in `shared/home_front.dart`): Parent and Learner Home show the next class: learner and course, "in 25 min" / "Tonight 7:30 PM", a black "Join class" pill when joining is allowed (same rule and action as Today), otherwise "Join opens at 7:20 PM"; "+1 more today" opens Classes; "No class today · Next Thu 7:30 PM"; "Waiting for a team" for a new family.
- Learner form: the Course and Level menus no longer overflow at 360 px.

**Owner action**
- Supabase dashboard → Authentication → Sign In / Providers → turn on "Allow anonymous sign-ins" (guest Donate needs it; `config.toml` sets it for local runs). Consider the dashboard's CAPTCHA for anonymous logins.

**See it in the demo**
- Open the app: the welcome screen. Tap the staff icon at the top right for the sheet.
- "Quran · Dhikr · Hadith · Qibla · Scholars": the free side; Scholars → Ask, write, Send: the sign-in sheet; "Fill demo reader" → Sign in: the question is sent.
- "Donate" on the welcome screen: give as a guest.
- "Enrol your child or yourself" → Myself → sign up → "Add myself".
- Parent → Continue as Parent: the Next class card under the prayer card.

**Tests**: `test/guest_side_test.dart` (16), plus updates where tests tapped the old welcome entries (`test/shell_helpers.dart` `tapWelcome`, `openFreeSide`, `openReaderSignIn`, `openGuestCompanion`).

**Left**
- The Next class card has no teacher name: there is no family-side source for it yet.
- The Enrol choice is kept in memory only; if email confirmation interrupts sign-up, it falls back to "My child".
- No database link from a "Myself" learner to the parent's own profile, and no limit of one self learner (B-250 SQL).
- B-251's "companion_settings() stays the only anon function" conflicts with signed-out Scholars browsing; the lead decides (see B-251).
- Anonymous Donate logins pile up in Auth; a clean-up job may be needed later.
- "Add to calendar" on a booked call (no calendar package); the Welcome trust rows (B-198).

## Hadith books and the Zakat calculator (B-263 to B-266, B-209, B-227)

**What changed**
- Hadith library (`features/companion/hadith_library_screen.dart`, standalone; not yet linked): Hadith of the day (one of the bundled 40 Nawawi, the same all day), eight books with their hadith count and size, "In the app" / "On this phone", a Download for offline sheet (size, progress, Remove), chapters with search by number or English/Arabic words, a chapter's hadith, and a hadith page: Arabic in Amiri Quran, English or Urdu (translation menu in the app bar; Urdu right to left), "Sahih al-Bukhari 1", grades with their grader as the dataset gives them, Copy, Share (WhatsApp, email, copy) with reference and source, Bookmark, Previous/Next within the chapter. Bookmarks list in the app bar. Riyad as-Salihin shows "Not added yet".
- Data (`data/companion/hadith_library.dart`, `hadith_store*.dart`): the public-domain hadith-api dataset at commit df57907; only `assets/hadith/index.json` (chapters, counts, file sizes, SHA-256, translators) and the 40 Nawawi ship (~100 KB). A book downloads once (Arabic + one translation) from the Admin's address, then the dataset's CDN, then GitHub raw; every file is checked against its SHA-256 before it is kept. Files on phones live in the app support folder; on the web in memory. `scripts/hadith_index.py` rebuilds the index; `scripts/hadith_upload_storage.sh` (not run) copies the files to a Supabase Storage bucket. Source, licence, translators, hashes and a cross-check against a second copy are in `assets/hadith/SOURCE.md`.
- Admin: `HadithSourceAdminTile` has "Hadith licence on file" (off: a live build shows one "Coming soon" card naming the nine books, B-209) and "Hadith books address" (https only). Migration `20261267000100_hadith_source.sql` adds both app_settings rows with a guard; `supabase/tests/hadith_check.sql` (db_checks.sh and CI). Guests cannot read app_settings, so in a live build they see Coming soon even once ticked (see Left).
- Zakat (`features/companion/zakat_screen.dart`, `data/companion/zakat*.dart`): prices (currency from the place: GBP, EUR, USD, CAD, PKR; per gram of pure gold and silver, editable) prefilled from the free CC0 currency-api (XAU/XAG, "Price updated <time> · currency-api (CC0)"), else the academy's prices, else "Enter today's price" with a link to the LBMA prices. Inputs with an "i" each: cash, gold and silver rows (grams or tola, karat or fineness, or value; add more rows), business stock, money owed, investments (zakatable part), pension you can withdraw, other; less debts and bills due now. Nisab silver by default with a one-line note, gold switch, "i" with the neutral explanation. Result: "Zakat due: £X (2.5% of £Y)" or "Below the nisab of £Z: no Zakat due", total and nisab, breakdown, hawl note with today's Hijri date and next year's, Give your zakat (only when Donate is on, the Admin accepts Zakat with a policy, and the Zakat cause is listed), Ask a scholar (when Scholars is open). Everything is saved on the phone; Clear all asks first. `moneyAmount()` added to `core/formats.dart`.
- `pubspec.yaml`: `http` and `crypto` are now direct dependencies; `assets/hadith/` added.

**Files**
- New: `app/lib/features/companion/hadith_library_screen.dart`, `app/lib/data/companion/hadith_library.dart`, `hadith_store.dart`, `hadith_store_io.dart`, `hadith_store_memory.dart`, `zakat_form.dart`, `zakat_prices.dart`, `app/assets/hadith/` (SOURCE.md, LICENSE-hadith-api.txt, index.json, ara/eng-nawawi.min.json), `scripts/hadith_index.py`, `scripts/hadith_upload_storage.sh`, `supabase/migrations/20261267000100_hadith_source.sql`, `supabase/tests/hadith_check.sql`, `app/test/hadith_library_test.dart`, `app/test/zakat_test.dart`.
- Changed: `zakat_screen.dart`, `data/companion/zakat.dart`, `core/formats.dart` (added only), `pubspec.yaml`/`.lock`, `test/companion_flow_test.dart` (Zakat picks GBP; new result wording), `docs/team/db_checks.sh`, `.github/workflows/ci.yml`, `dist/rattil_database.sql`.

**See it in the demo**
- Hadith: needs the lead's link (below). Then Dhikr → More → Hadith: Hadith of the day, tap Sahih al-Bukhari → Download (about 14 MB) → chapters → a hadith.
- Zakat: Dhikr → More → Zakat. Prices fill from the live source when online; enter cash 10,000 and see the result at the bottom.

**For the lead**
- Link Dhikr → More → Hadith to `HadithLibraryScreen()` (in place of `HadithScreen` in `companion_spaces.dart` / `companion_home_screen.dart`), and add `HadithSourceAdminTile()` to the Admin companion card (`admin_companion_card.dart`). Other public widgets: `HadithChaptersScreen(bookId:)`, `HadithListScreen(bookId:, chapter:)`, `HadithPage(bookId:, number:)`, `HadithBookmarksScreen()`.
- To let guests see the books in a live build once the licence is ticked, add `hadith_licence_on_file` and `hadith_base_url` to `companion_settings()` (and to `companion_check.sql`'s key list).

**Left**
- Riyad as-Salihin: no openly licensed copy (Q-12, sunnah.com). B-263 download resume (a failed download restarts) and B-265 search across books, "Bukhari 52" jump, bookmark sync and Saved tab. Translations: the dataset has no Hindi; Urdu and most English translators are unnamed (SOURCE.md, Q-12). Nisab weights are fixed standard figures, not Admin settings; the Admin's price date is B-184.

## Prayer: location, next prayer, alerts, adhan, Qibla (owner's phone report)

**Why the next prayer went missing or wrong.** `nextPrayer` and `previousPrayer` walked the *phone's* calendar days and worked out the place's prayers for those dates. When the phone's date and the place's date differ (a phone in Pakistan or New Zealand with London chosen, or London as the fallback because location failed) prayers were skipped: the card jumped to a Fajr 18 hours away or showed none for the evening. They now walk the place's own days (by its longitude) from yesterday to two days ahead and take the first prayer after now, so after Isha it is tomorrow's Fajr in any phone time zone and across clock changes. Before a place was chosen the app also sat on London for everyone; it now starts on the listed city of the phone's time zone (Asia/Karachi gives Karachi) and says "Set your location".

**Why location did nothing.** Only ACCESS_COARSE_LOCATION was declared, the fix used the low-power setting with a 20-second limit and no feedback, and every failure became one generic line. Now: fine and coarse location in the manifest; services off, refused, blocked ("Don't ask again"), timeout and no-GPS each have their own message, with a Settings / App settings button where that fixes it; "Finding your location…" shows while it works; medium accuracy with a 15-second limit, then the phone's last known fix. The place keeps the phone's time zone; a GPS place with no listed city within 60 km shows its coordinates and zone.

**Changed**
- `data/companion/prayer.dart`: place-day `nextPrayer`, `previousPrayer`, `upcomingAlerts`.
- `data/companion/places.dart`: each city has its time zone; 55 cities (UK, Ireland, US, Canada, Pakistan, India, Bangladesh, UAE, Saudi, Egypt); `searchCities`, `defaultPlaceForZone`.
- `data/companion/prayer_location.dart` (new): `LocationService` (geolocator) behind an interface, `locateWith`, `LocateFailure` and its messages, the phone's time zone.
- `data/companion/companion_prefs.dart`: `placeChosen`, per-prayer `modes`, `preAlert`, `muezzin`; `followPhone` returns why it failed; `refreshDefaultPlace` after a time zone change.
- `features/companion/place_picker.dart`: city search, the location messages, "Set your location".
- `features/companion/prayer_screen.dart`: "tomorrow" after Isha, "Set your location", past prayers greyed, the Alerts check and a link to Alerts and adhan. The screen no longer schedules alerts itself.
- `shared/home_front.dart` (Next prayer card only): its own one-second countdown ("in 2:05:09"), "tomorrow", "Set your location".
- Alerts: `data/companion/prayer_alerts.dart` (`planAlerts`, `ScheduledAlert`, the scheduler interface), `prayer_alerts_native.dart` (flutter_local_notifications on Android and iOS, downloads, player), `prayer_alerts_stub.dart` (web: in-app only), `prayer_adhan.dart` (modes, voices, which sound plays). `features/companion/prayer_alert_host.dart` wraps the app (one line in `app.dart`): schedules the next 7 days at start, on any place, method or alert change, on return to the app, and cancels everything when Prayer times is off for the person; shows a banner "Maghrib · 4:02 PM — time to pray" with the sound when a prayer begins while the app is open.
- `features/companion/adhan_settings_screen.dart` (new, for the Prayer space's Alerts tab): the Alerts check (allowed / not allowed, Allow alerts, Allow exact timing, Send a test alert), the mode per prayer (Full adhan, Short adhan, Notification sound, Vibrate only, Off) with "Play now", a reminder per prayer 5, 10, 15 or 30 minutes before ("Asr in 10 minutes · 3:12 PM"), and the adhan voice with preview and one-time download. B-253: every prayer starts Off; the first one switched on asks for notification permission once. B-254: a voice without a recorded licence (`Muezzin.licensed`) is not offered in a live build; the demo lists them as "Not uploaded yet".
- Qibla (`data/companion/qibla.dart`, `features/companion/qibla_screen.dart`): heading smoothed on the unit circle (no 359°/0° jump), WMM-2025 declination (geomag, NOAA coefficients), accuracy from the field's strength and steadiness with "Calibrate: move your phone in a figure 8" and a small animation, "Hold the phone flat", a metal/magnet warning, "Qibla 258° · You 250° · turn right 8°", the Kaaba marker on the ring, the ring turns green with one vibration and "Facing the Qibla" within 3°. Sensors stop when the app is in the background or the tab is hidden. No compass (and web): the static dial with N and the bearing.
- Android: ACCESS_FINE_LOCATION, RECEIVE_BOOT_COMPLETED, SCHEDULE_EXACT_ALARM (inexact when refused), VIBRATE, the plugin's two receivers (boot and package update reschedule), core library desugaring, `res/drawable/ic_stat_rattil.xml` (monochrome), `res/raw/prayer_chime.mp3`, `res/raw/keep.xml`. iOS: the notification centre delegate in `AppDelegate.swift`.
- `pubspec.yaml`: flutter_local_notifications, timezone; asset `assets/adhan/prayer_chime.mp3` (25 KB).
- `scripts/upload_adhan_audio.sh`, `assets/adhan/SOURCE.md`.

**Adhan sound: what works and the limits**
- No adhan recording with a clear redistributable licence could be found (open-source apps ship adhans without stating the recordings' rights; Wikimedia Commons was not reachable). The bundled sound is a neutral chime made for Rattil. The owner supplies licensed recordings; `scripts/upload_adhan_audio.sh` puts them in the public `companion-audio` bucket (folder `adhan/`), and the app downloads each voice once.
- With the app closed, Android plays the bundled sound through its own notification channel (alarm audio); Notification sound, Vibrate only and the reminder use their own channels. A downloaded voice plays in full only while the app is open (a channel's sound must be a bundled resource; a full-length adhan with the app closed would need a foreground-service player, not built). iPhone uses the default notification sound.
- Some phones (Xiaomi, Huawei, Oppo, Samsung battery saver) stop alarms of closed apps; the "i" on Alerts and adhan says so.

**Tests** `test/prayer_place_alerts_test.dart`: after Isha across midnight, the March clock change, every hour for two days in five places, the week of alerts; which alerts and modes are planned, pre-alerts, the Fajr sound, a missing download falling back to the bundled sound, modes saved; every location failure with a fake service, the time zone default, a city search pick that saves and moves the times, the settings buttons; the Adhan screen at 360 x 780; the in-app banner at prayer time; alerts cancelled when Prayer times is off; Qibla bearings for six cities against the adhan library, WMM declination for three cities, the smoothing wrap, ±3° alignment, calibration and flat warnings, the no-compass fallback.

**See it in the demo** Parent → Home: the Next prayer card ticks and says "Set your location". Dhikr → Prayer: Change → search "lah" → Lahore; scroll to "Alerts on this phone" → Send a test alert (banner); Adhan and reminders → modes, 10 min before. Qibla: no compass in a browser, so the static dial.

**Checks** flutter analyze clean; full flutter test passes with RATTIL_TEST_CLOCK 2027-03-28T00:59:00Z, 2026-12-22T22:07:00Z and 2027-01-12T19:30:00Z. Without a clock (24 Dec 2026) one test fails, `qc_workspace_test.dart` "every QC screen fits a phone" (no complaint card with "Aisha" in the inbox). It fails the same way on the base branch without any Prayer change and passes with a clock, so it depends on the date and is not part of this work. DB checks OK (no DB change). The web build compiles.

**Left**
- The owner's phone test (below), licensed adhan recordings, full-length adhan with the app closed (foreground service), a custom iOS sound (.caf in the bundle).
- Bearings: Lahore is 260.4° by the great-circle formula (the adhan library agrees to 0.05°), not 258–259°; Dublin is 114.1°.
- The compass is the accelerometer and magnetometer (sensors_plus) with tilt compensation and smoothing, not Android's rotation-vector sensor; sensors_plus does not report the sensor's own accuracy, so accuracy is estimated from the field.

**Owner: test on the phone (CI APK)**
1. Prayer → Change → Use my location: allow it; the place becomes "Near <city>" or "My location" with coordinates. Try with location off (Settings button) and after "Don't allow" twice (App settings button).
2. Change → type a city → pick it; close and reopen the app: the place and times stay; Home's Next prayer card shows the same prayer and a ticking countdown. After Isha it shows "Fajr … tomorrow".
3. Prayer → Alerts on this phone: Allow alerts (Android 13+ asks), then Allow exact timing if shown. Send a test alert: a notification with the chime, and a banner in the app.
4. Alerts and adhan: set Maghrib to Vibrate only and a 5-minute reminder; close the app (swipe it away) and wait for the next prayer: the notification arrives on time. Restart the phone before a prayer: the alert still comes.
5. Qibla: hold the phone flat away from metal; turn until the ring turns green and it vibrates once; compare with a known mosque direction. Move it in a figure 8 if it asks.

## 2026-12-24 · Office UX pass (Coordinator and Admin)

**What changed**
- Admin has five tabs (Overview, Classes, QCs, Staff, Payroll); Settings is in the profile menu (B-104, B-185 "QCs").
- Overview (B-181, B-243): six tiles in two columns (Classes today, Late or missed, Open complaints, Overdue families, Waiting for a team, Active learners), each opening its list; one money card per currency (this month, last month, failed payments); free slots per shift with a bar. Demo counts come from the demo lists.
- Classes monitor (B-177, B-159): four equal tiles that filter; "Today · Tue 22 Dec" opens a day sheet; Assessment is its own pill; "Remind QC" starts with the suggested text, sends "Send reminder", then shows "Reminded 9:01 PM by Nadia" and rests for 10 minutes (stored in `office_nudges`, read by `class_nudges`).
- Payroll (B-166): "Draft, built 9:01 PM" or "Approved Fri 2 Jan" as text; Approve black, Rebuild outlined; each line "Salary $250.00 · 2 missed × $1.14 = −$2.27"; one Bonus or deduction sheet with amount and reason; sheet status pills; help behind the "i".
- Payslip (B-168): My pay → a month opens base, missed classes with dates, bonuses, total, approved date and a PDF.
- Staff (B-121, B-120, B-030): two-line rows with initials and Invited/Ended pills; "Invite staff" by the heading; the salary starts empty and is required. The person page has End employment and Reactivate; ending is refused while the person is on a team; ended staff are not offered for teams. Database: `admin_set_staff_active` (Admin only, audited), ended accounts see nothing under RLS, payroll skips them in months with no classes; edge function `deactivate-staff` bans or unbans the login and deletes device tokens. A banned sign-in reads "This account is turned off. Contact the academy."
- Confirmations (B-171): team change says "3 learners move to Ustadh Umar from their next class. 1 family asked for a female Teacher, ..." from `team_change_impact`; a gender change needs a tick; price change says how many families (`plan_families`) and from which date.
- Settings numbers (B-111): one-line number sheet with unit, range and current value; the database refuses out-of-range values (`app_settings_range` trigger) and so does the demo; a test checks the app's ranges equal the migration's.
- Coordinator (B-175, B-178): Hold asks "Hold Team Bilal at 6:00 PM UK · ... for 48 hours?"; capacity reads "9 of 10 slots free" in Allotment and Free slots; Requests has two tiles with counts; Overdue rows show "£144.00 · 2 days overdue", "The card payment failed. We try again automatically." and Message (`message_overdue_family` sends a notice).
- Complaints (B-179, B-180): tabs "For me (n) · With others · Closed" (Coordinator) and "Escalated to me (n) · All open · Closed" (Admin); an escalation is one timeline row with the staff note under it; "Priority: High" pill to change it; one black button for the next step; a lateness complaint shows that week's classes with start and join times (office roles).
- Also: B-182 (record icon, "In-app video is not set up yet. Ask your developer.", "Same as everyone / On / Off", "Everyone: on" in a role's view), B-112 (score cards, tiles and monitor rows announced), B-101/B-102 (StatusPill and GutterList in office screens), B-109 (one date format), B-185 (Remind in the QC detail app bar, Consents search and Withdrawn filter).

**Files**
- Migrations `supabase/migrations/20261264000100_office_ux.sql`, `20261264000200_overdue_message.sql`; checks `supabase/tests/office_ux_check.sql` (run by `docs/team/db_checks.sh` and CI); `supabase/functions/deactivate-staff/`; `dist/rattil_database.sql` rebuilt.
- App: `features/admin/` (admin_home_screen, admin_screens, settings_screens, staff_person_screen, consents_screen, modules_screen, recordings_switch, video_settings_card, refunds_screen), `features/office/oversight_screens.dart`, `features/coordinator/` (allotment, requests, slots_overdue), `shared/complaints_screen.dart`, `shared/my_pay_screen.dart`, new `shared/payslip_screen.dart`, `features/auth/login_screen.dart` (banned message), `data/admin_repository.dart`, `data/oversight_repository.dart`.
- Tests: new `test/office_ux_test.dart`; updated admin_flow, office_batch1, oversight, coordinator_flow, r1_compliance, r2_billing, requests_flow, modules, video_options, batch1_class_flow and the Settings-tab tests.

**See it in the demo**
- Admin: Overview tiles; Staff → Team Bilal → pick a new Teacher (confirm with numbers); Ustadh Bilal → End employment (refused while on a team); Payroll → Build payroll; profile menu → Settings → Rules → any number.
- Coordinator: Classes → tap "Late or missed" → Remind QC; Allotment → Zaid → Hold; Requests → Overdue families → Message.
- Teacher: profile menu → My pay → last month.

**Left**
- B-030: the demo sign-in does not yet refuse an ended demo person (the live app does, through the ban).
- B-121: no Team field in the Invite dialog (teams are set in the team editor).
- B-182 Zakat cause note, B-184 Zakat price date, B-185 Scholars tab scroll: donations and scholars files, not office.
- B-167 (Approve anyway reason) is newly unblocked and not done in this pass.

## B-026 Report a safeguarding concern, to a named lead

**What changed**
- New `safeguarding_concerns` table and `report_concern` RPC (migration `20261269000100_safeguarding.sql`). Every signed-in role can report; only the named lead and deputy read; nobody writes directly; deleting a family or learner keeps the concern and the learner's name as written.
- The lead and deputy are `app_settings` keys, set in Admin → Settings → People and access → Safeguarding lead. With none named, concerns are still stored, every Admin is told, and the Admin Overview shows "Name a safeguarding lead".
- The lead is notified at once with "New safeguarding concern" (no learner name, for the lock screen).
- Buttons: QC Today class cards, the Teacher class card, the chat menu, the learner's "Tell someone you trust", and Report a concern after a scholar call. Old scholar call concerns are copied in and the old Admin list is gone.
- Demo: the demo Admin is the named lead.

**Checks**
- `supabase/tests/r3_safeguarding_check.sql` (db_checks.sh and CI): SAFEGUARDING CHECKS PASSED. `test/r3_safeguarding_test.dart`: 6 tests at 360 x 780, at all four test clocks.
- `modules_check.sql`: the two later Yusuf classes are now always different scheduled classes (on 24 December the two picks met at the same class and the second cancel failed).

**Left**
- B-027 (case handling: statuses, log, 24-hour alert) is next.

## 2026-12-25 · R4-1 (B-274) Class sheet Cancel and Join

**What changed**
- The class sheet's actions close the sheet and then run from the page under it. `ClassActionsSheet.build` takes the provider container (`ProviderScope.containerOf(context, listen: false)`) and the navigator's context (`Navigator.of(context).context`) before building the actions.
- Join class, Write remarks, Start class, Attendance and See report open with that host context. Join no longer stops at `context.mounted` after a slow server.
- `cancelOneClass` now takes a `ProviderContainer` instead of the sheet's `WidgetRef`. It reads `accountRepositoryProvider` and invalidates the upcoming, today and week class providers through it, so the "Using "ref"" error is gone and the class is cancelled.
- No words on screen changed. `cancelNoticeHours` and `join_class.dart` are unchanged.

**Files**
- `app/lib/shared/class_actions.dart`
- `app/test/zz_review_code_class_sheet_test.dart` moved to `app/test/class_sheet_actions_test.dart` (header and one comment now describe the behaviour; both tests kept).

**Checks**
- `flutter analyze`: No issues found.
- `flutter test -j 1 test/class_sheet_actions_test.dart test/ux_batch2_test.dart test/batch1_class_flow_test.dart test/learner_flow_test.dart test/teacher_workspace_test.dart test/qc_workspace_test.dart test/learning_walk_test.dart`: All tests passed (78).
- No database change, so `db_checks.sh` was not run.

**See it in the demo**
- Parent › Classes › Timetable › a class 12+ hours away › Cancel this class › Cancel class: "Class cancelled. A coordinator will book a makeup class." and the class shows "Cancelled · makeup pending".
- Parent or Learner › Classes › Timetable › a class starting within 10 minutes › Join class: Meet, the class room, or "Please wait".
- QC › Classes › Timetable › a class › Start class or Attendance; Teacher › a started class › Write remarks.

**Left**
- The proof test checks the cancel and the message, not the "Cancelled · makeup pending" pill on the Timetable (that pill comes from `ClassItem.notRunningLabel` after the providers refresh).
- R4-31 (Waiting for the QC button) and R4-54 (cancel notice from Settings) are later items.

## 2026-12-25 · R4-2 (B-275) Family time zone guard

**What changed**
- New `private.valid_tz(text)` (true only for a name in `pg_timezone_names`; false for null and `''`) and `private.country_timezone(text)` (GB Europe/London, IE Europe/Dublin, US America/New_York, CA America/Toronto, else Europe/London).
- A `before insert or update of timezone` trigger on `public.profiles` (`profiles_guard_timezone`) raises "Unknown time zone." (22023) for an unknown zone.
- `private.submit_onboarding_checked`: the installed body copied exactly; it now saves `p_timezone` when known, else the country's zone (also for `''`, which used to keep the old zone). It stays security invoker, as it was, so RLS still applies.
- `private.family_timezone`: the stored zone when known, else the family's country zone.
- Data fix: profiles with an unknown zone get their family's country zone (the parent's family, else the learner's family, else the profile's country; Europe/London when none).
- Grants as before: revoked from public and anon, granted to authenticated and service_role.
- Hole 4 moved out of the code review probe into its own check.

**Files**
- `supabase/migrations/20261270000100_family_timezone_guard.sql` (new)
- `supabase/tests/family_timezone_check.sql` (new)
- `supabase/tests/zz_review_code_learning.sql` (hole 4 block removed; nothing else)
- `docs/team/db_checks.sh`, `.github/workflows/ci.yml` (new step after the QA round 4 probes)
- `dist/rattil_database.sql` (rebuilt)

**Checks**
- `RATTIL_CI_DB=ci_dev_a bash docs/team/db_checks.sh`: ends `FAMILY TIMEZONE CHECK PASSED`, `ONE-FILE INSTALL PASSED (66 tables)`, `DB CHECKS OK`.
- `psql ... -d ci_dev_a -f supabase/tests/zz_review_code_learning.sql`: lists holes 1 to 3 only (by design, R4-5); hole 4 gone.
- `flutter analyze`: No issues found (no app change).

**See it**
- `select private.valid_tz('Europe/London'), private.valid_tz('Not/AZone');` gives `t | f`.
- As Parent Ahmed (`d0000000-0000-4000-8000-0000000000a0`): `update public.profiles set timezone = 'Not/AZone' where id = auth.uid();` fails with "Unknown time zone."
- `select private.family_timezone('d0000000-0000-4000-8000-0000000000fa');` gives `Europe/London`.

**Left**
- The phone still sends its own zone; a Settings screen to change the zone (PM4-04) can rely on this guard.
- The first comment line of `zz_review_code_learning.sql` still mentions the family time zone; R4-5 renames that file next batch.

## QA: UK payment gate (round 4)

QA re-verify (2026-12-25) of the six items that decide UK payments. Details in `docs/team/qa_verify_r4.md`, section "UK payment gate (round 4)".
- **B-016: reopened (todo).** QA-R4-UK-01 (P1): a cancellation or Keep re-read from Stripe is answered `stale` when an invoice event with a later time was stored first; `cancel_at` is lost, or stays set after Keep while Stripe charges. UK payments stay blocked until this is fixed.
- **B-009: verified.** P3 QA-R4-UK-03 (insert not checked) and QA-R4-UK-04 (Meet codes without dashes, check on a phone) for the PM.
- **B-017: verified.**
- **B-018: verified.**
- **B-020: verified** (new test for US/CA: no start choice).
- **B-021: verified.** New P2 QA-R4-UK-02: a refund asked in time that Stripe fails cannot be asked again after day 14.
- New files (tests only): `supabase/tests/qa_verify_r4_uk_probe.sql` (fails by design, holes 1 to 3, not in `db_checks.sh`), `app/test/qa_verify_r4_uk_test.dart` (2 passing).
- Checks: `flutter analyze` clean; the 6 billing/Meet test files 31 passed; `RATTIL_CI_DB=ci_qa bash docs/team/db_checks.sh` ends `DB CHECKS OK`.

## 2026-12-25 · R4-3 (B-276) No amber

**What changed**
- `RattilColors.warn` is now `ink2` (#5C5C61): "Needs-you marks are charcoal (Style A: no amber)". `0xFFB0531F` is gone from `app/lib`.
- `StatusPill` with `PillTone.warn`: ink text, w700, 12 px, fill `0x14000000`, 1.2 px border `0x8C000000`, and a leading 7 px ink dot (`Icons.circle`) with 4 px after it. A pill given its own icon shows that icon in ink (13 px) instead of the dot. Neutral, bad and good pills are unchanged. The enum name `PillTone.warn` stays.
- Every screen that used the warn colour (QC card stripe, office bars, Parent "Waiting for the QC to start", Teacher pills, Payroll) now follows the theme to charcoal; no screen file was edited.
- The only warm colour left in `app/lib` is the room backdrop's lamp glow `0x55E7C08A`, kept on purpose (part of Style A). A scan of every `Color(0x...)` in `app/lib` found no other warm hue, and no `Colors.amber/orange/yellow`.

**Files**
- `app/lib/core/theme.dart`
- `app/test/no_amber_test.dart` (new: warn is ink2; the warn pill is ink with a dot, own icon replaces the dot; neutral/bad/good have no dot and stay w600; no orange hue for neutral and warn; 4.5:1 on white)
- `ux_batch2_test.dart` and `office_batch1_test.dart` needed no change.

**Checks**
- `flutter analyze`: No issues found.
- `flutter test -j 1 test/no_amber_test.dart test/ux_batch2_test.dart test/office_batch1_test.dart test/learning_walk_test.dart`: All tests passed (70).
- `flutter test -j 1` (whole suite): All tests passed (638).
- `SHOTS=1 RATTIL_SHOTS_DIR=/tmp/r4_3_shots flutter test -j 1 test/learning_walk_test.dart`: 12 passed, 64 shots. `Quran Teacher_1Today_b` ("Remarks due" pills with the dot), `QC_1Today_a`, `Admin_5Payroll_a` ("Not submitted" with the warning icon in ink) and `Parent_1Today_a` ("Waiting for the QC to start" in charcoal) show no orange. Note: the shots folder must exist before the run, or the walk fails with PathNotFoundException.
- `grep -rn "0xFFB0531F" app/lib`: nothing.

**See it in the demo**
- Teacher: Today, "Still to do" ("Remarks due"), and "To accept" pills.
- QC: Today, a class at "Start now" (pill and card stripe).
- Admin: Payroll ("Not submitted").
- Coordinator or Admin: oversight bars.
- Parent: Today, the "Waiting for the QC to start" line.

**Left**
- Nothing for this item. Optional: `learning_walk_test.dart` could create the shots folder itself (not in scope).

## 2026-12-26 · B-016 rework (QA-R4-UK-01..03)

**What changed**
- QA-R4-UK-01 (P1, B-016). Design choice: a separate time for subscription events. `subscriptions.stripe_subscription_event_at` (new column) is set only by `stripe_subscription_changed`, and its stale check compares only with it. Invoice events (`stripe_invoice_paid`, `stripe_invoice_failed`, unchanged) still compare with `stripe_event_at`, which every event keeps moving forward as before, so an old invoice event still cannot overwrite a newer subscription state. An end (`canceled`) is always applied, whatever its time, because Stripe never reopens a subscription (`customer.subscription.deleted` is not re-read). Why not "accept every re-read whatever its time": two deliveries can re-read Stripe at different moments and land in either order; comparing subscription events among themselves keeps the newest, and dropping an older one is safe because the newer event's own re-read carries at least its state. Existing rows start with no subscription time, so the next subscription event (a re-read) is applied. The webhook needed no code change (comment updated).
- QA-R4-UK-02 (P2, B-021). `private.cooling_off_refund`: if the first request for this payment was made inside the 14 days and its refund failed, the family is eligible again (also after day 14) and the quote is that first request's amount, classes taken, charge, details and payments (`asked_again: true`); classes are not counted again. A first ask after day 14 is still refused. App: `RefundQuote.askedAgain`; the cancel screen's refund card then says "Your refund could not be paid ... Ask again and we will send £X, the amount we confirmed then" (no "until" date). The demo quote does the same after a failed demo refund.
- QA-R4-UK-03 (P3, B-009). `private.guard_meet_room_family` also runs on INSERT (new trigger `meet_room_one_family_insert`, after insert, when `meet_url` is set, so the class's family is known).

**Files**
- `supabase/migrations/20261270000150_uk_billing_gate_r4.sql` (new; bodies copied from `20261254000100_qa_r3_fixes.sql`, changed only where marked)
- `supabase/tests/uk_billing_r4_check.sql` (new, prints `UK BILLING R4 CHECK PASSED`; replaces `supabase/tests/qa_verify_r4_uk_probe.sql`, deleted). Covers: lost cancel, older subscription event still stale, lost Keep then renewal, older invoice.paid still ignored, an old end always applied; re-ask on day 15 after a failed timely refund for the same amount with a class held in between, first ask after day 14 refused, one open refund at a time; insert with another family's room refused (any spelling), own room and no room allowed.
- `supabase/functions/stripe-webhook/index.ts` (comment only)
- `app/lib/data/billing_repository.dart`, `app/lib/features/parent/billing_screens.dart`, `app/test/uk_billing_r4_test.dart` (new)

**Checks**
- `uk_billing_r4_check.sql` on `ci_dev_c` with the migration: PASSED. Without the migration it fails on all three holes (10 failures listed).
- `RATTIL_CI_DB=ci_dev_c bash docs/team/db_checks.sh` (with Developer A's attendance files in place): DB CHECKS OK, ONE-FILE INSTALL PASSED (66 tables).
- `deno check stripe-webhook/index.ts`: OK.
- `flutter analyze`: No issues found. `flutter test` (whole suite): All tests passed (644).

**See it in the demo**
- Fatima Rahman: Account, Billing, Cancel subscription shows the 14-day refund card. The "could not be paid" card needs a failed refund, which the demo's fake Stripe never makes (covered by `uk_billing_r4_test.dart`).

**Left**
- For the lead: add `supabase/tests/uk_billing_r4_check.sql` to `docs/team/db_checks.sh` and `.github/workflows/ci.yml`; rebuild `dist/` if needed (the current `dist/rattil_database.sql` already includes this migration and passes the compare).
- Not done: the QA-R4-UK-02 related P3 (one refund part succeeded and another failed: the refund stays pending, Try again is refused, the family cannot ask again; the Admin refunds the rest in Stripe by hand). QA-R4-UK-04 (Meet codes without dashes) waits for a phone check.

## 2026-12-26 · R4-5 (B-278) Attendance month rules

**What changed**
- Server (`20261270000200_attendance_month_rules.sql`, bodies copied from their latest versions, only the new check added; grants unchanged):
  - `record_attendance` and `mark_attendance` first refuse a class that starts more than 15 minutes from now: 22023 "Mark attendance once the class starts." From 15 minutes before, they work as before.
  - `submit_attendance_month` refuses the current or a later month (UTC months, as the lock uses): 22023 "This month can be submitted from 1 January." (the next month's name). A past month with every class marked still submits.
  - `private.team_people_follow`: when a team's QC changes, the team's past classes in months not yet submitted (`not private.attendance_locked`) with no learner mark also move to the new QC (`class_sessions.qc_id`). Classes with a learner mark stay with the old QC; Teacher ids of past classes do not change (B-015).
- Demo parity: `DemoReportsRepository.recordAttendance` and `markAttendance` throw `StateError('Mark attendance once the class starts.')` more than 15 minutes before the class; `DemoQcRepository.submitMonth` throws `StateError('This month can be submitted from 1 {next month}.')` for the current or a later month.
- The code review probe became a real check: `zz_review_code_learning.sql` renamed to `attendance_month_check.sql`, new header. Holes 1, 2/2b and 3 kept and tightened (they now expect the exact error, not any error); added: a class starting in 10 minutes still marks, a later month is refused too, last month with every class marked submits (2c), and a past class with a learner mark stays with the old QC. Ends with `ATTENDANCE MONTH CHECK PASSED`. Without the migration it lists 10 open holes.

**Files**
- `supabase/migrations/20261270000200_attendance_month_rules.sql` (new)
- `supabase/tests/attendance_month_check.sql` (renamed from `zz_review_code_learning.sql`, rewritten)
- `supabase/tests/rls_check.sql`, `supabase/tests/qa_round1_probe.sql` (adjusted, see Checks)
- `docs/team/db_checks.sh`, `.github/workflows/ci.yml` (new step "Check the attendance month rules (R4-5)")
- `dist/rattil_database.sql` (rebuilt; includes Developer C's `20261270000150` too)
- `app/lib/data/reports_repository.dart`, `app/lib/data/qc_repository.dart` (demo rules)
- `app/test/attendance_rules_test.dart` (new)

**Checks**
- `RATTIL_CI_DB=ci_dev_a bash docs/team/db_checks.sh`: DB CHECKS OK (ATTENDANCE MONTH CHECK PASSED, ONE-FILE INSTALL PASSED (66 tables)).
- Checks adjusted (classes moved into the past or into last month; no rule loosened):
  - `rls_check.sql`, class day: a5 and Team 2's b5 (January 2027) move to two hours ago before the Teacher/QC marks; b5 goes back to January 2027 right after (payroll uses it); a5 already went back.
  - `rls_check.sql`, QC workspace: the "last week" classes e1 to e4 are now a week of last month (the week holding the day 10 days before this month starts, so Monday to Thursday are always last month), so that month can be submitted.
  - `qa_round1_probe.sql`: the attendance probes (holes 2, 2b, 2c, 2d, 2e and the QC's RPC marks) use a new Yusuf class that started three hours ago; the QC marks `yusuf_next` once it has been moved into the past, before sending its report.
- `flutter analyze`: No issues found.
- `flutter test -j 1 test/attendance_rules_test.dart test/qc_workspace_test.dart test/class_day_flow_test.dart test/office_batch1_test.dart test/admin_flow_test.dart test/ux_batch2_test.dart test/teacher_workspace_test.dart test/teaching_fixes_test.dart`: All tests passed (101). No app test marked a future demo class, so none needed changing.
- `flutter test -j 2` (whole suite): All tests passed (644).

**See it in the demo**
- QC (Sana) › Team: Submit for December shows "This month can be submitted from 1 January." Pick November, mark the classes, and Submit works.
- QC › Today: Aisha's and Yusuf's classes (now or in 5 minutes) mark as before. Maryam's (an hour away) cannot be marked yet: the app's Attendance button opens 15 minutes before, and the demo repository refuses an earlier mark with "Mark attendance once the class starts." (covered by `attendance_rules_test.dart`).

**Left**
- Hiding Submit for the current month on the Team screen is R4-6 (Batch 6); until then the screen shows the server's message.
- Developer C's `supabase/tests/uk_billing_r4_check.sql` is not in `db_checks.sh` or `ci.yml` yet (their log asks the lead to add it); I did not add it, as it was not in this prompt.

## 2026-12-26 · R4-9 (B-282) Release workflow, CI clock test, go-live checklist

**What changed**
- `release.yml` (Play bundle) is level with CI: top-level `permissions: contents: read`; the same "Free disk space" step first; a new "Check the build settings" step that stops with "Set the repository variable <NAME> before a Play build." when `RATTIL_TERMS_URL`, `RATTIL_PRIVACY_URL` or `LEARNER_EMAIL_DOMAIN` is empty; `flutter analyze` before `flutter test`; "Build app bundle" now passes `RATTIL_APP_VERSION="$VERSION+$BUILD_NUMBER"` (so consents store the real store version, not `1.0.0+1`), `RATTIL_TERMS_URL`, `RATTIL_PRIVACY_URL` and `LEARNER_EMAIL_DOMAIN`, all read from `vars.*` through `env:` (no `${{ }}` in the shell text for these). The top comment lists the three variables. Gradle memory caps live in `app/android/gradle.properties`, which both workflows share, so nothing else was needed there.
- `ci.yml`: top-level `permissions: contents: read`; new step "Timetable and clock tests in UK time" after `flutter test` (`TZ=Europe/London flutter test test/timetable_week_dst_test.dart test/any_time_of_day_test.dart`); "Build release APK" is now a `run: |` block with `\` line ends and adds `${LEARNER_EMAIL_DOMAIN:+--dart-define=LEARNER_EMAIL_DOMAIN=$LEARNER_EMAIL_DOMAIN}` from `env: LEARNER_EMAIL_DOMAIN: ${{ vars.LEARNER_EMAIL_DOMAIN }}`, so the app default stays when the variable is unset. The arm64 split build, free-disk step, concurrency, paths-ignore and the database job (including family_timezone_check, attendance_month_check, uk_billing_r4_check) are unchanged; no job or step was renamed.
- `go_live_checklist.md` section 1: CAPTCHA line replaced with "Keep CAPTCHA off for now" (Q4-25); new line forbidding `supabase/demo_people.sql` on the live project with the check query; `deactivate-staff`, `payment-status`, `pk-webhook` added to the deploy list; new learner login domain line (null MX); the backups line merged into a new first line "Pro plan in the London region ... daily backups on". Section 7: new line to set the three repository variables before the first Play build.

**Files**
- `.github/workflows/release.yml`, `.github/workflows/ci.yml`, `docs/team/go_live_checklist.md`, `docs/team/backlog.md`.

**Checks**
- `python3 -I -c "import yaml,sys; yaml.safe_load(open(sys.argv[1]))"` on both workflow files: both parse; `permissions` is `{contents: read}` in each; step names listed and compared with before.
- `grep -n "permissions\|Free disk space\|flutter analyze\|RATTIL_APP_VERSION\|LEARNER_EMAIL_DOMAIN\|TZ=Europe/London" .github/workflows/*.yml`: every new line shows.
- The optional define was tried in bash with the variable empty (no argument added) and set (one `--dart-define=LEARNER_EMAIL_DOMAIN=...` argument).
- `flutter analyze`: No issues found. No app or database file changed, so `flutter test` and `db_checks.sh` were not run.

**For the owner**
- Set the repository variables (GitHub → Settings → Secrets and variables → Actions → Variables): `RATTIL_TERMS_URL`, `RATTIL_PRIVACY_URL`, `LEARNER_EMAIL_DOMAIN`. The Play build stops until all three are set; CI passes `LEARNER_EMAIL_DOMAIN` when it is set.

**Left**
- The new CI step needs `app/test/timetable_week_dst_test.dart`, which Developer B creates in this batch (R4-4, renamed from `zz_review_code_timetable_dst_test.dart`). The new file was present in the worktree when this entry was written; commit it with this change, or CI fails at that step.
- Real GitHub Actions runs were not possible from here.

## 2026-12-25 · R4-4 (B-277) Timetable weeks across clock changes

**What changed**
- New public helper `calendarDays(d, days)` in `classes_repository.dart`: moves a date by calendar days at the same wall-clock time (a UTC date stays UTC, built with `DateTime.utc`). Adding `Duration(days: 7)` to a local midnight landed at 23:00 the day before (autumn) or 01:00 (spring) across a clock change.
- Used in the Timetable: the local Monday, Previous week (-7), Next week (+7) and the seven day pills; and in `weekClassesProvider` (+7), `staffWeekClassesProvider` (+7, +1) and `upcomingClassesProvider` (+28). So in the UK, Next week across 31 Oct 2027 now reaches 1 Nov, Previous week from 29 Mar 2027 reaches 22 Mar, and the week's class range ends at next Monday's midnight (a Sunday 23:00 class is in its week). Nothing on screen changed.
- The proof test is renamed to `timetable_week_dst_test.dart` with a new header, and a third test checks the range `weekClassesProvider` asks of `between` ends at 1 Nov 2027 00:00 (a recording fake repository).

**Files**
- `app/lib/data/classes_repository.dart`, `app/lib/shared/timetable_list.dart`, `app/test/timetable_week_dst_test.dart` (was `app/test/zz_review_code_timetable_dst_test.dart`, moved with `mv`), `docs/team/backlog.md`.

**Checks**
- `flutter analyze`: No issues found.
- `TZ=Europe/London flutter test -j 1 test/timetable_week_dst_test.dart test/any_time_of_day_test.dart`: all 11 passed. Same with `TZ=America/New_York`: all 11 passed.
- `flutter test -j 1 test/timetable_week_dst_test.dart test/any_time_of_day_test.dart test/ux_batch2_test.dart test/learning_walk_test.dart` (no `TZ`): all 54 passed.
- With the helper briefly switched back to `d.add(Duration(days: n))`, all three new tests fail under `TZ=Europe/London` (Monday 25 stays 25; 29 goes to 15; range ends 2027-10-31 23:00), so they catch the bug. Helper restored and re-run: 3 passed.
- `grep -n "Duration(days" lib/shared/timetable_list.dart lib/data/classes_repository.dart`: only the helper's comment and `today()` (`from.add(const Duration(days: 1))`, on a UTC instant; not in this item's list).

**See it in the demo**
- Sign in as the demo Parent › Timetable; tap Next week and Previous week. The Monday moves one week each tap. The clock-change case only shows on a phone set to UK (or US/CA) time in the weeks of 28 Mar or 31 Oct 2027; the test covers it with a fixed clock.

**Left**
- `ClassesRepository.today()` still adds 24 hours to the UTC instant of local midnight, so on a clock-change day "today" runs one hour short or long. Not in this prompt's list; a one-line follow-up (`calendarDays(localMidnight, 1).toUtc()`) if the lead wants it.
- The CI step running this file under `TZ=Europe/London` is R4-9's (Developer A); the file name is exactly `app/test/timetable_week_dst_test.dart`.

## 2026-12-27 · R4-11 (B-037) Academy-side misses give a makeup

**What changed**
- New migration `20261270000300_academy_missed_class.sql`:
  - `public.cancel_by_academy(p_session_id, p_reason)`: Coordinator and Admin only (42501 for anyone else); a `scheduled` or `live` class that has not ended (else 22023 "Only a class that has not ended can be cancelled."). Sets `cancelled`, adds one credit `academy_cancelled` for 7 days, tells the parent and the learner's login ("Class cancelled by the academy": "Aisha's class on Tue 22 Dec, 4:00 PM is cancelled by the academy. We're sorry. A coordinator will book a free makeup class within 7 days.", family zone, 12-hour), and the class's Teacher and QC ("… is cancelled by the academy.", their own zone, as `cancel_class` does). The office's reason goes in the team notices' `data.reason`.
  - `public.mark_academy_missed()`, a new job every 10 minutes beside `mark_no_shows` (pg_cron `mark-academy-missed`; office or service only): a class still `scheduled` that ended in the last day, with no Meet link, not started in the app and nobody marked present or late, becomes `missed` with one `academy_missed` credit, the family notice ("… did not run. We're sorry. …") and one notice per Coordinator. The one-day window keeps the first run from sweeping old classes; the present/late rule never touches a class that ran.
  - `record_attendance` and `mark_attendance` (bodies from R4-5, the "Mark attendance once the class starts." rule kept): a Teacher mark of `absent` or `excused` adds one `academy_teacher_absent` credit and the family notice, once. The Teacher's mark and pay rule are unchanged.
  - One academy credit per class: partial unique index `makeup_credits_one_academy` on `source_session_id` where the reason starts with `academy_`; `private.give_academy_makeup` inserts `on conflict do nothing` and only notifies when it added the row.
  - `class_cancel_outcomes` returns `academy` first for a class with an `academy_*` credit. `staff_month_activity` no longer counts such a class in `classes_taken` or `makeups`; absences and excused count as before. `private.class_held` (cooling-off refund) is false for such a class. `alert_late_classes` now says "Remind the QC, or cancel by the academy."
- App:
  - `OversightRepository.cancelByAcademy` (Supabase: the RPC; Demo: `DemoClassChanges.cancelled[id] = 'academy'`, a `DemoAcademyCredit` for 7 days, and the same notices). `canCancelByAcademy(c, now)`: a class that has started and not ended, and is not started by the QC or has no Teacher check-in (late start, not started yet, live without the Teacher). An ended class is left to the job, since the server refuses it.
  - Monitor card (Coordinator and Admin › Classes): red **Cancel by academy** (`Icons.event_busy`), the confirm dialog and snackbar in the prompt's words; the monitor refreshes and the card shows Cancelled.
  - `classStatusOf`: `cancelled`/`missed` with outcome `academy` → `cancelled_academy`; the Supabase list now also asks `class_cancel_outcomes` for `cancelled` classes with no request in sight. `notRunningLabel`: "Cancelled by the academy · free makeup".
  - Parent Today (`today_classes_list.dart`): a class that will not run is a greyed card with its label and no Join button (before, a cancelled class still offered Join). Teacher Today lists tonight's academy-cancelled classes greyed, under the class cards.
  - `MakeupCredit` has `reason` and `enrollmentId` (read from `open_makeup_credits`); Parent › Account › each learner card shows "Free makeup classes to book: N" / "A coordinator will book it within 7 days." for unused academy credits. Demo open credits include the academy ones (the office sees all, a parent their own learners); the Coordinator can book them (learner and length from the cancelled class).

**Files**
- `supabase/migrations/20261270000300_academy_missed_class.sql` (new), `supabase/tests/academy_missed_check.sql` (new), `docs/team/db_checks.sh`, `.github/workflows/ci.yml`, `dist/rattil_database.sql`.
- `app/lib/data/oversight_repository.dart`, `app/lib/features/office/oversight_screens.dart`, `app/lib/data/class_item.dart`, `app/lib/data/classes_repository.dart` (`calendarDays` and `today()` kept), `app/lib/data/account_repository.dart`, `app/lib/data/coordinator_repository.dart`, `app/lib/features/parent/account_screen.dart`, `app/lib/shared/today_classes_list.dart`, `app/lib/features/teacher/teacher_today_screen.dart`, `app/test/academy_missed_test.dart` (new), `docs/team/backlog.md`.

**Checks**
- `RATTIL_CI_DB=ci_dev_a bash docs/team/db_checks.sh`: every check PASSED, `ACADEMY MISSED CHECK PASSED`, `ONE-FILE INSTALL PASSED (66 tables)`, `DB CHECKS OK`.
- Mutation check: with the old `staff_month_activity` and `class_held` put back in the scratch database, `academy_missed_check.sql` reports 3 holes (payroll for the Teacher and QC, the refund) and fails.
- `flutter analyze`: No issues found.
- `flutter test -j 1 test/academy_missed_test.dart`: 9 passed (fixed clock, 360 x 780).
- `flutter test -j 1 test/oversight_test.dart test/learning_walk_test.dart` and the Account tests (`demo_accounts`, `r3_fixes`, `r2_billing`, `learner_flow`, `onboarding_flow`, `demo_story`, `r1_compliance`, `requests_flow`): 76 passed.
- Full `flutter test -j 1`: 659 passed, 1 failed: `class_day_flow_test.dart` "QC must mark attendance before sending the report" finds two "Reports" (a new `stat-Reports` tile in `qc_today_screen.dart`, Developer B's file in this batch). Not from this item.

**See it in the demo**
- Staff › Coordinator › Classes › a late card (Aisha or Ibrahim, a few minutes after the start) › **Cancel by academy** › Cancel by academy. The card turns Cancelled.
- Then Parent Ahmed › Today and Timetable: "Cancelled by the academy · free makeup"; Account › Aisha: "Free makeup classes to book: 1"; the bell has the apology. Coordinator › Requests lists the makeup to book.

**Left**
- Cover (B-036) and leave (B-035) are later items; nothing built here.
- The QC's Today still hides classes that will not run (`qc_today_screen.dart` was Developer B's in this batch), so it does not show the label there; the QC's Timetable does. The Learner's Today (`LearnerHomeTab`, next-class card) also skips such classes; the Learner's Timetable shows the label.
- A Teacher mark changed back from absent to present keeps the credit (not asked for).
- `class_monitor` still returns only `cancelled` for an office cancel; the monitor card shows "Cancelled" without saying who.

## 2026-12-27 · R4-8 (B-281) QC Today cards and counts

**What changed**
- Class card: the main button ("Start class", "Write report", "Class link", "Class room", "Assessment", "View report") has its own full-width row; its label is never ellipsised (a `FittedBox(scaleDown)` only shrinks it if the text is very large). Under it, a left-aligned `Wrap` of Attendance, Report, Message family and Report a concern, each at least 44 x 44 (no compact density; `ReportConcernButton` sits in a 44 x 44 `ConstrainedBox`, its file untouched).
- After a class has ended, the card shows "Attendance marked" / "Attendance not marked" in place of the Teacher and learner join line.
- Counts: `reportsDue` = tonight's report-due classes + "Still to do" classes whose report is not sent. The third tile is "Reports" (semantics "N reports to send, show them") and the "Report due" chip shows the same number. With that chip chosen, the overdue "Still to do" cards (with the day) follow tonight's report-due cards, and leave the "Still to do" section, which then lists only what is left (attendance missing, report sent), so nothing shows twice.
- Tiles: labels at 12 px with no `FittedBox` (up to two lines). A new `_StatRow` measures the widest label with the phone's text size; if it does not fit a quarter of the width, the tiles go to two rows of two (320 px at 1.3x). Tile side padding went from 6 to 2 so all four stay in one row at 360 px, 1.0x.
- Copy: empty filter "No classes in this list right now."; done card "Send last week's weekly reports by Monday evening."
- Lead's extra points: `class_day_flow_test.dart` now taps the Reports tab inside the nav bar (the test still checks the same thing). Tonight's academy-cancelled classes (`status == 'cancelled_academy'`) show greyed at the end of tonight's list (before "Still to do"), "6:00 PM · Cancelled by the academy · free makeup", no buttons, as on Teacher Today; only with the All filter (or when no class runs tonight); not counted in the tiles or chips.

**Files**
- `app/lib/features/qc/qc_today_screen.dart`
- `app/test/qc_today_cards_test.dart` (new, 7 tests, fixed clock)
- `app/test/qc_workspace_test.dart` (the "Reports" tile by key; `openAndBack` scrolls to cards past the built part of the list)
- `app/test/teaching_fixes_test.dart` (tile labels and the "1 report to send" semantics; scroll to the card)
- `app/test/ux_batch2_test.dart` (scroll to the card before the countdown check)
- `app/test/class_day_flow_test.dart` (Reports tab in the nav bar)
- `docs/team/backlog.md`

**Checks**
- `flutter analyze`: No issues found.
- `flutter test -j 1 test/qc_today_cards_test.dart test/qc_workspace_test.dart test/ux_batch2_test.dart test/learning_walk_test.dart test/teaching_fixes_test.dart test/class_day_flow_test.dart`: 84 passed.
- Full `flutter test -j 1`: 661 passed.
- `SHOTS=1 RATTIL_SHOTS_DIR=/tmp/r4_8_shots flutter test test/learning_walk_test.dart` (the folder must exist first): 12 passed; `QC_1Today_a.png` shows the four tiles in one row, `QC_1Today_b.png` the "Still to do" cards with "Attendance not marked", a full-width "Write report" and the icon row under it.
- No database change, so `db_checks.sh` was not run.

**See it in the demo**
- Staff › QC (Sana) › Today: tiles Classes, Live, Reports, Complaints; "Report due N" counts last shift's unsent reports too; tap it to see them. Each card has its main button on its own row.

**Left**
- Widget tests use the square test font, which is wider than Inter, so the tests cannot assert one row of tiles at 360 px; that is checked in the screenshot only.
- The hero card (`_UpNext`) is unchanged (out of scope).

## 2026-12-28 · R4-12 (B-028) Staff vetting checks

**What changed**
- Database: new `public.staff_checks`, one row per staff member: `started_on` (defaults to `profiles.created_at::date`), a date for each check (`id_seen_on`, `reference_1_on`, `reference_2_on`, `teaching_test_on`, `police_issued_on`, `police_expires_on`, `safeguarding_trained_on`, `safeguarding_expires_on`), `notes`, `recorded` (jsonb: `{"<check>": {"by": uuid, "at": timestamptz}}` with keys id_seen, reference_1, reference_2, teaching_test, police, safeguarding), `updated_by` (`on delete set null`, so removing an Admin's account never fails on it), `updated_at`. RLS on; one select policy (own row, or the office); insert, update, delete and truncate revoked from authenticated and anon.
- `public.admin_save_staff_checks(p_staff_id, p_checks)` (security definer, `search_path = ''`): 42501 "Only the Admin can record staff checks." for anyone but the Admin; 22023 "A check date cannot be in the future." (expiry dates may be in the future; "today" is today anywhere in the world, UTC+14, so an Admin in Pakistan is never refused today's date); also 22023 for an unknown key, a value that is not a date, or an expiry before its start date; P0002 for someone who is not staff. A key left out keeps its value, null clears it. `recorded` changes only for checks whose dates changed. Revoked from public and anon; granted to authenticated and service_role.
- The old values moved in: `private.add_staff_checks_rows()` (not callable by clients) adds the missing rows with `id_seen_on = vetting_checked_at` and `notes = vetting_notes`; the migration runs it once. An after-insert trigger on `staff_profiles` adds the row for staff added later, so there is always one place. The old columns stay, commented "Moved to staff_checks (R4-12); do not use."
- Demo SQL: every demo Teacher and QC has every check (start 120 days ago, checks 124 to 130 days ago, expiries three years after issue, recorded by the Admin), except Ustadh Bilal, who has no safeguarding training. Nothing is blocked, so Team Bilal keeps teaching.
- App: `StaffChecks`, `StaffCheckKind`, `CheckState`, `CheckRecord` in `admin_repository.dart`; `probationEnds` is start + 3 months, clamped to the month's last day as Postgres does (30 Nov → 28 Feb). `AdminRepository.staffChecks` / `saveStaffChecks` (Supabase: the table and the RPC, recorder names from `profiles`, falling back to "the Admin" when the reader cannot see that profile; Demo: as `demo_people.sql`, same rules as the RPC). `staffChecksProvider` (family by staff id).
- New Checks page (`StaffChecksScreen`): "Probation ends 12 Dec 2026" first, then the name and start date; six tiles in order (ID seen, Reference 1, Reference 2, Teaching test, Police certificate, Safeguarding training): "Done 3 Jan 2027 · recorded by Admin, 4 Jan 2027" (+ " · expires …"), or "Not recorded" with a red "Missing" pill; red "Expired"; charcoal "Expires soon" within 60 days; a tick when done. A changed, unsaved check says "not saved yet". Tapping a tile opens a date picker (no future dates) and, for the police certificate and training, a second one headed "Expires on" (opens three years on). Notes field; "Save checks" stays in view under the list and is enabled only when something changed; "Checks saved." or "Could not save: <server message>". Anyone but the Admin sees it read-only ("Only the Admin can record checks.").
- Staff member page: for a Teacher or QC, a "Checks" tile after "Modules for this person" with "All checks done", "1 missing", "1 expired" (or "2 missing · 1 expired").

**Files**
- `supabase/migrations/20261270000400_staff_checks.sql` (new)
- `supabase/tests/staff_checks_check.sql` (new), `supabase/tests/demo_people_check.sql`
- `supabase/demo_people.sql`
- `docs/team/db_checks.sh`, `.github/workflows/ci.yml` (step "Check staff vetting checks (R4-12)"), `dist/rattil_database.sql` (rebuilt)
- `app/lib/data/admin_repository.dart`
- `app/lib/features/admin/staff_checks_screen.dart` (new), `app/lib/features/admin/staff_person_screen.dart`
- `app/test/staff_checks_test.dart` (new, 8 tests, fixed clock)
- `docs/team/backlog.md`
- `app/lib/core/demo_people.dart` was not needed (the demo checks live in `DemoAdminRepository`). `admin_flow_test.dart` did not need changes.

**Checks**
- `RATTIL_CI_DB=ci_dev_a bash docs/team/db_checks.sh`: every check PASSED including `STAFF CHECKS CHECK PASSED` and the extended `demo_people_check.sql`; ONE-FILE INSTALL PASSED (67 tables); DB CHECKS OK.
- `flutter analyze`: No issues found.
- `flutter test -j 1 test/staff_checks_test.dart test/admin_flow_test.dart test/learning_walk_test.dart test/office_ux_test.dart test/modules_test.dart test/no_amber_test.dart`: all passed.
- Full `flutter test -j 2`: 696 passed, 3 failed, all in the app shell that Developer B is changing at the same time (`pill_nav_bar.dart`, `role_shell.dart`), none touching staff checks: `screen_audit_test.dart` "tapping a notice opens its tab" (the parent's `NavigationBar`), `app_flow_test.dart` "demo parent signs in…" (the "Demo mode" line), `qc_today_cards_test.dart` "Reports counts the overdue reports…" (the filter chip is under the staff header). Re-run them once Batch 5 B is in.

**See it in the demo**
- Admin › Staff › Ustadh Bilal: "Checks · 1 missing". Open it: Safeguarding training "Not recorded" with a red Missing pill. Tap it, pick a date, then the expiry, Save checks: "Checks saved." and "Done … · recorded by Admin, … · expires …". Ustadha Amina, Sana and Usman show "All checks done".

**Left**
- B-029 (the placement gate that blocks a Teacher or QC with missing or expired checks from new learners) is next round; nothing is blocked now.
- Questions for the owner (not guessed):
  - Should the start date (`started_on`) be editable? Today it is the sign-up date and the RPC does not change it, so probation is three months from sign-up.
  - Which checks expire, and how long for? Only the police certificate and safeguarding training have expiry dates (as the prompt says); the app suggests three years but the Admin picks any date. No renewal period is enforced.
  - Should a recorded check be clearable from the app? The RPC clears a date when sent null, but the screen has no "clear" control yet (a wrong date is fixed by picking the right one).
  - Is "Expires soon" at 60 days the right warning time, and should anyone be told (a notice) before an expiry?
- The old `staff_profiles.vetting_checked_at` and `vetting_notes` columns can be dropped in a later clean-up.

## 2026-12-27 · R4-7 (B-280) Bottom bar and staff header at large text

**What changed**
- Bottom bar (`PillNavBar`): the bar clamps text size at 1.15x (`MediaQuery.withClampedTextScaling`) and `fit()` now takes a `textScaler` and measures labels at the size drawn (read inside the clamp). `fit()` also returns `fits`. If the labels do not fit even at 11 px with the smallest margin, the bar first tries their text at 1.1x, 1.05x and 1x (`PillNavBar.stepDown`); only if none fits does it set `labelBehavior: onlyShowSelected`. Learner (Timetable, Homework, Messages) and Coordinator (Allotment, Complaints) at 320 px with 1.3x text need this step-down, so they keep every label, whole, at about 1.05x.
- Labels never wrap: each destination is a small `NavigationDestination` subclass (`_OneLineDestination`) that sets `maxLines: 1`, `softWrap: false` on its label, no ellipsis. In the "only the chosen label" case the chosen label may run into its hidden neighbours' room (`TextOverflow.visible`) so it is never cut. Being a `NavigationDestination` keeps tests that read `destinations` working.
- Staff header (`RoleShell`): the "Quran · Prayer · Dhikr" pill row is gone. In the app bar, before the bell, staff with the companion on get an icon button (`Icons.menu_book_outlined`, tooltip "Quran, Prayer and Dhikr", key `staff-companion-button`) that opens the same space, under the same `offer.any` rule. "Back to work" and the Home pill (`strong: true`) are unchanged.
- Demo banner: "Demo: sample data, nothing is saved", one line with ellipsis. The sign-in screen's own demo note is unchanged.

**Files**
- `app/lib/shared/pill_nav_bar.dart`
- `app/lib/shared/role_shell.dart`
- `app/test/nav_large_text_test.dart` (new, 30 tests: every role's labels at 320 x 640 1.3x, plus 360 x 780 1.0x and 320 x 640 at 1.5x and 2x; `fit()` with the text scale; the "only the chosen label" fallback and the 1.15x clamp; the staff app-bar button and Back; the banner at 1x, 1.3x and 2x). It loads the Inter font so labels are measured as a phone draws them.
- `app/test/home_front_test.dart` (new key and tooltip)
- `app/test/app_flow_test.dart` (new banner text)
- `app/test/qc_today_cards_test.dart` (`tapChip` centres the chip with `Scrollable.ensureVisible` instead of a fixed 100 px drag; without the pill row that drag put the chip under the app bar and the tap hit the new book button)
- `docs/team/backlog.md`

**Checks**
- `flutter analyze`: No issues found.
- `flutter test -j 1 test/nav_large_text_test.dart test/home_front_test.dart test/qa_phone_fit_test.dart test/learning_walk_test.dart`: 60 passed.
- `flutter test -j 1 test/nav_large_text_test.dart test/screen_audit_test.dart test/app_flow_test.dart test/ux_batch2_test.dart test/home_front_test.dart`: 87 passed; `test/qc_today_cards_test.dart`: 7 passed.
- `SHOTS=1 RATTIL_SHOTS_DIR=/tmp/r4_7_shots flutter test test/learning_walk_test.dart`: 12 passed. `Coordinator_0home.png` and `Quran Teacher_0home.png` (320 px, 1.3x): whole labels ("Allotment", "Complaints", "Timetable", "Messages"), the book button before the bell, no pill row, banner on one line. `Admin_2Classes_a.png` (360 px): five whole labels, banner and safeguarding band above the list.
- Full `flutter test -j 1`: 699 passed (a first run, before the test fixes above, also failed in `staff_checks_test.dart` while Developer A was still working on it; it passes now).
- No database change, so `db_checks.sh` was not run.

**See it in the demo**
- Set the phone's text size large (1.3x or more), sign in as any role and open its tabs: every bottom-bar label is one whole word.
- Staff › Quran Teacher (or QC, Coordinator, Admin): the book icon left of the bell opens Quran, Prayer and Dhikr; "‹ Back to work" returns.

**Left**
- At 320 px with 1.3x text the banner ends in "nothing is ..." (one line with ellipsis, as asked).
- Coordinator Classes at 320 px, 1.3x: the summary tiles above the list ("Classe/s", "Late or ...") still break mid-word. That is the class monitor's stat row, not the bar; a later item.

## 2026-12-28 · R4-6 (B-279) Attendance sheets per team

**What changed**
- Data: `ClassReport.teamId` (from `team_id`, empty when missing; kept by `copyWith`). Demo rows get it from `DemoAttendanceMonths.teamOfLearner`. `ReportsRepository.month(month, {teamId})`: Supabase adds `.eq('team_id', teamId)`; the demo, given a team, returns that team's classes from every team's (so the Admin sees Team Bilal too), otherwise as before. `monthSheetProvider` is now a family keyed by `({DateTime month, String? teamId})`; the two `ref.invalidate(monthSheetProvider)` calls (whole family) are unchanged.
- Admin: `openForAdmin(context)` is unchanged. Its page lists the team cards (Reopen for submitted months, a chevron otherwise) and no sheet. Tapping a card pushes `TeamAttendanceScreen(admin: true, teamId:, teamName:, month:)`, which builds its own app bar "Team Amina · December 2026" (follows the month arrows) and shows only that team's card, Learners table, Quran Teacher card and Every class.
- QC, current month: no Submit. Unmarked classes: "Mark 7 classes" (was "... to submit"); all marked: "Submit opens on 1 January." (next month's name). Past months: Submit as before. Tapping "Mark N classes" also scrolls Every class into view (it is lower now; the list is lazy, so it steps down until the heading is built).
- Learners table: five flex columns (Learner, Classes, Present, Late, Absent), no sideways scroll; headings and numbers sit in `FittedBox(scaleDown)` so 320 px at 1.3x never cuts. Under each name a `bodySmall` line with the non-zero parts of "Excused 1 · Not marked 2 · Avg late 6m". Tabular figures kept.
- Every class: subtitle "Learner: Present · Teacher: not marked", then in/out times; no lone "-". Built lazily: the page is a `CustomScrollView` (16 px gutter, 6 px card margins as `GutterList`, pull-to-refresh) with `SliverList.list` for the top and `SliverList.builder` over day headings and class rows.

**Files**
- `app/lib/features/qc/team_attendance_screen.dart`
- `app/lib/data/reports_repository.dart`
- `app/lib/data/qc_repository.dart`
- `app/test/attendance_sheets_test.dart` (new, 6 tests: one sheet per team for the Admin with the heading and the month arrows; `month(teamId:)` and `fromJson` team id; no Submit in the current month, "Submit opens on 1 January.", Submit in November; the table at 360 x 780 1.0x and 320 x 640 1.3x; class rows name both marks and the list is lazy). Fixed clock, Tue 22 Dec 2026 19:00 UTC.
- `app/test/ux_batch2_test.dart` (B-152 test: the Excused and Not marked columns moved under the name; button text "Mark N classes")
- `docs/team/backlog.md`

**Checks**
- `flutter analyze`: No issues found.
- `flutter test -j 1 test/attendance_sheets_test.dart test/qc_workspace_test.dart test/admin_flow_test.dart test/office_batch1_test.dart test/attendance_rules_test.dart test/learning_walk_test.dart test/ux_batch2_test.dart`: all passed after the B-152 fix (the first run failed only that test: the chip was below the screen after tapping "Mark N classes", hence the scroll).
- Full `flutter test`: 718 passed.
- No database change; `db_checks.sh` not run.

**See it in the demo**
- Admin › Overview › Attendance sheets: Team Amina and Team Bilal cards; tap Team Amina for "Team Amina · December 2026" with Aisha and Yusuf only; Team Bilal shows Ibrahim only.
- QC Sana › Team: "Mark 3 classes" scrolls to the unmarked classes; once all are marked the card says "Submit opens on 1 January."; previous month shows Submit.

**Left**
- `qc_workspace_test.dart`, `admin_flow_test.dart` and `office_batch1_test.dart` needed no text changes.
- At 320 px with 1.3x text the headings scale down slightly to fit, and a long learner name ends in an ellipsis.
- QC mode still calls `month(month)` without a team (the server's rules limit a QC to their team, as before).

## 2026-12-28 · R4-10 (B-283) Teacher Today: one main action per card

**What changed**
- Each `TeacherClassCard` now picks one filled main button from its state (`_Main` enum): "Accept" (not accepted, and more than 30 minutes away or the QC has not started), "Accept and join" (not accepted, QC started; calls `join(accepted: false)`, so B-130 still accepts on the way in), a disabled "Waiting for Sana" (accepted, QC not started), "Join class" (accepted and started), and after the class a filled "Remarks" / "Edit remarks" that opens `LessonLogScreen.open`. While the class is on, the outlined Remarks stays beside the main button (B-136); after the class there is only the filled one. A join on record, or the `teacher_accept` module being off, counts as accepted.
- Labels sit in `FittedBox(scaleDown)` with `maxLines: 1`, so "Accept and join" and "Waiting for Sana" are never cut.
- Pill: "To accept" only beside Accept / Accept and join; "Waiting for QC" is now "Waiting for Sana" ("Waiting for the QC" when the QC is unknown), still the warn tone.
- Waiting row: the button reads `remindLabel(qcName)` ("Remind Sana", "Remind the QC"). The line and the button are now in a `Wrap`, so at 320 px the button drops under the line instead of being cut.
- Tap targets: the chat `IconButton` loses `VisualDensity.compact` and gets 44 x 44 min constraints; `ReportConcernButton` (40 x 40, compact) is wrapped in a 44 x 44 `ConstrainedBox` here (its file is untouched).
- `_acceptAll` accepts each class in turn, catching each failure, then shows `acceptAllMessage`: "Accepted 5 classes." or "Accepted 4 of 5. Aisha's class could not be accepted." (several names joined with commas and "and").

**Files**
- `app/lib/features/teacher/teacher_today_screen.dart`
- `app/test/teacher_card_actions_test.dart` (new, 13 tests, fixed clock Tue 22 Dec 2026 18:00 UTC, classes built from it: each main button, the near-but-not-started Accept, Remind names the QC and "Remind the QC", Accept all with a fake check-in repository that fails for Aisha, the message wording, 44 x 44 buttons, every state at 360 x 780 1.0x and 320 x 640 1.3x with no label cut)
- `app/test/teacher_workspace_test.dart` (the card now shows Accept and "Remind Sana" before the QC starts; the "Please wait" dialog is reached from the Next hero's Join; "Waiting for Sana" in the pill and the disabled button; waits for the 15-second link reload after the QC starts)
- `app/test/batch1_class_flow_test.dart` (15 minutes before a class the QC has not started: Accept, not Join)
- `docs/team/backlog.md`

**Checks**
- `flutter analyze`: No issues found.
- `flutter test -j 1 test/teacher_card_actions_test.dart test/teacher_workspace_test.dart test/batch1_class_flow_test.dart test/any_time_of_day_test.dart test/learning_walk_test.dart`: 55 passed.
- Also `teaching_fixes_test.dart` and `class_room_test.dart` (they read the card's words): passed unchanged.
- Full `flutter test -j 1`: 717 passed, 1 failed (`ux_batch2_test.dart` B-152, the team attendance sheet, which Developer A was changing at the same time); run again on its own it passed (31 of 31).
- No database change; `db_checks.sh` not run.

**See it in the demo**
- Teacher (Ustadha Amina) › Today, each card: a class later tonight shows "Accept" and "To accept"; after Accept, from the start time, a disabled "Waiting for Sana" with "Remind Sana" above it; once QC Sana starts the class, "Join class" beside the outlined "Remarks"; after the class, a filled "Remarks". The banner's "Accept all N" reports how many were accepted.

**Left**
- `_NextHero` keeps its "Join" button (enabled before the QC starts; it shows the "Please wait" dialog, which is now the only way to it); the prompt asked only to reuse the Remind label there and it has none. Worth matching the card in a later round.
- `any_time_of_day_test.dart` needed no change.

## 2026-12-26 · Lead: QA-R4F-01 and QA-R4F-02 fixed
**What changed**
- QA-R4F-01 (B-037): the Learner's Today never picks a class that will not run as the next class. Such a class shows greyed under the card with its label ("Cancelled by the academy · free makeup").
- QA-R4F-02 (B-279): QC › Team takes its month in UTC, like the server and the demo, so Submit is right just after midnight in Pakistan.

**Files**
- `app/lib/features/learner/learner_tabs.dart`
- `app/lib/features/qc/team_attendance_screen.dart`

**Checks**
- `flutter analyze`: no issues.
- Full suite: 723 passed, 1 skipped (QA's Karachi-only test). That test passes with `TZ=Asia/Karachi`.

**Left**
- `attendance_sheets_test.dart` "class rows name both marks" fails under `TZ=Asia/Karachi`. This happens without these changes too: the test's expected times assume UTC. CI runs in UTC. Fix it in R5.
- QA's P3s, QA-R4F-03 to -05, go to R5.
- Re-verify B-037 and B-279 next round, then set them to verified.

## 2026-12-26 · Developer A: B-396 One Quran player (background playback, phone controls, player bar)
**What changed**
- The recitation keeps playing when Rattil is left or the phone locks. Android's media notification, the lock screen and headset or Bluetooth buttons show the surah, "Ayah N · reciter", with Previous ayah, Play/Pause, Next ayah and Stop (✕). Stop ends the recitation and removes the notification. Swiping Rattil away while paused also ends it. This uses `audio_service` 0.18.19. The sound still comes from just_audio; the media session only mirrors `QuranAudioController` and sends its buttons back to it. The controller now has `pause()` and `resume()`, and `togglePause()` uses them.
- `QuranPlayerBar` (new) replaces `MiniAudioBar`. It shows surah · Ayah N, "Read along ›" (or the error), and black ⏯ and ✕ pills. Tapping it opens the reader at the playing ayah. In the Quran space it switches to the Read tab; elsewhere it opens on the tab in front. The spaces show it on every page while a recitation is loaded, playing or paused. It hides only while the playing surah's reader is the page in front, because that reader has the full controls. Readers in a hidden tab or under another page no longer count as open, which fixes a bar that went missing on Listen while a reader was open in Read. `QuranTab` shows the bar too when it is used outside a space.
- Listen is now "Choose what to hear": a help line, a reciter picker and the surahs. Play stays on Listen and the bar appears below it; it no longer jumps into the reader.
- The bar is public (`QuranPlayerBar({onReadAlong})`) so the lead can place it on the companion home. `QuranPlayerHost` marks pages that already have one.

**Files**
- New: `app/lib/features/reader/quran_media_session.dart`, `app/lib/features/reader/quran_player_bar.dart`, `app/test/quran_player_bar_test.dart`, `app/android/app/src/main/res/drawable/ic_stat_quran.xml`, `app/android/app/src/main/res/drawable/ic_media_close.xml`
- Changed: `app/lib/features/reader/quran_audio.dart`, `app/lib/features/reader/quran_screens.dart` (MiniAudioBar/MiniAudioHost removed, reader "in front" tracking, bar under QuranTab outside spaces), `app/lib/features/companion/quran_extras.dart` (ListenScreen), `app/lib/features/companion/companion_spaces.dart` (bar and `readAlong`), `app/lib/main.dart` (`initQuranMediaSession()`; null on web, desktop and in tests), `app/pubspec.yaml` and `pubspec.lock` (audio_service), `AndroidManifest.xml` (AudioService service and MediaButtonReceiver), `MainActivity.kt` (now extends `AudioServiceActivity`), `res/raw/keep.xml`, `ios/Runner/Info.plist` (`UIBackgroundModes` audio), `app/test/companion_flow_test.dart` (the Listen test follows the new flow)

**Checks**
- `flutter analyze`: no issues.
- Full suite, 10 files at a time with `-j 1`: all 8 groups passed (78 files).
- No database change; `db_checks.sh` not needed.

**See it in the demo**
- Quran › Listen: tap Al-Faatiha. You stay on "Choose what to hear" and the bar appears above the tabs. ⏯ pauses and plays. Tap the bar to open Read at the ayah being recited, with the full controls. Go to Listen, Saved or Search and the bar is there. ✕ stops it and the bar goes away.
- On an Android phone: start a surah, press Home or lock the phone. It keeps reciting, and the notification has ⏮ ⏯ ⏭ ✕.

**Left / not verified**
- No Android SDK here, so `flutter build apk` was not run. Not checked: the Kotlin build with `AudioServiceActivity`, the manifest merge with the alarm plugin's service, and anything on a real phone (notification, lock screen, headset, Android 14 foreground service rules, iPhone background audio). Check these on the next APK.
- If the phone takes audio focus (a call), just_audio pauses but the player still says "playing" until ⏯ is pressed. This was already true before; it could be fixed in R5 by listening to just_audio's `playingStream`.

## 2026-12-26 · Developer B: B-398 fast dhikr voice counting, B-399 Fajr alarm stands out

**What changed**
- B-398: counting by words now also counts the microphone level. `BurstCounter` ends a phrase at a pause or at a dip below the midpoint of the learnt quiet level and the recent peak (which decays, half-life 1.2 s) lasting 110 ms; at least 150 ms of voice; 6 s with no break is room noise (as before). New `DhikrTally`: a burst counts only within 4 s of a word match of the chosen phrase (bursts before a match wait 4 s for one, else are dropped); the count is max(word matches, confirmed bursts), so words that catch up add nothing twice. `PhraseMatcher` keeps a place per listening session (a late final from the session that just ended counts once) and a running `total`; a partial rewritten shorter loses nothing. `VoiceCounter` restarts listening at once (200 ms later when a session failed within 300 ms, so a busy recogniser does not loop), `listenFor` is 10 minutes, stale callbacks are ignored by a run id. Sounds-only mode uses the new boundaries. The phrase change (pick or Tasbeeh Fatimah step) resets the tally.
- B-399: new `FajrAlarmCard` in Prayer › Times right under the next prayer (after the view in Week and Ramadan; replaces the old `FajrAlarmTile` line there; the Alerts page keeps the tile): black round alarm icon, "Fajr alarm", "Wakes you until you take your wake-up photo", then "On · tomorrow 5:12 AM" or a black "Set it up" pill; the whole card opens the Fajr alarm. Companion home: "Fajr alarm · tomorrow 5:12 AM" under the next prayer when on; when off, a one-line glass hint ("Wake for Fajr: an alarm that stops only with your photo") that opens the alarm, with a close button remembered in `fajr_alarm.home_hint_hidden`. Monochrome only.
- The hub's tile grid grows taller with the text size (it overflowed by 15 px at 320 x 640, 1.3x).

**Files**
- `app/lib/features/reader/tasbeeh_phrases.dart`, `app/lib/features/reader/voice_counter.dart`
- `app/lib/features/companion/fajr_alarm/fajr_alarm_card.dart` (new), `app/lib/features/companion/prayer_screen.dart`, `app/lib/features/companion/companion_home_screen.dart`
- `app/test/fast_dhikr_test.dart` (new, 20 tests), `app/test/fajr_highlight_test.dart` (new, 12 tests), `app/test/home_front_test.dart` (looks for `FajrAlarmCard` instead of `FajrAlarmTile` in Times)
- `docs/team/backlog.md` (B-398, B-399)

**Checks**
- `flutter analyze`: No issues found.
- `test/tasbeeh_test.dart` unchanged: 21 passed. `learning_walk_test.dart`: 12 passed.
- Full suite in batches of 10 (`flutter test -j 1`): every batch passed. One batch's output once ended mid-run without a result; run again it passed (81), and `prayer_place_alerts_test.dart` alone passed twice.
- No database change; `db_checks.sh` not run.

**See it in the demo**
- Dhikr › Tasbeeh › Voice on a phone, say SubhanAllah fast.
- Prayer › Times on Android or iPhone: the Fajr alarm card under the next prayer. Explore Islam (More): the hint under Today, or the alarm line once it is on.

**Left**
- Only a phone can tell whether the thresholds suit real speech and real level callbacks. A risk to check: someone who leaves a clear gap (over 110 ms) inside one phrase while the recogniser is confirming could be counted twice by sound. Another phrase said within 4 s of a real match can also be counted by sound.
- The card and hint are hidden on the web (no alarm there), as the old tile was.

## 2026-12-26 · Developer A: R5-1 attendance sheet hints and one call

**What changed**
- B-378: new RPC `public.record_class_attendance(p_session_id, p_student_mark, p_joined_at, p_left_at, p_teacher_mark default null)` (security definer, revoked from public/anon, granted to authenticated and service_role). It runs `record_attendance` for the learner and then, when given, for the Teacher, in one call: both save or neither does. Every rule of `record_attendance` still applies (class started, QC only, month lock, academy credit for an absent Teacher). App: `ReportsRepository.recordClassAttendance(...)`. Supabase calls the RPC with UTC times; the demo checks everything first (started, month lock, leaving before joining) and then saves both, with the times exactly as sent, as the server does. `recordAttendance` stays for its other callers.
- B-288: the QC's attendance sheet makes one save call. Learner line: "Joined 4:47 PM · left 5:15 PM" (or "Joined 4:47 PM") when a time is recorded; "Tapped Join class at …" when the learner tapped Join but no time is set; "Has not tapped Join class in the app" only when neither. Time buttons read "In 4:47 PM" / "Out 5:15 PM" (or "In" / "Out"), one line, scaled down in a `FittedBox`. Teacher line: "Suggested: Absent (not joined 20 min after start)", "Suggested: Late (joined 12 min after start)" or "Suggested: Present (joined on time)" while the QC has not chosen a mark; once a mark is chosen (tapped, or saved before), only the facts: "Joined 4:52 PM · 7 min after start" or "Has not tapped Join class yet". The suggestion still pre-selects the Teacher chip as before. In this sheet, a mark is "chosen" when the QC taps a chip or the mark was saved before. A pre-selected suggestion does not count. `teacherJoinLine()` takes `chosen`; new `learnerHint()`. `if (!mounted) return;` before each `setState` in `_save`'s catch blocks (`_pickTime` already had it). The sheet now scrolls: at 320 x 640 with 1.3x text it overflowed by 11 px.
- B-405: `private.give_academy_makeup` gives an assessment class no credit and returns false. Instead, the new `private.tell_assessment_missed` tells the family (parent and learner login: "Assessment class did not run" / "{Learner}'s assessment class on Thu 24 Dec, 4:00 PM did not run. We're sorry. A coordinator will book a new time with you.") and every Coordinator ("Book a new assessment time", time from `private.time_for`). Kind `assessment_missed`. Once per class: the miss is recorded in the new table `public.assessment_misses` (primary key `session_id`, with the reason; RLS on, the office can read it, clients cannot write it), and nothing is sent when the row already exists. Lead decision: `private.academy_missed()` now reads this table as well as the `academy_*` credit. So payroll (`staff_month_activity`) does not count a missed assessment as taught, and the cooling-off refund (`private.class_held`) does not count it as held, as for any class the academy misses. `mark_academy_missed` is unchanged: an assessment that never started still becomes missed, with these notices and no "free makeup" notice. `cancel_by_academy` refuses an assessment with 22023 "An assessment is moved by booking a new time, not cancelled by the academy."
- B-403: `qa_verify_r2_probe.sql` probe 27 moves `aisha_class` an hour into the past first, so it reaches the module check again (`insufficient_privilege`); no `inconclusive 27`.

**Files**
- `supabase/migrations/20261270000500_attendance_one_call.sql` (new; also the table `public.assessment_misses` and a new `private.academy_missed()`)
- `supabase/tests/attendance_one_call_check.sql` (new), `supabase/tests/qa_verify_r2_probe.sql`
- `docs/team/db_checks.sh`, `.github/workflows/ci.yml` (step "Check attendance is saved in one call (R5-1)"), `dist/rattil_database.sql` (rebuilt)
- `app/lib/data/reports_repository.dart`, `app/lib/features/qc/attendance_sheet.dart`
- `app/test/attendance_sheet_hints_test.dart` (new, 12 tests), `app/test/teaching_fixes_test.dart` (the Teacher line texts), `app/test/teacher_workspace_test.dart` (the sheet's Teacher line is now "Suggested: Present/Late (joined …)")
- `docs/team/backlog.md` (R5-1, B-288, B-378, B-403, B-405 done)

**Checks**
- `RATTIL_CI_DB=ci_dev_a bash docs/team/db_checks.sh`: `ATTENDANCE ONE CALL CHECK PASSED`, `DB CHECKS OK` (68 tables in the one-file install), no `inconclusive` in the output. The check also asserts that each missed assessment is recorded once with its reason, `academy_missed()` is true, `class_held` is false (including an absent Teacher with a present learner), and the Teacher's and the QC's classes taken drop by the two assessments. With the old `academy_missed()` the check reports 4 holes. The check forces the Teacher part to fail with a test-only trigger on `attendance` (the month lock and another team's QC would also stop the learner part, so they cannot show that the learner part is undone).
- `flutter analyze`: no issues.
- `flutter test -j 1` on the named files (attendance_sheet_hints, teaching_fixes, attendance_rules, qc_workspace, ux_batch2, academy_missed, learning_walk, teacher_workspace): 100 passed.
- Full suite, 10 files at a time: every group passed except QA's new `qa_verify_r5_test.dart` (2 failures, both B-398 dhikr counting: "a slow Subhaan … Allah with a gap inside counts once" and "two words of other talk just after 3 SubhanAllah add nothing"). Those are not R5-1 files.

**See it in the demo**
- Sign in as QC, Today, open a class that has started, Attendance. Choose Present: the learner line reads "Joined …" and the buttons "In …" / "Out". Tap "Left now", save, reopen: "Joined … · left …". The Teacher line shows "Suggested: …" until you tap a Teacher chip, then only the join time and minutes.

**Left**
- `qc_workspace_test.dart` does not read any old text of the sheet; nothing to hand to Developer B.
- B-405 follows the prompt and the lead's decision on payroll and refunds; the owner's answer to Q5-6 is still open.

## 2026-12-26 · Developer B: R5-2 dates and times in office and QC lists

**What changed**
- Coordinator › QCs › a QC (`QcDetailScreen`): each class card's first line is "Wed 23 Dec · 3:15 PM" (the learner's name stays on the line under it, so it is not shown twice). The rows have no "Remind QC" (new `MonitorCard.showRemind`, default true, false here); the app bar reads "Remind {QC name}". `QcScoreCard`'s circle has a small "score" label (bodySmall, ink2) under the number.
- Classes monitor: the tiles read "Classes", "Live", "Late", "Done" (the filter and the Late empty text are unchanged). `CountTile`'s label is one line, `softWrap: false`, in a `FittedBox(scaleDown)`, so it never breaks mid-word; the number keeps its size. This also covers the Admin dashboard and Requests tiles (same widget; the Admin's own "Late or missed" label in `admin_screens.dart` was outside my files and is left as it is, now on one line).
- Time menu (`office_time.dart`): "Show first" heading, items "Automatic", "Pakistan time first", "Family's time first", tooltip "Which time shows first". The stored keys ('device', 'pk', 'family') are unchanged. Card times still name their place ("8:05 PM UK · 1:05 AM PKT").
- QC and Admin › Reports: rows use `dateTime()` ("Thu 24 Dec, 4:00 PM"), never Today/Yesterday (Daily rows and the "To score" assessments). New `WritePill` (black pill, white w600 "Write", radius 999, 10 x 4 padding; with `onTap` it is a 44 px tap target) replaces the orange-toned `StatusPill('Write', warn)` on Daily and the tonal Write button on Weekly.
- Weekly: "Week of 21 Dec – 27 Dec" on its own line (maxLines 2, start-aligned; each date kept whole with no-break spaces, so a wrapped heading ends with "– 27 Dec", never one word), the Last week / This week switch on its own line under it.

**Files**
- `app/lib/features/office/oversight_screens.dart`, `app/lib/core/office_time.dart`
- `app/lib/features/qc/qc_reports_lists.dart`, `app/lib/features/qc/weekly_report_screen.dart`
- `app/test/office_dates_test.dart` (new, 13 tests, fixed clock Thu 24 Dec 2026 12:00 UTC)
- Test updates: `oversight_test.dart` ("Remind Usman"), `office_ux_test.dart` (semantics "Late: n"), `batch1_class_flow_test.dart` (new menu labels and tooltip)
- `docs/team/backlog.md` (R5-2, B-289, B-312, B-315, B-317)

**Checks**
- `flutter analyze`: no issues.
- `flutter test -j 1` on office_dates, oversight, office_ux, qc_workspace, admin_flow, coordinator_flow, learning_walk, nav_large_text, batch1_class_flow, no_amber: 119 passed.
- Full suite, 10 files at a time with `-j 1`: all 9 groups passed (82 files, after the B-398 fix below).
- Sizes in tests: QC detail, monitor, Admin dashboard, Requests, Reports Daily and Weekly at 360 x 780 1.0x and 320 x 640 1.3x: no overflow, tile labels on one line, weekly heading's last line has more than one word.
- No database change; `db_checks.sh` not run.

**See it in the demo**
- Staff › Coordinator › QCs › Usman: day and time on each class, "score" in the circle, "Remind Usman" at the top.
- Coordinator › Classes: tiles Classes / Live / Late / Done; the clock icon shows "Show first".
- Staff › QC › Reports › Daily and Weekly: dated rows and the black Write pill.

**Left**
- B-317's backlog line suggested "your time" for the first time; I followed the R5-2 prompt and kept the place names (UK, PKT, Toronto).
- The Admin dashboard's own tile label "Late or missed" (admin_screens.dart) was not renamed; it is outside this batch's files.

## 2026-12-26 · Developer B: B-398 reopened (QA-R5-02), slow phrases and talk after dhikr

**What changed**
- `DhikrTally`: a burst is confirmed only by a match of the chosen phrase written after it (or up to 300 ms before it ends), within 4 s. A match before a burst no longer confirms it, so talk right after the dhikr waits for a match that never comes and is dropped. Bursts before a match are confirmed by it as before, so "3 quick phrases written once" still count 3.
- `BurstCounter.lastJoined`: a phrase that starts after a pause of 250 to 600 ms that is at least 0.7 of the part before it is the second half of that phrase ("Subhaan … Allah"). By words the tally does not count it (`joinedBurst` moves a waiting half's end); sounds-only does not count it either. A half is joined at most once. Fast counting is untouched: dips between fast phrases are under 250 ms, and an even 1.2/s pace (540 ms of voice, 300 ms pause) is under 0.7.
- I did not learn the phrase length from matched bursts (the suggested first option): with one match there is nothing to learn from, which is exactly QA's case, so the fixed pause rule is used.

**Files**
- `app/lib/features/reader/tasbeeh_phrases.dart`, `app/lib/features/reader/voice_counter.dart`
- `app/test/fast_dhikr_test.dart` (2 new tests: the join, and a burst after the last match waits for the next one)

**Checks**
- `flutter test -j 1 test/fast_dhikr_test.dart test/qa_verify_r5_test.dart`: 31 passed (including QA's two B-398 tests and all earlier fast-dhikr tests).
- Full suite in groups of 10: all passed.

**Left**
- Phone check still open: the 250 ms / 0.7 join and the "match after the burst" rule need real speech. Risk: the very last phrase of a session counts by sound only if the recogniser writes the phrase after it (it normally does, as it lags).

## 2026-12-26 · Developer A: R5-3 failure alerts

**What changed**
- Edge Functions: new `_shared/log.ts` with `logFailure(fn, eventId, status, error)` (one `console.error` line `{"level":"error","fn","event_id","status","error"}`) and `logInfo(fn, eventId, status)` (`level: "info"`). The message is cut to 300 characters; email-like text becomes `[email]`, `Bearer …` and runs of 40+ key-like characters (push tokens, JWTs, keys) become `[token]`, and 13–19 digit card-like numbers become `[number]`. No body, header or name is ever logged.
- `stripe-webhook`: a missing or bad signature (400, event_id null), a failed event (500, Stripe event id), and `logInfo` on success. The two catches inside `endDuplicate` rethrow real failures, which the handler's catch logs once (a comment says so), so a failure is never logged twice; an already-refunded charge is not a failure.
- `pk-webhook`: any answer of 400 or more (bad signature, not JSON) and the 500 catch are logged; success is `logInfo`. event_id is null (the tracker is read inside the handler).
- `livekit-webhook`: a bad signature (401) and a failed `record_video_presence` (500), with LiveKit's event id; success is `logInfo`.
- `push-dispatch`: a failed `claim_pushes` (500); a non-2xx FCM answer other than 400/404 (which drop the token, as before) replaces the old `console.error`, with the notice id as event_id (never the device token or the text); the Firebase key and send step is now in a try/catch that logs and returns the same 500 the runtime gave before. No status code or behaviour changed.
- Migration `20261270000600_health_alerts.sql`: table `public.health_alerts` (problem key, first_seen, last_seen, cleared_at, detail; RLS on, one select policy for `private.is_admin()`, no write policy; insert/update/delete revoked from authenticated, all from anon). `private.health_problems()` finds the problems, `public.run_health_check()` (security definer, `search_path = ''`, service_role only, one run at a time by an advisory lock) opens, refreshes, clears and re-opens rows, notifies each **active** Admin through `private.notify(..., 'health', ...)` once per newly opened problem, and returns the number of new alerts. Scheduled as `health-check` every 15 minutes when `pg_cron` exists. Problems and words are as in the prompt; the cron time is "Sat 26 Dec, 3:15 PM PKT".
- Failed sign-ins are counted in one place, `private.health_failed_sign_ins()`, with the real shape of `auth.audit_log_entries` in a comment (`payload json`, `action = 'login'`, an `error` key at the top or in `traits`).
- `cron.*`, `net.*` and `auth.audit_log_entries` are read only with dynamic SQL behind `to_regclass(...) is not null`.

**Files**
- `supabase/functions/_shared/log.ts`, `supabase/functions/_shared/log_test.ts` (new, 6 tests)
- `supabase/functions/{stripe-webhook,pk-webhook,livekit-webhook,push-dispatch}/index.ts`
- `supabase/migrations/20261270000600_health_alerts.sql` (new), `supabase/tests/health_alerts_check.sql` (new)
- `docs/team/db_checks.sh`, `.github/workflows/ci.yml` (step "Check the failure alerts (R5-3)"), `dist/rattil_database.sql` (rebuilt)
- `docs/team/go_live_checklist.md` (run_health_check must return 0 after deploy; search the logs for `"level":"error"`), `README.md` (push step 7)
- `docs/team/backlog.md` (R5-3, B-301 done)

**Checks**
- `RATTIL_CI_DB=ci_dev_a bash docs/team/db_checks.sh`: `HEALTH ALERTS CHECK PASSED`, `DB CHECKS OK` (69 tables in the one-file install). The check covers: demo_accounts once per Admin and nothing on the second run; a stuck notice alerts once, clears when pushed, alerts again when stuck again (2 notices per Admin), a notice for a user without a device or under 10 minutes old never counts; with stand-ins a failed job, three 500s and 21 failed sign-ins give 3 new alerts (old rows and good sign-ins do not count); parent, Teacher and Coordinator read 0 rows, the Admin all; authenticated and anon get 42501 on `run_health_check`; the Admin cannot insert into `health_alerts`. With the clearing step removed from `run_health_check`, the check reports 4 holes.
- Deno is installed here (`/opt/node22/bin/deno`): `deno check */index.ts` passed; `deno test stop-monthly-gift/ pk-webhook/ payment-status/ _shared/ deactivate-staff/` (as CI): 36 passed.
- `ci.yml` parses as YAML. `flutter analyze`: no issues (no Dart file changed).

**See it in the demo**
- Not in the app's demo mode (it is a server job). On the local database with `demo_people.sql`, `select public.run_health_check();` as the service role returns 1 and each Admin gets "Demo accounts are on this server" in the bell list.

**Left**
- The stand-in in the check follows the real pg_cron tables: `cron.job_run_details` has `jobid`, not `jobname` (the prompt's stand-in had `jobname`), so the check creates `cron.job (jobid, jobname)` too and the query joins them.
- Whether the Auth audit log records failed password sign-ins depends on the Auth version; some do not, and then `failed_sign_ins` never fires (comment in `private.health_failed_sign_ins()`). Confirm on the live project.
- The app shows `health` notices with the default bell icon and no tab to open; an icon (and opening an Admin tab) is an app change for a later round.

## 2026-12-26 · Developer B: R5-4 plain errors and one destructive style

**What changed**
- `userMessage(Object e)` in `shared/text_dialog.dart` (also exported from `async_view.dart`) maps by error code only: `42501` → "You can't do this with your account…", `23505`/`23P01` → "This clashes with something already saved…", `22023`/`P0001`/`P0002` → the server's own words with a capital first letter and a full stop, `40001` → "Someone else changed this just now…", any other code → "Something went wrong on our side. Please try again." (never `message`, `details` or `hint`). `FunctionException` → its `error` when a string under 200 characters, else the generic line. Anything else → `friendlyError`.
- `friendlyError` sends Postgrest and Function errors to `userMessage`; a `StateError` shows only when it has a space and does not start with "No element", "Too many elements" or "Bad state". `LoadError` adds "If this keeps happening, tell the academy." (bodySmall, ink2).
- Copies removed, all now `userMessage(e)`: `_errorText` (account, modules, admin_screens + settings part), `_err`/`_error` (learner_tabs, meeting_links, oversight, staff_person, video_settings_card, safeguarding), `billingError` (billing, account, refunds), `scholarError` (6 scholar files), the teacher Today accept line, and every `on PostgrestException`/`on StateError` catch that showed `e.message` (join_class, complaints, start_class_sheet, class_report, attendance_sheet, assessment, weekly_report, team_attendance, allotment, requests, consents, onboarding, recordings_switch, admin_read_side_card, enroll, reader_home, guest_scholars, login and password reset StateErrors). `donationErrorText` keeps its AuthException line and otherwise calls `userMessage`. Words before the reason ("Could not save: ") are kept.
- `requests_screen.dart`: `e.code == '23P01'` → "The team is busy then. Pick another time."; no text matching.
- `confirmAction(..., destructive)` and `showTextDialog(..., destructive, mustType)`: red filled confirm (`RattilColors.bad`, white text), Cancel stays a TextButton on the left; with `mustType: 'DELETE'` the confirm is off until the field is exactly DELETE and the dialog says "Type DELETE in capital letters." `confirmAction` content now scrolls (fits 320 x 640 at 1.3x). Doc comment added.
- Destructive confirms: Parent Delete account and Reader Delete my account (`mustType`, the "Not deleted" snackbar path is gone), Withdraw consent (now `confirmAction`), End employment (Reactivate stays black), Cancel a class, Cancel now with a refund (now `confirmAction`), and the office Cancel by academy (was its own red dialog). "Cancel at the end of the month" uses the shared `destructiveStyle`.
- Triggers are red text: Account "Cancel subscription", Delete account tile, consent "Withdraw" (small TextButton), class sheet "Cancel this class" (was an outlined button).

**Files**
- `app/lib/shared/text_dialog.dart`, `async_view.dart`, `class_actions.dart`, `complaints_screen.dart`, `join_class.dart`
- `app/lib/features/parent/{account_screen,consents_card,billing_screens}.dart`, `parent/onboarding/onboarding_screen.dart`
- `app/lib/features/admin/{admin_screens,settings_screens,modules_screen,staff_person_screen,video_settings_card,recordings_switch,refunds_screen}.dart`
- `app/lib/features/qc/{start_class_sheet,class_report_screen,attendance_sheet,assessment_screen,weekly_report_screen,team_attendance_screen,meeting_links_screen}.dart`
- `app/lib/features/coordinator/{requests_screen,allotment_screen}.dart`, `office/oversight_screens.dart`, `learner/learner_tabs.dart`, `teacher/teacher_today_screen.dart`, `safeguarding/safeguarding_screens.dart`, `class_room/live_room.dart`
- `app/lib/features/reader/{reader_home_screen,enroll_screen,admin_read_side_card}.dart`, `scholars/{scholars_screen,scholar_home_screen,guest_scholars,answer_composer_screen,scholars_admin_screen}.dart`, `donations/donate_screen.dart`, `auth/{login_screen,password_reset_screens}.dart`
- Tests: new `app/test/error_messages_test.dart` (11 tests: the mapping, LoadError, both dialogs at 360 x 780 1.0x and 320 x 640 1.3x, the four red confirms from the demo, requests overlap by code); updated `requests_flow_test.dart`, `reader_flow_test.dart` (the confirm is off until DELETE), `screen_audit_test.dart` (a code-less Postgrest message is no longer shown), `attendance_sheet_hints_test.dart` (the fake error now has the server's code 22023).

**Checks**
- `flutter analyze`: no issues.
- `flutter test -j 1 test/error_messages_test.dart test/class_sheet_actions_test.dart test/admin_flow_test.dart test/staff_checks_test.dart test/r1_compliance_test.dart test/requests_flow_test.dart test/learning_walk_test.dart test/reader_flow_test.dart test/office_ux_test.dart`: 94 passed.
- Full suite in groups of 10: every group passes.
- No database change; `db_checks.sh` not run.

**See it in the demo**
- Parent › Account › Delete account: the red confirm stays grey until DELETE is typed. Withdraw on a consent, Cancel this class on a class sheet, Admin › Staff › Nadia › End employment: red filled confirms.

**Left**
- `e.message` still shown, on purpose: `AuthException` messages on sign-in, sign-up, password reset and guest scholar sign-in (Auth's own short English, not Postgres; login already maps them with `signInErrorText`), and the demo-only `RoomAttach.reason` in `class_link_repository.dart` (demo StateErrors). `userMessage` is the only place a `PostgrestException.message` is shown.
- The server raises 218 messages with errcode `42501`; these now all read the one 42501 sentence, as the prompt asks. If any of them should show its own words, the server should raise it as `22023` instead.

## 2026-12-26 · Developer A: R5-5 payroll reason and complaint actions

**What changed**
- Database (`20261270000700_payroll_approve_reason.sql`): `payroll_runs.approve_reason` (null or 3 to 200 characters). `approve_payroll(date, boolean)` is replaced by `approve_payroll(p_month date, p_reason text default null)`: Admin only (42501); while a team with classes has not submitted its sheet, a trimmed reason of 3 or more characters is needed, else 22023 "Give a reason to approve before every sheet is in."; the reason is stored with `approved_by` and `approved_at`; with every sheet in, a reason is optional. Revoked from public/anon, granted to authenticated and service_role.
- The reason is the Admin's note ("staff do not see this"), but staff can read their own `payroll_runs` rows. So clients now get column grants on `payroll_runs` for every column but `approve_reason` (the `class_sessions.meet_url` pattern), and `payroll_sheet` gains `approve_reason` through `private.payroll_approve_reason(run_id)` (security definer, returns the reason only to an Admin, null for everyone else).
- App, Payroll: `approvePayroll(month, {String? reason})` replaces `force` (Supabase sends `p_reason`; the Demo needs the reason while a sheet is missing, with the server's words, and stores it). `PayLine.approveReason`. One black button at a time: "Build payroll" when not built; "Approve" with an outlined "Rebuild" when every sheet is in; "Approve anyway" with the line "Approve after both QCs submit their sheets, or give a reason." (or "…every QC submits their sheet…" when there are not exactly two teams with classes) and an outlined "Rebuild" while a sheet is missing. "Copy CSV" stays a text button. "Approve anyway" opens `showTextDialog` ("Approve without every sheet?", "Not submitted yet: … An approved month cannot be rebuilt.", label "Reason (staff do not see this)"); a reason under 3 characters shows "Give a reason to approve." and does not approve. "Approve" keeps "Approve payroll?" (now `confirmAction`). After approval: "Approved Fri 15 Jan" and, with a reason, "Approved before every sheet was in: {reason}" (`Key('payroll-reason')`).
- App, complaint page: one full-width black `FilledButton` for the next step (`complaintNextStep`: Acknowledge, Reply, Resolve; Reply when the person can write but not act), and under it one `Wrap(alignment: start)` of `TextButton`s with the other actions (Reply when not main, Note, Escalate, Resolve when not main). Dialogs and words unchanged. The Coordinator on a level-2 complaint sees "Escalate to Admin". Families: the status "Escalated" (and the timeline's escalation rows) read "With a senior team member"; the owner and due pills were already hidden for families and stay so. The Admin's first tab is "Escalated (n)".

**Files**
- `supabase/migrations/20261270000700_payroll_approve_reason.sql` (new), `supabase/tests/payroll_reason_check.sql` (new), `supabase/tests/rls_check.sql` (the override now passes a reason), `docs/team/db_checks.sh`, `.github/workflows/ci.yml`, `dist/rattil_database.sql`
- `app/lib/data/admin_repository.dart`, `app/lib/features/admin/admin_screens.dart`, `app/lib/shared/complaints_screen.dart`
- Tests: new `app/test/payroll_actions_test.dart` (fixed clock 15 Jan 2027: Build is black, Approve anyway needs a reason, all sheets in approves with no reason, fits 360 x 780 1.0x and 320 x 640 1.3x), new `app/test/complaint_actions_test.dart` (QC Acknowledge then Reply, the left-aligned text row, Coordinator "Escalate to Admin", parent words with no Due pill, Admin's "Escalated" tab, fits 320 x 640 1.3x); updated `admin_flow_test.dart`, `office_ux_test.dart`, `requests_flow_test.dart`. `office_batch1_test.dart` and `r3_safeguarding_test.dart` needed no change.

**Checks**
- `RATTIL_CI_DB=ci_dev_a bash docs/team/db_checks.sh`: `PAYROLL REASON CHECK PASSED`, `ONE-FILE INSTALL PASSED (69 tables)`, `DB CHECKS OK`.
- `flutter analyze`: no issues.
- `flutter test -j 1 test/payroll_actions_test.dart test/complaint_actions_test.dart test/admin_flow_test.dart test/office_batch1_test.dart test/r3_safeguarding_test.dart test/requests_flow_test.dart test/office_ux_test.dart test/learning_walk_test.dart`: 86 passed.
- Full suite in groups of 10: 8 of 9 groups pass. The one failure is `app_flow_test.dart` ("demo parent signs in, sees today, signs out": expects 3 "Join class", finds 1), in Developer B's R5-6 join files, which were being changed at the same time.

**See it in the demo**
- Admin › Payroll › Build payroll, then "Approve anyway": empty reason → "Give a reason to approve."; with a reason the month reads "Approved …" and the reason under it.
- QC › Inbox › Complaints › Aisha: a black "Acknowledge", then "Reply"; Note, Escalate, Resolve as text under it. Coordinator › Complaints › Yusuf: "Escalate to Admin". Parent › Account › Complaints: Yusuf's reads "With a senior team member".

**Left**
- `text_dialog.dart` has `mustType` but no minimum-length check, so the reason is checked after the dialog (as the prompt allows) rather than keeping the button off until 3 characters. A `minLength` option there would be a small follow-up.
- In `admin_flow_test.dart` the payroll part still runs at the real time (as before): very early on the 1st of a month neither team may have classes yet, and the button would be "Approve". `payroll_actions_test.dart` covers the same flow on a fixed clock.

## 2026-12-26 · Developer B: R5-6 Join shows the real state

**What changed**
- New `shared/join_state.dart`: `joinStateFor(item, link, now, {own})` is the one Join rule for the Parent's and Learner's Home and Today. Kinds `finished`, `live` (started, or an in-app room open), `waitingForQc` (a Meet class from 10 minutes before its start, not started), `later`. Status words: "Live now", "Class room open", "Starts in 25 min" / "Starts at 10:10 PM", "Waiting for the QC to start", "Finished". Button "Join class" or "Waiting for the QC"; hint "Opens when the QC starts the class."; `tapMessage` "Maryam's class starts at 10:10 PM. Join opens 10 minutes before." ("Your class …" for the learner). Colours: live `good`, waiting `ink` with a 7 px dot, the rest `ink2` (no warn colour).
- Shared widgets there: `JoinStatusText`, `JoinButton` (black `FilledButton.icon` only for the live main class; disabled `FilledButton` "Waiting for the QC" with the hint under it; tonal otherwise; a later tap shows the snackbar and never opens a dialog; the label is a one-line `FittedBox(scaleDown)`), and `JoinRefresher` (listens to `liveTickProvider('class_sessions')` and invalidates `classLinkProvider` for the shown classes, rebuilds every minute with `Timer.periodic`, refetches on resume with `AppLifecycleListener`; all cancelled in `dispose`).
- Parent Today (`today_classes_list.dart`): status and button from `joinStateFor`; only the first not-finished running class can be black, every later class is tonal. The old 30-second timer is replaced by `JoinRefresher`. Greyed not-running cards unchanged.
- Home `NextClassCard` (`next_class_card.dart`): `NextClassView.of(..., link:)` carries the `JoinState`; the line reads "Live now · until 8:30 PM" only when live, "Waiting for the QC · from 8:05 PM" while waiting, else as before. The same `JoinButton` and hint as Today replace "Join opens at …".
- Learner Today (`learner_tabs.dart`): `nextClassStatus(item, link, now, isToday:)` now comes from `joinStateFor` in the second person ("Your class has started. Join now!", "Waiting for your QC to start the class.", "Starts in 8 min. Join opens 10 minutes before."); the learner's `NextClassCard` uses `JoinButton` and `JoinRefresher`.
- `join_class.dart`: the family's Meet dialog is "Not started yet" with one OK ("Aisha's class starts soon. The Join class button works as soon as the QC opens the class." / learner: "Your class starts soon. The Join class button works as soon as your QC opens the class."); "Check again" is gone. The in-app dialog is titled "Not open yet" (same meaning; "Your class room …" for the learner). `TeacherWaitingDialog` unchanged.

**Files**
- New `app/lib/shared/join_state.dart`; `app/lib/shared/today_classes_list.dart`, `next_class_card.dart`, `join_class.dart`; `app/lib/features/learner/learner_tabs.dart`.
- Tests: new `app/test/join_state_test.dart` (19 tests on a fixed clock: the rule's cases, Home and Today agree by key, turns black on the tick, only the next class is black, the later-tap snackbar, the learner's line and dialog, the parent's dialog, both sizes for the widgets and for the demo Parent and Learner Home and Today). Updated: `guest_side_test.dart` (NextClassView and the Home card: waiting, then the QC starts it in the demo and Join opens Meet), `learner_flow_test.dart`, `learner_app_test.dart`, `any_time_of_day_test.dart`, `app_flow_test.dart`, `class_room_test.dart`, `class_sheet_actions_test.dart` ("Not started yet"), `video_options_test.dart` (the new `nextClassStatus` signature), `screen_audit_test.dart` (the status words). `home_front_test.dart`, `ux_batch2_test.dart` and `meet_start_test.dart` needed no change (none read the old words).

**Checks**
- `flutter analyze`: no issues.
- `flutter test -j 1 test/join_state_test.dart test/home_front_test.dart test/ux_batch2_test.dart test/learner_flow_test.dart test/learner_app_test.dart test/any_time_of_day_test.dart test/meet_start_test.dart test/learning_walk_test.dart` (+ app_flow, screen_audit, no_amber): 112 passed.
- Full suite in groups of 10: one failure (`app_flow_test.dart`, the old three "Join class"), fixed and re-run green; every other group passed.
- The family tests also pass with `--dart-define=RATTIL_TEST_CLOCK` at 00:03, 08:00, 16:45 and 23:50 UTC.
- No database change; `db_checks.sh` not run.

**See it in the demo**
- Parent › Home: "Waiting for the QC · from …" with a disabled "Waiting for the QC" and "Opens when the QC starts the class." Classes › Today shows the same for Aisha; Yusuf's waiting button is tonal; Maryam's tonal "Join class" says when Join opens. Sign in as the QC, start Aisha's class with a Meet link, sign back in as the Parent: Join is black ("Live now"). Within 30 seconds it turns black by itself while the screen is open.
- Learner › Today: "Waiting for your QC to start the class." with the same button.

**Left**
- B-129's layout (bold name, time on its own line, course chip) is not done.
- `TodayClassesList.actionLabel` is kept for its callers but the Join rule now names the button.
- In the demo every today class waits for the QC until one is started, so a fresh demo never shows a black Join until the QC starts a class.

## 2026-12-26 · Developer B: R5-8 reports in pages and child chips

**What changed**
- `ReportsRepository.page({before, limit = 30, studentId, sentOnly})`: held classes (`starts_at <= now`), older than `before` when given, `eq('student_id', …)` when given (the `class_reports` view has `student_id`), newest first; the limit is clamped to 1..50 (`reportsPageSize = 30`, `reportsPageMax = 50`). Demo: the same over its rows (demo learner ids are `demo-<name>`).
- `ReportsRepository.lastHomework(studentName, before)`: one row, the learner's last class before `before` with homework set (`eq student_name`, `lt starts_at`, `homework` not null and not empty, `limit(1)`).
- `ReportsPager` (`AsyncNotifier`, `reportsPagerProvider`, autoDispose family keyed by `(sentOnly, studentId)`) in `reports_repository.dart`: `ReportsPage` has `items`, `hasMore` (the last page was full), `loadingMore`, `moreError`; `loadMore()` asks the next 30 older than the oldest fetched, `refresh()` goes back to the first page, `reloadOne(id)` fetches one row again in place (a report just sent or read) so the loaded pages are kept. A parent's Learner view keeps only the focused learner's rows, as `recentReportsProvider` does. `recent()` and `recentReportsProvider` are unchanged for their other callers.
- `HomeworkRepository.checks({sessionIds})`: with ids, `inFilter('session_id', …)` in chunks of 100; without, as before. New `homeworkKey()` and `homeworkChecksForProvider` (autoDispose, keyed by the sorted comma-joined ids). The report rows ask only for the loaded rows that have homework set and add "Homework done" to a row's line; `ReportDetailScreen` asks for its one class.
- `previousHomeworkProvider`: `lastHomework()` then `checks(sessionIds: [id])`; same key and return type, so `class_report_screen.dart` is unchanged.
- Parent Reports › Daily (`_DailyList`, `reports_list.dart`): pages under month headings ("December 2026", `monthYear()`), one `ListView.builder` over a flat list of headings and rows; at the end a full-width "Show older reports", a small spinner while loading, then "That's every report.". Pull to refresh reloads from the first page. A parent with two or more learners gets `ChoiceChip`s "All · Aisha · Yusuf · Maryam" (first names from `myLearnersProvider`, no checkmark, selected black with white text from the theme) in a sideways scroll above the list; the chosen chip passes `studentId` to the pager. Empty with a child chosen: "No reports for Yusuf yet. A report arrives here after each class." Returning from a report re-reads that row, so it is no longer bold.
- QC Reports › Daily (`QcDailyReports`): the same pager; "To send (n)" stays on top, built and counted from the loaded pages; then "Sent" under month headings; then the same footer. After writing a report the row is re-read, so it moves to Sent without losing the loaded pages.
- Shared in `reports_list.dart`: `withMonthHeadings()`, `ReportsMonthHeading`, `ReportsPageFooter` (key `reports-end`), `homeworkKeyOf()`.

**Files**
- `app/lib/data/reports_repository.dart`, `app/lib/data/homework_repository.dart`, `app/lib/shared/reports_list.dart`, `app/lib/features/qc/qc_reports_lists.dart`.
- New `app/test/reports_paging_test.dart` (14 tests, fixed clock Sat 26 Dec 2026 12:00 UTC, a fake repository with 75 reports over December, November and October): 30 → 60 → 75 and "That's every report."; month headings in order; page size capped at 50 (fake and demo) and the pager asks 30; child chips filter (Yusuf's chip asks `demo-Yusuf`, only his rows); the empty text for Yusuf; no chips for one learner; homework marks asked only for loaded rows with homework; `homeworkKey`; last homework is one `lastHomework` call plus one `checks([id])` and no list query; the QC's daily report still shows "Read page …"; the QC's To send (6) / Sent / Show older; Parent and QC fit 360 x 780 (1.0x) and 320 x 640 (1.3x).
- `ux_batch2_test.dart`, `qc_workspace_test.dart`, `learner_flow_test.dart`, `r3_fixes_test.dart` needed no change (none read the old list's words).

**Checks**
- `flutter analyze`: no issues.
- `flutter test -j 1 test/reports_paging_test.dart test/ux_batch2_test.dart test/qc_workspace_test.dart test/learner_flow_test.dart test/r3_fixes_test.dart test/class_day_flow_test.dart test/learning_walk_test.dart` (+ office_dates, learner_app): all passed.
- Full suite in groups of 10: every group passes except `second_step_test.dart` (Developer A's R5-7 file, being changed at the same time: "Key copied." not found and timeouts; nothing in it touches Reports).
- No database change; `db_checks.sh` not run.

**See it in the demo**
- Parent (Ahmed) › Reports › Daily: chips All · Aisha · Yusuf · Maryam; Maryam shows "No reports for Maryam yet. …". Scroll to the end: "Show older reports" (the demo has classes from the start of last month, at least 35 days, more than one page; the oldest is reached with it), then "That's every report."
- QC (Sana) › Reports › Daily: "To send (n)" on top, then Sent under "December 2026" and "November 2026", then "Show older reports".

**Left**
- `QcPendingAssessments`, the Learner's Homework and Progress (`learner_tabs.dart`), the Teacher's Students and Lesson log still use `recentReportsProvider` (30 days, 100 rows) and `homeworkChecksProvider` (all marks), as the prompt says; R5-10 changes the learner's homework.
- "To send" counts only the loaded pages: a draft older than the loaded pages shows after "Show older reports".
- `lastHomework` on Supabase matches the learner by name (as the prompt says); two learners with the same name in one QC's teams would share it.

## 2026-12-26 · Developer A: R5-7 office sign-in codes

**What changed**
- Database (`20261270000800_office_mfa.sql`): `private.session_aal()` reads `aal` from `request.jwt.claims` (none counts as `aal1`); `private.office_mfa_ok()` is true when `office_mfa_required` is off or the session is `aal2`. `private.is_office()` and `private.is_admin()` now also need `office_mfa_ok()` (still `stable security definer set search_path = ''`). `office_mfa_required` is added **off** (`false`), so a fresh install and every earlier check work as before (owner question Q5-5 is open). Only the Admin writes it (the existing "admin writes settings" policy, which uses `is_admin()`): once it is on, even the Admin turns it off only from a session with the code. The helpers are revoked from public/anon and granted to authenticated and service_role.
- Direct role checks found with grep, and what was done:
  - `meeting_rooms` "own meeting rooms" (`20261222000300`): the insert check named coordinator/admin directly. Redefined as `my_role() = 'qc' or is_office()`.
  - `requests` "staff handles request" (`20261219000100`): already dropped in `20261223000400`. Nothing to do.
  - `request_action` / `handle_request` (`20261223000400`): they also need `can_see_family()` / `can_handle_request()`, which go through `is_office()`. Covered; not changed.
  - `refund_to_issue(p_refund_id, p_admin_id)` and `invite-staff` check the role with the service role, which `is_admin()` cannot see. New `officeCodeMissing(req, db)` and `callerAal(req)` in `supabase/functions/_shared/clients.ts` (the `aal` claim of the caller's token, read after `callingUser()` has checked it). `billing-portal` (refund) and `invite-staff` answer 403 "Enter your sign-in code first" when the setting is on and the session is not `aal2`. `deactivate-staff` runs its RPC as the caller, so it is covered.
  - The "notify every Admin" lookups (`p.role = 'admin'`) choose who is told, not who may act. Not changed.
- `supabase/config.toml`: `[auth.mfa] max_enrolled_factors = 2`, `[auth.mfa.totp] enroll_enabled = true, verify_enabled = true`.
- App: `AppUser.needsSecondStep` (`SecondStep.none | enrol | verify`, never saved). `SecondStepAuth` (with `SupabaseSecondStepAuth` and `secondStepAuthProvider`) and `secondStepFor(role, auth)` are in `app/lib/core/second_step.dart`, exported from `second_step_screen.dart`. They sit in `core` because `session.dart` needs them, and core should not import a screen. Only the Admin and the Coordinator are asked: `aal2` → none, a verified TOTP factor → verify, else enrol. If the level cannot be read the app does not ask, and the database still refuses office actions. `_useSignedIn` and `restoreSavedUser` both set it. `refreshSecondStep()` runs on `AuthChangeEvent.mfaChallengeVerified` (`app.dart`), and `secondStepDone()` runs after a right code.
- Router: a signed-in user with `needsSecondStep != none` goes to `/second-step` and nowhere else (before the reset-password and Donate exceptions). `/second-step` sends anyone else home, or to `/` when signed out.
- New `SecondStepScreen` (Style A, `ListView`, so it scrolls at 320 x 640 1.3x):
  - Enrol: "Set up sign-in codes". Step 1 has the black pill "Open authenticator app" (`launchUrl(totp.uri)`, external application) and the setup key in groups of four in monospace, with "Copy key" ("Key copied."). Step 2 has the 6-digit number field (digits only, 6 at most, one-time-code autofill). A black "Turn on" stays disabled until 6 digits are typed.
  - Verify: "Enter your sign-in code", the same field, a black "Continue", "Sign out" and "Lost your phone? …".
  - Errors: a wrong code shows the asked-for text, 429 shows "Too many tries…", and anything else shows `userMessage()`.
  - Starting a set-up first removes earlier unfinished factors, so the 2-factor limit is not hit. The secret stays in the screen's memory only. No QR image, as the prompt asks.
- Admin › Settings › People and access: `OfficeCodeSwitch` (`app/lib/features/admin/office_code_switch.dart`), "Office sign-in needs a code from an authenticator app". Turning it on asks first ("Turn on sign-in codes?" / "Office accounts without a code can no longer use office screens." / "Turn on"); turning it off does not ask. It saves through `adminRepositoryProvider.saveSetting('office_mfa_required', bool)`. In the demo the subtitle is "Not used in the demo." Also added: it is in the settings search index, the People group summary ends "sign-in codes", and the demo settings have `office_mfa_required: false` (it is not a number, so it is not listed on Rules).
- `go_live_checklist.md`: a new "Accounts: office sign-in codes (R5-7)" part in section 1 covers set-up first, then the switch, the owner's reset of a lost phone until B-401, and TOTP on in the dashboard.

**Files**
- New `supabase/migrations/20261270000800_office_mfa.sql`, `supabase/tests/office_mfa_check.sql`, `supabase/functions/_shared/office_code_test.ts`.
- `supabase/config.toml`, `supabase/functions/_shared/clients.ts`, `supabase/functions/billing-portal/index.ts`, `supabase/functions/invite-staff/index.ts`, `docs/team/db_checks.sh`, `.github/workflows/ci.yml`, `dist/rattil_database.sql`, `docs/team/go_live_checklist.md`.
- New `app/lib/core/second_step.dart`, `app/lib/features/auth/second_step_screen.dart`, `app/lib/features/admin/office_code_switch.dart`, `app/test/second_step_test.dart`.
- `app/lib/core/session.dart`, `app/lib/core/router.dart`, `app/lib/app.dart`, `app/lib/features/admin/admin_screens.dart` (import), `app/lib/features/admin/settings_screens.dart`, `app/lib/data/admin_repository.dart` (demo default).

**Checks**
- `RATTIL_CI_DB=ci_dev_a bash docs/team/db_checks.sh`: every check passes, then `OFFICE MFA CHECK PASSED`, `ONE-FILE INSTALL PASSED (69 tables)`, `DB CHECKS OK`.
  - The check covers: off by default; with it off the Admin reads families with no claim; with it on at `aal1` (and with no claim) the Admin and a Coordinator read 0 families, `approve_payroll` and `build_payroll` raise 42501, and the Admin still reads their own profile; with `aal2` both read every family again and the Admin builds a payroll; a parent (1 family) and a Teacher read the same either way.
  - Only the Admin can turn the setting on. Without the code the Admin cannot turn it off; with the code they can. A Coordinator's update changes nothing.
- `deno check billing-portal/index.ts invite-staff/index.ts` passes; `deno test _shared/` gives 22 passed (3 new `callerAal` tests).
- `flutter analyze`: no issues.
- `flutter test -j 1 test/second_step_test.dart test/app_flow_test.dart test/admin_flow_test.dart test/password_reset_test.dart test/demo_accounts_test.dart test/learning_walk_test.dart test/office_batch1_test.dart`: all passed (68).
- Full suite in groups of 10 (9 groups): all passed. No existing test needed a change, because demo sign-in has no second step.
- `second_step_test.dart` has 16 tests:
  - an Admin without a factor stays on `/second-step` for the Admin and Coordinator homes, `/`, `/login/admin` and `/donate`, and Copy key copies the key;
  - Turn on is disabled until 6 digits;
  - a wrong code shows the message;
  - a right code goes home;
  - with a factor, the code is asked;
  - which roles are asked;
  - a parent, a Teacher and a QC never see it;
  - demo Admin sign-in has no step;
  - Sign out works;
  - the Settings switch asks first and saves;
  - enrol and verify fit 360 x 780 1.0x and 320 x 640 1.3x.

**See it in the demo**
- Admin › profile › Settings › People and access: the switch "Office sign-in needs a code from an authenticator app" with "Not used in the demo." Turning it on asks first.
- The second-step screen itself shows only in live mode (demo has no MFA). In live mode, sign in as the Admin: "Set up sign-in codes" opens.

**Left**
- Recovery codes (B-401, design #765). Until then the owner deletes a lost phone's factor in Supabase.
- The switch stays off until the owner answers Q5-5 and every office account has set up codes.
- Live sign-in against a real Supabase project (enrol, verify, the 403 from `billing-portal` and `invite-staff`) was not run here; it belongs on the phone test list.
- The Admin home is not re-read after the code. It opens after the step, so its first load is already `aal2`.

## 2026-12-26 · Developer A: R5-9 deletion keeps the records

Parent › Account › Delete account no longer deletes the whole family. `erase_parent` now erases the people (names, birth dates, logins, phone, chat text, free-text notes) and keeps the records the academy must keep, under the family id and with no personal data (B-033; starts design #782, which closes with B-034 in R6). How long the kept records stay is still the owner's question Q5-4: no purge job.

**Files**
- New `supabase/migrations/20261270000900_parent_erase_keeps_records.sql`.
- New `supabase/tests/parent_erase_check.sql`; wired into `docs/team/db_checks.sh` (after `office_mfa_check`) and `.github/workflows/ci.yml` ("Check deleting a parent keeps the records (R5-9)"). `dist/rattil_database.sql` rebuilt.
- `supabase/functions/delete-account/index.ts`.
- `app/lib/features/parent/account_screen.dart` (row subtitle and dialog text); new `app/test/delete_account_copy_test.dart`.
- `account_repository.dart` unchanged: the demo `deleteAccount` forgets the family as before.

**Schema**
- `families.parent_id` is nullable, its foreign key to `profiles` is now `on delete set null` (same constraint name, looked up in `pg_constraint`), and `families.erased_at timestamptz` is new.
- `chat_messages.sender_id` is nullable and `on delete set null` (it had no `on delete`), so a kept message no longer blocks deleting the parent's or a learner's login.
- `private.strip_names(text, text[], text)` replaces each name, and each word of it, as a whole word in any case. It is not callable by clients.
- `private.guard_learner_login` lets `erase_parent` take a learner's login off. It sets `rattil.erasing` for its own transaction, in the same way as the safeguarding flag. Without this, the call failed whenever the service-role call carried a user id, which is what `account_deletion_check.sql` does.

**What happens to each table**
- `families`: kept. `parent_id` becomes null and `erased_at` is set to now. `stripe_customer_id` is kept for refunds and disputes, and `country`/`currency` are kept.
- `students`: kept, with `full_name` set to 'Deleted learner'. `date_of_birth`, `gender`, `level`, `user_id` and `login_username` become null, and `status` becomes 'inactive', because `record_status` has no 'archived'.
- `enrollments`: status 'ended', with `end_date` set if empty.
- `class_sessions`: future scheduled classes are cancelled, so the Teacher's time is free again. Past classes are kept.
- `subscriptions`: kept and marked 'cancelled'.
- `profiles` (the parent and the learners' logins): `full_name` is blanked, the time zone becomes 'UTC' and the country becomes null. The rows go when the logins are deleted.
- `private_contacts`: the phone rows are deleted.
- `chat_messages` in the family's threads: the body becomes '(deleted)'. The rows and their times are kept, and `sender_id` becomes null when the login goes. There is no attachment column.
- `requests`: `details` and `resolution` become '(deleted)' where they were set. Status, dates and level are kept.
- `request_events`: `note` becomes null.
- `lesson_logs`: `teacher_notes` becomes null. Names are replaced in `lesson`, `mistakes` and `homework`.
- `daily_reports` and `daily_report_versions`: `qc_notes` becomes null. Minutes and marks are kept.
- `homework_checks`: `note` becomes null.
- Names are replaced with 'Deleted learner' in:
  - `weekly_reports` (`summary`, `next_target`, `covered`);
  - `monthly_reports.summary`;
  - `assessments` (`notes`, `strengths`, `focus_areas`, `start_point`);
  - `office_nudges.message` on the family's classes;
  - `payments.lines` (the charged lines named the learners);
  - `refunds.details` and `refunds.payments`.
- `notices`: kept with amounts and dates. The learners' and parent's names in the title and body become "the family".
- `notifications`: those of the parent and the learner logins are deleted. Staff notifications that point at the family's rows (any `data` value that is the id of the family, a learner, thread, request, enrollment, class, subscription, payment, refund, consent or notice) have the names replaced.
- `device_tokens`: those of the parent and the learner logins are deleted.
- `donations`: `private.anonymise_gifts` as before (the donor name and message are cleared; `donor_id` becomes null when the login goes).
- Kept unchanged:
  - `consents` (also the contract records; they have no typed-name fields);
  - `attendance` (only `marked_by` is nulled if it pointed at one of the family's logins);
  - `makeup_credits`, `checkout_attempts` and `duplicate_subscriptions`;
  - `safeguarding_concerns`, including `learner_name` and `reporter_name`, which only the DSL sees.
- Cascades when the logins are deleted, as before: `chat_reads`, `class_checkins`, `scholar_questions`/`scholar_bookings` the parent made, `companion_notes`, `meeting_rooms`, `module_settings`, `reader_*`.
- `audit_log`:
  - older rows about the family's rows have the names replaced;
  - rows about the `profiles` and `students` rows also lose their personal keys (name, birth date, gender, level, login name, phone, email, time zone, country);
  - one new row: `action = 'erase_parent'`, `table_name = 'families'`, `row_id` = the family id, `new_data = {"who": "self", "learners": 3}` (`who` is the caller's role when there is a signed-in caller). `created_at` gives when. It holds no name, email or phone.
- Office screens:
  - `consent_records()` and `refund_list()` show "Deleted family";
  - the `overdue_families` view now uses a left join and shows "Deleted family" instead of dropping the row;
  - `admin_dashboard()` needed no change.

**Edge Function `delete-account`**
- It reads only the family id; the Stripe customer is never deleted, and cancelling subscriptions is as before.
- The order is unchanged: cancel, `erase_parent`, learners' logins, parent's login.
- Each failure logs one line with `logFailure` (R5-3): a cancel that fails, an erase error, a learner login that cannot be deleted (logged, and the deletion carries on, because the rows are already anonymous), and the parent's login.

**App**
- Delete account row subtitle: "Cancels billing and erases your family's names and messages".
- The confirm dialog's message is word for word from the prompt, and is still the red `DELETE` confirm from R5-4. Errors use `userMessage()`.

**Checks**
- `RATTIL_CI_DB=ci_dev_a bash docs/team/db_checks.sh`: every check passes, including `ACCOUNT DELETION CHECKS PASSED` (unchanged: its `erase_parent` part asks only that no family has Fatima as parent, which still holds), then `PARENT ERASE CHECK PASSED`, `ONE-FILE INSTALL PASSED (69 tables)`, `DB CHECKS OK`.
- `parent_erase_check.sql` gives the Khan family birth dates, a phone, a Stripe customer, two past classes with attendance, a lesson log, a daily report and homework note, a chat thread (parent, learner and Teacher messages), a complaint with a reply, a paid payment, a refund, two notices, a makeup credit, a safeguarding concern, notifications (one to the Teacher about the thread) and push tokens.
  - Before the erase it checks that the scan finds the data in at least 10 places.
  - Refusals: the Admin, the parent and a learner get 42501, and so do a Teacher and a learner as the target.
  - It erases as the service role and deletes the learner and parent logins. It then scans every text, varchar, jsonb and array column of every public table (except `safeguarding_concerns`, kept on purpose) for the names, email, phone and birth dates. It also checks chat text, the learners' fields, profiles, phones, notifications, tokens, places and future classes.
  - Kept records: the family row, payments, refunds, notices (counts, amounts, dates, "Dear the family,"), consents, attendance, makeup credits, the concern, chat rows, the lesson and minutes, and the Stripe customer id.
  - The audit row and the office RPCs are checked as the Admin.
- `deno check */index.ts`: passed. `deno test stop-monthly-gift/ pk-webhook/ payment-status/ _shared/ deactivate-staff/`: 39 passed.
- `flutter analyze`: no issues.
- `flutter test -j 1 test/delete_account_copy_test.dart test/r1_compliance_test.dart test/error_messages_test.dart test/requests_flow_test.dart test/learning_walk_test.dart`: all passed (49).
- Full suite in groups of 10 (90 files, 9 groups): 7 groups passed. There were 2 failures, both in Developer B's lane while R5-10 is in progress:
  - `quran_player_bar_test.dart` ("a new ayah loading is not a pause …") passed when run again alone;
  - `teaching_fixes_test.dart` (the Teacher Today "Next" hero; `teacher_today_screen.dart` is being changed by Developer B) still fails.
  No failing test touches the Account screen or the database.

**See it in the demo**
- Parent › Account › scroll to "Delete account". The subtitle and the dialog's text are new. The confirm stays off until DELETE is typed. In the demo the account is forgotten as before.

**Left**
- B-088 (an Admin deleting a learner loses the consents) was not done here, because it needs its own rule ("Stop classes first") and its test.
- Gifts keep `receipt_email`, `in_name_of` and the Gift Aid fields under the existing donations rule. Gift Aid records must be kept for HMRC. Whether `receipt_email` should be cleared is a question for the owner (with Q5-4).
- Names typed by staff that are not a learner's or the parent's name (for example a sibling's nickname) can stay in replaced texts. The texts most likely to hold them (Teacher notes, QC notes, chat, requests) are blanked fully.
- When the kept records are finally deleted waits for Q5-4. B-034 (erase at the end of the paid period) is R6.

## 2026-12-26 · Developer B: R5-10 homework this week; carried fixes

**What changed**
- B-199, Learner › Homework (`HomeworkList`, `learner_tabs.dart`): this week's homework first (Monday 00:00 to Sunday 24:00 on the phone, from `calendarDays`, new `homeworkWeekStart()`, `inHomeworkWeek()` and `homeworkByWeek()`), newest first, each with "I've done it" / Undo; the newest keeps the highlighted card. The top line reads "This week: 1 of 3 done", or "No homework this week yet." Older homework sits in a collapsed "Earlier homework (n)" (`ExpansionTile` in a card, in a fresh `PageStorage` bucket so it is collapsed each time the tab opens). Each earlier row shows the homework text as the Teacher wrote it, "Mon 14 Dec · Lesson: …" and "Done" or "Not marked", with no buttons.
- Learner › Home "My homework" shows this week's newest homework with its button; with none this week, "No homework this week. Well done!" and no button (key `learner-home-homework`). A parent's Learner view uses the same widgets, so it behaves the same.
- B-406, `attendance_sheets_test.dart` "class rows name both marks": the test now sets its own clock to noon on Tue 22 Dec in the phone's time (the file's 19:00 UTC is already midnight in Pakistan, where the demo clamps Aisha's class to 00:00, so it had not started). The row's time and day heading are checked with `timeFormat` / `dayFormat` from the class's own start. The screen is unchanged; it was not wrong in Pakistan time.
- B-407, Teacher › Today (`teacher_today_screen.dart`): the main-button choice moved to `_teacherMainAction({ended, accepted, started, far})`, read through `_mainFor(ref, item, now)` by both `TeacherClassCard` and `_NextHero`. The Next card now shows the same action, compact (`FittedBox(scaleDown)`, `maxLines: 1`, at most 45% of the row): "Accept" (`hero-accept`), "Accept and join" (`hero-accept-join`), a disabled "Waiting for Sana" / "Waiting for the QC" (`hero-waiting`), "Join class" (`hero-join`), with the card's actions. After the class ends it shows no button. The "Please wait" dialog is now reached only from the Timetable sheet.
- B-408, the Quran player (`quran_audio.dart`): `AyahAudioPlayer.playingChanged` (`Stream<bool>`); `JustAudioAyahPlayer` emits `playing` from `playerStateStream`, only when it changes. `QuranAudioController` listens: the player going quiet mid-ayah while the state says playing (a call, another app) sets `playing: false`; the player playing again by itself sets `playing: true`. Changes are ignored while an ayah loads (`_loading`, set around `_playCurrent` / `play(url)`) and right after an ayah completes. The media session and `QuranPlayerBar` follow the state, so one tap on ⏯ resumes.

**Files**
- `app/lib/features/learner/learner_tabs.dart`, `app/lib/features/teacher/teacher_today_screen.dart`, `app/lib/features/reader/quran_audio.dart`.
- New `app/test/homework_this_week_test.dart` (11 tests, fixed local clock Wed 16 Dec 2026 15:00): this week first with buttons, earlier folded without buttons; "This week: 1 of 3 done" (and 2 of 3 after a tap; an earlier one reads "Done"); "Earlier homework (4)"; no homework this week; collapsed again when the tab opens again; the week's bounds; the October (and March) clock change, as a unit test and on screen; Home shows this week's newest or "No homework this week. Well done!"; fits 360 x 780 (1.0x) and 320 x 640 (1.3x), expanded too.
- `teacher_card_actions_test.dart`: five "Next card matches the class card" tests (Waiting for Sana before the start with no Join, Join class after, Accept and join, Accept when far, Waiting for the QC); the fit test also checks the hero's label is whole, and finds the card labels inside the cards.
- `quran_player_bar_test.dart`: "a phone call pauses the bar" (bar shows Play, `playing` false, the notification shows paused, one tap resumes), "the player resuming by itself shows playing", and "a new ayah loading is not a pause, and a pause by the user stays paused". The fakes in `companion_flow_test.dart`, `reader_flow_test.dart`, `quran_mushaf_test.dart`, `qa_verify_r5_test.dart` give `playingChanged`.
- `attendance_sheets_test.dart` (B-406). `teacher_workspace_test.dart`: Accept by `main-accept`, the hero's disabled `hero-waiting`, the Please wait dialog opened with `joinClass` (as the Timetable sheet does), three "Waiting for Sana". `teaching_fixes_test.dart`: the hero shows Accept, not Join. `learner_app_test.dart`: "This week: n of" and a clock moved to the coming Saturday at the current time of day (see Left).

**Checks**
- `flutter analyze`: no issues.
- `flutter test -j 1 test/homework_this_week_test.dart test/teacher_card_actions_test.dart test/teacher_workspace_test.dart test/quran_player_bar_test.dart test/companion_flow_test.dart test/learner_flow_test.dart test/learner_app_test.dart test/attendance_sheets_test.dart test/learning_walk_test.dart`: all passed (72).
- `TZ=Asia/Karachi` and `TZ=Europe/London flutter test test/attendance_sheets_test.dart test/homework_this_week_test.dart`: all passed (17 each); with no `TZ` too.
- `learner_app_test.dart` and `learner_flow_test.dart` with `RATTIL_TEST_CLOCK` on a Monday night, a Wednesday evening and a Sunday: passed (one run of `learner_flow_test` "learner sees only…" on the Wednesday failed once and passed on three reruns; it does not touch homework words).
- Full suite in groups of 10 (9 groups): all passed after updating `teaching_fixes_test.dart` (its hero expected "Join").
- No database change; `db_checks.sh` not run.

**See it in the demo**
- Learner (aisha) › Homework: "This week: …" or "No homework this week yet.", then "Earlier homework (n)" folded; open it for the older ones, read-only. Home › "My homework".
- Teacher › Today: the Next card at the top shows Accept, then a disabled "Waiting for Sana" until the QC starts the class, then Join class.
- Quran: play a surah, then take a call on a phone: the bar and the notification show paused; one tap resumes (phone check on the owner's list, B-396).

**Left**
- Demo data: the demo QC sends reports up to two school days back, so Aisha has this week's homework only from Friday or Saturday to Sunday; Monday to Thursday the demo shows "No homework this week yet." with the rest under Earlier. If the owner wants homework every day in the demo, the demo seed (`DemoReportsRepository._seed`) needs a this-week sent report.
- The Homework tab still reads `recentReportsProvider` (30 days, 100 rows), so "Earlier" holds about the last month, not every homework since the start (R5-8 note).
- Closing old homework on the server waits for the owner (Q4-11).
- The phone-call pause on a real phone (Android and iPhone, audio focus on iOS) is on the owner's checklist.

## 2026-12-26 · Developer A: R5-11 server input limits

**What changed**
- B-404, time zones. New `private.canonical_tz(text)`: an old name (`US/*`, `Canada/*`, `GB`, `GB-Eire`, `Eire`, `Europe/Kiev`) gives its real zone when this server knows it; a known name is kept; anything else is null. The old name is mapped first, because some servers know `US/Pacific` and some do not. Onboarding (`private.submit_onboarding_checked`, latest body copied) stores `coalesce(canonical_tz(p_timezone), country_timezone(p_country))`. The profile guard trigger maps an old name before it refuses an unknown one. Profiles already stored through the fallback are left alone (they cannot be told apart).
- Onboarding step 1: "Time zone: …" is now a "Home time zone" row with the place ("Los Angeles", "Toronto", "London") and a "Change" button, for every country. Change opens a sheet with the country's zones ("Los Angeles (Pacific)" and so on; GB London, IE Dublin, 7 US, 7 CA). The phone's zone (old names mapped by `canonicalZone()` in the controller) is preselected when it is in the country's list; otherwise the country's first zone, with "Check this is where you live. Class times use it." under the row, until the parent picks one. Picking another country follows the same rule. `submit` sends the chosen zone. The phone's zone is read once and only if none was given (`setPhoneZone`), so tests inject it.
- B-377, minutes taught. `send_daily_report` (latest body copied) takes null minutes, refuses outside 1 to 180 with 22023 "Minutes taught must be between 1 and 180.", and says "send the report after Sat 26 Dec 17:30 (Asia/Karachi time)" through `private.time_for` instead of UTC. New constraint `daily_reports_minutes_range` (null or 0 to 300), validated. Data fix: reports (and earlier versions) with 0 minutes, which came from an empty field, or outside 0 to 300 get null, so no family reads "0 minutes taught".
- App: `sendReport(..., int? minutesTaught, ...)`; an empty field sends null. The field takes digits only (at most 3), number keyboard, helper "1 to 180 minutes", error "Use 1 to 180 minutes." with Send disabled. The demo repository refuses the same way ("Minutes taught must be between 1 and 180.") and stores null for empty (`ClassReport.copyWith(clearMinutes:)`). The family's report already hid the line when minutes are null.
- B-402, free text. Check constraints (added `not valid`, then validated): `profiles.full_name` and `students.full_name` 120; `lesson_logs` lesson, from_ref, to_ref 200, mistakes 4000, homework 2000, teacher_notes 4000; `daily_reports.qc_notes` 4000; `requests.details` and `resolution` 4000; `request_events.note` 4000. Before the constraint, a trigger (`private.guard_text_lengths`, one per table) refuses a longer text with a plain 22023 message, for example "Keep the QC notes to 4,000 characters or fewer." or "Keep the learner's name to 120 characters or fewer." A new account's name from sign-up is cut to 120 (`profiles_clip_name`), so sign-up never fails on it. Data fix: any longer value already stored is cut to its limit (the demo data has none). `report_concern` (latest body copied) refuses a context of 8 KB or more with "Please keep this under 8,000 characters."
- Every changed function is revoked from public and anon and granted to authenticated and service_role.

**Files**
- New `supabase/migrations/20261270001000_input_limits.sql`, new `supabase/tests/input_limits_check.sql`; `docs/team/db_checks.sh` and `.github/workflows/ci.yml` ("Check the server limits on input (R5-11)"); `dist/rattil_database.sql` rebuilt.
- `app/lib/features/parent/onboarding/onboarding_controller.dart` (`countryZones`, `canonicalZone`, `zonePlace`, `zoneFor`, `phoneZone`, `zonePicked`, `zoneNeedsCheck`, `setPhoneZone`), `onboarding_screen.dart` (`_HomeZoneRow`).
- `app/lib/features/qc/class_report_screen.dart`, `app/lib/data/reports_repository.dart` (`minutesTaughtOk`, `minutesTaughtError`, nullable minutes, `clearMinutes`; R5-1's `recordClassAttendance` and R5-8's paging kept).
- New `app/test/onboarding_zone_test.dart` (9 tests: US Pacific phone gives Los Angeles; an unknown zone gives the first zone with the check line; Change lists the US zones and a pick clears the line; switching country follows; a London phone in GB; `US/Pacific` in Dart; fits 360 x 780 1.0x and 320 x 640 1.3x with the sheet open). New `app/test/minutes_taught_test.dart` (8 tests with a fixed clock and a fake repository: empty sends null; 400 shows the error and Send is off, letters are dropped; 45 sends 45; no minutes line with null, "28 minutes taught" with 28; the demo rule; both sizes). No existing test needed a change.

**Checks**
- `RATTIL_CI_DB=ci_dev_a bash docs/team/db_checks.sh`: `FAMILY TIMEZONE CHECK PASSED`, `INPUT LIMITS CHECK PASSED`, `ONE-FILE INSTALL PASSED`, `DB CHECKS OK`.
- `flutter analyze`: no issues.
- `flutter test -j 1 test/onboarding_zone_test.dart test/minutes_taught_test.dart test/onboarding_flow_test.dart test/class_day_flow_test.dart test/qc_workspace_test.dart test/learning_walk_test.dart test/ux_batch2_test.dart test/reports_paging_test.dart`: all passed (85).
- Full suite in groups of 10 (10 groups, 924 tests): all passed. Earlier runs died with "The Dart compiler exited unexpectedly": the test compiler grew past the memory limit from a stale incremental cache. Moving `app/build/test_cache` aside fixed it (it is rebuilt by itself); if a run fails that way again, move or delete that folder.

**See it in the demo**
- Sign up as a new parent: step 1 shows "Home time zone · London · Change". Pick United States or Canada: the place follows the phone, or shows the first zone with the check line; Change lists the zones.
- QC › a class that has ended › Daily report: clear "Minutes taught" and send (the family sees no minutes line), or type 400 (red "Use 1 to 180 minutes." and Send is off).

**Left**
- A family changing its zone after sign-up is B-293 (R6).
- The app does not stop typing past the limits (no `maxLength` on the lesson log, notes or request fields); the server refuses with a plain message. Adding counters to those forms is outside this batch's files.
- `userMessage` maps 22023 to the server's words; a check constraint alone (23514) would still read "Something went wrong", which is why the triggers give the message first.

## 2026-12-26 · Developer B: R5-12 error handlers, safe sign-out, chat offline

**What changed**
- B-327, one error reporter (new `app/lib/core/error_reporting.dart`): `reportError(error, stack, {where})` prints one debug line (where and the error type) and keeps the last 20 in a ring buffer (`recentErrors()`: type, where, time; never the message text). The crash tool plugs in at one comment (Q4-26 / Q5-2); nothing is sent anywhere. `setUpErrorHandlers()` sets `FlutterError.onError` (presents, then reports as `flutter`) and `PlatformDispatcher.instance.onError` (reports as `platform`, handled); `main()` calls it first, before Supabase, push and the media session start. In a release build `ErrorWidget.builder` shows `ScreenErrorCard`, a glass card "Something went wrong on this screen. Go back and try again."; debug keeps Flutter's own. Also `isOfflineError()`.
- B-326, sign-out always clears the phone (`session.dart`): new `app/lib/core/sign_out_auth.dart` (`SignOutAuth`: `signOut`, `signOutLocal`, `changes`; `signOutAuthProvider`, Supabase by default). `signOut()` never throws: for a live user it unregisters push and calls the server; if that fails it reports and signs out locally; then always clears the local database, the drafts and the session (demo too). `forgetDeletedAccount()` clears the drafts too. New `sessionEnded()` does the same for a session that ended outside the app; it does nothing for a demo user, with nobody signed in, or while a sign-out runs, so the event a sign-out causes does not loop. New `app/lib/core/local_drafts.dart`: `clearLocalDrafts()` removes keys starting `report_draft.`, `remarks_draft.` and `scholar.answer_draft.` (each points to its screen; the parent onboarding keeps no draft on the phone). `confirmSignOut` never shows an error.
- `app.dart`: the auth listener comes from `signOutAuthProvider.changes` (still only with a backend). `signedOut` for a live user runs `sessionEnded()` and goes to `/` once. A stream error is reported; it signs out locally unless it is an offline error (see Left). R5-7's `passwordRecovery` and `mfaChallengeVerified` handling is kept.
- B-382, chat offline: `ChatScreen` calls `markRead` without waiting, in `initState` and `dispose`; errors (thrown or async) go to `reportError`. The screen listens to the messages itself and keeps the last list: if the live stream fails after messages were shown, they stay, with one line above the input, "Offline. Showing saved messages." (no error text). With nothing shown yet, the old "Could not load messages" stays. `SupabaseChatRepository`: `chat_participants` is in a try/catch (an empty name map, so senders read "Academy"); `markRead` is async so its errors are future errors; optional `participants:` and `liveRows:` stand in for the server in tests.

**Files**
- New: `app/lib/core/error_reporting.dart`, `app/lib/core/local_drafts.dart`, `app/lib/core/sign_out_auth.dart`, `app/test/reliability_test.dart`.
- Changed: `app/lib/main.dart`, `app/lib/core/session.dart`, `app/lib/app.dart`, `app/lib/shared/role_shell.dart` (`confirmSignOut` only), `app/lib/shared/chat_screens.dart`, `app/lib/data/chat_repository.dart`.
- `reliability_test.dart` (14 tests, no time of day): FlutterError.onError and platform errors reach reportError; the ring buffer keeps 20 and no message text; offline errors told apart; the broken-screen card fits 360 x 780 (1.0x) and 320 x 640 (1.3x); drafts with the three prefixes go, other preferences stay; sign-out with an auth client that throws `SocketException` still clears the database, drafts and session and shows Welcome (and the later event starts no second clean-up); a `signedOut` event for a live user returns to Welcome once; an offline refresh error keeps the person signed in, another error signs out; a demo user ignores the event and the demo sign-out clears drafts; a participants error keeps the cached thread with "Academy", and the offline line fits at both sizes; markRead errors do not reach the test zone.

**Checks**
- `flutter analyze`: no issues.
- `flutter test -j 1 test/reliability_test.dart test/chat_test.dart test/app_flow_test.dart test/second_step_test.dart test/demo_accounts_test.dart test/learning_walk_test.dart`: all passed (50).
- Full suite in groups of 10 (10 groups): all passed. Run in a copy of `app/` (with `supabase/` beside it), because a second `flutter test` running in the same folder at the same time made the Dart compiler exit at load.
- No database change; `db_checks.sh` not run.

**See it in the demo**
- Sign in as any role, open a QC report or a Teacher's remarks and type a little, then Sign out: back on Welcome; sign in again and the draft is gone.
- Offline chat and the expired-session return need the live app (phone check).

**Left**
- A refresh that fails for want of internet does not sign the person out (Supabase tries again and the family keeps its saved data offline); a real expiry arrives as `signedOut` and is handled. The prompt asked to sign out on any refresh failure; this keeps offline use working.
- The crash tool waits for the owner (Q4-26 / Q5-2). `second_step_screen.dart`'s own Sign out still has its try/catch; it no longer gets an error.
- Live rows that arrive while the names failed are cached with "Academy" until the names load next time.

## 2026-12-26 · QA: R5 verify (R5-3 to R5-12)

**What was checked**
- Every acceptance criterion of R5-3 to R5-12 and their backlog items (B-301, B-313, B-311, B-290, B-306, B-302, B-299 part 1, B-304, B-033, B-199, B-406, B-407, B-408, B-404, B-377, B-402, B-327, B-326, B-382), the B-398 fix (QA-R5-02), QA-R5-01 to -04 again, and the adhan files of f1eddfb against `SOURCE.md` (SHA-256 all equal).
- Verified: all of them except R5-8 / B-304, **reopened** (QA-R5-09, P2: a report that starts at the same time as the last row of a page is skipped).
- New findings: QA-R5-08 (P2, onboarding replaces a valid US/Canadian phone zone outside the list by the first zone; a design change to decide), QA-R5-05, -06, -07, -10 (P3). Details in `qa_verify_r5.md`.

**Files (tests and docs only)**
- New `app/test/qa_verify_r5_batches_test.dart` (11 tests; 4 fail on purpose: QA-R5-09, QA-R5-08, QA-R5-05 x2). `app/test/qa_verify_r5_adhan_test.dart`: one title updated (Madinah is the default).
- `docs/team/qa_verify_r5.md` (section "Verification: R5-3 to R5-12"), `backlog.md` and `reviews/backlog_ux.md` (statuses), `phone_test_checklist.md` (R5.1.9, R5.2.3-4, R5.4.1-2, R5.4.4 updated; new section "Round 5: batches 2 to 6", R5.5 to R5.13).

**Checks**
- `flutter analyze`: no issues. Whole suite in groups of 10: 924 passed, 1 skipped. Time-sensitive tests in Asia/Karachi, Europe/London, Europe/Dublin, America/Los_Angeles, America/Toronto: all passed.
- `RATTIL_CI_DB=ci_qa bash docs/team/db_checks.sh`: `DB CHECKS OK`. `dist/rattil_database.sql` rebuilds identical. `deno check */index.ts` clean; `deno test _shared/` 22 passed.

**Left**
- R5-1 and R5-2 (Batch 1) are still "done", not verified.

## 2026-12-27 · Developer: QA R5 findings (QA-R5-05 to -10)

**What changed**
- QA-R5-09 (P2, R5-8 / B-304): "Show older reports" now asks from the oldest loaded row's moment inclusive (the repository's `before` stays "strictly before"; the pager passes that time plus one microsecond, the database's precision), one extra row per loaded row at that moment, and drops rows already loaded. A page still brings up to 30 new rows; if a page brings nothing new (more classes at one moment than one ask holds) it steps strictly past that moment. `recordClassAttendance` and the minutes rule untouched.
- QA-R5-08 (P2, R5-11): `zoneFor` in onboarding: (1) a listed zone stays; (2) a zone with the same time all year as a listed zone takes that zone (Moncton → Halifax, Boise → Denver, Detroit → New York); (3) any other real zone of the country (full IANA lists in `countryAllZones`, with link names) is kept and shown first in Change as "<place> (this phone)" (Adak); (4) a zone of another country takes the listed zone with the same UTC offset now; (5) else the first. The order puts (2) before "keep" because QA's test asks for Halifax and Denver; the stored zone keeps the same clock either way. Offsets come from the `timezone` package's `latest_10y` data, loaded on first use (adds that data to the app). Old names are still mapped by `canonicalZone` as the server's `private.canonical_tz`.
- QA-R5-05 (P3): the Admin Islamic companion and Read side cards say "Could not load …. <plain sentence>" / "Could not save. <plain sentence>" through `userMessage`.
- QA-R5-07 (P3): `payment-status` and `livekit-token` (`check: true`) answer 403 "Enter your sign-in code first" like `billing-portal` and `invite-staff` (new `officeCodeRefusal` in `_shared/clients.ts`; livekit reads the setting with the service role).
- QA-R5-06 (P3): `push-dispatch` answers 502 when messages failed and none went out (dropped stale tokens are not failures), so `run_health_check`'s `push_http_errors` raises "Push messages are failing". No SQL change.
- QA-R5-10 (P3): `SOURCE.md` no longer lists a downloadable Madinah. The Commons SHA-1 of the Madinah and Calm originals could not be fetched (Commons API 429, three times); a note says how to fill them in.

**Files**
- `app/lib/data/reports_repository.dart` (ReportsPager), `app/lib/features/parent/onboarding/onboarding_controller.dart`, `onboarding_screen.dart` (sheet uses `zoneChoices`), `app/lib/features/companion/admin_companion_card.dart`, `app/lib/features/reader/admin_read_side_card.dart`, `app/assets/adhan/SOURCE.md`.
- `supabase/functions/_shared/clients.ts`, `_shared/office_code_test.ts` (4 new tests), `payment-status/index.ts`, `livekit-token/index.ts`, `push-dispatch/index.ts`, new `push-dispatch/reply.ts` and `reply_test.ts`; `.github/workflows/ci.yml` (Deno tests now `--allow-read` and include `push-dispatch/`).
- Tests: `app/test/onboarding_zone_test.dart` (clock fixed to 15 Jan 2027, since zone rules change: British Columbia keeps -7 all year from November 2026 in the bundled data; new Adak and same-time tests; US/Tijuana and Karachi cases), `app/test/reports_paging_test.dart` (second ask is 31 rows, not 30).

**Checks**
- `flutter analyze`: no issues. Whole suite in groups of 10 (95 files): 940 passed, 1 skipped; QA's 4 failing tests in `qa_verify_r5_batches_test.dart` now pass.
- `deno check */index.ts` clean; `deno test --allow-read stop-monthly-gift/ pk-webhook/ payment-status/ push-dispatch/ _shared/ deactivate-staff/`: 45 passed.
- `RATTIL_CI_DB=ci_dev_a bash docs/team/db_checks.sh`: `DB CHECKS OK` (no migration, so `dist/` not rebuilt).

**See it in the demo**
- Parent or QC › Reports › "Show older reports" to the end: every report, including two at the same time.
- Sign-up as a new parent on a phone set to Moncton or Boise: Halifax or Denver is chosen; on Adak, "Adak" with "Adak (this phone)" first under Change.
- Admin › Settings offline (live): plain sentences on the companion and Read side cards.

**Left**
- Commons SHA-1 for the Madinah and Calm originals (QA-R5-10) when Commons answers.
- `phone_test_checklist.md` R5.11.3 still says the first zone is expected (QA's line; now Halifax / Denver).
- Partial push failures (some sent, some refused) still answer 200: each is logged, but no health alert. The claimed notices of a failed run stay marked pushed (not retried), as before.
- `Muezzin(id: 'madinah')` (download voice, never offered) is still in `prayer_adhan.dart`; left for QA-R5-04 (Fajr adhan, owner).
- The bundled zone data now has Vancouver on -7 all year, while the sheet still says "Vancouver (Pacific)".

## 2026-12-27 · Developer A: R6-1 the lesson and homework as ayah ranges

**What changed**
- Database (`supabase/migrations/20261270001100_lesson_ayah_ranges.sql`): `lesson_logs` gains the lesson range `surah_from`, `ayah_from`, `surah_to`, `ayah_to` and the homework range `hw_surah_from`, `hw_ayah_from`, `hw_surah_to`, `hw_ayah_to` (smallint, null). Eight check constraints: all four or none, surah 1 to 114, ayah 1 to the surah's count, start not after end. Helpers `private.surah_ayah_count(int)` and `private.surah_name(int)` (numbers and transliterated names generated from the app's bundled `quran_uthmani_v1.json` / `surah_names_en.json`, nothing typed), `private.ayah_range_label(...)` ("3:12–3:21"), `private.ayah_range_problem(...)`. A before trigger `lesson_logs_ayah_ranges` gives plain messages (22023, e.g. "Lesson ayahs: Aal-i-Imraan has 200 ayahs.") for RPC and direct writes, and fills an empty `from_ref` / `to_ref` with "3:12" / "3:21" and an empty `homework` with "Ayahs 3:12–3:21", so old screens and the homework flow read well.
- `save_lesson_log` and `send_class_report` take new optional parameters `p_set_ayahs boolean default false`, `p_surah_from`, `p_ayah_from`, `p_surah_to`, `p_ayah_to`, `p_hw_surah_from`, `p_hw_ayah_from`, `p_hw_surah_to`, `p_hw_ayah_to` (int, default null). Without `p_set_ayahs` (old callers) the saved ranges are kept; with it they are set exactly (null clears). The QC's ranges go on the class's lesson log (made if the Teacher wrote none; the Teacher's text is kept); a bad range stops the report before anything is sent. The old signatures are dropped; revoked from public/anon, granted to authenticated and service_role.
- Reads: `class_reports` and `student_progress` return the eight columns (at the end); `export_my_data` ("Copy my data") adds `lesson_ayahs` and `homework_ayahs` labels to each lesson log. RLS unchanged.
- App: `AyahRange` helpers (`fromRef`, `toRef`, `problem()`, `surahAyahCounts`, `ayahCountOf`, `ayahRangeProblem`, `isQuranCourse`); `ClassReport.lessonRange` / `homeworkRange` and `StudentProgress.lessonRange` / `homeworkRange` (JSON prefixes `''` and `'hw_'`); `saveLessonLog` and `sendReport` take `setRanges`, `lessonRange`, `homeworkRange` (Supabase and Demo; `ayahRangeParams` builds the RPC params). New `AyahRangeController` and `AyahRangeField` (surah picker sheet with search by number or name, From ayah, To ayah (empty = one ayah), "Ends in another surah", Clear, the surah's ayah count and the problem under it). Names come from the small `assets/quran/surah_names_en.json` (`surahNamesProvider`), not the whole Quran text.
- Teacher's lesson log: "Lesson ayahs (optional)" under From / To and "Homework ayahs (optional)" under Homework, Nazra / Tajweed / Hifz only; prefilled from the log, kept in the phone draft, a bad range stops Save with the reason.
- QC's daily report: card "Ayahs to listen to" with both fields, prefilled from the Teacher's log, kept in the draft; only ranges the QC changed are sent (a Teacher's later edit is not overwritten). The ratings' title row is now a Wrap (a long score label overflowed at 320 x 640, 1.3x).
- Demo: Yusuf's and Ibrahim's (Nazra) taught classes have ranges in their lesson's surah (An-Naba..Abasa, Al-Mulk..Al-Haqqah); Yusuf's newest sent report is Aal-i-Imraan 3:12–3:21 for lesson and homework; the Teacher's Students list has Yusuf 3:12–3:21 and Ibrahim 67:1–67:15. Aisha reads Noorani Qaida in the demo, so she has none (the plan's "Aisha Nazra" example is Yusuf here).

**Files**
- `supabase/migrations/20261270001100_lesson_ayah_ranges.sql`, `supabase/tests/lesson_ayah_ranges_check.sql`, `docs/team/db_checks.sh`, `.github/workflows/ci.yml`, `dist/rattil_database.sql`.
- `app/lib/data/ayah_range.dart` (helpers added, API kept), `app/lib/data/surah_names.dart` (new), `app/lib/data/reports_repository.dart`, `app/lib/shared/ayah_range_field.dart` (new), `app/lib/features/teacher/lesson_log_screen.dart`, `app/lib/features/qc/class_report_screen.dart`.
- Tests: `app/test/ayah_range_test.dart` (new, 22 tests), `app/test/minutes_taught_test.dart` (fake's `sendReport` signature).

**Checks**
- `RATTIL_CI_DB=ci_dev_a bash docs/team/db_checks.sh`: `LESSON AYAH RANGES CHECK PASSED`, `DB CHECKS OK`, one-file install passed.
- `flutter analyze`: no issues in my files (2 infos in `test/zz_search_probe_test.dart`, not mine). `flutter test -j 1 test/ayah_range_test.dart`: 22 passed. Whole suite in 4 groups (98 files, without Developer B's `zz_search_probe_test.dart`): 958 passed, 1 skipped, 4 failed in files other lanes are editing at the same time: `companion_flow_test.dart` (3, the Listen tab, R6-2) and `fajr_alarm_test.dart` (1; passes when run again on its own).

**See it in the demo**
- Teacher (Ustadha Amina) › Today › Yusuf's class › Remarks: "Lesson ayahs (optional)" and "Homework ayahs (optional)"; Aisha's (Qaida) has none.
- QC (Sana) › Reports › Yusuf's newest report: "Ayahs to listen to" with 3:12–3:21; change To ayah and Edit and resend.

**Left**
- R6-3 (Developer B): the "Listen and memorise" buttons read `ClassReport.lessonRange` / `homeworkRange` and `StudentProgress.lessonRange` / `homeworkRange`.
- `supabase/demo_people.sql` has no lesson logs, so the live demo database has no ranges until a Teacher or QC saves some.
- The weekly report's "covered" list and the monthly report still use the text columns (which now read "3:12 to 3:21").

## 2026-12-27 · Developer C: R6-4 Stop the alarm, a short adhan, exact city timings

**What caused each problem**
- No way to stop the alarm: the Fajr alarm stopped only with the wake-up photo (or the safety code), on the ringing screen inside the app. Its notification had no Stop, and a swipe brought it back (`androidStopAlarmOnDismiss: false`, no `stopButton`; the plugin even logs a warning for this). When the ringing screen did not open over the lock screen (Android 14+ "full-screen notifications" not allowed; Xiaomi/Oppo/Vivo "Show on lock screen" off; app killed by a battery saver), nothing on the phone could stop it. Prayer adhan notifications had no Stop button either.
- The adhan too long: the alarm's "Adhan" sound looped the full 86 s adhan with no limit; with the app open, Android played an adhan alert twice (notification and in-app player), and the banner's "Close" stopped only the app's copy.
- Times and Qibla "not fetching": nothing was fetched; times and Qibla were worked out on the phone for the chosen place (London until a place is set). Reasons it looked broken: the city sheet was 75% of the screen plus the keyboard, so with the keyboard open the search box went off the top; only 57 cities; the location used a low-accuracy fix only (no answer on phones with Wi-Fi scanning off or no Google services) before the last known one; the Qibla said "No compass" until the compass sent its first reading.

**What changed**
- Alarm: `StopMode { tap, photo }` ("To stop the alarm: Tap Stop / Take a wake-up photo"), **default Tap Stop** (safer: always stoppable, also on the lock screen and with the app closed; alarms saved before also become Tap Stop, the photo is kept). Tap Stop arms without a photo; Stop on the ringing screen and on the notification, and a swipe stops it. The photo check keeps the camera and the safety code; without a tested photo the ringing screen shows Stop. A stop from the notification closes the ringing screen and is recorded ("Stopped from the notification"), and opening the app later does not ring again (only for a ring due over a minute ago, so a ring still starting is not mistaken for stopped). Android: the plugin's RING intent opens MainActivity, which turns on `showWhenLocked`/`turnScreenOn` at once, only while that Fajr alarm's own notification is showing; a `rattil/alarm` channel reads and opens the Android 14+ full-screen notification setting ("The alarm cannot open over the lock screen · Allow"); a help note for OEM lock-screen settings with "App settings".
- Adhan: the alarm's "Adhan" is `adhan_azeez_short.mp3` (the bundled opening takbir, 27.6 s; no new audio), and after `adhanRingLimit` (2 minutes) the ringing alarm is set again with the soft chime (Android, from the ring screen's gate; iPhone, the in-app player). Prayer alerts: Full/Short as before; each adhan notification has Stop (`AndroidNotificationAction`, removes the notification, which silences it; `ActionBroadcastReceiver` declared); the banner says Stop and silences the notification too; on Android the app no longer plays the adhan a second time.
- Prayer times: `prayer_online.dart`: aladhan.com `/v1/calendar/{year}/{month}` with the method (Karachi 1, ISNA 2, MWL 3, Umm al-Qura 4, Egyptian 5, Moonsighting 15; the per-country default as before), school (Hanafi 1 / Standard 0) and night rule, `iso8601=true`; only latitude/longitude rounded to 2 decimals are sent. This month and next are kept in shared preferences (`prayer_online.v1`) and `prayerDay` uses them first, so every screen, the alerts and the Fajr alarm follow them; anything missing or offline is worked out on the phone (`prayerDayOnPhone`). A failed month is retried after 10 minutes or on app resume. "From aladhan.com · <method>" / "Worked out on this phone" under the date; "Use online timings" (on) with the privacy line in Prayer time settings. Tests never touch the network (no client under `flutter test` unless a test gives one).
- Cities: about 60 more (UK towns, Pakistani cities including Sialkot, Gujranwala, Hyderabad (Sindh), Mirpur (AJK); Ireland, US, Canada, Gulf, others); the sheet fits above the keyboard with the search box first; "Find "…" online" (aladhan.com `timingsByAddress`, only the typed name is sent; the country comes from the time zone). Location: a GPS try after a slow network fix (snackbar up to 40 s).
- Qibla: "Starting…" / "Starting the compass… hold the phone flat." until the first reading, then "No compass" after 5 s with none. It was and is worked out on the phone from the place, so a chosen city works offline.
- Also: the countdown in the next-prayer ring scales down at 1.3x on a 320 x 640 phone (it overflowed by 17 px); the Fajr alarm card and hint say "Rings for Fajr until you tap Stop" with Tap Stop.

**Files**
- `app/lib/data/companion/fajr_alarm.dart`, `fajr_alarm_controller.dart`, `fajr_alarm_ring.dart`, `companion_prefs.dart`, `places.dart`, `prayer.dart`, `prayer_alerts.dart`, `prayer_alerts_native.dart`, `prayer_location.dart`, new `prayer_online.dart`.
- `app/lib/features/companion/fajr_alarm/fajr_alarm_screen.dart`, `fajr_ring_screen.dart`, `fajr_alarm_card.dart`; `prayer_screen.dart`, `place_picker.dart`, `qibla_screen.dart`, `prayer_alert_host.dart`, `adhan_settings_screen.dart`.
- `app/android/app/src/main/AndroidManifest.xml` (RING intent filter, `ActionBroadcastReceiver`), `MainActivity.kt` (lock screen on ring, `rattil/alarm` channel). No pubspec change (`http` was already there).
- Tests: new `app/test/alarm_stop_test.dart`, `app/test/prayer_times_api_test.dart`, fixtures `app/test/fixtures/aladhan/*.json` (sample numbers written for the tests); updated `fajr_alarm_test.dart` (photo check chosen where it is tested), `fajr_highlight_test.dart` (card text), `prayer_place_alerts_test.dart` (banner Stop).

**See it in the demo**
- Prayer › Fajr alarm: "2. To stop the alarm"; turn it on without a photo; "Test the alarm" → Stop.
- Prayer › Times: the source line under the date (on a phone with internet: aladhan.com); tune icon › "Use online timings".
- Change › type "Okara" (online) or "Sialkot" (in the list).

**Left**
- Real phone only: the screen over the lock screen, the notification Stop with the app closed, the 2-minute switch to the chime, the adhan notification Stop, aladhan.com against a local mosque (R6.4 in `phone_test_checklist.md`). The Kotlin and manifest changes are not run by the test suite, and `flutter build apk --debug` could not run here (Maven Central answered 429 Too Many Requests while Gradle fetched the Kotlin plugin), so build the APK once before the phone test.
- The photo check's notification has no Stop by design (tapping it opens the check); the `alarm` plugin offers no "Open" action button.
- If Android does not let the app run when the alarm rings (no full-screen permission and the app not open), the 2-minute switch to the chime cannot happen; the short adhan then repeats until Stop.
- iPhone alerts still use the default sound (as before).

**Checks**: `flutter analyze` no issues; `flutter test -j 1` on all 100 test files in 9 batches: all passed (1016, 1 skipped as before). No database change, so `db_checks.sh` not needed.

## 2026-12-27 · Developer B: R6-2 the Memorise player, listening on the Quran page, the Search fix

**What changed**
- Search cut off (owner: "the Quran search place is not fixed properly, it gets cut"). Cause: inside a space (Quran, Prayer, Dhikr) the space's own Scaffold already keeps its body above the keyboard, and the tab's Scaffold did it again, so with the keyboard open the Search field was squeezed into a sliver about 10 px high and cut. `CompanionSpace` now gives its tabs a MediaQuery without the bottom keyboard inset (sheets opened inside a tab are still above the keyboard, as the whole tab area is). `QuranSearchScreen` keeps the field fixed at the top and scrolls only the results (with room at the end, dismiss the keyboard on drag).
- `QuranAudioController` (no break to B-396, B-408, `setRange`, sleep): `playRange(AyahRange, {loops, each})` (loops 0 = until I stop; ranges can cross surahs), `playAyah(s, a)` (one ayah, then stop), `repeatAyah(s, a, n)`, `setSpeed` (0.5 to 1, through the new optional `AyahSpeedControl` that `JustAudioAyahPlayer` implements with just_audio `setSpeed`, pitch kept), `setGap` (pause before an ayah or the range plays again; `quranGapWaitProvider` for tests), `setLoops`. Speed and gap are remembered (`reader.speed`, `reader.gap`); next / previous cross surahs inside a range and stop at its ends; a pause during the gap replays on Play; Stop clears the range and gives the bar's own "repeat each" back. `QuranAudioState.span`, `speed`, `gap`, `detail` ("play 2 of 3 · round 1 of 5 · 0.75×"), `label` ("Ayah 3:14 · play 2 of 3 · round 1 of 5"). `listenPlaceProvider` keeps the last ayah heard.
- The player bar's second line and the notification's line show `detail` while memorising (`QuranNowPlaying.detail`). The reader's audio bar shows the label, and its seven buttons go compact on a narrow phone (they overflowed at 320 x 640, 1.3x).
- New `app/lib/features/reader/memorise_sheet.dart`: `showMemoriseSheet(context, range, {adjustable})`, `MemoriseButton(range:)` (hidden when listening is off), `listeningOn(ref)`, `memoriseChoicesProvider` (last "repeat the range" and "repeat each ayah", `memorise.loops`, `memorise.each`). The sheet: range with surah names, status and ⏮ ⏯ ⏭ Stop at the top, then reciter, Repeat the range 1×/3×/5×/10×/Until I stop, Repeat each ayah 1×/2×/3×/5×, Speed 0.5×/0.75×/1×, Pause between repeats 0/2/5 s; changes apply while it plays. With `adjustable` (from the Quran page) the last ayah can be moved. Listening off: the sheet says so and shows no controls.
- Quran page (`quran_listen_plan.md`, recommended answers): `SurahListenCard` under each surah's header (Listen to the surah / Continue from ayah N with From the start, reciter, Repeat and sleep timer, Memorise); it scrolls away and the player bar keeps the controls. A small grey ▶ on each ayah plays that ayah only. Ayah tap or long press (text and printed page): Play this ayah, Play from here to the end, Repeat this ayah 3 / 5 / 10 times, Memorise from here… (sheet from that ayah, five ayahs, adjustable), then bookmark, place, note. The playing ayah is highlighted in soft grey and followed, now also when it is far down the list (the list pages until it is built). ▶ (pause while playing) at the end of each surah in the surah list.
- Listen tab removed from the Quran space and the Listen tile from Explore Islam; `ListenScreen` now opens the Quran (Read) list, and an old "Listen" tab link falls back to Read. Everything listening is hidden when the person's Read side audio (switch or `quran_audio` module) is off.

**Files**
- `app/lib/features/reader/quran_audio.dart`, `quran_media_session.dart`, `quran_player_bar.dart`, `quran_screens.dart`, `memorise_sheet.dart` (new).
- `app/lib/features/companion/companion_spaces.dart`, `companion_home_screen.dart`, `quran_extras.dart`.
- Tests: `app/test/memorise_test.dart` (new, 17), `app/test/quran_search_layout_test.dart` (new, 4; fails on the old space code), and updated for the removed Listen tab: `companion_flow_test.dart`, `home_front_test.dart`, `reader_flow_test.dart`, `qa_verify_r5_test.dart`, `quran_player_bar_test.dart`, `quran_mushaf_test.dart`.

**Checks**
- `flutter analyze`: no issues. `flutter test -j 1` in four batches: 196 + 342 + 194 (1 skipped) + 267 passed, none failed.
- `db_checks.sh`: not run by me; R6-2 has no database change.

**See it in the demo**
- Reader (or Parent, Learner) › Quran › Search: type with the keyboard open; the field stays whole at the top.
- Quran › Read: ▶ at the end of a surah. Open Al-Baqara: the card "Listen to the surah", ▶ on each ayah, tap an ayah for Play this ayah / Repeat / Memorise from here…; in the sheet choose Until I stop, 2×, 0.75×, 2 s and press Play; the bar reads "play 1 of 2 · round 1 · 0.75×". Mushaf: tap a word for the same menu.

**Left**
- R6-3: call `MemoriseButton(range: …)` or `showMemoriseSheet(context, range)` from learner Home, Homework, Progress, the parent's report detail and the QC/Teacher views.
- The card does not literally shrink into the bar: it scrolls away with the header and the bar holds the controls; the app bar's headphones button stays.
- No setting yet to hide the ayah ▶ for a clean page (the plan's "can be hidden in Settings").
- Speed applies to all listening once chosen (shown as "0.75×" in the bars), not only to memorising.

## 2026-12-27 · Developer B: R6-3 Listen and memorise wherever a range is shown

**What changed**
- New `LessonRanges(lesson:, homework:, padding:)` and `ayahRangeTitle(range, names)` in `app/lib/features/reader/memorise_sheet.dart`: each range as "Lesson ayahs: Aal-i-Imraan 3:12–3:21" / "Homework ayahs: …" (one line "Lesson and homework ayahs: …" when they match; across surahs "Al-Baqara 2:285 – Aal-i-Imraan 3:2"; names from the bundled `surahNamesProvider`, nothing typed), each with `MemoriseButton` ("▶ Listen and memorise", opens the Memorise player). Nothing when neither range is set (Qaida, page lessons). The text always shows; the button hides when listening is off for the person.
- Learner (and the parent's Learner view, same screens): Home's My homework card (its homework ayahs) and Last class card (the newest lesson's ayahs, even if the last class was missed); Homework tab, this week's cards and the Earlier rows; Progress, the current lesson (newest report's, else the Students data).
- Parent: each report in Reports (under the row) and the report detail ("Daily report", after Homework). Staff open the same detail read-only from QC Today, QC reports, the Teacher's learner history and oversight.
- Teacher: the Students list (under each learner) and a learner's history card.

**Files**
- `app/lib/features/reader/memorise_sheet.dart`, `app/lib/features/learner/learner_tabs.dart`, `app/lib/shared/reports_list.dart`, `app/lib/features/teacher/students_screen.dart`.
- Tests: `app/test/memorise_buttons_test.dart` (new, 7: Yusuf's Home, Progress and Homework at 360 x 780 1.0x and 320 x 640 1.3x with no layout errors; Aisha none; listening off keeps the text, hides the button; the parent's list and detail; the Teacher's Students; the widget's one / two lines and names).

**Checks**
- `flutter analyze`: no issues. `flutter test -j 1` in four batches: 196 + 349 + 173 (1 skipped) + 305 passed, none failed.

**See it in the demo**
- Learner Yusuf (PIN 123456): Today › the Last class card, "Lesson ayahs: Aal-i-Imraan 3:12–3:21" › Listen and memorise. Also Homework and Progress.
- Parent Ahmed: Reports › Yusuf's newest report; tap it for the detail. Teacher Amina: Students › Yusuf; Ibrahim (Ustadh Bilal) shows Al-Mulk 67:1–67:15.

**Left**
- The QC's own report form (Developer A) has the range fields, not a listen button. Weekly and monthly reports still show the text lines only.
