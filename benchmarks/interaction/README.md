# Interactive rendering on macOS

Apple M4, macOS 27.3.1 arm64, 60 Hz. CNC uses the native AppKit host with automatic renderer selection. GPUI 0.2.2 uses the locked release build. All times below are in milliseconds. Lower values are better.

## Startup and first snapshot

[Six warm launch rounds](m4-startup.csv) use all six orders after warm-up round zero. All three Hello apps request 402 × 700 pt. The baseline is the local adaptive CNC build instrumented at the same point as the new build. Small CNC windows now attach the first snapshot before ordering the window on screen. Metal windows still need a visible layer to request a drawable.

| Median since process spawn | CNC before | CNC after | GPUI |
|---|---:|---:|---:|
| First snapshot transaction committed | 105.51 | 86.24 | unavailable |
| Window detected | 150.55 | 132.29 | 133.63 |

Snapshot submission improved in all six rounds. It measures return from Core Animation transaction commit, before display presentation. Only CNC exposes this probe. The 1.34 ms difference between CNC and GPUI window detection is below the 2 ms polling interval. This series measures warm launches only. The interaction and Workbench series preceded the final change to snapshot ordering and both used Metal throughout.

## Matched interaction traces

[Run-level measurements](m4-paired.csv). Both apps requested 1080 × 720 pt, which selects Metal in CNC. Each app completed 240 updates per run. The first 20 intervals were excluded from the cadence metrics. The table shows medians of four run-level statistics after warm-up round zero, alternating the execution order. The maximum column is the worst individual measured interval across all four runs.

| Trace | App | p50 | p95 | p99 | Worst | Process CPU |
|---|---|---:|---:|---:|---:|---:|
| Scroll | CNC | 16.67 | 17.16 | 21.19 | 1017.29 | 584.71 |
| Scroll | GPUI | 16.67 | 17.47 | 17.66 | 65.19 | 457.04 |
| Typing | CNC | 16.66 | 17.21 | 21.74 | 1017.92 | 353.84 |
| Typing | GPUI | 16.67 | 17.23 | 17.59 | 51.37 | 370.64 |

- Both lists have one million rows, 32 pt high, with 16 pt text. Each update advances 64 pt. CNC feeds a wheel event to the application and checks the first rendered row. GPUI sets the uniform list scroll offset directly and checks the offset.
- Both key handlers append one ASCII `a` per update, splitting the rendered text every 24 characters. CNC feeds a native key-down to its application handler. GPUI dispatches a keystroke to a focused view. Both check the resulting count. This exercises text updates without editor features, OS delivery or IME.
- CNC timestamps a zero-delay timer after each frame. GPUI timestamps its next-frame callback. These measure update cadence, excluding any direct measurement of display scanout. Widget implementations and fonts differ. Process CPU includes startup and shutdown for each completed run.
- CNC stalled for about a second in scroll round 4 and typing rounds 3 and 4. GPUI exceeded the 15 s timeout once in scroll round 1 and three times in typing round 4. The last missing run was completed separately using the same measurement loop. All completed runs are included. Timeouts have no percentiles and their CPU is excluded. The cause of these stalls is unresolved. The sample is too small for a general ranking.

## Workbench and Metal

[Six alternating pairs](m4-scroll.csv) compare the prior adaptive CNC build with the batched renderer. Round zero warmed both. Each process scrolled Records from 1 to 259 with 10 warm-up frames and 120 measured intervals. Median encoding time including labels fell from 0.6165 to 0.5745 ms (6.8%). Label time fell from 0.4925 to 0.4610 ms. Both recorded 3,720 texture hits and 240 misses. Frame p95 moved from 25.52 to 25.29 ms. Median final footprint moved from 85.28 to 85.47 MiB.

The instrumented run counted 7,331 instances in 2,294 draws and 139,136 bytes written out of 469,184 bytes of instance records (29.7%). These are CPU writes into shared Metal storage. Texture uploads, GPU reads and total bandwidth are outside this counter. CNC caches shaped Core Text runs and visible label textures. This earlier build predates the glyph atlas.

## Adaptive policy

[Records and 80 component examples](m4-calibration.csv) each contributed eight offscreen snapshots at 896 × 640, 1×. Icons had 339 commands and a median of 0.73 ms. Code Block had 60 and 1.09 ms. The benchmark covers rasterization without window submission. The largest command count remained below 500, so these scenes support checking actual cost but cannot establish an optimal cutoff. CNC now requires a dense snapshot to use at least half a frame before accelerating promotion. See the [other triggers and limits](../../docs/DESKTOP.md).

## Reproduction

Run on an unlocked, visible display from the repository root, with Odin, Cargo and Xcode command line tools available. Keep other GUI workloads idle.

```sh
mkdir -p build
python3 packages/platform/macos/build.py build benchmarks/interaction -o:speed -out:build/interaction
cargo build --release --locked --manifest-path benchmarks/hello/gpui/Cargo.toml --target-dir build/gpui-native
caffeinate -di python3 benchmarks/interaction/run.py --pairs 4
python3 packages/platform/macos/build.py build apps/workbench -define:CNC_DEV=true -define:CNC_RASTER_BENCH=true -o:speed -out:build/calibrate
python3 benchmarks/interaction/calibrate.py build/calibrate >build/calibration.csv
python3 packages/platform/macos/build.py test apps/workbench -define:CNC_SCROLL_BENCH=true -define:ODIN_TEST_INLINE=true -o:speed -keep-executable -out:build/scroll
```

For a before/after comparison, retain the two scroll test binaries and pass their paths in order to `python3 benchmarks/hello/compare_scroll.py`. The baseline here was the local adaptive implementation before this optimization pass.


To measure startup, build both CNC versions with the snapshot probe enabled. For a comparison with an older checkout, apply the same instrumentation in `paint.m` and `build.py` to the baseline. Retain its binary at `build/base-hello`.

```sh
clang -O2 -fobjc-arc -framework Foundation -framework CoreGraphics benchmarks/hello/measure.m -o build/measure
python3 packages/platform/macos/build.py build benchmarks/hello -o:speed -define:APPKIT_SIZE=true -define:CNC_FIRST_FRAME=true -out:build/latest-hello
caffeinate -di python3 benchmarks/interaction/startup.py build/base-hello build/latest-hello >build/startup.csv
```

## Sidebar presentation

[Baseline before latency optimizations](m4-sidebar.csv) from five Workbench runs at 1080 × 720 pt
on macOS at 60 Hz. Each process warmed up with four transitions and measured
16 more. The benchmark injects pointer clicks for collapse and expand, and
Command-B for hide and show. It varies the input phase by 0–16 ms and waits
for the preceding target to appear before dispatching the next action.

| From synthetic input | Median ms | p95 ms | Max ms |
|---|---:|---:|---:|
| First presented frame | 31.16 | 38.76 | 44.23 |
| First presented change in width | 50.17 | 60.90 | 628.51 |
| Target width presented | 200.76 | 220.57 | 747.57 |

In this baseline the first frame still had the original width. CNC started the 160 ms
transition at the first draw. The clock starts immediately before application
input dispatch using `CACurrentMediaTime()`. Metal's `presentedTime` supplies
the end timestamp. Hardware input, OS delivery and physical pixel response
are outside the measurement. Two locked-screen pilots could not present
the opening frame and yielded no transitions.

The median interval between presented frames within a transition was
16.67 ms, with p95 of 33.33 ms. Of 756 intervals, 43 exceeded 25 ms.
Both completions above 300 ms were expand actions. Run 3 step 16 took
628.51 ms and accounted for all 57 zero timestamps in the measured sample,
including retries of the target frame. The benchmark requests another draw
after a skipped target, retaining the original input time. Run 5 step 8
took 747.57 ms with a 644 ms gap between submissions. The cause is unknown.
Both are included in the percentiles. Median and nearest-rank p95 are
computed over individual transitions across runs.

Run from the repository root with the display unlocked and Workbench visible.

```sh
python3 packages/platform/macos/build.py test apps/workbench -define:CNC_SIDEBAR_BENCH=true -define:ODIN_TEST_INLINE=true -o:speed -keep-executable -out:build/sidebar-present >build/sidebar-1.log 2>&1
for i in 2 3 4 5; do
  caffeinate -di build/sidebar-present >"build/sidebar-$i.log" 2>&1 || exit 1
done
python3 benchmarks/interaction/sidebar.py build/sidebar-[1-5].log
```

### First-frame optimization

The desktop now samples the next refresh (up to 17 ms ahead) on a 144 ms
curve. During expansion the scaffold clips a full-width menu. On macOS,
interactive frames present through Core Animation transactions once Metal
has scheduled the commands. Other frames retain asynchronous presentation.

A separate locked-screen diagnostic advanced without waiting for presentation
and recorded 80 transitions after four warm-ups in one process. All 80
first submissions changed the width. The previous trace had zero first
submissions with a changed width. Times from input to the pre-commit probe
were 4.89 ms median and 8.77 ms p95 for the first change, and 139.26 ms
median and 144.49 ms p95 for the target width. Every presentation timestamp
was zero. This diagnostic cannot establish on-screen latency or frame pacing.
Use the unlocked-display procedure above to test the four presentation goals.

### Unlocked display after optimization

[Optimized measurements](m4-sidebar-optimized.csv) include 80 transitions
from five fresh Workbench processes on the same 60 Hz Mac. Each run excludes
the first four transitions. All 80 first presented frames changed the width.
The table uses medians except where indicated.

| Metric | Baseline | Optimized | Goal |
|---|---:|---:|---:|
| Input to first width change | 50.17 ms | 31.31 ms | <20 ms |
| Within-transition frame interval p95 | 33.33 ms | 16.67 ms | <18 ms |
| Input to target width | 200.76 ms | 166.59 ms | <180 ms |
| Completions over 300 ms | 2/80 | 0/80 | 0 |

| Action | First change p50 | First change p95 | Completion p50 | Completion p95 |
|---|---:|---:|---:|---:|
| Collapse | 31.61 | 38.23 | 165.39 | 171.57 |
| Hide | 31.90 | 41.39 | 165.68 | 174.94 |
| Show | 29.28 | 34.64 | 167.91 | 174.91 |
| Expand | 33.21 | 38.67 | 166.56 | 172.70 |

Metal recorded 720 presentations and zero skipped drawables in the measured
steps. 14 of 640 within-transition intervals exceeded 25 ms (2.19% versus
5.69% before). The longest completion took 175.99 ms. The stalls did not
recur in this sample. Their original cause remains unconfirmed.

The first visible frame took a median 5.78 ms from dispatch to the probe
before commit, then 25.71 ms from the probe to presentation. Those separate
medians need not add up to the median end-to-end time. First presentation
itself was 31.16 ms before and 31.31 ms after. The visual gain came from
moving on that first frame. The remaining latency is mostly after the
pre-commit probe, which includes GPU scheduling, rendering and display
synchronization. These measurements cannot isolate their individual costs.

### Follow-up presentation trials

The [synchronized control](m4-sidebar-control.csv) repeated the production
configuration after testing a temporary [direct presentation build](m4-sidebar-direct.csv).
The latter disabled display synchronization during sidebar animation and used
command-buffer presentation. These runs were sequential. Window occlusion
was not recorded, so timeouts cannot be attributed to one specific cause.

| Metric | Synchronized control | Direct presentation |
|---|---:|---:|
| Completed runs / attempts | 3/3 | 2/4 |
| Measured transitions in completed runs | 48 | 32 |
| First visible change, median ms | 31.10 | 20.44 |
| Frame interval p95, ms | 16.67 | 27.93 |
| Completion, median ms | 165.39 | 152.74 |
| Longest completion, ms | 173.92 | 9490.01 |
| Zero presentation timestamps, including retries | 0 | 1116 |

Direct attempts 2 and 4 timed out after 20 seconds at steps 1 and 13.
The direct CSV contains attempts 1 and 3, numbered by completion order.
The long stall in attempt 3 is included. Neither response nor frame pacing
met the target in the direct build.

A third [transaction trial](m4-sidebar-combined.csv) retained Core Animation
transactions while disabling display synchronization during animation. All
five runs completed, with 80 measured transitions, 720 presentations and zero
skips. Median response was 31.42 ms, frame interval p95 was 16.67 ms, median
completion was 166.01 ms and maximum completion was 173.52 ms. Disabling
synchronization provided no measurable response benefit with transactions.
The main build retains synchronized transaction presentation.

### Refresh-aligned sidebar scheduling

The macOS scheduler uses recent Metal presentation timestamps from the same
window to estimate where a draw falls within the refresh interval. It aims
to start work half a period before the next refresh and avoids scheduling a
second draw within a quarter period. The first draw still starts immediately.
Without a valid sample from the past 250 ms, or with an explicit app frame
cap, the normal timer deadline applies. Only interactive sidebar frames
register the production timestamp callback.

| 60 Hz series | Completed | Median first change | Frame interval p95 | Median finish | Intervals >25 ms |
|---|---:|---:|---:|---:|---:|
| [Prior scheduler](m4-sidebar-optimized.csv) | 5/5 | 31.31 ms | 16.67 ms | 166.59 ms | 14/640 |
| [Tracking every drawable](m4-sidebar-phase.csv) | 5/5 | 30.02 ms | 16.67 ms | 158.29 ms | 2/620 |
| [Bypassing sync after a gap](m4-sidebar-first.csv) | 5/5 | 30.35 ms | 33.33 ms | 165.61 ms | 98/619 |
| [Final interactive tracking](m4-sidebar-refresh.csv) | 5/6 | 30.01 ms | 16.67 ms | 159.51 ms | 3/626 |

The experimental bypass used direct presentation after a submission gap
over 32 ms. Frame pacing deteriorated, so synchronized presentation stays
enabled. These are sequential series, and small differences in first response
should be interpreted cautiously.

The final CSV includes 80 transitions from attempts 1, 2, 4, 5 and 6.
These had 706 presentations with no skipped drawables, a maximum completion
of 181.21 ms and a p95 completion of 170.06 ms. Attempt 3 reached its last
expand, showed five frames, then recorded 2,000 zero timestamps including
target retries before the 20-second process timeout. The target was never
confirmed on screen. The cause is unknown. The stability goal therefore
remains unverified across all attempts. Run the analyzer with
`--include-failures` and all attempt logs to report incomplete runs alongside
the completed-run percentiles. Without that flag the analyzer rejects
incomplete data.

The final series measured a median of 2.33 ms to the first pre-commit
probe and another 26.56 ms from that probe to presentation. Alignment
improved subsequent frames but did not bring response below 20 ms.

## Fixed-height tiles and numeric glyph layers

[Alternating Workbench runs](scroll-tiles.csv) on macOS 27.3.1 arm64,
2027-01-01. This series uses the local working tree before and after
enabling retained tiles for Records, numeric glyph layers and disjoint
shape batching. It measures the combined change. The display cadence
differs from the earlier 60 Hz measurements. Compare within this series.

| Median of six runs after warm-up | Before | After |
|---|---:|---:|
| Metal encoding including labels, ms | 0.607 | 0.331 |
| Label preparation, ms | 0.513 | 0.2245 |
| Frame interval p50, ms | 8.315 | 8.310 |
| Frame interval p95, ms | 9.615 | 9.805 |
| Final footprint, MiB | 81.66 | 82.525 |

All six pairs showed lower encoding time. Median cadence barely moved,
p95 increased by 0.19 ms and footprint increased by 0.865 MiB. These
intervals include backpressure and do not measure input-to-display latency.
The 3,720 hits and 240 misses count cached labels, including geometry.
In individual instrumented runs with 7,320 instances, draws fell from
2,280 to 840 and instance writes rose from 156,288 to 205,056 bytes.
The write counter excludes glyph geometry and texture uploads.

Use the scroll build command above on each version, keeping both binaries.
Run `python3 benchmarks/hello/compare_scroll.py build/hay-before build/hay-group --out build/hay-pairs.csv`.
For correctness checks run `odin test packages/application -collection:cnc=packages`
and `python3 packages/platform/macos/build.py test packages/cnc_ui -define:CNC_GPU_SMOKE=true -define:ODIN_TEST_INLINE=true`
on a Mac with Metal and an active display.

## Three-way native traces on macOS, 1 January 2027

[Results including timeouts](three-way.csv) · [Earlier interrupted pilot](three-way-pilot.csv) · [Summary script](summary.py)

The main series ran on macOS 27.3.1 arm64. The main screen reported 60 Hz
at preflight. Round zero was warm-up. Each process attempted 240 updates
at 1080 × 720 pt. Run statistics exclude the first 20 intervals. The table
takes the median of completed run statistics. CPU time covers the whole
process in milliseconds. The maximum is the worst observed interval.
The 12-second timeout permits one retry. An incomplete attempt has no
percentiles. The completion column counts measured attempts, including
retries and excluding warm-up.

| Trace | Framework | Completed | p50 ms | p95 ms | p99 ms | Worst ms | CPU ms |
|---|---|---:|---:|---:|---:|---:|---:|
| Scroll | CNC | 3/3 | 16.64 | 19.23 | 26.18 | 1020.37 | 733.39 |
| Scroll | GPUI 0.3 | 2/5 | 16.67 | 16.68 | 16.84 | 17.27 | 429.18 |
| Scroll | Hayai | 3/3 | 16.67 | 16.70 | 16.79 | 17.25 | 420.09 |
| Typing | CNC | 3/3 | 9.21 | 24.72 | 25.85 | 1013.96 | 524.78 |
| Typing | GPUI 0.3 | 0/6 | — | — | — | — | — |
| Typing | Hayai | 3/3 | 16.67 | 16.71 | 16.78 | 18.91 | 377.00 |

Hayai showed the most consistent cadence across completed traces. All six
measured CNC processes completed with at least one interval above one
second. Its lower median in typing coexists with very uneven pacing. Both
GPUI warm-up attempts in each workload timed out. The earlier pilot ended
when GPUI's reported offset was -451.2002 instead of -448. The cause of
the stalls, timeouts and unexpected offset remains unresolved. No ranking
of physical input latency follows from this experiment.

Both lists in the previous comparison and the new Hayai list have one
million rows with a 32 pt stride. CNC now uses eight-row tiles and checks
the first visible semantic label after dispatching wheel input. GPUI sets
and checks its uniform-list offset. Hayai jumps to the target row and
checks the reported position on its frame callback. Each update moves two
rows. Typing adds one ASCII character per update and splits at 24 columns.
CNC and GPUI dispatch synthetic keys. Hayai directly updates a line signal.
CNC timestamps an app timer and can queue Metal work asynchronously. The
other two timestamp frame callbacks. None measures physical screen output.
Different fonts, input paths, app startup, window visibility and event
loop scheduling all affect results.

Build from the repository root. The checkout under build is disposable.
The Hayai example uses the upstream lock and release profile. The GPUI
probe uses Rust 1.100.0 and the independent lock here. The older 0.2.2
benchmark stays available under benchmarks/hello.

```sh
tools/with-odin python3 packages/platform/macos/build.py build benchmarks/interaction -o:speed -out:build/three-cnc
git clone https://github.com/yvescomputer/hayai.git build/hayai
git -C build/hayai checkout 9e199c23e9495f4007c52b3ff87cdacf876003cd
cp benchmarks/interaction/hayai.rs build/hayai/examples/interaction.rs
cargo +1.99.1 build --locked --release --manifest-path build/hayai/Cargo.toml --example interaction
cargo +1.100.0 build --release --locked --manifest-path benchmarks/interaction/gpui3/Cargo.toml --target-dir build/gpui3/target
caffeinate -di python3 benchmarks/interaction/run.py --cnc build/three-cnc --gpui build/gpui3/target/release/list-gpui --hayai build/hayai/target/release/examples/interaction --pairs 3 --attempts 2 --timeout 12 --out build/three.csv
python3 benchmarks/interaction/summary.py build/three.csv
```

The runner preserves incomplete attempts in the CSV and returns a failure
status if any round exhausts all attempts. Run the summary even in that case.

### Metal worker and presentation

[Six paired Workbench runs](worker-pairs.csv) used the same test command
as the tiles series on a different display cadence. The control already
included the first atlas, disjoint batching and retained tiles. The next
build retained individual GPU records, reused row measurements and moved
normal encoding to a serial queue per window. The later short-label
optimizations are covered by the [canvas stress traces](../scenes/README.md).

| Median after warm-up | Control | Worker |
|---|---:|---:|
| Frame interval p50, ms | 16.635 | 16.665 |
| Frame interval p95, ms | 17.915 | 19.520 |
| Encoding including labels, ms | 0.3465 | 0.3685 |
| Final footprint, MiB | 86.95 | 87.08 |

One instrumented worker run reused 4,392 of 7,320 GPU records and issued
840 draws. This removes work from the main thread but the paired test
showed no improvement in cadence. A separate static Hello probe measured
24.41 MiB footprint and 0.0021% CPU in seconds 10–22. One idle measurement
cannot establish a trend.

In the [sidebar presentation test](worker-sidebar.csv) one of three runs
completed. Among its 16 transitions, the first visible change took a median
32.71 ms, completion took 162.54 ms and the frame interval p95 was 33.33 ms.
The other attempts stopped at steps 13 and 10 with 2,004 and 2,078 zero
presentation timestamps respectively. Only the completion time goal passed
in the successful run. The sidebar probe uses synchronized transaction
presentation and records actual Metal presentation timestamps.

In a separate [drawable trial](drawable-trial.csv), increasing the Metal
layer limit from two to three while keeping one outstanding command buffer
still produced pauses exceeding a second in each completed scroll run.
The two-drawable control also failed one offset check. The limit is unchanged.
The same file records three additional GPUI typing attempts that waited
for window creation before activation. They all exceeded 13 seconds.

### Follow-up with a 30-second timeout

The [follow-up traces](three-way-final.csv) used the compact atlas and
text cache changes described in the [stress tests](../scenes/README.md).
To reproduce, use the three-way command above with `--pairs 2 --attempts 1
--timeout 30`. Each workload had one warm-up and two measured attempts.

| Trace | Framework | Completed | p50 ms | p95 ms | p99 ms | Worst ms | CPU ms |
|---|---|---:|---:|---:|---:|---:|---:|
| Scroll | CNC | 2/2 | 12.76 | 21.00 | 21.64 | 1014.06 | 552.49 |
| Scroll | GPUI 0.3 | 0/2 | — | — | — | — | — |
| Scroll | Hayai | 2/2 | 16.67 | 16.71 | 16.89 | 17.15 | 376.64 |
| Typing | CNC | 2/2 | 16.40 | 21.26 | 21.68 | 1010.86 | 497.89 |
| Typing | GPUI 0.3 | 1/2 | 16.67 | 16.69 | 16.78 | 18.75 | 367.97 |
| Typing | Hayai | 2/2 | 16.67 | 16.69 | 16.72 | 27.17 | 376.97 |

Both GPUI warm-ups also timed out. Its typing values represent one
completed run. The runner exited with failure due to incomplete rounds.
CNC paused for over a second in the first measured run of each trace.
The [overlay probe](../overlay/README.md) tests a separate case where
Core Animation can continue moving an existing layer during a stall.

### Frame pacing and drawable recovery

In an instrumented run, a 1,010.74 ms call to `nextDrawable` followed
a semaphore wait below 0.001 ms. AppKit waited 1,011.00 ms for the wake.
Two other acquisitions took 1,012.88 and 1,016.95 ms. This locates the
delay in acquisition. The underlying reason for the compositor delay is
unknown.

[Three alternating pairs](pacing.csv) compare the preceding CNC build
with the paced host on the same Mac, after one warm-up pair per workload.
Both processes attempted 240 updates, excluding the first 20 intervals.
Each row shows medians across three measured runs except for the maximum,
which covers every measured interval.

| Workload | Build | p50 ms | p95 ms | p99 ms | Worst ms | CPU ms |
|---|---|---:|---:|---:|---:|---:|
| Scroll | Before | 8.56 | 25.54 | 25.93 | 1019.11 | 533.54 |
| Scroll | Paced | 16.67 | 17.58 | 17.81 | 59.48 | 548.30 |
| Typing | Before | 16.38 | 24.85 | 25.76 | 1014.52 | 515.56 |
| Typing | Paced | 16.67 | 17.37 | 17.85 | 59.87 | 589.54 |

Five of six measured control runs had a gap above one second. All six
paced runs stayed below 60 ms. The host limits bursts to the reported
display rate and can cover a stalled Metal layer with software snapshots.
This increases CPU cost in some runs. These intervals measure application
callbacks and include software frames. They cannot establish when the
compositor displayed a frame. The GPU smoke test separately delays one
request by a second and verifies multiple snapshots, Metal recovery and
removal of the temporary layer.

```sh
tools/with-odin python3 packages/platform/macos/build.py build benchmarks/interaction -o:speed -out:build/paced
caffeinate -di python3 benchmarks/interaction/run.py --cnc-only --cnc build/paced --pairs 3 --attempts 1 --out build/pacing.csv
python3 benchmarks/interaction/summary.py build/pacing.csv --max-gap-ms 100
```

Pass `--before PATH` to the runner to alternate with a saved control
binary. The optional 100 ms limit checks CNC only. It is a stall detector
for this machine, not a 60 Hz frame budget.

The [Workbench sidebar check](pacing-sidebar.csv) uses Metal presentation
timestamps. Two of three runs completed. Across 32 measured transitions,
the median first width change was 31.49 ms, above the 20 ms target.
Median completion was 162.76 ms and the p95 presentation interval was
16.67 ms, with 11 of 242 intervals above 25 ms. Attempt two timed out
on step four with 1,157 zero presentation timestamps. The software path
cannot supply a Metal presentation timestamp.

A [final CNC-only repeat](recovery.csv) after adding the longer deadline
for expensive frames passed the 100 ms check. Scroll p95 was 17.44 ms
with a 25.66 ms maximum. Typing p95 was 17.41 ms with a 17.84 ms maximum.
Each workload completed three measured runs. This series had no alternating
control. Use the paired series above to assess the before/after change.
See the [stress results](../scenes/README.md) for software frame counts.

### Sidebar visibility and recovery

Two instrumented failures began when AppKit reported that the window
was fully covered during step nine. The second occurred while the window
was still key. Focus alone cannot establish that frames are visible.
The host now suspends rendering while covered and coalesces redraws on
reveal. An AppKit smoke test orders the window out, requests eight redraws
and verifies one new Metal frame after the window returns.

For reproducible presentation tests, `CNC_BENCH_WINDOW` opts into a
floating test window. It has no effect on normal builds. This changes
the test environment and leaves the timing rules intact. Each target
still needs a positive Metal presentation timestamp. The 20-second
watchdog and four warm-up transitions are unchanged.

The [initial series](visible-sidebar.csv) and [final repeat](visible-sidebar-final.csv)
each completed 3/3 processes. In the repeat, the 48 measured transitions
had 413 presented and 15 skipped frames. The median first width change
was 31.33 ms, missing the 20 ms goal. Median completion was 162.15 ms,
the longest transition took 170.54 ms and the p95 interval was 16.67 ms.
Fourteen of 365 intervals exceeded 25 ms.

```sh
tools/with-odin python3 packages/platform/macos/build.py test apps/workbench -define:CNC_BENCH_WINDOW=true -define:CNC_SIDEBAR_BENCH=true -define:ODIN_TEST_INLINE=true -o:speed -keep-executable -out:build/visible-sidebar >build/visible-1.log 2>&1
for i in 2 3; do
  caffeinate -di build/visible-sidebar >"build/visible-$i.log" 2>&1 || exit 1
done
python3 benchmarks/interaction/sidebar.py build/visible-[1-3].log --out build/visible-sidebar.csv
```

### Per-window schedule and Metal reservation measurements

The [sidebar trace](window-schedule.csv) and [20,000-cell dashboard](../scenes/window-schedule.csv)
ran on the same 60 Hz display in visible windows. Each sidebar process warmed
up with collapse, hide, show and expand, then repeated the cycle four times.
The dashboard used ten warm-up callbacks and 60 measured intervals per process.
All six processes completed. No software frames occurred during warm-up or
measurement. All times below are milliseconds.

| Process | First width change p50 / p95 | Sidebar interval p50 / p95 | Completion p50 / p95 | Presented / skipped | Dashboard interval p50 / p95 |
|---|---:|---:|---:|---:|---:|
| 1 | 29.83 / 37.82 | 16.67 / 16.67 | 158.61 / 168.25 | 138 / 4 | 32.66 / 34.13 |
| 2 | 29.87 / 36.44 | 16.67 / 16.67 | 158.34 / 169.77 | 138 / 3 | 32.91 / 33.83 |
| 3 | 29.69 / 36.85 | 16.67 / 33.33 | 158.13 / 168.77 | 132 / 9 | 32.73 / 50.16 |

Across 48 transitions the median first width change was 29.79 ms, above
the 20 ms goal. The prior measurement was 31.33 ms. Pooled interval p95
was 16.67 ms, with 16 of 360 intervals over 25 ms. Median completion was
158.15 ms and the longest took 169.77 ms. Only positive presentation
timestamps count toward timing. Sixteen skipped frames remain in the CSV.

On the first visible frame, median input to pre-commit was 3.98 ms.
Median pre-commit to GPU start was 0.77 ms, GPU execution was 0.19 ms,
and GPU end to presentation was 25.54 ms. These are independent medians.
The last interval includes display timing and compositor delay. Direct
presentation with display sync disabled raised interval p95 to 30.42 ms
in a single-process trial, so the production path keeps synchronized
presentation. The sidebar requests the next drawable during active animation.

The dashboard measures callback intervals. Median run p50 was 32.73 ms and
median run p95 was 34.13 ms against the previous 33.93 ms p95. The third
run reached 50.16 ms p95. The full series includes this run.
