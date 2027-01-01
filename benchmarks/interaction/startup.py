"""Compare two instrumented CNC snapshot builds and GPUI Hello on macOS."""
import argparse
import csv
import itertools
import os
import re
import subprocess
import sys

parser = argparse.ArgumentParser()
parser.add_argument("base")
parser.add_argument("latest")
parser.add_argument("--gpui", default="build/gpui-native/release/gpui-hello")
parser.add_argument("--measure", default="build/measure")
args = parser.parse_args()
apps = {"base": args.base, "latest": args.latest, "GPUI": args.gpui}
writer = csv.writer(sys.stdout, lineterminator="\n")
writer.writerow(["round", "app", "visible_ms", "submit_ms"])
for i, order in enumerate([tuple(apps), *itertools.permutations(apps)]):
    for app in order:
        result = subprocess.run(
            [args.measure, apps[app]], capture_output=True, text=True, check=True,
            env=dict(os.environ, APPKIT_SIZE="1", CNC_FIRST_FRAME="1"),
        )
        start = float(re.search(r"start ([\d.]+)", result.stderr)[1])
        submit = ""
        if app != "GPUI":
            first = re.search(r"first (\d+)", result.stderr)
            if not first:
                raise ValueError("Build both CNC binaries with -define:CNC_FIRST_FRAME=true")
            submit = round(int(first[1]) / 1e6 - start, 3)
        writer.writerow([i, app, result.stdout.split(",")[0], submit])
        sys.stdout.flush()
