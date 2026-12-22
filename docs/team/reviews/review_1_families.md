# Rattil review 1: Families (Parent + Learner)

Counts: P0 2 · P1 8 · P2 38 · P3 41

## Top 10

1. **P0** Fix the selected ChoiceChip label (black on black) in theme.dart. It hides the chosen class time in onboarding and the chosen gift amount in Donate. (onb, donate)
2. **P1** Add "Forgot password?" to parent sign in. (plogin)
3. **P1** Confirm before Cancel a class and Change time; show the makeup outcome and credits left. (preq)
4. **P1** Add "Add a learner" for existing families (the Admin module exists, the screen does not). (pacc)
5. **P1** Fix the PIN set-up copy: learners do have Messages with the Teacher and QC. (plv)
6. **P1** Link the terms and privacy policy in onboarding step 3. (onb)
7. **P1** Today: show real class status per card (Live / Starts in / Starts at) and only offer Join from 10 minutes before. (ptoday)
8. **P1** Demo: after onboarding, show the new family's "waiting for a team" state, not the Khan family. (onb)
9. **P2** Split Account into short sub-pages; name the Teacher and QC on each learner card and report. (pacc, prdetail)
10. **P2** Sync: the learner opening a report must not clear the parent's unread mark; Learner view bell should show only that child's notices. (plv)

## Sync between roles

| Action | Works | Gap | Sev |
|---|---|---|---|
| Parent cancels a class | Timetable and Today refresh. Message says a coordinator books a makeup. | Teacher/QC are not told on screen; the cancelled class and the makeup never appear for the parent. | P2 |
| Parent changes time | Today/Timetable refresh; message says Teacher and QC are told. | No confirmation, even for a team change. | P1 |
| Parent raises a complaint | Appears in Account with status chips; QC or Coordinator inbox gets it. | Routing of Billing complaints to the QC is questionable (owner question). | P2 |
| Learner marks homework done | Done chip on learner and on the parent's report; notice created. | In demo the notice goes to the learner herself. | P3 |
| Learner opens a report | Report shows. | Clears the parent's unread mark (reuses parent mode). | P2 |
| QC sends daily report | Parent sees it bold/unread; notice says "Reports tab". | Notice tap does not open the report. | P2 |
| Class starts (QC) | Learner card shows "Your class has started". | Parent Today card has no status; must tap Join to find out. | P1 |
| Today list over time | Pull to refresh works. | No auto refresh; times and Join state go stale. | P2 |

## 1. Welcome screen (Entry)

Code: `features/auth/role_picker_screen.dart`

Screenshots: shots/a_welcome.png, shots/s_welcome.png

### Logo and big word
- Works: Clean glass panel and black pill for the main choice. Matches Style A.
- Works: Arabic word uses Amiri Quran as required.
- **P2** The giant faint word RATTIL sits right behind the Arabic logo. The two overlap and the logo looks muddy, worst on the 360 px phone where RATTIL is cut at both edges.
  - Fix: Move the faint word up (Alignment(0,-0.75)) or lower its opacity to .35, so the Arabic logo sits on clean glass. Or put the Arabic logo in a small glass disc.

### Promise and trust
- Works: One clear line: "Live 1-on-1 Quran classes".
- **P2** A new family gets no reason to sign up: no price from, no free assessment class, no safeguarding promise, no countries served.
  - Fix: Add three short glass rows under the tagline: "First class is a free assessment" (owner to confirm it is free), "Female teachers for girls and women", "For families in the UK, Ireland, US and Canada".

### Entry buttons
- Works: Parent is the primary black pill. Learner is secondary. Good order.
- **P2** Staff and Admin buttons are as big as the family buttons. Families do not need them and may tap them by mistake.
  - Fix: Replace the Staff/Admin row with one small text link at the bottom: "Staff sign in" (opens a sheet with Staff and Admin).
- **P3** "Read Quran free" and "Explore Islam free" are two similar text links with no explanation.
  - Fix: Group them under a small label "Free for everyone" and give each a short subtitle ("Mushaf, adhkar and tasbeeh", "Prayer times, qibla and more").

## 2. Parent sign in and sign up (Parent)

Code: `features/auth/login_screen.dart, signup_screen.dart`

Screenshots: shots/a_parent_login.png, shots/a_parent_login_err.png, shots/a_signup.png, shots/a_signup_err.png

### Sign in form
- Works: Fields use the glass input style. Errors show in red under the fields.
- Works: Demo accounts are easy to try.
- **P1** There is no "Forgot password?" anywhere in the app (no reset code at all). A parent who forgets the password is locked out of billing, reports and class links.
  - Fix: Add a "Forgot password?" text button under the Password field. It asks for the email and calls Supabase resetPasswordForEmail. Copy: "We sent a link to reset your password. Check your email."
- **P3** Tapping Sign in with both fields empty says "Wrong email or password." That is not true.
  - Fix: Check the fields first: "Enter your email" and "Enter your password" under each field.
- **P3** No "show password" eye button.
  - Fix: Add a suffix eye icon to the Password field.

### Sign up
- Works: Short form, one clear button, plain helper text ("At least 8 characters").
- **P2** Sign up does not say what happens next (3 steps, nothing to pay now) or link the terms.
  - Fix: Add one line under the button: "Next: tell us about your learners. You pay nothing until your Teacher and QC are ready."

## 3. Onboarding (3 steps) and Add a learner (Parent)

Code: `features/parent/onboarding/*`

Screenshots: shots/a_onb1.png, shots/a_onb2.png, shots/a_lform1.png, shots/a_lform2.png, shots/a_lform_err.png, shots/a_lform_chip.png, shots/a_onb2_filled.png, shots/a_onb3.png

### Step 1: Your family
- Works: Warm greeting with the parent's name. Country cards with a clear tick. Phone is optional and the privacy line is reassuring.
- **P2** Time zone shows a raw code ("Time zone: UTC") and cannot be changed. A family on a VPN, a work laptop or travelling gets every class time wrong. Country and time zone are not checked against each other (UK with America/Toronto is accepted).
  - Fix: Show it in words ("Your time zone: London (GMT)") with a "Change" link to a short list of zones for the chosen country. Warn if the zone does not match the country.
- **P3** Country is not pre-selected from the phone's region.
  - Fix: Pre-select the country from the phone locale; keep the cards to change it.

### Step 2: Learners
- Works: Each learner is a glass card with a delete button. Monthly total updates live. Up-to limit is explained.
- **P3** The learner summary says "Female teacher" even when the whole team (Teacher and QC) is female.
  - Fix: Say "Female Teacher and QC" when both are female.

### Add a learner form
- Works: The female-team rule for girls 10+ and women is explained in plain words and nothing is pre-chosen. Good.
- Works: Validation messages are clear ("Pick a class time").
- **P0** The chosen class-time chip is unreadable: black text on a black chip ("5:00 PM" disappears). The same happens on every selected ChoiceChip in the app (Donate amounts too). Cause: the selected chip label is not turned white.
  - Fix: Fix once in theme.dart: give ChoiceChip a selected label colour of white (e.g. set chipTheme.secondaryLabelStyle and labelStyle with color white for WidgetState.selected, or wrap labels in a DefaultTextStyle). Add a golden test of a selected chip.
- **P2** Segmented buttons are inconsistent: "A child" and "30 minutes" show a tick; Male/Female do not.
  - Fix: Use showSelectedIcon: false everywhere (Style A uses a black fill, no tick).
- **P3** "Female team (recommended) · +£10 a month" wraps and leaves a lone "+" at the end of a line.
  - Fix: Put the price on its own subtitle line: title "Female team (recommended)", subtitle "Female Teacher and QC · £10 more a month".
- **P3** Recording price is written as "+5 GBP a month" while every other price is "£5".
  - Fix: Use the same money formatter as the rest of the form.

### Step 3: Review
- Works: Price per learner, total, and "You pay nothing now" are clear.
- **P1** The parent must tick "I agree to the terms and privacy policy" but there is no link to read them.
  - Fix: Make "terms" and "privacy policy" tappable links that open the documents. Store which version they opened.
- **P2** Copy conflicts: the learner form says "A coordinator confirms the time after you pay"; the review says a coordinator finds the team first and then you pay.
  - Fix: Use one sentence everywhere: "A coordinator finds your Teacher and QC and holds the time for you. Then you pay to start."
- **P2** The disabled "Save and send to a coordinator" button has very low contrast (about 1.5:1) and does not say why it is disabled.
  - Fix: Keep it enabled; on tap, scroll to the tick box and show "Please agree to the terms to continue."

### After submit (demo)
- **P1** In demo mode, a brand-new family ("Fatima Ali" with Zainab) lands on the Khan family's app: Aisha, Yusuf and Maryam with Join class buttons, and £244 billing. The "waiting for a team" journey cannot be shown.
  - Fix: In demo, after onboarding, sign in as the Rahman-style waiting family (or build a session from the draft) so Today shows "Waiting for a team" and Billing shows "Nothing to pay yet".

## 4. App frame: header and tab bar (both roles) (Parent + Learner)

Code: `shared/role_shell.dart`

Screenshots: shots/p_today.png, shots/s_p_today.png, shots/p_lv_home.png, shots/l_home.png

### Header icons
- Works: Quran, bell with badge, Learner view, Donate and Sign out are all one tap away.
- **P2** Five unlabelled icons in a row for parents. The child-face icon (Learner view) and hand-heart (Donate) are not obvious. On a 360 px phone they crowd the title.
  - Fix: Keep only Quran and the bell in the header. Move Learner view to a clear button on Today ("Open Aisha's screen"), Donate and Sign out into Account.
- **P2** Sign out is one tap with no confirmation, right next to Donate.
  - Fix: Ask "Sign out of Rattil?" with Cancel / Sign out, or move it into Account.

### Title
- **P2** The learner title "Assalamu alaikum, Aisha" is cut to "Assalamu alaik..." on every learner screen, so the child never sees their own name in the header.
  - Fix: Use a two-line header: small "Assalamu alaikum" over a large name, or move the greeting into the Home tab and keep the title short ("Aisha").

### Floating tab bar
- Works: Frosted glass pill with black active pill: exactly the Style A look.
- **P2** Unselected tab labels are 11 px grey (#6E6E73) over the darker bottom of the backdrop: about 3.0 to 3.5:1 contrast, below the 4.5:1 target.
  - Fix: Use ink at 70% (or #4A4A4F) for unselected labels and 12 px.
- **P3** The demo banner uses a row of height on every screen.
  - Fix: Fine for demo; make sure it never ships in a release build.

## 5. Parent: Today (Parent)

Code: `shared/today_classes_list.dart, shared/join_class.dart`

Screenshots: shots/p_today.png, shots/p_join_maryam.png

### Class cards
- Works: One card per child with a big black Join class pill. Easy to scan.
- **P1** Every card shows the same "Join class" button whether the class is live, in 5 minutes or 1 hour away. Tapping Maryam's class (1 hour away) says "will be started soon", which is not true.
  - Fix: Reuse the learner's NextClassCard status line on each card: "Live now · Join", "Starts in 8 min", "Starts at 10:10 PM". Show Join (black) only from 10 minutes before; otherwise an outlined "Remind me" or nothing. Dialog copy when early: "Maryam's class starts at 10:10 PM. Join opens 10 minutes before."
- **P2** The list does not refresh by itself. Left open, a card keeps old times and old states (we saw 9:00 PM here and 9:05 PM on Timetable for the same class).
  - Fix: Rebuild the list every minute (a periodic timer or a clock provider) and refresh on app resume.
- **P2** The child's name is regular weight and the time wraps onto a second line ("– 9:30 PM"). Timetable uses bold names.
  - Fix: Bold name (titleMedium), time on its own line "9:05 – 9:35 PM", course as a small chip.

### Missing content
- **P2** Today shows only classes. A parent's real "today" also needs: homework still to do, a new report, an unpaid bill, a reply to a complaint.
  - Fix: Add a short "For you today" glass card above the classes with up to 3 rows (new report, homework, billing). Each row opens the right screen.
- **P2** Empty state is plain text "No classes today".
  - Fix: Say "No classes today. Next: Monday 4:00 PM, Aisha." and add a link to Timetable.

## 6. Parent and Learner: Timetable (Parent + Learner)

Code: `shared/timetable_list.dart`

Screenshots: shots/p_timetable.png, shots/p_lv_timetable.png

### Week strip
- Works: Clear week strip with count dots, black selected day, and a "This week: 15 classes · 8h 45m" summary.
- **P3** Weekend days have no dot and look tappable but are empty.
  - Fix: Dim Saturday and Sunday (ink2) when they have no classes.

### Class cards
- Works: Live class has a black outline and a "Now" chip. Good hierarchy.
- **P2** "Assessment" chip is purple (Colors.purple). Style A is monochrome with muted status colours only.
  - Fix: Use the ink outline chip style for Assessment, or the muted warn colour.
- **P2** Cards cannot be tapped. From the timetable a parent cannot join, cancel that class or see its report.
  - Fix: Tap a card to open a sheet: Join (if open), Cancel this class (with the 12-hour rule shown), See report (if done).

## 7. Parent: Reports (Daily, Weekly, Assessment) (Parent)

Code: `shared/reports_list.dart`

Screenshots: shots/p_reports.png, shots/p_reports_weekly.png, shots/p_reports_assess.png, shots/s_p_reports.png

### Tabs
- Works: Daily / Weekly / Assessment segmented control is clear and on-style.
- **P2** In demo, Weekly and Assessment are always empty for the parent (no sent sample reports), even though Maryam has an assessment today. These screens cannot be reviewed or shown to customers.
  - Fix: Add one sent weekly report per child and one sent assessment for Maryam to the demo data.

### Daily list
- Works: Unread reports are bold with an envelope icon. Stars at the right. Pull to refresh works.
- **P2** Three children's reports are mixed in one long list. A parent looking for Yusuf must scan every row.
  - Fix: Add child filter chips at the top: All · Aisha · Yusuf · Maryam (ink chips, white text when selected).
- **P3** Only one star score is shown and it is not labelled (it is Recitation).
  - Fix: Show "★ 4" with a tooltip, or three tiny scores R/T/F.

### Empty states
- Works: Messages explain what will arrive and when.
- **P3** Empty state is plain text at the top left.
  - Fix: Centre it with an icon and one line, e.g. "Weekly summaries arrive every Sunday." (owner to confirm the day).

## 8. Class report detail and PDF (Parent + Learner)

Code: `shared/reports_list.dart (ReportDetailScreen), shared/report_pdf.dart`

Screenshots: shots/p_report_detail.png, shots/l_lesson_detail.png, shots/p_daily_pdf.png

### Report body
- Works: Plain headings, big readable text, stars with words (Good, Excellent). Homework done state shows who marked it and when.
- **P2** The page is text straight on the backdrop. No glass cards, so it looks unfinished next to other screens.
  - Fix: Group into 3 glass cards: Attendance, How it went, Lesson and homework. Put "From the QC" in its own card.
- **P2** The app never says who taught the class. The PDF does ("Teacher: Ustadha Amina", "Prepared by Sana (QC)").
  - Fix: Show "Teacher: Ustadha Amina · QC: Sana" under the date.
- **P2** There is no way to ask about a report.
  - Fix: Add an outlined "Ask about this report" button that opens the child's chat with the report date pre-filled.
- **P3** "Recitation" here but "Reading" on the learner Home and Progress.
  - Fix: Pick one word. "Reading" is plainer for children; use it everywhere, including the PDF.

### Share PDF
- Works: One A4 page, clean table, Arabic letters render (with network fonts).
- **P3** The PDF uses the old dark-green brand colour, not Style A ink.
  - Fix: Use near-black ink (#1D1D1F) headings and a thin grey rule.
- **P2** The PDF downloads Noto fonts from the internet each time. Offline, Arabic in "To revise" falls back to a font without Arabic.
  - Fix: Bundle Noto Sans and Noto Naskh (or Amiri) as assets and load them with rootBundle.

## 9. Parent and Learner: Messages (Parent + Learner)

Code: `shared/chat_screens.dart`

Screenshots: shots/p_messages.png, shots/p_chat_aisha.png, shots/p_chat_maryam.png, shots/l_messages.png, shots/l_chat.png

### Inbox
- Works: One thread per child, unread badge, last message preview. The learner inbox explains "Your parent can see these messages too". Very good.
- **P3** Parent inbox has no line saying who is in each thread.
  - Fix: Add the same helper line for parents: "Each chat is with your child's Teacher and QC."

### Chat
- Works: Glass bubbles, sender name and role ("Sana (QC)"), time.
- **P3** The chat header shows only the child's name.
  - Fix: Subtitle: "Ustadha Amina (Teacher) · Sana (QC)".
- **P3** Time formats differ: chat says "1:12 AM", notifications say "01:12".
  - Fix: Use 12-hour time everywhere for these countries' families, or follow the phone setting.

## 10. Parent: Account (Parent)

Code: `features/parent/account_screen.dart`

Screenshots: shots/p_account.png, shots/p_account_s2.png, shots/p_account_b2.png, shots/p_account_b5.png

### Page length
- Works: Everything is in one place and each block is a tidy glass card.
- **P2** Account is about 8 phone screens long: billing, notices, three learner cards with 4 buttons each, complaints, donate, scholars, consents and privacy. Key actions are hard to find.
  - Fix: Make Account a short menu of glass rows: Billing and invoices · Learners · Requests and complaints · Notices · Privacy and consents · Donate · Sign out. Each opens its own page.

### Billing card
- Works: Clear status line, per-learner lines with sibling discount, bold family total, Stripe reassurance.
- **P3** "Recording: coming soon, not charged" is confusing for a parent who does not remember asking.
  - Fix: "You asked for class recordings. They are not ready yet, so you are not charged."

### Learners
- Works: Each child shows course and class time, with Change time (2 left), Cancel a class, Raise a complaint and login set-up.
- **P1** There is no way to add another learner after onboarding. The Admin has an "Add a learner" module (parent_add_learner) but no screen uses it.
  - Fix: Add an outlined "Add a learner" button under the learner cards (behind parent_add_learner) that opens the same Add a learner form and the price review.
- **P2** The team is never named. Parents cannot see who teaches their child.
  - Fix: Add "Teacher: Ustadha Amina · QC: Sana" to each learner card.
- **P3** Course label differs: "Nazra (reading)" here, "Nazra" on Today and Reports.
  - Fix: Use one label everywhere.
- **P3** Four stacked outlined pills per child make the card very tall.
  - Fix: Put Change time / Cancel a class / Complaint in a single "Manage" menu or a row of three icon+label buttons.

### Complaints list
- Works: Status chips (New, Escalated) and dates are clear.
- **P3** Only the latest 5 are shown and there is no "See all".
  - Fix: Add "See all complaints" when there are more than 5.

### Consents and privacy
- Works: Every consent shows the date and policy version, with Withdraw. Delete account is red and needs DELETE typed.
- **P2** "Copy my data" puts the whole family's personal data (JSON) on the clipboard. Any app can read the clipboard. It is also hard for a parent to use.
  - Fix: Replace with "Download my data": save or share a file (JSON or PDF) through the share sheet. Owner to confirm the format.
- **P3** "policy 2026-12-01" is a raw code.
  - Fix: Write "Privacy policy of 1 December 2026" and make it a link.
- **P3** No profile editing: name, email, phone and time zone cannot be changed.
  - Fix: Add "Your details" at the top of Account with Edit.

## 11. Requests: change time, cancel a class, complaint (Parent)

Code: `features/parent/account_screen.dart, shared/complaints_screen.dart`

Screenshots: shots/p_change_time.png, shots/p_cancel_class.png, shots/p_cancel_class_done.png, shots/p_complaint.png, shots/p_complaint_detail.png

### Change time
- Works: Sheet lists free times with "Same teacher and QC" or "A different teacher and QC". The 2-a-month limit is on the button.
- **P1** Tapping a time changes it at once. There is no confirmation, even when it moves the child to a different Teacher and QC.
  - Fix: Show a confirm dialog: "Move Aisha to weekdays at 7:00 PM? This is a different Teacher and QC. You have 1 change left this month." with Cancel / Change time.

### Cancel a class
- Works: The 12-hour makeup rule is stated at the top of the sheet.
- **P1** One tap on a date cancels the class. No confirmation, no reason, no undo.
  - Fix: Confirm with the date and outcome: "Cancel Aisha's class on Wed 23 Dec, 4:00 PM? You will get a makeup class (1 of 2 this month left)." Add an optional reason field.
- **P2** The list does not show which dates still earn a makeup (12+ hours) and which would count as taken. Makeup credits left are not shown anywhere.
  - Fix: Mark dates under 12 hours with a small "Counts as taken" label. Show "Makeup classes left this month: 2" in the sheet header and on the learner card.
- **P2** After cancelling, the parent cannot see the cancelled class or the booked makeup anywhere.
  - Fix: Show cancelled classes greyed out in Timetable with "Cancelled · makeup pending" and the makeup when booked.

### Complaint
- Works: Clear categories. The success message says who replies and in what time (48 hours).
- **P2** Question for owner: "Billing" and "Something else" complaints go first to the team's QC, who cannot fix billing. A complaint about the Teacher also goes to the QC, who is the Teacher's team partner.
  - Fix: Owner to decide routing. Suggestion: Billing goes straight to the office/Admin; Teacher complaints to a Coordinator.
- **P3** The text dialog is the generic one ("What went wrong?"). No way to attach a class date.
  - Fix: Add an optional "Which class?" date picker.

### Complaint detail
- Works: Timeline with who and when.
- **P3** Large empty page; the timeline is plain text.
  - Fix: Use a vertical line with dots and status chips; show "Due by" so the parent knows when to expect a reply.

## 12. Billing: manage card, cancel subscription, notices (Parent)

Code: `features/parent/billing_screens.dart`

Screenshots: shots/p_manage_card.png, shots/p_cancel_sub.png, shots/p_notice.png

### Cancel subscription
- Works: Says plainly when classes end and that there are no more charges. Reasons are optional chips.
- **P2** The whole family is cancelled at once. There is no way to stop one child or pause for Ramadan or holidays.
  - Fix: Question for owner: allow "Stop one learner" and "Pause for up to 4 weeks"? If yes, offer them above the cancel button.
- **P3** Big red filled button and no "Keep my subscription" button next to it.
  - Fix: Add a black "Keep my classes" pill first, and make the cancel a red outlined button.

### Notices
- Works: Each notice can be saved as a PDF. Good for record keeping.
- **P3** The notice sheet shows "1:14 AM" (time of creation), which looks odd to a parent.
  - Fix: Show the date only.

## 13. Parent: Learner view and learner login set-up (Parent)

Code: `features/parent/parent_home_screen.dart, account_screen.dart`

Screenshots: shots/p_learner_pick.png, shots/p_lv_home.png, shots/p_setup_login.png

### Choose a learner
- Works: Simple sheet: "Who is learning now?" with each child.
- **P3** Plain list on the sheet. No course or next class.
  - Fix: Subtitle each child with "Noorani Qaida · next class 4:00 PM".

### Learner view
- Works: Opens the child's own app with a clear "Parent" button to come back. Donate is hidden. Good.
- **P2** The bell in Learner view shows the parent's notices (billing, other children's classes).
  - Fix: Filter the notices to that child in Learner view, or hide the bell there.
- **P2** Sync: when the child opens a report from "All my lessons and reports", the parent's unread mark is cleared (the screen reuses the parent mode, which calls markRead).
  - Fix: Pass forParent: false (or a new forLearner flag) from the learner screens so only the parent's own opening marks a report as read.

### Set up login (PIN)
- Works: Explains that the child signs in with "I am a Learner", a username and the PIN.
- **P1** The dialog says the child sees "no billing or messages", but the learner app has a Messages tab where the child chats with the Teacher and QC. Parents are told something untrue about who can talk to their child.
  - Fix: Copy: "Aisha sees only her classes, homework, lessons and her chat with her Teacher and QC. You see that chat too. No billing."
- **P2** The PIN box is a multi-line text field, not hidden and without a number keyboard.
  - Fix: Single line, obscureText, number keyboard, max 12 digits, and show the username that will be created before saving.

## 14. Notifications (Parent + Learner)

Code: `shared/notifications_screen.dart, data/notifications_repository.dart`

Screenshots: shots/p_notifications.png, shots/l_notifs.png

### List
- Works: Icons by type, unread in bold, Mark all read.
- **P2** Tapping a notice only marks it read. It does not open the report, the class or the bill.
  - Fix: Tap opens the target: report detail, Today, Billing or the chat.
- **P3** 24-hour times ("21:11", "Class at 21:27") while the rest of the app uses 12-hour.
  - Fix: Use DateFormat.jm() for the title and the time.
- **P2** Demo data: the learner (Aisha) sees Yusuf's class reminder, the family payment notice, and a note telling her to open the "Reports tab" that learners do not have. The demo report notice says "Surah Al-Mulk" for Aisha, who is on Noorani Qaida.
  - Fix: Give learners their own demo notices (their class, homework, chat) and make demo notice text match the demo lessons.

## 15. Donate (Parent)

Code: `features/donations/donate_screen.dart`

Screenshots: shots/p_donate.png

### Causes
- Works: Glass cards with a progress bar for Sponsor a learner.
- **P3** No cause is pre-selected, so the main button reads "Choose a cause" and is disabled.
  - Fix: Pre-select General Sadaqah, or keep the button enabled and scroll to the causes on tap.

### Amount
- Works: Preset amounts and Other, One-off / Monthly, anonymous switch, message field.
- **P0** The selected amount ("£10.00") is black on black and cannot be read. Same theme bug as the class-time chips.
  - Fix: Fix the ChoiceChip selected label colour in theme.dart (see onboarding).
- **P3** On a 360 px phone the Give button is below the fold.
  - Fix: Make the Give button sticky at the bottom.

### Tax note
- **P3** "Gifts are not tax deductible" for a UK family may conflict with any Gift Aid plan.
  - Fix: Question for owner: is the academy a registered charity? If yes, add Gift Aid; if no, keep the line.

## 16. Learner: Home (Learner)

Code: `features/learner/learner_tabs.dart`

Screenshots: shots/l_home.png, shots/l_home2.png, shots/l_hw_done.png, shots/l_join.png

### Next class card
- Works: Big time, clear status ("Waiting for your QC to start the class"), one Join button. The best class card in the app.
- **P3** Status text wraps to two lines and pushes the time down.
  - Fix: Shorter: "Waiting for your QC" with "to start the class" in the small line.

### My homework
- Works: Large "I've done it" button, then a green done chip with Undo and a kind message ("Well done! Your Teacher and QC can see it.").
- **P3** It always shows the newest homework, even when it is already done.
  - Fix: After done, show the next undone homework, or "All homework done" with a star.

### Last class
- Works: Shows the lesson, QC note and stars.
- **P3** Stars are small (16 px) and on one wrapped line.
  - Fix: Three rows with 20 px stars, like the report.

### This month
- Works: Motivating: "13 of 14 classes · 5 in a row".

## 17. Learner: Homework (Learner)

Code: `features/learner/learner_tabs.dart (HomeworkList)`

Screenshots: shots/l_homework.png, shots/s_l_homework.png

### List
- Works: Counter at the top, newest first, one button per item.
- **P2** Every old homework (22 items, back to 4 weeks ago) keeps an "I've done it" button. A child sees "0 of 22 done" and a wall of black buttons. It feels like a debt list.
  - Fix: Show only this week as actionable. Group older ones under "Earlier" (collapsed), without buttons. Counter: "This week: 1 of 5 done".
- **P3** Every item reads "Read the page twice" with no page number.
  - Fix: Demo text: include the page ("Read page 43 twice").

## 18. Learner: Progress and All my lessons (Learner)

Code: `features/learner/learner_tabs.dart (LearnerProgressTab)`

Screenshots: shots/l_progress.png, shots/l_lessons.png

### My Quran journey
- Works: Shows the path Noorani Qaida → Nazra → Tajweed → Hifz, the level and where the child is up to.
- **P3** The steps use radio-button icons in green, so they look like a form to fill in.
  - Fix: Use a vertical stepper: filled black dot for done, ring for now, faint dot for later, with a thin line between.

### My stars
- Works: Average of the last 10 classes with numbers.
- **P3** "Reading 4.0 ★★★★☆" uses decimals a child may not read.
  - Fix: Show stars only, plus a word ("Good").

### Lessons list
- Works: Opens the full report list with Daily/Weekly/Assessment.
- **P3** Demo lessons jump around (Lesson 7 page 14, then Lesson 6 page 43, then Lesson 5 page 42).
  - Fix: Make demo lessons go forward in order so progress makes sense.

## 19. Learner sign in (Learner)

Code: `features/auth/login_screen.dart`

Screenshots: shots/l_login.png

### Form
- Works: Username and PIN labels, number keyboard for PIN. With a server, it says "Ask your parent for your username and PIN".
- **P3** Inputs and buttons are adult-sized and text-heavy for a 6-year-old.
  - Fix: Bigger PIN boxes (one box per digit) and a friendly line: "Your parent can find your PIN in their Account."

## 20. Read Quran shortcut (from these roles) (Parent + Learner)

Code: `features/reader/*`

Screenshots: shots/p_read_shortcut.png, shots/l_read_adhkar.png, shots/l_read_tasbeeh.png

### Quran list
- Works: Arabic names in Amiri, English meaning, ayah count. Search box.
- **P3** Two rows of six small controls (Surahs/Juz, Bookmarks, About the text, Search, Pages, Notes) above the list.
  - Fix: Keep Surahs/Juz and the search field; move the rest into a "More" menu.

### Adhkar
- Works: Morning and Evening open with counts.
- **P2** Four of six groups show "Content pending review" to families.
  - Fix: Hide groups that are not reviewed yet. Show them only to Admin/Scholar.

### Tab bar
- **P3** The reader's bottom bar is a flat bar, not the floating glass pill used everywhere else.
  - Fix: Reuse the RoleShell glass pill.

## Questions for the owner

- Should Billing complaints go to the team's QC first, or straight to the office/Admin? Should Teacher complaints skip the QC (the Teacher's partner)?
- Can a family stop one learner, or pause for a holiday, instead of cancelling the whole family?
- Is the first (assessment) class free? If yes, say it on the welcome screen.
- Which day do weekly summaries arrive? The empty state could say it.
- Is the academy a registered charity (Gift Aid for UK donors)?
- "Copy my data": which format should the download be (JSON file, PDF, or both)?
