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
      id: 'replay-' + c.id + '-' + start, stream: 'replay-' + c.id, name: p.title || c.name, about: T('Watch again · ', 'Da rivedere · ') + c.name + ' · ' + span(p), text: p.description, total: end - start,
      // To seek, the archive is reopened further on: it works with every provider.
      shift: true,
      url: (at) => 'replay/' + c.id + '?token=' + encodeURIComponent(bearer()) + '&start=' + (start + Math.floor(at)) + '&end=' + end,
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
    const doubt = recordings.find((r) => r.channelId === body.channel && r.state === 'scheduled' && r.error && body.start && Date.parse(r.start) === Date.parse(body.start));
    say(doubt ? T('Scheduled, but: ', 'In programma, ma: ') + doubt.error : body.start && Date.parse(body.start) > Date.now() ? T('Recording scheduled.', 'Registrazione in programma.') : T('Recording now.', 'Sto registrando.'));
    if (done) done();
  });

  /// Records now, for as long as you like.
  async function recordCard(c, p) {
    // Another device may have started a recording in the meantime.
    await loadRecordings().catch(() => {});
    const mine = recordings.find((r) => r.channelId === c.id && r.state === 'recording');
    const minutes = make('input', { type: 'number', id: 'rec-minutes', min: '1', max: '1440', value: '60' });
    const go = (stop, title) => record({ channel: c.id, title, stop: new Date(stop).toISOString() }, closeCard);
    openCard(T('Record ', 'Registra ') + c.name,
      c.recordFrom && make('p', { class: 'note' }, openFrom(c) + '.'),
      mine && make('p', null, T('The server is already recording “', 'Il server sta già registrando «') + mine.title + T('”, until ', '», fino alle ') + hour(mine.stop) + '.'),
      mine && make('div', { class: 'actions' }, button(T('Stop that recording', 'Ferma quella registrazione'), () => endRecording(mine, closeCard))),
      p && make('p', null, T('On air: ', 'In onda: ') + p.title + T(', until ', ', fino alle ') + hour(p.stop) + '.'),
      p && make('div', { class: 'actions' }, button(T('Until the end of the programme', 'Fino alla fine del programma'), () => go(p.stop, p.title), 'main'), button(T('All episodes', 'Tutte le puntate'), () => always(c, p.title))),
      make('label', { for: 'rec-minutes' }, T('Or for how many minutes', 'Oppure per quanti minuti')), minutes,
      make('div', { class: 'actions' }, button(T('Record now', 'Registra adesso'), () => { if (minutes.reportValidity()) go(Date.now() + minutes.value * MINUTE); }, p ? 'plain' : 'main')));
  }
  const always = (c, title) => attempt(async () => {
    await api('POST', 'v1/rules', { text: title, match: 'exact', channelId: c.id }, true);
    await loadRecordings();
    closeCard();
    say(T('Recording all the new episodes of “', 'Registro tutte le nuove puntate di «') + title + T('” on ', '» su ') + c.name + '.');
  });

  function programmeCard(c, p) {
    const live = isLive(p), over = Date.parse(p.stop) <= Date.now(), r = recordingOf(c, p), key = reminderKey(c, p), reminder = (shared.state.reminders || {})[key];
    const again = () => programmeCard(c, p);
    openCard(p.title || T('(untitled)', '(senza titolo)'), make('p', { class: 'note' }, c.name + ' · ' + span(p)), make('p', null, p.description || ''), make('div', { class: 'actions' },
      live && button([icon('play'), T('Watch', 'Guarda')], () => { closeCard(); location.hash = '#/canali'; play(c); }, 'main'),
      canReplay(c, p) && button([icon('back'), live ? T('From the start', 'Dall\'inizio') : T('Watch again', 'Rivedi')], () => replay(c, p), live ? 'plain' : 'main'),
      !over && features.record && (r ? button([icon('stop'), r.state === 'recording' ? T('Stop the recording', 'Ferma la registrazione') : T('Cancel the recording', 'Annulla la registrazione')], () => endRecording(r, again))
        : button([icon('rec'), T('Record', 'Registra')], () => record({ channel: c.id, title: p.title, start: live ? undefined : p.start, stop: p.stop }, again))),
      !over && features.record && button(T('All episodes', 'Tutte le puntate'), () => always(c, p.title)),
      !over && !live && button(reminder ? T('Remove the reminder', 'Togli il promemoria') : T('Remind me', 'Ricordamelo'), () => attempt(async () => {
        await changeShared((s) => { if (reminder) delete s.reminders[key]; else s.reminders[key] = { channel: c.id, channelName: c.name, title: p.title, start: new Date(p.start).toISOString(), stop: new Date(p.stop).toISOString() }; });
        say(reminder ? T('Reminder removed.', 'Promemoria tolto.') : T('You will be reminded two minutes before, if Palinsestra is open.', 'Te lo ricordo due minuti prima, se Palinsestra è aperta.'));
        again();
      })),
      over && !canReplay(c, p) && make('p', { class: 'note' }, T('It is already over, and this channel has no archive to watch it again.', 'È già finito, e questo canale non ha un archivio per rivederlo.'))));
  }

  /// A channel's programmes, from yesterday to three days ahead.
  function channelCard(c) {
    const box = make('div', { class: 'items' }, make('p', { class: 'note' }, T('Loading the guide…', 'Carico la guida…')));
    openCard(T('Programmes of ', 'Programmi di ') + c.name, box);
    attempt(async () => {
      const from = new Date(Date.now() - (c.replayDays || 0) * DAY - HOUR), to = new Date(Date.now() + 3 * DAY);
      const [list] = await Promise.all([read('v1/channels/' + c.id + '/guide?from=' + from.toISOString() + '&to=' + to.toISOString()), loadRecordings().catch(() => {})]);
      const all = list.filter((p) => p.stop && (Date.parse(p.stop) > Date.now() || canReplay(c, p)));
      box.replaceChildren(...(all.length ? all.map((p) => make('button', { type: 'button', class: 'episode', onclick: () => programmeCard(c, p) }, make('span', null, make('small', null, span(p) + ' '), make('b', null, p.title)), make('small', null, isLive(p) ? T('On air', 'In onda') : recordingOf(c, p) ? T('To be recorded', 'Si registra') : Date.parse(p.stop) < Date.now() ? T('Watch again', 'Da rivedere') : '')))
        : [make('p', { class: 'note' }, T('No guide for this channel.', 'Nessuna guida per questo canale.'))]));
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
    $('guide-days').replaceChildren(pill(T('Now', 'Adesso'), false, () => { gridDay = today; guide(); toTime(Date.now()); }), pill(T('This evening', 'Stasera'), false, () => { gridDay = today; guide(); toTime(new Date().setHours(21, 0, 0, 0)); }),
      ...[-1, 0, 1, 2, 3, 4, 5, 6].map((n) => pill(day(dayAt(n)), gridDay === dayAt(n), () => { gridDay = dayAt(n); guide(); })));
    $('grid-in').style.width = side() + 1440 * scale() + 'px';
    $('grid-in').style.height = TOP + gridList.length * LINE + 'px';
    $('grid-hours').replaceChildren(...Array.from({ length: 48 }, (_, i) => { const e = make('span', null, String(Math.floor(i / 2)).padStart(2, '0') + (i % 2 ? ':30' : ':00')); e.style.left = side() + i * 30 * scale() + 'px'; return e; }));
    for (const e of $('grid-in').querySelectorAll('.grid-row, #grid-now, .empty')) e.remove();
    if (gridDay === today) { const e = make('div', { id: 'grid-now' }); e.style.left = side() + (Date.now() - gridDay) / MINUTE * scale() + 'px'; $('grid-in').append(e); if (!$('grid').dataset.moved) toTime(Date.now()); }
    $('grid').dataset.moved = '1';
    if (!gridList.length) $('grid-in').append(make('p', { class: 'empty' }, T('No channels in this group.', 'Nessun canale in questo gruppo.')));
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
      e = make('div', { class: 'grid-row', 'data-id': c.id, 'data-state': state }, make('button', { type: 'button', class: 'channel', onclick: () => channelCard(c) }, logo(c), make('span', null, c.name), drmMark(c), sourceMarks(c)[0]));
      e.style.top = TOP + i * LINE + 'px';
      e.style.width = side() + 1440 * scale() + 'px';
      for (const p of list || []) {
        const a = Math.max(Date.parse(p.start), gridDay), b = Math.min(Date.parse(p.stop), gridDay + DAY);
        if (!(b > a)) continue;
        const x = make('button', { type: 'button', title: p.title, class: isLive(p) ? 'on' : Date.parse(p.stop) < Date.now() ? 'past' : null, onclick: () => programmeCard(c, p) }, make('b', null, p.title), make('small', null, hour(p.start) + (canReplay(c, p) && !isLive(p) ? T(' · watch again', ' · da rivedere') : '')));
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
    say(r.state === 'recording' ? T('Recording stopped: you find it among the finished ones.', 'Registrazione fermata: la trovi tra quelle fatte.') : T('Recording cancelled.', 'Registrazione annullata.'));
    if (done) done();
  });
  function removeRecording(r, done) {
    openCard(T('Delete “', 'Eliminare «') + r.title + T('”?', '»?'), make('p', null, T('The file disappears from the server, for everyone.', 'Il file sparisce dal server, per tutti.')), make('div', { class: 'actions' }, button(T('Delete', 'Elimina'), () => attempt(async () => { await api('DELETE', 'v1/recordings/' + r.id, undefined, true); closeCard(); done(); }), 'main'), button(T('Cancel', 'Annulla'), closeCard)));
  }
  const playRecording = (r) => playItem({
    id: 'recording-' + r.id, name: r.title, about: T('Recording · ', 'Registrazione · ') + r.channel + ' · ' + span(r), kind: 'file', format: r.mp4 || /\.mp4$/.test(r.file || '') ? 'mp4' : 'ts',
    url: () => 'recordings/' + r.id + '?token=' + encodeURIComponent(bearer()), request: () => ({ kind: 'recording', id: r.id }), pin: r.pin,
  });

  // --------------------------------------------------- automatic rules

  /// Every option of a rule, the advanced ones behind a line of their own; [done] once it is saved.
  function ruleCard(rule, done) {
    const r = JSON.parse(JSON.stringify(rule)), inputs = [];
    const field = (f) => {
      const id = 'rule-' + f.key;
      if (f.kind === 'flag') { const box = make('input', { type: 'checkbox', id, checked: !!r[f.key] }); inputs.push(() => { r[f.key] = box.checked; }); return make('label', { class: 'tick' }, box, f.name); }
      if (f.kind === 'days') {
        const boxes = ruleForm.days.map((name, i) => [make('input', { type: 'checkbox', checked: (r.days || []).includes(i + 1) }), name]);
        inputs.push(() => { r.days = boxes.flatMap(([b], i) => (b.checked ? [i + 1] : [])); });
        return make('fieldset', null, make('legend', null, f.name + ' (' + T('none = ', 'nessuno = ') + f.none + ')'), boxes.map(([b, name]) => make('label', { class: 'tick' }, b, name)));
      }
      if (f.kind === 'places') {
        const all = ruleForm.places(channels), byName = new Map(all.map((x) => [x.name + (x.text ? ' — ' + x.text : ''), x]));
        let list = ruleForm.chosen(r);
        const chips = make('div', { class: 'actions' }), box = make('input', { id, list: id + '-all', autocomplete: 'off', placeholder: T('Write the name and choose it', 'Scrivi il nome e sceglilo') });
        const draw = () => chips.replaceChildren(...(list.length ? list.map((x) => button(x.name + ' ✕', () => { list = list.filter((y) => y !== x); draw(); box.focus(); }, 'plain', { 'aria-label': T('Remove ', 'Togli ') + x.name })) : [make('small', null, f.none)]));
        const add = () => { const x = byName.get(box.value.trim()); if (!x) return false; if (!list.some((y) => y.key === x.key)) list.push(x); box.value = ''; draw(); return true; };
        box.oninput = add;
        inputs.push(() => { if (box.value.trim() && !add()) throw new Error(T('Channel not found: choose it from the list.', 'Canale non trovato: sceglilo dall\'elenco.')); ruleForm.choose(r, list); });
        draw();
        // A long list would weigh the page down: only what matches is offered.
        const offers = make('datalist', { id: id + '-all' });
        box.addEventListener('input', () => { const t = box.value.trim().toLowerCase(); offers.replaceChildren(...(t ? [...byName.keys()].filter((n) => n.toLowerCase().includes(t)).slice(0, 50).map((value) => make('option', { value })) : [])); });
        return make('div', { class: 'field' }, make('label', { for: id }, f.name), chips, box, offers);
      }
      const now = r[f.key];
      const input = f.kind === 'choice'
        ? make('select', { id }, f.options.map(([value, name]) => make('option', { value: String(value), selected: value === (now === undefined || now === null ? f.first : now) }, name)))
        : f.kind === 'filters' ? make('textarea', { id, rows: 2, value: ruleForm.write(f, r), placeholder: f.hint })
          : make('input', { id, autocomplete: 'off', type: { number: 'number', time: 'time', date: 'date' }[f.kind] || 'text', min: f.kind === 'number' && 0, max: f.max, maxlength: f.length, value: f.kind === 'date' ? now || '' : ruleForm.write(f, r), placeholder: f.hint || f.none });
      // A number not among the usual ones stays.
      if (f.kind === 'choice' && now !== undefined && now !== null && !f.options.some((o) => o[0] === now)) input.append(make('option', { value: String(now), selected: true }, String(now)));
      inputs.push(() => { r[f.key] = f.kind === 'choice' ? (f.number ? Number(input.value) : input.value) : ruleForm.read(f, input.value); });
      return make('div', { class: 'field' }, make('label', { for: id }, f.name + (f.unit && !f.name.includes(T('minutes', 'Minuti')) ? ' (' + f.unit + ')' : '')), input);
    };
    const found = make('div', { role: 'status' });
    const read = () => { for (const i of inputs) i(); if (!r.text) throw new Error(T('Write the title to look for first.', 'Scrivi prima il titolo da cercare.')); return r; };
    const more = ruleForm.fields.filter((f) => f.more), used = more.some((f) => ruleForm.shown(f, r) !== ruleForm.shown(f, ruleForm.fresh()));
    openCard(r.id ? T('Edit the rule', 'Modifica la regola') : T('New rule', 'Nuova regola'), make('form', { class: 'rule', onsubmit: (e) => { e.preventDefault(); attempt(async () => { await api(r.id ? 'PUT' : 'POST', 'v1/rules' + (r.id ? '/' + r.id : ''), read(), true); closeCard(); say(T('Rule saved.', 'Regola salvata.')); await done(); }); } },
      ruleForm.fields.filter((f) => !f.more).map(field), make('details', { open: used }, make('summary', null, T('Advanced options', 'Opzioni avanzate')), more.map(field)), found,
      make('div', { class: 'actions' }, make('button', { class: 'main' }, T('Save', 'Salva')), button(T('What would it record?', 'Che cosa registrerebbe?'), () => attempt(async () => {
        const all = await api('POST', 'v1/rules/preview', read(), true);
        found.replaceChildren(make('p', { class: 'note' }, all.length ? T('In the next 7 days:', 'Nei prossimi 7 giorni:') : T('Nothing for now: the rule applies to the guide to come.', 'Per ora niente: la regola vale per la guida che arriverà.')), ...all.slice(0, 8).map((x) => make('p', null, x.title + ' · ' + x.channel + ' · ' + span(x))), ...(all.length > 8 ? [make('p', null, T('… and more: ', '… e altre: ') + (all.length - 8))] : []));
      })), button(T('Cancel', 'Annulla'), closeCard))));
  }

  let pageTimer;
  async function recordingsPage() {
    clearTimeout(pageTimer);
    const again = () => { if (location.hash === '#/registrazioni') return recordingsPage(); return undefined; };
    let rules = [], alerts = [];
    // An older server has no alerts.
    await Promise.all([loadRecordings(), features.record ? read('v1/rules', true).then((r) => { rules = r; }) : null, features.record ? read('v1/alerts', true).then((a) => { alerts = a; }, () => {}) : null]);
    if (location.hash !== '#/registrazioni') return;
    const by = (state) => recordings.filter((r) => r.state === state), newest = (a, b) => (a.start < b.start ? 1 : -1);
    const tools = make('div', { class: 'actions', hidden: true }), ticks = several(tools, (b, act) => attempt(async () => { const said = await act(); await again(); say(said); }), recordingActions((method, path) => api(method, 'v1/' + path, undefined, true), size));
    ticks.draw(features.record ? recordings.map(recordingItem) : []);
    const row = (r, ...actions) => make('div', { class: 'item' }, make('div', null, ticks.tick(recordingItem(r)), make('b', null, r.state === 'recording' && make('span', { class: 'dot' }), r.title), make('small', null, [r.channel + (r.playlist ? T(' (from “', ' (da «') + r.playlist + T('”)', '»)') : ''), span(r), r.bytes ? size(r.bytes) : '', r.paused ? T('paused', 'in pausa') : ''].filter(Boolean).join(' · ')), r.error && make('small', { class: 'bad' }, ' ' + r.error)), make('div', { class: 'actions' }, actions));
    const notice = (a) => make('div', { class: 'item' }, make('div', null, make('b', null, a.title), make('small', a.urgent ? { class: 'bad' } : null, a.text + (a.at ? ' · ' + new Date(a.at).toLocaleString(T('en-GB', 'it-IT'), { weekday: 'short', day: 'numeric', month: 'short', hour: '2-digit', minute: '2-digit' }) : ''))), make('div', { class: 'actions' }, a.dismissible && button(T('Seen', 'Ho visto'), () => attempt(async () => { await api('POST', 'v1/alerts/seen', { ids: [a.id] }, true); await again(); }))));
    const lists = [
      [T('To know', 'Da sapere'), alerts.map(notice)],
      [T('In progress', 'In corso'), by('recording').map((r) => row(r, features.record && button(T('Stop', 'Ferma'), () => endRecording(r, again))))],
      [T('Scheduled', 'In programma'), by('scheduled').sort((a, b) => -newest(a, b)).map((r) => row(r, features.record && button(T('Cancel', 'Annulla'), () => endRecording(r, again))))],
      [T('Finished', 'Fatte'), by('done').sort(newest).map((r) => row(r, r.url && button([icon('play'), T('Watch', 'Guarda')], () => playRecording(r), 'main'), r.pin && button([icon('lock'), T('Watch', 'Guarda')], () => attempt(async () => { await askPin(); await loadRecordings(); const open = recordings.find((x) => x.id === r.id); if (open && open.url) playRecording(open); }), 'main'), r.url && make('a', { class: 'plain', href: 'recordings/' + r.id + '?token=' + encodeURIComponent(bearer()), download: r.title }, T('Download', 'Scarica')), features.record && button(T('Delete', 'Elimina'), () => removeRecording(r, again))))],
      [T('Failed', 'Non riuscite'), by('failed').sort(newest).map((r) => row(r, features.record && button(T('Delete', 'Elimina'), () => removeRecording(r, again))))],
      [T('Automatic', 'Automatiche'), rules.map((r) => make('div', { class: 'item' }, make('div', null, make('b', null, r.label || r.text), make('small', null, (r.channel || T('All channels', 'Tutti i canali')) + ' · ' + (r.enabled ? r.planned + T(' scheduled', ' in programma') : T('off', 'spenta')))), make('div', { class: 'actions' },
        button(T('Edit', 'Modifica'), () => ruleCard(r, again)), button(r.enabled ? T('Turn off', 'Spegni') : T('Turn on', 'Accendi'), () => attempt(async () => { await api('PUT', 'v1/rules/' + r.id, { ...r, enabled: !r.enabled }, true); await again(); })), button(T('Delete', 'Elimina'), () => attempt(async () => { await api('DELETE', 'v1/rules/' + r.id, undefined, true); await again(); })))))],
    ].filter(([, rows]) => rows.length);
    $('page').replaceChildren(make('div', { class: 'stack' }, make('h1', null, T('Recordings', 'Registrazioni')), tools, features.record && make('div', { class: 'actions' }, button(T('New automatic rule…', 'Nuova regola automatica…'), () => ruleCard(ruleForm.fresh(), again))), lists.map(([name, rows]) => section(name, make('div', { class: 'items' }, rows))),
      !lists.length && make('p', { class: 'note' }, features.record ? T('Nothing yet. To record open a programme from the guide, or press “Record” below a channel.', 'Ancora niente. Per registrare apri un programma dalla guida, o premi «Registra» sotto a un canale.') : T('Nothing to watch yet. You can watch the recordings, not make them: whoever manages the server decides it, under “Users”.', 'Ancora niente da vedere. Puoi guardare le registrazioni ma non farne: lo decide chi amministra il server, in «Utenti».'))));
    const later = () => { if (!document.hidden && !$('card').open && !$('page').contains(document.activeElement) && !$('page').querySelector('.item input:checked')) again(); else pageTimer = setTimeout(later, 10000); };
    pageTimer = setTimeout(later, 10000);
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
    notice(T('Finished.', 'Finito.'), '', [...(item && item.after ? [[T('Next episode', 'Puntata successiva'), item.after]] : []), [T('Watch again', 'Rivedi'), () => player.open({ ...item, at: 0 })], [T('Close', 'Chiudi'), stop]]);
  }

  const facts = (t) => [t.year, t.genre || t.category, t.duration ? Math.round(t.duration / 60) + ' min' : '', t.rating ? T('rating ', 'voto ') + String(t.rating).replace('.', T('.', ',')) : ''].filter(Boolean).join(' · ');
  function cover(t) {
    const e = make('span', { class: 'cover' }, t.name);
    if (t.poster) { const i = new Image(); i.alt = ''; i.loading = 'lazy'; i.onerror = () => i.remove(); i.src = t.poster; e.append(i); }
    return e;
  }
  function poster(kind, t) {
    const s = kind === 'movie' && seen.entries.get('movie/' + t.id);
    return make('button', { type: 'button', class: 'poster', onclick: () => titleCard(kind, t) }, cover(t), s && !s.watched && s.duration ? make('span', { class: 'progress' }, Object.assign(make('span'), { style: 'width:' + s.position / s.duration * 100 + '%' })) : null, make('b', null, t.name), make('small', null, t.note || [s && s.watched && T('watched', 'visto'), t.year, t.rating && T('rating ', 'voto ') + String(t.rating).replace('.', T('.', ','))].filter(Boolean).join(' · ')));
  }
  const ofEntry = (x) => (x.seriesId === undefined ? { ...x, name: x.title } : { kind: 'series', id: x.seriesId, name: x.seriesName, poster: x.poster, category: x.category, note: 'S' + x.season + ' E' + x.number });

  async function catalogue(kind, here) {
    const still = () => location.hash === here;
    const [categories] = await Promise.all([read('tv/films/' + kind + '/categories'), loadSeen()]);
    if (!still()) return;
    const once = new Set(), newest = (a, b) => (a.at < b.at ? 1 : -1);
    const started = [...seen.entries.values()].filter((x) => x.kind === kind && !x.watched).sort(newest).filter((x) => kind === 'movie' || (!once.has(x.seriesId) && once.add(x.seriesId))).map(ofEntry);
    const saved = [...seen.list.values()].filter((x) => x.kind === kind).sort(newest).map((x) => ({ ...x, name: x.title }));
    const category = make('select', { 'aria-label': T('Category', 'Categoria') }, new Option(T('All categories', 'Tutte le categorie'), ''), ...categories.map((c) => new Option(c.name + ' (' + c.count + ')', c.id)));
    const sort = make('select', { 'aria-label': T('Order', 'Ordine') }, new Option(T('Recently added', 'Aggiunti di recente'), 'added'), new Option(T('Provider\'s order', 'Ordine del fornitore'), 'server'), new Option(T('From A to Z', 'Dalla A alla Z'), 'name'));
    const text = make('input', { type: 'search', placeholder: T('Search a title', 'Cerca un titolo'), 'aria-label': T('Search a title', 'Cerca un titolo') });
    const grid = make('div', { class: 'posters' }), count = make('p', { class: 'note', role: 'status' }), more = button(T('Show more', 'Mostra altri'), () => load(false));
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
      count.textContent = d.total ? (d.total === 1 ? T('One title', 'Un titolo') : d.total.toLocaleString(T('en-GB', 'it-IT')) + T(' titles', ' titoli')) : T('No titles.', 'Nessun titolo.');
      more.hidden = offset >= d.total;
    });
    category.onchange = sort.onchange = () => load(true);
    let typing;
    text.oninput = () => { clearTimeout(typing); typing = setTimeout(() => load(true), 300); };
    $('page').replaceChildren(make('div', { class: 'stack' },
      make('div', { class: 'head' }, make('h1', null, kind === 'movie' ? T('Films', 'Film') : T('Series', 'Serie')), make('label', null, text), make('label', null, category), make('label', null, sort)),
      !!started.length && section(T('Continue watching', 'Continua a guardare'), make('div', { class: 'shelf' }, started.map((t) => poster(kind, t)))),
      !!saved.length && section(T('My list', 'La mia lista'), make('div', { class: 'shelf' }, saved.map((t) => poster(kind, t)))),
      section(kind === 'movie' ? T('All films', 'Tutti i film') : T('All series', 'Tutte le serie'), count, grid, make('div', { class: 'actions' }, more))));
    load(true);
  }

  function titleCard(kind, t) {
    openCard(t.name, make('p', { class: 'note' }, T('One moment…', 'Un momento…')));
    attempt(async () => {
      const [d] = await Promise.all([read('tv/films/' + kind + '/' + t.id), loadSeen()]);
      const episodes = (d.seasons || []).flatMap((s) => s.episodes), base = { poster: d.poster || t.poster || undefined, category: t.category || undefined };
      const entryOf = (e) => (e ? { kind: 'series', id: e.id, title: e.title, seriesId: t.id, seriesName: t.name, season: e.season, number: e.number, format: e.format, ...base } : { kind: 'movie', id: t.id, title: t.name, format: d.format, ...base });
      const start = (e, over) => {
        const entry = entryOf(e), old = seen.entries.get(keyOf(entry)), format = ((e ? e.format : d.format) || 'mp4').toLowerCase(), next = e && episodes[episodes.indexOf(e) + 1];
        playItem({
          id: keyOf(entry), entry, next: next && entryOf(next), after: next && (() => start(next)), name: e ? t.name + ' · S' + e.season + ' E' + e.number : t.name, about: e ? e.title : facts({ ...t, ...d }), text: e ? '' : d.plot || d.description,
          kind: format === 'm3u8' ? 'hls' : 'file', format, total: (e ? e.duration : d.duration) || 0, at: !over && old && !old.watched ? Math.max(0, (old.position || 0) - 3) : 0,
          url: () => entry.kind + '/web/' + encodeURIComponent(bearer()) + '/' + entry.id + '.' + format,
          request: () => ({ kind: entry.kind, id: String(entry.id), format }),
        });
      };
      const own = () => seen.list.has(kind + '/' + t.id), draw = () => {
        const s = kind === 'movie' ? seen.entries.get('movie/' + t.id) : null, going = s && !s.watched && s.position > 10;
        const mine = [...seen.entries.values()].filter((x) => x.seriesId === t.id && x.kind === 'series').sort((a, b) => (a.at < b.at ? 1 : -1))[0], last = (mine && !mine.watched && episodes.find((e) => e.id === mine.id)) || episodes.find((e) => !(seen.entries.get('series/' + e.id) || {}).watched) || episodes[0];
        openCard(t.name, make('div', { class: 'film' }, cover({ ...t, poster: base.poster }), make('div', null, make('p', { class: 'note' }, facts({ ...t, ...d })), make('p', null, d.plot || d.description || ''), make('div', { class: 'actions' },
          kind === 'movie' ? [button([icon('play'), going ? T('Resume from ', 'Riprendi da ') + clock(s.position) : T('Watch', 'Guarda')], () => start(null), 'main'), going && button(T('From the start', 'Dall\'inizio'), () => start(null, true))]
            : last && button([icon('play'), 'S' + last.season + ' E' + last.number], () => start(last), 'main'),
          button([icon('star', own()), own() ? T('In my list', 'Nella mia lista') : T('My list', 'La mia lista')], () => { remember([own() ? { kind, id: t.id, title: t.name, removed: true } : { kind, id: t.id, title: t.name, year: t.year || undefined, rating: t.rating || undefined, ...base }], 'list'); draw(); }, 'plain', { 'aria-pressed': String(own()) }),
          s && button(s.watched ? T('Mark as not watched', 'Segna da vedere') : T('Mark as watched', 'Segna come visto'), () => { remember([{ ...s, position: 0, watched: !s.watched }]); draw(); })))),
        (d.seasons || []).map((x) => make('details', { open: !last || x.episodes.includes(last) }, make('summary', null, T('Season ', 'Stagione ') + (x.number ?? x.season ?? (x.episodes[0] || {}).season)), x.episodes.map((e) => { const w = seen.entries.get('series/' + e.id); return make('button', { type: 'button', class: 'episode', onclick: () => start(e) }, make('span', null, e.number + '. ' + e.title), make('small', null, w && w.watched ? T('watched', 'visto') : w && w.position ? 'a ' + clock(w.position) : e.duration ? Math.round(e.duration / 60) + ' min' : '')); }))));
      };
      draw();
    });
  }

  // ---------------------------------------------------------------- search

  async function searchPage(text, here) {
    const words = plain(text).split(/\s+/).filter(Boolean), found = channels.filter((c) => !c.again && words.every((w) => c.find.includes(w)));
    const head = make('h1', null, T('Results for “', 'Risultati per «') + text + T('”', '»')), wait = make('p', { class: 'note', role: 'status' }, T('Searching the guide too', 'Cerco anche nella guida') + (features.films ? T(', among films and series', ', tra i film e le serie') : '') + '…'), box = make('div', { class: 'stack' }, head);
    if (found.length) box.append(section(T('Channels', 'Canali'), make('div', { class: 'items' }, found.slice(0, 30).map((c) => make('div', { class: 'item' }, make('div', { class: 'title', style: 'display:flex;gap:12px;align-items:center' }, logo(c), make('div', null, make('b', null, c.name), make('small', null, c.groupName))), make('div', { class: 'actions' }, button([icon('play'), T('Watch', 'Guarda')], () => { location.hash = '#/canali'; play(c); }, 'main'), button(T('Programmes', 'Programmi'), () => channelCard(c)))))), found.length > 30 && make('p', { class: 'note' }, T('And more: ', 'E altri ') + (found.length - 30) + T(': add a word.', ': aggiungi una parola.'))));
    box.append(wait);
    $('page').replaceChildren(box);
    const q = encodeURIComponent(text), none = () => ({ titles: [] });
    const [programmes, movies, series] = await Promise.all([read('v1/search?q=' + q).catch(() => []), features.films ? read('tv/films/movie?limit=20&q=' + q).catch(none) : none(), features.films ? read('tv/films/series?limit=20&q=' + q).catch(none) : none()]);
    if (location.hash !== here) return;
    for (const [kind, name, d] of [['movie', T('Films', 'Film'), movies], ['series', T('Series', 'Serie'), series]]) if (d.titles.length) wait.before(section(name, make('div', { class: 'shelf' }, d.titles.map((t) => poster(kind, t)))));
    if (programmes.length) wait.before(section(T('In the guide', 'Nella guida'), make('div', { class: 'items' }, programmes.slice(0, 60).map((p) => ({ p, c: byId.get(p.channelId) })).filter((x) => x.c).map(({ p, c }) => make('button', { type: 'button', class: 'episode', onclick: () => programmeCard(c, p) }, make('b', null, p.title), make('small', null, p.channel + ' · ' + span(p)))))));
    if (box.children.length > 2) wait.remove(); else wait.textContent = T('Nothing with these words: try fewer of them.', 'Niente con queste parole: prova a scriverne di meno.');
  }

  function page(path, rest) {
    clearTimeout(pageTimer);
    const here = location.hash;
    $('page').scrollTop = 0;
    $('page').replaceChildren(make('p', { class: 'note' }, T('One moment…', 'Un momento…')));
    attempt(async () => {
      try {
        if (path === 'registrazioni') await recordingsPage();
        else if (path === 'cerca') { $('search-text').value = rest; await searchPage(rest, here); } else await catalogue(path === 'film' ? 'movie' : 'series', here);
      } catch (e) { $('page').replaceChildren(make('p', { class: 'bad' }, e.message), button(T('Try again', 'Riprova'), () => page(path, rest))); }
    });
  }

  return { guide, page, channelCard, programmeCard, recordCard, replay, save, ended };
})();
