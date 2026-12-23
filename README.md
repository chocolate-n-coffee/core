# CNC 0.0.22 · macOS preview

CNC is an Odin toolkit for desktop apps. Compose widgets in one
`cnc_app` view and send typed messages to an actor. Layout, focus,
text editing behavior, themes, and actor transitions can be tested
without opening an OS window.

[Desktop APIs and live tooling](docs/DESKTOP.md) · [Native benchmarks](benchmarks/hello/V017.md)

## Install

Use [Odin dev-2026-12](https://github.com/odin-lang/Odin/releases/tag/dev-2026-12),
[Moon 2.6.6](https://moonrepo.dev/docs/install), SDL3, and SDL3_ttf.
Keep `moon` on your `PATH`. Proto can pick up the Moon version from `.prototools`.
Workbench's Moon tasks and `tools/cnc` look for `odin` on `PATH` first, then
try `build/toolchain/odin-macos-*/odin`. Direct `odin` commands still need it on `PATH`.

The supported preview targets macOS with Core Animation and Metal. Use Xcode command line
tools, Python 3.9+ for project commands, and Homebrew for both libraries.

```sh
brew install sdl3 sdl3_ttf
odin build apps/cli -out:build/cnc
build/cnc doctor
build/cnc dev
```

Run `moon run workbench:run` and open **Components** to browse [80 live examples](docs/COMPONENTS.md),
switch themes and inspect the Odin source. For the [documentation website](apps/web/README.md),
run `moon run web:dev` after installing the web dependencies.

The default app is [Workbench](apps/workbench/main.odin). Scroll through a
million rows, choose Detach to move the inspector to a second window, or
press Command-K to search commands. F12 toggles inspection in development
builds. A source change restarts the app and resets its state.

See the [phase report](docs/ROADMAP.md) and [macOS guide](apps/web/src/content/docs/guides/macos.mdx).
Other platform backends remain in the source tree and are outside this preview.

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
moon run app:run
```

Running `cnc create` from a terminal prompts for the project name. It creates a
new folder and refuses to overwrite existing paths. The generated project
contains the framework source, fonts, shaders, and Moon configuration.

## Framework

| Package | Responsibility |
| --- | --- |
| [cnc_app](packages/cnc_app) | Public widget API, desktop setup, SDL adapters, worker replies and timers |
| [application](packages/application) | Widget composition, frame sessions, actor messages, and rendering and input ports |
| [domain](packages/domain) | Layout, interaction, navigation and text editing rules, independent of the host |
| [cnc_core](packages/cnc_core) | Public aliases for the domain types and procedures |
| [cnc_state](packages/cnc_state) | Typed actors, event queues, observers, and parent–child lifecycle |
| [cnc_theme](packages/cnc_theme) | Light and dark tokens, variants, and custom painters. The app can follow changes to the system theme |
| [cnc_ui](packages/cnc_ui) | SDL_GPU canvas, SDL3_ttf, native events, clipboard, IME, dialogs, and multi-window event loop |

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

On macOS, small windows without an animation callback start with a raster image
presented by Core Animation. A burst of draws or an increase in size moves
the window to SDL GPU (Metal on macOS). Set `render_mode = .GPU` on `app.Application` for
continuous interaction from the first frame. See [renderer selection](docs/DESKTOP.md#renderer-selection)
for thresholds and tradeoffs.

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

The GPU renderer can reuse the previous frame's vertices for unchanged
descendants. Text fields, custom paint callbacks and custom theme painters
draw normally. CNC submits a complete frame, including reused vertices.
A change to the glyph atlas invalidates cached drawing data.

F12 and preview JSON expose per-frame counts. `retained_hits` and
`retained_misses` count builders. `layout_reused` counts nodes whose
placement was restored. `paint_reused` counts replayed drawing ranges.
Software previews render every pixel again, so their paint count is zero.

## Verify

```sh
odin test packages/cnc_core -out:build/core-test
odin test packages/domain/navigation -out:build/navigation-test
odin test apps/margin/reading -out:build/reading-test
odin test packages/application -collection:cnc=packages -out:build/application-test
odin test apps/cli -out:build/cli-test
odin test packages/cnc_state -out:build/state-test
odin test packages/cnc_ui -collection:cnc=packages -out:build/ui-test
odin test packages/cnc_app -collection:cnc=packages -out:build/app-test
```

On a desktop session with a compatible GPU, run these additional tests
on the main thread:

```sh
odin test packages/cnc_ui -collection:cnc=packages -out:build/gpu-test -define:CNC_GPU_SMOKE=true -define:ODIN_TEST_INLINE=true
odin test packages/cnc_app -collection:cnc=packages -out:build/native-app-test -define:CNC_APP_SMOKE=true -define:ODIN_TEST_INLINE=true
odin test apps/margin -collection:cnc=packages -out:build/margin-test -define:CNC_MARGIN_SMOKE=true -define:ODIN_TEST_INLINE=true
```
