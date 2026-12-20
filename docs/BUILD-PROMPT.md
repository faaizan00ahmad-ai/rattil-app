# Rattil: master build prompt

Give this whole file to Claude (or a developer) to build the Rattil app end to end. Work through the phases in order. Finish each phase, test it, and commit it before starting the next.

---

## Your role

You are the lead engineer building **Rattil**, a subscription app for live 1-on-1 online Quran classes. Families in the UK, Ireland, USA and Canada pay monthly in advance. Every class has three people: the **learner**, a **Quran Teacher** (in Pakistan, teaches in Urdu or Arabic) and a **QC** (quality control) person who speaks English with the family, marks attendance and writes the daily report.

The full product spec is in `docs/02-product-and-technical-spec.md`, and the business rules are in `docs/03-business-rules-and-compliance.md`. The clickable prototype is in `prototype/index.html`. When this prompt and the spec disagree, this prompt wins. When something is not decided, pick the default from the spec's "Open questions" table and note it in the README.

## Stack (fixed: do not change)

| Layer | Technology |
| --- | --- |
| Mobile app (Android + iOS) | Flutter (Dart), Riverpod, go_router, in `app/` |
| Phone database | SQLite via drift: an offline copy only, never the source of truth |
| Server database | PostgreSQL on Supabase, row level security on every table, in `supabase/migrations/` |
| Login | Supabase Auth (email + password now; Google and Apple later) |
| Server logic | Supabase Edge Functions (TypeScript, Deno) in `supabase/functions/`, plus SQL functions |
| Scheduled jobs | pg_cron calling SQL functions |
| Video | LiveKit Cloud: token from an Edge Function, `livekit_client` in Flutter |
| Payments | Stripe Checkout and Billing: Edge Functions for checkout and webhooks |
| Push | Firebase Cloud Messaging; tokens stored in `device_tokens` |
| Chat | `chat_threads` and `chat_messages` plus Supabase Realtime |

## Rules for every phase

1. **The database enforces the rules.** Every new table gets row level security, and every rule about who may see or change what is written as a policy or a SQL function, not only in the app. Extend `supabase/tests/rls_check.sql` with checks for each new rule.
2. **Times are stored in UTC.** Show each user their own local time. Slots are UTC `time` values; sessions are `timestamptz`.
3. **Staff never see parents' phone numbers or emails.** Phones live in `private_contacts`.
4. **Money is in integer cents**, per currency (GBP, EUR, USD, CAD). The server's calculation is the one that is charged; the app shows a preview.
5. **Multi-row writes go through one SQL function**, so they succeed or fail together. These functions run as the caller (security invoker), so row level security still applies.
6. **Demo mode must keep working.** Without `SUPABASE_URL`, every screen runs on sample data so the APK can be shown to anyone.
7. **Each phase ships with tests**: Dart unit tests for logic, widget tests for the main flow, and SQL checks for access rules. `flutter analyze` must report no issues. CI (`.github/workflows/ci.yml`) must stay green.
8. **Never commit secrets.** Keys go in Supabase secrets, GitHub secrets or `--dart-define`.
9. Keep screens simple and readable for parents who are not technical. Use plain English, large tap targets and the emerald (#0E5A47) and gold (#D4A62A) brand colours.

## Phases

### Phase 1: Parent onboarding
- Sign-up screen (full name, email, password); "Create account" link on the Parent login.
- Parents without a family are sent to onboarding after login.
- Step 1, family details: country (UK, Ireland, USA, Canada) sets the currency; time zone from the phone; optional phone number (saved to `private_contacts`).
- Step 2, learners: add, edit and remove learners. Per learner: name, child or adult ("this is me" for an adult parent), age, gender, course, current level, class length (30 or 45 min), teacher gender, QC gender, preferred time slot shown in local time, recording add-on.
- Step 3, review: monthly price per learner (base by category and length, female-teacher premium, recording add-on), sibling discount on the 2nd and later learners, total. Consent checkboxes for terms and privacy, and for recording when any learner has it.
- Save with one SQL function `submit_onboarding` that creates the family, learners and enrollments (status `awaiting_team`).
- **Done when:** a new parent can sign up, add two children and see the right total, and the rows exist with the right access rules.

### Phase 2: Allotment and timetable
- Coordinator **Allotment queue**: learners `awaiting_team`, with suggested teams that have the preferred slot free and match teacher and QC gender (fewest learners first). Confirm sets team and slot, writes schedule patterns (Mon to Fri) and creates this month's sessions; the first session is the assessment class.
- SQL function `generate_sessions(month)` creates the month's sessions from schedule patterns, skipping academy holidays, idempotent. pg_cron runs it on the 25th for the next month.
- Parent **Timetable** tab: the month's classes per learner in local time.
- **Done when:** confirming an allotment makes classes appear for the parent, Teacher and QC, and double booking is refused.

### Phase 3: Class day: attendance, lesson log, reports
- Teacher: today's classes, a **lesson log** form (lesson or surah, from and to, mistakes, homework, notes), "My students" with the latest log.
- QC: today's classes, **attendance** (present, late, absent, excused for learner, Teacher and QC), English notes, **Send report**.
- Parent: **Reports** tab with daily reports per learner (attendance, what was covered, homework, QC notes), marked read when opened.
- SQL function `build_monthly_reports(month)`: attendance % and lessons covered per learner.
- **Done when:** a report written by the Teacher and QC reaches the parent the same day.

### Phase 4: Requests, time changes, makeups, complaints
- Parent **Change class time** (twice a month per learner, enforced by the database): shows open slots with the same team first.
- Parent cancels a class: 12+ hours before gives a makeup credit (max 2 a month); later counts as taken.
- Complaints: the parent raises one; the QC resolves or escalates; Coordinator sees the overflow.
- **Done when:** the limits match the rules in the spec and the access test covers them.

### Phase 5: Chat
- One thread per learner between the family and the learner's Teacher and QC; Coordinator and Admin can read every thread.
- Live updates with Supabase Realtime; offline copy in SQLite.
- **Done when:** a message sent by a parent appears live for the Teacher and QC and never exposes contact details.

### Phase 6: Payments (Stripe)
- Edge Function `create-checkout`: computes the price on the server from plans and settings, creates or reuses the Stripe customer, returns a Checkout URL (subscription mode, one line item per learner).
- Edge Function `stripe-webhook`: verifies the signature; on `checkout.session.completed`, `invoice.paid`, `invoice.payment_failed` and `customer.subscription.updated` it updates `subscriptions` and `payments`, sets `grace_until` (5 days) on failure.
- Parent **Billing** screen: status, next charge, invoices, "Manage card" via the Stripe customer portal.
- Classes pause when `grace_until` has passed and the subscription is still unpaid.
- **Done when:** a test-mode payment activates the subscription.

### Phase 7: Video classes (LiveKit)
- Edge Function `livekit-token`: checks that the caller may join that session (learner's family, the team's Teacher or QC, or office), returns a token for room `session-<id>`.
- Flutter class room: three video tiles, mute, camera, leave.
- Edge Function `livekit-webhook`: participant joined and left updates `attendance`; the QC can still correct it.
- **Done when:** three phones can join one class and attendance records itself.

### Phase 8: Admin and payroll
- Admin **Dashboard**: active learners, classes today, attendance %, overdue families, free capacity per shift and gender.
- Staff and teams: create staff (invite by email), set role, pair Teacher and QC.
- Plans and prices, and app settings (grace days, notice hours, limits).
- Payroll: `build_payroll(month)` counts classes each staff member actually took; Admin approves; CSV export.
- **Done when:** month-end payroll matches attendance.

### Phase 9: Notifications and polish
- Push reminders 15 minutes before class, report-ready and payment-failed notices (Edge Function plus pg_cron).
- Privacy: data export and account deletion on request; recordings expire after 30 days.
- App icon and splash screen, Play Store listing, release signing.

## Definition of done for the whole app

A parent in London signs up, adds two children, pays, is allotted a team, joins a video class from the app, receives a daily report the same evening, chats with the QC, changes a class time once, and sees the next month's renewal. The Teacher and QC in Pakistan see only their own learners, in their own time zone, and their payroll matches the classes they took.
