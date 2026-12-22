# Rattil review 3: Office (Coordinator and Admin)

P0 0 · P1 19 · P2 48 · P3 8

## Top 10

1. **P1 Make dialogs and sheets solid and fix cramped form fields**: System: see-through dialogs; fields and floating labels collide (Invite, Team, Pay, Plan prices).
2. **P1 Fix the unreadable selected chip**: System: black on black in Allotment times and Modules filter.
3. **P1 Show time zones for the office**: Family time and Pakistan time on monitor, allotment and makeups; ask the owner where office staff sit.
4. **P1 Make office screens live, and make notices open their target**: Realtime or 30-second refresh; tap a notice to open the class or complaint; filter notices per person.
5. **P1 Make payroll and attendance sheets agree**: Every team listed; pay lines use the sheet's class counts (66 vs 31 today).
6. **P1 Make QC scores agree with their class lists**: One query per period; count only classes already due.
7. **P1 Split Settings and confirm risky switches and prices**: Groups and sub-pages; confirm with the effect before saving.
8. **P1 Rename the two "late" rules**: "Learner/teacher late after" vs "QC started late after".
9. **P1 Book makeups from the team's free slots**: A slot list before the Use-by date, in family time, instead of stock pickers.
10. **P1 Staff lifecycle and safe team changes**: Person page (status, resend, role, team, pay, modules, end); confirm team changes with learner and gender impact.

## Across every office page

- **P1 Selected chips are unreadable**. Problem: A selected ChoiceChip shows black text on a black pill. Seen on the Allotment time chips ("6:00 PM ★") and the Modules role filter ("Everyone"). Change: In theme.dart set the chip's selected label colour to white for ChoiceChip too (ChipThemeData.secondaryLabelStyle with color white, or a resolved labelStyle that Flutter uses for ChoiceChip). Add a golden test of one selected ChoiceChip.
- **P1 Dialogs and sheets are see-through**. Problem: Every dialog and bottom sheet uses the same thin glass as cards. The list behind shows through the text (Remind QC, Pay, Invite staff, Change team, Plan prices, Bonus, the pay-line sheet). Change: Give dialogs and sheets a near-solid surface: white at 92-96% with a 24px blur and a darker scrim (black 35%). Cards can stay clear glass.
- **P1 Form fields in dialogs collide**. Problem: Fields are stacked with no gap. Each floating label sits on the edge of the field above (Invite staff, Change team, Pay, Plan prices). "Female teacher +" is cut to "Female...". Change: Put a 12px gap between fields. Use Style A labels above the field (small ink2 text), not floating labels. Plan prices: a small table with columns "Price" and "Female teacher extra".
- **P1 Times have no time zone**. Problem: The office sees every time in the device's zone with no label: class monitor, allotment time chips, makeup booking. Families are in the UK, Ireland, US and Canada; Teachers and QCs are in Pakistan. Change: Show both where it matters: "9:00 PM UK · 2:00 AM PKT". Add one setting "Show office times in" (Pakistan / UK). Question for the owner: where do Coordinators and the Admin work from?
- **P1 Office screens do not update by themselves**. Problem: The class monitor, complaints and notifications load once. The 30-second timer only re-works the stage labels; it does not fetch new data. A Coordinator will not see a QC start a class until they pull down. Change: Use Supabase realtime on sessions, requests and notifications, or refetch every 30 seconds while the tab is open. Show "Updated 9:01 PM" under the date bar.
- **P2 Number inputs use a big text box**. Problem: Setting edits and the bonus amount open a 2-line text area with label "Now 12" and a normal keyboard. Change: One-line number field, numeric keyboard, unit as suffix ("hours", "%", "$"), current value filled in, min and max shown under it.
- **P2 Card edges do not line up**. Problem: Headings start at 12px, cards at 24px (list padding plus card margin). Staff rows have no card at all, teams do. Change: One page gutter of 16px. Cards use margin 0 inside lists with 10px gaps.
- **P2 Status pills are hard to read and colours mean different things**. Problem: "Upcoming" and "Due in 19h" are grey on grey (about 2:1 contrast). "With QC" is green, which reads as "done". The attendance-sheet warning is mint green. Change: Four pill styles only: neutral (ink on white), warn (orange), bad (red), good (green, only for finished). Due under 24h = warn, overdue = bad.
- **P2 Plurals are wrong**. Problem: "1 learners", "1 late starts", "1 reports overdue", "1 complaints overdue", "1 makeups". Change: Use one plural helper (intl Intl.plural) everywhere.
- **P2 Date and time formats are mixed**. Problem: 12-hour ("9:00 PM") next to 24-hour ("21:27", "17:00"). UK dates ("22 Dec") next to US ("Dec 22 4:11 PM", date picker "Tue, Dec 22"). Change: One format: "Tue 22 Dec, 9:00 PM" (en_GB). Set the app locale to en_GB.
- **P2 Material date and time pickers**. Problem: Makeup booking opens the stock Material pickers: Sunday-first, US header, solid white, not Style A. Change: Replace with a Style A sheet that lists free slots (see Requests). If a picker stays, set en_GB locale and glass surface.
- **P2 Office app bar is crowded; sign out is one tap**. Problem: Quran, Donate, bell and Sign out sit on every office page. Sign out has no confirm. Change: Office roles: bell plus a profile button. Put Quran, Donate and Sign out in the profile menu; confirm sign out.
- **P2 Cards that open a page are invisible to screen readers**. Problem: QC score cards have no button role (Playwright could not find them by role). Change: Wrap tappable cards in Semantics(button: true, label: ...) or use ListTile/InkWell with a label.
- **P3 Admin tab labels are 9.5px**. Problem: Six tabs force 9.5px labels, below the 11px minimum. Change: Five tabs max on phone: move Settings into the profile menu, or merge Classes and Quality.
- **P2 Demo numbers are hard-coded**. Problem: The demo dashboard says 1 open complaint; the Complaints list shows 3. Classes today is fixed at 4. Change: Work out demo dashboard numbers from the demo lists so the demo shows the real sync.

# Coordinator


## Classes monitor

Screenshots: shots/coord_t0.png, shots/c_classes_yesterday.png, shots/c_remindqc_dialog.png


### Header and day bar

Works: Clear "Today / Yesterday" label and arrows.

- **P3 No quick jump to a date**. Problem: Only one-day arrows. Change: Tap the day label to open a date sheet. Show the date too: "Today · Tue 22 Dec".

### Count tiles

Works: Big numbers, good colour for Live and Need attention.

- **P2 Tiles wrap 3 + 1 and the label is cut**. Problem: Fixed 100px tiles wrap on every phone. "Need atten..." is cut. Change: One row of four equal tiles (Expanded). Labels: "Classes", "Live", "Late or missed", "Done". Make the tiles the filter and drop the All / Needs attention control.

### Class cards

Works: Time, learner, team, teacher and QC on one card; Remind QC is one tap.

- **P2 Late start does not say how late**. Problem: "Late start" with no minutes. Change: "Late 6 min" in the pill, from late_start_minutes.
- **P2 Long names are cut**. Problem: "Maryam · Assessm..." Change: Put "Assessment" in a second pill, keep the name whole.
- **P2 No sign that a reminder was already sent**. Problem: Two Coordinators (or the Admin) can nudge the same QC twice. Change: After sending, show "Reminded 8:59 PM by Nadia" on the card and grey the button for 10 minutes.

### Remind QC dialog

Works: A suggested message is ready.

- **P2 "Leave it empty to send the suggestion" is odd**. Problem: The suggestion is shown as a quote, the field is empty. Change: Fill the field with the suggestion, editable. Button: "Send reminder".

## QCs scorecard

Screenshots: shots/coord_t1.png, shots/c_qcdetail.png


### Period switch and formula

Works: This week / Last week / Month is simple.

- **P2 The score formula is a tiny grey line**. Problem: "score = started on time, attendance and reports, minus overdue complaints". Change: Link "How the score works" to a sheet with the weights. Question for the owner: what weights?

### Score cards

Works: Worst first; meters and issue pills are scannable.

- **P1 Counts on the card and the detail disagree**. Problem: Sana: "3 classes", but the detail lists 5 classes in 21-22 Dec. "Started late 0" while today's Aisha card says "Late start". Change: Work out the card, the detail rows and the class list from one query for the same period. Count only classes whose start time has passed, and say so: "3 classes so far".
- **P2 Score 0 looks like a disaster on day 2 of the week**. Problem: A new week with 2 missed classes gives 0. Change: Show "–" until at least 5 classes have happened; show the trend against last week.

### QC detail

Works: Every number in one card, with the classes below.

- **P3 The Remind button covers the last class**. Problem: Floating button over the list. Change: Put Remind in the app bar or as a full-width bottom button.

## Allotment

Screenshots: shots/coord_t2.png, shots/c_allot_sheet.png, shots/s360_c_classes.png


### Queue

Works: One card per waiting learner with what matters: category, course, gender, country, wanted time, paid.

- **P2 No waiting time against the promise**. Problem: Settings promise a team in 7 days; the card does not show it. Change: "Waiting 2 of 7 days", warn at 5, bad at 7. Sort oldest first.

### Allot sheet

Works: Time chips, preferred time starred, matching teams, sibling hint.

- **P1 The selected time is unreadable**. Problem: Black text on black chip (see system issue). Change: Fix the chip theme.
- **P1 Family's payment trouble is not shown**. Problem: Zaid's family (Rahman) is on the Overdue list, but the sheet only says "Not paid yet". Change: Show "Family payment overdue · classes pause 25 Dec" in red above the teams. Question for the owner: may the Coordinator hold a team for an overdue family?
- **P2 Hold has no confirm and team load uses another unit**. Problem: "1/10 learners" here, "1 of 4 free" in Free slots. Change: Use one unit ("3 of 4 slots free at 6 PM"). Confirm: "Hold Team Bilal at 6:00 PM UK for 48 hours?"

## Requests

Screenshots: shots/coord_t3.png, shots/c_freeslots.png, shots/c_overdue.png, shots/c_book_date.png


### Tools row

Works: Free slots and Overdue families are one tap away.

- **P2 The tools look like filters**. Problem: Two small centred chips. Change: Two glass tiles with counts: "Overdue families · 1", "Free slots · 4".

### Makeups

Works: Clear count and Use-by date.

- **P1 Booking ignores the team's timetable**. Problem: Date picker then time picker: allows weekends, past times today and clashes; time is in the Coordinator's zone. Change: Open a sheet that lists the team's free slots before the Use-by date, in the family's time: "Wed 23 Dec, 5:30 PM UK". One tap books. Tell the family and the team.
- **P2 "Nothing here. All clear." under a makeup to book**. Problem: Contradicts the card above. Change: "No other requests."

### Overdue families

Works: Shows the pause date.

- **P2 Says "Message the parent" but has no button; uses "Stripe"**. Problem: Vendor name and no action. Change: "The card payment failed. We try again automatically." Add "Message" and show amount and days overdue.

### Free slots

Works: Shift and gender split.

- **P3 Only the UK/Ireland shift**. Problem: No North America shift in the demo. Change: Question for the owner: is there a North America shift yet?

## Complaints

Screenshots: shots/coord_t4.png, shots/c_complaint_detail.png


### Inbox

Works: Priority sort, due time, level pills.

- **P2 "Escalated" means two things**. Problem: A tab called Escalated (with others) and an "Escalated" status pill on items I must handle. Change: Tabs: "For me (3) · With others · Closed".
- **P2 Due time is grey**. Problem: "Due in 19h" looks disabled. Change: Warn colour under 24h, red when overdue.

### Complaint detail

Works: Timeline with staff-only notes is good; actions at the bottom.

- **P2 Escalation shows twice**. Problem: "Escalated (staff only)" and "Escalated" at the same minute. Change: One timeline row with the staff note under it.
- **P2 Priority is a bare flag icon**. Problem: Not clear it sets priority. Change: A tappable pill "Priority: High" in the header card.

# Admin


## Dashboard

Screenshots: shots/admin_t0.png, shots/a_dash3.png


### Number tiles

Works: The right numbers for a morning check.

- **P2 Tiles leave a dead column**. Problem: Fixed 160px tiles: an empty right gap on phones and an orphan tile. Change: 2-column equal grid on phones. Order: Classes today, Late or missed, Open complaints, Overdue families, Waiting for a team, Active learners.
- **P2 Tiles do nothing on tap**. Problem: You see "1 Overdue families" but must hunt for the list. Change: Each tile opens its list.

### Shortcuts

Works: Useful links.

- **P2 Complaints copy is wrong for the Admin**. Problem: "Escalated ones come to you after the QC and Coordinator" but the Admin's To handle shows items with the QC. Change: Admin tabs: "Escalated to me · All open · Closed".

### Revenue and free slots

Works: Revenue per currency, net of refunds.

- **P2 Bare rows, no context**. Problem: No card, no last month, nothing due. Change: A card per currency: this month, last month, failed payments. Free slots: one row per shift with a bar and the hire hint.

## Classes and Quality

Screenshots: shots/admin_t1.png, shots/admin_t2.png


### Shared with the Coordinator

Works: Same monitor and scorecards, so both see the same truth.

- **P3 Different tab names**. Problem: Coordinator "QCs", Admin "Quality". Change: Pick one: "QCs".

## Staff

Screenshots: shots/admin_t3.png, shots/a_staff2.png, shots/a_team_dialog.png, shots/a_pay_dialog.png, shots/a_invite_dialog.png


### Teams

Works: Teacher and QC per team, learner count.

- **P1 Changing a team's Teacher or QC has no safeguards**. Problem: No confirm, no warning that learners move, no gender check (families chose a female teacher), a teacher in another team can be picked. Change: Confirm: "3 learners move to Ustadh Bilal from their next class. 2 families asked for a female teacher." Block gender mismatches unless the Admin ticks an override.

### Staff list

Works: Role, gender, team and pay in one place.

- **P2 Rows wrap to 4-5 lines**. Problem: "missed class = salary ÷ academy default" in every row. Change: Two lines: "Teacher · Team Amina" and "$250 / month". Rule goes into the pay sheet.
- **P2 Avatars say "U"**. Problem: Initial taken from "Ustadh/Ustadha". Change: Skip honorifics for initials.
- **P2 Invite staff button covers the last row**. Problem: Floating button over pay. Change: Put "Invite" next to the Staff heading.
- **P1 No staff lifecycle**. Problem: No invited/active status, resend invite, change role, pause or remove. Change: Person page: status, resend, role, team, pay, modules, "End employment" (keeps history).
- **P2 Per-person module toggles are hidden**. Problem: Only in Settings > Modules > Set for one person. Change: Link "Modules for this person" from the person page.

### Pay and Invite dialogs

Works: Pay type, amount and missed-class rule in one place.

- **P2 Pay is in US dollars**. Problem: Staff are in Pakistan. Change: Question for the owner: pay in USD or PKR? Show the currency name, not only "$".
- **P2 Invite fills $250 by itself**. Problem: Easy to invite with the wrong pay. Change: Empty amount, required. Add a Team field. Question: should Coordinators be on payroll? Nadia has no pay.

## Payroll

Screenshots: shots/admin_t4.png, shots/a_payroll_built.png, shots/a_payroll_approve.png, shots/a_payline_sheet.png, shots/a_bonus_dialog.png, shots/a_attsheets.png


### Attendance sheets card

Works: Shows who has not submitted before pay.

- **P1 A team is missing**. Problem: "0 of 1 submitted" lists only Team Amina. Team Bilal had classes (and the flagged 2 Dec class). Change: List every team with classes in the month.
- **P1 Payroll and the sheet disagree**. Problem: Pay line: Ustadha Amina 66 classes. Sheet: 31 classes so far. Change: Build payroll from the same attendance rows as the sheet; show the sheet's number on the pay line.
- **P2 Mint green for a warning**. Problem: Not submitted is shown in calm green. Change: Warn colour and icon.

### No-join flag

Works: Good fraud check before approval.

- **P3 24-hour time**. Problem: "Wed 2 Dec, 17:00". Change: One format (system issue).

### Build and approve

Works: Draft, rebuild, approve, CSV.

- **P2 Status looks like a button; two black buttons**. Problem: "Draft" chip next to Rebuild and Approve, both black. Change: Status as text ("Draft, built 9:01 PM"). Approve = black, Rebuild = outline.
- **P2 "Approve anyway" has no reason**. Problem: Missing sheets can be skipped silently. Change: Ask for a reason and save it with the month.

### Pay line sheet

Works: Total and bonus/deduction.

- **P2 "Salary or classes" is vague; two dialogs for one bonus**. Problem: Amount then reason in separate dialogs. Change: Show "Salary $250 · 2 missed × $1.14 = −$2.27". One sheet with amount and reason.
- **P2 Missed class costs $1.14**. Problem: Academy default divides salary by 220 classes. Change: Question for the owner: is 220 right?

## Settings

Screenshots: shots/admin_t5.png, shots/a_set_video_both.png, shots/a_set3.png, shots/a_set7.png, shots/a_set_bottom.png, shots/a_plan_dialog.png


### Page structure

Works: Everything an Admin needs is here.

- **P1 One page about ten screens long**. Problem: Video, donations, scholars, recordings, consents, refunds, modules, prices, Read side, companion and rules in one scroll. Change: Settings home with groups: Classes, Money, People and access, Quran and companion, Rules. Each opens its own page with search.

### Switches

Works: Clear words under each switch.

- **P1 Big switches save at once, no confirm**. Problem: Google Meet off, Read the Quran off, a module off for everyone. Change: Confirm with the effect: "Turn off Google Meet? 4 classes today use it."
- **P2 Class recordings icon is an empty circle**. Problem: Looks like a radio button. Change: Use a record icon.
- **P2 Technical copy**. Problem: "LiveKit settings (see the README)", reciter URL patterns. Change: "In-app video is not set up yet. Ask your developer." Hide URL patterns behind "Advanced".

### Plans and prices

Works: All four currencies and the female-teacher extra.

- **P1 Price edit is cramped and has no preview**. Problem: 8 fields, cut labels, no confirm. Change: Table dialog, then a confirm: "New price for new sign-ups now; 12 families get a notice and pay it from their renewal on or after 22 Jan."

### Class and payment rules

Works: All numbers in one list.

- **P1 Two "late" rules**. Problem: "Minutes after start that count as late" (15) and "Minutes after start before a class counts as started late" (5). Change: "Learner or teacher counts as late after (min)" and "QC started the class late after (min)", side by side with one line of help each.
- **P2 No units or limits**. Problem: Sibling discount 500% is accepted. Change: Range per rule; unit shown.

### Read side and companion

Works: Review gate before reading is a good rule.

- **P2 Review is a free-text name**. Problem: No date or what was checked; switches stay on with "Demo (not a real review)". Change: Record name, date and text version. Question for the owner: should live builds block the switches until a real review is saved?
- **P2 Zakat metal prices typed by hand**. Problem: Can go stale. Change: Show "Last updated" and remind monthly.

### Donations, Scholars, Consents, Refunds, Modules

Works: Each sub-page works and explains itself.

- **P2 Zakat cause shows "Open" while Zakat is off**. Problem: Mixed message. Change: "Hidden until Zakat is on".
- **P2 Modules: "Inherit" and two controls per card**. Problem: Role view shows an everyone switch and an Inherit/On/Off control. Change: Words: "Same as everyone / On / Off". Show "Everyone: on" as text in role view.
- **P3 Scholars tabs are cut ("Conce...")**. Problem: Five tabs on a phone. Change: Scrollable tabs with a fade, or a segmented list.
- **P3 Consents have no search**. Problem: Fine now, slow at 200 learners. Change: Search by learner or family; filter "withdrawn".

# Other


## Notifications

Screenshots: shots/c_notifications.png


### List

Works: Icons by type, bold unread, Mark all read.

- **P1 Tapping a notice only marks it read**. Problem: No way to reach the class or complaint. Change: Each kind opens its target (class card, complaint, report, payment).
- **P1 Office sees family notices in the demo**. Problem: "Payment received. Thank you" and "Read the report in the Reports tab" for the Coordinator. Change: Per-role notices in demo; check the live query filters by the signed-in person.
- **P2 24-hour time; title time differs from the monitor**. Problem: "Class at 21:27" vs 9:15 PM on the monitor. Change: One format and one source time.

# Admin style and desktop layout

Phone glass is fine for checks and quick actions. For long sessions: see-through surfaces hurt forms and tables, background blobs change contrast, density is low, blur is costly on web. Proposal (owner to choose): "Style A Office": same ink, Inter, black pills, no yellow; solid 96% white surfaces on a flat warm grey, 13-14px tables, dividers not cards.

Desktop: <600px phone layout; 600-1024px side rail + two columns; >=1024px left sidebar with counts, top bar with search, date with UK and PKT time, bell, profile; tables with a right detail panel; dialogs as right drawers; Settings as groups on the left; Dashboard tiles + "Needs you now" queue + team timeline; Payroll as one table with sticky Approve.

# Questions for the owner

- Where do Coordinators and the Admin work? Which time first?
- Staff pay currency USD or PKR? Coordinator on payroll?
- Deduction divisor 220 right?
- Hold a team for an overdue family?
- QC score weights?
- North America shift?
- Block Quran switches until a real review?
- Reason required for "Approve anyway"?
- Admin style choice.
