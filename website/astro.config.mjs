import { defineConfig } from 'astro/config';
import { loadEnv } from 'vite';

const { KARTO_SITE } = loadEnv('production', process.cwd(), 'KARTO_');

if (!KARTO_SITE && process.argv.includes('build')) console.warn('KARTO_SITE fehlt: ohne Adresse gibt es keine Sitemap, keine Canonicals und kein Vorschaubild.');

export default defineConfig({
  site: KARTO_SITE || undefined,
  // Adressen ohne Schrägstrich am Ende, genau wie in den Links. So gibt es jede Seite nur einmal.
  trailingSlash: 'never',
  build: { format: 'file' },
  devToolbar: { enabled: false },
});
