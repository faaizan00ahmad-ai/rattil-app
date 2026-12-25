# Round 4 · Code review · Learning side

Reviewer: `code-reviewer`. Scope: the code behind every screen of Parent, Learner, Quran Teacher, QC, Coordinator and Admin
(`app/lib/features/{parent,learner,teacher,qc,coordinator,admin,office,class_room,safeguarding,auth}`, `app/lib/shared`,
`app/lib/data`, `app/lib/core`) and the Supabase migrations, RPCs and RLS behind them. The Quran, Prayer and Dhikr companion is out of scope.

Each screen was followed widget → provider → repository (Demo and Supabase) → RPC or table → RLS. RPC bodies were read
as they are installed (`pg_get_functiondef` on a database built by `db_checks.sh`), so they show the latest
`create or replace`.

## Checks run

| Check | Result |
|---|---|
| `flutter analyze` | No issues found |
| `RATTIL_CI_DB=ci_codereview bash docs/team/db_checks.sh` | **DB CHECKS OK** (every probe PASSED, one-file install of 66 tables) |
| `flutter test -j 1` on 25 learning-side files (learner_flow, learner_app, coordinator_flow, admin_flow, qc_workspace, teacher_workspace, class_day_flow, chat, requests_flow, learning_walk, qa_phone_fit, onboarding_flow, office_batch1, office_ux, oversight, r3_safeguarding, ux_batch2, teaching_fixes, batch1_class_flow, any_time_of_day, app_flow, password_reset, r2_billing, meeting_links, modules) | **220 passed, 0 failed** |
| DB security posture: every `security definer` in `public`/`private` has `search_path`; every table has RLS; every view is `security_invoker`; `private` is not reachable by `anon` | All met |

### Tests I left that prove bugs (they fail now and pass once fixed)

| File | Proves | How to run |
|---|---|---|
| `app/test/zz_review_code_class_sheet_test.dart` | F-01 (cancel from the class sheet fails), F-02 (Join from the class sheet does nothing on a slow server) | `flutter test test/zz_review_code_class_sheet_test.dart` → 2 fail |
| `app/test/zz_review_code_timetable_dst_test.dart` | F-03 (Timetable Next/Previous week across a clock change) | `TZ=Europe/London flutter test test/zz_review_code_timetable_dst_test.dart` → 2 fail (passes under UTC, which is why CI never saw it) |
| `supabase/tests/zz_review_code_learning.sql` | F-04, F-05, F-06 (attendance month), F-07 (time zone) | `psql -h /var/tmp/rattilpg -p 54329 -U postgres -d ci_codereview -f supabase/tests/zz_review_code_learning.sql` → 5 holes; prints `ZZ REVIEW CODE LEARNING PASSED` once fixed. Not added to `db_checks.sh` (it would turn it red); the developer adds it there with the fix. |

## Findings by severity

| Severity | Count |
|---|---|
| P0 | 0 |
| P1 | 5 |
| P2 | 22 |
| P3 | 16 |
| **Total** | **43** |

`#n` = item n of the owner's code checklist (`docs/team/checklists/code_1000.txt`).

---

## Shared: the class sheet (Parent, Learner, Teacher and QC › Timetable › tap a class)

### F-01 · P1 · "Cancel this class" never cancels (#213, #880)
- **Where:** `app/lib/shared/class_actions.dart:107-112`, `:148-174`.
- **What:** `onPressed` calls `close()` (pops the sheet), then `await cancelOneClass(context, ref, item)` with the sheet's own `context` and `ref`. The confirm dialog still opens because the sheet is mid-animation. After the dialog's `await` the sheet is unmounted, so `ref.read(accountRepositoryProvider)` throws Riverpod's *"Using ref when a widget is about to or has been unmounted"*. `catch (e)` turns that into a SnackBar. The class stays booked and the parent sees a technical message. Same in demo and live.
- **Proof:** `zz_review_code_class_sheet_test.dart` › "Cancel this class from the class sheet cancels the class". The parent saw: `Using "ref" when a widget is about to or has been…`.
- **Fix:** take everything the action needs before closing, and do not use the sheet's `ref` after it:
  ```dart
  onPressed: () async {
    final container = ProviderScope.containerOf(context, listen: false);
    final host = Navigator.of(context).context;      // the page under the sheet
    close();
    await cancelOneClass(host, container, item);     // container.read(...) inside
  },
  ```
  Change `cancelOneClass(BuildContext, ProviderContainer, ClassItem)` to match. Keep the zz test as the regression test.

### F-02 · P1 · "Join class" in the class sheet does nothing on a real server (#213, #788)
- **Where:** `app/lib/shared/class_actions.dart:61-71` → `app/lib/shared/join_class.dart:22-34`.
- **What:** `close(); joinClass(context, item)` hands the sheet's context to `joinClass`. That function awaits `classLinkRepository.info()` (a network RPC) and then returns at `if (!context.mounted) return;`. Once the round trip takes longer than the sheet's close animation (about 200 ms, usual on mobile data from PK, UK or US), the sheet is gone, so nothing opens: no Meet, no "Please wait", no check-in. Demo answers at once, which is why no test caught it. Parent, Learner and Teacher all join from this sheet.
- **Proof:** `zz_review_code_class_sheet_test.dart` › "Join class from the class sheet still answers when the server is slow" (a fake server that answers in 800 ms).
- **Fix:** pass the host page's context: `final host = Navigator.of(context).context; close(); joinClass(host, item);`. Do the same for `StartClassSheet.open`, `AttendanceSheet.open` and `LessonLogScreen.open` in the same sheet. They work today only because they are synchronous.

### F-03 · P1 · Timetable "Next week" gets stuck and "Previous week" skips a week at the clock change (#62, #793)
- **Where:** `app/lib/shared/timetable_list.dart:79`, `:82` (also `:88`), and `app/lib/data/classes_repository.dart:216`, `:233`.
- **What:** the week moves by `_day.add(const Duration(days: 7))` on a local-midnight `DateTime`. Across the autumn change, 7×24 h lands on 23:00 the day before. From a Monday the strip stays on the same week, and from other days the selected day slips by one. In spring, "Previous week" from a Monday jumps back two weeks. UK, IE, US and CA families meet this twice a year. Staff (Pakistan, no DST) do not. `weekClassesProvider` has the same bug: its end `monday.add(Duration(days: 7))` is 23:00 Sunday in that week, so a Sunday 23:00–24:00 class (Monday 04:00 PKT) is in neither week.
- **Proof:** `TZ=Europe/London flutter test test/zz_review_code_timetable_dst_test.dart`. Expected Monday `1`, got `25`; expected `22`, got `15`.
- **Fix:** do calendar arithmetic on the date parts:
  ```dart
  DateTime _plusDays(DateTime d, int n) => DateTime(d.year, d.month, d.day + n);
  // :79 _go(_plusDays(_day, -7))   :82 _go(_plusDays(_day, 7))   :88 _plusDays(_monday, i)
  // classes_repository.dart:233  repo.between(monday, _plusDays(monday, 7))
  ```
  Add the zz test to CI with `TZ=Europe/London` (one extra CI step).

### F-08 · P2 · The 12-hour and 2-a-month cancel rule is hard-coded in the app but editable by the Admin (#8, #177)
- **Where:** `app/lib/shared/class_actions.dart:24`, `:142-146`, `:151-161`; the server reads `cancel_notice_hours` (0–72) and `makeup_credits_per_month` from `app_settings` (`20261260000100_team_told_on_cancel.sql:26-27`). The Admin edits them in `features/admin/settings_screens.dart:5`, `:9`.
- **What:** once the Admin changes either value, the parent is promised a makeup that the server refuses, or the reverse.
- **Fix:** add `cancelRulesProvider` that reads both keys (the settings repository already reads `app_settings`), and use it in the sheet text and in `cancelOneClass`. Delete the `cancelNoticeHours` constant.

### F-09 · P2 · Demo cancel ignores the notice rule and the monthly cap (Demo and Supabase disagree)
- **Where:** `app/lib/data/account_repository.dart:349-361`.
- **What:** `++_cancels <= 2 ? 'makeup_credit' : 'counts_as_taken'` counts per app run and never looks at the hours left. A class 1 hour away gives a makeup in the demo but counts as taken on the server.
- **Fix:** look up the class (`SampleData.find`), and use `makeup_credit` only if `startsAt - now >= cancel hours` and this learner's cancels this month are below the cap (key a map by learner and month).

### F-10 · P2 · A makeup credit from a late-month cancellation expires within days
- **Where:** `supabase/migrations/20261260000100_team_told_on_cancel.sql:35` (`expires_at = date_trunc('month', now()) + interval '1 month'`), and the credit count at `:24-26`.
- **What:** a cancel on the 30th gives a credit that ends at UTC midnight on the 1st. Only a Coordinator can book makeups (`book_makeup`), so it usually expires unused and the family loses a paid class. The month is also the UTC month, not the family's.
- **Fix:** in a new migration, `expires_at := greatest(date_trunc('month', now()) + interval '1 month', now() + make_interval(days => private.setting_int('makeup_min_days', 14)))`. Add the setting with its range.

---

## Session and sign-in (every role)

### F-11 · P2 · Sign out fails offline, and an expired session is never noticed (#187, #517, #76)
- **Where:** `app/lib/core/session.dart:273-280`; `app/lib/app.dart:35-37`.
- **What:** `signOut()` awaits `auth.signOut()`. gotrue removes the local session first, then rethrows the network error from the server call. So `clearAll()` and `state = null` never run: the person stays "signed in" on screen with no session, and the SQLite copy of the family's classes and messages stays on the phone. `confirmSignOut` does not catch the error either. Separately, `onAuthStateChange` handles only `passwordRecovery`. When a refresh token expires (`signedOut`), the app keeps the role and serves cached data (see F-14), and the person is never asked to sign in again.
- **Fix:**
  ```dart
  Future<void> signOut() async {
    try { if (AppConfig.hasBackend && state?.demo == false) { await push.unregister(); await auth.signOut(); } }
    catch (_) {/* local session is already gone */}
    finally { await db.clearAll(); await clearReportDrafts(); state = null; }
  }
  ```
  In `app.dart`, `if (s.event == AuthChangeEvent.signedOut && ref.read(sessionProvider)?.demo == false) ref.read(sessionProvider.notifier).forgetLocal();`.

### F-12 · P2 · The Supabase session sits in plain SharedPreferences (#883)
- **Where:** `app/lib/main.dart:16-19` (`Supabase.initialize` with the default storage).
- **What:** the refresh token of a parent, a child or an Admin is stored unencrypted. On a rooted or shared phone it can be read.
- **Fix:** add `flutter_secure_storage` and pass `authOptions: FlutterAuthClientOptions(localStorage: SecureSessionStorage())`, a 20-line `LocalStorage` adapter. Tech-stack should approve the package.

### F-13 · P2 · No global error handler or crash reporting (#88, #89, #895, #896)
- **Where:** `app/lib/main.dart:10-27`.
- **What:** no `FlutterError.onError`, no `PlatformDispatcher.instance.onError`, no zone. Unawaited futures that fail (for example `markRead` in F-30) and build errors are lost in release, so nobody learns of bugs like F-01 and F-02.
- **Fix:** set both handlers in `main()` to log through one `reportError(e, st)`, a stub now, wired to the crash tool tech-stack picks.

### F-29 · P2 · A learner's login is a guessable username and a 6-digit PIN (#506, #509)
- **Where:** `supabase/functions/learner-login/index.ts:21` (`/^[0-9]{6,12}$/`), `:52` (username = name + 4 random digits).
- **What:** "aisha" plus 9000 suffixes times 10⁶ PINs, with only Supabase's per-IP limit in the way. These are children's accounts.
- **Fix:** make sure Supabase Auth rate limits are on (tech-stack, config). In the app, ask for 8 digits for a new PIN (`learner_form` and the edge function regex). Lock a learner login after 10 failed tries with a server counter (small RPC plus a check in a `before sign-in` hook), or at least alert the parent.

### F-31 · P3 · A bad deep link to `/login/<x>` crashes the router (#890)
- **Where:** `app/lib/core/router.dart:57` (`LoginEntry.values.byName(...)` throws `ArgumentError`).
- **Fix:** `LoginEntry.values.asNameMap()[state.pathParameters['entry']] ?? LoginEntry.parent`.

---

## Data layer used by every Today and Timetable

### F-14 · P2 · Every class-list failure falls back to the offline copy in silence (#76, #182)
- **Where:** `app/lib/data/classes_repository.dart:76-78`.
- **What:** `catch (_) {}` swallows RLS denials, schema errors and an expired session, then shows the SQLite copy as if live. The user never sees "offline" or an error, and the copy may be days old.
- **Fix:** catch only `SocketException`/`TimeoutException`/`ClientException` (offline). Rethrow everything else. Return `(items, fromCache: true)` and show a small "Offline · last updated …" line on Today and Timetable.

### F-15 · P2 · The parent's "Learner view" filters by name, not id
- **Where:** `app/lib/core/learner_focus.dart:14`; filters at `app/lib/data/classes_repository.dart:211`, `qc_repository.dart:541`, `:550`, `reports_repository.dart:599`, `chat_repository.dart:223`; set at `features/parent/parent_home_screen.dart:76,81`.
- **What:** two children with the same name (a family with twins named after grandparents) see each other's classes, reports and chat in "Learner view". A name edit between loads also breaks the filter.
- **Fix:** keep `(studentId, name)` in `LearnerFocus` and filter on `studentId` (`ClassItem.studentId`, `ClassReport.studentId`, `ChatInboxItem.studentId` exist). Demo items need their `demo-<Name>` ids, which they already have.

### F-16 · P2 · Reports and homework lists are cut off silently (#158, #160, #431, #449)
- **Where:** `app/lib/data/reports_repository.dart:225-229` (30 days, `limit(100)`); `app/lib/data/homework_repository.dart:36` (no filter and no limit, all history); `data/homework_repository.dart:96-106` builds the QC's "last homework" from that capped list.
- **What:** a QC with 10 learners has about 200 classes in 30 days. The Reports tab and the daily report's "last homework" lose the older half with no sign. `homework_checks` grows without end and PostgREST cuts it at 1000 rows (the server default).
- **Fix:** `recent()` pages by `starts_at` (keyset, `lt('starts_at', lastSeen)`) with "Show older". `checks()` takes the session ids on screen (`.inFilter('session_id', ids)`). `previousHomeworkProvider` calls a small query for the learner's last class with homework (`.eq('student_id', …).lt('starts_at', before).not('homework','is',null).order(...).limit(1)`).

### F-17 · P2 · Teacher Today fires 4 requests per class every 15 seconds (#428, #207)
- **Where:** `app/lib/features/teacher/teacher_today_screen.dart:55-73` (timer) and `:126-137` (`acceptedAtProvider`, `reportProvider` per class), plus the per-card `classLinkProvider` and `checkInsProvider`. The QC Today has the same pattern.
- **What:** 10 classes give about 40 RPC and select calls every 15 s per Teacher during the shift, multiplied by the staff on the night. The server load grows with every learner.
- **Fix:** one RPC `my_shift_board(p_from, p_to)` that returns each class with accepted_at, check-ins, link state and remarks/report flags. One provider keyed by shift, invalidated by the tick.

### F-18 · P2 · Every Realtime change refetches whole screens, with no debounce
- **Where:** `app/lib/core/live_data.dart:39-44`, used by `teacher_today_screen.dart:106`, `role_shell.dart:159` and the office screens.
- **What:** on the Coordinator's and Admin's Classes tab, every change to any class (a check-in, a link, a status) re-runs `class_monitor` for the whole day. On a busy night that is a refetch every few seconds per office user.
- **Fix:** coalesce ticks: `Timer? pending; void tick() { pending ??= Timer(const Duration(seconds: 3), () { pending = null; controller.add(++n); }); }`, and cancel `pending` in `onDispose`.

---

## QC

### QC › Team (attendance month)

#### F-04 · P1 · The QC can submit the current month before it ends, which locks the rest of the month (#36, #756)
- **Where:** `supabase/migrations/20261222000000_qc_workspace.sql:111` (`submit_attendance_month`: no month-ended check; `attendance_month_status` counts only classes before `now()`); `app/lib/features/qc/team_attendance_screen.dart:128-133` (shows **Submit** for the current month as soon as the past classes are marked).
- **What:** on the 10th, with every class so far marked, Submit succeeds and the Admin is told. `guard_attendance_lock` then refuses every later mark for that month, so the QC cannot mark the next 20 days and payroll is wrong until the Admin reopens the month.
- **Proof:** `zz_review_code_learning.sql` holes 2 and 2b.
- **Fix:** server, in a new migration: `if date_trunc('month', p_month) >= date_trunc('month', now()) then raise exception 'submit after the month ends' using errcode='22023'; end if;`. App: no Submit when `isCurrent`. Show "Submit opens on 1 <next month>".

#### F-05 · P2 · Attendance can be marked for a class that has not happened (#36, #529)
- **Where:** `supabase/migrations/20261223000100_attendance_qc_only.sql:34` (`record_attendance`), and the older `mark_attendance`.
- **What:** a QC can mark a learner or the Teacher present days ahead. `staff_month_activity` counts present (and unmarked) classes for pay.
- **Proof:** `zz_review_code_learning.sql` hole 1.
- **Fix:** `if now() < (select starts_at from public.class_sessions where id = p_session_id) - interval '15 minutes' then raise exception 'mark attendance once the class starts' using errcode='22023'; end if;` in both functions (the app's Attendance button opens at −15 min).

#### F-06 · P2 · After a QC change mid-month, the new QC can never submit the month (#541)
- **Where:** `private.team_people_follow` (`20261253000200_class_people.sql:51-63`) moves only future classes to the new QC. `private.is_class_qc` checks `class_sessions.qc_id`, but `attendance_month_status` and `submit_attendance_month` work by team.
- **What:** the old QC's unmarked past classes still count as "not marked" for the team, the new QC may not mark them (42501), and the old QC no longer sees the team. Only the Admin can unblock it.
- **Proof:** `zz_review_code_learning.sql` hole 3.
- **Fix:** `team_people_follow` also moves `qc_id` on classes of the team in months not yet submitted that have no student mark: `... or (starts_at <= now() and not private.attendance_locked(id) and not exists (select 1 from public.attendance a where a.session_id = id and a.attendee='student'))`.

#### F-19 · P2 · The Admin's "Attendance sheets" mixes every team into one sheet
- **Where:** `app/lib/features/qc/team_attendance_screen.dart:24-26` (admin mode), `:141-144`, `:217`; `data/reports_repository.dart:293-305` (`month()` has no team filter).
- **What:** for the Admin, `month()` returns every team's classes. The "Quran Teacher" card shows the first Teacher's name with totals across all teams, and the learner table mixes teams. Wrong figures on the screen used for payroll.
- **Fix:** in admin mode, pick a team first: `month(month, teamId:)` with `.eq('team_id', teamId)`, and one sheet per team card.

### QC › Today › class report

#### F-23 · P3 · Minutes taught: empty is sent as 0, and a big number shows a Postgres error (#72, #84, #407)
- **Where:** `app/lib/features/qc/class_report_screen.dart:212` (`int.tryParse(_minutes.text) ?? 0`); `daily_reports.minutes_taught smallint` with no check.
- **What:** families read "0 minutes taught". Typing 40000 gives `smallint out of range`.
- **Fix:** send `null` when empty. Validate 1–180 in the form. Migration: `check (minutes_taught between 0 and 300)`, and `send_daily_report` raises a plain message.

#### F-24 · P3 · "Send after HH:MI UTC" is shown to Pakistan staff (#84)
- **Where:** `supabase/migrations/20261258000100_class_flow.sql:207` (`send_daily_report`, `to_char(v_ends, 'HH24:MI "UTC"')`).
- **Fix:** `private.time_for(auth.uid(), v_ends)`, as `cancel_class` does.

#### F-25 · P3 · `setState` after `await` without a `mounted` check
- **Where:** `features/qc/class_report_screen.dart:223-228` (catch blocks), `features/qc/attendance_sheet.dart:110-116`, `features/qc/start_class_sheet.dart:132`.
- **What:** if the QC closes the sheet during the request, `setState() called after dispose`.
- **Fix:** `if (!mounted) return;` before each `setState` in catch and after-await paths.

### QC › Today › Attendance sheet

#### F-26 · P3 · The learner's and the Teacher's marks are two separate calls (#96, #436)
- **Where:** `app/lib/features/qc/attendance_sheet.dart:106-108`.
- **What:** if the second call fails, the learner's mark is saved, the Teacher's is not, and the sheet shows an error as if nothing was saved.
- **Fix:** one RPC `record_class_attendance(p_session_id, p_student_mark, p_joined, p_left, p_teacher_mark)` in one transaction.

---

## Quran Teacher

Today: F-17. Remarks (`save_lesson_log`): see F-32. Join from Timetable: F-02.

### F-32 · P3 · Remarks: the Teacher's and the QC's saves overwrite each other (#206)
- **Where:** `save_lesson_log` (`20261220000200_class_day.sql`), the `on conflict do update` of every field.
- **What:** both may edit. The last save wins with no warning, so a QC's quick fix can wipe the Teacher's notes written at the same time.
- **Fix:** pass `p_expected_updated_at`. Raise `40001 'someone changed these remarks; reload'` when it differs. The form reloads and shows the message.

---

## Parent and Learner

### Parent › Onboarding / profile

#### F-07 · P1 · Any text is saved as the family's time zone, which breaks payment, webhooks, allotment and makeups (#36, #380, #407)
- **Where:** `private.submit_onboarding_checked` (`20261257000100_enrol_keeps_reader.sql`, saves `p_timezone` unchecked); RLS and the column grant let a parent `update profiles set timezone` (`profiles` "edit own profile"); used by `private.family_timezone` in `checkout_plan`, `stripe_invoice_failed`, `stripe_subscription_changed`, `confirm_allotment`, `book_makeup`, `makeup_slots`, `family_today`.
- **What:** with a zone Postgres does not know (a new IANA name the phone has but the server's tzdata does not, or any edited value), `checkout_plan` raises `time zone "…" not recognized`. The parent cannot pay, the Stripe webhooks for that family fail, the Coordinator cannot allot, and makeups cannot be booked.
- **Proof:** `zz_review_code_learning.sql` hole 4.
- **Fix:** migration: `create function private.valid_tz(text) returns boolean ... select exists (select 1 from pg_timezone_names where name = $1)`, `alter table profiles add constraint profiles_timezone_known check (timezone is null or timezone = '' or private.valid_tz(timezone)) not valid;` plus a trigger, since checks cannot call non-immutable functions. Use a `before insert or update of timezone` trigger that raises `22023 'unknown time zone'`. In `submit_onboarding_checked`, fall back to `Europe/London` (GB/IE) or `America/New_York` (US/CA) when unknown. `family_timezone` should also fall back when `not valid_tz`.

#### F-27 · P3 · Onboarding is not idempotent: a lost answer plus a retry adds the learners twice (#486)
- **Where:** `private.submit_onboarding_checked` (inserts students every call); the app's `_busy` (`onboarding_screen.dart:249-269`) guards only double taps.
- **Fix:** take `p_request_id uuid` from the app (made once per form) and store it on `families`. Return early when it was already used.

#### F-33 · P3 · The phone number is free text (#946)
- **Where:** `features/parent/onboarding/onboarding_screen.dart:124-126`; `submit_onboarding_checked` saves `trim(p_phone)`.
- **Fix:** check `^\+?[0-9 ()-]{7,20}$` in the form and the RPC. Store E.164 with the country's code (GB +44, IE +353, US/CA +1).

### Learner and Parent › Homework

#### F-20 · P2 · Done/Undo sends a notice to the Teacher, QC and parent on every tap (#575)
- **Where:** `supabase/migrations/20261222000400_learner_app.sql:24` (`set_homework_done`: every `p_done = true` notifies); `features/learner/learner_tabs.dart:42-77`.
- **What:** a child toggling "I've done it / Undo" ten times sends 30 push notices.
- **Fix:** notify only when no `homework_checks` row existed in the last 24 hours (`if not exists (select ... where session_id = p_session_id and done_at > now() - interval '1 day')` before the delete and insert). Keep the row's first `done_at` on re-mark.

### Parent and Learner › Messages (chat)

#### F-21 · P2 · A former Teacher or QC can still read and write the family's chat for up to about 2 months (#541)
- **Where:** `private.can_see_student` (`20261253000200_class_people.sql:98`, the branch "taught a class since last month"), used by `private.can_see_thread` (`20261222000200_teacher_workspace.sql:123`) and the `chat_messages` select and insert policies.
- **What:** after a learner moves teams, the old staff keep the thread, including the family's new messages to the new team, and can post. `notify_chat` tells only the current team, so nobody sees old staff posting.
- **Fix:** `can_see_thread` for staff only through the current team (`e.status in ('active','paused') and e.team_id in (select private.my_team_ids())`). Keep the wider `can_see_student` for reports only.

#### F-30 · P3 · Chat: unhandled futures, and the stream dies offline (#87, #213)
- **Where:** `app/lib/shared/chat_screens.dart:103`, `:108` (`_repo.markRead(...)` not awaited, no catch); `app/lib/data/chat_repository.dart:91` (`chat_participants` throws offline after the cached messages were shown, and the `StreamBuilder` shows an error over them).
- **Fix:** `unawaited(_repo.markRead(id).catchError((_) {}))`. Wrap the participants call in `try/catch` and fall back to an empty name map ("Academy"), so the cached thread stays.

---

## Coordinator

### Coordinator › Requests

#### F-22 · P2 · "Escalate" and "Resolve" in the Requests inbox skip the complaint rules and the history (#23, #484)
- **Where:** `app/lib/shared/request_inbox.dart:62-80` → `handle_request` (`20261223000400_complaint_access.sql:121`).
- **What:** (a) "Escalate" only sets `status = 'escalated'`. `level` stays, nobody is notified, yet the app says "Escalated to the office." (b) `handle_request` writes no `request_events`, so the family's timeline and the audit miss the action. (c) A Coordinator (`is_office`) can resolve a level-3 (Admin) complaint here, which `request_action` refuses. (d) An empty reply notifies the parent with an empty body.
- **Fix:** route the inbox through `request_action` (`'escalate'`, `'resolve'`, with a required note). In a migration, make `handle_request` refuse `type = 'complaint'` and insert a `request_events` row for every other type.

#### F-34 · P3 · Makeup slots ignore academy holidays and use the family's weekday
- **Where:** `public.makeup_slots` (`20261259000100_office_batch1.sql:262`).
- **What:** slots are offered on academy holidays (`create_sessions` skips them). The Mon–Fri filter is on the family's local day, while the timetable uses the shift's (Pakistan) day.
- **Fix:** add `and not exists (select 1 from public.academy_holidays h where h.day = (x.s at time zone sh.timezone)::date)` and filter `isodow` in `sh.timezone`.

---

## Coordinator and Admin (office)

### Classes and QCs tabs

#### F-28 · P2 · Past classes are credited to whoever is on the team today
- **Where:** `public.class_monitor` (`20261232000200_monitor_in_app_start.sql:73`, `tp.full_name` and `t.qc_id` from `teams`); `public.qc_scorecard` (`20261259000100_office_batch1.sql:159`, grouped by the current team's QC).
- **What:** after a staff change, last week's late starts and missing reports show under the new QC's name and score, and the old QC's record looks clean. `class_sessions.teacher_id`/`qc_id` hold the right people since `20261253000200_class_people.sql`.
- **Fix:** use `coalesce(cs.teacher_id, t.teacher_id)` and `coalesce(cs.qc_id, t.qc_id)` (and their profiles) in both functions. Group the scorecard by `cs.qc_id`.

#### F-35 · P3 · Admin Overview "Classes today" is a UTC day; staff work a noon-to-noon PKT shift
- **Where:** `public.admin_dashboard` (`20261253000400_cooling_off_refunds.sql:272`, `date_trunc('day', now())`).
- **Fix:** use the shift bounds (`noon PKT` today, or yesterday before noon), the same as `shiftAt()` in `core/shift.dart`.

## Admin

### F-36 · P2 · Reading safeguarding concerns is not logged (#500)
- **Where:** `safeguarding_concerns` select policy and `safeguarding_concerns_list` (`20261269000100_safeguarding.sql`); no audit insert.
- **What:** child-protection records can be read with no trace of who opened which.
- **Fix:** read concerns only through `safeguarding_concerns_list` / a `get_concern(id)` RPC that inserts `audit_log (actor_id, table_name='safeguarding_concerns', row_id, action='read')`. Drop the direct select policy.

### F-37 · P2 · No multi-factor sign-in for Admin and office accounts (#507)
- **Where:** `features/auth/login_screen.dart` (password only); Supabase MFA (TOTP) is not used.
- **What:** one phished Admin password opens payroll, refunds, every family and the safeguarding switch.
- **Fix:** enable Supabase TOTP MFA. For `admin` and `coordinator`, require AAL2: after the password, ask for the code (`auth.mfa.challengeAndVerify`). Server: `private.is_office()` also checks `(auth.jwt()->>'aal') = 'aal2'` once rolled out.

### F-38 · P2 · No forced-update path (#899)
- **Where:** nothing reads a minimum app version (`grep min_app_version` finds nothing).
- **What:** RPC signature changes (several this round) break old APKs with raw errors, and there is no way to tell staff to update.
- **Fix:** `app_settings.min_app_version`. Read it in `main()` after `Supabase.initialize`, compare with `AppConfig.appVersion`, and show a blocking "Update Rattil" page.

## Maintainability and hygiene (all roles)

### F-39 · P3 · Oversized files (#47, #107, #108)
`features/admin/admin_screens.dart` (1254 lines: dashboard, staff, teams, payroll in one file), `data/scholars_repository.dart` (1506), `data/donations_repository.dart` (1109), `data/admin_repository.dart` (1045), `features/office/oversight_screens.dart` (781).
**Fix (first task):** split `admin_screens.dart` into `admin_dashboard_screen.dart`, `staff_screen.dart`, `team_form.dart` and `payroll_screen.dart`, with no behaviour change, under the existing admin tests.

### F-40 · P3 · Raw server messages shown to users, and error mapping copied 7 times (#38, #84, #155)
- **Where:** `e is PostgrestException ? e.message : …` in `learner_tabs.dart:27`, `teacher_today_screen.dart:96`, `meeting_links_screen.dart`, `staff_person_screen.dart`, `safeguarding_screens.dart`, `oversight_screens.dart`, and 22 `on PostgrestException catch (e) … e.message`. The app also matches text: `coordinator/requests_screen.dart:96` (`e.message.contains('overlap')`).
- **What:** Postgres internals (`duplicate key…`, `smallint out of range`, `time zone … not recognized`) reach the screen. Matching on text breaks when wording changes.
- **Fix:** one `userMessage(Object e)` in `shared/text_dialog.dart` that maps `e.code` (`42501` → "You can't do this", `23P01`/`23505` → a clash message, `22023` → the server's message, anything else → `friendlyError`). Match `e.code == '23P01'`, not text.

### F-41 · P3 · Free text without server limits (#380, #382)
`lesson_logs` (lesson, refs, mistakes, homework, teacher_notes), `daily_reports.qc_notes`, `students.full_name`, `profiles.full_name`, `report_concern.p_context` have no length check. **Fix:** a migration adding `check (char_length(x) <= N)` (notes 4000, names 120, refs 200), and `pg_column_size(p_context) < 8192` in `report_concern`.

### F-42 · P3 · Duplicate index, and none for office day queries (#414, #416)
`class_sessions_enrollment_id_starts_at_idx` duplicates the unique `class_sessions_one_per_start` (same columns). Office range scans (`class_monitor`, `admin_dashboard`) filter only on `starts_at`. **Fix:** `drop index class_sessions_enrollment_id_starts_at_idx; create index class_sessions_starts_at on class_sessions (starts_at);`.

### F-43 · P3 · QC report drafts stay on the phone after sign-out (#187)
`features/qc/class_report_screen.dart:25-41`: `report_draft.<classId>` in SharedPreferences (QC notes about a child) is never cleared at sign-out. **Fix:** `ReportDrafts.clearAll()` (remove keys starting `report_draft.`), called from `signOut` (F-11).

(F-ids are not in severity order; they are stable ids for the backlog.)

---

## Checklist audit (owner's code checklist, code-reviewer areas)

Scope: learning-side code plus shared `core`, `data` and `supabase`. Gaps cite the finding that holds the fix. Gaps without a finding above are given here in full.

### Code quality 1–125
Applies: all of it, to Dart and SQL.
**Gaps:**
- #8 P2: F-08.
- #23 P3: F-22 ("Escalated to the office" names a status that does not escalate).
- #36 P1/P2: F-04, F-05, F-07.
- #38 P3: F-40.
- #47, #107, #108 P3: F-39.
- #72 P3: F-23.
- #76 P2: F-14, F-11.
- #84 P3: F-40, F-24.
- #87 P3: F-30.
- #88, #89 P2: F-13.
- #90 P3: Supabase calls have no timeouts except `joinClass` check-in (`join_class.dart:40`) and the report lookup (`:72`). **Fix:** one `withTimeout()` wrapper (15 s) in the Supabase repositories (`classes_repository.dart:51`, `reports_repository.dart:226`, `qc_repository`, `chat_repository.dart:60`), so loading states always end.
- #96 P3: F-26.

**Met:** 1–7, 9, 10, 12–22, 24, 26–35, 37, 39–46, 48–65, 67–71, 73–75, 77–83, 85, 86, 91–95, 97–106, 109–113, 117, 119–124.
**N/A:** 11, 25 (formatting and CI style are the tech-stack area, and the team rule is no `dart format`); 66 (hand-written `fromJson` by choice; Dart type generation for Supabase is a tech-stack decision); 114–116, 118, 125 (process and tooling: project manager and tech-stack).

### Architecture 126–150
Applies: the app's layering and the Supabase backend.
**Gaps:** #141 P2: F-14 (partial failure looks like success).
**Met:** 126, 127, 129–135, 137–139, 142, 145.
**N/A:** 128, 136, 140, 143, 144 (one managed backend, no separate services or event bus); 146–150 (records, diagrams and tool choices: tech-stack).

### API design 151–175
Applies: RPCs and PostgREST reads.
**Gaps:**
- #155 P3: F-40 (match on SQLSTATE, not text).
- #158, #160 P2: F-16.

**Met:** 151, 154, 157, 161, 163, 164, 172.
**N/A:** 152, 153, 156, 159, 162, 165–171, 173–175 (HTTP verbs, status codes, headers, versioning and docs come from PostgREST and Supabase; there is no public API).

### State management 176–200
**Gaps:** #187 P2: F-11, F-43.
**Met:** 176–183, 185, 186, 188, 189, 191–193, 195–200.
**N/A:** 184 (mobile; deep links are go_router paths), 190 (no reducers; Riverpod notifiers), 194 (no browser tabs).

### Concurrency and async 201–225
**Gaps:**
- #206 P3: F-32.
- #213 P1: F-01, F-02, F-30.
- #214 P3: `teacher_today_screen.dart:91-99` `_acceptAll` stops at the first failed class and reports only the error. **Fix:** accept each, collect failures, and say "Accepted 4 of 5; Aisha's class was moved".
- #225 P3: no test drove a slow server or a closing sheet before this round. Keep the zz tests (F-01, F-02) as the pattern.

**Met:** 201, 203, 204, 207, 208, 210, 212, 218, 219.
**N/A:** 202, 205, 209, 211, 215–217, 220–224 (no worker pools, queues, distributed locks or long jobs on the learning side; Postgres and Supabase manage connections).

### Components and frameworks 326–350
**Gaps:**
- #337 P2: F-13.
- #342 P3: `team_attendance_screen.dart:89-163` and `:233-260` build every class of the month at once in a `GutterList`. **Fix:** a `ListView.builder` (or `SliverList`) for "Every class".

**Met:** 326–335, 338, 343–350.
**N/A:** 336 (hooks: Riverpod providers do this), 339–341 (server rendering and hydration: web only).

### Frontend performance 351–375
**N/A:** 351–375 (web bundle, DOM and asset items). The phone's performance is tech-stack's area. F-17 and F-18 are the learning-side load issues.

### Backend 376–400
**Gaps:** #380, #382 P1/P3: F-07, F-41.
**Met:** 376–379, 381, 397, 398.
**N/A:** 383–396, 399, 400 (managed PostgREST and edge runtime; no uploads, streams or own servers on the learning side).

### Database 401–450
**Gaps:**
- #407 P1/P3: F-07, F-23.
- #414, #416 P3: F-42.
- #428 P2: F-17.
- #431, #449 P2: F-16.
- #436 P3: F-26.

**Met:** 401–406, 408–413, 415, 417–420, 422–427, 429, 432–435, 437, 438, 440, 441, 445, 447.
**N/A:** 421, 442–444, 446, 448, 450 (no partitioning, replicas, search engine or ORM at this size); 430 (slow-query logging is a Supabase setting: tech-stack); 439 (no long multi-row transactions that deadlock on the learning side).

### Data 476–500 (backup and data handling; 451–475 caching is tech-stack)
**Gaps:**
- #484 P2: F-22.
- #486 P3: F-27.
- #500 P2: F-36.

**Met:** 487, 488, 490, 492, 493, 495, 497, 498.
**Not checked this round:** 489 (field encryption of safeguarding text), 491 (automatic retention deletion).
**N/A:** 476–482 (backups and recovery: tech-stack operations); 483 (payment reconciliation: billing, outside the learning side); 485 (no imports); 494, 496, 499 (data-flow docs, transfer checksums and production edit approvals: operations).

### Security 501–600 (601–625 security operations is tech-stack)
**Gaps:**
- #506, #509 P2: F-29.
- #507 P2: F-37.
- #517 P2: F-11.
- #541 P2: F-21, F-06.
- #543 P3: permission denials (`42501`) are not logged anywhere. **Fix:** `private.deny(text)`, which inserts into `audit_log (action='denied')` and raises; use it in the RPCs' `42501` branches, starting with `record_attendance`, `send_daily_report`, `request_action` and `set_class_link`.
- #575 P2: F-20.

**Met:** 501–505, 510–512, 516, 518–540, 548–554, 556–559, 566, 568, 573, 574, 576, 583–594, 597, 599.
**Not checked:** 542, 544–547, 577–582, 600 (account reviews, key scope and rotation, secret stores: operations, tech-stack).
**N/A:** 508 (passkeys: after MFA, F-37); 513–515, 555, 560–565, 567 (cookies and browser headers: no web app); 569–572 (no uploads on the learning side); 595, 596, 598 (CI and cloud credentials: tech-stack).

### Unit and integration tests 751–800
**Gaps:**
- #788 P2: F-02 (no slow-network test).
- #789 P3: no test that Today falls back to the SQLite copy and says so (F-14). **Fix:** a test with a `ClassesRepository` whose server throws `SocketException`.
- #793 P1: F-03 (nothing runs in a DST zone). **Fix:** a CI step `TZ=Europe/London flutter test test/zz_review_code_timetable_dst_test.dart test/any_time_of_day_test.dart`.

**Met:** 751–772, 776–780, 784, 798, 800.
**N/A:** 773–775 (property, fuzz and mutation tests: not worth it yet); 781 (billing sandboxes: billing); 782, 783, 785–787, 790, 794–797, 799 (browsers, devices, visual, accessibility, upgrade, deploy and production checks: designer and tech-stack); 791, 792 (one language, left-to-right UI; Arabic is companion text).

### Mobile app code 876–900
**Gaps:**
- #883 P2: F-12.
- #890 P3: F-31.
- #895, #896 P2: F-13.
- #899 P2: F-38.

**Met:** 876–882, 884–887, 892, 894.
**Not checked:** 888, 889 (camera and microphone prompts for in-app video: needs a device).
**N/A:** 891 (no WebView on the learning side); 893, 897, 898, 900 (build size, minimum OS and API checks, cross-platform: tech-stack).

### Desktop software 901–925
**N/A:** all of it (no desktop app).

### Internationalization 926–950
Applies only in part: the owner wants plain British English (`core/app_locale.dart`), with money in GBP, EUR, USD and CAD.
**Gaps:** #946 P3: F-33.
**Met:** 927 (the `plural()` helper), 929–935, 945, 947–950.
**N/A:** 926, 928, 936–944 (one language by the owner's rule: no translation keys, bidi UI or translator workflow yet).

---

## Top 15 (priority order, one developer task each)

1. **F-01:** fix "Cancel this class" from the class sheet: container and host context taken before `close()`. Keep `zz_review_code_class_sheet_test.dart`.
2. **F-02:** "Join class" (and Start, Attendance, Remarks) from the class sheet use the host page's context. Same zz test.
3. **F-07:** validate time zones on `profiles` and in `submit_onboarding_checked`, and make `family_timezone` fall back. Probe 4 of `zz_review_code_learning.sql`.
4. **F-04:** refuse submitting a month that has not ended (server), and hide Submit for the current month (app). Probe 2.
5. **F-03:** calendar-day arithmetic in `timetable_list.dart` and the week providers, plus the `TZ=Europe/London` CI step.
6. **F-05:** no attendance marks before the class starts (`record_attendance`, `mark_attendance`). Probe 1.
7. **F-06:** `team_people_follow` moves unmarked past classes in open months to the new QC. Probe 3.
8. **F-11 + F-43:** sign-out always clears (try/finally, drafts too), and handle the `signedOut` auth event.
9. **F-22:** Requests inbox goes through `request_action`, and `handle_request` refuses complaints and logs events.
10. **F-21:** chat access for staff only through the current team.
11. **F-08 + F-09:** cancel rule read from settings in the app, and the demo follows the same rule.
12. **F-14:** classes fall back to the cache only when offline, and say "Offline · last updated".
13. **F-15:** Learner view filters by learner id, not name.
14. **F-16:** paginate `recent()`, scope `homework_checks` to the classes on screen, and give the QC's "last homework" its own query.
15. **F-13:** global error handlers in `main.dart` (then F-12 secure session storage as the next task).

## Notes for memory
None. Nothing in this review came from the user's memory.
