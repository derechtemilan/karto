import type { APIRoute } from 'astro';
import { to, type Lang } from '../i18n';
import { pages } from '../site';

// Eine Sitemap braucht volle Adressen. Ohne KARTO_SITE bleibt sie leer.
export const GET: APIRoute = ({ site }) => {
  const at = (path: string, lang: Lang) => new URL(to(path, lang), site).href;
  const entry = (path: string, lang: Lang) => `  <url><loc>${at(path, lang)}</loc>${(['de', 'en'] as const).map((other) => `<xhtml:link rel="alternate" hreflang="${other}" href="${at(path, other)}"/>`).join('')}</url>`;
  return new Response(`<?xml version="1.0" encoding="UTF-8"?>
<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9" xmlns:xhtml="http://www.w3.org/1999/xhtml">
${site ? pages.flatMap(({ path }) => [entry(path, 'de'), entry(path, 'en')]).join('\n') : ''}
</urlset>
`, { headers: { 'Content-Type': 'application/xml; charset=utf-8' } });
};
