# CiM-NeuroHDC: Architecture

This is the full description of the final architecture of both chips: small chip, layout `E12`; large chip, layout `LC27`. The PPA numbers are in [`ppa_results.md`](ppa_results.md), and the RTL, flows and reproduction steps are in [`../IMPLEMENTATION_README.md`](../IMPLEMENTATION_README.md). Where two values are given as a / b, they are small chip / large chip.

## 1. Overview

CiM-NeuroHDC is a 45 nm mixed-signal accelerator that classifies event-camera (DVS) recordings. It has two stages:
1. **A spiking neural network (SNN)** turns the event stream into one binary spike vector per timestep.
2. **A hyperdimensional computing (HDC) classifier** scores those spike vectors against stored class patterns over 100 timesteps, and predicts the class with the highest score.

Both compute-heavy operations run in ReRAM compute-in-memory (CiM) arrays:
- the SNN's weights × event-counts product, in a 2T2R crossbar;
- the HDC comparison against the class patterns, in a class array that shares the crossbar's sense channels.

Event counting, sequencing, the neurons, scoring and control are synthesisable digital logic at 100 MHz.

| | Small chip | Large chip |
|---|---|---|
| Datasets | DVS-Gesture, N-MNIST | ASL-DVS |
| Classes | 10 | 24 |
| SNN neurons (= hypervector bits per timestep) | 20 | 40 |
| Hypervector dimension (neurons × timesteps) | 2,000 | 4,000 |
| SNN inputs | 512 | 512 |
| Crossbar | 512 × 160 (5 macros of 512 × 32) | 512 × 320 (10 macros of 512 × 32) |
| Shared sense channels | 40 | 80 |
| Event counter width | 11 bits | 12 bits |
| AER lanes | 3 | 3 |
| Class store | full patterns: ReRAM class array (100 timesteps × 20 × 10 bits) + bias table | full patterns: ReRAM class array (100 timesteps × 40 × 24 bits) + bias table |
| Die | 0.3860 mm² (489.8 × 788.1 µm) | 0.9035 mm² (666.4 × 1,355.8 µm) |
| Clock | 100 MHz | 100 MHz |

One RTL builds both chips. The large chip is generated with package-parameter overrides only (`design/rtl/scripts/make_large_rtl.py` writes `design/rtl_large`). One small chip runs both DVS-Gesture and N-MNIST: the sensor geometry is a runtime configuration register, not a hardware change.

## 2. Algorithm

### 2.1 Input encoding

An event is (x, y, polarity). Each event maps to one of 512 input addresses, following NeuroHDC eq. 19:

`addr = p · 256 + ⌊16·y / H⌋ · 16 + ⌊16·x / W⌋`

This is a 16 × 16 spatial grid per polarity, a sum-pooling done by address truncation. A recording of n events is cut into T = 100 timesteps with an equal number of events in each: event k (counting from 0) goes to timestep ⌊k·T / n⌋. The input of timestep t is the count vector c_t ∈ ℕ^512, the number of events at each address in that timestep.

### 2.2 SNN

The SNN is a single fully connected layer of N integrate-and-fire neurons. Its weights are int8, per-neuron quantised: W ∈ {−127..127}^(N×512).

```
X_t = W · c_t                       (multiply-accumulate, in the crossbar)
V_t = V_{t-1} + X_t
s_t[j] = 1 if V_t[j] ≥ θ_j, else 0
V_t[j] = 0 where s_t[j] = 1          (hard reset)
```

Each neuron has its own integer threshold θ_j. The whole computation is exact integer arithmetic, so the RTL is bit-exact against the trained model.

### 2.3 HDC classifier

The hypervector is the concatenation of the T spike vectors, h = [s_0, …, s_99], with N × T bits. Each class i has a binary class hypervector C_i of the same size, organised as one N-bit slice C_{i,t} per timestep. The score is the XNOR popcount, accumulated over timesteps:

`score_i = Σ_t agree(s_t, C_{i,t}),   agree(s, c) = popcount(s XNOR c)`

The prediction is argmax_i score_{i,99}, with ties going to the lower index. There is no early exit: every recording runs all 100 timesteps.

**The in-memory identity.** The crossbar can compute an AND-popcount, q = popcount(s AND c), by switching on the rows of the neurons that spiked and reading each column. The agree count then follows exactly:

`agree(s, c) = n − |s| − |c| + 2q`

Here n is the number of neurons, |s| the number of spikes, and |c| the number of 1s in the class slice. This lets the class comparison run in the array, driven only by the neurons that spiked.

## 3. Data flow and timestep pipeline

```
AER lanes ─► addr_gen ─► count_mem (ping-pong set A / B) ─► plane_seq ─► ReRAM crossbar ─► sense channels
   (3/cycle)                     ▲                            (packed reads)   (512 × 160/320)    (40/80, 4 passes)
                                 │                                                                     │
                            event_ctr                                                                  ▼
                       (timestep boundary)       prediction ◄─ top-2 ◄─ score acc ◄─ class array ◄─ neurons ◄─ shift_accum
                                                                                     (packed reads,     (IF, 20/40)
                                                                                      same channels)
```

The timesteps run as a two-stage pipeline:
- **Ingest, timestep t + 1:** events are counted into one counter set.
- **Scan, timestep t:** at the same time, the other counter set is read out. The scan does the crossbar reads, shift-accumulate, neuron update, spike emission and the class query.

When both sides are done, they swap sets (the handoff). The next scan waits while the class array is being read (`scan_hold`), so class reads and SNN reads never use the crossbar's sense channels at the same time.

## 4. Blocks

### 4.1 Address generator (`addr_gen.sv`)

The AER word is unpacked into x, y and p. The ⌊16·x / W⌋ division is a reciprocal multiply, (x · MUL) ≫ 10, so no divider is needed. The geometry is a runtime register:
- 128 × 128 DVS: MUL = 128;
- 34 × 34 N-MNIST on the small chip: MUL = 482;
- 240 × 180 ASL-DVS on the large chip, with a 17-bit AER word.

Each of the three AER lanes has its own address generator.

### 4.2 Event counter and timestep boundary (`event_ctr.sv`)

Before each recording, the host writes n, its total number of events. A serial divider computes n / T, and an accumulator rule places each boundary exactly at ⌊k·T / n⌋. A boundary can fall only on the last accepted lane of a cycle, so the lanes never straddle two timesteps.

### 4.3 Event counters (`count_mem.sv`, `count_sram.sv`)

- **Lanes:** three AER lanes, so up to 3 events per clock cycle. Lane 0 is a valid/ready port. Lanes 1–2 carry the next events of the stream, and are taken only as a prefix together with lane 0.
- **Lane-private counters:** each lane owns a full copy of the 512 counters, so lanes never collide on an address. The count of an address is the sum of its three lane counters, formed at read-out.
- **Banks:** each copy is 4 SRAM banks of 128 words (address bits [1:0] select the bank).
- **Ping-pong sets:** there are two sets, giving 3 lanes × 2 sets × 4 banks = **24 SRAM macros**.
- **Double-pumped SRAMs:** each macro reads on the rising clock edge and writes on the falling edge. An accepted event reads its counter at once, the counter + 1 is computed over the next full cycle, and it is written back. Back-to-back events to the same counter take the value from a forward path.
- **Dirty flags:** one per block of 8 counters, per set, marking the blocks that received any event. The scan visits only those blocks.
- **Clear-on-read:** the scan clears a block when it reads it for the last time, so no separate wipe is needed.
- **Fast lane sum (large chip):** the three-lane sum is a carry-save stage plus a Kogge-Stone prefix adder.

### 4.4 Packed-row scan sequencer (`plane_seq.sv`)

A crossbar row can only be on or off, but a count is a number. So the counts are read one binary digit at a time (one bit-plane). For bit-plane b, row i is switched on if bit b of c_t[i] is 1, and the sequencer weights the result by 2^b. X_t is the sum over all bit-planes.

**Packed rows.** The array's analog margin allows **5 rows per read** (the Monte Carlo in section 6). Instead of reading fixed groups of adjacent rows, which mostly hold only 1 or 2 active rows, the sequencer collects up to 5 active rows of one bit-plane, wherever they are within a quarter of the array, into one read. Five independent row decoders drive them. The sequencer works like this:

1. **Fetch:** reads the dirty counter groups in address order, one group (4 counters) per cycle.
2. **Extract:** for each of the 3 bit-planes of the current pass, appends the arriving group's active rows to that plane's packer, which has 9 slots.
3. **Issue:** when a packer holds ≥ 5 rows, it loads a read. The reads loaded together are issued pass-major: analog pass 0 of every read, then pass 1, and so on.
4. **Flush:** at the end of a quarter, or at the end of a pass over the counters, partly full reads are issued.
5. **Passes:** the 11 / 12 count bit-planes are handled 3 per pass over the dirty groups. Another pass follows only while some group still has higher bits set.

Compared with fixed groups of 4 adjacent rows, on the same operating point and for full inferences, packing cuts DVS-Gesture crossbar reads from 28,476 to 10,334 per recording (2.76× fewer) and crossbar energy from 2.37 to 1.04 µJ (2.29× lower); on N-MNIST, 2.60× fewer reads and 2.25× lower energy (`studies/crossbar/scaleup/read_ablation.py`). A read never mixes bit-planes, and never mixes the 4 quarters of the array (128 rows each), so that all its rows see a similar row-line gain.

### 4.5 ReRAM crossbar (`cim_macro.sv` model; circuit in `studies/crossbar`)

The crossbar stores W as bit-planes: 512 rows (one per input address) × N × 8 columns (8 weight bits per neuron).
- **Cell:** 2T2R, two access transistors and two ReRAM devices storing each bit as a differential pair. LRS is 3.5 kΩ. Each weight is programmed by program-verify.
- **Organisation:** the array is 5 / 10 macros of 512 × 32.
- **Column current:** when the active rows are driven, a column's current equals the number of active rows whose cell stores a 1: a level from 0 to 5.
- **Sign:** weight bit 7, the int8 sign bit, is weighted negatively in the digital sum.
- **Decoupling:** sized for the peak array current of a 5-row read in a 1 ns window.

### 4.6 Sense front-end

There are 40 / 80 shared current-mode sense channels instead of an ADC per column.
- A regulated current conveyor holds the bit-line at a fixed voltage. Its current is copied 1:4 into a charge integrator.
- Comparators decide the level from 0 to 5.
- The 160 / 320 columns are read through the shared channels in **4 passes**, each pass sensing the 8 weight columns of 5 / 10 neurons.
- Each column has a two-parameter calibration trim (gain and offset), because transistor mismatch is the dominant error.
- The sense window is 1 ns.

### 4.7 Shift-accumulate (`shift_accum.sv`)

For each read and each neuron in the pass, the 8 weight-column levels m_k are combined with constant shifts into Σ_k ±2^k · m_k (with bit 7 negative). The result is then shifted once by the read's bit-plane b. The issue tag (bit-plane, pass) is delayed to line up with the crossbar's registered result. On the large chip, this contribution is registered once more before the neurons (`SA_PIPE`).

### 4.8 Integrate-and-fire neurons (`if_neuron_array.sv`, `spike_reg.sv`)

- **Accumulate:** each neuron's 26-bit membrane V accumulates every read's contribution. There are 5 / 10 shared adders, one per neuron of a pass.
- **Update:** after the last read of the timestep, the update compares V with the neuron's 15-bit threshold (one comparison per pass), resets the neurons that spiked, and emits the N-bit spike vector.
- **Spike register:** holds that vector with a one-cycle valid strobe and the timestep index.

### 4.9 HDC query (`hdc_query.sv`, `hdc_class_array.sv`, `hdc_score.sv`, `top2_tree.sv`)

**Class array read in memory.** The class patterns sit in a ReRAM array that shares the crossbar's sense channels and decoupling.
- Each timestep, it is read with packed reads of at most **5 spiking rows**: one row per neuron that spiked, up to 5 per read, one read per cycle. That makes max(1, ⌈|s_t| / 5⌉) reads per timestep.
- A parallel-prefix selector picks the lowest 5 remaining spiking rows each cycle.
- Each read returns q for every class, and the partial q values of a timestep are summed.

**Class store (both chips): full patterns.** Both chips store the full class slices C_{i,t}, with the same organisation and read:
- The class array holds 100 words of N × classes bits: 20 × 10 on the small chip (16,713 µm²), 40 × 24 on the large chip (0.0803 mm²). It is read at address t with the packed spiking-row reads.
- A per-timestep bias table holds |C_{i,t}| for every class: 128 × 56 bits on the small chip, 128 × 144 bits on the large chip (`bias_sram`).
- agree = n − |s| − |C_{i,t}| + 2q.
- A read costs 8.05 pJ on the small chip (209.5 reads per DVS-Gesture inference, 120 per N-MNIST) and 32.5 pJ on the large chip (595 reads per ASL-DVS inference).

The RTL also supports a factorized (R = 1) store, a 20-bit base pattern plus one sign bit per timestep. It stores 20·N + T·N bits instead of 2,000·N, but loses accuracy, so the final chips do not use it.

**Scoring.** One score accumulator per class (11 / 12 bits). A top-2 tournament (two registered stages) tracks the leader and the runner-up. After timestep 99, the prediction register outputs the leader. Simulation-only checks assert, at every timestep, that the in-memory form gives exactly the XNOR-popcount scores.

### 4.10 Control (`snn_ctrl.sv`, `snn_top.sv`, `cim_neurohdc_top.sv`)

- **Top-level FSM:** IDLE → LOAD (weight image shift-in) → RUN → DONE.
- **Inside RUN, two concurrent FSMs:**
  - the **ingest** side: INGEST, DRAIN, HAND (waiting for the handoff), FIN;
  - the **scan** side: IDLE, MVM, then the drain wait, UPDATE, emit.
- **Handoff:** both sides hand over in the same cycle, when ingest has finished its timestep, the scan is idle, and the class query is not holding the scan.
- **Next recording:** `start_i` clears all per-sample state, while the weights and class image stay loaded. So recordings can run back to back, with only the `CFG_N_EVENTS` write between them.
- **Abort:** `abort_i` and the host's intake enable are registered at the chip boundary.

### 4.11 Clocking and power management

- **Gated domains:** separate gated clocks for the scan, the configuration registers and the HDC query, each enabled only while its stage works.
- **Clock gating:** synthesis clock gating at a group size of one flop, plus latch-based ICG cells (`clk_gate.sv`), plus hierarchical gating of the per-word registers (`clk_gate_tree.sv`).
- **Operand isolation:** the shift-accumulate network sees zeros except when its result is used.

Together these brought idle power to 0.226 / 0.296 mW at 0.9 V.

### 4.12 Host interface

| Port group | Purpose |
|---|---|
| `ev_valid_i` / `ev_aer_i` / `ev_ready_o`, `evx_*` | three AER event lanes |
| `cfg_we_i` / `cfg_addr_i` / `cfg_data_i` | configuration: per-neuron thresholds, event count n, geometry (reciprocal multiplier, AER field width), shared-threshold mode |
| `load_start_i`, `wl_valid_i` / `wl_data_i` | weight image shift-in: 32-bit words, 512 per macro |
| `cm_we_i` / `cm_sel_i` / `cm_addr_i` / `cm_data_i` | class image: class array, sign table or bias table (registered once on the large chip, `CM_PIPE`) |
| `start_i`, `abort_i`, `ingest_en_i` | run control |
| `pred_valid_o` / `pred_o`, `inf_done_o` | prediction |
| `spike_o`, `scores_o`, `top1_o` / `top2_o`, instrumentation counters | observability (spike rasters, scores, reads, cycles) |

## 5. Large-chip scale-up

The large chip uses the same blocks with wider parameters: 40 neurons, 320 columns, 80 channels, 12-bit counters, 24 classes, a 240 × 180 geometry and a 17-bit AER word. Pipeline registers at long paths keep both chips at 100 MHz. Each is a package switch, and none changes any spike or prediction. `AGREE_PIPE` is on in both chips; the others are on in the large chip only:

| Switch | What it does | Cycle cost |
|---|---|---|
| `AGREE_PIPE` | registers the per-class agree counts before the accumulate (both chips) | +1 cycle per timestep (+100 per inference) |
| `TOP2_QUARTERS` | four-quarter first stage of the top-2 tournament | none |
| `EXIT_CLK_FREE` | exit and prediction controller on the free-running clock | none |
| `LOCAL_QUERY_BUSY` | local copy of the query-busy flags (it models the packed class reads), plus one counter-set select per lane | none |
| `CM_PIPE` | class-image write port registered once | none (load time only) |
| `FAST_SCAN_ADD` | carry-save + Kogge-Stone lane sum in `count_mem` | none |
| `SA_PIPE` | `shift_accum` output registered; the drain waits one more cycle | +97 cycles per sample (+0.6 %) |

## 6. Analog design basis

- **Rows per read.** An end-to-end Monte Carlo of the 5-row packed read found **0 errors in 10 million reads** at device spread σ_lnG = 0.0453 and 0.066. It models log-normal devices, a per-row IR-drop gain over the whole-macro spread of 1.55 % (also 0 %, 2 % and 4 %), front-end noise at its design limit, and a validated Newton column solver. The worst read lands 0.72 half-steps from its level (1.0 would be an error). Errors appear only at σ_lnG = 0.08. This sets the 5-row limit for both the crossbar and the class array.
- **Front-end.** Channel noise is dominated by mismatch, which the per-column calibration removes. The 1 ns window comes from the noise and calibration residual, not from settling.
- **Columns per pass.** The supply cannot deliver a full-width read pulse, so 40 columns per pass (4 passes) keeps the decoupling near 1 nF.
- **Models.** The array uses NeuroSim, and the front-end ngspice with the PTM 45 nm LP model. The devices use the Stanford-PKU ReRAM compact model. The SRAMs use CACTI 7.

Details are in `phase1b_report.md`, `phase1c_report.md`, `phase1d_ii_report.md`, `phase1f_report.md` and `operating_point.md`.

## 7. Physical design

| | Small chip `E12` | Large chip `LC27` |
|---|---|---|
| Die | 489.8 × 788.1 µm | 666.4 × 1,355.8 µm |
| Floorplan | crossbar macro on top; digital region below, against its pin edge; bias SRAM and class array in a column hanging from the top of the region, under the crossbar, class-array pins facing the logic | crossbar macro on top; digital region below; counter-SRAM block raised to 85 % of the free height, next to the crossbar's row pins |
| Crossbar macro | 221,727 µm² | 417,820 µm² |
| Class array | 16,713 µm² | 80,332 µm² |
| Other macros | 24 count SRAMs (1,134 µm² each), bias SRAM (4,577 µm²) | 24 count SRAMs (1,174 µm² each), bias SRAM (20,192 µm²) |
| Standard cells | ≈ 69,700 µm² at utilisation 0.75 | ≈ 168,300 µm² at utilisation 0.33 |
| Timing at 100 MHz, slow corner (0.9 V, 125 °C) | setup +0.042 ns, hold +0.055 ns | setup +0.407 ns, hold +0.051 ns |
| Timing, fast corner (1.1 V, 0 °C) | setup +4.078 ns, hold +0.050 ns | setup +3.933 ns, hold +0.057 ns |

The flow is open-source: Yosys synthesis against the slow library, then OpenROAD floorplan, timing-driven placement, CTS and global route, and OpenSTA at both corners. Both chips have zero setup and hold violations.

## 8. Verification

- **Golden model.** A fixed-point Python model of the trained network is bit-exact against the float model. It exports per-timestep counts, X, V, spike rasters and scores.
- **Regressions.** The RTL matches it bit for bit in every timestep, over 7,720 recordings in Verilator:
  - 3 seeds × 240 DVS-Gesture;
  - 1,000 N-MNIST;
  - 3 seeds × 2,000 ASL-DVS.
- **Unit tests.** cocotb unit tests cover every block, on Verilator and Icarus.
- **Assertions.** Simulation assertions are always on, for example counter overflow, lane order, the identity of the in-memory score with the XNOR score, and the large chip's replicas against their originals.
