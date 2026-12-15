// Strukturierte Daten nach schema.org. Hier steht nur, was auch auf der Seite zu lesen ist.
import { summary, type Question } from './content';
import type { Lang } from './i18n';
import { download, repo } from './site';

/** Ein „<“ im Text darf das Skript nicht beenden. */
const json = (data: object) => JSON.stringify({ '@context': 'https://schema.org', ...data }).replaceAll('<', '\\u003c');

export const faq = (items: Question[]) => json({
  '@type': 'FAQPage',
  mainEntity: items.map(([name, text]) => ({ '@type': 'Question', name, acceptedAnswer: { '@type': 'Answer', text } })),
});

export const app = (site: URL | undefined, lang: Lang) => json({
  '@graph': [
    { '@type': 'WebSite', name: 'Karto', inLanguage: ['de', 'en'], ...(site && { '@id': `${site.href}#website`, url: site.href }) },
    {
      '@type': 'SoftwareApplication', name: 'Karto', description: summary[lang], inLanguage: 'de',
      applicationCategory: 'EducationalApplication', operatingSystem: 'macOS 15', processorRequirements: 'Apple silicon',
      offers: { '@type': 'Offer', price: '0', priceCurrency: 'EUR' },
      downloadUrl: download, license: 'https://www.gnu.org/licenses/agpl-3.0.html', sameAs: [repo],
      featureList: lang === 'en' ? ['AI flashcards from PDFs, slides and lecture notes', 'Anki import with progress and statistics', 'Exam date per deck', 'Spaced repetition with FSRS', 'Sync through your own iCloud or Google Drive'] : ['Lernkarten aus PDF, Folien und Skripten mit KI', 'Anki-Import mit Lernstand und Statistik', 'Prüfungstermin je Stapel', 'Wiederholen mit FSRS', 'Sync über eigenes iCloud oder Google Drive'],
      ...(site && { '@id': `${site.href}#app`, url: site.href, image: new URL(lang === 'en' ? '/preview.png' : '/vorschau.png', site).href, screenshot: new URL(lang === 'en' ? '/preview.png' : '/vorschau.png', site).href }),
    },
  ],
});

export const trail = (site: URL, lang: Lang, path: string, name: string) => json({
  '@type': 'BreadcrumbList',
  itemListElement: [{ '@type': 'ListItem', position: 1, name: 'Karto', item: new URL(lang === 'en' ? '/en' : '/', site).href }, { '@type': 'ListItem', position: 2, name, item: new URL(path, site).href }],
});
