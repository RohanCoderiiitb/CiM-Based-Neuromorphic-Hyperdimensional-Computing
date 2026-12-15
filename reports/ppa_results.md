# PPA results: small and large chip (v6)

Open-source tools only (Yosys, OpenROAD, OpenSTA, ngspice, NeuroSim, CACTI 7), 45 nm, 100 MHz. Two chips are built from one RTL with the same architecture:
- the **small chip**: one configuration for both DVS-Gesture and N-MNIST, compared against NeuroHDC-small;
- the **large chip**: ASL-DVS, compared against NeuroHDC-large. It is a direct scale-up of the small chip.

There is **no early exit and no theta**. Every number below comes from the final RTL and its final layout: small chip `SM3`, large chip `LC27`. Both meet 100 MHz at both corners with zero setup and hold violations. The architecture itself is described in [`architecture.md`](architecture.md); how to reproduce every number is in [`../IMPLEMENTATION_README.md`](../IMPLEMENTATION_README.md). The previous version of this report is [`archive/ppa_results_v5.md`](archive/ppa_results_v5.md), and the earlier early-exit design is [`archive/ppa_results_early_exit.md`](archive/ppa_results_early_exit.md).

## Results

### Small chip against NeuroHDC-small (layout `SM3`)

| | DVS-Gesture, ours | DVS-Gesture, NeuroHDC-small | N-MNIST, ours | N-MNIST, NeuroHDC-small |
|---|---|---|---|---|
| accuracy | 80.42 % (80.83 / 81.67 / 78.75, 3 seeds x 240, bit-exact) | 87.5 % published; 82.36 % our bit-exact reimplementation | 95.00 % (1,000 samples, bit-exact) | 97.28 % published; 94.91 % our bit-exact reimplementation |
| energy per inference, 0.9 V digital (timing sign-off corner) | **2.97 uJ** (-1.4 %) | 3.01 uJ | **0.193 uJ** (-38.8 %) | 0.315 uJ |
| energy per inference, 1.1 V digital (fast corner) | 3.69 uJ (+22.5 %) | | 0.234 uJ (-25.7 %) | |
| die area | **0.3851 mm^2** (-3.5 %) | 0.399 mm^2 | **0.3851 mm^2** (-3.5 %) | 0.399 mm^2 |
| latency (mean) | **1.381 ms** (-23.3 %) | 1.8 ms | **73.1 us** (-9.5 %) | 80.77 us |
| throughput (inferences/s, back to back) | **724 /s** (longest sample 216 /s) | 556 /s (1 / latency) | **13,681 /s** (longest sample 10,765 /s) | 12,381 /s (1 / latency) |
| energy efficiency (inferences/J, 0.9 V) | 0.337 M/J | 0.332 M/J | 5.19 M/J | 3.17 M/J |
| average power while classifying (0.9 V) | 2.15 mW | | 2.64 mW | |
| area efficiency (inferences/s/mm^2) | 1,880 | 1,392 | 35,525 | 31,030 |
| energy-delay product (0.9 V) | 4.10 nJ s | 5.42 nJ s | 0.0141 nJ s | 0.0254 nJ s |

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

- **Accuracy.** Each dataset uses its own trained model:
  - DVS-Gesture: the R=1 factorized model, run on the factorized class store that the small chip is laid out with.
  - N-MNIST: the unfactorized model, measured on the unfactorized class-store build of the same RTL (`--factorized 0`). The N-MNIST energy is measured on the factorized layout with a rank-1 approximation of that class image (the SNN activity is exact).
  - ASL-DVS: the unfactorized model on the large chip. The quoted accuracy is that of the integer model on the full test split, which equals the float accuracy.

  The RTL is bit-exact against the golden model on real event streams:
  - small chip: tags `w20_dvs_s0..2` and `w20_nm`;
  - large chip: tags `S_asl_s0..2`, 2,000 streams x 3 seeds.

  No assertion fires, and every sample matches the golden model's spike rasters and prediction.
- **Latency.** The mean number of cycles from `start_i` to the prediction strobe, at 100 MHz, measured on the same bit-exact regressions:
  - DVS-Gesture 138,116 cycles;
  - N-MNIST 7,307.6 cycles;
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

The two chips, their blocks and the large chip's timing switches are described in [`architecture.md`](architecture.md).

## Layout and timing

Flow: Yosys (slow library), then OpenROAD floorplan, placement, CTS and global route, then OpenSTA. Timing is evaluated with global-route parasitics at both corners at 100 MHz. An independent OpenSTA run on the written netlist and SPEF reproduces every number below.

| | small chip `SM3` | large chip `LC27` |
|---|---|---|
| die | 489.8 x 786.3 um = **0.3851 mm^2** | 666.4 x 1355.8 um = **0.9035 mm^2** |
| crossbar macro | 221,727 um^2 | 417,820 um^2 (NeuroSim 0.403 mm^2 + 15,000 um^2 decoders) |
| class array | 1,002 um^2 | 80,332 um^2 |
| other macros | 24 count SRAMs x 1,134 um^2; sign SRAM 1,134 um^2 | 24 count SRAMs x 1,174 um^2; bias SRAM 20,192 um^2 (pin-limited footprint, CACTI cell area 9,361 um^2) |
| standard cells (post-route, including repair buffers) | about 70,100 um^2 | about 168,300 um^2 |
| slow corner (0.9 V, 125 C): setup / hold slack | **+0.126 / +0.051 ns** | **+0.407 / +0.051 ns** |
| fast corner (1.1 V, 0 C): setup / hold slack | +4.032 / +0.050 ns | +3.933 / +0.057 ns |
| setup / hold TNS | 0 / 0 | 0 / 0 |

Flow settings:
- **Small chip:**
  - Utilisation 0.55, density 0.85, timing-driven global placement.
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
| scan-side digital | 0.758 uJ | 0.073 uJ | 0.350 uJ |
| ingest | 0.854 uJ (407k events) | 0.009 uJ | 0.022 uJ (21.5k events) |
| per-cycle baseline (clock trunk, leakage) | 0.316 uJ | 0.017 uJ | 0.049 uJ |
| class-array reads | 0.0016 uJ | 0.0009 uJ | 0.0193 uJ |
| **total** | **2.97 uJ** | **0.193 uJ** | **0.849 uJ** |

Idle power (intake closed):
- small chip: 0.229 mW at 0.9 V, 0.291 mW at 1.1 V;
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
  - Fit residuals: within 0.55 % on the small chip and within 4.6 % on the large chip.
  - The model is applied to the per-sample counts of the bit-exact RTL regressions.
- **Crossbar:** costed per read from its circuit model.
  - Small chip: `studies/crossbar/scaleup/packed_reads.py` at 5 rows, giving DVS 100.3 pJ and N-MNIST 92.9 pJ per read.
  - Large chip: `packed_reads_large.py` at 80 channels, giving 190.9 pJ per read.
- **Class-array reads:** added as reads x pJ per read, using the counts measured on the regressions (sum over timesteps of max(1, ceil(spikes / 5))).

Reproduce: [`IMPLEMENTATION_README.md`](../IMPLEMENTATION_README.md), section 6. The results are written to `design/rtl/synth/work/opt/<tag>/energy_{slow,fast}_idle.json`.

## Analog read: Monte Carlo

`studies/crossbar/scaleup/mc_packed_read.py` simulates each 5-row packed read end to end, with results in `studies/crossbar/results/macro_512x32/mc_packed_read.json`. The model:
- every device drawn log-normal at the program-verify sigma_lnG;
- each row given its own IR-drop gain, uniform over the whole-macro spread of 1.55 % without calibration (also tried at 0 %, 2 % and 4 %);
- front-end noise at its design limit;
- a Newton column solver and the nearest-level ladder.

Results:
- **0 errors in 10 million reads** at sigma_lnG 0.0453 and at 0.066 (drift-inflated), for every gain spread. That is below 3 x 10^-7 per read at 95 % confidence.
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
  - Count SRAMs and the bias SRAM come from CACTI 7 (generic ITRS 45 nm LOP). A count SRAM is 1,134 um^2 (1,174 um^2 on the large chip, with 12-bit counters): read 0.284 pJ, write 0.340 pJ, leakage 4.64 uW.
  - The SRAM macro abstracts block Metal1-Metal4.
- **Data.**
  - DVS-Gesture cycle counts use the real event streams plus synthetic shuffled streams for the remaining rows (`golden.synth_events`).
  - The N-MNIST power windows use a rank-1 approximation of the class image; the SNN activity is exact.
- **Netlist text.** `SM3` and `LC27` were synthesised from the RTL before a comment-only cleanup. The cleaned RTL is token-identical and gives identical regressions; Yosys names cells by source line, so its netlist differs slightly, and its layouts (`SM5`, `LC33`) meet timing with energy within 1 %.
- **Design rules.** Max-slew design-rule violations remain on both layouts and are not addressed in this version. The setup and hold results above are computed with the actual slews.

## Changes since v5

- **Large chip:**
  - It is now the scale-up of the small chip. The CACTI SRAM class store (0.126 mm^2, layout `L73`) is replaced by the in-memory class array plus the bias table, with the same packed read as the small chip.
  - Three new timing switches (`CM_PIPE`, `FAST_SCAN_ADD`, `SA_PIPE`).
  - New layout `LC27`.
  - Compared with v5 (`L73`): area 0.9229 -> 0.9035 mm^2, energy 0.823 -> 0.849 uJ at 0.9 V, latency 152.3 -> 164.9 us. Accuracy is unchanged, with identical predictions.
- **Small chip:**
  - The class-row selector of the packed read is now a parallel-prefix saturating count (it was a ripple chain).
  - New layout `SM3` from the final RTL.
  - Compared with v5 (`s11`): 0.3843 -> 0.3851 mm^2, DVS 2.98 -> 2.97 uJ, N-MNIST 0.196 -> 0.193 uJ.
  - N-MNIST latency is 73.1 us. v5's 72.9 us came from a regression that did not count a few class-read cycles.
- **Report:** throughput, energy efficiency, area efficiency, average power and energy-delay product rows added.
