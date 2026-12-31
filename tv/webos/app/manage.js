// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// "Manage": everything the page for phone and computer (tv/remote/) does, with the remote control
// alone. The operations are the same, asked of the internal service (`/manage/…`); here there is
// only how they are shown. It uses the list windows of tv/ui/extra.js.
//
// Arrows and OK are enough for everything. Where you choose what to see OK shows or hides and →
// opens the other choices; elsewhere OK opens.
'use strict';
(() => {
  const PAGE = 200, DRAFT = 'palinsestra-draft', NORMAL = 'Rete normale';
  let state = null, queue = Promise.resolve(), pending = 0, timer = null;
  let undo = null;     // the last move: { text, action, data }
  let pairing = null;  // the code is showing: how many devices there were before
  // Il numero di versione sta in appinfo.json, accanto alla pagina.
  let version = '';
  try {
    const x = new XMLHttpRequest();
    x.open('GET', 'appinfo.json');
    x.onload = () => { try { version = String(JSON.parse(x.responseText).version || ''); } catch (e) { /* resta vuota */ } };
    x.send();
  } catch (e) { /* resta vuota */ }

  const count = (n, one, many) => (n === 1 ? '1 ' + one : n.toLocaleString('it-IT') + ' ' + many);
  const channelsOf = (n) => count(n, 'canale', 'canali');
  const listOf = (id) => state && state.lists.find((l) => l.id === id);
  const hasVpn = () => !!state && !!state.vpn && state.vpn.profiles.length > 0;
  const vpnOf = (id) => state.vpn.profiles.find((p) => p.id === id);
  const vpnName = (id) => (id && vpnOf(id) ? 'VPN ' + vpnOf(id).name : 'rete normale');
  const wayOf = (x) => (x.vpn === undefined || !hasVpn() ? '' : '⇄ ' + vpnName(x.vpn));
  const join = (...parts) => parts.filter(Boolean).join(' · ');

  function about(l) {
    if (!l.enabled) return 'Spenta';
    if (l.error) return l.error;
    if (l.count === null) return state.loading ? 'Si sta caricando…' : 'Non ancora caricata';
    return channelsOf(l.count);
  }

  // ------------------------------------------------------------ requests

  const reason = (e) => (e.status ? e.message : 'Il servizio interno dell\'app non parte: chiudi e riapri Palinsestra.');

  /** The new state. The rows may change: the selection follows its own. */
  function adopt(now) {
    const keyAt = (p) => (p.row(p.selected) || {}).key, all = panels.filter((p) => p.managed && !p.filter).map((p) => [p, keyAt(p)]);
    state = now;
    for (const [p, key] of all) {
      const i = p.rows().findIndex((r) => (r.key || r.name) === key);
      if (i >= 0) p.selected = i;
    }
  }

  /** One edit at a time. True if it worked; otherwise it says why. */
  function change(action, data, done, wait) {
    pending++;
    if (wait) say(wait, false, true);
    const mine = queue.then(async () => {
      try { adopt(await host.manage(action, data)); say(done || ''); return true; } catch (e) { say(reason(e), true); return false; } finally { pending--; }
    });
    queue = mine;
    return mine.then((ok) => { if (!pending) refresh(); return ok; });
  }

  /** The open pages are updated with what changed. */
  function refresh() {
    const p = panel();
    // Those below, when you come back to them.
    for (const x of panels) if (x !== p) x.stale = true;
    if (view !== 'panel' || !p || !p.managed) return;
    if (p.update) p.update();
    drawPanel();
  }

  async function look() {
    clearTimeout(timer);
    if (!panels.some((p) => p.managed)) return;
    if (!pending && view === 'panel' && !document.hidden) {
      try {
        const now = await host.manage('state');
        if (!pending && JSON.stringify(now) !== JSON.stringify(state)) { adopt(now); refresh(); }
      } catch (e) { if (!state) say(reason(e), true); }
    }
    clearTimeout(timer);
    timer = setTimeout(look, state && !state.loading ? 4000 : 1500);
  }

  // --------------------------------------------------------------- pages

  /** A page with the rows of `rows()`: { key, name, text, right, off, open }. */
  function page(p) {
    // Title and note may be computed: they must be copied as they are.
    const found = Object.defineProperties({
      managed: true, empty: '',
      count: () => p.rows().length,
      row: (i) => { const r = p.rows()[i]; return r && Object.assign({ key: r.name }, r); },
      open: (i) => { const r = p.rows()[i]; if (r && r.open) r.open(); },
      hints: () => 'OK scegli · Indietro torna',
      shown() { if (this.stale) { this.stale = false; if (this.update) this.update(); } },
    }, Object.getOwnPropertyDescriptors(p));
    openPanel(found);
    return found;
  }

  /** Goes back to `p`, closing the pages opened from there. */
  function backTo(p) { while (panels.includes(p) && panel() !== p) closePanel(); }

  function sure(title, text, yes, act) { choose(title, text, [['Annulla', null], [yes, act]], 0); }

  const yes = (on) => (on ? '✓ Sì' : 'No');

  /** "Goes through". `now` undefined = no choice of its own; `inherit` the entry for that case.
  */
  function chooseWay(name, inherit, now, send) {
    const options = (inherit ? [[inherit, () => send({ inherit: true })]] : []).concat([[NORMAL, () => send({ vpn: null })]], state.vpn.profiles.map((p) => ['VPN ' + p.name, () => send({ vpn: p.id })]));
    const at = now === undefined ? 0 : (inherit ? 1 : 0) + (now ? 1 + state.vpn.profiles.findIndex((p) => p.id === now) : 0);
    choose('Passa da…', name + (state.vpn.on ? '' : '\nLe VPN adesso sono spente: la scelta vale quando si riaccendono.'), options, Math.max(0, at));
  }

  // --------------------------------------------------------------- typing

  /**
   * One field at a time, at the top: the TV's keyboard is below. OK confirms,
   * Back leaves it as it was.
   */
  function type(field, done) {
    const box = element('section'), input = element('input'), row = element('div', 'type-buttons');
    box.id = 'type';
    input.id = 'type-input';
    input.type = field.secret ? 'password' : 'text';
    input.value = field.value || '';
    input.maxLength = field.max || 2000;
    input.autocomplete = 'off';
    input.spellcheck = false;
    input.setAttribute('autocapitalize', 'none');
    const label = element('label', '', field.name);
    label.htmlFor = 'type-input';
    const close = (text) => { box.remove(); $('panel-list').focus(); if (text === null) drawPanel(); else done(text.trim()); };
    const button = (text, act) => { const b = element('button', '', text); b.type = 'button'; b.onclick = act; row.append(b); return b; };
    button('Fatto', () => close(input.value));
    if (field.secret) button('Mostra', (e) => { const shown = input.type === 'text'; input.type = shown ? 'password' : 'text'; e.target.textContent = shown ? 'Mostra' : 'Nascondi'; });
    button('Svuota', () => { input.value = ''; input.focus(); });
    button('Annulla', () => close(null));
    box.append(label, input, row, element('p', 'type-help', field.help || ''));
    // The keys stay here: below there is a page that would use them.
    box.onkeydown = (e) => {
      e.stopPropagation();
      const key = names[e.key] || keys[e.keyCode], here = [...row.children].indexOf(document.activeElement);
      if (key === 'back' && e.keyCode !== 8) { e.preventDefault(); close(null); return; }
      if (here < 0) {
        if (key === 'ok') { e.preventDefault(); close(input.value); } else if (key === 'down') { e.preventDefault(); row.firstChild.focus(); }
        return;
      }
      if (key === 'up') input.focus(); else if (key === 'left') row.children[Math.max(0, here - 1)].focus(); else if (key === 'right') row.children[Math.min(row.children.length - 1, here + 1)].focus(); else return;
      e.preventDefault();
    };
    document.body.append(box);
    input.focus();
    if (field.replace) input.select(); else input.setSelectionRange(input.value.length, input.value.length);
  }

  const drafts = () => { try { return JSON.parse(store.get(DRAFT)) || {}; } catch (e) { return {}; } };

  const forget = (kind) => { const all = drafts(); delete all[kind]; store.set(DRAFT, JSON.stringify(all)); };

  /**
   * Fields to fill in and then `send(values)`, which says whether it worked. What
   * was typed stays if something goes wrong or you leave, except the passwords.
   */
  function form({ title, note, fields, label, kind, send }) {
    const kept = drafts()[kind] || {}, values = {};
    for (const f of fields) values[f.key] = kept[f.key] || '';
    let busy = false;
    const keep = () => {
      const all = drafts();
      all[kind] = Object.fromEntries(fields.filter((f) => !f.secret && values[f.key]).map((f) => [f.key, values[f.key]]));
      store.set(DRAFT, JSON.stringify(all));
    };
    const missing = () => fields.findIndex((f) => f.needed && !values[f.key]);
    const submit = async () => {
      if (busy) return;
      if (missing() >= 0) { p.selected = missing(); drawPanel(); say('Manca: ' + fields[missing()].name + '.', true); return; }
      busy = true;
      const ok = await send(values).catch((e) => { say(reason(e), true); return false; });
      busy = false;
      if (ok) forget(kind);
    };
    const p = page({
      title, note,
      rows: () => fields.map((f, i) => ({
        key: f.key, name: f.name, text: f.secret && values[f.key] ? '•'.repeat(Math.min(12, values[f.key].length)) : values[f.key] || (f.needed ? 'Da scrivere' : f.about || 'Facoltativo'),
        open: () => type(Object.assign({}, f, { value: values[f.key] }), (text) => {
          values[f.key] = text;
          keep();
          // Moves on by itself: to the next field needed, or to the button.
          p.selected = !text ? i : missing() >= 0 ? missing() : fields.length;
          drawPanel();
          if (f.typed) f.typed(text, values);
        }),
      })).concat({ key: 'invia', name: label, open: submit }),
      hints() { return (this.selected < fields.length ? 'OK scrivi' : 'OK conferma') + ' · Indietro torna'; },
    });
    p.selected = missing() >= 0 ? missing() : fields.length;
    drawPanel();
    return p;
  }

  /** Tries `send(address)`: without "https://" in front, first that and then "http://". */
  async function reach(address, send) {
    if (/^[a-z]+:\/\//i.test(address)) return send(address, true);
    return await send('https://' + address, false) || send('http://' + address, true);
  }

  // ------------------------------------------------------------ playlists

  function home() {
    page({
      title: 'Gestisci',
      get note() { return state ? count(state.lists.length, 'playlist', 'playlist') : ''; },
      rows: () => (!state ? [] : state.lists.map((l) => ({ key: l.id, name: l.name, text: join(about(l), l.where, wayOf(l)), off: !l.enabled, open: () => listPage(l.id) })).concat([
        { key: 'aggiungi', name: 'Aggiungi una playlist', text: state.lists.length ? '' : 'Palinsestra non contiene canali: serve una tua lista legale', open: addPage },
        ...(state.lists.length ? [{ key: 'aggiorna', name: state.loading ? 'Aggiornamento in corso…' : 'Aggiorna tutte', off: state.loading, open: () => { if (!state.loading) change('refresh', {}); } }] : []),
        ...(state.vpn ? [{ key: 'vpn', name: '⇄ VPN', right: hasVpn() ? (state.vpn.on ? 'Accese' : 'Spente') : '', open: vpnPage }] : []),
        ...(state.history && state.lists.length > 1 ? [{ key: 'cronologia', name: 'Cronologia dell\'ordine delle playlist', open: () => pastPage() }] : []),
        { key: 'dispositivi', name: 'Gestisci dal telefono o dal computer', right: state.devices.length ? count(state.devices.length, 'collegato', 'collegati') : '', open: () => (state.devices.length ? devicesPage() : pair()) },
        { key: 'server', name: 'Usa un server Palinsestra', open: () => { stop(); host.settings(); } },
        {
          key: 'versione', name: 'Versione e aggiornamenti', right: version,
          open: () => choose('Versione e aggiornamenti', 'Versione installata: ' + (version || 'non si sa') + '\n\nSulla TV Palinsestra non si aggiorna da sola e non può controllare se c\'è una versione nuova. Per aggiornarla installa il file nuovo sopra questa, dal computer o dal server, con «Installa su una TV o un telefono». Liste e scelte restano.', [['Ho capito', null]], 0),
        },
      ])),
      empty: 'Un momento…',
      closed: () => { clearTimeout(timer); if (state && !state.lists.length) host.settings(); },
      hints: () => 'OK apre · Indietro torna ai canali',
    });
  }

  function listPage(id) {
    const edit = (data, done, wait) => change('edit', Object.assign({ id }, data), done, wait);
    /** Changes a field; empty = it stays as it is. */
    const ask = (field, key, wait) => type(field, (text) => { if (text && text !== field.value) edit({ [key]: text }, 'Salvato.', wait); });
    page({
      get title() { return (listOf(id) || {}).name || 'Playlist'; },
      get note() { const l = listOf(id); return l ? join(l.type === 'xtream' ? 'Xtream Codes' : 'M3U', about(l), l.where) : ''; },
      rows() {
        const l = listOf(id);
        if (!l) return [];
        const at = state.lists.indexOf(l);
        return [
          ...(l.enabled ? [{ name: 'Gruppi e canali', text: 'Che cosa si vede, e in che ordine', open: () => itemsPage(id) }] : []),
          { name: 'Accesa', right: yes(l.enabled), open: () => edit({ enabled: !l.enabled }) },
          ...(l.enabled ? [{ name: 'Ordine e numeri dei canali', right: sortName(l.sort), open: () => sortPage(id) }] : []),
          ...(l.enabled && hasVpn() ? [{
            name: 'Passa da', right: l.vpn === undefined ? 'Come tutto il resto' : vpnName(l.vpn),
            open: () => chooseWay(l.name, 'Come tutto il resto (' + vpnName(state.vpn.everything) + ')', l.vpn, (way) => change('vpn', Object.assign({ do: 'rule', of: 'playlist', id }, way), 'Fatto.')),
          }] : []),
          { name: 'Nome', right: l.name, open: () => ask({ name: 'Nome della playlist', value: l.name, max: 60 }, 'name') },
          l.type === 'xtream'
            ? { name: 'Server, utente e password', text: 'Quelli salvati non si possono rileggere', open: () => loginPage(id) }
            : { name: 'Link della playlist', text: 'Quello salvato non si può rileggere', open: () => type({ name: 'Link nuovo della playlist', help: 'Vuoto = resta quello di prima. «https://» si può omettere.' }, (text) => { if (text) reach(text, (url, end) => quietly(end, () => edit({ url }, 'Salvato.', 'Controllo la lista…'))); }) },
          ...(l.enabled ? [{ name: 'Aggiorna adesso', off: state.loading, open: () => { if (!state.loading) change('refresh', { id }, 'Aggiornamento in corso…'); } }] : []),
          { name: 'Altre impostazioni', text: 'Aggiornamento automatico, guida, User-Agent, accesso, gruppi nuovi e regole', open: () => settingsPage(id) },
          ...(state.lists.length > 1 ? [
            ...(at > 0 ? [{ name: 'Sposta su', open: () => shift(l, at, at - 1) }] : []),
            ...(at < state.lists.length - 1 ? [{ name: 'Sposta giù', open: () => shift(l, at, at + 1) }] : []),
          ] : []),
          ...(state.history ? [{ name: 'Cronologia', text: 'Che cosa è cambiato, e tornare a com\'era', open: () => pastPage(id) }] : []),
          { name: 'Togli', open: () => sure('Togliere «' + l.name + '»?', 'Sparisce da questa TV, con le scelte fatte su gruppi e canali.', 'Togli', () => change('remove', { id }, 'Playlist tolta.')) },
        ];
      },
      update() { if (!listOf(id)) closePanel(); },
    });
  }

  const shift = (l, from, to) => change('move', { id: l.id, to }, '«' + l.name + '» è ' + (to < from ? 'più su.' : 'più giù.'));

  /** An attempt that may fail silently, because there is another one after it. */
  async function quietly(loud, send) {
    const ok = await send();
    if (!ok && !loud) say('Riprovo senza https…', false, true);
    return ok;
  }

  function addPage() {
    const home = panel();
    page({
      title: 'Aggiungi una playlist',
      rows: () => [
        { name: 'Link', text: 'Un indirizzo solo: M3U, JSON (W3U, JSPF) o XML (XSPF)', open: () => addForm(home, 'm3u') },
        { name: 'Xtream Codes', text: 'Server, utente e password', open: () => addForm(home, 'xtream') },
        { name: 'Dal telefono o dal computer', text: 'Per incollare un indirizzo lungo invece di scriverlo', open: pair },
      ],
    });
  }

  function addForm(home, kind, given) {
    const xtream = kind === 'xtream';
    if (given) { const all = drafts(); all[kind] = given; store.set(DRAFT, JSON.stringify(all)); }
    const send = async (values) => {
      const known = state.lists.map((l) => l.id), rest = {};
      for (const k of ['name', 'guide', 'username', 'password']) if (values[k]) rest[k] = values[k];
      const add = (data) => change('add', Object.assign({ type: kind }, rest, data), '', 'Controllo la lista…');
      const ok = xtream ? await add({ server: values.server }) : await reach(values.url, (url, end) => quietly(end, () => add({ url })));
      if (!ok) return false;
      // As soon as it is added you go to its groups: it is usually the next thing to do.
      const added = state.lists.find((l) => !known.includes(l.id));
      backTo(home);
      if (added) { home.selected = state.lists.indexOf(added); listPage(added.id); itemsPage(added.id); say('Aggiunta: ' + about(added) + '. Scegli i gruppi da vedere.'); }
      return true;
    };
    const more = [
      { key: 'name', name: 'Nome', max: 60, about: 'Facoltativo: altrimenti lo scelgo io' },
      { key: 'guide', name: 'Guida TV', about: 'Facoltativo: di solito la dice la lista' },
    ];
    const p = form({
      title: xtream ? 'Aggiungi Xtream Codes' : 'Aggiungi un link', note: 'Ciò che scrivi resta, se esci', label: 'Aggiungi', kind, send,
      fields: (xtream
        ? [{ key: 'server', name: 'Server', needed: true, help: 'Per esempio tv.esempio.it:8080' }, { key: 'username', name: 'Utente', needed: true }, { key: 'password', name: 'Password', needed: true, secret: true }]
        : [{
          key: 'url', name: 'Link della playlist', needed: true, help: '«https://» si può omettere: provo io.',
          // A `get.php` link is an Xtream Codes: this way its fields come along.
          typed: (text) => { const login = loginOf(text); if (login) { forget('m3u'); closePanel(); addForm(home, 'xtream', login); say('È un link Xtream Codes: ho riempito io i campi.'); } },
        }]).concat(more),
    });
    // A password found in the link does not stay among the things typed.
    if (given) { const all = drafts(); delete all[kind].password; store.set(DRAFT, JSON.stringify(all)); }
    return p;
  }

  function loginOf(text) {
    let link;
    try { link = new URL(/^[a-z]+:\/\//i.test(text) ? text : 'http://' + text); } catch (e) { return null; }
    const username = link.searchParams.get('username'), password = link.searchParams.get('password');
    return /\/(get|player_api)\.php$/.test(link.pathname) && username && password ? { server: link.origin, username, password } : null;
  }

  function loginPage(id) {
    form({
      title: 'Server, utente e password', note: 'Vuoto = resta com\'era', label: 'Salva', kind: 'login-' + id,
      fields: [
        { key: 'server', name: 'Server', about: 'Se lo cambi, scrivi anche utente e password' }, { key: 'username', name: 'Utente', about: 'Resta quello salvato' },
        { key: 'password', name: 'Password', secret: true, about: 'Resta quella salvata' },
      ],
      send: async (values) => {
        const data = { id };
        for (const k of Object.keys(values)) if (values[k]) data[k] = values[k];
        if (Object.keys(data).length > 1 && !await change('edit', data, 'Salvato.', 'Controllo la lista…')) return false;
        closePanel();
        return true;
      },
    });
  }

  // ----------------------------------------------------- other settings

  const EVERY = [[0, 'Solo a mano'], [60, 'Ogni ora'], [360, 'Ogni 6 ore'], [720, 'Ogni 12 ore'], [1440, 'Ogni giorno'], [10080, 'Ogni settimana']];
  const ACTIONS = { hideGroup: 'Nascondi gruppi', hideChannel: 'Nascondi canali', renameGroup: 'Rinomina gruppi', moveChannel: 'Sposta canali in un gruppo' };
  const MODES = { contains: 'contiene', equals: 'è', regex: 'corrisponde all\'espressione regolare' };
  const everyText = (m) => (EVERY.find((x) => x[0] === m) || [0, 'Ogni ' + (m % 60 ? m + ' minuti' : m / 60 + ' ore')])[1];
  const onGroup = (r) => r.action === 'hideGroup' || r.action === 'renameGroup', targets = (r) => r.action === 'renameGroup' || r.action === 'moveChannel';

  function settingsPage(id) {
    let s = null;
    const read = async () => { try { s = await host.manage('settings', { id }); p.empty = ''; } catch (e) { p.empty = ''; say(reason(e), true); } refresh(); };
    const send = async (action, data, done, wait) => { const ok = await change(action, Object.assign({ id }, data), done || 'Salvato.', wait); if (ok) await read(); return ok; };
    const login = (key, name) => ({ name, text: 'Resta com\'era, se non lo cambi', open: () => type({ name, secret: key !== 'username', max: 200 }, (text) => { if (text) send('edit', { [key]: text }, '', 'Controllo la lista…'); }) });
    const p = page({
      title: 'Altre impostazioni', empty: 'Un momento…',
      get note() { return (listOf(id) || {}).name || ''; },
      rows: () => (!s ? [] : [
        { name: 'Aggiornamento automatico', text: s.updated ? 'Letta il ' + new Date(s.updated).toLocaleString('it-IT', { day: 'numeric', month: 'long', hour: '2-digit', minute: '2-digit' }) : '', right: everyText(s.every), open: () => choose('Aggiornamento automatico', 'La lista si rilegge comunque quando riapri l\'app.', EVERY.map(([m, name]) => [name, () => send('edit', { every: m })]), Math.max(0, EVERY.findIndex((x) => x[0] === s.every))) },
        { name: 'Mostra da soli i gruppi nuovi', text: 'Quelli che la lista aggiungerà più avanti', right: yes(s.fresh), open: () => send('edit', { fresh: !s.fresh }) },
        ...s.guides.map((g) => ({ key: 'guida ' + g.name, name: 'Guida TV', text: g.name, open: g.mine ? () => sure('Togliere questa guida?', g.name + '\nSi torna a quelle indicate dalla lista.', 'Togli', () => send('guides', { remove: g.name }, 'Guida tolta.')) : null })),
        { name: s.guides.some((g) => g.mine) ? 'Cambia guida' : 'Aggiungi una guida', text: 'Il link di una guida XMLTV: vale al posto di quelle della lista', open: () => type({ name: 'Link della guida XMLTV', help: '«https://» si può omettere.' }, (text) => { if (text) send('guides', { url: /^[a-z]+:\/\//i.test(text) ? text : 'https://' + text }); }) },
        { name: 'User-Agent', text: 'Solo se il fornitore ne chiede uno', right: s.agent || 'Quello di Palinsestra', open: () => type({ name: 'User-Agent', value: s.agent, max: 300, help: 'Vuoto = quello di Palinsestra.' }, (text) => { if (text !== s.agent) send('edit', { agent: text }, '', 'Controllo la lista…'); }) },
        ...(s.login ? [login('username', 'Utente'), login('password', 'Password'), login('token', 'Token')] : []),
        { name: 'Regole', text: 'Nascondono, rinominano e spostano da sole a ogni aggiornamento', right: s.rules.length ? String(s.rules.length) : '', open: rulesPage },
      ]),
      update() { if (!listOf(id)) closePanel(); },
    });
    read();

    function rulesPage() {
      page({
        title: 'Regole', note: 'Dalla prima all\'ultima',
        rows: () => s.rules.map((r, i) => ({
          key: String(i), name: ACTIONS[r.action], text: 'Se il ' + (onGroup(r) ? 'gruppo ' : 'nome ') + MODES[r.mode] + ' «' + r.pattern + '»' + (targets(r) ? ' → ' + (r.target || 'nessun gruppo') : ''),
          right: r.enabled === false ? 'Spenta' : '', off: r.enabled === false, open: () => ruleOptions(r, i),
        })).concat([{ key: 'nuova', name: 'Aggiungi una regola', text: 'La lista originale non cambia', open: () => rulePage({ action: 'hideGroup', mode: 'contains', pattern: '' }, -1) }]),
      });
    }

    const save = (edit, done) => { const all = s.rules.slice(); edit(all); return send('rules', { rules: all }, done); };

    function ruleOptions(r, i) {
      choose(ACTIONS[r.action], r.pattern, [
        ['Modifica', () => rulePage(Object.assign({}, r), i)],
        [r.enabled === false ? 'Accendi' : 'Spegni', () => save((all) => { all[i] = Object.assign({}, r, { enabled: r.enabled === false }); })],
        ...(i ? [['Sposta su', () => save((all) => { all.splice(i, 1); all.splice(i - 1, 0, r); }, 'Fatto.')]] : []),
        ['Togli', () => save((all) => { all.splice(i, 1); }, 'Regola tolta.')],
      ], 0);
    }

    function rulePage(r, i) {
      const pick = (title, names, key) => () => choose(title, '', Object.keys(names).map((k) => [names[k], () => { r[key] = k; drawPanel(); }]), Object.keys(names).indexOf(r[key]));
      page({
        title: i < 0 ? 'Regola nuova' : 'Modifica la regola',
        rows: () => [
          { key: 'action', name: 'Che cosa fare', right: ACTIONS[r.action], open: pick('Che cosa fare', ACTIONS, 'action') },
          { key: 'mode', name: onGroup(r) ? 'Se il nome del gruppo' : 'Se il nome del canale', right: MODES[r.mode], open: pick('Confronto', MODES, 'mode') },
          { key: 'pattern', name: 'Testo', text: 'Maiuscole e minuscole sono uguali', right: r.pattern, open: () => type({ name: 'Testo da cercare', value: r.pattern, max: 500 }, (text) => { r.pattern = text; drawPanel(); }) },
          ...(targets(r) ? [{ key: 'target', name: r.action === 'renameGroup' ? 'Nuovo nome' : 'Gruppo', right: r.target || 'Nessun gruppo', open: () => type({ name: 'Nome del gruppo', value: r.target, max: 200 }, (text) => { r.target = text; drawPanel(); }) }] : []),
          { key: 'salva', name: 'Salva', open: async () => { if (!r.pattern) { say('Manca il testo.', true); return; } if (await save((all) => { if (i < 0) all.push(r); else all[i] = r; })) closePanel(); } },
        ],
      });
    }
  }

  function sortName(sort) {
    for (const country of state.orders) for (const [i, o] of country.items.entries()) if (o.sort === sort) return 'LCN ' + (i ? o.name : country.name);
    return 'Come nella lista';
  }

  /** First the country, then "National" or a region; where they are missing it says why. */
  function sortPage(id) {
    const back = panel(), now = () => (listOf(id) || {}).sort;
    const pick = async (sort) => { if (await change('sort', { id, sort }, 'Ordine cambiato.', 'Un momento…')) backTo(back); };
    const row = (o, name) => ({ key: o.sort, name: name || o.name, right: now() === o.sort ? '✓' : '', open: () => pick(o.sort) });
    const p = page({
      title: 'Ordine e numeri dei canali', note: 'LCN = i numeri del digitale terrestre',
      rows: () => [row({ sort: 'list', name: 'Come nella lista' })].concat(state.orders.map((country) => ({
        key: country.name, name: country.name, text: country.items.length > 1 ? 'Nazionale o per regione' : 'Solo nazionale', right: country.items.some((o) => o.sort === now()) ? '✓' : '',
        open: () => {
          const inner = page({
            title: 'Numeri della TV: ' + country.name,
            rows: () => country.items.map((o, i) => row(o, i ? o.name : 'Nazionale')).concat(country.items.length > 1 ? [] : [{ key: 'nota', name: 'Regioni', text: country.note || 'Per questo paese ci sono solo i numeri nazionali.', open: null }]),
          });
          inner.selected = Math.max(0, country.items.findIndex((o) => o.sort === now()));
          drawPanel();
        },
      })), (state.unnumbered || []).map((c) => ({ key: 'senza ' + c.name, name: c.name, text: c.note, right: 'Senza numeri', off: true, open: () => say(c.name + ': ' + c.note) }))),
    });
    p.selected = Math.max(0, p.rows().findIndex((r) => r.right));
    drawPanel();
  }

  // -------------------------------------------------- groups and channels

  /** The groups of a playlist or, with `group`, the channels of that group. */
  function itemsPage(id, group) {
    const channels = group !== undefined, where = (data) => Object.assign({ id }, channels ? { group } : {}, data);
    // What has already been read; huge lists arrive in pieces.
    let items = [], info = null, asked = new Set(), visit = 0, q = '', moving = null;

    async function load(n, again) {
      if (!again && asked.has(n)) return;
      if (again) visit++; else asked.add(n);
      const mine = visit;
      let answer;
      try { answer = await host.manage(channels ? 'channels' : 'groups', where({ q, from: n * PAGE })); } catch (e) {
        asked.delete(n);
        if (mine === visit) { p.empty = ''; say(reason(e), true); redraw(p); }
        return;
      }
      if (mine !== visit) return;
      if (again) { items = []; asked = new Set([n]); }
      const first = !info;
      info = answer;
      items.length = answer.total;
      answer.items.forEach((x, i) => { items[n * PAGE + i] = x; });
      p.empty = q ? 'Nessun risultato.' : 'Qui non c\'è niente.';
      if (answer.name) p.title = answer.name;
      p.find = q || answer.of >= 12 ? search : null;
      if (panel() === p) $('panel-find').hidden = !p.find;
      // It begins from the first entry, not from the commands before it.
      if (first) p.selected = commands().length;
      redraw(p);
    }
    const page0 = () => Math.floor(Math.max(0, p.selected - commands().length) / PAGE);
    const search = (text) => { q = p.text = text; info = null; p.empty = 'Un momento…'; items = []; return load(0, true); };

    function commands() {
      if (!info || moving || info.of < 2) return [];
      const all = (shown) => () => {
        const act = () => change('show', where({ q, shown }), shown ? 'Gruppi visibili.' : 'Gruppi nascosti.');
        if (q) act(); else sure(shown ? 'Mostrare tutti i gruppi?' : 'Nascondere tutti i gruppi?', 'Le scelte fatte finora si perdono.', shown ? 'Mostra tutti' : 'Nascondi tutti', act);
      };
      return [
        ...(channels ? [] : [{ key: '+tutti', name: q ? 'Mostra i trovati' : 'Mostra tutti', open: all(true) }, { key: '+nessuno', name: q ? 'Nascondi i trovati' : 'Nascondi tutti', open: all(false) }]),
        ...(q ? [{ key: '+cerca', name: 'Togli la ricerca', open: () => { $('panel-input').value = ''; search(''); } }]
          : [{ key: '+ordine', name: 'Ordine originale', open: () => sure('Tornare all\'ordine originale?', 'Gli spostamenti fatti qui si perdono.', 'Ordine originale', () => { undo = null; change('place', where({ reset: true }), 'Ordine originale.'); }) }]),
      ];
    }

    /** The entry at place `i`, counting the one being moved. */
    function at(i) {
      let n = i;
      if (moving) {
        if (i === moving.to) return moving.item;
        if (i > moving.to) n--;
        if (n >= moving.from) n++;
      }
      if (!items[n]) load(Math.floor(n / PAGE));
      return items[n];
    }

    async function moveTo(item, from, to) {
      const back = q ? null : where({ key: item.key, to: from });
      if (!q) { items.splice(from, 1); items.splice(to < 0 ? items.length : to, 0, item); }
      if (await change('place', where({ key: item.key, to }), 'Spostato «' + item.name + '».' + (back ? ' Per annullare: →' : ''))) undo = back && { text: 'Annulla: «' + item.name + '» dov\'era', data: back };
    }

    function start(item, i) { moving = { item, from: i, to: i }; p.selected = i; drawPanel(); }
    function end(keep) {
      const { item, from, to } = moving;
      moving = null;
      p.selected = commands().length + (keep ? to : from);
      drawPanel();
      if (keep && to !== from) moveTo(item, from, to);
    }

    function toggle(item) {
      visit++; // a read started earlier would say how it was
      item.shown = !item.shown;
      if (!channels) info.shown += item.shown ? 1 : -1;
      drawPanel();
      change('show', where({ key: item.key, shown: item.shown }));
    }

    function options(item, from) {
      const c = channels && findChannel(item.key);
      const list = [
        ...(channels ? (c ? [['▶ Guarda', () => play(c)]] : []) : [...(item.shown ? [['Canali del gruppo', () => itemsPage(id, item.key)]] : []), [item.shown ? 'Nascondi' : 'Mostra', () => toggle(item)]]),
        ...(c && c.variants ? [['Versione… (' + c.variants.length + ')', () => choose('Versione da usare', c.name, c.variants.map((v) => [v.name + (v.geo ? ' · bloccato per Paese' : ''), () => { setVersion(c, v.id); say('Fatto.'); }]), versionOf(c))]] : []),
        ...(channels ? [
          [item.shown === false ? 'Mostra' : 'Nascondi', () => toggle(item)],
          ...(item.shown === false ? [] : [['Numero…', () => type({ name: 'Numero di ' + item.name, value: item.number ? String(item.number) : '', max: 5, replace: true, help: 'Vuoto = quello della lista. Un numero sta su un canale solo.' }, (text) => {
            if (text && !/^\d+$/.test(text)) say('Serve un numero.', true); else change('number', where({ key: item.key, number: text ? Number(text) : null }), 'Salvato.');
          })]]),
        ] : []),
        ...(q ? [] : [['⇅ Sposta con le frecce', () => start(item, from)]]),
        ...(from > 0 || q ? [['Porta in cima', () => moveTo(item, from, 0)]] : []),
        ...(from < items.length - 1 || q ? [['Porta in fondo', () => moveTo(item, from, -1)]] : []),
        ...(hasVpn() ? [['⇄ Passa da…', () => chooseWay(item.name, channels ? 'Come il gruppo' : 'Come la playlist', item.vpn, (way) => change('vpn', Object.assign(where({ key: item.key }), { do: 'rule', of: channels ? 'channel' : 'group' }, way), 'Fatto.'))]] : []),
        ...(undo ? [[undo.text, async () => { const { data } = undo; undo = null; await change('place', data, 'Rimesso dov\'era.'); }]] : []),
      ];
      choose(item.name, channels ? wayOf(item) : join(channelsOf(item.count), item.shown ? 'visibile' : 'nascosto', wayOf(item)), list, 0);
    }

    const p = page({
      title: channels ? group : 'Gruppi e canali',
      get note() { return !info ? '' : q ? count(info.total, 'trovato', 'trovati') : channels ? channelsOf(info.of) : info.shown.toLocaleString('it-IT') + ' visibili su ' + info.of.toLocaleString('it-IT'); },
      filter: true, find: null, placeholder: 'Cerca', empty: 'Un momento…',
      rows: () => [],
      count: () => (info ? commands().length + items.length : 0),
      row(i) {
        const top = commands();
        if (i < top.length) return top[i];
        const x = at(i - top.length);
        if (!x) return null;
        const held = !!moving && x === moving.item;
        return channels
          ? { key: x.key, name: (x.number === null || x.number === undefined ? '' : x.number + '  ') + x.name, text: join(x.geo && 'bloccato per Paese', x.variants > 1 && x.variants + ' versioni', x.nolcn && 'senza numero LCN', wayOf(x)), right: held ? '⇅' : x.shown === false ? 'Nascosto' : '', off: x.shown === false, moving: held }
          : { key: 'g' + x.key, name: x.name, text: join(channelsOf(x.count), wayOf(x)), right: held ? '⇅' : x.shown ? '✓ Visibile' : 'Nascosto', off: !x.shown, moving: held };
      },
      open(i) {
        const top = commands();
        if (i < top.length) { top[i].open(); return; }
        const x = at(i - top.length);
        if (x) if (channels) options(x, i - top.length); else toggle(x);
      },
      key(key) {
        if (moving) {
          const step = { up: -1, down: 1, pageUp: -8, pageDown: 8 }[key];
          if (step) { moving.to = Math.max(0, Math.min(items.length - 1, moving.to + step)); p.selected = moving.to; } else if (key === 'ok') end(true); else if (key === 'back' || key === 'left') end(false);
          return true;
        }
        const i = p.selected - commands().length;
        if (key !== 'right' || i < 0 || !at(i)) return false;
        options(at(i), i);
        return true;
      },
      hints() {
        if (moving) return '↑ ↓ sposta · CH+ CH− di 8 posti · OK lascia qui · Indietro annulla';
        if (this.selected < commands().length) return 'OK scegli · ↓ ' + (channels ? 'canali' : 'gruppi') + ' · Indietro torna';
        return (channels ? 'OK sposta, nascondi, numero e altre scelte' : 'OK mostra o nasconde · → canali, sposta e altre scelte') + ' · CH+ CH− pagina · Indietro torna';
      },
      update() {
        const l = listOf(id);
        if (!l || !l.enabled) { closePanel(); return; }
        if (!moving) load(page0(), true);
      },
    });
    load(0);
  }

  /** The channel in the TV's list, even if it is another one's version. */
  const findChannel = (id) => channels.find((c) => c.id === id || (c.variants && c.variants.some((v) => v.id === id)));

  // ------------------------------------------------------------------ VPN

  const vpnState = (p) => ({ off: state.vpn.on ? 'Non ci passa ancora nulla' : 'Spenta', idle: 'Pronta: si collega da sola quando serve', connecting: 'Si collega…', up: 'Collegata' })[p.state] || p.problem || 'Non risponde';
  const vpn = (data, done, wait) => change('vpn', data, done, wait);

  function vpnPage() {
    page({
      title: 'VPN', note: 'Valgono solo per Palinsestra',
      rows() {
        const v = state.vpn;
        if (!v) return [];
        const any = v.profiles.length > 0;
        return [
          ...(any ? [
            { name: 'VPN accese', right: yes(v.on), open: () => vpn({ do: 'general', on: !v.on }) },
            { name: 'Tutto il resto passa da', text: 'Ciò che non ha una scelta sua', right: vpnName(v.everything), open: () => chooseWay('Tutto ciò che non ha una scelta sua', null, v.everything, (way) => vpn({ do: 'general', everything: way.vpn }, 'Fatto.')) },
            { name: 'Cerca da sola la VPN giusta', text: 'Se un canale non è disponibile da qui', right: yes(v.auto), open: () => (v.auto ? vpn({ do: 'general', auto: false }) : sure('Trova da sola la VPN giusta', 'Usala solo per i canali che hai il diritto di vedere anche da qui, per esempio con il tuo abbonamento mentre sei in viaggio.', 'Accendi', () => vpn({ do: 'general', auto: true }))) },
          ] : []),
          ...v.profiles.map((p) => ({ key: p.id, name: p.name, text: join(p.kind, vpnState(p)), right: p.country.toUpperCase(), open: () => oneVpn(p.id) })),
          { name: 'Aggiungi una VPN', text: any ? '' : 'Serve il file .ovpn o .conf del tuo servizio VPN', open: addVpn },
          ...v.rules.map((r) => ({ key: 'r' + r.target, name: r.label, text: 'Passa da: ' + vpnName(r.vpn) + (r.auto ? ', trovata da sola' : ''), open: () => sure('Togliere questa scelta?', r.label + ': ' + vpnName(r.vpn), 'Togli la scelta', () => vpn({ do: 'drop', target: r.target }, 'Scelta tolta.')) })),
        ];
      },
      update() { if (!state.vpn) closePanel(); },
    });
  }

  function oneVpn(id) {
    page({
      get title() { return (vpnOf(id) || {}).name || 'VPN'; },
      get note() { const p = vpnOf(id); return p ? join(p.kind, vpnState(p)) : ''; },
      rows() {
        const p = vpnOf(id);
        if (!p) return [];
        return [
          { name: 'Prova', text: 'Si collega adesso e dice se va', open: () => vpn({ do: 'test', vpn: id }, 'La VPN «' + p.name + '» funziona.', 'Mi collego a «' + p.name + '»…') },
          { name: 'Se cade, ferma i canali', text: 'Invece di usare la rete normale', right: yes(p.block), open: () => vpn({ do: 'set', vpn: id, block: !p.block }) },
          { name: 'Paese', text: 'Serve per scegliere da sola la VPN giusta', right: p.country.toUpperCase(), open: () => type({ name: 'Paese (sigla di due lettere, per esempio CH)', value: p.country.toUpperCase(), max: 2 }, (country) => vpn({ do: 'set', vpn: id, country }, 'Salvato.')) },
          ...(p.login ? [{
            name: 'Utente e password',
            open: () => form({
              title: 'Utente e password', note: p.name, label: 'Salva', kind: 'vpn-' + id,
              fields: [{ key: 'username', name: 'Utente', needed: true }, { key: 'password', name: 'Password', needed: true, secret: true }],
              send: async (values) => { if (!await vpn(Object.assign({ do: 'login', vpn: id }, values), 'Salvato.')) return false; closePanel(); return true; },
            }),
          }] : []),
          { name: 'Togli', open: () => sure('Togliere «' + p.name + '»?', 'Spariscono anche le scelte che la usano.', 'Togli', () => vpn({ do: 'remove', vpn: id }, 'VPN tolta.')) },
        ];
      },
      update() { if (!vpnOf(id)) closePanel(); },
    });
  }

  function addVpn() {
    const back = panel();
    page({
      title: 'Aggiungi una VPN',
      rows: () => [
        { name: 'Dal telefono o dal computer', text: 'Il modo più comodo: scegli il file, o incolli il testo', open: pair },
        {
          name: 'Da un indirizzo web', text: 'Se il file .ovpn o .conf si scarica da un link',
          open: () => form({
            title: 'Aggiungi una VPN', note: 'Le app della TV non possono leggere le chiavette USB', label: 'Aggiungi', kind: 'vpn',
            fields: [
              { key: 'url', name: 'Link del file .ovpn o .conf', needed: true, help: '«https://» si può omettere: provo io.' }, { key: 'name', name: 'Nome', max: 60, about: 'Per esempio Svizzera' },
              { key: 'username', name: 'Utente', about: 'Solo se il servizio lo chiede' }, { key: 'password', name: 'Password', secret: true, about: 'Solo se il servizio la chiede' },
            ],
            send: async (values) => {
              const name = values.name || decodeURIComponent(values.url.split(/[?#]/)[0].split('/').pop()).replace(/\.(ovpn|conf)$/i, '').slice(0, 60);
              const ok = await reach(values.url, (url, end) => quietly(end, () => vpn(Object.assign({ do: 'add' }, values, { url, name }), 'VPN aggiunta: adesso scegli che cosa ci passa.', 'Scarico e controllo la configurazione…')));
              if (ok) backTo(back);
              return ok;
            },
          }),
        },
      ],
    });
  }

  // -------------------------------------------------------------- history

  function when(at) {
    const d = new Date(at), today = new Date(), time = d.toLocaleTimeString('it-IT', { hour: '2-digit', minute: '2-digit' });
    const days = Math.round((new Date(today).setHours(0, 0, 0, 0) - new Date(d).setHours(0, 0, 0, 0)) / 86400000);
    if (days < 2) return (days === 1 ? 'Ieri, ' : 'Oggi, ') + time;
    return d.toLocaleDateString('it-IT', { day: 'numeric', month: 'long', year: d.getFullYear() === today.getFullYear() ? undefined : 'numeric' }) + ', ' + time;
  }

  /** Versions of playlist `id` or, without it, of the order of them all. */
  function pastPage(id) {
    const of = (data) => Object.assign(id ? { id } : {}, data);
    let items = null;
    async function load() {
      try { items = (await host.manage('history', of())).items; } catch (e) { say(reason(e), true); items = items || []; }
      p.empty = 'Ancora nessuna modifica: da qui in poi si tiene ogni versione.';
      redraw(p);
    }
    const p = page({
      get title() { return id ? 'Cronologia di «' + (listOf(id) || {}).name + '»' : 'Cronologia dell\'ordine'; },
      note: 'Ripristinare non cancella niente',
      empty: 'Un momento…',
      rows: () => (items || []).map((v) => ({
        key: String(v.id), name: v.name || v.title, right: v.current ? 'Attuale' : v.name ? '★' : '',
        text: join(when(v.at), v.author || (v.auto && 'automatica'), v.name && v.title, v.labels.slice(1).join(', ')),
        open: () => options(v),
      })),
      hints: () => 'OK confronta, ripristina, dai un nome · Indietro torna',
      update() { if (id && !listOf(id)) closePanel(); else load(); },
    });

    function options(v) {
      const title = (v.name || v.title) + ' · ' + when(v.at);
      choose(title, v.current ? 'È la versione di adesso.' : '', [
        ...(v.current ? [] : [['Che cosa è cambiato da allora', () => diff(v)], ['Ripristina', () => ask(v)]]),
        [v.name ? 'Cambia nome' : 'Dai un nome', () => type({ name: 'Nome della versione', value: v.name || '', max: 60, help: 'Una versione con un nome non si cancella mai da sola. Vuoto = toglie il nome.' }, (name) => change('keep', of({ version: v.id, name }), 'Salvato.'))],
        ['Chiudi', null],
      ], 0);
    }

    const ask = (v) => sure('Ripristinare questa versione?', when(v.at) + '\nSi aggiunge una versione: potrai tornare a quella di adesso.', 'Ripristina', () => change('restore', of({ version: v.id }), 'Ripristinata.', 'Un momento…').then((ok) => { if (ok) backTo(p); }));

    async function diff(v) {
      let answer;
      try { answer = await host.manage('compare', of({ version: v.id })); } catch (e) { say(reason(e), true); return; }
      const signs = { added: '＋ ', removed: '－ ', changed: '✎ ', moved: '⇅ ' };
      page({
        title: 'Che cosa è cambiato', note: 'Dalla versione di ' + when(v.at).toLowerCase() + ' a quella di adesso', empty: 'È uguale a quella di adesso.',
        rows: () => (answer.total ? [{ key: '+', name: 'Ripristina la versione di allora', open: () => ask(v) }] : []).concat(answer.items.map((c, i) => ({ key: 'c' + i, name: signs[c.kind] + c.title, text: c.detail || '' }))),
      });
    }
    load();
  }

  // --------------------------------------------------------------- devices

  function devicesPage() {
    page({
      title: 'Telefoni, computer e app collegati', note: 'Gestiscono queste playlist da fuori',
      rows: () => [{ key: '+', name: 'Collega un dispositivo', text: 'Mostra l\'indirizzo da aprire e il codice', open: pair }].concat(
        state.devices.map((d) => ({
          key: d.id, name: d.name, text: d.app ? 'App Palinsestra: se lì hai acceso la sincronia, tiene uguali le playlist' : 'Dal browser',
          open: () => sure('Scollegare «' + d.name + '»?', 'Per gestire di nuovo le playlist servirà un codice nuovo.', 'Scollega', () => change('unpair', { id: d.id }, 'Scollegato.')),
        })),
        state.devices.length > 1 ? [{ key: '-', name: 'Scollega tutti', open: () => sure('Scollegare tutti i dispositivi?', '', 'Scollega tutti', () => change('unpair', {}, 'Nessun dispositivo collegato.')) }] : [],
      ),
    });
  }

  async function pair() {
    say('Un momento…', false, true);
    try {
      const { urls, code } = await host.pair();
      say('');
      pairing = host.devices().length;
      choose('Codice: ' + code.slice(0, 3) + ' ' + code.slice(3), 'Collega l\'altro dispositivo alla stessa rete della TV, inquadra il codice QR o apri nel browser\n' + urls.join('  o  ') + '\ne scrivi il codice. Serve solo la prima volta.\nDall\'app Palinsestra: «TV e altri dispositivi».', [['Chiudi', null]], 0, {
        code: urls[0],
        closed: () => { pairing = null; host.stopPairing().catch(() => {}); },
      });
    } catch (e) { say(reason(e), true); }
  }

  // ----------------------------------------------------------------- hooks

  function open() {
    say('');
    home();
    look();
  }

  window.palinsestraManage = {
    open,
    /** Lists, devices or VPNs changed, from here or from outside. */
    changed({ devices }) {
      if (pairing !== null && devices.length > pairing) { closeChoice(); say('Collegato: ora puoi gestire le liste anche da lì.'); }
      look();
    },
  };
  if (location.hash === '#manage') { history.replaceState(null, '', 'tv.html'); open(); }
})();
