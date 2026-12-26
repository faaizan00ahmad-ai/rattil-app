# Rattil go-live checklist (for the owner)

Everything we need from outside the app before launch. The team cannot do these from the code. Tick each box when it is done and tell the lead.
Made on 23 Dec 2026 from the owner's decisions (`docs/team/reviews/owner_questions.md`). Item numbers (B-nnn) are in the backlogs.

## 1. Supabase project settings
- [ ] Use the **Pro plan in the London region** (the Free plan pauses and has no backups), with daily backups on (point-in-time recovery if the plan allows).
- [ ] Run the database file (`dist/rattil_database.sql`) and `supabase/seed.sql` on the live project; turn on **pg_cron** and **pg_net** first (README).
- [ ] Turn on **anonymous sign-ins** (Authentication → Sign In / Providers) for guest donations (B-268).
- [ ] Keep **CAPTCHA off** for now. The app does not send CAPTCHA tokens yet, so turning it on stops every sign-in, sign-up, password reset and guest gift. Check the Auth rate limits instead. (Building CAPTCHA into the app is the owner's choice, Q4-25.)
- [ ] **Never run `supabase/demo_people.sql` on the live project.** It creates demo staff with a known password. Check after setup: `select count(*) from auth.users where email like '%@rattil.demo';` must return 0.
- [ ] Add these **redirect URLs** (Authentication → URL Configuration): `rattil://app/reset-password` (password reset, B-114, B-115) and `rattil://app/parent` (Stripe return), plus the Pakistani gateway's return once chosen (B-270).
- [ ] Set **custom SMTP** in Authentication to the email provider (section 3), so reset emails send at real volume.
- [ ] **Deploy the edge functions**: billing-portal, billing-return, create-checkout, create-donation, deactivate-staff, delete-account, invite-staff, learner-login, payment-status, pk-webhook, push-dispatch, stop-monthly-gift, stripe-webhook (and the new Pakistani gateway functions from B-270). LiveKit functions are not needed for launch (Meet only).
- [ ] **Set the secrets** (`supabase secrets set`): `STRIPE_SECRET_KEY`, `STRIPE_WEBHOOK_SECRET`, `FIREBASE_SERVICE_ACCOUNT`, `PUSH_DISPATCH_SECRET` (and the same value in the vault, README), `LEARNER_EMAIL_DOMAIN`, the email provider key, and the Pakistani gateway keys. Never put them in the repo.
- [ ] **Learner login domain**: an academy-owned subdomain with a null MX record (`MX 0 .`), so nobody can receive mail for learner logins. Set it as the `LEARNER_EMAIL_DOMAIN` function secret and as the repository variable `LEARNER_EMAIL_DOMAIN` (both workflows read it).
- [ ] **Health check** (R5-3): after deploy, run `select public.run_health_check();` as the service role (the SQL editor runs as postgres, which may too). On a clean live project it must return **0**. Anything else is a problem; the Admins get a notice for each one.
- [ ] **Function logs**: after the first real payments and pushes, search the Edge Function logs (Dashboard → Edge Functions → Logs) for `"level":"error"`. Each failure is one JSON line with the function, the event id and the status.
- [ ] Create the **storage buckets** for the Mushaf pages (B-248) and Hadith books (B-263): public read, written only by the service role; upload the licensed files with their `manifest.json`.

### Accounts: office sign-in codes (R5-7)
- [ ] Admin and each Coordinator sign in once and set up sign-in codes (Rattil asks for it). They need an authenticator app, such as Google Authenticator or Microsoft Authenticator.
- [ ] Then turn on Admin › Settings › Office sign-in needs a code. Until it is on, a stolen office password is enough to see every family.
- [ ] Until recovery codes exist (B-401), a lost phone is reset by the owner in Supabase › Authentication › Users › the user › delete the factor. The person then sets up codes again at their next sign-in.
- [ ] Authentication › Multi-Factor: **TOTP (app authenticator)** on, for enrolment and verification (`supabase/config.toml` has the same for local runs).

## 2. Payments
- [ ] **Stripe**: tick the webhook events in test mode (`customer.subscription.updated`, `refund.created`, `refund.updated`, `checkout.session.expired`, and the donation events in the README), then again in live mode at launch (Q-07).
- [ ] **Stripe**: do the five test-mode runs in `dev_log.md` and send the results (Q-08). Do not upgrade the `stripe` package past 17.7.0.
- [ ] **Stripe**: open the live account and switch the keys at launch.
- [ ] **Pakistani gateway** for PKR gifts: open a merchant account (shortlist Safepay, PayFast, JazzCash), give the lead the sandbox keys now and the live keys at launch, and set the webhook URL it asks for (B-270).

## 3. Email
- [ ] Open the email provider account (Resend, EU region, Q-06).
- [ ] Add its DNS records on the website's domain for a `mail.` subdomain: SPF, DKIM and DMARC; wait until it shows "verified".
- [ ] Give the lead the API key and the SMTP details.

## 4. Licences and permissions to confirm (in writing)
- [ ] **everyayah.com**: that streaming its recitations in a paid academy's app is allowed (and any per-reciter terms); separately, whether saving for offline is allowed (Q-03, B-249).
- [ ] **Quran translations**: a licensed **Urdu** file and a licensed **Hindi** file (publisher or translator's permission); a clean public-domain **Pickthall** English file (B-246).
- [ ] **Mushaf pages or fonts**: IndoPak 16-line and Madani 15-line, including the **King Fahd Complex** terms for the Madani Mushaf and its fonts (B-248).
- [ ] **Hisn al-Muslim** English text: the dataset author's or a publisher's permission (Q-04, B-260).
- [ ] **Hadith**: sunnah.com's permission for its API or data (or a publisher licence) for the nine books and their English translations (Q-12, B-263).
- [ ] **Adhan recordings**: permission for each muezzin recording we offer (B-254).

## 5. Academy sign-offs (internal)
- [ ] The **senior Teacher** reviews the Quran text, each translation, the Adhkar, the Hadith books and the 99 Names meanings, and records name, date and text version in Admin (Q-05, B-183). Until then the Read switches stay locked in the live app.
- [ ] The senior Teacher approves the **Basmala header** (Q-05, B-076) and writes the **99 Names meanings** (Q-12, B-262).
- [ ] A **Zakat policy** text, reviewed by the senior Teacher, before ticking "We can accept Zakat" (Q-37).
- [ ] Read our drafted course lines and Learn FAQ; change anything you do not like (Q-42).

## 6. Legal
- [ ] A **lawyer** signs off the pre-contract summary, cancel and refund screens, notices and the express-start choice before the UK launch (Q-09).
- [ ] **Privacy notice, retention policy and DPIA** from a lawyer or data-protection adviser (Q-11). They must cover: location on the phone (prayer times, translation default), the Fajr alarm photo (kept on the phone), voice counting, guest donations, and children's data.
- [ ] **Charity number**, only if the academy or a linked charity is registered (Q-10). Without it, Gift Aid stays off and receipts say "not tax deductible".

## 7. App stores
- [ ] **iOS URL scheme**: the app must declare `rattil://` (B-273) so the reset email and payment returns open the app on iPhones.
- [ ] Apple Developer and Google Play developer accounts; app privacy labels and the Play data-safety form (from the privacy notice).
- [ ] **Donations on iPhone**: Apple allows giving inside the app only for approved nonprofits. If the academy is not one, the iPhone Donate button must open the browser instead. Decide with the charity question.
- [ ] **Android alarms**: declare the exact-alarm and full-screen alarm use in the Play Console for the Fajr alarm and adhan (B-253, B-255).
- [ ] Permission texts for camera (classes and the Fajr alarm photo), microphone (classes and voice counting), location and notifications are checked in both stores.
- [ ] Push notifications: the Firebase project and keys (README step 7).
- [ ] Set the repository variables `RATTIL_TERMS_URL`, `RATTIL_PRIVACY_URL` and `LEARNER_EMAIL_DOMAIN` (GitHub → Settings → Secrets and variables → Actions → Variables) before the first Play build.

## 8. Not needed for launch
- LiveKit video server: we stay on Google Meet (Q-13).
- Gift Aid claims to HMRC: only after a charity number.
