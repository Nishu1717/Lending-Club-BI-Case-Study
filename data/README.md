# Dataset Information

The dataset used in this project (`accepted_2007_to_2018Q4.csv`) is the public **Lending Club accepted-loans** file on Kaggle.
At 1.6 GB it is not stored in this repository, but it is required to rebuild the analysis.

## Source
- **Name**: Lending Club Loan Data (2007–2018Q4)
- **Source**: [Kaggle - Lending Club (wordsforthewise)](https://www.kaggle.com/datasets/wordsforthewise/lending-club)
- **Column definitions**: `LCDataDictionary.xlsx` (included with the Kaggle download)

## File Structure
- `accepted_2007_to_2018Q4.csv`: 2,260,701 rows × 151 columns, one row per approved loan (33 are blank summary rows)
- The rejected-applications file in the same download is **not** used

## Setup
1. Download the dataset from Kaggle (website, or `kaggle datasets download -d wordsforthewise/lending-club`).
2. Unzip it and place `accepted_2007_to_2018Q4.csv` in `data/raw/`.
3. Open `notebooks/Lending_Club_BI_Analysis.ipynb` and run all cells.

## What's committed instead
- `sql/` + `notebooks/`: the SQL and the notebook that runs it, with all query outputs saved
- `tableau_data/`: the pre-aggregated tables exported for the Tableau dashboard (they reconcile exactly to the 2,260,668 cleaned loans)
