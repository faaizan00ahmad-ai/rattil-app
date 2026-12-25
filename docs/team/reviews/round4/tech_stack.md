# Round 4 — tech-stack review

Reviewer: tech-stack reviewer. Date: 25 Dec 2026. Focus: the learning side (classes, families, staff, payments, video) and the shared stack.

## How this review was done

- Read: `CHARTER.md`, `review_kit.md`, `go_live_checklist.md`, `README.md`, `docs/RELEASE.md`, `app/pubspec.yaml` and `pubspec.lock`, all of `app/android/`, `app/ios/Runner/Info.plist`, both workflows (`ci.yml`, `release.yml`), `supabase/config.toml`, the migrations and the edge functions.
- Ran:
  - `flutter analyze`: no issues.
  - `flutter pub outdated`: worked from the cache. Results are in area 1.
  - **Load test on the database.** I loaded every migration, the seed and the demo people into a scratch database on the local Postgres. Then I copied the class sessions until there were **100,100 classes** and ran `EXPLAIN ANALYZE`:
    - the app's "Today" query as a Parent and as a Teacher, under RLS;
    - the every-minute cron scans.

    I dropped the scratch database afterwards.
  - `gh` (REST) to read CI run times and failures.
- **Not done:**
  - I could not build or measure the APK here: the container has no Android SDK, and the network blocks the CI artifact download. The size figures below are estimates. Item 7 asks for a real measurement.
  - I did not test on a real phone.

Severity: **P0** blocks launch, **P1** serious, **P2** should fix, **P3** later. Cost: **S** (hours), **M** (1–3 days), **L** (a week or more).

---

## 1. Packages

**What we have**
- 37 direct dependencies, and they are very current. `flutter pub outdated` shows only three direct packages behind:
  - `supabase_flutter` 2.18.5 → 2.18.6 (patch);
  - `livekit_client` 2.15.0 → 2.16.0;
  - `cupertino_icons` 1.0.9 → 2.0.0.
- The transitive packages are all patch or minor updates, plus `livekit_ffi` 0.16 → 0.20.
- Toolchain: AGP 9.3.1, Kotlin 2.4.20, Gradle 9.5, Java 17 bytecode on JDK 21. compileSdk 37, targetSdk 36 (Flutter's default), minSdk 24.
- Licences: the packages are BSD, MIT or Apache. The bundled fonts are OFL (licence files are in `assets/fonts/`). The `adhan`, `hijri` and `geomag` packages are MIT.

**Risks**

| # | Risk | Sev |
|---|---|---|
| 1.1 | **`livekit_client` ships in every build, but launch is Google Meet only (Q-13).** It brings in:<br>• `flutter_webrtc`, a prebuilt `libwebrtc` of roughly 10+ MB uncompressed per ABI;<br>• `livekit_ffi`, whose build hook **downloads a prebuilt Rust library at build time**;<br>• a JitPack-hosted `audioswitch`.<br>All of this goes into the APK and into CI memory and network for a feature that is switched off. | P1 |
| 1.2 | `cupertino_icons` is never imported (0 uses). | P3 |
| 1.3 | Edge functions:<br>• `jsr:@supabase/supabase-js@2` floats within 2.x, and there is no `deno.lock`, so each deploy may pick up a different version;<br>• `stripe@17.7.0` and `livekit-server-sdk@2.13.3` are pinned (good). | P3 |
| 1.4 | Overlap, but fine to keep:<br>• `sensors_plus` and the custom `rattil/heading` channel in `MainActivity.kt` both serve the Qibla;<br>• `http` and `supabase_flutter` both do HTTP.<br>No true duplicates. | P3 |

**Recommendation**
- Take LiveKit out of the launch build (S–M). Remove `livekit_client`, `class_room/live_room.dart` and the `BLUETOOTH_CONNECT` permission. Bring it back when in-app video is wanted.
- The "In-app video" switch should then be hidden or forced off in Admin.
- Drop `cupertino_icons` (S).
- Add a `deno.json` with an import map and a lock file for the functions (S).

## 2. Architecture

**What we have**
- **State and data:**
  - Riverpod 3 providers, with one repository per area.
  - Each repository has a Demo version (`sample_data.dart`, `demo_people.dart`) and a Supabase version, chosen by the session's `demo` flag.
  - go_router has a single redirect that keeps each role inside its home path.
  - Live screens refresh from `liveTickProvider`: a 30-second timer plus Supabase Realtime on `class_sessions`, `requests` and `notifications`.
- **Offline (drift):** the cache is **read-only**.
  - Only two caches are used: `CachedSessions`, filled by `ClassesRepository.between`, and `CachedMessages`, filled by the chat stream.
  - `CachedLearners`, `CachedReports` and `SyncState` are declared but never read or written.
  - Writes (attendance, reports, requests, payments) go straight to the server, so there are **no sync conflicts by design**. The server is the source of truth.
- **Deep links:** `rattil://app/...` on Android, used for Stripe return and password reset. Push taps carry a `route` that goes through the same redirect.

**Risks**

| # | Risk | Sev |
|---|---|---|
| 2.1 | **Stale class lists without warning.** `ClassesRepository.between` swallows every error (`catch (_)`) and returns the SQLite copy. Offline, an RLS error or a timeout all look the same to the user. A Teacher or QC can see a class the parent has already cancelled, or miss a makeup, and nothing says "offline, last updated 10:42". | P2 |
| 2.2 | **Background polling during class.** Teacher and QC Today refetch every 15 s while a class is live. Each refetch is 3 round trips: classes, `class_cancel_outcomes` and `homeZones`. `JoinClass` also polls every 10 s. The timers do not stop when the app goes to the background, which is exactly when the Teacher or QC is in Google Meet. On weak connections in Pakistan this competes with the video call for bandwidth and battery. | P2 |
| 2.3 | **The chat stream loads the whole thread.** `.stream().eq('thread_id')` has no limit, and every change rewrites every message into SQLite. A family thread grows by hundreds of messages a year. | P2 |
| 2.4 | **The drift schema is version 1 with no `MigrationStrategy`.** The first change to a table will fail on upgrade unless one is added. Because it is only a cache, "drop and recreate on upgrade" is enough. | P3 |
| 2.5 | The cached role is read from SharedPreferences at start-up. This only decides what the user sees, because RLS still guards the data. Tokens are also in SharedPreferences, in app-private storage. That is acceptable. | P3 |

**Recommendation**
- 2.1: Return a `fromCache` flag with the list and show a one-line "Offline — last updated hh:mm" banner. Treat non-network errors as errors, not as offline (S).
- 2.2: Pause the Today, JoinClass and liveTick timers on `AppLifecycleState.paused` and refetch on resume (S).
- 2.3: `.limit(100)` on the stream, a "load older" page, and cache only new rows (S–M).
- 2.4: Add `onUpgrade: drop all, create all`, and delete the three unused tables (S).

## 3. Performance on cheap Android phones

**What we have**
- Start-up runs in this order, all before the first frame:
  1. `Supabase.initialize`;
  2. `Firebase.initializeApp`;
  3. a SharedPreferences read.

  The native splash covers this.
- Lists:
  - Long lists use builders in 8 places: chat, notifications, reports, the request inbox, allotment and the Quran/Hadith screens.
  - Most other screens are short `ListView(children:)` pages, which is fine at today's sizes.
  - Office lists (`staff_directory`, `team_overview`, `payroll_sheet`) have no limit. That is fine for an academy of up to a few hundred staff.
- Heavy work: Hadith parsing moves to an isolate above 500 KB (good). There is no other large parsing on the main thread on the learning side.
- Images: there are almost no images. The frosted-glass look uses `BackdropFilter` in `Glass` and `pill_nav_bar`, 54 uses across 20 files. On the learning side it appears on Home, the next-class card and the pill bar.

**Risks**

| # | Risk | Sev |
|---|---|---|
| 3.1 | **Blur cost on cheap GPUs.** Several `BackdropFilter`s on one scrolling screen, such as Home with the next-class card and the pill bar, are the most likely cause of jank on Mali/PowerVR phones. This has not been measured. | P2 |
| 3.2 | Firebase start-up is awaited before `runApp`. It can run after the first frame. | P3 |
| 3.3 | Each `liveTickProvider` opens its own Realtime channel (`live-$table-<hash>`). Two screens on the same table open two channels. Harmless now, but wasteful. | P3 |

**Recommendation**
- Do one `flutter run --profile` pass on a cheap phone (2–3 GB RAM). Check Home, Teacher Today and Parent Classes with the performance overlay (S).
- If it janks:
  - use `BackdropGroup` / `BackdropFilter.grouped` so blurs share one pass;
  - or swap the blur for a flat translucent fill on low-end devices (M).
- Move `PushService.initFirebase()` after `runApp` (S).

## 4. App size and downloads

**What we have**
- The CI build is arm64 only (`--split-per-abi --target-platform android-arm64`), about **31 MB**.
- Large religious data (mushaf pages, translations, Hadith books) is downloaded after install, with checksums in `assets/quran_mushaf/`.
- Bundled assets total about 11 MB on disk:

| Asset | Size |
|---|---|
| Fonts: Inter, 4 OTF weights | 2.4 MB |
| Fonts: NotoSans Regular + Bold (PDFs) | 1.1 MB |
| Fonts: Amiri Quran and Noto Naskh | 0.35 MB |
| Fajr wake-up model (`wake_object.tflite`) | 4.1 MB |
| Quran text | 1.5 MB |
| Sounds | about 0.2 MB |

**Estimated share of the 31 MB.** These are estimates; I could not measure them here.

| Part | Estimate |
|---|---|
| Flutter engine and app code | about 8–10 MB |
| WebRTC + LiveKit native code | about 6–10 MB |
| TensorFlow Lite runtime + model | about 5–6 MB |
| Fonts | about 3 MB |

**Risks**

| # | Risk | Sev |
|---|---|---|
| 4.1 | Up to a third of the APK may be LiveKit/WebRTC, which is unused at launch (see 1.1). | P2 |
| 4.2 | Inter ships as four full OTFs. A single variable TTF, or Latin-only subsets, would be about 0.4–0.8 MB. | P3 |
| 4.3 | The Play AAB (`release.yml`) carries armeabi-v7a, arm64 and x86_64. Play splits it per device, so users still download one ABI. However, `livekit_ffi` and `tflite` must have libraries for every ABI, and the bundle build needs more disk (see 7.2). | P2 |

**Recommendation**
- Measure first: `flutter build apk --release --target-platform android-arm64 --analyze-size` in CI, saving the JSON as an artifact (S).
- Then drop LiveKit (1.1), and subset Inter (S).
- **Target: under 22 MB arm64.**

## 5. Backend

**What we have**
- 67 migrations, 54 indexes and RLS on every table. `private.*` helpers are security definer.
- 13 pg_cron jobs. Five of them run every minute:
  - class reminders;
  - late-class alerts;
  - scholar reminders;
  - `push-dispatch` through `pg_net`;
  - `mark-no-shows` (every 10 min).
- 15 edge functions:
  - Stripe and Safepay webhooks verify their signatures (`constructEventAsync`, HMAC);
  - service-role use is server-only;
  - staff invites and deactivation check the Admin role.

**Measured (100,100 class sessions, local Postgres 16)**

| Query | Plan | Time |
|---|---|---|
| Parent "Today" (`class_sessions` by `starts_at` range, RLS `can_see_session`) | index scan on `(enrollment_id, starts_at)` + per-row RLS on ~4 rows | **5.7 ms** |
| Teacher "Today" | same | **5.6 ms** |
| Reminder scan (`status='scheduled' and starts_at in next 15 min`), every minute | **Seq Scan** | 8.6 ms |
| Late/no-show scan | index on `(qc_id, starts_at)` | 3.3 ms |

RLS cost is fine at this scale. The reminder scan is a full table scan every minute. It grows linearly: about 90 ms at 1M rows, times several jobs per minute.

**Risks**

| # | Risk | Sev |
|---|---|---|
| 5.1 | **The Supabase plan, backups and region are not decided in code or the checklist.** The Free plan pauses after a week without activity and has no backups. The checklist says "turn on daily backups", but that needs the Pro plan at least. Region: the families are in the UK, EU and North America, and the staff are in Pakistan. **London (eu-west-2)** keeps UK/EU data in a UK/EU region. Latency from Pakistan to London is about 150 ms, which is fine. Running in more than one region is **not needed**: one primary is enough for years. | **P0, needs the owner** |
| 5.2 | No index leads with `starts_at` for the every-minute cron scans. | P2 |
| 5.3 | **Duplicate index:** `class_sessions_one_per_start` (unique) and `class_sessions_enrollment_id_starts_at_idx` are both on `(enrollment_id, starts_at)`. Every class insert and update pays for both. | P3 |
| 5.4 | Growth without clean-up:<br>• `cron.job_run_details` gets about 7,500 rows a day from the every-minute jobs and is never purged;<br>• `notifications` (reminders) is never pruned;<br>• anonymous guest users (donations) build up in `auth.users`. | P2 |
| 5.5 | **Auth settings live only in the dashboard.** `config.toml` holds only the function JWT flags and anonymous sign-ins. Password length, rate limits, redirect URLs, SMTP and CAPTCHA are set by hand and can drift. | P2 |
| 5.6 | The go-live list of functions to deploy is missing `deactivate-staff`, `payment-status` and `pk-webhook`. | P2 |
| 5.7 | Migration timestamps use "days" up to 69 (e.g. `20261258…`, `20261269…`). The Supabase CLI sorts them as text, so they work, but any tool that parses them as dates will fail. Keep the scheme; never insert a migration "between" two of them. | P3 |
| 5.8 | Edge functions return raw database error messages to the caller (e.g. `json({ error: error.message })`). They leak table and function names. | P3 |

**Recommendation**
- 5.1 (owner): Supabase **Pro**, region **London**, daily backups on. Point-in-time recovery is optional (extra monthly cost). Also a weekly `pg_dump` to separate storage of the owner's choosing.
- 5.2: Add a new migration (S):
  ```sql
  create index on public.class_sessions (starts_at) where status in ('scheduled','live');
  ```
  Drop the duplicate index from 5.3 in the same migration.
- 5.4: Daily clean-up crons (S):
  - delete `cron.job_run_details` older than 7 days;
  - delete read notifications older than 90 days;
  - delete anonymous users with no gifts after 30 days.
- 5.5: Move the auth settings into `config.toml` (`[auth]`, `[auth.email.smtp]`, `[auth.rate_limit]`, `[auth.captcha]`) and use `supabase config push` (S).
- 5.6: Update the checklist (S).
- 5.8: Log the detail and return a generic message (S).

## 6. Security and privacy

**What we have**
- The publishable/anon key ships in the app (correct).
- Secrets are only Supabase function secrets. No keys were found in the repo.
- Learners (children) sign in with a username and a 6–12 digit PIN, through an internal address `<username>@LEARNER_EMAIL_DOMAIN`. The default domain is `learners.rattil.app`.
- Guest donations use anonymous sign-ins, with guards on what they can do (`is_anonymous_user`, `guest_check.sql`).
- "Ended" staff accounts see nothing (RLS), and their login is banned (`deactivate-staff`).

**Risks**

| # | Risk | Sev |
|---|---|---|
| 6.1 | **Children's logins depend on a domain we may not own.** Anyone can call "reset password" for `zara4821@learners.rattil.app`. Supabase then emails a reset link to that address. Whoever controls the MX record for `learners.rattil.app` gets the link and takes over the child's login. "Rattil" is a placeholder name, so `rattil.app` may belong to someone else, or be registrable by anyone. The domain must be one the academy owns, with a **null MX** (`MX 0 .`) so no mail can be received. The same value must be set in the `learner-login` function secret **and** as `--dart-define=LEARNER_EMAIL_DOMAIN` in both workflows; today neither workflow passes it. | **P0, needs the owner** (domain) |
| 6.2 | **The CAPTCHA instruction would break sign-in.** The go-live checklist tells the owner to "turn on CAPTCHA for sign-ups and anonymous sign-ins". Supabase CAPTCHA applies to sign-up, password sign-in, anonymous sign-in and password reset together. The app sends no `captchaToken` anywhere (`session.dart`, `donations_repository.dart`). Turning it on would stop every login, sign-up, reset and guest gift. | **P0** (decision + M dev) |
| 6.3 | **Learner PINs can be guessed.** The usernames are predictable (first name + 4 digits), and a 6-digit PIN is the only secret. Supabase only rate-limits per IP, so a distributed guess is possible. There is no lockout per account. | P2 (fixed together with 6.2) |
| 6.4 | **Without custom SMTP**, Supabase's built-in mailer only sends to the project's team addresses, at a very low hourly limit. Staff invites (`invite-staff`), parent sign-up confirmations and password resets will not reach real users. (This is already on the checklist.) | **P0, needs the owner** |
| 6.5 | Children's data and GDPR/COPPA:<br>• the parent is always the account holder, and paying by card is an accepted form of verifiable parental consent under COPPA;<br>• consents are stored with the app version, but that version is wrong in Play builds (see 7.3);<br>• no DPIA or retention policy exists yet (checklist §6);<br>• the people who process data for us (Supabase, Stripe, Safepay, Google Firebase/FCM in the US, Google Meet, Resend EU, and Crashlytics if added) must be listed in the privacy notice. | P1, needs the owner (lawyer) |
| 6.6 | **Google Meet on staff's personal accounts.** Calls with children run in Meet rooms on QCs' own Google accounts. That brings:<br>• no central admin;<br>• no audit;<br>• safeguarding exposure;<br>• the free-account 60-minute limit for 3+ people. Today's classes are 30/45 min, but a reused "team room" for back-to-back classes can hit the limit.<br>Google Workspace (Business Starter or Education) fixes this. | P2, needs the owner (money/decision) |
| 6.7 | Logs: there is no crash or log pipeline (see 8). `debugPrint` is used twice, with no personal data. Good. | — |

**Recommendation**
- 6.1 (owner + S dev): choose an academy-owned subdomain with a null MX, and set it in the function secrets and both workflows.
- 6.2 / 6.3:
  - either keep CAPTCHA **off** and remove it from the checklist for now;
  - or add Cloudflare Turnstile or hCaptcha to the four auth calls (M).

  My recommendation: build it before the public launch, because it is also the fix for 6.3.
- 6.4 (owner): Resend SMTP (already on the checklist).

## 7. Release

**What we have**
- **Android:**
  - Release signing comes from `key.properties`. Without it, release builds are signed with the **debug key**, which is fine for tester APKs.
  - `release.yml` builds a signed AAB, with the build number taken from the run number.
  - The CI APK takes its versionCode from `pubspec.yaml` (`1.0.0+1`), so the split arm64 code is a fixed value.
  - targetSdk 36 meets Play's 2026 rule.
- **Permissions:**
  - camera, microphone, location;
  - notifications;
  - `SCHEDULE_EXACT_ALARM` **and** `USE_EXACT_ALARM`;
  - `USE_FULL_SCREEN_INTENT`;
  - `FOREGROUND_SERVICE_MEDIA_PLAYBACK`;
  - `BLUETOOTH_CONNECT`;
  - boot.
- **iPhone:** there is an `ios/` project with bundle id `com.rattil.rattil`, iOS 15, and texts for camera, microphone, speech and location. There is no Apple account, no Podfile yet and no iOS CI.
- **CI** (last green run): about 24 min in all.

| Step | Time |
|---|---|
| `pub get` + analyze | about 40 s |
| `flutter test` | **about 8 min** |
| release APK build | **about 13 min** |

  The database job takes 50 s and the functions job 15 s. Three of the last eight runs failed: some were the Gradle out-of-memory/runner shutdown (now capped), and some were a time-of-day database test (`video_check.sql`, fixed in 007a9b1).

**Risks**

| # | Risk | Sev |
|---|---|---|
| 7.1 | **Play policy on alarms.**<br>• `USE_EXACT_ALARM` is only allowed for apps whose *core* function is an alarm clock or calendar. Rattil is an education app, so review is likely to reject it.<br>• `USE_FULL_SCREEN_INTENT` (Android 14+) is only granted to calling and alarm apps after a Play declaration.<br>• `FOREGROUND_SERVICE_MEDIA_PLAYBACK` needs a foreground-service declaration with a video. | P1 (dev S + owner fills in Play Console) |
| 7.2 | **`release.yml` is behind `ci.yml`.**<br>• It has no "Free disk space" step, but the AAB builds three ABIs, so it needs *more* disk than the APK that already ran out.<br>• It does not pass `RATTIL_APP_VERSION`, so every consent from the Play build is stored as `1.0.0+1`. CI does pass it.<br>• It does not pass `RATTIL_TERMS_URL` or `RATTIL_PRIVACY_URL`; Play requires a privacy link and the app shows only key points without it.<br>• It does not pass `LEARNER_EMAIL_DOMAIN`.<br>• It does not run `flutter analyze` or the database checks before building. | P1 |
| 7.3 | The version name and code in `pubspec.yaml` stay at `1.0.0+1`, so tester APKs from CI all have the same versionCode. The tester APK is debug-signed, so testers must uninstall before installing the Play build. Tell testers this. | P3 |
| 7.4 | **iPhone path, before an Apple account.** All of these are fixable now:<br>• no `CFBundleURLSchemes` for `rattil://` (B-273), so password reset and Stripe return will not open the app;<br>• no `UIBackgroundModes` (`remote-notification`, and `audio` for the alarm);<br>• ~~no `NSAppleMusicUsageDescription`~~: **done** in commit 9a8899b (the lead added it after this review);<br>• `FirebaseOptions` takes the Android `FIREBASE_APP_ID` and no `iosBundleId`, so push will not start on iPhone;<br>• landscape is allowed on iPhone, but the app is designed for portrait.<br>On donations, Apple allows in-app giving only for approved nonprofits. That is already a decision on the checklist. | P1 for iPhone (M dev; Apple account needs the owner) |
| 7.5 | CI time: the tests and the build run one after the other, and there is no Gradle cache. | P3 |
| 7.6 | Build files:<br>• `isCoreLibraryDesugaringEnabled` is set twice;<br>• `android.newDsl=false` and `android.builtInKotlin=false` are AGP 9 opt-outs that AGP 10 will remove. | P3 |

**Recommendation**
- 7.1: Remove `USE_EXACT_ALARM` and keep `SCHEDULE_EXACT_ALARM`. Add an in-app "Allow alarms" step that opens `ACTION_REQUEST_SCHEDULE_EXACT_ALARM` (S). The owner fills in the full-screen-intent and foreground-service declarations.
- 7.2: Bring `release.yml` level with `ci.yml` (S).
- 7.4: An "iPhone readiness" task (M).
- 7.5:
  - split into `test` and `build` jobs that run in parallel;
  - `setup-java` with `cache: gradle`;
  - `flutter test --total-shards 2`.

  That brings CI from about 24 to about 14 min (S).
- 7.6: Tidy (S).

## 8. Observability

**What we have**
- **Crash reporting:** none. There is no `FlutterError.onError` or `PlatformDispatcher.onError` handler, and no Crashlytics or Sentry.
- **Analytics:** none.
- **Payments:**
  - a failed invoice notifies the parent (`stripe_invoice_failed` → `private.notify`);
  - webhooks return 500 so that Stripe retries;
  - Stripe emails the account owner if a webhook keeps failing.
- **Edge functions:** no `console.error`, so failures show only as a status code in the Supabase logs.
- **Cron and push:** nothing watches `cron.job_run_details` or `net._http_response`. If `push-dispatch` breaks (a bad secret, a revoked Firebase key), class reminders stop silently.

**Risks**

| # | Risk | Sev |
|---|---|---|
| 8.1 | **No crash reports.** A crash on a parent's cheap phone or at the QC's class start is invisible. | P1 (needs the owner: tool choice + privacy notice) |
| 8.2 | **No alerts** when crons, push or webhooks fail. The office learns about it from angry parents. | P1 |
| 8.3 | No usage analytics. | P3 (fine at launch; database counts in Admin are enough) |

**Recommendation**
- 8.1: **Firebase Crashlytics.** The Firebase project is already needed for push.
  - Turn off personal-data collection and set no user identifiers beyond the role.
  - Install `runZonedGuarded`, `FlutterError.onError` and `PlatformDispatcher.instance.onError` handlers (S–M).
  - Sentry (EU region) is the alternative; it costs money.
- 8.2: A small health job (M):
  - add `console.error` with the event type and id in each webhook and push catch;
  - a cron every 15 min that checks for failed `cron.job_run_details` and `net._http_response` with status ≥ 400 in the last hour, plus `notifications` unpushed for over 10 min, and notifies Admins **once** per problem.

---

## Launch-readiness verdict

**Not ready for a public launch. Ready for a closed Android pilot.**

The pilot is a few families, the Play internal-testing track, the demo or a staging backend, and staff invited by hand. It can start once items 5, 7 and 8 below are done.

The code, the database rules and the package set are in good shape:
- the packages are current;
- `analyze` is clean;
- RLS performs well at 100k classes.

What blocks launch is mostly outside the code:
- the Supabase plan, backups and region;
- the email domain and SMTP;
- the learner login domain;
- a CAPTCHA instruction that would break every sign-in;
- Play's alarm permission rules.

Inside the code, the main gaps are:
- the release workflow is behind CI;
- there is no crash or failure alerting;
- LiveKit is shipped although it is unused.

The iPhone is a separate track. It needs the owner's Apple account plus about two to three days of iOS fixes.

## Top 15 (in priority order, one developer task each)

| # | Task | Sev | Cost | Owner? |
|---|---|---|---|---|
| 1 | **Learner login domain.** Choose an academy-owned subdomain with a null MX. Set `LEARNER_EMAIL_DOMAIN` in the `learner-login` secret and as a `--dart-define` in `ci.yml` and `release.yml`. Add a checklist line. | P0 | S | **needs the owner** (domain, DNS) |
| 2 | **CAPTCHA.** Change the checklist so CAPTCHA stays off until the app supports it. Then add Turnstile or hCaptcha tokens to sign-in, sign-up, reset and anonymous sign-in. This also guards learner PINs (6.3). | P0 | M | **needs the owner** (decision, CAPTCHA account) |
| 3 | **Supabase plan.** Pro plan, London region, daily backups. Optional point-in-time recovery, and a weekly `pg_dump` off-site. | P0 | S | **needs the owner** (money) |
| 4 | **Custom SMTP** (Resend, EU), so invites, confirmations and resets reach real people. | P0 | S | **needs the owner** (account, DNS) |
| 5 | **Bring `release.yml` level with CI.** Add the free-disk step, `RATTIL_APP_VERSION`, the terms and privacy URLs, `LEARNER_EMAIL_DOMAIN`, and `flutter analyze`. | P1 | S | — (the owner supplies the privacy URL) |
| 6 | **Crash reporting.** Crashlytics with personal data off, global error handlers, and a line in the privacy notice. | P1 | S–M | **needs the owner** (tool choice, privacy notice) |
| 7 | **Drop LiveKit from the launch build.** Remove `livekit_client`, the LiveKit room widget and `BLUETOOTH_CONNECT`. Hide the in-app video switch. Add `--analyze-size` to CI and record the new APK size. | P1 | M | — (follows Q-13) |
| 8 | **Play alarm policy.** Remove `USE_EXACT_ALARM` and add an "Allow alarms" step. Prepare the text and video for the full-screen-intent and foreground-service declarations. | P1 | S | **needs the owner** (Play Console declarations) |
| 9 | **Failure alerts.** `console.error` in the webhooks and push; a 15-minute health cron that notifies Admins about failed cron jobs, failed push calls and stuck notifications. | P1 | M | — |
| 10 | **iPhone readiness, without an Apple account.** The `rattil://` URL scheme, `UIBackgroundModes`, `FirebaseOptions` for iOS, and portrait only. | P1 (iPhone) | M | **needs the owner** later (Apple Developer account, APNs key) |
| 11 | **Database housekeeping migration.** A partial index on `class_sessions(starts_at)` for status scheduled/live; drop the duplicate `(enrollment_id, starts_at)` index; daily purge of `cron.job_run_details` (7 days), old read notifications (90 days) and unused anonymous users (30 days). | P2 | S | — |
| 12 | **Pause polling in the background.** Stop the Today, JoinClass and liveTick timers on `paused` and refetch on `resumed`. This saves data and battery while staff are in Meet. | P2 | S | — |
| 13 | **Stale class list warning.** Return `fromCache` from `ClassesRepository` and show "Offline — last updated hh:mm". Stop treating server errors as offline. | P2 | S | — |
| 14 | **Chat paging.** Limit the chat stream to the last 100 messages, add "load older", and cache only new rows. | P2 | S–M | — |
| 15 | **Config as code.** Auth settings in `supabase/config.toml` (password length, rate limits, redirect URLs, SMTP, CAPTCHA). A `deno.json` + lock for the functions. Add `deactivate-staff`, `payment-status` and `pk-webhook` to the go-live deploy list. | P2 | S | — |

Also for the owner (not a developer task):
- **Google Workspace for Meet**, so classes with children run on academy-controlled accounts with an admin and an audit log. It also avoids the free 60-minute limit for 3+ people (6.6). **Needs the owner** (money).
- The lawyer's privacy notice and DPIA must list the people who process data for us: Supabase, Stripe, Safepay, Google FCM, Meet, Resend, and Crashlytics if added (6.5).

Smaller items for later (P3):
- drop `cupertino_icons`;
- subset the Inter font;
- move Firebase start-up after the first frame;
- a drift `onUpgrade` and removal of the unused cache tables;
- generic error messages from edge functions;
- CI split and Gradle cache (about 24 → 14 min);
- the AGP 9 opt-out flags and the duplicate desugaring line.

---

## Checklist audit (owner's code checklist, `docs/team/checklists/code_1000.txt`)

Areas audited, as assigned in `docs/team/checklists/README.md`:
- Dependencies and configuration (226–250);
- Caching (451–475);
- Security operations (601–625);
- Performance and reliability (626–750);
- Testing and delivery (776–875, without unit and integration tests);
- Documentation and Teamwork (951–1000).

How the gaps are marked:
- **"→ §x.y"** or **"→ top-15 #n"**: the gap is already in this report. The fix is there, and only the number is cited here.
- **"new"**: a gap found in this audit.

Items **781, 814 and 847** are missing from the extracted text (lost at page breaks), so they were not audited.

**Gaps by severity: P0 0 · P1 12 · P2 34 · P3 68, out of 114 gap items.** Many of the gap items are covered by one fix: for example, the incident runbook covers 9 items and the alert job covers 6.

### New tasks from the audit (for the project manager)

These are the new gaps worth a task of their own. All other gaps fold into the top 15 above.

| Task | Covers items | Sev | Cost | Owner? |
|---|---|---|---|---|
| **A1. No demo logins on the live server.**<br>`supabase/demo_people.sql` creates an Admin and staff with the password `Rattil@123`, which is printed in that file and in `phone_test_checklist.md`.<br>Add a go-live line: never run it on the live project, or run its removal block.<br>Add a check that fails if `auth.users` has any `@rattil.demo` address, and run it from the 15-minute health job (top-15 #9). | 623 | **P1** | S | the owner runs the check on the live project |
| **A2. GitHub Actions minutes and cost alerts.**<br>The repo is private on the free GitHub plan, which gives 2,000 minutes a month. December has had **67 runs**, and the app job alone takes about 24 min, so billing is roughly 1,700–1,800 min. This is an estimate from the API's run times. When the limit is reached, CI stops for the rest of the month.<br>In `ci.yml`:<br>• add `concurrency: {group: ${{ github.ref }}, cancel-in-progress: true}`;<br>• add `paths:` filters, so documentation-only pushes skip the app job;<br>• drop the duplicate `pull_request` trigger for `claude/**` pushes;<br>• build the APK only on `workflow_dispatch` and `main`, or when `app/` changed.<br>The owner sets spending limits or budget alerts on GitHub, Supabase, Firebase and Stripe. | 674 | **P1** | S | **needs the owner** (billing alerts) |
| **A3. Account safety.**<br>• MFA on GitHub, Supabase, Stripe, Google Play, Firebase, Google Workspace and the domain registrar.<br>• A second trusted admin, with recovery codes stored offline.<br>• The service-role key and the database password are held only by the owner and the deploy secrets.<br>Nothing in the repo shows this. | 611, 873, 974 | **P1** | S | **needs the owner** |
| **A4. One shipping branch.**<br>`main` holds only the initial commit (20 Dec). All 179 commits are on one long-lived branch, with no pull requests and no tags. Branch protection returns HTTP 403 ("upgrade to GitHub Pro") because the repo is private on the free plan.<br>Fix:<br>• merge into `main` through a pull request;<br>• build releases only from `main`;<br>• have `release.yml` push a tag `v<version>+<run>`;<br>• turn on branch protection after upgrading, or use a public mirror. | 803, 804, 805, 806, 810, 820, 843 | P2 | S | **needs the owner** (GitHub plan, for protection) |
| **A5. Old app versions.**<br>Phones in the wild keep old builds, and there is no minimum-version check.<br>Add a `min_app_version` row to `app_settings`. At start-up, compare it with `AppConfig.appVersion` and show "Please update Rattil" with a store link.<br>Keep each migration compatible with the previous app version (add first, remove one release later). | 861, 866 | P2 | S–M | — |
| **A6. Request timeouts.**<br>Only 10 calls in `app/lib` have `.timeout(...)`. Every other Supabase call can spin forever on a dead network, which shows as a spinner with no Retry.<br>Pass an `http.Client` wrapper with a 20 s timeout to `Supabase.initialize(httpClient: …)` in `app/lib/main.dart`. | 681, 788 | P2 | S | — |
| **A7. Vulnerability scanning and dependency updates.**<br>• Add `.github/dependabot.yml`, weekly, grouped, for `pub` (`/app`), `github-actions` and `gradle` (`/app/android`).<br>• Turn on Dependabot alerts.<br>• Add an `osv-scanner --lockfile app/pubspec.lock` step to `ci.yml`.<br>Remember that `stripe` must stay at 17.7.0: add an ignore rule. | 233, 235, 606, 830 | P2 | S | — |
| **A8. Disaster recovery and incident runbook.**<br>Write `docs/team/runbook.md` covering:<br>• who leads and how to reach them;<br>• severity levels;<br>• how to pause Stripe and Safepay checkouts and turn modules off;<br>• how to rotate each secret;<br>• how to restore a Supabase backup.<br>Note that `SUPABASE_URL` is compiled into the APK: a lost project means a new build, unless a Supabase custom domain is used.<br>Also cover:<br>• the UK/EU 72-hour breach report to the regulator;<br>• the vendor support contacts;<br>• rehearsing one restore into a staging project before launch. | 617, 618, 698, 699, 723, 726, 727, 728, 731, 733, 734, 747, 963 | P2 | M | **needs the owner** (names, contacts) |
| **A9. A staging Supabase project and deploys from CI.**<br>• A second project (the Free plan is fine) with its own CI secrets, used by testers before live.<br>• A `workflow_dispatch` "Deploy backend" workflow: `supabase db push` and `supabase functions deploy`, using the `SUPABASE_ACCESS_TOKEN` and database password secrets. | 239, 851, 872 | P2 | M | **needs the owner** (project, secrets) |
| **A10. End-to-end test against a local backend.**<br>One `integration_test` run against the local Postgres with the demo people: Parent signs in → Today → Join; QC → Start class → report; Parent sees the report.<br>Today's widget walks use demo repositories only, and the database probes use SQL only, so nothing tests app and server together. | 776 | P2 | M | — |
| **A11. Threat model and pen test.**<br>Write a one-page `docs/team/threat_model.md` covering learner logins, guest sign-ins, webhooks, service-role functions and safeguarding data. It includes §6.1–6.3.<br>Before the public launch, commission a short external test of RLS and the edge functions. | 601, 604, 605 | P2 | S + owner | **needs the owner** (money, for the pen test) |

### 1. Dependencies and configuration (226–250)

What applies: all of it, for the Flutter app, the edge functions, Gradle and CI.

| # | Sev | Where | Fix |
|---|---|---|---|
| 226 | P3 | `supabase/functions/` (no `deno.lock`) | → §1.3 |
| 227 | P3 | `.github/workflows/ci.yml`: `deno-version: v2.x`, `postgres:16` | Pin exact versions. Same task as §1.3. |
| 231 | P2 | APK size not measured in CI | → §4, top-15 #7 (`--analyze-size`) |
| 233 | P3 | no `.github/dependabot.yml` | → A7 |
| 235 | P2 | no vulnerability scan | → A7 |
| 236 | P3 | no software bill of materials (SBOM) | After A7, add a CycloneDX SBOM of `pubspec.lock` as a release artifact in `release.yml`. new |
| 239 | P2 | there is only demo or live, no staging | → A9 |
| 240 | P3 | no example config | Add a `supabase/functions/.env.example` with names only, no values. Add `app/dart_defines.example.json` for `--dart-define-from-file`, listing `SUPABASE_*`, `FIREBASE_*`, `LEARNER_EMAIL_DOMAIN`, `RATTIL_APP_VERSION`, `RATTIL_TERMS_URL` and `RATTIL_PRIVACY_URL`. new |
| 245 | P3 | module keys in `module_settings` have no named owner | Add a table to the "Modules & permissions" section of the README: key, who decides, when to remove. new |
| 247 | P2 | the `livekit_ffi` build hook downloads at build time; Deno floats | → §1.1, §1.3 |
| 248 | P3 | `ci.yml` and `release.yml`: no Gradle cache | → §7.5 |
| 250 | P3 | setup is many README steps | Add `scripts/setup.sh`: check Flutter 3.50.3, run `flutter pub get`, start the local Postgres and run `docs/team/db_checks.sh`. new |

- **Met:** 228, 229, 230, 232, 234, 237, 238, 241, 242, 243, 244, 246, 249.
- **N/A:** none.

### 2. Caching (451–475)

What applies: phone-side caches only:
- the drift copy of classes and chat;
- the Quran and Hadith file cache (sha256 manifest);
- SharedPreferences.

There is no server cache layer.

| # | Sev | Where | Fix |
|---|---|---|---|
| 452 | P2 | `app/lib/data/classes_repository.dart`, the `between()` catch block | → §2.1, top-15 #13 |
| 453, 462 | P3 | `app/lib/data/local/app_database.dart`: past sessions and messages are never deleted | At start-up, delete `cached_sessions` and `cached_messages` older than 60 days. new |
| 461 | P2 | `app/lib/data/chat_repository.dart`, the stream with no limit | → §2.3, top-15 #14 |
| 470 | P3 | `schemaVersion 1` with no `MigrationStrategy` | → §2.4 |
| 475 | P3 | `CachedLearners`, `CachedReports` and `SyncState` are never used | → §2.4 |

- **Met:** 451, 454, 455 (`clearAll()` on sign-out), 456, 457, 464, 465, 466, 468 (the public storage CDN), 469, 472, 474.
- **N/A:** 458, 459, 460, 463, 467, 471, 473. There is no shared server cache; downloaded files are checked against a sha256 manifest instead of ETags.

### 3. Security operations (601–625)

What applies: accounts, CI, the managed Supabase platform and its settings, logs and processes.

| # | Sev | Where | Fix |
|---|---|---|---|
| 601 | P2 | no threat model | → A11 |
| 603 | P3 | no static security scan of the edge-function TypeScript or the SQL | Add a `semgrep --config auto supabase/functions` step to `ci.yml`. new |
| 604, 605 | P2 | no dynamic scan or pen test | → A11 (needs the owner) |
| 606 | P2 | nothing raises patch alerts | → A7 |
| 610 | P3 | the Supabase database accepts connections from any address | Turn on Supabase **Network Restrictions** and **SSL enforcement**, allowing only the CI and owner addresses. new. **Needs the owner.** |
| 611 | **P1** | account MFA cannot be verified | → A3. **Needs the owner.** |
| 612 | P2 | branch protection is not available (HTTP 403) | → A4. **Needs the owner.** |
| 613 | P3 | `ci.yml` and `release.yml` use `@v4` and `@v2` tags; `subosito/flutter-action` is a third-party action | Pin every action to its commit SHA, keeping the tag as a comment. Dependabot (A7) then bumps them. new |
| 614, 615 | P3 | security events (bans, failed sign-ins) appear only in the Supabase logs | Add "more than 20 failed sign-ins in 15 min" to the health job. → §8.2 |
| 617, 618 | P2 | no incident plan | → A8 |
| 619 | P3 | no security contact | Publish a security address and a `/.well-known/security.txt` on the website. new. **Needs the owner.** |
| 623 | **P1** | `supabase/demo_people.sql` | → A1 |

- **Met:** 602, 616 (`audit_log` has only a select policy), 621, 622, 624 (`quran_mushaf_check.sql`), 625.
- **N/A:** 607, 608 and 609 (no containers or servers of our own; managed platform); 620 (there is no report channel until 619 exists).

### 4. Performance and reliability (626–750)

What applies:
- the app's hot paths, the SQL and the cron jobs;
- reliability on a single managed Supabase project;
- logs, alerts and incidents.

#### Algorithms and resources (626–650)

| # | Sev | Where | Fix |
|---|---|---|---|
| 626 | P2 | no profile on a cheap phone | → §3.1 |
| 639 | P2 | the chat thread has no bound | → §2.3 |
| 643 | P3 | Teacher and QC Today: 3 round trips per refetch | Add one RPC, `staff_classes(p_from, p_to)`, that returns the classes, cancel outcomes and home zones together. new; pairs with §2.2. |
| 644 | P3 | one Realtime channel per `liveTickProvider` | → §3.3 |
| 646 | P3 | Firebase start-up before the first frame | → §3.2 |

- **Met:** 627, 628 (the 100k-row EXPLAIN in §5), 629, 630, 631, 632, 633 (the Hadith isolate), 635, 636, 637, 638, 641, 642, 645, 647, 650.
- **N/A:** 634, 640, 648, 649.

#### Scalability (651–675)

| # | Sev | Where | Fix |
|---|---|---|---|
| 651, 673 | P3 | no stated load target | Add a line to the README from `docs/financial-model/`, e.g. "launch: 200 families, 40 staff, 1,000 classes a day, peak at the start of UK evening classes". new |
| 652 | P3 | the load test of §5 was a one-off | Keep it as `supabase/tests/load_check.sql`: insert 100k sessions, then assert the Today and cron queries stay under 20 ms. Run it on demand, not in every CI run. new |
| 672 | P3 | start-up | → §3.2 |
| 674 | **P1** | GitHub Actions minutes; no cost alerts | → A2 |

- **Met:** 656 (the Gradle memory caps; the 5-learner limit), 660, 661 (the notifications queue and `claim_pushes`), 664, 665, 668 (PostgREST pooling), 669, 670 (monthly jobs at 02:00–04:30 UTC), 671.
- **N/A:** 653, 654, 655, 657, 658, 659, 662, 663, 666, 667, 675. Supabase runs and scales the servers, and one academy's load does not need sharding or load balancing.

#### Resilience (676–700)

| # | Sev | Where | Fix |
|---|---|---|---|
| 681 | P2 | `app/lib/main.dart`: no request deadlines | → A6 |
| 695 | P3 | `app/lib/data/quran_downloads.dart`, `DiskQuranFileCache`: a full disk is not handled | Catch `FileSystemException` (no space left) and show "Not enough space on this phone". new |
| 697 | P3 | the website, mail and learner domains | Turn on auto-renew and registrar lock. → §6.1. **Needs the owner.** |
| 698 | P2 | no disaster-recovery document | → A8 |
| 699 | P3 | no restore rehearsal | → A8 (needs the staging project from A9) |

- **Met:** 683, 684 (the module and video switches), 685 (unique provider refs, one open checkout), 686, 687, 688 (the Meet fallback chain; push is optional), 689 (the Quran text is bundled), 691.
- **N/A:** 676–680 and 692–694 (one managed Supabase instance; high availability and failover are Enterprise features; accepted at launch with the backups of §5.1); 682, 690, 696 (certificates are managed by Supabase and Google), 700.

#### Logging and monitoring (701–725)

| # | Sev | Where | Fix |
|---|---|---|---|
| 701, 702, 703 | P2/P3 | no `console.*` in `supabase/functions/*/index.ts` | → §8.2. Log one JSON line `{fn, event_id, status, error}`. |
| 714, 715 | P2/P1 | stuck notifications and failed cron jobs | → §8.2, top-15 #9 |
| 717, 718 | **P1** | no crash reporting | → §8.1, top-15 #6 |
| 719 | P3 | no outside check that the backend is up | A free uptime monitor that calls an edge function every 5 min. new. **Needs the owner** (account). |
| 721 | **P1** | no alert when users are affected | → §8.2 |
| 723 | P3 | no runbooks | → A8 |

- **Met:** 704, 705, 706, 707, 708, 709, 710 and 711 (Supabase's own reports), 713 (the Admin dashboards), 716 (run the Supabase Security and Performance Advisors before launch), 722.
- **N/A:** 712, 720, 724, 725. One backend means no tracing across services, and service-level targets are not needed before launch.

#### Incident handling (726–750)

| # | Sev | Where | Fix |
|---|---|---|---|
| 726, 727, 728, 731, 733, 734, 747 | P3 | no on-call, severity levels, lead, rollback steps, runbooks, access list or vendor contacts | All → A8, in one document. For rollback (731): a Play release cannot be rolled back. Halt the staged rollout and ship a hotfix with a higher build number (see 859). |

- **Met:** 738 (each QA round adds probes and tests), 739 (this review adds alerts).
- **N/A:** 729, 730, 732, 735–737, 740–746, 748–750. There is no production yet; adopt these with the runbook.

### 5. Testing and delivery (776–875)

What applies:
- end-to-end testing;
- git practice;
- CI;
- Android release.

#### End-to-end and quality testing (776–800)

| # | Sev | Where | Fix |
|---|---|---|---|
| 776 | P2 | app and server are never tested together | → A10 |
| 783 | P2 | no recorded pass on a real cheap phone | Run `docs/team/phone_test_checklist.md` on a 2–3 GB Android with profile mode. → §3.1. **Needs the owner** (device). |
| 785 | P3 | no golden screenshots | Add goldens for 5 key screens: Parent Home, Teacher Today, QC Start class, Billing, Chat. Run them on Linux only. new |
| 786 | P3 | `app/test/`: no `meetsGuideline` | In `learning_walk_test.dart`, add `expectLater(tester, meetsGuideline(androidTapTargetGuideline))` and `textContrastGuideline` for each tab. new |
| 788 | P3 | slow networks | → A6 |
| 789 | P2 | offline state not shown | → §2.1 |
| 790 | P3 | upgrades from old versions | → §2.4. Add a drift schema test with `drift_dev schema dump` and `schema steps`. |
| 794 | P3 | nothing checks a deploy | Add `scripts/smoke_live.sh`, using the anon key only: call `payment-status` with no body and expect 401/400 rather than 5xx; read `plans`. Run it after each backend deploy. new |

- **Met:** 777, 778, 779 (the charter's time-of-day rule), 780, 784 (the 360×780 fit tests), 792, 793 (time-zone and DST tests), 796, 797 (the go-live checklist, `RELEASE.md`), 798.
- **N/A:** 782 and 787 (a phone app: no browsers, no keyboard-first use); 791 (the UI is English only; content languages are tested); 795, 799, 800.

#### Version control and review (801–825)

| # | Sev | Where | Fix |
|---|---|---|---|
| 803, 804, 805, 806, 810 | P2/P3 | `main` holds only the initial commit; no pull requests | → A4 |
| 819 | P3 | `prototype/liquid/*.png` (2–3 MB each), `assets/models/wake_object.tflite` (4 MB) | Move the prototype images out of the repo, or to Git LFS. Keep the model. new |
| 820 | P3 | no tags | → A4 |
| 825 | P3 | no changelog | Add a `CHANGELOG.md` with one short entry per Play release. That entry is also Play's "What's new" text. new |

- **Met:** 801, 802, 807 (B-numbers in commits), 808, 809, 811, 812, 813, 815, 816, 818 (`app_database.g.dart` and `dist/` are committed on purpose and checked in CI), 821, 822, 823.
- **N/A:** 817 and 824 (one owner; agent worktrees are local).

#### CI and build (826–850)

| # | Sev | Where | Fix |
|---|---|---|---|
| 830 | P2 | no security scan | → A7 |
| 832, 833, 834 | P3 | about 24 min, run one step after another | → §7.5 |
| 838 | P3 | `postgres:16` is a tag | Pin it to a digest. Same task as 613. |
| 843 | P2 | failures do not block anything | → A4 |
| 846 | P3 | nothing stops an edit to an applied migration | Add a CI step that fails if `git diff --diff-filter=M origin/main...HEAD -- supabase/migrations` is not empty. This needs A4 first. new |
| 848 | P3 | flaky tests not tracked: 2 of the last 8 runs failed in time-dependent database probes | Add a "Flaky tests" list to `docs/team/qa_report.md`, and re-run each fix on 3 days at different times. new |
| 849 | P3 | the workflows have no `permissions:` block | Add `permissions: {contents: read}` at the top of `ci.yml` and `release.yml`. new |

- **Met:** 826, 827, 828, 829, 831, 836, 837, 841, 842 (`db_checks.sh` and `ci.yml` list the same 33 database tests), 844.
- **N/A:** 835 (the signed Play bundle is built separately on purpose); 839 and 840 (no containers); 845 (→ A9 staging instead); 850.

#### Deployment and release (851–875)

| # | Sev | Where | Fix |
|---|---|---|---|
| 851 | P2 | migrations and functions are deployed by hand | → A9 |
| 853, 855 | P2 | auth settings exist only in the dashboard | → §5.5, top-15 #15 |
| 857, 859, 865 | P3 | `docs/RELEASE.md`: internal testing, then straight to production | Add staged rollout to `RELEASE.md`: 10% → 50% → 100% over 3 days, and halt if crash-free users drop below 99% (needs §8.1). new |
| 861, 866 | P2 | no forced update | → A5 |
| 864 | P3 | no check after a deploy | → 794 |
| 867 | **P1** | the Play build stores consents with the wrong app version | → §7.2, top-15 #5 |
| 868 | P3 | the version is not shown anywhere on screen | Show `AppConfig.appVersion` at the foot of the Account/profile sheet for every role, for support calls. new |
| 869 | **P1** | no symbols for crash reports | → §8.1. Build with `--split-debug-info` and upload the symbols to Crashlytics in `release.yml`. |
| 872 | P2 | no realistic staging | → A9 |
| 873 | **P1** | who can reach production | → A3 |

- **Met:** 852, 856 (migrations only add), 860 (module flags), 862, 863 (the one-transaction install), 871 (the notices system).
- **N/A:** 854, 858, 870 (classes run Monday to Friday, so weekends are the safe time), 874, 875.

### 6. Documentation and Teamwork (951–1000)

What applies:
- the README and the team docs;
- the way the agent team works.

| # | Sev | Where | Fix |
|---|---|---|---|
| 954, 956 | P3 | `README.md` | Add a short "Checks" section with the commands from `CHARTER.md`. Add a "Build settings" table listing every `--dart-define` and function secret. Today `LEARNER_EMAIL_DOMAIN`, `RATTIL_TERMS_URL`, `RATTIL_PRIVACY_URL` and `RATTIL_APP_VERSION` are missing from the README; this pairs with 240. new |
| 960 | P2 | the go-live function list is out of date | → §5.6 |
| 963 | P3 | no troubleshooting guide | → A8 |
| 965 | P3 | `README.md`, the "Tech stack" table | Payments are built (Stripe and Safepay), not "planned". Classes run on Meet by default, with LiveKit off. Resend is still pending. new |
| 974 | **P1** | one person holds every account | → A3. **Needs the owner.** |
| 994 | **P1** | licences for the religious content are not yet confirmed | Already in go-live checklist §4. **Needs the owner.** |
| 996 | P3 | LiveKit functions and code are unused at launch | → §1.1 |
| 997, 998 | P3 | `docs/team/CHARTER.md`: no definition of done | Add: "Done = acceptance criteria met, tests green, accessibility checked (tap targets, contrast, labels), privacy checked (no new personal data without the notice)". new |

- **Met:** 951, 952, 953, 955, 957, 958, 959, 961, 964, 966, 967, 968, 969, 970, 971, 977, 978, 979, 980, 984, 985 (every package resolves from pub.dev and comes from well-known publishers), 986 (keys go only into GitHub, Supabase or Vault secrets, never into prompts or files), 987, 988, 989, 999.
- **N/A:** 962, 972, 973, 975, 976, 981, 982, 983, 990, 991, 992, 993, 995, 1000. These are human-team practices or need production; the agent rounds already cover review and retrospectives.
