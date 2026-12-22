# Rattil review 2 · Teacher and QC

Demo at http://localhost:8090, 390×844 and 360×740, time zone Asia/Karachi, 23 Dec 2026 ~2:10 AM PKT.

**Counts:** P0 1 · P1 12 · P2 62 · P3 15 · total 90

## Top 10

1. **X1** · "Today" splits the night shift at midnight: classes, remarks and reports due vanish at 00:00 PKT. *Fix:* Make Today = this shift (noon to noon PKT) with a "Still to do" group.
2. **DR1** · Daily report can be sent before class ends, with no Teacher log and no ratings. *Fix:* Send only after the class; warn if remarks are missing; require ratings.
3. **Q1** · QC cannot see if the Teacher accepted or joined; the Teacher is told the QC can. *Fix:* Teacher and learner status dots on every QC card; warn on Start class.
4. **A1** · Teacher "Late" is suggested at 5 min; the rules say 10 min (Absent at 20). Payroll uses it. *Fix:* Use the rule values (Admin setting) and show the minutes.
5. **X3** · Teacher status chips are cut off ("Waitin…", "Acc…") at 390 and 360 px. *Fix:* Own line for the chip; short labels.
6. **SC1** · Starting ~10 classes a night means 10 new Meets and 10 pastes. *Fix:* "Start with Team room" as the first button; attach to all tonight's classes.
7. **T1** · A running class still needs Accept before Join (three steps at start time). *Fix:* Join accepts automatically; Accept only for classes far ahead.
8. **X2** · No family local time or country anywhere for staff. *Fix:* "2:05 AM · 9:05 PM Toronto" under every class time and in chat.
9. **Q2 / T2** · Late starts do not escalate, and a waiting Teacher cannot nudge the QC. *Fix:* "Late start" state at +3 min, Coordinator alert at +5; "Remind QC" for the Teacher.
10. **N1** · Teacher gets family notices ("Payment received", "Reports tab"). *Fix:* Role-specific notifications with deep links.

## Questions for the owner

- Is there a deadline for Teachers to accept classes (for example, by shift start)? What happens if they do not? (T1)
- Who scores the placement assessment: the Teacher (as docs/03 says) or the QC (as the app does)? (AS1)
- Are staff paid in PKR or USD? Should Pay show both? (P1)
- Which day are weekly reports due: Friday, or the end of a Monday–Sunday week? (Q9)
- Should Teachers and QCs see the Donate button? (X9)
- What does "Excused" mean for a Teacher's pay? (A4)
- Do Pakistani staff prefer 12-hour or 24-hour times? (X7)
- Are staff passwords reset by email or only by the Admin? (L1)
- Should Remarks use a course-aware picker (Qaida lesson, surah and ayah) instead of free text? (R5)

## X · Across both roles

Screenshots: shots/t_today_1.png, shots/q_360_today.png

**What works**

- Style A is applied consistently: frosted white cards, near-black pill buttons, Inter, black selected tab pill.
- Every screen gives one clear primary action (Accept, Join class, Start class, Send report).
- Business copy is plain English and explains who sees what ("Your QC sees which classes you have accepted").

| Id | Sev | Section | Problem | Suggestion |
|---|---|---|---|---|
| X1 | P0 | Day boundary | "Today" is the phone's calendar day (classes_repository.today(): local midnight to midnight). The night shift in the business rules runs 21:00–04:15 Pakistan time, so at 00:00 every class from 21:00–23:59 vanishes from Teacher Today and QC Today: unwritten remarks, "Reports due", the stats and Up next all reset mid-shift. The Timetable also splits one shift across two days. | Make Today mean "this shift": classes from 12:00 noon PKT to 11:59 the next day (or shift start − 3 h to shift end + 3 h). Title: "Tonight · Tue 22 → Wed 23 Dec". Add a "Still to do" group that carries any class from the last 24 h with remarks, attendance or a report missing. Test with the clock at 23:50 and 00:30 PKT. |
| X2 | P1 | Time zones | Staff only ever see Pakistan time. Nothing shows the family's local time or country, although classes are stored with the learner's home time zone. Staff message families ("see you at 5") and work through clock-change weeks. | Under each class time add the family time in small text: "2:05 AM · 9:05 PM Toronto" (or "UK", "IE", "US-ET", "CA"). Add the zone to ClassItem from the enrolment. In chat, show "It is 9:14 PM for the family". |
| X3 | P1 | Status chips | Teacher card status chips are cut off at 390 px and 360 px: "Waitin…", "Waiting…", "Accept…" (that is "Accepted"), "Acc…". The class state is the most important fact on the card and it cannot be read. | Put the chip on its own line under the time, or remove Flexible+ellipsis and let the row wrap. Use short labels: "To accept", "Accepted", "Waiting for QC", "Join now", "In class", "Remarks due", "Done". |
| X4 | P2 | Style A colours | Several surfaces leave Style A: mint fill on the "classes to accept" banner and the Meet "Admit only…" notice (tertiaryContainer), purple "Assessment" chip, blue/purple course stripes in Timetable, green "With QC" chip, grey "Up next" card that looks disabled. | Keep cards white glass with ink text. Show status with an icon + word in ink, and use only good/warn/bad as small dots or text colour. Replace the mint banner with a glass card with an ink outline. |
| X5 | P2 | Typography | Body text uses Material 3 default tracking (+0.25 to +0.5), so Inter reads loose and wide ("Accept your classes, join…"), unlike the tight Style A mock-up. | In theme.dart set letterSpacing 0 (or −0.1) for bodyLarge, bodyMedium, bodySmall, labelLarge, labelMedium. |
| X6 | P2 | Page gutters | Headings sit at 12–16 px from the edge but cards sit at 24 px (list padding 12 + card margin 12). The Team "Every class" rows use yet another width. Edges do not line up. | One page gutter of 16 px; set card horizontal margin to 0 inside padded lists. |
| X7 | P2 | Time format | Times appear as "2:05 AM", "02:30" and "23 Dec, 02:14" in the same session. | Pick one format for staff (12-hour "2:30 AM" matches the rest) and use it in notifications too. Question for the owner: do Pakistani staff prefer 24-hour? |
| X8 | P2 | App bar | Sign out is a single icon next to Donate with no confirmation; one stray tap at 2 AM logs the Teacher out mid-class. The title only says "Teacher" or "QC". | Replace Sign out with an avatar menu: name, team, My pay, Settings, Sign out (with confirm). Title: "Ustadha Amina · Team Amina". |
| X9 | P3 | Donate for staff | The Donate heart sits in the staff app bar. | Question for the owner: should Teachers and QCs see Donate? If not, hide it for staff roles to free space. |
| X10 | P2 | Live sync | Nothing updates by itself between roles: the Teacher must tap "Check again" until the QC starts the class; the QC must pull to refresh to see joins and remarks. Only a 30-second repaint timer runs. | Subscribe to class_links, check_ins and class reports with Supabase Realtime (or poll every 15 s while a class is live). Show "Updated 2:14 AM" in the header. |
| X11 | P2 | Error states | Errors print raw exceptions: "Could not load classes: $e", "Could not save: $e". | Use AsyncView everywhere: "Could not load your classes. Check your internet." + Retry. |
| X12 | P2 | QC tab bar | Six tabs force 9.5 px labels ("Complaints", "Messages") — below the 11 px minimum and hard to tap correctly. | Five tabs: Today, Timetable, Reports, Team, Inbox (Messages + Complaints with two segments). |

## L · Staff sign in (/#/login/staff)

Screenshots: shots/login_staff.png

**What works**

- Clear title, large fields, black Sign in pill, autofill hints for email and password.

| Id | Sev | Section | Problem | Suggestion |
|---|---|---|---|---|
| L1 | P2 | Form | No "Forgot password?" link for staff. | Add "Forgot password?" under the button: sends a reset email, or says "Ask your Admin to reset it" if staff accounts are admin-managed (question for the owner). |
| L2 | P2 | Password field | No show/hide eye; staff type mixed-case passwords on phones late at night. | Add a visibility toggle to the password field. |
| L3 | P3 | Branding | No Rattil mark; the page looks like a test form. Demo account cards are indented further than the fields. | Add the wordmark and a small "Staff" chip; align demo cards to the field edges (demo only). |

## T · Teacher · Today

Screenshots: shots/t_today_1.png, shots/t_today_3.png, shots/t_accept_one.png, shots/t_360_after_accept.png

**What works**

- Accept all saves many taps on a 10-class night.
- Each card shows the whole path: Accepted, You joined, Learner joined, Remarks written, QC marked you.
- Join and Remarks are big, full-width pills.

| Id | Sev | Section | Problem | Suggestion |
|---|---|---|---|---|
| T1 | P1 | Class card | A class that is already running still shows "Accept" as its main button; the Teacher must Accept, then Join, then read a "Please wait" dialog. At the start of class this is three steps. | Accepting should happen automatically on Join class (and on Accept all at shift start). Show the Accept button only for classes more than 30 min away. Question for the owner: is there an accept deadline (e.g. by shift start)? |
| T2 | P1 | Waiting state | When the QC has not started the class, the Teacher has no action: no "Tell the QC", no auto-check. The class can sit unstarted while both wait. | From start time, show "Remind QC" on the card (sends a push to the QC: "Ustadha Amina is waiting for Aisha's class"). Auto-open the meeting when the QC starts it. |
| T3 | P2 | Accept banner | Mint card; the title "3 classes to accept" wraps over two lines and the explainer over three, squeezed next to the button. | Glass card: one-line title "3 classes to accept", full-width "Accept all 3" below, explainer as small text or removed. |
| T4 | P2 | Stats row | Three tiles (Classes / Accepted / Remarks done) are passive and push the classes down. | Replace with a hero like the QC's Up next: "Next: Yusuf in 8 min · Join". Make "Remarks due 2" tappable. |
| T5 | P2 | Step row | "You joined", "Learner joined" etc. are 12 px in outline colour (25 % black) on glass: well under 4.5:1 contrast. | Use ink2 (#6E6E73) at 13 px for not-done steps; keep green for done. |
| T6 | P2 | Remarks button | Remarks can be written before the class starts; after saving, "Edit remarks" is clipped to "Edit". | Show Remarks from the class start; label "Edit remarks" without the icon so it fits. |
| T7 | P2 | Learner absent | No help when the learner has not joined after a few minutes. | After 5 min with no learner join, show "Aisha hasn't joined · Message family" with a ready message: "Assalamu alaikum, we are waiting for Aisha in class." |
| T8 | P2 | Prayer breaks | The rules block a 15-min break for Isha and Fajr inside the shift, but Today does not show it. | Add a slim row in the list: "Fajr break 4:00–4:15 AM". |
| T9 | P3 | Intro line | "Accept your classes, join when the QC starts them…" shows every day. | Show once as a dismissible tip. |

## J · Teacher · Join class dialog

Screenshots: shots/t_join_wait.png

**What works**

- Explains what is happening and offers "Check again".

| Id | Sev | Section | Problem | Suggestion |
|---|---|---|---|---|
| J1 | P2 | Dialog | A dead end: the Teacher must keep tapping Check again. | Copy: "Sana hasn't started Aisha's class yet. We'll open it as soon as she does." Buttons: "Remind Sana", "Close". Poll every 10 s and open Meet automatically. |

## R · Teacher · Class remarks

Screenshots: shots/t_remarks_empty_err.png, shots/t_remarks_saved.png

**What works**

- Short form; required "Lesson or surah"; explains that the family sees the remarks as "From the Teacher".

| Id | Sev | Section | Problem | Suggestion |
|---|---|---|---|---|
| R1 | P1 | Form | Every class starts from a blank form. The Teacher has to remember where the learner stopped last time. | Show "Last time: Lesson 7, to page 15 · Homework: read page 15 twice" at the top; prefill From with the last To; offer quick homework chips ("Revise this page", "Read twice", "Learn next ayahs"). |
| R2 | P2 | Validation | "Write what was taught" appears at the bottom, far from the field. | Use errorText on the "Lesson or surah" field and scroll to it. |
| R3 | P2 | Labels | "From" / "To" are vague; hints show only when focused. | Labels "From (page or ayah)" and "To (page or ayah)". |
| R4 | P2 | Drafts | Leaving the page loses everything typed. | Autosave a local draft per class. |
| R5 | P2 | Progress data | Free text makes progress messy (demo shows "Lesson 7, page 40 to 41" and "Lesson 7, page 14 to 15"). | Course-aware picker: Qaida lesson number, or surah + ayah range, with free text as a fallback. Question for the owner. |
| R6 | P3 | Save button | Save is not pinned; with the keyboard open it scrolls away. | Pin Save to the bottom (bottomNavigationBar with SafeArea). |

## TT · Teacher and QC · Timetable

Screenshots: shots/t_tab_Timetable.png

**What works**

- Clear week strip with class counts, week total "15 classes · 8h 45m", "Now" chip.

| Id | Sev | Section | Problem | Suggestion |
|---|---|---|---|---|
| TT1 | P2 | Class rows | Rows are not tappable and the time is shown twice (left column and inside the card). | Tap opens the class actions (Join / Remarks for Teacher, Start / Attendance for QC). Use the space inside the card for the family time instead. |
| TT2 | P2 | Colours | Course stripes are almost invisible; the purple "Assessment" chip is off-style. | Ink outline chip "Assessment"; drop course colours or show the course as text only. |
| TT3 | P2 | Night shift | A shift that crosses midnight is split across two days (see X1). | Group by shift, or show 00:00–04:15 classes under the previous evening with "after midnight". |

## S · Teacher · Students and student detail

Screenshots: shots/t_tab_Students.png, shots/t_student_aisha.png

**What works**

- Each learner shows course, level, last lesson and homework; detail lists every class with homework and sent reports.

| Id | Sev | Section | Problem | Suggestion |
|---|---|---|---|---|
| S1 | P2 | List card | No next class time, family country or age. | Add "Next: Thu 9:00 PM (4:00 PM London)". |
| S2 | P2 | Detail list | Today's class (not yet held) and 21–22 Dec show "No lesson logged" with no action. | Hide future and running classes; for past ones show "Remarks missing · Write now". |
| S3 | P2 | Marks | Raw values "present", "late", "absent" in lower case. | Use attendanceMarks labels: Present, Late, Absent. |
| S4 | P2 | Header card | No parent name, starting point from the QC assessment, or goal. | Show placement (course, level, starting point) from the assessment, so the QC's work reaches the Teacher. |
| S5 | P3 | Demo data | Lessons go 7, 5, 7, 6, 5 — the learner looks like she goes backwards. | Make sample lessons rise over time. |
| S6 | P3 | Scale | No search or sort for up to 10 learners. | Sort by next class; search when more than 8. |

## M · Teacher and QC · Messages

Screenshots: shots/t_tab_Messages.png, shots/t_chat_aisha.png

**What works**

- One shared chat per learner; contact details are stripped; unread badge.

| Id | Sev | Section | Problem | Suggestion |
|---|---|---|---|---|
| M1 | P2 | Inbox | The rules paragraph is always on top. | Dismissible tip; show it once. |
| M2 | P2 | Chat header | Title is only "Aisha": who is in the chat? What time is it for the family? | Subtitle "Family · Aisha · Sana (QC) · 9:14 PM in London". |
| M3 | P3 | Speed | No quick replies. | Templates: "Class is starting, please join", "Running 5 minutes late", "Please revise page …". |

## P · Teacher · Pay (and QC My pay)

Screenshots: shots/t_tab_Pay.png

**What works**

- Explains clearly that a learner no-show never reduces pay.

| Id | Sev | Section | Problem | Suggestion |
|---|---|---|---|---|
| P1 | P2 | Currency | payCurrency is hard-coded to USD ($250.00) for staff in Pakistan. | Question for the owner: pay in PKR or USD? Show the currency the staff are paid in. |
| P2 | P2 | Copy | "1 absences", "1 makeups". | Pluralise: "1 absence", "1 makeup". |
| P3 | P2 | Payslip | No breakdown, payment date or paid status; card not tappable. | Tap opens a payslip: rate × classes, deductions with dates, bonus, "Paid on 5 Dec", PDF. |
| P4 | P3 | Demo data | November payslip says 90 classes; the QC's November sheet says 18. | Align sample data. |

## N · Notifications

Screenshots: shots/t_notifications.png

**What works**

- Unread in bold, "Mark all read".

| Id | Sev | Section | Problem | Suggestion |
|---|---|---|---|---|
| N1 | P1 | Content | The Teacher sees family notices: "Payment received · Classes continue as normal" and "Read the report in the Reports tab" (Teachers have no Reports tab). | Role-specific notices; demo list per role. Teacher: "Accept tonight's 3 classes", "QC started Aisha's class – Join", "Remarks due for Yusuf". |
| N2 | P2 | Tap | Tapping only marks as read. | Deep link: class reminder → class card; report → report; complaint → complaint. |
| N3 | P2 | Accuracy | "Class at 02:30 – Yusuf's class starts in 15 minutes" while Today shows Yusuf at 2:15. | Build the demo notice from the real demo class. |

## Q · QC · Today

Screenshots: shots/q_today_1.png, shots/q_today_2.png, shots/q_360_today.png, shots/q_after_att.png

**What works**

- "Up next" with one big Start class button is excellent for speed.
- Stage chip + coloured edge per class; Attendance, Report and Message one tap away.

| Id | Sev | Section | Problem | Suggestion |
|---|---|---|---|---|
| Q1 | P1 | Class card | The QC cannot see if the Teacher accepted or joined — only inside the Attendance sheet. The Teacher is told "Your QC sees which classes you have accepted". | Show two dots on each card: "Teacher ✓ accepted · joined 2:06" and "Learner joined 2:07". On Start class warn "Ustadha Amina has not accepted this class" (backlog B-038). |
| Q2 | P1 | Late start | A class past its start time still says "Start now"; nothing escalates. The rules say a cover QC joins after 5 minutes. | At +3 min show "Late start · 3 min" in the bad colour and send a Coordinator alert at +5 min. |
| Q3 | P2 | Filter | The segmented filter overflows: "Done" is cut off at 390 px, "In class / repor" at 360 px. | Wrap of chips with counts: "All 3 · To start 2 · Live 0 · Report due 1 · Done 0". |
| Q4 | P2 | Stat tiles | Tiles are not tappable; at 360 px "Reports due" shows as "Reports" and "Complaints" as "Complaint". | Make each tile set the filter; labels "Live", "Due", "Complaints". |
| Q5 | P2 | Complaints count | "2 Complaints" on Today, but "To handle" lists 1 (the other is escalated). | Count only To handle, or label "2 open". |
| Q6 | P2 | Header | The date wraps to two lines beside the Meet links button. | Date on one line; move Meet links under Up next or into the app bar. |
| Q7 | P2 | Card actions | Three icon-only buttons (attendance, report, message); "attendance done" is a tiny filled-vs-outline icon change. | Label the done state: "✓ Attendance", "✓ Report sent". Use text buttons or a "More" sheet for new QCs. |
| Q8 | P2 | Report deadline | The rule is "QC sends the daily report within 2 hours", but no countdown is shown. | On report-due cards: "Report due · 1 h 20 m left"; turn warn under 30 min. |
| Q9 | P3 | All done card | "Remember the weekly reports on Friday" but the weekly page uses Monday–Sunday weeks. | Question for the owner: which day are weekly reports due? |

## SC · QC · Start class sheet

Screenshots: shots/q_start_sheet.png

**What works**

- Numbered steps, auto-paste on return from Meet, a safety reminder about admitting only the class.

| Id | Sev | Section | Problem | Suggestion |
|---|---|---|---|---|
| SC1 | P1 | Speed | For each of ~10 classes a night the QC makes a new Meet, copies and pastes it. Saved rooms exist but sit in Meet links. | If a team room is saved, the first big button is "Start with Team room"; add "Use for all tonight's classes" once per shift. |
| SC2 | P2 | Readiness | No Teacher status before starting (accepted / joined). | Line under the title: "Teacher: accepted · not joined yet". |
| SC3 | P3 | Style | Mint "Admit only…" notice, no drag handle or close. | Glass notice with shield icon; add a handle and an X. |

## A · QC · Attendance sheet

Screenshots: shots/q_attendance.png, shots/q_attendance_late.png

**What works**

- Shows when each side tapped Join; suggests the Teacher's mark; one Save.

| Id | Sev | Section | Problem | Suggestion |
|---|---|---|---|---|
| A1 | P1 | Late rule | Code suggests Teacher "Late" when they join more than 5 min after start. The business rules say Late = 10+ minutes and Absent = no join by 20 minutes. Payroll uses these marks. | Use the rule (10 / 20 min), ideally an Admin setting, and show it: "Joined 2:13 · 8 min after start → Present". |
| A2 | P2 | Late learner | Choosing Late fills "Joined 2:10 AM" (the start time): 0 minutes late. | When Late is picked, ask for the join time (default now) and show "x min late". |
| A3 | P2 | Override reason | The rules say the QC can correct the automatic mark "with a reason"; there is no reason field. | Ask for a short reason when the QC mark differs from the join times. |
| A4 | P3 | Excused Teacher | Teacher "Excused" has no explained pay effect. | Question for the owner; add one line of help. |

## DR · QC · Daily report (write and view)

Screenshots: shots/q_daily_report_1.png, shots/q_report_sent_detail.png

**What works**

- Pulls in the Teacher's log, last homework and whether the family marked it done; PDF preview; the sent view is clear and family-friendly.

| Id | Sev | Section | Problem | Suggestion |
|---|---|---|---|---|
| DR1 | P1 | Send rules | A report can be sent before the class ends, with no Teacher lesson log and no ratings: the family gets an empty report. Only attendance is required. | Allow Send only after the class ends. If the Teacher has not logged: "Ustadha Amina has not written remarks. Remind her / Send anyway". Require the three ratings or "Not rated". |
| DR2 | P2 | Remind Teacher | No way to ask the Teacher for missing remarks. | "Remind Teacher" button sends a push for that class. |
| DR3 | P2 | Drafts | Ratings and notes are lost if the QC leaves. | Autosave the draft (the screen already builds _draft for the PDF). |
| DR4 | P2 | Edit after send | From Today → View report there is no Edit; resending is only possible from the write screen. | Add "Edit and resend" on the sent report (kept in history). |
| DR5 | P3 | Arabic | Arabic letters in notes ("ث and س") render in Inter at body size. | Render Arabic runs in Amiri at about 1.2× size. |

## ML · QC · Meet links and Attach link

Screenshots: shots/q_meet_links_1.png, shots/q_attach_link.png

**What works**

- Test meeting, saved rooms and per-class links in one place; "Use for all 5 of Yusuf's upcoming classes".

| Id | Sev | Section | Problem | Suggestion |
|---|---|---|---|---|
| ML1 | P2 | Buttons | "Chrome in app" is cut to "Chrome in" at 390 px. | Label "Chrome". |
| ML2 | P2 | Order | The rarely used Test meeting is at the top; tonight's classes are below the fold. | Order: Upcoming classes, Saved links, Test meeting (collapsed). |
| ML3 | P2 | Bulk attach | Links attach per learner only. | "Attach Team room to all classes tonight / this week". |

## RP · QC · Reports tab (daily list, weekly, assessment list)

Screenshots: shots/q_tab_Reports.png, shots/q_weekly_list.png, shots/q_weekly_write_1.png, shots/q_assessment_list.png

**What works**

- Weekly report is prefilled with attendance and a draft summary; PDF and Send side by side.

| Id | Sev | Section | Problem | Suggestion |
|---|---|---|---|---|
| RP1 | P2 | Daily list | Classes not yet held appear as "Attendance not marked · Draft". | Two groups: "To send (n)" for ended classes, then "Sent". Hide future classes. |
| RP2 | P2 | Weekly list | Maryam (0 of 0 classes) still has a Write button and a "-" badge. | Hide learners with no classes that week. |
| RP3 | P2 | Weekly write | No Teacher rating section (backlog B-048 is still todo). | Add punctuality, teaching and manner ratings when B-048 is built. |
| RP4 | P3 | Assessment list | Empty state only; pending assessments are not listed. | List "Maryam · today 3:10 AM · not scored" with a Score button. |

## AS · QC · Placement assessment

Screenshots: shots/q_assessment_1.png, shots/q_assessment_3.png

**What works**

- Skills with plain descriptions, "Not tested" option, suggested placement, Save draft and Send.

| Id | Sev | Section | Problem | Suggestion |
|---|---|---|---|---|
| AS1 | P1 | Who assesses | The rules say "First class: the Teacher sets the starting level; the QC explains the plan". The app has the QC score and place, while the Teacher card says "Placement assessment with the QC" yet still asks the Teacher to Accept and write remarks. | Question for the owner: who scores? Then show the result to the Teacher in Students. |
| AS2 | P2 | Title | "Assessment · Mary…" is cut off. | Title "Maryam", subtitle "Placement assessment". |
| AS3 | P2 | Scores | 1–5 chips have no words until picked. | One legend at the top: "1 Not yet · 2 Beginning · 3 Developing · 4 Good · 5 Excellent". |

## TM · QC · Team (attendance sheet, My pay, learners table)

Screenshots: shots/q_tab_Team.png, shots/q_tab_Team_2.png, shots/q_360_team.png

**What works**

- Month view with totals per learner and for the Teacher; Submit locks the month for payroll with a clear confirm.

| Id | Sev | Section | Problem | Suggestion |
|---|---|---|---|---|
| TM1 | P2 | Learners table | Numbers do not add up: Aisha 17 classes = 12 present + 1 late + 1 absent; 3 are unmarked or excused but not shown. | Add "Excused" and "Not marked" columns, or a line "3 not marked". |
| TM2 | P2 | Table header | Header sizes differ ("Late", "Absent" larger than "Avg late") because of FittedBox scaleDown. | Fixed 11 px labels; right-align numbers. |
| TM3 | P2 | Submit | Submit is greyed with no reason; tonight's not-yet-held class counts as "not marked" with a red alert. | Exclude future classes; button "Mark 5 classes to submit" that filters to them. |
| TM4 | P2 | My pay | The QC's pay is hidden at the top of Team; Teachers have a Pay tab. | Move My pay to the profile menu for both roles (see X8). |
| TM5 | P3 | Copy | Past months say "18 classes so far". | "18 classes" for closed months. |
| TM6 | P3 | Alerts | A red alert icon on every unmarked row is alarming. | One "Unmarked (5)" filter chip; neutral row icon. |

## C · QC · Complaints

Screenshots: shots/q_tab_Complaints.png, shots/q_complaint_detail.png

**What works**

- Tabs To handle / Escalated / Closed, SLA chip, timeline, all actions present.

| Id | Sev | Section | Problem | Suggestion |
|---|---|---|---|---|
| C1 | P2 | Actions | Two black primary buttons (Acknowledge and Resolve) side by side; Resolve does not ask for a reply. | One primary for the next step (Acknowledge → Reply → Resolve); require a reply or note to resolve. |
| C2 | P2 | SLA chip | "Due in 1d 20h" is grey and looks disabled. | Ink text; warn colour under 6 h; bad colour when overdue. |
| C3 | P2 | Evidence | A lateness complaint does not link to the class times. | Show "Aisha's classes this week" with start and join times. |
