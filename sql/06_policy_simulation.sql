-- 06_policy_simulation.sql
-- Q12. Back-test candidate lending-criteria changes on real outcomes.
-- For each rule: loans it would have declined, volume removed, credit losses
-- avoided, interest income given up, and net impact (= -sum(net_return)).
-- Two lenses:
--   A) MATURED loans (issued 2007-2015; full-life outcomes, all resolved)
--   B) 2016 vintage: 18-month bad rate + cash realised through Mar-2019
-- net_return = interest + late fees - net credit loss. Ignores funding/servicing
-- costs, which would make declining risky loans look better, not worse.

CREATE OR REPLACE TEMP VIEW base AS
SELECT f.*, g.grade, g.grade_rank, d.year AS issue_year,
       f.total_rec_int + f.total_rec_late_fee - f.net_credit_loss AS net_return,
       (f.is_bad AND f.stop_pay_age_months <= 18) AS bad_18m
FROM fact_loan f JOIN dim_grade g USING (sub_grade) JOIN dim_month d ON d.month_start = f.issue_month;

CREATE OR REPLACE TEMP VIEW rules AS
SELECT *,
  (grade_rank >= 3 AND dti >= 30)            AS r1_dti30_grades_c_g,
  (dti >= 30)                                 AS r2_dti30_all,
  (grade_rank >= 4 AND fico_mid < 682)        AS r3_fico680_grades_d_g,   -- fico_low < 680
  (grade_rank >= 5 AND term_months = 60)      AS r4_no60m_grades_e_g,
  (grade_rank >= 6)                           AS r5_no_grades_f_g,
  (dti >= 35)                                 AS r6_dti35_all,
  (grade_rank >= 3 AND dti >= 30) OR (grade_rank >= 4 AND fico_mid < 682) AS r7_combo_r1_r3
FROM base;

-- export: results/q12_policy_simulation.csv
WITH long AS (
  UNPIVOT (SELECT loan_id, is_matured, issue_year, funded_amnt, total_rec_int, total_rec_late_fee,
                  net_credit_loss, net_return, is_bad, bad_18m,
                  r1_dti30_grades_c_g, r2_dti30_all, r3_fico680_grades_d_g, r4_no60m_grades_e_g,
                  r5_no_grades_f_g, r6_dti35_all, r7_combo_r1_r3 FROM rules)
  ON r1_dti30_grades_c_g, r2_dti30_all, r3_fico680_grades_d_g, r4_no60m_grades_e_g,
     r5_no_grades_f_g, r6_dti35_all, r7_combo_r1_r3
  INTO NAME rule VALUE declined),
lens AS (
  SELECT 'A_matured' AS lens, * FROM long WHERE is_matured
  UNION ALL SELECT 'B_2016_vintage', * FROM long WHERE issue_year = 2016)
SELECT lens, rule,
       count(*) FILTER (WHERE declined)                                    AS loans_declined,
       round(100.0*count(*) FILTER (WHERE declined)/count(*),2)            AS pct_loans_declined,
       round(100.0*sum(funded_amnt) FILTER (WHERE declined)/sum(funded_amnt),2) AS pct_volume_declined,
       round(100*avg(is_bad::INT) FILTER (WHERE declined),2)               AS bad_pct_declined,
       round(100*avg(is_bad::INT) FILTER (WHERE NOT declined),2)           AS bad_pct_kept,
       round(100*avg(is_bad::INT),2)                                       AS bad_pct_all,
       round(100*avg(bad_18m::INT) FILTER (WHERE NOT declined),2)          AS bad18_pct_kept,
       round(100*avg(bad_18m::INT),2)                                      AS bad18_pct_all,
       round(sum(net_credit_loss) FILTER (WHERE declined)/1e6,2)           AS losses_avoided_musd,
       round(sum(total_rec_int + total_rec_late_fee) FILTER (WHERE declined)/1e6,2) AS interest_forgone_musd,
       round(-sum(net_return) FILTER (WHERE declined)/1e6,2)               AS net_impact_musd,
       round(100*sum(net_return) FILTER (WHERE NOT declined)/sum(funded_amnt) FILTER (WHERE NOT declined),2) AS kept_return_pct_of_funded,
       round(100*sum(net_return)/sum(funded_amnt),2)                       AS all_return_pct_of_funded
FROM lens GROUP BY ALL ORDER BY lens, rule;
