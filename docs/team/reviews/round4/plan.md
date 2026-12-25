# Round 4 plan

By the project manager, 2026-12-25. Inputs: `ui_ux.md`, `code.md`, `tech_stack.md` and `product.md` in this folder (each with its checklist audit), `qa_verify_r4.md`, `dev_log.md` and `backlog.md`. The full items, with acceptance criteria, are in `docs/team/backlog.md` ("This round (R4)" at the top, "Round 4 items" near the end). Each developer prompt is in `docs/team/dev_prompts/`.

**Deadline.** The UK subscription rules start on 1 Jan 2027. Batch 0 and Batch 1 run first, and both must finish by 29 Dec.

## How the batches work

- Two developers work at once. Developer A takes the item that changes the database (or the workflows). Developer B takes the app-only item.
- In each batch the two items touch different files. Each prompt lists the other developer's files as out of bounds.
- Only Developer A edits `docs/team/db_checks.sh`, `.github/workflows/ci.yml` and `dist/rattil_database.sql`. At most one migration is written per batch, and migrations are numbered in batch order.
- Both developers append to `docs/team/dev_log.md`, at the end only. The lead resolves any clash there when merging.
- Run the batches in order. Later batches build on earlier ones:
  - R4-5's attendance functions are the base for R4-11.
  - R4-5's month rule comes before R4-6 hides Submit.
  - R4-2 moves hole 4 out of the probe before R4-5 renames it.
  - R4-3 makes `warn` charcoal before R4-8, R4-10 and R4-12 use it.
- After each batch the lead merges it, runs `flutter analyze`, the full `flutter test -j 1` and `bash docs/team/db_checks.sh`, and then starts the next batch.

## Batches in order

### Batch 0: QA, the UK payment gate (before 29 Dec)
- Prompt: `docs/team/dev_prompts/R4-0-qa-uk-gate.md` (QA agent, not a developer).
- It re-verifies B-009, B-016, B-017, B-018, B-020 and B-021.
- Results go in `docs/team/qa_verify_r4.md` ("UK payment gate (round 4)"), with the statuses in `backlog.md`.
- It runs at the same time as Batch 1. It changes no code.

### Batch 1
- **Developer A: R4-2 (B-275), a family's time zone is always one the server knows (P1).** Prompt: `dev_prompts/R4-2.md`.
  - Files: new `supabase/migrations/20261270000100_family_timezone_guard.sql`, new `supabase/tests/family_timezone_check.sql`, `supabase/tests/zz_review_code_learning.sql` (removes hole 4), `docs/team/db_checks.sh`, `.github/workflows/ci.yml`, `dist/rattil_database.sql`.
- **Developer B: R4-1 (B-274), "Cancel this class" and "Join class" work from the class sheet (P0).** Prompt: `dev_prompts/R4-1.md`.
  - Files: `app/lib/shared/class_actions.dart`; `app/test/zz_review_code_class_sheet_test.dart` renamed to `app/test/class_sheet_actions_test.dart`.

### Batch 2
- **Developer A: R4-5 (B-278), attendance month rules on the server (P1).** Prompt: `dev_prompts/R4-5.md`.
  - Files: new `supabase/migrations/20261270000200_attendance_month_rules.sql`; `supabase/tests/zz_review_code_learning.sql` renamed to `supabase/tests/attendance_month_check.sql`; any existing check that marked a future class; `docs/team/db_checks.sh`, `.github/workflows/ci.yml`, `dist/rattil_database.sql`; `app/lib/data/reports_repository.dart` and `app/lib/data/qc_repository.dart` (demo parts); new `app/test/attendance_rules_test.dart`.
- **Developer B: R4-3 (B-276), no amber: the "needs you" pill and marks turn ink (P1).** Prompt: `dev_prompts/R4-3.md`.
  - Files: `app/lib/core/theme.dart`; new `app/test/no_amber_test.dart`; `app/test/ux_batch2_test.dart` and `app/test/office_batch1_test.dart` (the `warn` lines).

### Batch 3
- **Developer A: R4-9 (B-282), release workflow level with CI, the clock-change test step and go-live checklist fixes (P1).** Prompt: `dev_prompts/R4-9.md`.
  - Files: `.github/workflows/release.yml`, `.github/workflows/ci.yml`, `docs/team/go_live_checklist.md`.
- **Developer B: R4-4 (B-277), Timetable weeks move by calendar days across clock changes (P1).** Prompt: `dev_prompts/R4-4.md`.
  - Files: `app/lib/shared/timetable_list.dart`, `app/lib/data/classes_repository.dart`; `app/test/zz_review_code_timetable_dst_test.dart` renamed to `app/test/timetable_week_dst_test.dart`.

### Batch 4
- **Developer A: R4-11 (B-037, extended), a class the academy misses gives a makeup credit and tells the family (P1).** Prompt: `dev_prompts/R4-11.md`.
  - Files: new `supabase/migrations/20261270000300_academy_missed_class.sql`, new `supabase/tests/academy_missed_check.sql`, `docs/team/db_checks.sh`, `.github/workflows/ci.yml`, `dist/rattil_database.sql`.
  - App files: `app/lib/data/oversight_repository.dart`, `app/lib/features/office/oversight_screens.dart`, `app/lib/data/class_item.dart`, `app/lib/data/classes_repository.dart`, `app/lib/features/parent/account_screen.dart`, `app/lib/data/account_repository.dart`, `app/lib/data/sample_data.dart`; new `app/test/academy_missed_test.dart`; `app/test/oversight_test.dart`.
- **Developer B: R4-8 (B-281), QC Today cards: the main button is never cut, and the counts include "Still to do" (P1).** Prompt: `dev_prompts/R4-8.md`.
  - Files: `app/lib/features/qc/qc_today_screen.dart`; new `app/test/qc_today_cards_test.dart`; `app/test/qc_workspace_test.dart`.

### Batch 5
- **Developer A: R4-12 (B-028), staff vetting checks on record (P1, safeguarding).** Prompt: `dev_prompts/R4-12.md`.
  - Files: new `supabase/migrations/20261270000400_staff_checks.sql`, new `supabase/tests/staff_checks_check.sql`, `supabase/demo_people.sql`, `supabase/tests/demo_people_check.sql`, `docs/team/db_checks.sh`, `.github/workflows/ci.yml`, `dist/rattil_database.sql`.
  - App files: `app/lib/data/admin_repository.dart`, `app/lib/features/admin/staff_person_screen.dart`, new `app/lib/features/admin/staff_checks_screen.dart`, `app/lib/core/demo_people.dart`; new `app/test/staff_checks_test.dart`; `app/test/admin_flow_test.dart`.
- **Developer B: R4-7 (B-280), the bottom bar and staff header fit at large text (P1).** Prompt: `dev_prompts/R4-7.md`.
  - Files: `app/lib/shared/pill_nav_bar.dart`, `app/lib/shared/role_shell.dart`; new `app/test/nav_large_text_test.dart`; `app/test/home_front_test.dart`.

### Batch 6 (no database change)
- **Developer A: R4-6 (B-279), attendance sheets: one per team for the Admin, no Submit before the month ends, a table that fits (P1).** Prompt: `dev_prompts/R4-6.md`.
  - Files: `app/lib/features/qc/team_attendance_screen.dart`, `app/lib/data/reports_repository.dart`, `app/lib/data/qc_repository.dart`; new `app/test/attendance_sheets_test.dart`; `app/test/qc_workspace_test.dart`, `app/test/admin_flow_test.dart`, `app/test/office_batch1_test.dart`.
- **Developer B: R4-10 (B-283), Teacher Today: one main action per card (P1).** Prompt: `dev_prompts/R4-10.md`.
  - Files: `app/lib/features/teacher/teacher_today_screen.dart`; new `app/test/teacher_card_actions_test.dart`; `app/test/teacher_workspace_test.dart`, `app/test/batch1_class_flow_test.dart`, `app/test/any_time_of_day_test.dart`.

If time runs short, move R4-10 to R5 first, then R4-7.

**Already done by the lead** (not scheduled):
- R4-13: the demo chat crash after an empty thread.
- R4-14: the iPhone music library text.
- R4-15: CI cancel-in-progress and the docs-only skip.
- R4-16: the small-phone overflows from `learning_walk_test`.

**Notes for the lead:**
- Once Batches 1 and 2 are in, none of the three `zz_review_` proof files remains. Check with `ls app/test/zz_review_* supabase/tests/zz_review_*`, which should find nothing.
- The tech reviewer's A4 (merging the work branch to `main`) is the lead's job, not a developer item.

**Left for later rounds:**
- 108 new round 4 items (R4-17 to R4-124: 14 P1, 67 P2, 27 P3).
- About 50 earlier backlog items still marked todo.
- R5 starts with the "First in line for R5" list in `backlog.md`.

## Questions for the owner

Short answers are enough. Until an item is answered, it is not scheduled.

**Urgent**
- **Q4-2. Holidays and Ramadan.** Which days does the academy close (Eid, other holidays)? In Ramadan, do class times move, and for whom? The B-041 and B-042 items need this before 1 Feb 2027.

**Families and classes**
- **Q4-1. One adult per family.** A family has one adult learner and no parent. Who gets the messages and pays, and must a guardian be named for any child added later?
- **Q4-3. Staff pay when classes do not run.** When a Teacher or QC is on approved leave, or the academy cancels, are they paid for those classes?
- **Q4-4. Seat while paused.** When a family pauses, how long do they keep their Teacher's time slot before it goes to someone else?
- **Q4-5. Consent withdrawn.** If a parent withdraws consent (for example to recording), do classes stop, or carry on without that part?
- **Q4-6. Third time change.** Should a third class-time change in a month have a fee, be refused, or be allowed?
- **Q4-7. Moving country and currency.** When a family moves (for example from the UK to the US), does their plan switch to the new currency at the next renewal, or stay?
- **Q4-8. Course complete.** Who marks a course complete (Teacher, QC or Coordinator), and does the family get a certificate?
- **Q4-9. Monthly report timing.** When should the monthly report reach parents (for example by the 3rd of the next month)?
- **Q4-10. Plan change timing.** Does a plan change start at once (with a part-month charge) or at the next renewal?
- **Q4-11. Old homework.** Should homework close by itself after a set time (for example 14 days), or stay open until the Teacher closes it?
- **Q4-12. Credits and refunds limits.** Up to what amount may a Coordinator give a credit or refund without the Admin?
- **Q4-13. Coordinator contact details.** Which contact details may families see for their Coordinator (phone, WhatsApp, email, none)?
- **Q4-14. Save offers.** When a parent cancels, may we offer something (a pause, a cheaper plan, a free class)? Which offers?

**Staff and reports**
- **Q4-15. Admin writes QC reports.** May the Admin write or edit a QC's class report, and should the report then say so?
- **Q4-16. QC targets.** What are the targets for the QC bars (for example 95% started on time, reports within 2 hours)?
- **Q4-17. Parent ratings.** Should parents' class ratings count in staff reviews or pay, or be for the QC's follow-up only?
- **Q4-18. Meet links.** A new Meet link for each class, or one standing link per learner?
- **Q4-19. Weekly report sent early.** May a QC send the weekly report before Sunday's class, for example when the week's classes are done?

**Words in the app**
- **Q4-20. "Reading" or "Recitation".** Which word should the app use for the reading skill?
- **Q4-21. "Assessment" or "Placement".** Should the first class be called "Placement class" everywhere?
- **Q4-22. Donate and Scholars.** Should Donate and Scholars move off the parent's Account page (they stay on Home)?
- **Q4-23. Urdu screens.** Should the app have Urdu screens later? It stays English-only until you say.

**Tools that need your choice or an account**
- **Q4-24. In-app video.** Should in-app video (LiveKit) be in the launch build, or held back so launch uses Google Meet only (Q-13)?
- **Q4-25. CAPTCHA.** Should we add a CAPTCHA service (for example hCaptcha or Cloudflare Turnstile)? It needs an account. Until then CAPTCHA stays off (R4-9).
- **Q4-26. Crash reports.** May we use a crash report tool (for example Sentry or Firebase Crashlytics)? It needs an account and a line in the privacy notice.
- **Q4-27. Usage counts.** Do you want counts of how the app is used? If so, which ones? Not needed for launch.

## For the owner (things only you can do)

These need your accounts, money or signature. No developer can do them.

**Before 1 Jan 2027 (UK subscriptions)**
- **Stripe test runs.** Run the Stripe test-mode runs O7 and O8 on the test project: sign up, pay, fail a payment, cancel in the cooling-off period, then refund.
- **Live keys.** Do not put the live Stripe keys in until Batch 0 (QA) passes and O8 is done. The live keys are the gate. There is no switch in the app.
- **Stripe settings.** In Stripe, turn on email receipts, and choose the payment methods (cards, plus Apple Pay and Google Pay if you want them).
- **Lawyer.** Ask a lawyer to check the subscription terms, the cancellation and cooling-off wording, and the renewal reminders against the new UK rules.

**Before launch**
- **Supabase.** Use the Pro plan in the London region, with daily backups on. The Free plan pauses and has no backups.
- **Learner logins.** Pick an academy-owned subdomain for learner logins with a null MX record (`MX 0 .`). Set it as the `LEARNER_EMAIL_DOMAIN` function secret and as a GitHub repository variable.
- **GitHub variables.** Set the repository variables `RATTIL_TERMS_URL` and `RATTIL_PRIVACY_URL`. The Play build stops without them (R4-9).
- **Email.** Set up Resend (or another email service) as the Supabase sign-in email sender, on the academy's domain.
- **Demo logins.** Never run `supabase/demo_people.sql` on the live project. It creates demo staff with a known password.
- **Google Play.** Fill in the Play Console forms: data safety, families and children, and the exact-alarm and microphone permissions.
- **Privacy.** List every processor in the privacy notice (Supabase, Stripe, Google, Firebase, the email service), and complete the DPIA for children's data.
- **Licences.** Confirm the licences for the Quran text, audio and fonts used in the app.
- **Cheap phone.** Try the app on a cheap Android phone (2 GB RAM) on a slow connection before launch.

**Accounts and safety**
- **MFA and a second admin.** Turn on two-step sign-in (MFA) on Supabase, Stripe, Google, GitHub, Firebase, the domain registrar and the email service. Add a second trusted admin to each.
- **Budget alerts.** Set budget alerts on Supabase, Google Cloud and Stripe.
- **GitHub.** Choose the GitHub plan, and turn on branch protection for `main` (checks must pass).
- **Supabase network.** Turn on the network restrictions for the database.
- **Domain.** Turn on the registrar lock for the academy's domain.
- **Security contact.** Name an email for security reports and publish it.
- **Uptime.** Set up an uptime monitor for the app's server and the payment webhook.

**Choices that cost money**
- **Google Workspace for Meet.** Whether to pay for Google Workspace, so Meet calls are under the academy's account and longer than 60 minutes for group calls.
- **Security test.** Whether to pay for a security test (pen test) before launch.
- **Staging project.** Whether to pay for a second Supabase project, so changes can be tried before they go live.
- **Apple.** The Apple developer account ($99 a year), when you want the iPhone app.
- **Test APK.** Ask testers to uninstall the CI test APK before installing the Play build. The two are signed differently.
