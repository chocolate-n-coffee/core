# CNC 0.0.40 · macOS preview

CNC is an Odin toolkit for desktop apps. Compose widgets in one
`cnc_app` view and send typed messages to an actor. Layout, focus,
text editing behavior, themes, and actor transitions can be tested
without opening an OS window.

[Desktop APIs and live tooling](docs/DESKTOP.md) · [Native benchmarks](benchmarks/hello/ADAPTIVE.md)

## Workspace stories

Try [seven shared Storybook examples](apps/storybook/workspace/main.odin) on
macOS and the web. They cover streaming scroll anchors, nested dialog focus,
rounded panels, row actions, interruptible motion, command suggestions and
responsive split panes. The [workspace guide](docs/COMPONENTS.md#workspace-stories)
includes build commands, lifetime rules and fallback behavior.

The MCP tool `get_workspace_story` accepts `{"story":"split"}` and returns
the source snippet and its guide. Rebuild the CLI to refresh embedded examples.

## Compact controls

Try **Button**, **Icons**, **Typography** and **Textarea** in Workbench or the
browser gallery. The [component guide](docs/COMPONENTS.md#compact-controls)
covers icon slots, label colors, font roles and a composer that grows from
one to seven rows. Rebuild the CLI and web assets together after upgrading.

Run `build/cnc mcp` over stdio and call `get_example` with
`{"component":"textarea"}` for the matching Odin snippet and sizing guidance.
See [assistant tools](docs/DESKTOP.md#assistant-tools) for setup and preview commands.

## Install

Use [Odin dev-2026-12](https://github.com/odin-lang/Odin/releases/tag/dev-2026-12),
[Moon 2.6.6](https://moonrepo.dev/docs/install).
Keep `moon` on your `PATH`. Proto can pick up the Moon version from `.prototools`.
Workbench's Moon tasks and `tools/cnc` look for `odin` on `PATH` first, then
try `build/toolchain/odin-macos-*/odin`. Direct `odin` commands still need it on `PATH`.

The supported preview targets macOS with Core Animation and Metal. Use Xcode command line
tools and Python 3.9+ for project commands.

```sh
odin build apps/cli -out:build/cnc
build/cnc doctor
build/cnc dev
```

Run `moon run workbench:run` and open **Components** to browse [81 live examples](docs/COMPONENTS.md),
switch themes and inspect the Odin source. For the [documentation website](apps/web/README.md),
run `moon run web:dev` after installing the web dependencies.

The default app is [Workbench](apps/workbench/main.odin). Scroll through a
million rows, choose Detach to move the inspector to a second window, or
press Command-K to search commands. F12 toggles inspection in development
builds. A source change restarts the app and resets its state.

See the [phase report](docs/ROADMAP.md) and [macOS guide](apps/web/src/content/docs/guides/macos.mdx).
Other platform backends remain in the source tree and are outside this preview.

## Try Liquid Glass

Open **Workbench → Components → Glass** to switch rooms, scroll through
messages and type a multiline reply. The sidebar, toolbar and composer
float over the thread. Messages and code keep their own backgrounds.

Wrap a group of controls with `app.glass` to opt in. For example, this
toolbar uses the current theme's corner radius.

```odin
bar := app.glass(ctx, app.toolbar(ctx, {back, title, menu}))
```

For ready-made layouts, run `cnc add blocks`, import `"cnc:blocks/floating"` and use
[`floating.sidebar`, `floating.toolbar` or `floating.composer`](packages/blocks/floating/floating.odin).
The [Workbench example](apps/workbench/examples.odin) shows how to layer them
over a scroll view and handle selection, edits and send actions.

Native Liquid Glass requires macOS 26 or later and a build with the macOS
26 SDK or newer. With Reduce Transparency enabled, on older systems, on
the web and in offscreen previews, CNC uses a solid theme surface.

## Included and optional packages

`cnc create` includes `cnc_state` and the UI runtime. Install optional
packages from the CLI's offline catalog in the project directory.

```sh
cnc packages
cnc add router
cnc add blocks
cnc add charts
```

Add only what you use. For [typed routing](docs/ROUTER.md), import
`cnc:cnc_router` after installing the router. Use `cnc update router` to
apply the CLI's package version and `cnc remove router` after removing
imports. `cnc install` resolves optional imports and restores locked sources
available in this CLI. Commit `cnc.lock` and the installed sources.
Use `cnc add --path DIRECTORY` for a local component with `component.json`
and `cnc platform add web` for the web host.

## Use CNC with an MCP client

Build the CLI as above. Configure a local stdio server with the absolute path
to `build/cnc` as the command, `["mcp"]` as arguments and the CNC project root
as the working directory. In this checkout, `tools/cnc` also finds a local Odin
toolchain. Rebuild the CLI after changing embedded guides or gallery data.

Call `get_router_example` with `{}` for the typed router example or
`search_docs` with `{"query":"cnc_router"}` for routing guidance.
Try asking your assistant to find the Sidebar API, show a Workbench example
and check the preview for clipped controls. See the [tool reference](docs/DESKTOP.md#assistant-tools)
for arguments and live mode.

## Astro components

The [@cnc/astro package](packages/astro/README.md) exports Button, Calendar
and CncApp. Run `moon run web:dev` and visit [the demo](http://localhost:4321/astro/).
Run `moon run web:wasm` to rebuild only the compiler outputs or
`moon run web:build` to build the entire documentation site.

## Standalone web preview

Build the [shared counter](apps/counter/main.odin) with Odin and wasm-ld.
The [web host](docs/PLATFORMS.md) uses DOM controls by default and supports
Canvas subtrees with optional WebGPU rendering.

```sh
tools/cnc build --target web --app counter
tools/cnc dev --target web --app counter
```

Open http://127.0.0.1:8080/ and enable **Show preview** to try the mixed
renderer. The documentation gallery shares the hybrid host. Append
`?surface=canvas` to the playground URL for the original Canvas 2D renderer
or `?backend=webgpu` to request WebGPU for drawn subtrees.

## Run the examples

[Inkwell](examples/inkwell/README.md) pairs a macOS writing client with an
EmDash blog. Start the blog and finish owner setup, then run
`examples/inkwell/run` to open the editor.

```sh
moon run margin:run
moon run storybook:run
moon run storybook:build
./build/storybook --catalog
moon run demo:run
```

- **Margin** is a read-only manuscript example. Pick a chapter, switch the
  inspector between Scene and Notebook, or try the three Scaffold presets.
  Below 904 logical units, the inspector moves into a drawer. Below 660, the
  sidebar also moves into a drawer. Its Newsreader font ships with
  its [OFL](apps/margin/assets/OFL.txt).
- **Storybook** previews Button, Tabs, and Scaffold at several widths.
  Change the style, resize the embedded viewport, or inspect the preview
  actor's events and snapshots. The `--catalog` view demonstrates forms,
  overlays, progress, tables, and scoped themes.
- **Demo** shows the three Scaffold configurations. Use the toolbar or keys
  1–3 to switch presets. Escape closes an open drawer.

## Create an app

```sh
moon run cli:build
export PATH="$PWD/build:$PATH"
cnc create my-app
cd my-app
cnc dev
```

Running `cnc create` from a terminal prompts for the project name. It creates a
new folder and refuses to overwrite existing paths. The generated project
contains the framework source, fonts, shaders, and Moon configuration.

On macOS, run `cnc build` and double-click `build/my-app.app` in Finder.
You can also use `cnc run` to open it without rebuilding. Edit the `[app]`
section in `cnc.toml` and replace `assets/icon.png` to customize the app.
Use `cnc build --binary` for a standalone executable or `cnc release` for
a signed app in a ZIP. See the [macOS guide](apps/web/src/content/docs/guides/macos.mdx).

## Upgrade an existing app

Use CNC 0.0.34 or newer. Older CLIs need a one-time replacement.
In the app root, commit local work first and review the proposed changes.

```sh
cnc self-update
cnc upgrade --check
cnc upgrade --dry-run
cnc upgrade
```

The CLI and framework have separate versions. `cnc self-update` replaces
the running CLI on macOS arm64. `cnc upgrade` uses the latest GitHub
release or a newer bundled framework. Use `cnc upgrade 0.0.34` to select a
specific version or `cnc upgrade --offline` to use only the installed CLI.
Add `--app NAME` if the desktop entry point is outside `apps/app`.

Commit the generated `cnc.toml` and `cnc.lock` together. CNC tracks framework
checksums and installed platform files, skips custom packages and leaves
app code alone. A conflicting local edit stops the upgrade. Save that edit
separately and restore the original framework file before retrying.
CNC builds the selected desktop app after changes and restores the framework
and version files if the build fails. Test web and other targets separately.

Projects without version files are checked against known 0.0.32 and 0.0.33
starters. For an unrecognized snapshot, add `--from-cli /path/to/old/cnc`
to both preview and upgrade. Only supply a trusted original executable.
CNC runs it in a temporary directory to compare pristine sources.
For 0.0.34, remove any explicit `render_mode` field from `app.Application`
in your code before upgrading. The macOS host selects the renderer.

## Framework

| Package | Responsibility |
| --- | --- |
| [cnc_app](packages/cnc_app) | Public widget API, desktop setup, worker replies and timers |
| [application](packages/application) | Widget composition, frame sessions, actor messages, and rendering and input ports |
| [domain](packages/domain) | Layout, interaction, navigation and text editing rules, independent of the host |
| [cnc_core](packages/cnc_core) | Public aliases for the domain types and procedures |
| [cnc_router](docs/ROUTER.md) | Typed destinations, navigation stacks, guards, URL matching and web history |
| [cnc_state](packages/cnc_state) | Typed actors, event queues, observers, and parent–child lifecycle |
| [cnc_theme](packages/cnc_theme) | Light and dark tokens, variants, and custom painters. The app can follow changes to the system theme |
| [cnc_ui](packages/cnc_ui) | Shared surface contracts, mailbox, timers, canvas ports and fallback SDL implementation |
| [platform](packages/platform) | macOS AppKit, Core Text and Metal adapters, browser DOM, Canvas 2D and WebGPU hosts |

Domain packages own the rules for their state. For example, navigation
remembers the previous focus while a modal is open and emits a control
activation only after accepting input. The application maps that event to a
typed actor message. The desktop host supplies [Canvas and Services](packages/application/ports.odin)
for painting, text measurement, clipboard access and IME placement.

Keep product rules in the app. [Margin's reader](apps/margin/reading) validates
chapter selections and reports chapter changes. Its view uses the resulting
revision to reset the manuscript scroll position. Generated projects keep
page transitions in `apps/app/workspace/navigation.odin` and views in
`apps/app/main.odin`.

Constructors such as `row`, `column`, `tabs`, and `scaffold` take child widgets
and use the frame allocator. Give items in reorderable lists a stable key
unique among siblings. Text-field callbacks borrow UTF-8 text for synchronous
dispatch. Copy it into the application's storage if it belongs in a snapshot
or a background job.

The original callback-based previews use the `cnc_style` compatibility
package. New apps use `cnc_theme` and `cnc_app`.

Atkinson Hyperlegible ships with its [OFL](packages/cnc_ui/assets/OFL.txt).
The text engine uses the glyphs available in the supplied fonts.

### Rendering

CNC chooses a renderer per window. Small, nonanimated windows start with
a snapshot presented by Core Animation. Large or animated windows start on
Metal. The host also promotes busy windows using their visible drawing
commands, raster time and redraw rate. See [renderer selection](docs/DESKTOP.md#renderer-selection)
for the policy and migration notes.

### Retaining part of a view

Use `app.retained` for a subtree that changes less often than the rest of
the window. [Inkwell](examples/inkwell/desktop/view.odin) skips sidebar
construction while editing a draft.

```odin
rail := app.retained(c, 1, {u64(s.connected), u64(s.dev), s.posts_revision,
    s.query_revision, u64(s.filter), u64(s.generation)}, s, sidebar)
```

Use a unique nonzero key per session. Include every input affecting the
builder, including message payloads, in the ordered list of values or
revisions. Track time explicitly for animations. CNC checks the builder,
viewport, theme and Reduce Motion automatically. The snapshot is passed
to the builder on misses. Nested calls share the outer dependencies.

Treat returned children as immutable. Allocate them with the builder's
context. Copy borrowed strings, slices and callback data into that allocator
if they could expire before the next rebuild. An absent subtree is released
at the end of the frame.

CNC lays out the retained root each draw so you can position and style it.
Its immutable descendants can reuse measurements and placement. Changes
to width, clipping, scroll position, inherited theme or display scale
invalidate the affected work. Focus and hit testing use current controls.

The macOS renderer can replay the previous frame's drawing commands for unchanged
descendants. Text fields, custom paint callbacks and custom theme painters
draw normally. CNC submits a complete frame, including replayed commands.

F12 and preview JSON expose per-frame counts. `retained_hits` and
`retained_misses` count builders. `layout_reused` counts nodes whose
placement was restored. `paint_reused` counts replayed drawing ranges.
The preview rerasterizes each frame, including reused drawing commands.

## Backends and verification

The CLI and Moon tasks select AppKit on macOS. The build driver creates a
temporary Odin collection containing shared contracts and the selected
adapter. Use the driver below for direct macOS builds. Linux and Windows
use SDL3 and SDL3_ttf.

```sh
python3 packages/platform/macos/build.py build apps/workbench -out:build/workbench
python3 tools/verify_boundaries.py
build/cnc test
build/cnc test --native
python3 tools/verify.py
```

The native suite opens test windows. macOS builds require no SDL installation.

The [browser playground](apps/web/README.md) uses the same example views
and actor transitions as Workbench. See [backend measurements](docs/BACKENDS.md).

## License

CNC is licensed under the [Apache License, Version 2.0](LICENSE).
Third-party materials retain their own licenses, including the
[Atkinson Hyperlegible font](packages/cnc_ui/assets/OFL.txt) and the
[Inkwell web starter](examples/inkwell/web/LICENSE).

### Check a local CNC build

Run `cnc version --json` to inspect the CLI binary SHA-256 (`build_id`), the deterministic digest of bundled framework file hashes (`source_sha256`, including Web), and the CLI's framework capabilities. In a CNC checkout, `checkout_mismatches` lists embedded files missing or different on disk. In a generated project, `project_mismatches` compares locked framework files with the CLI and local files. Optional packages are managed separately. Use `cnc --version` for the plain version number.
