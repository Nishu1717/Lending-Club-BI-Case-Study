# Lending Club: Why Defaults Rose, and What to Change

**Author**: Nisarg Patel  
**Date**: 26th November 2026

🔗 **[Live dashboard on Tableau Public](https://public.tableau.com/app/profile/nisarg.patel5494/viz/LendingClubPortfolioPerformance/1_PortfolioOverview)** · 📑 **[Recommendation deck (PDF)](deck/Lending_Club_Recommendation_Deck.pdf)** · 📓 **[Analysis notebook](notebooks/Lending_Club_BI_Analysis.ipynb)** · 🗂️ **[SQL](sql/)**

## 📌 Executive Summary
An end-to-end BI case study on **2.26 million Lending Club loans ($34.0B funded, 2007–2018)**. I modelled the data in **DuckDB**, answered the business questions in **SQL** (CTEs, window functions, joins, UNPIVOT), built a five-page **Tableau Public** dashboard, and wrote a five-slide recommendation deck.

Measured at the same loan age, the share of loans that went bad within 18 months rose from **7.86% (2013) to 10.81% (2016), +38%**. That cost about **$153.0M in excess credit losses** in the 2016 vintage's first 18 months. The cause was not a riskier grade mix: **every grade deteriorated**, while prices were cut and high-DTI lending more than doubled. Back-tests show blanket declines give up more interest than they save, so the recommendations focus on **pricing**, plus one narrow decline rule, each sized in dollars and screened for fair-lending risk.

## 🏢 The Business Problem
> *"Defaults rose in recent vintages. Which segments (grade, purpose, term, income, DTI, state) are driving it, and what three changes to lending criteria would you recommend?"*

Two traps make this harder than it looks:
1. **Young loans look safe.** A raw charged-off rate shows 2018 loans at just 1.79% only because they hadn't had time to fail. Vintages must be compared at the same age.
2. **Declines cost money too.** Every loan turned away also gives up interest income. A rule only helps if the losses it avoids exceed the interest it forgoes.

## 🚀 The Solution
- **Data model:** loaded the 1.6 GB Kaggle file into DuckDB, documented the cleaning rules and built a star schema: `fact_loan` plus 8 dimensions ([data model](docs/data_model.md)).
- **Vintage analysis:** cumulative bad-rate curves by issue quarter × months on book, with an observability cut-off. The file has no charge-off date, so default timing uses the month payments stopped, and charge-offs land about 5 months later.
- **Driver analysis:** a mix-vs-rate decomposition of the change in bad rate across grade, term, purpose, income, DTI, FICO and employment length.
- **Economics:** pricing vs. risk by sub-grade, loss severity and recoveries, and loss concentration.
- **Policy back-test:** 7 candidate lending rules plus the recommended rule, tested on real outcomes (losses avoided vs. interest given up) for matured loans and the 2016 vintage.
- **Fair-lending screen:** no geography, ZIP or income band in any rule, and a regional impact check on the decline rule.

## 📊 Key Results
*Every number comes from a query output in the [analysis notebook](notebooks/Lending_Club_BI_Analysis.ipynb).*

| Finding | Evidence |
|---|---|
| **Defaults really rose** | 18-month bad rate **7.86% → 10.81%** (2013 vs 2016). 12-month rate peaked at **7.35% for 2016Q3** vs 4.60% for 2013Q4 |
| **Not a mix shift** | Within-grade deterioration **+3.31 pts**; grade mix **−0.37 pts** (the book got *safer* by grade) |
| **Prices cut while risk rose** | Grade C average rate **15.61% (2013) → 13.32% (2015)** while its 18-month bad rate climbed |
| **DTI drifted up, unpriced** | DTI 30%+ share **5.2% → 13.5%** of new loans. In grade C they paid 13.89% vs 13.81% (DTI 10–20%) but earned **8.39% vs 11.15%** over a full life |
| **Cost** | **$153.0M** excess net credit losses (14,389 extra bad loans) in the 2016 vintage's first 18 months; **$106.8M** from grades C–E |
| **Blanket declines don't fix it** | e.g. decline DTI ≥ 30% for C–G: avoids $97.8M losses but gives up $134.2M interest = **−$36.5M** |

Portfolio context: **$5.50B** interest received, **$2.68B** net credit losses, **14.7%** lifetime bad rate on fully matured loans.

## 💡 Recommendations
| # | Change | Sized impact |
|---|---|---|
| 1 | **Re-price grades quarterly from vintage curves.** Trigger when a quarter's 12-month bad rate runs 1+ pt above the year before | Targets the **$153.0M** of excess 18-month losses |
| 2 | **Price DTI inside each grade** (add-on for DTI 30–40% in C–G) and **cap DTI at 40%** | Closes an est. **$18.4M** lifetime shortfall on the 2016 vintage's $540.4M high-DTI book |
| 3 | **Decline grades E–G when FICO < 680 and DTI ≥ 20%** | 2016: 2.6% of loans; **39.8% went bad**; earned 1.71% vs 7.54% for the rest |

**⚖️ Fair lending:** the rules use only grade, FICO and DTI, never location, ZIP or income band (redlining / proxy risk). The decline rule falls evenly by US region (0.87x–1.09x the portfolio rate). State results are shown for monitoring only, and a full disparate-impact test on demographic data is required before launch.

## 📈 Visualizations

### Same-age comparison: recent vintages went bad faster
![Bad rate at 12 months by vintage](visualizations/01_bad_rate_12m_by_vintage.png)

### Every grade got riskier between 2013 and 2016
![Bad rate by grade 2013 vs 2016](visualizations/02_bad_rate_by_grade_2013_vs_2016.png)

### Blanket declines give up more interest than they save
![Policy back-test](visualizations/03_policy_backtest_2016.png)

### High-DTI lending more than doubled
![DTI 30%+ share by year](visualizations/04_dti_30plus_share_by_year.png)

### Tableau Public dashboard (5 pages)
1. **Portfolio Overview:** KPI cards, volume and bad rate by quarter, rate vs. risk by grade
2. **Credit Risk by Segment:** bad rate by grade, purpose, term, DTI, FICO and income
3. **Vintage Curves:** cumulative bad rate by months on book, one line per vintage year
4. **Geography:** state and region (monitoring only)
5. **Policy Scenarios:** back-test of every rule, and the recommendations

## 🛠️ Tech Stack
- **SQL (DuckDB)**: data model and every analysis query (CTEs, window functions, joins, UNPIVOT, FILTER clauses).
- **Python / Jupyter**: the notebook runs the `.sql` files through DuckDB; Pandas for results, Matplotlib for the charts.
- **Tableau Public**: five-page interactive dashboard built on the `tableau_data/` exports.

## 📂 Repository Structure
```
Lending-Club-BI-Case-Study/
├── data/               # Dataset instructions (raw file not committed, 1.6 GB)
├── sql/                # 7 SQL files, one per phase (62 named queries)
├── notebooks/          # Lending_Club_BI_Analysis.ipynb (runs the SQL, shows every result)
├── tableau_data/       # Tables exported for the Tableau dashboard
├── deck/               # 5-slide recommendation deck (PDF)
├── visualizations/     # README charts
├── docs/               # BRD, data model, findings and recommendations
├── requirements.txt
└── README.md
```

### Notebook phases & SQL files
Each phase has its own file in [`sql/`](sql/); the notebook runs its queries by name and shows the results.

| Phase | What it covers |
|---|---|
| 1. Loading & profiling | Raw file into DuckDB; statuses, date range, nulls, charge-off timing |
| 2. Cleaning & data model | Typed columns, KPI flags, star schema (`fact_loan` + 8 dimensions) |
| 3. Portfolio & vintage analysis | Vintage curves (CTE grid + running `SUM() OVER`), same-age comparison |
| 4. Drivers | Mix-vs-rate decomposition with windowed shares, `RANK()` of states and segments |
| 5. Economics | Pricing vs. risk by sub-grade, loss severity, Pareto concentration |
| 6. Back-test & recommendations | `UNPIVOT` back-test of lending rules, cost sizing, fair-lending screen |
| 7–8. Dashboard data & charts | Exports for Tableau (reconciled to the loan table), README charts |

```sql
-- Vintage curve: cumulative bad rate by issue quarter x months on book
SELECT year_quarter, age AS months_on_book,
       100.0 * SUM(bad_loans_at_age) OVER (PARTITION BY quarter_start ORDER BY age
                                           ROWS UNBOUNDED PRECEDING) / loans AS cum_bad_rate_pct
FROM curve;
```

## 🚀 Getting Started
1. Clone this repository.
2. Install dependencies: `pip install -r requirements.txt`
3. Download the data (see [`data/README.md`](data/README.md)) into `data/raw/`.
4. Open `notebooks/Lending_Club_BI_Analysis.ipynb` and run all cells (about 2 minutes). It rebuilds the DuckDB model, every result, the Tableau exports and the README charts.

## ⚠️ Limitations
- Default timing is a proxy (the month payments stopped), since the file has no charge-off date.
- Risk-adjusted return ignores funding and servicing costs.
- 2016 cash figures run to Mar-2019 (the data snapshot), not full life.
- Approved loans only: outcomes for rejected applicants are unknown.

## Author
Nisarg Patel · MS Data Analytics, University of Niagara Falls Canada · [Portfolio](https://nishu1717.github.io/Portfolio)
