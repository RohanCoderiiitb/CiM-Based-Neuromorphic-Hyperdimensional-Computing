"""Ablation of the packed-row read: fixed groups of g adjacent rows vs packed reads of up to S active rows, on the same footing.

Same operating point and per-read energy function as `packed_reads.py` (3.5 kohm, window cap 1 ns, 40 shared channels); only the read population differs:
  fixed g    one read per (count bit-plane, group of g adjacent rows) with at least one active row
  packed S   up to S active rows of one bit-plane per read, within each 128-row quarter (plane_seq)
Full inferences (all 100 timesteps), golden count vectors: DVS-Gesture (r1 seed 0, 240 rows), N-MNIST (all rows).
   python -m scaleup.read_ablation      -> results/macro_512x32/read_ablation.json"""
from __future__ import annotations

import paths as RP

import json

import numpy as np

from scaleup import op_sweep_report as R
from scaleup import packed_reads as PR
from sense import energy_1f as E1
from sense import energy_opt as EO


def fixed_population(g: int, datasets=("dvs", "nm"), w_count: int = 11) -> dict:
    """reads per inference and the histogram of active rows per read for fixed groups of g adjacent rows."""
    from tb.common import hdc_golden as H
    import nm_power as NP
    load = {"dvs": lambda: H.load_model("r1", 0, "dvsgesture"), "nm": NP.nm_model}
    out = {}
    for ds in datasets:
        C = load[ds]()["counts"].astype(np.int64)
        hist = np.zeros(g + 1)
        for b in range(w_count):
            act = ((C >> b) & 1).reshape(C.shape[0], C.shape[1], 512 // g, g).sum(axis=3)
            hist += np.bincount(act.ravel(), minlength=g + 1)[: g + 1]
        hist[0] = 0
        hist /= C.shape[0]
        a = np.arange(g + 1)
        out[ds] = dict(reads=float(hist.sum()), mean_active=float((hist * a).sum() / hist.sum()),
                       n_cmp=float((hist[1:] * np.ceil(np.log2(a[1:] + 1))).sum() / hist[1:].sum()), hist=hist.tolist())
    return out


def main() -> None:
    sw = json.loads((RP.MACRO / "operating_point_sweep.json").read_text())["points"]
    sw.update(json.loads((RP.MACRO / "operating_point_sweep_fine.json").read_text())["points"])
    ns = json.loads((R.SYNTH / "results" / "neurosim_sweep.json").read_text())
    key = "3500.0"
    pt, ref = sw[key], sw["541.8"]
    opt = EO.compute(EO.READS)
    f = [p["variance_relaxation"] for p in opt["planes"]]
    base = E1.energy(0.5, 1e-9, R.TAIL, 4)
    cases = {"fixed_g4": (fixed_population(4), 4), "packed_s4": (PR.packed_population(4), 4), "packed_s5": (PR.packed_population(5), 5)}
    out = {}
    for name, (pops, s) in cases.items():
        out[name] = {}
        for ds, pop in pops.items():
            e = PR.per_read(pt, ref, f, opt["ramp_ratio"], 1.0, base, pop, s, 64.19035, ns, key)["pJ_per_read"]["total"]
            out[name][ds] = dict(reads=pop["reads"], mean_active=pop["mean_active"], pJ_per_read=e, crossbar_uJ=e * pop["reads"] * 1e-6)
    for ds in ("dvs", "nm"):
        b = out["fixed_g4"][ds]
        for name in out:
            r = out[name][ds]
            print(f"{ds:3s} {name:9s} reads {r['reads']:9.1f} (x{b['reads'] / r['reads']:.2f})  mean active {r['mean_active']:.2f}  "
                  f"pJ/read {r['pJ_per_read']:6.2f}  crossbar {r['crossbar_uJ']:.4f} uJ (x{b['crossbar_uJ'] / r['crossbar_uJ']:.2f})")
    (RP.MACRO / "read_ablation.json").write_text(json.dumps(out, indent=1, default=float))


if __name__ == "__main__":
    main()
