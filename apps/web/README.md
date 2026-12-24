# CNC documentation site

Run these commands from the repository root with Bun 1.5.0 and Moon 2.6.6 on your path.

```sh
proto install bun
bun install --cwd apps/web --frozen-lockfile
moon run web:dev
```

Open the URL printed by Astro, normally http://localhost:4321. The component
gallery lives at `/components/`. Links such as `/components/chart/` open a specific
example. Switch the preview theme independently of the documentation theme.
Click an image to open the full-size capture. The homepage chart uses sample data
and its controls only change the browser demo.

Run `moon run web:check` for Astro diagnostics and `moon run web:build` to
generate the static site and search index in `apps/web/dist`. To stop a
background dev server use `bun run --cwd apps/web dev stop`.

## Astro components

The [local package](../../packages/astro/README.md) is linked by Bun.
Visit [the demo](http://localhost:4321/astro/) to try Button and Calendar.
Run `moon run astro:build` for package assets alone. Use `moon run web:wasm`
for both WASM builds. The old shell entry point delegates to Moon.

## Refresh Workbench examples

Moon builds the Astro components and Workbench WASM before dev, check or build.
Install Odin dev-2026-12, Python 3 and wasm-ld from LLVM or Rust. SDL is optional. To refresh the examples on a Mac
with the desktop prerequisites installed, run the following from the root.

```sh
bun run --cwd apps/web gallery
```

The exporter compiles Workbench with development replay enabled. It reads
the names and help text in `apps/workbench/examples.odin`, public API mappings
in `docs/COMPONENTS.md` and signatures in the Odin source. Each example is
rendered in both themes using the software canvas. The export also regenerates Starlight pages under `src/content/docs/components/` except for the hand-written Button and Tabs guides. Edit `scripts/pages.mjs` for shared page structure. Review `src/gallery.json`
and `public/gallery/` together. For interactive desktop controls launch
`moon run workbench:run` and click **Components**.

## Interactive examples

Open `/playground/` or any component page. The default preview uses DOM
controls and Canvas 2D for custom drawing. Try `/playground/?backend=webgpu`
for accelerated surfaces or `/playground/?surface=canvas` for the original
single-canvas path. See the [platform guide](../../docs/PLATFORMS.md).

The checked-in `public/cnc.wasm`
runs the same example views and actor transitions as Workbench. The controls
change parameters in compiled examples. The source panel is read-only.

Run `moon run web:wasm` from the repository root after changing the
shared views, application code or browser adapter. Use Odin dev-2026-12 and
`wasm-ld` from LLVM or Rust. Then rebuild the site. With Playwright Core and
Chromium available, run `node tools/verify_web.cjs`. Set `CHROMIUM` to override
the browser executable. The test intercepts all requests with local files.
