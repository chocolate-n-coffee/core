# CNC Metal stress traces

The native canvas benchmark submits 70 frames per scene at 1080 × 720 pt.
The first 10 warm up each process. The other 60 measure the interval between
callbacks and the time inside the drawing callback. Encoding may overlap with
the next frame. These intervals include drawable backpressure. They do not
measure display scanout. All three runs per scene finished on macOS 27.3.1
arm64. The scenes exercise the canvas directly, with no widget tree.

| Median of run p50s, ms | [Initial](baseline.csv) | [Text reuse](text-cache.csv) | [Compact atlas and hashed text keys](packed.csv) | Final build time per frame |
|---|---:|---:|---:|---:|
| 5,000 cells | 132.379 | 78.822 | 16.686 | 2.508 |
| 20,000 cells | 522.762 | 263.772 | 33.344 | 11.178 |
| 5,000 nodes | 16.659 | 16.658 | 16.661 | 2.165 |
| Chat | 16.626 | 16.651 | 16.671 | 0.117 |
| 200 springs | 16.653 | 16.615 | 16.650 | 0.116 |

The initial build already included tiled lists, Metal worker encoding and
the original glyph atlas. The second build added early command reuse and
increased the shaping cache. The third also improved dictionary key
distribution and added a compact geometry pool. The runs were sequential,
so they cannot isolate individual effects. One interval exceeded one second
in each of the final spring and graph series. The 20,000-cell scene still
misses the budget for 60 Hz. Its median run p95 was 50.318 ms.

The dashboard changes one fifth of all values each step. Text and rounded
fills are interleaved. The graph pans 5,000 nodes with horizontal links.
Chat shows the last 22 of 10,000 messages and reveals a character per frame.
The spring scene integrates 200 damped positions. These are local stress
tests. Sizes, text, scene complexity and measurement differ from Hayai's
published Linux suite.

```sh
tools/with-odin python3 packages/platform/macos/build.py build benchmarks/scenes -o:speed -out:build/packed-scenes
caffeinate -di python3 benchmarks/scenes/run.py build/packed-scenes --out build/packed-scenes.csv
```

For subsequent runs use the same display and machine. The optional threshold
compares medians and exits with failure for a regression or incomplete dataset.
Always inspect the worst intervals separately.

```sh
python3 benchmarks/scenes/compare.py benchmarks/scenes/packed.csv build/packed-scenes.csv --max-regression 10
```

## Frame pacing and software recovery

The [first strict run](pacing-strict.csv) aborted six processes when a
drawable stall triggered a software frame. The runner now records measured
and warm-up software frames separately. It still fails by default on any
software rendering. Use `--allow-fallback` for end-to-end testing. At least
one measured Metal frame is required even in that mode.

With a [fixed two-period deadline](pacing-fixed.csv), the median run p95
for 20,000 cells was 80.41 ms. A build taking half a period or longer
with at least 500 commands now allows four periods for GPU acquisition.
The [adaptive series](pacing.csv) completed 15 processes. The table uses
the median of three run-level percentiles, the worst individual callback
interval and the sum of measured software frames per scene.

| Scene | p50 ms | p95 ms | Worst ms | Software / 180 |
|---|---:|---:|---:|---:|
| Chat | 16.662 | 17.596 | 23.395 | 0 |
| 5,000 cells | 16.758 | 22.767 | 52.475 | 58 |
| 20,000 cells | 33.261 | 66.402 | 85.056 | 12 |
| Graph | 16.907 | 19.587 | 51.728 | 54 |
| Springs | 16.668 | 17.508 | 21.652 | 0 |

The adaptive series passed the 10% median interval regression check
against the packed atlas build. Tail latency increased on the dashboards.
The frequency of acquisition stalls varied considerably, so differences
between series cannot isolate the impact of the deadline alone.

```sh
tools/with-odin python3 packages/platform/macos/build.py build benchmarks/scenes -o:speed -out:build/pace-scenes
caffeinate -di python3 benchmarks/scenes/run.py build/pace-scenes --allow-fallback --out build/pacing-scenes.csv
python3 benchmarks/scenes/compare.py benchmarks/scenes/packed.csv build/pacing-scenes.csv --max-regression 10
```

## Visible Metal tests and pixel coverage

An acquisition that took 1,004 ms coincided with AppKit reporting full
window occlusion. That process rasterized 12 of the 60 measured dashboard
frames in software. CNC now suspends drawing while a window is fully
covered. The test builds below opt into a floating window so an ordinary
foreground window cannot obscure the surface. The display must still be
unlocked. A real visibility interruption remains in the elapsed times.

Both the [initial](visible.csv) and [final](visible-final.csv) strict series
completed all 15 processes with zero software frames, including warm-up.
The final build explicitly wakes the event loop on reveal. The 20,000-cell
dashboard had a median interval of 32.70 ms, p95 of 33.93 ms and a worst
interval of 50.06 ms. The preceding mixed series measured 66.40 ms p95.
The difference includes the visibility change.

[Separate Metal profiles](visible-profile.csv) used the same floating window
for both builds. A diagnostic build reported counters at frame 60 after
10 warm-up frames. The original batcher treated fractional intersections
as small as 0.00000048 pt as overlaps. The new batcher and shader use
the same pixel-center coverage. The layout cache also shares immutable
paint keys across repeated labels. With 2,000,050 instances per sample,
draw calls fell from 939,920 to 10,000. Across the three control processes
the median p95 was 50.10 ms. The instrumented candidate measured 34.09 ms.
All four used Metal throughout.

```sh
tools/with-odin python3 packages/platform/macos/build.py build benchmarks/scenes -define:CNC_BENCH_WINDOW=true -o:speed -out:build/visible-scenes
caffeinate -di python3 benchmarks/scenes/run.py build/visible-scenes --out build/visible-scenes.csv
python3 benchmarks/scenes/compare.py benchmarks/scenes/visible-final.csv build/visible-scenes.csv --max-regression 10 --max-p95-regression 10
```
