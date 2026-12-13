-- 05_pricing_and_losses.sql
-- Phase 5: Pricing, Losses & Economics
-- Run from notebooks/Lending_Club_BI_Analysis.ipynb (file paths are relative to notebooks/).
-- Each query starts with '-- name:'; results are registered under that name so later queries can use them.

-- name: create_mat
CREATE OR REPLACE TEMP VIEW mat AS
SELECT f.*, g.grade, g.grade_rank, g.sub_grade_rank, d.year AS issue_year,
       f.total_rec_int + f.total_rec_late_fee - f.net_credit_loss AS net_return
FROM fact_loan f JOIN dim_grade g USING (sub_grade) JOIN dim_month d ON d.month_start = f.issue_month
WHERE f.is_matured;

-- name: q00_matured_cohort_summary
SELECT term_months, min(issue_month) AS first_issue, max(issue_month) AS last_issue, count(*) AS loans,
       round(100*avg(is_resolved::INT),2) AS pct_resolved,
       round(sum(funded_amnt)/1e6,1) AS funded_musd
FROM mat GROUP BY 1 ORDER BY 1;

-- name: q06b_subgrade_pricing_vs_risk
-- Q6b. Is pricing covering risk? Lifetime bad rate vs interest rate vs
SELECT grade, sub_grade, count(*) AS loans,
       round(sum(funded_amnt*int_rate_pct)/sum(funded_amnt),2) AS wavg_int_rate_pct,
       round(100*avg(is_bad::INT),2) AS lifetime_bad_pct,
       round(100*sum(net_return)/sum(funded_amnt),2) AS risk_adj_yield_pct,
       round(sum(net_return)/1e6,2) AS net_return_musd,
       rank() OVER (ORDER BY sum(net_return)/sum(funded_amnt) DESC) AS yield_rank
FROM mat GROUP BY 1,2, sub_grade_rank ORDER BY sub_grade_rank;

-- name: q06c_int_rate_by_grade_year
-- Interest rate by grade over time: did pricing rise with risk?
SELECT g.grade, d.year AS issue_year, count(*) AS loans,
       round(sum(f.funded_amnt*f.int_rate_pct)/sum(f.funded_amnt),2) AS wavg_int_rate_pct
FROM fact_loan f JOIN dim_grade g USING (sub_grade) JOIN dim_month d ON d.month_start = f.issue_month
WHERE d.year BETWEEN 2012 AND 2018
GROUP BY 1,2 ORDER BY 1,2;

-- name: q11_loss_severity_by_grade
-- Q11. Loss severity and recoveries by grade (all bad loans, any vintage)
SELECT g.grade, count(*) AS bad_loans,
       round(avg(f.funded_amnt)) AS avg_funded_usd,
       round(avg(f.principal_loss)) AS avg_principal_loss_usd,
       round(100*sum(f.principal_loss)/sum(f.funded_amnt),1) AS principal_loss_pct_of_funded,
       round(100*sum(f.recoveries)/sum(f.principal_loss),1) AS recovery_pct_of_principal_loss,
       round(100*sum(f.net_credit_loss)/sum(f.funded_amnt),1) AS net_loss_severity_pct,
       round(sum(f.net_credit_loss)/1e6,1) AS net_credit_loss_musd
FROM fact_loan f JOIN dim_grade g USING (sub_grade)
WHERE f.is_bad GROUP BY 1 ORDER BY 1;

-- name: q13_loss_concentration
-- Q13. Loss concentration (Pareto): cumulative share of all net credit losses by
WITH seg AS (
  SELECT g.grade, f.term_months, b.dti_band, count(*) AS loans, sum(f.funded_amnt) AS funded,
         sum(f.net_credit_loss) AS net_loss
  FROM fact_loan f JOIN dim_grade g USING (sub_grade) JOIN dim_dti_band b USING (dti_band_id)
  GROUP BY ALL)
SELECT grade, term_months, dti_band, loans, round(net_loss/1e6,1) AS net_loss_musd,
       round(100*funded/sum(funded) OVER (),2) AS pct_of_funded,
       round(100*net_loss/sum(net_loss) OVER (),2) AS pct_of_losses,
       round(100*sum(net_loss) OVER (ORDER BY net_loss DESC ROWS UNBOUNDED PRECEDING)/sum(net_loss) OVER (),1) AS cum_pct_of_losses,
       round(100*sum(funded) OVER (ORDER BY net_loss DESC ROWS UNBOUNDED PRECEDING)/sum(funded) OVER (),1) AS cum_pct_of_funded,
       row_number() OVER (ORDER BY net_loss DESC) AS loss_rank
FROM seg ORDER BY loss_rank LIMIT 20;

-- name: q05c_econ_by_grade_term
-- Segment economics grids (matured loans) to find money-losing pockets
SELECT grade, term_months, count(*) loans, round(100*avg(is_bad::INT),2) bad_pct,
       round(100*sum(net_return)/sum(funded_amnt),2) risk_adj_yield_pct, round(sum(net_return)/1e6,2) net_return_musd
FROM mat GROUP BY ALL ORDER BY 1,2;

-- name: q05c_econ_by_grade_dti
SELECT grade, b.dti_band, count(*) loans, round(100*avg(is_bad::INT),2) bad_pct,
       round(100*sum(net_return)/sum(funded_amnt),2) risk_adj_yield_pct, round(sum(net_return)/1e6,2) net_return_musd
FROM mat JOIN dim_dti_band b USING (dti_band_id) GROUP BY ALL ORDER BY 1, min(b.dti_band_id);

-- name: q05c_econ_by_grade_fico
SELECT grade, b.fico_band, count(*) loans, round(100*avg(is_bad::INT),2) bad_pct,
       round(100*sum(net_return)/sum(funded_amnt),2) risk_adj_yield_pct, round(sum(net_return)/1e6,2) net_return_musd
FROM mat JOIN dim_fico_band b USING (fico_band_id) GROUP BY ALL ORDER BY 1, min(b.fico_band_id);
