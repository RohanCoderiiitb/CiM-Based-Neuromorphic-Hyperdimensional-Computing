"""Class-hypervector CiM array of the LARGE chip (the small chip's spike-gated class array, scaled up): area and energy per read on the SAME footing as the SNN crossbar
(packed_reads.per_read: 3.5 kohm point, per-plane cheapest (vb, T), window cap 1 ns, comparators after S2, decoupling ~ rows x columns sensed at once).

Mapping (unfactorized class store, 24 classes x 100 timesteps x 40 neurons = 96,000 bits):
  row    = 40 * (t mod 12) + j      (480 of 512 rows used)       column block = t div 12  (9 blocks; the last holds timesteps 96..99)
  a read drives up to S = 5 rows of the SPIKING neurons of timestep t (packed, as the SNN crossbar) and senses the 24 class columns of block t div 12 on 24 channels in one pass:
  q_i = popcount(rows & C_i,t), 0..5. The digital side adds the reads up (m_i) and forms agree_i = 40 - |S| - ||C_i,t||_1 + 2 m_i (bias table, one 128 x 144 b SRAM).
  NeuroSim geometry: 512 rows x 432 physical columns (216 logical, 2T2R differential), column mux 18, 6 levels.
Read population: the golden spike rasters of ASL-DVS (unfactorized seeds 0..2, all 2,000 test rows): reads per inference and the histogram of active rows per read.
   python -m scaleup.class_array_large      -> results/macro_512x32/class_array_large.json
Two areas: standalone (own front end and decoupling) and shared (CLASS_PACKED: the SNN crossbar's channels and decoupling; the large chip's design point)."""
from __future__ import annotations

import paths as RP

import argparse
import json
import subprocess
from math import ceil, log2
from pathlib import Path

import numpy as np

from scaleup import op_sweep as S
from scaleup import op_sweep_report as R
from scaleup import packed_reads as PR
from sense import energy_1f as E1
from sense import energy_opt as EO

REPO = Path(__file__).resolve().parents[3]
VEC = REPO / "design" / "reference_model" / "tb" / "vectors" / "asldvs"
NS_BIN = Path.home() / ".cache" / "cim_neurohdc" / "neurosim" / "build" / "ns_driver_sw_3500"
N_CLS, N_SPK, T, TS_PER_BLOCK = 24, 40, 100, 12
N_BLOCKS = ceil(T / TS_PER_BLOCK)
COLS_TOTAL = N_CLS * N_BLOCKS          # 216 logical columns
COLS_SENSED = N_CLS                    # one block per read
N_CH = N_CLS                           # one channel per sensed column: one pass
SPK_FILE = "unf_seed%d.npz"
OUT_NAME = "class_array_large.json"


def set_chip(chip: str, dataset: str) -> None:
    """--chip small: the small chip's full class store (10 classes x 100 timesteps x 20 neurons = 20,000 bits): row = 20 * (t mod 25) + j (500 of 512 rows),
    4 column blocks of 10 class columns (40 logical columns), 10 channels; the read population from the unfactorized models' rasters of `dataset`."""
    global VEC, N_CLS, N_SPK, TS_PER_BLOCK, N_BLOCKS, COLS_TOTAL, COLS_SENSED, N_CH, SPK_FILE, OUT_NAME
    if chip == "large":
        return
    VEC = REPO / "design" / "reference_model" / "tb" / "vectors" / dataset
    N_CLS, N_SPK, TS_PER_BLOCK = 10, 20, 25
    N_BLOCKS = ceil(T / TS_PER_BLOCK)
    COLS_TOTAL, COLS_SENSED, N_CH = N_CLS * N_BLOCKS, N_CLS, N_CLS
    SPK_FILE = "seed%d.npz"
    OUT_NAME = f"class_array_small_{dataset}.json"


def population(s_rows: int, seeds=(0, 1, 2)) -> dict:
    hist = np.zeros(s_rows + 1)
    n = 0
    for s in seeds:
        S_ = np.load(VEC / (SPK_FILE % s))["spikes"].astype(np.int64)            # [rows, T, N_SPK]
        k = S_.sum(axis=2).ravel()
        for a in range(1, N_SPK + 1):
            c = int((k == a).sum())
            if c:
                hist[s_rows] += c * (a // s_rows)
                if a % s_rows:
                    hist[a % s_rows] += c
        n += S_.shape[0]
    hist /= n
    a = np.arange(s_rows + 1)
    return dict(reads=float(hist.sum()), mean_active=float((hist * a).sum() / hist.sum()), n_cmp=float((hist[1:] * np.ceil(np.log2(a[1:] + 1))).sum() / hist[1:].sum()), hist=hist.tolist(),
                reads_per_timestep=float(hist.sum() / T))


def neurosim(rows: int, phys_cols: int, s_rows: int, mux: int, levels: int) -> dict:
    c = S.cell_for(3500.0)
    r = subprocess.run([str(NS_BIN), str(rows), str(phys_cols), str(s_rows), "45", "1.0", "3500", "218586", str(c["r_tx"]), str(mux), str(levels)], capture_output=True, text=True, check=True)
    d = {"raw": r.stdout}
    for line in r.stdout.splitlines():
        p = line.split()
        if p[0] == "area_array_um2":
            d["area_array_um2"] = float(p[1])
        elif p[0] == "area_ADC_um2":
            d["area_other_um2"] = float(p[p.index("area_other_um2") + 1])
        elif p[0] == "leakage_uW":
            d["leakage_uW"] = float(p[1])
    return d


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--rows", type=int, default=5)
    ap.add_argument("--tcap", type=float, default=1.0)
    ap.add_argument("--chip", choices=["large", "small"], default="large")
    ap.add_argument("--dataset", default="dvsgesture", help="--chip small: dvsgesture (seeds 0-2) or nmnist (seed 0)")
    a = ap.parse_args()
    set_chip(a.chip, a.dataset)
    sw = json.loads((RP.MACRO / "operating_point_sweep.json").read_text())["points"]
    sw.update(json.loads((RP.MACRO / "operating_point_sweep_fine.json").read_text())["points"])
    ns_sweep = json.loads((R.SYNTH / "results" / "neurosim_sweep.json").read_text())
    key = "3500.0"
    pt, ref = sw[key], sw["541.8"]
    opt = EO.compute(EO.READS)
    f = [p["variance_relaxation"] for p in opt["planes"]]
    base = E1.energy(0.5, 1e-9, R.TAIL, 4)
    pop = population(a.rows, seeds=(0,) if a.dataset == "nmnist" and a.chip == "small" else (0, 1, 2))
    # energy per read: the per-column and per-channel terms for the 24 sensed columns on 24 channels (n_neur = 3: 8 columns per "neuron" in per_read's bookkeeping);
    # the word line spans all 216 columns (9 blocks): word-line and array energy scaled to the full row length (conservative: unselected blocks conduct too)
    pr = PR.per_read(pt, ref, f, opt["ramp_ratio"], a.tcap, base, pop, a.rows, 64.19035, ns_sweep, key, n_neur=COLS_SENSED // 8, n_ch=N_CH)
    e = dict(pr["pJ_per_read"])
    wide = COLS_TOTAL / COLS_SENSED
    e["wordline"] *= wide
    e["array"] *= wide
    e["total"] = e["sense"] + e["array"] + e["wordline"] + e["comparators"]
    # area: NeuroSim array + row / column circuitry of the class geometry, the shared front end for 24 channels and 216 column trims + muxes, decoupling for 5 rows x 24 columns,
    # x 1.2 (the SNN macro's placement factor)
    ns = neurosim(512, 2 * COLS_TOTAL, a.rows, 2 * N_BLOCKS, a.rows + 1)
    pc_ = R.FE["per_col"]
    dac_f = 2 ** (sum(pr["dac_bits"]) / 8 - 10)
    fe = (N_CH * (pc_["channel"] + pc_["int_caps"] + pc_["decision"] + pc_["thr_cap"] * dac_f) + COLS_TOTAL * (pc_["trims"] + R.MUX_UM2_PER_COL) + R.FE["ladder_gain_um2"]
          + R.FE["calibration_um2"] + R.FE["straps_um2"]) * 1e-6
    lv = pt["levels"]
    decap = R.DECAP_1NF_MM2 * (lv["i_lrs_branch_uA"] * a.rows) / (64.19035 * 4) * (N_CH / 40) * (max(pr["T_ns"]) + 0.3) / 1.3
    macro = 1.2 * (ns["area_array_um2"] * 1e-6 + ns["area_other_um2"] * 1e-6 + fe + decap)
    # SHARED (hdc_pkg CLASS_PACKED, as the small chip's class array): the reads go through the SNN crossbar's sense channels and decoupling, so the class array keeps only its cells,
    # its NeuroSim row / column circuitry and the per-column trims and analog mux (216 columns); no channels, ladder, calibration or decoupling of its own
    cols_fe = COLS_TOTAL * (pc_["trims"] + R.MUX_UM2_PER_COL) * 1e-6
    macro_shared = 1.2 * (ns["area_array_um2"] * 1e-6 + ns["area_other_um2"] * 1e-6 + cols_fe)
    uJ = e["total"] * pop["reads"] * 1e-6
    out = dict(mapping=dict(rows_used=N_SPK * TS_PER_BLOCK, rows=512, ts_per_block=TS_PER_BLOCK, blocks=N_BLOCKS, cols_logical=COLS_TOTAL, cols_sensed=COLS_SENSED, channels=N_CH, s_rows=a.rows),
               population=pop, pJ_per_read=e, class_uJ_per_inference=uJ, T_ns=pr["T_ns"], dac_bits=pr["dac_bits"],
               area=dict(neurosim_array_mm2=ns["area_array_um2"] * 1e-6, neurosim_other_mm2=ns["area_other_um2"] * 1e-6, front_end_mm2=fe, decap_mm2=decap, macro_mm2=macro,
                         shared_column_parts_mm2=cols_fe, macro_shared_mm2=macro_shared),
               neurosim_leakage_uW_not_used=ns["leakage_uW"], neurosim_raw=ns["raw"])
    (RP.MACRO / OUT_NAME).write_text(json.dumps(out, indent=1, default=float))
    print(f"reads/inference {pop['reads']:.1f} ({pop['reads_per_timestep']:.2f}/timestep, mean active {pop['mean_active']:.2f}, n_cmp {pop['n_cmp']:.2f})")
    print(f"pJ/read {e['total']:.2f} (sense {e['sense']:.2f} array {e['array']:.2f} wl {e['wordline']:.2f} cmp {e['comparators']:.2f}) -> {uJ:.4f} uJ/inference")
    print(f"macro {macro:.4f} mm2 = 1.2 x (array {ns['area_array_um2'] * 1e-6:.4f} + other {ns['area_other_um2'] * 1e-6:.4f} + front end {fe:.4f} + decap {decap:.4f})")
    print(f"shared (CLASS_PACKED) {macro_shared:.4f} mm2 = 1.2 x (array + other + column trims / mux {cols_fe:.4f})")


if __name__ == "__main__":
    main()
