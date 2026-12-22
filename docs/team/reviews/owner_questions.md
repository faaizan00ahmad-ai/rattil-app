# Rattil: questions for the owner

Prepared by the project manager on 22 Dec 2026 from the four UX reviews (R1 Families, R2 Teaching, R3 Office, R4 Public) and the open decisions in `docs/team/backlog.md` (O1 to O11). Duplicates across reports are merged. Item numbers (B-nnn) are in `backlog_ux.md`.

Each question has a recommended default. If you are happy with the default, a one-word "yes" is enough. Where docs/03 already sets the rule, the question only asks you to confirm it.

**42 questions:** 14 already open from earlier rounds (Q-01 to Q-14: O1 to O11 with O11 split in three, plus the Admin style) and 28 new ones from the UX reviews (Q-15 to Q-42).

## Answer these five first

| # | Question | Why first |
|---|---|---|
| 1 | **Q-25** Who scores the placement assessment, the Teacher or the QC? | The app and docs/03 disagree; it is the only P1 item blocked (B-148), and it shapes the first class of every new learner. |
| 2 | **Q-06** Which email provider and sending domain? | Password reset (B-114) only works at real volume with it, and the legal notices (B-019) wait on it. Every family that forgets a password is locked out without it. |
| 3 | **Q-17** Are staff paid in US dollars or Pakistani rupees? | Every Teacher and QC sees it on the Pay tab every month; payroll and the Pay dialog follow it (B-165). |
| 4 | **Q-05** Who is the content reviewer, and do you approve the Basmala header? | The Read side cannot be switched on in a live build without a recorded review; the Basmala header is built and waits OFF (B-210, B-183, B-076). |
| 5 | **Q-14** Admin style: keep Style A on phones and use "Style A Office" on desktop? | Unblocks the only large item (B-186), the desktop layout the office will use all day. |

## Already open (from earlier rounds)

### Q-01 · Pickthall English translation (was O1)
- **Question:** May we show Pickthall's 1930 English translation (public domain in the UK, Ireland, US and Canada)? Tanzil's own translations are non-commercial only, so we cannot use those.
- **Recommended default:** Yes, Pickthall only, from a clean public-domain copy recorded in `SOURCE.md`. No Urdu until a licensed source is found.
- **Unblocks:** B-078 translations panel; B-212 removes the "coming soon" line.

### Q-02 · Reviewer's name shown publicly (was O2)
- **Question:** Should signed-out guests see the content reviewer's name?
- **Recommended default:** No. Show "Reviewed by a qualified teacher" and the date.
- **Unblocks:** B-094.

### Q-03 · everyayah.com terms, and offline listening (was O3; adds R4 E)
- **Question:** Do everyayah.com's terms allow streaming its recitations inside a paid academy's app? If yes, may we also save recitations on the phone for offline listening?
- **Recommended default:** Keep listening off in production until you confirm in writing; no offline saving until the host allows it.
- **Unblocks:** B-069 listening in production; a later offline-listening item.

### Q-04 · Adhkar English source (was O4; adds R4 G)
- **Question:** Which licensed source should we ask for the other Adhkar groups (after prayer, before sleep, waking, home, travel)? For example the author of the current MIT dataset, or the publisher of an English Hisn al-Muslim.
- **Recommended default:** Ask the MIT dataset's author first; until then only Morning and Evening show (B-217 hides the rest from families).
- **Unblocks:** B-069 Adhkar groups.

### Q-05 · Content reviewer sign-off, Basmala, Tasbeeh form, and the review gate (was O5; adds R3 Settings, R4 D, H)
- **Question:** (a) Who is the qualified teacher who signs off the Quran and Adhkar text? (b) May the Basmala show as a separate header above ayah 1 (display only; the Tanzil file stays the same)? (c) Is the after-prayer Tasbeeh 33/33/34, or should we also offer 33/33/33 plus the closing words? (d) In a live build, should the Read switches stay locked until a real review (name, date, text version) is saved?
- **Recommended default:** (a) your senior Teacher; (b) yes, with the teacher's approval, switch stays OFF until then; (c) keep 33/33/34 only; (d) yes, lock them.
- **Unblocks:** B-210 (turning the header on), B-076, B-183, B-218 form, Read side in production.

### Q-06 · Email provider and sending domain (was O6)
- **Question:** Which email provider and domain should Rattil send from (password reset, legal notices)?
- **Recommended default:** A transactional provider with a UK or EU region, sending from a subdomain such as `mail.` of your website, with SPF and DKIM set.
- **Unblocks:** B-114 at real volume, B-115 (if staff reset by email), B-019 legal notices by email.

### Q-07 · Stripe webhook events (was O7)
- **Question:** Please tick these events on the Stripe webhook endpoint, test mode first: `customer.subscription.updated`, `refund.created`, `refund.updated`, `checkout.session.expired`, and the donation events in the README.
- **Recommended default:** Yes, test mode now, live at launch.
- **Unblocks:** B-016, B-018, B-021, B-070, B-086 (stop a monthly gift, now P1).

### Q-08 · Stripe test-mode runs (was O8)
- **Question:** Please do the five Stripe test runs listed in `dev_log.md` (one checkout; the duplicate flow; a multi-part refund; refunds by payment intent; adding a learner to a live test subscription) and send the results.
- **Recommended default:** Yes, before any real payment. Do not upgrade the `stripe` package past 17.7.0 yet.
- **Unblocks:** B-013, B-016, B-021, B-024, UK launch.

### Q-09 · Lawyer review of the legal wording (was O9)
- **Question:** Can a lawyer (or you) sign off the pre-contract summary, cancel and refund screens, the notices and the express-start choice?
- **Recommended default:** Yes, before the UK launch; we keep today's wording until then.
- **Unblocks:** UK launch (B-016 to B-021), and the confirmation wording in B-171 and B-188.

### Q-10 · Gift Aid and charity number (was O10; adds R1 §15)
- **Question:** Is the academy, or a linked charity, registered? If yes, what is the number?
- **Recommended default:** If not registered, keep "Gifts are not tax deductible" and no Gift Aid.
- **Unblocks:** B-070 Gift Aid; a later Gift Aid claims item.

### Q-11 · Privacy notice, retention policy and DPIA (was O11)
- **Question:** Please supply the privacy notice, retention policy and DPIA text (legal content we cannot write).
- **Recommended default:** None; we link to whatever you supply.
- **Unblocks:** B-059, and the link targets in B-192 (onboarding), B-117 (sign-up) and B-221 (reader Help and legal).

### Q-12 · Hadith and 99 Names sources (was O11; adds R4 U)
- **Question:** For the 99 Names, should one of your Teachers write the English meanings (the academy owns them), or should we license a published set? For Hadith, should we ask sunnah.com for API access under its terms, or license a translation from a publisher?
- **Recommended default:** 99 Names written by your Teacher and reviewed; Hadith: ask sunnah.com.
- **Unblocks:** B-078 Names and Hadith content; B-209 and B-222 then show them.

### Q-13 · Server for in-app video (LiveKit) (was O11)
- **Question:** Do you want to rent a server for in-app video, or stay on Google Meet?
- **Recommended default:** Stay on Meet for launch (docs/03 option B).
- **Unblocks:** B-066; an in-app room fallback for scholar calls with no Meet link (B-235 only warns today).

### Q-14 · Admin style: phone and desktop
- **Question:** Style A (clear glass) is on the phones. For long office sessions on a computer, do you want "Style A Office": the same ink, Inter font and black buttons, but solid white surfaces on a flat warm grey, smaller table text, and dividers instead of cards, with a sidebar layout on wide screens?
- **Recommended default:** Yes: Style A on phones for every role; Style A Office for Coordinator and Admin from 600 px wide.
- **Unblocks:** B-186 (split into seven items once decided).

## New from the UX reviews

### Time and place

#### Q-15 · Where do the Coordinators and the Admin work?
- **Source:** R3 Across (time zones). 
- **Question:** Are the office staff in Pakistan, the UK, or both? Which time should office screens show first?
- **Recommended default:** Show both always ("9:00 PM UK · 2:00 AM PKT"); show the device's own time first.
- **Unblocks:** the default in B-125 (the item is not blocked).

#### Q-16 · 12-hour or 24-hour times for staff
- **Source:** R2 X7.
- **Question:** Do Pakistani staff prefer "2:30 AM" or "02:30"?
- **Recommended default:** 12-hour everywhere, as families see.
- **Unblocks:** the staff switch in B-109 (the item is not blocked).

#### Q-23 · Free slots by market
- **Source:** R3 Requests (Free slots).
- **Question:** docs/03 has one night shift covering the UK and Ireland, then US East. Should Free slots show these as separate groups, and is there a separate North America shift yet?
- **Recommended default:** One shift as docs/03 says, with two slot groups: "UK and Ireland" and "North America".
- **Unblocks:** B-187.

### Teaching

#### Q-24 · Deadline for Teachers to accept classes
- **Source:** R2 T1.
- **Question:** Must a Teacher accept tonight's classes by a time (for example the shift start)? What happens if not?
- **Recommended default:** Accept by shift start; any class not accepted 30 minutes before it starts alerts the Coordinator.
- **Unblocks:** a later alert item (B-130 is not blocked).

#### Q-25 · Who scores the placement assessment
- **Source:** R2 AS1 (P1).
- **Question:** docs/03 says "the Teacher sets the starting level; the QC explains the plan". The app has the QC score and place the learner. Which is right?
- **Recommended default:** Follow docs/03: the Teacher scores and places in the first class; the QC sees the result and explains it to the family.
- **Unblocks:** B-148 (P1).

#### Q-26 · Weekly report day
- **Source:** R2 Q9; R1 §7.
- **Question:** On which day are weekly reports due and sent to families: Friday, or after a Monday to Sunday week?
- **Recommended default:** Monday to Sunday weeks, sent by Monday evening family time.
- **Unblocks:** B-245.

#### Q-27 · "Excused" for a Teacher
- **Source:** R2 A4.
- **Question:** When a QC marks the Teacher "Excused", is that class paid?
- **Recommended default:** Paid, with no deduction, because the academy agreed the absence; the class still needs a makeup (docs/03: academy-side absence means a makeup within 7 days).
- **Unblocks:** B-169.

#### Q-29 · Course-aware remarks
- **Source:** R2 R5.
- **Question:** Should Teachers pick a Qaida lesson number, or a surah and ayah range, instead of typing free text?
- **Recommended default:** Yes, with free text kept as a fallback; it makes progress and reports reliable.
- **Unblocks:** B-151.

### Pay and scores

#### Q-17 · Staff pay currency
- **Source:** R2 P1; R3 Staff.
- **Question:** docs/03 sets pay at $250 a month. Are staff paid in US dollars, or in rupees? Should the app also show a rupee estimate?
- **Recommended default:** Pay in US dollars as docs/03 says, shown as "US$250"; no rupee estimate.
- **Unblocks:** B-165.

#### Q-18 · Are Coordinators on payroll?
- **Source:** R3 Staff (Invite).
- **Question:** Should Coordinators get a pay line (Nadia has none in the demo)?
- **Recommended default:** Yes, monthly salary like Teachers and QCs, set by the Admin.
- **Unblocks:** the Coordinator part of B-121 (not blocked).

#### Q-19 · Deduction divisor (confirm)
- **Source:** R3 Payroll.
- **Question:** docs/03 says a missed class deducts salary ÷ 220, so about $1.14 on $250. Is 220 still right?
- **Recommended default:** Keep 220 as docs/03 says.
- **Unblocks:** nothing blocked; confirms B-166 copy.

#### Q-20 · Reason for "Approve anyway"
- **Source:** R3 Payroll.
- **Question:** When payroll is approved while attendance sheets are missing, must the Admin give a reason?
- **Recommended default:** Yes, a short reason stored with the month.
- **Unblocks:** B-167.

#### Q-21 · QC score weights
- **Source:** R3 QCs scorecard.
- **Question:** How much should each part of the QC score count: classes started on time, attendance marked, reports sent within 2 hours, overdue complaints?
- **Recommended default (a starting point to adjust):** started on time 40%, reports sent within 2 hours 30%, attendance marked 30%, minus 10 points per overdue complaint (never below 0). These follow the docs/03 quality targets.
- **Unblocks:** B-164.

### Office

#### Q-22 · Holding a team for an overdue family
- **Source:** R3 Allotment.
- **Question:** May a Coordinator hold a team for a family whose payment is overdue?
- **Recommended default:** No hold until the payment clears; the sheet shows why (B-174).
- **Unblocks:** the Hold rule after B-174.

#### Q-28 · Staff password reset
- **Source:** R2 L1.
- **Question:** When staff forget a password, do they reset it by email themselves, or only through the Admin?
- **Recommended default:** By email (needs Q-06), with an Admin "Send password reset" button as a backup.
- **Unblocks:** B-115.

#### Q-30 · Complaint routing
- **Source:** R1 §11.
- **Question:** Today every complaint goes first to the team's QC. Should Billing complaints go straight to the office, and complaints about the Teacher go to a Coordinator (the QC is the Teacher's partner)? docs/03 already says a complaint about the QC's own team goes to the Admin.
- **Recommended default:** Billing and "Something else" go to a Coordinator; complaints about the Teacher or QC go to a Coordinator; lesson and homework complaints stay with the QC.
- **Unblocks:** B-203.

### Families

#### Q-32 · What do we promise new families?
- **Source:** R1 §1, R4 I.
- **Question:** Is the first (assessment) class free? Can every family choose a female teacher? What should the Welcome screen and the Learn tab promise? docs/03 recommends no trial and a first-week guarantee (refund minus the assessment class, B-022).
- **Recommended default:** No free class. Promise "First-week guarantee" only once B-022 is built; say "Female teachers for girls and women" (B-011 rule).
- **Unblocks:** B-220, and a trust line on the Welcome screen (B-198).

#### Q-33 · "Download my data" format
- **Source:** R1 §10.
- **Question:** "Copy my data" puts personal data on the clipboard, which other apps can read. Should the download be a JSON file, a PDF, or both?
- **Recommended default:** A JSON file through the share sheet now; a PDF summary later if families ask.
- **Unblocks:** B-195.

#### Q-34 · Ages for free accounts and scholar questions
- **Source:** R4 B, L.
- **Question:** What is the minimum age for a free reading account? Can under-18s ask a scholar or book a call only through a parent's account?
- **Recommended default:** 16 and over for a free account in every country (simplest, and meets Ireland's digital age of consent of 16 in docs/03); under-18s ask a scholar only through a parent account.
- **Unblocks:** B-240, the age line in B-117.

#### Q-42 · Course descriptions
- **Source:** R4 I.
- **Question:** Please give one line per course (Noorani Qaida, Nazra, Tajweed, Hifz) for the Learn page.
- **Recommended default:** We draft them; you approve.
- **Unblocks:** B-220.

### Reader and Explore

#### Q-35 · Prayer-time defaults and reminders
- **Source:** R4 Q, G.
- **Question:** Which calculation method, Asr school and high-latitude rule should be the default for the UK, Ireland, the US and Canada? Should the app ask "Which mosque timetable do you follow?" on first use? Do you also want a daily Adhkar reminder (prayer reminders are already B-083)?
- **Recommended default:** Ask on first use which mosque timetable the person follows; until your Teacher names a method per country, keep today's default (Muslim World League, standard Asr, the current high-latitude rule). Daily Adhkar reminder off by default.
- **Unblocks:** B-224; a later Adhkar reminder item.

#### Q-36 · Hijri moon-sighting authority
- **Source:** R4 S.
- **Question:** Which authority does the academy follow for the Hijri date adjustment, so we can name it under the calendar?
- **Recommended default:** Name the authority your local mosque follows; until then keep today's note.
- **Unblocks:** the authority line in B-226.

#### Q-37 · Zakat prices and paying Zakat
- **Source:** R3 Settings; R4 T.
- **Question:** Who updates the gold and silver prices, and how often? Should the Zakat result link to "Pay Zakat through Rattil" (Donate has a Zakat cause)?
- **Recommended default:** The Admin, monthly (the app reminds after 30 days, B-184); no link to Donate until your Zakat policy is reviewed by your Teacher.
- **Unblocks:** a "Pay Zakat" link after B-227.

#### Q-40 · Copy and Share an ayah
- **Source:** R4 D.
- **Question:** May readers copy and share ayahs with the reference and "Tanzil text" (the Tanzil licence allows verbatim copies with the source)?
- **Recommended default:** Yes, Arabic text only, with the reference and source.
- **Unblocks:** B-213.

#### Q-41 · Promotion on worship screens
- **Source:** R4 P.
- **Question:** How much should Rattil advertise classes on Prayer times, Qibla, Hadith and similar screens?
- **Recommended default:** The "Learn with Rattil" banner only on the Explore hub and after Zakat and the Quran (this is how B-208 is being built).
- **Unblocks:** confirms B-208.

### Donations and staff

#### Q-31 · Donate for staff
- **Source:** R2 X9; R4 O, W.
- **Question:** Should Teachers, QCs, Scholars, Coordinators and the Admin see the Donate button?
- **Recommended default:** No; hide it for staff roles (families and readers keep it).
- **Unblocks:** B-106.

#### Q-38 · What scholars may do themselves
- **Source:** R4 W.
- **Question:** May a scholar move or cancel a booked call, block time off, or mark a no-show, or must these go through the Admin?
- **Recommended default:** Scholars may block time off and mark no-shows; moving or cancelling a booked call goes through the Admin, who tells the reader.
- **Unblocks:** B-239.

#### Q-39 · How live donations are paid
- **Source:** R4 O.
- **Question:** In live mode, should Donate open Stripe Checkout (with Apple Pay and Google Pay where the phone supports them), and should there be a review step first?
- **Recommended default:** Yes: a short review sheet, then Stripe Checkout.
- **Unblocks:** B-229.

## Questions from the reports that are not new questions

| Report question | Why it is not on this list |
|---|---|
| R1: can a family stop one learner or pause for a holiday? | docs/03 already sets "pause up to 1 month a year"; built as B-025 and B-044. |
| R4: prayer reminders in scope? | Already an owner request, B-083. |
| R3: late thresholds | Decided (D3, docs/03): Late after 10 minutes, Absent after 20. |
| R1: which day do weekly summaries arrive? | Merged into Q-26. |
| R2 and R4: should staff see Donate? | Merged into Q-31. |
| R4: recitation caching | Merged into Q-03. |
| R4: under-18s and scholars | Merged into Q-34. |
| R3: block Quran switches until a real review? | Merged into Q-05. |
| R4: Tasbeeh after-prayer form | Merged into Q-05. |
