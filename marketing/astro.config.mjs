import { defineConfig } from 'astro/config'

export default defineConfig({
  site: 'https://inkan.satslab.xyz',
  // The format page is docs/format.md of the repository.
  vite: { server: { fs: { allow: ['..'] } } },
  markdown: { syntaxHighlight: false },
})
