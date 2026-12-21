# CNC 0.7.0 · macOS preview

CNC is an Odin toolkit for desktop apps. Compose widgets in one
`cnc_app` view and send typed messages to an actor. Layout, focus,
text editing behavior, themes, and actor transitions can be tested
without opening an OS window.

## Install

Use [Odin dev-2026-12](https://github.com/odin-lang/Odin/releases/tag/dev-2026-12),
[Moon 2.6.6](https://moonrepo.dev/docs/install), SDL3, and SDL3_ttf.
Keep `odin` and `moon` on your `PATH`. Proto can pick up the Moon version
from `.prototools`.

The supported preview targets macOS with Metal. Use Xcode command line
tools, Python 3.9+ for project commands, and Homebrew for both libraries.

```sh
brew install sdl3 sdl3_ttf
odin build apps/cli -out:build/cnc
build/cnc doctor
build/cnc dev
```

The default app is [Workbench](apps/workbench/main.odin). Scroll through a
million rows, choose Detach to move the inspector to a second window, or
press Command-K to search commands. F12 toggles inspection in development
builds. A source change restarts the app and resets its state.

See the [phase report](docs/ROADMAP.md) and [macOS guide](apps/web/src/content/docs/guides/macos.mdx).
Other platform backends remain in the source tree and are outside this preview.

## Run the examples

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
