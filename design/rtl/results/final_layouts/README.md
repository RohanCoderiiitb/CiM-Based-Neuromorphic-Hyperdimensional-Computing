# Final layouts: key outputs

Copies of the outputs behind every reported PPA number, for the two final layouts:
- `E12/`: the small chip (full class store; DVS-Gesture and N-MNIST);
- `LC27/`: the large chip (ASL-DVS).

The full run directories are in `design/rtl/synth/work/opt/<tag>/`, which is not in git because of its size.

| File | Contents |
|---|---|
| `summary_groute.txt` | setup and hold WNS / TNS at the slow (0.9 V, 125 C) and fast (1.1 V, 0 C) corners, global-route parasitics |
| `endpoints_groute.rpt`, `path_groute.rpt` | the worst setup endpoints and the worst path |
| `fp.tcl` | floorplan parameters, including the die size (`DIE_W`, `DIE_H`) |
| `macro_lef/` | macro abstracts: crossbar, class array, count and bias SRAMs (sizes in `SIZE ... BY ...`) |
| `power2_groute_idle.json`, `power2_groute_slow_idle.json` | the SAIF power windows and the fitted energy model, fast and slow library |
| `idle_power_fast.rpt`, `idle_power_slow.rpt` | idle power (intake closed), which anchors the per-cycle energy term |
| `energy_fast_idle.json`, `energy_slow_idle.json` | energy per inference applied to the bit-exact regressions (`w24_*` small chip, `T_asl_*` large chip); add the class-array reads as described in `reports/ppa_results.md` |

How these were produced: [`IMPLEMENTATION_README.md`](../../../../IMPLEMENTATION_README.md), sections 5 and 6.
