// Deutsch liegt auf „/“, Englisch auf „/en“. Beide Sprachen nutzen dieselben Seiten in src/views.
export type Lang = 'de' | 'en';

export const langOf = (url: URL): Lang => (/^\/en(\/|\.html|$)/.test(url.pathname) ? 'en' : 'de');
/** t('Deutsch', 'English') gibt den Text in der Sprache der Seite. */
export const say = (url: URL) => { const lang = langOf(url); return (de: string, en: string) => (lang === 'en' ? en : de); };

const pairs: [de: string, en: string][] = [['/', '/en'], ['/ki-agent', '/en/ai-agent'], ['/karto-vs-anki', '/en/karto-vs-anki'], ['/datenschutz', '/en/privacy'], ['/impressum', '/en/imprint']];
const clean = (path: string) => path.replace(/(\/index)?\.html$/, '').replace(/(.)\/$/, '$1') || '/';

/** Adresse einer deutschen Seite in der gewünschten Sprache, mit Sprungmarke. */
export function to(path: string, lang: Lang) {
  const [page, mark] = path.split('#');
  return (lang === 'en' ? pairs.find(([de]) => de === page)![1] : page) + (mark ? `#${mark}` : '');
}
/** Dieselbe Seite in beiden Sprachen. Fehlt sie, gilt die Startseite. */
export const both = (url: URL) => { const pair = pairs.find((p) => p.includes(clean(url.pathname))) ?? pairs[0]; return { de: pair[0], en: pair[1], known: pairs.some((p) => p.includes(clean(url.pathname))) }; };
