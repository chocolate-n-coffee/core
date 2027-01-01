"""Run the CNC renderer stress scenes sequentially on an unlocked Mac."""
import argparse
import csv
from pathlib import Path
import subprocess

parser = argparse.ArgumentParser()
parser.add_argument("binary", type=Path)
parser.add_argument("--rounds", type=int, default=3)
parser.add_argument("--out", type=Path, default=Path("build/scenes.csv"))
parser.add_argument("--allow-fallback", action="store_true", help="include software frames in end-to-end measurements")
args = parser.parse_args()
scenes = ["springs", "chat", "graph", "dash5", "dash20"]
failed = False
with args.out.open("w", newline="") as out:
    writer = csv.writer(out, lineterminator="\n")
    writer.writerow(["round", "scene", "frames", "p50_ms", "p95_ms", "max_ms",
                     "build_p50_ms", "build_p95_ms", "software_frames", "warmup_software_frames"])
    for i in range(args.rounds):
        for name in (scenes if i % 2 == 0 else reversed(scenes)):
            try:
                result = subprocess.check_output([args.binary.resolve(), name], text=True, timeout=60)
                row = next(csv.reader([result.strip()]))
                if len(row) == 7:  # Older binaries abort on any software frame.
                    row.extend(["0", "0"])
                if len(row) != 9 or row[:2] != [name, "60"] or min(map(float, row[2:7])) <= 0:
                    raise ValueError(result)
                software, warm = map(int, row[7:])
                if not (0 <= software <= 60 and 0 <= warm <= 10):
                    raise ValueError(result)
                if software == 60 or (not args.allow_fallback and (software or warm)):
                    failed = True
                    print(f"{name} used software in {software} measured and {warm} warm-up frames", flush=True)
            except (subprocess.TimeoutExpired, subprocess.CalledProcessError) as exc:
                failed = True
                row = [name, "timeout" if isinstance(exc, subprocess.TimeoutExpired) else f"exit {exc.returncode}"] + [""]*7
            writer.writerow([i+1, *row])
            print(i+1, *row, flush=True)
            out.flush()
raise SystemExit(int(failed))
