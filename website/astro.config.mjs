import { defineConfig } from 'astro/config';
import { loadEnv } from 'vite';

const { KARTO_SITE } = loadEnv('production', process.cwd(), 'KARTO_');

export default defineConfig({
  site: KARTO_SITE || undefined,
  devToolbar: { enabled: false },
});
