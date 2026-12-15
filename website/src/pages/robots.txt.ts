import type { APIRoute } from 'astro';

// Alle dürfen lesen, auch die Suchen und Assistenten von OpenAI, Anthropic, Google und Perplexity.
export const GET: APIRoute = ({ site }) => new Response(`User-agent: *\nAllow: /\n${site ? `\nSitemap: ${new URL('/sitemap.xml', site).href}\n` : ''}`, { headers: { 'Content-Type': 'text/plain; charset=utf-8' } });
