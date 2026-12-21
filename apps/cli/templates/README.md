# CNC Workspace

This desktop app was generated with CNC. It includes the framework source
and a typed `cnc_app` example with a Scaffold, navigation buttons, and an
actor.

Install Odin dev-2026-12, Moon 2.6.6, SDL3, and SDL3_ttf before building or
running the app.

```sh
moon run app:run
moon run app:build
```

Open `apps/app/main.odin` to change the window title and views. Edit the
snapshot, messages and transition rules in `apps/app/workspace/navigation.odin`.
This package can run without SDL or a window.
The `workspace` procedure composes widgets from the current snapshot and
uses `ctx.theme` for colors, spacing, and text sizes. A navigation button
sends a typed `Navigate` message to the actor, and `transition` updates the
selected page. Pass `light` or `dark` theme values to `app.Application` to
customize the palette. Use the toolbar or keys 1–3 to switch presets. Use
Nav when the window is narrow. Escape closes the open drawer.

On macOS, install the libraries with `brew install sdl3 sdl3_ttf`.

The macOS preview uses Metal. Install Python 3.9+ and the Xcode command
line tools for the additional CLI commands. With cnc and odin on PATH, run
`cnc dev` to restart after edits and press F12 to inspect a frame.
`cnc inspect click=Notes` replays navigation in a fresh actor.
`cnc bundle` writes a locally signed build/app.app.

Atkinson Hyperlegible is distributed with its OFL in
`packages/cnc_ui/assets/OFL.txt`.
