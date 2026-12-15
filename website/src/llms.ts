// Kurzfassung der Website als Markdown für KI-Assistenten (llmstxt.org), je Sprache eine.
import { agentQuestions, comparison, questions, summary, type Question } from './content';
import { to, type Lang } from './i18n';
import { download, pages, repo } from './site';

const link = (path: string, site?: URL) => (site ? new URL(path, site).href : path);
const answers = (items: Question[]) => items.map(([question, answer]) => `### ${question}\n\n${answer}`).join('\n\n');
const table = (lang: Lang) => `| | Karto | Anki |\n|---|---|---|\n${comparison[lang].flatMap(([, lines]) => lines.map(([name, ...cells]) => `| ${name} | ${cells.map((c) => (c === true ? { de: 'Ja', en: 'Yes' }[lang] : c)).join(' | ')} |`)).join('\n')}`;

const words = {
  de: {
    intro: `- Läuft auf: Mac mit Apple Chip, ab macOS 15
- Preis: Download kostenlos
- Lizenz: AGPL-3.0-or-later, Quellcode offen
- Sprache der App: Deutsch
- KI: eigenes Konto bei Claude, Gemini, Grok Build oder Codex, ohne API-Schlüssel
- Nicht verfügbar für: Windows, Linux, Intel-Macs, iPhone, Android
- Karto steht in keiner Verbindung zu Anki`,
    pages: 'Seiten', all: ['Alles in einer Datei', 'Fragen, Antworten und Vergleich als Text'], other: ['English version', 'the same summary in English'], links: 'Quellen', get: ['Download für Mac', 'immer die neueste Version'], code: 'Quellcode', does: `## Was Karto macht

- Karten aus Folien: Der Agent liest PDF, Folien und Skripte und schlägt Karten vor. Neue Karten landen erst im Stapel, wenn du zustimmst.
- Prüfungstermin: Karto verteilt neue Karten auf die Tage bis zur Prüfung und plant zum Schluss eine Runde über alles.
- Anki übernehmen: Karten, Stapel, Medien, Lernstand, Statistik und Einstellungen. Zurück geht es als .apkg oder .colpkg.
- Sync: freiwillig, über das eigene iCloud oder Google Drive. Karto betreibt dafür keinen Server.`,
    questions: 'Fragen und Antworten', agent: `## KI-Agent

1. In den Einstellungen unter „Agent“ einen Anbieter wählen.
2. Installieren und anmelden. Karto zeigt den Befehl und führt ihn auf Klick sichtbar im Terminal aus.
3. Mit ⌘J den Agenten öffnen. Er bezieht sich auf die Karte, den Stapel oder die Ansicht, die gerade offen ist.`,
    versus: `## Karto und Anki im Vergleich

Stand Dezember 2026. Angaben zu Anki von apps.ankiweb.net und docs.ankiweb.net.`,
    end: 'Karto passt, wenn du am Mac lernst, deine Karten aus Folien und Skripten entstehen oder du auf eine Prüfung hinarbeitest. Anki passt besser, wenn du auch unter Windows, Linux oder am Handy lernst oder auf Add-ons angewiesen bist.',
  },
  en: {
    intro: `- Runs on: Mac with Apple silicon, macOS 15 or later
- Price: free download
- License: AGPL-3.0-or-later, open source
- The agent replies in your language, and cards can be in any language
- AI: your own account with Claude, Gemini, Grok Build or Codex, no API key
- Not available for: Windows, Linux, Intel Macs, iPhone, Android
- Karto is not affiliated with Anki`,
    pages: 'Pages', all: ['Everything in one file', 'questions, answers and comparison as text'], other: ['Deutsche Fassung', 'dieselbe Kurzfassung auf Deutsch'], links: 'Sources', get: ['Download for Mac', 'always the latest version'], code: 'Source code', does: `## What Karto does

- Cards from slides: the agent reads PDFs, slides and lecture notes and suggests cards. Nothing lands in a deck until you agree.
- Exam date: Karto spreads new cards over the days before the exam and plans one last round through everything.
- Anki import: cards, decks, media, progress, statistics and settings. You can go back with an .apkg or .colpkg file.
- Sync: optional, through your own iCloud or Google Drive. Karto runs no server for it.`,
    questions: 'Questions and answers', agent: `## AI agent

1. Pick a provider in the settings under “Agent”.
2. Install it and sign in. Karto shows the command and runs it visibly in Terminal when you click.
3. Open the agent with ⌘J. It works with the card, deck or view that is currently open.`,
    versus: `## Karto and Anki compared

As of December 2026. Facts about Anki from apps.ankiweb.net and docs.ankiweb.net.`,
    end: 'Karto fits if you study on a Mac, make cards from slides and lecture notes, or work towards an exam. Anki fits better if you also study on Windows, Linux or a phone, or rely on add-ons.',
  },
};
const file = (name: string, lang: Lang) => `${lang === 'en' ? '/en' : ''}/${name}.txt`;

export function short(site: URL | undefined, lang: Lang) {
  const w = words[lang], other = lang === 'en' ? 'de' : 'en';
  return `# Karto

> ${summary[lang]}

${w.intro}

## ${w.pages}

${pages.map((p) => `- [${p[lang][0]}](${link(to(p.path, lang), site)}): ${p[lang][1]}`).join('\n')}
- [${w.all[0]}](${link(file('llms-full', lang), site)}): ${w.all[1]}
- [${w.other[0]}](${link(file('llms', other), site)}): ${w.other[1]}

## ${w.links}

- [${w.get[0]}](${download}): ${w.get[1]}
- [${w.code}](${repo}): GitHub
`;
}
export function full(site: URL | undefined, lang: Lang) {
  const w = words[lang];
  return `# Karto

> ${summary[lang]}

${w.intro}
- Website: ${link(to('/', lang), site)}
- Download: ${download}
- ${w.code}: ${repo}

${w.does}

## ${w.questions}

${answers(questions[lang])}

${w.agent}

${answers(agentQuestions[lang])}

${w.versus}

${table(lang)}

${w.end}
`;
}
