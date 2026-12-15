// Beispielinhalte der Demo. Jede Karte bringt mit, was der Agent zu ihr sagen kann.
import { t } from './lang';

export type Kind = 'new' | 'learn' | 'due';
export interface Card { id: string; kind: Kind; q: string; a: string; short: [string, string]; why: string; hook: string; explain: string; source: string }
export interface Deck { id: string; name: string; exam?: [string, string]; files: [string, 'pdf' | 'md', string][]; cards: Card[]; done?: Card[]; more: [string, string][]; gap: string }

export const card = (id: string, kind: Kind, q: string, a: string, short: [string, string], why: string, hook: string, explain: string, source: string): Card => ({ id, kind, q, a, short, why, hook, explain, source });

export const decks: Deck[] = [
  {
    id: 'mikro', name: 'Mikroökonomie', exam: ['Prüfung in 12 Tagen', '3 neue Karten pro Tag, etwa 2 Minuten'],
    files: [['Vorlesung 3 Elastizität', 'pdf', '42 Seiten'], ['Vorlesung 4 Monopol', 'pdf', '38 Seiten']],
    cards: [
      card('m1', 'due', 'Was misst die Preiselastizität der Nachfrage?', 'Um wie viel Prozent sich die Menge ändert, wenn der Preis um ein Prozent steigt',
        ['Was misst die Preiselastizität?', 'Mengenänderung in Prozent bei einem Prozent mehr Preis'], 'Frage und Antwort kommen jetzt ohne Nebensatz aus.',
        'Elastisch wie ein Gummiband: Zieht der Preis, gibt die Menge nach.', 'Kostet Kaffee 1 % mehr und wird 0,5 % weniger gekauft, liegt die Elastizität bei −0,5.', 'Vorlesung 3 Elastizität, Seite 4'),
      card('m2', 'new', 'Welche Güter haben eine eher unelastische Nachfrage und woran liegt das meistens?', 'Güter, auf die man auch bei steigenden Preisen nur schwer verzichten kann, weil es wenige oder gar keine Alternativen gibt, zum Beispiel Salz, Medikamente oder Benzin',
        ['Wann ist die Nachfrage unelastisch?', 'Wenn Alternativen fehlen, zum Beispiel bei Salz oder Medikamenten'], 'Deine Karte fragte zwei Dinge auf einmal. Jetzt ist es eine Frage, mit den Beispielen aus deiner Vorlesung.',
        'Salz in der Suppe ersetzt keiner, egal was es kostet.', 'Steigt der Salzpreis, kaufst du trotzdem gleich viel. Die Menge reagiert kaum.', 'Vorlesung 3 Elastizität, Seite 11'),
      card('m3', 'new', 'Wo liegt das Gewinnmaximum eines Monopolisten?', 'Grenzerlös = Grenzkosten',
        ['Gewinnmaximum im Monopol?', 'Grenzerlös = Grenzkosten'], 'Die Frage ist jetzt kürzer. Die Antwort war schon auf den Punkt.',
        'GG im Monopol: Grenzerlös gleich Grenzkosten.', 'Solange ein weiteres Stück mehr einbringt, als es kostet, lohnt es sich. Danach nicht mehr.', 'Vorlesung 4 Monopol, Seite 7'),
      card('m4', 'learn', 'Was ist die Konsumentenrente?', 'Zahlungsbereitschaft minus Preis',
        ['Konsumentenrente?', 'Zahlungsbereitschaft minus Preis'], 'Ein Wort reicht hier als Frage.',
        'Die Rente ist, was dir im Geldbeutel bleibt.', 'Du würdest 5 € zahlen, es kostet 3 €. Deine Rente sind 2 €.', 'Vorlesung 3 Elastizität, Seite 23'),
      card('m5', 'new', 'Was sagt das Gesetz der Nachfrage?', 'Steigt der Preis, sinkt die nachgefragte Menge',
        ['Gesetz der Nachfrage?', 'Höherer Preis, kleinere Menge'], 'Vier Wörter sagen dasselbe.',
        'Preis rauf, Menge runter, wie eine Wippe.', 'Wird Pizza teurer, essen manche öfter Nudeln.', 'Vorlesung 3 Elastizität, Seite 2'),
    ],
    more: [['Was ist die Kreuzpreiselastizität?', 'Reaktion der Menge auf den Preis eines anderen Gutes'], ['Was ist ein Giffen-Gut?', 'Ein Gut, das bei höherem Preis mehr gekauft wird'], ['Was zeigt der Lerner-Index?', 'Den Preisaufschlag auf die Grenzkosten']],
    gap: 'Kreuzpreiselastizität, Giffen-Güter und der Lerner-Index',
  },
  {
    id: 'statistik', name: 'Statistik',
    files: [['Skript Kapitel 5 Testen', 'pdf', '26 Seiten'], ['Formelsammlung', 'md', '4 Abschnitte']],
    cards: [
      card('s1', 'due', 'Was ist ein Fehler 1. Art?', 'Eine wahre Nullhypothese wird verworfen',
        ['Fehler 1. Art?', 'H₀ stimmt, wird aber verworfen'], 'Mit H₀ ist die Antwort schneller zu lesen.',
        'Erst mal Alarm: Fehler 1. Art ist der Fehlalarm.', 'Der Rauchmelder piept, aber es brennt nicht.', 'Skript Kapitel 5 Testen, Seite 3'),
      card('s2', 'due', 'Was sagt der p-Wert aus?', 'Wie wahrscheinlich ein mindestens so extremes Ergebnis wäre, wenn die Nullhypothese stimmt',
        ['Was sagt der p-Wert?', 'Wahrscheinlichkeit für so extreme Daten, falls H₀ stimmt'], 'Die Bedingung steht jetzt kurz am Ende.',
        'p wie Pech: Wie viel Zufall bräuchte es für diese Daten?', 'p = 0,03 heißt: Gilt H₀, sieht man so etwas nur in 3 von 100 Fällen.', 'Skript Kapitel 5 Testen, Seite 9'),
      card('s3', 'new', 'Was ist der Median?', 'Der Wert in der Mitte der sortierten Daten',
        ['Median?', 'Mittlerer Wert der sortierten Daten'], 'Gleicher Inhalt, weniger Wörter.',
        'Der Median sitzt in der Mitte, wie der Mittelstreifen.', 'Bei 1, 2, 9 ist der Median 2, der Mittelwert 4.', 'Formelsammlung, Abschnitt 1'),
    ],
    more: [['Was ist ein Fehler 2. Art?', 'Eine falsche Nullhypothese wird beibehalten'], ['Was ist die Power eines Tests?', 'Die Wahrscheinlichkeit, einen echten Effekt zu finden'], ['Wann nimmt man den t-Test?', 'Bei Mittelwerten, wenn die Varianz unbekannt ist']],
    gap: 'der Fehler 2. Art, die Power und der t-Test',
  },
  {
    id: 'recht', name: 'Handelsrecht',
    files: [['Skript Handelsrecht', 'pdf', '64 Seiten']],
    cards: [
      card('r1', 'learn', 'Wer ist nach § 1 HGB Kaufmann?', 'Wer ein Handelsgewerbe betreibt',
        ['Kaufmann nach § 1 HGB?', 'Wer ein Handelsgewerbe betreibt'], 'Nur die Frage ist kürzer. Die Antwort folgt dem Gesetz.',
        'Paragraf 1, Person Nummer 1: der Kaufmann.', 'Ein großer Onlinehandel zählt dazu, ein kleiner Flohmarktstand meist nicht.', 'Skript Handelsrecht, Seite 5'),
      card('r2', 'due', 'Was verlangt § 377 HGB vom Käufer?', 'Die Ware unverzüglich untersuchen und Mängel rügen',
        ['Pflicht aus § 377 HGB?', 'Ware sofort prüfen, Mängel sofort rügen'], 'Die zwei Pflichten stehen jetzt klar nebeneinander.',
        'Auspacken, anschauen, anrufen.', 'Wer als Händler mangelhafte Ware nicht rügt, verliert deswegen seine Rechte.', 'Skript Handelsrecht, Seite 31'),
    ],
    more: [['Wer darf Prokura erteilen?', 'Der Inhaber des Handelsgeschäfts, ausdrücklich'], ['Wirkt die Eintragung der Prokura konstitutiv?', 'Nein, nur deklaratorisch']],
    gap: 'die Erteilung der Prokura und ihre Eintragung',
  },
  {
    id: 'spanisch', name: 'Spanisch B1',
    files: [['Lektion 6 Vergangenheit', 'pdf', '12 Seiten']],
    cards: [
      card('e1', 'due', 'sich erinnern', 'acordarse de', ['sich erinnern an', 'acordarse de'], 'Mit „an“ merkst du dir das „de“ gleich mit.',
        'Acordarse klingt nach Akkord: Den hast du noch im Ohr.', 'Me acuerdo de ti heißt: Ich erinnere mich an dich.', 'Lektion 6 Vergangenheit, Seite 2'),
      card('e2', 'new', 'gestern habe ich gegessen', 'ayer comí', ['ich aß (gestern)', 'comí'], 'Abgefragt wird jetzt nur noch die Form.',
        'Gestern gegessen, hinten betont: co-MÍ.', 'Ayer verlangt das Indefinido, weil es abgeschlossen ist.', 'Lektion 6 Vergangenheit, Seite 5'),
      card('e3', 'due', 'trotzdem', 'sin embargo', ['trotzdem', 'sin embargo'], 'Kürzer geht es nicht. Ich habe nichts weggelassen.',
        'Ohne Embargo geht es trotzdem weiter.', 'Llueve. Sin embargo, salgo heißt: Es regnet. Trotzdem gehe ich raus.', 'Lektion 6 Vergangenheit, Seite 9'),
    ],
    more: [['vor zwei Jahren', 'hace dos años'], ['plötzlich', 'de repente'], ['früher spielte ich', 'antes jugaba']],
    gap: 'hace mit Zeitangaben, de repente und das Imperfecto',
  },
];

/** Kommt über „Importieren“ dazu. */
export const imported: Deck = {
  id: 'anki', name: 'Hauptstädte', files: [['Weltatlas Auszug', 'pdf', '8 Seiten']],
  cards: [
    card('h1', 'due', 'Portugal', 'Lissabon', ['Hauptstadt von Portugal?', 'Lissabon'], 'Jetzt steht die Frage ganz da.', 'Lissabon liegt am Tejo, wo die Tram quietscht.', 'Lissabon liegt an der Atlantikküste.', 'Weltatlas Auszug, Seite 3'),
    card('h2', 'due', 'Australien', 'Canberra', ['Hauptstadt von Australien?', 'Canberra'], 'Jetzt steht die Frage ganz da.', 'Nicht Sydney: Can-berra kann es besser.', 'Canberra wurde als Kompromiss zwischen Sydney und Melbourne gebaut.', 'Weltatlas Auszug, Seite 7'),
    card('h3', 'learn', 'Kanada', 'Ottawa', ['Hauptstadt von Kanada?', 'Ottawa'], 'Jetzt steht die Frage ganz da.', 'O wie Ottawa, o wie „oh, nicht Toronto“.', 'Ottawa liegt an der Grenze der Provinzen Ontario und Québec.', 'Weltatlas Auszug, Seite 5'),
  ],
  more: [['Neuseeland', 'Wellington'], ['Marokko', 'Rabat'], ['Norwegen', 'Oslo']], gap: 'Neuseeland, Marokko und Norwegen',
};

/** Anbieter und Modelle wie in App/Agent/Providers.swift. */
export const providers = [
  { id: 'claude', name: 'Claude', models: ['Sonnet 5.5', 'Opus 5.5', 'Fable 5.2', 'Haiku 5.5'], used: [38, 21] },
  { id: 'gemini', name: 'Gemini', models: ['Gemini 4 Neon'], used: [12, 9] },
  { id: 'grok', name: 'Grok Build', models: ['Grok 4.6', 'Grok 4.5'], used: [5, 14] },
  { id: 'codex', name: 'Codex', get models() { return [t('Standardmodell', 'Default model')]; }, used: [44, 30] },
];
export const efforts = () => t(['Niedrig', 'Mittel', 'Hoch', 'Sehr hoch', 'Maximal'], ['Low', 'Medium', 'High', 'Very high', 'Maximum']);
