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
| 7.4 | **iPhone path, before an Apple account.** All of these are fixable now:<br>• no `CFBundleURLSchemes` for `rattil://` (B-273), so password reset and Stripe return will not open the app;<br>• no `UIBackgroundModes` (`remote-notification`, and `audio` for the alarm);<br>• no `NSAppleMusicUsageDescription`, although `FilePicker(type: audio)` on the Fajr alarm screen needs it. Without it iOS **crashes** on that tap;<br>• `FirebaseOptions` takes the Android `FIREBASE_APP_ID` and no `iosBundleId`, so push will not start on iPhone;<br>• landscape is allowed on iPhone, but the app is designed for portrait.<br>On donations, Apple allows in-app giving only for approved nonprofits. That is already a decision on the checklist. | P1 for iPhone (M dev; Apple account needs the owner) |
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
| 10 | **iPhone readiness, without an Apple account.** The `rattil://` URL scheme, `UIBackgroundModes`, `NSAppleMusicUsageDescription`, `FirebaseOptions` for iOS, and portrait only. | P1 (iPhone) | M | **needs the owner** later (Apple Developer account, APNs key) |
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
