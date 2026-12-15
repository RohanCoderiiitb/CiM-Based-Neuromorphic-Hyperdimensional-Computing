# Benchmarking brief

This is the brief for finding compute-in-memory (CiM) hyperdimensional computing (HDC) papers to benchmark against, plus the comparison table to fill in. Give it to an LLM with web search, together with [`architecture.md`](architecture.md) and [`ppa_results.md`](ppa_results.md).

## What to look for

Few papers will match us exactly, so look for these groups, best match first:

1. **CiM chips or designs that run HDC end to end** (encoding and classification) on ReRAM, PCM, FeFET or SRAM compute-in-memory.
2. **CiM HDC associative memory**: in-memory similarity search over class hypervectors. Many papers do only this step.
3. **SNN + HDC or neuromorphic chips for event cameras** (DVS-Gesture, N-MNIST, ASL-DVS), CiM or digital.
4. **ReRAM CiM SNN accelerators** evaluated on event-camera datasets.

From each paper, extract: technology node, memory device, silicon or simulation, datasets, accuracy, energy per inference (or per query), latency, throughput, area, clock frequency, supply voltage, hypervector dimension, and which steps are inside the memory.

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
- HyperSpike / HyperSpikeASIC (SNN + HDC, DVS workloads), IEEE TCAD.
- NeuroHDC (our reference design, a digital SNN + HDC ASIC), already compared in [`ppa_results.md`](ppa_results.md).

## Prompt to paste into an LLM with web search

```
I designed a 45 nm mixed-signal chip that classifies event-camera data with a spiking neural network plus hyperdimensional computing (HDC). The SNN multiply-accumulate runs in a 2T2R ReRAM crossbar, and the HDC comparison against the class patterns runs in a ReRAM class array that shares the crossbar's sense channels. There are two chips from one RTL: a small chip (DVS-Gesture, N-MNIST) and a large chip (ASL-DVS). The attached docs have the architecture and results.

Find 8-15 peer-reviewed papers (2016-2026) I should benchmark against, in this priority order: (1) compute-in-memory chips or designs running HDC end to end, (2) compute-in-memory HDC associative memories, (3) SNN+HDC or neuromorphic chips for event-camera datasets (DVS-Gesture, N-MNIST, ASL-DVS), (4) ReRAM CiM SNN accelerators on event-camera datasets.

For each paper give: full citation with a working link (DOI or arXiv), venue, year, technology node, memory device, silicon or simulation, datasets, accuracy, energy per inference or per query, latency, throughput, area, clock, supply voltage, hypervector dimension, and which steps run in memory. Quote numbers only from the paper itself; write "not reported" when it is missing, and never estimate. Then scale energy and area to 45 nm with Stillmaker & Baas, show the scaling factors, and say for each paper whether its energy is end to end or one step only.

Return a single table, then a short paragraph on where my chip is ahead, where it is behind, and which comparisons are not like-for-like.
```

## Comparison table

Our rows are filled in. Add one row per paper as it is verified; the energy and area columns are after scaling to 45 nm.

| Work | Node / device | Silicon or sim | Dataset | Accuracy | Energy per inference (µJ, 45 nm) | Latency | Throughput (inferences/s) | Area (mm², 45 nm) | In memory |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Ours, small chip | 45 nm / 2T2R ReRAM | layout + sim | DVS-Gesture | 80.42 % | 2.97 | 1.38 ms | 724 | 0.385 | SNN MAC, HDC class comparison |
| Ours, small chip | 45 nm / 2T2R ReRAM | layout + sim | N-MNIST | 95.00 % | 0.193 | 73.1 µs | 13,681 | 0.385 | SNN MAC, HDC class comparison |
| Ours, large chip | 45 nm / 2T2R ReRAM | layout + sim | ASL-DVS | 88.02 % | 0.849 | 164.9 µs | 6,064 | 0.904 | SNN MAC, HDC class comparison |
| | | | | | | | | | |
| | | | | | | | | | |
| | | | | | | | | | |
