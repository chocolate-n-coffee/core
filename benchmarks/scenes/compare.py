"""Compare all runs of two scene CSVs and flag regressions on the same host."""
import argparse
import csv
from statistics import median

parser = argparse.ArgumentParser()
parser.add_argument("base")
parser.add_argument("candidate")
parser.add_argument("--max-regression", type=float, help="fail above this percent increase in median intervals")
parser.add_argument("--max-p95-regression", type=float, help="fail above this percent increase in median run p95")
args = parser.parse_args()

def read(path):
    groups = {}
    with open(path) as file:
        for row in csv.DictReader(file):
            if row["frames"] != "60":
                raise ValueError(f"Incomplete trace in {path}: {row}")
            key = row["scene"]
            group = groups.setdefault(key, {})
            if row["round"] in group:
                raise ValueError(f"Duplicate round in {path}: {row}")
            group[row["round"]] = row
    if set(groups) != {"chat", "springs", "graph", "dash5", "dash20"}:
        raise ValueError(f"Missing or unexpected scene in {path}")
    return groups

base, candidate = read(args.base), read(args.candidate)
failed = False
print("scene runs base_p50_ms new_p50_ms change_pct base_p95_ms new_p95_ms p95_change_pct worst_ms")
for name in sorted(base):
    if base[name].keys() != candidate[name].keys():
        raise ValueError(f"Unmatched rounds for {name}")
    before = median(float(r["p50_ms"]) for r in base[name].values())
    rows = candidate[name].values()
    after = median(float(r["p50_ms"]) for r in rows)
    change = (after/before-1)*100
    before_p95 = median(float(r["p95_ms"]) for r in base[name].values())
    after_p95 = median(float(r["p95_ms"]) for r in rows)
    p95_change = (after_p95 / before_p95 - 1) * 100
    print(name, len(rows), before, after, round(change, 2), before_p95, after_p95,
          round(p95_change, 2), max(float(r["max_ms"]) for r in rows))
    failed |= args.max_p95_regression is not None and p95_change > args.max_p95_regression
    failed |= args.max_regression is not None and change > args.max_regression
raise SystemExit(int(failed))
