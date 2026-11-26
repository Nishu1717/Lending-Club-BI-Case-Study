-- 07_recommendations.sql
-- Q14-Q17: sizing the problem and the three recommended changes.

CREATE OR REPLACE TEMP VIEW base AS
SELECT f.*, g.grade, g.grade_rank, d.year AS issue_year, d.quarter_start,
       f.total_rec_int + f.total_rec_late_fee - f.net_credit_loss AS net_return,
       (f.is_bad AND f.stop_pay_age_months <= 12) AS bad_12m,
       (f.is_bad AND f.stop_pay_age_months <= 18) AS bad_18m
FROM fact_loan f JOIN dim_grade g USING (sub_grade) JOIN dim_month d ON d.month_start = f.issue_month;

-- Q14. Cost of the problem: extra bad loans in the 2016 vintage (first 18 months)
-- vs 2013 grade-level bad rates, valued at the 2016 vintage's realised average
-- net loss per bad loan in each grade.
-- export: results/q14_cost_of_deterioration_2016.csv
WITH r AS (
  SELECT grade,
         count(*) FILTER (WHERE issue_year=2016)               AS loans_2016,
         sum(funded_amnt) FILTER (WHERE issue_year=2016)       AS funded_2016,
         avg(bad_18m::INT) FILTER (WHERE issue_year=2013)      AS rate_2013,
         avg(bad_18m::INT) FILTER (WHERE issue_year=2016)      AS rate_2016,
         avg(net_credit_loss) FILTER (WHERE issue_year=2016 AND is_bad) AS avg_loss_per_bad_2016
  FROM base WHERE issue_year IN (2013, 2016) GROUP BY 1)
SELECT grade, loans_2016,
       round(100*rate_2013,2) AS bad18_2013_pct, round(100*rate_2016,2) AS bad18_2016_pct,
       round(loans_2016*(rate_2016-rate_2013)) AS excess_bad_loans,
       round(avg_loss_per_bad_2016) AS avg_net_loss_per_bad_usd,
       round(loans_2016*(rate_2016-rate_2013)*avg_loss_per_bad_2016/1e6, 1) AS excess_loss_musd,
       round(100*loans_2016*(rate_2016-rate_2013)*avg_loss_per_bad_2016/funded_2016, 2) AS excess_loss_pct_of_funded
FROM r
UNION ALL
SELECT 'TOTAL', sum(loans_2016), NULL, NULL, round(sum(loans_2016*(rate_2016-rate_2013))), NULL,
       round(sum(loans_2016*(rate_2016-rate_2013)*avg_loss_per_bad_2016)/1e6, 1),
       round(100*sum(loans_2016*(rate_2016-rate_2013)*avg_loss_per_bad_2016)/sum(funded_2016), 2)
FROM r ORDER BY grade;

-- Q15. DTI is under-priced: within each grade, higher-DTI loans default more but
-- carry nearly the same rate, so their risk-adjusted yield is lower.
-- Bad rate: 2016 vintage at 18 months. Yield: matured loans, full life.
-- export: results/q15_grade_by_dti_pricing.csv
SELECT g.grade, b.dti_band_id, b.dti_band,
       count(*) FILTER (WHERE issue_year = 2016) AS loans_2016,
       round(100*avg(bad_18m::INT) FILTER (WHERE issue_year = 2016),2) AS bad18_2016_pct,
       round(sum(funded_amnt*int_rate_pct) FILTER (WHERE issue_year = 2016)
             / sum(funded_amnt) FILTER (WHERE issue_year = 2016),2) AS wavg_rate_2016_pct,
       count(*) FILTER (WHERE is_matured) AS loans_matured,
       round(100*sum(net_return) FILTER (WHERE is_matured) / sum(funded_amnt) FILTER (WHERE is_matured),2) AS matured_risk_adj_yield_pct
FROM base f JOIN dim_grade g USING (sub_grade, grade) JOIN dim_dti_band b USING (dti_band_id)
WHERE b.dti_band_id > 0 AND g.grade_rank >= 2
GROUP BY 1,2,3 HAVING count(*) FILTER (WHERE issue_year = 2016) >= 500
ORDER BY 1,2;

-- Q16. DTI drift: share of high-DTI loans by issue year (all years), and their
-- 12-month bad rate where the whole year is observable (2013-2016).
-- export: results/q16_dti_drift_by_year.csv
SELECT issue_year,
       round(100*avg((dti >= 30)::INT),1) AS pct_dti_30plus,
       round(100*avg((dti >= 40)::INT),2) AS pct_dti_40plus,
       CASE WHEN issue_year <= 2016 THEN round(100*avg(bad_12m::INT) FILTER (WHERE dti >= 30),2) END AS bad12_dti30plus_pct,
       CASE WHEN issue_year <= 2016 THEN round(100*avg(bad_12m::INT) FILTER (WHERE dti < 30),2) END  AS bad12_dti_under30_pct
FROM base WHERE issue_year BETWEEN 2012 AND 2018 GROUP BY 1 ORDER BY 1;

-- Q12b. Back-test of the targeted decline rule (recommendation 3):
-- decline grades E-G when FICO < 680 AND DTI >= 20%.
-- export: results/q12b_pocket_rule_backtest.csv
SELECT CASE WHEN is_matured THEN 'A_matured (full life)' ELSE 'B_2016 vintage (to Mar-2019)' END AS lens,
       CASE WHEN grade_rank >= 5 AND fico_mid < 682 AND dti >= 20 THEN 'declined by rule' ELSE 'kept' END AS group_,
       count(*) AS loans,
       round(100.0*count(*)/sum(count(*)) OVER (PARTITION BY is_matured),2) AS pct_of_loans,
       round(sum(funded_amnt)/1e6,1) AS funded_musd,
       round(100*avg(is_bad::INT),2) AS bad_pct,
       round(100*avg(bad_18m::INT),2) AS bad18_pct,
       round(sum(net_credit_loss)/1e6,2) AS net_loss_musd,
       round(sum(total_rec_int+total_rec_late_fee)/1e6,2) AS interest_musd,
       round(sum(net_return)/1e6,2) AS net_return_musd,
       round(100*sum(net_return)/sum(funded_amnt),2) AS net_return_pct_of_funded
FROM base WHERE (is_matured OR issue_year = 2016) AND dti IS NOT NULL
GROUP BY is_matured, 2 ORDER BY 1, 2 DESC;

-- Q17. Fair-lending check for the decline rule: does it fall disproportionately
-- on any region? (Geography is NOT a rule input; this is a disparate-impact screen.)
-- export: results/q17_rule_impact_by_region.csv
SELECT g.census_region,
       count(*) AS loans_2016,
       round(100*avg((grade_rank >= 5 AND fico_mid < 682 AND dti >= 20)::INT),2) AS pct_declined_by_rule,
       round(avg((grade_rank >= 5 AND fico_mid < 682 AND dti >= 20)::INT) /
             (SELECT avg((grade_rank >= 5 AND fico_mid < 682 AND dti >= 20)::INT) FROM base WHERE issue_year=2016), 2) AS ratio_to_portfolio
FROM base JOIN dim_geography g USING (addr_state)
WHERE issue_year = 2016 GROUP BY 1 ORDER BY 1;

-- Q18. Size of the DTI pricing gap (recommendation 2): 2016 loans in grades C-G
-- with DTI >= 30%. Over a full life, matured loans with DTI 30-40% earned a lower
-- risk-adjusted yield than DTI 10-20% loans of the same grade. Applying that
-- yield gap to the 2016 high-DTI volume estimates the earnings shortfall that a
-- DTI price add-on would need to close (an estimate built from observed rates).
-- export: results/q18_dti_pricing_gap_2016.csv
WITH y AS (
  SELECT grade,
         sum(net_return) FILTER (WHERE is_matured AND dti >= 10 AND dti < 20) /
         sum(funded_amnt) FILTER (WHERE is_matured AND dti >= 10 AND dti < 20) AS yield_dti_10_20,
         sum(net_return) FILTER (WHERE is_matured AND dti >= 30 AND dti < 40) /
         sum(funded_amnt) FILTER (WHERE is_matured AND dti >= 30 AND dti < 40) AS yield_dti_30_40,
         count(*) FILTER (WHERE issue_year = 2016 AND dti >= 30)        AS loans_2016_dti30,
         sum(funded_amnt) FILTER (WHERE issue_year = 2016 AND dti >= 30) AS funded_2016_dti30
  FROM base WHERE grade_rank >= 3 GROUP BY 1)
SELECT grade, loans_2016_dti30, round(funded_2016_dti30/1e6,1) AS funded_2016_dti30_musd,
       round(100*yield_dti_10_20,2) AS matured_yield_dti_10_20_pct,
       round(100*yield_dti_30_40,2) AS matured_yield_dti_30_40_pct,
       round(100*(yield_dti_10_20 - yield_dti_30_40),2) AS yield_gap_pp,
       round((yield_dti_10_20 - yield_dti_30_40) * funded_2016_dti30 / 1e6, 1) AS est_shortfall_musd
FROM y
UNION ALL
SELECT 'TOTAL', sum(loans_2016_dti30), round(sum(funded_2016_dti30)/1e6,1), NULL, NULL, NULL,
       round(sum((yield_dti_10_20 - yield_dti_30_40) * funded_2016_dti30)/1e6, 1)
FROM y ORDER BY grade;
