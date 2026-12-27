# 5. Open questions, known issues and next steps

## Owner decisions still needed

Full wording in `docs/team/reviews/round5/plan.md` ("Questions for the owner") and `docs/team/reviews/owner_questions.md`.

| # | Question | Blocks |
|---|---|---|
| **Q5-1 (urgent)** | Which days does the academy close (Eid, holidays)? In Ramadan, do class times move, and for whom? | B-041, B-042: must be live before 1 Feb 2027 |
| Q5-2 | Crash reports: Firebase Crashlytics or Sentry? (needs a privacy-notice line) | code #717, #718, #869 |
| Q5-3 | Create the Resend email account (EU) and give a test key | B-019 legal notices and email receipts |
| Q5-4 | How long to keep a deleted family's records (e.g. 6 years for payments; check with the lawyer) | purge job |
| Q5-5 | Office sign-in code rule ships off; the Admin turns it on. OK? | B-299 wording |
| Q5-6 | No makeup credit for a placement assessment that doesn't run. OK? | going ahead unless told |
| New | Should a deleted family's donation **receipt email** be erased? (Gift Aid records must be kept for HMRC) | R5-9 follow-up |
| New | Onboarding sheet still labels Vancouver "Pacific" though new zone data has it on -7 all year | wording |
| Q4-1 … Q4-26 | One adult per family, staff pay when classes don't run, seat while paused, consent withdrawn, third time change, currency after a move, course complete, report timing, plan change timing, old homework, credit/refund limits, Coordinator contacts, save offers, Admin writes QC reports, QC targets, … | various backlog items |
| Q-06 … Q-09 | Email provider, Stripe webhook events, **Stripe test runs**, **lawyer review** | UK payments from 1 Jan 2027 |

## Things only the owner can provide

- A **Fajr adhan** (with "As-salatu khayrun min an-nawm") and a **Makkah adhan**: a recording by a local muezzin with written permission, or written permission from a channel. Wikimedia Commons has CC BY files (`Adhan, Great Mosque of Mecca - Jan 21, 2013.webm`; `Eid al-Fitr Fajr azan at Malmö Mosque - 19 August 2012.webm`) but downloads were refused (HTTP 429) for hours; they can be downloaded in a browser and sent to the team. When added: set `inAppFajr` in `app/lib/data/companion/prayer_adhan.dart`, add a Makkah `Muezzin`, record both in `app/assets/adhan/SOURCE.md`.
- The Commons SHA-1 of the Madinah and Calm adhan originals for `SOURCE.md` (Commons rate-limited the lookup).
- Live Supabase project, Stripe/Safepay/LiveKit/Firebase keys (as secrets), signing key for Play.
- Real-phone checks: `docs/team/phone_test_checklist.md` (office codes, offline chat, account deletion, notification controls, fast dhikr, phone-call pause, time zones).

## Security notes

- The repository is **public** since 27 Dec 2026. History was scanned: no real keys or passwords. But `supabase/demo_people.sql` creates demo accounts, including an **Admin**, with the public password `Rattil@123`. Never run it on the live project; if it was run, delete those accounts.
- One commit carries the owner's email as author.

## Known issues (open, small)

- QA-R5-01 (P3): "Submit opens on 1 January" wording between 00:00 and 05:00 PKT on the team attendance screen.
- QA-R5-12, -13, -14 (P3): QC detail rows don't name whose time; scored assessment rows have no date; Admin tile "Late or missed" vs filter "Late".
- Push: if only some messages fail, no health alert (each failure is logged).
- Lesson log, notes and request forms have no character counters (the server refuses long text with a plain message).
- `Muezzin(id: 'madinah')` (an old download voice, never offered) is still in `prayer_adhan.dart`.
- "Earlier homework" covers about the last month only.
- The demo rarely has homework "this week" from Monday to Thursday (B-242 will make the demo tell one story).

## Next round (R6), in order

1. **Owner's new request:** listen to a surah or an ayah from the Quran page itself. Plan: `docs/team/reviews/round6/quran_listen_plan.md` (waiting for the owner's OK).
2. B-034 deletion at the end of the paid period; B-401 office recovery codes; B-242 demo data tells one story.
3. **B-041, B-042 holidays and Ramadan** (as soon as Q5-1 is answered; before 1 Feb 2027).
4. P1 product items: B-023/B-024 add a learner, B-029 placement gate, B-027 safeguarding cases, B-296 report a concern from Account, B-297 one adult only, B-295 team told on pause/stop, B-300 Play alarm permission, B-035/B-036 leave and cover.
5. B-043 prayer blocks and clock-change check (before 28 Feb 2027).
6. P2 checklist tasks: B-321 offline, B-320 drafts, B-310 empty states, B-319 number keyboards, B-324 accessibility, B-309/B-308, B-334, B-322, B-328.

Also from earlier plans: the recordings add-on (LiveKit Egress to R2), privacy-policy and account-deletion web pages (Play Store needs both links), the Next.js web app and desktop Admin (Phase 2).
