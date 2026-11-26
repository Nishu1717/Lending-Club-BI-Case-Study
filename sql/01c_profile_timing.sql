-- 01c_profile_timing.sql : how long after the last payment are loans charged off?
-- The file has no charge-off date, so we look at the gap between each bad loan's
-- last payment and the data snapshot (Mar-2019, the latest last_pymnt_d).

-- export: results/profile_07_months_since_last_payment_by_status.csv
SELECT loan_status,
       date_diff('month', strptime(last_pymnt_d, '%b-%Y'), DATE '2019-03-01') AS months_since_last_payment,
       count(*) AS loans
FROM raw_loans
WHERE loan_amnt IS NOT NULL
  AND loan_status IN ('Charged Off','Default','Late (31-120 days)','Late (16-30 days)','In Grace Period')
  AND date_diff('month', strptime(last_pymnt_d, '%b-%Y'), DATE '2019-03-01') <= 9
GROUP BY ALL ORDER BY 1, 2;

-- export: results/profile_08_numeric_ranges.csv
SELECT 'dti' AS col, min(try_cast(dti AS DOUBLE)) mn, quantile_cont(try_cast(dti AS DOUBLE),0.5) med, quantile_cont(try_cast(dti AS DOUBLE),0.99) p99, max(try_cast(dti AS DOUBLE)) mx FROM raw_loans WHERE loan_amnt IS NOT NULL
UNION ALL SELECT 'annual_inc', min(try_cast(annual_inc AS DOUBLE)), quantile_cont(try_cast(annual_inc AS DOUBLE),0.5), quantile_cont(try_cast(annual_inc AS DOUBLE),0.99), max(try_cast(annual_inc AS DOUBLE)) FROM raw_loans WHERE loan_amnt IS NOT NULL
UNION ALL SELECT 'revol_util', min(try_cast(revol_util AS DOUBLE)), quantile_cont(try_cast(revol_util AS DOUBLE),0.5), quantile_cont(try_cast(revol_util AS DOUBLE),0.99), max(try_cast(revol_util AS DOUBLE)) FROM raw_loans WHERE loan_amnt IS NOT NULL
UNION ALL SELECT 'int_rate', min(try_cast(int_rate AS DOUBLE)), quantile_cont(try_cast(int_rate AS DOUBLE),0.5), quantile_cont(try_cast(int_rate AS DOUBLE),0.99), max(try_cast(int_rate AS DOUBLE)) FROM raw_loans WHERE loan_amnt IS NOT NULL
UNION ALL SELECT 'fico_low', min(try_cast(fico_range_low AS DOUBLE)), quantile_cont(try_cast(fico_range_low AS DOUBLE),0.5), quantile_cont(try_cast(fico_range_low AS DOUBLE),0.99), max(try_cast(fico_range_low AS DOUBLE)) FROM raw_loans WHERE loan_amnt IS NOT NULL
UNION ALL SELECT 'funded_minus_loan_amnt', min(try_cast(funded_amnt AS DOUBLE)-try_cast(loan_amnt AS DOUBLE)), 0, 0, max(try_cast(funded_amnt AS DOUBLE)-try_cast(loan_amnt AS DOUBLE)) FROM raw_loans WHERE loan_amnt IS NOT NULL;

-- export: results/profile_09_purpose_and_odd_status.csv
SELECT 'purpose' AS col, purpose AS val, count(*) n FROM raw_loans WHERE loan_amnt IS NOT NULL GROUP BY 1,2
UNION ALL SELECT 'status', loan_status, count(*) FROM raw_loans WHERE loan_status ILIKE 'Does not%' GROUP BY 1,2
UNION ALL SELECT 'home_ownership', home_ownership, count(*) FROM raw_loans WHERE loan_amnt IS NOT NULL GROUP BY 1,2
UNION ALL SELECT 'states', count(DISTINCT addr_state)::VARCHAR, count(*) FROM raw_loans WHERE loan_amnt IS NOT NULL GROUP BY 1
ORDER BY 1, 3 DESC;
