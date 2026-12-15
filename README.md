# CiM-Based Neuromorphic Hyperdimensional Computing

A 45 nm mixed-signal accelerator that classifies event-camera (DVS) recordings using a spiking neural network (SNN) followed by hyperdimensional computing (HDC). Both compute-heavy steps run in ReRAM compute-in-memory arrays:
- the SNN multiply-accumulate, in a 2T2R crossbar;
- the HDC comparison against the stored class patterns, in a class array that shares the crossbar's sense channels.

Counting, control and scoring are synthesisable SystemVerilog. The design is taken from algorithm to layout with open-source tools: Yosys, OpenROAD, OpenSTA, ngspice, NeuroSim and CACTI 7.

Two chips are built from one RTL:
- a **small chip** that runs DVS-Gesture and N-MNIST without any hardware change;
- a **large chip** for ASL-DVS, which is a direct scale-up of it.

Both run at 100 MHz with zero setup and hold violations, and the RTL is bit-exact against a fixed-point golden model on 7,720 test recordings.

## Architecture contributions

- **Packed-row crossbar reads.** Five independent row decoders and a dispatcher gather up to 5 active rows of one count bit-plane, wherever they are in the array, into a single analog read. This cuts crossbar reads by 2.7× on DVS-Gesture compared with fixed row groups. An end-to-end Monte Carlo (device variation, wire IR drop, front-end noise) finds 0 errors in 10 million reads.
- **HDC classification in memory, on the SNN's own sense path.** The class hypervectors sit in a ReRAM array read with the same 5-row packed reads, driven only by the neurons that spiked. It shares the crossbar's sense channels and decoupling, and is read while the crossbar is otherwise idle, so it needs no front end of its own. An exact identity, agree = n − |s| − |c| + 2q, turns each AND-popcount into the HDC agree score.
- **Shared current-mode sensing.** Current-conveyor sense channels are shared across columns (4 passes), with per-column calibration trims, instead of an ADC per column.
- **Lane-private, ping-pong event counters.** Three AER lanes each own a copy of the 512 counters in SRAM. One set counts timestep t + 1 while the other is scanned for timestep t, and dirty flags skip empty blocks.
- **One RTL, two chips.** The small chip runs two datasets with no hardware change. The large chip (40 neurons, 24 classes) is generated from the same RTL with package parameters only.

## Results

45 nm, 100 MHz. The figures come from post-layout timing (global route) and gate-level SAIF power. Energy is quoted with the digital logic at 0.9 V (the timing sign-off corner) and the analog arrays at 1.1 V. The full tables and method are in [`reports/ppa_results.md`](reports/ppa_results.md).

### Headline metrics

| Chip | Dataset | Accuracy | Energy / inference (0.9 V) | Energy / inference (1.1 V) | Latency | Throughput | Area |
|---|---|---|---|---|---|---|---|
| Small (`SM3`) | DVS-Gesture | 80.42 % | 2.97 µJ | 3.69 µJ | 1.381 ms | 724 inf/s | 0.3851 mm² |
| Small (`SM3`) | N-MNIST | 95.00 % | 0.193 µJ | 0.234 µJ | 73.1 µs | 13,681 inf/s | 0.3851 mm² |
| Large (`LC27`) | ASL-DVS | 88.02 % | 0.849 µJ | 1.031 µJ | 164.9 µs | 6,064 inf/s | 0.9035 mm² |

N-MNIST accuracy is measured with that dataset's unfactorized class image; see [`reports/ppa_results.md`](reports/ppa_results.md) for which build each number comes from.

### Efficiency

| | DVS-Gesture | N-MNIST | ASL-DVS |
|---|---|---|---|
| Inferences per joule (0.9 V) | 0.337 M | 5.19 M | 1.18 M |
| Average power while classifying | 2.15 mW | 2.64 mW | 5.15 mW |
| Idle power (0.9 V) | 0.229 mW | 0.229 mW | 0.296 mW |
| Inferences/s per mm² | 1,880 | 35,525 | 6,712 |
| Energy-delay product | 4.10 nJ·s | 0.0141 nJ·s | 0.140 nJ·s |

### Against NeuroHDC (scaled to 45 nm by its authors)

| | Small chip, DVS-Gesture | Small chip, N-MNIST | Large chip, ASL-DVS |
|---|---|---|---|
| Energy (0.9 V) | 2.97 vs 3.01 µJ (−1.4 %) | 0.193 vs 0.315 µJ (−38.8 %) | 0.849 vs 1.034 µJ (−17.9 %) |
| Area | 0.3851 vs 0.399 mm² (−3.5 %) | 0.3851 vs 0.399 mm² (−3.5 %) | 0.9035 vs 1.182 mm² (−23.6 %) |
| Latency | 1.381 vs 1.8 ms (−23.3 %) | 73.1 vs 80.77 µs (−9.5 %) | 164.9 vs 280.2 µs (−41.2 %) |
| Accuracy | 80.42 vs 87.5 % | 95.00 vs 97.28 % | 88.02 vs 89.38 % |

### Area, timing and energy breakdown

| | Small chip `SM3` | Large chip `LC27` |
|---|---|---|
| Die | 489.8 × 786.3 µm = 0.3851 mm² | 666.4 × 1,355.8 µm = 0.9035 mm² |
| Crossbar macro | 0.2217 mm² | 0.4178 mm² |
| Class array | 0.0010 mm² | 0.0803 mm² |
| Count SRAMs (24) | 0.0272 mm² | 0.0282 mm² |
| Standard cells (post-route) | ≈ 0.070 mm² | ≈ 0.168 mm² |
| Slow corner (0.9 V, 125 °C): setup / hold slack | +0.126 / +0.051 ns | +0.407 / +0.051 ns |
| Fast corner (1.1 V, 0 °C): setup / hold slack | +4.032 / +0.050 ns | +3.933 / +0.057 ns |

| Energy per inference at 0.9 V (µJ) | DVS-Gesture | N-MNIST | ASL-DVS |
|---|---|---|---|
| Crossbar reads | 1.037 | 0.093 | 0.408 |
| Scan-side digital | 0.758 | 0.073 | 0.350 |
| Event ingest | 0.854 | 0.009 | 0.022 |
| Clock and leakage | 0.316 | 0.017 | 0.049 |
| Class-array reads | 0.0016 | 0.0009 | 0.019 |
| **Total** | **2.97** | **0.193** | **0.849** |

## Architecture at a glance

```
AER events (3 lanes/cycle) -> address generation -> ping-pong event counters (24 SRAMs)
   -> packed-row scan (<= 5 active rows per read) -> ReRAM crossbar -> shared sense channels
   -> shift-accumulate -> integrate-and-fire neurons -> spike vector (one per timestep)
   -> class array read in memory (same channels) -> per-class scores -> top-2 -> prediction after 100 timesteps
```

| | Small chip | Large chip |
|---|---|---|
| Classes / neurons | 10 / 20 | 24 / 40 |
| Crossbar / sense channels | 512 × 160 / 40 | 512 × 320 / 80 |
| Class store | factorized (base pattern + per-timestep sign) | full patterns + per-timestep bias table |
| Counter width | 11 bits | 12 bits |

The full description is in [`reports/architecture.md`](reports/architecture.md).

## Use

The design targets always-on, near-sensor event-vision classification for battery-powered edge devices, where microjoule-per-inference energy and milliwatt power matter. It consumes the camera's AER event stream directly, with no frames built and nothing sent off-chip. Examples:
- **Touchless gesture interfaces:** AR/VR headsets, wearables, smart-home panels and in-car controls (DVS-Gesture).
- **Sign-language recognition** for assistive communication devices (ASL-DVS).
- **Neuromorphic benchmarking** of event-based classifiers (N-MNIST).

## Documentation map (for writing the paper)

| Paper section | Source |
|---|---|
| Architecture and dataflow | [`reports/architecture.md`](reports/architecture.md) |
| Results, PPA tables, comparison with NeuroHDC | [`reports/ppa_results.md`](reports/ppa_results.md) |
| Implementation, verification, reproduction | [`IMPLEMENTATION_README.md`](IMPLEMENTATION_README.md) |
| Related work and benchmarking | [`reports/benchmarking_brief.md`](reports/benchmarking_brief.md) |
| Analog design: device, array, sense front-end | [`reports/phase1a_report.md`](reports/phase1a_report.md) to [`reports/phase1f_report.md`](reports/phase1f_report.md), [`reports/crossbar_netlist.md`](reports/crossbar_netlist.md) |
| Algorithm, golden model, class-HV factorization | [`reports/phase0_report.md`](reports/phase0_report.md), [`reports/phase234_report.md`](reports/phase234_report.md) |
| Figures | [`figures/`](figures/), listed in [`figures/README.md`](figures/README.md) |
| Report index and history | [`reports/README.md`](reports/README.md) |

## Repository layout

| Folder | Contents |
|---|---|
| [`reports/`](reports/) | the architecture, the PPA results, every phase report, and superseded versions in `archive/` |
| [`figures/`](figures/) | paper figures (PNG / PDF / SVG with source CSVs and captions) |
| [`design/rtl/`](design/rtl/) | the RTL, testbenches, regression scripts and the physical-design / power flow (`synth/opt/`) |
| [`design/rtl_large/`](design/rtl_large/) | the large chip's RTL, generated from `design/rtl/` |
| [`design/reference_model/`](design/reference_model/) | the fixed-point golden model, checkpoints and test vectors |
| [`design/crossbar/`](design/crossbar/README.md) | the crossbar's design sheet and SPICE netlist |
| [`studies/crossbar/`](studies/crossbar/) | analog simulations and models: device, array, front-end, energy and area, Monte Carlo |
| [`studies/algorithm/`](studies/algorithm/) | training: NeuroHDC reimplementation, factorized class hypervectors, more datasets |
| `datasets/` | event datasets and binned caches (not in git) |

## Reproducing the results

[`IMPLEMENTATION_README.md`](IMPLEMENTATION_README.md) gives the exact commands:
1. **Regenerate the large chip's RTL:** `venv/bin/python design/rtl/scripts/make_large_rtl.py`.
2. **Bit-exact regressions:** `design/rtl/scripts/run_hdc_regression.py` (section 3).
3. **Layout:** `design/rtl/synth/opt/run_flow.py` plus OpenROAD (section 5).
4. **SAIF power and energy:** `power2.py`, `power_prof.py`, `refit.py`, `energy_v2.py` (section 6).

## Project history

| Phase | What it settled | Report |
|---|---|---|
| 0 | fixed-point reference model, golden vectors | [phase0](reports/phase0_report.md) |
| 1A | device values, access transistor, validated solver | [phase1a](reports/phase1a_report.md) |
| 1B | margin budget, wire IR, drift, rows per group | [phase1b](reports/phase1b_report.md) |
| 1C | the full 512 × 160 array | [phase1c](reports/phase1c_report.md) |
| 1D | the write path, compact model, device spread | [phase1d_i](reports/phase1d_i_report.md), [phase1d_ii](reports/phase1d_ii_report.md) |
| 1E | the SNN RTL | [phase1e](reports/phase1e_report.md) |
| 1F | the sense front-end and read timing | [phase1f](reports/phase1f_report.md) |
| 2–4 | HDC query (both class-HV mappings), integration | [phase234](reports/phase234_report.md) |
| 5 | first synthesis and PPA | [phase5_ppa](reports/phase5_ppa.md) |
| Optimisation | digital energy, open-source flow, operating point | [digital_energy](reports/digital_energy.md), [optimised_ppa](reports/optimised_ppa.md), [operating_point](reports/operating_point.md) |
| Final | packed reads, in-memory class array, small and large chips | [architecture](reports/architecture.md), [ppa_results](reports/ppa_results.md) |

## Environment

- **Python:** the repository venv (`venv/`, not in git), with numpy, scipy, matplotlib, pytest and torch. `design/rtl/requirements.txt` covers the RTL flow.
- **RTL:** Verilator 5.054, Icarus Verilog 13, Yosys 0.71, Verible, cocotb.
- **Layout and timing:** OpenROAD built from source, OpenSTA.
- **Circuit simulation:** ngspice (≥ 38 for the compact model) and OpenVAF for Phase 1D-ii. `studies/crossbar/spice/osdi.py` finds both on PATH or through `nix-shell -p openvaf ngspice`.
- **Memory models:** NeuroSim, CACTI 7.
