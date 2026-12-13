-- 01_load_and_profile.sql
-- Phase 1: Data Loading & Profiling
-- Run from notebooks/Lending_Club_BI_Analysis.ipynb (file paths are relative to notebooks/).
-- Each query starts with '-- name:'; results are registered under that name so later queries can use them.

-- name: create_raw_loans
CREATE OR REPLACE TABLE raw_loans AS
SELECT id, loan_amnt, funded_amnt, term, int_rate, installment, grade, sub_grade,
       emp_length, home_ownership, annual_inc, verification_status, issue_d,
       loan_status, purpose, zip_code, addr_state, dti, delinq_2yrs,
       earliest_cr_line, fico_range_low, fico_range_high, inq_last_6mths,
       open_acc, pub_rec, revol_bal, revol_util, total_acc, initial_list_status,
       out_prncp, total_pymnt, total_rec_prncp, total_rec_int, total_rec_late_fee,
       recoveries, collection_recovery_fee, last_pymnt_d, last_pymnt_amnt,
       next_pymnt_d, last_credit_pull_d, application_type, annual_inc_joint,
       dti_joint, hardship_flag, debt_settlement_flag, settlement_date,
       pub_rec_bankruptcies, mort_acc
FROM read_csv('../data/raw/accepted_2007_to_2018Q4.csv', header=true, all_varchar=true,
              sample_size=-1);

-- name: profile_01_row_counts
SELECT count(*) AS raw_rows,
       count(*) FILTER (WHERE id IS NULL OR loan_amnt IS NULL) AS rows_missing_id_or_amount,
       count(DISTINCT id) AS distinct_ids
FROM raw_loans;

-- name: profile_02_loan_status
SELECT loan_status, count(*) AS loans
FROM raw_loans WHERE loan_amnt IS NOT NULL
GROUP BY 1 ORDER BY 2 DESC;

-- name: profile_03_date_range
SELECT min(strptime(issue_d, '%b-%Y'))       AS first_issue,
       max(strptime(issue_d, '%b-%Y'))       AS last_issue,
       max(strptime(last_pymnt_d, '%b-%Y'))  AS max_last_payment,
       max(strptime(last_credit_pull_d, '%b-%Y')) AS max_credit_pull,
       min(strptime(next_pymnt_d, '%b-%Y'))  AS min_next_payment
FROM raw_loans WHERE loan_amnt IS NOT NULL;

-- name: profile_04_null_rates
UNPIVOT (
  SELECT count(*) FILTER (WHERE annual_inc IS NULL)   AS annual_inc,
         count(*) FILTER (WHERE dti IS NULL)          AS dti,
         count(*) FILTER (WHERE emp_length IS NULL)   AS emp_length,
         count(*) FILTER (WHERE revol_util IS NULL)   AS revol_util,
         count(*) FILTER (WHERE last_pymnt_d IS NULL) AS last_pymnt_d,
         count(*) FILTER (WHERE int_rate IS NULL)     AS int_rate,
         count(*) FILTER (WHERE addr_state IS NULL)   AS addr_state,
         count(*) FILTER (WHERE fico_range_low IS NULL) AS fico_range_low,
         count(*) FILTER (WHERE mort_acc IS NULL)     AS mort_acc
  FROM raw_loans WHERE loan_amnt IS NOT NULL
) ON COLUMNS(*) INTO NAME column_name VALUE null_rows;

-- name: profile_05_value_formats
SELECT 'term' AS col, term AS val, count(*) n FROM raw_loans WHERE loan_amnt IS NOT NULL GROUP BY 1,2
UNION ALL SELECT 'grade', grade, count(*) FROM raw_loans WHERE loan_amnt IS NOT NULL GROUP BY 1,2
UNION ALL SELECT 'application_type', application_type, count(*) FROM raw_loans WHERE loan_amnt IS NOT NULL GROUP BY 1,2
UNION ALL SELECT 'int_rate_sample', min(int_rate)||' .. '||max(int_rate), count(*) FROM raw_loans WHERE loan_amnt IS NOT NULL GROUP BY 1
UNION ALL SELECT 'emp_length', emp_length, count(*) FROM raw_loans WHERE loan_amnt IS NOT NULL GROUP BY 1,2
ORDER BY 1, 3 DESC;

-- name: profile_06_status_by_issue_year
SELECT year(strptime(issue_d, '%b-%Y')) AS issue_year,
       count(*) AS loans,
       count(*) FILTER (WHERE loan_status ILIKE '%Fully Paid%')  AS fully_paid,
       count(*) FILTER (WHERE loan_status ILIKE '%Charged Off%' OR loan_status = 'Default') AS charged_off_or_default,
       count(*) FILTER (WHERE loan_status = 'Current') AS current,
       count(*) FILTER (WHERE loan_status ILIKE 'Late%' OR loan_status = 'In Grace Period') AS late_or_grace
FROM raw_loans WHERE loan_amnt IS NOT NULL
GROUP BY 1 ORDER BY 1;

-- name: profile_07_months_since_last_payment_by_status
-- The file has no charge-off date, so we look at the gap between each bad loan's
SELECT loan_status,
       date_diff('month', strptime(last_pymnt_d, '%b-%Y'), DATE '2019-03-01') AS months_since_last_payment,
       count(*) AS loans
FROM raw_loans
WHERE loan_amnt IS NOT NULL
  AND loan_status IN ('Charged Off','Default','Late (31-120 days)','Late (16-30 days)','In Grace Period')
  AND date_diff('month', strptime(last_pymnt_d, '%b-%Y'), DATE '2019-03-01') <= 9
GROUP BY ALL ORDER BY 1, 2;

-- name: profile_08_numeric_ranges
SELECT 'dti' AS col, min(try_cast(dti AS DOUBLE)) mn, quantile_cont(try_cast(dti AS DOUBLE),0.5) med, quantile_cont(try_cast(dti AS DOUBLE),0.99) p99, max(try_cast(dti AS DOUBLE)) mx FROM raw_loans WHERE loan_amnt IS NOT NULL
UNION ALL SELECT 'annual_inc', min(try_cast(annual_inc AS DOUBLE)), quantile_cont(try_cast(annual_inc AS DOUBLE),0.5), quantile_cont(try_cast(annual_inc AS DOUBLE),0.99), max(try_cast(annual_inc AS DOUBLE)) FROM raw_loans WHERE loan_amnt IS NOT NULL
UNION ALL SELECT 'revol_util', min(try_cast(revol_util AS DOUBLE)), quantile_cont(try_cast(revol_util AS DOUBLE),0.5), quantile_cont(try_cast(revol_util AS DOUBLE),0.99), max(try_cast(revol_util AS DOUBLE)) FROM raw_loans WHERE loan_amnt IS NOT NULL
UNION ALL SELECT 'int_rate', min(try_cast(int_rate AS DOUBLE)), quantile_cont(try_cast(int_rate AS DOUBLE),0.5), quantile_cont(try_cast(int_rate AS DOUBLE),0.99), max(try_cast(int_rate AS DOUBLE)) FROM raw_loans WHERE loan_amnt IS NOT NULL
UNION ALL SELECT 'fico_low', min(try_cast(fico_range_low AS DOUBLE)), quantile_cont(try_cast(fico_range_low AS DOUBLE),0.5), quantile_cont(try_cast(fico_range_low AS DOUBLE),0.99), max(try_cast(fico_range_low AS DOUBLE)) FROM raw_loans WHERE loan_amnt IS NOT NULL
UNION ALL SELECT 'funded_minus_loan_amnt', min(try_cast(funded_amnt AS DOUBLE)-try_cast(loan_amnt AS DOUBLE)), 0, 0, max(try_cast(funded_amnt AS DOUBLE)-try_cast(loan_amnt AS DOUBLE)) FROM raw_loans WHERE loan_amnt IS NOT NULL;

-- name: profile_09_purpose_and_odd_status
SELECT 'purpose' AS col, purpose AS val, count(*) n FROM raw_loans WHERE loan_amnt IS NOT NULL GROUP BY 1,2
UNION ALL SELECT 'status', loan_status, count(*) FROM raw_loans WHERE loan_status ILIKE 'Does not%' GROUP BY 1,2
UNION ALL SELECT 'home_ownership', home_ownership, count(*) FROM raw_loans WHERE loan_amnt IS NOT NULL GROUP BY 1,2
UNION ALL SELECT 'states', count(DISTINCT addr_state)::VARCHAR, count(*) FROM raw_loans WHERE loan_amnt IS NOT NULL GROUP BY 1
ORDER BY 1, 3 DESC;
