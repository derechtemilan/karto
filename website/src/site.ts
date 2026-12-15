export const repo = 'https://github.com/derechtemilan/karto';
/** Zeigt immer auf das neueste Release. Die Datei muss dort „Karto.dmg“ heißen. */
export const download = `${repo}/releases/latest/download/Karto.dmg`;

/** Seiten für Sitemap und llms.txt. Die Adressen in beiden Sprachen kennt i18n.ts. */
export const pages = [
  { path: '/', de: ['Karto', 'Überblick: Karten aus Folien, KI-Agent, Prüfungstermin, Anki-Übernahme, Fragen und Antworten'], en: ['Karto', 'Overview: cards from slides, AI agent, exam date, Anki import, questions and answers'] },
  { path: '/ki-agent', de: ['KI-Agent verbinden', 'Wie Karto mit dem eigenen Konto bei Claude, Gemini, Grok Build oder Codex arbeitet und was dabei verschickt wird'], en: ['Connect an AI agent', 'How Karto works with your own Claude, Gemini, Grok Build or Codex account, and what gets sent'] },
  { path: '/karto-vs-anki', de: ['Karto vs. Anki', 'Vergleich mit Tabelle: wann sich Karto lohnt und wann Anki besser passt'], en: ['Karto vs. Anki', 'Comparison table: when Karto is worth it and when Anki fits better'] },
  { path: '/datenschutz', de: ['Datenschutz', 'Welche Daten Website und App verarbeiten'], en: ['Privacy', 'What data the website and the app process'] },
  { path: '/impressum', de: ['Impressum', 'Anbieter und Kontakt'], en: ['Imprint', 'Provider and contact'] },
];
