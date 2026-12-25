# Review kit: how reviewers see the app

## Roles and where their screens live

| Role | Sign in (demo) | Code |
|---|---|---|
| Parent | Welcome → "I am a Parent" → "Continue as Parent" | `app/lib/features/parent/` |
| Learner | Welcome → "I am a Learner" → "Continue as Learner" | `app/lib/features/learner/` |
| Teacher | Welcome → staff icon (top right) → Staff → "Continue as Teacher" | `app/lib/features/teacher/` |
| QC | same → "Continue as QC" | `app/lib/features/qc/` |
| Coordinator | same → "Continue as Coordinator" | `app/lib/features/coordinator/`, `app/lib/features/office/` |
| Admin | staff icon → Admin → "Continue as Admin" | `app/lib/features/admin/`, `app/lib/features/office/` |

Shared pieces:
- `app/lib/shared/`: the role shell, Home, the pill nav bar, chat;
- `app/lib/features/class_room/`: in-app video;
- `app/lib/features/safeguarding/`.

Parents, Learners and Readers open on Home; the "Classes" tile leads to the role's tabs.

## The screen map

Build your screen list from the code before you start:
- each role's tabs (the role shell lists them);
- then every screen, sheet, dialog and menu reachable from each tab.

Name the screens "Role › Tab › Screen › Section" in your report.

## Screenshots

Ready-made screenshots of every tab of every learning role, at the top and scrolled to the end, on a 360 x 780 phone:
the folder the lead gives you (files `<Role>_<n><Tab>_a.png` for the top, `_b.png` for scrolled to the end).

For sheets, dialogs and deeper screens, render your own with a temporary widget test. Copy the pattern of:
- `app/test/qa_phone_fit_test.dart`: sign in as a role and tap through;
- the screenshot helper in the lead's walk test (path given). It loads the Inter and MaterialIcons fonts with FontLoader, wraps the app in a RepaintBoundary, and saves `toImage()` to a PNG.

Name such tests `app/test/zz_review_*_test.dart`, save the PNGs outside the repo, and delete the tests when you finish.
Run them with:
`export PATH=/opt/flutter/bin:$PATH; cd app && flutter test test/zz_review_x_test.dart`.
Do not run `dart format`.

## Checks
- `cd app && flutter analyze`
- `flutter test -j 1 <files>`. The whole suite takes about 7 minutes, so run batches.
- `bash docs/team/db_checks.sh` (local Postgres; prints DB CHECKS OK).

## Owner rules that every report must respect
- Style A: frosted glass, black/charcoal text, black pills. No yellow, amber or gold.
- Never generate religious text (Arabic, translations, meanings); use only the bundled, licensed sources.
- No real keys or personal data in files.
- Plain, short English on screen.
