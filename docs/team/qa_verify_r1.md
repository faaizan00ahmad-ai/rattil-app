# QA verification, round 1 (B-001 to B-007, B-069, B-070)

Owner: qa-engineer. Code checked: `8afd7f5` (head of `claude/blissful-heisenberg-nf6p0b`), in the worktree branch `worktree-agent-aa85804214815ff4a`. Nothing committed.

## Checks run

| Check | Result |
|---|---|
| `flutter analyze` | No issues |
| `flutter test`, real clock (Mon 21 Dec, about 20:50 UTC, so after 16:30 UTC) | 101 passed |
| `flutter test --dart-define=RATTIL_TEST_CLOCK=2026-12-21T20:30:00Z` | 101 passed |
| `flutter test --dart-define=RATTIL_TEST_CLOCK=2026-12-26T23:55:00Z` (Saturday, near midnight) | 101 passed |
| `TZ=America/Vancouver`, clock `2026-12-22T07:50:00Z` (23:50 local), QA tests included | 104 passed |
| `TZ=Europe/Dublin`, clock `2027-03-28T00:55:00Z` (5 minutes before the clocks change), QA tests included | 104 passed |
| `RATTIL_CI_DB=ci_qa bash docs/team/db_checks.sh` | `DB CHECKS OK` (all 6 checks PASSED) |
| New: `supabase/tests/qa_verify_r1_probe.sql` (on `ci_qa`, after demo people and demo donations) | `QA VERIFY R1 PROBES PASSED` |
| New: `app/test/qa_verify_r1_test.dart` | 3 passed |
| `scripts/build_database_file.sh` rerun | `dist/rattil_database.sql` unchanged (already up to date) |
| Applied migrations edited? (`git diff a9ed11a..HEAD -- supabase/migrations`) | No. Only new files were added. |
| Do the reader and donations migrations redefine anything from the security migrations? | Only `private.handle_new_user`, which was reviewed: sign-up still makes only `reader` or `parent`, and `account_type: admin` still gives `parent` |

The QA tests are in the worktree branch `worktree-agent-aa85804214815ff4a`. All of them pass, so none of them shows a bug:
- `supabase/tests/qa_verify_r1_probe.sql`. Its checks: the QC can't change a learner's family or gender. The QC can't edit a level-1 complaint directly. The Teacher can't write the learner's attendance. The Teacher gets no link more than 10 minutes early. A paused family gets no link inside the 10-minute window, and an active family does (control). A reader, with donations on and data present, sees only reference data, the causes and her own gift. A reader can't open join info, raise a complaint, open a chat, list slots or see team attendance. A donor can't update, delete or mark paid her gift, and can't call the webhook or refund handlers. Gift Aid stays off without a charity number and on dollar gifts. Zakat stays hidden while the switch is on but the policy is blank. The Coordinator can't change the donation or Read-side settings. A learner can't call `become_parent` or give.
- `app/test/qa_verify_r1_test.dart`. Its checks: a reader can't open `/parent`, `/learner`, `/teacher`, `/qc`, `/coordinator` or `/admin` by address. Donate shows for a parent and a reader, and is hidden for a learner (this test has a positive control). "Enroll myself" goes through onboarding to the parent home, and the reader's 2:255 bookmark is still under Quran and Adhkar, Bookmarks.

Recommendation: add `qa_verify_r1_probe.sql` to `db_checks.sh` and CI after `donations_check.sql`. The "reader sees nothing" loop in `reader_check.sql` runs before `demo_donations.sql` is loaded, so it checks the donation tables only while they are empty.

## Verdicts

| Item | Verdict | Notes |
|---|---|---|
| B-001 Tests pass at any time of day | **VERIFIED** | The suite is green at the real evening clock, at 20:30, at Saturday 23:55, at 23:50 Vancouver and across the Dublin clock change. `any_time_of_day_test.dart` runs the today checks and Learner Home **Join class** at 08:00, 16:45, 20:00 and 23:50 UTC. New code breaks the one-clock rule (QV-08), but no test fails because of it. |
| B-002 Learner record guard | **VERIFIED** | Probes HOLE 1 and 1b to 1g raise. QA added the QC case (V1, V1b). The office edits every field. Parents still edit name and age. |
| B-003 Attendance: QC or office only | **VERIFIED** | Probes HOLE 2 and 2b to 2e. QA added the Teacher writing the learner's mark (V3). The QC attendance sheet tests pass. |
| B-004 No direct writes to classes or daily reports | **VERIFIED** | Probes HOLE 3, 3b, 4, 4b and 4c. `accept_class`, `set_class_link`, `save_lesson_log` and `send_class_report` still work. |
| B-005 Female choices protected on every team change | **VERIFIED** | Probes HOLE 10, 11 and 11b. `admin_flow_test` covers Usman being refused while Sana stays, with the plain-English message. |
| B-006 Complaints only through the RPCs | **VERIFIED** | Probes HOLE 5, 6 and 9 and their variants. QA added a direct edit of a level-1 complaint (V6). The demo test shows Sana does not see the complaint about her. Follow-up (already in `dev_log`): a Teacher still reads complaints about herself (category `teacher`). |
| B-007 No unsent reports or early links | **VERIFIED** | Probes HOLE 7, 8, 8b, 8c, 12, 12b and 12c. QA added the paused-family check, the Teacher-early check and an active-family control (V7, V7b). Only security-definer functions with role checks return `meet_url`: `class_join_info`, `upcoming_class_links` (QC and office), `class_monitor` and `qc_scorecard` (office), and `last_class_link` (the class's QC). |
| B-069 Read side | **PARTIAL** | All 3 acceptance boxes pass. The SQL isolation holds, and holds with donation data present. `become_parent` works once. The asset tests are real (see below). The Flutter flows pass at 360 x 780. These parts of the item's description are not delivered: Adhkar for after prayer, before sleep, waking, home and travel show "Content pending review". There is no translation. The everyayah.com terms are unconfirmed. Tasbeeh history is kept on the phone only. A free account can't be deleted (**QV-01, P1**). The Basmala question in QV-03 needs a decision from the content reviewer. |
| B-070 Donations | **VERIFIED** | The acceptance passes. Donors see only their own gifts. Only the Admin manages causes and settings, and the Coordinator can't, even by writing `app_settings` directly. Status changes only through the service-role functions, and a donor's update, delete or webhook call is refused. Zakat has its own fund and totals, and is hidden without both the switch and a policy, even when the Admin writes `app_settings` directly. Gift Aid needs a charity number and pounds. Learners get no Donate button in the app and are refused by `start_donation`. Follow-ups: QV-02 (P2), QV-04 (P2), QV-05, QV-06 and QV-07 (P3). |

### Is the Quran asset checksum test real? Yes.
- `test/quran_asset_test.dart` hashes the bundled bytes and checks the hash against both `SOURCE.md` and a fixed constant.
- QA downloaded the file from the mirror named in `SOURCE.md` and got the same SHA-256, `7efa5199…8d06`. The font's hash also matches (`e2a47644…455c`).
- QA downloaded the independent Tanzil mirror (`iptvchecker/content-tanzil`, `tanzil-uthmani-1.1.txt`). Its SHA-256 matches `SOURCE.md` (`ac072479…7af`).
- After the optional marks are removed, all 6236 ayahs are identical to the bundled file. The spot-check hashes for 1:1, 2:255, 112:1 and 112:4 match what QA computed from that file.

## New findings

### QV-01 · P1 · A free reading account cannot be deleted
- Where: `supabase/functions/delete-account/index.ts:16` (`if (me?.role !== "parent") return json({ error: "Staff accounts are removed by the admin" }, 403)`). `app/lib/features/reader/reader_home_screen.dart:32-62` has no Delete entry.
- Steps: sign up through "Read Quran free". Open Account. There is no "Delete my account". Calling `delete-account` with the reader's token returns 403 with the message for staff.
- Expected: anyone who can create an account can delete it in the app. This is UK and IE GDPR erasure, and the App Store and Google Play require in-app deletion for apps that let people sign up. Bookmarks, place and pushes are erased. Gifts stay, with `donor_id` set to null, as the donations migration intends.
- Actual: there is no way for a reader to delete the account.

### QV-02 · P2 · Refunds of monthly gifts (and possibly of any gift) are not recorded
- Where: `supabase/functions/stripe-webhook/index.ts:105-109`, and `stripe_donation_renewed` and `stripe_donation_refunded` in `20261231000100_donations.sql`.
- Why:
  - `charge.refunded` is handled only when the charge's own `metadata.kind = donation`. Charges for subscription invoices don't carry the subscription's metadata, and QA could not confirm that one-off charges get the PaymentIntent's metadata.
  - `stripe_donation_refunded` matches only on `stripe_payment_intent`, and the rows for later months (`stripe_donation_renewed`) never store one.
  - Partial refunds are skipped (`!obj.refunded`).
- Steps (Stripe test mode): give £10 monthly. After the second invoice is paid, refund that charge in the dashboard.
- Expected: that month's row becomes `refunded`, and it drops out of the Admin totals and the Zakat totals.
- Actual: the row stays `paid`, and the totals and receipts overstate.
- Fix idea: look up the gift by `payment_intent` or invoice whatever the metadata, and store the invoice's `payment_intent` on the rows for later months.

### QV-03 · P2 · The Basmala shows inside ayah 1 of 112 surahs (content reviewer to decide)
- Where: `app/assets/quran/quran_uthmani_v1.json` (verbatim Tanzil, which puts the Basmala at the start of verse 1 of every surah except 1 and 9), shown as is in `quran_screens.dart:460`.
- Steps: open Surah 112.
- Actual: the tile "112:1" shows "بِسْمِ ٱللَّهِ … قُلْ هُوَ ٱللَّهُ أَحَدٌ ۝١". The everyayah recitation for 112:1 does not include the Basmala, so text and audio differ on every surah's first ayah.
- Expected: the qualified reviewer decides how to show it, for example the Basmala as a header line above ayah 1. Any change must stay within Tanzil's "verbatim" terms. This must be settled before `content_reviewed_by` is set.

### QV-04 · P2 · A donor can't stop a monthly gift in the app
- This is a known gap in `dev_log`; it is listed here so it gets a backlog item.
- Where: `create-donation` uses `customer_email` only, so there is no Stripe customer and no billing portal for donors.
- Expected: one-tap cancellation of a recurring gift, from My donations.

### QV-05 · P3 · The donation currency always starts at GBP
- Where: `app/lib/features/donations/donate_screen.dart:86`.
- Expected: the item asks for a currency per market, so a US, CA or IE family or reader should start in USD, CAD or EUR. A gift in another currency also doesn't count toward a cause's target (`donation_cause_progress` filters by the cause's currency).

### QV-06 · P3 · CSV formula injection in the Admin export
- Where: `donations_admin_screen.dart:336-340`. Cells are quoted only for `",\n`.
- Steps: a donor sets their name to `=HYPERLINK("http://x","click")` and gives. The Admin copies the CSV into Excel or Sheets.
- Expected: cells starting with `= + - @` are prefixed with `'`.
- Actual: the cell runs as a formula.

### QV-07 · P3 · `export_my_data` leaves out the new personal data
- Where: the `export_my_data()` function. It reads families, students and so on, but not `donations`, `reader_bookmarks` or `reader_progress`.
- Expected: a subject access export includes a person's gifts and reading data.

### QV-08 · P3 · New code reads `DateTime.now()` directly, against the B-001 one-clock rule
- Where: `donations_repository.dart:363` and `:406` (the demo receipt year and dates), `tasbeeh_screen.dart:21`, and `reader_repository.dart:213`, `:227`, `:232` and `:298`.
- Effect: tests can't fake these times. For example, a demo receipt shows the real year when the suite runs on a 31 December clock.

### QV-09 · P3 · A reader who became a parent is turned away at "Read Quran free"
- Where: `app/lib/core/session.dart:238`, and `router.dart:34` (onboarding is forced).
- Steps: sign up as a reader, then Learn, then Enroll, then quit before the onboarding ends. Next time, sign in through "Read Quran free".
- Actual: "This account cannot sign in as reader." Through "I am a Parent", the onboarding is forced and Quran and Adhkar can't be reached until it is finished.
- Expected: the reader entry lets a former reader in, or says to use the Parent sign-in, and the half-done onboarding doesn't block reading.

### QV-10 · P3 · Offline donation receipts lose € and Arabic names
- Where: `app/lib/shared/donation_receipt_pdf.dart:22-31`. If the Noto font can't be fetched within 6 seconds, the PDF uses Helvetica. The test log shows "Helvetica has no Unicode support".
- Expected: bundle a font, for example the Amiri font already shipped or a bundled Noto, so receipts are right offline.

### QV-11 · P1 (not from this round) · The one-file database script fails when run as one transaction
- Where: `dist/rattil_database.sql:2544`, which comes from `20261221000100_learners.sql`.
- Steps: `psql -1 -v ON_ERROR_STOP=1 -f dist/rattil_database.sql` on a fresh database with the stub.
- Actual: `ERROR: unsafe use of new value "learner" of enum type public.app_role`.
- Why it matters: Postgres runs a pasted multi-statement script as one implicit transaction, so the README's "paste into the SQL editor and run it once" path may fail on a new project.
- The reader migration does not add a second failure: QA ran `20261230000000` to `20261231000100` together in one transaction, without errors.
- Fix idea: put each `alter type … add value` in its own section that is committed first, or tell people to run the first part separately.

## Answers to the lead's questions
- **Can a reader see anything they shouldn't?** No, in the database. With donations on and demo data present, every table and view returns only reference data, the active non-Zakat causes, the reader's own profile, own gift and own reading. Class, complaint, chat and slot functions refuse a reader. In the app, the router keeps a reader inside `/reader`. A free account still can't be deleted (QV-01).
- **Can a donor change payment status?** No. Direct update and delete are refused, and the `stripe_donation_*` functions are refused (service role only). Refunds are under-recorded, which is QV-02 and comes from the webhook, not from the donor.
- **Do Zakat and Gift Aid stay gated?** Yes. Zakat needs donations on, the switch and a non-blank policy, even when `app_settings` is written directly. Gift Aid needs a charity number and GBP.
- **Does a learner's Donate button stay hidden?** Yes. It is hidden in the learner app and in the parent's Learner view, the QA test has a positive control, and `start_donation` refuses learners.
- **Is the Quran asset checksum test real?** Yes. QA checked it independently against both mirrors (see above).
- **Do the security migrations still hold with the reader and donations migrations after them?** Yes. All of `qa_round1_probe.sql` and the QA probes pass with every migration applied. The only function redefined later is `handle_new_user`, and it was reviewed.
