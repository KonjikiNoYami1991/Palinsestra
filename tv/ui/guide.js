// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Guida TV a griglia: i canali del gruppo aperto per le ore. Vale col server e
// senza (l'app che fa da sé). La selezione è un canale e un'ora: salendo e
// scendendo si resta alla stessa ora. In cima, i pulsanti per cambiare ora:
// così bastano frecce, OK e Indietro anche coi telecomandi senza tasti colorati.
'use strict';
{
  const MINUTE = 60000, HOUR = 60 * MINUTE, SPAN = 150 * MINUTE, ROWS = 7, BLOCK = 6 * HOUR;
  const half = (t) => Math.floor(t / (30 * MINUTE)) * 30 * MINUTE;
  const buttons = [
    ['Adesso', () => Date.now()],
    ['Stasera', () => { const d = new Date(); d.setHours(21, 0, 0, 0); return Math.max(d.getTime(), Date.now()); }],
    ['− 1 giorno', () => cursor - 24 * HOUR],
    ['+ 1 giorno', () => cursor + 24 * HOUR],
  ];
  let row = 0, cursor = 0, start = 0, button = -1, from = 'browse', timer;
  // Pezzi di sei ore: chiave «canale@pezzo» → { at, list }.
  let blocks = new Map();
  let origin = null;   // { sources, loading }: da dove viene la guida
  const keyOf = (c, b) => c.id + '@' + b;

  const canDo = () => !!extra && extra.active();
  /// Quanto indietro e avanti ha senso andare: senza server la TV tiene in
  /// memoria solo le ore vicine.
  const limit = (t) => Math.max(Date.now() - (canDo() ? 7 * 24 : 4) * HOUR, Math.min(Date.now() + (canDo() ? 14 * 24 : 36) * HOUR, t));

  function listOf(c) {
    const found = new Map();
    for (let b = Math.floor(start / BLOCK) - 1; b <= Math.floor((start + SPAN) / BLOCK) + 1; b++) {
      for (const p of (blocks.get(keyOf(c, b)) || { list: [] }).list) found.set(p.start, p);
    }
    const list = [...found.values()].sort((a, b) => a.from - b.from);
    // Chi non dice quando finisce arriva fino al programma dopo.
    list.forEach((p, i) => {
      const next = list[i + 1] ? list[i + 1].from : Infinity;
      p.to = Math.min(p.stop ? Date.parse(p.stop) : p.from + HOUR, next);
    });
    return list.filter((p) => p.to > p.from);
  }
  const programmeAt = (c, t) => (c ? listOf(c).find((p) => p.from <= t && p.to > t) : undefined);

  function load() {
    clearTimeout(timer);
    timer = setTimeout(async () => {
      const first = Math.floor(start / BLOCK), last = Math.floor((start + SPAN) / BLOCK), now = Date.now();
      const top = topRow(), near = shown.slice(Math.max(0, top - 2), top + ROWS + ROWS);
      for (let b = first; b <= last; b++) {
        const missing = near.filter((c) => { const x = blocks.get(keyOf(c, b)); return !x || now - x.at > 10 * MINUTE; });
        if (!missing.length) continue;
        if (blocks.size > 4000) blocks = new Map();
        // Segnati subito, per non chiederli due volte; se va male si riprova.
        for (const c of missing) blocks.set(keyOf(c, b), { at: now, list: (blocks.get(keyOf(c, b)) || { list: [] }).list });
        try {
          const found = await get('guide?ids=' + missing.map((c) => c.id).join(',') + '&from=' + new Date(b * BLOCK).toISOString() + '&to=' + new Date((b + 1) * BLOCK).toISOString());
          for (const c of missing) {
            const list = (found[c.id] || []).map((p) => Object.assign(p, { from: Date.parse(p.start) }));
            // Appena avviata la TV sta ancora leggendo la guida.
            blocks.set(keyOf(c, b), { at: list.length ? now : now - 9.5 * MINUTE, list });
          }
          draw();
        } catch (e) {
          for (const c of missing) blocks.delete(keyOf(c, b));
          return;
        }
      }
    }, 200);
  }

  /// Una griglia vuota dice perché, e che cosa fare.
  function drawNone() {
    const top = topRow(), near = shown.slice(top, top + ROWS);
    const empty = near.length > 0 && !!origin && near.every((c) => blocks.has(keyOf(c, Math.floor(start / BLOCK))) && !listOf(c).length);
    $('guide-none').hidden = !empty;
    if (!empty) return;
    const where = host
      ? 'Da «Liste e impostazioni» (in fondo ai gruppi) apri dal telefono la pagina per gestire le liste, modifica la lista e scrivi il «Link della guida XMLTV».'
      : 'Nella pagina di amministrazione del server, in «Guide EPG», aggiungi un indirizzo XMLTV.';
    $('guide-none').textContent = origin.loading
      ? 'Sto caricando la guida TV…\nLa prima volta può volerci qualche minuto.'
      : !origin.sources
        ? 'Queste liste non hanno una guida TV.\n' + where
        : 'La guida non ha programmi per questi canali a quest\'ora.\nProva un\'altra ora o altri canali. Se manca sempre, puoi indicare un\'altra guida. ' + where;
  }

  /// Finché la guida si sta caricando si torna a guardare.
  let asking;
  async function askOrigin() {
    clearTimeout(asking);
    try {
      const was = origin && origin.loading;
      origin = await get('guide-state');
      if (was && !origin.loading) blocks = new Map();
    } catch (e) { origin = origin || { sources: 1, loading: false }; }
    if (view !== 'guide') return;
    draw();
    if (origin.loading) asking = setTimeout(askOrigin, 5000);
  }

  const topRow = () => Math.max(0, Math.min(row - Math.floor(ROWS / 2), shown.length - ROWS));

  function draw() {
    if (view !== 'guide') return;
    row = Math.max(0, Math.min(shown.length - 1, row));
    const place = (e, a, b) => {
      e.style.left = (Math.max(a, start) - start) / SPAN * 100 + '%';
      e.style.width = (Math.min(b, start + SPAN) - Math.max(a, start)) / SPAN * 100 + '%';
    };
    $('guide-title').textContent = 'Guida TV · ' + groups[group].name;
    $('guide-day').textContent = new Date(cursor).toLocaleDateString('it-IT', { weekday: 'long', day: 'numeric', month: 'long' });
    $('guide-buttons').replaceChildren(...buttons.map(([name], i) => {
      const e = element('button', i === button ? 'selected' : '', name);
      e.type = 'button';
      e.tabIndex = -1;
      e.dataset.button = i;
      return e;
    }));
    $('guide-hours').replaceChildren(...[0, 1, 2, 3, 4].map((i) => {
      const e = element('span', '', hour(start + i * 30 * MINUTE));
      place(e, start + i * 30 * MINUTE, start + (i + 1) * 30 * MINUTE);
      return e;
    }));
    const logos = new Map([...$('guide-rows').children].map((e) => [e.dataset.key, e.querySelector('.head')]));
    const now = Date.now(), top = topRow();
    $('guide-rows').replaceChildren(...shown.slice(top, top + ROWS).map((c, i) => {
      const r = top + i, e = element('div', 'line' + (r === row ? ' current' : ''));
      e.dataset.key = c.id;
      e.dataset.row = r;
      let head = logos.get(c.id);
      if (!head) {
        head = element('div', 'head');
        const logo = element('img');
        logo.alt = '';
        logo.onerror = () => { logo.style.visibility = 'hidden'; };
        if (c.logo) logo.src = c.logo; else logo.style.visibility = 'hidden';
        head.append(element('span', 'number'), logo, element('span', 'name', c.name));
      }
      head.querySelector('.number').textContent = numberOf(c);
      const line = element('div', 'cells'), list = listOf(c).filter((p) => p.to > start && p.from < start + SPAN);
      const chosen = r === row && button < 0;
      const cell = (p, a, b) => {
        const x = element('div', 'cell' + (p ? '' : ' none') + (p && p.to <= now ? ' over' : '') + (p && p.from <= now && p.to > now ? ' live' : '') + (chosen && a <= cursor && b > cursor ? ' selected' : ''), p ? p.title || '(senza titolo)' : '');
        place(x, a, b);
        x.dataset.at = Math.max(a, start);
        line.append(x);
      };
      let t = start;
      for (const p of list) {
        if (p.from > t) cell(null, t, p.from);
        cell(p, p.from, p.to);
        t = p.to;
      }
      if (t < start + SPAN) cell(null, t, start + SPAN);
      e.append(head, line);
      return e;
    }));
    drawNone();
    $('guide-now').hidden = now < start || now > start + SPAN;
    $('guide-now').style.setProperty('--at', (now - start) / SPAN);
    const c = shown[row], p = programmeAt(c, cursor);
    $('guide-name').textContent = p ? p.title || '(senza titolo)' : c ? 'Nessuna informazione' : 'Nessun canale in questo gruppo';
    $('guide-facts').textContent = c ? c.name + ' · ' + (p ? hour(p.from) + '–' + hour(p.to) : hour(cursor)) : '';
    $('guide-text').textContent = (p && p.description) || '';
    $('guide-hints').textContent = button >= 0
      ? '← → scegli · OK conferma · ↓ torna ai canali · Indietro chiude'
      : '← → programma · OK ' + (canDo() ? 'che cosa farne' : 'guarda o dettagli') + ' · CH+ CH− pagina · numeri vai al canale · ↑ in cima per cambiare giorno · Indietro chiude';
    load();
  }

  /// Porta la selezione all'ora [t], spostando le ore visibili se serve.
  function goTo(t) {
    cursor = limit(t);
    if (cursor < start || cursor >= start + SPAN) start = half(cursor);
    draw();
  }

  function sideways(step) {
    const p = programmeAt(shown[row], cursor);
    if (step > 0) { goTo(p ? p.to : half(cursor) + 30 * MINUTE); return; }
    const before = (p ? Math.min(p.from, cursor) : half(cursor)) - 1;
    const q = programmeAt(shown[row], before);
    // Un programma lungo cominciato prima delle ore visibili: ci si ferma lì.
    goTo(q ? Math.max(q.from, before - SPAN) : half(before));
  }

  function openCell() {
    const c = shown[row], p = programmeAt(c, cursor);
    if (!c) return;
    const watch = () => { selected = row; play(c); };
    if (!p) { watch(); return; }
    if (canDo()) { openProgramme(c, Object.assign({}, p, { stop: new Date(p.to).toISOString() }), draw); return; }
    if (p.from <= Date.now() && p.to > Date.now()) { watch(); return; }
    choose(p.title || '(senza titolo)', c.name + ' · ' + moment(p.start) + '–' + hour(p.to) + (p.description ? '\n' + p.description : ''), [['Guarda il canale adesso', watch], ['Chiudi', null]]);
  }

  function guideKey(key) {
    if (button >= 0 && ['left', 'right', 'ok', 'up', 'down'].includes(key)) {
      if (key === 'left') button = Math.max(0, button - 1);
      else if (key === 'right') button = Math.min(buttons.length - 1, button + 1);
      else if (key === 'down') button = -1;
      else if (key === 'ok') { goTo(buttons[button][1]()); return true; }
      draw();
      return true;
    }
    switch (key) {
      case 'up': if (row > 0) row--; else button = 0; break;
      case 'down': row++; break;
      case 'pageUp': row -= ROWS; break;
      case 'pageDown': row += ROWS; button = -1; break;
      case 'left': sideways(-1); return true;
      case 'right': sideways(1); return true;
      case 'rewind': goTo(cursor - 3 * HOUR); return true;
      case 'forward': goTo(cursor + 3 * HOUR); return true;
      case 'ok': openCell(); return true;
      case 'back': case 'green': guide.close(); return true;
      case 'stop': case 'play': case 'pause': case 'toggle': return true;
      default: return !!extra && extra.key(key);
    }
    draw();
    return true;
  }

  guide = {
    /// Apre la griglia sul canale scelto (o su quello che si guarda).
    open() {
      if (view === 'watch' && playing && playing.item) return;
      if (view !== 'guide') from = view;
      const here = view === 'watch' ? shown.findIndex((c) => c.id === playing.id) : column === 'channels' ? selected : 0;
      row = Math.max(0, here);
      button = -1;
      cursor = Date.now();
      start = half(cursor);
      show('guide');
      askOrigin();
    },
    close() {
      if (from === 'watch' && playing) { show('watch'); return; }
      selected = Math.max(0, row);
      column = 'channels';
      show('browse');
    },
    key: guideKey,
    draw,
    channel: () => shown[row],
    /// Numero scritto col telecomando: la selezione va su quel canale.
    select(c) { row = Math.max(0, shown.indexOf(c)); button = -1; draw(); },
  };

  $('guide-buttons').addEventListener('click', (e) => { const i = e.target.dataset.button; if (i !== undefined) { button = Number(i); guideKey('ok'); } });
  $('guide-rows').addEventListener('click', (e) => {
    const line = e.target.closest('.line'), cell = e.target.closest('.cell');
    if (!line) return;
    row = Number(line.dataset.row);
    button = -1;
    if (cell) cursor = Number(cell.dataset.at);
    draw();
    if (cell) openCell();
  });
  $('guide-rows').addEventListener('wheel', (e) => { row += e.deltaY > 0 ? 3 : -3; draw(); }, { passive: true });
}
