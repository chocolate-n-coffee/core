"""Run from the repository root on an unlocked Mac."""
import itertools, os, statistics, subprocess, time, pathlib, csv, argparse

apps = {"CNC": "build/cnc-hello", "Exact": "build/exact-target/release/exact-apple-painted"}
env = dict(os.environ, EXACT_INK_DEVICE="wgpu", EXACT_WINDOW_WIDTH="640", EXACT_WINDOW_HEIGHT="480",
           EXACT_PLAN=str(pathlib.Path("build/hello.plan").resolve()))
parser = argparse.ArgumentParser()
mode = parser.add_mutually_exclusive_group()
mode.add_argument("--gpui", action="store_true", help="Compare native CNC with GPUI only")
mode.add_argument("--native", type=pathlib.Path, help="Exact Hello AppKit executable")
parser.add_argument("--idle", action="store_true", help="Measure seconds 10–22 after the window appears")
args = parser.parse_args()
native = args.native
if native:
    apps = {"CNC": "build/cnc-native-hello", "Exact": str(native.resolve(strict=True))}
    env = dict(os.environ, APPKIT_SIZE="1")
if args.gpui:
    apps = {"CNC": "build/cnc-native-hello", "GPUI": "build/gpui-native/release/gpui-hello"}
    env = dict(os.environ, APPKIT_SIZE="1")
elif os.getenv("WITH_GPUI") == "1":
    if native:
        apps["GPUI"] = "build/gpui-native/release/gpui-hello"
    else:
        apps["GPUI"] = "build/gpui/release/gpui-hello"
        env["EXACT_INK_DEVICE"] = os.getenv("EXACT_INK_DEVICE", "metal")
orders = list(itertools.permutations(apps))
rounds = 12 if args.gpui or len(apps) == 3 else 10
samples = {key: [] for key in apps}
output = "build/appkit.csv" if native else "build/hello.csv"
if args.gpui:
    output = "build/appkit-gpui.csv"
elif "GPUI" in apps:
    output = "build/appkit-three.csv" if native else "build/hello-three.csv"
env.pop("CNC_MEASURE_IDLE", None)
if args.idle:
    env["CNC_MEASURE_IDLE"] = "1"
    output = output.replace(".csv", "-idle.csv")
    orders = [tuple(apps),tuple(reversed(apps))]
    rounds = 2
if args.gpui:
    # Start measured pairs with CNC, reversing order on each subsequent pair.
    orders = [("GPUI", "CNC"), ("CNC", "GPUI")]
with open(output, "w", newline="") as file:
    writer = csv.writer(file, lineterminator="\n")
    writer.writerow(["round","app","window_ms","footprint_MiB","rss_MiB","idle_cpu_percent" if args.idle else "early_cpu_percent","peak_MiB","cpu_sample_ms"])
    for i in range(1 if args.idle else 0, rounds + 1):
        for name in orders[i % len(orders)]:
            row = subprocess.check_output(["build/measure", apps[name]], env=env, text=True)
            values = list(map(float, row.strip().splitlines()[-1].split(",")))
            if len(values)!=6: raise ValueError("Rebuild build/measure before running")
            writer.writerow([i,name,*values])
            file.flush()
            if i:
                samples[name].append(values)
            time.sleep(.3)
for name, rows in samples.items():
    print(name, "median", [round(statistics.median(x),6) for x in zip(*rows)])
