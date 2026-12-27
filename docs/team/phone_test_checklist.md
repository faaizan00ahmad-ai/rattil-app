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
- [ ] R5.1.9 Start a surah again, then have someone call you. The recitation goes quiet during the call, and the bar and the notification show paused (⏯ shows Play). After the call: one tap on ⏯ resumes it. If the phone resumes the sound by itself after a short call, the bar shows playing again (R5-10, B-408).
- [ ] R5.1.10 Start a surah, pause it, then swipe Rattil away from the recent apps: the notification goes away. Start one and swipe Rattil away while it recites: it keeps reciting until ✕.

### R5.2 Fast dhikr counting (B-398)

Dhikr → Tasbeeh → choose the phrase → turn on counting by voice (allow the microphone). Start each step from 0. Write the number you see.

- [ ] R5.2.1 Choose "SubhanAllah". Say "SubhanAllah" 33 times, fast (two or three a second), without stopping. Expected: **33** (32 to 34 is acceptable; write the number).
- [ ] R5.2.2 Choose "Allahu Akbar". Say it 34 times, fast. Expected: **34**.
- [ ] R5.2.3 Choose "SubhanAllah". Say it once, slowly, with a clear gap in the middle: "Subhaan … Allah". Expected: **1**. (Fixed after QA-R5-02; write what you see.)
- [ ] R5.2.4 Say "SubhanAllah" 3 times, then at once say "OK, done". Expected: **3**. (Fixed after QA-R5-02; write what you see.)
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

- [ ] R5.4.1 Prayer → **Alerts** (Alerts and adhan) → Adhan voice: only "Gentle chime", "Madinah · Masjid an-Nabawi", "Calm adhan" and "Aaqib Azeez" are listed, and Madinah is chosen (commit f1eddfb). There is no download button. Under Madinah: "In the app · CC BY 3.0, recorded by ejaz215".
- [ ] R5.4.2 With the phone offline (airplane mode), tap ▶ beside each voice: Madinah plays its opening takbir (about 35 s), Calm adhan (about 16 s), Aaqib Azeez (about 28 s); Gentle chime plays a short chime. Listen to each once in full (SOURCE.md asks the owner to).
- [ ] R5.4.3 Set one prayer (say Asr) to **Full adhan**. Tap **Send a test alert**. Then close Rattil fully (swipe it away from the recent apps).
- [ ] R5.4.4 At that prayer's time, with Rattil closed and the phone locked, the notification arrives and the phone plays the chosen adhan (Madinah: about 3 minutes for Full, about 35 seconds for Short; Aaqib Azeez: about 1½ minutes and 30 seconds). Try Madinah and one other voice. Write down whether it played in full and whether swiping the notification away stops it.
- [ ] R5.4.5 With the phone on silent or vibrate: write down whether the adhan still sounds (it uses the alarm volume).
- [ ] R5.4.6 Fajr alarm → Sound → **Adhan**. Tap "Test the alarm (rings in 10 seconds)" and lock the phone: the adhan plays until you take the wake-up photo. (The adhan at Fajr is the normal adhan; it does not have "As-salatu khayrun min an-nawm". Tell us if you want a Fajr recording.)
- [ ] R5.4.7 On iPhone (if you have one): the prayer alert uses the phone's notification sound, not the adhan, with the app closed; the adhan plays while Rattil is open.

## Round 5: batches 2 to 6 (QA verify, 26 Dec)

Steps marked **live** need the live server (a test project with your accounts), not the demo APK. The others work in the demo APK.

### R5.5 Join class shows the real state (R5-6, B-302)

- [ ] R5.5.1 **live** Parent: a class that starts in about 20 minutes. Home's "Next class" card and Classes › Today both say "Starts in 20 min" with a grey (tonal) "Join class". Tap it: a message says "{Name}'s class starts at {time}. Join opens 10 minutes before." Nothing else opens.
- [ ] R5.5.2 **live** Wait until 10 minutes before (do not touch the phone): both cards change by themselves to a grey, disabled "Waiting for the QC" with "Opens when the QC starts the class." under it, and a small black dot before "Waiting for the QC to start". No orange anywhere.
- [ ] R5.5.3 **live** The QC starts the class on another phone. Within a minute, without touching the parent's phone, both cards show a black "Join class" and "Live now". Tap it: the class opens.
- [ ] R5.5.4 **live** Repeat R5.5.2 with Rattil in the background; bring it back after the QC starts: the black "Join class" shows at once.
- [ ] R5.5.5 **live** As the learner (own login), the same class: Home says "Waiting for your QC to start the class." before the start.

### R5.6 Teacher Today's Next card (R5-10, B-407)

- [ ] R5.6.1 **live** Teacher, a class you accepted that starts in 5 minutes, not started by the QC: the "Next: …" card at the top shows a grey, disabled "Waiting for Sana" (the QC's name), the same as the class card under it. There is no black "Join".
- [ ] R5.6.2 **live** The QC starts the class: both the top card and the class card show "Join class".

### R5.7 Office sign-in codes (R5-7, B-299 part 1)

Use a test project, not the families' server, until every office account has codes.

- [ ] R5.7.1 **live** Sign in as the Admin. Rattil shows only "Set up sign-in codes", with Sign out. Press Back and try the Android back gesture: you stay on that page.
- [ ] R5.7.2 **live** Tap "Open authenticator app": Google or Microsoft Authenticator opens and offers to add "Rattil". (If no app is installed, use "Copy key" and paste the key into the authenticator by hand.) "Key copied." shows.
- [ ] R5.7.3 **live** Type a wrong 6-digit code: "That code did not work. Check the time on your phone and try the newest code." Type the right code and tap "Turn on": the Admin home opens.
- [ ] R5.7.4 **live** Sign out and sign in again: "Enter your sign-in code" with "Lost your phone? Ask the academy owner to reset your sign-in codes." The code opens the Admin home.
- [ ] R5.7.5 **live** Close Rattil fully and open it again (still signed in): it does not ask again while the session lasts. Write down if it does.
- [ ] R5.7.6 **live** Repeat R5.7.1 to R5.7.4 for a Coordinator. Sign in as a Parent, a Teacher and a QC: none is asked for a code.
- [ ] R5.7.7 **live** Admin › Settings › "Office sign-in needs a code from an authenticator app": turn it on; it asks "Turn on sign-in codes?" first. Then delete a Coordinator's factor in Supabase (Authentication › Users › the user) and have them sign in: they must set up again before any office page shows.

### R5.8 Reports in pages (R5-8, B-304)

- [ ] R5.8.1 Demo, Parent Ahmed › Reports: chips "All · Aisha · Yusuf · Maryam" at the top, black when chosen. Tap Yusuf: only Yusuf's reports. Scroll the chips sideways at a large text size: none is cut off.
- [ ] R5.8.2 Scroll to the end: "Show older reports". Tap it until "That's every report." Month headings ("December 2026", "November 2026" …) are in order.
- [ ] R5.8.3 **live** A QC with more than 30 reports: "To send (n)" stays on top; "Show older reports" reaches the oldest. If two learners had classes at the same time, check both of their reports are in the list (QA-R5-09: one can be skipped at a page boundary).

### R5.9 Deleting a parent account (R5-9, B-033)

- [ ] R5.9.1 Demo, Parent › Account › Delete account: the row says "Cancels billing and erases your family's names and messages". The dialog lists what is kept and why, and "Delete" stays grey until you type DELETE in capitals; then it is red.
- [ ] R5.9.2 **live** With a test family that paid once: delete the account. Then, as the Admin, the payment, the notices, the consents and the attendance are still there, with no names ("Deleted family", "Deleted learner"). The family's chat messages read "(deleted)". In Stripe, the customer still exists and the subscription is cancelled.

### R5.10 Learner homework this week (R5-10, B-199)

- [ ] R5.10.1 Demo, learner Aisha › Homework: "This week: n of m done" at the top, this week's homework with "I've done it", and a closed "Earlier homework (n)". Open it: each row says "Done" or "Not marked", with no buttons. Leave the tab and come back: it is closed again.
- [ ] R5.10.2 Learner Home: "My homework" shows this week's newest homework with its button, or "No homework this week. Well done!".

### R5.11 Time zones and minutes (R5-11, B-404, B-377)

- [ ] R5.11.1 Set the phone's time zone to Los Angeles (Settings › Date and time; turn off automatic time zone). Sign up as a new parent (**live**, or in the demo up to the summary), pick United States: "Home time zone · Los Angeles · Change". Tap Change: the seven US zones.
- [ ] R5.11.2 Same with Toronto and Canada: "Toronto"; with London and United Kingdom: "London"; with Dublin and Ireland: "Dublin".
- [ ] R5.11.3 Set the phone to a zone not in the list, for example Moncton (New Brunswick) or Boise (Idaho), and pick Canada or the United States: write down which zone is chosen. Expected (after the QA fix): the listed zone with the same time all year (Halifax for Moncton, Denver for Boise).
- [ ] R5.11.4 QC › a class report: clear the minutes field: Send works and the family's report shows no "minutes taught" line. Type 400: "Use 1 to 180 minutes." and Send is grey. Only digits can be typed, 3 at most.
- [ ] R5.11.5 **live** QC in Pakistan, before the class ends: Send says "Send after {time}" in Pakistan time, with no "UTC".

### R5.12 Sign-out offline, chat offline, errors (R5-12, B-326, B-382, B-327)

- [ ] R5.12.1 **live** As a QC, open a class report and type a note (do not send). Turn on airplane mode. Sign out: no error shows, and the Welcome page opens. Turn airplane mode off and sign in again: the note draft is gone.
- [ ] R5.12.2 **live** As a Parent, open Messages and a chat with messages. Turn on airplane mode, close Rattil fully and open it again, open the same chat: the saved messages show (senders may read "Academy"), with "Offline. Showing saved messages." above the box, and no error text.
- [ ] R5.12.3 **live** As a Parent, in Supabase sign the user out of all sessions (or wait until the session ends): when Rattil next refreshes, it returns to Welcome once, and the family's classes are not shown.

### R5.13 Failure alerts and the office (R5-3, R5-4, R5-5; live server)

- [ ] R5.13.1 **live** After deploy, in the SQL editor: `select public.run_health_check();` returns 0 on a clean project. On the test project with the demo people loaded, the Admin gets one notice "Demo accounts are on this server"; a second run sends nothing.
- [ ] R5.13.2 **live** Edge Functions › Logs: search `"level":"error"`; each line has fn, event_id, status and error, with no email or card number.
- [ ] R5.13.3 Demo, Admin › Payroll on a month with a sheet missing: "Build payroll" is black; after building, "Approve anyway" is black with "Approve after both QCs submit their sheets, or give a reason." Approve with an empty reason: "Give a reason to approve." and nothing is approved. With a reason: the month shows "Approved before every sheet was in: {reason}".
- [ ] R5.13.4 Demo, QC › Inbox › a new complaint: one black "Acknowledge" across the width, then text buttons "Note", "Escalate", "Resolve" in one row on the left. As the Parent, the same complaint escalated reads "With a senior team member" with no "Due in" pill.
- [ ] R5.13.5 **live** Admin › Settings with airplane mode on (pull to refresh): write down the words on the Islamic companion and Read side cards. Expected: a plain sentence. (QA-R5-05: today they show the technical error text.)

## Round 5: Batch 1 (QA verify, 27 Dec)

Steps marked **live** need the live server (a test project with your accounts), not the demo APK. The others work in the demo APK.

### R5.14 The QC's attendance sheet (R5-1, B-288, B-378, B-405)

- [ ] R5.14.1 QC (sana@rattil.demo) › Today › a class that has started › Attendance. Before you tap anything, the learner line says "Has not tapped Join class in the app" (or "Tapped Join class at …" if the learner joined).
- [ ] R5.14.2 Tap Present: the line changes to "Joined {class start}", and the two buttons read "In {time}" and "Out", each on one line. Tap "Left now": "Out {now}". Save, then open Attendance again: "Joined … · left …", and "Has not tapped" is gone.
- [ ] R5.14.3 The Teacher line reads "Suggested: Absent (not joined 20 min after start)" (or Late / Present with the minutes). Tap any Teacher chip: the line shows only the facts ("Joined 4:52 PM · 7 min after start" or "Has not tapped Join class yet"); no arrow, no "→ Absent".
- [ ] R5.14.4 Phone set to the largest text size: the sheet scrolls to "Save attendance", "In …" and "Out …" stay on one line, nothing is cut.
- [ ] R5.14.5 Tap Save attendance and pull the sheet down at once: the screen under it stays where it was, and the mark is saved when you open the class again.
- [ ] R5.14.6 **live** As the QC, mark the learner Present and the Teacher Absent on a class whose month the Admin has already submitted: the sheet stays open with a message, and after closing it neither mark has changed.
- [ ] R5.14.7 **live** An assessment class (the first class of a new learner) that the Teacher never starts: after the class time, the parent and the learner get "Assessment class did not run" ("… A coordinator will book a new time with you."), the Coordinator gets "Book a new assessment time", once each. The parent's Account shows no new free makeup. As the Coordinator, the class card has no "Cancel by academy".

### R5.15 Dates and times in office and QC lists (R5-2, B-289, B-312, B-315, B-317)

- [ ] R5.15.1 Coordinator (nadia@rattil.demo) › QCs: each score circle has a small "score" under the number. Open Usman: each class row starts with the day ("Wed 23 Dec · 3:15 PM"), the learner's name is on the next line, no row has "Remind QC", and the top bar has "Remind Usman".
- [ ] R5.15.2 Coordinator › Classes at the largest text size: the four tiles read "Classes", "Live", "Late", "Done", each whole on one line (no "Classe/s").
- [ ] R5.15.3 Tap the clock icon: the menu says "Show first", then "Automatic", "Pakistan time first", "Family's time first". Choose "Pakistan time first": every card starts with "… PKT"; choose "Family's time first": cards start with the family's place ("UK", "Toronto"). Close and reopen the app: your choice is kept.
- [ ] R5.15.4 QC › Reports › Daily: every row reads "{Name} · Thu 24 Dec, 4:00 PM"; no row says "Today" or "Yesterday". "Write" is a small black pill with white text, no orange.
- [ ] R5.15.5 QC › Reports › Weekly at the largest text size: "Week of 21 Dec – 27 Dec" on its own line(s), never ending with one word alone; "Last week / This week" under it; "Write" is the same black pill and opens the report.
- [ ] R5.15.6 Admin (admin@rattil.demo) › Home: the tiles are whole on one line at the largest text size. (The "Late or missed" tile name is QA-R5-14.)

## Round 6: R6-4 alarm stop, short adhan, prayer times (Developer C, 27 Dec)

Needs a real Android phone (Android 14 or later if you have one; also a Xiaomi/Redmi, Oppo, Vivo, Infinix or Tecno if you can) and the demo APK. Write down the phone model and Android version.

### R6.4 Stop the alarm; the short adhan; exact city timings; Qibla

- [ ] R6.4.1 Prayer › Fajr alarm: "2. To stop the alarm" shows "Tap Stop" selected. Turn the alarm on without any photo: it turns on. If a line "The alarm cannot open over the lock screen" shows, tap Allow, switch on Rattil, come back: the line is gone.
- [ ] R6.4.2 Tap "Test the alarm (rings in 10 seconds)", lock the phone and wait. Expected: the screen turns on and the dark ringing screen shows over the lock screen with a white "Stop". Tap Stop: silence at once, then "Fajr at … · Pray now". Write down if the phone only showed a notification instead.
- [ ] R6.4.3 Test again, lock the phone, and this time pull down the notification (or look at the lock screen): "Fajr alarm · Tap Stop, or open Rattil." with a Stop button. Tap Stop: silence at once. Open Rattil: no ringing screen; the alarm page says "Last: Stopped from the notification".
- [ ] R6.4.4 Test again with Rattil swiped away from recent apps: it still rings, and Stop on the notification still stops it.
- [ ] R6.4.5 More options › Sound › Adhan ("The opening of the adhan, then a soft chime after 2 minutes"). Test the alarm and leave it ringing: only the opening of the adhan repeats, and after about 2 minutes the soft chime takes over. Stop works at any moment.
- [ ] R6.4.6 Choose "Take a wake-up photo": the alarm turns off until the photo is set and tested; set it, turn the alarm on, test: "I'm up" opens the camera; the photo stops it; after 3 tries or 2 minutes "Type this code instead" works. The notification has no Stop here; tapping it opens the ringing screen.
- [ ] R6.4.7 If the screen did not open over the lock screen (R6.4.2): tap "App settings" under "Alarm not showing on the lock screen?" and allow "Show on lock screen", "Display pop-up windows", "Autostart" and battery "No restrictions" (names differ by phone). Test again and note what changed.
- [ ] R6.4.8 Prayer › Adhan and reminders: set Maghrib to "Full adhan", tap "Send a test alert" (or wait for a prayer) with Rattil closed and the phone locked: the notification has a Stop button; tap it: the adhan stops at once. With Rattil open: the adhan plays once (not twice) and the banner's "Stop" silences it.
- [ ] R6.4.9 Prayer › Times with internet on: under the date, "From aladhan.com · …" (for Karachi "University of Islamic Sciences, Karachi"). Compare Fajr, Dhuhr, Asr, Maghrib and Isha with your local mosque's timetable for today and write the differences in minutes. Try Settings (the tune icon) › Calculation method and Asr Hanafi/Standard: the times change and the line still says aladhan.com.
- [ ] R6.4.10 Airplane mode on, close and reopen Rattil: the same times, still "From aladhan.com" (kept on the phone). Change to a city never opened before while offline: "Worked out on this phone", and the times are within a few minutes.
- [ ] R6.4.11 Prayer time settings: switch off "Use online timings": the line says "Worked out on this phone". Switch it on again with internet: "From aladhan.com" comes back.
- [ ] R6.4.12 Change › type a town not in the list (e.g. "Okara", "Chakwal", "Bury"): with the keyboard open, the search box is fully visible at the top of the sheet. Tap "Find "…" online": the town is chosen and its times show.
- [ ] R6.4.13 Change › "Use my location" indoors with Wi-Fi off: either the place is found (up to about 30 seconds) or a clear message says why, with "choose a city".
- [ ] R6.4.14 Qibla: "Starting…" shows for a moment, then the compass works. On a phone with no compass: after 5 seconds "No compass on this phone. Face …° clockwise from north". Choose another city: the bearing and distance change at once.
