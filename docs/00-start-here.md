# Rattil: online Quran academy project (context for a new chat)

Paste this file first into any new chat. It holds everything decided so far. The other files in this folder hold the full detail.

Prepared 20 Dec 2026. "Rattil" is a placeholder name.

## The idea

A subscription service where Muslim families, mainly in the **UK, Ireland, USA and Canada**, pay monthly in advance for **live 1-on-1 Quran classes** for children and adults. Every class has three people: the **learner**, a **Quran Teacher** (based in Pakistan, teaches in Urdu or Arabic) and a **QC (quality control) person** who speaks English with the child and family, checks quality and marks attendance.

## Roles (separate logins)

| Role | Does |
| --- | --- |
| Parent (account holder) | Adds children or themselves as learners, pays, sees the timetable, joins classes, reads daily and monthly reports, chats, changes time (2x a month), cancels classes, raises complaints, cancels the subscription |
| Learner | Profile inside the parent account; no separate login |
| Quran Teacher | Shift timetable, joins class, logs the lesson, chats with parents, sees salary |
| QC | Joins every class, adds the Google Meet link, starts and ends class, marks attendance, turns the teacher's log into an English daily report, rates teachers, handles complaints |
| Coordinator | Assigns new learners to teams, manages slots, approves extra time changes and makeups, chases overdue payments |
| Admin | Staff and teams, prices, settings, payroll, finance, reports |

## Key decisions

| Area | Decision |
| --- | --- |
| Class format | 1-on-1 live video; family group classes later (Phase 2) |
| Class length | 30 or 45 minutes, with a 15-minute gap between classes |
| Plan | 5 days a week, monthly, prepaid |
| Courses | Noorani Qaida, Nazra, Tajweed, Hifz, Islamic Studies |
| Learners | Children and adults, no age limit |
| Teacher choice | Parent picks a male or female teacher and QC; female teacher costs more |
| Trial | No free trial. Pay first; the first class is an assessment |
| Timetable | Fixed school-style slots. Parent gives a preferred time per child at sign-up. Time can be changed twice a month |
| Teams | Fixed pairs: 1 Teacher + 1 QC |
| Team capacity | 8-hour shift: 10 learners (30-min classes) or 8 learners (45-min classes) |
| Salaries | $250 a month each for Teacher and QC (about Rs 70,000) |
| Price | $100 a month (30 min) / $120 (45 min). UK: about £79 / £95, **plus 20% VAT** |
| Add-ons | Female teacher premium; recordings £30 a month (kept 30 days); 10% sibling discount |
| Payments | Stripe, monthly prepaid, 5-day grace period, then classes pause |
| Reports | Daily report after every class + automatic monthly report |
| Chat | In-app only; staff never see parents' phone numbers |
| Video | **Google Meet**: the QC creates the meeting (or the Meet API creates it), pastes the link, and the parent gets a "Join now" button. Built-in video (LiveKit) later if needed |
| Staff location | Pakistan; night shift about 21:00–04:15 Pakistan time in winter (UK evenings, then US East after school) |
| Company | UK limited company (Stripe does not support Pakistan-resident accounts directly) |

## Class policies

- Cancel 12+ hours ahead: makeup credit (max 2 a month). Later, or no-show: counts as taken.
- Teacher or QC absent, or academy cancels: makeup within 7 days.
- Attendance: Present, Late (10+ minutes late), Absent (no join by 20 minutes).
- Pause up to 1 month a year. Cancel online any time; ends at the end of the paid month.

## Financial model (current inputs: $100 a learner, 10 learners per team, $250 salaries, 90% of seats filled)

| Learners | Revenue / month | Profit / month | Margin |
| --- | --- | --- | --- |
| 100 | $10,000 | −$895 | −9% |
| 300 | $30,000 | $4,145 | 14% |
| 500 | $50,000 | $8,935 | 18% |
| 1,000 | $100,000 | $19,770 | 20% |
| 2,000 | $200,000 | $43,655 | 22% |
| 5,000 | $500,000 | $115,060 | 23% |

Break-even is about 150 learners. Salaries take about $62 of every $100. **Not yet modelled:** UK VAT, the founder's salary, taxes, insurance, accountant. The video line still uses $3 per learner (built-in video); Google Meet is about $0.78 per learner.

## Most important findings (researched Dec 2026; not legal or tax advice)

1. **UK VAT:** tuition sold by a company is not VAT-exempt. Registration is compulsory above £90,000 a year (about 95 UK learners). Price UK plans as £79 + VAT, or UK margin drops to about 3%.
2. **UK subscription rules start 1 Jan 2027:** clear pre-sign-up info, renewal reminders, easy online cancellation. 14-day cooling-off applies (refund minus classes taken if the parent asked to start early).
3. **Apple / Google:** real-time 1-on-1 classes can use Stripe; group classes and recordings may need in-app payment, so sell those on the website only.
4. **Child data:** UK Children's Code, US COPPA (parental consent, retention policy), Ireland digital age of consent 16. Recording needs consent from everyone (US all-party states).
5. **Staff checks:** ID, references, teaching test, Pakistani police character certificate, safeguarding training, a named safeguarding lead.
6. **Prayer and clock changes:** the shift moves an hour earlier in summer; Fajr in Lahore is about 03:20 in June, so the summer shift must end before then. 2027 clock changes: US 14 Mar / 7 Nov, UK 28 Mar / 31 Oct.
7. **Google Meet costs:** one Workspace Business Starter licence per QC ($7 a month, annual). About $780 a month at 1,000 learners vs about $3,000 for built-in video. Free Gmail allows 3-person calls up to 60 minutes but gives no admin control. Recordings need Business Standard ($14).

## Critique and recommended changes (latest discussion)

- A QC in every class doubles staff cost. Test a **bilingual teacher model** (English-speaking teacher at about $350; 1 QC supervises about 5 teachers): margin about 32% at 1,000 learners instead of 20%. Keep "QC in every class" as a $120 premium plan.
- Add a **3-day plan** (about $70) and pair learners in one seat (Mon/Wed/Fri + Tue/Thu).
- **Female teachers on night shifts** will be hard to hire: shorter UK-evening-only shifts from home, plus an internet and backup power allowance.
- **Don't build the full app first:** run a 2-month pilot with 20–30 families using a simple website, Stripe links, Google Meet and WhatsApp. Measure sign-ups, month-2 retention and whether parents value the QC.
- **Realistic year 1:** 200–400 learners, not 5,000. Plan 6–9 months of runway.
- **Seasonality:** summer pauses (families travel to Pakistan), Ramadan peak (expected 8 Feb–8 Mar 2027). Offer a paid summer slot hold and an annual prepay discount.

## Marketing plan

- Start with the **UK + Ireland**, launched in January before Ramadan. Add USA + Canada from about September.
- In Pakistan, advertise only for **hiring** (female teachers, English-speaking QCs), not customers.
- Channels: mosque and madrasa partnerships (London, Birmingham, Bradford, Manchester, Dublin), Facebook and Instagram ads in English and Urdu, Google search ads, referrals (half a month off for both families), Muslim parenting influencers.
- Message: an English-speaking QC in every class, daily reports, recorded classes, female teachers, child safety. Don't compete on price.
- Budget: about $9,000–12,000 over the first 3 months to reach about 150 learners; stop any channel costing more than $80 a learner.

## Status of deliverables

- Product spec with two tabs (spec + business rules): `docs/02` and `docs/03`.
- Financial model: `financial-model/model.md` and `model-inputs-and-scenarios.csv`.
- Clickable prototype with demo logins for all roles, connected data and the Google Meet flow: `prototype/index.html`. Open it in any browser; data saves in the browser.

## Open questions

- Final app name and logo
- Real prices in each currency, female premium amount, sibling discount
- Bilingual teacher model vs QC in every class (decide after the pilot)
- Exact slot times per shift; summer timetable
- Staff contracts and Pakistan tax advice; UK accountant on VAT
