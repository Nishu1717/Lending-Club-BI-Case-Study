#!/usr/bin/env bash
# Rebuild everything from the raw Kaggle file:
#   data/raw/accepted_2007_to_2018Q4.csv  ->  DuckDB  ->  results/*.csv, marts/*.csv, dashboard/*.twb
set -euo pipefail
cd "$(dirname "$0")"
for f in sql/01_load_raw.sql sql/01b_profile.sql sql/01c_profile_timing.sql sql/02_clean_model.sql \
         sql/03_analysis_portfolio_vintage.sql sql/04_analysis_drivers.sql sql/05_analysis_economics.sql \
         sql/06_policy_simulation.sql sql/07_recommendations.sql sql/08_dashboard_marts.sql; do
  echo "== $f"; python3 scripts/run_sql.py "$f" > /dev/null
done
[ "${SKIP_TWB:-0}" = 1 ] || python3 scripts/build_tableau_workbook.py
python3 scripts/make_charts.py
echo "done"
