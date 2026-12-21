# Rattil product team: how we work

Four agents build Rattil together. They talk through the files in this folder;
the lead (the main Claude Code session) runs each round, commits and pushes.

| Role | Agent | Writes |
|---|---|---|
| Business software consultant | `business-consultant` | `business_review.md` |
| Project manager | `project-manager` | `backlog.md` (the single source of what to build next) |
| Software developer | `software-developer` | code, tests, `dev_log.md` |
| QA engineer | `qa-engineer` | `qa_report.md` |

## A round
1. **Consultant** reads `docs/` (the spec, business rules, critique) and the app, and lists gaps against the business: what a real Quran academy with Parents, Learners, Teachers, QCs, Coordinators and Admins in the UK, Ireland, US and Canada needs that the app does not do yet, or does wrong.
2. **QA** runs every check, reads the code and lists bugs, missing tests and rough edges, each with steps to reproduce.
3. **Project manager** merges both into `backlog.md`: small items, each with an id (R<round>-<n>), priority (P0 broken, P1 business-critical, P2 important, P3 nice), owner, acceptance criteria and status (todo / doing / done / verified / rejected).
4. **Developer** builds the P0 and P1 items in order, with tests, and updates their status and `dev_log.md`.
5. **QA** verifies each done item against its acceptance criteria, marks it verified or reopens it with the reason.

## Rules for everyone
- The app is Flutter 3.50 / Dart 3.14 in `app/`; Material comes from `package:material_ui/material_ui.dart`. State: Riverpod 3; routing: go_router; offline: drift.
- The backend is Supabase in `supabase/`: migrations (RLS on every table, `private` helpers are security definer, RPCs revoked from public/anon and granted to authenticated and service_role), `seed.sql`, `demo_people.sql`, edge functions (Deno).
- Demo mode (no Supabase config) uses the demo repositories and `lib/core/demo_people.dart`. Every feature must work in demo mode **and** against Supabase.
- Checks that must stay green:
  - `export PATH=/opt/flutter/bin:$PATH; cd app && flutter analyze && flutter test`
  - Database: see the command in `docs/team/db_checks.sh`.
- Tests must not depend on the time of day (open sheets directly, build classes relative to now).
- New migrations: a new file with a later timestamp; never edit an applied migration. After a migration, run `scripts/build_database_file.sh`.
- Keep screens phone-sized (360 x 780) without overflow.
- Plain English in the UI. No secrets in the repo. Never put model names in files.
- Agents do not commit or push; the lead does.
