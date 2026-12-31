# Desktop APIs in CNC 0.0.38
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

Drag empty header space to move the window. CNC uses visible control bounds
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

The macOS CLI builds the AppKit host. `.GPU` starts Metal immediately.
The SDL adapter uses Metal or Vulkan and remains selectable with
`CNC_BACKEND=sdl`. Windows and Linux use the SDL adapter.

On macOS, the default `.Automatic` mode starts a nonanimated window on a Core Animation
layer when the logical area is at most 589,824 square points and the backing
image fits in 6 MiB (1,572,864 RGBA pixels). The software renderer paints at
the backing scale and transfers the completed pixels to Core Graphics.
The layer can satisfy repeated exposure events without building another
frame. Changing size, scale or application state triggers a new draw.

The fifth draw in a 160 ms burst or exceeding either size limit promotes
the window to Metal. Promotion is one way until close. Large windows and
main windows with an animation callback start on the GPU. Use
`render_mode = .GPU` to avoid paying for promotion during an interaction.
The raw surface API requires explicit opt-in through `adaptive = true`
on a GPU surface.

The native adapter uses Core Text for single lines and attributed strings
for wrapped text. Both render paths share measurements and drawing commands.
The Metal host requests a drawable on a worker only when a window needs
a frame. Each window can have one pending request. The event loop continues
handling timers, other windows and scrolling. A resize invalidates a stale
drawable. Keyboard and button events targeting a pending window wait for
its updated layout so they reach the correct control. The renderer builds
the latest view and resolves label textures when the drawable arrives.
Windows without an animation callback use up to two drawables and one
outstanding command buffer. Animated windows use up to three drawables and
two outstanding command buffers.

Each window retains up to 8 MiB of label textures from the latest frame,
measured using Metal's allocated resource size. A label can move without
being rasterized again. Changes to text, typeface, size, line spacing, wrap
mode, color or bounds require a different texture. A backing-scale change
clears the cache. Textures in use by the current frame or pending GPU work
can temporarily exceed the reuse budget.

If Metal initialization fails, the host can still draw a software snapshot.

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
