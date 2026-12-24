import { defineRouteMiddleware } from '@astrojs/starlight/route-data';
import { gallerySections } from './gallerySections';

// The gallery's headings come from Astro components, outside the MDX heading pass.
export const onRequest = defineRouteMiddleware(({ locals, url }) => {
  if (url.pathname.replace(/\/$/, '') !== '/components') return;
  const { toc } = locals.starlightRoute;
  toc?.items.push(...gallerySections.map(({ label, id }) => ({
    depth: 2, slug: id, text: label, children: [],
  })));
});
