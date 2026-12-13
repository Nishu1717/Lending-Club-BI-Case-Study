# Business Requirements Document (BRD)
**Project Name:** Lending Club Portfolio Performance — Why Defaults Rose, and What to Change
**Version:** 1.0
**Date:** 2026-11-26
**Author:** Nisarg Patel

---

## 1. Executive Summary
Credit losses on a consumer-lending portfolio rose in recent loan vintages. Leadership needs to know whether the increase is real, which borrower and loan segments drive it, what it costs, and which lending-criteria changes would bring losses back down without giving up more income than they save. This project answers those questions with SQL analysis of 2.26M Lending Club loans (2007–2018), a five-page portfolio dashboard and a recommendation deck.

## 2. Problem Statement
- **Rising defaults:** newer vintages appear to default more, but raw charged-off rates are distorted by loan age. Young loans haven't had time to fail.
- **Unknown drivers:** it is unclear whether the increase comes from lending more to riskier grades (mix) or from each grade becoming riskier (performance).
- **No sizing:** the cost of the deterioration and the trade-off of tighter rules (losses avoided vs. interest given up) have not been quantified.
- **Fair-lending exposure:** any new rule must avoid attributes that act as proxies for protected groups.

## 3. Business Questions
1. Did default rates really rise, measured at the same loan age?
2. Is the rise driven by mix or by within-segment deterioration (grade, purpose, term, income, DTI, FICO, state)?
3. Was the risk priced? How did interest rates move relative to risk?
4. What did the deterioration cost in dollars?
5. Which three changes to lending criteria should we make, and what is each one's dollar impact?

## 4. Functional Requirements

### 4.1 Data & Model
- Load the raw Kaggle file into an analytical database (DuckDB) and document a star schema: `fact_loan` plus month, grade, purpose, geography, term, and income, DTI and FICO band dimensions.
- Document every cleaning rule and reconcile row counts end to end.

### 4.2 KPI Definitions
| KPI | Definition |
|---|---|
| Bad loan | Charged Off or Default |
| Bad within N months | Bad, with payments stopping within N months of issue. Only vintages observable at N months are counted |
| Lifetime bad rate | Fully matured loans only |
| Net credit loss | Funded − principal repaid − recoveries |
| Risk-adjusted return | (Interest + late fees − net credit loss) / funded |
| Loans still current | Never counted as good or bad; they stay in the denominator only up to the age reached |

### 4.3 Analysis (SQL)
- Vintage curves by issue quarter × months on book, and same-age comparisons.
- Mix-vs-rate decomposition of the change in bad rate.
- Segment drivers, pricing vs. risk, loss severity, loss concentration.
- Back-test of candidate lending rules on real outcomes (losses avoided, interest given up, net).

### 4.4 Dashboard (Tableau Public)
Five pages: Portfolio Overview, Credit Risk by Segment, Vintage Curves, Geography (monitoring only), Policy Scenarios. Shared filters for vintage year, grade and term.

### 4.5 Recommendation Deck
Five slides: problem, key findings, drivers, business impact in dollars, recommendations with a fair-lending note.

## 5. Non-Functional Requirements
- **Accuracy:** every published number comes from a query output in the analysis notebook. No estimates without a stated method.
- **Reproducibility:** the notebook rebuilds everything from the raw file when run top to bottom (about 2 minutes).
- **Fairness:** recommended rules may use only credit attributes (grade, FICO, DTI). Geography is shown for monitoring only.
- **Portability:** runs on a Mac with no database server (DuckDB). The dashboard is published publicly on Tableau Public.

## 6. Outcomes (Proof of Concept)
- 18-month bad rate rose from **7.86% (2013) to 10.81% (2016)**. Within-grade deterioration explains **+3.31 pts**; grade mix contributed **−0.37 pts**.
- Excess net credit losses in the 2016 vintage's first 18 months: **$153.0M**.
- Blanket decline rules all give up more interest than they save (e.g. DTI ≥ 30% for C–G: **−$36.5M net**).
- Recommendations: (1) re-price grades quarterly from vintage curves; (2) price DTI within each grade and cap DTI at 40%, closing an estimated **$18.4M** shortfall; (3) decline grades E–G when FICO < 680 and DTI ≥ 20% (39.8% of these 2016 loans went bad).

## 7. Sign-off
This document defines the scope, KPI definitions and acceptance criteria for the analysis and its deliverables.

**Approver Name:** Nisarg Patel
**Date:** 2026-11-26
