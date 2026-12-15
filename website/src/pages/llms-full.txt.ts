import type { APIRoute } from 'astro';
import { full } from '../llms';

export const GET: APIRoute = ({ site }) => new Response(full(site, 'de'), { headers: { 'Content-Type': 'text/plain; charset=utf-8' } });
