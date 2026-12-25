# Round 4 · UI/UX review · learning side

Reviewer: UI/UX designer. Scope: Parent, Learner, Quran Teacher, QC, Coordinator, Admin (not the Quran, Prayer or Dhikr companion).
Phone: 360 x 780 at 1.0x, and 320 x 640 at 1.3x text for spot checks.

Screenshots:
- tab shots (lead's walk): `review_shots/<Role>_<n><Tab>_a.png` (top) and `_b.png` (end); `<Role>_0home.png` was taken on the 320 px / 1.3x run, so it doubles as the large-text Home;
- deeper shots (this review): `review_shots/uiux/*.png` (P_ Parent, L_ Learner, T_ Teacher, Q_ QC, C_ Coordinator, A_ Admin, X_ = 320 px at 1.3x).

Severity: **P0** broken or blocks the task · **P1** confusing or wrong for the business · **P2** should fix · **P3** polish.

Note on the shots: Arabic letters and the emoji show as boxes in widget-test shots, because the test loads only Inter. The app uses Amiri Quran for Arabic (`ArabicAwareText`), so this is not an app bug.
Demo times move by 5 minutes between shots (7:55, 8:00, 8:05 PM), because demo classes are built from the clock when each screen loads. This is not a bug either.

---

## 1. Across every role

### X-1 · P1 · Amber/orange is still all over the learning side
Where: `RattilColors.warn` (#B0531F) on a peach fill (`StatusPill` with `PillTone.warn`) is used for:
- Teacher: "To accept", "Remarks due" and "Waiting for QC" pills, and the hourglass;
- QC: "Start now" pill, the left stripe on class cards, the "Write" pills on Reports and the warning banner in the Start class sheet;
- Coordinator and Admin: the "Started on time" bars, "High" and "Due in 19h" pills, Payroll "Not submitted" pills, the "no join record" triangle;
- Parent and Learner: the "Waiting for the QC to start" line.

On glass it reads as amber or brown, which the owner has ruled out.
Shots: `Quran Teacher_1Today_b.png`, `QC_1Today_a.png`, `QC_3Reports_a.png`, `Coordinator_2QCs_a.png`, `Admin_5Payroll_a.png`, `Parent_1Today_a.png`, `uiux/Q_start.png`.

Fix (in `app/lib/core/theme.dart`):
- `PillTone.warn` becomes an ink "attention" pill:
  - text `RattilColors.ink`;
  - fill `Color(0x14000000)`;
  - border `Color(0x8C000000)`, 1.2 px;
  - font w700;
  - a small leading dot icon (`Icons.circle`, size 7, ink).
- Set `RattilColors.warn = RattilColors.ink2`, so that every older use (the hourglass, `start_class_sheet.dart` lines 351–353, `admin_screens.dart`, `oversight_screens.dart`, `teacher_today_screen.dart`, `today_classes_list.dart`) turns charcoal.
- QC card stripe (`qc_today_screen.dart`, about line 497): `warn` → `RattilColors.ink` at 60 % alpha; `bad` stays red.
- Coordinator and Admin bars (`oversight_screens.dart`): bar fill `RattilColors.ink` when the value meets its target, `RattilColors.bad` when it does not. No third colour.

This leaves three meanings only: ink means "needs you", red means "late or overdue", green means "done".

### X-2 · P1 · Bottom-bar labels wrap at large text
At 1.3x text the labels break mid-word:
- "Timetab/le", "Messag/es", "Homewo/rk", "Classe/s", "Overvie/w", "Allotmen/t", "Complaint/s";
- for every role: `X_*.png`, `Parent_0home.png`, `Learner_0home.png`, `Quran Teacher_0home.png`, `Coordinator_0home.png`, `Admin_0home.png`.

Cause: `PillNavBar.fit()` (`app/lib/shared/pill_nav_bar.dart`) measures labels with a `TextPainter` without the phone's text scale.

Fix:
- pass `MediaQuery.textScalerOf(context)` into `fit()` and set it on the `TextPainter`;
- wrap the `NavigationBar` in `MediaQuery.withClampedTextScaling(maxScaleFactor: 1.15, child: …)`;
- if the labels still do not fit at 11 px, set `labelBehavior: NavigationDestinationLabelBehavior.onlyShowSelected`.

The theme comment already promises "never wrapped".

### X-3 · P1 · Staff "Quran · Prayer · Dhikr" pill floats over content
For Teacher, QC, Coordinator and Admin, the pill stays fixed while the list scrolls under it, so it hides card tops and the "Remarks due 2" chip.
Shots: `uiux/T_remarksdue.png`, `Quran Teacher_1Today_b.png`, `QC_1Today_b.png`, `Admin_2Classes_b.png`.
It also costs about 50 px of height on every tab.

Fix (`app/lib/shared/role_shell.dart`, around line 225):
- remove the pill row;
- add an app-bar icon button before the bell: `Icons.menu_book_outlined`, tooltip "Quran, Prayer and Dhikr";
- the button opens the same space.

### X-4 · P2 · Too much header before the work on office screens
On Admin › Classes the first class starts at y ≈ 315 of 780. Above it sit:
- the demo banner;
- the companion pill;
- the safeguarding band;
- the date row;
- four count tiles.

Shot: `Admin_2Classes_a.png`.

Fix: X-3 and X-5, plus the demo banner kept to one line (`role_shell.dart` line 374, `maxLines: 1`, ellipsis), "Demo: sample data, nothing is saved".

### X-5 · P2 · Safeguarding band on every Admin tab
The band is a mint-green, full-bleed strip. It is not glass and does not sit on the 16 px gutter. It repeats on Classes, QCs, Staff and Payroll.
Shot: `Admin_1Overview_a.png`.

Fix:
- show it on Overview only, as the first glass card row: shield icon, then "Safeguarding: no open concerns", with a chevron;
- when there are concerns: "Safeguarding: 2 open concerns", with the number in `RattilColors.bad`;
- file: `app/lib/features/admin/admin_home_screen.dart`.

### X-6 · P2 · Card gutter is not the same everywhere
Some screens inset cards 24–28 px while the headings sit at 16 px, so the edges do not line up:
- Parent Reports list (`Parent_3Reports_a.png`);
- Coordinator Allotment (`Coordinator_3Allotment_a.png`);
- QC Daily report form (`uiux/Q_report.png`);
- Complaint detail (`uiux/C_complaint.png`);
- Meet links (`uiux/Q_links.png`);
- Free slots (`uiux/C_slots.png`; headings there sit at 12 px);
- My pay (`uiux/Q_mypay.png`);
- Staff member (`uiux/A_person.png`).

Fix: use `GutterList`, or remove the extra horizontal card margin, in:
- `shared/reports_list.dart`;
- `features/coordinator/allotment_screen.dart`;
- `features/qc/class_report_screen.dart`;
- `shared/complaints_screen.dart`;
- `features/qc/meeting_links_screen.dart`;
- `features/coordinator/slots_overdue_screens.dart`;
- `shared/my_pay_screen.dart`;
- `features/admin/staff_person_screen.dart`.

### X-7 · P2 · Five different empty-state styles
The app uses:
- plain padded text: "Nothing here.", "No other requests.", "No classes on this day.";
- a `ListTile`;
- a `Card` with a `ListTile`;
- a centred line ("No concerns reported.");
- the good one, an icon over a bold line (Parent Timetable "No classes on Saturday", `uiux/P_tt_empty_day.png`).

Fix: one `EmptyState(icon, title, hint)` widget in `shared/async_view.dart`, used everywhere. New copy:

| Where | Now | New |
|---|---|---|
| QC Today filter (`qc_today_screen.dart` l.274) | Nothing here. | No classes in this list right now. |
| Coordinator Requests | No other requests. | No other requests. New ones show here. |
| Coordinator / Admin Classes, empty day | No classes on this day. | No classes on this day. |
| Complaints, Closed | No closed complaints yet. | No closed complaints yet. |
| Admin Safeguarding | No concerns reported. | No concerns reported. Staff and learners can report one from any class. |

### X-8 · P2 · Destructive buttons look different on each screen
| Action | Style now |
|---|---|
| Cancel subscription | red filled |
| Delete account (dialog) | black filled |
| Withdraw consent (dialog) | black filled |
| End employment | red text |

Shots: `uiux/P_acc_cancel.png`, `P_acc_delete.png`, `P_acc_withdraw.png`, `A_person.png`.

Fix:
- add `destructive: true` to `showTextDialog` / `confirmDialog` (`shared/text_dialog.dart`), so the confirm button becomes a `FilledButton` with background `RattilColors.bad`;
- use it for Delete account, Withdraw consent, End employment and Cancel a class;
- keep the Delete account button disabled until "DELETE" is typed.

### X-9 · P2 · Icon buttons under 44 px
QC class cards (attendance, report, message, concern) and Teacher cards (shield, chat) use `visualDensity: VisualDensity.compact`, which gives about 40 px.
Fix: remove `compact`, or set `constraints: const BoxConstraints(minWidth: 44, minHeight: 44)`. Files: `qc_today_screen.dart` (about lines 577–598) and `teacher_today_screen.dart`.

### X-10 · P2 · One star is named two ways
- Reports, PDFs and the QC form say "Recitation";
- Learner Today and Progress say "Reading" (`Learner_1Today_b.png` vs `uiux/P_report.png`).

Fix: one word everywhere, in `reports_list.dart`, `report_pdf.dart`, `class_report_screen.dart`, `weekly_report_screen.dart` and `learner_tabs.dart`. I suggest "Reading" (plain English). See question Q3.

### X-11 · P2 · Dates switch format inside one list
QC Reports and Admin Reports read "Tue 22 Dec, 4:00 PM", "Wed 23 Dec, 4:00 PM", then "Yesterday, 4:00 PM" (`QC_3Reports_a.png`, `uiux/A_reports.png`).
Fix: rows always use "Thu 24 Dec, 4:00 PM"; keep "Today" and "Yesterday" for section headings only. File: `features/qc/qc_reports_lists.dart`.

### X-12 · P0 · Demo: Messages breaks after opening an empty chat
Steps (Parent, the same for Teacher and QC):
1. Messages › Maryam (no messages);
2. Back.

Result: the whole tab shows "Could not load messages. No element" until the app restarts.
Shots: `uiux/P_chatseq1.png` (scratch repro), `uiux/P_chat_info.png`.

Cause: `DemoChatRepository.openChat` stores an empty list, and `inbox()` then calls `.last` on it (`app/lib/data/chat_repository.dart`, `lastBody:` and `lastAt:`).
Fix:
```dart
lastBody: (_threads['demo-thread-$name'] ?? const []).lastOrNull?.body,
lastAt: (_threads['demo-thread-$name'] ?? const []).lastOrNull?.createdAt,
```
This is P0 because demo mode is how the owner shows the app, and the tab stays dead.

### X-13 · P2 · Technical error text reaches people
`friendlyError` passes `StateError.message` straight through, so people see "No element".
Fix (`shared/async_view.dart` line 16): return the message only if it contains a space and does not start with "No element", "Too many elements" or "Bad state". Otherwise return "Something went wrong. Please try again."

### X-14 · P3 · Demo data contradicts itself
- Parent Account says Aisha "Weekdays at 4:00 PM", but tonight's class is 8:05 PM (`uiux/P_acc_mid.png`);
- Teacher Students says Yusuf "No lessons logged yet", while the parent sees many Yusuf reports (`Quran Teacher_3Students_a.png`);
- QC Team says "38 classes · 8 not marked", Payroll says "37 · 7".

These are minor, but a demo viewer notices. Fix in `core/demo_people.dart` and `data/sample_data.dart`.

---

## 2. Parent

### Parent › Home (`Parent_0home.png`, `uiux/P_home_mid.png`, `uiux/P_menu.png`)
- Works: greeting, the Next class card with a black "Join class", and a clear 2-column tile grid.
- **P3** · The "My classes" tile and the "Classes" bar tab go to the same place under two names.
  - Fix: tile title "Classes" (`shared/home_front.dart`).
- **P3** · "+2 more today" looks like a link but is plain text.
  - Fix: make it a `TextButton` that opens Classes › Today.
- **P3** · At 1.3x, "Join class" wraps onto two lines inside the button, and the "My class…" tile title is cut (`Parent_0home.png`).
  - Fix: `maxLines: 1` with `FittedBox(fit: BoxFit.scaleDown)` on the button label; the tile title becomes "Classes" (shorter).
- Profile menu (Learner view, Donate, Sign out): fine.

### Parent › Today (`Parent_1Today_a.png`, `uiux/P_today_join.png`)
- Works: one card per child, time range, status line.
- **P2** · All three "Join class" buttons are light tonal, even for the class happening now, while Home uses black for the same action.
  - Fix (`shared/today_classes_list.dart`): the class that is live or next gets a black `FilledButton`; later classes stay tonal.
- **P2** · "Join class" is tappable while the card says "Waiting for the QC to start". Tapping it opens a "Please wait" dialog.
  - Fix: while waiting, show a disabled button with label "Waiting for the QC", and under it "Opens when the QC starts the class." The button turns black by itself when the class starts. The same applies to Learner (L-1) and Teacher (T-4) (`shared/join_class.dart`).
- **P1** · The "Waiting…" line is orange (X-1).
- **P3** · "Times are in your time zone (UTC)."
  - Fix: name the place when it is known: "Times are UK time."

### Parent › Timetable (`Parent_2Timetable_a.png`, `uiux/P_tt_class.png`, `uiux/P_tt_empty_day.png`)
- Works: week strip, the "This week: 15 classes · 8h 45m" line, the class sheet with its cancel rule in one sentence, a good empty day and the "Today" jump.
- **P3** · In the sheet, "Cancel this class" is a big white pill as tall as Join.
  - Fix: a `TextButton` with the label in `RattilColors.bad`.

### Parent › Reports (`Parent_3Reports_a/_b.png`, `uiux/P_report.png`, `P_rep_weekly*.png`, `P_rep_assess.png`)
- Works: the Daily / Weekly / Assessment switch, an unread marker (mail icon and bold), stars on the right, and a clear daily report page.
- **P2** · One endless list mixes all three children; after six screens of scrolling it is still in November.
  - Fix (`shared/reports_list.dart`):
    - child chips under the switch: "All", "Aisha", "Yusuf", "Maryam";
    - month headings: "December 2026";
    - load 30 at a time with "Show older".
- **P2** · At 1.3x the switch label wraps to "Assessm/ent" (`X_Parent_Reports_a.png`).
  - Fix: the label "Assessment" becomes "Placement", or the switch labels get `FittedBox`. See question Q4.
- **P3** · The report page is flat text with no cards, and the PDF action is an icon only.
  - Fix: group "Attendance" and "How it went" in one glass card and the notes in a second; app-bar action `TextButton.icon` labelled "PDF".
- **P3** · Maryam has a placement tonight, but the Assessment list does not show it.
  - Fix: a pending row "Maryam · Placement on Fri 25 Dec, 9:05 PM · Result after the class".

### Parent › Messages (`Parent_4Messages_a.png`, `uiux/P_chat.png`, `uiux/P_chat_empty.png`)
- Works: one chat per child, unread dot, the info sheet, and contact details removed from messages.
- **P0** · The list breaks after opening an empty chat (X-12).
- **P2** · The chat header shows only "Aisha", so the parent cannot see who reads the chat.
  - Fix (`shared/chat_screens.dart` app bar): subtitle "With Ustadha Amina (Teacher) and Sana (QC)", in `bodySmall`.

### Parent › Account (`Parent_5Account_a/_b.png`, `uiux/P_acc_*.png`, `P_complaint.png`, `P_changetime.png`, `P_cancelclass.png`, `P_setlogin.png`, `P_notice.png`)
- Works:
  - billing lines per child with the sibling discount;
  - the notice sheet with "Save as PDF";
  - the cancel flow, which says what happens ("Classes continue until Thu 31 Dec 2026. No more charges.").
- **P2** · The page is about ten screens long: Billing, Notices, three Learners, Complaints, Donate, Scholars, Consents, Your data, Delete.
  - Fix (`features/parent/account_screen.dart`), new order:
    1. Billing;
    2. Learners;
    3. Complaints;
    4. Notices;
    5. one card "Privacy and data" that opens a page with Consents, Copy my data and Delete account.
  - Remove Donate and Scholars from Account; they are already on Home.
- **P2** · Each learner card has three stacked white pills of different widths: "Change time (2 left)", "Cancel a class", "Raise a complaint".
  - Fix: three list rows with icons and chevrons:
    - "Change class time", subtitle "2 changes left this month";
    - "Cancel a class";
    - "Raise a complaint".
- **P2** · Complaint pills show office words to parents: "Escalated" and "With Coordinator" (`uiux/P_acc_withdraw.png`, top).
  - Fix (`shared/complaints_screen.dart`, parent view): "Escalated" becomes "With a senior team member"; hide the "With …" owner pill; keep "Due in …" hidden too.
- **P2** · The Delete account dialog uses a black button (X-8).
- **P3** · The "Login for Aisha" dialog mentions "a username" but does not show one.
  - New copy: "Aisha signs in on their own phone or tablet: "I am a Learner", then the username we show after you save, and this PIN. They see only their own classes, homework and reports, and can message their Teacher and QC (you see those messages too)."
- **P3** · "Withdraw" is a large bold word three times in a row.
  - Fix: a small `TextButton` "Withdraw" in `RattilColors.bad`.

### Parent › Notifications (`uiux/P_notif.png`)
- Works: plain titles and "Mark all read".
- **P3** · A flat list with dividers, unlike every other list, and the time column takes a third of the width.
  - Fix: glass rows; time under the body in `bodySmall`.

---

## 3. Learner

### Learner › Home (`Learner_0home.png`, `uiux/L_menu.png`)
- Works: a big black "Join class" and a short menu (name, Sign out).
- **P3** · Same "My classes" vs "Classes" naming as the Parent (see the Home section above).

### Learner › Today (`Learner_1Today_a/_b.png`, `uiux/L_join.png`, `uiux/L_trust.png`)
- Works: the class hero, homework with "Undo", the last class with the QC's words, and the "Tell someone you trust" card with clear emergency numbers.
- **P2** · The waiting dialog talks about the child in the third person: "Aisha's class will be started soon…"
  - New copy (`shared/join_class.dart`, learner): title "Not started yet", body "Your class starts soon. The Join class button works as soon as your QC opens the class." Better still, the disabled button from the Parent Today section.
- **P3** · "Lesson: Lesson 7: joined letters".
  - Fix: drop the "Lesson:" prefix when the text already starts with "Lesson" (`learner_tabs.dart`).

### Learner › Homework (`Learner_2Homework_a/_b.png`, `uiux/L_hw_done.png`)
- Works: one big "I've done it" with a kind message ("Well done! Your Teacher and QC can see it.").
- **P1** · "1 of 33 done": 32 old tasks from November each show a black "I've done it". A child cannot tell what is for today, and the list feels like a debt.
  - Fix (`features/learner/learner_tabs.dart`):
    - show only the latest homework as open;
    - older homework goes in a collapsed "Earlier homework (32)" section, read-only;
    - the count line becomes "This week: 1 of 5 done".
  - See question Q5.
- **P3** · The "Done Today, 8:04 PM" chip is indented differently from the text above it.
  - Fix: align it left.

### Learner › Progress (`Learner_3Progress_a/_b.png`, `uiux/L_all_reports.png`)
- Works: "My Quran journey" steps, stars, the weekly note, placement, and one button to all reports.
- **P3** · In "My lessons and reports" every row repeats "Aisha ·".
  - Fix: no name on the learner's own list (`shared/reports_list.dart`, when the focus is a learner).

### Learner › Timetable (`Learner_4Timetable_a.png`, `uiux/L_tt_class.png`)
- **P2** · The card and sheet title is the learner's own name ("Aisha").
  - Fix (`shared/timetable_list.dart`, learner): title "Noorani Qaida", subtitle "with Ustadha Amina".

### Learner › Messages (`Learner_5Messages_a.png`, `uiux/L_chat.png`)
- **P2** · The only chat row is titled "Aisha" (the learner herself).
  - Fix: row title "My Teacher and QC", subtitle the last message. With one chat only, open it straight away.

---

## 4. Quran Teacher

### Teacher › header (all Teacher shots)
- Works: "Ustadha Amina · Team Amina" and the profile menu (My pay, Donate, Sign out).
- **P1** · The companion pill overlaps content (X-3).
- **P3** · At 1.3x the title shrinks to about 14 px (`X_Teacher_Today_a.png`).
  - Fix: show the team only in the profile menu; title "Ustadha Amina".

### Teacher › Today (`Quran Teacher_1Today_a/_b.png`, `uiux/T_join.png`, `T_accept.png`, `T_today_mid*.png`, `T_remind.png`, `T_info.png`, `T_concern.png`)
- Works: the "Now: Aisha · Join" strip, "3 classes to accept" with one black "Accept all 3", the step checklist per class, a clear "Report a concern" page, and the "Still to do" section.
- **P1** · The card's main button breaks the accept rule:
  - Yusuf's card says "To accept" but its button is "Join class";
  - Maryam's card says "To accept" and shows "Accept" (`uiux/T_today_mid.png` vs `T_today_mid2.png`).
  - Fix (`features/teacher/teacher_today_screen.dart`): if not accepted, the one main button is "Accept"; once accepted, it is "Join class" (live) or "Remarks" (after).
- **P2** · "Join class" is enabled before the QC starts and opens a "Please wait" dialog.
  - Fix: a disabled button "Waiting for Sana" with a small "Remind Sana" `TextButton` beside it.
- **P2** · "Remarks due 2" counts the last shift only, but Aisha's page shows three classes without remarks (22, 23 and 24 Dec) (`uiux/T_student.png`).
  - Fix: the chip counts all missing remarks, "Remarks due 4"; "Still to do" lists them all, newest first.
- **P3** · "Remind QC" on the card, but "Remind Sana" in the dialog and the snackbar.
  - Fix: "Remind Sana" everywhere.
- **P1** · The pills ("To accept", "Waiting for QC", "Remarks due") and the hourglass are orange (X-1).

### Teacher › Today › Remarks (`uiux/T_lesson_log*.png`)
- Works: "Last time…" carried over, quick chips, one black "Save remarks".
- **P2** · The title "Class remarks · Yusuf" does not say which class, yet this page is opened for old classes.
  - Fix (`features/teacher/lesson_log_screen.dart`): title "Remarks · Yusuf", with a first line under the app bar: "Thu 24 Dec, 4:45 PM · Nazra".
- **P3** · The note "The QC uses these for the daily report; the family sees them as "From the Teacher"." sits at the bottom.
  - Fix: move it under "Last time".

### Teacher › Timetable (`Quran Teacher_2Timetable_a.png`, `uiux/T_tt_class.png`)
- Works: the same week view as the families.
- **P3** · The class sheet has only "Join class".
  - Fix: add "Remarks" and "Message family" rows, as on Today.

### Teacher › Students (`Quran Teacher_3Students_a.png`, `uiux/T_student*.png`)
- Works: next class, level, last lesson and homework per learner; the learner page lists "Remarks missing · Write now".
- **P3** · Names are regular weight, while card titles elsewhere are semibold.
  - Fix: `titleMedium` (`features/teacher/students_screen.dart`).
- **P3** · "Next: Mon 4:00 PM" for Aisha while her class is live now.
  - Fix: "Now: Fri 8:05 PM".

### Teacher › Messages (`Quran Teacher_4Messages_a.png`)
- Same list as the Parent; the same P0 (X-12) and the same header fix (see Parent › Messages).

---

## 5. QC

### QC › Today (`QC_1Today_a/_b.png`, `QC_0home.png`, `uiux/Q_*`, `X_QC_Today_*.png`)
- Works:
  - the "Late start · 9 min" hero with one black "Start class";
  - the count tiles;
  - the filter chips;
  - the Start class sheet with numbered steps (1. Make a Google Meet, 2. Paste the link here).
- **P1** · The main button on each class card is cut: "Start…" and "Write rep…" (`QC_1Today_b.png`, `uiux/Q_today_mid.png`). At 1.3x on 320 px it is an empty black pill with only an icon (`X_QC_Today_b.png`).
  - Fix (`features/qc/qc_today_screen.dart`, about line 566): put the main button on its own full-width row, and move the four icon buttons (attendance, report, message, concern) to a row under it, aligned left.
- **P1** · The filter says "Report due 0" while "Still to do" right below shows two "Report overdue" cards; tapping the filter shows "Nothing here." (`uiux/Q_filter_empty.png`).
  - Fix: the counts and the filter include "Still to do" classes, so "Report due 2" shows the two overdue cards.
- **P2** · "Still to do" cards for past classes still say "Teacher: not accepted · Learner not joined".
  - Fix: after the class, the line becomes "Attendance not marked" or "Attendance marked".
- **P3** · The count tile "Due" is unclear, and "Complaints" renders smaller than the others because of `FittedBox`.
  - Fix: labels "Classes", "Live", "Reports", "Complaints", all at the same size (12 px).
- **P3** · Start class sheet: "Meet app" and "Chrome" do not say what they do.
  - Fix: "Open Meet app" and "Open in Chrome".
- **P1** · The orange stripe, the "Start now" pill and the warning banner (X-1).

### QC › Today › Attendance (`uiux/Q_attendance.png`, `uiux/Q_team_row.png`)
- Works: two rows of choices (Learner, Teacher) and one save.
- **P1** · The hints contradict the data on past classes:
  - "Has not tapped Join class in the app", right above "Joined 4:47 PM";
  - "Not joined 20 min after start → Absent", while "Present" is selected.
  - This matters because pay comes from these marks.
  - Fix (`features/qc/attendance_sheet.dart`): show the app hint only when no times are recorded; when times exist, show "Joined 4:47 PM · left 5:15 PM"; the teacher hint becomes "Suggested: Absent (not joined 20 min after start)" and shows only while nothing is selected.
- **P3** · "Joined 4:47 PM" wraps inside its button.
  - Fix: label "In 4:47 PM" / "Out 5:15 PM".

### QC › Today › Daily report (`uiux/Q_report.png`)
- Works: attendance at the top, the Teacher's log, stars with a "Not rated" state, last homework.
- **P2** · Cards inset at 28 px while sections sit at 16 px (X-6).

### QC › Timetable (`QC_2Timetable_a.png`)
- Same as the other roles; fine.

### QC › Reports (`QC_3Reports_a/_b.png`, `uiux/Q_rep_weekly.png`, `Q_weekly_form.png`, `Q_rep_assess.png`, `Q_rep_view.png`)
- Works: "To send (6)" first, then sent reports; the weekly form drafts the summary for the family.
- **P2** · Daily uses an orange "Write" chip; Weekly uses a black "Write" button.
  - Fix: one small black pill "Write" in both (`features/qc/qc_reports_lists.dart`).
- **P2** · Mixed date formats (X-11).
- **P3** · Weekly: "Week of 21 Dec – 27 Dec" wraps beside the Last week / This week switch.
  - Fix: put the switch on its own line under the heading.

### QC › Team (`QC_4Team_a/_b.png`, `uiux/Q_team_mid.png`, `uiux/Q_mypay.png`, `X_QC_Team_a.png`)
- Works: "My pay" at the top, one black "Mark 8 classes to submit", the learner table, every class by day.
- **P2** · The learner table cuts its last column ("No…") at 360 px.
  - Fix (`features/qc/team_attendance_screen.dart`): columns "Classes, Present, Late, Absent"; "Excused" and "Not marked" go in a second line under each name.
- **P2** · Class rows read "Teacher: -", and the dash wraps onto its own line.
  - Fix: "Learner: not marked · Teacher: not marked".
- **P3** · At 1.3x, "Mark 7 classes to submit" wraps inside the button.
  - Fix: "Mark 7 classes".

### QC › Inbox (`QC_5Inbox_a.png`, `uiux/Q_complaints.png`, `uiux/Q_complaint_one.png`)
- Works: Messages / Complaints with counts; complaint timeline.
- **P2** · The complaint page has five buttons in two centred rows, in three styles (Acknowledge, Reply, Note, Escalate, Resolve).
  - Fix (`shared/complaints_screen.dart`):
    - one black main button for the next step: "Acknowledge" when new, "Reply" after;
    - under it, one left-aligned row of text buttons: "Note", "Escalate", "Resolve".

---

## 6. Coordinator

### Coordinator › Classes (`Coordinator_1Classes_a/_b.png`, `uiux/C_remind.png`, `C_tz.png`, `C_late.png`, `C_nextday.png`)
- Works: day switcher, count tiles that filter, "Late start · 6 min" pills, "Remind QC" with an editable message.
- **P2** · Class cards cannot be tapped. There is no way to see a class's detail or to message its QC or Teacher.
  - Fix (`features/office/oversight_screens.dart`): card tap opens a sheet with times, people and facts, plus "Message Sana (QC)" and "Observe" (when live).
- **P2** · Times read "8:05 PM UK", while the time menu says "This device".
  - Fix: label the first time with the chosen place ("8:05 PM your time · 1:05 AM PKT"), or default the menu to "UK (family)".
- **P2** · At 1.3x the tiles break to "Classe/s" and "Late or …" (`Coordinator_0home.png`).
  - Fix: tile labels "Classes", "Live", "Late", "Done", with `softWrap` at word breaks only.

### Coordinator › QCs (`Coordinator_2QCs_a.png`, `uiux/C_qc*.png`, `C_qc_info.png`)
- Works: worst first, the score explained in an info sheet, problem pills.
- **P1** · On the QC detail page the class rows have no date: four "3:15 PM · Ibrahim" rows in a row (`uiux/C_qc_b.png`).
  - Fix: pass the day to the card time ("Wed 23 Dec · 3:15 PM").
- **P3** · The score circle has no label.
  - Fix: a small "score" under the number.
- **P3** · "Remind" in the app bar plus "Remind QC" on every row.
  - Fix: keep the app-bar "Remind Usman" only on this page.
- **P1** · Orange bars (X-1).

### Coordinator › Allotment (`Coordinator_3Allotment_a.png`, `uiux/C_allot.png`)
- Works: preferred time starred, payment warning, team suggestion with "Hold".
- **P3** · "Hold" is explained only below the button.
  - Fix: button "Hold team", with the line "Keeps Team Bilal at 6:00 PM while the family pays." placed above it.
- **P2** · Card inset (X-6).

### Coordinator › Requests (`Coordinator_4Requests_a.png`, `uiux/C_book.png`, `C_overdue.png`, `C_slots.png`)
- Works: makeup booking in one tap, the overdue family with "Message".
- **P3** · The "1 Overdue families" and "4 Free slots" tiles look like stats, not buttons.
  - Fix: add a chevron to each tile.
- **P3** · The makeup card has an empty gap under its title.
  - Fix: remove the spacer.

### Coordinator › Complaints (`Coordinator_5Complaints_a.png`, `uiux/C_complaint.png`, `C_closed.png`)
- Works: For me / With others / Closed; due times on each card.
- **P3** · "Escalate" on a complaint already with the Coordinator.
  - Fix: label "Escalate to Admin".
- **P2** · The action button layout (see QC › Inbox).

---

## 7. Admin

### Admin › Overview (`Admin_1Overview_a/_b.png`, `uiux/A_menu.png`, `A_safeguarding.png`, `A_complaints_tile.png`)
- Works: six count tiles with red only where something is wrong, money per currency, free slots.
- **P2** · The safeguarding band (X-5).
- **P2** · Complaints switch: the first tab reads "Escalated to …".
  - Fix: label "Escalated".

### Admin › Overview › Reports and Attendance sheets (`uiux/A_reports.png`, `uiux/A_sheets.png`)
- **P1** · Attendance sheets shows both team cards, then a "Learners" table and "Every class" list without saying which team they belong to (they are Team Amina's). The table also cuts its last column.
  - Fix (`features/qc/team_attendance_screen.dart`, admin use): tapping a team card opens that team's sheet, with the heading "Team Amina · December 2026"; the table fix is as in QC › Team.
- **P2** · Admin sees the QC's orange "Write" pills on reports that are not yet sent.
  - Fix: for Admin show a neutral pill "Not sent", with no write action. See question Q6.

### Admin › Classes and QCs (`Admin_2Classes_*.png`, `Admin_3QCs_a.png`, `uiux/A_qc.png`)
- These are the same widgets as the Coordinator's; the same findings apply (Coordinator › Classes and QCs).

### Admin › Staff (`Admin_4Staff_a/_b.png`, `uiux/A_team.png`, `A_newteam.png`, `A_invite.png`, `A_person.png`)
- Works: Teams then Staff, "New team" and "Invite staff" in the section headers, a clean staff page.
- **P2** · "New team": "Create" is enabled even when no Teacher is free, and the warning sits under the fields.
  - Fix: show the message first and disable "Create". Copy: "Every Teacher is already in a team. Invite a Teacher first, or move one out of their team."
- **P3** · The pay line is cut off: "$250.00 / month · missed class = s…".
  - Fix: show "$250.00 a month" only; details stay on the person page.
- **P3** · Change team: the selected Teacher reads "Ustadha Amina · Fe…".
  - Fix: show the name only in the selected value; gender only in the menu.
- **P3** · Invite: the "Monthly salary" field has no currency.
  - Fix: `prefixText` with the payroll currency. See question Q7.

### Admin › Payroll (`Admin_5Payroll_a.png`, `uiux/A_payroll_built.png`, `A_joinrec.png`, `A_pay_info.png`)
- Works: sheet status per team, the "no join record" check with the reason, an info sheet.
- **P1** · The main actions are weighted wrongly:
  - "Build payroll" is a light pill;
  - after building, "Approve" is the black button even though "0 of 2" sheets are submitted.
  - Fix (`features/admin/admin_screens.dart`): "Build payroll" becomes a black `FilledButton`; "Approve" is disabled until every sheet is submitted, with the line "Approve after both QCs submit their sheets." See question Q2.
- **P1** · Orange "Not submitted" pills and triangle (X-1).

---

## 8. Top 15 fixes, in order
Each one is a single developer task.

1. **X-12 (P0)** Demo Messages breaks after opening an empty chat: `lastOrNull` in `DemoChatRepository.inbox()`.
2. **X-1 (P1)** Remove amber: `PillTone.warn` becomes the ink attention pill; `RattilColors.warn` becomes charcoal; stripes and bars go ink or red.
3. **QC › Today (P1)** Class card main button cut ("Start…", "Write rep…", and an empty pill at 1.3x): the button gets its own full-width row.
4. **X-2 (P1)** Bottom-bar labels wrap at 1.3x: `fit()` uses the text scale, and the bar clamps its text scale.
5. **Teacher › Today (P1)** One main action per card: "Accept", then "Join class", then "Remarks".
6. **Learner › Homework (P1)** Show only the latest homework as open; older ones go under "Earlier homework".
7. **QC › Today (P1)** Filter counts include "Still to do", so "Report due 0" stops contradicting two overdue reports.
8. **QC › Attendance (P1)** Attendance sheet hints match the recorded times and the chosen marks.
9. **Coordinator › QCs (P1)** QC detail class rows show the day.
10. **Admin › Attendance sheets (P1)** Show which team the sheet belongs to; the table no longer clips (QC Team table fix in the same task).
11. **X-3 (P1)** The staff companion pill becomes an app-bar icon (no overlap, about 50 px back).
12. **Admin › Payroll (P1)** "Build payroll" becomes the primary button; "Approve" stays disabled until the sheets are in (after the owner answers Q2).
13. **Parent/Learner/Teacher (P2)** "Join class" while waiting for the QC becomes a disabled "Waiting for the QC" button; the learner copy is in the second person.
14. **Parent/Learner (P2)** Chat header names who is in the chat; the learner's chat and timetable stop using the learner's own name as the title.
15. **X-8 (P2)** One destructive style (red filled confirm) for Delete account, Withdraw consent, End employment and Cancel class.

## 9. Questions for the owner
- **Q1.** Colours: may "needs you" be shown in black/charcoal only, keeping red for late or overdue and green for done, with no orange anywhere?
- **Q2.** Payroll: may an Admin approve payroll before every QC has submitted the attendance sheet? If yes, should the button warn first?
- **Q3.** Stars: should the first star be called "Reading" or "Recitation" everywhere (app, reports, PDFs)?
- **Q4.** Reports switch: rename "Assessment" to "Placement" (shorter, and matches "My placement assessment")?
- **Q5.** Homework: should older homework close by itself when the next homework is set, or stay open until marked?
- **Q6.** May an Admin write or send a QC's daily report, or only see that it is missing?
- **Q7.** Staff pay is shown in US dollars ($250.00 a month). Is that the real currency for Teachers and QCs in Pakistan, or should it be PKR?
- **Q8.** Meet links: does a QC really prepare a link per class (the list shows every class of the week with "No link yet"), or should each learner have one standing link?
- **Q9.** Weekly report: may a QC send "This week" before the week is over?
- **Q10.** Parent Account: may Donate and Scholars leave the Account tab, since they are on Home already?
