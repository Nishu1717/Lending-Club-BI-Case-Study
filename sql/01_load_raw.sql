-- 01_load_raw.sql
-- Load the Kaggle Lending Club file (accepted_2007_to_2018Q4.csv) into DuckDB.
-- Everything is read as text first so no row is lost to type-inference errors;
-- typing and cleaning happen in 02_clean_model.sql. We keep the 48 columns the
-- analysis uses (of 151).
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
FROM read_csv('data/raw/accepted_2007_to_2018Q4.csv', header=true, all_varchar=true,
              sample_size=-1);
