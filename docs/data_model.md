# Data model

Source: Kaggle "Lending Club" (wordsforthewise), file `accepted_2007_to_2018Q4.csv`
(2,260,701 rows x 151 columns). 33 blank summary rows are dropped, leaving
**2,260,668 loans** issued Jun-2007 to Dec-2018 ($34.0B funded). 48 of the 151 columns are used.

Built in DuckDB by `sql/01_load_and_profile.sql` and `sql/02_clean_and_model.sql` (run from the notebook).

```mermaid
erDiagram
    fact_loan }o--|| dim_month       : issue_month
    fact_loan }o--|| dim_grade       : sub_grade
    fact_loan }o--|| dim_purpose     : purpose
    fact_loan }o--|| dim_geography   : addr_state
    fact_loan }o--|| dim_term        : term_months
    fact_loan }o--|| dim_income_band : income_band_id
    fact_loan }o--|| dim_dti_band    : dti_band_id
    fact_loan }o--|| dim_fico_band   : fico_band_id

    fact_loan {
        bigint loan_id PK
        date issue_month FK
        int term_months FK
        varchar sub_grade FK
        varchar purpose FK
        varchar addr_state FK
        int income_band_id FK
        int dti_band_id FK
        int fico_band_id FK
        double funded_amnt
        double int_rate_pct
        varchar outcome
        bool is_bad
        bool is_bad_broad
        bool is_matured
        int stop_pay_age_months
        double total_rec_int
        double recoveries
        double net_credit_loss
    }
    dim_month { date month_start PK
                int year
                int quarter
                varchar year_quarter }
    dim_grade { varchar sub_grade PK
                varchar grade
                int grade_rank
                int sub_grade_rank }
    dim_purpose { varchar purpose PK
                  varchar purpose_label }
    dim_geography { varchar addr_state PK
                    varchar state_name
                    varchar census_region }
    dim_term { int term_months PK
               varchar term_label }
    dim_income_band { int income_band_id PK
                      varchar income_band }
    dim_dti_band { int dti_band_id PK
                   varchar dti_band }
    dim_fico_band { int fico_band_id PK
                    varchar fico_band }
```

## Cleaning rules
| Issue found in profiling | Rule |
|---|---|
| 33 blank summary rows | dropped (`loan_amnt IS NULL`) |
| "Does not meet the credit policy. Status: ..." (2,749 loans, 2007-2010) | prefix stripped into `loan_status`; flag kept in `meets_credit_policy` |
| `Default` status (40 loans) | grouped with Charged Off |
| `dti` = -1 or 999 (placeholders) | set to NULL -> band "Unknown" (1,848 loans incl. missing) |
| `annual_inc` missing (4 loans) | band "Unknown" |
| `home_ownership` ANY / OTHER / NONE (1,232 loans) | grouped as OTHER |
| dates stored as text (`Dec-2015`) | parsed to first-of-month dates |
| `term` stored as " 36 months" | integer months |

## Key dates
* **Snapshot (as-of) month: 2019-03-01**, the latest `last_pymnt_d` in the file.
* **Event-observation cutoff: 2018-10-01.** Loans 31-120 days late have last payments
  0-4 months before the snapshot, while charge-offs mostly appear 5+ months after
  the last payment (Phase 1, `profile_07` query). A loan that stopped paying after
  Oct-2018 may not have been charged off yet, so vintage curves only count
  stopped-payment events up to this cutoff.

## KPI definitions
| KPI | Definition |
|---|---|
| Bad loan | `loan_status` in (Charged Off, Default) |
| Broad bad | Bad + Late (31-120 days) |
| Stop-pay age | months from issue to last payment (issue month if no payment) for bad loans; proxy for when the default happened, since the file has no charge-off date |
| Vintage bad rate @ N months | bad loans of an issue quarter whose stop-pay age <= N, / all loans in that quarter. Shown only when quarter start + N months <= 2018-10 |
| Lifetime bad rate | bad / all loans, **matured cohorts only** (scheduled end <= 2018-10) |
| Current loans | never counted as good or bad; they stay in the denominator only up to the age they have reached |
| Loan volume | count and sum of `funded_amnt` |
| Interest income | sum of `total_rec_int` (cash received) |
| Net credit loss | bad loans: `funded_amnt - total_rec_prncp - recoveries` |
| Risk-adjusted yield | (interest + late fees + recoveries - principal loss) / funded amount |
