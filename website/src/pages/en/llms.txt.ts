import type { APIRoute } from 'astro';
import { short } from '../../llms';

export const GET: APIRoute = ({ site }) => new Response(short(site, 'en'), { headers: { 'Content-Type': 'text/plain; charset=utf-8' } });
