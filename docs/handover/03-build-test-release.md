# 3. Build, test and release

## Getting an APK

**GitHub (normal way).** Every push to the branch runs `.github/workflows/ci.yml`:
1. Database schema + access rules (loads every migration into Postgres and runs every `supabase/tests/*.sql` check).
2. Edge Functions type check and Deno tests.
3. Flutter: analyze, all tests, UK-time tests, release APK (arm64), then puts it on the Releases page as `latest-apk`.

Stable download link (always the newest successful build):
https://github.com/faaizan00ahmad-ai/rattil-app/releases/download/latest-apk/rattil-1.0.0-1.apk

Pushes that change only `docs/**`, `**/*.md` or `.claude/**` do not run CI.

**If GitHub stops building:** on 26 Dec 2026 runs failed with "recent account payments have failed or your spending limit needs to be increased" because a private repository's free minutes ran out. The repository was made public on 27 Dec, which makes Actions minutes free. If it is ever private again: GitHub Free gives 2,000 minutes a month, and each push uses about 30–40.

**Building on a cloud server.** Possible but slow: it needs the Android SDK (from dl.google.com) and Maven Central. A session environment "rattil-app" exists with dl.google.com allowed. Gradle may need `repo.maven.apache.org` redirected to `repo1.maven.org` with an init script. On 26 Dec this kept failing on intermittent proxy errors, so GitHub is the reliable route.

**Signing:** without `android/key.properties` (never committed) the release APK is signed with a debug key. Fine for testers; a phone may need the old app removed before installing a build from a different machine. For Google Play see `docs/RELEASE.md`.

**Demo vs live APK:** CI passes `SUPABASE_URL`, `SUPABASE_ANON_KEY` and the Firebase values from repository secrets. Without them the APK is in demo mode.

## Running the checks yourself

Flutter is at `/opt/flutter/bin` on the team's server (`export PATH=/opt/flutter/bin:$PATH`).

```bash
cd app
flutter analyze                                   # must say "No issues found"
# full suite, in groups (one run of everything can run out of memory):
ls test/*_test.dart | xargs -n 10 | while read files; do flutter test -j 1 $files; done
TZ=Asia/Karachi flutter test test/<file>.dart     # time-sensitive tests must pass in any zone
cd ..
RATTIL_CI_DB=<scratch db name> bash docs/team/db_checks.sh   # must end "DB CHECKS OK"
```

- Do **not** run `dart format` (it rewrites every file).
- If tests die with "The Dart compiler exited unexpectedly", move or delete `app/build/test_cache` (an old cache made the compiler grow to 8–10 GB).
- Before committing: `git checkout app/analysis_options.yaml` (tools change it), `rm -rf app/web`, and check no secrets: `git diff --cached | grep -cE "sk_live|sk_test_[A-Za-z0-9]{10}|eyJhbGci"` must print 0.
- A new migration must also be added to `dist/rattil_database.sql` (`scripts/build_database_file.sh`) and, if it has a check, to `db_checks.sh` and `ci.yml`.

## Connecting the real server

Step by step in `README.md` ("Connecting the real server"): create a Supabase project in an EU region, `supabase db push` (or run `dist/rattil_database.sql`), turn on pg_cron and pg_net, run `seed.sql`, deploy the functions, set the secrets (Stripe, Safepay, LiveKit, Firebase service account, push dispatch secret), set the first Admin with one SQL line. **Do not run `demo_people.sql` on the live project.**

Before go-live, work through `docs/team/go_live_checklist.md` and the real-phone steps in `docs/team/phone_test_checklist.md`.
