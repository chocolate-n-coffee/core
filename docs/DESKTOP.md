# Desktop APIs in CNC 0.0.40
## Unified macOS title bar

Set `unified_titlebar = header` in `app.Application` to put CNC controls next
to the native close, minimize and zoom buttons. Omit the callback to keep the
standard window. The callback has the same signature as `view` and receives
the space available after AppKit lays out its buttons. The body starts below
the header. Leave its top toolbar empty unless you want a second row.

Run `cnc add blocks` and import `"cnc:blocks/headers"` for the optional workspace layout. It keeps the
navigation and panel actions on opposite sides and lets the middle label shrink.

```odin
header :: proc(s: State, ctx: ^app.Build_Context(Message)) -> app.Widget(Message) {
    return headers.workspace(ctx, {app.button(ctx, "Back", {action=.Back})},
        app.text(ctx, "Workspace / Notes"),
        {app.button(ctx, "Panel", {action=.Panel}, selected=s.panel)})
}
```

On macOS, dragging empty header space moves the window once the pointer
travels 3 points from the press. Double-click and release in empty space to
toggle zoom and restore. Dragging cancels the double-click. Zoom is disabled
in full screen. CNC uses visible control bounds
for clicks and measures the native buttons again after resize and fullscreen
changes. The preview and SDL hosts display the row inside the content area.

Run the [example with search](../examples/unified-titlebar/main.odin) using
`tools/with-odin python3 packages/platform/macos/build.py run examples/unified-titlebar`.
To test native routing on an unlocked Mac, run

```sh
clang -fobjc-arc -framework AppKit -framework UniformTypeIdentifiers -framework QuartzCore tools/verify_titlebar.m -o build/check-titlebar
build/check-titlebar --fullscreen
```

## Renderer selection

CNC selects a renderer independently for each window. On macOS, the CLI
uses the AppKit host. Remove the former `render_mode` field from Application
and the `gpu` and `adaptive` fields from Surface_App. The legacy
`CNC_BACKEND` environment variable has no effect. Windows and Linux use SDL.

Large windows and main windows with an animation callback start on Metal.
Other windows start on Core Animation with a software snapshot if the logical
area is at most 589,824 square points and the backing image fits in 6 MiB
(1,572,864 RGBA pixels). Crossing either limit or drawing five times in
160 ms promotes the window to Metal. For a small static window CNC attaches
the first snapshot before showing the window. A Metal window is shown before
requesting its first drawable.

The [rendering policy](../packages/domain/rendering/policy.odin) also uses
feedback from completed snapshots. On the next requested draw within 500 ms,
CNC promotes a window if its last frame had at least 500 visible paint
commands **and** consumed at least half a frame budget, or if two consecutive snapshots each took at least 70% of a frame
budget. Samples more than 500 ms apart break the streak. These are initial
heuristics. The budget uses the display's reported maximum refresh rate
with a 60 Hz fallback. The timer covers rasterization and layer submission,
excluding the application callback. Retained commands count when replayed.
An idle window never redraws just to switch renderers. Promotion lasts until
the window closes.

The native adapter uses Core Text for single lines and attributed strings
for wrapped text. Both render paths share measurements and drawing commands.
AppKit reports full window occlusion separately from focus. While the
window is covered, the host keeps pending redraws but skips both Metal
acquisition and software rasterization. Timers, mailbox posts and other
windows continue. On reveal the host wakes the event loop and draws the
latest state once, even if the compositor dropped the last submission.
A partially visible inactive window continues to render.

The Metal host requests a drawable on a worker only when a window needs
a frame. Each window can have one pending request. The event loop continues
handling timers, other windows and scrolling. A resize invalidates a stale
drawable. Keyboard and button events targeting a pending window wait for
its updated layout so they reach the correct control. When a drawable arrives, the app builds its latest view. On macOS the main
thread submits an immutable copy of the display list to a serial Metal
queue for that window. The queue resolves labels, encodes and commits the
frame. Drawable reservations also bound the number of pending commits.
Window teardown drains outstanding encoding work. A successful asynchronous
submission means the queue accepted the list. Encoding failures are logged.
The first handoff from a software snapshot and synchronized sidebar draws
drain earlier work and run on the main thread for Core Animation ordering.
Input, actor transitions, layout and animation sampling still need the app
thread. A submitted frame can finish during a long handler, but subsequent
animation states wait for the handler to return.
Each Metal layer allows up to three drawables. Windows without an animation
callback allow one outstanding command buffer. Animated windows allow two.
The extra drawable lets a worker acquire a texture while the compositor
still holds the preceding image.

During sustained redraws the host schedules one frame per display period
using the screen's reported maximum refresh rate. A dirty window can
prefetch one drawable before the deadline. It checks size and scale again
when consuming it. The host resets its schedule after a delay greater
than a quarter period, avoiding a burst of catch-up frames. Idle windows
do not request frames or run a periodic timer.

The normal acquisition deadline is two refresh periods after the frame is
due. If the last frame had at least 500 commands and took half a period
or more to build, the host allows four periods to avoid an expensive CPU
paint during ordinary GPU backpressure. On expiry the host runs layout and rasterizes the current frame into a temporary layer
above Metal. The canvas reports `metal=false` for those frames. The pending
request stays on its worker. Each subsequent redraw checks for recovery,
and the next Metal presentation removes the temporary layer in the same
Core Animation transaction. This bounds the wait for acquisition. Large
software paints can still take longer than a frame budget.

CNC caches shaped Core Text lines across measurements, positions and tints.
The shaping cache has soft limits of 2,048 entries and 1 MiB of estimated
cost. Short single-line labels at a stable position can reuse their previous
command before shaping when the input and style still match.
Metal can batch a shape ahead of pending text if they cannot cover
the same pixel center. Both the batcher and shader clip use half-open
sample bounds in backing pixels. An edge at x maps to ceil(x − 0.5).
This keeps adjacent fractional cells together without a tolerance that
might hide a real overlap at 2× scale. A shared sample forces a flush. The encoder writes only changed 64-byte
instances into shared buffers, one buffer per in-flight slot. Identical fills,
strokes and shaped labels retain their immutable commands at stable display
list positions. The encoder can skip rebuilding a GPU record when the
command, backing geometry and bound resources still match that slot. A
resize, scale change, buffer replacement or skipped texture invalidates the
corresponding reuse. Each frame still draws the visible content.

Short single-line ASCII labels containing digits can share a glyph atlas.
Core Text supplies the glyphs and positions. Metal retains geometry in local
coordinates and applies position, clipping and tint at draw time. Glyph
origins are rounded to backing pixels, so text can differ slightly from the
software snapshot. A window keeps up to four font pages per backing scale,
each with 128 slots of up to 32 glyphs and a separate pool of 1,024
compact slots for up to four glyphs. Pending frames keep their slots
until the associated instance buffer can be reused safely.

Truncated, wrapped and complex text, unsupported fonts and overflow use
whole-label textures, up to 16 per draw. The previous frame's reuse cache
has an 8 MiB budget, charged by texture allocation size or reserved glyph
geometry per line. Atlas textures and their backing buffers are separate.
A scale change clears the cache and pages. Pending GPU work may retain
older resources until completion.

If Metal initialization fails, the host can still draw a software snapshot.

## Retained window overlays on macOS

Use `ui.retained_overlay` in a native canvas frame for decorative content
that moves or fades independently of the app. For example, a drag preview
can move between two positions without rebuilding the image. The draw
callback gets a temporary local canvas with the default font. Draw in local
coordinates and avoid retaining that canvas. One key identifies one
overlay per window. Submit keys once each frame in back-to-front order.
Omitting a key removes its layer.

```odin
ok := ui.retained_overlay(canvas, 42, revision, bounds, 1, 0.18,
    proc(local: ^ui.Canvas, r: ui.Rect, _: rawptr) {
        ui.fill_rounded(local, r, 8, ui.rgb(42,188,150))
    })
```

The layer stores a raster image. Position and opacity changes update
Core Animation properties. A changed size, backing scale or revision
rebuilds the image. Increment the revision for text, theme and other
content changes. Duration is in seconds. Zero duration or system Reduce
Motion snaps to the target. The layer sits above the base canvas and has
no input or accessibility nodes. The host canvas clip does not apply.
Offscreen targets and duplicate keys return false. Width and height
are limited to 8,192 backing pixels each and area to 16,777,216 pixels.

See the [blocked thread probe](../benchmarks/overlay/main.odin) and
[renderer measurements](../benchmarks/interaction/README.md).

## Indexed rows

`core.make_sum_tree(count, initial_height)` creates a Fenwick tree. Call
`core.destroy_sum_tree(&tree)` with the same allocator on teardown. The
public `cnc_core` operations use zero-based indices. `sum_prefix(&tree,n)`
returns the extent before item n. `sum_seek(&tree,y)` finds the first row
ending past y. `sum_set(&tree,i,h)` updates a nonnegative height. Each
operation takes logarithmic time. Layout coordinates remain f32.

```odin
list := app.indexed_list(ctx, &model.heights, model.revision, build_row, data, key = 42)
```

Keep the heights and data alive through layout. Bump the revision whenever
row content changes. Use stable keys for editable controls. The session
retains visible rows and recycles up to 16 vacated arenas. A recycled arena
is reset before another builder sees it. The frame profile distinguishes
`rows_reused` from `rows_recycled`. The original fixed-size list uses frame
storage and requires no revision.

### Fixed-height tiles

Use `app.tiled_list` for pure row builders. The session builds groups of
eight rows on demand and registers only visible controls. Each visible row
caches its intrinsic measurements. Moving a row invalidates placement and
paint while retaining compatible measurements. Unmoved rows can reuse
placement and replay paint when their interaction state still matches. The last group
can be shorter. The profile counts reuse and recycling per tile for these
lists. See [Workbench Records](../apps/workbench/main.odin) for selection
invalidation.

```odin
list := app.tiled_list(ctx, count, 32, build_row, tile_revision, data, key = 42)
```

The callback `tile_revision(first, count: int, data: rawptr) -> u64` must
change its return value when any row in the group changes, including its
message bindings. Build strings and children with the supplied context
allocator. Keep borrowed references valid until invalidation. Avoid saving
pointers into the frame arena. Use `virtual_list` for rows that read the
clock or other inputs without a revision.

## Documents and editing

`core.Document` stores immutable strings and a sequence of slices. Call
`document_init(&doc,text)` with UTF-8, then `document_replace(&doc,lo,hi,text)`
with a half-open byte range on code point boundaries. `document_undo` and
`document_redo` return a byte position and a success flag. Free the string
returned by `document_range` with `delete`, and call `document_destroy` when
finished. The piece table walks descriptors linearly. Long edit histories
can be compacted by reinitializing from a materialized snapshot.

Text fields support Cmd-Z and Shift-Cmd-Z. Fields cap history at 256 changes
and start a new history on external replacement. Multiline painting starts
at the first visible line. The field still keeps contiguous UTF-8 for
actor callbacks, updates the line index from the changed offset onward,
and materializes undo results. Editing a huge line can still be expensive.

## macOS services

- `app.system_font(sample)` asks CoreText for a local fallback face. Pass
  successful bytes as `secondary_font` and delete them after `run`.
- `app.http_get(url)` uses libcurl with a 10 second deadline, 1 MiB response
  limit and no redirect following. Check both error and status. Delete the
  returned body. For a UI effect, use `http_get_async` with a mapper that
  copies any required bytes into the message and a disposer for owned data.
- `store_open`, `store_put`, `store_get` and `store_close` provide a local
  SQLite cache. Delete successful read results. Use `keychain` with an
  app-specific service and account for secrets. Reads return owned strings
  and a macOS status code. Run blocking operations on a worker.
- Inkwell still uses the EmDash CLI for OAuth and Markdown conversion.

## Animation, diagnostics and automation

`Application.animate` requests another frame at the current display rate,
optionally limited by `max_fps`. Reduced Motion suppresses the timer.
F12 shows p99 and the over-budget count from the latest 240 UI callbacks.
These CPU costs exclude GPU execution and presentation.

Start `build/cnc dev --native` in one terminal. This explicitly enables a
local development mailbox. Run the following in another terminal at the
same project root. Add `--app NAME` consistently for other applications.

```sh
build/cnc inspect --native
build/cnc profile
build/cnc record build/demo.json 'click=Commands' 'click=Search commands' 'type=Reset'
build/cnc live undo redo escape
build/cnc replay build/demo.json
build/cnc mcp --native
```

The live tool applies steps to the current window. Commands can trigger
real application effects. Use trusted clients. Live reports include labels,
source paths, focus, geometry, actor counts and timing. Recording stores
the supplied steps, including any typed text, in a new private file. Keep
secrets out of recordings. Plain `cnc mcp` offers documentation and isolated previews.
`click=LABEL` requires a unique actionable label. `id=NUMBER` targets a
semantic ID. `cnc click LABEL` and `cnc type TEXT` send a single live step.

During native development a successful rebuild checkpoints apps that supply
`reload_valid`. Only opt in for self-contained, nonsensitive value snapshots
that can round-trip JSON. Validate all indices and lengths before accepting
a restored snapshot. Workers, pointers, open handles, navigation and GPU
resources are recreated. Quit the watcher normally to remove its mailbox.

## Release checks

Run `build/cnc test --native`, `python3 tools/verify.py` and
`python3 tools/verify_live.py` on an unlocked Mac. `build/cnc release`
bundles, checks library paths and development flags, signs, archives,
extracts, verifies again and writes a SHA-256 sidecar. Signatures are ad hoc
unless CNC_SIGN_IDENTITY is set. Distribution through Apple and notarization
are separate steps.

## Assistant tools

Start `cnc mcp` over stdio from a project root. A client that supports
`mcpServers` can use this configuration with absolute paths substituted.

```json
{
  "mcpServers": {
    "cnc": {
      "command": "/absolute/path/to/build/cnc",
      "args": ["mcp"],
      "cwd": "/absolute/path/to/project"
    }
  }
}
```

The CLI embeds the gallery, starter router example and guides. Discovery works without compiling
the app. Use a CLI built from the same source revision as the project.

| Tool | Example arguments | Result |
| --- | --- | --- |
| `list_components` | `{"query":"sidebar"}` | Matching names, slugs, APIs and hints. Omit query for all entries. |
| `get_router_example` | `{}` | Typed routes, actor and view source in `files`, plus router guidance |
| `get_workspace_story` | `{"story":"feed"}` | Source and usage for feed, focus, surfaces, rows, motion, commands or split |
| `get_component_api` | `{"component":"button"}` | Odin signature and source file |
| `get_example` | `{"component":"button"}` | Workbench snippet that can reference local state and handlers |
| `search_docs` | `{"query":"focus"}` | Up to ten matches from the upgrade guide, ROUTER.md, DESKTOP.md, COMPONENTS.md and gallery APIs |
| `preview` | `{"steps":["click=Notes"]}` | Starter app state, semantic nodes, focus and timings |
| `check_layout` | `{"steps":[]}` | Empty bounds or clipping, including possible intentional scrolling |
| `check_accessibility` | `{}` | Missing labels and targets under 24 logical units on either axis |
| `compare_screenshot` | `{"before":[],"after":["click=Notes"]}` | Exact PNG byte equality. Overwrites build/preview.png with the second capture. |

Preview tools compile and execute project code on first use. Only use trusted
projects. Restart after source edits. Each replay starts fresh. Both checks
inspect enabled actionable nodes in the final frame and cannot establish
accessibility compliance. Use deterministic inputs for screenshot comparisons.
The optional `live` tool requires `cnc mcp --native` and a running
`cnc dev --native` session. Live actions can change real application data.

## Release the CLI and framework

Update VERSION in `apps/cli/main.odin`, run `python3 tools/sync_version.py`
to align web and Astro versions and documentation, rebuild the CLI, and run
`python3 tools/verify_upgrade.py` with Odin on PATH. To inspect the bundle
locally, use `build/cnc framework-archive build/framework.zip` with a fresh
output path. It includes optional web files and excludes application code.

A pushed Git tag matching the CLI version (for example `v0.0.34`) triggers
the macOS checks. After those checks pass, the release job publishes
`cnc-macos-arm64`, `framework.zip`, `SHA256SUMS` and generated notes.
Downloads use the chocolate-n-coffee/core GitHub releases. The CLI checks
the artifact against the checksum list from the same release.

The pre-lockfile hashes in `apps/cli/legacy.json` can be regenerated with
`python3 tools/legacy_manifest.py` from a full Git checkout.

## Native focus and text editing

A theme painter receives both `visual.focused` and `visual.focus_visible`.
Use the latter for a keyboard-only edge. Tab, Shift+Tab and keyboard
activation set it. A pointer press clears it while retaining logical focus
through release. Closing a dialog restores the opener's focus modality.

```odin
paint_control :: proc(t:^theme.Theme, variant:theme.Variant, visual:theme.Visual) -> theme.Appearance {
    look := theme.default_appearance(t,variant,visual)
    if !visual.focus_visible { look.focus = {} }
    return look
}
```

The default painter continues to show logical focus. Setting a transparent
focus edge leaves caret, selection and IME painting active. Empty fields
show their placeholder until typing or composition starts. Set
`tokens.colors.hover = tokens.colors.surface` for a flat hover fill and
choose `tokens.colors.selection` separately. A palette without a selection
color falls back to its hover color.

## macOS corner style

Set `tokens.corners = .Continuous` for a fourth-power curve on panels,
cards and control backgrounds. The default is `.Circular`. Both Metal
and software snapshots use the same contour for the fill, inset stroke
and rounded panel clip. Other canvas adapters can supply `continuous_rect`
or keep the circular fallback. The style leaves layout and hit bounds intact.

These offscreen examples use a 12 pt panel radius, a 6 pt inset and two
29 pt rows with an 8 pt radius and a 1 pt gap. Regenerate them with the
macOS GPU test and `-define:CNC_CORNER_PREVIEW=true`.

![Circular and continuous sidebar corners at 1×](corners-1x.png)

![Circular and continuous sidebar corners at 2×](corners-2x.png)

Supply the placeholder once through the field constructor. The built-in editor draws it while empty, including during keyboard and pointer focus. A custom painter can hide the focus ring without drawing a second placeholder.

### Keyboard interception

Desktop applications can set `on_key` with the same signature as `native`. The main window calls it on key down and key up after the general native callback, before commands and editor handling. Return true to consume an event. Return false for normal editing, IME input and shortcuts you do not own. The hook can run during a modal. For ordinary scoped shortcuts use `commands`. Keeping `native` unset allows macOS to sample the last divider position during busy frames.
