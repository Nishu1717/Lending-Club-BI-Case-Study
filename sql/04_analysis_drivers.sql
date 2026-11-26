-- 04_analysis_drivers.sql
-- Q5-Q10: which segments drove the rise in bad rates?
-- Comparison: 2013 vintages (base) vs 2016 vintages (recent), each measured at the
-- SAME age: bad within 18 months on book. 2016Q4 + 18 months = Jun-2018, inside
-- the Oct-2018 event cutoff, so every loan in both periods is fully observed.

CREATE OR REPLACE TEMP VIEW cmp AS
SELECT f.*, g.grade, d.year AS issue_year,
       CASE d.year WHEN 2013 THEN 'base_2013' WHEN 2016 THEN 'recent_2016' END AS period,
       (f.is_bad AND f.stop_pay_age_months <= 18) AS bad_18m
FROM fact_loan f
JOIN dim_month d ON d.month_start = f.issue_month
JOIN dim_grade g ON g.sub_grade = f.sub_grade
WHERE d.year IN (2013, 2016);

-- Q5. Headline + mix-vs-rate decomposition by grade.
-- change in bad rate = mix effect  sum((share_new - share_old) * rate_old)
--                    + rate effect sum(share_new * (rate_new - rate_old))
-- export: results/q05_decomposition_by_grade.csv
WITH s AS (
  SELECT grade, period, count(*) AS loans, avg(bad_18m::INT) AS bad_rate
  FROM cmp GROUP BY 1, 2),
w AS (
  SELECT grade,
         max(loans)    FILTER (WHERE period='base_2013')   AS loans_2013,
         max(loans)    FILTER (WHERE period='recent_2016') AS loans_2016,
         max(bad_rate) FILTER (WHERE period='base_2013')   AS rate_2013,
         max(bad_rate) FILTER (WHERE period='recent_2016') AS rate_2016
  FROM s GROUP BY 1),
m AS (
  SELECT *, loans_2013 / sum(loans_2013) OVER () AS share_2013,
            loans_2016 / sum(loans_2016) OVER () AS share_2016
  FROM w)
SELECT grade, loans_2013, loans_2016,
       round(100*share_2013,1) AS mix_2013_pct, round(100*share_2016,1) AS mix_2016_pct,
       round(100*rate_2013,2)  AS bad18_2013_pct, round(100*rate_2016,2) AS bad18_2016_pct,
       round(100*(share_2016 - share_2013) * rate_2013, 3) AS mix_effect_pp,
       round(100*share_2016 * (rate_2016 - rate_2013), 3)  AS rate_effect_pp
FROM m
UNION ALL
SELECT 'TOTAL', sum(loans_2013), sum(loans_2016), 100, 100,
       round(100*sum(loans_2013*rate_2013)/sum(loans_2013),2),
       round(100*sum(loans_2016*rate_2016)/sum(loans_2016),2),
       round(100*sum((share_2016 - share_2013) * rate_2013),3),
       round(100*sum(share_2016 * (rate_2016 - rate_2013)),3)
FROM m
ORDER BY grade;

-- Q6-Q8. Same comparison for every borrower/loan attribute in one long table:
-- term, purpose, income, DTI, FICO, home ownership, verification, employment length.
-- export: results/q06_drivers_by_attribute.csv
WITH long AS (
  SELECT period, bad_18m, 'term' AS dimension, term_months || ' months' AS segment FROM cmp
  UNION ALL SELECT period, bad_18m, 'purpose', p.purpose_label FROM cmp JOIN dim_purpose p USING (purpose)
  UNION ALL SELECT period, bad_18m, 'income_band', b.income_band FROM cmp JOIN dim_income_band b USING (income_band_id)
  UNION ALL SELECT period, bad_18m, 'dti_band', b.dti_band FROM cmp JOIN dim_dti_band b USING (dti_band_id)
  UNION ALL SELECT period, bad_18m, 'fico_band', b.fico_band FROM cmp JOIN dim_fico_band b USING (fico_band_id)
  UNION ALL SELECT period, bad_18m, 'home_ownership', home_ownership FROM cmp
  UNION ALL SELECT period, bad_18m, 'verification', verification_status FROM cmp
  UNION ALL SELECT period, bad_18m, 'emp_length', emp_length FROM cmp),
s AS (
  SELECT dimension, segment,
         count(*) FILTER (WHERE period='base_2013')   AS loans_2013,
         count(*) FILTER (WHERE period='recent_2016') AS loans_2016,
         avg(bad_18m::INT) FILTER (WHERE period='base_2013')   AS rate_2013,
         avg(bad_18m::INT) FILTER (WHERE period='recent_2016') AS rate_2016
  FROM long GROUP BY 1, 2),
m AS (
  SELECT *, loans_2013 / sum(loans_2013) OVER (PARTITION BY dimension) AS share_2013,
            loans_2016 / sum(loans_2016) OVER (PARTITION BY dimension) AS share_2016
  FROM s)
SELECT dimension, segment, loans_2013, loans_2016,
       round(100*share_2013,1) AS mix_2013_pct, round(100*share_2016,1) AS mix_2016_pct,
       round(100*rate_2013,2) AS bad18_2013_pct, round(100*rate_2016,2) AS bad18_2016_pct,
       round(100*(rate_2016-rate_2013),2) AS rate_change_pp,
       round(100*coalesce((share_2016 - share_2013) * rate_2013,0), 3) AS mix_effect_pp,
       round(100*coalesce(share_2016 * (rate_2016 - rate_2013),0), 3)  AS rate_effect_pp
FROM m ORDER BY dimension, rate_2016 DESC;

-- Q9. State view (monitoring only, NOT a lending criterion). 2016 vintages,
-- states with >= 1,000 loans, ranked with RANK().
-- export: results/q09_state_bad_rate_2016.csv
SELECT g.addr_state, g.state_name, g.census_region, count(*) AS loans_2016,
       round(100*avg(bad_18m::INT),2) AS bad18_2016_pct,
       rank() OVER (ORDER BY avg(bad_18m::INT) DESC) AS rank_worst
FROM cmp c JOIN dim_geography g USING (addr_state)
WHERE period = 'recent_2016'
GROUP BY ALL HAVING count(*) >= 1000
ORDER BY bad18_2016_pct DESC;

-- Q10. Segment combinations (grade x term x purpose group) in the 2016 vintage:
-- excess bad loans vs the portfolio average, ranked. Segments with >= 2,000 loans.
-- export: results/q10_segment_combos_2016.csv
WITH c AS (
  SELECT grade, term_months,
         CASE WHEN purpose IN ('debt_consolidation','credit_card') THEN purpose_label ELSE 'Other purposes' END AS purpose_group,
         bad_18m, funded_amnt
  FROM cmp JOIN dim_purpose USING (purpose) WHERE period='recent_2016'),
seg AS (
  SELECT grade, term_months, purpose_group, count(*) AS loans, sum(funded_amnt) AS funded,
         avg(bad_18m::INT) AS bad_rate
  FROM c GROUP BY ALL),
overall AS (SELECT avg(bad_18m::INT) AS r FROM c)
SELECT grade, term_months, purpose_group, loans,
       round(100.0*loans/sum(loans) OVER (),1) AS pct_of_2016_loans,
       round(100*bad_rate,2) AS bad18_pct,
       round(loans*(bad_rate - r)) AS excess_bad_loans_vs_avg,
       rank() OVER (ORDER BY loans*(bad_rate - r) DESC) AS rank_excess
FROM seg, overall WHERE loans >= 2000
ORDER BY rank_excess;
