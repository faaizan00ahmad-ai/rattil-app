# Round 4 product review: the learning side

Reviewer: product-manager. Date: 25 Dec 2026. Worktree `/home/user/rattil-ui` at HEAD 293c5a9. Nothing changed in product code.

**Scope.** Parent, Learner, Quran Teacher, QC, Coordinator, Admin. Not the Quran, Prayer or Dhikr companion.

**Inputs.**
- Read first: CHARTER, review_kit, business_review (G1 to G22, R1 to R8), backlog (B-001 to B-098), backlog_ux (B-099 to B-273), owner_questions (Q-01 to Q-42, all decided 23 Dec), reviews 1 to 3, qa_verify_r3 and qa_verify_r4, docs/03.
- Screenshots: every tab of every role at 360 x 780 (`_0home`, `_a`, `_b`).
- Code: every screen, sheet and dialog reachable from each tab, read in `app/lib/features/{parent,learner,teacher,qc,coordinator,admin,office,safeguarding}` and `app/lib/shared`. The RPCs and notices behind them were read in `supabase/migrations`.
- No extra screenshot tests were needed. The sheets and dialogs were walked in the code, and no `zz_review_pm_*` file was left behind.

**How to read the findings.**
- Each finding has an id `PM4-nn` and a severity:
  - P0: the job cannot be done;
  - P1: we lose money, trust or safety;
  - P2: friction;
  - P3: nice to have.
- When a finding is already in the backlog, I name its id and say only what is new: a changed severity, a new reason, or a date that now makes it urgent. I do not repeat settled points.
- Screens are named "Role › Tab › Screen › Section".

---

## Verdict

The class-night loop works well for the people inside the class. The Teacher accepts, waits for the QC, reminds the QC, joins and writes remarks. The QC starts the class, marks attendance and reports. The family is told when the class starts and when the report is sent. The safeguarding lead gets concerns from the Teacher, the QC, chat and the learner.

What is still missing is **the office's ability to fix things when they go wrong**, and **the family's ability to change the plan after sign-up**:

- The Coordinator is told "Send a cover QC" but has no way to do it.
- A class that never starts leaves the family at "Please wait" with no credit and no message.
- Neither the Coordinator nor the Admin can open a family's record.
- A paying parent cannot add a second child.
- A family that moves country cannot change its time zone.

Three dates make some of this urgent:
- **1 Jan 2027:** the UK subscription rules start, and B-016/17/21 are fixed but not re-verified.
- **About 8 Feb:** Ramadan begins, and there is no holiday or Ramadan calendar.
- **14 Mar:** the US clocks change, and there is no clash check.

## Findings by severity

| Severity | Count | Ids |
|---|---|---|
| P0 | 3 | PM4-01, PM4-02, PM4-03 |
| P1 | 12 | PM4-04 to PM4-15 |
| P2 | 16 | PM4-16 to PM4-31 |
| P3 | 4 | PM4-32 to PM4-35 |
| **Total** | **35** | |

Of these, 14 are new. The other 21 extend, raise or carry backlog items; each one names its B-id and says what changed.

---

## Cross-role sync: who sees what, when

The table below follows the RPCs and notices in the migrations.
- ✓: the role is told or sees it.
- ✗: the role is not told.
- n/a: does not apply.

| Event | Parent | Learner | Teacher | QC | Coordinator | Admin | Payroll |
|---|---|---|---|---|---|---|---|
| Parent cancels 12+ h ahead | ✓ toast; ✓ when the makeup is booked | ✗ (sees it gone from the timetable) | ✓ `class_cancelled` | ✓ | ✓ credit in Requests | ✗ | ✓ not counted |
| Parent cancels under 12 h | ✓ "counts as taken" | ✗ | ✓ | ✓ | ✗ | ✗ | ? Is the Teacher paid? (Q-O5) |
| Parent changes time | ✓ | ✗ | ✓ `time_change` | ✓ | ✗ | ✗ | n/a |
| QC starts class | ✓ `class_link` | ✓ | ✓ waiting dialog closes | n/a | ✓ monitor | ✓ monitor | n/a |
| QC not started at +5 min | ✗ "Please wait" only | ✗ | ✓ can remind | n/a | ✓ `late_start` to **every** Coordinator | ✗ | n/a |
| Class never runs | ✗ no notice, **no credit** | ✗ | ✗ | ✗ | ✗ nothing after +5 min | ✗ | ? not marked |
| Teacher not joined at +10 min | ✗ | ✗ | n/a | ✓ card | ✓ `teacher_not_joined` | ✗ | ✓ via the QC's mark |
| QC marks the Teacher Absent or Excused | ✗ | ✗ | ✗ | n/a | ✗ | ✗ | ✓ deduction; **no makeup made** |
| Daily report sent | ✓ | ✓ (in the Today tab) | ✗ (B-137 resend only) | n/a | ✓ monitor | ✓ | n/a |
| Homework done | ✓ | n/a | ✓ | ✓ | ✗ | ✗ | n/a |
| Payment fails | ✓ `billing` (shown in the Account tab only) | ✗ | ✗ | ✗ | ✓ Overdue list | ✓ tile | n/a |
| Grace ends: classes paused | ✓ notice; the Today tab says "No classes today" | ✗ | **✗ classes vanish** | **✗** | ✓ Overdue | ✓ | ? |
| Payment clears: classes resume | ✗ no notice | ✗ | **✗** | **✗** | ✗ | ✗ | n/a |
| Family cancels subscription | ✓ | ✗ | **✗** | **✗** | ✓ request and notice | ✗ | n/a |
| Consent withdrawn | ✓ | ✗ | ✗ | ✗ | ✗ | ✓ "Contact them about stopping classes" | n/a |
| Safeguarding concern | ✓ (as reporter) | ✓ (as reporter) | ✓ (as reporter) | ✓ (as reporter) | ✗ | ✓ lead and deputy | n/a |
| New learner held or confirmed | ✓ `allotment` | n/a | ✓ "New learner" | ✓ | ✓ | ✗ | n/a |

**The pattern.** The family and the team are well linked on the happy path. They are not linked on the failure paths:
- pause and resume for non-payment;
- cancellation of the subscription;
- an academy-side miss;
- consent withdrawal.

The team should always know when a learner's classes stop or come back, and why in neutral words. The family should always know when we failed them.

---

## Parent

### Top 5 jobs
1. See today's class and join it on time.
2. See whether my child is progressing.
3. Pay, and know what I pay and when.
4. Talk to the Teacher, or complain.
5. Change the plan: move a time, cancel a class, add a child, pause, cancel.

### Job 1: join today's class

Screens: Home › Next class card → Classes › Today › class card → Join → Meet.
- **Home › Next class.** Two taps to join: Join class, then Meet. This is good.
  - It says "Now · until 8:30 PM" with an active **Join class**, while the Today tab says "Waiting for the QC to start" in warn colour (Parent_0home vs Parent_1Today_a). Those are two stories for one class. → **PM4-16 (P2)**, which extends B-129 to the Home card.
- **Today › class card.** It has the right facts: the name, the course, the time and a status line. The button is always "Join class", even when nothing can be joined.
  - Tapping it before the QC starts gives "Please wait … Check again", with no end. At 9 minutes late (the screenshot) the family has no idea whether anyone knows. → **PM4-05 (P1)**.
  - Missing: who teaches (B-194, carried), and what to have ready (the page and homework from the last report).
- **Timetable › class sheet** (B-143): Join, See report and Cancel this class. It works.
- **Taps to join:** 2 from Home, 3 from the Today tab. Fine.

### Job 2: is my child progressing?

Screens: Classes › Reports (Daily / Weekly / Assessment) → report detail; profile › Learner view → Progress.
- **Reports › Daily.** One long list with all the children mixed together (Parent_3Reports_a/_b). Each row has the attendance, the lesson and a star.
  - A parent of three scrolls dozens of rows to follow one child. B-149 (filter by child) is carried.
  - New: the parent never sees a **trend**: lessons per week, pages moved, stars over time.
- **Monthly report.** `build_monthly_reports` runs on the 1st (docs/03 promises one), but **no screen shows it**. It is not in the parent Reports tab, the Learner Progress tab or the office. The family pays monthly and never gets the monthly summary we already build. → **PM4-17 (P2)**.
- **The progress view exists, but only behind Learner view.** The learner's Progress tab is the best progress screen in the app: the course journey, the level, "Up to", the stars, the weekly note and the assessment. A parent reaches it in 4 taps: profile → Learner view → child → Progress, and must then leave Learner view. → part of **PM4-17**: give the parent a per-child Progress screen from Reports.
- **Course completion** (Qaida → Nazra) is the milestone families pay for and share. B-050 is P3; I raise it to **P2 (PM4-27)** for retention.
- Demo story: Aisha is on "Lesson 7: joined letters, page 31–32" on 20 Nov and on "Lesson 7: joined letters, page 14–15" on 21 Dec, so her progress goes backwards. → **PM4-32 (P3)**, joins B-242.

### Job 3: pay

Screens: Classes › Account › Billing card → Manage card and invoices (Stripe) / Cancel subscription / Notices.
- **Billing card.** Clear lines per child with the sibling discount, "Recording: coming soon, not charged", the total and the next payment. Good.
- **Payment failed** shows only here, on the fifth tab. Home and Today say nothing, and after the grace period Today just says "No classes today". → **PM4-18 (P2)**: a banner on Home and Today, "Payment failed. Update your card by {date} to keep classes".
- **Account › Your data** says "Class recordings are deleted after 30 days" whenever the `class_recordings` module is on. In the demo it is on, while the add-on is "coming soon" and nothing is recorded. This tells a family that their child is recorded. → **PM4-19 (P2)**: tie the line to the recordings setting from B-008, not to the module switch.
- **Taps:** Billing is 2 taps (Classes, Account). Fine.

### Job 4: talk to the Teacher or complain

Screens: Classes › Messages → chat per learner; Account › learner card › Raise a complaint; Account › complaints card.
- **Messages.** One chat per learner, with the Teacher and the QC in it. Good, and it matches the docs/03 rule on contact.
- **Complaint.** It lives only on the Account › learner card. A parent who is unhappy about tonight's class looks for it on the class (Today or Timetable sheet), not in Account. → part of **PM4-24 (P2)**.
- **Report a concern** for a parent is hidden in the chat's ⋮ menu. A parent with a safeguarding worry about a staff member would not look in a chat with that same staff member. → **PM4-08 (P1)**.

### Job 5: change the plan

| Change | Where | Taps | Gap |
|---|---|---|---|
| Move the class time | Account › learner card › Change time (n left) → slot → confirm | 4 | After 2 changes the button turns grey: "Change time (0 left)". docs/03 says the 3rd change goes to the Coordinator; there is no "Ask the Coordinator". → **PM4-20 (P2)** |
| Cancel one class | Timetable › class › Cancel this class → confirm; or Account › Cancel a class | 3 | Works. Credits-left text is B-189, carried |
| Book the makeup | none: "A coordinator will book a makeup class" | n/a | B-039, carried |
| Add a second child | **none.** The module `parent_add_learner` exists ("Enrol another child or adult") but no screen uses it; onboarding is closed once onboarded | n/a | **PM4-01 (P0)**, B-023 still todo. It was R3 order 5 and was not built |
| Pause for travel or Umrah | none | n/a | B-044, carried |
| Move country (new home time zone) | none: no parent screen, no office screen, no RPC; `change_time` even writes the shift's zone into the pattern (B-056) | n/a | **PM4-04 (P1)** |
| Cancel the subscription | Account › Cancel subscription → reason → confirm | 3 | Works and is lawful in shape. The reason goes to the Coordinator, see PM4-22 |
| Delete the account | Account › Delete account → type DELETE | 3 | B-033 and B-034, carried |

---

## Learner

### Top 5 jobs
1. Join my class.
2. Do my homework and say I did it.
3. See how I am doing.
4. Message my Teacher.
5. Tell someone if something worries me.

### Walk
- **Home › Next class.** A big Join button. It has the same "Now" vs "Waiting" mismatch as the Parent (PM4-16).
- **Today › class card** says "Waiting for your QC to start the class". That is the right words for a child.
- **Today › My homework** shows Done and Undo, and the toast "Your Teacher and QC can see it". Good.
- **Homework tab.** "1 of 33 done" (Learner_2Homework_a). Every past homework since November stays open with "I've done it", so the score always looks like failure. → **PM4-25 (P2)**: B-199 (this week first) plus a new rule that homework older than the next class is closed as "Not marked". The 1-of-33 counter should count only this week.
- **Progress tab.** Strong, but:
  - The "This week from the QC" card is dated **7 Dec** on 25 Dec, and nobody is warned when weekly reports stop. The QC scorecard shows "Weekly reports sent" only inside a QC's detail. → part of **PM4-26 (P2)**.
  - "Tajweed" stars for a Noorani Qaida child mean nothing. → **PM4-33 (P3)**: course-aware ratings, which pairs with B-151.
- **Messages.** "Chat with your Teacher and QC. Your parent can see these messages too." Good wording. Under-13 controls are B-057, carried at P2.
- **Today › "Tell someone you trust"** is at the very end of Today. It shows only on the learner's own sign-in, not in Learner view on the parent's phone (by design). Good.

---

## Quran Teacher

### Top 5 jobs
1. Know tonight's classes and accept them.
2. Join each class on time.
3. Write remarks after each class.
4. Know each student: level, last lesson, homework.
5. Know my pay, and tell the academy when I can't come.

### Walk
- **Today › header.** "Tonight · Fri 25 → Sat 26 Dec" and "Updated". The night shift is held together (B-122). Good.
- **Today › Now card** with Join. **Remarks due 2.** **3 classes to accept · Accept all 3.** This is the right order for the start of a shift.
- **Today › class card** shows To accept, the checklist, "Sana has not started the class yet" and Remind QC. Good. It also has the shield (Report a concern) and chat icons.
- **Today › Still to do.** Remarks from the last shift. Good.
- **Timetable.** Fine.
- **Students.** It shows the next class, level, last lesson and homework.
  - Aisha shows "Next: Mon 4:00 PM" while her class is live right now. `nextClassOf` skips the class in progress, so the Students list contradicts Today. → **PM4-32 (P3)**: count a live class as "Now".
  - Missing: the placement assessment result. The Teacher is meant to score it (Q-25, B-148, still todo, carried).
- **Messages.** One chat per learner. Good.
- **Job 5 has no screen.** The Teacher can see My pay (profile menu, if the module is on). The Teacher **cannot say "I am ill tonight" or ask for leave**. The only paths are outside the app (WhatsApp), and then the office has no tool to act on it (PM4-02). → **PM4-11 (P1)**: B-035, raised from "next round" to now, with a same-night "I can't make tonight" short form.

---

## QC

### Top 5 jobs
1. Start every class on time with the right room.
2. Mark attendance, the learner's and the Teacher's.
3. Send the daily report within 2 hours; the weekly report and the assessment.
4. Handle family messages and lesson complaints.
5. Submit the month's attendance sheet for payroll.

### Walk
- **Today › tiles** show Classes 3 · Live 0 · **Due 0** · Complaints 1. Below them, "Still to do" has **2 reports overdue by 25 h**, and the Reports tab has **To send (6)**. "Due 0" tells the QC there is nothing to send while six reports are late. → **PM4-26 (P2)**: Due should count every unsent report, tonight and earlier.
- **Today › late class card** shows "Late start · 9 min", Start class and the attendance icon. Good.
- **Start class sheet.** Team room, in-app video, Meet with paste, saved link, and "Use the last meeting again".
  - When the Teacher has not joined, the QC can still start. docs/03 says a class never runs with one adult. A child alone with one adult is the risk we must cover. → **PM4-10 (P1)**: once started, if only one adult is in after 5 minutes, the QC card and the monitor show "One adult only: call the Coordinator". The owner must decide whether the class may go on (see Questions).
- **Attendance sheet.** Present, Late, Absent and Excused, with times.
  - Marking the Teacher **Absent or Excused** sends nothing to anyone and creates no makeup. Q-27 says Excused means "a makeup within 7 days" (B-169, B-037). → part of **PM4-05**.
- **Reports tab.** To send with a Write button, plus Weekly and Assessment. Good.
  - The QC Today empty state says "Remember the weekly reports on Friday". Q-26 decided Monday to Sunday weeks, sent by Monday evening (B-245, carried).
- **Team tab.** My pay, the month's sheet ("Mark 8 classes to submit"), the learner table, the Teacher's marks and every class. This is the right place for payroll evidence.
  - Maryam, who started today, is missing from the learner table. That is fine.
- **Inbox.** Messages plus Complaints. Good.
- **Teacher rating** (B-048), carried.

---

## Coordinator

### Top 5 jobs
1. Make sure every class tonight runs (monitor, chase, cover).
2. Give new learners a team (allotment).
3. Handle complaints within the deadline.
4. Handle family changes: makeups, a 3rd time change, travel.
5. Keep families: overdue payments, cancellations.

### Walk
- **Classes monitor.** Tiles plus cards with both times ("8:00 PM UK · 1:00 AM PKT"). This is very good.
  - On a late card the **only actions are Remind QC and Observe.** The alert text tells the Coordinator to "Send a cover QC" (in `alert_late_classes`). Missing:
    - assign a cover Teacher or QC for this class;
    - start the class for the team;
    - cancel by the academy with a credit;
    - message the family.

    → **PM4-02 (P0)**. B-035/B-036/B-037 are all todo. This is the most common bad night in week one.
  - The alerts go to **every** Coordinator with no "I'm on it". With two Coordinators, both act or neither does. → **PM4-21 (P2)**.
- **QCs scorecard.** Clear, worst first. Good.
- **Allotment.** "Zaid Rahman … Not paid yet: team first, then pay". The list has no days waiting (B-046, carried); the sheet has it.
- **Requests.** Overdue families · Free slots · makeups to book. Missing:
  - a third time change (PM4-20);
  - "Offer another time" (B-046).
- **Complaints.** For me / With others / Closed, with level and due time. Good.
- **Job 4 and job 5 hit the same wall: there is no family record.** The Coordinator cannot search "Rahman" and see the learners, team, times, billing state, credits, notices, complaints and the chat link in one place. Every request card is a fragment. → **PM4-03 (P0)**.
- **Cancellations.** The notice says "A family is cancelling. Consider a call." Staff never see phone numbers (docs/03), and there is no save offer to make: no discount, pause or time change that the Coordinator can grant. → **PM4-22 (P2)**.
- **My pay.** Q-18 decided Coordinators are on payroll with a salary. Nadia has no pay line, Payroll lists only Teachers and QCs, and the profile menu offers My pay only to Teachers and QCs. → **PM4-23 (P2)**.

---

## Admin

### Top 5 jobs
1. See the academy's health today.
2. Hire, check, team up and end staff safely.
3. Approve payroll correctly.
4. Money: revenue, failed payments, refunds and credits.
5. Run the calendar and prices: holidays, Ramadan, price changes.

### Walk
- **Overview.**
  - Safeguarding lead strip, tiles, Reports, Attendance sheets, Money less refunds, and Free slots. Good.
  - Missing for the business:
    - families cancelling this month;
    - renewals due and their amount;
    - learners lost this month.

    The Admin sees this month's money but not next month's. → **PM4-34 (P3)**.
- **Staff.**
  - Teams and staff with pay. **No vetting state on any person** (B-028, B-029, still todo, were R3 orders 2 and 3). Any Teacher can be put with a child. → **PM4-07 (P1)**, carried with emphasis: it is still open after the round that planned it.
  - End employment works (B-030). The replacement step is B-098, carried.
- **Payroll.** Sheets submitted, the no-join flag, and Build. Clear.
- **Money.** Refunds exist only for the cooling-off case (Settings › Refunds). There is **no way to credit or refund a family for a class we missed**, a goodwill gesture, or a double charge. There is also no family record to do it from (PM4-03). → **PM4-12 (P1)**.
- **Calendar.** No holiday screen (B-041) and no Ramadan period (B-042). Ramadan is about 8 Feb 2027, six weeks away, and Eid ul-Fitr is about 9 Mar. Families will be charged for Eid days off, and staff fasting on a night shift get no relief. → **PM4-09 (P1)**, raised from P2 because of the date.
- **Clock-change clash check** (B-043). The US moves on 14 Mar and the UK on 28 Mar. Carried at P2, but it must land before 28 Feb (14 days ahead). → **PM4-31 (P2)**.

---

## Failure paths

| Case | What happens today | Gap | Finding |
|---|---|---|---|
| **Teacher absent** | The QC can start alone. The Coordinator gets "Teacher not in" at +10 min. The QC marks Absent → pay deduction | No cover, no family notice, no makeup, no way to say "I'm ill" ahead of time | PM4-02, PM4-05, PM4-11 |
| **QC absent / Meet link missing** | The family sees "Please wait … Check again" with no limit. The Coordinator gets "Late start … Send a cover QC" at +5 min. The Teacher can Remind QC | No cover tool. At class end the class is just "not marked". No credit (docs/03: our-side failure = academy cancellation → makeup in 7 days) | PM4-02, PM4-05 |
| **Payment failed** | The parent gets a notice and the Account card. The Coordinator sees Overdue. After the grace period, `pause_family` cancels future classes | The team is not told; classes vanish from their timetable. On resume the team and family are not told. The parent's Today says "No classes today" with no reason. The seat is held with no end date | PM4-06, PM4-18 |
| **Family moves time zone** | Nothing. Times show in the phone's zone. The class stays at the old home time | No way to change the home zone; DST is wrong after a move; travel shows the phone's time, not the home time with a note (docs/03) | PM4-04 |
| **Safeguarding** | Report a concern from the Teacher card, QC card, chat menu and learner Today. Goes to the lead and deputy only | No case handling or 24 h alert (B-027). No parent entry outside chat. No vetting gate (B-028/29). One-adult classes possible (PM4-10). Under-13 chat (B-057) | PM4-07, PM4-08, PM4-10, PM4-13 |
| **Consent withdrawn** | The Admin gets "Contact them about stopping classes" | Classes keep running and the team still holds the child's data. No rule for what stops (see Questions) | PM4-14 |

---

## Safeguarding (summary)
- **Vetting gate:** missing. B-028 and B-029 are still todo (PM4-07, P1).
- **The lead cannot work a case:** no statuses, log or 24-hour alert. B-027 (PM4-13, P1).
- **The parent has no visible way to report:** chat ⋮ only (PM4-08, P1).
- **One-adult class:** the QC can start without the Teacher, and vice versa through the team room. docs/03 says never (PM4-10, P1).
- **Learner chat:** a child chats with two adults, and the parent can read it. Good. The under-13 switch is B-057, carried.
- **Good:**
  - no contact details for staff;
  - a Meet room belongs to one family (B-009, awaiting re-verify);
  - a learner can always "Tell someone you trust".

## Payments and refunds (summary)
- **Sign-up:** team first, then pay with a 48 h hold, and a pre-contract summary with express start. Good. But B-016, B-017 and B-021 were fixed after QA r3 and **have not been re-verified**, and the UK rules start in 7 days. → **PM4-15 (P1)**: a process gate, not code.
- **Renewal reminders and notices:** in the app only. Email is B-019 (todo, needs the owner's Resend account).
- **Mid-month changes:** add a learner (PM4-01), stop a learner (B-025) and the price-change sync (B-084/B-085) are all todo.
- **Refunds:** cooling-off only. No goodwill, missed-class or duplicate refund, and no credit on the next invoice (PM4-12).
- **Failed payment:** works for the parent and the office. The team is blind (PM4-06).
- **Chargebacks:** B-045, carried.

---

## All findings

| Id | Sev | Role › Screen | Finding | Backlog |
|---|---|---|---|---|
| PM4-01 | P0 | Parent › Account | A paying parent cannot add a second child; the `parent_add_learner` module has no screen | B-023, B-024 (still todo) |
| PM4-02 | P0 | Coordinator › Classes › late card | The alert says "Send a cover QC" but there is no cover, start-for-team, academy-cancel or message-family action | B-035, B-036, B-037 |
| PM4-03 | P0 | Coordinator, Admin | No family or learner record to look up (learners, team, times, billing, credits, notices, complaints, consents, chat) | new |
| PM4-04 | P1 | Parent › Account; office | No way to change a family's home time zone after a move; travel shows the phone's time, not home time with a note | B-056 (extends), B-119 |
| PM4-05 | P1 | Parent › Today; QC › Attendance | A class we fail to run (QC never starts, Teacher Absent or Excused) gives the family no notice and no credit | B-037, B-169 |
| PM4-06 | P1 | Teacher, QC, Parent › Today | Pause and resume for non-payment and subscription end are not told to the team; the parent's Today says "No classes today" with no reason | new |
| PM4-07 | P1 | Admin › Staff | No vetting state or gate: any staff member can be put with a child | B-028, B-029 (still todo) |
| PM4-08 | P1 | Parent › Account | Parent's "Report a concern" only in the chat ⋮ menu | B-026 (extends) |
| PM4-09 | P1 | Admin › Settings | No holidays or Ramadan period; Ramadan is about 8 Feb, Eid about 9 Mar | B-041, B-042 (raised) |
| PM4-10 | P1 | QC › Start class; monitor | A class can run with one adult; docs/03 says never | new |
| PM4-11 | P1 | Teacher, QC › profile | Staff cannot say "I can't make tonight" or ask for leave | B-035 (raised to now) |
| PM4-12 | P1 | Admin | No credit or refund for a missed class, goodwill or a double charge; cooling-off only | new |
| PM4-13 | P1 | Admin › Safeguarding | The lead can only read concerns: no status, log or 24 h alert | B-027 (carried) |
| PM4-14 | P1 | Admin; team | Consent withdrawal changes nothing for classes or team access; no rule | new (rule needed) |
| PM4-15 | P1 | Process | UK payments gate: B-009/16/17/18/20/21 are fixed but not re-verified, and the UK rules start 1 Jan 2027 | QA re-verify |
| PM4-16 | P2 | Parent and Learner › Home | Home says "Now · Join class" while Today says "Waiting for the QC" | B-129 (extends to Home) |
| PM4-17 | P2 | Parent › Reports | No per-child progress view or trend; monthly reports are built but never shown | B-149 (extends), new |
| PM4-18 | P2 | Parent › Home, Today | "Payment failed" shows only in the Account tab | new |
| PM4-19 | P2 | Parent › Account › Your data | "Class recordings are deleted after 30 days" shows while nothing is recorded | new |
| PM4-20 | P2 | Parent › Account › Change time | No path for the 3rd time change to the Coordinator (docs/03) | new |
| PM4-21 | P2 | Coordinator › alerts | Late alerts go to every Coordinator with no owner or "I'm on it" | new |
| PM4-22 | P2 | Coordinator › Requests | "A family is cancelling. Consider a call": no contact route and no save offer to make | new |
| PM4-23 | P2 | Admin › Staff, Payroll | Coordinators are not on payroll though Q-18 decided they are | Q-18, B-121 |
| PM4-24 | P2 | Parent › Today, Timetable sheet | Complaint and Change time live only on the Account learner card, not on the class | new |
| PM4-25 | P2 | Learner › Homework | Old homework never closes ("1 of 33 done") | B-199 (extends) |
| PM4-26 | P2 | QC › Today tiles; office | "Due 0" while 6 reports are overdue; weekly reports can stop for weeks unseen (7 Dec card on 25 Dec) | new |
| PM4-27 | P2 | QC, Parent, Learner | Course complete and next course | B-050 (raised from P3) |
| PM4-28 | P2 | Parent › makeups | The parent cannot choose the makeup time | B-039 (carried) |
| PM4-29 | P2 | Parent › Account | Pause for travel or Umrah | B-044 (carried) |
| PM4-30 | P2 | Teacher › Students | No assessment result; the Teacher cannot score it (Q-25) | B-148 (carried) |
| PM4-31 | P2 | Coordinator | Clock-change clash check must land before 28 Feb 2027 | B-043 (date added) |
| PM4-32 | P3 | Demo, Teacher › Students | Demo progress goes backwards (Lesson 7 in Nov and Dec); Students says "Next: Mon" while the class is live | B-242, B-063 |
| PM4-33 | P3 | Learner › Progress | "Tajweed" stars for a Qaida learner | B-151 (pairs) |
| PM4-34 | P3 | Admin › Overview | No renewals due, cancelling or churn numbers | new |
| PM4-35 | P3 | Parent › Today | Today does not show what to have ready (page, homework) or who teaches | B-194 (extends) |

---

## Top 15, in priority order

### 1. PM4-02: Cover, start or cancel a class from the monitor (P0; B-035, B-036, B-037)
*As a Coordinator I want to fix a late or teacherless class from its card, so that the child still gets the class or a fair makeup.*
- A late or "Teacher not in" card shows **Assign cover**. It lists free Teachers and QCs on shift with the same gender rule (B-005). The cover person is notified, sees the class in Today, and payroll pays them for it (B-015).
- **Cancel by academy** sets the class to cancelled-by-academy, creates a `makeup_credits` row with reason `academy` that expires in 7 days (docs/03), notifies the family ("We're sorry, … didn't run. A makeup is on us"), and notifies the team.
- **Message family** opens the learner's chat.
- The alert text no longer says "Send a cover QC" unless the Assign cover action exists.
- Works in demo mode and against Supabase; 360 x 780 fit.

### 2. PM4-05: A class we fail to run makes the family whole automatically (P1; B-037, B-169)
*As a Parent I want to be told and credited when the academy misses a class, so that I never pay for a class that didn't happen.*
- A class with no start (no link or in-app start) by +20 min (the absent setting) becomes "Not run (academy)" at its end time. A credit is made, the family is notified, and the Coordinator monitor shows it.
- The parent's "Please wait" dialog, after +10 min, says "The office has been told" instead of only "Check again".
- QC marks the Teacher Excused or Absent → a makeup credit within 7 days (Q-27), and the family is told.
- The credit shows in the parent Account and in the Coordinator Requests.

### 3. PM4-01: Add a learner after sign-up (P0; B-023, B-024)
*As a Parent I want to add my second child from Account, so that both children learn without a new account.*
- **Account › Add a learner** reuses the learner form, with the 5-learner limit and the female-team rule (B-011).
- The new learner goes to Allotment with "Existing family" on the card.
- After confirmation, the bill shows the new line pro-rated. The Stripe subscription is updated (B-024), and owner Stripe run (e) passes.
- The module `parent_add_learner` hides it when off.

### 4. PM4-03: A family record for the office (P0, new)
*As a Coordinator I want to search a family and see everything about it on one page, so that I can answer a parent and act without going to the database.*
- **Families** search (parent name, learner name) for the Coordinator and Admin.
- The family page shows:
  - each learner's team, times (family time and PKT), status, credits and time changes left;
  - billing state (paid, overdue with grace date, held, cancelling with end date);
  - notices, open requests and complaints, consents;
  - an "Open chat" link per learner.
- No phone or email is shown to Coordinators unless the owner decides otherwise (Q-O3). Admin sees what RLS allows.
- Actions here: book makeup, a 3rd time change (PM4-20), credit or refund (PM4-12), change home time zone (PM4-04).
- RLS: office only; checked by an access probe.

### 5. PM4-07: No child is taught by an unchecked adult (P1; B-028, B-029)
*As the Admin I want a Teacher or QC with missing checks to be refused for any team, so that no child is taught by an unvetted adult.*
- Staff person › **Checks**: ID, 2 references, teaching test, police certificate (date and expiry), safeguarding training (date).
- `confirm_allotment`, the team editor and cover assignment refuse an incomplete person, with their name and the missing check.
- Staff list rows show "Checks complete" or "2 checks missing". Overview lists checks expiring within 30 days.

### 6. PM4-15: UK payments gate before 1 Jan 2027 (P1, process)
*As the owner I want proof that cancel, pre-contract summary, notices, express start and refunds work, so that we can take UK payments lawfully from 1 January.*
- QA re-verifies B-009, B-016, B-017, B-018, B-020 and B-021 and marks each verified or reopened.
- The owner's Stripe test runs O8 (a) to (d) are done.
- Until both are done, the UK checkout stays off. A Settings switch "Take UK payments", off by default, shows "Opening soon" on Pay to start.

### 7. PM4-13 and PM4-08: Safeguarding cases are worked, and parents can report (P1; B-027)
*As the safeguarding lead I want each concern to have a status, an action log and a 24-hour alert, so that no concern sits unread.*
*As a Parent I want a visible "Report a concern" in Account, so that I can raise a worry about staff without using their chat.*
- Statuses new / in review / referred / closed, and a log that cannot be edited or deleted.
- An alert to the lead, deputy and every Admin if a concern is unopened after 24 h.
- **Account › Report a concern** card for parents, with no learner preselected and a picker of their learners.

### 8. PM4-09: Holidays and Ramadan before 8 Feb 2027 (P1; B-041, B-042)
*As the Admin I want to set Eid and holiday dates and a Ramadan period, so that families aren't charged for days off and staff get the Ramadan timetable.*
- Settings › Holidays: add or remove a date with a name. Existing classes on that date are cancelled; the family and team are told; a credit or makeup is given per the owner's rule (Q-O6).
- Ramadan period: time changes inside it don't count toward the 2 a month, and the family sees a "Ramadan timetable" note.
- Built and verified before 1 Feb 2027.

### 9. PM4-11: Staff can say "I can't make tonight" and ask for leave (P1; B-035)
*As a Teacher I want to tell the academy before my shift that I can't come, so that a cover is arranged and the family isn't left waiting.*
- Profile › **I can't make it**: tonight or dates, and a reason. It goes to every Coordinator and marks the person's classes "Needs cover" on the monitor (feeds item 1).
- Leave for future dates needs Coordinator approval, and the decision is notified.
- Payroll treats approved leave per the owner's rule (Q-O5).

### 10. PM4-06: The team is told when a learner's classes stop or restart (P1, new)
*As a Teacher and QC I want to know when a learner's classes pause, resume or end, so that I am not waiting for a child who isn't coming.*
- `pause_family`, `resume_family` and cancellation at period end notify the team: "Aisha's classes are paused from {date}" or "… resume {date}" or "… end on {date}". There is no payment detail.
- The parent's Today shows "Classes are paused: payment failed. Update your card" instead of "No classes today".
- The Coordinator sees how long the seat has been held while paused. The release rule is set by the owner (Q-O7).

### 11. PM4-04: A family can change its home time zone (P1; extends B-056)
*As a Parent moving from the UK to Canada I want to change my home time zone, so that classes stay at the same local time and staff see the right times.*
- Account › Your details › Home time zone. A change asks "Keep class at {local time} in {new zone}?" and shows the new PKT time. It must fit the team's free slots, or else go to the Coordinator.
- Patterns store the family's zone, not the shift's (B-056).
- Travel note: when the phone's zone differs from home, Today shows "Home time: 6:00 PM London (you're in Lahore: 11:00 PM)".

### 12. PM4-12: Credits and goodwill refunds from the family record (P1, new)
*As the Admin I want to give a family a class credit or a part refund with a reason, so that I can make things right without the Stripe dashboard.*
- On the family page (item 4): **Give a credit** (classes, or an amount off the next invoice) and **Refund** (amount up to the last payment, with a reason). Both are stored and shown in payments and on the parent's Billing card.
- An audit row for each, with who and why.
- The limits on who may refund, and how much, come from the owner (Q-O4).

### 13. PM4-10: Never one adult alone with a child (P1, new)
*As the safeguarding lead I want the app to flag a class running with only one adult, so that no child is alone with one adult.*
- If after 5 minutes of a live class only one of the Teacher or QC has joined, the QC card, the Teacher card and the monitor show "One adult only".
- The Coordinator gets an alert, and the case is logged for the lead's weekly view.
- What the app does next (end the class, or allow it with the parent present) follows the owner's decision (Q-O1).

### 14. PM4-17: Per-child progress for parents, including the monthly report (P2, new; extends B-149)
*As a Parent of three I want one progress page per child, with the month's summary, so that I can see each child moving forward.*
- Reports › choose a child → the Progress page (journey, level, "Up to", stars, last weekly, assessment). It is the same widget as the learner's Progress.
- **Monthly** tab: the built monthly reports, with a PDF.
- Daily list filtered by child (B-149).

### 15. PM4-18 and PM4-16: One true status on Home and Today (P2; extends B-129)
*As a Parent I want Home and Today to say the same thing about tonight's class and my payment, so that I know what to do.*
- The Home card uses the same status as Today: "Starts in", "Waiting for the QC", "Live: Join", "Not run: credited".
- A "Payment failed: update your card by {date}" banner on Home and Today while the family is overdue.
- A test checks that the Home and Today status strings match for each state.

---

## Questions for the owner

I did not invent any rule or price. Each question below needs the owner's answer before the matching item can be finished. A recommended default is given only where docs/03 already points to one.

- **Q-O1. One adult with a child (PM4-10).** docs/03 says "never one adult alone".
  - If the Teacher or the QC is missing after 5 minutes, should the class (a) not run and become an academy makeup, (b) run only if the parent stays in the room, or (c) run with a Coordinator joining as the second adult?
- **Q-O2. Who may give credits and refunds (PM4-12)?**
  - Coordinator: credits only? Admin: refunds?
  - Is there an amount above which a second approval is needed?
  - Is a missed class credited as a makeup class, or as money off the next invoice, or does the family choose? (docs/03 allows either.)
- **Q-O3. Can a Coordinator see a parent's phone or email?** docs/03 says "staff never see parents' phone numbers or emails". The cancellation notice says "Consider a call".
  - Are Coordinators office staff who may call (PM4-03, PM4-22), or is chat the only route?
- **Q-O4. Save offers (PM4-22).** When a family cancels, may the Coordinator offer anything? For example:
  - a time change outside the 2 a month;
  - a pause;
  - a discount (which and how much?).
- **Q-O5. Pay when classes don't run for the family's reasons.** docs/03 says learner no-shows are paid.
  - Is that the same for a parent cancelling under 12 hours, and for classes cancelled because the family is paused for non-payment?
  - Is approved staff leave paid (PM4-11)?
- **Q-O6. Holidays (PM4-09).** For each holiday, should cancelled classes:
  - become a makeup;
  - be credited on the next invoice;
  - or are holidays priced into the monthly fee (no credit)?
  - Which days are academy holidays in 2027: Eid ul-Fitr how many days, Eid ul-Adha how many, any others?
  - Is there a Ramadan timetable, and are its time changes free?
- **Q-O7. Seat while paused for non-payment (PM4-06).** How long do we hold a paused family's team and time before giving the seat to a waiting learner?
- **Q-O8. Consent withdrawn (PM4-14).** When a parent withdraws "Terms, privacy and use of details" for a learner, do classes stop at once, at the end of the paid month, or after the Admin's call? Is the family refunded for the rest of the month?
- **Q-O9. A third time change (PM4-20).** Is the 3rd change in a month free if the Coordinator approves, or is there a fee?
- **Q-O10. Moving country (PM4-04).** If a family moves from GBP to USD or CAD, does the price and currency change at the next renewal, and who decides?
- **Q-O11. Course completion (PM4-27).** Who marks a course complete: the QC, the Teacher, or both? Does the family get a certificate, and does the price change between courses (for example Hifz)?
- **Q-O12. Monthly report (PM4-17).** Should it go out on the last day of the month (docs/03) or the 1st (today's job)? Does it need the QC's note or approval before it is sent?

---

## Checklist audit (owner's design checklist, `docs/team/checklists/design_1000.txt`)

**My areas** (from `docs/team/checklists/README.md`):
- Onboarding and first use: 226–250;
- Help and support: 401–425;
- Notifications and email: 426–450;
- Trust, accounts and commerce: 751–875.

**Scope.** The learning side only: Parent, Learner, Teacher, QC, Coordinator and Admin. A gap that is already in this report or the backlog cites that id; it is not written out again. Where a fix needs a rule or a text from the owner, the entry says so and points to a question. Item numbers are the checklist's own ("design #n").

### Summary

| Severity | Gaps (entries) |
|---|---|
| P0 | 0 |
| P1 | 4 |
| P2 | 24 |
| P3 | 17 |
| **Total** | **45** (one entry can cover several numbers; #429 and #841 share one fix, B-019) |

**Top 5 from the checklist:**
1. **#764/#765 (P1):** Admin and Coordinator accounts can read every child's data, chat and payroll with only a password. Require two-factor sign-in for office roles.
2. **#429/#841 (P1, B-019):** Receipts and the legal notices exist only inside the app, and the UK subscription rules start on 1 Jan 2027.
3. **#782 (P1, B-033):** Self-service deletion erases the invoices and records the academy must keep.
4. **#407 (P2, new):** A parent has no "Contact the academy" for billing or general questions. Their only routes are the team chat or a complaint.
5. **#437 (P2, new):** Chat pushes put the message text, often about a child, on the lock screen.

### Onboarding and first use (226–250)

**What applies:** parent sign-up and the 3-step onboarding, then the path to the first class (team, pay, assessment). The first sign-in of staff and learners.

**Gaps**

| # | Sev | Where | Exact fix |
|---|---|---|---|
| 233 | P2 | Parent › Today / Account after onboarding (`parent_home_screen.dart` `ParentTodayEmpty`) | Add a "Your first steps" card until the first report is sent: ✓ Details sent → Team chosen → Pay to start → Assessment class {date, time} → First report. Each step is ticked from the existing data (enrollment status, payment, first session, first sent report). |
| 238, 427 | P2 | `core/push.dart:37-42`: `register()` asks for push permission straight after sign-in | Ask for permission at a moment of value. For a Parent: after "Save and send to a coordinator", with "Allow notifications so we can tell you when your team is ready". For staff: at the first sign-in, with the reason "class alerts". If it is refused, show a quiet "Turn on notifications" row in the bell screen. |
| 240 | P2 | Course milestone | = PM4-27 (B-050). |
| 241 | P2 | `features/parent/onboarding/onboarding_controller.dart`: the draft lives only in memory | Save the onboarding draft (step, country, learners) on the phone after each change. Restore it at the same step when the app is reopened. Clear it on submit or sign-out. |
| 243 | P3 | Onboarding steps 1–3 | Add a "Questions?" link on each step to Help (#402) and Contact (#407). |
| 246 | P2 | Account: the time zone, phone and learner details cannot be edited after onboarding | = PM4-04 and B-119 ("Your details"). Add editing a learner's name and level to B-119's criteria. |
| 250, 450 | P3 | No measurement of drop-off or opt-outs | Count onboarding steps reached and submitted, push permission granted or refused, and notification types turned off. Show them as Admin numbers, aggregated with no personal data. Needs the owner's OK to collect usage data (Q-O13). |

**Met:** 226, 227, 228, 230, 234, 235, 236, 237, 239, 244, 245, 247, 248, 249.

**N/A:**
- 229: there is no tour.
- 231, 232: no sample data or templates for a family's own account (demo mode covers try-out).
- 242: there is no other tool to import from.

### Help and support (401–425)

**What applies:** help for families and staff inside the app, contact routes, complaint status and feedback.

**Gaps**

| # | Sev | Where | Exact fix |
|---|---|---|---|
| 402, 403, 422 | P2 | No help anywhere on the learning side (the only help is the "i" buttons) | Add an **Account › Help** page, with a search box, for families. Task articles: Join a class, When the class hasn't started, Cancel a class and makeups, Change time, Pay and invoices, Cancel the subscription, Learner login, Report a concern. Add **profile › Help** for staff: Start a class, Attendance, Daily report, Weekly report. The text is drafted by us and approved by the owner (like Q-42). |
| 407 | P2 | Parent › Account: no "Contact the academy" | Add a "Contact the academy" card with a topic (Billing, Classes, Something else). It creates a request routed per Q-30 (billing and other go to a Coordinator, B-203), shows the reply time, and appears in the parent's requests list. It is not the team chat. |
| 412, 423 | P3 | No "Report a problem" | Add profile › Report a problem: free text, an optional screenshot, and, if the user allows, the app version, phone model and role. It goes to the Admin as a request. |
| 414 | P3 | No outage notice | Add Admin › Settings › Notice banner (on or off, text). It shows on Home and Today for every role, e.g. "Google Meet is having problems tonight. Your QC will start classes in the app." |
| 418 | P3 | No "What's new" | Show a one-time "What's new in this version" sheet after an update, with 3 lines at most, written by the lead at release. |
| 420 | P2 | The family cannot rate a class | After a class whose report is sent, show the parent "How was today's class?" (1–5 and an optional note). It goes to the QC scorecard and the Teacher scorecard (B-049), and a 1–2 rating opens a request to the QC. Whether ratings affect pay or probation is for the owner (Q-O14). |
| 424 | P3 | English only | Owner question Q-O15: do families or staff need help or key screens in Urdu? |
| 425 | P3 | Admin › Overview | Add a "Complaints this month by category" line, so repeated problems become backlog items. |

**Met:**
- 401 ("i" info buttons);
- 408 (a reply within 48 hours; "a team within N days");
- 409 (complaints escalate QC → Coordinator → Admin);
- 411 (a complaint carries the learner and the class week);
- 413 (Account › Complaints with status);
- 419 (price change notices, B-018);
- 421 (the family is told when a request or complaint is resolved).

**N/A:**
- 404, 405, 406, 415, 416: these come with the help pages in #402.
- 410: there is no chat widget.
- 417: a phone app has no keyboard shortcuts.

### Notifications and email (426–450)

**What applies:** in-app and push notices for every learning role. There is no email yet (B-019).

**Gaps**

| # | Sev | Where | Exact fix |
|---|---|---|---|
| 428, 430 | P2 | No notification settings | Add **profile › Notifications** with on/off per type: class reminders, class started, daily reports, homework, chat, and for office roles, alerts. Billing, legal notices and safeguarding cannot be turned off; they are shown greyed with "Always on". The choice is stored on the server, and `private.notify` skips pushes that are off but keeps the in-app row. |
| 429 | P1 | No email channel | = B-019 (reopened, Batch 4). Add to its criteria: #440 one-click unsubscribe for non-legal mail, #442 narrow-screen layout, #443 plain-text part, #444 dark mode check, #445 one action per email, #446 the sender name "Rattil Academy". |
| 431 | P2 | Teacher and QC sleep in the Pakistan daytime. Office reminders (`'reminder'`), "remarks missing" and chat pushes arrive at any hour | Add a quiet time per staff member (default 9 AM–5 PM PKT, changeable). Non-urgent pushes are held until it ends. Class-now alerts (class started, Teacher waiting, late start) are never held. The in-app row is written at once. |
| 432 | P3 | Class reminder title uses 24-hour time (`to_char(..., 'HH24:MI')` in `queue_class_reminders`, `supabase/migrations/20261221000100_learners.sql:205`) | Use 12-hour time ("6:00 PM") per Q-16. |
| 433 | P3 | A parent of 3 gets 3 "starts in N minutes" and 3 "has started" pushes a night | For siblings in back-to-back slots, send one reminder: "Aisha, Yusuf and Maryam have classes from 7:55 PM". Keep one "started" push per class, because each has its own Join. |
| 437 | P2 | Chat push body is the message text (`left(new.body, 120)` in `private.notify_chat`, `20261222000200_teacher_workspace.sql:152-153`) | Push only "New message about {learner}", with no text. The full message shows in the app. The safeguarding pushes already do this. |

**Met:**
- 426;
- 434 (B-153);
- 435 (read state is on the server);
- 436 (the bell list);
- 438, 439 (no promotional pushes; Q-41 limits the banners);
- 441 (specific titles, e.g. "Daily report for Aisha");
- 447 (reminders only for classes still scheduled);
- 448 (B-154).

**N/A:**
- 440, 442, 443, 444, 445, 446: there is no email yet; these were added to B-019 above.
- 449: class notices are time-bound, so a snooze does not fit them.

### Sign-up and login (751–775)

**What applies:** parent email and password sign-up, learner username and PIN, staff invite and sign-in, sign-out, deletion.

**Gaps**

| # | Sev | Where | Exact fix |
|---|---|---|---|
| 760 | P2 | Staff have no self-service password reset | = B-115 (Q-28 decided; needs the email account, Q-06). |
| 761 | P3 | `core/router.dart:45`: a signed-out user who opens a deep link (e.g. a notice) is sent to `/` and the target is lost | Keep the target in a `from` parameter, and go there after sign-in if it is inside the role's area. |
| 764, 765 | P1 | Admin and Coordinator have full access to children's data, chat, money and payroll with a password only | Require two-factor sign-in (an authenticator app through Supabase Auth MFA) for Admin and Coordinator, with recovery codes shown once. Offer it to Teachers, QCs and Parents. |
| 766, 767, 768 | P3 | No list of signed-in devices | Add profile › Signed-in devices (from the device tokens) with "Sign out other devices". Ending employment already blocks sign-in (B-030). |
| 769, 763 | P2 | The learner PIN is 6 digits and is a Supabase password | Lock a learner username for 15 minutes after 5 wrong PINs (server side). Confirm the hosted Auth rate limits and "leaked password protection" are on (tech-stack to check; owner setting). |
| 774 | P2 | No email change | = B-119: an email change needs confirmation from the new address. |

**Met:**
- 751 (name, email, password; the mobile number is optional);
- 759 (saved session; B-061 re-reads the role);
- 762 (no maximum password length);
- 770 (the sign-in error does not say whether an account exists);
- 771 (profile › Sign out, with a confirm);
- 772 (Learner view on the parent's phone);
- 773 (a reader who enrols keeps their account, B-118);
- 775 (Account › Delete account).

**N/A:**
- 752, 753, 754, 755: the owner chose email and password for parents and staff and a username and PIN for learners (B-251). Add other methods only if sign-in problems show up.
- 756, 757, 758: no one-time codes are used.

### Privacy and security (776–800)

**What applies:** what families are told, and what they can see, download and delete. The engineering items belong to the code and tech-stack reviews.

**Gaps**

| # | Sev | Where | Exact fix |
|---|---|---|---|
| 781 | P2 | "Copy my data" puts personal data on the clipboard | = B-195: a JSON file through the share sheet (Q-33). |
| 782 | P1 | Delete account erases invoices, attendance and safeguarding evidence | = B-033 / B-034 (G12). |
| 783 | P2 | Account › Your data states only "recordings deleted after 30 days", which is also wrong today (PM4-19) | State each retention period in plain words: chat and reports while the account is active plus 12 months, invoices as long as tax law requires, recordings only if bought. Use the owner's retention policy text (B-059 / Q-11). |
| 787 | P2 | `features/parent/account_screen.dart:450-455`: Delete account asks only to "Type DELETE". Admin End employment and price changes need no re-check | Ask for the account password (or a fresh sign-in) before Delete account, End employment, Change role, and Save prices. |
| 795 | P2 | A Google Meet link is a permanent key to a family's room | = B-009 (awaiting QA re-verify) and R2. Add to it: a saved link older than the owner's limit is offered as "Make a new meeting" only. |
| 798 | P2 | No audit screen for the Admin | = B-058. |
| 799 | P3 | No route to report a security problem | Add an "About › Report a security problem" line with the academy's security email (the owner gives the address). |
| 800 | P3 | No breach plan in the app | Add an Admin notice template ("What happened, what data, what we did, what you can do") that can be sent to chosen families as a legal notice (B-018). The wording is for the owner and the lawyer (Q-09). |

**Met:**
- 776 (only what classes need; the mobile number is optional);
- 777 (the consent wording and the "Your data" card);
- 779 (recording consent is unticked);
- 780 (Account › Consents and Your data);
- 786 (the PIN and password are hidden);
- 796 ("Your parent can see these messages too", "Only the safeguarding lead and deputy read it");
- 797 (chats and reports are private to the family and team).

**N/A:** 778, because there are no cookies in the app.

**Owned by the code-reviewer and tech-stack-reviewer reports (not re-audited here):** 784, 785, 788, 789, 790, 791, 792, 793, 794.

### Ecommerce and product pages (801–825)

**N/A:** 801–825. There are no product pages or cart. Their intent is covered elsewhere:
- the price is shown in onboarding;
- the monthly total and the sibling discount are on the review step and the Billing card (see 851, 854).

### Checkout and payments (826–850)

**What applies:** "Pay to start" (pre-contract summary, then Stripe Checkout), failed payments, refunds.

**Gaps**

| # | Sev | Where | Exact fix |
|---|---|---|---|
| 830 | P2 | No VAT line | = B-040 (when the academy registers; G13). |
| 831, 833 | P3 | Payment methods depend on the Stripe account | Owner to confirm that Apple Pay, Google Pay and (for Ireland) SEPA are switched on in Stripe Checkout (Q-O16). |
| 840 | P3 | `account_screen.dart:289`: "Payment failed. Update your card…" with no reason | Show Stripe's decline reason in plain words ("Your bank declined it", "Card expired", "Not enough funds"), with **Update card** as the first button on the card while overdue. |
| 841 | P1 | No receipt or notice by email | Same fix as #429 (B-019). Until it lands, the owner can turn on Stripe's own email receipts (Q-O16). |

**Met:**
- 827 (three steps, then one summary);
- 828 (Stripe Checkout has no outside links);
- 829 (the pre-contract summary);
- 836 (Stripe);
- 837 ("Agree and pay £X");
- 838 (duplicate-payment handling, O8 b);
- 839 (the team and the onboarding stay held after a failed payment);
- 843 (the 14-day cooling-off);
- 844 (cancel in 3 taps);
- 845 (cooling-off refund in the app);
- 846 (refund notice);
- 850 (the sibling discount is applied automatically).

**N/A:**
- 826: classes need a family account; guest giving is in Donations.
- 832, 834, 835, 842, 847, 848, 849: there is no shipping, address, re-order or promo code.

### Subscriptions and honest patterns (851–875)

**What applies:** the monthly class subscription.

**Gaps**

| # | Sev | Where | Exact fix |
|---|---|---|---|
| 856 | P2 | No pause | = PM4-29 (B-044). |
| 857 | P2 | No plan changes online: add a learner, stop one learner, 30 ↔ 45 minutes, teacher gender | Add learner = PM4-01 (B-023/B-024); stop one learner = B-025. New: Account › learner › **Change plan** (class length, teacher gender) as a request to the Coordinator. It shows the new monthly price before sending, and the change starts at the next billing date (owner to confirm the timing, Q-O17). |
| 858 | P2 | Proration is not explained | = B-024 / B-084. Add to their criteria the line "You pay {amount} now for the rest of {month}, then {monthly} from {date}". |
| 860 | P3 | No warning before a card expires | Handle Stripe's card-expiring event: a notice and a push 14 days before, with "Update card". |
| 862 | P3 | Makeup credits left are not shown before cancelling | = B-189. |
| 872 | P2 | The app shows a new price before its date | = B-085. |

**Met:**
- 851 ("a month", "on the 1st");
- 854 ("next payment 31 Dec");
- 855 (cancel in the app);
- 859 (Manage card and invoices);
- 861 ("Change time (n left)");
- 863 (no pre-ticked paid extra, D1);
- 864;
- 865 (the hold date is real);
- 866, 867, 868, 869;
- 870 (free Read side vs paid classes);
- 873 (a short summary before payment);
- 874 (Raise a complaint);
- 875 (Copy my data stays available while cancelling).

**N/A:**
- 852, 853: there is no trial (Q-32).
- 871: the plan is monthly only, with no annual plan.

### Extra questions for the owner from the checklist audit
- **Q-O13.** May we collect anonymous usage counts (onboarding steps reached, notification opt-outs) to see where families drop off (#250, #450)?
- **Q-O14.** If parents rate classes (#420), may the ratings count in Teacher probation and scorecards, or are they for the QC's follow-up only?
- **Q-O15.** Do families or staff need help pages or key screens in Urdu (#424)?
- **Q-O16.** In the Stripe account: are Apple Pay, Google Pay and SEPA (Ireland) on, and may Stripe's own email receipts be turned on until our emails are live (#831, #833, #841)?
- **Q-O17.** When a family changes class length or teacher gender, does the new price start at once (prorated) or at the next 1st of the month (#857)?
