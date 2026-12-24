# CNC backend checks

## How a host is selected

The CLI and Moon projects invoke `packages/platform/macos/build.py`. On
macOS this driver compiles the Objective-C bridge with Clang and binds the
`cnc:cnc_ui` import to a temporary package containing the native adapter and
shared contracts. The directory is discarded after Odin exits. The build
does not install libraries or modify the shared sources. The generated
starter includes its own driver and adapter.

Direct Odin invocations with `-collection:cnc=packages` use the SDL package.
Set `CNC_BACKEND=sdl` to use this path with the CLI. Keep SDL3 and SDL3_ttf
installed for this comparison. Windows and Linux were type-checked only.
Low-level callbacks accessing SDL handles directly remain specific to SDL.

The application owns the canvas and service contracts. The platform packages
translate measurements, input and drawing calls. The domain has no platform
imports. The macOS host shares the queue, timers and presentation policy with
SDL. The browser runs its own event loop and shares the Workbench sample
views, state transitions, session and layout engine.

## 0.0.32 drawable acquisition

[Paired scrolling results](../benchmarks/hello/macos-032-scroll.csv) compare
0.0.31 with 0.0.32 on the same machine. The order alternates across six
measured pairs after a warm-up pair. Each run measures 120 frame intervals
after ten warm-up frames. The table reports medians of the per-run results.

| Workbench scroll | 0.0.31 | 0.0.32 |
| --- | ---: | ---: |
| UI time acquiring a drawable per frame | 5.891 ms | 0.0054 ms |
| Time inside nextDrawable | 5.887 ms | 5.105 ms |
| Wait for a command buffer slot | 0.004 ms | 0.805 ms |
| Median frame interval | 8.38 ms | 8.31 ms |
| 95th percentile interval | 9.655 ms | 9.63 ms |
| Physical footprint at frame 130 | 79.65 MiB | 79.48 MiB |

The old UI cost sums the two synchronous waits. The new probe times the
main thread's requests and polls. The worker still waits for Metal and
display synchronization remains enabled. The event loop can now service
other work during that time. These timings exclude input-to-screen latency.
Frame intervals changed little.

The worker owns the request and has no pointer to the Odin window.
Closing a window before its drawable is consumed releases the reserved
slot. A pending request keeps the previous paint history intact. A native
test schedules a timer during acquisition, resizes or closes the window,
and verifies that only the latest size is drawn. Margin tests consecutive
key events across a drawer transition.

## 0.0.31 native Metal measurements

The native renderer now resolves text before acquiring the drawable. The
per-window label cache retains visible textures for the next frame with an
8 MiB reuse budget. Fonts and text styles have separate small caches.
These changes stay within the macOS adapter. Frame timing probes compile
only when `CNC_SCROLL_BENCH` is enabled.

Both versions scrolled from record 1 to 259 with the same display and
Workbench configuration. The [scroll samples](../benchmarks/hello/macos-031-scroll.csv)
and [Hello samples](../benchmarks/hello/macos-031-launch.csv) alternate
execution order. Pair zero is warm-up. Each column below is the median
across six subsequent runs of that version. Each scroll run measures 120
frames after ten warm-up frames.

| Metric | 0.0.30 | 0.0.31 |
| --- | ---: | ---: |
| Mean label preparation per frame | 0.881 ms | 0.435 ms |
| Mean command encoding including label preparation | 0.988 ms | 0.531 ms |
| Mean wait for a drawable | 5.402 ms | 5.854 ms |
| Median frame interval | 8.385 ms | 8.330 ms |
| 95th percentile frame interval | 9.92 ms | 9.78 ms |
| Physical footprint at frame 130 | 88.53 MiB | 79.35 MiB |
| Hello window visible | 106.96 ms | 107.97 ms |
| Hello physical footprint | 19.46 MiB | 19.77 MiB |

The scrolling workload used about 51% less time preparing labels and
9.18 MiB less memory at the last sampled frame. Both paths recorded 3,720
hits and 240 misses. Waiting for a drawable took longer, leaving median
frame intervals almost unchanged. The Hello snapshot path showed no
startup or memory improvement. Its visibility difference is smaller than
the probe's 2 ms polling interval. Use paired results for comparisons
because display cadence and machine load vary between sessions.

The native suite checks texture reuse when labels move, invalidation after
width, color and scale changes, eviction after a label leaves the frame,
and Metal pixel readback. All 160 offscreen PNGs matched the 0.0.30 gallery
hashes. These PNGs exercise the software path.

To compare two instrumented builds, retain the executable in each checkout
using a distinct output name. The 0.0.30 baseline used the same probes with
label preparation timed inside the encoder. The script normalizes the totals.

```sh
python3 packages/platform/macos/build.py test apps/workbench -define:CNC_SCROLL_BENCH=true \
  -define:ODIN_TEST_INLINE=true -o:speed -keep-executable -out:build/scroll-after
python3 benchmarks/hello/compare_scroll.py build/scroll-before build/scroll-after
python3 benchmarks/hello/compare_backends.py --before build/hello-before --after build/hello-after
```

## 0.0.30 macOS measurements

The [raw launch data](../benchmarks/hello/macos-030.csv) contains six
alternating pairs after a warm-up pair. Both Hello builds requested a
640 × 480 point window and used automatic rendering on the same Apple
Silicon Mac. The probe measures window visibility and samples physical
footprint shortly after launch. It cannot establish when text first appeared.

| Median | Native AppKit | SDL |
| --- | ---: | ---: |
| Window visible | 143.86 ms | 132.14 ms |
| Physical footprint | 21.47 MiB | 20.28 MiB |
| Peak physical footprint | 21.49 MiB | 20.30 MiB |

The native path used 1.19 MiB more memory and reached window visibility
11.72 ms later in this sample. Releasing temporary drawing resources before
the event loop blocked reduced the native median from 22.74 to 21.47 MiB
in two successive local runs. Retest before extrapolating to other devices.

The scrolling test feeds 64 logical points per frame into Workbench's
million-row list. Both runs went from record 1 to record 259. After ten
warm-up frames, 120 frame intervals included rendering and presentation
backpressure. The measurement excludes physical input latency and does
not count frames actually displayed by the monitor.

| One scrolling run per backend | Native Metal | SDL GPU |
| --- | ---: | ---: |
| Median frame interval | 16.69 ms | 8.53 ms |
| 95th percentile | 18.35 ms | 8.69 ms |

The native path was slower in this run. Further investigation should separate
display synchronization, drawable waits, and the cost of creating label
textures. These measurements do not establish which contributed most.

Run from an unlocked Mac with Odin on PATH.

```sh
python3 packages/platform/macos/build.py build benchmarks/hello -o:speed -out:build/hello-appkit
odin build benchmarks/hello -collection:cnc=packages -o:speed -out:build/hello-sdl
clang -O2 -fobjc-arc -framework Foundation -framework CoreGraphics benchmarks/hello/measure.m -o build/measure
python3 benchmarks/hello/compare_backends.py
for backend in appkit sdl; do
  CNC_BACKEND=$backend python3 packages/platform/macos/build.py test apps/workbench \
    -define:CNC_SCROLL_BENCH=true -define:ODIN_TEST_INLINE=true -o:speed -out:build/scroll-$backend
done
```

The native tests exercise detached windows, resize, focus, marked and
committed text, worker replies, timers and retained drawing. The GPU smoke
test reads back a test frame and checks the background and text pixels.
Physical IME candidate placement, VoiceOver navigation, file dialogs and
multi-display transitions still need manual testing.

## Browser and WebGPU evaluation

[Gallery checks](../tools/verify_web.cjs) exercise all 80 samples in both
themes in the hybrid host and the original Canvas 2D host. They check
visible content and representative interactions including text composition,
OTP filtering, keyboard tabs, drag reorder, resizing, dialog focus, menus,
virtual scrolling and charts. They do not exercise every action in each
sample. The [standalone checks](../tools/verify_platform.cjs) cover device
loss, keyboard activation of a drawn button, a nested HTML editor,
multiple instances and teardown.

On 24 December 2026, Chrome for Testing 159.0.8154.6 reported Apple Metal 3
with fallback disabled. Both the counter and gallery could render through
WebGPU. The default Chromium headless shell did not expose this hardware
adapter. CI requests software WebGPU separately from the forced denial test.

The [counter benchmark](../tools/bench_web.cjs) runs at 640 × 540 CSS pixels
and device scale 2. It changes the counter once per animation frame with
preview enabled, discards 12 warm-up updates and measures 120 updates.
All values below are milliseconds except the final column.

| Backend | Frame median | Frame p95 | Click to DOM median | Click to DOM p95 | Frames over 25 ms |
| --- | ---: | ---: | ---: | ---: | ---: |
| Canvas 2D | 16.7 | 16.8 | 16.7 | 17.7 | 0 |
| WebGPU | 16.7 | 16.8 | 16.6 | 17.6 | 0 |

The mean absolute channel difference across the preview screenshot was
0.008 on a 0–255 scale. Timings include animation frame scheduling and
measure up to the DOM update. They exclude final display latency. The
workload fits the refresh interval on both paths. Keep Canvas 2D as the
default until sustained chart and diagram workloads justify a change.
The WebGPU renderer reuses its device, pipeline, buffers and unchanged
text atlases. Device loss replaces the canvas and keeps the actor alive.

The playground uses compiled examples and a read-only source panel.
Test physical IME input, assistive technology, clipboard behavior and other
browsers separately before making compatibility claims.
