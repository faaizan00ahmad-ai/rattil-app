# Business review, round 1

Reviewer: business-consultant. Read: CHARTER, docs 00–05, financial model, README, `app/lib`, `supabase/migrations`, `supabase/functions`, `seed.sql`. No earlier review or backlog exists.

## Verdict

The class-day loop is strong and close to what a real academy runs: allotment with gender and sibling rules, a timetable that holds the family's local time through clock changes, QC-started Google Meet classes, two-sided attendance, daily and weekly reports, placement assessment, three-level complaints with deadlines, office oversight of QCs, and attendance-based payroll. Contact details are kept out of chat, and RLS limits what each role sees.

The weak side is **money and law around the family's subscription**, and **safeguarding outside the class itself**. The app charges for things it does not deliver (an unbuilt recording add-on, learners still waiting for a team). It also has no lawful way to cancel a subscription, no cooling-off handling, no record of consent, no way to report a safeguarding concern, and no vetting gate on staff. In the UK these are launch blockers, because the new subscription rules start on 1 January 2027, the month we launch. Staff absence and cover are not handled at all, though they will happen in week one.

## Gaps (ordered by business impact)

### G1. Recording add-on is charged but not delivered (S)
- **Who it hurts:** Parent (pays £30/month for nothing); Admin (refunds, chargebacks, misselling complaints).
- **Why:** `learner_form_screen.dart` sells "Record classes · +30" and `quote_family` adds `recording_addon_prices` to the bill. README "Next steps 1" says recordings are not built, and classes run on Google Meet with no recording. Charging for a service you don't provide is a consumer-law breach. Every such family is also an easy chargeback.
- **Done when:** the recording option is hidden in onboarding unless an Admin setting `recordings_enabled` is on (default off). `quote_family` adds no recording fee while it is off. Existing enrollments with `recording_addon = true` show "Recording: coming soon, not charged" on the Billing card. Selling the add-on in the app itself should stay off on iOS anyway (see R6).

### G2. Families are billed for learners who have no team (S)
- **Who:** Parent (Rahman family pays for Zaid, who is "waiting for a team"); Coordinator (has to answer the complaint).
- **Why:** `quote_family` includes enrollments with status `awaiting_team`, so the family pays the full monthly fee for a child who gets no classes. This is the fastest way to lose trust and get refund requests.
- **Done when:** `awaiting_team` learners show on the Billing card as "Starts when a team is confirmed, not charged yet" with £0. When `confirm_allotment` runs, the learner is added to the Stripe subscription with a pro-rated charge for the rest of the month (see G7). The parent's Account shows "Waiting for a team. We will tell you within N days" (N is an Admin setting, default 7).

### G3. Meet rooms are reused across families (S, safeguarding)
- **Who:** Learner and Parent (child safety); Admin (liability).
- **Why:** `last_class_link` returns the team's most recent link from *any* learner. Start class offers "Use the last meeting again", so one Meet room can carry the Khan children and Ibrahim back to back. A family that keeps an old link can open another child's class, or sit waiting in it. A Meet link is a permanent key.
- **Done when:** a link is tied to one learner (or one family's siblings). `last_class_link` and saved links only offer links already used by the same enrollment or family. `set_class_link` refuses a URL in use by another family in the last 60 days, with "This room belongs to another family. Make a new meeting." The QC checklist on Start class says "Admit only the learner, parent and your Teacher."

### G4. Consent is ticked but never stored (S, compliance)
- **Who:** Admin (COPPA, UK Children's Code, Ireland age 16, all-party recording states).
- **Why:** The onboarding consent tick boxes (`onboarding_screen.dart` lines ~298 and ~306) are not passed to `submit_onboarding`, and no table holds consent. COPPA needs *verifiable* parental consent that you can prove. Recording needs consent you can show.
- **Done when:** a `consents` record per learner holds who gave it (parent id), when, what (`data_processing`, `recording`, `express_start` from G6), the policy version, and the app version. Onboarding can't be submitted without it, and the parent's "Copy my data" includes it. Admin can see it on the learner. Withdrawing recording consent turns the add-on off.

### G5. No lawful way to cancel a subscription; no renewal reminders (M, legal, launch blocker)
- **Who:** Parent; Admin (UK subscription rules from 1 Jan 2027).
- **Why:** The Account tab offers only "Manage card and invoices" (Stripe portal, if configured) and **Delete account**, which cancels at once and erases everything. The `cancel_subscription` request type exists but nothing uses it. docs/03 requires: cancel online in two taps, effective at the end of the paid month, a confirmation by email, a renewal reminder 7 days before each charge, and 30 days' notice of price changes. Nothing sends email (Resend is "planned"), but these notices must go to a durable medium.
- **Done when:**
  - Account → Billing → **Cancel subscription** → confirm screen ("Classes continue until {period end}. No more charges.") → Stripe `cancel_at_period_end`. The Billing card shows "Ends on {date}" with **Keep my subscription**.
  - An optional reason picker (price, time, teacher, moving, other) goes to the Coordinator for a save call.
  - Emails (Resend) for: cancellation confirmed, renewal in 7 days (amount and date), payment failed, classes paused, price change (30 days ahead).
  - Before payment, a pre-contract summary screen shows the price, renewal date, how to cancel and the cooling-off terms.

### G6. Cooling-off, express start and first-week guarantee are missing (M, legal and money)
- **Who:** Parent (UK and IE); Admin (refunds).
- **Why:** UK and IE families have 14 days to cancel. If classes start inside that window, the academy can only keep the value of classes taken, and only if the parent made an express request. Without the tick box, the academy may have to refund in full. docs/03 also recommends a "first-week guarantee: refund minus the assessment class".
- **Done when:** onboarding (GB and IE) has a required choice: "Start classes now (I understand I pay for classes taken if I cancel within 14 days)" or "Start after 14 days". This is stored in consents (G4). Cancelling within 14 days shows the refund in the app: paid − (classes taken × per-class price), per-class price = monthly fee ÷ classes scheduled that month. An Admin **Refunds** screen issues it through Stripe and records it against the family, and the payment list shows refunds.

### G7. A parent can't add or remove a learner after sign-up, and the bill never changes (M/L, revenue)
- **Who:** Parent (second child mid-month); Coordinator; Admin (revenue leak or overcharge).
- **Why:** Onboarding is the only place to add a learner (`router.dart` sends onboarded parents away from it). `create-checkout` refuses a family that is already subscribed. The Stripe subscription is built once from `price_data`, so later changes to plan, female teacher or sibling discount never reach Stripe. docs/03 says a new learner is pro-rated and a removed learner is credited on the next invoice.
- **Done when:** Account → **Add a learner** reuses the learner form and checks the 5-learner limit. **Stop classes for this learner** ends the enrollment at month end. A server function updates the Stripe subscription items with pro-rating, and the Billing card shows "Next bill: {amount} on {date}" from Stripe's upcoming invoice. Renewal is on the 1st of the month (billing anchor), as docs/03 says.

### G8. No way to report a safeguarding concern; no safeguarding lead (M, safeguarding)
- **Who:** QC, Teacher, Coordinator (see concerns in class or chat); Learner; Admin as Designated Safeguarding Lead (DSL).
- **Why:** docs/03 requires a named DSL and deputy who receive every concern within 24 hours, plus an incident log. The QC role lists "safeguarding concern seen in class" as an edge case. Complaints are not the right channel, because the family can see them and they escalate on SLA, not by risk.
- **Done when:** a **Report a concern** button on QC Today class actions, the Teacher class card, the chat screen's menu, and the learner app ("Tell someone you trust" goes to the DSL, not the team). Each concern records the learner, what was seen, when, and who reported it. It goes only to the DSL and deputy (Admin Settings names them). It never shows to the family or team. It has statuses (new, in review, referred, closed) with an action log, an alert if it is not opened within 24 hours, and a locked audit trail. It is kept for 6+ years, even if the family's account is deleted (G12).

### G9. Staff can teach children without vetting or training on record (M, safeguarding)
- **Who:** Admin; Learner.
- **Why:** `staff_profiles.vetting_checked_at` and `vetting_notes` exist but no screen sets them, and nothing checks them. docs/03 requires ID, two references, a teaching test, a Pakistani police character certificate and safeguarding training *before the first class*.
- **Done when:** Admin → Staff → person → **Checks**: ID, reference 1, reference 2, teaching test, police certificate (date + expiry), safeguarding training (date). `admin_update_team`, new team and `confirm_allotment` refuse a Teacher or QC without all checks ("Ustadh X has not finished safeguarding training"). The dashboard lists checks expiring within 30 days. Probation end date is 3 months after the start.

### G10. Staff absence, cover and academy-side cancellation are missing (L, operations and money)
- **Who:** Teacher and QC (can't say they're off); Coordinator (finds out when the class is "Not started"); Parent (loses the class with no makeup); Admin (payroll).
- **Why:** docs/03: if a Teacher or QC is absent, a cover from the bench takes the class, a class never runs with one adult, and an academy-side miss gives a mandatory makeup within 7 days or an invoice credit. Today only parent cancellations make a makeup credit (`cancel_class`). No one can move one class to another team, and staff can't request leave. Payroll subtracts "makeups" from absences, but nothing creates makeups for staff absences.
- **Done when:**
  - Teacher and QC: **Request leave** (dates, reason) → Coordinator approves.
  - Coordinator **Cover** screen lists affected classes and assigns a cover Teacher or QC per class (same gender rule), which is visible to the cover person and recorded for payroll.
  - "Cancel by academy" on a class, or a class still Not started 20 minutes in, creates a `makeup_credits` row with reason `academy`, an expiry of 7 days, and a notice to the family.
  - A Teacher who doesn't join (no `check_in` by +10 minutes) triggers a Coordinator alert.
  - Payroll shows cover classes as paid to the cover person.

### G11. Makeup credits expire unused, and only the office can book them (M)
- **Who:** Parent (loses paid classes); Coordinator (manual workload).
- **Why:** Credits expire at the end of the month they were *created*, so cancelling a 2 Jan class on 30 Dec gives a credit that expires on 1 Jan. Only office staff can `book_makeup`. The family is not told when a makeup is booked (only the team is), and no one is warned before a credit expires. Every lapsed credit becomes a complaint.
- **Done when:** a credit expires at the end of the class's month (or 7 days for academy credits). The parent sees "Makeup classes to book" in Account, picks from the team's free times (`available_slots`), and confirms without the Coordinator. The family and learner are notified when it's booked. The Coordinator gets a list of credits expiring within 3 days. The learner can't be booked into two classes at once.

### G12. Account deletion destroys records the academy must keep (M, legal)
- **Who:** Admin (tax, chargebacks, safeguarding).
- **Why:** `erase_parent` deletes `families`, which cascades to subscriptions, payments, classes, attendance, reports and chat. docs/03 says to keep invoices as long as tax law needs (UK: 6 years) and chat and reports for 12 months after the account ends. Payment and attendance logs are also the evidence for chargebacks. Deletion is immediate and ends a paid month with no refund decision.
- **Done when:** Delete account shows what is kept and why, and asks the parent to confirm. Deletion is effective at the end of the paid period (or at once, with the refund rule from G6). Personal data (names, DOB, chat text) is erased or anonymised. Invoices and payments are kept under an anonymised family id. Attendance totals are kept for payroll. Safeguarding records (G8) are kept. The job finishes within 30 days and is logged in `audit_log`.

### G13. Prices ignore VAT and tax (M, margin)
- **Who:** Admin (UK margin falls from ~20% to ~3%); Parent (needs a VAT invoice).
- **Why:** The seed GBP prices are £80 / £100, with no VAT line, no tax setting and no Stripe Tax. docs/03's top finding is to price UK plans at £79 + VAT. Ireland may need VAT from the first sale, and Canada needs GST/HST above C$30k.
- **Done when:** Admin Settings has, per currency, "prices include tax" yes/no and a tax rate (or Stripe Tax on). The quote and Billing card show the subtotal, VAT and total. Stripe invoices show the VAT number once it is set. Admin Finance shows revenue per country over the last 12 months against thresholds: UK £90k, CA C$30k, IE "from first sale".

### G14. Girls and women are defaulted to a male teacher (S, safeguarding and trust)
- **Who:** Parent; Learner (girls 10+, adult women).
- **Why:** `learner_draft.dart` defaults both the Teacher and QC gender to male, and the learner's own gender to male. docs/03 recommends a female-only team by default for adult women and girls 10+ (the parent can change it). Today a parent who skims the form puts a girl with two men.
- **Done when:** choosing female gender with age 10+, or category adult, sets the Teacher and QC to female by default, with a note "You can change this". The form has no default learner gender (the parent must choose). The female premium is shown clearly next to the choice. Admin decides whether the premium applies when female is the default (open question, flag to PM).

### G15. No holiday, Eid or Ramadan calendar (M)
- **Who:** Admin; Parent (pays for days off); Teacher and QC (fasting on night shifts).
- **Why:** `academy_holidays` exists and `create_sessions` skips its days, but no screen edits it. Eid ul-Fitr (~9 Mar 2027) and Ramadan (~8 Feb–8 Mar 2027) both fall in the first quarter after launch. docs/03 says holiday classes are not billed, or are made up, and Ramadan time changes don't count towards the 2 a month.
- **Done when:** Admin → Settings → **Holidays**: add or remove dates with a name. Adding a date with classes already generated cancels them, notifies families and teams, and gives a makeup credit or a next-invoice credit (Admin chooses per holiday). A Ramadan period setting makes time changes inside it free and shows a "Ramadan timetable" note.

### G16. Prayer breaks and clock-change clash checks (M, operations)
- **Who:** Coordinator; Teacher and QC.
- **Why:** In June, Fajr in Lahore (~03:20 PKT) falls inside the shift. In 2027, between 14 Mar and 28 Mar, and between 31 Oct and 7 Nov, UK and US slots move an hour closer in Pakistan time. Patterns are stored in UTC per learner, so clashes on a team can appear silently. Isha/Fajr breaks are not modelled.
- **Done when:** a check runs 14 days before each clock change. It lists any team whose classes overlap or fall into a prayer block in Pakistan time for the coming weeks and alerts the Coordinator, with "Move learner" actions. The Admin can set prayer blocks per month (start and end in PKT), and `available_slots` and `suggest_teams` exclude them.

### G17. Parents can't pause for travel or Umrah (M, retention)
- **Who:** Parent; Coordinator.
- **Why:** docs/03 allows a pause of up to 1 month a year, with an optional slot-hold fee. Without it, travelling families cancel, and many don't come back. Pausing today happens only as a billing penalty (`pause_family`).
- **Done when:** Account → **Pause classes**: pick a start and end date (up to 30 days a year in total, set by Admin). The screen shows whether the slot is held and the hold fee. Stripe pauses collection, or bills the hold fee. Classes in the window are cancelled with no credit, and resume automatically. The Coordinator sees paused families and their return dates.

### G18. Chargebacks and refunds are invisible (M, money)
- **Who:** Admin.
- **Why:** `stripe-webhook` doesn't handle `charge.dispute.created` / `charge.refunded`. docs/03: on a chargeback, suspend and send class logs as evidence. Each lost dispute costs the fee plus the class value, and a high dispute rate risks the Stripe account (the company's only payment route, since Pakistan residents can't use Stripe).
- **Done when:** a dispute marks the family "Disputed", pauses classes, and alerts the Admin. Admin → family → **Evidence pack** (PDF: sign-up consent, express start tick, the classes with attendance and join times, daily reports sent) can be uploaded to Stripe. Refunds from Stripe show in payments and in dashboard revenue.

### G19. Waiting families and full shifts are not managed (S/M, revenue)
- **Who:** Coordinator; Parent (Zaid's family hears nothing); Admin (hiring).
- **Why:** docs/03: if there is no team with the right gender at the preferred time, offer the nearest free slot, keep a waitlist and flag hiring; open a new team when a shift is over 90% full. The allotment queue shows suggestions but doesn't age requests or show demand.
- **Done when:** the allotment queue shows days waiting, turning amber after 3 days and red after 7. **Offer another time** sends the parent up to 3 free times to accept in the app. The Slots tab shows percent full per shift and gender, and alerts at 90%. A "Hiring needed" list counts waiting learners by shift and gender.

### G20. Staff leaving or changing teams has no safe path (M)
- **Who:** Admin; Coordinator; Learner (continuity).
- **Why:** docs/03: when a teacher leaves, learners move to a team with the same gender. `admin_update_team` swaps a person, but there is no "deactivate staff" step. A former QC keeps their login, and through it their access to children's data and chats. Nothing ends their pay either.
- **Done when:** Admin → Staff → **Deactivate**: blocks sign-in (Supabase ban), removes their device tokens, and requires a replacement to be chosen for each team they are in (same-gender check). Future classes move to the replacement and families get a notice. Final pay is pro-rated in that month's payroll. Records stay.

### G21. QC rating of the Teacher, probation and quality targets are missing (M, quality)
- **Who:** QC; Admin; Teacher.
- **Why:** QC duties include "rate teacher", and `teacher_reviews` exists with RLS, but no screen writes or reads it. docs/03 sets targets: on time 98%+, QC rating 4.5+, report within 2 hours, complaints under 2% of learners a month, and a 3-month probation review. The QC scorecard covers QCs only, so Teachers have no quality record.
- **Done when:** the QC weekly report includes a 1–5 rating of the Teacher on 3 measures (punctuality, teaching, manner) with a note. Admin → Quality gets a **Teachers** scorecard (joins on time from `check_in`, average QC rating, complaints) shown against the docs/03 targets in red and green. A probation review shows the 3-month data, with Pass / Extend / End.

### G22. Course progress stops at placement (S, retention)
- **Who:** Learner; Parent; QC.
- **Why:** docs/03: on finishing a course, the QC suggests the next one. The Progress tab shows the journey, but nothing marks a course as complete or moves the learner on (Qaida → Nazra is the main milestone families pay for and share).
- **Done when:** the QC can **Mark course complete** on a learner. This records the date, suggests the next course, sends the family a certificate PDF they can share, and updates `students.course` and `level`. The learner app shows the milestone.

## Risks and recommended fixes

| # | Risk | Kind | Fix |
|---|---|---|---|
| R1 | **QC and Teacher collusion on attendance.** A fixed pair, and the QC is the team's "HR": it marks the Teacher's attendance and its own, and payroll uses only the QC's marks. A pair can mark a class Present that never ran. | Staff abuse, money | Flag any class marked Present with no `check_in` by the learner or Teacher and no Meet link set. Show the count on the Admin Payroll screen before approval. `mark_attendance` needs a reason when the mark differs from the check-in evidence (docs/03 already says "with a reason"). The Coordinator spot-checks 5 classes per team a month. |
| R2 | **Meet links outside our control.** QCs use "their Google account". With personal Gmail, the academy can't stop strangers being admitted, enforce host controls, or keep logs. | Safeguarding | Require academy Workspace accounts (docs/03 option B). Store each QC's Workspace email and show it on Start class. Turn on host management and "only invited / domain users join without knocking". G3 limits the damage from link reuse. |
| R3 | **Child logins and child chat.** Learners have their own login and chat with adult staff. docs/03 says no child logins. | Safeguarding, compliance | The office can read chats and the parent is in the thread, which is good. Add: a learner login only with a recorded parent consent (G4), learner chat hidden for under-13s unless the parent turns it on, and keyword alerts to the DSL (G8). Update docs/03 so it matches the decision. |
| R4 | **Payment and attendance evidence lost on deletion** (G12). | Money, legal | As G12. |
| R5 | **Stripe price drift.** The subscription amount is fixed at checkout, so Admin price edits and family changes never reach Stripe. The app shows one total and Stripe charges another. | Money, trust | Sync on every change (G7). The Billing card shows Stripe's next invoice, not our quote. |
| R6 | **App store rules.** The recording add-on (not real-time) is sold in the app. Apple and Google may require their own billing, or reject the app. | Legal | Sell recordings and group classes only on the website (docs/03). Hide them in the iOS and Play builds. |
| R7 | **Single admin with all power, and no audit view.** `audit_log` exists but has no screen. Pay, role and price changes can't be reviewed. | Staff abuse | Admin → **Audit log** screen (who, what, before/after, when) with filters. Later, a second approver for pay changes above a threshold. |
| R8 | **No DPIA, privacy notice or published retention policy** (Children's Code, COPPA). Play Store needs privacy and deletion links (README next step 2). | Compliance | Write and link them from sign-up and Account, and record the policy version in consents (G4). |

## Where the app contradicts docs/03

| Rule in docs/03 | App today | Recommendation |
|---|---|---|
| Late = joined 10+ minutes late | `late_after_minutes` = 15 in `seed.sql` | Set it to 10, or change the doc. One number. |
| Daily report sent within 2 hours | Office monitor treats a report as overdue only after 12 hours; the QC scorecard counts "on time" against that | Default to 2 hours (the setting exists), so the quality target matches |
| Monthly report on the last day of the month | `build_monthly_reports` runs on the 1st at 03:00 | Fine in practice; update the doc |
| Renewal charged on the 1st | The subscription renews on the anniversary of checkout (no billing anchor) | Anchor to the 1st with pro-rating (G7) |
| No child logins | Learners can have a username and PIN login with chat | A deliberate later decision; update docs/03 and add the controls in R3 |
| Female-only team by default for girls 10+ and adult women | Male by default | G14 |
| A class starts only when the Teacher and QC are both in; cover QC after 5 minutes | The QC starts a class without the Teacher; no cover | G10 alert; Start class warns "Teacher has not joined" |
| Teacher or QC absent → makeup within 7 days | No credit is created | G10 |
| Makeup used within the same month | A credit expires at the end of the month of cancellation, even for next month's class | G11 |
| Holiday classes not billed or made up | Holidays table has no UI; no credit | G15 |
| Keep invoices for tax; delete within 30 days | Immediate cascade delete, including payments | G12 |
| QC corrects automatic attendance "with a reason" | `mark_attendance` takes no reason | R1 |
| QC rates the Teacher | No screen | G21 |
| Pause up to 1 month a year | Only the billing-penalty pause | G17 |
| Price changes with 30 days' notice; cancel online in two taps | Neither exists | G5 |
| Recording only if bought and consented, with a red Recording sign | Sold and charged, but not built; consent not stored | G1, G4 |
