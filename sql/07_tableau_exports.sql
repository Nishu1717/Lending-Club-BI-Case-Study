-- 07_tableau_exports.sql
-- Phase 7: Data for the Tableau Dashboard
-- Run from notebooks/Lending_Club_BI_Analysis.ipynb (file paths are relative to notebooks/).
-- Each query starts with '-- name:'; results are registered under that name so later queries can use them.

-- name: create_base_p7
CREATE OR REPLACE TEMP VIEW base AS
SELECT f.*, g.grade, g.grade_rank, d.year AS issue_year, d.quarter_start, d.year_quarter,
       f.total_rec_int + f.total_rec_late_fee - f.net_credit_loss AS net_return,
       (f.is_bad AND f.stop_pay_age_months <= 18) AS bad_18m,
       (d.quarter_start + INTERVAL 20 MONTH <= DATE '2018-10-01') AS eligible_18m
FROM fact_loan f JOIN dim_grade g USING (sub_grade) JOIN dim_month d ON d.month_start = f.issue_month;

-- name: export_portfolio
-- Portfolio mart: issue quarter x grade x term x purpose x state (pre-aggregated sums
COPY (
SELECT b.quarter_start AS "Issue Quarter", b.issue_year AS "Issue Year", b.grade AS "Grade",
       t.term_label AS "Term", p.purpose_label AS "Purpose", b.addr_state AS "State",
       g.state_name AS "State Name", g.census_region AS "Region",
       count(*) AS "Loans",
       round(sum(b.funded_amnt), 2) AS "Funded Amount",
       round(sum(b.funded_amnt * b.int_rate_pct), 2) AS "Rate x Funded",
       round(sum(b.total_rec_int), 2) AS "Interest Received",
       round(sum(b.total_rec_late_fee), 2) AS "Late Fees",
       round(sum(b.net_credit_loss), 2) AS "Net Credit Loss",
       sum(b.is_bad::INT) AS "Bad Loans",
       sum((b.bad_18m AND b.eligible_18m)::INT) AS "Bad 18m",
       sum(b.eligible_18m::INT) AS "Eligible 18m",
       sum(b.is_matured::INT) AS "Matured Loans",
       sum((b.is_matured AND b.is_bad)::INT) AS "Matured Bad Loans",
       round(sum(CASE WHEN b.is_matured THEN b.funded_amnt ELSE 0 END), 2) AS "Matured Funded",
       round(sum(CASE WHEN b.is_matured THEN b.net_return ELSE 0 END), 2) AS "Matured Net Return"
FROM base b JOIN dim_term t USING (term_months) JOIN dim_purpose p USING (purpose)
JOIN dim_geography g USING (addr_state)
GROUP BY ALL
) TO '../tableau_data/portfolio.csv' (HEADER, DELIMITER ',');

-- name: export_borrower
-- Borrower mart: issue quarter x grade x term x income / DTI / FICO bands
COPY (
SELECT b.quarter_start AS "Issue Quarter", b.issue_year AS "Issue Year", b.grade AS "Grade",
       t.term_label AS "Term",
       ib.income_band AS "Income Band", ib.income_band_id AS "Income Band Order",
       db.dti_band AS "DTI Band", db.dti_band_id AS "DTI Band Order",
       fb.fico_band AS "FICO Band", fb.fico_band_id AS "FICO Band Order",
       count(*) AS "Loans",
       round(sum(b.funded_amnt), 2) AS "Funded Amount",
       round(sum(b.funded_amnt * b.int_rate_pct), 2) AS "Rate x Funded",
       round(sum(b.total_rec_int), 2) AS "Interest Received",
       round(sum(b.total_rec_late_fee), 2) AS "Late Fees",
       round(sum(b.net_credit_loss), 2) AS "Net Credit Loss",
       sum(b.is_bad::INT) AS "Bad Loans",
       sum((b.bad_18m AND b.eligible_18m)::INT) AS "Bad 18m",
       sum(b.eligible_18m::INT) AS "Eligible 18m",
       sum(b.is_matured::INT) AS "Matured Loans",
       sum((b.is_matured AND b.is_bad)::INT) AS "Matured Bad Loans",
       round(sum(CASE WHEN b.is_matured THEN b.funded_amnt ELSE 0 END), 2) AS "Matured Funded",
       round(sum(CASE WHEN b.is_matured THEN b.net_return ELSE 0 END), 2) AS "Matured Net Return"
FROM base b JOIN dim_term t USING (term_months) JOIN dim_income_band ib USING (income_band_id)
JOIN dim_dti_band db USING (dti_band_id) JOIN dim_fico_band fb USING (fico_band_id)
GROUP BY ALL
) TO '../tableau_data/borrower.csv' (HEADER, DELIMITER ',');

-- name: mart_reconciliation
-- Check: both marts reconcile to the fact table
SELECT 'portfolio' AS mart, sum("Loans") AS loans, round(sum("Funded Amount")/1e9,3) AS funded_busd,
       sum("Bad Loans") AS bad_loans FROM read_csv_auto('../tableau_data/portfolio.csv')
UNION ALL SELECT 'borrower', sum("Loans"), round(sum("Funded Amount")/1e9,3), sum("Bad Loans") FROM read_csv_auto('../tableau_data/borrower.csv')
UNION ALL SELECT 'fact_loan', count(*), round(sum(funded_amnt)/1e9,3), sum(is_bad::INT) FROM fact_loan;

-- name: export_vintage_curves
-- Vintage curves at issue-quarter x grade x term grain (filterable by grade/term).
COPY (
WITH cohort AS (
  SELECT quarter_start, year_quarter, issue_year, grade, term_months, count(*) AS loans
  FROM base GROUP BY ALL),
ev AS (
  SELECT quarter_start, grade, term_months, stop_pay_age_months AS age, count(*) AS bad
  FROM base WHERE is_bad GROUP BY ALL),
grid AS (
  SELECT c.*, a.age FROM cohort c CROSS JOIN range(0, 61) a(age)
  WHERE c.quarter_start + to_months(a.age + 2) <= DATE '2018-10-01'),
j AS (
  SELECT g.*, coalesce(e.bad, 0) AS bad_at_age FROM grid g
  LEFT JOIN ev e ON e.quarter_start = g.quarter_start AND e.grade = g.grade
                AND e.term_months = g.term_months AND e.age = g.age)
SELECT quarter_start AS "Issue Quarter", year_quarter AS "Vintage", issue_year AS "Vintage Year",
       grade AS "Grade", term_months || ' months' AS "Term", age AS "Months on Book",
       loans AS "Loans",
       (make_date(issue_year, 10, 1) + to_months(age + 2) <= DATE '2018-10-01')::INT AS "Year Point Complete",
       sum(bad_at_age) OVER (PARTITION BY quarter_start, grade, term_months ORDER BY age
                             ROWS UNBOUNDED PRECEDING) AS "Cumulative Bad Loans"
FROM j ORDER BY 1, 4, 5, 6
) TO '../tableau_data/vintage_curves.csv' (HEADER, DELIMITER ',');

-- name: export_policy_scenarios
-- Policy back-test results for the scenarios page
COPY (
SELECT CASE lens WHEN 'A_matured' THEN 'Matured loans (full life)' ELSE '2016 vintage (to Mar-2019)' END AS "Lens",
       CASE rule WHEN 'r1_dti30_grades_c_g'   THEN 'Decline DTI 30%+ (grades C-G)'
                 WHEN 'r2_dti30_all'          THEN 'Decline DTI 30%+ (all grades)'
                 WHEN 'r3_fico680_grades_d_g' THEN 'Decline FICO <680 (grades D-G)'
                 WHEN 'r4_no60m_grades_e_g'   THEN 'No 60-month loans (grades E-G)'
                 WHEN 'r5_no_grades_f_g'      THEN 'Stop grades F-G'
                 WHEN 'r6_dti35_all'          THEN 'Decline DTI 35%+ (all grades)'
                 WHEN 'r7_combo_r1_r3'        THEN 'DTI 30%+ (C-G) or FICO <680 (D-G)' END AS "Rule",
       pct_loans_declined AS "Pct Loans Declined", losses_avoided_musd AS "Losses Avoided $M",
       interest_forgone_musd AS "Interest Forgone $M", net_impact_musd AS "Net Impact $M",
       bad_pct_kept AS "Bad Rate Kept %", bad_pct_all AS "Bad Rate All %"
FROM q12_policy_simulation
UNION ALL
SELECT CASE WHEN lens LIKE 'A%' THEN 'Matured loans (full life)' ELSE '2016 vintage (to Mar-2019)' END,
       'RECOMMENDED: Decline E-G if FICO <680 and DTI 20%+',
       pct_of_loans, net_loss_musd, interest_musd, -net_return_musd, NULL, NULL
FROM q12b_pocket_rule_backtest WHERE group_ = 'declined by rule'
) TO '../tableau_data/policy_scenarios.csv' (HEADER, DELIMITER ',');

-- name: kpi_summary
-- Headline KPIs (README / dashboard cards check)
SELECT count(*) AS loans,
       round(sum(funded_amnt)/1e9, 2) AS funded_busd,
       round(sum(total_rec_int)/1e9, 2) AS interest_received_busd,
       round(sum(net_credit_loss)/1e9, 2) AS net_credit_loss_busd,
       round(sum(funded_amnt*int_rate_pct)/sum(funded_amnt), 2) AS wavg_int_rate_pct,
       round(100*avg(is_bad::INT) FILTER (WHERE is_matured), 2) AS lifetime_bad_rate_matured_pct,
       count(*) FILTER (WHERE is_matured) AS matured_loans,
       round(100*sum(bad_18m::INT) FILTER (WHERE eligible_18m) / count(*) FILTER (WHERE eligible_18m), 2) AS bad_18m_rate_eligible_pct
FROM base;
