# Checklist summary, round 4

By a counting script over the four round 4 audits (`ui_ux.md` §10, `code.md`, `tech_stack.md`, `product.md`), `plan.md`, `backlog.md` and `dev_log.md`. Written 2026-12-26.

## Summary

| | Design | Code | Both |
|---|---|---|---|
| Met (already met before this round, per the audits) | 339 | 474 | 813 |
| Gap (found in the audits) | 142 | 166 | 308 |
| · fixed this round | 19 | 7 | 26 |
| · partly fixed this round (rest in the backlog) | 4 | 7 | 11 |
| · planned in the backlog, not started | 112 | 125 | 237 |
| · waiting for the owner or the lead (no developer item) | 7 | 25 | 32 |
| · no backlog item and no owner task | 0 | 2 | 2 |
| N/A (not applicable) | 428 | 317 | 745 |
| Not audited | 91 | 43 | 134 |
| **Total** | 1000 | 1000 | 2000 |

**Top line, out of 2000:**
- **813 were already met** before this round (339 design, 474 code).
- **26 gaps were fixed this round** (19 design, 7 code), and 11 more were partly fixed.
- **282 gaps are still open** (123 design, 159 code), counting the 11 partly fixed ones.
- **745 do not apply** to Rattil (428 design, 317 code).
- **134 were not audited** (91 design, 43 code).

Two of the fixes (R4-6 and R4-11) were reopened by QA and then fixed by the lead (QA-R4F-01, QA-R4F-02). The backlog still says todo for them until QA re-verifies them in R5. R4-11 and R4-12 fix no numbered checklist gap.

## How it was counted

- Each audit's Gap, Met, N/A and "Not checked" number lists were parsed by script, with ranges expanded. Gap numbers in `ui_ux.md` also come from its G-1 to G-16 table.
- Where two reviewers covered the same item, the strongest verdict wins: Gap, then Met, then N/A. Overlaps: design 226–250 and 401–450 (ui_ux and product), code 776–800 (code and tech_stack).
- Not audited = "Not checked this round", items a reviewer handed to another reviewer who did not audit them (listed below), and items nobody listed.
- Code 251–325 (HTML, CSS, JavaScript) is N/A by the README area map; no reviewer listed it. Design 701–750 is N/A by the README and `ui_ux.md`.
- Severity: the highest one given for the item. Where a gap points to findings, the finding's severity is used.
- "Fixed" means the gap's whole fix is in R4-1 to R4-12, the two QA fixes, or the lead's R4-13/R4-15, matched by item number in `backlog.md` and checked against the status there and in `dev_log.md`.

## Design checklist

Met 339 · Gap 142 · N/A 428 · Not audited 91 · total 1000.

### By area

| Area | Items | Met | Gap | N/A | Not audited |
|---|---|---|---|---|---|
| Foundations | 1–125 | 73 | 19 | 26 | 7 |
| Navigation and structure | 126–250 | 47 | 19 | 54 | 5 |
| Components and input | 251–375 | 55 | 24 | 33 | 13 |
| Content and communication | 376–500 | 40 | 28 | 57 | 0 |
| Accessibility and inclusion | 501–625 | 39 | 10 | 69 | 7 |
| Speed, reliability and offline, mobile apps | 626–700 | 11 | 5 | 14 | 45 |
| Desktop software, marketing pages | 701–750 | 0 | 0 | 50 | 0 |
| Trust, accounts and commerce | 751–875 | 43 | 29 | 44 | 9 |
| Motion, personalization, AI, research, design system | 876–1000 | 31 | 8 | 81 | 5 |

### Gaps by severity

| P0 | P1 | P2 | P3 | Not stated | Total |
|---|---|---|---|---|---|
| 2 | 28 | 71 | 40 | 1 | 142 |

### Fixed this round (19)

| # | Sev | Item | Fixed by | Status |
|---|---|---|---|---|
| 10 | P2 | Prevent horizontal scrolling | R4-6 + QA fix QA-R4F-02 | R4-6: reopened by QA (todo in backlog); QA-R4F-02 fixed by the lead on 26 Dec; re-verify in R5 |
| 65 | P1 | Let text resize to 200 percent | R4-7 | R4-7: verified |
| 66 | P1 | Truncate only when full text is reachable | R4-8 | R4-8: verified |
| 75 | P1 | Respect the user’s system font size | R4-7 | R4-7: verified |
| 76 | P1 | Define a small, named palette | R4-3 | R4-3: verified |
| 77 | P1 | Assign each color a role | R4-3 | R4-3: verified |
| 162 | P1 | Keep sticky bars small | R4-7 | R4-7: verified |
| 205 | P1 | Show counts beside filter options | R4-8 | R4-8: verified |
| 206 | P1 | Prevent filter combinations with zero results | R4-8 | R4-8: verified |
| 254 | P2 | Make touch targets at least 44 points | R4-8 + R4-10 | R4-8: verified; R4-10: verified |
| 255 | P2 | Space adjacent targets apart | R4-8 + R4-10 | R4-8: verified; R4-10: verified |
| 272 | P1 | Keep floating buttons off content | R4-7 | R4-7: verified |
| 312 | P0 | Offer retry after failures | R4-13 (lead) | R4-13: done by the lead; not QA-verified |
| 341 | P1 | Update counts immediately | R4-8 | R4-8: verified |
| 367 | P1 | Convert wide tables to cards on phones | R4-6 + QA fix QA-R4F-02 | R4-6: reopened by QA (todo in backlog); QA-R4F-02 fixed by the lead on 26 Dec; re-verify in R5 |
| 371 | P1 | Give cards one clear action | R4-8 | R4-8: verified |
| 551 | P1 | Support zoom without breaking layout | R4-7 | R4-7: verified |
| 661 | P0 | Degrade gracefully when services fail | R4-13 (lead) | R4-13: done by the lead; not QA-verified |
| 686 | P1 | Support dynamic text size | R4-7 | R4-7: verified |

### Partly fixed this round (4)

| # | Sev | Item | Fixed by | What is left |
|---|---|---|---|---|
| 6 | P2 | Put the primary content first | R4-7 (verified) | pill and banner done; safeguarding band is R4-37 (B-308) |
| 84 | P1 | Use consistent success, warning and error colors | R4-3 (verified) | amber part done; one destructive style is R4-40 (B-311) |
| 161 | P2 | Make headers compact on scroll | R4-7 (verified) | pill and banner done; safeguarding band is R4-37 (B-308) |
| 253 | P1 | Use one primary button per view | R4-10 (verified) | Teacher Today done; QC Inbox complaint page is R4-35 (B-306) |

### Planned in the backlog (112)

All are todo unless the brackets say otherwise.

| # | Sev | Item | Backlog |
|---|---|---|---|
| 1 | P2 | Use a consistent column grid | R4-38 (B-309) |
| 3 | P2 | Align elements to shared edges | R4-37 (B-308), R4-38 (B-309) |
| 19 | P1 | Handle very long content gracefully | B-149, B-199, R4-33 (B-304) |
| 20 | P2 | Handle nearly empty pages gracefully | R4-39 (B-310) |
| 25 | P2 | Remove boxes that add no meaning | R4-37 (B-308) |
| 27 | P3 | Name spacing tokens | R4-38 (B-309) |
| 40 | P2 | Fix doubled margins between components | R4-38 (B-309) |
| 61 | P3 | Use tabular figures for number columns | R4-99 (B-370) |
| 67 | P3 | Prevent single-word last lines in headings | R4-44 (B-315) |
| 98 | P3 | Support high contrast mode | R4-99 (B-370) |
| 101 | P1 | Make the main action most prominent | R4-19 (B-290) |
| 132 | P2 | Remove pages nobody needs | R4-34 (B-305) |
| 133 | P2 | Merge duplicate content | R4-34 (B-305) |
| 142 | P1 | Plan for content growth | B-199 |
| 143 | P2 | Separate account areas from product areas | R4-34 (B-305) |
| 201 | P2 | Show the most used filters first | B-149, R4-33 (B-304) |
| 212 | P2 | Paginate long result sets | B-149, R4-33 (B-304) |
| 213 | P2 | Offer load more over endless scroll | B-149, R4-33 (B-304) |
| 233 | P2 | Show a short setup checklist | R4-85 (B-356) |
| 238 | P2 | Request permissions in context | R4-86 (B-357) |
| 240 | P2 | Celebrate meaningful milestones briefly | B-050 |
| 241 | P2 | Let people resume interrupted setup | R4-87 (B-358) |
| 243 | P3 | Make help visible during setup | R4-88 (B-359) |
| 246 | P2 | Allow changing answers later | B-119 |
| 247 | P3 | Show what an invited user can do | R4-47 (B-318) |
| 260 | P1 | Explain why a button is disabled | R4-19 (B-290), R4-31 (B-302) |
| 261 | P2 | Keep button order consistent | R4-35 (B-306) |
| 262 | P2 | Make the whole card tappable where expected | R4-45 (B-316) |
| 285 | P2 | Save drafts automatically | R4-49 (B-320) |
| 288 | P2 | Show the matching mobile keyboard | R4-48 (B-319) |
| 297 | P3 | Show format examples below fields | R4-101 (B-372) |
| 303 | P2 | Show errors beside their fields | R4-48 (B-319) |
| 304 | P1 | Say what went wrong plainly | R4-17 (B-288), R4-42 (B-313) |
| 314 | P2 | Keep error codes secondary | R4-42 (B-313) |
| 322 | P2 | Warn before leaving with unsaved changes | R4-49 (B-320) |
| 324 | P2 | Provide a support path from errors | R4-42 (B-313) |
| 328 | P3 | Use skeletons for page loads | R4-100 (B-371) |
| 334 | P2 | Design empty states with a next step | R4-39 (B-310) |
| 336 | P2 | Show offline status | R4-50 (B-321) |
| 353 | P3 | Provide a visible close button | R4-99 (B-370) |
| 357 | P3 | Let sheets be swiped away safely | R4-99 (B-370) |
| 382 | P2 | Keep one term per concept | R4-52 (B-323), R4-97 (B-368) [todo, needs the owner (Q4-20)] |
| 384 | P2 | Avoid internal jargon | R4-35 (B-306) |
| 385 | P3 | Define unavoidable technical terms | R4-98 (B-369) |
| 387 | P2 | Address the reader as you | R4-31 (B-302) |
| 393 | P1 | Show dates unambiguously | R4-18 (B-289), R4-41 (B-312) |
| 394 | P2 | Use relative time with exact time available | R4-41 (B-312) |
| 396 | P1 | Proofread every state | B-242 [in progress], R4-17 (B-288) |
| 402 | P2 | Build a searchable help center | R4-88 (B-359) |
| 403 | P2 | Write task-based articles | R4-88 (B-359) |
| 407 | P2 | Make contact options easy to find | R4-89 (B-360) |
| 412 | P3 | Attach diagnostics with consent | R4-118 (B-389) |
| 414 | P3 | Publish a service status page | R4-117 (B-388) |
| 418 | P3 | Publish clear release notes | R4-117 (B-388) |
| 420 | P2 | Offer a feedback button | R4-90 (B-361) |
| 422 | P2 | Maintain an answered-questions page | R4-88 (B-359) |
| 423 | P3 | Let users share a screenshot | R4-118 (B-389) |
| 425 | P3 | Turn repeated tickets into design fixes | R4-120 (B-391) |
| 427 | P2 | Ask permission after showing value | R4-86 (B-357) |
| 428 | P2 | Let users choose notification types | R4-91 (B-362) |
| 429 | P1 | Let users choose channels | B-019 [todo (reopened)] |
| 430 | P2 | Offer digest options | R4-91 (B-362) |
| 431 | P2 | Respect quiet hours | R4-92 (B-363) |
| 432 | P3 | Respect time zones | R4-122 (B-393) |
| 433 | P3 | Group related notifications | R4-122 (B-393) |
| 437 | P2 | Avoid private details on lock screens | R4-93 (B-364) |
| 541 | P2 | Describe charts in text | R4-51 (B-322) |
| 547 | P2 | Test with TalkBack | R4-53 (B-324) |
| 550 | P2 | Expose progress values | R4-51 (B-322) |
| 553 | P3 | Honor reduced motion settings | R4-99 (B-370) |
| 554 | P3 | Honor reduced transparency settings | R4-99 (B-370) |
| 565 | P2 | Use consistent layouts for predictability | R4-38 (B-309) |
| 604 | not stated | Design for low digital literacy | R4-34 (B-305) |
| 611 | P2 | Consider interrupted attention | R4-49 (B-320) |
| 614 | P3 | Avoid assumptions about family structure | R4-98 (B-369) |
| 652 | P2 | Queue actions while offline | R4-50 (B-321) |
| 654 | P2 | Show which changes are pending | R4-50 (B-321) |
| 664 | P2 | Autosave long writing | R4-49 (B-320) |
| 760 | P2 | Make password reset quick | B-115 |
| 761 | P3 | Return users to their task after login | R4-105 (B-376) |
| 763 | P2 | Check for breached passwords | R4-57 (B-328) |
| 764 | P1 | Offer two-factor authentication | R4-28 (B-299) |
| 765 | P1 | Provide recovery codes | R4-28 (B-299) |
| 766 | P3 | Alert users to new device logins | R4-119 (B-390) |
| 767 | P3 | List active sessions | R4-119 (B-390) |
| 768 | P3 | Allow remote sign-out | R4-119 (B-390) |
| 769 | P2 | Rate-limit login attempts | R4-57 (B-328) |
| 774 | P2 | Verify email changes | B-119 |
| 781 | P2 | Allow data download | B-195 |
| 782 | P1 | Allow data deletion | B-033, B-034 |
| 783 | P2 | State retention periods | R4-79 (B-350) |
| 787 | P2 | Reauthenticate before risky changes | R4-94 (B-365) |
| 795 | P2 | Expire shared links when appropriate | B-009 [verified], R4-123 (B-394) |
| 798 | P2 | Keep audit logs for admins | B-058 |
| 800 | P3 | Prepare clear breach notices | R4-121 (B-392) |
| 830 | P2 | Reveal all fees before payment | B-040 |
| 840 | P3 | Explain declined payments helpfully | R4-78 (B-349) |
| 841 | P1 | Send an immediate receipt | B-019 [todo (reopened)] |
| 856 | P2 | Allow pausing plans | B-044 |
| 857 | P2 | Allow plan changes online | B-023, B-024, B-025, R4-95 (B-366) [todo, needs the owner (Q4-10)] |
| 858 | P2 | Explain proration | B-024, B-084 |
| 860 | P3 | Warn before expiring cards fail | R4-118 (B-389) |
| 862 | P3 | Warn before limits are reached | B-189 |
| 872 | P2 | Give notice of price increases | B-085 |
| 877 | P3 | Keep transitions around 150 to 300 milliseconds | R4-99 (B-370) |
| 891 | P3 | Define motion tokens | R4-99 (B-370) |
| 893 | P3 | Give reduced-motion alternatives | R4-99 (B-370) |
| 894 | P2 | Add character to empty states | R4-39 (B-310) |
| 972 | P2 | Audit accessibility regularly | R4-53 (B-324) |
| 979 | P3 | Use tokens in design and code | R4-38 (B-309) |
| 989 | P2 | Run visual regression tests | R4-53 (B-324) |
| 990 | P2 | Automate accessibility checks | R4-53 (B-324) |

### No developer item: waiting for the owner or the lead (7)

| # | Sev | Item | Who and why |
|---|---|---|---|
| 250 | P3 | Measure where new users drop off | usage counts wait for owner question Q4-27 (Q-O13) |
| 424 | P3 | Offer help in users’ languages | rejected while English-only; owner question Q4-23 |
| 450 | P3 | Review opt-out rates | usage counts wait for owner question Q4-27 (Q-O13) |
| 484 | P3 | Compare values against targets | waits for the owner's QC target (Q4-16); no item yet |
| 799 | P3 | Publish a vulnerability reporting route | owner: name a security email (plan.md "For the owner") |
| 831 | P3 | Offer popular local payment methods | owner: Stripe payment methods (Q-O16, plan.md) |
| 833 | P3 | Offer digital wallets | owner: Stripe payment methods (Q-O16, plan.md) |

### No backlog item at all (0)

None.

### Not audited

- Not checked this round (needs a phone, a screen reader or timing): 14, 50, 81, 83, 93, 120, 125, 159–160, 170, 208, 216, 257–259, 290–291, 298, 302, 310, 321, 323, 346, 349, 540, 546, 575, 605, 612, 627–629, 649, 655, 663, 667–671, 680–681, 692, 694–695, 892, 897, 901–902, 907.
- Handed to another reviewer who did not audit them: 325, 624–626, 630–637, 640–648, 650, 658–659, 666, 672–675, 682, 696–697, 784–785, 788–794.

## Code checklist

Met 474 · Gap 166 · N/A 317 · Not audited 43 · total 1000.

### By area

| Area | Items | Met | Gap | N/A | Not audited |
|---|---|---|---|---|---|
| Code quality | 1–125 | 102 | 15 | 3 | 5 |
| Architecture, APIs, state, async | 126–225 | 51 | 9 | 35 | 5 |
| Dependencies and configuration | 226–250 | 13 | 12 | 0 | 0 |
| HTML, CSS, JavaScript | 251–325 | 0 | 0 | 75 | 0 |
| Components and frameworks, frontend performance | 326–375 | 19 | 2 | 29 | 0 |
| Backend and data | 376–500 | 61 | 18 | 36 | 10 |
| Security | 501–625 | 68 | 22 | 20 | 15 |
| Performance and reliability | 626–750 | 46 | 32 | 47 | 0 |
| Testing and delivery | 751–875 | 62 | 40 | 21 | 2 |
| Mobile app code | 876–900 | 13 | 5 | 1 | 6 |
| Desktop software | 901–925 | 0 | 0 | 25 | 0 |
| Internationalization | 926–950 | 13 | 1 | 11 | 0 |
| Documentation, teamwork | 951–1000 | 26 | 10 | 14 | 0 |

### Gaps by severity

| P0 | P1 | P2 | P3 | Not stated | Total |
|---|---|---|---|---|---|
| 0 | 18 | 62 | 86 | 0 | 166 |

### Fixed this round (7)

| # | Sev | Item | Fixed by | Status |
|---|---|---|---|---|
| 36 | P1 | Validate inputs at boundaries | R4-2 + R4-5 | R4-2: verified; R4-5: verified |
| 214 | P3 | Handle partial batch failures | R4-10 | R4-10: verified |
| 342 | P3 | Virtualize long lists | R4-6 + QA fix QA-R4F-02 | R4-6: reopened by QA (todo in backlog); QA-R4F-02 fixed by the lead on 26 Dec; re-verify in R5 |
| 793 | P1 | Test time zones | R4-4 + R4-9 | R4-4: verified; R4-9: verified |
| 849 | P3 | Restrict pipeline permissions | R4-9 | R4-9: verified |
| 867 | P1 | Number versions consistently | R4-9 | R4-9: verified |
| 960 | P2 | Update docs with changes | R4-9 | R4-9: verified |

### Partly fixed this round (7)

| # | Sev | Item | Fixed by | What is left |
|---|---|---|---|---|
| 213 | P1 | Await every async task deliberately | R4-1 (verified) | class sheet fixed (F-01, F-02); chat futures F-30 are R4-111 (B-382) |
| 380 | P1 | Validate every request body | R4-2 (verified) | time zone check done (F-07); text limits F-41 are R4-110 (B-381) |
| 407 | P1 | Add check constraints | R4-2 (verified) | time zone check done (F-07); minutes field F-23 is R4-106 (B-377) |
| 541 | P2 | Recheck permissions after changes | R4-5 (verified) | QC change mid-month done (F-06); former staff chat F-21 is R4-63 (B-334) |
| 623 | P1 | Remove default credentials | R4-9 (verified) | go-live checklist line done; the automatic check is R4-30 (B-301) |
| 674 | P1 | Set cost alerts | R4-15 (lead) (done by the lead; not QA-verified) | CI cancel and docs skip done; rest is R4-114 (B-385) and owner budget alerts |
| 788 | P2 | Test slow networks | R4-1 (verified) | slow-server test added (code part); request timeouts are R4-69 (B-340) |

### Planned in the backlog (125)

All are todo unless the brackets say otherwise.

| # | Sev | Item | Backlog |
|---|---|---|---|
| 8 | P2 | Replace magic numbers with constants | R4-54 (B-325) |
| 23 | P3 | Avoid misleading names | R4-64 (B-335) |
| 38 | P3 | Extract duplicated logic | R4-42 (B-313) |
| 47 | P3 | Keep files focused | R4-105 (B-376) |
| 72 | P3 | Guard against numeric overflow | R4-106 (B-377) |
| 76 | P2 | Never swallow errors silently | R4-50 (B-321), R4-55 (B-326) |
| 84 | P3 | Never expose internals to users | R4-42 (B-313), R4-106 (B-377) |
| 87 | P3 | Handle rejected promises | R4-111 (B-382) |
| 88 | P2 | Set global error boundaries | R4-56 (B-327) |
| 89 | P2 | Report unhandled exceptions | R4-56 (B-327) |
| 90 | P3 | Time out external calls | R4-69 (B-340) |
| 96 | P3 | Roll back partial writes | R4-107 (B-378) |
| 107 | P3 | Break up oversized classes | R4-105 (B-376) |
| 108 | P3 | Break up long methods | R4-105 (B-376) |
| 141 | P2 | Plan for partial failure | R4-50 (B-321) |
| 155 | P3 | Include machine-readable error codes | R4-42 (B-313) |
| 158 | P2 | Paginate collections | R4-33 (B-304) |
| 160 | P2 | Cap page sizes | R4-33 (B-304) |
| 187 | P2 | Clear user data on logout | R4-55 (B-326) |
| 206 | P3 | Use optimistic locking for edits | R4-109 (B-380) |
| 226 | P3 | Commit lock files | R4-72 (B-343) |
| 227 | P3 | Pin tool versions | R4-72 (B-343) |
| 231 | P2 | Check bundle cost | R4-71 (B-342) |
| 233 | P3 | Automate dependency updates | R4-73 (B-344) |
| 235 | P2 | Scan for vulnerabilities | R4-73 (B-344) |
| 236 | P3 | Generate a software bill of materials | R4-115 (B-386) |
| 240 | P3 | Provide an example environment file | R4-115 (B-386) |
| 245 | P3 | Give every flag an owner | R4-115 (B-386) |
| 247 | P2 | Make builds reproducible | R4-72 (B-343) Also: LiveKit build-time download: owner question Q4-24. |
| 248 | P3 | Cache dependencies in CI | R4-114 (B-385) |
| 250 | P3 | Set up the project with one command | R4-115 (B-386) |
| 337 | P2 | Add error boundaries | R4-56 (B-327) |
| 382 | P3 | Limit request sizes | R4-110 (B-381) |
| 414 | P3 | Index frequent filters | R4-68 (B-339) |
| 416 | P3 | Remove unused indexes | R4-68 (B-339) |
| 428 | P2 | Avoid N+1 queries | R4-60 (B-331) |
| 431 | P2 | Limit result sizes | R4-33 (B-304) |
| 436 | P3 | Wrap related writes in transactions | R4-107 (B-378) |
| 449 | P2 | Test queries with realistic volume | R4-33 (B-304) |
| 452 | P2 | Define what may be stale | R4-50 (B-321) |
| 453 | P3 | Set expiry times | R4-113 (B-384) |
| 461 | P2 | Cap cache memory | R4-70 (B-341) |
| 462 | P3 | Choose an eviction policy | R4-113 (B-384) |
| 470 | P3 | Version cached formats | R4-113 (B-384) |
| 475 | P3 | Remove caches that do not help | R4-113 (B-384) |
| 484 | P2 | Store audit trails | R4-64 (B-335) |
| 486 | P3 | Deduplicate records safely | R4-108 (B-379) |
| 500 | P2 | Log who accessed sensitive records | R4-66 (B-337) |
| 506 | P2 | Block known breached passwords | R4-57 (B-328) |
| 507 | P2 | Offer multi-factor authentication | R4-28 (B-299) |
| 509 | P2 | Rate-limit login | R4-57 (B-328) |
| 517 | P2 | Expire idle sessions | R4-55 (B-326) |
| 543 | P3 | Log permission denials | R4-110 (B-381) |
| 575 | P2 | Throttle abusive traffic | R4-62 (B-333) |
| 601 | P2 | Model threats for new features | R4-76 (B-347) |
| 603 | P3 | Run static security analysis | R4-73 (B-344) |
| 606 | P2 | Patch critical issues quickly | R4-73 (B-344) |
| 613 | P3 | Pin CI actions to commits | R4-73 (B-344) |
| 614 | P3 | Log security events | R4-30 (B-301) |
| 615 | P3 | Alert on unusual access | R4-30 (B-301) |
| 617 | P2 | Write an incident response plan | R4-74 (B-345) |
| 618 | P2 | Practice the plan | R4-74 (B-345) |
| 639 | P2 | Bound in-memory collections | R4-70 (B-341) |
| 643 | P3 | Batch network calls | R4-60 (B-331) |
| 644 | P3 | Coalesce duplicate requests | R4-61 (B-332) |
| 646 | P3 | Defer noncritical work | R4-114 (B-385) |
| 651 | P3 | Set expected load targets | R4-115 (B-386) |
| 652 | P3 | Load test before launches | R4-116 (B-387) |
| 672 | P3 | Reduce cold start time | R4-114 (B-385) |
| 673 | P3 | Plan capacity ahead | R4-115 (B-386) |
| 681 | P2 | Set deadlines across services | R4-69 (B-340) |
| 695 | P3 | Protect against full disks | R4-116 (B-387) |
| 698 | P2 | Document disaster recovery | R4-74 (B-345) |
| 699 | P3 | Rehearse recovery | R4-74 (B-345) |
| 701 | P2 | Write structured logs | R4-30 (B-301) |
| 702 | P2 | Use log levels consistently | R4-30 (B-301) |
| 703 | P2 | Include correlation IDs | R4-30 (B-301) |
| 714 | P1 | Monitor queue depth | R4-30 (B-301) |
| 715 | P1 | Monitor job failures | R4-30 (B-301) |
| 717 | P1 | Monitor frontend errors | R4-56 (B-327) Also: crash tool needs owner choice (Q4-26). |
| 718 | P1 | Monitor app crashes | R4-56 (B-327) Also: crash tool needs owner choice (Q4-26). |
| 721 | P1 | Alert on user impact | R4-30 (B-301) |
| 723 | P3 | Link alerts to runbooks | R4-74 (B-345) |
| 726 | P3 | Set an on-call rota | R4-74 (B-345) |
| 727 | P3 | Define severity levels | R4-74 (B-345) |
| 728 | P3 | Name an incident lead | R4-74 (B-345) |
| 731 | P3 | Roll back suspect releases | R4-74 (B-345) |
| 733 | P3 | Keep runbooks current | R4-74 (B-345) |
| 734 | P3 | Give responders needed access | R4-74 (B-345) |
| 747 | P3 | Keep vendor contacts handy | R4-74 (B-345) |
| 776 | P2 | Automate critical user journeys | R4-75 (B-346) |
| 785 | P3 | Run visual regression tests | R4-124 (B-395) |
| 786 | P3 | Run accessibility checks | R4-53 (B-324) |
| 789 | P2 | Test offline behavior | R4-50 (B-321) |
| 790 | P3 | Test upgrades from old versions | R4-113 (B-384) |
| 794 | P3 | Run smoke tests after deploys | R4-116 (B-387) |
| 819 | P3 | Avoid committing large binaries | R4-115 (B-386) |
| 825 | P3 | Keep a changelog | R4-115 (B-386) |
| 830 | P2 | Run security scans | R4-73 (B-344) |
| 832 | P3 | Parallelize slow suites | R4-114 (B-385) |
| 833 | P3 | Cache build outputs | R4-114 (B-385) |
| 834 | P3 | Keep pipelines quick | R4-114 (B-385) |
| 838 | P3 | Pin base images | R4-73 (B-344) |
| 848 | P3 | Measure flake rate | R4-115 (B-386) |
| 853 | P2 | Use infrastructure as code | R4-72 (B-343) |
| 855 | P2 | Detect configuration drift | R4-72 (B-343) |
| 857 | P3 | Use canary releases | R4-115 (B-386) |
| 859 | P3 | Stage app store rollouts | R4-115 (B-386) |
| 861 | P2 | Make rollback one step | R4-67 (B-338) |
| 864 | P3 | Verify health after deploy | R4-116 (B-387) |
| 865 | P3 | Halt rollout on error spikes | R4-115 (B-386) |
| 866 | P2 | Keep old clients working | R4-67 (B-338) |
| 868 | P3 | Show build version in diagnostics | R4-116 (B-387) |
| 883 | P2 | Store tokens in secure storage | R4-112 (B-383) |
| 890 | P3 | Validate deep links | R4-105 (B-376) |
| 895 | P2 | Track crash-free sessions | R4-56 (B-327) |
| 896 | P2 | Detect frozen screens | R4-56 (B-327) |
| 899 | P2 | Add a forced update path | R4-67 (B-338) |
| 946 | P3 | Validate international phone numbers | R4-108 (B-379) |
| 954 | P3 | Show how to run tests | R4-115 (B-386) |
| 956 | P3 | Document configuration values | R4-115 (B-386) |
| 963 | P3 | Keep a troubleshooting guide | R4-74 (B-345) |
| 965 | P3 | Remove stale documents | R4-115 (B-386) |
| 997 | P3 | Check accessibility as part of done | R4-115 (B-386) |
| 998 | P3 | Check privacy as part of done | R4-115 (B-386) |

### No developer item: waiting for the owner or the lead (25)

| # | Sev | Item | Who and why |
|---|---|---|---|
| 239 | P2 | Keep environments similar | owner: staging project (A9, plan.md) |
| 604 | P2 | Run dynamic scans | owner: pen test money (A11) |
| 605 | P2 | Commission penetration tests | owner: pen test money (A11) |
| 610 | P3 | Keep databases off the public internet | owner: Supabase network restrictions |
| 611 | P1 | Require MFA on developer accounts | owner: MFA on accounts (A3) |
| 612 | P2 | Protect the main branch | owner: GitHub plan for branch protection (A4) |
| 619 | P3 | Publish a security contact | owner: security contact |
| 626 | P2 | Profile before optimizing | owner: profile on a real cheap phone (plan.md "Cheap phone") |
| 697 | P3 | Monitor domain expiry | owner: domain auto-renew and lock |
| 719 | P3 | Run synthetic checks | owner: uptime monitor account |
| 783 | P2 | Test on real devices | owner: real cheap-phone pass |
| 803 | P2 | Use short-lived branches | lead: merge to main via PR (A4); owner: branch protection |
| 804 | P2 | Merge often | lead: merge to main via PR (A4) |
| 805 | P2 | Keep pull requests small | lead: merge to main via PR (A4) |
| 806 | P2 | Describe why in pull requests | lead: merge to main via PR (A4) |
| 810 | P2 | Require review before merge | lead: merge to main via PR (A4) |
| 820 | P3 | Tag releases | lead: release tags (A4) |
| 843 | P2 | Block merges on failures | owner: branch protection (A4) |
| 851 | P2 | Automate deployments | owner: staging project and deploy secrets (A9) |
| 869 | P1 | Upload symbols for crash reports | crash tool needs owner choice (Q4-26) |
| 872 | P2 | Keep staging realistic | owner: staging project (A9) |
| 873 | P1 | Restrict production access | owner: who can reach production (A3) |
| 974 | P1 | Avoid single-person ownership | owner: second admin (A3) |
| 994 | P1 | Keep licenses compliant | owner: religious-content licences |
| 996 | P3 | Delete unused infrastructure | LiveKit removal not scheduled; owner question Q4-24 |

### No backlog item at all (2)

| # | Sev | Item | Note |
|---|---|---|---|
| 225 | P3 | Stress test for race conditions | reviewer asks to keep the slow-server test pattern; R4-1 kept it as `class_sheet_actions_test.dart`, but no item tracks the general point |
| 846 | P3 | Check migration safety | CI check against editing applied migrations; needs one shipping branch (A4) first |

### Not audited

- Not checked this round (needs a phone, a screen reader or timing): 489, 491, 542, 544–547, 577–582, 600, 888–889.
- Handed to another reviewer who did not audit them: 114–116, 118, 125, 146–150, 430, 476–482, 595–596, 598, 893, 897–898, 900.
- Listed by nobody: 814, 847.

## Conflicts and limits

**Listed Met in an audit list, but a review finding cites the same item as broken.** Counted as Met above. If they were gaps, design would be Met 335 / Gap 146 and code Met 467 / Gap 173.

| Checklist | # | Item | Why | Backlog |
|---|---|---|---|---|
| design | 37 | Separate destructive actions from safe ones | ui_ux finding X-8 cites it; audit lists Met | R4-40 (todo) |
| design | 134 | Give every page one clear purpose | ui_ux finding Admin › Attendance sheets (P1) cites it; audit lists Met | R4-6 (fixed, QA fix QA-R4F-02, re-verify in R5) |
| design | 984 | Design with realistic content | ui_ux finding X-14 cites it; audit lists Met | B-242 (in progress) |
| design | 796 | Show who can see each item | ui_ux finding Parent › Messages (P2) cites it; product audit lists Met | R4-36 (todo) |
| code | 62 | Use proper date libraries | code finding F-03 cites it; audit lists Met | R4-4 (verified) |
| code | 177 | Keep one source of truth | code finding F-08 cites it; audit lists Met | R4-54 (todo) |
| code | 182 | Model loading, success and error states | code finding F-14 cites it; audit lists Met | R4-50 (todo) |
| code | 207 | Run independent calls in parallel | code finding F-17 cites it; audit lists Met | R4-60 (todo) |
| code | 529 | Enforce rules on the server | code finding F-05 cites it; audit lists Met | R4-5 (verified) |
| code | 756 | Test boundary values | code finding F-04 cites it; audit lists Met | R4-5 (verified) |
| code | 880 | Cancel work when screens close | code finding F-01 cites it; audit lists Met | R4-1 (verified) |

**Verdicts that differ between two reviewers** (the stronger one was used):
- design 238, 240, 243, 246: ui_ux Met, product Gap → Gap. Design 247: ui_ux Gap, product Met → Gap. Design 250: ui_ux N/A, product Gap → Gap. Design 231: ui_ux Met, product N/A → Met.
- code 776: code Met, tech Gap → Gap. Code 793: code Gap, tech Met → Gap. Code 800: code Met, tech N/A → Met. Code 792: code N/A, tech Met → Met.

**What could not be settled exactly:**
- Severity of design 604 (Parent › Account): `ui_ux.md` points to the Parent › Account findings, which are P2 and P3. Counted as "not stated".
- Mixed severities with no per-item split: code 701–703 and 803–806, 810 are "P2/P3" (counted P2); code 714–715 are "P2/P1" (counted P1). `tech_stack.md` says P1 12, P2 34, P3 68 for its 114 gap items but does not say which item is which. Code 36 is "P1/P2" and 380, 407 "P1/P3"; the P1 finding (F-07) is used.
- If the handed-over items were counted as N/A instead of Not audited: design N/A 469, Not audited 50; code N/A 342, Not audited 18.
- `tech_stack.md` says code 781, 814 and 847 are missing from the extracted text. They are there. 781 was audited by the code reviewer (N/A); 814 and 847 were audited by nobody.
- The README maps code "Mobile app code, Internationalization" to 876–925 and Desktop to 901–925, which overlap. The checklist itself has Mobile 876–900, Desktop 901–925 and Internationalization 926–950; that split is used here.
- "Fixed" relies on the backlog status and the dev log. The lead's R4-13 and R4-15 and the two QA fixes have not been re-verified by QA yet.
- "Partly fixed" and "planned" matches for gaps that cite only a finding or a section (for example tech §2.4 → R4-113) were made through the finding id in the backlog sources, not an item number.
