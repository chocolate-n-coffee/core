"""Summarize Metal drawable traces from the Workbench sidebar test."""
import argparse
import csv
import math
import statistics
from pathlib import Path

parser = argparse.ArgumentParser()
parser.add_argument("logs", nargs="+", type=Path)
parser.add_argument("--include-failures", action="store_true",
                    help="Report incomplete attempts separately and summarize only complete runs")
parser.add_argument("--out", type=Path, default=Path("build/sidebar.csv"))
args = parser.parse_args()
actions = ("collapse", "hide", "show", "expand")
widths = (230, 56, 0, 56)
rows, intervals, queue, submit_gaps = [], [], [], []
first_submit, first_queue = [], []
failed = 0
fallback = warm_fallback = 0
scheduling, execution, compositor = [], [], []
for run, path in enumerate(args.logs, 1):
    log = path.read_text()
    complete = "test was successful" in log
    if not complete and not args.include_failures:
        raise ValueError(f"Incomplete benchmark in {path}")
    frames = [[] for _ in range(21)]
    gpu = {}
    for line in log.splitlines():
        if line.startswith("software,"):
            if int(line.split(",")[1]) > 4:
                fallback += 1
            else:
                warm_fallback += 1
        if line.startswith("gpu,"):
            _, step, submit, start, end = line.split(",")
            gpu[int(step), float(submit)] = float(start), float(end)
        if not line.startswith("sidebar,"):
            continue
        _, step, width, target, start, submit, shown = line.split(",")
        frames[int(step)].append((float(shown), float(start), float(submit), float(width), int(target)))
    if not complete:
        failed += 1
        last = max((i for i, samples in enumerate(frames) if samples), default=0)
        skipped = sum(f[0] == 0 for f in frames[last])
        print(f"Incomplete attempt {run} ({path}), last step {last}, {skipped} zero timestamps at that step")
        continue
    # The first four steps warm up one full cycle in each process.
    for step in range(5, 21):
        phase = (step - 1) % 4
        visible = sorted(f for f in frames[step] if f[0] > 0)
        submitted = sorted(f[2] for f in frames[step])
        gaps = [1000*(b-a) for a, b in zip(submitted, submitted[1:])]
        submit_gaps.extend(gaps)
        if not visible or any(not (0 < start <= submit <= shown) for shown, start, submit, _, _ in visible):
            raise ValueError(f"Invalid timestamps in {path}, step {step}")
        start = visible[0][1]
        submit = visible[0][2]
        if (step, submit) in gpu:
            begin, finish = gpu[step, submit]
            if submit <= begin <= finish <= visible[0][0]:
                scheduling.append(1000*(begin-submit))
                execution.append(1000*(finish-begin))
                compositor.append(1000*(visible[0][0]-finish))
        first_submit.append(1000*(visible[0][2]-start))
        first_queue.append(1000*(visible[0][0]-visible[0][2]))
        first = next(f[0] for f in visible if f[3] != widths[phase])
        end = next(f[0] for f in visible if f[4] and f[3] == widths[step % 4])
        if end-start > .300:
            print(f"Stall in {path} step {step} ({actions[phase]}): "
                  f"{1000*(end-start):.2f} ms, longest submission gap {max(gaps, default=0):.2f} ms, "
                  f"{len(submitted)-len(visible)} skipped")
        intervals.extend(1000 * (b[0] - a[0]) for a, b in zip(visible, visible[1:]))
        queue.extend(1000 * (f[0] - f[2]) for f in visible)
        rows.append([run, step, actions[phase], len(visible), len(frames[step])-len(visible),
                     *(round(1000*(t-start), 4) for t in (visible[0][0], first, end))])

if not rows:
    raise ValueError("No complete runs")
print(f"Completed {len(args.logs)-failed}/{len(args.logs)} attempts")
with args.out.open("w", newline="") as out:
    writer = csv.writer(out, lineterminator="\n")
    writer.writerow(["run", "step", "action", "presented", "skipped", "first_ms", "width_change_ms", "target_ms"])
    writer.writerows(rows)

def summary(samples):
    return tuple(round(x, 3) for x in (statistics.median(samples),
                 sorted(samples)[math.ceil(.95*len(samples))-1], max(samples)))

print("ms (median, p95, max) for first frame, first width change, target")
for action in (*actions, "all"):
    group = [r for r in rows if action == "all" or r[2] == action]
    print(action, len(group), *(summary([r[i] for r in group]) for i in (5, 6, 7)))
print("presented", sum(r[3] for r in rows), "skipped", sum(r[4] for r in rows))
print("first presented frame: input to pre-commit", summary(first_submit))
print("first presented frame: pre-commit to presented", summary(first_queue))
print("pre-commit to presented", summary(queue))
print("within-transition intervals", summary(intervals) if intervals else "unavailable", "above 25 ms", sum(x > 25 for x in intervals), "/", len(intervals))
if scheduling:
    print("first frames with GPU timings", len(scheduling))
    print("pre-commit to GPU start", summary(scheduling))
    print("GPU execution", summary(execution))
    print("GPU end to presented", summary(compositor))
    print("software frames", fallback, "warm-up software frames", warm_fallback)
if submit_gaps:
    print("submission intervals", summary(submit_gaps))
if intervals:
    checks = {
        "median width change <20 ms": statistics.median(r[6] for r in rows) < 20,
        "p95 interval <18 ms": sorted(intervals)[math.ceil(.95*len(intervals))-1] < 18,
        "median completion <180 ms": statistics.median(r[7] for r in rows) < 180,
        "no incomplete runs or transitions above 300 ms": not failed and all(r[7] <= 300 for r in rows),
    }
    for name, passed in checks.items():
        print("PASS" if passed else "MISS", name)
