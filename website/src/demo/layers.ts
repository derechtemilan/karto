// Menüs, Modellwahl und Dialoge, die über dem Fenster liegen.
import { efforts, providers } from './data';
import { t } from './lang';
import { everything, icon, logos, perDay, safe, type State } from './views';
import type { icons } from './icons';

export interface Sheet { kind: 'search' | 'import' | 'exam' | 'source'; text?: string }
type Glyph = keyof typeof icons;

const item = (action: string, name: string, glyph?: Glyph, options: { on?: boolean; keys?: string; red?: boolean } = {}) =>
  `<button class="k-item${options.red ? ' k-red' : ''}" data-do="${action}">${glyph ? icon(glyph, 17) : ''}<span>${safe(name)}</span>${options.on ? icon('check', 16) : options.keys ? `<kbd>${options.keys}</kbd>` : ''}</button>`;
const line = '<hr>';
const meter = (name: string, used: number, reset: string) => `<div class="k-use"><p>${name}<small>${reset}</small><b>${used}${t(' %', '%')}</b></p><i><u style="width:${used}%"></u></i></div>`;

export function popup(kind: string, s: State, shown: string): string {
  const decks = (action: string, now: string) => s.decks.map((d) => item(`${action}:${d.id}`, d.name, undefined, { on: d.id === now })).join('');
  switch (kind) {
    case 'profile': return item('theme:light', t('Hell', 'Light'), 'sun') + item('theme:dark', t('Dunkel', 'Dark'), 'moon') + line + item('sheet:import', t('Anki übernehmen', 'Import from Anki'), 'download_2') + item(t('say:Gesichert', 'say:Backed up'), t('Jetzt sichern', 'Back up now'), 'storage') + item(t('say:Karto ist aktuell', 'say:Karto is up to date'), t('Nach Updates suchen', 'Check for updates'), 'refresh_anticlockwise_1');
    case 'limit': return [0, 15, 25, 45].map((n) => item(`limit:${n}`, n ? t(`${n} Minuten`, `${n} minutes`) : t('Ohne Zeitlimit', 'No time limit'), undefined, { on: s.limit === n })).join('');
    case 'deck': return item('compose', t('Neue Karte', 'New card'), 'add') + item('stats', t('Analyse', 'Stats'), 'chart_vertical') + item('sheet:exam', t('Prüfung festlegen', 'Set exam date'), 'calendar');
    case 'card': return item('edit', t('Bearbeiten', 'Edit'), 'pencil', { keys: 'E' }) + item('improve', t('Mit Agent überarbeiten', 'Improve with agent'), 'chat_1', { keys: 'A' }) + line + item('later', t('Bis morgen zurückstellen', 'Bury until tomorrow'), 'moon', { keys: 'M' }) + line + item('remove', t('Karte löschen', 'Delete card'), 'delete_3', { red: true });
    case 'file': return item(t('drop:Übungsblatt 2', 'drop:Problem set 2'), t('Übungsblatt 2.pdf', 'Problem set 2.pdf'), 'file') + item(t('drop:Klausur 2025', 'drop:Exam 2025'), t('Klausur 2025.pdf', 'Exam 2025.pdf'), 'file');
    case 'only': return item('only:', t('Alle Stapel', 'All decks'), undefined, { on: !s.only }) + line + decks('only', s.only);
    case 'notedeck': return decks('notedeck', s.note.deck);
    case 'scope': return item('scope:', t('Was gerade offen ist', 'Whatever is open'), undefined, { on: !s.scope }) + line + item('scope:all', t('Alle Stapel', 'All decks'), undefined, { on: s.scope === 'all' }) + decks('scope', s.scope);
    case 'attach': return item(t('attach:Skript Analysis.pdf', 'attach:Calculus notes.pdf'), t('Skript Analysis.pdf', 'Calculus notes.pdf'), 'file') + item(t('attach:Klausur 2025.pdf', 'attach:Exam 2025.pdf'), t('Klausur 2025.pdf', 'Exam 2025.pdf'), 'file') + item(t('attach:Mitschrift.pdf', 'attach:My notes.pdf'), t('Mitschrift.pdf', 'My notes.pdf'), 'file');
    case 'history': return s.chats.map((c, i) => item(`chat:${i}`, c.title, 'chat_1')).join('');
    case 'usage': {
      const p = providers.find((x) => x.id === s.provider)!;
      return `<div class="k-usage"><p class="k-usehead">${logos[p.id]}<b>${p.name}</b></p>${meter(t('Aktuelle Sitzung', 'Current session'), p.used[0], t('noch 3 Std.', '3 hr left'))}${meter(t('Diese Woche', 'This week'), p.used[1], t('bis Montag', 'until Monday'))}</div>`;
    }
    case 'model': {
      const p = providers.find((x) => x.id === shown)!;
      return `<div class="k-picker"><div class="k-provs">${providers.map((x) => `<button data-do="show:${x.id}" aria-pressed="${x.id === shown}" aria-label="${x.name}">${logos[x.id]}<span>${x.name}</span></button>`).join('')}</div>
      <div class="k-cols"><div><small>${t('Modell', 'Model')}</small>${p.models.map((m) => item(`model:${p.id}:${m}`, m, undefined, { on: s.provider === p.id && s.model === m })).join('')}</div><div><small>${t('Denkaufwand', 'Reasoning effort')}</small>${efforts().map((e) => item(`effort:${e}`, e, undefined, { on: s.effort === e })).join('')}</div></div></div>`;
    }
  }
  return '';
}

export function results(s: State, word: string) {
  const w = word.trim().toLowerCase(), has = (text: string) => !w || text.toLowerCase().includes(w);
  const commands: [string, string, Glyph][] = [['compose', t('Neue Karte', 'New card'), 'add'], ['sheet:import', t('Importieren', 'Import'), 'download_2'], ['agent', 'Agent', 'chat_1'], ['today', t('Heute', 'Today'), 'home_7'], ['cards', t('Alle Karten', 'All cards'), 'copy_2'], ['stats', t('Analyse', 'Stats'), 'chart_vertical']];
  const list = [
    ...s.decks.filter((d) => d.cards.length).map((d) => [`study:${d.id}`, t(`${d.name} lernen`, `Study ${d.name}`), 'flash'] as [string, string, Glyph]),
    ...s.decks.map((d) => [`deck:${d.id}`, d.name, 'book_6'] as [string, string, Glyph]), ...commands,
  ].filter(([, name]) => has(name));
  const found = w ? everything(s).filter((x) => has(`${x.card.q} ${x.card.a}`)).map((x) => [`open:${x.card.id}`, x.card.q, 'copy_2'] as [string, string, Glyph]) : [];
  return [...list, ...found].slice(0, 9).map(([action, name, glyph]) => item(action, name, glyph)).join('') || `<p class="k-empty">${t('Nichts gefunden', 'Nothing found')}</p>`;
}

export function dialog(sheet: Sheet, s: State): string {
  const close = `<button class="k-ib" data-do="close" aria-label="${t('Schließen', 'Close')}">${icon('close')}</button>`;
  if (sheet.kind === 'search') return `<div class="k-sheet k-search" role="dialog" aria-label="${t('Suchen', 'Search')}"><label>${icon('search', 18)}<input data-input="search" placeholder="${t('Stapel, Karten oder Befehle', 'Decks, cards or commands')}" aria-label="${t('Suchen', 'Search')}" autocomplete="off" /></label><div data-results>${results(s, '')}</div></div>`;
  if (sheet.kind === 'import') {
    const done = s.decks.some((d) => d.id === 'anki');
    return `<div class="k-sheet" role="dialog" aria-label="${t('Anki übernehmen', 'Import from Anki')}"><header><b>${t('Anki übernehmen', 'Import from Anki')}</b>${close}</header><div class="k-panel k-take"><p>${t('Karten, Stapel und Medien', 'Cards, decks and media')}<small>${t('1 Stapel, 3 Karten', '1 deck, 3 cards')}</small></p><p>${t('Lernstand', 'Progress')}<i class="k-on"></i></p><p>${t('Statistik', 'Statistics')}<i class="k-on"></i></p></div><footer><button class="k-quiet" data-do="close">${t('Abbrechen', 'Cancel')}</button><button class="k-primary" data-do="import"${done ? ' disabled' : ''}>${done ? t('Schon übernommen', 'Already imported') : t('Übernehmen', 'Import')}</button></footer></div>`;
  }
  if (sheet.kind === 'exam') {
    const n = perDay(s);
    return `<div class="k-sheet" role="dialog" aria-label="${t('Prüfung ändern', 'Change exam')}"><header><b>${t('Prüfung in Mikroökonomie', 'Microeconomics exam')}</b>${close}</header><div class="k-panel k-days"><span>${t('Noch', 'In')}</span><button class="k-ib" data-do="days1:-1" aria-label="${t('Weniger Tage', 'Fewer days')}"${s.examDays <= 2 ? ' disabled' : ''}>${icon('minus_thin', 15)}</button><b>${s.examDays}</b><button class="k-ib" data-do="days1:1" aria-label="${t('Mehr Tage', 'More days')}"${s.examDays >= 60 ? ' disabled' : ''}>${icon('add', 15)}</button><span>${t('Tage', 'days')}</span></div><p class="k-hint">${t(`${n} neue ${n === 1 ? 'Karte' : 'Karten'} pro Tag, dann bist du rechtzeitig durch.`, `${n} new ${n === 1 ? 'card' : 'cards'} a day and you’ll be through in time.`)}</p><footer><button class="k-primary" data-do="close">${t('Sichern', 'Save')}</button></footer></div>`;
  }
  const [file, page] = (sheet.text ?? '').split(', '), hit = everything(s).find((x) => x.card.source === sheet.text);
  return `<div class="k-sheet k-paper" role="dialog" aria-label="${safe(file)}"><header><b>${safe(file)}</b><small>${page ?? t('Seite 1', 'page 1')}</small>${close}</header><div class="k-sheetpage"><h4>${hit ? safe(hit.card.q) : safe(file)}</h4>${hit ? `<p><mark>${safe(hit.card.explain)}</mark></p>` : ''}<u></u><u></u><u></u><u></u><u></u></div></div>`;
}
