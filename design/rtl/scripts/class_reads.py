"""Class-array reads per inference, measured from a regression's spike rasters: sum over timesteps of max(1, ceil(|spikes_t| / S_CLASS)), S_CLASS = 5 (packed class reads).
   python design/rtl/scripts/class_reads.py w24_dvs_s0 w24_dvs_s1 w24_dvs_s2 w24_nm T_asl_s0 T_asl_s1 T_asl_s2
Reads results/hdc/<tag>.timesteps.jsonl.gz; writes results/hdc/class_reads.json (per tag: mean, and the reads of every sample)."""
from __future__ import annotations

import gzip
import json
import statistics
import sys
from collections import defaultdict
from pathlib import Path

S_CLASS = 5
RES = Path(__file__).resolve().parents[1] / "results" / "hdc"


def class_reads(tag: str) -> list[int]:
    per = defaultdict(int)
    with gzip.open(RES / f"{tag}.timesteps.jsonl.gz", "rt") as f:
        for line in f:
            d = json.loads(line)
            per[d["sample"]] += max(1, -(-bin(d["spikes"]).count("1") // S_CLASS))
    return [per[k] for k in sorted(per)]


def main() -> None:
    out_path = RES / "class_reads.json"
    out = json.loads(out_path.read_text()) if out_path.exists() else {}
    for tag in sys.argv[1:]:
        r = class_reads(tag)
        out[tag] = dict(mean=statistics.mean(r), samples=len(r), reads=r)
        print(f"{tag}: {len(r)} samples, mean class reads {statistics.mean(r):.2f}")
    out_path.write_text(json.dumps(out))


if __name__ == "__main__":
    main()
