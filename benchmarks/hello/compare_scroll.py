"""Alternate two retained Workbench scroll test binaries on an unlocked Mac."""
import argparse
import csv
from pathlib import Path
import re
import statistics
import subprocess

parser = argparse.ArgumentParser()
parser.add_argument("before", type=Path)
parser.add_argument("after", type=Path)
parser.add_argument("--out", type=Path, default=Path("build/scroll-comparison.csv"))
args = parser.parse_args()
binaries = {"before": args.before, "after": args.after}
metrics = ("p50_ms", "p95_ms", "drawable_ms", "encode_including_labels_ms",
           "labels_ms", "semaphore_ms", "hits", "misses", "footprint_MiB", "ui_acquisition_ms")
samples = {name: [] for name in binaries}


def measure(binary):
    output = subprocess.check_output([binary.resolve()], text=True,
                                     stderr=subprocess.STDOUT, timeout=45)
    frame = re.search(r"p50 ([\d.]+) ms, p95 ([\d.]+) ms", output)
    stats = re.search(r"Metal means .*?drawable (.*) MiB", output)
    if not frame or not stats:
        raise ValueError(output)
    values = list(map(float, re.findall(r"\d+(?:\.\d+)?", stats[1])))
    if len(values) != 7:
        raise ValueError(stats[0])
    # The original probe timed label resolution inside the encoder.
    if "(labels" not in stats[1]:
        values[1] = round(values[1] + values[2], 3)
    # Synchronous builds waited for the slot and drawable on the UI thread.
    ui = re.search(r"UI acquisition ([0-9.]+) ms", output)
    ui_ms = float(ui[1]) if ui else round(values[0] + values[3], 4)
    return [*map(float, frame.groups()), *values, ui_ms]


with args.out.open("w", newline="") as file:
    writer = csv.writer(file, lineterminator="\n")
    writer.writerow(["pair", "version", *metrics])
    for pair in range(7):
        for name in list(binaries)[::1 if pair % 2 else -1]:
            row = measure(binaries[name])
            writer.writerow([pair, name, *row])
            if pair:
                samples[name].append(row)
for name, rows in samples.items():
    print(name, dict(zip(metrics, (round(statistics.median(col), 4) for col in zip(*rows)))))
