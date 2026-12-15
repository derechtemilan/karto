// Texte, die mehrfach gebraucht werden: auf den Seiten, in den strukturierten Daten und in llms.txt.
import type { Lang } from './i18n';

export const summary: Record<Lang, string> = {
  de: 'Karto ist eine Lernkarten-App für den Mac. Sie nutzt den Kern von Anki, erstellt mit KI Karten aus Folien und Skripten und plant sie bis zum Prüfungstermin.',
  en: 'Karto is a flashcard app for the Mac. It runs on the Anki engine, uses AI to turn slides and lecture notes into cards, and schedules them up to your exam date.',
};

export type Question = [question: string, answer: string];

export const questions: Record<Lang, Question[]> = {
  de: [
    ['Was ist Karto?', summary.de],
    ['Kann Karto aus einem PDF Lernkarten machen?', 'Ja. Du gibst dem Agenten dein PDF und sagst, was du brauchst. Er schlägt Karten vor, du übernimmst die guten. Folien, Word-Dateien, Texte und Bilder kannst du auch beim Stapel ablegen.'],
    ['Kann ich meine Anki-Stapel übernehmen?', 'Ja, mit Lernstand, Statistik und Einstellungen. Karto arbeitet mit einer Kopie, dein Anki bleibt unverändert. Als .apkg oder .colpkg kommst du jederzeit zurück.'],
    ['Was kostet Karto?', 'Der Download ist kostenlos. Für den KI-Agenten nutzt du dein eigenes Konto bei Claude, Gemini, Grok Build oder Codex. Ohne KI lernst du genauso weiter.'],
    ['Auf welchen Geräten läuft Karto?', 'Auf dem Mac mit Apple Chip ab macOS 15. Eine iPhone-App ist in Arbeit. Für Windows, Intel-Macs und Android gibt es Karto nicht.'],
    ['Brauche ich ein Konto oder Internet?', 'Nein. Laden, öffnen, lernen. Internet brauchst du nur für den Agenten, den Sync und Updates.'],
  ],
  en: [
    ['What is Karto?', summary.en],
    ['Can Karto make flashcards from a PDF?', 'Yes. Give the agent your PDF and tell it what you need. It suggests cards and you keep the good ones. You can also attach slides, Word files, text and images to a deck.'],
    ['Can I bring my Anki decks?', 'Yes, with your progress, statistics and settings. Karto works on a copy, so your Anki stays untouched. You can go back any time with an .apkg or .colpkg file.'],
    ['How much does Karto cost?', 'The download is free. For the AI agent you use your own account with Claude, Gemini, Grok Build or Codex. Studying works just as well without AI.'],
    ['Which devices does Karto run on?', 'Macs with Apple silicon, macOS 15 or later. An iPhone app is in the works. There is no version for Windows, Intel Macs or Android.'],
    ['Do I need an account or internet access?', 'No. Download it, open it, study. You only need the internet for the agent, sync and updates.'],
  ],
};

export const agentQuestions: Record<Lang, Question[]> = {
  de: [
    ['Geht Karto auch ohne KI?', 'Ja. Lernen, Karten schreiben, Anki übernehmen und der Prüfungstermin funktionieren ohne Agent.'],
    ['Was kostet der Agent?', 'Karto berechnet dafür nichts. Es zählt, was dein Konto beim Anbieter erlaubt. Oft brauchst du dort ein bezahltes Abo.'],
    ['Sieht Karto mein Passwort?', 'Nein. Du meldest dich im Programm des Anbieters an. Karto speichert weder Passwort noch Schlüssel.'],
    ['Was wird verschickt?', 'Deine Nachricht, die passenden Karten und die passenden Seiten aus deiner Ablage. Sie gehen von deinem Mac an den Anbieter, den du gewählt hast.'],
  ],
  en: [
    ['Does Karto work without AI?', 'Yes. Studying, writing cards, importing from Anki and exam dates all work without the agent.'],
    ['What does the agent cost?', 'Karto charges nothing for it. What counts is what your account with the provider allows. You often need a paid plan there.'],
    ['Which language does the agent speak?', 'Yours. It replies in the language you write in, and your cards can be in any language.'],
    ['Can Karto see my password?', 'No. You sign in inside the provider’s own program. Karto stores neither passwords nor keys.'],
    ['What gets sent?', 'Your message, the relevant cards and the relevant pages from the files you attached. They go from your Mac to the provider you picked.'],
  ],
};

type Rows = [string, [string, string | true, string | true][]][];
// true heißt Haken. Angaben zu Anki von apps.ankiweb.net und docs.ankiweb.net, Dezember 2026.
export const comparison: Record<Lang, Rows> = {
  de: [
    ['Oberfläche', [
      ['Gestaltung', 'Modern und aufgeräumt, eigens für den Mac gebaut', 'Klassisch, auf allen Systemen gleich'],
      ['Aufbau', 'Stapel, Karte und Agent in einem Fenster', 'Eigene Fenster für Kartenliste, Hinzufügen und Statistik'],
    ]],
    ['Lernen', [
      ['Wiederholen mit FSRS', true, true],
      ['Lücken, Formeln, Bild abdecken', true, true],
      ['Prüfungstermin je Stapel', true, 'Nicht eingebaut'],
    ]],
    ['KI und Unterlagen', [
      ['Agent, der Karten schreibt und ändert', true, 'Nur über Add-ons'],
      ['Folien und Skripte beim Stapel ablegen', true, 'Nicht eingebaut'],
    ]],
    ['Geräte und Sync', [
      ['Läuft auf', 'Mac mit Apple Chip, ab macOS 15', 'Windows, Mac, Linux, Android, iPhone und im Browser'],
      ['Sync', 'Dein eigenes iCloud oder Google Drive', 'AnkiWeb, mit kostenlosem Konto'],
    ]],
    ['Drumherum', [
      ['Add-ons', 'Keine', 'Sehr viele'],
      ['Fertige Stapel', 'Anki-Stapel als Datei öffnen', 'Große Auswahl auf AnkiWeb'],
      ['Quellcode', 'Offen, AGPL-3.0', 'Offen, AGPL-3.0'],
    ]],
  ],
  en: [
    ['Interface', [
      ['Design', 'Modern and tidy, built for the Mac', 'Classic, the same on every system'],
      ['Layout', 'Decks, card and agent in one window', 'Separate windows for browsing, adding and statistics'],
    ]],
    ['Studying', [
      ['Scheduling with FSRS', true, true],
      ['Cloze, formulas, image occlusion', true, true],
      ['Exam date per deck', true, 'Not built in'],
    ]],
    ['AI and study material', [
      ['Agent that writes and edits cards', true, 'Add-ons only'],
      ['Attach slides and notes to a deck', true, 'Not built in'],
    ]],
    ['Devices and sync', [
      ['Runs on', 'Mac with Apple silicon, macOS 15 or later', 'Windows, Mac, Linux, Android, iPhone and the browser'],
      ['Sync', 'Your own iCloud or Google Drive', 'AnkiWeb, with a free account'],
    ]],
    ['Everything else', [
      ['Add-ons', 'None', 'Lots'],
      ['Shared decks', 'Opens Anki decks as files', 'Large library on AnkiWeb'],
      ['Source code', 'Open, AGPL-3.0', 'Open, AGPL-3.0'],
    ]],
  ],
};
