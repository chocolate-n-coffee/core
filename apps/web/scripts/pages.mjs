// Keep the hand-authored interaction guides alongside generated Starlight entries.
import { writeFileSync } from 'node:fs';
import samples from '../src/gallery.json' with { type: 'json' };
for (const {name,slug,help} of samples) {
  if (['button','tabs','sidebar','glass','icons','typography','textarea'].includes(slug)) continue;
  writeFileSync(new URL('../src/content/docs/components/'+slug+'.mdx',import.meta.url), `---
title: ${JSON.stringify(name)}
description: ${JSON.stringify(help)}
---

import Example from '../../../components/Example.astro';

## Workbench preview

<Example slug="${slug}" part="preview" />

## Odin example

<Example slug="${slug}" part="source" />

## API

<Example slug="${slug}" part="api" />
`);
}
