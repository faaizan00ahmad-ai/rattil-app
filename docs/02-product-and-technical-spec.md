# Online Quran Academy App — Product & Technical Spec v1

Nov 27, 2026 · @faizan

## Overview

A subscription platform where Muslim parents in Ireland, the UK, the USA and Canada pay monthly, in advance, for live 1-on-1 Quran classes for their children. Every class is a 3-way video call: the **student**, a **Quran Teacher** who teaches, and a **QC Supervisor** who speaks English with the child and family and checks quality.

The mobile app ships first with all logins (Parent, Staff, Admin). A web app with the same features follows.

**Confirmed decisions**

| Area | Decision |
| --- | --- |
| Learners | Children and Adults categories, no age limit. All learners live under one Parent (account holder) login; an adult can add themselves as a learner. |
| Class format | 1-on-1 live video: Learner + Teacher + QC in every class. Family group classes on request. |
| Class length | 30 or 45 minutes |
| Plan | 5 days a week, monthly, prepaid |
| Courses | Noorani Qaida, Nazra, Tajweed, Hifz, Islamic Studies |
| Teacher choice | Parent picks male or female Teacher and QC. Female teacher costs more. |
| Start | No free trial. Pay first; the first class is an assessment class. |
| Timetable | Fixed school-style slots. Parent gives a preferred time per child at signup. Time can be changed twice a month from Settings. |
| Team capacity | 1 Teacher + 1 QC teach 10 learners in an 8-hour shift (30-min classes, 15-min gap; 8 learners if 45-min). Price $100 per learner; Teacher and QC salary $100 each (see financial model) |
| Reports | Daily report after each class + automatic monthly report |
| Staff logins | Separate roles: Quran Teacher, QC, Coordinator, plus Admin |
| Payments | Stripe, monthly prepaid, 5-day grace period |
| Recording | Add-on: £30/month, recordings available for 1 month |
| Payroll | Built in, calculated from classes each Teacher and QC actually took |
| Chat | In-app chat with Teacher and QC; no phone numbers shared |
| Video | Built into the app (LiveKit), not Zoom links |
| Staff location | Pakistan |
| Scale target | Up to 5,000 learners |

**Goals for launch**

- A parent can sign up, add children, pay and get a fixed timetable without speaking to anyone.
- Teacher and QC see only their allotted children, with today's classes one tap away.
- Every class produces attendance and a report the parent can see the same day.

## Roles and permissions

The login screen offers three entries: **Parent**, **Staff** and **Admin**. Staff accounts carry a role (Teacher, QC or Coordinator) that decides which app they see.

| Role | Logs in as | Sees | Can do |
| --- | --- | --- | --- |
| Parent (account holder) | Parent | Own learners only | Add children or self as learner, choose teacher gender and plan, pay, view timetable, change time (2x a month), join class, read daily and monthly reports, chat with Teacher and QC, raise complaints, buy recording add-on |
| Learner (child or adult) | Profile inside the Parent account | Own classes | Joins class from the Parent's login. No separate login (recommended: simpler, safer, one bill). |
| Quran Teacher | Staff | Learners allotted to their team | Timetable, start/join class, log lesson progress (surah/ayah/page/lesson), notes, in-app chat with parents, own payroll summary |
| QC Supervisor | Staff | Learners allotted to their team | Joins every class, English communication, attendance override, approve daily report, rate teacher, handle complaints, chat with parents, review recordings |
| Coordinator | Staff | All families and teams | Allot learners to teams, manage slots and time changes, makeup classes, overdue payment follow-up, group class requests |
| Admin | Admin | Everything | Staff and teams, plans and prices, payroll approval, refunds, reports, settings, overrides |

**Rules**

- Staff never see a parent's phone number or email. All contact happens through in-app chat, which Admin can audit.
- Teacher and QC see billing status (paid / due / overdue) only; Coordinator and Admin see invoices. Nobody sees card details (Stripe holds them).
- Admin can get sub-roles later (Super Admin, Finance) without changing the data model.

## Core user flows

**1. Parent onboarding and first month**

1. Parent signs up (email/phone + password, or Google/Apple sign-in) and sets country and time zone.
2. Adds learners: each is a Child or an Adult (the parent can add themselves). Name, age, gender, current level, course.
3. Per learner: class length (30 or 45 min), teacher gender (male / female), QC gender, and a **preferred time** from the school-style slot list, shown in the parent's local time.
4. System shows the monthly total: per-learner price, female-teacher premium, sibling or family discount, optional recording add-on.
5. Parent pays via Stripe. No free trial: payment comes first.
6. Coordinator allots each learner to a Teacher + QC team that has that slot free (engine suggests the team, Coordinator confirms).
7. The first class is an **assessment class**: the Teacher sets the starting level and the QC explains the plan to the family in English.
8. The timetable is fixed for the month and appears on the parent's, Teacher's and QC's calendars.

**2. A class**

1. Push reminder to parent, Teacher and QC 15 minutes before.
2. All three join the in-app video room from the timetable card.
3. Attendance is marked automatically from join times; QC can correct it (present, late, absent, excused).
4. Teacher logs progress during or after class: lesson, surah/ayah or page, mistakes to revise, homework.
5. QC adds English notes, reviews, and taps **Send report**.
6. Parent gets the daily report: attendance, minutes taught, what was covered, notes, homework.

At month end the system sends an automatic **monthly report** per learner: attendance %, lessons and pages covered, teacher and QC remarks, and next month's goals.

**3. Changing class time**

1. Parent opens **Settings → Change class time** for a learner. Allowed twice per month per learner.
2. The app shows open slots with the same team first, then with other teams of the chosen teacher gender.
3. The parent picks one. The new time applies to all remaining classes that month and rolls over to next month.
4. Teacher, QC and Coordinator are notified. A third change in a month needs the Coordinator. Admin can override.
5. One-off missed classes follow the class policies below (makeup credits), not the time-change limit.

**4. Monthly renewal**

1. Stripe charges automatically before the new month starts.
2. Paid → next month's timetable rolls over unchanged.
3. Failed → parent notified, QC sees the family as overdue, grace period applies (see Billing).

**5. Complaint**

1. Parent raises a complaint from a class or from the help screen.
2. QC handles it and records the resolution; serious ones escalate to Admin.

**6. Adding or removing a child mid-month**

1. Adding a child creates a prorated charge and a new allotment request.
2. Removing a child cancels their future classes, frees team capacity, and changes next month's bill.

**7. Class policies (proposed)**

| Situation | Rule |
| --- | --- |
| Parent cancels 12+ hours before | Makeup class credit. Max 2 makeup credits per learner per month; they must be used within that month. |
| Parent cancels under 12 hours, or no-show | Class counts as taken. No makeup. Teacher and QC are paid. |
| Learner joins late | Class ends at its normal time. 15+ minutes late is marked Late; no-show after 20 minutes is Absent. |
| Teacher or QC absent, or the academy cancels | Mandatory makeup within 7 days, or a credit on the next invoice if no slot fits |
| Technical failure on our side | Treated as academy cancellation |
| Holidays (Eid) | Academy calendar set by Admin; those days are not billed, or are made up |
| Pause | Parent can pause up to 1 month a year (e.g. travel); billing stops and the slot is held only if paid |

All windows are Admin settings, so you can change them later without code.

## Scheduling and allotment engine

The unit of capacity is the **Team** (one Teacher + one QC), not the teacher. A slot can be booked only when the team is free, so team count sets how many students can be taught at once.

**How it works**

- **School-style timetable:** Admin defines fixed hourly slots (e.g. 16:00, 17:00, 18:00, 19:00). Each slot holds a 30 or 45 min class plus buffer.
- **Shifts:** a Team works a 4-hour shift = 4 slots = 4 learners, Monday to Friday. A learner keeps the same slot every weekday.
- **Shifts follow the customers' after-school hours:** a UK/Ireland evening shift (about 20:00–01:00 Pakistan time) and a North America shift (about 01:00–09:00 Pakistan time, by region). Daytime shifts can serve adults.
- At signup the parent picks a **preferred slot per learner**; the engine lists teams with that slot free, filtered by teacher and QC gender and course, ranked by load. Coordinator confirms.
- Siblings are placed in back-to-back slots with the same team where possible.
- Each month the system creates the individual class sessions from each learner's slot.

**Time zones (critical)**

- Store every time in UTC. Show each user their own local time.
- The UK, Ireland, the US and Canada change clocks for daylight saving on different dates; Pakistan does not. A 17:00 London class moves by an hour for a Pakistan-based teacher twice a year. The engine must re-check team availability at each change and flag clashes to QC.

**Capacity rules**

- No double booking of a Teacher, a QC or a learner.
- Max 10 learners per team per 8-hour shift: 30-min class + 15-min gap (Admin setting).
- Admin dashboard shows free slots per shift and per gender, so you know whom to hire next.

**Staffing at your target scale**

| Learners | Teams needed (10 seats, 90% filled) | Teachers + QCs |
| --- | --- | --- |
| 500 | 56 | 56 + 56 |
| 1,000 | 112 | 112 + 112 |
| 5,000 | 556 | 556 + 556 |

With a QC in every class, QC headcount always equals Teacher headcount. Hiring English-speaking QCs (and female staff) is the main constraint on growth.

## Billing and subscriptions

Every family has one Stripe customer and one monthly subscription. Each child is a line item, so adding or removing a child changes the bill automatically.

**Plans (Admin sets prices per currency)**

| Price item | How it bills |
| --- | --- |
| Base plan per learner | Monthly, 5 days a week, priced by class length (30 or 45 min) and category (Child / Adult) |
| Female teacher premium | Extra amount per learner per month when a female teacher is chosen |
| Sibling discount | % off the 2nd, 3rd … learner |
| Family package | One monthly price for up to N learners; also used for family group classes |
| Recording add-on | £30 per learner per month (or local equivalent); recordings kept and viewable for 1 month |

**Rules**

- **Prepaid, no free trial:** charged before the month starts. No timetable until the first payment succeeds; the first class is the assessment class.
- **Currencies:** GBP (UK), EUR (Ireland), USD (USA), CAD (Canada), chosen from the parent's country.
- **Mid-month changes:** a new learner is charged pro rata; a removed learner is credited to the next invoice.
- **Failed payment:** Stripe retries → parent gets push + email → family shows as **Overdue** to the Coordinator → after **5 days** classes pause → they resume as soon as payment clears.
- **Invoices and receipts** come from Stripe and show in the parent's Billing screen.
- **Missed classes:** handled by the class policies (makeup credits), never cash refunds.

**Recommendation on a trial:** keep no free trial, since each trial costs two staff hours. Instead, offer a **first-week guarantee**: if the parent cancels after the assessment class, refund the month minus that class. It lowers the risk of signing up without giving free classes away.

**Payroll (built in)**

- Each Teacher and QC has a pay rate (per class, or monthly salary with per-class deductions; Admin chooses).
- A class counts toward pay when the staff member was present, including when the learner didn't show.
- A class doesn't count when the staff member was absent; their makeup class counts instead.
- Month end: the system produces a payroll sheet per staff member (classes taken, absences, makeups, amount). Admin approves and exports it for payment in Pakistan.

**App store note**

Apple and Google normally require their own in-app billing for digital goods. Live one-to-one tutoring between real people usually falls under Apple's exception for person-to-person services, which allows Stripe. Confirm this at App Store review. Fallback: take payment on the website and show billing status only in the app.

## Screens by role

About 35 screens in total. Mobile and web share the same screens; web gets wider tables for Admin and QC.

**Shared**

- Splash → Role picker (Parent / Staff / Admin) → Login → Forgot password
- Video class room (3 tiles, mute, camera, end, report button)
- Notifications, Profile and settings

**Parent**

| Screen | Purpose |
| --- | --- |
| Sign up + onboarding | Account, country, time zone |
| Home | Today's classes per child, Join button, latest reports, payment status |
| Children | List, add/edit child, course and level |
| Plan and schedule picker | Days per week, preferred times, price preview |
| Checkout | Stripe payment, discount shown |
| Timetable | Month calendar across all children |
| Daily reports | Per child, by date; progress over time |
| Billing | Current plan, next charge, invoices, update card |
| Requests and complaints | Reschedule requests, complaints, status |
| Messages | Chat with the learner's Teacher and QC; Settings: change class time (2x a month), recording add-on |

**Quran Teacher**

| Screen | Purpose |
| --- | --- |
| Today | Classes in order, Start/Join |
| My students | Allotted children, level, last lesson |
| Student progress | Lesson log history, add progress entry |
| Weekly timetable | Own slots in own time zone |

Teacher also gets **Messages** (chat with parents) and **My payroll**.

**QC Supervisor**

| Screen | Purpose |
| --- | --- |
| Today | Live and upcoming classes for their team |
| Attendance and report | Override attendance, edit notes, send daily report |
| Learners and families | Allotted learners, level, billing status |
| Teacher reviews | Rate classes, quality notes, watch recordings |
| Complaints | Inbox, resolve, escalate |
| Messages | Chat with parents |
| My payroll | Classes taken this month, absences, expected pay |

**Coordinator**

| Screen | Purpose |
| --- | --- |
| Allotment queue | New learners waiting for a team; engine suggestions; confirm |
| Slot board | All teams × shifts × slots, free and taken, by gender |
| Time changes and makeups | Requests over the monthly limit, makeup credits to book |
| Overdue payments | Families in grace period, reminders, pause or resume |
| Group class requests | Family group classes to set up |

**Admin**

| Screen | Purpose |
| --- | --- |
| Dashboard | Active students, classes today, attendance %, revenue, overdue, free capacity |
| Staff | Create Teachers and QCs, working hours |
| Teams | Pair Teacher + QC, see load |
| Families and students | Search, allot, move between teams |
| Plans and pricing | Plans, prices per currency, discounts, family package |
| Finance | Payments, refunds, Stripe sync, payroll export (hours per staff) |
| Reports | Attendance, teacher ratings, complaints, churn |
| Settings | Class length, grace days, notice window, reminders |

## Data model

Sixteen core tables. The chain that matters is **Family → Student → Enrollment → Schedule pattern → Class session → Attendance + Lesson log → Daily report**.

| Table | Key fields | Links to |
| --- | --- | --- |
| users | id, email, phone, password hash, role (parent / teacher / qc / admin), time zone, status | — |
| families | id, parent\_user\_id, country, currency, stripe\_customer\_id | users |
| students | id, family\_id, name, DOB, gender, level, course, status | families |
| staff\_profiles | user\_id, gender, languages, courses taught, working hours (JSON), pay rate | users |
| teams | id, teacher\_id, qc\_id, active, max classes per day | staff\_profiles |
| plans | id, name, type (per child / family), days per week, class minutes, prices per currency, max children | — |
| subscriptions | id, family\_id, stripe\_subscription\_id, status (active / past\_due / paused / cancelled), current period | families |
| enrollments | id, student\_id, plan\_id, team\_id, start date, end date, status | students, plans, teams |
| schedule\_patterns | id, enrollment\_id, weekday, start time UTC, duration | enrollments |
| class\_sessions | id, enrollment\_id, team\_id, start UTC, end UTC, status (scheduled / live / done / missed / rescheduled / cancelled), video room id, recording URL | enrollments, teams |
| attendance | session\_id, person (student / teacher / qc), join time, leave time, mark (present / late / absent / excused) | class\_sessions |
| lesson\_logs | session\_id, course, lesson/surah, from ayah/page, to ayah/page, mistakes, homework, teacher notes | class\_sessions |
| daily\_reports | session\_id, qc notes, minutes taught, sent at, read at | class\_sessions |
| requests | id, family\_id, session\_id, type (reschedule / complaint / cancel), status, handled by, resolution | families, class\_sessions |
| teacher\_reviews | session\_id, qc\_id, rating 1–5, notes | class\_sessions |
| payments / invoices | stripe ids, amount, currency, status, paid at | subscriptions |

Also needed: messages, notifications, audit log (who changed what), and app settings.

**Added in v2:** `students` gets `category` (child / adult). New tables: `shifts` and `slots` (school-style timetable), `time_changes` (counts the 2-per-month limit), `makeup_credits`, `recordings` (expiry after 1 month), `payroll_runs` and `payroll_items`, `chat_threads` and `chat_messages`. Subscription line items carry teacher gender and the recording add-on.

## Architecture and tech stack

*Diagram: One backend serves the mobile and web apps for every role (system architecture · 2 apps, 1 API, 7 services)*

Both apps talk only to one API, so the business rules (who sees which child, billing state, scheduling) live in one place.

| Layer | Choice | Why |
| --- | --- | --- |
| Mobile | Flutter | One codebase for iOS and Android; LiveKit and Stripe both have Flutter SDKs |
| Web + Admin | Next.js (React) | Same API; fast data tables for Coordinator and Admin; marketing site with SEO |
| Backend | Node.js + NestJS (TypeScript) | Clear modules: auth, scheduling, billing, classes, payroll, chat |
| Database | PostgreSQL (managed, e.g. AWS RDS) | Relational data, strict no-double-booking rules; easily handles about 110,000 classes a month at 5,000 learners |
| Background jobs | Redis + BullMQ | Monthly session generation, reminders, monthly reports, grace-period checks, payroll runs, recording expiry |
| Video | LiveKit (open source): LiveKit Cloud first, self-hosted later | Built into the app, lowest cost at scale, webhooks for automatic attendance, recording built in |
| Storage | Cloudflare R2 or AWS S3 | Recordings and files; R2 charges nothing for downloads, which suits video playback |
| Payments | Stripe Billing + webhooks | Subscriptions, proration, retries, invoices, 4 currencies |
| Chat | Built on our API + WebSockets | Keeps all messages auditable, no phone numbers shared |
| Notifications | Firebase Cloud Messaging + email (Resend) | Reminders, reports, payment alerts |
| Hosting | AWS (eu-west for UK/Ireland data) | Scales to 5,000 learners; GDPR-friendly region |

## Video: built into the app vs Zoom links

**Recommendation: build video into the app with LiveKit.** At 5,000 learners it costs about the same as Zoom links. It also keeps everything in one app: one-tap join, automatic attendance, safe recording and no shareable links.

Cost per learner per month (22 classes × about 40 min × 3 people = about 2,640 participant-minutes):

| Option | Price basis | Per learner / month | At 5,000 learners / month |
| --- | --- | --- | --- |
| Zoom links (Workplace Pro) | $14.16 per licence, 1 per teacher | about $3.50 | about $17,700 |
| Zoom Video SDK (in-app) | $0.0035 per participant-minute | about $9.20 | about $46,000 |
| Agora (in-app) | $3.99 per 1,000 participant-minutes (HD) | about $10.50 | about $52,700 before volume discounts |
| **LiveKit Cloud (in-app)** | $0.0004 per minute + $0.10 per GB of data | **about $3 (estimate)** | **about $15,000 (estimate)** |
| LiveKit self-hosted | Own servers + bandwidth | lower still (estimate) | needs a DevOps engineer |

**Why not Zoom links:** parents leave your app and need Zoom installed; links can be forwarded; attendance and recording sit in Zoom, not your system; the free Zoom plan cuts 3-person meetings at 40 minutes, so every teacher needs a paid licence.

**Recording add-on check:** LiveKit recording costs about $0.015 per recorded minute. 22 classes × 40 min is about $13 per learner per month plus storage, so the £30 add-on leaves a healthy margin.

Data use per learner is an estimate (about 1 Mbps per person on mobile). Confirm with a 2-week pilot before you set final prices.

Sources: [Zoom Video SDK rates](https://explore.zoom.us/docs/en-us/video-sdk-rates.html) · [Agora pricing](https://www.agora.io/en/pricing/video-calling) · [LiveKit pricing](https://livekit.com/pricing) · [Zoom Pro price, 2026](https://www.lilachbullock.com/zoom-pricing/)

## Running costs: two setups compared

Video is 80–90% of the tech bill. Database, servers and storage stay small at every size. Start with the managed setup (A); move video and the database to setup B at around 1,000–1,500 learners, when the savings pay for a DevOps engineer.

Monthly, USD, approximate. Assumes 22 classes × about 40 min × 3 people per learner, and 10% of learners buying the recording add-on.

| Item | A: Managed (Supabase + Render + LiveKit Cloud) | B: AWS + self-hosted LiveKit | Difference |
| --- | --- | --- | --- |
| Database (PostgreSQL) | 500 learners: $25–85 (Supabase Pro + compute) · 5,000: $200–400 | 500: about $50 (RDS db.t4g.medium) · 5,000: about $190 single / $380 with standby (db.t4g.xlarge) | Similar. Supabase also gives login and file storage built in. |
| API servers | 500: $50–100 · 5,000: $300–600 | Similar | Similar |
| Redis (jobs) | $10–100 | $15–100 | Similar |
| Video | 500: about $1,200–1,500 · 5,000: about $15,000 | 500: not worth it yet · 5,000: a fraction of A, mostly servers + bandwidth (pilot to confirm) | **The big saving**: B can cut video cost by more than half at 5,000 learners but needs a DevOps engineer |
| Recording storage (Cloudflare R2, $0.015/GB, free downloads) | 500: under $10 · 5,000: about $75 | Same | None |
| Recording processing ($0.015/min on LiveKit Cloud) | 500: about $660 · 5,000: about $6,600 | Much lower when self-hosted | Paid for by the £30 add-on in both cases |
| Push notifications (Firebase) | Free | Free | None |
| Email | $20–100 | $20–100 | None |
| App stores | Apple $99/year, Google $25 once | Same | None |
| **Tech total (excl. recording)** | **500: about $1,400–1,900 · 5,000: about $16,000** | **5,000: roughly $5,000–8,000 incl. DevOps time (estimate)** |  |

**Payment fees (not tech, but the next biggest cost):** Stripe UK charges 1.5% + 20p for standard UK cards and 2.5% + 20p for EEA cards (Ireland), plus 0.7% of volume for Stripe Billing subscriptions. US and Canadian cards on a UK Stripe account cost more as international cards. Opening a Stripe account in the US or Canada as well can cut this later.

Per learner, tech cost is about $3–4 a month with setup A and lower with B. That is small against a monthly fee, so video quality and reliability should drive the choice, not cents.

Sources: [Supabase pricing](https://supabase.com/pricing) · [AWS RDS db.t4g prices](https://www.bytebase.com/dbcost/rds/instance/db.t4g.medium/) · [Cloudflare R2 pricing](https://developers.cloudflare.com/r2/pricing/) · [Stripe UK pricing](https://stripe.com/gb/pricing) · [LiveKit pricing](https://livekit.com/pricing)

## Safeguarding, privacy and compliance

The platform teaches children online, so parents in the UK, Ireland and North America will expect visible child-safety measures. These are also strong selling points.

- **No private contact:** Teachers and QCs talk to families only inside the app. Phone numbers and emails stay hidden from staff.
- **Recorded classes** with parental consent at signup; recordings kept for a set period (e.g. 30 days) and shown only to QC, Admin and that parent.
- **QC in every class** means no child is ever alone on a call with one adult. Say this on the marketing site.
- **Staff vetting:** ID and background checks recorded per staff member in Admin.
- **Data protection:** GDPR (UK, Ireland), COPPA rules for under-13s in the US, PIPEDA (Canada). Parent gives consent for the child; data export and delete on request; a privacy policy and terms are required before launch.
- **Security:** encrypted connections, hashed passwords, role checks on every request, audit log of schedule and billing changes, and no card data on our servers (Stripe holds it).

Get a short legal review of the privacy policy and consent wording before going live.

## Phased roadmap

*Diagram: Ship the mobile MVP first, then web and sibling groups (roadmap · 4 phases, not to scale)*

The clickable HTML prototype comes next, so you can test every screen before any code is written. The MVP includes the Admin role inside the mobile app, as you asked; the full web app follows in Phase 2.

**Sibling group classes (Phase 2):** siblings from the same home join one video room with one team. Billing is a group price per household instead of per child. Lesson logs and reports stay per child, so the data model needs only a `group_id` on the session.

## Open questions and assumed defaults

These defaults are used in the spec until you change them.

| Topic | Default assumed |
| --- | --- |
| Slot buffer | 15 min between classes in an hourly slot |
| Makeup credits | Max 2 per learner per month, 12-hour notice |
| Recording retention | 1 month, then deleted automatically |
| Reminders | Push + email, 15 minutes before class |
| Pause | Up to 1 month a year |
| First-week guarantee | Refund minus the assessment class if cancelled after it (your call) |

**Still to decide**

- [ ] App name and logo (prototype uses the placeholder name **Rattil**, from "wa rattil il-Qur'an tartila"; check trademark and store availability)
- [ ] Prices: base plan (30 / 45 min, child / adult), female-teacher premium, sibling discount, in GBP, EUR, USD and CAD
- [ ] Exact slot times per shift (UK/Ireland and North America)
- [ ] Teacher and QC pay model and rates
- [ ] Keep or drop the first-week guarantee
- [ ] Stripe account country (UK only, or UK + US/Canada later)
