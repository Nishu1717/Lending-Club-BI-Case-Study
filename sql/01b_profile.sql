-- 01b_profile.sql : profile the raw file before cleaning

-- export: results/profile_01_row_counts.csv
SELECT count(*) AS raw_rows,
       count(*) FILTER (WHERE id IS NULL OR loan_amnt IS NULL) AS rows_missing_id_or_amount,
       count(DISTINCT id) AS distinct_ids
FROM raw_loans;

-- export: results/profile_02_loan_status.csv
SELECT loan_status, count(*) AS loans
FROM raw_loans WHERE loan_amnt IS NOT NULL
GROUP BY 1 ORDER BY 2 DESC;

-- export: results/profile_03_date_range.csv
SELECT min(strptime(issue_d, '%b-%Y'))       AS first_issue,
       max(strptime(issue_d, '%b-%Y'))       AS last_issue,
       max(strptime(last_pymnt_d, '%b-%Y'))  AS max_last_payment,
       max(strptime(last_credit_pull_d, '%b-%Y')) AS max_credit_pull,
       min(strptime(next_pymnt_d, '%b-%Y'))  AS min_next_payment
FROM raw_loans WHERE loan_amnt IS NOT NULL;

-- export: results/profile_04_null_rates.csv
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

-- export: results/profile_05_value_formats.csv
SELECT 'term' AS col, term AS val, count(*) n FROM raw_loans WHERE loan_amnt IS NOT NULL GROUP BY 1,2
UNION ALL SELECT 'grade', grade, count(*) FROM raw_loans WHERE loan_amnt IS NOT NULL GROUP BY 1,2
UNION ALL SELECT 'application_type', application_type, count(*) FROM raw_loans WHERE loan_amnt IS NOT NULL GROUP BY 1,2
UNION ALL SELECT 'int_rate_sample', min(int_rate)||' .. '||max(int_rate), count(*) FROM raw_loans WHERE loan_amnt IS NOT NULL GROUP BY 1
UNION ALL SELECT 'emp_length', emp_length, count(*) FROM raw_loans WHERE loan_amnt IS NOT NULL GROUP BY 1,2
ORDER BY 1, 3 DESC;

-- export: results/profile_06_status_by_issue_year.csv
SELECT year(strptime(issue_d, '%b-%Y')) AS issue_year,
       count(*) AS loans,
       count(*) FILTER (WHERE loan_status ILIKE '%Fully Paid%')  AS fully_paid,
       count(*) FILTER (WHERE loan_status ILIKE '%Charged Off%' OR loan_status = 'Default') AS charged_off_or_default,
       count(*) FILTER (WHERE loan_status = 'Current') AS current,
       count(*) FILTER (WHERE loan_status ILIKE 'Late%' OR loan_status = 'In Grace Period') AS late_or_grace
FROM raw_loans WHERE loan_amnt IS NOT NULL
GROUP BY 1 ORDER BY 1;
