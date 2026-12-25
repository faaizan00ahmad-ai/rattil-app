# R4-0 (QA, Batch 0): re-verify the UK payment items before 1 January 2027

You are the QA engineer for Rattil (Flutter app in `app/`, Supabase backend in `supabase/`). Work in `/home/user/rattil-ui`. This is not a developer task: you check, you do not fix product code.

## Goal
The UK subscription rules start on **1 Jan 2027**. Six items that decide whether we may take UK payments were fixed after QA verify round 3 and have never been re-verified: **B-009, B-016, B-017, B-018, B-020, B-021**. Re-verify each against its acceptance criteria and the QA-R3 findings it fixed, and mark it verified or reopened by **29 Dec 2026**. This matters to the owner (lawful payments) and to every UK Parent (cancel, refunds, notices).

## Read first
- `docs/team/CHARTER.md` (rules), `docs/team/review_kit.md` (how to sign in as each demo role).
- `docs/team/backlog.md`: the entries B-009, B-016, B-017, B-018, B-020, B-021 (each has "QA verify r3" and "Dev (QA-R3 fixes)" lines).
- `docs/team/qa_verify_r3.md`: QA-R3-01 to QA-R3-13 and QA-R3-16, the holes those items had.
- `docs/team/dev_log.md`: the "QA verify round 3 fixes" entry (what was changed and how to see it).
- Probes: `supabase/tests/qa_verify_r3_probe.sql`, `supabase/tests/r3_fixes_check.sql`, `supabase/tests/r2_billing_check.sql`; app test `app/test/qa_verify_r3_test.dart`.

## What to do
1. Run the checks:
   - `export PATH=/opt/flutter/bin:$PATH; cd /home/user/rattil-ui/app && flutter analyze`
   - `flutter test -j 1 test/qa_verify_r3_test.dart test/r2_billing_test.dart test/onboarding_flow_test.dart test/meet_start_test.dart test/meeting_links_test.dart` (use the files that exist; list the ones you ran).
   - `RATTIL_CI_DB=ci_qa_uk bash /home/user/rattil-ui/docs/team/db_checks.sh` (it must end with `DB CHECKS OK`).
2. For each of the six items, tick through every acceptance box: in demo mode (Parent Ahmed, the Khan family; Sana for B-009), and with SQL on the database `db_checks.sh` leaves (`psql -h /var/tmp/rattilpg -p 54329 -U postgres -d ci_qa_uk`). Re-run the exact repro of each QA-R3 finding the item fixed (QA-R3-01, -02, -03, -05, -06, -07, -08, -10, -11, -12, -13, -16 as they apply).
3. Write a new probe only if a hole is still open: `supabase/tests/qa_verify_r4_uk_probe.sql`, failing by design, not wired into `db_checks.sh`.
4. Do not change product code, migrations, `db_checks.sh` or CI.

## Report
- Add a section "## UK payment gate (round 4)" at the end of `docs/team/qa_verify_r4.md`: one row per item (verified, or reopened with the reason and the repro), and the commands you ran with their results.
- In `docs/team/backlog.md`, set each item's status to **verified** (QA verify r4 UK gate) or reopen it as **todo** with the reason in one line.
- Add a short entry at the end of `docs/team/dev_log.md`: "QA: UK payment gate (round 4)", the result per item.
- If any item is reopened, say so first in your reply to the lead: it blocks UK payments, and the lead schedules the fix ahead of Batch 2.

## Owner rules that apply
- No real keys or personal data in files. Plain, short English. Never generate religious text.
- Tests and probes must not depend on the time of day.
