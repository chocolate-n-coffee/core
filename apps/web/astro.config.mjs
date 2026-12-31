import {fileURLToPath} from 'node:url';
import { defineConfig } from 'astro/config';
import starlight from '@astrojs/starlight';
import starlightThemeBlack from 'starlight-theme-black';
import starlightLlmsTxt from 'starlight-llms-txt';

import groups from './src/component-groups.json' with { type: 'json' };

export default defineConfig({
  site: 'https://cnc-ui.dev',
  devToolbar: { enabled: false },
  vite: {
    server: {
      fs: {
        allow: ['./', '../../packages/astro'].map(path => fileURLToPath(new URL(path, import.meta.url))),
      },
    },
  },
  integrations: [
    starlight({
      title: 'Chocolate N Coffee',
      routeMiddleware: './src/docsRoute.ts',
      disable404Route: true,
      components: { Header: './src/components/CafeHeader.astro', Footer: './src/components/CafeFooter.astro' },
      description: 'Headless UI widget toolkit and XState-inspired actor runtime for Odin apps on macOS and the web.',
      logo: {
        src: './src/assets/cnc.svg',
        alt: "Chocolate N Coffee",
      },
      favicon: '/cafe/favicon.svg',
      customCss: ['./src/styles/custom.css'],
      plugins: [
        starlightThemeBlack({
          sidebar: { useDropdowns: true },
          navLinks: [
            { label: 'Docs', slug: 'getting-started/introduction' },
            { label: 'Components', slug: 'components' },
            { label: 'Charts', slug: 'components/chart' },
            { label: 'Workbench', slug: 'guides/macos' },
            { label: 'CLI', slug: 'guides/cli' },
          ],
          docs: {
            showMarkdownActions: {
              agents: {
                chatgpt: true,
                claude: true,
                v0: false,
                scira: false,
              },
            },
          },
        }),
        starlightLlmsTxt({
          projectName: 'CNC UI',
          description:
            'CNC is a headless UI widget toolkit, adaptive Scaffold layout engine, and XState-inspired actor runtime written in Odin with AppKit and browser adapters.',
          promote: ['index*', 'getting-started/*', 'components/*'],
        }),
      ],
      sidebar: [
        {
          label: 'Getting Started',
          collapsed: false,
          items: [
            { label: 'Introduction', slug: 'getting-started/introduction' },
            { label: 'Installation', slug: 'getting-started/installation' },
            { label: 'Web with Astro', slug: 'guides/astro' },
            { label: 'Quickstart', slug: 'getting-started/quickstart' },
            { label: 'Upgrade CNC', slug: 'getting-started/upgrading' },
          ],
        },
        {
          label: 'Architecture',
          collapsed: true,
          items: [
            { label: 'Overview', slug: 'architecture/overview' },
            { label: 'State Runtime', slug: 'architecture/state-runtime' },
            { label: 'Typed Routing', slug: 'architecture/routing' },
            { label: 'Theming & Backends', slug: 'architecture/theming-and-backends' },
          ],
        },
        {
          label: 'Components',
          collapsed: false,
          items: [
            { label: 'Gallery', slug: 'components' },
            { label: 'Playground', slug: 'playground' },
            ...Object.entries(groups).map(([label, slugs]) => ({
              label,
              collapsed: true,
              items: slugs.map(slug => ({ slug: 'components/' + slug })),
            })),
          ],
        },
        {
          label: 'Guides & Tooling',
          collapsed: true,
          items: [
            { label: 'Storybook & Margin', slug: 'guides/storybook' },
            { label: 'macOS Workbench', slug: 'guides/macos' },
            { label: 'CNC logo', slug: 'brand' },
            { label: 'CLI setup', slug: 'guides/cli' },
          ],
        },
      ],
      social: [
        {
          icon: 'github',
          label: 'GitHub',
          href: 'https://github.com/chocolate-n-coffee/core',
        },
      ],
    }),
  ],
});
