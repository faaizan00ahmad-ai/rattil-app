# Business rules, use cases and compliance

Researched Dec 15, 2026. Not legal or tax advice: confirm the tax and legal points with a UK accountant and solicitor before launch.

## Four findings that change the plan

1. **UK VAT is the biggest cost not yet in the model.** HMRC says tuition sold by a company is not exempt, even when the teacher owns the company ([HMRC VATEDU40500](https://gov.uk/hmrc-internal-manuals/vat-education-manual/vatedu40500)). Registration is compulsory above £90,000 of taxable turnover a year, which about 95 UK learners at £79 reach. At £79 including VAT you keep £65.83, and the margin on UK learners drops from about 20% to about 3%. Price UK plans as £79 + VAT, or about £95 including VAT, unless your accountant finds a better structure.
2. **New UK subscription law starts 1 January 2027**, the month you launch ([Lexology](https://www.lexology.com/library/detail.aspx?g=577a1486-a977-4843-94de-08e3a192c1d9)). Build clear pre-sign-up information, renewal reminders and online cancellation from day one.
3. **Apple only exempts real-time 1-on-1 services from in-app payment.** One-to-few services (family group classes) and non-real-time features (recordings, messaging) may need Apple's in-app payment ([Apple forum, guideline 3.1.3(d)](https://origin-devforums.apple.com/forums/profile/ServiceApp556)). Sell group classes and the recording add-on on the website only, not inside the iPhone app.
4. **The night shift hits Fajr in summer.** Fajr in Lahore is about 03:18–03:21 in June ([TrueCalendar](https://truecalendar.com/prayer-times/pakistan/lahore/2026/6)). Combined with daylight saving in the UK and US, the shift must move and include prayer breaks.

## Learner lifecycle

*Diagram: Classes run only while a family is Active (learner lifecycle · 9 states)*

A family can cancel online at any point; cancellation takes effect at the end of the paid month. A payment that clears during Overdue or Suspended puts the family straight back to Active.

## Use cases by role

| Role | Main cases | Edge cases the system must handle |
| --- | --- | --- |
| Parent | Sign up, add child or self, pick teacher gender, class length and slot, pay, join class, read daily and monthly reports, chat, change time, cancel a class, buy recordings, cancel subscription | Second child mid-month (pro rata); preferred slot full (waitlist or nearest free slot); card fails (5-day grace, then pause); cancels within 14 days of signing (refund minus classes taken); travelling to another time zone (timetable shows home time, with a note); a third time change in one month (goes to Coordinator); siblings who want one group class |
| Learner | Joins from the parent's device; adult learner uses own profile under the account | Child joins late or drops (rejoin within class time); no camera (audio-only allowed, QC notes it); learner reaches course end (move to next course) |
| Quran Teacher | See shift, start class, log lesson, chat with parents, see salary | Teacher absent (cover teacher from bench, makeup within 7 days); internet or power cut mid-class (QC continues or class becomes makeup); teacher leaves (learners move to a team with the same gender) |
| QC | Join every class, translate, mark attendance, send daily report, review recordings, rate teacher, handle complaints | QC absent (cover QC; class never runs without a QC); safeguarding concern seen in class (report to safeguarding lead within 24 hours); complaint about own team (escalate to Admin) |
| Coordinator | Allot learners, manage slots, approve extra time changes and makeups, chase overdue payments, set up group classes | No free team at that time with the right gender (offer nearest slot, start waitlist, flag hiring); team over 90% full (open new team); clock-change weeks (re-check every clash) |
| Admin | Staff, teams, prices, settings, payroll, finance, reports, refunds | Chargeback (suspend, gather class logs as evidence); data deletion request (delete within 30 days, keep invoices for tax); price change (30 days' notice); Eid and holiday calendar |

## Rules: scheduling, time zones, prayer and clock changes

The learner's local time never moves; the staff timetable in Pakistan time moves instead, because Pakistan has no daylight saving.

| Rule | Default | Why |
| --- | --- | --- |
| Slot grid | 30-min class + 15-min gap = 45-min slots; 45-min class + 15-min gap = 60-min slots | Your decision; teams are either 30-min (10 seats) or 45-min (8 seats) |
| Store times | Every class stored in UTC with the learner's home time zone | Clock changes then move staff times automatically |
| Winter shift (Nov–Mar) | 21:00–04:15 Pakistan time: UK and Ireland 16:00–19:45, then US East 15:30–17:45 | After-school hours in each market |
| Summer shift (Mar–Oct) | Starts an hour earlier: about 20:00–03:15 Pakistan time | UK and US clocks go forward; Pakistan's do not |
| 2027 clock changes | US and Canada: 14 Mar and 7 Nov. UK and Ireland: 28 Mar and 31 Oct | In the weeks between, UK and US slots sit one hour closer together; the engine re-checks every team for clashes 14 days before each change and alerts the Coordinator |
| Prayer breaks | A 15-minute break is blocked wherever Isha or Fajr (Lahore times) falls inside a shift; the last class must end 15 minutes before Fajr | In June, Fajr is about 03:20, so the summer shift must end by about 03:05 |
| Ramadan (expected 8 Feb–8 Mar 2027) | Optional Ramadan timetable: suhoor break before Fajr; parents can move class times without using their 2 monthly changes | Staff are fasting on a night shift |
| Eid and holidays | Admin sets the academy calendar; classes on those days are not billed, or are made up | Avoids complaints about paying for missed days |
| Time changes | 2 per learner per month from Settings; applies to all remaining classes and rolls over; the 3rd needs the Coordinator | Your decision |
| Team opening | Open a new team when a shift's seats are over 90% full | Keeps a free seat for time changes and makeups |
| Siblings | Placed in back-to-back slots with the same team where possible | One evening routine for the family |

## Rules: classes, attendance, cancellations and makeups

| Situation | Rule |
| --- | --- |
| Class can start | Only when the Teacher and the QC are both in the room. If the QC is missing after 5 minutes, a cover QC joins; the class never runs with one adult alone. |
| Attendance | Automatic from join and leave times: Present, Late (joined 10+ minutes late), Absent (no join by 20 minutes). QC can correct it with a reason. |
| Minutes taught | From the call log, shown in the daily report |
| Parent cancels 12+ hours ahead | Makeup credit. Max 2 per learner per month, used within the same month |
| Parent cancels under 12 hours, or no-show | Counts as taken; staff are paid |
| Academy cancels, or Teacher or QC absent | Mandatory makeup within 7 days, or a credit on the next invoice |
| Technical failure | Our side: treated as academy cancellation. Learner's side, after 10+ minutes taught: counts as taken. |
| First class | Assessment: the Teacher sets the starting level; the QC explains the plan to the family |
| Daily report | Teacher logs the lesson; QC adds an English note and sends it within 2 hours of the class |
| Monthly report | Sent automatically on the last day of the month |
| Course progress | Tracked by lesson, surah, ayah or page; on finishing a course, the QC suggests the next one |
| Family group class | 2–4 siblings, one room, one team; billed as a family package; reports stay per child |
| Recording | Only if the parent bought the add-on and gave consent. Everyone sees a red Recording sign. Deleted after 30 days |

## Rules: billing, pricing, tax and refunds

| Rule | Default | Why |
| --- | --- | --- |
| Price | $100 for 30 min, $120 for 45 min, 5 days a week, prepaid monthly; local prices set by Admin | Financial model |
| Add-ons | Female teacher premium; recording £30 a month; sibling discount 10% from the 2nd learner; family package for group classes | Your decisions |
| First payment | Taken before the Coordinator allots a team | No free trial |
| Mid-month changes | New learner charged pro rata; removed learner credited on next invoice | Fair to families, simple to explain |
| Renewal | Charged on the 1st of each month; reminder 7 days before | Required in the UK from January 2027 |
| Failed payment | Stripe Smart Retries plus automatic emails; family marked Overdue; classes pause after 5 days; resume as soon as payment clears | Stripe retries failed subscription payments automatically ([Stripe docs](https://docs.stripe.com/billing/revenue-recovery/smart-retries?locale=en-US)) |
| Cooling-off (UK, Ireland) | 14 days from sign-up. Classes start early only if the parent ticks an express request; if they then cancel, refund minus classes already taken | UK Consumer Contracts Regulations, reg. 36 ([legislation.gov.uk](https://www.legislation.gov.uk/uksi/2013/3134/regulation/36/made?view=plain)) |
| Cancel subscription | Online in two taps, effective at the end of the paid month, with a confirmation email | UK subscription rules from 1 January 2027 |
| Price changes | 30 days' notice, with the option to cancel | Trust and UK subscription rules |
| Pause | Up to 1 month a year; the slot is held only if the parent pays a hold fee (Admin setting) | Travel and Umrah are common |
| Chargeback | Account suspended; class logs and attendance sent to Stripe as evidence | Protects margin |

**Tax by market**

| Market | What applies | Action |
| --- | --- | --- |
| UK | Company-sold tuition is standard-rated; registration compulsory above £90,000 taxable turnover in a rolling 12 months ([Avalara](https://www.avalara.com/us/en/vatlive/country-guides/europe/uk/uk-vat-registration.html)) | Price UK plans so VAT is covered; register once over the threshold |
| Ireland | Since 1 January 2025, live online education sold to EU consumers is taxed where the consumer lives ([Deloitte](https://www.deloitte.com/be/en/services/tax/blogs/change-in-place-of-supply-rules-for-live-virtual-events.html)); the EU applies a nil registration threshold to non-EU suppliers ([Tax Adviser](https://taxadvisermagazine.com/print/pdf/node/6830)) | Ask your accountant whether Irish VAT applies from the first sale and whether an education exemption covers it; register for the EU One Stop Shop if needed |
| Canada | Non-resident sellers of digital products or services to Canadian consumers must register for GST/HST above C$30,000 in 12 months ([CRA FAQ](https://www.canada.ca/en/revenue-agency/programs/about-canada-revenue-agency-cra/federal-government-budgets/faq-relation-electronic-commerce-supplies.html)) | Track Canadian sales; register when they pass C$30,000 |
| USA | No federal VAT; state sales tax rules differ | Ask your accountant once you launch in the US |
| Pakistan | Staff pay and company income | Get Pakistan tax advice on paying contractors from a UK company |

## Rules: staff, payroll, quality, safeguarding and data

| Area | Rule |
| --- | --- |
| Hiring checks | ID check, two references, a teaching test, and a Pakistani police character certificate. UK DBS checks only cover UK records, and the government strongly recommends records from the person's own country ([GOV.UK](https://gov.uk/government/publications/where-to-apply-for-criminal-record-checks-in-the-uk-and-overseas/where-to-apply-for-your-criminal-record-check)) |
| Training | Every new staff member completes safeguarding training before their first class; the DfE publishes free e-learning for tuition providers ([GOV.UK](https://www.gov.uk/government/publications/keeping-children-safe-in-out-of-school-settings-code-of-practice/keeping-children-safe-during-community-activities-after-school-clubs-and-tuition-non-statutory-guidance-for-providers-running-out-of-school-settings)) |
| Safeguarding lead | One named Designated Safeguarding Lead (plus a deputy) receives every concern within 24 hours |
| Contact | Staff never see parents' phone numbers or emails; all chat in the app, auditable by Admin; no staff-to-child private messages |
| Teams | Fixed Teacher + QC pairs; female-only teams available for girls and women |
| Probation | 3 months; reviewed on punctuality, QC ratings and parent feedback |
| Quality targets | On time 98%+, average QC rating 4.5+, daily report sent within 2 hours, parent complaints under 2% of learners a month |
| Payroll | Monthly salary ($250 for Teacher and QC). An absence with no makeup deducts salary ÷ 220 classes per missed class. Learner no-shows are still paid. Admin approves on the 30th |
| Bonus (option) | Retention bonus when 90%+ of a team's learners renew |
| Cover bench | About 10% extra staff on call each shift |
| Data kept | Recordings 30 days; chat and reports while the account is active + 12 months; invoices as long as tax law requires; full deletion on request within 30 days |
| Child accounts | No child logins; the parent account holds all learner profiles and gives consent |

## Compliance check

| Requirement | Applies to us? | What to build |
| --- | --- | --- |
| UK Children's Code (ICO): 15 standards for services likely used by under-18s | Yes. It covers non-UK companies processing UK children's data too ([ICO](https://ico.org.uk/for-organisations/uk-gdpr-guidance-and-resources/childrens-information/childrens-code-guidance-and-resources/introduction-to-the-childrens-code)) | Data protection impact assessment, privacy settings high by default, no ads or tracking of children, plain-language privacy notice for parents and children |
| US COPPA (children under 13), amended rule | Yes, for US learners. Compliance with the amendments was due by 22 April 2026 ([Federal Register](https://www.federalregister.gov/documents/2025/04/22/2025-05904/childrens-online-privacy-protection-rule)) | Verifiable parental consent at sign-up (card payment plus a consent tick), a written children's data security programme and a published retention policy ([Latham & Watkins](https://www.lw.com/en/insights/2025/05/ftc-publishes-updates-to-coppa-rule)) |
| Ireland: digital age of consent 16 | Yes, where we rely on consent ([Linklaters](https://www.linklaters.com/en/insights/data-protected/data-protected---ireland)) | Parent gives consent for every learner under 16 |
| Recording consent, US all-party states | Yes, for recordings. States include California, Florida, Illinois, Maryland, Massachusetts, Montana, Nevada, New Hampshire, Pennsylvania and Washington ([Rev](https://rev.com/blog/phone-call-recording-laws-state)) | Recording only with consent from the parent (or adult learner) and from staff in their contract; a visible Recording sign for everyone |
| UK safeguarding guidance for tuition providers (non-statutory) | Yes, as best practice; it covers safeguarding, staff suitability and governance ([GOV.UK](https://gov.uk/government/publications/information-for-providers-on-keeping-children-safe-in-sports-clubs-and-other-extra-curricular-activities)) | Safeguarding policy published on the website, safeguarding lead, training, incident log |
| UK cooling-off and subscription rules | Yes (see Billing) | Express-request tick, cancellation form, renewal reminders, online cancel |
| Apple payments | Real-time 1-on-1 can use outside payment; one-to-few must use Apple's in-app payment ([Apple forum](https://origin-devforums.apple.com/forums/profile/ServiceApp556)); asynchronous services are not treated as real-time ([Apple forum](https://origin-devforums.apple.com/forums/profile/satek/replies)) | iPhone app sells only 1-on-1 plans; group classes and recordings bought on the website |
| Google Play payments | Play Billing is required for digital goods and must not be used for physical services ([Google Play](https://play.google.com/about/monetization-ads/payments)); in the US it is not required while a court injunction is in effect ([Google](https://notifications.google.com/g/vib/APy2Ad0HrLjmtW9VPv9sPku0a9YdkWEAW3T1LabkQWM5RKlXxojIJc2Mwxch9tlSsm9FATjioOdPkCHIBqt9Bk0Ldhzqh4o3RkTN5gvvuvfy9Q1S9qU2-T6Ql_Kn546cJAn73Hg)) | Same approach as Apple; confirm at review |
| Stripe account | Stripe does not support direct account creation for Pakistan residents ([Skydo](https://www.skydo.com/people-ask/how-to-make-stripe-account-in-pakistan)) | Register a UK company with a UK bank account |

## Options to decide

| Decision | Options | Recommendation |
| --- | --- | --- |
| Video for classes | A. Built-in video (LiveKit), about $3 per learner a month. B. Google Meet hosted by the QC, links shown behind a Join button. C. Free Gmail Meet accounts | **B for launch.** One Google Workspace Business Starter licence per QC at $7 a month on an annual plan ([Google](https://workspace.google.com/pricing?hl=pl%2F)), about $0.80 per learner. Free accounts allow 3-person calls of up to 60 minutes ([Google Meet Help](https://support.google.com/meet/thread/185794599/is-there-a-time-limit-for-meetings-on-the-free-version?hl=en)), but give you no admin control over the accounts staff use with children. Move to A later if you need in-app video. |
| How the Meet link gets in | Manual: QC creates the meeting in Google Meet and pastes the link. Automatic: the app creates the meeting through the Meet API | **Both.** Automatic by default: the Meet REST API creates meeting spaces and returns participant records for attendance ([Google for Developers](https://developers.google.com/meet/api)). Manual paste as backup. |
| Recordings with Meet | Business Standard ($14 per QC a month) records to the QC's Drive ([Google](https://workspace.google.com/pricing?hl=ch)) / drop recordings | Start without recordings; add Standard licences only for teams whose families buy the add-on |
| UK price and VAT | Keep £79 including VAT / £79 + VAT (£94.80) / self-employed teachers selling directly | **£79 + VAT**, shown clearly; ask an accountant about other structures |
| Company | UK company / US company | **UK company**: Stripe, UK customers and VAT handled in one place |
| Recording add-on | Keep (web-only purchase) / drop | Keep, sold on the website only |
| Trial | None / free trial / first-week guarantee | **No trial, first-week guarantee**: refund minus the assessment class |
| Staff status in Pakistan | Contractors / employees of a Pakistani entity | Contractors at first; take Pakistan legal advice before 50 staff |
| Group classes | Launch / later | Later (Phase 2), sold on the website |
| Women and girls | Choice / female-only team by default | Female-only team by default for adult women and girls 10+, changeable by the parent |

## Sources

Each rule links to its source in the tables above. Main sources: HMRC VAT Education Manual, GOV.UK guidance on safeguarding in tuition and overseas criminal record checks, the UK Consumer Contracts Regulations, the US Federal Register (COPPA rule), the ICO Children's Code, Ireland's Data Protection Commission guidance via Linklaters, Apple and Google developer policies, Google Workspace pricing and Meet API documentation, Stripe documentation, and the Canada Revenue Agency.
