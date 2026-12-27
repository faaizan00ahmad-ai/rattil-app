# Rattil

Live 1-on-1 Quran classes for families in the UK, Ireland, the USA and Canada. Every class has a learner, a Quran Teacher and a QC (quality control) person.

"Rattil" is a placeholder name.

> **New here? Read `HANDOVER.md` first** (status, how the work is done, open questions), then `docs/handover/`.

## What is in this repo

| Folder | What it is |
| --- | --- |
| `app/` | Flutter mobile app (Android APK and iOS), with logins for Parent, Staff (Teacher, QC, Coordinator) and Admin |
| `supabase/` | Server database: tables, access rules (row level security), starter data and an access test |
| `.github/workflows/ci.yml` | Builds and tests everything on each push, and produces a downloadable APK |
| `docs/` | Product spec, business rules, marketing plan, critique and financial model |
| `prototype/index.html` | Clickable HTML prototype of every screen. Open it in a browser |

## Tech stack

| Layer | Technology |
| --- | --- |
| Mobile app | Flutter 3.50 (Dart), Riverpod, go_router |
| Database on the phone | SQLite (drift): offline copy of classes, reports and chat |
| Server database | PostgreSQL on Supabase, with row level security |
| Login | Supabase Auth |
| Server logic, webhooks, scheduled jobs | Supabase Edge Functions, pg_cron |
| Video classes | Google Meet (link pasted by the QC) and in-app video (LiveKit), each switched on or off by the Admin |
| Payments | Stripe Billing (planned) |
| Push and email | Firebase Cloud Messaging, Resend (planned) |
| Web app and Admin panel | Next.js (Phase 2) |

**Why two databases.** The server's Postgres is the single source of truth that parents, teachers and QCs share. SQLite on each phone only keeps a copy so the app opens fast and works offline. The app never stores business data only on the phone.

## Getting the APK

### From GitHub (no setup needed)

1. Push to any branch. GitHub Actions builds the app.
2. Open the repo's **Actions** tab, pick the latest **CI** run and download **rattil-apk** under Artifacts.
3. Or, easier on a phone: open the repo's **Releases** page → "Rattil APK (latest build)" → tap the `.apk` (no unzipping). Otherwise unzip the artifact, copy `app-arm64-v8a-release.apk` to an Android phone and open it. Android asks once to allow installs from that source.

Without the Supabase secrets (below) the APK runs in **demo mode**: every role can be tried with sample data, and nothing is saved.

The demo has one small academy:

| | Who |
|---|---|
| Khan family (parent Ahmed Khan) | Aisha, Yusuf and Maryam, on Team Amina |
| Rahman family | Ibrahim on Team Bilal; his brother Zaid is waiting for a team |
| Team Amina | Ustadha Amina (Quran Teacher) and Sana (QC) |
| Team Bilal | Ustadh Bilal (Quran Teacher) and Usman (QC) |
| Coordinator | Nadia |

Everyone has their own sign-in. Each person sees only their own family or team (Usman and Ustadh Bilal see Ibrahim; Sana and Ustadha Amina see the Khan children):

| Person | Sign-in screen | Email or username | Password or PIN |
|---|---|---|---|
| Admin | Admin | admin@rattil.demo | Rattil@123 |
| Nadia (Coordinator) | Staff | nadia@rattil.demo | Rattil@123 |
| Ustadha Amina (Teacher) | Staff | amina@rattil.demo | Rattil@123 |
| Sana (QC) | Staff | sana@rattil.demo | Rattil@123 |
| Ustadh Bilal (Teacher) | Staff | bilal@rattil.demo | Rattil@123 |
| Usman (QC) | Staff | usman@rattil.demo | Rattil@123 |
| Ahmed Khan (parent) | Parent | ahmed@rattil.demo | Rattil@123 |
| Fatima Rahman (parent) | Parent | fatima@rattil.demo | Rattil@123 |
| Aisha, Yusuf, Maryam, Ibrahim, Zaid | Learner | aisha, yusuf, maryam, ibrahim, zaid | 123456 |
| Hamza (free reading account) | Read Quran free | reader@rattil.demo | Rattil@123 |

The demo sign-in screens list these accounts (tap one to fill it in), and "Continue as" still signs in as the first person of each role. To have the same people on the real server, run `supabase/demo_people.sql` once in the SQL editor after the database; the end of that file shows how to remove them before real families join.

### On your own computer

1. Install [Flutter](https://docs.flutter.dev/get-started/install) and Android Studio.
2. Run:
   ```bash
   cd app
   flutter pub get
   flutter run                       # on a connected phone or emulator
   flutter build apk --release       # → build/app/outputs/flutter-apk/app-release.apk
   ```
3. For the Google Play Store, build an app bundle instead: `flutter build appbundle`. Create your own signing key first (see `app/README.md`).

## Connecting the real server (Supabase)

1. Create a project at [supabase.com](https://supabase.com). Pick an EU region (for example London or Ireland) for UK and Irish data rules.
2. Install the [Supabase CLI](https://supabase.com/docs/guides/cli), then from this folder:
   ```bash
   supabase link --project-ref <your-project-ref>
   supabase db push                 # creates every table, rule and job
   supabase functions deploy        # Stripe, LiveKit, staff invites, learner logins, push, account deletion
   ```
   No CLI? Run `scripts/build_database_file.sh` (or use the ready-made `dist/rattil_database.sql`), turn on **pg_cron** and **pg_net**, then paste the file into the dashboard's SQL editor and run it once on the empty project: it holds every migration and the starter data. It runs as one transaction (the build script folds `alter type ... add value` lines into each type's `create type`, so nothing fails with "unsafe use of new value"); CI and `docs/team/db_checks.sh` load it with `psql --single-transaction` into an empty database and check it matches the migrations.

   Then load the starter data (placeholder prices, settings, two shifts) by running `supabase/seed.sql` in the dashboard's SQL editor. In the dashboard, also turn on the **pg_cron** and **pg_net** extensions (Database → Extensions) before `db push`, so the monthly, daily and per-minute jobs are scheduled.
3. Run the app against it:
   ```bash
   cd app
   flutter run --dart-define=SUPABASE_URL=https://<ref>.supabase.co \
               --dart-define=SUPABASE_ANON_KEY=<publishable key>
   ```
4. For CI-built APKs, add `SUPABASE_URL` and `SUPABASE_ANON_KEY` as repository secrets (Settings → Secrets and variables → Actions).
5. Stripe (payments):
   - In the Stripe dashboard, copy the secret key, then add a webhook endpoint `https://<ref>.supabase.co/functions/v1/stripe-webhook` with the events `checkout.session.completed`, `customer.subscription.updated`, `customer.subscription.deleted`, `invoice.paid` and `invoice.payment_failed`. Copy its signing secret.
   - Save both as Supabase secrets:
     ```bash
     supabase secrets set STRIPE_SECRET_KEY=sk_test_... STRIPE_WEBHOOK_SECRET=whsec_...
     ```
   - Turn on the customer portal in Stripe (Settings → Billing → Customer portal).
   - Donations use the same webhook endpoint. Also tick `checkout.session.expired`, `checkout.session.async_payment_succeeded`, `checkout.session.async_payment_failed` and `charge.refunded` on it. Gifts carry `kind=donation` in their Stripe metadata; see "Donations" below.
   - Test with Stripe's test card 4242 4242 4242 4242 before switching to live keys.
   - Payments in PKR (donations) go through Safepay, not Stripe. Set its keys as secrets only, never in a file:
     `supabase secrets set PK_GATEWAY_MERCHANT_ID=... PK_GATEWAY_SECRET=... PK_GATEWAY_WEBHOOK_SECRET=...`,
     and register the webhook `https://<ref>.supabase.co/functions/v1/pk-webhook` in Safepay's dashboard.
     Steps, sandbox testing and what is still to confirm with Safepay: `docs/team/payments_pakistan.md`.
6. LiveKit (video): create a project at [livekit.io](https://livekit.io), then
   ```bash
   supabase secrets set LIVEKIT_URL=wss://<project>.livekit.cloud LIVEKIT_API_KEY=... LIVEKIT_API_SECRET=...
   ```
   In LiveKit's project settings, add the webhook `https://<ref>.supabase.co/functions/v1/livekit-webhook`.
   Then, in the app, Admin → Settings → How classes run: switch **In-app video** on and tap **Check in-app video**; it says whether the three LiveKit settings are set on the server (it never shows them). Until they are, keep Google Meet on.
7. Push notifications (Firebase Cloud Messaging):
   - Create a Firebase project and add an Android app with package `com.rattil.rattil`. Add `FIREBASE_API_KEY`, `FIREBASE_APP_ID`, `FIREBASE_SENDER_ID` and `FIREBASE_PROJECT_ID` as repository secrets (or `--dart-define`s); without them the app works but sends no pushes.
   - In Firebase → Project settings → Service accounts, generate a private key (a JSON file). Choose any long random string as the dispatch secret, then:
     ```bash
     supabase secrets set FIREBASE_SERVICE_ACCOUNT="$(cat service-account.json)" PUSH_DISPATCH_SECRET=<random string>
     ```
   - In the SQL editor, give the per-minute job the function address and the same secret (Vault keeps them encrypted):
     ```sql
     select vault.create_secret('https://<ref>.supabase.co', 'project_url');
     select vault.create_secret('<the same random string>', 'push_dispatch_secret');
     ```
   - Notices are always in the app's bell list too, so a missed push loses nothing.
   - Failures are logged as one JSON line per error (`_shared/log.ts`), and `run_health_check` notifies Admins every 15 minutes.
8. Recordings (when the add-on is switched on): in the Cloudflare R2 bucket, add a lifecycle rule that deletes objects after 30 days. The database also removes expired recording rows daily.
9. Releasing to Google Play: see `docs/RELEASE.md`.
10. New sign-ups are always parents. To make someone staff, an Admin invites them from the Staff tab (Teacher, QC, Coordinator or Scholar; or calls `admin_set_role(user_id, 'teacher' | 'qc' | 'coordinator' | 'admin')`). Set the very first Admin in the Supabase SQL editor:
   ```sql
   update profiles set role = 'admin' where id = '<user id>';
   ```

## Donations

Off until the Admin turns it on: Admin → Settings → Donations. There the Admin
keeps the causes (name, description, optional target), and can tick "We can
accept Zakat" (Zakat causes then show, but only once a policy text is written;
Zakat gifts are a separate fund in every total) and enter a registered charity
number (without one, Gift Aid is hidden and receipts say "Not tax deductible").

Anyone can give at `/donate`, signed in or not (guests sign in anonymously
only at payment; turn on Anonymous sign-ins in Supabase Auth). Gifts are
one-off or monthly in GBP, EUR, USD or CAD through Stripe Checkout, or one-off
in PKR through Safepay (`create-donation` picks the gateway). A gift is pending
until `stripe-webhook` or `pk-webhook` hears from the gateway; the app can never
mark it paid. "My donations" lists each gift with a PDF receipt. Learners never
see Donate. The Admin manages funds, gifts, monthly gifts and payment settings
in Admin → Donations.

Demo mode has donations on, the ten default funds and a fake checkout that marks the
gift paid at once. For the same on a real test project, run
`supabase/demo_donations.sql` after `supabase/demo_people.sql`.
`supabase/tests/donations_check.sql` checks the rules.

## Scholars

Off until the Admin turns it on: Admin → Settings → Scholars has three
switches for everyone (Ask a scholar, Book a call, Q&A library; the same
switches as those modules in Modules & permissions, which can also turn each
one off for a role or one person), the answer time
(hours), how late a call can be moved or cancelled, and a price per call per
currency. Paid calls are not built yet: while a price is set, booking in that
currency is refused, so leave prices at 0. Scholars are invited from Staff
with the role Scholar (no pay); a lead scholar can hand questions to others.

Parents (Account tab, Scholars) and readers (the Scholars button in the top
bar, adults only) ask questions (topic, up to 2000 characters, optionally
name kept private, a female scholar, or allowed in the library) and book a
free call in their own time zone. Learners under 18 never ask or book (adult learners may on the server, but have no Scholars screen yet); a parent books
for a learner and must confirm they will be present. Answers carry a "not a
formal fatwa" note; the asker is notified and can ask one follow-up. Calls
run on Google Meet (the scholar pastes a link) or in the app (LiveKit),
following How classes run; they are not recorded, have a reminder 15 minutes
before (pg_cron) and a "Report a concern" button that goes to the Admin. A
double booking is impossible (exclusion constraint). Each call follows the
caller's and the scholar's own video settings (Modules, Google Meet or
In-app video for one person). Switching a scholar off (Settings, Scholars)
puts their unanswered questions back in the queue, cancels their booked calls
(the callers are told, in their own time zone) and tells the Admin; a
switched-off scholar sees no questions or calls. When a caller deletes their
account, the scholar is told and the time is free again. Known limit: a
reader confirms they are 18 or over with a tick box only (no date of birth
check); under-18s should ask through a parent. Demo: scholar
`scholar@rattil.demo` (Shaykh Hamza) with open times and two answered
questions. `supabase/tests/scholars_check.sql` checks the rules.

## Modules & permissions

Admin → Settings → **Modules & permissions** switches every part of the app
on or off: for **everyone**, for a **role** (Parents, Learners, Teachers,
QCs, Coordinators, Admins, Readers, Scholars) or for **one person** ("Set for
one person": any staff member, parent, learner or reader). A person's setting
beats their role's, a role's beats everyone's, and everyone's beats the
default (on). Each control is Inherit / On / Off; the person screen shows
each module's value and where it comes from (Set for this person, From role,
From everyone, Default). Search and the role chips narrow the list.

- **Locked** (lock icon, no switch, always on): sign in; delete account and
  copy my data; safeguarding and consent; the parent's billing records.
- **Tabs and buttons**: each role's tabs come from the modules (a hidden tab's
  buttons go too: Change time, Cancel a class, Raise a complaint, Set up
  login, Learner view, Accept, Remarks, Message buttons, Meet links, report
  kinds, "I've done it"). If everything is off the person sees "Nothing is
  switched on for your account yet".
- **Older switches are the switch for everyone**: Quran, listening, Adhkar,
  Tasbeeh (Settings, Read side), Donate (Settings, Donations), Google Meet and
  In-app video (Settings, How classes run). They keep their rules: reading
  and listening need the content review; video keeps at least one way on
  (turning the default off moves the default to the other). Role and person
  settings then narrow them.
- **Video per family or team**: set Google Meet or In-app video for one
  person. For a class, the first person setting among its parent, learner,
  QC and Teacher decides (so a family's choice beats its team's); without one,
  every participant's role must allow it. If that leaves no way, the global
  switches decide. The QC's Start sheet, Join class and the in-app room
  follow (`class_video_options`, `private.class_provider`).
- **Scholars**: Ask a scholar, Book a call and Q&A library have Settings,
  Scholars as their switch for everyone; role and person settings narrow
  them (also for adult learners on the server). A scholar's own Answer
  questions and Calls and availability modules stop them taking questions or
  calls (no free slots shown while Calls is off). Every scholar RPC checks
  its module.
- **Islamic companion**: Prayer times, Qibla, Hijri calendar, Zakat, 99 Names
  and Hadith are modules whose switch for everyone is Settings, Islamic
  companion; "Explore without an account" has only that switch (guests have
  no role). Signed-in people's Explore Islam hub, Search and Pages follow
  their own modules; guests follow the switches for everyone. A guest's
  bookmarks, notes and reading place move into the account when they sign in
  or sign up (merged, no duplicates).
- **Server**: `public.modules` (catalogue), `public.module_settings`
  (choices; RLS, no direct writes; every change in `audit_log`).
  `admin_set_module(key, scope, role, person_id, enabled)` and
  `admin_clear_module_override(...)` are for the Admin only (the Coordinator
  can read: `person_modules`, `module_people`). `my_modules()` gives the
  signed-in person's map. Triggers refuse with "This feature is turned off for
  your account" (42501) when the person doing it has the module off: messages,
  change time, cancel a class, complaints, "I've done it", accept, remarks,
  daily and weekly reports, assessments, Meet rooms, learner logins (also
  through the learner-login Edge Function, which checks the parent's module
  with `module_on_for`), bookmarks and Quran notes, team attendance, Learn
  with a teacher (`become_parent`), donations, the scholar features, and
  Meet/in-app per class and per scholar call. The office acting for a
  family is not blocked by a family module. Push tokens and class reminders
  are skipped quietly. `supabase/tests/modules_check.sql` checks all of this.
- **Demo mode**: the same rules in `DemoModuleStore`; the demo repositories
  refuse the same actions.

## Who can see what

The database itself enforces the spec's rules, whichever app is used:

- Parents see only their own family, learners, classes and reports. They see a daily report only after the QC sends it.
- A learner with their own login sees only themselves: their classes, lessons, reports and their Teacher's and QC's names. No family, billing, payments or chat, and they cannot change records. A family has at most 5 learners, and only the server can link a login to a learner.
- Teachers and QCs see only learners allotted to their team. They never see a parent's phone number, and see billing status but not payments.
- Recordings are visible to the QC, office staff and the family, not the Teacher.
- A free reading account ("Read Quran free") sees no family, class or staff data: only plans and prices, and its own bookmarks and reading place. "Learn with a teacher" turns it into a parent account once (`become_parent`), keeping both. Reading, listening and Adhkar stay off on a real server until an Admin records which qualified Teacher reviewed the text (Settings, Read side); the Quran text, its source and checksums are in `app/assets/quran/SOURCE.md`, the Adhkar in `app/assets/adhkar/SOURCE.md`. `supabase/tests/reader_check.sql` checks this.
- A reader can delete their own account (Account → Delete my account): bookmarks, reading place and notices are erased; gifts stay in the accounts without their name (`supabase/tests/account_deletion_check.sql`).
- Scholars see the open question queue (respecting "female scholar" requests; askers who chose "keep my name private" show without a name in the app), questions given to them and their own calls. A lead scholar, the Coordinator and the Admin see every question, including the text of private ones. A switched-off scholar sees none. Nobody reads the Q&A library table directly: only approved, anonymised answers, through `qa_library()`.
- Anyone, without an account ("Explore Islam free"), can use the Islamic companion: prayer times, Qibla and Hijri calendar (worked out on the phone; location never leaves it), Zakat calculator, and the Quran, Listen, Adhkar and Tasbeeh parts the Admin has on. A guest only calls `companion_settings()`, which returns a fixed list of non-secret switches; notes sync for signed-in people (`companion_notes`, owner only). Admin, Settings, Islamic companion switches each section and sets the Hijri correction and Zakat metal prices. Sources and licences: `app/assets/companion/SOURCE.md`; checks: `supabase/tests/companion_check.sql`.
- Coordinators and Admins see everything. Only Admins change roles, prices, settings and pay.
- A team cannot be double-booked, and a learner can change class time twice a month before a Coordinator is needed.
- Changes to schedules, subscriptions and roles are written to an audit log.

`supabase/tests/rls_check.sql` checks these rules, including that a signed-out caller (anon) can run only `companion_settings()`. CI runs it on every push.

## Build plan

`docs/BUILD-PROMPT.md` is the master prompt for building the whole app, phase by phase.

Done:
- Phase 1, parent onboarding: sign-up, family details, learners, preferred times in local time, monthly price with female-teacher premium, recording add-on and sibling discount, consent, saved in one transaction by `submit_onboarding`.
- Phase 2, allotment and timetable: Coordinator queue with team suggestions (right genders, free slot, capacity, siblings first), `confirm_allotment` writes the Monday to Friday pattern and creates the classes with the first one as the assessment, `generate_sessions` runs monthly, Timetable tab for parents, Teachers and QCs. Class times stay at the same local time for families through daylight saving.
- Phase 3, class day: Teacher lesson log, QC attendance and daily report (`send_daily_report` closes the class and notifies the parent), parent Reports tab with unread markers, Teacher and QC Students tab with the latest lesson, `build_monthly_reports` on the 1st of each month.
- Phase 4, requests: parent Account tab to change class time (twice a month, same team first), cancel a class (12+ hours' notice gives a makeup credit, up to 2 a month; later counts as taken) and raise complaints; QC Complaints inbox; Coordinator books makeups.
- Phase 5, chat: one live thread per learner between the family and the learner's Teacher and QC (Supabase Realtime), unread counts, offline copy in SQLite. Phone numbers and emails are removed from messages by the database.
- Phase 6, payments: prices computed by the database (`quote_family`), Stripe Checkout and customer portal via Edge Functions, a signed webhook that records payments, gives 5 days' grace on a failed payment, pauses classes after that and resumes them when payment clears. No timetable before the first payment. Parent Billing card in Account.
- Phase 7, video: LiveKit class rooms inside the app (Join on the Today tab for parents, Teachers and QCs). The server hands out a room ticket only to the class's family and team, from 10 minutes before the start; office staff can watch hidden. Attendance is recorded from LiveKit's join and leave events (late after 15 minutes, absent after 20), and a QC's own marks are never overwritten.
- Phase 8, admin and payroll: Admin dashboard (learners, classes today, 30-day attendance, overdue, complaints, revenue, free slots per shift), Staff tab (directory, teams, invite staff by email through the `invite-staff` function, new team), Payroll tab (`build_payroll` from attendance, rebuild until approved, approve, copy as CSV), Settings tab for class rules. Teachers and QCs see their own pay; Coordinators get Slots and Overdue tabs. Pay is in US dollars: monthly salary less 1/220 of it for each absence that was not made up (`payroll_classes_per_month`); learner no-shows are still paid.
- Pay per person: the admin taps a Teacher or QC in Staff to set monthly or per-class pay, the amount, and how a missed class is deducted (academy default, salary ÷ their own number of classes, or a fixed amount, including none). In Payroll, tapping a person shows how the total was worked out and lets the admin add a bonus or deduction with a reason. Only the admin can change pay, and nothing changes once a month is approved.
- Parent and learners together: one parent account holds the family, up to 5 learners, with one subscription and one bill (the Billing card lists each learner's fee and sibling discount). Each learner has their own app: the parent opens it on their phone with **Learner view**, or gives the child a login of their own (Account → learner → Set up login: a username and PIN, no email needed) for the child's phone or tablet. A learner sees only their own classes (with Join), homework, timetable, lessons and their own chat with their Teacher and QC (which the parent also sees); billing, time changes and complaints stay with the parent. Learners with a login also get the class reminder.
- The learner's app has five tabs:
  - **Home**: the next class with its time and whether the QC has started it ("Waiting for your QC" or "Your class has started. Join now!"), one big **Join class**, and "You joined at ..." once in. Below it: the latest homework with **I've done it**, the last class's lesson, the Teacher's and QC's remarks and stars, and this month's classes attended, on time and in a row.
  - **Homework**: every homework, newest first, each with done / undo and a count of how many are done.
  - **Progress**: the Quran journey (Noorani Qaida → Nazra → Tajweed → Hifz) with the current course and level and where the learner is up to, average stars over the last 10 classes, the QC's latest weekly report and the placement assessment, and **All my lessons and reports** (daily, weekly, assessment).
  - **Timetable** and **Messages** (the learner's own chat with their Teacher and QC).
  - Homework sync: when the learner (or parent, in Learner view) marks homework done (`set_homework_done`), the Teacher and QC are notified, and so is the parent when the learner taps it. The QC's next daily report shows the homework and who marked it, with "Done" picked for "Last homework" (the QC can change it). The family's report shows "Done · marked by ...", and the Teacher's student history shows "homework done ✓".
- Classes on Google Meet (the default): the QC taps **Start class**, then **Meet app** (the Google Meet app, already signed in to their Google account) or **Chrome in app** (Chrome on top of Rattil), makes a meeting, copies the link and comes back: Rattil pastes it from the clipboard. If one way cannot open on a phone, the next is tried (Meet app → browser app → system default). The class being started is saved on the phone, and so is who is signed in, so if Android closes Rattil while the QC is in Meet, Rattil reopens on that class and pastes the link. (Google does not allow signing in inside an app's own web view, so Meet itself cannot run in a Rattil popup.) Then the QC taps Start class with this link (a Paste button picks the link out of a copied invite, and "Use the last meeting again" reuses a room). The Teacher, learner, parent and Admin then see **Join class**, which opens the meeting in the Google Meet app or Chrome; before the link is there, Join says the class will start soon. Everyone is notified when the class starts. The QC marks attendance by hand.
- How classes run (Admin → Settings): **Google Meet** and **In-app video** (LiveKit) each have a switch; at least one stays on. With both on, the Admin picks the **default for new classes**, and the QC's Start class sheet offers **Start on Google Meet** (the steps above) or **Start in-app video** (one tap: the class goes live, and the Teacher, learner and parent are told and get Join class). With one on, the sheet shows only that one, and the Meet links button is hidden while Meet is off. Each class remembers how its QC started it, so Join class opens Google Meet for one class and the in-app room for another; a class that was not started, or whose way was switched off, follows the default. In-app: Join opens 10 minutes before the start, or as soon as the QC starts it; attendance is recorded automatically from joins and leaves, and the ten-minute "absent" job only touches in-app classes (Meet classes are marked by the QC). Server: `video_options()`, `admin_set_video_options()` (office only; refuses both off or a switched-off default, and direct writes to the settings are checked too), `start_in_app_class()`, `class_sessions.video_provider`, and `class_join_info` gives each class's provider. The `livekit-token` function refuses a class that is not in-app, and `{"check": true}` (office only) answers `{"configured": true|false}`. Demo mode: the same switches, starting with Google Meet only; the in-app room is a stand-in that lists who joined, has Leave, and records the join as attendance. They are also the Video modules' switch for everyone (see Modules & permissions), where one family or team can be put on the other way; the app reads them through `videoOptionsProvider` (per person) and `classVideoOptionsProvider` (per class).
- QC workspace:
  - **Meet links** (button on Today): make a **test meeting** any time to check Google Meet works (nothing changes for any class); **save links** made ahead in Meet ("Create a meeting for later") with a name; and attach a saved or pasted link to **upcoming classes** for the next 7 days, one class or all of a learner's classes at once. A link set more than 10 minutes before a class waits: the Teacher and family see Join class from 10 minutes before the start (their usual class reminder still comes 15 minutes before). Start class also offers each saved link. A wrong link can be removed before the class.
  - **Today**: the day's totals (classes, started, reports due, open complaints), an "Up next" card with one big Start class button, and every class with its stage (Upcoming, Start now, Started, Report due, Report sent). From each class: start it on Meet, mark attendance, write the report or assessment, message the family. Back from Chrome, a copied Meet link is filled in automatically.
  - **Attendance (the QC is the team's HR)**: the learner is Present, Late, Absent or Excused, with joining and leaving times. The Teacher gets a mark only. The **Team** tab shows the month's sheet: totals per learner (including average minutes late), the Teacher's record, and every class. **Submit** sends the month to the Admin and locks it for payroll; only the Admin can reopen it.
  - **Placement assessment** (a new learner's first class): each skill is scored 1 to 5 (letters, pronunciation, vowels and signs, fluency, tajweed, memorisation; any can be marked Not tested). The app suggests a course, level and starting point on the usual path (Noorani Qaida → Nazra → Tajweed → Hifz), and the QC can change them. Sending it updates the learner's level and tells the family.
  - **Reports**: a daily report after each class (attendance and times, what was covered, revise, homework, star ratings for recitation, tajweed and focus, whether the last homework was done, and a note in English). A weekly report per learner is built from the week's classes, plus the QC's summary and next week's target. Families read all of these in the app, and every report and assessment can be shared or saved as a one-page PDF (WhatsApp, email, print).
  - **Complaints** have three levels: the team's QC, then a Coordinator, then the Admin. A complaint about the QC starts with the Coordinator. Staff can acknowledge, reply to the family, add a staff-only note, set the priority, escalate (with a reason) and resolve. Each level has a deadline: 48 hours by default, half that for high priority and a quarter for urgent. When the deadline passes, the complaint moves up a level by itself (checked every 15 minutes). The family sees the replies and the timeline, but not staff notes, and can reopen an answer within 7 days, which sends it a level higher. All three numbers are in Admin Settings.
  - **Messages**: opening a chat clears its unread badge and its notifications.
  - **Timetable** (all roles): a week strip showing how many classes each day has, the week's totals, and the chosen day's classes coloured by course.
- Quran Teacher: the Teacher only accepts, joins and teaches.
  - **Today**: each class has three steps. **Accept** (or Accept all); the QC and office see who accepted. **Join class** opens the Meet the QC started (before that: "please wait"), and the join time is recorded as the Teacher's own side of attendance. **Remarks**: what was taught, mistakes, homework and the Teacher's remarks; the QC uses them for the daily report and the family sees the remarks as "From the Teacher".
  - Attendance is two-sided: the Teacher's and learner's taps on Join class are recorded (`check_in`), and the QC's attendance sheet shows them next to the marks and suggests the Teacher's mark. The QC's marks stay what payroll uses.
  - **Students**: each learner's course, level and homework, with their recent classes and reports. **Messages**: one chat per learner with the parent, the learner (if they have a login), the Teacher and the QC; the office can read every chat, so no adult talks to a child alone. **Pay**: the Teacher's payslips come from the Admin's payroll (this month so far, then approved and draft months).
  - Learners with a login get a Messages tab for their own chat.
- Office oversight of the QCs (Admin and Coordinator):
  - **Classes** (class monitor): every team's classes for a day with a live stage: Upcoming, Live, Late start (no Meet link 5 minutes after the start), Not started, Report due, Report overdue (12 hours after the class), Done. Each shows the team, Teacher and QC, when the class was started, attendance and when the report went out. "Needs attention" filters to what is going wrong. The office can observe a live class and tap **Remind QC**, which sends the QC a notification with a suggested message.
  - **Quality** (Admin) / **QCs** (Coordinator): a scorecard per QC for this week, last week or the month: classes started on time, attendance marked, reports sent and sent on time, assessments pending, weekly reports, open and overdue complaints and whether the month's attendance sheet is in. The score is the average of the first three, less 5 for each overdue complaint. Tapping a QC shows the details and every class.
  - **Payroll**: shows which teams' attendance sheets are submitted. Approving with a sheet missing warns and needs "Approve anyway" (the server refuses otherwise).
  - The Admin dashboard links to Allotment, every report, complaints and attendance sheets; the Coordinator's Requests tab links to free slots and overdue families. Both thresholds are in Admin Settings.
- Admin control: the Admin allots learners to teams, changes a team's Quran Teacher or QC (never moving a learner who asked for a female teacher to a male one), sets each person's pay, edits plan prices per currency and every class and payment rule. A Supervisor role can take over parts of this later.
- Phase 9, notifications and privacy: a bell with unread notices in every role; push messages through Firebase 15 minutes before class (family, Teacher and QC), and for reports, payments and chat; Account → Copy my data and Delete account (cancels Stripe, erases the family); recordings expire after 30 days; app icon and splash; a signed Play Store bundle workflow (`docs/RELEASE.md`).

## Next steps

1. Recording add-on: LiveKit Egress to R2, a Recordings list for parents (the 30-day expiry is already in place).
2. Privacy policy and account-deletion pages on the website (Play Store needs both links).
