import { defineConfig } from 'astro/config';
import starlight from '@astrojs/starlight';
import starlightThemeBlack from 'starlight-theme-black';
import starlightLlmsTxt from 'starlight-llms-txt';

export default defineConfig({
  site: 'https://cnc-ui.dev',
  integrations: [
    starlight({
      title: 'CNC',
      description: 'Headless UI widget toolkit and XState-inspired actor runtime for Odin desktop apps.',
      logo: {
        src: './src/assets/cnc-mark.svg',
        alt: 'CNC',
      },
      favicon: '/favicon.svg',
      customCss: ['./src/styles/custom.css'],
      plugins: [
        starlightThemeBlack({
          navLinks: [
            { label: 'Docs', slug: 'getting-started/introduction' },
            { label: 'Architecture', slug: 'architecture/overview' },
            { label: 'Components', slug: 'components/scaffold' },
            { label: 'CLI & Storybook', slug: 'guides/storybook' },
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
            'CNC is a headless desktop UI widget toolkit, adaptive Scaffold layout engine, and XState-inspired actor runtime written in Odin with an isolated SDL3 host.',
          promote: ['index*', 'getting-started/*', 'components/*'],
        }),
      ],
      sidebar: [
        {
          label: 'Getting Started',
          items: [
            { label: 'Introduction', slug: 'getting-started/introduction' },
            { label: 'Installation', slug: 'getting-started/installation' },
            { label: 'Quickstart', slug: 'getting-started/quickstart' },
          ],
        },
        {
          label: 'Architecture',
          items: [
            { label: 'Overview', slug: 'architecture/overview' },
            { label: 'State Runtime', slug: 'architecture/state-runtime' },
            { label: 'Theming & Backends', slug: 'architecture/theming-and-backends' },
          ],
        },
        {
          label: 'Components',
          items: [
            { label: 'Scaffold', slug: 'components/scaffold' },
            { label: 'Button', slug: 'components/button' },
            { label: 'Tabs', slug: 'components/tabs' },
          ],
        },
        {
          label: 'Guides & Tooling',
          items: [
            { label: 'Storybook & Margin', slug: 'guides/storybook' },
            { label: 'macOS Workbench', slug: 'guides/macos' },
            { label: 'CLI & SDL3 Setup', slug: 'guides/cli' },
          ],
        },
      ],
      social: [
        {
          icon: 'github',
          label: 'GitHub',
          href: 'https://github.com/tsanyqudsi/chocolate-n-coffee',
        },
      ],
    }),
  ],
});
