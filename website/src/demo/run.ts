// Bedient die Demo: Klicks, Antworten des Agenten und der Ablauf, der von allein läuft.
import { imported, providers } from './data';
import { imported as importedEnglish } from './data.en';
import { speak, t, type Lang } from './lang';
import { dialog, popup, results, type Sheet } from './layers';
import { rows } from './pages';
import { agentHead, agentScope, aimDeck, attached, cardOf, conversation, deckOf, everything, main, sendButton, sidebar, start, tasks, words, type Entry, type State } from './views';

class Stopped extends Error {}

export function run(root: HTMLElement) {
  speak(root.dataset.lang as Lang);
  const one = <T extends HTMLElement>(name: string) => root.querySelector<T>(`[data-${name}]`)!;
  const stage = one('stage'), win = one('window'), side = one('side'), center = one('main'), talk = one('talk'), head = one('head'), scope = one('scope'), send = one('sendbox');
  const field = one<HTMLInputElement>('field'), pointer = one('pointer'), files = one('files'), layer = one('layer'), toast = one('toast'), toggle = one<HTMLButtonElement>('toggle');
  const calm = matchMedia('(prefers-reduced-motion: reduce)');
  let s: State = start(), auto = false, visible = false, acting = false, page = '';
  let menu = '', shown = 'claude', sheet: Sheet | undefined, anchor: DOMRect | undefined, toasting = 0, resting: HTMLElement | undefined;
  /** Wer wartet, merkt an der Nummer, dass inzwischen neu begonnen wurde. */
  let round = 0;
  let first = true;

  // MARK: Zeichnen

  let narrow = false;
  /** Maße des Fensters in Punkten der App. */
  const wide = () => (small() ? 420 : 1240), tall = () => (small() ? 640 : 800);
  const small = () => stage.clientWidth < 720;
  /** Um wie viel der Browser die kleinste Schrift der Demo (11 px) vergrößert. 1 heißt gar nicht. */
  function growth(scale: number) {
    const [small, large] = [11, 110].map((size) => {
      const probe = document.createElement('span');
      probe.style.cssText = `position:absolute;visibility:hidden;white-space:nowrap;zoom:${scale};font:${size}px/1 Courier,monospace`;
      probe.textContent = '0000000000'; stage.append(probe);
      const { width } = probe.getBoundingClientRect(); probe.remove();
      return width;
    });
    return (small * 10) / large;
  }
  function fit() {
    // Am Handy ist die Demo ausgeblendet, dort stehen die Bilder der iPhone-App.
    if (!stage.clientWidth) return;
    root.classList.toggle('k-small', small());
    // Safari zeichnet Schrift nie kleiner als 9 Pixel. In kleinen Fenstern und bei kleinem Seitenzoom wäre sie dann zu groß.
    // Deshalb bleibt das Layout so groß, dass die Grenze nicht greift, und den Rest verkleinert transform.
    const want = stage.clientWidth / wide(), grown = growth(want), scale = grown > 1.03 ? want * grown : want;
    win.style.setProperty('--scale', String(scale));
    win.style.transform = scale > want ? `scale(${want / scale})` : '';
    if (small() !== narrow) { narrow = small(); s.side = !narrow; draw(); }
  }

  function draw() {
    // Neu gezeichnete Knöpfe behalten den Fokus.
    const held = win.contains(document.activeElement) ? (document.activeElement as HTMLElement).dataset.do : undefined;
    const now = `${s.route} ${s.route === 'cards' || s.route === 'stats' ? '' : `${s.deck} ${s.route === 'study' ? deckOf(s).cards[0]?.id ?? '' : ''}`}`;
    const depth = center.querySelector('.k-scroll')?.scrollTop ?? 0, down = center.querySelector('[data-lines]')?.scrollTop ?? 0;
    // Nur eine neue Seite blendet ein, nicht jede Änderung auf ihr.
    center.classList.toggle('k-in', now !== page); page = now;
    side.innerHTML = sidebar(s); center.innerHTML = main(s); head.innerHTML = agentHead(s);
    for (const [name, top] of [['.k-scroll', depth], ['[data-lines]', down]] as const) { const el = center.querySelector(name); if (el) el.scrollTop = top; }
    win.classList.toggle('k-open', s.agent); win.classList.toggle('k-noside', !s.side); side.inert = !s.side;
    one('panel').inert = !s.agent;
    drawAgent();
    if (held && !acting) {
      const next = win.querySelector<HTMLElement>(`[data-do="${held}"]:not(:disabled)`) ?? center.querySelector<HTMLElement>('.k-primary, .k-rate button:nth-child(3)');
      next?.focus({ preventScroll: true });
    }
  }
  function drawAgent() {
    talk.innerHTML = conversation(s); talk.scrollTop = talk.scrollHeight;
    scope.innerHTML = agentScope(s); drawField();
  }
  function drawField() {
    if (field.value !== s.draft) field.value = s.draft;
    send.innerHTML = sendButton(s); files.innerHTML = attached(s);
  }

  // MARK: Menüs und Dialoge

  function place() {
    if (!menu || !anchor) { if (!sheet) layer.replaceChildren(); return; }
    layer.innerHTML = `<div class="k-pop">${popup(menu, s, shown)}</div>`;
    const box = layer.firstElementChild as HTMLElement, frame = win.getBoundingClientRect(), scale = frame.width / wide();
    const left = (anchor.left - frame.left) / scale, top = (anchor.top - frame.top) / scale, bottom = (anchor.bottom - frame.top) / scale;
    box.style.left = `${Math.max(8, Math.min(left, wide() - box.offsetWidth - 8))}px`;
    box.style.top = `${bottom + box.offsetHeight + 12 < tall() ? bottom + 6 : Math.max(8, top - box.offsetHeight - 6)}px`;
  }
  function open(kind: string, from: HTMLElement) {
    if (menu === kind) return shut();
    menu = kind; sheet = undefined; shown = s.provider; anchor = from.getBoundingClientRect(); resting = from; place();
    layer.querySelector<HTMLElement>('button')?.focus({ preventScroll: true });
  }
  function ask4(next: Sheet) {
    menu = ''; sheet = next; layer.innerHTML = `<div class="k-veil" data-do="close"></div>${dialog(next, s)}`;
    layer.querySelector<HTMLElement>('input, .k-primary:not(:disabled), button')?.focus({ preventScroll: true });
  }
  function shut() {
    if (!menu && !sheet) return;
    const name = resting?.dataset.do;
    menu = ''; sheet = undefined; layer.replaceChildren();
    if (name) win.querySelector<HTMLElement>(`[data-do="${name}"]`)?.focus({ preventScroll: true });
    resting = undefined;
  }
  function say(text: string) {
    toast.textContent = text; toast.classList.add('k-say'); clearTimeout(toasting);
    toasting = window.setTimeout(() => toast.classList.remove('k-say'), 1800);
  }

  // MARK: Zeit

  async function sleep(ms: number, mine = round) {
    for (let left = ms; left > 0; left -= 50) {
      await new Promise((done) => setTimeout(done, Math.min(50, left)));
      if (mine !== round) throw new Stopped();
      while (!visible || document.hidden) { await new Promise((done) => setTimeout(done, 200)); if (mine !== round) throw new Stopped(); }
    }
  }

  // MARK: Agent

  type Answer = Pick<Entry, 'text' | 'edit' | 'fresh'> & { title: string };
  function answer(ask: string): Answer {
    const card = cardOf(s), deck = aimDeck(s), says = (word: RegExp) => word.test(ask.toLowerCase());
    if (card) {
      const edit = (fresh: [string, string]) => ({ card: card.id, old: [card.q, card.a] as [string, string], fresh, view: 'fresh' as const, status: s.route === 'study' ? 'applied' as const : 'open' as const });
      if (says(t(/esel|merk/, /mnemonic|remember/))) return card.a.includes(card.hook)
        ? { title: t('Eselsbrücke', 'Mnemonic'), text: t('Deine Eselsbrücke steht schon auf der Rückseite.', 'Your mnemonic is already on the back.') }
        : { title: t('Eselsbrücke', 'Mnemonic'), text: t('Klar, hier ist eine für die Rückseite.', 'Sure, here is one for the back.'), edit: edit([card.q, `${card.a}\n${card.hook}`]) };
      if (says(t(/kürz|klar|überarbeit|besser|einfacher/, /short|clear|improve|better|simpl/))) return card.q === card.short[0] || card.short.join() === [card.q, card.a].join()
        ? { title: t('Karte überarbeiten', 'Improve card'), text: t('Diese Karte ist schon kurz und eindeutig. Ich würde nichts ändern.', 'This card is already short and clear. I wouldn’t change anything.') }
        : { title: t('Karte überarbeiten', 'Improve card'), text: `${card.why} [[${card.source}]]`, edit: edit(card.short) };
      if (says(t(/unterlag|folie|stimm|skript|vorlesung/, /file|slide|match|notes|lecture/))) return { title: t('Mit Unterlagen abgleichen', 'Check against your files'), text: t(`Ja, **das passt**. Dieselbe Aussage steht in deinen Unterlagen [[${card.source}]].`, `Yes, **that matches**. Your files say the same thing [[${card.source}]].`) };
      return { title: t('Karte erklären', 'Explain card'), text: t(`${card.explain} Mehr dazu steht in deinen Unterlagen [[${card.source}]].`, `${card.explain} There is more on this in your files [[${card.source}]].`) };
    }
    if (!deck && says(t(/schwach|schwer/, /weak|hard/))) {
      const hard = everything(s).find((x) => x.card.kind === 'learn') ?? everything(s)[0];
      if (says(t(/überarbeit/, /improve/))) return { title: t('Schwere Karten', 'Hard cards'), text: t(`Am schwersten fällt dir gerade eine Karte aus **${hard.deck.name}**. So wäre sie kürzer. [[${hard.card.source}]]`, `The card you find hardest right now is in **${hard.deck.name}**. This would make it shorter. [[${hard.card.source}]]`), edit: { card: hard.card.id, old: [hard.card.q, hard.card.a], fresh: hard.card.short, view: 'fresh', status: 'open' } };
      return { title: t('Schwächen', 'Weak spots'), text: t(`Am häufigsten hängst du in **${hard.deck.name}**, zum Beispiel bei „${hard.card.q}“. Wiederhole diesen Stapel zuerst, er dauert nur zwei Minuten. [[${hard.card.source}]]`, `You get stuck most often in **${hard.deck.name}**, for example on “${hard.card.q}” Review this deck first, it only takes a few minutes. [[${hard.card.source}]]`) };
    }
    if (!deck && says(t(/ordn|ordne/, /organi[sz]e|structure/))) return { title: t('Stapel ordnen', 'Organize decks'), text: t(`Deine ${s.decks.length} Stapel sind klar getrennt. Ich würde nichts verschieben. Wird **${s.decks[0].name}** größer, lohnen sich Kapitel als Unterstapel.`, `Your ${s.decks.length} decks are clearly separated. I wouldn’t move anything. If **${s.decks[0].name}** grows, chapters as subdecks are worth it.`) };
    if (!deck) {
      const exam = s.decks.find((d) => d.exam)!, others = s.decks.filter((d) => d !== exam).map((d) => d.name);
      return { title: t('Lernplan', 'Study plan'), text: t(`Fang jeden Tag mit **${exam.name}** an, dort ist in 12 Tagen Prüfung. Danach wechselst du ab: ${others.join(', ')}. Mehr als zehn Minuten am Tag brauchst du dafür nicht.`, `Start every day with **${exam.name}**, the exam is in 12 days. Then take turns: ${others.join(', ')}. You don’t need more than ten minutes a day for this.`) };
    }
    const known = deck.more.every(([q]) => deck.cards.some((c) => c.q === q));
    if (known) return { title: t('Karten erstellen', 'Create cards'), text: t('Alle wichtigen Punkte aus deinen Unterlagen sind schon in diesem Stapel.', 'All the key points in your files are already in this deck.') };
    if (says(t(/fehl/, /missing/)) && !says(t(/erstell|mach/, /create|make/))) return { title: t('Was fehlt?', 'What’s missing?'), text: t(`In deinen Unterlagen kommen noch **${deck.gap}** vor. Dazu hast du keine Karten. Soll ich welche erstellen? [[${deck.files[0][0]}]]`, `Your files also cover **${deck.gap}**. You have no cards on that yet. Should I create some? [[${deck.files[0][0]}]]`) };
    return { title: t('Karten erstellen', 'Create cards'), text: t(`Ich habe **${deck.files[0][0]}** mit deinem Stapel verglichen. Es fehlen ${deck.gap}.`, `I compared **${deck.files[0][0]}** with your deck. Still missing: ${deck.gap}.`), fresh: { deck: deck.id, status: 'open', rows: deck.more.map(([title, detail]) => ({ title, detail, on: true })) } };
  }

  async function ask(text: string) {
    if (s.running || !text.trim()) return;
    if (!s.agent) s.agent = true;
    const mine = round, { title, ...reply } = answer(text);
    s.draft = ''; s.running = true; s.title ||= title;
    const entry: Entry = { who: 'agent', ...reply, shown: 0, provider: s.provider };
    s.chat.push({ who: 'user', text, files: s.files }, entry); s.files = []; draw();
    try {
      await sleep(900, mine);
      for (let n = 1; n <= words(entry.text).length; n++) { entry.shown = n; talk.innerHTML = conversation(s); talk.scrollTop = talk.scrollHeight; await sleep(calm.matches ? 0 : 45, mine); }
      await sleep(250, mine);
      entry.shown = undefined; s.running = false;
      if (entry.edit?.status === 'applied') { change(entry.edit.card, entry.edit.fresh); s.open = true; s.flash = true; }
      draw(); s.flash = false;
    } catch (error) { if (!(error instanceof Stopped)) throw error; }
  }
  async function dictate() {
    const mine = round, text = cardOf(s) ? t('Erklär mir das mit einem Beispiel', 'Explain this with an example') : aimDeck(s) ? t('Was fehlt in meinen Karten?', 'What’s missing from my cards?') : t('Mach mir einen Lernplan', 'Make me a study plan');
    s.listening = true; s.draft = ''; drawField();
    try {
      await sleep(700, mine);
      for (const word of text.split(' ')) { if (!s.listening) break; s.draft += (s.draft ? ' ' : '') + word; drawField(); await sleep(230, mine); }
    } catch (error) { if (!(error instanceof Stopped)) throw error; }
    s.listening = false; drawField();
  }
  function change(id: string, [q, a]: [string, string]) {
    const card = everything(s).find((x) => x.card.id === id)?.card;
    if (card) Object.assign(card, { q, a });
  }

  // MARK: Aktionen

  function act(action: string, from?: HTMLElement) {
    const [name, a, b] = action.split(':'), entry = s.chat[Number(a)], deck = deckOf(s);
    const actions: Record<string, () => void> = {
      today: () => { s.route = 'today'; },
      deck: () => { s.route = 'deck'; s.deck = a; },
      cards: () => { s.route = 'cards'; s.tab = 'view'; },
      open: () => { s.route = 'cards'; s.picked = a; },
      edit: () => { s.picked = deck.cards[0].id; s.route = 'cards'; s.tab = 'edit'; },
      stats: () => { s.route = 'stats'; },
      compose: () => { if (s.route === 'deck') s.note.deck = s.deck; s.route = 'compose'; },
      tab: () => { s.tab = a as State['tab']; },
      days: () => { s.days = Number(a); }, group: () => { s.group = a as State['group']; }, only: () => { s.only = a; },
      notedeck: () => { s.note.deck = a; },
      add: () => {
        const target = s.decks.find((d) => d.id === s.note.deck)!, q = s.note.q.trim(), answer = s.note.a.trim();
        target.cards.push({ id: `${target.id}-eigen-${Date.now()}`, kind: 'new', q, a: answer, short: [q, answer], why: '', hook: t('Sag die Antwort einmal laut, dann bleibt sie eher hängen.', 'Say the answer out loud once and it sticks better.'), explain: t(`Kurz gesagt: ${answer}.`, `In short: ${answer}.`), source: target.files[0][0] });
        s.note.q = s.note.a = ''; say(t(`Karte in ${target.name} hinzugefügt`, `Card added to ${target.name}`));
      },
      side: () => { s.side = !s.side; },
      pause: () => { s.paused = !s.paused; }, limit: () => { s.limit = Number(a); },
      back1: () => { const card = deck.done?.pop(); if (card) { deck.cards.unshift(card); s.answered = Math.max(0, s.answered - 1); s.open = true; } },
      again: () => { deck.cards = [...deck.cards, ...(deck.done ?? [])]; deck.done = []; s.answered = 0; s.open = false; },
      later: () => { const card = deck.cards.shift(); if (card) (deck.done ??= []).push(card); s.open = false; say(t('Kommt morgen wieder', 'Comes back tomorrow')); },
      remove: () => { deck.cards.shift(); s.open = false; say(t('Karte gelöscht', 'Card deleted')); },
      drop: () => { deck.files.push([a, 'pdf', t('6 Seiten', '6 pages')]); say(t(`${a} abgelegt`, `${a} added`)); },
      'import': () => { if (!s.decks.some((d) => d.id === 'anki')) s.decks.push(structuredClone(t(imported, importedEnglish))); s.route = 'deck'; s.deck = 'anki'; say(t('Anki übernommen, mit Lernstand', 'Anki imported, progress included')); },
      days1: () => { s.examDays = Math.max(2, Math.min(60, s.examDays + Number(a))); },
      theme: () => { root.classList.remove('k-light', 'k-dark'); root.classList.add(`k-${a}`); },
      say: () => { say(a); },
      model: () => { s.provider = a; s.model = b; },
      effort: () => { s.effort = a; },
      scope: () => { s.scope = a; },
      attach: () => { if (!s.files.includes(a)) s.files.push(a); },
      detach: () => { s.files.splice(Number(a), 1); },
      mic: () => { if (s.listening) s.listening = false; else void dictate(); },
      copy: () => { void navigator.clipboard?.writeText(entry.text.replace(/\*\*|\[\[|\]\]/g, '')).catch(() => {}); say(t('Kopiert', 'Copied')); },
      retry: () => { const last = s.chat.findLast((e) => e.who === 'user'); if (last && !s.running) { s.chat.splice(s.chat.lastIndexOf(last)); void ask(last.text); } },
      improve: () => { void ask(t('Überarbeite diese Karte. Sie soll kürzer und klarer werden.', 'Improve this card. Make it shorter and clearer.')); },
      take: () => { entry.edit!.status = 'applied'; change(entry.edit!.card, entry.edit!.fresh); s.flash = true; },
      study: () => { s.route = 'study'; s.deck = a; s.open = false; s.answered = 0; },
      back: () => { s.route = 'today'; s.open = false; },
      reveal: () => { s.open = true; },
      rate: () => {
        const card = deck.cards.shift();
        if (!card) return;
        if (a === '0') deck.cards.push({ ...card, kind: 'learn' }); else { s.answered++; (deck.done ??= []).push(card); }
        s.open = false;
      },
      agent: () => { s.agent = !s.agent; },
      chat: () => {
        // Der laufende Chat wandert in den Verlauf.
        if (s.chat.length) s.chats.unshift({ title: s.title, chat: s.chat });
        const old = a === undefined ? undefined : s.chats.splice(Number(a) + (s.chat.length ? 1 : 0), 1)[0];
        s.chat = old?.chat ?? []; s.title = old?.title ?? '';
      },
      task: () => { void ask(tasks(s)[Number(a)].prompt); },
      send: () => { void ask(s.draft); },
      view: () => { entry.edit!.view = b as 'fresh' | 'old'; },
      undo: () => { if (entry.edit!.status === 'applied') change(entry.edit!.card, entry.edit!.old); entry.edit!.status = 'undone'; },
      pick: () => { const row = entry.fresh!.rows[Number(b)]; row.on = !row.on; },
      apply: () => {
        const fresh = entry.fresh!, target = s.decks.find((d) => d.id === fresh.deck)!;
        fresh.status = 'applied';
        fresh.rows = fresh.rows.filter((r) => r.on);
        for (const [i, row] of fresh.rows.entries()) {
          target.cards.push({ id: `${target.id}-neu-${target.cards.length}-${i}`, kind: 'new', q: row.title, a: row.detail, short: [row.title, row.detail], why: '', hook: t('Sag die Antwort einmal laut, dann bleibt sie eher hängen.', 'Say the answer out loud once and it sticks better.'), explain: t(`Kurz gesagt: ${row.detail}.`, `In short: ${row.detail}.`), source: target.files[0][0] });
        }
      },
      discard: () => { entry.fresh!.status = 'discarded'; },
    };
    if (name === 'pop') return open(a, from!);
    if (name === 'sheet') return ask4({ kind: a as Sheet['kind'] });
    if (name === 'source') { resting = undefined; return ask4({ kind: 'source', text: action.slice(7) }); }
    if (name === 'close') return shut();
    if (name === 'show') {
      // Ein Klick auf den Anbieter wechselt sofort, das Menü bleibt für Modell und Denkaufwand offen.
      shown = a;
      if (s.provider !== a) { s.provider = a; s.model = providers.find((p) => p.id === a)!.models[0]; drawAgent(); }
      place();
      return layer.querySelector<HTMLElement>(`[data-do="show:${a}"]`)?.focus({ preventScroll: true });
    }
    if (['copy', 'say', 'theme'].includes(name)) { actions[name](); return shut(); }
    if (name === 'effort') { actions[name](); drawAgent(); return place(); }
    actions[name]?.();
    if (name === 'days1') { draw(); return ask4({ kind: 'exam' }); }
    menu = ''; sheet = undefined; layer.replaceChildren();
    // Auf dem Handy liegt die Seitenleiste über der Seite.
    if (small() && side.contains(from ?? null) && name !== 'side') s.side = false;
    if (name === 'attach' || name === 'detach' || name === 'mic') { drawField(); return field.focus({ preventScroll: true }); }
    if (!['task', 'send', 'retry', 'improve'].includes(name)) draw();
    s.flash = false;
  }

  // MARK: Von allein

  /** Der erste sichtbare Knopf mit dieser Aktion. Auf dem Handy fehlt zum Beispiel die Seitenleiste. */
  const find = (action: string) => [...win.querySelectorAll<HTMLElement>(`[data-do="${action}"]`)].find((el) => el.offsetParent && !el.closest('[inert]'));
  async function move(el: HTMLElement) {
    const box = el.getBoundingClientRect(), frame = win.getBoundingClientRect(), scale = frame.width / wide();
    const x = (box.left - frame.left + Math.min(box.width * 0.5, 120 * scale)) / scale, y = (box.top - frame.top + box.height * 0.55) / scale;
    pointer.style.transform = `translate(${x}px, ${y}px)`;
    await sleep(750);
  }
  async function press(action: string, after = 700) {
    const el = find(action);
    if (!el) return;
    await move(el);
    pointer.classList.add('k-press'); find(action)?.classList.add('k-hit'); await sleep(140); pointer.classList.remove('k-press');
    acting = true; act(action); acting = false;
    await sleep(after);
  }
  async function type(text: string) {
    await move(field);
    for (const letter of text) { s.draft += letter; drawField(); await sleep(38); }
    await sleep(350); await press('send', 0);
    while (s.running) await sleep(100);
  }
  const panel = async (open: boolean) => { if (s.agent !== open) await press('agent', 600); };
  /** Auf dem Handy verdeckt der Agent die Bewertung. */
  const uncover = async () => { if (small()) await panel(false); };

  const home = () => { pointer.style.transform = `translate(${small() ? 210 : 700}px, ${small() ? 420 : 520}px)`; };
  /** Stellt die Zahlen vom Anfang wieder her. Nur was sich ändert, blendet kurz über. */
  async function renew() {
    const texts = () => [...side.querySelectorAll<HTMLElement>('em'), ...center.querySelectorAll<HTMLElement>('.k-detail, .k-head p, .k-head h3, .k-tr span')];
    const before = texts().map((el) => el.textContent), next = start(); next.side = !small();
    const same = () => { const now = texts(); return now.map((el, i) => el.textContent === before[i]); };
    const old = s; old.deck = 'mikro'; s = next; page = 'today mikro '; draw();
    const changed = same().flatMap((equal, i) => (equal ? [] : [i]));
    s = old; page = 'today mikro '; draw();
    const fade = (from: number, to: number) => { const now = texts(); for (const i of changed) now[i]?.animate({ opacity: [from, to] }, { duration: 280, fill: 'forwards', easing: 'ease' }); };
    fade(1, 0); await sleep(300);
    s = next; page = 'today mikro '; draw(); fade(0, 1); await sleep(300);
  }

  async function play() {
    round++; shut(); s = start(); s.side = !small(); page = ''; auto = true; root.classList.add('k-auto'); toggle.textContent = root.dataset.stop!;
    home(); draw();
    const mine = round;
    try {
      for (;;) {
        await sleep(1600);
        // Lernen
        await press('study:mikro', 1100); await press('reveal', 1300); await press('rate:2', 1100);
        // Die offene Karte kürzen lassen
        await press('reveal', 1500); await panel(true);
        await type(t('Kürzer, passend zur Vorlesung', 'Shorter, matching the lecture')); await sleep(2600);
        await uncover(); await press('rate:2', 1000);
        // Der Agent bezieht sich jetzt auf die nächste Karte
        await press('reveal', 900); await panel(true);
        await type(t('Hast du eine Eselsbrücke?', 'Do you have a mnemonic?')); await sleep(2600);
        await uncover(); await press('rate:3', 900);
        // Anderer Stapel, anderer Bezug
        if (small()) await press('back', 700);
        await press('deck:statistik', 1100); await panel(true); await press('chat', 600);
        await press('task:0', 0); while (s.running) await sleep(100);
        await sleep(1500);
        const last = s.chat.length - 1;
        await press(`pick:${last}:2`, 700); await press(`apply:${last}`, 1200);
        await sleep(1400);
        // Zurück an den Anfang, damit der Ablauf ohne Sprung von vorn beginnt.
        await panel(false); await press('today', 900);
        home(); await sleep(900); await renew();
      }
    } catch (error) { if (!(error instanceof Stopped)) throw error; if (mine === round) stop(); }
  }
  function stop() {
    if (!auto) return;
    round++; auto = false; root.classList.remove('k-auto'); toggle.textContent = root.dataset.play!;
    // Eine halbe Antwort wird fertig, damit man gleich weitermachen kann.
    for (const entry of s.chat) if (entry.shown !== undefined) { entry.shown = undefined; if (entry.edit?.status === 'applied') change(entry.edit.card, entry.edit.fresh); }
    s.running = false; s.listening = false;
  }

  // MARK: Eingaben

  win.addEventListener('pointerdown', (event) => {
    // Wer schon selbst klickt, soll nicht vom Ablauf unterbrochen werden.
    first = false;
    if (event.isTrusted && auto) stop();
    if (menu && !layer.contains(event.target as Node) && !resting?.contains(event.target as Node)) { resting = undefined; shut(); }
  }, true);
  win.addEventListener('keydown', (event) => { if (event.isTrusted && auto && event.key !== 'Tab' && event.key !== 'Shift') { stop(); draw(); } }, true);
  win.addEventListener('click', (event) => {
    const el = (event.target as HTMLElement).closest<HTMLButtonElement>('[data-do]');
    if (el && !el.disabled) act(el.dataset.do!, el);
  });
  win.addEventListener('keydown', (event) => {
    if (event.key === 'Escape' && (menu || sheet)) { event.stopPropagation(); shut(); }
    const items = [...layer.querySelectorAll<HTMLElement>('button:not(:disabled)')], at = items.indexOf(document.activeElement as HTMLElement);
    if ((event.key === 'ArrowDown' || event.key === 'ArrowUp') && items.length && (menu || sheet?.kind === 'search')) { event.preventDefault(); items[(at + (event.key === 'ArrowDown' ? 1 : items.length - (at < 0 ? 0 : 1))) % items.length].focus({ preventScroll: true }); }
    if (event.key === 'Enter' && (event.target as HTMLElement).dataset.input === 'search') items[0]?.click();
  });
  // Getippter Text ändert nur, was nötig ist. Sonst verlöre das Feld den Cursor.
  win.addEventListener('input', (event) => {
    const el = event.target as HTMLInputElement, name = el.dataset.input;
    if (name === 'find') { s.find = el.value; center.querySelector('[data-lines]')!.innerHTML = rows(s); }
    if (name === 'search') layer.querySelector('[data-results]')!.innerHTML = results(s, el.value);
    if (name === 'q' || name === 'a') { const hit = cardOf({ ...s, scope: '' }); if (hit) hit[name] = el.value; center.querySelector('[data-lines]')!.innerHTML = rows(s); }
    if (name?.startsWith('note:')) { s.note[name.slice(5) as 'q' | 'a'] = el.value; center.querySelector<HTMLButtonElement>('[data-ready]')!.disabled = !s.note.q.trim() || !s.note.a.trim(); }
  });
  field.addEventListener('input', () => { s.draft = field.value; drawField(); });
  one('composer').addEventListener('submit', (event) => { event.preventDefault(); void ask(s.draft); });
  toggle.addEventListener('click', () => ((first = false), auto ? (stop(), draw()) : void play()));

  new ResizeObserver(fit).observe(stage);
  // Der Seitenzoom ändert manchmal nur das Fenster, nicht die Bühne.
  addEventListener('resize', fit);
  new IntersectionObserver(([entry]) => {
    visible = entry.isIntersecting;
    if (visible && first) { first = false; if (!calm.matches) void play(); }
  }, { threshold: 0.35 }).observe(stage);
  narrow = small(); s.side = !narrow; fit(); draw();
  requestAnimationFrame(() => requestAnimationFrame(() => root.classList.add('k-ready')));
}
