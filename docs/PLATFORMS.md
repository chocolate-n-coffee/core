# Platform preview

Use the same source for the [counter](../apps/counter/main.odin) on macOS and web.
Run these commands at repository root after installing the toolchain in the
[README](../README.md). Rebuild the CLI when embedded templates change.

```sh
tools/with-odin odin build apps/cli -out:build/cnc
tools/cnc build --target macos --app counter
tools/cnc build --target web --app counter
tools/cnc dev --target web --app counter
```

The web builder needs Python 3, Odin and wasm-ld. It also checks the Rust
toolchains directory for wasm-ld. It writes static files to
`build/web/counter/`. The dev command builds once and serves that directory
on loopback port 8080. Rebuild and refresh to pick up changes.

1. Visit http://127.0.0.1:8080/ and edit the counter label. Press Tab and Enter.
2. Enable **Show preview**. The card contains a drawn meter and button plus
   an HTML editor. Both editors update the same actor.
3. Visit http://127.0.0.1:8080/?backend=webgpu and enable the preview again.
   Inspect the canvas's `data-backend` attribute. It starts on Canvas 2D and
   switches when a GPU device is ready. On device loss the runtime replaces
   the canvas and redraws the same state with Canvas 2D.

## New projects

The CLI bundles local source packages. After `cnc create Example`, enter
the project and run `cnc platform add web`, then `cnc build --target web`.
The starter writes `build/web/app/`. Install the sample component package
with `cnc add charts` and import `charts "cnc:charts"`. The installer leaves
existing package directories alone. Older generated projects need the new
portable contracts and a WASM-compatible main before adding the plugin.
Keep OS-specific imports such as `core:os` in native entry points.

| Target | Implementation | Current validation |
| --- | --- | --- |
| macos | AppKit and Metal, desktop compatibility facade | Native suite, preview replay and signed local bundle |
| web | Standalone Odin WASM and JS modules | Chromium, Canvas 2D, software WebGPU and Apple Metal 3 |
| linux | Linux target manifest and shared SDL3 host | Cross-target type check |
| windows | Windows target manifest and shared SDL3 host | Cross-target type check |

Explicit desktop builds require the corresponding OS. Linux and Windows
also need SDL3 and SDL3_ttf. Existing desktop commands without a target keep
their previous backend selection. The Workbench gallery uses
`moon run web:build`. See the [Astro package](../packages/astro/README.md) for reusable components.

## Local components

Run `cnc add --path ../example_meter` in a project to install a local
source package from a directory named `example_meter`. The CLI copies
the listed Odin files into `packages/example_meter` and refuses to
replace an existing package. Import it as `"cnc:example_meter"`. A package
can compose widgets, attach a custom paint callback and request a Canvas
surface without changes to the core widget enumeration. Only install code
you trust. The compiler builds it into the application.

```json
{"id":"example_meter","contract":1,"files":["meter.odin"]}
```

Use one flat directory. Both targets check the manifest version, filenames
and existence before building. See the [meter](../packages/charts/meter.odin)
and [generated project test](../tools/verify_targets.py).

## Surface ownership

The web root uses DOM. Descendants inherit their parent's surface. Wrap
a subtree with `app.on_surface(card, .Canvas)` and a child with
`app.on_surface(editor, .Native)` to return to DOM. Custom painters use
Canvas automatically. Desktop hosts ignore these hints. Keep widget keys
stable and unique among siblings. CNC computes logical bounds and clips.
The browser owns HTML editing, composition and selection. Strings passed
to an actor are borrowed, so copy retained text into the snapshot.

The runtime positions keyed elements using CNC bounds, starting a new
drawing layer after a native overlay. Drawn buttons also provide keyboard
controls. Text fields keep browser editing, composition and selection.
Modal controls isolate focus and restore it on dismissal. The runtime
supports wheel, keyboard and touch scrolling. Use stable keys for stateful
controls and lists. The web bridge accepts up to 8192 UTF-8 bytes per edit.
The sample stores at most 256 bytes.

The standalone host implements the portable subset of Application. Desktop
windows, OS menus and Keychain APIs remain platform-specific. Browser file
selection in the playground passes the filename. Mobile IME, VoiceOver
navigation and non-Chromium browsers still need device testing.

## Regression checks

```sh
python3 tools/verify_boundaries.py
tools/with-odin python3 tools/verify_targets.py
node tools/verify_platform.cjs
CNC_GPU_TEST=1 node tools/verify_platform.cjs
node tools/verify_web.cjs
```

Run after the builds above and the documentation build. The browser checks
use playwright-core and Chromium. Set CHROMIUM for a custom executable.
Set CNC_BROWSER_TEST=1 for the generated starter navigation test in
verify_targets.py. The software GPU run exercises shader compilation and
device replacement. For the Metal runs set CHROMIUM to the full Chrome for
Testing executable and use `CNC_GPU_TEST=metal` with both browser checks.
Run `node tools/bench_web.cjs` for the [hardware comparison](BACKENDS.md).
