# The owner's two checklists

Two checklists the owner supplied, extracted to text:
- `design_1000.txt`: 1000 design improvements (40 areas × 25);
- `code_1000.txt`: 1000 code improvements (40 areas × 25).

Rattil is a Flutter phone app with a Supabase backend, so not every area applies.

| Checklist | Area (item numbers) | Who audits it |
|---|---|---|
| Design | Foundations 1–125 | `ui-ux-designer` |
| Design | Navigation and structure 126–250 | `ui-ux-designer` (onboarding: also `product-manager`) |
| Design | Components and input 251–375 | `ui-ux-designer` |
| Design | Content and communication 376–500 | `ui-ux-designer` (help, notifications: `product-manager`) |
| Design | Accessibility and inclusion 501–625 | `ui-ux-designer` |
| Design | Speed, Reliability and offline, Mobile apps 626–700 | `ui-ux-designer` |
| Design | Desktop software, Marketing pages 701–750 | not applicable (no desktop or web site yet) |
| Design | Trust, accounts and commerce 751–875 | `product-manager` (product pages: not applicable) |
| Design | Motion and delight, Personalization, Research and analytics, Design system 876–1000 | `ui-ux-designer` (AI features: not applicable) |
| Code | Code quality 1–125 | `code-reviewer` |
| Code | Architecture, APIs, State, Async 126–225 | `code-reviewer` |
| Code | Dependencies and configuration 226–250 | `tech-stack-reviewer` |
| Code | HTML, CSS, JavaScript 251–325 | not applicable (Flutter); the ideas behind them are covered under Components |
| Code | Components and frameworks, Frontend performance 326–375 | `code-reviewer` |
| Code | Backend and data 376–500 | `code-reviewer` (Caching: `tech-stack-reviewer`) |
| Code | Security 501–625 | `code-reviewer` (Security operations: `tech-stack-reviewer`) |
| Code | Performance and reliability 626–750 | `tech-stack-reviewer` |
| Code | Testing and delivery 751–875 | `tech-stack-reviewer` (unit and integration tests: `code-reviewer`) |
| Code | Mobile app code, Internationalization 876–925 | `code-reviewer` |
| Code | Desktop software 901–925 | not applicable |
| Code | Documentation, Teamwork 951–1000 | `tech-stack-reviewer` |

## How to audit

Write a "Checklist audit" section into your round report.

For each area you own:
1. Give one line on what applies.
2. List every item that is a **Gap** (not met), with:
   - its number;
   - its severity (P0 to P3);
   - where (screen, or file:line);
   - the exact fix.
3. Give the items that are **Met** as a number list, so nobody redoes them.
4. Give the items that are **N/A** as a number list, with one reason per group.

Most items in an applicable area are met. The gaps are what matter, and each must be small enough for one developer task.

Developers: a prompt may cite an item number, like "design #14". Its text is in these files.
