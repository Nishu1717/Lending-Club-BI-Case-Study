# Findings and recommendations

Business question: *"Defaults rose in recent vintages. Which segments are driving it,
and what three changes to lending criteria would you recommend?"*

Every number below comes from a query in `notebooks/Lending_Club_BI_Analysis.ipynb` (query name in brackets, e.g. [q05] = `q05_decomposition_by_grade`).
"Bad" = Charged Off or Default. Data snapshot: March 2019.

## 1. Defaults really did rise, measured at the same loan age
A raw "charged off / all loans" rate makes young vintages look *safer*
(2018: 1.79%, because most loans had not had time to fail) [q02]. Comparing
vintages at the same age removes that bias [q04]:

| Vintage | Bad within 12 months | Bad within 24 months |
|---|---|---|
| 2013Q4 | 4.60% | 10.39% |
| 2014Q1 | 4.56% | 10.92% |
| 2015Q3 | 6.20% | 13.41% |
| **2016Q3** | **7.35%** | **14.35%** |
| 2017Q3 | 6.69% | not yet observable |

Pooled, the **18-month bad rate rose from 7.86% (2013 loans) to 10.81% (2016 loans), +2.95 points (+38%)** [q05].
2017 vintages improved, but stayed above 2013 levels.

## 2. It is not a mix shift: every grade got riskier
Decomposing the +2.95 points by grade [q05]:
* **Grade mix: -0.37 points.** The 2016 book was slightly *safer* by grade than the 2013 book.
* **Within-grade deterioration: +3.31 points.** Grade C added the most (+0.99), then D (+0.76), E (+0.53) and B (+0.52).

The same pattern holds across term, purpose, income, FICO and employment length.
Bad rates rose in almost every segment [q06], so the grading model was no
longer separating risk the way it had in 2013.

## 3. Prices were cut while risk was rising
Weighted average interest rate by grade [q06c]:

| Grade | 2013 | 2015 | 2018 |
|---|---|---|---|
| C | 15.61% | 13.32% | 14.69% |
| D | 18.70% | 16.76% | 19.50% |
| E | 21.74% | 19.31% | 25.35% |

Rates fell from 2013 to 2015 while the 12-month vintage bad rate was already
climbing (4.56% for 2014Q1 to 5.71% for 2015Q1) [q04]. Prices were raised
again from 2016, after the riskiest vintages had already been issued.

## 4. Borrower leverage (DTI) drifted up, and it is not priced
* The share of loans with **DTI of 30%+ rose from 5.2% (2013) to 12.6% (2015) and 13.5% (2018).**
  DTI of 40%+ went from 0% to 2.97% of 2018 loans [q16].
* 2016 loans with DTI of 30%+ went bad within 12 months at **10.37%, vs 6.45%** for the rest [q16].
* Within a grade, the interest rate is almost flat across DTI (grade C: 13.80% at DTI <10%
  vs 13.89% at 30-40%), but risk is not: matured grade C loans with DTI 30-40%
  earned **8.39%** risk-adjusted vs **11.15%** at DTI 10-20% [q15, q18].

## 5. Where the losses are
* Total realised net credit losses: **$2.68B** across all vintages [q11].
* Loss severity rises with grade: a bad A loan loses 53% of its funded amount
  net of recoveries, a bad G loan 76%. Recoveries return only 10-12% of lost principal [q11].
* Grade C alone accounts for $789.8M of net losses, the most of any grade [q11]. The top 10 grade x term x DTI segments
  hold 49.5% of all losses on 41.3% of funded volume [q13].

## 6. What the deterioration cost
Had 2016 loans defaulted at 2013 rates *within their own grade*, there would have
been **14,389 fewer bad loans in the first 18 months, worth about $153.0M of net
credit losses (2.39% of the 2016 vintage's funded amount)**. Grades C-E account
for $106.8M of it [q14]. (Excess bad loans x realised 2016 net loss per bad loan, by grade.)

## 7. Blanket declines cost more than they save
Back-testing simple "stop lending to X" rules on real outcomes [q12]:

| Rule (2016 vintage, cash to Mar-2019) | Loans declined | Losses avoided | Interest given up | Net |
|---|---|---|---|---|
| DTI >= 30% for grades C-G | 8.4% | $97.8M | $134.2M | -$36.5M |
| FICO < 680 for grades D-G | 10.9% | $167.3M | $205.9M | -$38.6M |
| No 60-month loans for E-G | 5.7% | $142.6M | $172.5M | -$29.9M |
| Stop grades F-G | 2.7% | $73.8M | $74.8M | -$0.9M |

On fully matured loans every one of these rules also loses money, because
high-risk segments were priced high enough to cover their losses on average.
**The fix is better pricing, plus a narrow decline rule only where pricing cannot work.**

## Recommendations

### 1. Re-price grades quarterly from vintage curves
Add a 12-month vintage bad-rate trigger to the pricing committee: if a new
quarter runs more than 1 point above the same quarter a year earlier, re-price
that grade before the next quarter's loans are issued. In this data the trigger
fires for the 2015Q1 vintage (5.71% vs 4.56% for 2014Q1) [q04]. A 12-month rate
needs about 17 months to observe (12 months plus the ~5-month charge-off lag),
so pair it with early-delinquency (30+ days late) tracking for a faster signal.
**Addresses:** the $153.0M of excess 18-month losses in the 2016 vintage.
**Impact:** grade-level price changes do not shrink volume the way declines do.

### 2. Price DTI inside each grade, and cap DTI at 40%
Add an interest-rate add-on (or a one-sub-grade step down) for DTI of 30-40% in grades C-G,
and stop issuing loans above 40% DTI.
**Size:** the 2016 vintage had 36,399 such loans ($540.4M funded). Applying the
matured-loan yield gap between DTI 30-40% and 10-20% gives an **estimated $18.4M
lifetime earnings shortfall** that the add-on needs to recover [q18].

### 3. Decline grades E-G when FICO < 680 *and* DTI >= 20%
This is the one pocket where pricing no longer works.
* **2016 vintage:** 11,358 loans (2.6% of the vintage, $195.5M funded).
  **39.8% went bad**, and they earned **1.71%** of funded by Mar-2019 vs **7.54%** for
  the rest of the vintage. Declining them avoids $58.1M of losses for $61.4M of
  interest given up, roughly break-even in cash so far, and frees $195.5M of capital that the
  rest of the book was turning into 7.54% [q12b].
* **Caveat:** on older, fully matured loans the same pocket *was* profitable (10.58%).
  So run it as a monitored policy and review it on the trigger from recommendation 1.

## Fair-lending review
* None of the three changes uses geography, ZIP code, income band or any
  attribute that can stand in for a protected group. They use grade, FICO and DTI,
  standard credit factors under US ECOA / Regulation B.
* Even so, credit factors can have disparate impact. The decline rule falls fairly
  evenly across US regions (2.27%-2.85% of 2016 loans; 0.87-1.09x the portfolio rate) [q17].
  Before launch, it still needs a proper disparate-impact test on demographic data,
  which this dataset does not contain.
* State-level default rates (Arkansas 12.92% vs Maine 5.32% in 2016) [q09] are shown
  on the dashboard **for monitoring only**. Using location in approvals would risk
  redlining, because location acts as a proxy for race and ethnicity.

## Limitations
* The file has no charge-off date. Default timing uses the month payments stopped,
  and only events through Oct-2018 are counted (see `docs/data_model.md`).
* Risk-adjusted yield ignores funding and servicing costs.
* The 2016 vintage was still running at the snapshot, so its cash figures are to Mar-2019, not full-life.
* Lending Club data covers approved loans only. Rejected applicants' outcomes are unknown.
