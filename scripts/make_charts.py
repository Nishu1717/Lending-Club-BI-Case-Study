"""Render the README charts in visualizations/ from the saved query results in results/.
Usage: python3 scripts/make_charts.py"""
import pathlib
import pandas as pd
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

ROOT = pathlib.Path(__file__).resolve().parent.parent
RES, OUT = ROOT / "results", ROOT / "visualizations"
OUT.mkdir(exist_ok=True)

BLUE, ORANGE = "#257de0", "#f47230"          # categorical slots 1 and 2
INK, MUTED, GRID = "#191919", "#666666", "#e6e6e6"
plt.rcParams.update({
    "font.family": ["Inter", "DejaVu Sans"], "font.size": 11, "text.color": INK,
    "axes.edgecolor": GRID, "axes.labelcolor": MUTED, "xtick.color": MUTED, "ytick.color": MUTED,
    "axes.spines.top": False, "axes.spines.right": False, "axes.grid": True, "grid.color": GRID,
    "grid.linewidth": 0.8, "axes.axisbelow": True, "figure.dpi": 150, "savefig.bbox": "tight",
})

def title(ax, main, sub):
    ax.set_title(main, loc="left", fontsize=14, fontweight="bold", color=INK, pad=24)
    ax.text(0, 1.02, sub, transform=ax.transAxes, fontsize=10, color=MUTED)

# 1. Bad rate at 12 months by issue quarter (same age = fair comparison)
q4 = pd.read_csv(RES / "q04_bad_rate_at_fixed_age_by_quarter.csv").dropna(subset=["bad_pct_12m"])
fig, ax = plt.subplots(figsize=(11, 4.6))
peak = q4["bad_pct_12m"].idxmax()
colors = [ORANGE if i == peak else BLUE for i in q4.index]
ax.bar(q4["year_quarter"], q4["bad_pct_12m"], color=colors, width=0.72, edgecolor="white", linewidth=1)
ax.annotate(f"{q4.loc[peak, 'year_quarter']}: {q4.loc[peak, 'bad_pct_12m']:.2f}%",
            (peak, q4.loc[peak, "bad_pct_12m"]), xytext=(0, 6), textcoords="offset points",
            ha="center", fontsize=10, color=INK, fontweight="bold")
i13 = q4.index[q4["year_quarter"] == "2013Q4"][0]
ax.annotate(f"2013Q4: {q4.loc[i13, 'bad_pct_12m']:.2f}%", (i13, q4.loc[i13, "bad_pct_12m"]),
            xytext=(0, 34), textcoords="offset points", ha="center", fontsize=10, color=INK,
            arrowprops=dict(arrowstyle="-", color=MUTED, lw=0.8))
ax.set_ylabel("% of loans bad within 12 months")
ax.yaxis.set_major_formatter(matplotlib.ticker.FuncFormatter(lambda v, _: f"{v:.0f}%"))
ax.grid(axis="x", visible=False)
plt.setp(ax.get_xticklabels(), rotation=90, fontsize=8)
title(ax, "Recent vintages went bad faster at the same age",
      "Share of each issue quarter's loans charged off within 12 months (2010Q1-2017Q3; later quarters not yet observable)")
fig.savefig(OUT / "01_bad_rate_12m_by_vintage.png"); plt.close(fig)

# 2. 18-month bad rate by grade, 2013 vs 2016
q5 = pd.read_csv(RES / "q05_decomposition_by_grade.csv")
g = q5[q5["grade"] != "TOTAL"].reset_index(drop=True)
tot = q5[q5["grade"] == "TOTAL"].iloc[0]
fig, ax = plt.subplots(figsize=(10, 4.8))
x = range(len(g)); w = 0.38
b1 = ax.bar([i - w/2 - 0.01 for i in x], g["bad18_2013_pct"], w, color=BLUE, label="2013 loans", edgecolor="white")
b2 = ax.bar([i + w/2 + 0.01 for i in x], g["bad18_2016_pct"], w, color=ORANGE, label="2016 loans", edgecolor="white")
for bars in (b1, b2):
    for b in bars:
        ax.text(b.get_x() + b.get_width()/2, b.get_height() + 0.4, f"{b.get_height():.1f}", ha="center", fontsize=9, color=INK)
ax.set_xticks(list(x)); ax.set_xticklabels([f"Grade {v}" for v in g["grade"]])
ax.set_ylabel("% bad within 18 months")
ax.yaxis.set_major_formatter(matplotlib.ticker.FuncFormatter(lambda v, _: f"{v:.0f}%"))
ax.grid(axis="x", visible=False)
ax.legend(frameon=False, loc="upper left")
title(ax, "Every grade got riskier; the grade mix did not",
      f"Portfolio {tot['bad18_2013_pct']:.2f}% -> {tot['bad18_2016_pct']:.2f}%: within-grade effect +{tot['rate_effect_pp']:.2f} pts, "
      f"mix effect {tot['mix_effect_pp']:.2f} pts")
fig.savefig(OUT / "02_bad_rate_by_grade_2013_vs_2016.png"); plt.close(fig)

# 3. Policy back-test, 2016 vintage: losses avoided vs interest given up
q12 = pd.read_csv(RES / "q12_policy_simulation.csv")
q12 = q12[q12["lens"] == "B_2016_vintage"]
names = {"r1_dti30_grades_c_g": "Decline DTI 30%+ (grades C-G)", "r2_dti30_all": "Decline DTI 30%+ (all grades)",
         "r3_fico680_grades_d_g": "Decline FICO <680 (grades D-G)", "r4_no60m_grades_e_g": "No 60-month loans (grades E-G)",
         "r5_no_grades_f_g": "Stop grades F-G", "r6_dti35_all": "Decline DTI 35%+ (all grades)",
         "r7_combo_r1_r3": "DTI 30%+ (C-G) or FICO <680 (D-G)"}
rows = [(names[r.rule], r.losses_avoided_musd, r.interest_forgone_musd) for r in q12.itertuples()]
pk = pd.read_csv(RES / "q12b_pocket_rule_backtest.csv")
pk = pk[(pk["lens"].str.startswith("B")) & (pk["group_"] == "declined by rule")].iloc[0]
rows.append(("Recommended: decline E-G if FICO <680 and DTI 20%+", pk["net_loss_musd"], pk["interest_musd"]))
df = pd.DataFrame(rows, columns=["rule", "loss", "interest"]); df["net"] = df["loss"] - df["interest"]
df = df.sort_values("net").reset_index(drop=True)
fig, ax = plt.subplots(figsize=(11, 5.2))
y = range(len(df)); h = 0.38
ax.barh([i + h/2 + 0.01 for i in y], df["loss"], h, color=BLUE, label="Credit losses avoided", edgecolor="white")
ax.barh([i - h/2 - 0.01 for i in y], df["interest"], h, color=ORANGE, label="Interest income given up", edgecolor="white")
for i, r in df.iterrows():
    ax.text(max(r["loss"], r["interest"]) + 4, i, f"net {r['net']:+.1f}M", va="center", fontsize=9, color=INK)
ax.set_yticks(list(y)); ax.set_yticklabels(df["rule"], fontsize=10)
ax.set_xlabel("$ millions, 2016 vintage, cash realised through Mar-2019")
ax.grid(axis="y", visible=False)
ax.set_xlim(0, df[["loss", "interest"]].max().max() * 1.18)
ax.legend(frameon=False, loc="upper right")
title(ax, "Blanket declines give up more interest than they save",
      "Back-test of lending-rule changes on real outcomes; net = losses avoided - interest given up")
fig.savefig(OUT / "03_policy_backtest_2016.png"); plt.close(fig)

# 4. DTI drift: share of new loans with DTI >= 30%
q16 = pd.read_csv(RES / "q16_dti_drift_by_year.csv")
fig, ax = plt.subplots(figsize=(9, 4.2))
ax.plot(q16["issue_year"], q16["pct_dti_30plus"], color=BLUE, linewidth=2, marker="o", markersize=7)
for r in q16.itertuples():
    ax.annotate(f"{r.pct_dti_30plus:.1f}%", (r.issue_year, r.pct_dti_30plus), xytext=(0, 9),
                textcoords="offset points", ha="center", fontsize=9, color=INK)
ax.set_ylim(0, q16["pct_dti_30plus"].max() * 1.3)
ax.set_ylabel("% of new loans with DTI 30%+")
ax.yaxis.set_major_formatter(matplotlib.ticker.FuncFormatter(lambda v, _: f"{v:.0f}%"))
ax.grid(axis="x", visible=False)
title(ax, "High-DTI lending more than doubled",
      "Share of each year's new loans with debt-to-income of 30% or more")
fig.savefig(OUT / "04_dti_30plus_share_by_year.png"); plt.close(fig)
print("charts written to", OUT)
