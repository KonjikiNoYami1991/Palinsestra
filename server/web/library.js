// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Everything that is not live: grid guide, programme pages, catch-up, recordings, films and series,
// search. It uses the building blocks of app.js.
'use strict';
const library = (() => {
  const MINUTE = 60000, HOUR = 60 * MINUTE, DAY = 24 * HOUR;
  const section = (title, ...inside) => make('section', null, make('h2', null, title), ...inside);
  const midnight = (t) => new Date(t).setHours(0, 0, 0, 0);

  // ------------------------------------------------ programmes and catch-up

  const isLive = (p) => Date.parse(p.start) <= Date.now() && Date.parse(p.stop) > Date.now();
  const canReplay = (c, p) => c.replayDays && Date.parse(p.start) < Date.now() && Date.parse(p.start) > Date.now() - c.replayDays * DAY;
  const span = (p) => day(p.start) + ' ' + hour(p.start) + (p.stop ? '–' + hour(p.stop) : '');

  function replay(c, p) {
    const start = Math.floor(Date.parse(p.start) / 1000), end = Math.floor(Date.parse(p.stop) / 1000);
    playItem({
      id: 'replay-' + c.id + '-' + start, stream: 'replay-' + c.id, name: p.title || c.name, about: 'Da rivedere · ' + c.name + ' · ' + span(p), text: p.description, total: end - start,
      // To seek, the archive is reopened further on: it works with every provider.
      shift: true,
      url: (at) => 'replay/' + c.id + '?token=' + encodeURIComponent(me.token) + '&start=' + (start + Math.floor(at)) + '&end=' + end,
      request: (at) => ({ kind: 'replay', id: c.id, start: start + Math.floor(at), end }),
    });
  }

  let recordings = [];
  const loadRecordings = async () => { recordings = features.recordings ? await read('tv/recordings', true) : []; };
  const recordingOf = (c, p) => recordings.find((r) => r.channelId === c.id && (r.state === 'scheduled' || r.state === 'recording')
    && Date.parse(r.start) < Date.parse(p.stop) && Date.parse(r.stop) > Date.parse(p.start) + MINUTE);

  const record = (body, done) => attempt(async () => {
    await api('POST', 'v1/recordings', body, true);
    await loadRecordings();
    say(body.start && Date.parse(body.start) > Date.now() ? 'Registrazione in programma.' : 'Sto registrando.');
    if (done) done();
  });

  /// Records now, for as long as you like.
  function recordCard(c, p) {
    const minutes = make('input', { type: 'number', id: 'rec-minutes', min: '1', max: '1440', value: '60' });
    const go = (stop, title) => record({ channel: c.id, title, stop: new Date(stop).toISOString() }, closeCard);
    openCard('Registra ' + c.name,
      p && make('p', null, 'In onda: ' + p.title + ', fino alle ' + hour(p.stop) + '.'),
      p && make('div', { class: 'actions' }, button('Fino alla fine del programma', () => go(p.stop, p.title), 'main'), button('Tutte le puntate', () => always(c, p.title))),
      make('label', { for: 'rec-minutes' }, 'Oppure per quanti minuti'), minutes,
      make('div', { class: 'actions' }, button('Registra adesso', () => { if (minutes.reportValidity()) go(Date.now() + minutes.value * MINUTE); }, p ? 'plain' : 'main')));
  }
  const always = (c, title) => attempt(async () => {
    await api('POST', 'v1/rules', { text: title, match: 'exact', channelId: c.id }, true);
    await loadRecordings();
    closeCard();
    say('Registro tutte le nuove puntate di «' + title + '» su ' + c.name + '.');
  });

  function programmeCard(c, p) {
    const live = isLive(p), over = Date.parse(p.stop) <= Date.now(), r = recordingOf(c, p), key = reminderKey(c, p), reminder = (shared.state.reminders || {})[key];
    const again = () => programmeCard(c, p);
    openCard(p.title || '(senza titolo)', make('p', { class: 'note' }, c.name + ' · ' + span(p)), make('p', null, p.description || ''), make('div', { class: 'actions' },
      live && button([icon('play'), 'Guarda'], () => { closeCard(); location.hash = '#/canali'; play(c); }, 'main'),
      canReplay(c, p) && button([icon('back'), live ? 'Dall\'inizio' : 'Rivedi'], () => replay(c, p), live ? 'plain' : 'main'),
      !over && features.record && (r ? button([icon('stop'), r.state === 'recording' ? 'Ferma la registrazione' : 'Annulla la registrazione'], () => endRecording(r, again))
        : button([icon('rec'), 'Registra'], () => record({ channel: c.id, title: p.title, start: live ? undefined : p.start, stop: p.stop }, again))),
      !over && features.record && button('Tutte le puntate', () => always(c, p.title)),
      !over && !live && button(reminder ? 'Togli il promemoria' : 'Ricordamelo', () => attempt(async () => {
        await changeShared((s) => { if (reminder) delete s.reminders[key]; else s.reminders[key] = { channel: c.id, channelName: c.name, title: p.title, start: new Date(p.start).toISOString(), stop: new Date(p.stop).toISOString() }; });
        say(reminder ? 'Promemoria tolto.' : 'Te lo ricordo due minuti prima, se Palinsestra è aperta.');
        again();
      })),
      over && !canReplay(c, p) && make('p', { class: 'note' }, 'È già finito, e questo canale non ha un archivio per rivederlo.')));
  }

  /// A channel's programmes, from yesterday to three days ahead.
  function channelCard(c) {
    const box = make('div', { class: 'items' }, make('p', { class: 'note' }, 'Carico la guida…'));
    openCard('Programmi di ' + c.name, box);
    attempt(async () => {
      const from = new Date(Date.now() - (c.replayDays || 0) * DAY - HOUR), to = new Date(Date.now() + 3 * DAY);
      const [list] = await Promise.all([read('v1/channels/' + c.id + '/guide?from=' + from.toISOString() + '&to=' + to.toISOString()), loadRecordings().catch(() => {})]);
      const all = list.filter((p) => p.stop && (Date.parse(p.stop) > Date.now() || canReplay(c, p)));
      box.replaceChildren(...(all.length ? all.map((p) => make('button', { type: 'button', class: 'episode', onclick: () => programmeCard(c, p) }, make('span', null, make('small', null, span(p) + ' '), make('b', null, p.title)), make('small', null, isLive(p) ? 'In onda' : recordingOf(c, p) ? 'Si registra' : Date.parse(p.stop) < Date.now() ? 'Da rivedere' : '')))
        : [make('p', { class: 'note' }, 'Nessuna guida per questo canale.')]));
      const live = [...box.children][all.findIndex(isLive)];
      if (live) live.scrollIntoView({ block: 'center' });
    });
  }

  // ------------------------------------------------------------ grid guide

  const LINE = 66, TOP = 34;
  let gridDay = 0, gridGroup = null, gridList = [], blocks = new Map(), gridTimer;
  const scale = () => (innerWidth < 760 ? 3 : 4.4);          // pixels per minute
  const side = () => (innerWidth < 760 ? 104 : 190);

  function guide() {
    if (!gridDay || gridDay < midnight(Date.now()) - 7 * DAY) gridDay = midnight(Date.now());
    gridGroup = groups.some((g) => g.key === gridGroup) ? gridGroup : group;
    $('guide-group').replaceChildren(...groups.map((g) => new Option(g.name, g.key, false, g.key === gridGroup)));
    gridList = (groups.find((g) => g.key === gridGroup) || { list: [] }).list.filter((c) => !c.blocked);
    const today = midnight(Date.now()), dayAt = (n) => { const d = new Date(today); d.setDate(d.getDate() + n); return d.getTime(); };
    const pill = (name, on, act) => make('button', { type: 'button', 'aria-pressed': String(on), onclick: act }, name);
    $('guide-days').replaceChildren(pill('Adesso', false, () => { gridDay = today; guide(); toTime(Date.now()); }), pill('Stasera', false, () => { gridDay = today; guide(); toTime(new Date().setHours(21, 0, 0, 0)); }),
      ...[-1, 0, 1, 2, 3, 4, 5, 6].map((n) => pill(day(dayAt(n)), gridDay === dayAt(n), () => { gridDay = dayAt(n); guide(); })));
    $('grid-in').style.width = side() + 1440 * scale() + 'px';
    $('grid-in').style.height = TOP + gridList.length * LINE + 'px';
    $('grid-hours').replaceChildren(...Array.from({ length: 48 }, (_, i) => { const e = make('span', null, String(Math.floor(i / 2)).padStart(2, '0') + (i % 2 ? ':30' : ':00')); e.style.left = side() + i * 30 * scale() + 'px'; return e; }));
    for (const e of $('grid-in').querySelectorAll('.grid-row, #grid-now, .empty')) e.remove();
    if (gridDay === today) { const e = make('div', { id: 'grid-now' }); e.style.left = side() + (Date.now() - gridDay) / MINUTE * scale() + 'px'; $('grid-in').append(e); if (!$('grid').dataset.moved) toTime(Date.now()); }
    $('grid').dataset.moved = '1';
    if (!gridList.length) $('grid-in').append(make('p', { class: 'empty' }, 'Nessun canale in questo gruppo.'));
    loadRecordings().catch(() => {});
    drawGrid();
  }
  const toTime = (t) => { $('grid').scrollLeft = Math.max(0, ((t - gridDay) / MINUTE - 30) * scale()); };
  $('guide-group').onchange = (e) => { gridGroup = e.target.value; $('grid').scrollTop = 0; guide(); };

  function drawGrid() {
    const box = $('grid'), first = Math.max(0, Math.floor(box.scrollTop / LINE) - 2), last = Math.min(gridList.length, first + Math.ceil(box.clientHeight / LINE) + 5);
    const old = new Map([...$('grid-in').querySelectorAll('.grid-row')].map((e) => [e.dataset.id, e])), missing = [];
    for (let i = first; i < last; i++) {
      const c = gridList[i], key = c.id + '@' + gridDay, list = blocks.get(key), state = list ? 'ok' : 'wait';
      let e = old.get(c.id);
      old.delete(c.id);
      if (!list) missing.push(c);
      if (e && e.dataset.state === state) continue;
      if (e) e.remove();
      e = make('div', { class: 'grid-row', 'data-id': c.id, 'data-state': state }, make('button', { type: 'button', class: 'channel', onclick: () => channelCard(c) }, logo(c), make('span', null, c.name), drmMark(c)));
      e.style.top = TOP + i * LINE + 'px';
      e.style.width = side() + 1440 * scale() + 'px';
      for (const p of list || []) {
        const a = Math.max(Date.parse(p.start), gridDay), b = Math.min(Date.parse(p.stop), gridDay + DAY);
        if (!(b > a)) continue;
        const x = make('button', { type: 'button', title: p.title, class: isLive(p) ? 'on' : Date.parse(p.stop) < Date.now() ? 'past' : null, onclick: () => programmeCard(c, p) }, make('b', null, p.title), make('small', null, hour(p.start) + (canReplay(c, p) && !isLive(p) ? ' · da rivedere' : '')));
        x.style.left = side() + (a - gridDay) / MINUTE * scale() + 1 + 'px';
        x.style.width = (b - a) / MINUTE * scale() - 2 + 'px';
        e.append(x);
      }
      $('grid-in').append(e);
    }
    for (const e of old.values()) e.remove();
    clearTimeout(gridTimer);
    if (missing.length) {
      const at = gridDay;
      gridTimer = setTimeout(() => attempt(async () => {
        const found = await read('tv/guide?ids=' + missing.slice(0, 50).map((c) => c.id).join(',') + '&from=' + new Date(at).toISOString() + '&to=' + new Date(at + DAY).toISOString());
        if (blocks.size > 3000) blocks = new Map();
        for (const c of missing) {
          const list = (found[c.id] || []).filter((p) => p.start);
          list.forEach((p, i) => { p.stop ||= list[i + 1] ? list[i + 1].start : new Date(Date.parse(p.start) + HOUR).toISOString(); });
          blocks.set(c.id + '@' + at, list);
        }
        if (document.body.dataset.view === 'guide' && at === gridDay) drawGrid();
      }), 150);
    }
  }
  let frame = 0;
  $('grid').onscroll = () => { frame ||= requestAnimationFrame(() => { frame = 0; drawGrid(); }); };
  // The guide is updated on the server: every now and then it is read again.
  setInterval(() => { blocks = new Map(); if (me && document.body.dataset.view === 'guide' && !document.hidden) guide(); }, 15 * MINUTE);

  // ------------------------------------------------------------ recordings

  const endRecording = (r, done) => attempt(async () => {
    if (r.state === 'recording') await api('POST', 'v1/recordings/' + r.id + '/stop', undefined, true);
    else await api('DELETE', 'v1/recordings/' + r.id, undefined, true);
    await loadRecordings();
    say(r.state === 'recording' ? 'Registrazione fermata: la trovi tra quelle fatte.' : 'Registrazione annullata.');
    if (done) done();
  });
  function removeRecording(r, done) {
    openCard('Eliminare «' + r.title + '»?', make('p', null, 'Il file sparisce dal server, per tutti.'), make('div', { class: 'actions' }, button('Elimina', () => attempt(async () => { await api('DELETE', 'v1/recordings/' + r.id, undefined, true); closeCard(); done(); }), 'main'), button('Annulla', closeCard)));
  }
  const playRecording = (r) => playItem({
    id: 'recording-' + r.id, name: r.title, about: 'Registrazione · ' + r.channel + ' · ' + span(r), kind: 'file', format: r.mp4 || /\.mp4$/.test(r.file || '') ? 'mp4' : 'ts',
    url: () => 'recordings/' + r.id + '?token=' + encodeURIComponent(me.token), request: () => ({ kind: 'recording', id: r.id }),
  });

  let pageTimer;
  async function recordingsPage() {
    clearTimeout(pageTimer);
    const again = () => { if (location.hash === '#/registrazioni') return recordingsPage(); return undefined; };
    let rules = [];
    await Promise.all([loadRecordings(), features.record ? read('v1/rules', true).then((r) => { rules = r; }) : null]);
    if (location.hash !== '#/registrazioni') return;
    const by = (state) => recordings.filter((r) => r.state === state), newest = (a, b) => (a.start < b.start ? 1 : -1);
    const row = (r, ...actions) => make('div', { class: 'item' }, make('div', null, make('b', null, r.state === 'recording' && make('span', { class: 'dot' }), r.title), make('small', null, [r.channel, span(r), r.bytes ? size(r.bytes) : '', r.paused ? 'in pausa' : ''].filter(Boolean).join(' · ')), r.error && make('small', { class: 'bad' }, ' ' + r.error)), make('div', { class: 'actions' }, actions));
    const lists = [
      ['In corso', by('recording').map((r) => row(r, features.record && button('Ferma', () => endRecording(r, again))))],
      ['In programma', by('scheduled').sort((a, b) => -newest(a, b)).map((r) => row(r, features.record && button('Annulla', () => endRecording(r, again))))],
      ['Fatte', [...by('done'), ...by('failed')].sort(newest).map((r) => row(r, r.url && button([icon('play'), 'Guarda'], () => playRecording(r), 'main'), r.url && make('a', { class: 'plain', href: 'recordings/' + r.id + '?token=' + encodeURIComponent(me.token), download: r.title }, 'Scarica'), features.record && button('Elimina', () => removeRecording(r, again))))],
      ['Automatiche', rules.map((r) => make('div', { class: 'item' }, make('div', null, make('b', null, r.label || r.text), make('small', null, (r.channel || 'Tutti i canali') + ' · ' + (r.enabled ? r.planned + ' in programma' : 'spenta'))), make('div', { class: 'actions' },
        button(r.enabled ? 'Spegni' : 'Accendi', () => attempt(async () => { await api('PUT', 'v1/rules/' + r.id, { ...r, enabled: !r.enabled }, true); await again(); })), button('Elimina', () => attempt(async () => { await api('DELETE', 'v1/rules/' + r.id, undefined, true); await again(); })))))],
    ].filter(([, rows]) => rows.length);
    $('page').replaceChildren(make('div', { class: 'stack' }, make('h1', null, 'Registrazioni'), lists.map(([name, rows]) => section(name, make('div', { class: 'items' }, rows))),
      !lists.length && make('p', { class: 'note' }, features.record ? 'Ancora niente. Per registrare apri un programma dalla guida, o premi «Registra» sotto a un canale.' : 'Ancora niente da vedere.')));
    pageTimer = setTimeout(() => { if (!document.hidden && !$('card').open && !$('page').contains(document.activeElement)) again(); else pageTimer = setTimeout(again, 10000); }, 10000);
  }

  // ----------------------------------------------------- films and series

  // Films begun, watched and "My list": shared among the devices.
  const seen = { entries: new Map(), list: new Map() };
  const keyOf = (x) => x.kind + '/' + x.id;
  const takeSeen = (data) => { for (const part of ['entries', 'list']) seen[part] = new Map(data[part].filter((x) => !x.removed).map((x) => [keyOf(x), x])); };
  const loadSeen = async () => takeSeen(await read('viewing'));
  function remember(items, part = 'entries') {
    const all = items.map(({ later, ...x }) => ({ ...x, at: new Date(Date.now() + (later || 0)).toISOString() }));
    for (const x of all) if (x.removed) seen[part].delete(keyOf(x)); else seen[part].set(keyOf(x), x);
    return api('POST', 'viewing', { [part]: all }).then(takeSeen).catch(() => {});
  }
  let savedAt = 0;
  /// Remembers where you got to.
  function save(force) {
    const { item } = player, at = player.position(), total = player.length();
    if (!item || !item.entry || !total || at < 10 || !player.state.started || (!force && Date.now() - savedAt < 15000)) return;
    savedAt = Date.now();
    if (at < total * 0.95) remember([{ ...item.entry, watched: false, position: Math.floor(at), duration: Math.floor(total) }]);
    else done(item, total);
  }
  function done(item, total) {
    if (item.finished) return;
    item.finished = true;
    remember([{ ...item.entry, position: 0, watched: true, ...(total ? { duration: Math.floor(total) } : {}) }, ...(item.next && !(seen.entries.get(keyOf(item.next)) || {}).watched ? [{ ...item.next, position: 0, later: 1 }] : [])]);
  }
  function ended() {
    const { item } = player;
    if (item && item.entry) done(item, player.length());
    notice('Finito.', '', [...(item && item.after ? [['Puntata successiva', item.after]] : []), ['Rivedi', () => player.open({ ...item, at: 0 })], ['Chiudi', stop]]);
  }

  const facts = (t) => [t.year, t.genre || t.category, t.duration ? Math.round(t.duration / 60) + ' min' : '', t.rating ? 'voto ' + String(t.rating).replace('.', ',') : ''].filter(Boolean).join(' · ');
  function cover(t) {
    const e = make('span', { class: 'cover' }, t.name);
    if (t.poster) { const i = new Image(); i.alt = ''; i.loading = 'lazy'; i.onerror = () => i.remove(); i.src = t.poster; e.append(i); }
    return e;
  }
  function poster(kind, t) {
    const s = kind === 'movie' && seen.entries.get('movie/' + t.id);
    return make('button', { type: 'button', class: 'poster', onclick: () => titleCard(kind, t) }, cover(t), s && !s.watched && s.duration ? make('span', { class: 'progress' }, Object.assign(make('span'), { style: 'width:' + s.position / s.duration * 100 + '%' })) : null, make('b', null, t.name), make('small', null, t.note || [s && s.watched && 'visto', t.year, t.rating && 'voto ' + String(t.rating).replace('.', ',')].filter(Boolean).join(' · ')));
  }
  const ofEntry = (x) => (x.seriesId === undefined ? { ...x, name: x.title } : { kind: 'series', id: x.seriesId, name: x.seriesName, poster: x.poster, category: x.category, note: 'S' + x.season + ' E' + x.number });

  async function catalogue(kind, here) {
    const still = () => location.hash === here;
    const [categories] = await Promise.all([read('tv/films/' + kind + '/categories'), loadSeen()]);
    if (!still()) return;
    const once = new Set(), newest = (a, b) => (a.at < b.at ? 1 : -1);
    const started = [...seen.entries.values()].filter((x) => x.kind === kind && !x.watched).sort(newest).filter((x) => kind === 'movie' || (!once.has(x.seriesId) && once.add(x.seriesId))).map(ofEntry);
    const saved = [...seen.list.values()].filter((x) => x.kind === kind).sort(newest).map((x) => ({ ...x, name: x.title }));
    const category = make('select', { 'aria-label': 'Categoria' }, new Option('Tutte le categorie', ''), ...categories.map((c) => new Option(c.name + ' (' + c.count + ')', c.id)));
    const sort = make('select', { 'aria-label': 'Ordine' }, new Option('Aggiunti di recente', 'added'), new Option('Ordine del fornitore', 'server'), new Option('Dalla A alla Z', 'name'));
    const text = make('input', { type: 'search', placeholder: 'Cerca un titolo', 'aria-label': 'Cerca un titolo' });
    const grid = make('div', { class: 'posters' }), count = make('p', { class: 'note', role: 'status' }), more = button('Mostra altri', () => load(false));
    let offset = 0, turn = 0;
    const load = (fresh) => attempt(async () => {
      const mine = fresh ? ++turn : turn;
      if (fresh) offset = 0;
      more.disabled = true;
      const q = new URLSearchParams({ offset, limit: 60, sort: sort.value, ...(category.value ? { category: category.value } : {}), ...(text.value.trim() ? { q: text.value.trim() } : {}) });
      const d = await read('tv/films/' + kind + '?' + q).finally(() => { more.disabled = false; });
      if (mine !== turn) return;
      if (fresh) grid.replaceChildren();
      grid.append(...d.titles.map((t) => poster(kind, t)));
      offset += d.titles.length;
      count.textContent = d.total ? (d.total === 1 ? 'Un titolo' : d.total.toLocaleString('it-IT') + ' titoli') : 'Nessun titolo.';
      more.hidden = offset >= d.total;
    });
    category.onchange = sort.onchange = () => load(true);
    let typing;
    text.oninput = () => { clearTimeout(typing); typing = setTimeout(() => load(true), 300); };
    $('page').replaceChildren(make('div', { class: 'stack' },
      make('div', { class: 'head' }, make('h1', null, kind === 'movie' ? 'Film' : 'Serie'), make('label', null, text), make('label', null, category), make('label', null, sort)),
      !!started.length && section('Continua a guardare', make('div', { class: 'shelf' }, started.map((t) => poster(kind, t)))),
      !!saved.length && section('La mia lista', make('div', { class: 'shelf' }, saved.map((t) => poster(kind, t)))),
      section(kind === 'movie' ? 'Tutti i film' : 'Tutte le serie', count, grid, make('div', { class: 'actions' }, more))));
    load(true);
  }

  function titleCard(kind, t) {
    openCard(t.name, make('p', { class: 'note' }, 'Un momento…'));
    attempt(async () => {
      const [d] = await Promise.all([read('tv/films/' + kind + '/' + t.id), loadSeen()]);
      const episodes = (d.seasons || []).flatMap((s) => s.episodes), base = { poster: d.poster || t.poster || undefined, category: t.category || undefined };
      const entryOf = (e) => (e ? { kind: 'series', id: e.id, title: e.title, seriesId: t.id, seriesName: t.name, season: e.season, number: e.number, format: e.format, ...base } : { kind: 'movie', id: t.id, title: t.name, format: d.format, ...base });
      const start = (e, over) => {
        const entry = entryOf(e), old = seen.entries.get(keyOf(entry)), format = ((e ? e.format : d.format) || 'mp4').toLowerCase(), next = e && episodes[episodes.indexOf(e) + 1];
        playItem({
          id: keyOf(entry), entry, next: next && entryOf(next), after: next && (() => start(next)), name: e ? t.name + ' · S' + e.season + ' E' + e.number : t.name, about: e ? e.title : facts({ ...t, ...d }), text: e ? '' : d.plot || d.description,
          kind: format === 'm3u8' ? 'hls' : 'file', format, total: (e ? e.duration : d.duration) || 0, at: !over && old && !old.watched ? Math.max(0, (old.position || 0) - 3) : 0,
          url: () => entry.kind + '/web/' + encodeURIComponent(me.token) + '/' + entry.id + '.' + format,
          request: () => ({ kind: entry.kind, id: String(entry.id), format }),
        });
      };
      const own = () => seen.list.has(kind + '/' + t.id), draw = () => {
        const s = kind === 'movie' ? seen.entries.get('movie/' + t.id) : null, going = s && !s.watched && s.position > 10;
        const mine = [...seen.entries.values()].filter((x) => x.seriesId === t.id && x.kind === 'series').sort((a, b) => (a.at < b.at ? 1 : -1))[0], last = (mine && !mine.watched && episodes.find((e) => e.id === mine.id)) || episodes.find((e) => !(seen.entries.get('series/' + e.id) || {}).watched) || episodes[0];
        openCard(t.name, make('div', { class: 'film' }, cover({ ...t, poster: base.poster }), make('div', null, make('p', { class: 'note' }, facts({ ...t, ...d })), make('p', null, d.plot || d.description || ''), make('div', { class: 'actions' },
          kind === 'movie' ? [button([icon('play'), going ? 'Riprendi da ' + clock(s.position) : 'Guarda'], () => start(null), 'main'), going && button('Dall\'inizio', () => start(null, true))]
            : last && button([icon('play'), 'S' + last.season + ' E' + last.number], () => start(last), 'main'),
          button([icon('star', own()), own() ? 'Nella mia lista' : 'La mia lista'], () => { remember([own() ? { kind, id: t.id, title: t.name, removed: true } : { kind, id: t.id, title: t.name, year: t.year || undefined, rating: t.rating || undefined, ...base }], 'list'); draw(); }, 'plain', { 'aria-pressed': String(own()) }),
          s && button(s.watched ? 'Segna da vedere' : 'Segna come visto', () => { remember([{ ...s, position: 0, watched: !s.watched }]); draw(); })))),
        (d.seasons || []).map((x) => make('details', { open: !last || x.episodes.includes(last) }, make('summary', null, 'Stagione ' + (x.number ?? x.season ?? (x.episodes[0] || {}).season)), x.episodes.map((e) => { const w = seen.entries.get('series/' + e.id); return make('button', { type: 'button', class: 'episode', onclick: () => start(e) }, make('span', null, e.number + '. ' + e.title), make('small', null, w && w.watched ? 'visto' : w && w.position ? 'a ' + clock(w.position) : e.duration ? Math.round(e.duration / 60) + ' min' : '')); }))));
      };
      draw();
    });
  }

  // ---------------------------------------------------------------- search

  async function searchPage(text, here) {
    const words = plain(text).split(/\s+/).filter(Boolean), found = channels.filter((c) => !c.again && words.every((w) => c.find.includes(w)));
    const head = make('h1', null, 'Risultati per «' + text + '»'), wait = make('p', { class: 'note', role: 'status' }, 'Cerco anche nella guida' + (features.films ? ', tra i film e le serie' : '') + '…'), box = make('div', { class: 'stack' }, head);
    if (found.length) box.append(section('Canali', make('div', { class: 'items' }, found.slice(0, 30).map((c) => make('div', { class: 'item' }, make('div', { class: 'title', style: 'display:flex;gap:12px;align-items:center' }, logo(c), make('div', null, make('b', null, c.name), make('small', null, c.groupName))), make('div', { class: 'actions' }, button([icon('play'), 'Guarda'], () => { location.hash = '#/canali'; play(c); }, 'main'), button('Programmi', () => channelCard(c)))))), found.length > 30 && make('p', { class: 'note' }, 'E altri ' + (found.length - 30) + ': aggiungi una parola.')));
    box.append(wait);
    $('page').replaceChildren(box);
    const q = encodeURIComponent(text), none = () => ({ titles: [] });
    const [programmes, movies, series] = await Promise.all([read('v1/search?q=' + q).catch(() => []), features.films ? read('tv/films/movie?limit=20&q=' + q).catch(none) : none(), features.films ? read('tv/films/series?limit=20&q=' + q).catch(none) : none()]);
    if (location.hash !== here) return;
    for (const [kind, name, d] of [['movie', 'Film', movies], ['series', 'Serie', series]]) if (d.titles.length) wait.before(section(name, make('div', { class: 'shelf' }, d.titles.map((t) => poster(kind, t)))));
    if (programmes.length) wait.before(section('Nella guida', make('div', { class: 'items' }, programmes.slice(0, 60).map((p) => ({ p, c: byId.get(p.channelId) })).filter((x) => x.c).map(({ p, c }) => make('button', { type: 'button', class: 'episode', onclick: () => programmeCard(c, p) }, make('b', null, p.title), make('small', null, p.channel + ' · ' + span(p)))))));
    if (box.children.length > 2) wait.remove(); else wait.textContent = 'Niente con queste parole: prova a scriverne di meno.';
  }

  function page(path, rest) {
    clearTimeout(pageTimer);
    const here = location.hash;
    $('page').scrollTop = 0;
    $('page').replaceChildren(make('p', { class: 'note' }, 'Un momento…'));
    attempt(async () => {
      try {
        if (path === 'registrazioni') await recordingsPage();
        else if (path === 'cerca') { $('search-text').value = rest; await searchPage(rest, here); } else await catalogue(path === 'film' ? 'movie' : 'series', here);
      } catch (e) { $('page').replaceChildren(make('p', { class: 'bad' }, e.message), button('Riprova', () => page(path, rest))); }
    });
  }

  return { guide, page, channelCard, programmeCard, recordCard, replay, save, ended };
})();
