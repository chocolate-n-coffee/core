"""Run serially on an unlocked Mac, with the release builds available."""
import argparse
import csv
import itertools
import time
import tempfile
import math
from pathlib import Path
import resource
from statistics import median
import subprocess

parser = argparse.ArgumentParser()
parser.add_argument("--cnc", default="build/interaction")
parser.add_argument("--gpui", default="build/gpui-native/release/interaction")
parser.add_argument("--before")
parser.add_argument("--cnc-only", action="store_true", help="omit GPUI and Hayai for local regression checks")
parser.add_argument("--hayai", help="include Hayai and label GPUI as 0.3")
parser.add_argument("--timeout", type=float, default=15)
parser.add_argument("--attempts", type=int, default=3)
parser.add_argument("--pairs", type=int, default=6)
parser.add_argument("--out", type=Path, default=Path("build/interaction.csv"))
args = parser.parse_args()
if args.attempts < 1 or args.pairs < 0 or args.timeout <= 0:
    parser.error("attempts and timeout must be positive, pairs nonnegative")
incomplete = False
apps = {"CNC": args.cnc, "GPUI": args.gpui}
if args.hayai:
    apps = {"CNC": args.cnc, "GPUI-0.3": args.gpui, "Hayai": args.hayai}
if args.cnc_only:
    apps = {"CNC": args.cnc}
if args.before:
    apps["before"] = args.before

def cpu():
    r = resource.getrusage(resource.RUSAGE_CHILDREN)
    return r.ru_utime + r.ru_stime

with args.out.open("w",newline="") as out:
    writer = csv.writer(out,lineterminator="\n")
    writer.writerow(["workload","round","app","cpu_ms","p50_ms","p95_ms","p99_ms","max_ms"])
    for mode in ("scroll","typing"):
        orders = list(itertools.permutations(apps))
        for i in range(args.pairs+1):
            for name in orders[i%len(orders)]:
                for attempt in range(args.attempts):
                    time.sleep(0.6)
                    start = cpu()
                    try:
                        with tempfile.TemporaryFile("w+") as output:
                            subprocess.run([apps[name],mode],timeout=args.timeout,stdout=output,check=True)
                            output.seek(0)
                            data = output.read()
                        break
                    except (subprocess.TimeoutExpired, subprocess.CalledProcessError) as exc:
                        failure = "timeout" if isinstance(exc, subprocess.TimeoutExpired) else f"exit {exc.returncode}"
                        print(failure, mode, i, name, attempt+1, flush=True)
                        writer.writerow([mode,i,name,failure,"","","",""])
                        out.flush()
                else:
                    incomplete = True
                    continue
                elapsed = (cpu()-start)*1000
                rows = list(csv.reader(data.splitlines()))
                if [int(row[0]) for row in rows] != list(range(1,241)):
                    raise ValueError(data[:300])
                samples = sorted(int(row[1])/1e6 for row in rows[20:])
                if min(samples)<=0:
                    raise ValueError("invalid interval")
                line = [mode,i,name,round(elapsed,3),median(samples),
                        *[samples[math.ceil(len(samples)*q)-1] for q in (.95,.99,1)]]
                writer.writerow(line)
                out.flush()
                print(*line,flush=True)

if incomplete:
    raise SystemExit("Some attempts never completed. See the CSV for failures.")
