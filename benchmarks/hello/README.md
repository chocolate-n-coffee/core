# One static text node on macOS

## Native CNC and GPUI

See the [scrolling, typing and first-frame comparisons](../interaction/README.md)
and the earlier [adaptive rendering measurements](ADAPTIVE.md) on Apple M4.

Run on an unlocked Mac with Odin and Cargo on PATH. Each app requests
402 × 700 pt. The runner alternates order for 12 measured pairs after
a warmup. It records window detection and process memory at 1.5 seconds.
The idle run uses two pairs with CPU sampled over seconds 10–22.
The CSVs are written to `build/appkit-gpui.csv` and
`build/appkit-gpui-idle.csv`. Window detection can precede glyph presentation.

```sh
mkdir -p build
python3 packages/platform/macos/build.py build benchmarks/hello -define:APPKIT_SIZE=true -o:speed -out:build/cnc-native-hello
clang -O2 -fobjc-arc -framework Foundation -framework CoreGraphics benchmarks/hello/measure.m -o build/measure
build/measure --check-clock
cargo build --release --locked --manifest-path benchmarks/hello/gpui/Cargo.toml --target-dir build/gpui-native
python3 benchmarks/hello/run.py --gpui
python3 benchmarks/hello/run.py --gpui --idle
```

The editor test enqueues 240 synthetic text inputs via the host timer.
It measures enqueue to frame inspection, excluding presentation and OS input delivery.

```sh
python3 packages/platform/macos/build.py build benchmarks/editor -o:speed -out:build/editor
build/editor > build/editor.csv
```

## Archived comparisons

[The CNC 0.17 native three-way run](V017.md) and the painted-carrier
instructions below describe earlier versions with SDL support on macOS.

Run from the CNC repository root. Use an unlocked Mac and a local checkout
of expo/exact at 87e54bef2 with its Contract compiler built. Both processes
request a 640 × 480 window with one Hello world text node. Text styling and
native window chrome are framework defaults apart from CNC's 16 pt label.

This test uses Exact's Rust apple-painted benchmark carrier, with wgpu and
an external plan. It does not measure the shipping AppKit host. On this
machine the standard build stopped at the Xcode license check. Direct Metal
needed the Metal toolchain. CVDisplayLink creation failed with -6661, so
fallback.py prepares a separate copy of the carrier that keeps initial
drawing and window redraw requests but omits the display link. Only use
that variant for a static window. The original checkout is unchanged.

```sh
export EXACT=/Volumes/external/SDK/exact
mkdir -p build
odin build benchmarks/hello -collection:cnc=packages -o:speed -out:build/cnc-hello
strip -x build/cnc-hello
codesign --force --sign - build/cnc-hello
"$EXACT/target/debug/contract" build benchmarks/hello/app.contract -o build/hello.plan
clang -O2 -fobjc-arc -framework Foundation -framework CoreGraphics benchmarks/hello/measure.m -o build/measure
python3 benchmarks/hello/fallback.py "$EXACT"
(
  export RUSTC_WORKSPACE_WRAPPER="$PWD/build/hello-wrapper"
  export CARGO_TARGET_DIR="$PWD/build/exact-target"
  export DEVELOPER_DIR=/Library/Developer/CommandLineTools
  cd "$EXACT"
  cargo build --locked --release -p exact-apple-painted
)
python3 benchmarks/hello/run.py
```

The harness launches binaries directly, polls WindowServer metadata every
2 ms for a positive-alpha layer-zero window at least 450 points on each
axis, waits 1.5 seconds, records physical footprint and resident pages via
proc_pid_rusage, then terminates only its test child. It excludes round 0
and alternates the order for 10 measured pairs. These are warm process
launches. Visibility can precede text presentation. Do not infer frame
rate, input latency, memory under load or cold boot performance from them.
The executable sizes exclude dynamic libraries, so they are not app sizes.

## Local result

Apple M4, macOS 27.0.1, Odin dev-2026-12, Rust 1.99.1. Raw values in
[m4.csv](m4.csv) include the excluded warm-up. CNC showed a window earlier
in 8 of 10 measured pairs.

| Median | CNC | Exact painted, modified |
| --- | ---: | ---: |
| Window detected (ms) | 107.25 | 112.84 |
| Physical footprint (MiB) | 45.27 | 42.70 |
| Resident size (MiB) | 84.33 | 87.45 |

Footprint fluctuated between roughly 29 and 47 MiB during measured runs.
The difference between medians is small relative to that variation.

## Three-way Metal run on macOS 27.3

Use the CNC, plan and measurement build commands above through the clang
step. Skip the legacy fallback and Command Line Tools override. With Xcode
27.3 and the Metal Toolchain installed, run from the repository root:

```sh
export EXACT=/Volumes/external/SDK/exact
(
  export CARGO_TARGET_DIR="$PWD/build/exact-target"
  unset RUSTC_WORKSPACE_WRAPPER
  cd "$EXACT" && cargo build --locked --release -p exact-apple-painted
)
cargo build --release --locked --manifest-path benchmarks/hello/gpui/Cargo.toml --target-dir build/gpui
WITH_GPUI=1 python3 benchmarks/hello/run.py
```

GPUI 0.2.2 requests a 640 × 480 window with one 16 px text element.
Exact uses the apple-painted carrier with direct Metal. The harness writes
build/hello-three.csv and excludes round zero. Each of the six launch
orders runs twice across the remaining twelve rounds.

### M4 measurements with the static Exact fallback

The [recorded run](m4-27.3-wgpu.csv) used the previous static Exact
binary with wgpu. The standard Metal build failed during linking when the
Rust panic_abort library became unavailable. To repeat this variant with
the fallback binary, use
`WITH_GPUI=1 EXACT_INK_DEVICE=wgpu python3 benchmarks/hello/run.py`.

| Median of 12 warm launches | CNC | Exact static wgpu | GPUI |
| --- | ---: | ---: | ---: |
| Window detected (ms) | 140.41 | 158.93 | 145.84 |
| Physical footprint (MiB) | 35.11 | 31.72 | 78.17 |
| Resident size (MiB) | 75.55 | 93.62 | 77.73 |
