# Developer log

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
