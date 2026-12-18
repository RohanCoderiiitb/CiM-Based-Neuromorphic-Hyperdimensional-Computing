# PPA results: small and large chip (v7)

Open-source tools only (Yosys, OpenROAD, OpenSTA, ngspice, NeuroSim, CACTI 7), 45 nm, 100 MHz. Two chips are built from one RTL with the same architecture:
- the **small chip** runs both DVS-Gesture and N-MNIST on one configuration (the full class store), compared against NeuroHDC-small;
- the **large chip** runs ASL-DVS, compared against NeuroHDC-large. It is a direct scale-up of the small chip.

There is **no early exit and no theta**. Every number below comes from the final RTL and its final layout: small chip `E12`, large chip `LC27`. Both meet 100 MHz at both corners with zero setup and hold violations.

Related documents:
- the architecture: [`architecture.md`](architecture.md);
- how to reproduce every number: [`../IMPLEMENTATION_README.md`](../IMPLEMENTATION_README.md);
- the previous versions of this report: [`archive/ppa_results_v5.md`](archive/ppa_results_v5.md) and the early-exit design [`archive/ppa_results_early_exit.md`](archive/ppa_results_early_exit.md).

## Results

### Small chip against NeuroHDC-small (layout `E12`)

| | DVS-Gesture, ours | DVS-Gesture, NeuroHDC-small | N-MNIST, ours | N-MNIST, NeuroHDC-small |
|---|---|---|---|---|
| accuracy | 82.36 % (84.58 / 82.92 / 79.58, 3 seeds x 240, bit-exact) | 87.5 % published; 82.36 % our bit-exact reimplementation | 95.00 % (1,000 samples, bit-exact) | 97.28 % published; 94.91 % our bit-exact reimplementation |
| energy per inference, 0.9 V digital (timing sign-off corner) | **2.92 uJ** (-3.1 %) | 3.01 uJ | **0.191 uJ** (-39.4 %) | 0.315 uJ |
| energy per inference, 1.1 V digital (fast corner) | 3.60 uJ (+19.7 %) | | 0.231 uJ (-26.8 %) | |
| die area | **0.3860 mm^2** (-3.3 %) | 0.399 mm^2 | **0.3860 mm^2** (-3.3 %) | 0.399 mm^2 |
| latency (mean) | **1.382 ms** (-23.2 %) | 1.8 ms | **74.1 us** (-8.3 %) | 80.77 us |
| throughput (inferences/s, back to back) | **723 /s** (longest sample 215 /s) | 556 /s (1 / latency) | **13,496 /s** (longest sample 10,651 /s) | 12,381 /s (1 / latency) |
| energy efficiency (inferences/J, 0.9 V) | 0.343 M/J | 0.332 M/J | 5.24 M/J | 3.17 M/J |
| average power while classifying (0.9 V) | 2.11 mW | | 2.58 mW | |
| area efficiency (inferences/s/mm^2) | 1,874 | 1,392 | 34,965 | 31,030 |
| energy-delay product (0.9 V) | 4.03 nJ s | 5.42 nJ s | 0.0141 nJ s | 0.0254 nJ s |

### Large chip against NeuroHDC-large (ASL-DVS, layout `LC27`)

| | ASL-DVS, ours | ASL-DVS, NeuroHDC-large |
|---|---|---|
| accuracy | 88.02 % (88.29 / 87.92 / 87.84, 3 seeds, full 21,591-sample test split) | 89.38 % |
| energy per inference, 0.9 V digital (timing sign-off corner) | **0.849 uJ** (-17.9 %) | 1.034 uJ |
| energy per inference, 1.1 V digital (fast corner) | 1.031 uJ (-0.3 %) | |
| die area | **0.9035 mm^2** (-23.6 %) | 1.182 mm^2 |
| latency (mean) | **164.9 us** (-41.2 %) | 280.2 us |
| throughput (inferences/s, back to back) | **6,064 /s** (longest sample 767 /s) | 3,569 /s (1 / latency) |
| energy efficiency (inferences/J, 0.9 V) | 1.18 M/J | 0.967 M/J |
| average power while classifying (0.9 V) | 5.15 mW | |
| area efficiency (inferences/s/mm^2) | 6,712 | 3,019 |
| energy-delay product (0.9 V) | 0.140 nJ s | 0.290 nJ s |

Paper values come from its Table III, scaled by its authors to 45 nm with Stillmaker & Baas (nominal supply). The paper reports no throughput, so its throughput column is 1 / latency, and its efficiency rows are derived from its energy, latency and area.

## How the metrics are computed

- **Accuracy.** Both chips use the full (unfactorized) class store, and each dataset uses its own trained unfactorized model. The ASL-DVS figure is the accuracy of the integer model on the full test split, which equals the float accuracy. The RTL is bit-exact against the golden model on real event streams:
  - small chip: tags `w24_dvs_s0..2` (3 x 240 DVS-Gesture) and `w24_nm` (1,000 N-MNIST);
  - large chip: tags `T_asl_s0..2` (3 x 2,000 ASL-DVS).

  No assertion fires, and every sample matches the golden model's spike rasters and prediction.
- **Latency.** The mean number of cycles from `start_i` to the prediction strobe, at 100 MHz, measured on the same bit-exact regressions:
  - DVS-Gesture 138,222.8 cycles;
  - N-MNIST 7,407.6 cycles;
  - ASL-DVS 16,488.9 cycles.

  Events are supplied as fast as the chip accepts them (three AER lanes).
- **Throughput.** Inferences/s = 100 MHz / (mean cycles per inference + 2). The chip accepts the next `start_i` as soon as a sample ends:
  - `start_i` clears all per-sample state;
  - the weights and the class image stay loaded;
  - the only per-sample host action is the `CFG_N_EVENTS` write.

  Hence the +2 cycles. "Longest sample" uses the longest recording in the test set.
- **Energy per inference.** Gate-level SAIF power of the global-route netlist, plus the analog crossbar and the class-array reads; see the power method below. Energy efficiency = 1 / energy. Average power = energy x throughput. Energy-delay product = energy x latency.
- **Supply.** Timing is signed off at the slow corner (0.9 V, 125 C), so the digital logic runs at 0.9 V with margin. The 0.9 V row uses that same slow library for power. It is pessimistic in two respects: slow process, and leakage at 125 C. The 1.1 V row uses the fast library (1.1 V, 0 C). The analog crossbar and class-array reads are costed at the 1.1 V analog supply in both rows.

## Architecture

The two chips, their blocks and the timing switches are described in [`architecture.md`](architecture.md).

## Layout and timing

Flow: Yosys (slow library), then OpenROAD floorplan, placement, CTS and global route, then OpenSTA. Timing is evaluated with global-route parasitics at both corners at 100 MHz. An independent OpenSTA run on the written netlist and SPEF reproduces every number below.

| | small chip `E12` | large chip `LC27` |
|---|---|---|
| die | 489.8 x 788.1 um = **0.3860 mm^2** | 666.4 x 1355.8 um = **0.9035 mm^2** |
| crossbar macro | 221,727 um^2 | 417,820 um^2 (NeuroSim 0.403 mm^2 + 15,000 um^2 decoders) |
| class array | 16,713 um^2 | 80,332 um^2 |
| other macros | 24 count SRAMs x 1,134 um^2; bias SRAM 4,577 um^2 (pin-limited footprint, CACTI cell area 3,100 um^2) | 24 count SRAMs x 1,174 um^2; bias SRAM 20,192 um^2 (pin-limited footprint, CACTI cell area 9,361 um^2) |
| standard cells (post-route, including repair buffers) | about 69,700 um^2 | about 168,300 um^2 |
| slow corner (0.9 V, 125 C): setup / hold slack | **+0.042 / +0.055 ns** | **+0.407 / +0.051 ns** |
| fast corner (1.1 V, 0 C): setup / hold slack | +4.078 / +0.050 ns | +3.933 / +0.057 ns |
| setup / hold TNS | 0 / 0 | 0 / 0 |

Flow settings:
- **Small chip:**
  - Synthesis keeps module-path cell names (`--hier-names`), as on the large chip.
  - The macro column (bias SRAM, then class array) hangs from the top of the digital region, directly under the crossbar, with the class array's pins facing the logic (`FP_COL_TOP=1`, `HDC_ORI=MX`); its reads use the crossbar's sense channels.
  - Utilisation 0.75, density 0.85, timing-driven global placement.
  - CTS root CLKBUFX8 with buffers X4 / X6 / X8, clustering 30 / 160 um / 200 um.
  - Global-route repair margins: setup 0.4 ns, hold 0.05 ns.
  - Reproduce: [`IMPLEMENTATION_README.md`](../IMPLEMENTATION_README.md), section 5.
- **Large chip:**
  - Utilisation 0.33, density 0.65, timing-driven global placement.
  - The counter-SRAM block sits at 85 % of the free height (`FP_CNT_YFRAC=0.85`), close to the crossbar's row pins.
  - CTS root CLKBUFX12 with buffers X8 / X12 / X16, clustering 16 / 80 um / 150 um, clock nets on Metal4-Metal9, clock-net repair after global route.
  - The resizer may not use delay cells as wire buffers (`RSZ_DONT_USE="DLY*"`).
  - Repair maximum wire length 500 um; global-route margins: setup 0.4 ns, hold 0.05 ns.
  - Reproduce: [`IMPLEMENTATION_README.md`](../IMPLEMENTATION_README.md), section 5.

## Energy breakdown at 0.9 V

| | DVS-Gesture | N-MNIST | ASL-DVS (large) |
|---|---|---|---|
| crossbar | 1.037 uJ (10,334 reads x 100.3 pJ) | 0.093 uJ (1,000 reads x 92.9 pJ) | 0.408 uJ (2,137.5 reads x 190.9 pJ) |
| scan-side digital | 0.742 uJ | 0.072 uJ | 0.350 uJ |
| ingest | 0.824 uJ (407k events) | 0.009 uJ | 0.022 uJ (21.5k events) |
| per-cycle baseline (clock trunk, leakage) | 0.313 uJ | 0.017 uJ | 0.049 uJ |
| class-array reads | 0.0017 uJ (209.5 reads x 8.05 pJ) | 0.0009 uJ (120.1 reads x 7.53 pJ) | 0.0193 uJ (594.7 reads x 32.51 pJ) |
| **total** | **2.92 uJ** | **0.191 uJ** | **0.849 uJ** |

Idle power (intake closed):
- small chip: 0.226 mW at 0.9 V, 0.282 mW at 1.1 V;
- large chip: 0.296 mW at 0.9 V, 0.374 mW at 1.1 V.

The bias SRAM's leakage and read energy come from its Liberty model, so they are included in the digital terms.

## Power method

The power numbers come from a gate-level simulation of the global-route netlist:
- **SAIF windows:** five per chip plus an idle window with the intake closed.
  - Small chip: three DVS-Gesture windows and two N-MNIST windows.
  - Large chip: five ASL-DVS windows.
- **Power analysis:** OpenSTA with the global-route SPEF of each corner, `report_power -digits 7`.
- **Energy model:** E = c0 x cycles + e_ev x events + e_rd x passes.
  - c0 is the measured idle power per cycle at each library. It is anchored because the free three-term fit is ill-conditioned: the DVS windows are ingest-saturated at a fixed events-per-cycle ratio.
  - Fit residuals: within 0.7 % on the small chip and within 4.6 % on the large chip.
  - The model is applied to the per-sample counts of the bit-exact RTL regressions.
- **Crossbar:** costed per read from its circuit model.
  - Small chip: `studies/crossbar/scaleup/packed_reads.py` at 5 rows, giving DVS 100.3 pJ and N-MNIST 92.9 pJ per read.
  - Large chip: `packed_reads_large.py` at 80 channels, giving 190.9 pJ per read.
- **Class-array reads:** added as reads x pJ per read (`studies/crossbar/scaleup/class_array_large.py`, `--chip small` for the small chip). The read counts are measured on the regressions: the sum over timesteps of max(1, ceil(spikes / 5)).

Reproduce: [`IMPLEMENTATION_README.md`](../IMPLEMENTATION_README.md), section 6. The results are written to `design/rtl/synth/work/opt/<tag>/energy_{slow,fast}_idle.json`.

## Ablation: packed-row reads

`studies/crossbar/scaleup/read_ablation.py` (results in `studies/crossbar/results/macro_512x32/read_ablation.json`) compares the read schemes on the same footing: the same 3.5 kohm operating point, the same per-read energy function as `packed_reads.py`, full inferences (all 100 timesteps), golden count vectors. Only the read population changes.

| Read scheme | DVS-Gesture reads | DVS-Gesture crossbar energy | N-MNIST reads | N-MNIST crossbar energy |
|---|---|---|---|---|
| fixed groups of 4 adjacent rows | 28,476 (1.61 active rows per read, 83.3 pJ) | 2.372 uJ | 2,604 (1.21 active, 80.3 pJ) | 0.209 uJ |
| packed, up to 4 active rows | 12,537 (2.27x fewer) | 1.225 uJ (1.94x lower) | 1,124 (2.32x fewer) | 0.103 uJ (2.03x lower) |
| **packed, up to 5 active rows (final)** | **10,334 (2.76x fewer)** | **1.037 uJ (2.29x lower)** | **1,000 (2.60x fewer)** | **0.093 uJ (2.25x lower)** |

A packed read drives more rows (3.65-4.43 active on average), so each read costs more (97.7-100.3 pJ against 83.3 pJ); the energy saving is therefore smaller than the read saving. Note that the 1.39 uJ fixed-group figure in `operating_point_sweep_report_tcap1.json` is for 16,748 reads, the read count of the earlier early-exit design, not of a full inference.

## Ablation: lane-private event counters

The same RTL with 1 or 2 AER lanes instead of 3 (package parameter `N_LANES`; the small chip, full class store), on the bit-exact regression (tags `lane1_*`, `lane2_*`: same predictions and spike rasters as `w24_*`):

| AER lanes | DVS-Gesture cycles (seed 0) | DVS-Gesture latency | N-MNIST cycles | N-MNIST latency |
|---|---|---|---|---|
| 1 | 408,936 (2.96x) | 4.09 ms | 7,436 | 74.4 us |
| 2 | 205,441 (1.49x) | 2.05 ms | 7,415 | 74.1 us |
| **3 (final)** | **138,205** | **1.38 ms** | **7,408** | **74.1 us** |

DVS-Gesture recordings are long (about 407,000 events), so the chip is limited by event intake and latency falls almost in proportion to the number of lanes. N-MNIST is limited by the scan, so the lanes do not change it. Each lane has its own counter copy (8 count SRAMs per lane); the area and energy of the 1- and 2-lane variants were not laid out.

## Analog read: Monte Carlo

`studies/crossbar/scaleup/mc_packed_read.py` simulates each 5-row packed read end to end, with results in `studies/crossbar/results/macro_512x32/mc_packed_read.json`. The model:
- every device drawn log-normal at the program-verify sigma_lnG;
- each row given its own IR-drop gain, uniform over the whole-macro spread of 1.55 % without calibration (also tried at 0 %, 2 % and 4 %);
- front-end noise at its design limit;
- a Newton column solver and the nearest-level ladder.

Results:
- **0 errors in 10 million reads** at sigma_lnG 0.0453 and at 0.066 (the looser 4-read verify of Phase 1D-ii: ±10 % window, 8 pulses), for every gain spread. That is below 3 x 10^-7 per read at 95 % confidence.
- The worst read lands 0.72 half-steps from its correct level at 0.0453, and 0.94 at 0.066; 1.0 would be an error.
- The detector itself is checked: errors appear at sigma_lnG 0.08.

The class-array reads use the same 5-row packed read. The bit-exact accuracies therefore hold for the analog reads.

## Methodology and assumptions

- **Parasitics.** Timing and power use global-route parasitics. Detail route (TritonRoute) does not complete pin access on this PDK's macros. The 0.4 ns global-route setup margin is the guard band for detail-route degradation.
- **Analog models:**
  - Program-verify with 4 averaged reads reaches sigma_LRS 0.045 (Phase 1D-ii model).
  - A partial packed read costs a full read.
  - The shared-channel analog mux (10 um^2 per column) and the row decoders (1,500 um^2 each) are area estimates.
  - Temperature, read-time crosstalk and drift beyond sigma_lnG 0.066 are not simulated.
- **Level shifting** between the 0.9 V digital and 1.1 V analog domains is costed at 0.004 uJ per inference.
- **SRAMs:**
  - Count SRAMs and the bias SRAMs come from CACTI 7 (generic ITRS 45 nm LOP). A count SRAM is 1,134 um^2 (1,174 um^2 on the large chip, with 12-bit counters): read 0.284 pJ, write 0.340 pJ, leakage 4.64 uW. The small chip's bias table is 128 x 56 b: 0.86 pJ per read, 13.1 uW leakage.
  - The SRAM macro abstracts block Metal1-Metal4.
- **Data.**
  - DVS-Gesture cycle counts use the real event streams plus synthetic shuffled streams for the remaining rows (`golden.synth_events`).
  - ASL-DVS: the split follows NeuroHDC's protocol (random 80/20 over samples, seed 0), but the samples are our own segmentation: consecutive, non-overlapping 100 ms windows of every recording, 107,955 samples (the published dataset has about 100,800 samples with its own boundaries). See `studies/algorithm/phase4_more_datasets/src/prep_asldvs.py`.
- **Device effects not modelled.** Phase 1D-ii (`phase1d_ii_report.md`) identifies effects that the final energy and accuracy numbers do not include: read disturb, the energy and time of programming the weights and class patterns, and the temperature dependence of the read path through the access transistor (the device model itself has no temperature term).
- **Netlist text (large chip).** `LC27` was synthesised from the RTL before a comment-only cleanup. The cleaned RTL is token-identical and gives identical regressions; Yosys names cells by source line, so its netlist differs slightly, and its layout (`LC33`) meets timing with energy within 1 %.
- **Design rules.** Max-slew design-rule violations remain on both layouts and are not addressed in this version. The setup and hold results above are computed with the actual slews.

## Changes since v6

- **Small chip: full class store.** The small chip now uses the same full (unfactorized) class store as the large chip, so both of its datasets run on the chip as laid out.
  - In v6, the laid-out small chip had the factorized (R = 1) store. Its N-MNIST accuracy (95.00 %) came from the full-store build, and on the factorized store the N-MNIST model reaches only 44 %.
  - The class array is 16,713 um^2 (was 1,002 um^2), with a 128 x 56 b bias table instead of the sign table.
  - `AGREE_PIPE` is now on for both chips, which closes timing at about the same die size. It adds 100 cycles per inference (one per timestep).
  - New layout `E12`: the bias SRAM and class array hang in a column from the top of the digital region, under the crossbar; synthesis keeps module-path names; utilisation 0.75. Die 0.3860 mm^2 (v6: 0.3851).
  - DVS-Gesture uses its unfactorized model: accuracy 80.42 -> 82.36 %.
  - Energy at 0.9 V: DVS-Gesture 2.97 -> 2.92 uJ, N-MNIST 0.193 -> 0.191 uJ. (A first full-store layout with the class array mid-region, `SA75`, cost 3.28 and 0.200 uJ; moving the class array up next to the crossbar removed about 590 buffers and the extra ingest energy.)
  - N-MNIST latency 73.1 -> 74.1 us.
- **Large chip:** unchanged in v7. Its in-memory class array (v6) replaced the CACTI SRAM class store of v5 (`L73`): area 0.9229 -> 0.9035 mm^2 (-2.1 %), but energy 0.823 -> 0.849 uJ (+3.2 %) and latency 152.3 -> 164.9 us (+8.3 %). The trade was made so that the large chip is a direct scale-up of the small chip, with the same in-memory class read.
