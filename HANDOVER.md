# Rattil: handover

Read this file first. It says what Rattil is, where everything stands on 27 Dec 2026, how the work is done, and what is left. The files in `docs/handover/` go deeper, one subject each.

| File | What it covers |
|---|---|
| `HANDOVER.md` (this file) | The whole picture in one page |
| `docs/handover/01-product-and-status.md` | What the app does for each role, and what is finished, half-done and not started |
| `docs/handover/02-architecture-and-code-map.md` | How the app and server are built, and where each part lives |
| `docs/handover/03-build-test-release.md` | How to run the checks, get an APK, connect the real server and release |
| `docs/handover/04-team-workflow-and-rules.md` | How the AI team works in rounds, and the owner's rules that must never be broken |
| `docs/handover/05-open-questions-and-next-steps.md` | Owner decisions still needed, known issues, and the next round |

The whole chat that built the app is in `docs/chat-history/` (readable copy, zipped).

Older context files are still correct and are linked from these: `docs/00-start-here.md` (business idea and decisions), `README.md` (setup steps), `docs/team/backlog.md` (every item with its status).

## In one paragraph

Rattil is an online Quran academy. Families in the UK, Ireland, the USA and Canada pay monthly for live 1-on-1 Quran classes. Every class has a learner, a Quran Teacher (in Pakistan) and a QC (quality control) person who speaks English with the family, marks attendance and writes the daily report. Coordinators place learners into teams and handle requests; the Admin runs staff, prices, payroll and settings. A free "Read" side (Quran, listening, adhkar, tasbeeh, prayer times, adhan, Qibla, Fajr alarm) is open to anyone and brings families in. "Rattil" is a placeholder name.

## Where things stand (27 Dec 2026)

- **Code:** branch `claude/blissful-heisenberg-nf6p0b`, last code commit `5a51d82` ("Round 5 QA: verify all batches and fix the findings"). `main` is older; all work is on this branch.
- **App:** Flutter, every role has its own sign-in and screens. Runs fully in **demo mode** (sample academy, nothing saved) until the Supabase keys are added.
- **Server:** Supabase (Postgres with row level security), 78 migrations, 69 tables, 15 Edge Functions. Not yet deployed to a live project by the team; `dist/rattil_database.sql` is the one-file install.
- **Checks:** `flutter analyze` clean; about 940 app tests pass; all database checks pass (`DB CHECKS OK`); Deno function tests pass.
- **APK:** built by GitHub Actions on every push and put on the Releases page:
  https://github.com/faaizan00ahmad-ai/rattil-app/releases/download/latest-apk/rattil-1.0.0-1.apk
- **Repository:** public since 27 Dec 2026 (made public so GitHub Actions minutes are free). See the warning about demo passwords in `05-open-questions-and-next-steps.md`.
- **Rounds done:** 1 to 5. Round 5 closed 49 of the 282 open items from the owner's two 1000-item checklists. Summary: `docs/team/reviews/round4/checklist_summary.md`, plan: `docs/team/reviews/round5/plan.md`, QA: `docs/team/qa_verify_r5.md`.

## Most urgent

1. **Owner question Q5-1:** academy holidays and Ramadan class times. Ramadan starts about 8 Feb 2027; B-041 and B-042 must be live before 1 Feb.
2. **UK subscription rules start 1 Jan 2027:** Stripe test runs and a lawyer's review are needed before taking UK payments.
3. **Demo accounts:** if `supabase/demo_people.sql` was ever run on the real project, delete those accounts (the password `Rattil@123` is public now).
4. **Fajr and Makkah adhan recordings:** not in the app yet; Fajr plays the normal adhan. Needs a licensed recording (a local muezzin, or written permission).
5. **Owner's new request (planned, not built):** listen to a surah or an ayah from the Quran page itself. Plan: `docs/team/reviews/round6/quran_listen_plan.md`.

## Rules that must never be broken (full list in `04-team-workflow-and-rules.md`)

- Never type or generate religious text (Arabic, translations, meanings). Only authentic, licensed sources, each recorded in a `SOURCE.md` with licence and checksum. Never change Quran text or the KFGQPC fonts.
- No yellow, amber, gold or orange anywhere in the design. Mobile style is "Style A": clear frosted glass, monochrome, black or charcoal text, black pills.
- No secrets in files (Stripe, LiveKit, payment-gateway, Firebase service account, Supabase service_role). Keys are Supabase function secrets or GitHub repository secrets that the owner sets.
- Screens must fit 360 x 780 at 1.0x text and 320 x 640 at 1.3x text.
