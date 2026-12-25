# Rattil product team: how we work

Agents build Rattil together. They talk through the files in this folder.
The lead (the main Claude Code session) runs each round, commits and pushes.

| Role | Agent | Writes |
|---|---|---|
| UI/UX designer | `ui-ux-designer` | `reviews/round<N>/ui_ux.md` |
| Code reviewer | `code-reviewer` | `reviews/round<N>/code.md` |
| Tech-stack reviewer | `tech-stack-reviewer` | `reviews/round<N>/tech_stack.md` |
| Product manager | `product-manager` | `reviews/round<N>/product.md` |
| Business software consultant | `business-consultant` | `business_review.md` |
| QA engineer | `qa-engineer` | `qa_report.md` |
| Project manager | `project-manager` | `backlog.md`, `dev_prompts/R<N>-<n>.md`, `reviews/round<N>/plan.md` |
| Software developer | `software-developer` | code, tests, `dev_log.md` |

## A round
1. **Review.** The four reviewers work at the same time, each on its own area. Each goes screen by screen and section by section through the screen map in `review_kit.md`, and writes its own report:
   - UI/UX designer: how each screen looks and feels to use;
   - code reviewer: the code behind each screen;
   - tech-stack reviewer: the stack, build, performance and release;
   - product manager: whether each screen does the user's job and the business's.
2. **Plan.** The project manager merges the reports into `backlog.md` and writes one complete prompt per developer task in `dev_prompts/`. It also groups the tasks into batches that touch different files.
3. **Build.** The lead starts one developer agent per prompt file, batch by batch. Each developer gets exactly its prompt file.
4. **Verify.** QA checks each done item against its acceptance criteria, and marks it verified or reopens it with the reason.
5. **Ship.** The lead runs every check, commits, pushes and sends the APK.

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
