# Three native Hello windows

Apple M4, macOS 27.3. Same [AppKit setup](APPKIT.md), using the unmodified
Exact release host at 87e54bef2. GPUI 0.2.2 and CNC use the same requested
402 × 700 content size. All three measured 402 × 732 with window chrome.
Use the CNC, measure and Exact build steps in APPKIT.md, then run from the
repository root with Rust 1.99.1 and Xcode 27.3 available.

```sh
CARGO_TARGET_DIR="$PWD/build/gpui-native" cargo build --locked --release --manifest-path benchmarks/hello/gpui/Cargo.toml
WITH_GPUI=1 python3 benchmarks/hello/run.py --native "$HELLO_APP/Contents/MacOS/Hello"
```

[Raw data](m4-native-three.csv) excludes round zero from the medians below.
Each of six launch orders was measured twice after warmup.

| Median | CNC | GPUI | Exact |
|---|---:|---:|---:|
| Visible window, ms | 147.56 | 147.41 | 185.75 |
| Physical footprint, MiB | 32.12 | 78.41 | 22.94 |
| Resident size, MiB | 75.26 | 77.79 | 95.20 |
| Rounds with earliest window | 6 | 6 | 0 |

The CNC–GPUI median gap is smaller than the 2 ms polling interval.
Memory is sampled 1.5 seconds after detection. These results do not
measure text presentation, input latency or rendering throughput.
