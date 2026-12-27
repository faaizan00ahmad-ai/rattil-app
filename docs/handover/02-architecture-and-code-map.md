# 2. Architecture and code map

## Stack

| Layer | Technology |
|---|---|
| Mobile app | Flutter 3.50.3 (Dart), Riverpod 3, go_router |
| Phone database | SQLite via drift: an offline copy of classes, reports and chat (never the only copy) |
| Server database | PostgreSQL on Supabase, row level security on every table |
| Sign-in | Supabase Auth (email + password; learners by username + PIN through the `learner-login` function; optional TOTP for office staff) |
| Server logic | SQL functions (RPCs) in `supabase/migrations`, Edge Functions (Deno/TypeScript) in `supabase/functions`, scheduled jobs with pg_cron |
| Video | Google Meet (QC pastes the link) and LiveKit (in-app) |
| Payments | Stripe Billing and Checkout; Safepay for PKR donations |
| Push | Firebase Cloud Messaging through `push-dispatch` |
| Audio | just_audio, audio_service (Quran player and its notification), alarm (Fajr alarm), flutter_local_notifications (adhan) |

**Rule:** the server is the single source of truth and enforces every permission. The app only shows what the server allows; a different app could not see more.

## Demo mode vs live mode

The app checks for `--dart-define=SUPABASE_URL` and `SUPABASE_ANON_KEY` at build time. Without them it runs in **demo mode**: every repository has a `Demo...` version with a sample academy in memory, following the same rules as the server (the tests check both). With them it uses the `Supabase...` version.

## Folder map

```
app/
  lib/
    main.dart, app.dart        start-up, error handlers (R5-12), auth listener, theme
    core/                      session (sign-in, sign-out, second step), router, error_reporting,
                               local_drafts, sign_out_auth, second_step, clock and time helpers
    data/                      repositories (one interface, a Demo and a Supabase version each):
                               reports, homework, chat, admin, account, modules, companion ...
    features/
      auth/                    sign-in screens, second-step (authenticator) screen
      parent/                  onboarding, account, billing, reports list
      learner/                 learner tabs (Home, Homework, Progress, Timetable, Messages)
      teacher/                 Teacher Today, students, pay
      qc/                      QC Today, attendance sheet, class report, assessment, weekly, team attendance
      coordinator/, office/    allotment, requests, oversight screens, class monitor
      admin/                   admin screens, settings, payroll, staff, modules, office code switch
      class_room/              in-app video (LiveKit) and Join logic
      reader/                  Quran: quran_screens (list + surah reader), quran_mushaf_view (printed pages),
                               quran_audio (player state), quran_media_session (notification controls),
                               quran_player_bar, adhkar, tasbeeh + voice_counter
      companion/               Islamic companion spaces: prayer, Qibla, Hijri, Zakat, adhan settings,
                               fajr_alarm, quran_extras (Listen screen, search, pages, notes)
      donations/, scholars/, safeguarding/
    shared/                    widgets used everywhere: Glass, role_shell (bottom bar), async_view,
                               text_dialog (userMessage, confirmAction), join_state, chat_screens
  assets/                      fonts (KFGQPC, never modified), Quran data, adhan/*.mp3 — each folder has a SOURCE.md
  android/app/src/main/res/raw adhan sounds for Android notification channels (copies of assets/adhan)
  test/                        about 95 test files, ~940 tests; qa_verify_r*_test.dart are QA's
supabase/
  migrations/                  78 files, run in order; the newest are 202612700005xx–1000 (Round 5)
  functions/                   15 Edge Functions + _shared (clients.ts, log.ts, office code checks)
  tests/*.sql                  database checks, one per feature (each prints "... PASSED")
  seed.sql                     starter prices, settings, shifts
  demo_people.sql              demo accounts for a test project ONLY (public passwords)
dist/rattil_database.sql       every migration + seed in one file (rebuilt by scripts/build_database_file.sh)
docs/                          product docs; docs/team/ is the AI team's working folder
prototype/index.html           the first clickable HTML prototype (historic)
.github/workflows/ci.yml       CI: database checks, function checks, Flutter tests, APK, Releases page
.claude/agents/                the AI team's role definitions
```

## Edge Functions

`billing-portal`, `billing-return`, `create-checkout`, `stripe-webhook` (subscriptions); `create-donation`, `stop-monthly-gift`, `pk-webhook` (donations); `payment-status`; `invite-staff`, `deactivate-staff`; `learner-login`; `livekit-token`, `livekit-webhook`; `push-dispatch`; `delete-account`. Shared code in `_shared/`. Office functions refuse with 403 "Enter your sign-in code first" when the office code rule is on and the session has no code.

## Important database ideas

- `private.is_office()` / `private.is_admin()` decide office power; with `office_mfa_required` on they also need an `aal2` session.
- Modules: `public.modules`, `public.module_settings`, `my_modules()`; triggers refuse switched-off actions with 42501.
- Time: every class is stored in UTC; families have a canonical IANA time zone (`private.canonical_tz`, R5-11).
- Audit: schedule, subscription and role changes go to `audit_log`.
- Health: `health_alerts` + `run_health_check()` every 15 minutes (if pg_cron exists).
- Deletion: `erase_parent` (service role only) keeps records as "Deleted family".
- Text limits: check constraints plus `private.guard_text_lengths` triggers that give plain messages.

## Quran player (relevant to the next request)

- `QuranAudioController` (`features/reader/quran_audio.dart`): `start(surah, ayah)`, pause, resume, next, previous, stop, repeat, `setRange(from, to, loops)`, sleep timer, reciter choice. Plays ayah by ayah from the reciter's URL pattern.
- `QuranPlayerBar` / `QuranPlayerHost`: the one bar shown under Quran screens; `AudioBar` in `quran_screens.dart`.
- `quran_media_session.dart`: lock-screen and notification controls, including Stop.
- Today the Quran space has tabs **Read**, **Listen**, **Saved**, **Search** (`companion_spaces.dart`). The surah reader already has a headphones button and "Listen from here" in an ayah's long-press menu; Listen is a separate tab with a reciter and surah list.
