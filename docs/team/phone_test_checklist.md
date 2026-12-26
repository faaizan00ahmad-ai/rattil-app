# Rattil phone test checklist

For the owner, on an Android phone, with the latest APK (GitHub → the repo's Releases → "Rattil APK (latest build)" → tap the `.apk`, no unzipping; or Actions → the newest green CI run → Artifacts → rattil-apk, unzip, install `app-arm64-v8a-release.apk`; allow "install unknown apps" once).

The APK runs in **demo mode**: sample people and classes, nothing is saved to a server. Tick each box. If something is wrong, write the step number, what you saw and, if you can, a screenshot.

## Demo sign-ins

Password for every email: `Rattil@123`. Learner PIN: `123456`. On each sign-in screen the **Continue as …** button signs in without typing.

| Who | Sign in with |
|---|---|
| Parent (Khan family) | ahmed@rattil.demo |
| Parent (Rahman family) | fatima@rattil.demo |
| Learner | aisha (also yusuf, maryam, ibrahim, zaid) |
| Teacher | amina@rattil.demo (also bilal@rattil.demo) |
| QC | sana@rattil.demo (also usman@rattil.demo) |
| Coordinator | nadia@rattil.demo |
| Admin (also the safeguarding lead in the demo) | admin@rattil.demo |
| Reader (free account) | reader@rattil.demo |
| Scholar | scholar@rattil.demo |

To change person: profile picture (top right) → Sign out.

## 1. First open and the free side (no sign-in)

- [ ] 1.1 The welcome screen shows Parent, Learner and Staff ways in, and a way to explore without an account. No yellow or gold anywhere.
- [ ] 1.2 Explore without signing in: Home shows Quran, Prayer, Dhikr, Hadith, Scholars, Donate and More. Nothing asks you to sign in.
- [ ] 1.3 Quran opens and reads. Prayer shows times (allow location, or set a city). Dhikr Tasbeeh counts when you tap.
- [ ] 1.4 Scholars: you can browse. Only sending a question or booking a call asks for a sign-in, at the last step.
- [ ] 1.5 Donate: pick a cause, enter an email, pay (demo). You see "JazakAllahu khayran".
- [ ] 1.6 "Enrol your child or yourself" asks who is learning, then goes to sign-up.
- [ ] 1.7 The back arrow returns to the welcome screen.

## 2. Quran

- [ ] 2.1 Surah list: names in bold, Arabic clear. Open a surah.
- [ ] 2.2 Switch Text and Mushaf (page) view. Pages turn by swiping.
- [ ] 2.3 Translation: change the language. The default matches your country.
- [ ] 2.4 Play: choose a reciter; the ayah being recited is highlighted and follows along.
- [ ] 2.5 Bookmark an ayah, find it under Saved. Search finds a word.
- [ ] 2.6 Turn the phone sideways: the layout still fits.

## 3. Prayer

- [ ] 3.1 Times: today's five prayers for your location, the next one marked with the time left.
- [ ] 3.2 Qibla: the arrow points the right way (compare with a known direction; hold the phone flat, away from metal).
- [ ] 3.3 Alerts: turn on an alert for the next prayer; Send a test alert; the adhan plays.
- [ ] 3.4 Fajr alarm: set it, take the dismiss photo. When it rings (use the test), it stops only when the same photo matches. Snooze works.
- [ ] 3.5 Hijri: today's Hijri date is right.

## 4. Dhikr

- [ ] 4.1 Tasbeeh: pick SubhanAllah, count to 33, it moves on. Start again resets. Today and This week totals change.
- [ ] 4.2 Voice: tap Voice, say "SubhanAllah" a few times; the count goes up. The screen says nothing is recorded. Stop works.
- [ ] 4.3 Adhkar: Morning and Evening lists, each with the source shown; ticking counts them.
- [ ] 4.4 99 Names: the name of the day, search by meaning.
- [ ] 4.5 Hadith: open a book, read a hadith, the source and grading are shown.
- [ ] 4.6 More → Zakat: enter savings and gold; the result and the nisab are shown.

## 5. Parent (ahmed@rattil.demo)

- [ ] 5.1 Home greets Ahmed, shows the next prayer, the Next class card (with Join when it is near) and six tiles.
- [ ] 5.2 Classes → Today, Timetable: times are in UK time and say so.
- [ ] 5.3 Reports: open a daily report and a weekly report.
- [ ] 5.4 Messages: chat with the teacher or QC. In a chat, the menu (⋮) has **Report a concern**.
- [ ] 5.5 Cancel a class more than 12 hours ahead: you are told it gives a makeup credit.
- [ ] 5.6 Raise a complaint; it shows as open.
- [ ] 5.7 Account: invoices and billing, learners, sign out.

## 6. Learner (aisha, PIN 123456)

- [ ] 6.1 Home, then Classes: the next class with Join, homework, my progress.
- [ ] 6.2 Mark homework done; the QC sees it later (step 8).
- [ ] 6.3 Scroll down: **Tell someone you trust** opens a simple form. Send it; you see "Sent to the safeguarding lead", and you cannot open it again.

## 7. Teacher (amina@rattil.demo)

- [ ] 7.1 Today: tonight's classes in Pakistan time, with the family's time under each.
- [ ] 7.2 Accept all, Join class, write Remarks.
- [ ] 7.3 Timetable: this week, class count and hours.
- [ ] 7.4 Each class card has a shield button: **Report a concern**.
- [ ] 7.5 Profile menu → My pay: last month's payslip.

## 8. QC (sana@rattil.demo)

- [ ] 8.1 Today: counts (Classes, Live, Due, Complaints), Up next card, Start class.
- [ ] 8.2 Attendance on a class: Present, Late, Absent, Excused for learner and teacher; Save.
- [ ] 8.3 Write a daily report; it shows Aisha's homework from step 6.2.
- [ ] 8.4 Weekly report: pick Last week, write and send.
- [ ] 8.5 Scroll to the class cards: each has **Report a concern**.
- [ ] 8.6 Meet links: copy a link.

## 9. Coordinator (nadia@rattil.demo)

- [ ] 9.1 Classes: Late or missed → Remind QC.
- [ ] 9.2 Allotment: put a waiting learner in a team; Hold a slot.
- [ ] 9.3 Requests: overdue families → Message; book a makeup class.
- [ ] 9.4 Complaints: For me, With others, Closed.

## 10. Admin (admin@rattil.demo)

- [ ] 10.1 Overview: tiles for classes, late, complaints, overdue, waiting, learners; money per currency; free slots.
- [ ] 10.2 A green **Safeguarding lead** bar is shown (the demo Admin is the lead). Tap it: concerns from steps 5.4, 6.3, 7.4 or 8.5 are listed. The alert said only "New safeguarding concern", with no child's name.
- [ ] 10.3 Settings → People and access → Safeguarding lead: change the lead to someone else. Overview no longer shows the concerns to you. Set it back to Admin.
- [ ] 10.4 Payroll: build the month, check, approve.
- [ ] 10.5 Staff: open a teacher; change a team.
- [ ] 10.6 Settings → Money → Donations: switch on or off, edit causes; Settings → Rules: change a number.
- [ ] 10.7 Settings → Quran and companion: turn a section off; sign in as the reader and check it is gone, then turn it back on.

## 11. Reader (reader@rattil.demo) and Scholar (scholar@rattil.demo)

- [ ] 11.1 Reader: Quran, Prayer, Dhikr, Scholars, Donate; Ask a scholar sends a question.
- [ ] 11.2 Reader: book a scholar call; after the call, **Report a concern** is on it.
- [ ] 11.3 Scholar: the question from 11.1 is there; answer it; the reader sees the answer.

## 12. Everyday phone things

- [ ] 12.1 Turn the phone to dark mode: every screen is readable.
- [ ] 12.2 Make the phone's text size large: nothing is cut off or overlaps.
- [ ] 12.3 Turn on airplane mode: Quran pages already opened and Tasbeeh still work; other screens show a clear message, not a blank screen or a crash.
- [ ] 12.4 Close and reopen the app: you are still signed in, the Tasbeeh count is kept.
- [ ] 12.5 Notifications: a prayer alert shows on the lock screen; tapping it opens the app.
- [ ] 12.6 The app does not drain the battery or get hot in 15 minutes of use.

## Not testable in the demo APK

These need the live server and your accounts (see `docs/team/go_live_checklist.md`): real card and Safepay payments, emailed receipts, real Google Meet links, password reset emails, uploaded Quran pages, hadith and adhan files from storage, and push notifications from the server.

## Round 5: owner requests of 26 Dec

Use the newest APK. For the Quran and dhikr steps sign in as the reader (reader@rattil.demo) or explore without signing in. Turn the phone's sound up and allow notifications when asked.

### R5.1 The Quran player in the notification panel (B-396)

- [ ] R5.1.1 Quran → **Listen**. The page says "Choose what to hear". Pick a reciter, then tap **Al-Baqarah**. It starts reciting, you stay on the same page, and a slim black-and-white bar appears at the bottom: surah · ayah, ⏯ and ✕.
- [ ] R5.1.2 Tap **Saved**, then **Search**: the bar is still there on each. Tap ⏯: it pauses; tap again: it goes on.
- [ ] R5.1.3 Tap the bar itself: Read opens at the ayah being recited. Go back to Listen: the bar is back.
- [ ] R5.1.4 Press the phone's Home button. It keeps reciting. Pull down the notification panel: a "Quran" notification shows the surah name, "Ayah N · reciter", and four buttons ⏮ ⏯ ⏭ ✕ (white or grey icons, no colour).
- [ ] R5.1.5 In the notification: ⏭ moves to the next ayah (the ayah number changes), ⏮ goes back one, ⏯ pauses and plays.
- [ ] R5.1.6 Lock the phone while it recites. It keeps reciting for at least 2 minutes. The lock screen shows the same controls; they work.
- [ ] R5.1.7 With wired or Bluetooth earphones: one press of the earphone button pauses, another press plays. (If the earphones have next/previous, they change the ayah.)
- [ ] R5.1.8 Tap ✕ in the notification: the sound stops and the notification goes away. Open Rattil: the bar is gone.
- [ ] R5.1.9 Start a surah again, then have someone call you. The recitation goes quiet during the call. After the call: the bar shows paused (⏯ shows Play) and ⏯ resumes it. (Until R5-10 is in, the bar may still show "playing" after the call; write down what you see.)
- [ ] R5.1.10 Start a surah, pause it, then swipe Rattil away from the recent apps: the notification goes away. Start one and swipe Rattil away while it recites: it keeps reciting until ✕.

### R5.2 Fast dhikr counting (B-398)

Dhikr → Tasbeeh → choose the phrase → turn on counting by voice (allow the microphone). Start each step from 0. Write the number you see.

- [ ] R5.2.1 Choose "SubhanAllah". Say "SubhanAllah" 33 times, fast (two or three a second), without stopping. Expected: **33** (32 to 34 is acceptable; write the number).
- [ ] R5.2.2 Choose "Allahu Akbar". Say it 34 times, fast. Expected: **34**.
- [ ] R5.2.3 Choose "SubhanAllah". Say it once, slowly, with a clear gap in the middle: "Subhaan … Allah". Expected: **1**. (QA found this gives 2 today, QA-R5-02; write what you see.)
- [ ] R5.2.4 Say "SubhanAllah" 3 times, then at once say "OK, done". Expected: **3**. (QA found the talk can add to it today; write what you see.)
- [ ] R5.2.5 Turn the counting on, do not speak, and leave a TV or a video with talking on in the room for 1 minute. Expected: **0**.
- [ ] R5.2.6 In a quiet room, say "SubhanAllah" 33 times at a normal pace. Expected: **33**.

### R5.3 The Fajr alarm card (B-399)

- [ ] R5.3.1 Prayer → **Times**: right under the next prayer is a glass card "Fajr alarm", "Wakes you until you take your wake-up photo", and a black **Set it up** button. Black, white and grey only: no yellow, gold or orange.
- [ ] R5.3.2 Tap the card: the Fajr alarm screen opens. Set the alarm up and turn it on. Back on Times the card says "On · tomorrow" and the Fajr alarm time (for example "On · tomorrow 5:12 AM").
- [ ] R5.3.3 Switch to the **Week** view: the card is still on the page, under the week.
- [ ] R5.3.4 The companion Home (the first page): with the alarm on, "Fajr alarm · tomorrow …" shows under the next prayer.
- [ ] R5.3.5 Turn the alarm off. Home shows one line "Wake for Fajr: an alarm that stops only with your photo" with an ✕. Tap the line: the Fajr alarm opens. Go back, tap ✕: the line goes. Close Rattil fully and open it again: the line stays gone.
- [ ] R5.3.6 Make the phone's text size large: the card and the line are not cut off.

### R5.4 The adhan inside the app (B-400)

- [ ] R5.4.1 Prayer → **Alerts** (Alerts and adhan) → Adhan voice: only "Gentle chime" and "Aaqib Azeez" are listed, and Aaqib Azeez is chosen. There is no download button.
- [ ] R5.4.2 Tap ▶ beside Aaqib Azeez with the phone offline (airplane mode): the opening takbir plays. Tap ▶ beside Gentle chime: a short chime plays.
- [ ] R5.4.3 Set one prayer (say Asr) to **Full adhan**. Tap **Send a test alert**. Then close Rattil fully (swipe it away from the recent apps).
- [ ] R5.4.4 At that prayer's time, with Rattil closed and the phone locked, the notification arrives and the phone plays the Aaqib Azeez adhan (about 1½ minutes for Full, about 30 seconds for Short). Write down whether it played in full and whether swiping the notification away stops it.
- [ ] R5.4.5 With the phone on silent or vibrate: write down whether the adhan still sounds (it uses the alarm volume).
- [ ] R5.4.6 Fajr alarm → Sound → **Adhan**. Tap "Test the alarm (rings in 10 seconds)" and lock the phone: the adhan plays until you take the wake-up photo. (The adhan at Fajr is the normal adhan; it does not have "As-salatu khayrun min an-nawm". Tell us if you want a Fajr recording.)
- [ ] R5.4.7 On iPhone (if you have one): the prayer alert uses the phone's notification sound, not the adhan, with the app closed; the adhan plays while Rattil is open.
