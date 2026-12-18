"""Plot the packed-read Monte Carlo for 1..8 active rows (results/macro_512x32/mc_packed_read_s8.json):
worst deviation from the correct level, in half steps, per device spread, at the 1.55 % row-gain spread. 1.0 half step = the decision boundary; error counts per 2e6 reads are annotated.
   python -m scaleup.plot_mc_rows  -> figures/fig31_mc_rows_per_read.{png,pdf}"""
import json
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

ROOT = Path(__file__).resolve().parents[3]
d = json.load(open(ROOT / "studies/crossbar/results/macro_512x32/mc_packed_read_s8.json"))
GS = 0.0155
series = [(0.0453, "#0891B2", "o", "-", "σ$_{lnG}$ = 0.045 (program-verify)"),
          (0.066, "#7C3AED", "s", "--", "σ$_{lnG}$ = 0.066 (loose verify)"),
          (0.08, "#F97316", "^", ":", "σ$_{lnG}$ = 0.080 (stress)")]

plt.rcParams.update({"font.size": 9, "font.family": "DejaVu Sans"})
fig, ax = plt.subplots(figsize=(3.5, 3.1), dpi=300)
ax.fill_between([0.5, 5.5], 0.4, 1.0, color="#16A34A", alpha=0.15, lw=0)
ax.text(3.0, 0.43, "design: ≤ 5 rows per read", ha="center", va="bottom", fontsize=7.5, color="#16A34A", fontweight="bold")
ax.axhspan(1.0, 1.45, color="#DC2626", alpha=0.10, lw=0)
ax.axhline(1.0, color="#DC2626", lw=1.5)
ax.text(8.4, 1.40, "beyond the decision boundary", fontsize=7, color="#DC2626", fontweight="bold", va="top", ha="right")
for sg, col, mk, ls, lab in series:
    c = next(c for c in d["cases"] if abs(c["sigma_lnG"] - sg) < 1e-9 and abs(c["gain_spread"] - GS) < 1e-9)
    a = [r["a"] for r in c["by_a"]]; w = [r["worst_deviation_half_steps"] for r in c["by_a"]]
    ax.plot(a, w, ls=ls, color=col, lw=2, marker=mk, ms=6, mec="white", mew=1.0, label=lab, zorder=3)
    for r in c["by_a"]:
        if r["errors"]:
            ax.annotate(str(r["errors"]), (r["a"], r["worst_deviation_half_steps"]), textcoords="offset points", xytext=(0, 6),
                        ha="center", fontsize=6.5, color=col, fontweight="bold")
ax.set_xlim(0.5, 8.5); ax.set_ylim(0.4, 1.45); ax.set_xticks(range(1, 9))
ax.set_xlabel("Active rows in one read"); ax.set_ylabel("Worst deviation (half steps)")
ax.grid(True, linestyle="--", alpha=0.4); ax.set_axisbelow(True)
for s in ("top", "right"): ax.spines[s].set_visible(False)
ax.legend(fontsize=6.8, loc="lower center", bbox_to_anchor=(0.45, 1.0), frameon=False, ncol=1)
fig.tight_layout()
out = ROOT / "figures/fig31_mc_rows_per_read"
fig.savefig(f"{out}.png"); fig.savefig(f"{out}.pdf")
print(out)
