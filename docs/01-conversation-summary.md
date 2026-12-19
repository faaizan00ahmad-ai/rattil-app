# Conversation summary (in order)

A summary of each request and what came out of it. This is not a word-for-word transcript.

## 27 Nov 2026

1. **App concept.** A mobile app (web app later) with sign-in for Parents, Staff and Admin. Muslim families worldwide, mainly in the UK, Ireland, USA and Canada, subscribe for children's Quran classes. Staff roles: Quran Teacher and QC.
2. **Class model.** 3-way video (learner + Teacher + QC). The QC speaks English, checks quality and attendance, and talks to the family. Teacher and QC have allotted children, slots and timings. A staff member handles bookings, timings and late payments. Payments are prepaid.
3. **Clarifying questions** were asked (families, classes, QC, coordinator, video, payments, communication, tech).
4. **Decisions:** fixed Teacher + QC pairs; schedule set once a month, with changes through management; coordinator duties at first given to QC (later a separate Coordinator role); per-child monthly price plus a family package; multiple children per parent; group classes for siblings later.
5. **Product spec written** as a doc (overview, roles, flows, scheduling, billing, screens, data model, architecture, safeguarding, roadmap, open questions).
6. **More decisions:** one parent account (children and adults inside it); adults allowed, no age limit; male or female teacher and QC (female costs more); 1-on-1 classes, family groups on request; 30–45 min classes; 5 days a week; courses Noorani Qaida, Nazra, Tajweed, Hifz, Islamic Studies; no free trial, direct assessment class after payment; QC in every class; automatic monthly report; separate logins for QC, Teacher, Coordinator, Parent; time can be changed 2 times a month from settings; recording add-on £30 a month (kept 1 month); automatic attendance on join; Stripe monthly prepaid; 5-day payment grace; payroll inside the system based on classes taken; in-app chat without sharing numbers; teachers in Pakistan; up to 5,000 learners.
7. **Video research:** built-in video (LiveKit) recommended over Zoom links at that time; cost table for Zoom SDK, Agora, LiveKit, Zoom licences.
8. **Running costs** compared (managed vs AWS setups) and added to the spec.
9. **First HTML prototype** with demo logins for all roles.
10. **Financial model** built as a spreadsheet: first $100 a learner, 6 learners per team, $170 salaries (about 15% margin, fragile). Added hosting, DevOps, developer, software and staff internet (about 11%). Then 8 hours / 8 learners / $250 salaries (about 5%). Then a 15-minute gap between classes, giving 10 learners per team (about 20% at 1,000 learners).
11. **Prototype v2:** phone and web views, parent sign-up, 10-slot shifts, finance screen, more screens.
12. **Can I build it myself with Claude?** Yes, mostly, with Claude Code; needs a UK company for Stripe, app store accounts and a security review. **Free video?** Only free tiers for testing; near-free options are peer-to-peer calls or self-hosted LiveKit.
13. **Marketing plan:** UK + Ireland first before Ramadan, then USA + Canada; Pakistan only for hiring; channels, message and budget.

## 15 Dec 2026

14. **Use cases, business rules and options, researched and checked.** New "Business rules" tab: use cases and edge cases by role; rules for scheduling, time zones, prayer breaks and clock changes; classes, attendance, cancellations and makeups; billing, tax and refunds; staff, payroll, quality, safeguarding and data; compliance check; options to decide; lifecycle diagram.
15. **Connected prototype that saves everything:** one shared data store drives every role; saves online when signed in to Claude, otherwise in the browser.
16. **Google Meet workflow:** the QC opens Google Meet, creates a meeting, pastes the link (or creates it automatically); the parent gets "Join now". Cost: about $7 per QC a month instead of about $3 per learner, saving about $2,200 a month at 1,000 learners.

## 18 Dec 2026

17. **Critique of the business plan** with realistic improvements: bilingual teacher model, 3-day plans and seat pairing, female night-shift hiring, pilot before the full build, realistic targets and runway, seasonality, missing costs.

## 20 Dec 2026

18. This export.

## Links (open in Claude)

- Spec doc: https://claude.ai/artifact/4nNFg8Hgi7r3Aa7XDhsaTc
- Financial model sheet: https://claude.ai/artifact/2qyuHW3eeqKEcCQ3sBK7qM
- Prototype: https://claude.ai/artifact/9619KHmG6WxEyL9kz2aFDT
