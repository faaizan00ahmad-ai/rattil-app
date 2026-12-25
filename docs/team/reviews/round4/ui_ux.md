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

### X-1 · P1 · Amber/orange is still all over the learning side (design #76, #77, #84)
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

### X-2 · P1 · Bottom-bar labels wrap at large text (design #65, #75, #551, #686)
At 1.3x text the labels break mid-word:
- "Timetab/le", "Messag/es", "Homewo/rk", "Classe/s", "Overvie/w", "Allotmen/t", "Complaint/s";
- for every role: `X_*.png`, `Parent_0home.png`, `Learner_0home.png`, `Quran Teacher_0home.png`, `Coordinator_0home.png`, `Admin_0home.png`.

Cause: `PillNavBar.fit()` (`app/lib/shared/pill_nav_bar.dart`) measures labels with a `TextPainter` without the phone's text scale.

Fix:
- pass `MediaQuery.textScalerOf(context)` into `fit()` and set it on the `TextPainter`;
- wrap the `NavigationBar` in `MediaQuery.withClampedTextScaling(maxScaleFactor: 1.15, child: …)`;
- if the labels still do not fit at 11 px, set `labelBehavior: NavigationDestinationLabelBehavior.onlyShowSelected`.

The theme comment already promises "never wrapped".

### X-3 · P1 · Staff "Quran · Prayer · Dhikr" pill floats over content (design #162, #272)
For Teacher, QC, Coordinator and Admin, the pill stays fixed while the list scrolls under it, so it hides card tops and the "Remarks due 2" chip.
Shots: `uiux/T_remarksdue.png`, `Quran Teacher_1Today_b.png`, `QC_1Today_b.png`, `Admin_2Classes_b.png`.
It also costs about 50 px of height on every tab.

Fix (`app/lib/shared/role_shell.dart`, around line 225):
- remove the pill row;
- add an app-bar icon button before the bell: `Icons.menu_book_outlined`, tooltip "Quran, Prayer and Dhikr";
- the button opens the same space.

### X-4 · P2 · Too much header before the work on office screens (design #6, #161)
On Admin › Classes the first class starts at y ≈ 315 of 780. Above it sit:
- the demo banner;
- the companion pill;
- the safeguarding band;
- the date row;
- four count tiles.

Shot: `Admin_2Classes_a.png`.

Fix: X-3 and X-5, plus the demo banner kept to one line (`role_shell.dart` line 374, `maxLines: 1`, ellipsis), "Demo: sample data, nothing is saved".

### X-5 · P2 · Safeguarding band on every Admin tab (design #3, #25)
The band is a mint-green, full-bleed strip. It is not glass and does not sit on the 16 px gutter. It repeats on Classes, QCs, Staff and Payroll.
Shot: `Admin_1Overview_a.png`.

Fix:
- show it on Overview only, as the first glass card row: shield icon, then "Safeguarding: no open concerns", with a chevron;
- when there are concerns: "Safeguarding: 2 open concerns", with the number in `RattilColors.bad`;
- file: `app/lib/features/admin/admin_home_screen.dart`.

### X-6 · P2 · Card gutter is not the same everywhere (design #1, #3, #40)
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

### X-7 · P2 · Five different empty-state styles (design #20, #334, #894)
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

### X-8 · P2 · Destructive buttons look different on each screen (design #37, #84)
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

### X-9 · P2 · Icon buttons under 44 px (design #254, #255)
QC class cards (attendance, report, message, concern) and Teacher cards (shield, chat) use `visualDensity: VisualDensity.compact`, which gives about 40 px.
Fix: remove `compact`, or set `constraints: const BoxConstraints(minWidth: 44, minHeight: 44)`. Files: `qc_today_screen.dart` (about lines 577–598) and `teacher_today_screen.dart`.

### X-10 · P2 · One star is named two ways (design #382)
- Reports, PDFs and the QC form say "Recitation";
- Learner Today and Progress say "Reading" (`Learner_1Today_b.png` vs `uiux/P_report.png`).

Fix: one word everywhere, in `reports_list.dart`, `report_pdf.dart`, `class_report_screen.dart`, `weekly_report_screen.dart` and `learner_tabs.dart`. I suggest "Reading" (plain English). See question Q3.

### X-11 · P2 · Dates switch format inside one list (design #393, #394)
QC Reports and Admin Reports read "Tue 22 Dec, 4:00 PM", "Wed 23 Dec, 4:00 PM", then "Yesterday, 4:00 PM" (`QC_3Reports_a.png`, `uiux/A_reports.png`).
Fix: rows always use "Thu 24 Dec, 4:00 PM"; keep "Today" and "Yesterday" for section headings only. File: `features/qc/qc_reports_lists.dart`.

### X-12 · P0 · Demo: Messages breaks after opening an empty chat (design #312, #661)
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

### X-13 · P2 · Technical error text reaches people (design #304, #314)
`friendlyError` passes `StateError.message` straight through, so people see "No element".
Fix (`shared/async_view.dart` line 16): return the message only if it contains a space and does not start with "No element", "Too many elements" or "Bad state". Otherwise return "Something went wrong. Please try again."

Also (design #324): under the reason, `LoadError` adds one line in `bodySmall`: "If this keeps happening, tell the academy."

### X-14 · P3 · Demo data contradicts itself (design #984)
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
- **P2** (design #260) · "Join class" is tappable while the card says "Waiting for the QC to start". Tapping it opens a "Please wait" dialog.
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
- **P2** (design #201, #212, #213) · One endless list mixes all three children; after six screens of scrolling it is still in November.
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
- **P2** (design #796) · The chat header shows only "Aisha", so the parent cannot see who reads the chat.
  - Fix (`shared/chat_screens.dart` app bar): subtitle "With Ustadha Amina (Teacher) and Sana (QC)", in `bodySmall`.

### Parent › Account (`Parent_5Account_a/_b.png`, `uiux/P_acc_*.png`, `P_complaint.png`, `P_changetime.png`, `P_cancelclass.png`, `P_setlogin.png`, `P_notice.png`)
- Works:
  - billing lines per child with the sibling discount;
  - the notice sheet with "Save as PDF";
  - the cancel flow, which says what happens ("Classes continue until Thu 31 Dec 2026. No more charges.").
- **P2** (design #132, #133, #143) · The page is about ten screens long: Billing, Notices, three Learners, Complaints, Donate, Scholars, Consents, Your data, Delete.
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
- **P2** (design #384) · Complaint pills show office words to parents: "Escalated" and "With Coordinator" (`uiux/P_acc_withdraw.png`, top).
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
- **P2** (design #387) · The waiting dialog talks about the child in the third person: "Aisha's class will be started soon…"
  - New copy (`shared/join_class.dart`, learner): title "Not started yet", body "Your class starts soon. The Join class button works as soon as your QC opens the class." Better still, the disabled button from the Parent Today section.
- **P3** · "Lesson: Lesson 7: joined letters".
  - Fix: drop the "Lesson:" prefix when the text already starts with "Lesson" (`learner_tabs.dart`).

### Learner › Homework (`Learner_2Homework_a/_b.png`, `uiux/L_hw_done.png`)
- Works: one big "I've done it" with a kind message ("Well done! Your Teacher and QC can see it.").
- **P1** (design #19, #142) · "1 of 33 done": 32 old tasks from November each show a black "I've done it". A child cannot tell what is for today, and the list feels like a debt.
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
- **P1** (design #253) · The card's main button breaks the accept rule:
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
- **P1** (design #66, #371) · The main button on each class card is cut: "Start…" and "Write rep…" (`QC_1Today_b.png`, `uiux/Q_today_mid.png`). At 1.3x on 320 px it is an empty black pill with only an icon (`X_QC_Today_b.png`).
  - Fix (`features/qc/qc_today_screen.dart`, about line 566): put the main button on its own full-width row, and move the four icon buttons (attendance, report, message, concern) to a row under it, aligned left.
- **P1** (design #205, #341) · The filter says "Report due 0" while "Still to do" right below shows two "Report overdue" cards; tapping the filter shows "Nothing here." (`uiux/Q_filter_empty.png`).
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
- **P1** (design #304, #396) · The hints contradict the data on past classes:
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
- **P2** (design #10, #367) · The learner table cuts its last column ("No…") at 360 px.
  - Fix (`features/qc/team_attendance_screen.dart`): columns "Classes, Present, Late, Absent"; "Excused" and "Not marked" go in a second line under each name.
- **P2** · Class rows read "Teacher: -", and the dash wraps onto its own line.
  - Fix: "Learner: not marked · Teacher: not marked".
- **P3** · At 1.3x, "Mark 7 classes to submit" wraps inside the button.
  - Fix: "Mark 7 classes".

### QC › Inbox (`QC_5Inbox_a.png`, `uiux/Q_complaints.png`, `uiux/Q_complaint_one.png`)
- Works: Messages / Complaints with counts; complaint timeline.
- **P2** (design #253, #261) · The complaint page has five buttons in two centred rows, in three styles (Acknowledge, Reply, Note, Escalate, Resolve).
  - Fix (`shared/complaints_screen.dart`):
    - one black main button for the next step: "Acknowledge" when new, "Reply" after;
    - under it, one left-aligned row of text buttons: "Note", "Escalate", "Resolve".

---

## 6. Coordinator

### Coordinator › Classes (`Coordinator_1Classes_a/_b.png`, `uiux/C_remind.png`, `C_tz.png`, `C_late.png`, `C_nextday.png`)
- Works: day switcher, count tiles that filter, "Late start · 6 min" pills, "Remind QC" with an editable message.
- **P2** (design #262) · Class cards cannot be tapped. There is no way to see a class's detail or to message its QC or Teacher.
  - Fix (`features/office/oversight_screens.dart`): card tap opens a sheet with times, people and facts, plus "Message Sana (QC)" and "Observe" (when live).
- **P2** · Times read "8:05 PM UK", while the time menu says "This device".
  - Fix: label the first time with the chosen place ("8:05 PM your time · 1:05 AM PKT"), or default the menu to "UK (family)".
- **P2** · At 1.3x the tiles break to "Classe/s" and "Late or …" (`Coordinator_0home.png`).
  - Fix: tile labels "Classes", "Live", "Late", "Done", with `softWrap` at word breaks only.

### Coordinator › QCs (`Coordinator_2QCs_a.png`, `uiux/C_qc*.png`, `C_qc_info.png`)
- Works: worst first, the score explained in an info sheet, problem pills.
- **P1** (design #393) · On the QC detail page the class rows have no date: four "3:15 PM · Ibrahim" rows in a row (`uiux/C_qc_b.png`).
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
- **P1** (design #134, #367) · Attendance sheets shows both team cards, then a "Learners" table and "Every class" list without saying which team they belong to (they are Team Amina's). The table also cuts its last column.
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
- **P1** (design #101, #260) · The main actions are weighted wrongly:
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
- **Q11.** QC bars: what is the target for "Started on time", "Attendance marked" and "Reports sent" (for example 90 %)? It is needed for G-13.
- **Q12.** Language: should Teachers and QCs get Urdu screens one day? Until then, the language items of the checklist are N/A.

---

## 10. Checklist audit (owner's 1000-item design checklist)

Areas: every design area that `docs/team/checklists/README.md` gives to `ui-ux-designer`:
- 1–125, 126–250 (onboarding shared), 251–375, 376–500 (help and notifications are product-manager's), 501–625, 626–700, 876–1000.
- 701–750 are not applicable (no desktop app or web site); 751–875 are product-manager's.

Scope: the learning side and the shared pieces it uses (`core/theme.dart`, the pill nav bar, Home, chat, reports).

Gaps that were already findings above now carry the checklist number on the finding (for example "X-1 (design #76, #77, #84)"). They are only listed by number below, not repeated.
"Not checked this round" items need a real phone, a screen reader or timing. They are not counted as gaps or as met.

### 10.1 New gaps from the checklist
Each gap is one developer task.

| # | Sev | Checklist | Where | Gap and exact fix |
|---|---|---|---|---|
| G-1 | P2 | #288, #303 | Parent › Account › Set up login. `features/parent/account_screen.dart` l.136; `shared/text_dialog.dart` | The PIN field opens the letter keyboard, and a wrong PIN is reported in a snackbar after the dialog closes. Fix: add `keyboardType` and `validator` parameters to `showTextDialog`. Pass `TextInputType.number`, and show "Use 6 to 12 digits." under the field; Save stays disabled until it matches. |
| G-2 | P2 | #285, #322, #611, #664 | QC Daily report, Weekly report, complaint Reply and Note. `features/qc/class_report_screen.dart`, `features/qc/weekly_report_screen.dart`, `shared/complaints_screen.dart` | A Back tap or a dropped call loses what was typed. Teacher remarks already keep a draft (`RemarksDrafts`), these do not. Fix: copy the `RemarksDrafts` pattern (save every 2 s, key by class or complaint id), and add a `PopScope` dialog when there are unsaved changes: title "Leave this report?", body "Your changes are kept on this phone until you send.", buttons "Keep writing" / "Leave". |
| G-3 | P2 | #336, #652, #654 | Every role tab. `shared/role_shell.dart` (under the demo banner) | Nothing tells a Teacher or QC on weak data that the screen is old or that a save did not go through. Fix: when the last live tick failed with no connection (`friendlyError` starts with "No connection"), show a one-line glass strip: "Offline. Showing what was saved on this phone." Hide it on the next good tick. |
| G-4 | P2 | #541, #550 | Daily report, Learner Today and Progress stars. `shared/reports_list.dart` (`stars()`, about l.270), `features/learner/learner_tabs.dart` (`StarRow`) | A screen reader hears five separate "star" icons. Fix: wrap each row in `Semantics(label: 'Reading: 4 of 5, Good', excludeSemantics: true, child: …)`. |
| G-5 | P3 | #353, #357 | All bottom sheets. `core/theme.dart` `BottomSheetThemeData` (about l.398) | Only some sheets show a drag handle: Allot, Complaint type, Change time, Cancel a class, Book makeup, Attendance and Start class do not. Fix: `showDragHandle: true` in the theme; remove the per-sheet flags. |
| G-6 | P2 | #382 | QC › Daily report. `features/qc/class_report_screen.dart` l.183, 331, 333 | The same thing is called "Remarks" (Teacher), "Teacher's lesson log" (QC) and "From the Teacher" (family). Fix, QC copy: heading "Teacher's remarks"; empty text "The Teacher has not written remarks for this class yet."; dialog "The family sees the Teacher's remarks in the report. Ask for them, or send without them." |
| G-7 | P3 | #98, #553, #554, #877, #891, #893 | `shared/pill_nav_bar.dart` (`animationDuration` 320 ms); `core/theme.dart` `Glass` | Motion ignores "Remove animations", and glass ignores high contrast. Fix: add `RattilMotion.short = 200 ms` in `theme.dart`; use `MediaQuery.disableAnimationsOf(context) ? Duration.zero : RattilMotion.short`. When `MediaQuery.highContrastOf(context)` is set, `Glass` and the nav bar drop the blur and use a solid `0xF2FFFFFF` fill with an ink border. |
| G-8 | P3 | #61 | QC › Team and Admin attendance tables, Payroll totals, Admin money. `features/qc/team_attendance_screen.dart`, `features/admin/admin_screens.dart` | Numbers in columns do not line up. Fix: `fontFeatures: [FontFeature.tabularFigures()]` on number cells. |
| G-9 | P3 | #297 | QC › Start class sheet. `features/qc/start_class_sheet.dart` l.510 | The example link appears only after an error. Fix: `helperText: 'Like meet.google.com/abc-defg-hij'`. |
| G-10 | P3 | #27, #979 | `core/theme.dart` | Only the 16 px gutter is a named token; screens use 2, 4, 6, 10, 12, 14, 20 and 28 freely. Fix: add `class RattilSpace { xs 4, s 8, m 12, l 16, xl 24 }` and use it in the files touched by X-6. |
| G-11 | P3 | #247 | Admin › Staff › Invite staff dialog. `features/admin/admin_screens.dart` about l.657 | It does not say what happens next. Fix: a line above "Send invite": "They get an email with a link to set their password." |
| G-12 | P3 | #328 | Every list while loading. `shared/async_view.dart` l.71 | A spinner in the middle of a blank page on slow data. Fix: three grey placeholder cards (`0x14000000` fill, 72 px tall, radius 20) instead of the spinner on list screens. |
| G-13 | P3 | #484 | Coordinator and Admin › QCs bars. `features/office/oversight_screens.dart` | The bars show a percentage but not the target. Fix: a 2 px ink tick at the target on each bar, and "target 90 %" in the info sheet (the number waits for Q11). |
| G-14 | P3 | #614 | Daily report homework line. `shared/reports_list.dart` l.329 | "marked by the parent" assumes one parent. Fix: "marked by the family". |
| G-15 | P2 | #547, #972, #989, #990 | `app/test/learning_walk_test.dart` | No automatic accessibility check, so 40 px targets (X-9) and wrapped labels (X-2) came back unnoticed. Fix: on every tab of every role at 360 px, add `expectLater(t, meetsGuideline(androidTapTargetGuideline))`, `labeledTapTargetGuideline` and `textContrastGuideline`; record known failures in a skip list that shrinks each round. |
| G-16 | P3 | #385 | Parent › Today and Messages info. `shared/today_classes_list.dart`, `shared/chat_screens.dart` | Families see "QC" everywhere, but nowhere is it explained. Fix: add one sentence to the Messages info sheet and the Today time line: "The QC starts each class and writes the daily report." (The role as the app already uses it; no new rule.) |

New gaps: **P0 0 · P1 0 · P2 6 · P3 10 (16)**. All other gaps are the findings in sections 1–7.

### 10.2 Area by area

### Foundations (1–125)
Applies fully: grid, spacing, type, colour and hierarchy of every learning screen.

- **Gaps:** #1 → X-6; #3 → X-6, X-5; #6 → X-4; #10 → QC › Team table; #19 → Learner › Homework, Parent › Reports; #20 → X-7; #25 → X-5; #27 → G-10; #40 → X-6; #61 → G-8; #65 → X-2; #66 → QC › Today button; #67 → QC › Reports (weekly heading); #75 → X-2; #76 → X-1; #77 → X-1; #84 → X-1, X-8; #98 → G-7; #101 → Parent › Today, Admin › Payroll.
- **N/A:**
  - 2, 8–9, 11, 21–23, 43: one phone layout; no tablet/desktop/ultrawide build yet.
  - 53, 63, 70, 72–74: web-only typography.
  - 86–90: dark mode is off by the owner's Style A decision (themeMode light).
  - 42, 109–111: no photos or illustrations on the learning side.
  - 91: no hover on a phone.
  - 33–34: one density for every user; staff lists are short.
- **Not checked this round:** 14, 50, 81, 83, 93, 120, 125.
- **Met:** 4–5, 7, 12–13, 15–18, 24, 26, 28–32, 35–39, 41, 44–49, 51–52, 54–60, 62, 64, 68–69, 71, 78–80, 82, 85, 92, 94–97, 99–100, 102–108, 112–119, 121–124.

### Navigation and structure (onboarding shared with product-manager) (126–250)
Applies: tabs, Home tiles, back, lists and filters. Search is small (Students, Admin consents and modules).

- **Gaps:** #132 → Parent › Account; #133 → Parent › Account; #142 → Learner › Homework; #143 → Parent › Account; #161 → X-4; #162 → X-3; #201 → Parent › Reports; #205 → QC › Today filter; #206 → QC › Today filter; #212 → Parent › Reports; #213 → Parent › Reports; #247 → G-11.
- **N/A:**
  - 139, 149, 156–157, 163–165, 171–172: no web URLs or footers.
  - 127–128, 150, 250: no research data or analytics yet (owner process).
  - 167–169, 200, 211, 214–215, 217–224: power-user features not needed at this size.
  - 176–199: search is small (Students, Admin consents and modules): no suggestions, history or voice needed.
  - 226–229, 232–234, 236, 241–242, 244, 248–249: onboarding of new families is product-manager's (marketing and sign-up flow).
- **Not checked this round:** 159–160, 170, 208, 216.
- **Met:** 126, 129–131, 134–138, 140–141, 144–148, 151–155, 158, 166, 173–175, 202–204, 207, 209–210, 225, 230–231, 235, 237–240, 243, 245–246.

### Components and input (251–375)
Applies: buttons, forms (remarks, reports, complaints, invites), errors, states, sheets, dialogs, tables and cards.

- **Gaps:** #253 → Teacher › Today, QC › Inbox; #254 → X-9; #255 → X-9; #260 → Parent › Today, Admin › Payroll; #261 → QC › Inbox; #262 → Coordinator › Classes; #272 → X-3; #285 → G-2; #288 → G-1; #297 → G-9; #303 → G-1; #304 → X-13; #312 → X-12; #314 → X-13; #322 → G-2; #324 → X-13; #328 → G-12; #334 → X-7; #336 → G-3; #341 → QC › Today filter; #353 → G-5; #357 → G-5; #367 → QC › Team, Admin › Attendance sheets; #371 → QC › Today button.
- **N/A:**
  - 286, 289, 293–295, 299, 311, 315–316, 354–355, 361–362, 365–366, 368–370, 375: web, desktop or payment-form only.
  - 329–333: no long uploads or background jobs on the learning side.
  - 268–269, 283–284, 296, 308–309, 347, 350: no sliders, steppers or 404/maintenance states in the app.
  - 325: tech-stack-reviewer's.
- **Not checked this round:** 257–259, 290–291, 298, 302, 310, 321, 323, 346, 349.
- **Met:** 251–252, 256, 263–267, 270–271, 273–282, 287, 292, 300–301, 305–307, 313, 317–320, 326–327, 335, 337–340, 342–345, 348, 351–352, 356, 358–360, 363–364, 372–374.

### Content and communication (help and notifications: product-manager) (376–500)
Applies: wording, dates and the Coordinator/Admin dashboards. Help 401–425 and notifications 426–450 belong to product-manager.

- **Gaps:** #382 → X-10, G-6; #384 → Parent › Account (Escalated); #385 → G-16; #387 → Learner › Today; #393 → X-11, Coordinator › QCs; #394 → X-11; #396 → QC › Attendance, X-14; #484 → G-13.
- **N/A:**
  - 401–450: help centre and notifications are product-manager's.
  - 451–459, 461–475: almost no images or video on the learning side (video is Meet or the class room).
  - 397–400: no content style guide or user testing yet (owner process).
  - 478–483, 486–489, 493–496, 500: no custom dashboards, exports or charts beyond bars.
- **Met:** 376–381, 383, 386, 388–392, 395, 460, 476–477, 485, 490–492, 497–499.

### Accessibility and inclusion (501–625)
Applies: text size, contrast, screen reader labels, motion, plain language, shared phones and child safety.

- **Gaps:** #541 → G-4; #550 → G-4; #551 → X-2; #553 → G-7; #554 → G-7; #565 → X-6; #604 → Parent › Account; #611 → G-2; #614 → G-14.
- **N/A:**
  - 501–524: no hardware keyboard, mouse or TV on the target phones.
  - 526–530, 536–538, 543, 545, 548–549: web markup or desktop screen reader.
  - 557–560, 569: no audio, video library or timed tasks in the learning side.
  - 576–586, 596–598, 600: English only for now (owner decision; see Q12).
  - 590, 592, 599: no addresses, phone numbers or units entered here.
  - 619–621: no public profiles, feeds or blocking between users.
  - 552, 574, 610, 615–616: no phone app features for these (pinch zoom, reading mode, noisy places, preferred names, bereavement).
  - 602–603: gender is asked only for staff, to match Teachers by the academy's rule; no imagery.
  - 624–625: product-manager's (statement and policy).
- **Not checked this round:** 540, 546–547, 575, 605, 612.
- **Met:** 525, 531–535, 539, 542, 544, 555–556, 561–564, 566–568, 570–573, 587–589, 591, 593–595, 601, 606–609, 613, 617–618, 622–623.

### Speed, Reliability and offline, Mobile apps (626–700)
Applies in part: what a person sees when data is slow or missing, and phone conventions. Budgets, caching and builds are tech-stack-reviewer's.

- **Gaps:** #652 → G-3; #654 → G-3; #661 → X-12; #664 → G-2; #686 → X-2.
- **N/A:**
  - 626, 630–637, 640–648, 650, 658–659, 666, 672–675: performance engineering is tech-stack-reviewer's.
  - 638: web-only.
  - 656–657: no uploads or downloads to resume.
  - 665: no version history needed for reports.
  - 679, 687–691, 693, 698–700: iOS-specific or not in scope (Android-first APK).
  - 682, 696–697: product-manager's (permissions, login).
- **Not checked this round:** 627–629, 649, 655, 663, 667–671, 680–681, 692, 694–695.
- **Met:** 639, 651, 653, 660, 662, 676–678, 683–685.

### Motion and delight, Personalization, Research and analytics, Design system (876–1000)
Applies: motion, empty-state tone, preferences, roles, and the design system. AI features 926–950 do not apply.

- **Gaps:** #877 → G-7; #891 → G-7; #893 → G-7; #894 → X-7; #972 → G-15; #979 → G-10; #989 → G-15; #990 → G-15.
- **N/A:**
  - 926–950: no AI features.
  - 885, 888–890, 895, 899, 920: no drag, parallax, scroll effects or seasonal themes.
  - 987: handoff process item.
  - 903–906, 908–910, 912, 915, 921–922, 925: no recommendations, custom views or live co-editing.
  - 951–970, 973–975, 999–1000: research and analytics are owner process, not screens.
  - 980–982, 985–986, 993–998: process items for the lead and project-manager.
- **Not checked this round:** 892, 897, 901–902, 907.
- **Met:** 876, 878–884, 886–887, 896, 898, 900, 911, 913–914, 916–919, 923–924, 971, 976–978, 983–984, 988, 991–992.
