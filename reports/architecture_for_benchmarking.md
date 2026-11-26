# CiM-NeuroHDC: Architecture Description for Benchmarking

Nov 24, 2026 · temporary working doc (copy of the claude.ai doc)

## Purpose

This is a temporary working doc with two jobs. First, it describes our mixed-signal chip in plain language, block by block. Second, it gives an LLM (or a person) enough context to find compute-in-memory (CiM) hyperdimensional computing (HDC) papers to benchmark against, and to fill in the comparison table at the end.

All numbers are from our own simulations and layouts. Energy is provisional: it uses global-route wiring estimates, not a fully detail-routed layout.

## The chip in one paragraph

CiM-NeuroHDC is a 45 nm mixed-signal chip that classifies recordings from event cameras (also called DVS cameras: sensors that report pixel brightness changes instead of full frames). A spiking neural network (SNN) turns the event stream into spike patterns, and a hyperdimensional computing (HDC) classifier compares those patterns with stored class patterns. The heavy multiply-accumulate work of the SNN runs inside a ReRAM crossbar (an analog compute-in-memory array). Counting, control and scoring run in digital logic. The chip runs at 100 MHz with zero timing violations, and its output is bit-exact against a software golden model.

| Chip | Dataset | Footprint (mm²) | Energy per inference (µJ) | Latency per inference | Accuracy |
| --- | --- | --- | --- | --- | --- |
| Small | DVS-Gesture (10 classes) | 0.385 | 2.97 | 1.38 ms | 80.42 % |
| Small | N-MNIST (10 classes) | 0.385 | 0.193 | 73.1 µs | 95.00 % |
| Large | ASL-DVS (24 classes) | 0.904 | 0.849 | 164.9 µs | 88.02 % |

Energy is with the digital logic at 0.9 V and the crossbar at 1.1 V. With the digital logic at 1.1 V, it is 3.69, 0.234 and 1.031 µJ respectively. Throughput, back to back: 724, 13,681 and 6,064 inferences/s.

## How data flows through the chip

![Data flow through the chip, one timestep](architecture_dataflow.png)

```
Event camera -> 512 counters -> Read dispatcher -> ReRAM crossbar   (crossbar: analog)
  (brighter/     (3 lanes,       (up to 5 on-rows   (512 x 160 2T2R,
   darker events) ping-pong,      per bit-plane      SNN weights)
                  24 SRAMs)       read)                   |
                                                          v
Predicted class <- HDC classifier <- Neurons <- Sense front-end     (sense: analog)
  (after 100       (spikes vs        (shift-add    (40 shared channels,
   timesteps)       class bits)       bit-planes,   level 0-5 per column)
                                      20 IF neurons)
```

This loop runs once per timestep, 100 times per recording. While timestep t is scanned (dispatcher to classifier), the other counter set is already counting timestep t + 1.

## Block by block

Numbers here are for the small chip; the large chip's differences are in the next section.

### 1. Input: from camera events to 512 counters

Each event says "pixel (x, y) got brighter" or "got darker". The chip groups pixels into a 16 × 16 grid of squares; for the 128 × 128 DVS-Gesture camera, each square is 8 × 8 pixels. Each square has two counters, one for brighter and one for darker events: 16 × 16 × 2 = **512 counters**. These 512 counts are the SNN's input vector.

A recording is cut into **100 timesteps** with an equal number of events in each. Counters are cleared every timestep, so each counter holds "how many events this square and polarity produced in this timestep" (at most 2,047; 11 bits). Other sensor sizes (34 × 34 for N-MNIST, 240 × 180 for ASL-DVS) are mapped onto the same grid by a lookup table.

### 2. Counter storage (digital, SRAM)

Events arrive fast (DVS-Gesture averages about 407,000 events per recording), so the chip accepts **up to 3 events per clock cycle** on 3 parallel lanes. Each lane has its own private copy of the 512 counters, so lanes never fight over the same memory. Each copy is split into 4 small SRAMs of 128 counters, giving 3 lanes × 4 = 12 SRAMs.

There are **two sets** of these (ping-pong): while one set counts the events of timestep t + 1, the other set is read out for timestep t. Total: 24 small SRAM macros. A "dirty" flag per block of 8 counters records which blocks saw any event, so empty blocks are skipped at read-out.

### 3. Bit-planes: turning counts into on/off rows

A crossbar row can only be on or off, but a count is a number up to 2,047. So each count is split into its 11 binary digits (bit-planes). For bit-plane b, row i is switched on if bit b of counter i is 1. The crossbar computes the weighted sum for that bit-plane, and the digital side multiplies it by 2^b (a shift) and adds the bit-planes together. This gives exactly the weights × counts product the SNN needs.

### 4. The ReRAM crossbar (analog compute-in-memory)

The crossbar stores the SNN weights: 512 rows (one per input counter) × 160 columns (20 neurons × 8 bits per weight). Each weight bit is one 2T2R cell: two transistors and two ReRAM devices storing the bit as a differential pair, which tolerates device variation better than one device. When some rows are switched on, each column's current equals the number of on rows whose cell stores a 1. Sense circuits convert that current to a small integer.

### 5. Packed-row reads (our main architectural idea)

Switching on many rows at once is cheaper per row, but device noise limits how many can be read reliably. Our Monte Carlo study fixed the safe limit at **5 rows per read**.

In a plain design, rows are read in fixed groups, and most groups have only 1 or 2 rows that need to be on, which wastes reads. Instead, the chip has **5 independent row decoders**, and a small dispatcher collects up to 5 rows that need to be on, wherever they are, into one read. A read never mixes bit-planes, and never mixes the 4 quarters of the array (128 rows each); a quarter change or the end of the scan sends a partly full read. This cut DVS-Gesture crossbar reads from about 28,000 to 10,300 per recording (2.7× fewer).

### 6. Sense front-end (analog-to-digital)

Each read gives a small count per column (0 to 5). Instead of a full ADC per column, the chip uses **40 shared current-mode sense channels**. A regulated current conveyor holds the column at a fixed voltage, and comparators decide the level. The 160 columns are read through the 40 channels in 4 passes. Transistor mismatch, not thermal noise, is the main error, so each column has a two-parameter calibration trim.

### 7. SNN neurons (digital)

There are 20 integrate-and-fire neurons. Each timestep, a neuron adds its weighted input to its membrane value; if the value reaches its threshold, the neuron spikes and resets to zero. There is no leak. The output of each timestep is a 20-bit spike vector.

### 8. HDC classifier

Each class has a stored pattern of 100 timesteps × 20 bits. Each timestep, the chip counts how many of the 20 spike bits agree with each class's bits for that timestep (an XNOR-popcount) and adds it to that class's score. After 100 timesteps, the class with the highest score wins. There is no early exit: every recording runs all 100 timesteps.

In the small chip, each class pattern is stored compactly as one 20-bit base pattern plus one flip bit per timestep. The base patterns sit in a small ReRAM class array that shares the main crossbar's sense channels, read with the same 5-row packed reads. The agree count is rebuilt digitally with the identity agree = 20 − |spikes| − |class bits| + 2 × (spikes that match a 1 in the class bits).

### 9. Control and power saving

The scan of timestep t (crossbar reads, neuron updates, HDC update) runs while the counters fill for timestep t + 1. The chip has separate gated clock domains for scanning, configuration and HDC, so idle parts get no clock. This cut idle power about 4×.

## Small chip and large chip

Both chips come from the same RTL. The large chip is generated by changing package parameters only, never by hand edits. One small chip handles both DVS-Gesture and N-MNIST without any change to the hardware.

| | Small chip | Large chip |
| --- | --- | --- |
| Datasets | DVS-Gesture, N-MNIST | ASL-DVS |
| Classes | 10 | 24 |
| SNN neurons | 20 | 40 |
| Crossbar | 512 × 160 | 512 × 320 |
| Sense channels | 40 | 80 |
| Counter width | 11 bits | 12 bits (ASL-DVS counts reach 3,913) |
| Class pattern storage | compact (base pattern + flip bits) in a small ReRAM array, 0.001 mm² | full patterns (100 timesteps × 40 × 24 bits) in a ReRAM class array read the same way, 0.080 mm², plus a 128 × 144-bit SRAM bias table |
| Footprint | 0.385 mm² (490 × 786 µm) | 0.904 mm² (666 × 1,356 µm) |
| Crossbar macro area | 0.222 mm² | 0.418 mm² |

The large chip stores full class patterns because the compact form reaches only about 64.5 % validation accuracy on 24 classes. It reads them exactly like the small chip: packed reads of at most 5 spiking rows through the crossbar's shared sense channels, giving an AND-popcount q per class. A per-timestep bias table (the number of 1s in each class pattern at timestep t) turns q into the agree count: agree = 40 − |spikes| − bias + 2q. The large chip is therefore a direct scale-up of the small chip.

## Where the energy goes

The headline numbers are in the summary table above. On DVS-Gesture, the crossbar uses about a third of the energy and counting incoming events uses another quarter, because DVS-Gesture recordings are long (about 407,000 events). ASL-DVS recordings are short (about 21,500 events), so the crossbar and the scan dominate there.

| Part (energy per inference, µJ) | DVS-Gesture, small chip | ASL-DVS, large chip |
| --- | --- | --- |
| Crossbar reads (analog, 1.1 V) | 1.04 (10.3k reads × 100.3 pJ) | 0.408 (2,138 reads × 190.9 pJ) |
| Scan-side digital (shift-add, neurons, HDC) | 0.76 | 0.350 |
| Event counting (ingest) | 0.85 | 0.022 |
| Clock and leakage (per-cycle baseline) | 0.32 | 0.049 |
| Class-array reads (analog) | 0.0016 | 0.019 (595 reads × 32.5 pJ) |
| **Total** | **2.97** | **0.849** |

Throughput, with no gap between recordings: 724 recordings/s on DVS-Gesture, 13,681/s on N-MNIST and 6,064/s on ASL-DVS.

Timing at 100 MHz (global route): small chip, slow corner (0.9 V, 125 °C) setup slack +0.126 ns and hold +0.051 ns, fast corner (1.1 V, 0 °C) setup +4.032 ns and hold +0.050 ns; large chip, slow corner setup +0.407 ns and hold +0.051 ns, fast corner setup +3.933 ns and hold +0.057 ns. Zero violations on both.

## How the numbers were obtained

Everything uses open-source tools and a 45 nm process. Comparing with other papers needs this, because many report silicon measurements while ours are simulation and layout results.

- **Digital logic:** SystemVerilog RTL, synthesized with Yosys and placed and routed with OpenROAD. Timing is checked with OpenSTA at both corners.
- **Digital power:** gate-level simulation of the laid-out netlist on real recordings. Switching activity (SAIF files) and wiring parasitics go into OpenSTA.
- **Crossbar area and energy:** NeuroSim for the array, plus our own model of the sense front-end and the decoupling capacitance.
- **Counter SRAMs and the large chip's bias table:** CACTI 7 models.
- **Analog circuits:** transistor-level ngspice simulations with the PTM 45 nm low-power model. A Newton mesh solver, checked against ngspice, models the wire resistance in the crossbar.
- **Read reliability:** an end-to-end Monte Carlo of the 5-row packed read with device variation, wire IR drop and front-end noise found **0 errors in 10 million reads**.
- **Correctness:** the RTL matches a fixed-point golden model bit for bit, on Verilator and Icarus, over 1,960 test recordings.

Caveats for a fair comparison:

- Energy uses global-route parasitics; detail routing is not finished.
- The 0.9 V numbers use the slow-corner library, which is pessimistic.
- A few analog parts are assumed rather than designed, for example the analog multiplexer and decoder areas.

## Benchmarking brief

The professor asked for a comparison against existing CiM-based HDC work. Few papers will match us exactly, so look for these groups, best match first:

1. **CiM chips or designs that run HDC end to end** (encoding and classification) on ReRAM, PCM, FeFET or SRAM compute-in-memory.
2. **CiM HDC associative memory**: in-memory similarity search over class hypervectors. Many papers do only this step.
3. **SNN + HDC or neuromorphic chips for event cameras** (DVS-Gesture, N-MNIST, ASL-DVS), CiM or digital.
4. **ReRAM CiM SNN accelerators** evaluated on event-camera datasets.

From each paper, extract: technology node, memory device, silicon or simulation, datasets, accuracy, energy per inference (or per query), latency, area, clock frequency, supply voltage, hypervector dimension, and which steps are inside the memory.

Rules for a fair comparison:

- Scale energy and area to 45 nm with Stillmaker & Baas (as NeuroHDC did), and say so.
- Note whether a number is measured silicon or simulation.
- Note whether the energy is end to end (sensor events in, class out) or one step only, such as the associative search.
- Where the datasets differ (many HDC papers use ISOLET, UCI-HAR or language data), compare efficiency, not accuracy.

Starting points recalled from memory, **not yet verified**; confirm each before use:

- Karunaratne et al., "In-memory hyperdimensional computing", Nature Electronics, 2020 (PCM).
- Li et al., "Hyperdimensional computing with 3D VRRAM in-memory kernels", IEDM 2016 (ReRAM).
- Wu et al., "Brain-inspired computing exploiting carbon nanotube FETs and resistive RAM: hyperdimensional computing case study", ISSCC 2018.
- Imani et al., "Exploring hyperdimensional associative memory", HPCA 2017.
- Kazemi et al., "MIMHD: accurate and efficient hyperdimensional inference using multi-bit in-memory computing", ISLPED 2021 (FeFET).
- NeuroHDC (our reference design, a digital SNN + HDC ASIC), already compared in reports/final_design.md.

Prompt to paste into an LLM with web search, together with this doc:

```
I designed a 45 nm mixed-signal chip that classifies event-camera data with a spiking neural network plus hyperdimensional computing (HDC). The SNN multiply-accumulate runs in a 2T2R ReRAM crossbar; the HDC classifier is digital, with a small ReRAM class array. The attached doc has the architecture and results.

Find 8-15 peer-reviewed papers (2016-2026) I should benchmark against, in this priority order: (1) compute-in-memory chips or designs running HDC end to end, (2) compute-in-memory HDC associative memories, (3) SNN+HDC or neuromorphic chips for event-camera datasets (DVS-Gesture, N-MNIST, ASL-DVS), (4) ReRAM CiM SNN accelerators on event-camera datasets.

For each paper give: full citation with a working link (DOI or arXiv), venue, year, technology node, memory device, silicon or simulation, datasets, accuracy, energy per inference or per query, latency, area, clock, supply voltage, hypervector dimension, and which steps run in memory. Quote numbers only from the paper itself; write "not reported" when it is missing, and never estimate. Then scale energy and area to 45 nm with Stillmaker & Baas, show the scaling factors, and say for each paper whether its energy is end to end or one step only.

Return a single table, then a short paragraph on where my chip is ahead, where it is behind, and which comparisons are not like-for-like.
```

## Comparison table

Our rows are filled in. Add one row per paper as it is verified; energy and area columns are after scaling to 45 nm.

| Work | Node / device | Silicon or sim | Dataset | Accuracy | Energy per inference (µJ, 45 nm) | Latency | Area (mm², 45 nm) | In memory |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Ours, small chip | 45 nm / 2T2R ReRAM | layout + sim | DVS-Gesture | 80.42 % | 2.97 | 1.38 ms | 0.385 | SNN MAC, HDC class bits |
| Ours, small chip | 45 nm / 2T2R ReRAM | layout + sim | N-MNIST | 95.00 % | 0.193 | 73.1 µs | 0.385 | SNN MAC, HDC class bits |
| Ours, large chip | 45 nm / 2T2R ReRAM | layout + sim | ASL-DVS | 88.02 % | 0.849 | 164.9 µs | 0.904 | SNN MAC, HDC class bits |
| | | | | | | | | |
| | | | | | | | | |
| | | | | | | | | |
