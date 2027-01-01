# CNC renderer benchmark · 26 December 2026

Apple M4, macOS 27.3.1 arm64, 60 Hz. CNC was built with Odin dev-2026-12-nightly 709b1cf and speed optimization. The reference is GPUI 0.2.2 from the locked Rust release build. The control binary is CNC at dfdf7cc. All CNC builds here used the native AppKit host. The clock calibration ratio was 1.00006.

[Reproduction](README.md) · [Launch](m4-adaptive-launch.csv) · [Idle](m4-adaptive-idle.csv) · [CNC control](m4-adaptive-launch-control.csv) · [Scroll](m4-adaptive-scroll.csv) · [Editor](../editor/m4-adaptive.csv)

## Static Hello

Both windows requested 402 × 700 pt and settled at 402 × 732 pt including chrome. Twelve warm pairs alternated launch order after one excluded warm-up pair. The probe polls WindowServer every 2 ms. Window detection can precede text presentation. Each number is the median across runs.

| Metric | CNC | GPUI |
|---|---:|---:|
| Window detection | 157.33 ms | 142.77 ms |
| Physical footprint at 1.5 s | 21.18 MiB | 77.99 MiB |
| Peak footprint through 1.5 s | 21.20 MiB | 78.06 MiB |
| Resident size at 1.5 s | 74.39 MiB | 76.83 MiB |
| Footprint at 22 s | 20.99 MiB | 25.95 MiB |
| Idle CPU, seconds 10–22 | 0.0042% | 0.0064% |

GPUI showed a window first in eight of twelve pairs. CNC had a smaller process footprint in all twelve pairs. The idle series has only two pairs. CPU measurements this small do not establish a reliable ranking.

## Interactive work

Workbench scrolled from record 1 to 259 in a virtual list of one million records. After a warm-up pair, six pairs alternated the old and new binaries. Each run excluded ten frames and measured 120 intervals. Medians of run-level p50 and p95 were 16.69 and 17.96 ms before, 16.69 and 17.93 ms after. This is effectively unchanged. Both windows use Metal at this size. The measurement includes display pacing.

The editor enqueued 240 synthetic inputs via the surface timer. Layout plus paint p99 was 0.631 ms and enqueue to frame inspection p99 was 17.302 ms. This excludes OS input delivery and presentation. Earlier SDL editor data used a different queue. Neither interactive workload has a matching GPUI control.

## Paired comparison with the prior CNC binary

A separate six-pair series with alternating order after one warm-up compared old and new Hello binaries. Window detection medians were 125.37 ms before and 125.77 ms after. The 0.40 ms difference is smaller than the polling interval. Footprints were 21.15 and 21.11 MiB at 1.5 seconds. Absolute launch times varied between series, so only compare binaries within the same series.

## Interpretation

Small static windows can stay on a snapshot, while animated or large windows start on Metal. A dense or repeatedly expensive snapshot promotes the next requested draw within 500 ms. The initial cutoffs of 500 clipped paint commands or two consecutive raster times at or above 70% of a frame budget need tuning across devices. The Hello and Workbench timings measure opposite ends of the policy. They do not establish the optimal switching point.
