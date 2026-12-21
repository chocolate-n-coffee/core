# CNC macOS preview

The CLI reports 0.7.0. Each row represents a 0.1 milestone in this working tree.
These are implementation checkpoints. No public releases or Git tags were created.

| Version | Available | Remaining work |
| --- | --- | --- |
| 0.1 | Frame timings, bounded text cache, Metal batch counts, million-row stress case, redraw on demand | Incremental layout across frames, long-running memory and GPU profiling |
| 0.2 | AppKit frame autosave, View menu, tray, transparent title bar, scoped shortcuts, secondary font fallback, accessibility labels and frames | VoiceOver actions and focus testing, broader script coverage, system-wide shortcuts |
| 0.3 | Resizable split view, one detachable inspector, virtual tables and flat indexed trees, custom paint callback, command search | Multi-panel drag docking, editable grid, rich text and image/SVG widgets |
| 0.4 | Linear, smooth and damped spring interpolation, timed redraws, Reduce Motion, animated chart | General layout transitions, shadows, gradients and blur |
| 0.5 | Build watcher with restart, F12 inspector, state and performance overlay, replay comparisons, documentation | State-preserving hot reload, Storybook coverage and persistent visual baselines |
| 0.6 | Preview clock, input replay, PNG, semantic JSON, source hints, stdio MCP | Native effect replay, live process control and automatic source locations |
| 0.7 | Local app bundles, embedded fonts and shaders, dependency relocation, signing and verification, macOS CI definition | Notarization, update and crash reporting, compatibility policy and public release checks |

## Migration

Existing named widget constructors remain available. If you use positional
`Build_Context` literals, add a trailing clock or switch to named fields.
Use named fields for `Application` and `Widget`. Rebuild the CLI to refresh
embedded starter sources. Existing generated projects retain their own copies.

## Local checks

Run `build/cnc test --native` from a desktop session and `python3 tools/verify.py`
from the repository root. Run `build/cnc bundle` to verify the app signature.
CI runs the software checks without requiring an interactive Metal display.

## Local verification on Apple Silicon

The macOS suite passed 44 tests, including GPU pixels and the detached panel.
The bundled executable rendered 26 frames before closing in its timed smoke
test. Run it with `build/workbench.app/Contents/MacOS/workbench --smoke`.
The local Homebrew SDL3 library targets macOS 27.2 and the linker targets
27.0. Compatibility with earlier macOS versions has not been validated.
