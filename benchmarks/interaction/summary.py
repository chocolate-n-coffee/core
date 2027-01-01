"""Summarize run.py output without treating incomplete runs as zero time."""
import argparse
import csv
import math
from pathlib import Path
from statistics import median

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("csv", type=Path)
parser.add_argument("--max-gap-ms", type=float, help="fail on missing CNC rounds or a longer measured CNC interval")
args = parser.parse_args()
if args.max_gap_ms is not None and not (0 < args.max_gap_ms < math.inf):
    parser.error("the gap limit must be finite and positive")

with args.csv.open() as f:
    rows = list(csv.DictReader(f))
metrics = ("p50_ms", "p95_ms", "p99_ms", "cpu_ms")
print("trace app complete/attempted", *metrics, "worst_ms")
for mode, app in sorted({(r["workload"], r["app"]) for r in rows}):
    group = [r for r in rows if r["workload"] == mode and r["app"] == app]
    warm = [r for r in group if int(r["round"]) == 0]
    measured = [r for r in group if int(r["round"]) > 0]
    valid = [r for r in measured if r["p50_ms"]]
    stats = [round(median(float(r[k]) for r in valid), 3) for k in metrics] if valid else []
    print(mode, app, f"{len(valid)}/{len(measured)}", *stats,
          max((float(r["max_ms"]) for r in valid), default="unavailable"),
          "warmup", f"{sum(bool(r['p50_ms']) for r in warm)}/{len(warm)}")

if args.max_gap_ms is not None:
    for mode in ("scroll", "typing"):
        group = [r for r in rows if r["workload"] == mode and r["app"] == "CNC" and int(r["round"]) > 0]
        if not group or any(not r["max_ms"] for r in group):
            raise SystemExit(f"Incomplete CNC {mode} trace")
        for r in group:
            if not 0 < float(r["max_ms"]) <= args.max_gap_ms:
                raise SystemExit(f"CNC {mode} round {r['round']} exceeded {args.max_gap_ms} ms")
