-- 02_clean_model.sql
-- Types and cleans raw_loans, then builds a star schema:
--   fact_loan  (one row per loan)
--   dim_month, dim_grade, dim_purpose, dim_geography,
--   dim_income_band, dim_dti_band, dim_fico_band, dim_term
--
-- Key dates (from profiling, see results/profile_03 and profile_07):
--   * Snapshot (as-of) month      = 2019-03-01  (latest last_pymnt_d in the file)
--   * Event-observation cutoff    = 2018-10-01  Loans stop paying ~5 months before
--     they are charged off, so a loan that stopped paying after Oct-2018 may still
--     show as Late rather than Charged Off. Vintage curves only use events up to
--     this cutoff.

CREATE OR REPLACE MACRO as_of_month() AS DATE '2019-03-01';
CREATE OR REPLACE MACRO event_cutoff() AS DATE '2018-10-01';

-- ---------------------------------------------------------------- staging
CREATE OR REPLACE TABLE stg_loans AS
WITH typed AS (
  SELECT
    CAST(id AS BIGINT)                                   AS loan_id,
    strptime(issue_d, '%b-%Y')::DATE                     AS issue_month,
    CAST(trim(replace(term, 'months', '')) AS INTEGER)   AS term_months,
    CAST(loan_amnt AS DOUBLE)                            AS loan_amnt,
    CAST(funded_amnt AS DOUBLE)                          AS funded_amnt,
    CAST(int_rate AS DOUBLE)                             AS int_rate_pct,
    CAST(installment AS DOUBLE)                          AS installment,
    grade, sub_grade,
    CASE WHEN emp_length IS NULL THEN 'Unknown' ELSE emp_length END AS emp_length,
    CASE WHEN home_ownership IN ('ANY','OTHER','NONE') THEN 'OTHER' ELSE home_ownership END AS home_ownership,
    CAST(annual_inc AS DOUBLE)                           AS annual_inc,
    verification_status,
    application_type,
    -- dti: -1 and 999 are placeholder values -> NULL
    CASE WHEN try_cast(dti AS DOUBLE) < 0 OR try_cast(dti AS DOUBLE) >= 999 THEN NULL
         ELSE try_cast(dti AS DOUBLE) END                AS dti,
    loan_status                                          AS loan_status_raw,
    trim(replace(loan_status, 'Does not meet the credit policy. Status:', '')) AS loan_status,
    loan_status NOT ILIKE 'Does not meet%'               AS meets_credit_policy,
    purpose,
    addr_state,
    zip_code                                             AS zip3,
    CAST(fico_range_low AS DOUBLE)                       AS fico_low,
    CAST(fico_range_high AS DOUBLE)                      AS fico_high,
    try_cast(revol_util AS DOUBLE)                       AS revol_util,
    try_cast(mort_acc AS DOUBLE)                         AS mort_acc,
    CAST(out_prncp AS DOUBLE)                            AS out_prncp,
    CAST(total_pymnt AS DOUBLE)                          AS total_pymnt,
    CAST(total_rec_prncp AS DOUBLE)                      AS total_rec_prncp,
    CAST(total_rec_int AS DOUBLE)                        AS total_rec_int,
    CAST(total_rec_late_fee AS DOUBLE)                   AS total_rec_late_fee,
    CAST(recoveries AS DOUBLE)                           AS recoveries,
    CAST(collection_recovery_fee AS DOUBLE)              AS collection_recovery_fee,
    strptime(last_pymnt_d, '%b-%Y')::DATE                AS last_pymnt_month,
    hardship_flag = 'Y'                                  AS had_hardship_plan,
    debt_settlement_flag = 'Y'                           AS had_debt_settlement
  FROM raw_loans
  WHERE loan_amnt IS NOT NULL            -- drops the 33 blank summary rows
)
SELECT *,
  -- outcome classes (KPI definitions agreed in scoping)
  CASE WHEN loan_status = 'Fully Paid'                      THEN 'Fully Paid'
       WHEN loan_status IN ('Charged Off','Default')        THEN 'Charged Off / Default'
       WHEN loan_status = 'Late (31-120 days)'              THEN 'Late 31-120'
       WHEN loan_status IN ('Late (16-30 days)','In Grace Period') THEN 'Late <=30 / Grace'
       WHEN loan_status = 'Current'                         THEN 'Current' END AS outcome,
  loan_status IN ('Charged Off','Default')                   AS is_bad,
  loan_status IN ('Charged Off','Default','Late (31-120 days)') AS is_bad_broad,
  loan_status IN ('Fully Paid','Charged Off','Default')      AS is_resolved,
  date_diff('month', issue_month, as_of_month())             AS months_on_book_at_snapshot,
  -- month (loan age) at which payments stopped, for bad loans
  CASE WHEN loan_status IN ('Charged Off','Default','Late (31-120 days)')
       THEN greatest(0, date_diff('month', issue_month, coalesce(last_pymnt_month, issue_month)))
  END                                                        AS stop_pay_age_months,
  coalesce(last_pymnt_month, issue_month)                    AS stop_pay_month_if_bad,
  -- fully matured cohort: scheduled end on or before the event cutoff
  (issue_month + to_months(term_months)) <= event_cutoff()   AS is_matured,
  -- money
  CASE WHEN loan_status IN ('Charged Off','Default')
       THEN funded_amnt - total_rec_prncp ELSE 0 END          AS principal_loss,
  CASE WHEN loan_status IN ('Charged Off','Default')
       THEN funded_amnt - total_rec_prncp - recoveries ELSE 0 END AS net_credit_loss,
  (fico_low + fico_high) / 2                                 AS fico_mid
FROM typed;

-- ---------------------------------------------------------------- dimensions
CREATE OR REPLACE TABLE dim_month AS
SELECT DISTINCT issue_month AS month_start,
       year(issue_month)    AS year,
       quarter(issue_month) AS quarter,
       year(issue_month) || 'Q' || quarter(issue_month) AS year_quarter,
       date_trunc('quarter', issue_month)::DATE AS quarter_start
FROM stg_loans ORDER BY 1;

CREATE OR REPLACE TABLE dim_grade AS
SELECT DISTINCT sub_grade, grade,
       ascii(grade) - 64 AS grade_rank,                         -- A=1 ... G=7
       (ascii(grade) - 65) * 5 + CAST(right(sub_grade, 1) AS INTEGER) AS sub_grade_rank  -- A1=1 ... G5=35
FROM stg_loans ORDER BY sub_grade_rank;

CREATE OR REPLACE TABLE dim_purpose AS
SELECT DISTINCT purpose,
       CASE purpose WHEN 'debt_consolidation' THEN 'Debt consolidation'
                    WHEN 'credit_card'        THEN 'Credit card refinancing'
                    ELSE upper(left(replace(purpose,'_',' '),1)) || substr(replace(purpose,'_',' '),2) END AS purpose_label
FROM stg_loans ORDER BY 1;

CREATE OR REPLACE TABLE dim_geography AS
WITH m(addr_state, state_name, census_region) AS (VALUES
 ('AL','Alabama','South'),('AK','Alaska','West'),('AZ','Arizona','West'),('AR','Arkansas','South'),
 ('CA','California','West'),('CO','Colorado','West'),('CT','Connecticut','Northeast'),('DE','Delaware','South'),
 ('DC','District of Columbia','South'),('FL','Florida','South'),('GA','Georgia','South'),('HI','Hawaii','West'),
 ('ID','Idaho','West'),('IL','Illinois','Midwest'),('IN','Indiana','Midwest'),('IA','Iowa','Midwest'),
 ('KS','Kansas','Midwest'),('KY','Kentucky','South'),('LA','Louisiana','South'),('ME','Maine','Northeast'),
 ('MD','Maryland','South'),('MA','Massachusetts','Northeast'),('MI','Michigan','Midwest'),('MN','Minnesota','Midwest'),
 ('MS','Mississippi','South'),('MO','Missouri','Midwest'),('MT','Montana','West'),('NE','Nebraska','Midwest'),
 ('NV','Nevada','West'),('NH','New Hampshire','Northeast'),('NJ','New Jersey','Northeast'),('NM','New Mexico','West'),
 ('NY','New York','Northeast'),('NC','North Carolina','South'),('ND','North Dakota','Midwest'),('OH','Ohio','Midwest'),
 ('OK','Oklahoma','South'),('OR','Oregon','West'),('PA','Pennsylvania','Northeast'),('RI','Rhode Island','Northeast'),
 ('SC','South Carolina','South'),('SD','South Dakota','Midwest'),('TN','Tennessee','South'),('TX','Texas','South'),
 ('UT','Utah','West'),('VT','Vermont','Northeast'),('VA','Virginia','South'),('WA','Washington','West'),
 ('WV','West Virginia','South'),('WI','Wisconsin','Midwest'),('WY','Wyoming','West'))
SELECT * FROM m ORDER BY 1;

CREATE OR REPLACE TABLE dim_income_band (income_band_id INT, income_band VARCHAR, lo DOUBLE, hi DOUBLE);
INSERT INTO dim_income_band VALUES
 (1,'< $40k',0,40000),(2,'$40k-60k',40000,60000),(3,'$60k-80k',60000,80000),
 (4,'$80k-100k',80000,100000),(5,'$100k-150k',100000,150000),(6,'$150k+',150000,1e12),(0,'Unknown',NULL,NULL);

CREATE OR REPLACE TABLE dim_dti_band (dti_band_id INT, dti_band VARCHAR, lo DOUBLE, hi DOUBLE);
INSERT INTO dim_dti_band VALUES
 (1,'< 10%',0,10),(2,'10-20%',10,20),(3,'20-30%',20,30),(4,'30-40%',30,40),(5,'40%+',40,1e12),(0,'Unknown',NULL,NULL);

CREATE OR REPLACE TABLE dim_fico_band (fico_band_id INT, fico_band VARCHAR, lo DOUBLE, hi DOUBLE);
INSERT INTO dim_fico_band VALUES
 (1,'< 680',0,680),(2,'680-699',680,700),(3,'700-719',700,720),(4,'720-759',720,760),(5,'760+',760,1e12);

CREATE OR REPLACE TABLE dim_term AS SELECT * FROM (VALUES (36,'36 months'),(60,'60 months')) t(term_months, term_label);

-- ---------------------------------------------------------------- fact
CREATE OR REPLACE TABLE fact_loan AS
SELECT s.loan_id, s.issue_month, s.term_months, s.sub_grade, s.purpose, s.addr_state, s.zip3,
       coalesce(ib.income_band_id, 0) AS income_band_id,
       coalesce(db.dti_band_id, 0)    AS dti_band_id,
       fb.fico_band_id,
       s.emp_length, s.home_ownership, s.verification_status, s.application_type, s.meets_credit_policy,
       s.loan_amnt, s.funded_amnt, s.int_rate_pct, s.installment, s.annual_inc, s.dti, s.fico_mid, s.revol_util,
       s.loan_status, s.outcome, s.is_bad, s.is_bad_broad, s.is_resolved, s.is_matured,
       s.months_on_book_at_snapshot, s.stop_pay_age_months, s.stop_pay_month_if_bad, s.last_pymnt_month,
       s.out_prncp, s.total_pymnt, s.total_rec_prncp, s.total_rec_int, s.total_rec_late_fee,
       s.recoveries, s.collection_recovery_fee, s.principal_loss, s.net_credit_loss,
       s.had_hardship_plan, s.had_debt_settlement
FROM stg_loans s
LEFT JOIN dim_income_band ib ON s.annual_inc >= ib.lo AND s.annual_inc < ib.hi
LEFT JOIN dim_dti_band    db ON s.dti        >= db.lo AND s.dti        < db.hi
LEFT JOIN dim_fico_band   fb ON s.fico_low   >= fb.lo AND s.fico_low   < fb.hi;

-- ---------------------------------------------------------------- checks
-- export: results/model_01_row_checks.csv
SELECT (SELECT count(*) FROM raw_loans)                         AS raw_rows,
       (SELECT count(*) FROM stg_loans)                         AS stg_rows,
       (SELECT count(*) FROM fact_loan)                         AS fact_rows,
       (SELECT count(DISTINCT loan_id) FROM fact_loan)          AS fact_distinct_ids,
       (SELECT count(*) FROM fact_loan WHERE outcome IS NULL)   AS unmapped_status,
       (SELECT count(*) FROM fact_loan f LEFT JOIN dim_geography g USING (addr_state) WHERE g.addr_state IS NULL) AS unmatched_state,
       (SELECT count(*) FROM fact_loan WHERE fico_band_id IS NULL) AS unmatched_fico,
       (SELECT count(*) FROM fact_loan WHERE income_band_id = 0)  AS unknown_income,
       (SELECT count(*) FROM fact_loan WHERE dti_band_id = 0)     AS unknown_dti,
       (SELECT count(*) FROM fact_loan WHERE funded_amnt <= 0)    AS nonpositive_funded,
       (SELECT round(sum(funded_amnt)/1e9, 3) FROM fact_loan)     AS funded_billion;

-- export: results/model_02_outcome_mix.csv
SELECT outcome, count(*) AS loans, round(100.0*count(*)/sum(count(*)) OVER (), 2) AS pct_loans,
       round(sum(funded_amnt)/1e6, 1) AS funded_musd
FROM fact_loan GROUP BY 1 ORDER BY 2 DESC;
