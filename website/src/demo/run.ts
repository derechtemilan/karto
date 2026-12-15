// Bedient die Demo: Klicks, Antworten des Agenten und der Ablauf, der von allein läuft.
import { agentHead, agentScope, cardOf, conversation, deckOf, main, sendButton, sidebar, start, tasks, words, type Entry, type State } from './views';

class Stopped extends Error {}

export function run(root: HTMLElement) {
  const one = <T extends HTMLElement>(name: string) => root.querySelector<T>(`[data-${name}]`)!;
  const stage = one('stage'), win = one('window'), side = one('side'), center = one('main'), talk = one('talk'), head = one('head'), scope = one('scope'), send = one('sendbox');
  const field = one<HTMLInputElement>('field'), pointer = one('pointer'), toggle = one<HTMLButtonElement>('toggle');
  const calm = matchMedia('(prefers-reduced-motion: reduce)');
  let s: State = start(), auto = false, visible = false, acting = false, page = '';
  /** Wer wartet, merkt an der Nummer, dass inzwischen neu begonnen wurde. */
  let round = 0;

  // MARK: Zeichnen

  const small = () => stage.clientWidth < 720;
  function fit() {
    root.classList.toggle('k-small', small());
    win.style.setProperty('--scale', String(stage.clientWidth / (small() ? 420 : 1240)));
  }

  function draw() {
    // Neu gezeichnete Knöpfe behalten den Fokus.
    const held = win.contains(document.activeElement) ? (document.activeElement as HTMLElement).dataset.do : undefined;
    const now = `${s.route} ${s.deck} ${cardOf(s)?.id ?? ''}`;
    // Nur eine neue Seite blendet ein, nicht jede Änderung auf ihr.
    center.classList.toggle('k-in', now !== page); page = now;
    side.innerHTML = sidebar(s); center.innerHTML = main(s); head.innerHTML = agentHead(s);
    win.classList.toggle('k-open', s.agent);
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
    send.innerHTML = sendButton(s);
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
    const card = cardOf(s), deck = deckOf(s), says = (word: RegExp) => word.test(ask.toLowerCase());
    if (card) {
      const edit = (fresh: [string, string]) => ({ card: card.id, old: [card.q, card.a] as [string, string], fresh, view: 'fresh' as const, undone: false });
      if (says(/esel|merk/)) return card.a.includes(card.hook)
        ? { title: 'Eselsbrücke', text: 'Deine Eselsbrücke steht schon auf der Rückseite.' }
        : { title: 'Eselsbrücke', text: 'Klar, sie steht jetzt auf der Rückseite.', edit: edit([card.q, `${card.a}\n${card.hook}`]) };
      if (says(/kürz|klar|überarbeit|besser|einfacher/)) return card.q === card.short[0] || card.short.join() === [card.q, card.a].join()
        ? { title: 'Karte überarbeiten', text: 'Diese Karte ist schon kurz und eindeutig. Ich würde nichts ändern.' }
        : { title: 'Karte überarbeiten', text: `${card.why} [[${card.source}]]`, edit: edit(card.short) };
      if (says(/unterlag|folie|stimm|skript|vorlesung/)) return { title: 'Mit Unterlagen abgleichen', text: `Ja, **das passt**. Dieselbe Aussage steht in deinen Unterlagen [[${card.source}]].` };
      return { title: 'Karte erklären', text: `${card.explain} Mehr dazu steht in deinen Unterlagen [[${card.source}]].` };
    }
    if (s.route === 'today' || !card && s.route === 'study') {
      const exam = s.decks.find((d) => d.exam)!, others = s.decks.filter((d) => d !== exam).map((d) => d.name);
      return { title: 'Lernplan', text: `Fang jeden Tag mit **${exam.name}** an, dort ist in 12 Tagen Prüfung. Danach wechselst du ab: ${others.join(', ')}. Mehr als zehn Minuten am Tag brauchst du dafür nicht.` };
    }
    const known = deck.more.every(([q]) => deck.cards.some((c) => c.q === q));
    if (known) return { title: 'Karten erstellen', text: 'Alle wichtigen Punkte aus deinen Unterlagen sind schon in diesem Stapel.' };
    if (says(/fehl/) && !says(/erstell|mach/)) return { title: 'Was fehlt?', text: `In deinen Unterlagen kommen noch **${deck.gap}** vor. Dazu hast du keine Karten. Soll ich welche erstellen? [[${deck.files[0][0]}]]` };
    return { title: 'Karten erstellen', text: `Ich habe **${deck.files[0][0]}** mit deinem Stapel verglichen. Es fehlen ${deck.gap}.`, fresh: { deck: deck.id, status: 'open', rows: deck.more.map(([title, detail]) => ({ title, detail, on: true })) } };
  }

  async function ask(text: string) {
    if (s.running || !text.trim()) return;
    const mine = round, { title, ...reply } = answer(text);
    s.draft = ''; s.running = true; s.title ||= title;
    const entry: Entry = { who: 'agent', ...reply, shown: 0 };
    s.chat.push({ who: 'user', text }, entry); draw();
    try {
      await sleep(900, mine);
      for (let n = 1; n <= words(entry.text).length; n++) { entry.shown = n; talk.innerHTML = conversation(s); talk.scrollTop = talk.scrollHeight; await sleep(calm.matches ? 0 : 45, mine); }
      await sleep(250, mine);
      entry.shown = undefined; s.running = false;
      if (entry.edit) { change(entry.edit.card, entry.edit.fresh); s.open = true; s.flash = true; }
      draw(); s.flash = false;
    } catch (error) { if (!(error instanceof Stopped)) throw error; }
  }
  function change(id: string, [q, a]: [string, string]) {
    const card = s.decks.flatMap((d) => d.cards).find((c) => c.id === id);
    if (card) Object.assign(card, { q, a });
  }

  // MARK: Aktionen

  function act(action: string) {
    const [name, a, b] = action.split(':'), entry = s.chat[Number(a)], deck = deckOf(s);
    const actions: Record<string, () => void> = {
      today: () => { s.route = 'today'; },
      deck: () => { s.route = 'deck'; s.deck = a; },
      study: () => { s.route = 'study'; s.deck = a; s.open = false; s.answered = 0; },
      back: () => { s.route = 'today'; s.open = false; },
      reveal: () => { s.open = true; },
      rate: () => {
        const card = deck.cards.shift();
        if (!card) return;
        if (a === '0') deck.cards.push({ ...card, kind: 'learn' }); else s.answered++;
        s.open = false;
      },
      agent: () => { s.agent = !s.agent; },
      chat: () => { s.chat = []; s.title = ''; },
      task: () => { void ask(tasks(s)[Number(a)].prompt); },
      send: () => { void ask(s.draft); },
      view: () => { entry.edit!.view = b as 'fresh' | 'old'; },
      undo: () => { entry.edit!.undone = true; change(entry.edit!.card, entry.edit!.old); },
      pick: () => { const row = entry.fresh!.rows[Number(b)]; row.on = !row.on; },
      apply: () => {
        const fresh = entry.fresh!, target = s.decks.find((d) => d.id === fresh.deck)!;
        fresh.status = 'applied';
        fresh.rows = fresh.rows.filter((r) => r.on);
        for (const [i, row] of fresh.rows.entries()) {
          target.cards.push({ id: `${target.id}-neu-${target.cards.length}-${i}`, kind: 'new', q: row.title, a: row.detail, short: [row.title, row.detail], why: '', hook: 'Sag die Antwort einmal laut, dann bleibt sie eher hängen.', explain: `Kurz gesagt: ${row.detail}.`, source: target.files[0][0] });
        }
      },
      discard: () => { entry.fresh!.status = 'discarded'; },
    };
    actions[name]?.();
    if (name !== 'task' && name !== 'send') draw();
  }

  // MARK: Von allein

  /** Der erste sichtbare Knopf mit dieser Aktion. Auf dem Handy fehlt zum Beispiel die Seitenleiste. */
  const find = (action: string) => [...win.querySelectorAll<HTMLElement>(`[data-do="${action}"]`)].find((el) => el.offsetParent && !el.closest('[inert]'));
  async function move(el: HTMLElement) {
    const box = el.getBoundingClientRect(), frame = win.getBoundingClientRect(), scale = frame.width / win.offsetWidth;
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
    const before = texts().map((el) => el.textContent), next = start();
    const same = () => { const now = texts(); return now.map((el, i) => el.textContent === before[i]); };
    const old = s; s = next; page = `${s.route} ${s.deck} `; draw();
    const changed = same().flatMap((equal, i) => (equal ? [] : [i]));
    s = old; page = `${s.route} ${s.deck} `; draw();
    const fade = (from: number, to: number) => { const now = texts(); for (const i of changed) now[i]?.animate({ opacity: [from, to] }, { duration: 280, fill: 'forwards', easing: 'ease' }); };
    fade(1, 0); await sleep(300);
    s = next; page = `${s.route} ${s.deck} `; draw(); fade(0, 1); await sleep(300);
  }

  async function play() {
    round++; s = start(); page = ''; auto = true; root.classList.add('k-auto'); toggle.textContent = 'Anhalten';
    home(); draw();
    const mine = round;
    try {
      for (;;) {
        await sleep(1600);
        // Lernen
        await press('study:mikro', 1100); await press('reveal', 1300); await press('rate:2', 1100);
        // Die offene Karte kürzen lassen
        await press('reveal', 1500); await panel(true);
        await type('Kürzer, passend zur Vorlesung'); await sleep(2600);
        await uncover(); await press('rate:2', 1000);
        // Der Agent bezieht sich jetzt auf die nächste Karte
        await press('reveal', 900); await panel(true);
        await type('Hast du eine Eselsbrücke?'); await sleep(2600);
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
    round++; auto = false; root.classList.remove('k-auto'); toggle.textContent = 'Demo abspielen';
    // Eine halbe Antwort wird fertig, damit man gleich weitermachen kann.
    for (const entry of s.chat) if (entry.shown !== undefined) { entry.shown = undefined; if (entry.edit) change(entry.edit.card, entry.edit.fresh); }
    s.running = false;
  }

  // MARK: Eingaben

  win.addEventListener('pointerdown', (event) => { if (event.isTrusted && auto) { stop(); } }, true);
  win.addEventListener('keydown', (event) => { if (event.isTrusted && auto && event.key !== 'Tab' && event.key !== 'Shift') { stop(); draw(); } }, true);
  win.addEventListener('click', (event) => {
    const el = (event.target as HTMLElement).closest<HTMLButtonElement>('[data-do]');
    if (el && !el.disabled) act(el.dataset.do!);
  });
  field.addEventListener('input', () => { s.draft = field.value; drawField(); });
  one('composer').addEventListener('submit', (event) => { event.preventDefault(); void ask(s.draft); });
  toggle.addEventListener('click', () => (auto ? (stop(), draw()) : void play()));

  new ResizeObserver(fit).observe(stage);
  let first = true;
  new IntersectionObserver(([entry]) => {
    visible = entry.isIntersecting;
    if (visible && first) { first = false; if (!calm.matches) void play(); }
  }, { threshold: 0.35 }).observe(stage);
  fit(); draw();
  requestAnimationFrame(() => requestAnimationFrame(() => root.classList.add('k-ready')));
}
