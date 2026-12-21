# Releasing Rattil on Google Play

## One-time setup

1. **Upload key.** On your own computer (never in the repository):
   ```
   keytool -genkey -v -keystore upload-keystore.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload
   base64 -w0 upload-keystore.jks    # paste the output into the ANDROID_KEYSTORE_BASE64 secret
   ```
   Add repository secrets `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` (`upload`), `ANDROID_KEY_PASSWORD`.
   Keep a backup of the .jks file and its passwords somewhere safe. Turn on **Play App Signing** in Play Console, so Google holds the app signing key and a lost upload key can be reset.
2. **Firebase** (push notifications): create a project, add an Android app with package `com.rattil.rattil`, then add secrets `FIREBASE_API_KEY`, `FIREBASE_APP_ID`, `FIREBASE_SENDER_ID`, `FIREBASE_PROJECT_ID` (all from the app's config; they are identifiers, not passwords). The server side is in the README.
3. **Video classes**: Google Meet works with no set-up (the QC uses their own Google account). Before switching **In-app video** on (Admin → Settings → How classes run), set the LiveKit secrets and webhook (README, step 6) and tap **Check in-app video**; it must say "set up on the server". Turning a way off never strands a class: classes started that way switch to the other.
4. **Play Console**: create the app (name "Rattil", free, app). Fill in the store listing, content rating, target audience and Data safety (below).

## Each release

1. GitHub → Actions → **Release (Play Store bundle)** → Run workflow → version, e.g. `1.0.0`.
2. Download the `.aab` artifact and upload it to **Internal testing** first; then promote to Production.
3. The build number is the workflow run number, so it always goes up.

## Store listing (draft)

**Short description (80 chars):**
Live 1-on-1 Quran classes with a teacher and a quality checker in every class.

**Full description:**
Rattil is an online Quran academy for families in the UK, Ireland, the USA and Canada.

• Live one-to-one classes, Monday to Friday, at a fixed time in your time zone
• Every class has a Quran teacher and a quality-control (QC) person
• A daily report after each class: what was read, mistakes, homework
• Female teachers for girls and women who ask for them
• Noorani Qaida, Nazra, Tajweed, Hifz and Islamic studies, for children and adults
• Change a class time, cancel with notice for a makeup class, and message the teacher in the app
• Staff never see your phone number or email
• Simple monthly billing with a sibling discount; pause or cancel any time

**Category:** Education. **Contact email:** the academy's support address. **Privacy policy URL:** required (host one on the website).

## Data safety answers

| Question | Answer |
|---|---|
| Data collected | Name, email, phone (parents), country and time zone; learner names, gender, birth year; class attendance and reports; in-app messages; payment status (card details are handled by Stripe, not Rattil); device push token |
| Shared with third parties | Stripe (payments), Google Meet (when the academy runs classes on Meet: the meeting is opened in Google's own app or browser, Rattil only stores the link), LiveKit (in-app video, when switched on), Google Firebase (push). No advertising, no data sale |
| Encrypted in transit | Yes |
| Users can ask for deletion | Yes, in the app: Account → Delete account. Also by emailing support |
| Children | Learners can be children; the account holder is always the parent. No ads |
| Recordings | Only with the recording add-on; deleted after 30 days |

Because the app creates accounts, Play also asks for a **web link for account deletion**: a page on the website that explains Account → Delete account and gives the support email.
