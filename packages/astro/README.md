# @cnc/astro

Use CNC in Astro 7. The package includes the compiled Odin widgets, browser
runtime, font and license. A standalone CNC app can supply its own WASM.

## Local development

From the CNC repository root, install Moon 2.6.6, Bun 1.5, Python 3, Odin
dev-2026-12 and wasm-ld. Run the following commands.

```sh
bun install --cwd apps/web --frozen-lockfile
moon run web:dev
```

Open [the example](http://localhost:4321/astro/). The
[page source](../../apps/web/src/pages/astro.astro) shows how to handle events.

| Moon target | Output |
| --- | --- |
| `astro:build` | Package WASM and browser assets in `packages/astro/dist` |
| `web:wasm` | Package assets and Workbench WASM in `apps/web/public` |
| `web:dev` | Both WASM builds, then the dev server |
| `web:check` | Both WASM builds, then Astro diagnostics |
| `web:build` | Both WASM builds and the static site in `apps/web/dist` |

During dev, rerun `moon run web:wasm` after editing Odin. Moon caches
unchanged tasks. The linked package picks up regenerated files on refresh.

## Another Astro project

Run `moon run astro:build` from the CNC root, then `npm pack ./packages/astro`.
In the consuming project install the resulting tarball with
`bun add /path/to/cnc-astro-0.0.33.tgz`. The tarball includes all runtime
assets. No compiler or manual public folder copy is needed for the built-in
widgets. This package has not been published to npm.

```astro
---
import { Button, Calendar } from '@cnc/astro';
---
<Calendar id="date" value="2026-12-24" />
<Button id="save" label="Save" variant="primary" />

<script>
  document.querySelector('#date')!.addEventListener('cnc:change', event => {
    console.log((event as CustomEvent).detail.value);
  });
  document.querySelector('#save')!.addEventListener('cnc:press', () => {
    console.log('Saved');
  });
</script>
```

Both widgets accept `id`, `class` and `disabled`. Button requires `label`
and supports `primary` (default), `outline`, `default`, `ghost` and `danger`.
Calendar accepts a label and a valid YYYY-MM-DD value. Omitting the date
uses the UTC date at Astro render time. The current selection is available
as `dataset.value`. Events bubble, including `cnc:ready` and `cnc:error`.
Props initialize each instance on connection. Each widget has isolated
state and needs browser JavaScript for interaction.

## Embed a compiled app

Build with `tools/cnc build --target web --app counter`. Copy
`build/web/counter/cnc.wasm` to the consuming project's `public/counter.wasm`.
Use a matching CNC runtime version. The gallery module uses a separate ABI.

```astro
---
import { CncApp } from '@cnc/astro';
---
<CncApp src="/counter.wasm" label="Counter" height={520} backend="webgpu" />
```

The default backend is `canvas2d`. With `webgpu`, the host falls back to
Canvas 2D if the device is unavailable. The package also exposes
`@cnc/astro/runtime`, `@cnc/astro/canvas` and `@cnc/astro/style.css` for
lower-level integrations.
