# Rattil: questions for the owner

Prepared by the project manager on 22 Dec 2026 from the four UX reviews (R1 Families, R2 Teaching, R3 Office, R4 Public) and the open decisions in `docs/team/backlog.md` (O1 to O11). Duplicates across reports are merged. Item numbers (B-nnn) are in `backlog_ux.md`.

**Updated 23 Dec 2026: all 42 questions are decided.** See "Decisions (2026-12-23)" below; each question also has its decision line.

Each question has a recommended default. If you are happy with the default, a one-word "yes" is enough. Where docs/03 already sets the rule, the question only asks you to confirm it.

**42 questions:** 14 already open from earlier rounds (Q-01 to Q-14: O1 to O11 with O11 split in three, plus the Admin style) and 28 new ones from the UX reviews (Q-15 to Q-42).

## Decisions (2026-12-23)

The owner said: "Everything you asked me for input or approval on earlier: it is all approved. Decide and apply your recommendations." So every question below is **DECIDED by the owner on 2026-12-23**: the recommended default, except where a newer owner instruction from the same day replaces it (Q-01, Q-03, Q-04, Q-12, and parts of Q-35, Q-37, Q-39). Where something still needs a third party (a licence, a lawyer, an account), the owner's direction is decided and the outstanding part is listed under "Still needed from outside". No licence is marked as granted.

| Question | Decision | Still needed from outside |
|---|---|---|
| Q-01 | English, Urdu, Hindi; default by location (PK Urdu, IN Hindi, else English); changeable | A licensed Urdu and a licensed Hindi translation (publisher or translator's written permission); a public-domain Pickthall source file |
| Q-02 | No name; "Reviewed by a qualified teacher" + date | - |
| Q-03 | everyayah.com, more reciters; live streaming once the host's OK is on file; no offline saving yet | Written confirmation from everyayah.com (and per-reciter terms if it says so) that streaming in a paid academy's app is allowed; separately, whether offline saving is allowed |
| Q-04 | Full Hisn al-Muslim with references, categories, random card, by-hadith-book view | A licence for the English Hisn al-Muslim text (dataset author or publisher) |
| Q-05 | Senior Teacher reviews; Basmala header yes; 33/33/34; Read switches locked until a real review | The senior Teacher to do the review and record name, date and text version (academy, not a third party) |
| Q-06 | Resend (EU region), `mail.` subdomain, SPF/DKIM/DMARC; also Supabase Auth SMTP | Open the email account; add the DNS records on the website's domain; give the API key and SMTP details |
| Q-07 | Yes: test mode now, live at launch | The owner ticks the events on the Stripe webhook endpoint (test, then live) |
| Q-08 | Yes, before any real payment; stay on stripe 17.7.0 | The owner runs the five test-mode runs and sends the results |
| Q-09 | Lawyer review before UK launch; keep today's wording | A UK (and Ireland) consumer lawyer's sign-off |
| Q-10 | No Gift Aid; "not tax deductible" until a number is given | The charity number, if the academy or a linked charity is registered |
| Q-11 | We link to the supplied texts | Privacy notice, retention policy and DPIA, written or checked by a lawyer or data-protection adviser |
| Q-12 | Nine Hadith books; sunnah.com first. 99 Names meanings written by our Teacher | sunnah.com's permission (or a publisher licence) for the Hadith text and English translations; the Teacher writes the 99 Names meanings |
| Q-13 | Stay on Meet for launch | - |
| Q-14 | Style A on phones; Style A Office from 600 px for office roles | - |
| Q-15 | Both times always; device time first | - |
| Q-16 | 12-hour everywhere | - |
| Q-17 | US dollars ("US$250"), no rupee estimate | - |
| Q-18 | Yes, monthly salary set by the Admin | - |
| Q-19 | Keep 220 | - |
| Q-20 | Yes, reason required and stored | - |
| Q-21 | 40 / 30 / 30, minus 10 per overdue complaint, floor 0 | - |
| Q-22 | No hold until the payment clears | - |
| Q-23 | One shift, two groups: UK and Ireland, North America | - |
| Q-24 | Accept by shift start; alert the Coordinator 30 min before | - |
| Q-25 | Teacher scores and places; QC explains | - |
| Q-26 | Mon to Sun week, sent by Monday evening family time | - |
| Q-27 | Paid, no deduction; makeup within 7 days | - |
| Q-28 | Self-service email reset, Admin button as backup | The email account (Q-06) for sending at volume |
| Q-29 | Yes, picker with free text fallback | - |
| Q-30 | Billing, other, Teacher and QC complaints to a Coordinator; lesson and homework to the QC | - |
| Q-31 | Hidden in staff screens; Welcome screen Donate stays open to all | - |
| Q-32 | No free class; guarantee line only after B-022; female-teacher line | - |
| Q-33 | JSON file via the share sheet | - |
| Q-34 | 16+ for a free account; under-18s via a parent account | - |
| Q-35 | Ask the mosque timetable; Karachi/Hanafi for PK and IN, MWL elsewhere; Adhkar reminder off | - |
| Q-36 | Keep today's note | - |
| Q-37 | Admin updates monthly; silver nisab default, gold option; Pay Zakat link only when Zakat is offered | The academy's Zakat policy text, reviewed by the senior Teacher, before Zakat is offered |
| Q-38 | Scholars: time off and no-shows; moves and cancels via the Admin | - |
| Q-39 | Review sheet, then Stripe Checkout; PKR through a Pakistani gateway | A Stripe live account; a Pakistani gateway merchant account (sandbox and live keys) |
| Q-40 | Yes, Arabic + reference + source | - |
| Q-41 | Banner on the hub and after Zakat and Quran only | - |
| Q-42 | We draft; drafts stand | - |

Also decided on 2026-12-23 (new owner instructions, not earlier questions): Quran Surah | Page mode with IndoPak 16-line default and Madani 15-line option, downloaded once from the academy's Supabase storage; sign-in only for Parent, Learner, Staff and Admin (Scholars asks at Send or Book; guest donations use Supabase anonymous sign-in); the Welcome screen order; Home tiles; Adhan modes; the Fajr photo alarm; Tasbeeh, Adhkar, 99 Names, Hadith books, Zakat and donation funds; "Late" after 10 minutes (already D3). Items B-246 to B-272 in `backlog_ux.md`.

### Still needed from outside

| What | Who must provide it | Blocks (until then) |
|---|---|---|
| Written OK to stream everyayah.com recitations in a paid academy's app (and per-reciter terms if any); separately, offline saving | everyayah.com, asked by the owner | Listening in a live build (B-069, B-249); offline listening |
| Licensed Urdu and Hindi Quran translations; a clean public-domain Pickthall file | Translation publishers or translators; the owner picks the files | Urdu and Hindi in B-246 (English falls back meanwhile) |
| Mushaf page images or fonts: IndoPak 16-line and Madani 15-line (King Fahd Complex terms for the Madani Mushaf and its fonts) | The Mushaf publishers; the owner uploads the files to Supabase storage | B-248 in a live build |
| English Hisn al-Muslim text licence | The MIT dataset's author or a publisher | Adhkar groups beyond Morning and Evening (B-260) |
| Hadith text and English translation permission | sunnah.com (API terms) or a publisher | B-263 in a live build |
| Adhan recordings licence (each muezzin offered) | The recording's owner | B-254 muezzin choice in a live build |
| Content review: Quran, translations, Adhkar, Hadith, 99 Names meanings, Basmala header, Zakat policy | The academy's senior Teacher (internal) | The Read side and Zakat in a live build |
| Lawyer sign-off of the contract, cancel and refund wording and notices | A UK and Ireland consumer lawyer | UK launch |
| Privacy notice, retention policy and DPIA | A lawyer or data-protection adviser | B-059 links; launch |
| Charity number (only if registered) | The owner, from the Charity Commission or Revenue | Gift Aid (stays off) |
| Email account and DNS (SPF, DKIM, DMARC) | Email provider; the website's DNS host | B-019, B-115 and reset emails at volume |
| Stripe: webhook events ticked; five test-mode runs; live account | The owner in the Stripe dashboard | Any real payment |
| Pakistani payment gateway merchant account (sandbox, then live) | The gateway, opened by the owner | PKR gifts (B-270) |
| App Store rule on in-app donations: Apple allows in-app giving only for approved nonprofits; otherwise iOS Donate must open in the browser | The owner (charity status) and Apple review | iOS Donate in the app |
| LiveKit server | Not needed for launch (Q-13: Meet) | - |

The full owner-facing list, with Supabase settings and store set-up, is `docs/team/go_live_checklist.md`.

## Answer these five first (all answered on 2026-12-23)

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
- **Decision (2026-12-23):** Newer owner instruction replaces the default. Quran translations in English, Urdu and Hindi. The default follows the person's location: Pakistan gets Urdu, India gets Hindi, everyone else English; the person can change it in Reading options. English is Pickthall (public domain), from a clean copy recorded in `SOURCE.md`. A translation ships only once its source and licence are recorded in `SOURCE.md`; until then that language falls back to English with "Urdu (or Hindi) translation coming soon". Items: B-246 (new), B-212.
- **Still needed from outside:** A licensed Urdu and a licensed Hindi translation (publisher or translator's written permission); a public-domain Pickthall source file.

### Q-02 · Reviewer's name shown publicly (was O2)
- **Question:** Should signed-out guests see the content reviewer's name?
- **Recommended default:** No. Show "Reviewed by a qualified teacher" and the date.
- **Unblocks:** B-094.
- **Decision (2026-12-23):** Default. Guests see "Reviewed by a qualified teacher" and the date, not the name. B-094 unblocked.

### Q-03 · everyayah.com terms, and offline listening (was O3; adds R4 E)
- **Question:** Do everyayah.com's terms allow streaming its recitations inside a paid academy's app? If yes, may we also save recitations on the phone for offline listening?
- **Recommended default:** Keep listening off in production until you confirm in writing; no offline saving until the host allows it.
- **Unblocks:** B-069 listening in production; a later offline-listening item.
- **Decision (2026-12-23):** Newer owner instruction: use everyayah.com, with more reciters (B-249). Streaming is built and on in demo and test builds; it is switched on in a live build once everyayah.com's written OK for a paid academy's app is on file. No offline saving until the host allows it.
- **Still needed from outside:** Written confirmation from everyayah.com (and per-reciter terms if it says so) that streaming in a paid academy's app is allowed; separately, whether offline saving is allowed.

### Q-04 · Adhkar English source (was O4; adds R4 G)
- **Question:** Which licensed source should we ask for the other Adhkar groups (after prayer, before sleep, waking, home, travel)? For example the author of the current MIT dataset, or the publisher of an English Hisn al-Muslim.
- **Recommended default:** Ask the MIT dataset's author first; until then only Morning and Evening show (B-217 hides the rest from families).
- **Unblocks:** B-069 Adhkar groups.
- **Decision (2026-12-23):** Newer owner instruction: the full authentic Hisn al-Muslim collection with references, categories, a random dhikr card and a "by hadith book" view (B-260, B-261). Ask the current MIT dataset's author first, then an English Hisn al-Muslim publisher. Groups whose English text is not licensed stay hidden from families and readers (B-217 rule) until it is.
- **Still needed from outside:** A licence for the English Hisn al-Muslim text (dataset author or publisher).

### Q-05 · Content reviewer sign-off, Basmala, Tasbeeh form, and the review gate (was O5; adds R3 Settings, R4 D, H)
- **Question:** (a) Who is the qualified teacher who signs off the Quran and Adhkar text? (b) May the Basmala show as a separate header above ayah 1 (display only; the Tanzil file stays the same)? (c) Is the after-prayer Tasbeeh 33/33/34, or should we also offer 33/33/33 plus the closing words? (d) In a live build, should the Read switches stay locked until a real review (name, date, text version) is saved?
- **Recommended default:** (a) your senior Teacher; (b) yes, with the teacher's approval, switch stays OFF until then; (c) keep 33/33/34 only; (d) yes, lock them.
- **Unblocks:** B-210 (turning the header on), B-076, B-183, B-218 form, Read side in production.
- **Decision (2026-12-23):** Default. (a) The academy's senior Teacher is the content reviewer. (b) Yes, the Basmala shows as a separate header above ayah 1 (display only, the Tanzil file is unchanged); the switch is turned on once the senior Teacher records the review. (c) After-prayer Tasbeeh is 33/33/34 (this is also Tasbeeh Fatimah, B-258). (d) Yes, in a live build the Read switches stay locked until a real review (name, date, text version) is saved. B-076, B-183, B-210 unblocked.
- **Still needed from outside:** The senior Teacher to do the review and record name, date and text version (academy, not a third party).

### Q-06 · Email provider and sending domain (was O6)
- **Question:** Which email provider and domain should Rattil send from (password reset, legal notices)?
- **Recommended default:** A transactional provider with a UK or EU region, sending from a subdomain such as `mail.` of your website, with SPF and DKIM set.
- **Unblocks:** B-114 at real volume, B-115 (if staff reset by email), B-019 legal notices by email.
- **Decision (2026-12-23):** Default. A transactional email provider with an EU or UK region (Resend, already planned in the README), sending from a `mail.` subdomain of the academy's website with SPF, DKIM and DMARC. The same provider is set as Supabase Auth's SMTP so reset emails work at volume. B-019 reopened.
- **Still needed from outside:** Open the email account; add the DNS records on the website's domain; give the API key and SMTP details.

### Q-07 · Stripe webhook events (was O7)
- **Question:** Please tick these events on the Stripe webhook endpoint, test mode first: `customer.subscription.updated`, `refund.created`, `refund.updated`, `checkout.session.expired`, and the donation events in the README.
- **Recommended default:** Yes, test mode now, live at launch.
- **Unblocks:** B-016, B-018, B-021, B-070, B-086 (stop a monthly gift, now P1).
- **Decision (2026-12-23):** Default. Tick the events in test mode now and in live mode at launch.
- **Still needed from outside:** The owner ticks the events on the Stripe webhook endpoint (test, then live).

### Q-08 · Stripe test-mode runs (was O8)
- **Question:** Please do the five Stripe test runs listed in `dev_log.md` (one checkout; the duplicate flow; a multi-part refund; refunds by payment intent; adding a learner to a live test subscription) and send the results.
- **Recommended default:** Yes, before any real payment. Do not upgrade the `stripe` package past 17.7.0 yet.
- **Unblocks:** B-013, B-016, B-021, B-024, UK launch.
- **Decision (2026-12-23):** Default. The five Stripe test-mode runs are done before any real payment. Do not upgrade the `stripe` package past 17.7.0 before B-095.
- **Still needed from outside:** The owner runs the five test-mode runs and sends the results.

### Q-09 · Lawyer review of the legal wording (was O9)
- **Question:** Can a lawyer (or you) sign off the pre-contract summary, cancel and refund screens, the notices and the express-start choice?
- **Recommended default:** Yes, before the UK launch; we keep today's wording until then.
- **Unblocks:** UK launch (B-016 to B-021), and the confirmation wording in B-171 and B-188.
- **Decision (2026-12-23):** Default. A lawyer signs off the wording before the UK launch; today's wording stays until then.
- **Still needed from outside:** A UK (and Ireland) consumer lawyer's sign-off.

### Q-10 · Gift Aid and charity number (was O10; adds R1 §15)
- **Question:** Is the academy, or a linked charity, registered? If yes, what is the number?
- **Recommended default:** If not registered, keep "Gifts are not tax deductible" and no Gift Aid.
- **Unblocks:** B-070 Gift Aid; a later Gift Aid claims item.
- **Decision (2026-12-23):** Default. Until a charity number is given, receipts say "Gifts are not tax deductible" and Gift Aid stays off.
- **Still needed from outside:** The charity number, if the academy or a linked charity is registered.

### Q-11 · Privacy notice, retention policy and DPIA (was O11)
- **Question:** Please supply the privacy notice, retention policy and DPIA text (legal content we cannot write).
- **Recommended default:** None; we link to whatever you supply.
- **Unblocks:** B-059, and the link targets in B-192 (onboarding), B-117 (sign-up) and B-221 (reader Help and legal).
- **Decision (2026-12-23):** Default. We link to whatever the owner supplies (B-059, B-117, B-192, B-221). The texts must also cover the new on-phone data: location for prayer times and the translation default, the Fajr alarm photo (kept on the phone only), voice counting, and guest donations.
- **Still needed from outside:** Privacy notice, retention policy and DPIA, written or checked by a lawyer or data-protection adviser.

### Q-12 · Hadith and 99 Names sources (was O11; adds R4 U)
- **Question:** For the 99 Names, should one of your Teachers write the English meanings (the academy owns them), or should we license a published set? For Hadith, should we ask sunnah.com for API access under its terms, or license a translation from a publisher?
- **Recommended default:** 99 Names written by your Teacher and reviewed; Hadith: ask sunnah.com.
- **Unblocks:** B-078 Names and Hadith content; B-209 and B-222 then show them.
- **Decision (2026-12-23):** Newer owner instruction: Hadith books Bukhari, Muslim, Abu Dawud, Tirmidhi, Nasa'i, Ibn Majah, Muwatta, Riyad as-Salihin and 40 Nawawi (B-263 to B-265). Source: ask sunnah.com for API or data access under its terms first; else license a publisher's translation. 99 Names with meanings (B-262): the meanings are written by the academy's Teacher and reviewed, so the academy owns them.
- **Still needed from outside:** sunnah.com's permission (or a publisher licence) for the Hadith text and English translations; the Teacher writes the 99 Names meanings.

### Q-13 · Server for in-app video (LiveKit) (was O11)
- **Question:** Do you want to rent a server for in-app video, or stay on Google Meet?
- **Recommended default:** Stay on Meet for launch (docs/03 option B).
- **Unblocks:** B-066; an in-app room fallback for scholar calls with no Meet link (B-235 only warns today).
- **Decision (2026-12-23):** Default. Stay on Google Meet for launch (docs/03 option B). B-066 is closed for launch and reopens if the owner rents a server.

### Q-14 · Admin style: phone and desktop
- **Question:** Style A (clear glass) is on the phones. For long office sessions on a computer, do you want "Style A Office": the same ink, Inter font and black buttons, but solid white surfaces on a flat warm grey, smaller table text, and dividers instead of cards, with a sidebar layout on wide screens?
- **Recommended default:** Yes: Style A on phones for every role; Style A Office for Coordinator and Admin from 600 px wide.
- **Unblocks:** B-186 (split into seven items once decided).
- **Decision (2026-12-23):** Default. Style A on phones for every role; "Style A Office" for Coordinator and Admin from 600 px wide. B-186 is split into B-186a to B-186g.

## New from the UX reviews

### Time and place

#### Q-15 · Where do the Coordinators and the Admin work?
- **Source:** R3 Across (time zones). 
- **Question:** Are the office staff in Pakistan, the UK, or both? Which time should office screens show first?
- **Recommended default:** Show both always ("9:00 PM UK · 2:00 AM PKT"); show the device's own time first.
- **Unblocks:** the default in B-125 (the item is not blocked).
- **Decision (2026-12-23):** Default. Office screens always show both times ("9:00 PM UK · 2:00 AM PKT"), the device's own time first.

#### Q-16 · 12-hour or 24-hour times for staff
- **Source:** R2 X7.
- **Question:** Do Pakistani staff prefer "2:30 AM" or "02:30"?
- **Recommended default:** 12-hour everywhere, as families see.
- **Unblocks:** the staff switch in B-109 (the item is not blocked).
- **Decision (2026-12-23):** Default. 12-hour times everywhere, for staff too.

#### Q-23 · Free slots by market
- **Source:** R3 Requests (Free slots).
- **Question:** docs/03 has one night shift covering the UK and Ireland, then US East. Should Free slots show these as separate groups, and is there a separate North America shift yet?
- **Recommended default:** One shift as docs/03 says, with two slot groups: "UK and Ireland" and "North America".
- **Unblocks:** B-187.
- **Decision (2026-12-23):** Default. One shift as docs/03 says, with two slot groups: "UK and Ireland" and "North America". B-187 unblocked.

### Teaching

#### Q-24 · Deadline for Teachers to accept classes
- **Source:** R2 T1.
- **Question:** Must a Teacher accept tonight's classes by a time (for example the shift start)? What happens if not?
- **Recommended default:** Accept by shift start; any class not accepted 30 minutes before it starts alerts the Coordinator.
- **Unblocks:** a later alert item (B-130 is not blocked).
- **Decision (2026-12-23):** Default. Teachers accept tonight's classes by shift start; a class not accepted 30 minutes before it starts alerts the Coordinator (new item B-272).

#### Q-25 · Who scores the placement assessment
- **Source:** R2 AS1 (P1).
- **Question:** docs/03 says "the Teacher sets the starting level; the QC explains the plan". The app has the QC score and place the learner. Which is right?
- **Recommended default:** Follow docs/03: the Teacher scores and places in the first class; the QC sees the result and explains it to the family.
- **Unblocks:** B-148 (P1).
- **Decision (2026-12-23):** Default (follows docs/03). The Teacher scores and places in the first class; the QC sees the result and explains it to the family. B-148 unblocked.

#### Q-26 · Weekly report day
- **Source:** R2 Q9; R1 §7.
- **Question:** On which day are weekly reports due and sent to families: Friday, or after a Monday to Sunday week?
- **Recommended default:** Monday to Sunday weeks, sent by Monday evening family time.
- **Unblocks:** B-245.
- **Decision (2026-12-23):** Default. Monday to Sunday weeks, sent by Monday evening family time. B-245 unblocked.

#### Q-27 · "Excused" for a Teacher
- **Source:** R2 A4.
- **Question:** When a QC marks the Teacher "Excused", is that class paid?
- **Recommended default:** Paid, with no deduction, because the academy agreed the absence; the class still needs a makeup (docs/03: academy-side absence means a makeup within 7 days).
- **Unblocks:** B-169.
- **Decision (2026-12-23):** Default. "Excused" is paid with no deduction; the class still needs a makeup within 7 days. B-169 unblocked.

#### Q-29 · Course-aware remarks
- **Source:** R2 R5.
- **Question:** Should Teachers pick a Qaida lesson number, or a surah and ayah range, instead of typing free text?
- **Recommended default:** Yes, with free text kept as a fallback; it makes progress and reports reliable.
- **Unblocks:** B-151.
- **Decision (2026-12-23):** Default. Teachers pick a Qaida lesson number, or a surah and ayah range; free text stays as a fallback. B-151 unblocked.

### Pay and scores

#### Q-17 · Staff pay currency
- **Source:** R2 P1; R3 Staff.
- **Question:** docs/03 sets pay at $250 a month. Are staff paid in US dollars, or in rupees? Should the app also show a rupee estimate?
- **Recommended default:** Pay in US dollars as docs/03 says, shown as "US$250"; no rupee estimate.
- **Unblocks:** B-165.
- **Decision (2026-12-23):** Default. Staff are paid in US dollars, shown as "US$250"; no rupee estimate. B-165 unblocked.

#### Q-18 · Are Coordinators on payroll?
- **Source:** R3 Staff (Invite).
- **Question:** Should Coordinators get a pay line (Nadia has none in the demo)?
- **Recommended default:** Yes, monthly salary like Teachers and QCs, set by the Admin.
- **Unblocks:** the Coordinator part of B-121 (not blocked).
- **Decision (2026-12-23):** Default. Coordinators are on payroll with a monthly salary set by the Admin (B-121).

#### Q-19 · Deduction divisor (confirm)
- **Source:** R3 Payroll.
- **Question:** docs/03 says a missed class deducts salary ÷ 220, so about $1.14 on $250. Is 220 still right?
- **Recommended default:** Keep 220 as docs/03 says.
- **Unblocks:** nothing blocked; confirms B-166 copy.
- **Decision (2026-12-23):** Default. Keep 220 (about $1.14 on $250), as docs/03 says.

#### Q-20 · Reason for "Approve anyway"
- **Source:** R3 Payroll.
- **Question:** When payroll is approved while attendance sheets are missing, must the Admin give a reason?
- **Recommended default:** Yes, a short reason stored with the month.
- **Unblocks:** B-167.
- **Decision (2026-12-23):** Default. "Approve anyway" needs a short reason, stored with the month. B-167 unblocked.

#### Q-21 · QC score weights
- **Source:** R3 QCs scorecard.
- **Question:** How much should each part of the QC score count: classes started on time, attendance marked, reports sent within 2 hours, overdue complaints?
- **Recommended default (a starting point to adjust):** started on time 40%, reports sent within 2 hours 30%, attendance marked 30%, minus 10 points per overdue complaint (never below 0). These follow the docs/03 quality targets.
- **Unblocks:** B-164.
- **Decision (2026-12-23):** Default. Started on time 40%, reports sent within 2 hours 30%, attendance marked 30%, minus 10 points per overdue complaint, never below 0. B-164 unblocked.

### Office

#### Q-22 · Holding a team for an overdue family
- **Source:** R3 Allotment.
- **Question:** May a Coordinator hold a team for a family whose payment is overdue?
- **Recommended default:** No hold until the payment clears; the sheet shows why (B-174).
- **Unblocks:** the Hold rule after B-174.
- **Decision (2026-12-23):** Default. No hold for a family whose payment is overdue until it clears; the Allot sheet says why (B-174, B-175).

#### Q-28 · Staff password reset
- **Source:** R2 L1.
- **Question:** When staff forget a password, do they reset it by email themselves, or only through the Admin?
- **Recommended default:** By email (needs Q-06), with an Admin "Send password reset" button as a backup.
- **Unblocks:** B-115.
- **Decision (2026-12-23):** Default. Staff reset by email themselves (needs Q-06), with an Admin "Send password reset" button as a backup. B-115 unblocked.
- **Still needed from outside:** The email account (Q-06) for sending at volume.

#### Q-30 · Complaint routing
- **Source:** R1 §11.
- **Question:** Today every complaint goes first to the team's QC. Should Billing complaints go straight to the office, and complaints about the Teacher go to a Coordinator (the QC is the Teacher's partner)? docs/03 already says a complaint about the QC's own team goes to the Admin.
- **Recommended default:** Billing and "Something else" go to a Coordinator; complaints about the Teacher or QC go to a Coordinator; lesson and homework complaints stay with the QC.
- **Unblocks:** B-203.
- **Decision (2026-12-23):** Default. Billing and "Something else" go to a Coordinator; complaints about the Teacher or the QC go to a Coordinator; lesson and homework complaints stay with the QC (a complaint about the QC's own team still goes to the Admin per docs/03). B-203 unblocked.

### Families

#### Q-32 · What do we promise new families?
- **Source:** R1 §1, R4 I.
- **Question:** Is the first (assessment) class free? Can every family choose a female teacher? What should the Welcome screen and the Learn tab promise? docs/03 recommends no trial and a first-week guarantee (refund minus the assessment class, B-022).
- **Recommended default:** No free class. Promise "First-week guarantee" only once B-022 is built; say "Female teachers for girls and women" (B-011 rule).
- **Unblocks:** B-220, and a trust line on the Welcome screen (B-198).
- **Decision (2026-12-23):** Default. No free class. "First-week guarantee" is promised only once B-022 is built; the Welcome screen says "Female teachers for girls and women".

#### Q-33 · "Download my data" format
- **Source:** R1 §10.
- **Question:** "Copy my data" puts personal data on the clipboard, which other apps can read. Should the download be a JSON file, a PDF, or both?
- **Recommended default:** A JSON file through the share sheet now; a PDF summary later if families ask.
- **Unblocks:** B-195.
- **Decision (2026-12-23):** Default. A JSON file through the share sheet now; a PDF summary later if families ask. B-195 unblocked.

#### Q-34 · Ages for free accounts and scholar questions
- **Source:** R4 B, L.
- **Question:** What is the minimum age for a free reading account? Can under-18s ask a scholar or book a call only through a parent's account?
- **Recommended default:** 16 and over for a free account in every country (simplest, and meets Ireland's digital age of consent of 16 in docs/03); under-18s ask a scholar only through a parent account.
- **Unblocks:** B-240, the age line in B-117.
- **Decision (2026-12-23):** Default. Free accounts are for 16 and over in every country; under-18s ask a scholar or book a call only through a parent's account. With today's sign-in decision, the age line shows when a person creates an account at the Send or Book step. B-240 unblocked.

#### Q-42 · Course descriptions
- **Source:** R4 I.
- **Question:** Please give one line per course (Noorani Qaida, Nazra, Tajweed, Hifz) for the Learn page.
- **Recommended default:** We draft them; you approve.
- **Unblocks:** B-220.
- **Decision (2026-12-23):** Default. We draft one line per course; under today's blanket approval the drafts stand unless the owner changes them. B-220 unblocked.

### Reader and Explore

#### Q-35 · Prayer-time defaults and reminders
- **Source:** R4 Q, G.
- **Question:** Which calculation method, Asr school and high-latitude rule should be the default for the UK, Ireland, the US and Canada? Should the app ask "Which mosque timetable do you follow?" on first use? Do you also want a daily Adhkar reminder (prayer reminders are already B-083)?
- **Recommended default:** Ask on first use which mosque timetable the person follows; until your Teacher names a method per country, keep today's default (Muslim World League, standard Asr, the current high-latitude rule). Daily Adhkar reminder off by default.
- **Unblocks:** B-224; a later Adhkar reminder item.
- **Decision (2026-12-23):** Default, with today's location rule. First use asks "Which mosque timetable do you follow?". Until a Teacher names a method per country: Pakistan and India use Karachi with Hanafi Asr (as B-078 already says), everyone else Muslim World League, standard Asr and the current high-latitude rule. The daily Adhkar reminder is off by default. B-224 unblocked.

#### Q-36 · Hijri moon-sighting authority
- **Source:** R4 S.
- **Question:** Which authority does the academy follow for the Hijri date adjustment, so we can name it under the calendar?
- **Recommended default:** Name the authority your local mosque follows; until then keep today's note.
- **Unblocks:** the authority line in B-226.
- **Decision (2026-12-23):** Default. Keep today's note under the calendar until the owner names the authority his local mosque follows.

#### Q-37 · Zakat prices and paying Zakat
- **Source:** R3 Settings; R4 T.
- **Question:** Who updates the gold and silver prices, and how often? Should the Zakat result link to "Pay Zakat through Rattil" (Donate has a Zakat cause)?
- **Recommended default:** The Admin, monthly (the app reminds after 30 days, B-184); no link to Donate until your Zakat policy is reviewed by your Teacher.
- **Unblocks:** a "Pay Zakat" link after B-227.
- **Decision (2026-12-23):** Default, with today's Zakat instruction. The Admin updates gold and silver prices monthly (reminder after 30 days, B-184). The calculator uses the silver nisab by default with a gold option (B-266). "Pay Zakat through Rattil" shows only when the Admin has ticked "We can accept Zakat" with a policy text the senior Teacher reviewed (B-070 rule).
- **Still needed from outside:** The academy's Zakat policy text, reviewed by the senior Teacher, before Zakat is offered.

#### Q-40 · Copy and Share an ayah
- **Source:** R4 D.
- **Question:** May readers copy and share ayahs with the reference and "Tanzil text" (the Tanzil licence allows verbatim copies with the source)?
- **Recommended default:** Yes, Arabic text only, with the reference and source.
- **Unblocks:** B-213.
- **Decision (2026-12-23):** Default. Copy and Share give the Arabic text with the reference and "Tanzil text". A translation is added to the shared text only where its licence allows. B-213 unblocked.

#### Q-41 · Promotion on worship screens
- **Source:** R4 P.
- **Question:** How much should Rattil advertise classes on Prayer times, Qibla, Hadith and similar screens?
- **Recommended default:** The "Learn with Rattil" banner only on the Explore hub and after Zakat and the Quran (this is how B-208 is being built).
- **Unblocks:** confirms B-208.
- **Decision (2026-12-23):** Default. The "Learn with Rattil" banner shows only on the Home/Explore hub and after Zakat and the Quran (B-208).

### Donations and staff

#### Q-31 · Donate for staff
- **Source:** R2 X9; R4 O, W.
- **Question:** Should Teachers, QCs, Scholars, Coordinators and the Admin see the Donate button?
- **Recommended default:** No; hide it for staff roles (families and readers keep it).
- **Unblocks:** B-106.
- **Decision (2026-12-23):** Default. Donate is hidden inside the staff work screens (Teacher, QC, Scholar, Coordinator, Admin). Families and readers keep it on Home, and anyone can still give from the Welcome screen without signing in. B-106 unblocked.

#### Q-38 · What scholars may do themselves
- **Source:** R4 W.
- **Question:** May a scholar move or cancel a booked call, block time off, or mark a no-show, or must these go through the Admin?
- **Recommended default:** Scholars may block time off and mark no-shows; moving or cancelling a booked call goes through the Admin, who tells the reader.
- **Unblocks:** B-239.
- **Decision (2026-12-23):** Default. Scholars may block time off and mark no-shows; moving or cancelling a booked call goes through the Admin, who tells the reader. B-239 unblocked.

#### Q-39 · How live donations are paid
- **Source:** R4 O.
- **Question:** In live mode, should Donate open Stripe Checkout (with Apple Pay and Google Pay where the phone supports them), and should there be a review step first?
- **Recommended default:** Yes: a short review sheet, then Stripe Checkout.
- **Unblocks:** B-229.
- **Decision (2026-12-23):** Default, with today's gateway instruction. A short review sheet, then Stripe Checkout (Apple Pay and Google Pay where the phone supports them) for GBP, EUR, USD and CAD; PKR gifts go through a Pakistani gateway (B-269 to B-271). B-229 unblocked.
- **Still needed from outside:** A Stripe live account; a Pakistani gateway merchant account (sandbox and live keys).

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
