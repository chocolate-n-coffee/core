# CNC Workspace

This desktop app was generated with CNC. It includes the framework source
and a typed `cnc_app` example with a Scaffold, navigation buttons, and an
actor.

Install Odin dev-2026-12, Moon 2.6.6 and Python 3.9+. On macOS install the Xcode command line tools.

```sh
cnc dev
cnc build
```

Open `apps/app/main.odin` to change the window title and views. Edit the
snapshot, messages and transition rules in `apps/app/workspace/navigation.odin`.
This package can run without SDL or a window.
The `workspace` procedure composes widgets from the current snapshot and
uses `ctx.theme` for colors, spacing, and text sizes. A navigation button
sends a typed `Navigate` message to the actor, and `transition` updates the
selected page. The starter uses `cnc_state` directly. Run `cnc packages` to
see available packages. Use `cnc add router` for typed routes and web history,
or `cnc add blocks` for reusable layouts. Adding a package leaves your app
code unchanged. Use `cnc update router` or `cnc remove router` as needed.
Commit the installed sources and `cnc.lock`.

Pass `light` or `dark` theme values to `app.Application` to
customize the palette. Use the toolbar or keys 1–3 to switch presets. Use
Nav when the window is narrow. Escape closes the open drawer.

The Windows and Linux adapters require SDL3 and SDL3_ttf.

The macOS host automatically selects Core Animation or Metal per window. Install Python 3.9+ and the Xcode command
line tools for the additional CLI commands. With cnc and odin on PATH, run
`cnc dev` to restart after edits and press F12 to inspect a frame.
`cnc inspect click=Notes` replays navigation in a fresh actor.
On macOS, `cnc build` (also `cnc bundle`) writes a locally signed
`build/<name>.app`. Open it in Finder or run `cnc run`. Change the name,
identifier and version under `[app]` in `cnc.toml`. Replace `assets/icon.png`
with a square PNG or set the icon path to an ICNS file. Keep the generated
framework header intact. Use `cnc build --binary` for the raw executable
and `cnc release` for a ZIP and SHA-256 checksum.

Atkinson Hyperlegible is distributed with its OFL in
`packages/cnc_ui/assets/OFL.txt`.

## Standalone web preview

With Odin, wasm-ld, Python 3 and the CNC CLI installed, run these commands
from the project root.

```sh
cnc platform add web
cnc build --target web
cnc dev --target web
```

Open http://127.0.0.1:8080/ to use the same starter view in a browser.
The static output is in `build/web/app`. Rebuild after editing sources.
Use `app.on_surface(widget, .Canvas)` for custom drawing and
`app.on_surface(child, .Native)` for HTML controls over the drawing.
The standalone web host supports the portable subset of Application.
Desktop callbacks and system services require a separate native entry point.

Use `cnc add charts` to install the bundled meter or `cnc add --path ../meter`
to copy a local package. The directory name must match its `component.json`
ID. Include just the Odin files the package needs.

```json
{"id":"meter","contract":1,"files":["meter.odin"]}
```

## MCP

Set your MCP client's stdio command to the absolute path of the CNC CLI,
arguments to `["mcp"]` and working directory to this project. Try
`list_components`, `get_component_api`, `get_example` and `search_docs`.
Call `get_router_example` with `{}` for a model and view that use the optional router.
Preview tools compile and run local code. In a trusted starter project try
`check_layout` with `{"steps":["click=Notes"]}`. Restart after edits.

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

## Framework license

The bundled CNC framework is licensed under the
[Apache License, Version 2.0](packages/LICENSE). Choose a license separately
for your own application code.
