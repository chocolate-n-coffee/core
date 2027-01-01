# Native macOS Hello comparison

Apple M4, macOS 27.3 (26C62), Xcode 27.3. Exact 87e54bef2 used its
unmodified Hello release AppKit host. CNC used SDL_GPU with Metal.
Both request 402 × 700 pt and were observed at 402 × 732 with chrome.
No painted carrier, external plan or display-link changes were used.

[Raw pairs](m4-27.3-appkit.csv) include round zero, excluded from medians.

| Median of 10 alternating pairs | CNC | Exact |
|---|---:|---:|
| Window detected (ms) | 141.82 | 189.45 |
| Physical footprint (MiB) | 31.77 | 22.97 |
| Resident size (MiB) | 75.21 | 95.22 |

CNC showed a window earlier in all 10 pairs. The probe polls WindowServer
every 2 ms for a positive-alpha layer-zero window at least 300 × 450 pt,
then samples process memory after 1.5 seconds. RSS includes shared pages.
This measures warm process launch to window visibility, not completed text
rendering, interaction latency, scrolling or sustained memory use.
The OS, window dimensions and Exact renderer differ from the earlier painted run.

From Exact's checkout with its pinned Rust toolchains and Bun installed, run
`bun host/apple/build.mjs hello-apple --release --optimize speed`. Use the
local client path it prints for HELLO_APP. From CNC's root run

```sh
python3 packages/platform/macos/build.py build benchmarks/hello -define:APPKIT_SIZE=true -o:speed -out:build/cnc-native-hello
strip -x build/cnc-native-hello
codesign --force --sign - build/cnc-native-hello
clang -O2 -fobjc-arc -framework Foundation -framework CoreGraphics benchmarks/hello/measure.m -o build/measure
python3 benchmarks/hello/run.py --native "$HELLO_APP/Contents/MacOS/Hello"
```
