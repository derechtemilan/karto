// Alle Karten, Analyse und Neue Karte.
import { t } from './lang';
import { activity, button, cards, count, everything, icon, panelButton, safe, sideButton, type State } from './views';

const choice = (action: string, options: [string, string][], now: string) => `<span class="k-switch">${options.map(([id, name]) => `<button data-do="${action}:${id}" aria-pressed="${id === now}">${name}</button>`).join('')}</span>`;

// MARK: Alle Karten

const when = () => t({ new: 'Neu', learn: 'Heute', due: 'Heute' }, { new: 'New', learn: 'Today', due: 'Today' });
export function rows(s: State) {
  const word = s.find.trim().toLowerCase();
  const found = everything(s).filter(({ card, deck }) => !word || `${card.q} ${card.a} ${deck.name}`.toLowerCase().includes(word));
  return found.length
    ? found.map(({ card, deck }) => `<button class="k-line" data-do="open:${card.id}"${card.id === s.picked ? ' aria-current="true"' : ''}><span>${safe(card.q)}</span><small>${deck.name}</small><em>${deck.done?.includes(card) ? t('Gelernt', 'Studied') : when()[card.kind]}</em></button>`).join('')
    : `<p class="k-empty">${t('Keine Karte gefunden', 'No card found')}</p>`;
}
export function cardsPage(s: State) {
  const hit = everything(s).find((x) => x.card.id === s.picked), all = everything(s).length;
  let body = `<p class="k-empty">${t('Keine Karte gewählt', 'No card selected')}</p>`;
  if (hit && s.tab === 'view') body = `<div class="k-card${s.flash ? ' k-flash' : ''}"><div class="k-q">${safe(hit.card.q)}</div><hr><div class="k-a">${safe(hit.card.a).replace(/\n/g, '<br>')}</div></div>`;
  if (hit && s.tab === 'edit') body = `<div class="k-form"><label>${t('Vorderseite', 'Front')}<textarea data-input="q" rows="3">${safe(hit.card.q)}</textarea></label><label>${t('Rückseite', 'Back')}<textarea data-input="a" rows="4">${safe(hit.card.a)}</textarea></label><p class="k-hint">${t('Änderungen gelten sofort.', 'Changes apply right away.')}</p></div>`;
  if (hit && s.tab === 'log') {
    const past = t<Record<string, string[][]>>({ new: [], learn: [['Gestern', 'Nochmal', '10 Min'], ['Vor 3 Tagen', 'Gut', '2 Tage']], due: [['Vor 8 Tagen', 'Gut', '8 Tage'], ['Vor 11 Tagen', 'Schwer', '3 Tage'], ['Vor 12 Tagen', 'Gut', '1 Tag']] },
      { new: [], learn: [['Yesterday', 'Again', '10m'], ['3 days ago', 'Good', '2d']], due: [['8 days ago', 'Good', '8d'], ['11 days ago', 'Hard', '3d'], ['12 days ago', 'Good', '1d']] })[hit.card.kind];
    body = `<div class="k-log">${past.length ? past.map(([day, how, next]) => `<div><span>${day}</span><b>${how}</b><em>${next}</em></div>`).join('') : `<p class="k-empty">${t('Noch nicht gelernt', 'Not studied yet')}</p>`}</div>`;
  }
  return `<div class="k-bar">${sideButton(s)}<b class="k-title">${t('Alle Karten', 'All cards')}</b><span class="k-detail">${cards(all)}</span><i class="k-space"></i><label class="k-find">${icon('search', 15)}<input data-input="find" placeholder="${t('Suchen', 'Search')}" aria-label="${t('Karten suchen', 'Search cards')}" value="${safe(s.find)}" autocomplete="off" /></label>${button('compose', t('Neue Karte', 'New card'), 'add')}${panelButton(s)}</div>
  <div class="k-page k-cards"><div class="k-lines" data-lines>${rows(s)}</div><div class="k-detailpane"><div class="k-tabs">${choice('tab', [['view', t('Vorschau', 'Preview')], ['edit', t('Bearbeiten', 'Edit')], ['log', t('Verlauf', 'History')]], s.tab)}</div>${body}</div></div>`;
}

// MARK: Neue Karte

export function composePage(s: State) {
  const ready = s.note.q.trim() && s.note.a.trim();
  return `<div class="k-bar">${sideButton(s)}<b class="k-title">${t('Neue Karte', 'New card')}</b><i class="k-space"></i>${panelButton(s)}</div>
  <div class="k-page"><div class="k-form k-wide"><div class="k-formrow"><span>${t('Stapel', 'Deck')}</span><button class="k-choice" data-do="pop:notedeck">${s.decks.find((d) => d.id === s.note.deck)!.name}${icon('down', 11)}</button></div>
  <label>${t('Vorderseite', 'Front')}<textarea data-input="note:q" rows="3" placeholder="${t('Was willst du dir merken?', 'What do you want to remember?')}">${safe(s.note.q)}</textarea></label><label>${t('Rückseite', 'Back')}<textarea data-input="note:a" rows="4">${safe(s.note.a)}</textarea></label>
  <p class="k-status"><button class="k-primary" data-do="add" data-ready${ready ? '' : ' disabled'}>${t('Hinzufügen', 'Add')}</button></p></div></div>`;
}

// MARK: Analyse

/** Immer dieselben, natürlich wirkenden Zahlen. */
const wave = (i: number, salt: number) => 0.5 + 0.5 * Math.sin(i * 1.7 + salt) * Math.cos(i * 0.6 + salt * 2.3);
const colors = ['new', 'due', 'learn', 'four'];
export function statsPage(s: State) {
  const bars = s.days === 365 ? 52 : s.days === 90 ? 45 : 30, share = s.only ? 1 / s.decks.length : 1;
  const names = s.group === 'kind' || s.only ? t(['Neu gelernt', 'Wiederholt', 'Nach Fehler'], ['Newly learned', 'Reviewed', 'Relearned']) : s.decks.slice(0, 4).map((d) => d.name);
  const weight = s.group === 'kind' || s.only ? [7, 21, 4] : [14, 9, 5, 6], salt = s.only ? s.only.length : 0, scale = s.days === 365 ? 6.4 : s.days === 90 ? 1.9 : 1;
  const values = Array.from({ length: bars }, (_, i) => names.map((_, k) => Math.round(weight[k] * scale * share * (0.35 + wave(i, k + salt) + i / bars / 2))));
  const sums = names.map((_, k) => values.reduce((n, v) => n + v[k], 0)), total = sums.reduce((a, b) => a + b, 0), peak = Math.max(...values.map((v) => v.reduce((a, b) => a + b, 0)));
  const span = s.days === 365 ? t('in einem Jahr', 'in a year') : t(`in ${s.days} Tagen`, `in ${s.days} days`);
  const stock = ['new', 'learn', 'due'].map((kind) => s.decks.filter((d) => !s.only || d.id === s.only).reduce((n, d) => n + count(d, kind as 'new'), 0));
  const figure = (value: string, name: string) => `<div><b>${value}</b><small>${name}</small></div>`;
  return `<div class="k-bar">${sideButton(s)}<b class="k-title">${t('Analyse', 'Stats')}</b><i class="k-space"></i><button class="k-choice" data-do="pop:only">${s.only ? s.decks.find((d) => d.id === s.only)!.name : t('Alle Stapel', 'All decks')}${icon('down', 11)}</button>${choice('days', [['30', t('30 Tage', '30 days')], ['90', t('90 Tage', '90 days')], ['365', t('Jahr', 'Year')]], String(s.days))}${panelButton(s)}</div>
  <div class="k-page k-scroll k-stats">
    <div class="k-panel k-chart"><div class="k-charthead"><div><h3>${total.toLocaleString(t('de-DE', 'en-US'))}</h3><p>${t('Antworten', 'answers')} ${span}, ${t('12 % mehr als davor', '12% more than before')}</p></div>${s.only ? '' : choice('group', [['kind', t('Nach Art', 'By type')], ['deck', t('Nach Stapel', 'By deck')]], s.group)}</div>
      <div class="k-share">${sums.map((n, k) => `<i class="k-fill k-${colors[k]}" style="flex:${n}"></i>`).join('')}</div>
      <div class="k-legend">${names.map((name, k) => `<span><i class="k-dot k-${colors[k]}"></i>${name}<b>${sums[k].toLocaleString(t('de-DE', 'en-US'))}</b></span>`).join('')}</div>
      <div class="k-bars">${values.map((v) => `<span title="${v.reduce((a, b) => a + b, 0)} ${t('Antworten', 'answers')}">${v.map((n, k) => `<i class="k-${colors[k]}" style="height:${(n / peak) * 100}%"></i>`).reverse().join('')}</span>`).join('')}</div></div>
    <div class="k-panel k-numbers">${figure(s.only ? t('91 %', '91%') : t('89 %', '89%'), t('Behalten', 'Retention'))}${figure(`${Math.floor(total * 8 / 3600)} ${t('h', 'hr')} ${Math.floor(((total * 8) % 3600) / 60)} min`, t('Lernzeit', 'Study time'))}${figure((total / s.days).toLocaleString(t('de-DE', 'en-US'), { maximumFractionDigits: 1 }), t('Pro Tag', 'Per day'))}${figure('8 s', t('Pro Antwort', 'Per answer'))}</div>
    <div class="k-panel k-inner">${activity()}</div>
    <div class="k-pair"><div class="k-panel k-inner"><b>${t('Fällig in den nächsten 30 Tagen', 'Due in the next 30 days')}</b><div class="k-bars k-low">${Array.from({ length: 30 }, (_, i) => `<span><i class="k-due" style="height:${Math.round(18 + 78 * wave(i, 5 + salt) * (1 - i / 60))}%"></i></span>`).join('')}</div></div>
    <div class="k-panel k-inner"><b>${t('Kartenbestand', 'Card counts')}</b><div class="k-stock">${t(['Neu', 'Lernen', 'Fällig'], ['New', 'Learning', 'Due']).map((name, i) => `<div><i class="k-dot k-${['new', 'learn', 'due'][i]}"></i>${name}<b>${stock[i]}</b></div>`).join('')}</div></div></div>
  </div>`;
}
