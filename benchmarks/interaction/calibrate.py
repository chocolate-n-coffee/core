"""Measure offscreen Workbench snapshots built with CNC_RASTER_BENCH."""
import csv
from pathlib import Path
import re
from statistics import median
import subprocess
import sys

binary = Path(sys.argv[1]).resolve()
names = re.findall(r'^\s*\{"([^"]+)", "', Path("apps/workbench/examples.odin").read_text(), re.M)
assert names and len(names) == len(set(names))
writer = csv.writer(sys.stdout, lineterminator="\n")
writer.writerow(["scene","commands","median_ms","max_ms"])
for name in ["Records", *names]:
    steps = [] if name == "Records" else ["click=Components","click=Find component","type="+name,"click="+name]
    result = subprocess.run([binary, "--preview", *steps, *(["advance=16"]*8)], check=True,
                            stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True)
    samples = re.findall(r"snapshot (\d+) (\d+)", result.stderr)[-8:]
    assert len(samples) == 8
    timings = [int(t)/1e6 for _,t in samples]
    writer.writerow([name, median(int(n) for n,_ in samples), median(timings), max(timings)])
