# CiM-NeuroHDC: Implementation

This is the implementation of the final design: the RTL, how it is verified, the physical-design and power flows, and how to reproduce every reported number. The architecture is described in [`reports/architecture.md`](reports/architecture.md), and the results in [`reports/ppa_results.md`](reports/ppa_results.md). The original phase plan this project followed is archived in [`reports/archive/implementation_plan_original.md`](reports/archive/implementation_plan_original.md).

All commands run from the repository root unless a `cd` is shown.

## 1. Repository layout

| Path | Contents |
|---|---|
| `design/rtl/rtl/` | the RTL, the single source for both chips |
| `design/rtl_large/rtl/` | the large chip's RTL, **generated** from `design/rtl/rtl/` (never edit) |
| `design/rtl/tb/` | testbenches: SystemVerilog regression benches (`sv/`), cocotb unit tests (`cocotb/`), golden-model access (`common/`) |
| `design/rtl/scripts/` | regression runners, the large-RTL generator, lint and report scripts |
| `design/rtl/synth/opt/` | the open-source physical-design and power flow (Yosys, OpenROAD, OpenSTA) |
| `design/rtl/synth/constraints/` | the SDC (100 MHz) |
| `design/rtl/results/hdc/` | regression results (per-sample JSON) |
| `design/reference_model/` | the fixed-point golden model, trained checkpoints and exported test vectors |
| `studies/crossbar/` | the analog work: device, array, sense front-end, energy and area models, Monte Carlo |
| `studies/algorithm/` | training (NeuroHDC reimplementation, factorized class hypervectors, more datasets) |
| `45_nm_PDK/` | the 45 nm standard-cell libraries and LEF |
| `datasets/` | event datasets and binned caches (not in git) |

## 2. RTL

### 2.1 Modules (`design/rtl/rtl/`)

| File | Block |
|---|---|
| `pkg/cim_neurohdc_pkg.sv` | SNN parameters (widths, structure, crossbar organisation, config map, large-chip switches) |
| `pkg/hdc_pkg.sv` | HDC parameters (classes, hypervector widths, class-image port, class-array packing) |
| `phase1_snn/addr_gen.sv` | AER word → 9-bit input address (reciprocal-multiply sum-pooling) |
| `phase1_snn/event_ctr.sv` | equal-event-count timestep boundaries |
| `phase1_snn/count_mem.sv` | lane-private ping-pong event counters, dirty flags, scan read and clear |
| `phase1_snn/count_sram.sv` | count-SRAM bank model (blackbox in synthesis) |
| `phase1_snn/plane_seq.sv` | packed-row scan sequencer (fetch, extract, pack, issue, flush) |
| `phase1_snn/cim_macro.sv` | behavioural crossbar model: exact match counts (blackbox in synthesis) |
| `phase1_snn/weight_load.sv` | weight-image shift-in |
| `phase1_snn/shift_accum.sv` | match counts → signed per-neuron contribution |
| `phase1_snn/if_neuron_array.sv` | integrate-and-fire neurons |
| `phase1_snn/spike_reg.sv` | spike vector with valid strobe |
| `phase1_snn/snn_ctrl.sv` | control FSM: concurrent ingest and scan, handoff, clock enables |
| `phase1_snn/snn_top.sv` | SNN top: configuration registers, lanes, block wiring |
| `phase1_snn/popcount.sv` | tree popcount |
| `phase2_hdc/hdc_query.sv` | HDC query: packed class reads, scoring, top-2 |
| `phase2_hdc/hdc_class_array.sv` | class-array model (blackbox in synthesis) |
| `phase2_hdc/hdc_score.sv` | agree-count datapaths |
| `phase2_hdc/bias_sram.sv`, `sign_sram.sv` | bias-table SRAM model (both chips); sign-table model (factorized build only) |
| `phase2_hdc/top2_tree.sv` | leader / runner-up tournament |
| `phase3_top/cim_neurohdc_top.sv` | chip top |
| `phase4_exit/exit_ctrl.sv` | prediction register (the margin exit is not built in the final builds) |
| `common/clk_gate.sv`, `clk_gate_tree.sv` | clock gating |

### 2.2 Builds

| Chip | RTL tree | Build | Meaning |
|---|---|---|---|
| Small | `design/rtl` | `both_off` | full class store, early exit not built |
| Large | `design/rtl_large` | `both_off` | full (unfactorized) class store, early exit not built |

`CLASS_PACKED = 1` (packed in-memory class reads) and `AGREE_PIPE = 1` are on for both chips. To regenerate the large chip's RTL:

```
venv/bin/python design/rtl/scripts/make_large_rtl.py
```

It copies `design/rtl/rtl` and overrides the package parameters:
- **SNN:** `N_NEURONS=40`, `W_COUNT=12`, `N_PARALLEL_COLS_DEFAULT=80`, `GEO2_W/H=240/180`, `W_AER=17`, `COORD_MUL_NMNIST=68`, `AER_SHIFT_NMNIST=8`, plus the timing switches `LOCAL_QUERY_BUSY`, `EXIT_CLK_FREE`, `FAST_SCAN_ADD`, `SA_PIPE` (all 1).
- **HDC:** `N_CLASSES_DEFAULT=24`, `N_SPK=40`, `CFG_THETA=64`, `AGREE_PIPE=1` (also the default), `TOP2_QUARTERS=1`, `CM_PIPE=1`.

Every override line carries a `/* LARGE override */` marker.

## 3. Verification

### 3.1 Golden model

`design/reference_model/model/fixedpoint/` holds the integer reference: `int_model.py` (SNN) and `hdc_query.py` (HDC, both class-store mappings). It is bit-exact against the trained float model. The testbenches import it through `design/rtl/tb/common/hdc_golden.py` and never re-implement it. Test vectors and model images are in `design/reference_model/tb/vectors/`.

### 3.2 Regressions (bit-exact, every timestep)

Each sample's spike raster, prediction and cycle count are compared with the golden model.

```
cd design/rtl
# small chip (full class store): DVS-Gesture, 3 seeds x 240 samples
for s in 0 1 2; do ../../venv/bin/python scripts/run_hdc_regression.py --model base --dataset dvsgesture --seed $s --factorized 0 \
    --early-exit 0 --exit-en 0 --theta 4095 --cols 40 --sim verilator --tag w24_dvs_s$s; done
# small chip (full class store): N-MNIST, 1,000 samples
../../venv/bin/python scripts/run_hdc_regression.py --model base --dataset nmnist --seed 0 --factorized 0 \
    --early-exit 0 --exit-en 0 --theta 4095 --cols 40 --sim verilator --tag w24_nm
# large chip: ASL-DVS, 3 seeds x 2,000 samples
export CIM_RTL_ROOT=$PWD/../rtl_large
for s in 0 1 2; do ../../venv/bin/python scripts/run_hdc_regression.py --model unf --dataset asldvs --seed $s --factorized 0 \
    --early-exit 0 --exit-en 0 --theta 4095 --cols 80 --sim verilator --tag T_asl_s$s; done
```

The results are in `design/rtl/results/hdc/<tag>.json`: accuracy, mismatches, and per-sample cycles, events, reads and raster hash. The final tags are `w24_*` (small chip) and `T_asl_s0..2` (large chip). Every one passes with 0 mismatching samples and 0 assertion messages.

### 3.3 Unit tests and lint

```
cd design/rtl
../../venv/bin/python tb/cocotb/run_unit_tests.py      # every block, Verilator and Icarus
scripts/lint.sh                                          # Verible + verilator --lint-only
```

## 4. Analog and macro models

| Model | Script | Output used |
|---|---|---|
| Crossbar energy per packed read (small chip) | `studies/crossbar/scaleup/packed_reads.py` | DVS 100.3 pJ, N-MNIST 92.9 pJ per read |
| Crossbar energy per packed read (large chip) | `studies/crossbar/scaleup/packed_reads_large.py` | 190.9 pJ per read |
| Class array (area, energy) | `studies/crossbar/scaleup/class_array_large.py` (`--chip small --dataset dvsgesture/nmnist` for the small chip) | small 0.0167 mm², 8.05 / 7.53 pJ per read; large 0.0803 mm², 32.51 pJ per read |
| Packed vs fixed-group reads (ablation) | `studies/crossbar/scaleup/read_ablation.py` | 2.76× / 2.60× fewer reads, 2.29× / 2.25× lower crossbar energy (DVS-Gesture / N-MNIST) |
| 5-row read Monte Carlo | `studies/crossbar/scaleup/mc_packed_read.py` | 0 errors in 10⁷ reads (`studies/crossbar/results/macro_512x32/mc_packed_read.json`) |
| Macro LEF / Liberty for the flow | `design/rtl/synth/opt/gen_macros.py` | crossbar, class array, count / sign / bias SRAMs |
| SRAM area, energy, leakage | CACTI 7, `design/rtl/synth/opt/cacti/*.cfg` | count SRAM, `bias_56b` (small), `bias_144b` (large) |

Run `class_array_large.py` with `PYTHONPATH=studies/crossbar`.

## 5. Physical design

The flow is `design/rtl/synth/opt/run_flow.py`, which drives three steps:
1. Yosys synthesis against the slow library (`synth_opt.py`).
2. The macros (`gen_macros.py`) and floorplan parameters (`fp.py`).
3. The OpenROAD stages in `flow.tcl`.

The OpenROAD binary is built from source at `~/.cache/cim_neurohdc/openroad_src/build/bin/openroad`. Global route runs in its own OpenROAD process.

**Small chip (`E12`):**

```
cd design/rtl/synth
export GPL_TD=1 GR_SETUP_MARGIN=0.4 GR_HOLD_MARGIN=0.05 FP_COL_TOP=1 HDC_ORI=MX \
       CTS_ROOT=CLKBUFX8 CTS_BUFS="CLKBUFX4 CLKBUFX6 CLKBUFX8" \
       CTS_OPTS="-sink_clustering_enable -sink_clustering_size 30 -sink_clustering_max_diameter 160 -distance_between_buffers 200 -no_insertion_delay"
../../../venv/bin/python opt/run_flow.py --tag E12 --build both_off --g 4 --util 0.75 --density 0.85 --cols 40 --gen-macros \
    --cim-area 221700 --hdc-fact-area 16700 --dont-use '*XL' '*X1' --gate-min 1 --hier-names --stages "floorplan place cts"
RUN=$PWD/work/opt/E12 REPO=$(git rev-parse --show-toplevel) STAGES=groute PLACE_DENSITY=0.85 \
    ~/.cache/cim_neurohdc/openroad_src/build/bin/openroad -no_init -exit opt/flow.tcl
```

**Large chip (`LC27`):**

```
cd design/rtl/synth
export GPL_TD=1 FP_CNT_YFRAC=0.85 RD_OPTS="-max_wire_length 500" GR_SETUP_MARGIN=0.4 GR_HOLD_MARGIN=0.05 GR_SLEW_FIX=0 \
       CTS_ROOT=CLKBUFX12 CTS_BUFS="CLKBUFX8 CLKBUFX12 CLKBUFX16" \
       CTS_OPTS="-sink_clustering_enable -sink_clustering_size 16 -sink_clustering_max_diameter 80 -distance_between_buffers 150 -no_insertion_delay" \
       CLK_LAYERS=Metal4-Metal9 GR_CLK_REPAIR=1 RSZ_DONT_USE="DLY*"
../../../venv/bin/python opt/run_flow.py --tag LC27 --build both_off --g 4 --util 0.33 --density 0.65 --cols 80 \
    --rtl-root $(git rev-parse --show-toplevel)/design/rtl_large --gen-macros --cim-area 417700 --hdc-fact-area 80331 \
    --dont-use '*XL' '*X1' --gate-min 1 --hier-names --stages "floorplan place cts"
RUN=$PWD/work/opt/LC27 REPO=$(git rev-parse --show-toplevel) STAGES=groute PLACE_DENSITY=0.65 \
    ~/.cache/cim_neurohdc/openroad_src/build/bin/openroad -no_init -exit opt/flow.tcl
```

The outputs go to `design/rtl/synth/work/opt/<tag>/`:
- `reports/summary_groute.txt`: setup and hold WNS / TNS per corner;
- `reports/endpoints_groute.rpt` and `path_groute.rpt`: the worst paths;
- `groute.v`, `groute.odb`, plus the per-corner SPEF written by the power flow.

**Environment knobs of `flow.tcl`:**

| Knob | Effect |
|---|---|
| `GPL_TD` | timing-driven global placement |
| `CTS_ROOT`, `CTS_BUFS`, `CTS_OPTS` | clock-tree buffers and clustering |
| `CLK_LAYERS` | clock routing layers |
| `RSZ_DONT_USE` | cells the repair may not use (e.g. delay cells as wire buffers) |
| `RD_OPTS` | design-rule repair options |
| `GR_SETUP_MARGIN`, `GR_HOLD_MARGIN` | timing-repair margins after global route |
| `GR_CLK_REPAIR` | clock-net repair after global route |
| `GR_SLEW_FIX`, `GR_RD_OPTS`, `GR_ECO_CLK`, `GR_ECO_PORT`, `GR_ECO_TIMING` | design-rule repair rounds on global-route parasitics (not used in the final layouts) |
| `MACRO_HALO` | placement blockage around macros (not used) |
| `FP_CNT_YFRAC`, `FP_COL_TOP`, `FP_TOP_ROW`, `HDC_ORI`, `CM_PINS_RIGHT` | floorplan placement of the macro blocks |

Synthesis delay target: `SYN_ABC_PERIOD` (default 10.0 ns, the clock period).

## 6. Power

Power is measured by gate-level simulation of the global-route netlist on real recordings. The switching activity goes into OpenSTA as SAIF, with global-route SPEF, at both libraries.

```
cd design/rtl/synth
T=E12; W=w24          # small chip (layout tag, regression tag prefix)
../../../venv/bin/python opt/power2.py --tag $T --build both_off --stage groute \
    --spec dvs:46:20000:4000 dvs:46:60000:4000 dvs:46:100000:4000 nm:7:200:2500 nm:7:2700:2500
../../../venv/bin/python opt/power_prof.py --tag $T --build both_off --stage groute --spec idle
#   then, per library (fast = 1.1 V, slow = 0.9 V): the idle power anchors the per-cycle term
../../../venv/bin/python opt/refit.py --tag $T --lib slow --c0-idle-w <idle power, W>
../../../venv/bin/python opt/energy_v2.py --fit work/opt/$T/power2_groute_slow_idle.json --sram-uw 0 0 \
    --tags dvs=${W}_dvs_s0,${W}_dvs_s1,${W}_dvs_s2 nm=${W}_nm --out work/opt/$T/energy_slow_idle.json
```

The large chip runs the same steps with the following differences:
- `power2.py --build both_off --cols 80 --spec asl:0:2000:4000 asl:1:4000:4000 asl:3:2000:4000 asl:4:4000:4000 asl:4:14000:4000`
- `power_prof.py ... --spec idle --idle-ds asl`
- `energy_v2.py ... --n-spk 40 --xb-pj asl=190.87 --tags asl=T_asl_s0,T_asl_s1,T_asl_s2`
- `CIM_RTL_ROOT` set to `design/rtl_large`

The idle power per library comes from `report_power -digits 7` on the idle window (`work/opt/<tag>/an/pw_prof0_{fast,slow}7.tcl`).

**Energy model.** E = c0 · cycles + e_ev · events + e_rd · passes. The coefficients are fitted on the SAIF windows, with c0 anchored to the measured idle power. The model is applied to the per-sample counts of the bit-exact regressions. Analog crossbar energy is added per read. Class-array reads are added as (reads per inference) × (pJ per read), where reads per inference = Σ_t max(1, ⌈|s_t| / 5⌉) is measured from the regression's spike rasters. The bias SRAM is already in its Liberty model.

**Independent timing check.** Plain OpenSTA reads `groute.v`, the macro Liberty files, the SDC and `groute_{slow,fast}.spef`, then runs `report_worst_slack -max/-min` and `report_tns`. It reproduces the flow's numbers on both chips.

## 7. Metric definitions

| Metric | Definition | Source |
|---|---|---|
| Latency | mean cycles from `start_i` to the prediction strobe ÷ 100 MHz | regression JSON `cycles_inf` |
| Throughput | 100 MHz / (mean cycles + 2) (back to back; the +2 is the `CFG_N_EVENTS` write and the start pulse) | regression JSON |
| Energy per inference | digital (SAIF fit) + crossbar + class-array reads | `work/opt/<tag>/energy_{slow,fast}_idle.json` + section 6 |
| Energy efficiency | 1 / energy | |
| Average power | energy × throughput | |
| Area efficiency | throughput / die area | |
| Energy-delay product | energy × latency | |
| Area | die from `fp.tcl` (`DIE_W × DIE_H`); macros from their LEF | `work/opt/<tag>/fp.tcl`, `macro/*.lef` |

## 8. Where each reported number comes from

| Number | File |
|---|---|
| Small-chip timing | `design/rtl/synth/work/opt/E12/reports/summary_groute.txt` |
| Large-chip timing | `design/rtl/synth/work/opt/LC27/reports/summary_groute.txt` |
| Small-chip energy | `design/rtl/synth/work/opt/E12/energy_{slow,fast}_idle.json` + 8.05 / 7.53 pJ × class reads |
| Large-chip energy | `design/rtl/synth/work/opt/LC27/energy_{slow,fast}_idle.json` + 32.51 pJ × class reads |
| Accuracy, cycles, reads | `design/rtl/results/hdc/w24_*.json`, `T_asl_s*.json` |
| ASL-DVS accuracy (full test split) | `studies/algorithm/phase4_more_datasets/artifacts/asldvs/`; data preparation `prep_asldvs.py`; training `train_cifar10dvs.py --dataset asldvs` (the script trains both CIFAR10-DVS and ASL-DVS) |
| Copies of the final layouts' timing, floorplan and energy outputs | `design/rtl/results/final_layouts/` (`E12`, `LC27`) |
| Crossbar and class-array models | `studies/crossbar/scaleup/`, `studies/crossbar/results/` |

## 9. Tools

Yosys 0.71, OpenROAD (built from source, commit 2e76e4a), OpenSTA, Verilator 5.054, Icarus Verilog 13.0, cocotb, Verible, ngspice, NeuroSim, CACTI 7. Python is the repository venv (`venv/`), with numpy, scipy, matplotlib, pytest and torch.
