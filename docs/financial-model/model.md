# Financial model

Monthly, USD. The live version is the spreadsheet: https://claude.ai/artifact/2qyuHW3eeqKEcCQ3sBK7qM. The same inputs are in `model-inputs-and-scenarios.csv`.

## Inputs (current values)

| Input | Value | Note |
| --- | --- | --- |
| Price per learner / month | $100 | Your figure (45-min plan: $120) |
| Learners per team (1 Teacher + 1 QC) | 10 | 8-hour shift, 30-min classes + 15-min gap (45-min classes: 8) |
| Teacher salary | $250 | Your figure |
| QC salary | $250 | Your figure |
| Seats filled on average | 90% | Assumption |
| Extra staff to cover absences | 10% | Assumption |
| Learners per Coordinator | 300 | Assumption |
| Coordinator salary | $250 | Assumption |
| Management, office, accounts | $1,000 | Assumption |
| Video per learner | $3 | Built-in video estimate. Google Meet: about $0.78 ($7 per QC licence) |
| Hosting, fixed | $150 | Servers, database, storage |
| Hosting per learner | $0.15 | |
| DevOps, under 1,000 learners | $500 | Part-time |
| DevOps, from 1,000 learners | $1,200 | Full-time |
| App developer (updates) | $800 | Part-time |
| Software subscriptions | $150 | |
| Staff internet + backup power per team | $15 | |
| Payment fees | 4.5% of revenue | Stripe blended |
| Refunds and unpaid | 2% of revenue | |
| Learners who leave each month | 5% | |
| Marketing to win one learner | $60 | |
| One-time app build | $20,000 | Placeholder |

## Formulas

- Teams = ROUNDUP(learners ÷ (learners per team × seats filled))
- Salaries = teams × (teacher + QC) × (1 + cover)
- Coordinators = MAX(1, ROUNDUP(learners ÷ 300)) × $250
- Hosting = $150 + learners × $0.15
- DevOps + developer = (learners < 1,000 ? $500 : $1,200) + $800
- Software + staff internet = $150 + teams × $15
- Payment fees = revenue × 4.5%; refunds = revenue × 2%
- Marketing = learners × 5% × $60
- Profit = revenue − all costs

## Results

| Learners | Teams | Salaries | Total costs | Profit | Margin |
| --- | --- | --- | --- | --- | --- |
| 100 | 12 | $6,600 | $10,895 | −$895 | −9% |
| 300 | 34 | $18,700 | $25,855 | $4,145 | 14% |
| 500 | 56 | $30,800 | $41,065 | $8,935 | 18% |
| 1,000 | 112 | $61,600 | $80,230 | $19,770 | 20% |
| 2,000 | 223 | $122,650 | $156,345 | $43,655 | 22% |
| 5,000 | 556 | $305,800 | $384,940 | $115,060 | 23% |

## How the model evolved

| Setup | Margin at 1,000 learners |
| --- | --- |
| $100, 6 per team, $170 salaries, no tech lines | 15% |
| Same + hosting, DevOps, developer, software, internet | 11% |
| 8 per team, 8-hour shift, $250 salaries | 5% |
| 10 per team (15-min gap, 30-min classes), $250 salaries | 20% |

## Scenarios to consider (from the critique)

| Change | Effect at 1,000 learners (approximate) |
| --- | --- |
| Google Meet instead of built-in video | +$2,200 a month (about +2 points) |
| Bilingual teacher at $350 + 1 QC per 5 teachers | Margin about 32% |
| $120 price (45-min plan) with 8 per team | Margin about 19% |
| UK price £79 including VAT | UK margin about 3%: price as £79 + VAT instead |
| Seats only 80% filled | Margin drops sharply; filling teams is the Coordinator's main target |

## Not included yet

UK VAT, founder salary, company taxes, insurance, accountant, legal and safeguarding setup, cooling-off refunds.
