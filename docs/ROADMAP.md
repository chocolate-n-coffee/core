# CNC macOS preview

The CLI reports 0.0.22. Each row represents a milestone in this working tree.
These are implementation checkpoints. No public releases or Git tags were created.

| Version | Available | Remaining work |
| --- | --- | --- |
| 0.1 | Frame timings, bounded text cache, Metal batch counts, million-row stress case, redraw on demand | Long-running memory and GPU profiling |
| 0.2 | AppKit frame autosave, View menu, tray, transparent title bar, scoped shortcuts, secondary font fallback, accessibility labels and frames | VoiceOver actions and focus testing, broader script coverage, system-wide shortcuts |
| 0.3 | Resizable split view, one detachable inspector, virtual tables and flat indexed trees, custom paint callback, command search | Multi-panel drag docking, editable grid, rich text and image/SVG widgets |
| 0.4 | Linear, smooth and damped spring interpolation, timed redraws, Reduce Motion, animated chart | General layout transitions, shadows, gradients and blur |
| 0.5 | Build watcher with restart, F12 inspector, state and performance overlay, replay comparisons, documentation | General hot reload, Storybook coverage and persistent visual baselines |
| 0.6 | Preview clock, input replay, PNG, semantic JSON, source hints, stdio MCP | Native effect replay and broader source coverage |
| 0.7 | Local app bundles, embedded fonts and shaders, dependency relocation, signing and verification, macOS CI definition | Notarization, update and crash reporting, compatibility policy and public release checks |
| 0.8 | Session-owned widget subtrees, explicit dependency revisions, hit and miss counters in F12 and preview JSON | Automatic dependency discovery |
| 0.9 | Incremental measurement and placement for retained children, Metal vertex reuse and profiling | Partial GPU uploads, damage tracking and long-running memory benchmarks |
| 0.10 | Fenwick prefix sums, variable-height lists, bounded row arena reuse | Incremental insert and delete in the height index |
| 0.11 | UTF-8 piece table, undo/redo, visible line painting, CoreText font selection | Contiguous field snapshots and long-line costs |
| 0.12 | Bounded HTTP GET and async delivery, SQLite cache and Keychain APIs | EmDash CLI replacement, active transfer cancellation |
| 0.13 | Display-paced animation, skipped deadlines, frame cap and Reduce Motion | Presentation timestamps and frame pacing on other displays |
| 0.14 | Live semantic inspection, source locations, rolling frame percentiles and actor counts | Full allocation traces and GPU timing |
| 0.15 | Live MCP, scripted recording and replay, opt-in checkpoint restore | Arbitrary native event capture and effect sandboxing |
| 0.16 | Archive verification, dependency checks, checksums and development flag checks | Developer ID distribution, notarization and update delivery |
| 0.17 | Adaptive Core Animation and Metal presentation, lazy glyph pages, corrected CPU sampling | Metal driver peak memory and longer power traces |
| 0.18 | Component metrics, vector icons, searchable dual-theme Workbench gallery | Additional icon sets |
| 0.19 | Form groups, OTP, avatar, typography, navigation, sheet, hover card | Image avatars and interactive hover popups |
| 0.20 | Table query and paging, carousel, drawer, code blocks and row direction | Full bidirectional text shaping and locale sorting |
| 0.21 | Toolbar, draggable window regions, tab reorder, one detached panel, property grid, editors | Multi-window docking, WYSIWYG editing |
| 0.22 | Bar, line and area charts, chat, attachments, questionnaire and trace | Multiple series and richer message formats |

See [Components](COMPONENTS.md), [Desktop APIs](DESKTOP.md) and [measurements](../benchmarks/hello/V017.md).

## Migration

Use `.GPU` for immediate SDL GPU rendering. Existing named widget constructors remain available. If you use positional
`Build_Context` literals, append a nil scene after the clock or switch to named fields. Use named
fields for `Frame_Profile`, `Canvas`, `Layout_Node`, `Application` and `Widget`.
Custom canvases can leave the optional paint callbacks unset. Rebuild the CLI to refresh
embedded starter sources. Existing generated projects retain their own copies.

## Local checks

Run `build/cnc test --native` from a desktop session and `python3 tools/verify.py`
from the repository root. Run `build/cnc bundle` to verify the app signature.
CI runs the software checks without requiring an interactive Metal display.

## Local verification on Apple Silicon

The 0.17 macOS suite passed 56 tests, including GPU pixels and the detached panel.
The bundled executable rendered 26 frames before closing in its timed smoke
test. Run it with `build/workbench.app/Contents/MacOS/workbench --smoke`.
The local Homebrew SDL3 library targets macOS 27.2 and the linker targets
27.0. Compatibility with earlier macOS versions has not been validated.
