"""Compare the native and SDL builds of the same Hello application."""
import argparse
import csv
import statistics
import subprocess
from pathlib import Path

parser = argparse.ArgumentParser()
parser.add_argument("--before", type=Path)
parser.add_argument("--after", type=Path)
parser.add_argument("--out", type=Path, default=Path("build/backends.csv"))
args = parser.parse_args()
if bool(args.before) != bool(args.after):
    parser.error("Provide both --before and --after")
binaries = {"appkit": "build/hello-appkit", "sdl": "build/hello-sdl"}
if args.before:
    binaries = {"before": args.before, "after": args.after}
samples = {name: [] for name in binaries}
with args.out.open("w", newline="") as file:
    writer = csv.writer(file,lineterminator="\n")
    writer.writerow(["round","backend","window_ms","footprint_MiB","rss_MiB","cpu_percent","peak_MiB","sample_ms"])
    for i in range(7):
        for name in list(samples)[::1 if i%2 else -1]:
            output = subprocess.check_output(["build/measure",binaries[name]], text=True)
            row = list(map(float, output.strip().splitlines()[-1].split(",")))
            writer.writerow([i,name,*row])
            if i:
                samples[name].append(row)
for name, rows in samples.items():
    print(name, [round(statistics.median(column),2) for column in zip(*rows)])
