-- 03_analysis_portfolio_vintage.sql
-- Q1-Q4: portfolio overview, status mix, vintage curves, same-age comparison.

-- Q1. Portfolio overview by issue year: volume, pricing, growth (LAG window)
-- export: results/q01_portfolio_by_year.csv
WITH y AS (
  SELECT d.year AS issue_year,
         count(*)                         AS loans,
         sum(f.funded_amnt)               AS funded_usd,
         sum(f.funded_amnt * f.int_rate_pct) / sum(f.funded_amnt) AS wavg_int_rate_pct,
         avg(f.funded_amnt)               AS avg_loan_usd,
         avg(CASE WHEN f.term_months = 60 THEN 1 ELSE 0 END) AS share_60m,
         sum(f.total_rec_int)             AS interest_received_usd
  FROM fact_loan f JOIN dim_month d ON d.month_start = f.issue_month
  GROUP BY 1)
SELECT issue_year, loans, round(funded_usd/1e6,1) AS funded_musd,
       round(100.0*(funded_usd / lag(funded_usd) OVER (ORDER BY issue_year) - 1), 1) AS funded_yoy_pct,
       round(wavg_int_rate_pct, 2) AS wavg_int_rate_pct,
       round(avg_loan_usd) AS avg_loan_usd,
       round(100*share_60m, 1) AS pct_60_month,
       round(interest_received_usd/1e6, 1) AS interest_received_musd
FROM y ORDER BY 1;

-- Q2. Outcome mix by issue year: how much of each vintage has actually resolved?
-- export: results/q02_outcome_mix_by_year.csv
SELECT d.year AS issue_year, count(*) AS loans,
       round(100.0*avg(CASE WHEN outcome='Fully Paid' THEN 1 ELSE 0 END),1)            AS pct_fully_paid,
       round(100.0*avg(CASE WHEN outcome='Charged Off / Default' THEN 1 ELSE 0 END),1) AS pct_charged_off,
       round(100.0*avg(CASE WHEN outcome='Current' THEN 1 ELSE 0 END),1)               AS pct_current,
       round(100.0*avg(CASE WHEN outcome IN ('Late 31-120','Late <=30 / Grace') THEN 1 ELSE 0 END),1) AS pct_late,
       round(100.0*avg(CASE WHEN is_resolved THEN 1 ELSE 0 END),1)                     AS pct_resolved,
       -- naive rate that misleads for young vintages
       round(100.0*avg(CASE WHEN is_bad THEN 1 ELSE 0 END),2)                          AS naive_bad_rate_pct
FROM fact_loan f JOIN dim_month d ON d.month_start = f.issue_month
GROUP BY 1 ORDER BY 1;

-- Q3. Vintage curves: cumulative bad rate by issue quarter x months on book.
-- CTEs + running-sum window. A point is shown only when every loan in the quarter
-- has been observable at that age up to the event cutoff (2018-10).
-- export: results/q03_vintage_curves_quarterly.csv
WITH q AS (
  SELECT d.quarter_start, d.year_quarter, f.*
  FROM fact_loan f JOIN dim_month d ON d.month_start = f.issue_month),
cohort AS (
  SELECT quarter_start, year_quarter, count(*) AS loans, sum(funded_amnt) AS funded
  FROM q GROUP BY 1, 2),
events AS (
  SELECT quarter_start, stop_pay_age_months AS age, count(*) AS bad_loans, sum(funded_amnt) AS bad_funded
  FROM q WHERE is_bad GROUP BY 1, 2),
grid AS (
  SELECT c.quarter_start, c.year_quarter, c.loans, c.funded, a.age
  FROM cohort c CROSS JOIN range(0, 61) a(age)
  WHERE c.quarter_start + to_months(a.age + 2) <= DATE '2018-10-01'),
curve AS (
  SELECT g.*, coalesce(e.bad_loans, 0) AS bad_loans_at_age, coalesce(e.bad_funded, 0) AS bad_funded_at_age
  FROM grid g LEFT JOIN events e ON e.quarter_start = g.quarter_start AND e.age = g.age)
SELECT year_quarter, quarter_start, age AS months_on_book, loans,
       sum(bad_loans_at_age) OVER w AS cum_bad_loans,
       round(100.0 * sum(bad_loans_at_age) OVER w / loans, 3) AS cum_bad_rate_pct,
       round(100.0 * sum(bad_funded_at_age) OVER w / funded, 3) AS cum_bad_rate_usd_pct
FROM curve
WINDOW w AS (PARTITION BY quarter_start ORDER BY age ROWS UNBOUNDED PRECEDING)
ORDER BY quarter_start, age;

-- Q4. Same-age comparison: bad rate at 12 / 18 / 24 / 36 months on book, by vintage.
-- Answers "did recent vintages really get worse?" without the young-vintage bias.
-- export: results/q04_bad_rate_at_fixed_age_by_quarter.csv
SELECT year_quarter,
       max(loans) AS loans,
       max(cum_bad_rate_pct) FILTER (WHERE months_on_book = 12) AS bad_pct_12m,
       max(cum_bad_rate_pct) FILTER (WHERE months_on_book = 18) AS bad_pct_18m,
       max(cum_bad_rate_pct) FILTER (WHERE months_on_book = 24) AS bad_pct_24m,
       max(cum_bad_rate_pct) FILTER (WHERE months_on_book = 36) AS bad_pct_36m
FROM read_csv_auto('results/q03_vintage_curves_quarterly.csv')
WHERE quarter_start >= DATE '2010-01-01'
GROUP BY year_quarter ORDER BY year_quarter;
