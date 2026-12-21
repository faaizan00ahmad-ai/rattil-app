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
