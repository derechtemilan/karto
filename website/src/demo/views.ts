// Zeichnet die Oberfläche von Karto als HTML. Läuft beim Bauen für das erste Bild und danach im Browser.
import { icons, lines } from './icons';
import claude from '../assets/claude.svg?raw';
import { decks as source, type Card, type Deck, type Kind } from './data';

export interface Change { title: string; detail: string; on: boolean }
export interface Entry {
  who: 'user' | 'agent'; text: string; shown?: number;
  /** Änderung an der offenen Karte, gilt sofort. */
  edit?: { card: string; old: [string, string]; fresh: [string, string]; view: 'fresh' | 'old'; undone: boolean };
  /** Neue Karten warten auf die Freigabe. */
  fresh?: { deck: string; rows: Change[]; status: 'open' | 'applied' | 'discarded' };
}
export interface State {
  route: 'today' | 'deck' | 'study'; deck: string; open: boolean; agent: boolean; answered: number;
  decks: Deck[]; chat: Entry[]; title: string; draft: string; running: boolean; flash: boolean;
}
export const start = (): State => ({ route: 'today', deck: 'mikro', open: false, agent: false, answered: 0, decks: structuredClone(source), chat: [], title: '', draft: '', running: false, flash: false });

const safe = (text: string) => text.replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' })[c]!);
const icon = (name: keyof typeof icons, size = 17) => `<svg class="k-i${lines.has(name) ? ' k-stroke' : ''}" viewBox="0 0 24 24" width="${size}" height="${size}" aria-hidden="true"><path d="${icons[name]}"/></svg>`;
const button = (action: string, name: string, glyph: keyof typeof icons, size = 17, off = false) => `<button class="k-ib" data-do="${action}" aria-label="${name}"${off ? ' disabled' : ''}>${icon(glyph, size)}</button>`;
/** Gehört zum Bild, führt in der Demo aber nirgends hin. */
const still = (glyph: keyof typeof icons, size = 17) => `<span class="k-ib" aria-hidden="true">${icon(glyph, size)}</span>`;
const cards = (n: number) => `${n} ${n === 1 ? 'Karte' : 'Karten'}`;
const minutes = (n: number) => Math.max(1, Math.round(n * 0.6));
const time = (n: number) => `etwa ${minutes(n)} ${minutes(n) === 1 ? 'Minute' : 'Minuten'}`;
const count = (deck: Deck, kind: Kind) => deck.cards.filter((c) => c.kind === kind).length;

export const deckOf = (s: State) => s.decks.find((d) => d.id === s.deck)!;
export const cardOf = (s: State): Card | undefined => (s.route === 'study' ? deckOf(s).cards[0] : undefined);
export const focus = (s: State) => (cardOf(s) ? 'Offene Karte' : s.route === 'today' ? 'Alle Stapel' : deckOf(s).name);

export function sidebar(s: State) {
  const row = (action: string, name: string, glyph: keyof typeof icons, on = false) =>
    action ? `<button class="k-row" data-do="${action}"${on ? ' aria-current="page"' : ''}>${icon(glyph, 18)}${name}</button>` : `<span class="k-row" aria-hidden="true">${icon(glyph, 18)}${name}</span>`;
  return `<div class="k-bar k-lights"><i></i><i></i><i></i><b></b>${still('panel_left', 18)}</div>
  <div class="k-rows">${row('today', 'Heute', 'home_7', s.route === 'today')}${row('', 'Alle Karten', 'copy_2')}${row('', 'Analyse', 'chart_vertical')}</div>
  <div class="k-rows k-gap">${row('', 'Neue Karte', 'add')}${row('', 'Suchen', 'search')}${row('', 'Importieren', 'download_2')}</div>
  <div class="k-label">Stapel ${icon('down', 10)}</div>
  <div class="k-rows">${s.decks.map((d) => `<button class="k-row k-deck" data-do="deck:${d.id}"${s.route !== 'today' && d.id === s.deck ? ' aria-current="page"' : ''}>${d.name}<em>${d.cards.length || ''}</em></button>`).join('')}</div>
  <div class="k-me"><span class="k-avatar">L</span><span>Lena<small>lena@beispiel.de</small></span>${icon('down', 11)}</div>`;
}

const panelButton = (s: State) => (s.agent ? '' : button('agent', 'Agent zeigen', 'panel_right', 18));

export function main(s: State) {
  return s.route === 'today' ? today(s) : s.route === 'deck' ? deckPage(s) : study(s);
}

function examCard(deck: Deck, named: boolean) {
  return deck.exam ? `<div class="k-panel k-exam">${icon('calendar', 20)}<span><b>${named ? `${deck.name}: ` : ''}${deck.exam[0]}</b><small>${deck.exam[1]}</small></span>${icon('more_1')}</div>` : '';
}

// Ein festes, natürlich wirkendes Muster für das letzte Jahr.
const activity = (() => {
  let seed = 7, cells = '', total = 0, streak = 0;
  const random = () => ((seed = (seed * 16807) % 2147483647) / 2147483647);
  for (let day = 0; day < 53 * 7 - 5; day++) {
    const week = Math.floor(day / 7), push = week > 49 || (week > 20 && week < 28) ? 0.35 : 0, roll = random() + push;
    const level = roll < 0.28 ? 0 : roll < 0.55 ? 1 : roll < 0.8 ? 2 : roll < 1.05 ? 3 : 4;
    total += level * 9; streak = level ? streak + 1 : 0; cells += `<i class="l${level}"></i>`;
  }
  const months = ['Jan', 'Feb', 'Mär', 'Apr', 'Mai', 'Jun', 'Jul', 'Aug', 'Sep', 'Okt', 'Nov', 'Dez'].map((m, i) => `<span style="left:${((2 + i * 4.36) / 53) * 100}%">${m}</span>`).join('');
  return `<div class="k-act"><div class="k-acthead"><b>Aktivität</b><span>${icon('lightning', 16)}${streak} Tage in Folge</span></div><div class="k-months">${months}</div><div class="k-cells">${cells}</div>
  <div class="k-actfoot">${total.toLocaleString('de-DE')} Antworten im letzten Jahr<span>Weniger<i class="l0"></i><i class="l1"></i><i class="l2"></i><i class="l3"></i><i class="l4"></i>Mehr</span></div></div>`;
})();

function today(s: State) {
  const all = s.decks.reduce((n, d) => n + d.cards.length, 0), next = s.decks.find((d) => d.cards.length);
  const cell = (d: Deck, kind: Kind) => `<span class="${count(d, kind) ? `k-${kind}` : 'k-none'}">${count(d, kind)}</span>`;
  return `<div class="k-bar"><b class="k-title">Heute</b><span class="k-detail">${all ? `${cards(all)}, ${time(all)}` : ''}</span><i class="k-space"></i>${panelButton(s)}</div>
  <div class="k-page"><div class="k-head"><div><h3>${next ? next.name : 'Alles geschafft'}</h3><p>${next ? `${cards(next.cards.length)}, ${time(next.cards.length)}` : 'Morgen geht es weiter'}</p></div>${next ? `<span class="k-limit">25 Minuten ${icon('down', 10)}</span><button class="k-primary k-large" data-do="study:${next.id}">Jetzt lernen</button>` : ''}</div>
  ${s.decks.map((d) => examCard(d, true)).join('')}
  <div class="k-panel k-table"><div class="k-tr k-th"><span>Stapel</span><span>Neu</span><span>Lernen</span><span>Fällig</span><span>Dauer</span></div>
  ${s.decks.map((d) => `<button class="k-tr" data-do="deck:${d.id}"><span>${d.name}</span>${cell(d, 'new')}${cell(d, 'learn')}${cell(d, 'due')}<span>${d.cards.length ? `${minutes(d.cards.length)} Min` : ''}</span></button>`).join('')}</div>
  ${activity}</div>`;
}

function deckPage(s: State) {
  const d = deckOf(s), n = d.cards.length;
  const figure = (kind: Kind, name: string) => `<div class="k-panel k-figure${count(d, kind) ? '' : ' k-zero'}"><b>${count(d, kind)}</b><span><i class="k-dot k-${kind}"></i>${name}</span></div>`;
  // Der Weg zurück fehlt sonst auf dem Handy, dort gibt es keine Seitenleiste.
  return `<div class="k-bar"><span class="k-onlysmall">${button('today', 'Zurück', 'arrow_left')}</span><b class="k-title">${d.name}</b><i class="k-space"></i>${still('list_check_3')}${still('settings_1')}${still('more_1')}${panelButton(s)}</div>
  <div class="k-page"><div class="k-head"><div><h3>${d.name}</h3><p>${n ? `${cards(n)}, ${time(n)}` : 'Für heute geschafft'}</p></div>${n ? `<button class="k-primary k-large" data-do="study:${d.id}">Jetzt lernen</button>` : ''}</div>
  <div class="k-figures">${figure('new', 'Neu')}${figure('learn', 'Lernen')}${figure('due', 'Fällig')}</div>
  ${examCard(d, false)}
  <div class="k-shelfhead"><b>Ablage</b>${still('add')}</div>
  <div class="k-panel k-files">${d.files.map(([name, kind, size]) => `<div><i class="k-file k-${kind}">${kind.toUpperCase()}</i>${name}<small>${size}</small></div>`).join('')}</div></div>`;
}

const waits: Record<Kind, string[]> = { new: ['1 Min', '6 Min', '10 Min', '7 Tage'], learn: ['1 Min', '6 Min', '1 Tag', '4 Tage'], due: ['10 Min', '8 Tage', '14 Tage', '24 Tage'] };

function study(s: State) {
  const d = deckOf(s), c = d.cards[0], left = d.cards.length, all = Math.max(1, s.answered + left);
  const part = (kind: Kind) => (count(d, kind) ? `<i class="k-fill k-${kind}" style="width:${(count(d, kind) / all) * 100}%"></i>` : '');
  const bar = `<div class="k-bar k-plain">${button('back', 'Lernen beenden', 'arrow_left')}<b class="k-title">${d.name}</b><i class="k-space"></i>${c ? `<span class="k-clock">${icon('pause', 13)}24:12</span><span class="k-meter">${part('new')}${part('learn')}${part('due')}</span><span class="k-left">${left} übrig</span>` : ''}${still('corner_up_left', 16)}${still('more_1')}${panelButton(s)}</div>`;
  if (!c) {
    return `${bar}<div class="k-finished">${icon('check_circle', 34)}<h3>Fertig für heute</h3><p>${s.answered} ${s.answered === 1 ? 'Antwort' : 'Antworten'} in ${minutes(s.answered)} ${minutes(s.answered) === 1 ? 'Minute' : 'Minuten'}</p><button class="k-primary" data-do="back">Zur Übersicht</button></div>`;
  }
  const controls = s.open
    ? `<div class="k-rate">${['Nochmal', 'Schwer', 'Gut', 'Einfach'].map((name, i) => `<button data-do="rate:${i}">${name}<small>${waits[c.kind][i]}</small></button>`).join('')}</div>`
    : '<button class="k-primary k-large" data-do="reveal">Antwort zeigen</button>';
  return `${bar}<div class="k-card${s.flash ? ' k-flash' : ''}"><div class="k-q">${safe(c.q)}</div>${s.open ? `<hr><div class="k-a">${safe(c.a).replace(/\n/g, '<br>')}</div>` : ''}</div><div class="k-controls">${controls}</div>`;
}

// MARK: Agent

export interface Task { title: string; prompt: string; glyph: keyof typeof icons }
export function tasks(s: State): Task[] {
  if (cardOf(s)) return [
    { glyph: 'file', title: 'Mit Unterlagen abgleichen', prompt: 'Stimmt diese Karte mit meinen Unterlagen überein?' },
    { glyph: 'pencil', title: 'Überarbeiten', prompt: 'Überarbeite diese Karte. Sie soll kürzer und klarer werden.' },
    { glyph: 'bulb_2', title: 'Eselsbrücke ergänzen', prompt: 'Ergänze auf der Rückseite eine kurze Eselsbrücke.' },
    { glyph: 'chat_1', title: 'Erklären', prompt: 'Erkläre mir diese Karte mit einem Beispiel.' },
  ];
  if (s.route === 'today') return [{ glyph: 'time', title: 'Lernplan für diese Woche', prompt: 'Mach mir einen kurzen Lernplan für diese Woche.' }];
  return [
    { glyph: 'file', title: 'Karten aus der Ablage', prompt: 'Erstelle Karten aus meinen Unterlagen, die hier noch fehlen.' },
    { glyph: 'target', title: 'Was fehlt in meinen Karten?', prompt: 'Welche Themen aus meinen Unterlagen fehlen in diesem Stapel?' },
  ];
}

/** Text in Wörter zerlegt, damit er Stück für Stück erscheinen kann. **fett**, [[Quelle]]. */
export const words = (text: string) => text.split(/(\*\*.+?\*\*|\[\[.+?\]\])/).flatMap((part) => (/^(\*\*|\[\[)/.test(part) ? [part] : part.match(/\S+\s*|\s+/g) ?? []));
const rich = (text: string, shown = Infinity) => words(text).slice(0, shown).map((w) => (w.startsWith('**') ? `<b>${safe(w.slice(2, -2))}</b>` : w.startsWith('[[') ? `<span class="k-source">(${safe(w.slice(2, -2))})</span>` : safe(w))).join('');

function entry(e: Entry, i: number) {
  if (e.who === 'user') return `<div class="k-user">${safe(e.text)}</div>`;
  const done = e.shown === undefined;
  let changes = '';
  if (done && e.edit) {
    const [q, a] = e.edit[e.edit.view];
    changes = `<div class="k-change"><small>Geänderte Karte</small><div class="k-panel"><div class="k-changehead"><b>${safe(e.edit.fresh[0])}</b></div><div class="k-switch"><button data-do="view:${i}:fresh" aria-pressed="${e.edit.view === 'fresh'}">Neu</button><button data-do="view:${i}:old" aria-pressed="${e.edit.view === 'old'}">Vorher</button></div><div class="k-snippet">${safe(q)}<hr>${safe(a).replace(/\n/g, '<br>')}</div></div>
    ${e.edit.undone ? '<p class="k-status">Zurückgenommen</p>' : `<p class="k-status">${icon('check', 16)}Übernommen<button class="k-quiet" data-do="undo:${i}">Rückgängig</button></p>`}</div>`;
  }
  if (done && e.fresh) {
    const f = e.fresh, n = f.rows.filter((r) => r.on).length, open = f.status === 'open';
    changes = `<div class="k-change"><small>Neu in ${source.find((d) => d.id === f.deck)!.name}</small><div class="k-panel">${f.rows.map((r, j) => `<button class="k-new${r.on ? '' : ' k-off'}" data-do="pick:${i}:${j}"${open ? '' : ' disabled'} aria-pressed="${r.on}">${open ? icon(r.on ? 'check_circle' : 'round', 18) : ''}<span><b>${safe(r.title)}</b>${safe(r.detail)}</span></button>`).join('')}</div>
    ${open ? `<p class="k-status"><button class="k-primary" data-do="apply:${i}"${n ? '' : ' disabled'}>${n === f.rows.length ? 'Übernehmen' : `${n} übernehmen`}</button><button class="k-quiet" data-do="discard:${i}">Verwerfen</button></p>` : `<p class="k-status">${f.status === 'applied' ? `${icon('check', 16)}Übernommen` : 'Verworfen'}</p>`}</div>`;
  }
  return `<div class="k-agent">${e.text && e.shown !== 0 ? `<p>${rich(e.text, e.shown)}</p>` : ''}${changes}<div class="k-logo${done ? '' : ' k-busy'}">${claude}${done ? '' : `<span>${e.shown ? 'Schreibt' : 'Denkt nach'}</span>`}</div></div>`;
}

export const conversation = (s: State) => (s.chat.length
  ? `<div class="k-chat">${s.chat.map(entry).join('')}</div>`
  : `<div class="k-tasks">${tasks(s).map((t, i) => `<button data-do="task:${i}">${icon(t.glyph, 18)}${t.title}</button>`).join('')}</div>`);

export const agentHead = (s: State) => `<b class="k-title">${s.title || 'Agent'}</b><i class="k-space"></i>${button('chat', 'Neuer Chat', 'add', 17, !s.chat.length || s.running)}${button('agent', 'Agent ausblenden', 'panel_right', 18)}`;
export const agentScope = (s: State) => `<span class="k-scope">${focus(s)} ${icon('down', 10)}</span><i class="k-space"></i><span class="k-model">${claude}Sonnet 5.5 <em>Mittel</em></span><i class="k-ring"></i>`;
export const sendButton = (s: State) => (s.draft.trim() ? `<button class="k-send" data-do="send" aria-label="Senden"${s.running ? ' disabled' : ''}>${icon('corner_down_left')}</button>` : still('mic'));
export const plus = still('add');
