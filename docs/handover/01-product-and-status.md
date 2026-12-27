# 1. Product and status

What the app does for each person, and how finished each part is on 27 Dec 2026. The business idea and decisions (prices, class policies, teams, markets) are in `docs/00-start-here.md`; the full spec is `docs/02-product-and-technical-spec.md` and the rules are `docs/03-business-rules-and-compliance.md`.

Status words: **Built** = in the app, tested, verified by QA. **Partly** = works but a known part is missing. **Not built** = planned only.

## People and sign-in

| Person | Sign-in screen | What they do |
|---|---|---|
| Parent | Parent | Signs up the family (up to 5 learners), pays, sees timetable and reports, chats, changes time, cancels classes, raises complaints, deletes the account |
| Learner | Learner (username + PIN, set up by the parent) | Joins class, homework ("I've done it"), progress, timetable, own chat |
| Quran Teacher (Pakistan) | Staff | Accepts classes, joins, writes remarks, sees students and pay |
| QC | Staff | Starts each class (Google Meet link or in-app video), marks attendance, writes daily and weekly reports, placement assessments, complaints, team attendance sheet |
| Coordinator | Staff | Allotment of new learners to teams, requests, makeups, overdue families, QC oversight |
| Admin | Admin | Everything: staff and teams, pay and payroll, prices, settings, modules, donations, scholars, health alerts |
| Reader | "Read Quran free" | Free Quran, listening, adhkar, tasbeeh; can become a parent ("Learn with a teacher") |
| Scholar | Staff (invited with role Scholar) | Answers questions, takes booked calls |
| Guest | "Explore Islam free" (no account) | Islamic companion: prayer times, Qibla, Hijri, Zakat, Quran parts the Admin has on |

Demo sign-ins for every person are in `README.md` ("Getting the APK"). Password `Rattil@123`, learner PIN `123456`. These are demo-only.

## Status by area

| Area | Status | Notes |
|---|---|---|
| Parent onboarding, quote, consent | Built | One transaction (`submit_onboarding`). R5-11 added the home time zone row |
| Allotment and timetable | Built | Coordinator queue with team suggestions; fixed Mon–Fri slots |
| Class day (Teacher log, QC attendance, daily report) | Built | Attendance in one call (R5-1); Joined/Left times use the phone's own time |
| Placement assessment | Built | No makeup credit if it doesn't run (owner question Q5-6) |
| Requests (change time, cancel, complaints, makeups) | Built | Complaints escalate QC → Coordinator → Admin |
| Chat | Built | Realtime, offline copy; phone numbers and emails removed by the database. Offline view added in R5-12 |
| Payments (Stripe) | Built, not live-tested | Needs Stripe test runs before UK payments on 1 Jan 2027 |
| Donations (Stripe + Safepay PKR) | Built, off by default | `docs/team/payments_pakistan.md` |
| Video | Built | Google Meet (default) and LiveKit in-app, switched by the Admin |
| Recordings add-on | Partly | 30-day expiry exists; LiveKit Egress to R2 and the parent's list are not built |
| Admin: payroll, pay per person, quality scorecard, class monitor | Built | "Approve anyway" needs a reason (R5-5) |
| Modules & permissions | Built | Every part can be switched for everyone, a role or one person |
| Notifications (bell + push) | Built | Push needs the Firebase secrets; failures raise health alerts (R5-3) |
| Health alerts for the Admin | Built | `run_health_check` every 15 minutes |
| Office sign-in code (authenticator) | Partly | Built and off by default; recovery codes are B-401 (R6) |
| Account deletion | Built | Parent: names and messages erased, payments/consents/attendance/safeguarding kept as "Deleted family" (R5-9). Deletion at the end of the paid period is B-034 (R6) |
| Copy my data | Built | |
| Safeguarding | Partly | Concerns can be reported; full case handling is B-027 (R6) |
| Holidays and Ramadan timings | Not built | B-041, B-042; urgent, waiting for Q5-1 |
| Scholars (ask, book a call, Q&A library) | Built, off by default | Paid calls not built (leave prices at 0) |
| Read side: Quran text, mushaf pages, translations | Built | Licensed sources only (`app/assets/**/SOURCE.md`) |
| Read side: listening | Built | One player with notification controls and stop (B-396). **Owner's new request:** listen on the Quran page itself, see `docs/team/reviews/round6/quran_listen_plan.md` |
| Adhkar, Tasbeeh with voice counter | Built | Fast dhikr counting tuned in R5 (B-398); needs a real-phone check |
| Prayer times, Qibla, Hijri, Zakat, 99 Names | Built | Location never leaves the phone |
| Adhan inside the app | Built | Madinah (default, CC BY 3.0), Calm adhan (CC0), Aaqib Azeez (CC0), plus a chime. **No Fajr adhan and no Makkah adhan yet** |
| Fajr photo alarm | Built | Highlighted on Prayer and Home (B-399) |
| Web app / Admin on desktop | Not built | Next.js, Phase 2 |
| iOS | Builds in principle | Not tested on an iPhone; App Store keys are owner secrets |

## Checklist progress (the owner's two 1000-item lists)

`docs/team/checklists/design_1000.txt` and `code_1000.txt`. Summary in `docs/team/reviews/round4/checklist_summary.md`:
- Met before R4: 813 (design 339, code 474). Not applicable: 745. Not audited: 134.
- Gaps found: 308. Fixed in R4: 26 (+11 partly). Fixed in R5: 49. **Still open: about 233**, of which 32 wait on the owner (answers, accounts or keys).
