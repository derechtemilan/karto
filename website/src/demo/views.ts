// Zeichnet die Oberfläche von Karto als HTML. Läuft beim Bauen für das erste Bild und danach im Browser.
import { icons, lines } from './icons';
import claude from '../assets/claude.svg?raw';
import gemini from '../assets/gemini.svg?raw';
import grok from '../assets/grok.svg?raw';
import codex from '../assets/openai.svg?raw';
import { decks as german, efforts, type Card, type Deck, type Kind } from './data';
import { decks as english } from './data.en';
import { t } from './lang';
import { cardsPage, composePage, statsPage } from './pages';

export const logos: Record<string, string> = { claude, gemini, grok, codex };

export interface Change { title: string; detail: string; on: boolean }
export interface Entry {
  who: 'user' | 'agent'; text: string; shown?: number; provider?: string; files?: string[];
  /** Beim Lernen gilt eine Änderung sofort, in der Kartenliste wartet sie auf die Freigabe. */
  edit?: { card: string; old: [string, string]; fresh: [string, string]; view: 'fresh' | 'old'; status: 'open' | 'applied' | 'undone' };
  /** Neue Karten warten auf die Freigabe. */
  fresh?: { deck: string; rows: Change[]; status: 'open' | 'applied' | 'discarded' };
}
export interface State {
  route: 'today' | 'deck' | 'study' | 'cards' | 'stats' | 'compose'; deck: string; open: boolean; agent: boolean; answered: number;
  decks: Deck[]; chat: Entry[]; title: string; draft: string; running: boolean; flash: boolean;
  side: boolean; provider: string; model: string; effort: string; limit: number; paused: boolean;
  /** Selbst gewählter Bezug des Agenten: ein Stapel oder „all“. */
  scope: string; files: string[]; listening: boolean; chats: { title: string; chat: Entry[] }[];
  picked: string; tab: 'view' | 'edit' | 'log'; find: string; days: number; group: 'kind' | 'deck'; only: string;
  note: { deck: string; q: string; a: string }; examDays: number;
}
export const start = (): State => ({ route: 'today', deck: 'mikro', open: false, agent: false, answered: 0, decks: structuredClone(t(german, english)), chat: [], title: '', draft: '', running: false, flash: false,
  side: true, provider: 'claude', model: 'Sonnet 5.5', effort: efforts()[1], limit: 25, paused: false, scope: '', files: [], listening: false, chats: [],
  picked: 'm1', tab: 'view', find: '', days: 30, group: 'kind', only: '', note: { deck: 'mikro', q: '', a: '' }, examDays: 12 });

export const safe = (text: string) => text.replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' })[c]!);
export const icon = (name: keyof typeof icons, size = 17) => `<svg class="k-i${lines.has(name) ? ' k-stroke' : ''}" viewBox="0 0 24 24" width="${size}" height="${size}" aria-hidden="true"><path d="${icons[name]}"/></svg>`;
export const button = (action: string, name: string, glyph: keyof typeof icons, size = 17, off = false) => `<button type="button" class="k-ib" data-do="${action}" aria-label="${name}"${off ? ' disabled' : ''}>${icon(glyph, size)}</button>`;
/** Gehört zum Bild, führt in der Demo aber nirgends hin. */
export const still = (glyph: keyof typeof icons, size = 17) => `<span class="k-ib" aria-hidden="true">${icon(glyph, size)}</span>`;
export const cards = (n: number) => `${n} ${n === 1 ? t('Karte', 'card') : t('Karten', 'cards')}`;
const minutes = (n: number) => Math.max(1, Math.round(n * 0.6));
const time = (n: number) => `${t('etwa', 'about')} ${minutes(n)} ${minutes(n) === 1 ? t('Minute', 'minute') : t('Minuten', 'minutes')}`;
export const count = (deck: Deck, kind: Kind) => deck.cards.filter((c) => c.kind === kind).length;

export const deckOf = (s: State) => s.decks.find((d) => d.id === s.deck)!;
export const everything = (s: State) => s.decks.flatMap((d) => [...d.cards, ...(d.done ?? [])].map((card) => ({ card, deck: d })));
/** Worauf sich der Agent bezieht: die Karte vor dir, sonst der Stapel, sonst alles. */
export function cardOf(s: State): Card | undefined {
  if (s.scope) return undefined;
  if (s.route === 'study') return deckOf(s).cards[0];
  return s.route === 'cards' ? everything(s).find((x) => x.card.id === s.picked)?.card : undefined;
}
export const aimDeck = (s: State) => (s.scope ? s.decks.find((d) => d.id === s.scope) : s.route === 'deck' || s.route === 'study' ? deckOf(s) : s.route === 'compose' ? s.decks.find((d) => d.id === s.note.deck) : undefined);
export const focus = (s: State) => (cardOf(s) ? (s.route === 'study' ? t('Offene Karte', 'Open card') : t('1 Karte', '1 card')) : aimDeck(s)?.name ?? (s.route === 'stats' && !s.scope ? t('Analyse', 'Stats') : t('Alle Stapel', 'All decks')));

export function sidebar(s: State) {
  const row = (action: string, name: string, glyph: keyof typeof icons, on = false) =>
    `<button class="k-row" data-do="${action}"${on ? ' aria-current="page"' : ''}>${icon(glyph, 18)}${name}</button>`;
  return `<div class="k-bar k-lights"><i></i><i></i><i></i><b></b>${button('side', t('Seitenleiste ausblenden', 'Hide sidebar'), 'panel_left', 18)}</div>
  <div class="k-rows">${row('today', t('Heute', 'Today'), 'home_7', s.route === 'today')}${row('cards', t('Alle Karten', 'All cards'), 'copy_2', s.route === 'cards')}${row('stats', t('Analyse', 'Stats'), 'chart_vertical', s.route === 'stats')}</div>
  <div class="k-rows k-gap">${row('compose', t('Neue Karte', 'New card'), 'add', s.route === 'compose')}${row('sheet:search', t('Suchen', 'Search'), 'search')}${row('sheet:import', t('Importieren', 'Import'), 'download_2')}</div>
  <div class="k-label">${t('Stapel', 'Decks')} ${icon('down', 10)}</div>
  <div class="k-rows">${s.decks.map((d) => `<button class="k-row k-deck" data-do="deck:${d.id}"${(s.route === 'deck' || s.route === 'study') && d.id === s.deck ? ' aria-current="page"' : ''}>${d.name}<em>${d.cards.length || ''}</em></button>`).join('')}</div>
  <div class="k-mebox"><button class="k-me" data-do="pop:profile" aria-label="${t('Profil', 'Profile')}"><span class="k-avatar">L</span><span>Lena<small>${t('lena@beispiel.de', 'lena@example.com')}</small></span>${icon('down', 11)}</button></div>`;
}

export const panelButton = (s: State) => (s.agent ? '' : button('agent', t('Agent zeigen', 'Show agent'), 'panel_right', 18));
/** Nur da, wenn die Seitenleiste zu ist. */
export const sideButton = (s: State) => (s.side ? '' : button('side', t('Seitenleiste zeigen', 'Show sidebar'), 'panel_left', 18));

export function main(s: State) {
  return { today, deck: deckPage, study, cards: cardsPage, stats: statsPage, compose: composePage }[s.route](s);
}

export const perDay = (s: State) => Math.max(1, Math.round(36 / s.examDays));
function examCard(s: State, deck: Deck, named: boolean) {
  const n = perDay(s);
  return deck.exam ? `<button class="k-panel k-exam" data-do="sheet:exam">${icon('calendar', 20)}<span><b>${named ? `${deck.name}: ` : ''}${t(`Prüfung in ${s.examDays} Tagen`, `Exam in ${s.examDays} days`)}</b><small>${t(`${n} neue ${n === 1 ? 'Karte' : 'Karten'} pro Tag`, `${n} new ${n === 1 ? 'card' : 'cards'} a day`)}, ${time(n)}</small></span>${icon('more_1')}</button>` : '';
}

// Ein festes, natürlich wirkendes Muster für das letzte Jahr.
const year = (() => {
  let seed = 7, cells = '', total = 0, streak = 0;
  const random = () => ((seed = (seed * 16807) % 2147483647) / 2147483647);
  for (let day = 0; day < 53 * 7 - 5; day++) {
    const week = Math.floor(day / 7), push = week > 49 || (week > 20 && week < 28) ? 0.35 : 0, roll = random() + push;
    const level = roll < 0.28 ? 0 : roll < 0.55 ? 1 : roll < 0.8 ? 2 : roll < 1.05 ? 3 : 4;
    total += level * 9; streak = level ? streak + 1 : 0; cells += `<i class="l${level}"></i>`;
  }
  return { cells, total, streak };
})();
export function activity() {
  const { cells, total, streak } = year;
  const months = t(['Jan', 'Feb', 'Mär', 'Apr', 'Mai', 'Jun', 'Jul', 'Aug', 'Sep', 'Okt', 'Nov', 'Dez'], ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec']).map((m, i) => `<span style="left:${((2 + i * 4.36) / 53) * 100}%">${m}</span>`).join('');
  return `<div class="k-act"><div class="k-acthead"><b>${t('Aktivität', 'Activity')}</b><span>${icon('lightning', 16)}${t(`${streak} Tage in Folge`, `${streak}-day streak`)}</span></div><div class="k-months">${months}</div><div class="k-cells">${cells}</div>
  <div class="k-actfoot">${total.toLocaleString(t('de-DE', 'en-US'))} ${t('Antworten im letzten Jahr', 'answers in the last year')}<span>${t('Weniger', 'Less')}<i class="l0"></i><i class="l1"></i><i class="l2"></i><i class="l3"></i><i class="l4"></i>${t('Mehr', 'More')}</span></div></div>`;
}

function today(s: State) {
  const all = s.decks.reduce((n, d) => n + d.cards.length, 0), next = s.decks.find((d) => d.cards.length);
  const cell = (d: Deck, kind: Kind) => `<span class="${count(d, kind) ? `k-${kind}` : 'k-none'}">${count(d, kind)}</span>`;
  return `<div class="k-bar">${sideButton(s)}<b class="k-title">${t('Heute', 'Today')}</b><span class="k-detail">${all ? `${cards(all)}, ${time(all)}` : ''}</span><i class="k-space"></i>${panelButton(s)}</div>
  <div class="k-page k-today"><div class="k-head"><div><h3>${next ? next.name : t('Alles geschafft', 'All done')}</h3><p>${next ? `${cards(next.cards.length)}, ${time(next.cards.length)}` : t('Morgen geht es weiter', 'More tomorrow')}</p></div>${next ? `<button class="k-limit" data-do="pop:limit">${s.limit ? `${s.limit} ${t('Minuten', 'minutes')}` : t('Ohne Zeitlimit', 'No time limit')} ${icon('down', 10)}</button><button class="k-primary k-large" data-do="study:${next.id}">${t('Jetzt lernen', 'Study now')}</button>` : ''}</div>
  ${s.decks.map((d) => examCard(s, d, true)).join('')}
  <div class="k-panel k-table"><div class="k-tr k-th">${t(['Stapel', 'Neu', 'Lernen', 'Fällig', 'Dauer'], ['Deck', 'New', 'Learning', 'Due', 'Time']).map((name) => `<span>${name}</span>`).join('')}</div>
  ${s.decks.map((d) => `<button class="k-tr" data-do="deck:${d.id}"><span>${d.name}</span>${cell(d, 'new')}${cell(d, 'learn')}${cell(d, 'due')}<span>${d.cards.length ? `${minutes(d.cards.length)} ${t('Min', 'min')}` : ''}</span></button>`).join('')}</div>
  ${activity()}</div>`;
}

function deckPage(s: State) {
  const d = deckOf(s), n = d.cards.length;
  const figure = (kind: Kind, name: string) => `<div class="k-panel k-figure${count(d, kind) ? '' : ' k-zero'}"><b>${count(d, kind)}</b><span><i class="k-dot k-${kind}"></i>${name}</span></div>`;
  // Der Weg zurück fehlt sonst auf dem Handy, dort gibt es keine Seitenleiste.
  return `<div class="k-bar">${sideButton(s)}<span class="k-onlysmall">${button('today', t('Zurück', 'Back'), 'arrow_left')}</span><b class="k-title">${d.name}</b><i class="k-space"></i>${button('cards', t('Karten verwalten', 'Manage cards'), 'list_check_3')}${button('pop:deck', t('Mehr', 'More'), 'more_1')}${panelButton(s)}</div>
  <div class="k-page"><div class="k-head"><div><h3>${d.name}</h3><p>${n ? `${cards(n)}, ${time(n)}` : t('Für heute geschafft', 'Done for today')}</p></div>${n ? `<button class="k-primary k-large" data-do="study:${d.id}">${t('Jetzt lernen', 'Study now')}</button>` : ''}</div>
  <div class="k-figures">${figure('new', t('Neu', 'New'))}${figure('learn', t('Lernen', 'Learning'))}${figure('due', t('Fällig', 'Due'))}</div>
  ${examCard(s, d, false)}
  <div class="k-shelfhead"><b>${t('Ablage', 'Files')}</b>${button('pop:file', t('Datei ablegen', 'Add file'), 'add')}</div>
  <div class="k-panel k-files">${d.files.map(([name, kind, size]) => `<button data-do="source:${name}"><i class="k-file k-${kind}">${kind.toUpperCase()}</i>${name}<small>${size}</small></button>`).join('')}</div></div>`;
}

const waits = (): Record<Kind, string[]> => t({ new: ['1 Min', '6 Min', '10 Min', '7 Tage'], learn: ['1 Min', '6 Min', '1 Tag', '4 Tage'], due: ['10 Min', '8 Tage', '14 Tage', '24 Tage'] },
  { new: ['1m', '6m', '10m', '7d'], learn: ['1m', '6m', '1d', '4d'], due: ['10m', '8d', '14d', '24d'] });

function study(s: State) {
  const d = deckOf(s), c = d.cards[0], left = d.cards.length, all = Math.max(1, s.answered + left);
  const part = (kind: Kind) => (count(d, kind) ? `<i class="k-fill k-${kind}" style="width:${(count(d, kind) / all) * 100}%"></i>` : '');
  const bar = `<div class="k-bar k-plain">${sideButton(s)}${button('back', t('Lernen beenden', 'Stop studying'), 'arrow_left')}<b class="k-title">${d.name}</b><i class="k-space"></i>${c ? `${s.limit ? `<button class="k-clock" data-do="pause" aria-label="${s.paused ? t('Weiter', 'Resume') : t('Pause', 'Pause')}">${icon(s.paused ? 'play' : 'pause', 13)}${s.limit - 1}:12</button>` : ''}<span class="k-meter">${part('new')}${part('learn')}${part('due')}</span><span class="k-left">${left} ${t('übrig', 'left')}</span>` : ''}${button('back1', t('Letzte Antwort widerrufen', 'Undo last answer'), 'corner_up_left', 16, !d.done?.length)}${c ? button('pop:card', t('Mehr', 'More'), 'more_1') : ''}${panelButton(s)}</div>`;
  if (!c) {
    return `${bar}<div class="k-finished">${icon('check_circle', 34)}<h3>${t('Fertig für heute', 'Done for today')}</h3><p>${s.answered} ${s.answered === 1 ? t('Antwort', 'answer') : t('Antworten', 'answers')} in ${minutes(s.answered)} ${minutes(s.answered) === 1 ? t('Minute', 'minute') : t('Minuten', 'minutes')}</p><p class="k-two"><button class="k-quiet" data-do="back">${t('Zur Übersicht', 'Back to overview')}</button><button class="k-primary" data-do="again">${t('Noch einmal lernen', 'Study again')}</button></p></div>`;
  }
  const controls = s.open
    ? `<div class="k-rate">${t(['Nochmal', 'Schwer', 'Gut', 'Einfach'], ['Again', 'Hard', 'Good', 'Easy']).map((name, i) => `<button data-do="rate:${i}">${name}<small>${waits()[c.kind][i]}</small></button>`).join('')}</div>`
    : `<button class="k-primary k-large" data-do="reveal">${t('Antwort zeigen', 'Show answer')}</button>`;
  return `${bar}<div class="k-card${s.flash ? ' k-flash' : ''}"><div class="k-q">${safe(c.q)}</div>${s.open ? `<hr><div class="k-a">${safe(c.a).replace(/\n/g, '<br>')}</div>` : ''}</div><div class="k-controls">${controls}</div>`;
}

// MARK: Agent

export interface Task { title: string; prompt: string; glyph: keyof typeof icons }
export function tasks(s: State): Task[] {
  if (cardOf(s)) return [
    { glyph: 'file', title: t('Mit Unterlagen abgleichen', 'Check against your files'), prompt: t('Stimmt diese Karte mit meinen Unterlagen überein?', 'Does this card match my files?') },
    { glyph: 'pencil', title: t('Überarbeiten', 'Improve'), prompt: t('Überarbeite diese Karte. Sie soll kürzer und klarer werden.', 'Improve this card. Make it shorter and clearer.') },
    { glyph: 'bulb_2', title: t('Eselsbrücke ergänzen', 'Add a mnemonic'), prompt: t('Ergänze auf der Rückseite eine kurze Eselsbrücke.', 'Add a short mnemonic to the back.') },
    { glyph: 'chat_1', title: t('Erklären', 'Explain'), prompt: t('Erkläre mir diese Karte mit einem Beispiel.', 'Explain this card with an example.') },
  ];
  if (s.route === 'stats' && !s.scope) return [
    { glyph: 'target', title: t('Wo bin ich schwach?', 'Where am I weak?'), prompt: t('Wo bin ich gerade schwach und was sollte ich zuerst wiederholen?', 'Where am I weak right now and what should I review first?') },
    { glyph: 'pencil', title: t('Schwere Karten überarbeiten', 'Improve hard cards'), prompt: t('Überarbeite die Karte, die mir am schwersten fällt.', 'Improve the card I find hardest.') },
  ];
  if (!aimDeck(s)) return [{ glyph: 'time', title: t('Lernplan für diese Woche', 'Study plan for this week'), prompt: t('Mach mir einen kurzen Lernplan für diese Woche.', 'Make me a short study plan for this week.') }, { glyph: 'transfer', title: t('Stapel ordnen', 'Organize decks'), prompt: t('Sieh dir meine Stapel an und schlag eine bessere Ordnung vor.', 'Look at my decks and suggest a better structure.') }];
  return [
    { glyph: 'file', title: t('Karten aus der Ablage', 'Cards from your files'), prompt: t('Erstelle Karten aus meinen Unterlagen, die hier noch fehlen.', 'Create cards from my files that are still missing here.') },
    { glyph: 'target', title: t('Was fehlt in meinen Karten?', 'What’s missing from my cards?'), prompt: t('Welche Themen aus meinen Unterlagen fehlen in diesem Stapel?', 'Which topics from my files are missing in this deck?') },
  ];
}

/** Text in Wörter zerlegt, damit er Stück für Stück erscheinen kann. **fett**, [[Quelle]]. */
export const words = (text: string) => text.split(/(\*\*.+?\*\*|\[\[.+?\]\])/).flatMap((part) => (/^(\*\*|\[\[)/.test(part) ? [part] : part.match(/\S+\s*|\s+/g) ?? []));
const rich = (text: string, shown = Infinity) => words(text).slice(0, shown).map((w) => (w.startsWith('**') ? `<b>${safe(w.slice(2, -2))}</b>` : w.startsWith('[[') ? `<button class="k-source" data-do="source:${safe(w.slice(2, -2))}">(${safe(w.slice(2, -2))})</button>` : safe(w))).join('');

function entry(e: Entry, i: number, last: boolean, s: State) {
  if (e.who === 'user') return `<div class="k-userbox">${e.files?.length ? `<small>${e.files.map(safe).join(', ')}</small>` : ''}<div class="k-user">${safe(e.text)}</div></div>`;
  const done = e.shown === undefined;
  let changes = '';
  if (done && e.edit) {
    const [q, a] = e.edit[e.edit.view];
    changes = `<div class="k-change"><small>${t('Geänderte Karte', 'Changed card')}</small><div class="k-panel"><div class="k-changehead"><b>${safe(e.edit.fresh[0])}</b></div><div class="k-switch"><button data-do="view:${i}:fresh" aria-pressed="${e.edit.view === 'fresh'}">${t('Neu', 'New')}</button><button data-do="view:${i}:old" aria-pressed="${e.edit.view === 'old'}">${t('Vorher', 'Before')}</button></div><div class="k-snippet">${safe(q)}<hr>${safe(a).replace(/\n/g, '<br>')}</div></div>
    ${{ undone: `<p class="k-status">${t('Nicht übernommen', 'Not applied')}</p>`, applied: `<p class="k-status">${icon('check', 16)}${t('Übernommen', 'Applied')}<button class="k-quiet" data-do="undo:${i}">${t('Rückgängig', 'Undo')}</button></p>`, open: `<p class="k-status"><button class="k-primary" data-do="take:${i}">${t('Übernehmen', 'Apply')}</button><button class="k-quiet" data-do="undo:${i}">${t('Verwerfen', 'Discard')}</button></p>` }[e.edit.status]}</div>`;
  }
  if (done && e.fresh) {
    const f = e.fresh, n = f.rows.filter((r) => r.on).length, open = f.status === 'open';
    changes = `<div class="k-change"><small>${t('Neu in', 'New in')} ${s.decks.find((d) => d.id === f.deck)?.name ?? ''}</small><div class="k-panel">${f.rows.map((r, j) => `<button class="k-new${r.on ? '' : ' k-off'}" data-do="pick:${i}:${j}"${open ? '' : ' disabled'} aria-pressed="${r.on}">${open ? icon(r.on ? 'check_circle' : 'round', 18) : ''}<span><b>${safe(r.title)}</b>${safe(r.detail)}</span></button>`).join('')}</div>
    ${open ? `<p class="k-status"><button class="k-primary" data-do="apply:${i}"${n ? '' : ' disabled'}>${n === f.rows.length ? t('Übernehmen', 'Apply') : t(`${n} übernehmen`, `Apply ${n}`)}</button><button class="k-quiet" data-do="discard:${i}">${t('Verwerfen', 'Discard')}</button></p>` : `<p class="k-status">${f.status === 'applied' ? `${icon('check', 16)}${t('Übernommen', 'Applied')}` : t('Verworfen', 'Discarded')}</p>`}</div>`;
  }
  return `<div class="k-agent">${e.text && e.shown !== 0 ? `<p>${rich(e.text, e.shown)}</p>` : ''}${changes}<div class="k-logo${done ? '' : ' k-busy'}">${logos[e.provider ?? 'claude']}${done ? `<span class="k-tools">${button(`copy:${i}`, t('Kopieren', 'Copy'), 'documents', 15)}${last ? button('retry', t('Noch einmal', 'Try again'), 'refresh_anticlockwise_1', 15) : ''}</span>` : `<span>${e.shown ? t('Schreibt', 'Writing') : t('Denkt nach', 'Thinking')}</span>`}</div></div>`;
}

export const conversation = (s: State) => (s.chat.length
  ? `<div class="k-chat">${s.chat.map((e, i) => entry(e, i, i === s.chat.length - 1, s)).join('')}</div>`
  : `<div class="k-tasks">${tasks(s).map((t, i) => `<button data-do="task:${i}">${icon(t.glyph, 18)}${t.title}</button>`).join('')}</div>`);

export const agentHead = (s: State) => `<b class="k-title">${s.title || 'Agent'}</b><i class="k-space"></i>${s.chats.length ? button('pop:history', t('Verlauf', 'History'), 'history_anticlockwise', 17, s.running) : ''}${button('chat', t('Neuer Chat', 'New chat'), 'add', 17, !s.chat.length || s.running)}${button('agent', t('Agent ausblenden', 'Hide agent'), 'panel_right', 18)}`;
export const agentScope = (s: State) => `<button class="k-scope" data-do="pop:scope">${focus(s)} ${icon('down', 10)}</button><i class="k-space"></i><button class="k-model" data-do="pop:model">${logos[s.provider]}${s.model} <em>${s.effort}</em></button><button class="k-ringbox" data-do="pop:usage" aria-label="${t('Verbrauch', 'Usage')}"><i class="k-ring"></i></button>`;
export const sendButton = (s: State) => `${s.listening ? '<span class="k-wave" aria-hidden="true"><i></i><i></i><i></i><i></i><i></i><i></i><i></i></span>' : ''}${s.draft.trim() && !s.listening ? `<button type="button" class="k-send" data-do="send" aria-label="${t('Senden', 'Send')}"${s.running ? ' disabled' : ''}>${icon('corner_down_left')}</button>` : button('mic', s.listening ? t('Fertig', 'Done') : t('Diktieren', 'Dictate'), 'mic')}`;
export const plus = () => button('pop:attach', t('Datei anhängen', 'Attach file'), 'add');
export const attached = (s: State) => s.files.map((f, i) => `<button type="button" data-do="detach:${i}" aria-label="${t(`${safe(f)} entfernen`, `Remove ${safe(f)}`)}"><i class="k-file k-pdf">PDF</i>${safe(f)}${icon('close', 12)}</button>`).join('');
