# 4. Team workflow and the owner's rules

## How the work is done

The app is built by an AI team in **rounds**. Role definitions are in `.claude/agents/` and the team charter is `docs/team/CHARTER.md`.

| Role | Job | Writes |
|---|---|---|
| Reviewers (UI/UX designer, code reviewer, tech-stack reviewer, product manager, business consultant) | Review screens and code against the owner's checklists | `docs/team/reviews/` |
| Project manager | Merges reviews into one backlog, plans the round in batches, writes one prompt per task | `docs/team/backlog.md`, `docs/team/reviews/round<N>/plan.md`, `docs/team/dev_prompts/R<N>-<n>.md` |
| Developers A and B | Build one task each per batch, in separate "lanes" (A: database, functions, CI, dist; B: app screens) so they never edit the same file | code + tests; an entry at the end of `docs/team/dev_log.md` |
| QA engineer | Verifies every item against its acceptance criteria, writes tests that prove bugs, adds real-phone steps | `docs/team/qa_verify_r<N>.md`, `app/test/qa_verify_r<N>_*.dart`, `docs/team/phone_test_checklist.md` |
| Lead | Runs the full checks, commits, pushes, sends the owner the APK link | git |

**Developers never commit.** The lead commits only after `flutter analyze` is clean, `DB CHECKS OK`, and every test group passes. Each round: plan → batches (two developers in parallel) → QA verify → fixes → APK.

**Git:** all work is on `claude/blissful-heisenberg-nf6p0b`. No pull requests unless the owner asks. Commit messages end with the co-author and session lines used in the history. Never put AI model names or IDs in commits or files.

## The owner's rules (never break these)

**Religious content**
- Never type or generate religious text: no Arabic, translations, meanings, adhkar, hadith or duas written by the team or by AI.
- Only authentic, licensed sources. Each asset folder has a `SOURCE.md` with the source, licence, author, changes and SHA-256 checksum. Credit CC BY authors in the app.
- Never alter Quran text. Never modify the KFGQPC fonts.
- Audio follows the same rule: adhan and recitation files come only from free-licence or permitted sources (not YouTube downloads without written permission).

**Design**
- No yellow, amber, gold or orange anywhere.
- "Style A" on mobile: clear frosted glass, monochrome, black or charcoal text, black pills.
- Every screen fits 360 x 780 at 1.0x text and 320 x 640 at 1.3x text, with nothing cut off.
- Plain English wording; error messages through `userMessage()`; actions that cannot be undone use the red confirm.

**Secrets and privacy**
- No keys in files. Stripe, Safepay, LiveKit, Firebase service account and Supabase service_role keys are Supabase function secrets; the app's URL and publishable key are GitHub repository secrets. Apple and App Store Connect keys are saved by the owner as GitHub secrets.
- `key.properties` and `*.jks` are git-ignored.
- Never put the owner's or families' personal details into requests to outside services.
- Location for prayer times never leaves the phone.

**Working with the owner**
- The owner writes in Hindi/Urdu or English; replies are in English.
- Recommended defaults may go ahead without asking (blanket approval), but owner questions that change rules (money, records, holidays) wait for an answer.
- Social media designs are made in Canva (not app work).
