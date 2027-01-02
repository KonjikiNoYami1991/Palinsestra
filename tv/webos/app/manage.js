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
  const PAGE = 200, DRAFT = 'palinsestra-draft', NORMAL = T('Normal network', 'Rete normale');
  let state = null, queue = Promise.resolve(), pending = 0, timer = null;
  let undo = null;     // the last move: { text, action, data }
  let pairing = null;  // the code is showing: how many devices there were before
  // The version number is in appinfo.json, next to the page.
  let version = '';
  try {
    const x = new XMLHttpRequest();
    x.open('GET', 'appinfo.json');
    x.onload = () => { try { version = String(JSON.parse(x.responseText).version || ''); } catch (e) { /* it stays empty */ } };
    x.send();
  } catch (e) { /* it stays empty */ }

  const count = (n, one, many) => (n === 1 ? '1 ' + one : n.toLocaleString(T('en-GB', 'it-IT')) + ' ' + many);
  const channelsOf = (n) => count(n, T('channel', 'canale'), T('channels', 'canali'));
  const listOf = (id) => state && state.lists.find((l) => l.id === id);
  const hasVpn = () => !!state && !!state.vpn && state.vpn.profiles.length > 0;
  const vpnOf = (id) => state.vpn.profiles.find((p) => p.id === id);
  const vpnName = (id) => (id && vpnOf(id) ? 'VPN ' + vpnOf(id).name : T('normal network', 'rete normale'));
  const wayOf = (x) => (x.vpn === undefined || !hasVpn() ? '' : '⇄ ' + vpnName(x.vpn));
  const join = (...parts) => parts.filter(Boolean).join(' · ');

  function about(l) {
    if (!l.enabled) return T('Off', 'Spenta');
    if (l.error) return l.error;
    if (l.pending) return T('Waiting: choose what to import', 'In attesa: scegli che cosa importare');
    if (l.count === null) return state.loading ? T('Loading…', 'Si sta caricando…') : T('Not loaded yet', 'Non ancora caricata');
    return channelsOf(l.count);
  }

  // ------------------------------------------------------------ requests

  /** With parental control on, what opens or shows channels takes the PIN first. */
  let unlocking = null;
  async function manage(action, data) {
    try { return await host.manage(action, data); } catch (e) {
      if (!e.locked) throw e;
      if (!unlocking) unlocking = new Promise((done, failed) => parental.unlock(T('The PIN is needed to manage the playlists.', 'Serve il PIN per gestire le playlist.'), done, () => failed(e)));
      try { await unlocking; } finally { unlocking = null; }
      return host.manage(action, data);
    }
  }

  const reason = (e) => (e.status ? e.message : T('The app\'s internal service does not start: close and reopen Palinsestra.', 'Il servizio interno dell\'app non parte: chiudi e riapri Palinsestra.'));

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
      try { adopt(await manage(action, data)); say(done || ''); return true; } catch (e) { say(reason(e), true); return false; } finally { pending--; }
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
        const now = await manage('state');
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
      hints: () => T('OK choose · Back returns', 'OK scegli · Indietro torna'),
      shown() { if (this.stale) { this.stale = false; if (this.update) this.update(); } },
    }, Object.getOwnPropertyDescriptors(p));
    openPanel(found);
    return found;
  }

  /** Goes back to `p`, closing the pages opened from there. */
  function backTo(p) { while (panels.includes(p) && panel() !== p) closePanel(); }

  function sure(title, text, yes, act) { choose(title, text, [[T('Cancel', 'Annulla'), null], [yes, act]], 0); }

  const yes = (on) => (on ? T('✓ Yes', '✓ Sì') : 'No');

  /** "Goes through". `now` undefined = no choice of its own; `inherit` the entry for that case.
  */
  function chooseWay(name, inherit, now, send) {
    const options = (inherit ? [[inherit, () => send({ inherit: true })]] : []).concat([[NORMAL, () => send({ vpn: null })]], state.vpn.profiles.map((p) => ['VPN ' + p.name, () => send({ vpn: p.id })]));
    const at = now === undefined ? 0 : (inherit ? 1 : 0) + (now ? 1 + state.vpn.profiles.findIndex((p) => p.id === now) : 0);
    choose(T('Goes through…', 'Passa da…'), name + (state.vpn.on ? '' : T('\nThe VPNs are off now: the choice applies when they are turned on again.', '\nLe VPN adesso sono spente: la scelta vale quando si riaccendono.')), options, Math.max(0, at));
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
    button(T('Done', 'Fatto'), () => close(input.value));
    if (field.secret) button(T('Show', 'Mostra'), (e) => { const shown = input.type === 'text'; input.type = shown ? 'password' : 'text'; e.target.textContent = shown ? T('Show', 'Mostra') : T('Hide', 'Nascondi'); });
    button(T('Clear', 'Svuota'), () => { input.value = ''; input.focus(); });
    button(T('Cancel', 'Annulla'), () => close(null));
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
      if (missing() >= 0) { p.selected = missing(); drawPanel(); say(T('Missing: ', 'Manca: ') + fields[missing()].name + '.', true); return; }
      busy = true;
      const ok = await send(values).catch((e) => { say(reason(e), true); return false; });
      busy = false;
      if (ok) forget(kind);
    };
    const p = page({
      title, note,
      rows: () => fields.map((f, i) => ({
        key: f.key, name: f.name, text: f.secret && values[f.key] ? '•'.repeat(Math.min(12, values[f.key].length)) : values[f.key] || (f.needed ? T('To be typed', 'Da scrivere') : f.about || T('Optional', 'Facoltativo')),
        open: () => type(Object.assign({}, f, { value: values[f.key] }), (text) => {
          values[f.key] = text;
          keep();
          // Moves on by itself: to the next field needed, or to the button.
          p.selected = !text ? i : missing() >= 0 ? missing() : fields.length;
          drawPanel();
          if (f.typed) f.typed(text, values);
        }),
      })).concat({ key: 'invia', name: label, open: submit }),
      hints() { return (this.selected < fields.length ? T('OK type', 'OK scrivi') : T('OK confirm', 'OK conferma')) + T(' · Back returns', ' · Indietro torna'); },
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

  /** Playlists to turn on or off or remove together. */
  function severalLists() {
    const turn = (on) => async (all) => { for (const l of all) if (!await change('edit', { id: l.id, enabled: on }, on ? T('Playlists on.', 'Playlist accese.') : T('Playlists off.', 'Playlist spente.'))) return; };
    openSeveral(T('Select several playlists', 'Scegli più playlist'), state.lists.map((l) => ({ id: l.id, name: l.name, text: about(l), on: l.enabled })), [
      { name: T('Turn on', 'Accendi'), on: (l) => !l.on, act: turn(true) },
      { name: T('Turn off', 'Spegni'), on: (l) => l.on, act: turn(false) },
      {
        name: T('Remove', 'Togli'), act: async (all) => { for (const l of all) if (!await change('remove', { id: l.id }, T('Playlists removed.', 'Playlist tolte.'))) return; },
        ask: (all) => [T('Remove ', 'Togliere ') + count(all.length, 'playlist', T('playlists', 'playlist')) + '?', all.map((l) => l.name).slice(0, 8).join(', ') + (all.length > 8 ? '…' : '') + T('\nThe choices made on groups and channels and the history go too: they cannot be recovered.', '\nSpariscono anche le scelte su gruppi e canali e la cronologia: non si recuperano.')],
      },
    ]);
  }

  function home() {
    page({
      title: T('Manage', 'Gestisci'),
      get note() { return state ? count(state.lists.length, 'playlist', 'playlist') : ''; },
      rows: () => (!state ? [] : state.lists.map((l) => ({ key: l.id, name: l.name, text: join(about(l), l.where, wayOf(l)), off: !l.enabled, open: () => listPage(l.id) })).concat([
        { key: 'aggiungi', name: T('Add a playlist', 'Aggiungi una playlist'), text: state.lists.length ? '' : T('Palinsestra contains no channels: a legal list of yours is needed', 'Palinsestra non contiene canali: serve una tua lista legale'), open: addPage },
        ...(state.lists.length ? [{ key: 'aggiorna', name: state.loading ? T('Updating…', 'Aggiornamento in corso…') : T('Update all', 'Aggiorna tutte'), off: state.loading, open: () => { if (!state.loading) change('refresh', {}); } }] : []),
        ...(state.lists.length > 1 ? [{ key: 'più', name: T('Select several playlists', 'Scegli più playlist'), text: T('To turn them on or off or remove them together', 'Per accenderle, spegnerle o toglierle insieme'), open: severalLists }] : []),
        ...(state.vpn ? [{ key: 'vpn', name: '⇄ VPN', right: hasVpn() ? (state.vpn.on ? T('On', 'Accese') : T('Off', 'Spente')) : '', open: vpnPage }] : []),
        ...(state.history && state.lists.length > 1 ? [{ key: 'cronologia', name: T('History of the order of the playlists', 'Cronologia dell\'ordine delle playlist'), open: () => pastPage() }] : []),
        { key: 'parentale', name: '⚿ ' + T('Parental control', 'Controllo parentale'), text: T('Channels, groups and playlists that take a PIN', 'Canali, gruppi e playlist che chiedono un PIN'), right: state.parental.off ? '' : T('On', 'Acceso'), open: () => parental.open() },
        { key: 'dispositivi', name: T('Manage from your phone or computer', 'Gestisci dal telefono o dal computer'), right: state.devices.length ? count(state.devices.length, T('linked', 'collegato'), T('linked', 'collegati')) : '', open: () => (state.devices.length ? devicesPage() : pair()) },
        { key: 'risparmio', name: T('Data saving', 'Risparmio dati'), text: T('For slow or metered lines: a lighter picture, fewer stops', 'Per le linee lente o a consumo: immagine più leggera, meno blocchi'), right: saver.name(), open: () => saver.choice(() => drawPanel()) },
        { key: 'tasti', name: T('Keys of the remote control', 'Tasti del telecomando'), text: T('What OK, the arrows and the others do while you watch a channel', 'Che cosa fanno OK, le frecce e gli altri mentre guardi un canale'), open: () => remote.page() },
        { key: 'server', name: T('Use a Palinsestra server', 'Usa un server Palinsestra'), open: () => { stop(); host.settings(); } },
        {
          key: 'versione', name: T('Version and updates', 'Versione e aggiornamenti'), right: version,
          open: () => choose(T('Version and updates', 'Versione e aggiornamenti'), T('Installed version: ', 'Versione installata: ') + (version || T('unknown', 'non si sa')) + T('\n\nOn the TV Palinsestra does not update itself and cannot check for a new version. To update it install the new file over this one, from the computer or the server, with “Install on a TV or a phone”. Lists and choices stay.', '\n\nSulla TV Palinsestra non si aggiorna da sola e non può controllare se c\'è una versione nuova. Per aggiornarla installa il file nuovo sopra questa, dal computer o dal server, con «Installa su una TV o un telefono». Liste e scelte restano.'), [[T('Got it', 'Ho capito'), null]], 0),
        },
        ...(state.worldlive ? [{ key: 'addon', name: T('WorldLiveTV add-on', 'Addon WorldLiveTV'), text: T('Its version, updating it and going back', 'La sua versione, aggiornarlo e tornare indietro'), open: addonPage }] : []),
      ])),
      empty: T('One moment…', 'Un momento…'),
      closed: () => { clearTimeout(timer); if (state && !state.lists.length) host.settings(); },
      hints: () => T('OK opens · Back returns to the channels', 'OK apre · Indietro torna ai canali'),
    });
  }

  function listPage(id) {
    const edit = (data, done, wait) => change('edit', Object.assign({ id }, data), done, wait);
    /** Changes a field; empty = it stays as it is. */
    const ask = (field, key, wait) => type(field, (text) => { if (text && text !== field.value) edit({ [key]: text }, T('Saved.', 'Salvato.'), wait); });
    page({
      get title() { return (listOf(id) || {}).name || 'Playlist'; },
      get note() { const l = listOf(id); return l ? join(l.type === 'xtream' ? 'Xtream Codes' : l.worldlive ? 'WorldLiveTV' : 'M3U', about(l), l.where) : ''; },
      rows() {
        const l = listOf(id);
        if (!l) return [];
        const at = state.lists.indexOf(l);
        return [
          ...(l.enabled ? [{ key: 'importa', name: T('Choose what to import', 'Scegli che cosa importare'), text: T('Groups and single channels, many at a time', 'Gruppi e singoli canali, tanti alla volta'), open: () => importPage(id) }] : []),
          ...(l.enabled && !l.pending ? [{ name: T('Groups and channels', 'Gruppi e canali'), text: T('What you see, and in what order', 'Che cosa si vede, e in che ordine'), open: () => itemsPage(id) }] : []),
          { name: T('On', 'Accesa'), right: yes(l.enabled), open: () => edit({ enabled: !l.enabled }) },
          ...(l.enabled ? [{ name: T('Order and numbers of the channels', 'Ordine e numeri dei canali'), right: sortName(l.sort), open: () => sortPage(id) }] : []),
          ...(l.enabled && hasVpn() ? [{
            name: T('Goes through', 'Passa da'), right: l.vpn === undefined ? T('Like everything else', 'Come tutto il resto') : vpnName(l.vpn),
            open: () => chooseWay(l.name, T('Like everything else (', 'Come tutto il resto (') + vpnName(state.vpn.everything) + ')', l.vpn, (way) => change('vpn', Object.assign({ do: 'rule', of: 'playlist', id }, way), T('Done.', 'Fatto.'))),
          }] : []),
          { name: T('Name', 'Nome'), right: l.name, open: () => ask({ name: T('Playlist name', 'Nome della playlist'), value: l.name, max: 60 }, 'name') },
          l.type === 'xtream'
            ? { name: T('Server, user and password', 'Server, utente e password'), text: T('The saved ones cannot be read back', 'Quelli salvati non si possono rileggere'), open: () => loginPage(id) }
            : l.worldlive && state.worldlive ? { name: T('Lists and groups of WorldLiveTV', 'Liste e gruppi di WorldLiveTV'), text: T('Which ones are in this playlist', 'Quali stanno in questa playlist'), open: () => worldPage(null, id) }
            : { name: T('Playlist link', 'Link della playlist'), text: T('The saved one cannot be read back', 'Quello salvato non si può rileggere'), open: () => type({ name: T('New link of the playlist', 'Link nuovo della playlist'), help: T('Empty = the previous one stays. “https://” can be left out.', 'Vuoto = resta quello di prima. «https://» si può omettere.') }, (text) => { if (text) reach(text, (url, end) => quietly(end, () => edit({ url }, T('Saved.', 'Salvato.'), T('Checking the list…', 'Controllo la lista…')))); }) },
          ...(l.enabled ? [{ name: T('Update now', 'Aggiorna adesso'), off: state.loading, open: () => { if (!state.loading) change('refresh', { id }, T('Updating…', 'Aggiornamento in corso…')); } }] : []),
          { name: T('Other settings', 'Altre impostazioni'), text: T('Automatic update, guide, User-Agent, login, new groups and rules', 'Aggiornamento automatico, guida, User-Agent, accesso, gruppi nuovi e regole'), open: () => settingsPage(id) },
          ...(state.lists.length > 1 ? [
            ...(at > 0 ? [{ name: T('Move up', 'Sposta su'), open: () => shift(l, at, at - 1) }] : []),
            ...(at < state.lists.length - 1 ? [{ name: T('Move down', 'Sposta giù'), open: () => shift(l, at, at + 1) }] : []),
          ] : []),
          ...(state.history ? [{ name: T('History', 'Cronologia'), text: T('What changed, and going back to how it was', 'Che cosa è cambiato, e tornare a com\'era'), open: () => pastPage(id) }] : []),
          { name: T('Remove', 'Togli'), open: () => sure(T('Remove “', 'Togliere «') + l.name + T('”?', '»?'), T('It disappears from this TV, with the choices made on groups and channels.', 'Sparisce da questa TV, con le scelte fatte su gruppi e canali.'), T('Remove', 'Togli'), () => change('remove', { id }, T('Playlist removed.', 'Playlist tolta.'))) },
        ];
      },
      update() { if (!listOf(id)) closePanel(); },
    });
  }

  const shift = (l, from, to) => change('move', { id: l.id, to }, T('“', '«') + l.name + T('” is ', '» è ') + (to < from ? T('further up.', 'più su.') : T('further down.', 'più giù.')));

  /** An attempt that may fail silently, because there is another one after it. */
  async function quietly(loud, send) {
    const ok = await send();
    if (!ok && !loud) say(T('Trying again without https…', 'Riprovo senza https…'), false, true);
    return ok;
  }

  function addPage() {
    const home = panel();
    page({
      title: T('Add a playlist', 'Aggiungi una playlist'),
      rows: () => [
        { name: 'Link', text: T('A single address: M3U, JSON (W3U, JSPF) or XML (XSPF)', 'Un indirizzo solo: M3U, JSON (W3U, JSPF) o XML (XSPF)'), open: () => addForm(home, 'm3u') },
        { name: 'Xtream Codes', text: T('Server, user and password', 'Server, utente e password'), open: () => addForm(home, 'xtream') },
        { name: T('YouTube channel', 'Canale YouTube'), text: T('Its live stream and latest videos, with the official player', 'La diretta e gli ultimi video, col lettore ufficiale'), open: () => addForm(home, 'youtube') },
        ...(state.worldlive ? [{ name: 'WorldLiveTV', text: T('The channels of the WorldLiveTV project: you only tick lists and groups', 'I canali del progetto WorldLiveTV: spunti soltanto liste e gruppi'), open: () => worldPage(home) }] : []),
        { name: T('From your phone or computer', 'Dal telefono o dal computer'), text: T('To paste a long address instead of typing it', 'Per incollare un indirizzo lungo invece di scriverlo'), open: pair },
      ],
    });
  }

  /** Version and updates of the WorldLiveTV add-on: same texts as app/lib/src/ui/addon_section.dart. */
  async function addonPage() {
    let now = null, busy = true, again = null;
    const run = async (data, wait, done) => {
      clearTimeout(again);
      busy = true;
      if (wait) say(wait, false, true);
      try { now = await manage('addon', data); if (wait) say(done ? done() : ''); } catch (e) {
        // The failed check is written down: version and time are still shown.
        if (data.do) try { now = await manage('addon', {}); } catch (x) { /* the reason is said below */ }
        say(reason(e), true);
      }
      busy = false;
      if (!panels.includes(p)) return;
      if (now && now.updating) again = setTimeout(() => run({}), 2000);
      if (panel() === p) drawPanel();
    };
    const update = () => {
      if (busy) return;
      const before = now && now.installed;
      run({ do: 'update' }, T('Updating the WorldLiveTV add-on…', 'Aggiorno l\'addon WorldLiveTV…'), () => (now.installed === before ? T('✓ You already have the latest version.', '✓ Hai già l\'ultima versione.') : T('✓ Updated: ', '✓ Aggiornato: ') + now.installed + '.'));
    };
    const rollback = () => {
      if (busy) return;
      const { installed, previous } = now;
      sure(T('Go back to ', 'Tornare alla versione ') + previous + '?', T('Version ', 'La versione ') + installed + T(' is set aside: the automatic check does not install it again until a newer one comes out. To have it back press “Update now”.', ' viene messa da parte: il controllo automatico non la rimette finché non ne esce una più nuova. Per riaverla premi «Aggiorna adesso».'), T('Go back', 'Torna indietro'),
        () => run({ do: 'rollback', from: installed }, T('Going back…', 'Torno indietro…'), () => T('✓ You are now using version ', '✓ Adesso usi la versione ') + now.installed + '.'));
    };
    const p = page({
      title: T('WorldLiveTV add-on', 'Addon WorldLiveTV'), note: T('It opens the WorldLiveTV channels. It updates by itself, on start and every 6 hours', 'Apre i canali WorldLiveTV. Si aggiorna da solo, all\'avvio e ogni 6 ore'),
      rows: () => (!now ? (busy ? [] : [{ key: 'again', name: T('Try again', 'Riprova'), open: () => run({}, T('One moment…', 'Un momento…')) }]) : [
        { key: 'version', name: T('Installed version', 'Versione installata'), right: now.installed || T('Not downloaded yet', 'Non ancora scaricato') },
        {
          key: 'checked', name: T('Last check', 'Ultimo controllo'), right: now.checked ? when(now.checked) : T('Never', 'Mai'),
          text: !now.checked ? '' : now.error ? T('Failed (', 'Non riuscito (') + now.error + T('). It tries again by itself.', '). Riprova da solo.') : T('Succeeded', 'Riuscito'),
        },
        ...(now.skipped ? [{ key: 'skipped', name: T('Set aside', 'Messa da parte'), right: now.skipped, text: T('Skipped until a newer one comes out. “Update now” installs it again', 'Saltata finché non ne esce una più nuova. «Aggiorna adesso» la rimette') }] : []),
        { key: 'update', name: T('Update now', 'Aggiorna adesso'), off: busy, open: update },
        ...(now.previous ? [{ key: 'rollback', name: T('Go back to the previous version', 'Torna alla versione precedente'), right: now.previous, off: busy, open: rollback }] : []),
      ]),
      closed: () => clearTimeout(again),
    });
    await run({}, T('Asking the component…', 'Chiedo al componente…'));
  }

  /** WorldLiveTV: its component gives the lists, here they are only ticked. `id`: a playlist already there. */
  async function worldPage(home, id) {
    let all = null, busy = false;
    const was = (id && (listOf(id) || {}).worldlive) || {}, picks = new Map(Object.keys(was).map((k) => [k, new Set(was[k])]));
    const mark = (l) => { const p = picks.get(l.id); return !p ? '' : !p.size || l.groups.length < 2 ? T('✓ Whole', '✓ Tutta') : '✓ ' + count(p.size, T('group', 'gruppo'), T('groups', 'gruppi')); };
    const flip = (l) => { if (picks.has(l.id)) picks.delete(l.id); else picks.set(l.id, new Set()); drawPanel(); };
    const groupsOf = (l) => page({
      title: l.name, note: T('Whole, or only some groups', 'Tutta, o soltanto alcuni gruppi'),
      rows: () => [{ key: '*', name: T('The whole list', 'Tutta la lista'), right: picks.has(l.id) && !picks.get(l.id).size ? '✓' : '', open: () => { if (picks.has(l.id) && picks.get(l.id).size) picks.set(l.id, new Set()); else flip(l); drawPanel(); } }]
        .concat(l.groups.map((g) => ({
          key: 'g' + g.id, name: g.name, right: picks.has(l.id) && picks.get(l.id).has(g.id) ? '✓' : '',
          open: () => {
            const p = picks.get(l.id) || new Set();
            if (p.has(g.id)) p.delete(g.id); else p.add(g.id);
            if (p.size) picks.set(l.id, p); else picks.delete(l.id);
            drawPanel();
          },
        }))),
    });
    const save = async () => {
      if (busy) return;
      if (!picks.size) { say(T('Tick at least one list.', 'Spunta almeno una lista.'), true); return; }
      busy = true;
      const known = state.lists.map((l) => l.id), chosen = {};
      for (const [k, v] of picks) chosen[k] = [...v];
      const ok = await change('worldliveSet', { id, picks: chosen }, id ? T('Choices saved.', 'Scelte salvate.') : '', T('Reading the channels from WorldLiveTV…', 'Leggo i canali da WorldLiveTV…'));
      busy = false;
      if (!ok) return;
      const added = state.lists.find((l) => !known.includes(l.id));
      if (id) { backTo(p); closePanel(); return; }
      backTo(home);
      if (added) { home.selected = state.lists.indexOf(added); listPage(added.id); say(T('Added: ', 'Aggiunta: ') + about(added) + '.'); }
    };
    const p = page({
      title: 'WorldLiveTV', note: T('Choose the lists. The channels are from the WorldLiveTV project, not from Palinsestra', 'Scegli le liste. I canali sono del progetto WorldLiveTV, non di Palinsestra'),
      get empty() { return all ? T('WorldLiveTV offers no lists right now.', 'WorldLiveTV non offre liste in questo momento.') : T('One moment…', 'Un attimo…'); },
      rows: () => (!all || !all.length ? [] : all.map((l) => ({ key: l.id, name: l.name, right: mark(l), open: () => (l.groups.length > 1 ? groupsOf(l) : flip(l)) }))
        .concat({ key: '+', name: id ? T('Save the choices', 'Salva le scelte') : T('Add the chosen lists', 'Aggiungi le liste scelte'), open: save })),
      hints: () => T('OK choose · at the bottom “', 'OK scegli · in fondo «') + (id ? T('Save the choices', 'Salva le scelte') : T('Add the chosen lists', 'Aggiungi le liste scelte')) + T('” · Back returns', '» · Indietro torna'),
    });
    say(T('Asking WorldLiveTV for its lists: the first time it takes up to a minute…', 'Chiedo le liste a WorldLiveTV: la prima volta ci vuole fino a un minuto…'), false, true);
    try { all = (await manage('worldlive', {})).lists; say(''); } catch (e) { say(reason(e), true); all = []; }
    if (panels.includes(p)) drawPanel();
  }

  function addForm(home, kind, given) {
    const xtream = kind === 'xtream';
    if (given) { const all = drafts(); all[kind] = given; store.set(DRAFT, JSON.stringify(all)); }
    const send = async (values) => {
      const known = state.lists.map((l) => l.id), rest = {};
      for (const k of ['name', 'guide', 'username', 'password']) if (values[k]) rest[k] = values[k];
      const add = (data) => change('add', Object.assign({ type: xtream ? kind : 'm3u', choose: kind !== 'youtube' }, rest, data), '', T('Checking the list…', 'Controllo la lista…'));
      const ok = xtream ? await add({ server: values.server }) : await reach(values.url, (url, end) => quietly(end, () => add({ url })));
      if (!ok) return false;
      // As soon as it is added you choose what to import: until then nothing is seen.
      const added = state.lists.find((l) => !known.includes(l.id));
      backTo(home);
      if (added) { home.selected = state.lists.indexOf(added); say(''); listPage(added.id); if (kind !== 'youtube') importPage(added.id); }
      return true;
    };
    const more = [
      { key: 'name', name: T('Name', 'Nome'), max: 60, about: T('Optional: otherwise it is chosen for you', 'Facoltativo: altrimenti lo scelgo io') },
      { key: 'guide', name: T('TV guide', 'Guida TV'), about: T('Optional: usually the list says it', 'Facoltativo: di solito la dice la lista') },
    ];
    const p = form({
      title: xtream ? T('Add Xtream Codes', 'Aggiungi Xtream Codes') : kind === 'youtube' ? T('Add a YouTube channel', 'Aggiungi un canale YouTube') : T('Add a link', 'Aggiungi un link'), note: T('What you type stays, if you leave', 'Ciò che scrivi resta, se esci'), label: T('Add', 'Aggiungi'), kind, send,
      fields: (xtream
        ? [{ key: 'server', name: 'Server', needed: true, help: T('For example tv.example.com:8080', 'Per esempio tv.esempio.it:8080') }, { key: 'username', name: T('User', 'Utente'), needed: true }, { key: 'password', name: 'Password', needed: true, secret: true }]
        : kind === 'youtube' ? [{ key: 'url', name: T('Link of the channel', 'Link del canale'), needed: true, help: T('youtube.com/channel/UC…: from the phone it is easier to paste', 'youtube.com/channel/UC…: dal telefono è più facile incollarlo') }]
        : [{
          key: 'url', name: T('Playlist link', 'Link della playlist'), needed: true, help: T('“https://” can be left out: it is tried for you.', '«https://» si può omettere: provo io.'),
          // A `get.php` link is an Xtream Codes: this way its fields come along.
          typed: (text) => { const login = loginOf(text); if (login) { forget('m3u'); closePanel(); addForm(home, 'xtream', login); say(T('It is an Xtream Codes link: the fields have been filled in for you.', 'È un link Xtream Codes: ho riempito io i campi.')); } },
        }]).concat(kind === 'youtube' ? more.slice(0, 1) : more),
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
      title: T('Server, user and password', 'Server, utente e password'), note: T('Empty = stays as it was', 'Vuoto = resta com\'era'), label: T('Save', 'Salva'), kind: 'login-' + id,
      fields: [
        { key: 'server', name: 'Server', about: T('If you change it, type user and password too', 'Se lo cambi, scrivi anche utente e password') }, { key: 'username', name: T('User', 'Utente'), about: T('The saved one stays', 'Resta quello salvato') },
        { key: 'password', name: 'Password', secret: true, about: T('The saved one stays', 'Resta quella salvata') },
      ],
      send: async (values) => {
        const data = { id };
        for (const k of Object.keys(values)) if (values[k]) data[k] = values[k];
        if (Object.keys(data).length > 1 && !await change('edit', data, T('Saved.', 'Salvato.'), T('Checking the list…', 'Controllo la lista…'))) return false;
        closePanel();
        return true;
      },
    });
  }

  // ----------------------------------------------------- other settings

  const EVERY = [[0, T('Only by hand', 'Solo a mano')], [60, T('Every hour', 'Ogni ora')], [360, T('Every 6 hours', 'Ogni 6 ore')], [720, T('Every 12 hours', 'Ogni 12 ore')], [1440, T('Every day', 'Ogni giorno')], [10080, T('Every week', 'Ogni settimana')]];
  const ACTIONS = { hideGroup: T('Hide groups', 'Nascondi gruppi'), hideChannel: T('Hide channels', 'Nascondi canali'), renameGroup: T('Rename groups', 'Rinomina gruppi'), moveChannel: T('Move channels to a group', 'Sposta canali in un gruppo') };
  const MODES = { contains: T('contains', 'contiene'), equals: T('is', 'è'), regex: T('matches the regular expression', 'corrisponde all\'espressione regolare') };
  const everyText = (m) => (EVERY.find((x) => x[0] === m) || [0, T('Every ', 'Ogni ') + (m % 60 ? m + T(' minutes', ' minuti') : m / 60 + T(' hours', ' ore'))])[1];
  const onGroup = (r) => r.action === 'hideGroup' || r.action === 'renameGroup', targets = (r) => r.action === 'renameGroup' || r.action === 'moveChannel';

  function settingsPage(id) {
    let s = null;
    const read = async () => { try { s = await manage('settings', { id }); p.empty = ''; } catch (e) { p.empty = ''; say(reason(e), true); } refresh(); };
    const send = async (action, data, done, wait) => { const ok = await change(action, Object.assign({ id }, data), done || T('Saved.', 'Salvato.'), wait); if (ok) await read(); return ok; };
    const login = (key, name) => ({ name, text: T('It stays as it was, if you do not change it', 'Resta com\'era, se non lo cambi'), open: () => type({ name, secret: key !== 'username', max: 200 }, (text) => { if (text) send('edit', { [key]: text }, '', T('Checking the list…', 'Controllo la lista…')); }) });
    const p = page({
      title: T('Other settings', 'Altre impostazioni'), empty: T('One moment…', 'Un momento…'),
      get note() { return (listOf(id) || {}).name || ''; },
      rows: () => (!s ? [] : [
        { name: T('Automatic update', 'Aggiornamento automatico'), text: s.updated ? T('Read on ', 'Letta il ') + new Date(s.updated).toLocaleString(T('en-GB', 'it-IT'), { day: 'numeric', month: 'long', hour: '2-digit', minute: '2-digit' }) : '', right: everyText(s.every), open: () => choose(T('Automatic update', 'Aggiornamento automatico'), T('The list is read again anyway when you reopen the app.', 'La lista si rilegge comunque quando riapri l\'app.'), EVERY.map(([m, name]) => [name, () => send('edit', { every: m })]), Math.max(0, EVERY.findIndex((x) => x[0] === s.every))) },
        { name: T('Show the new groups by themselves', 'Mostra da soli i gruppi nuovi'), text: T('Those the list will add later on', 'Quelli che la lista aggiungerà più avanti'), right: yes(s.fresh), open: () => send('edit', { fresh: !s.fresh }) },
        ...s.guides.map((g) => ({ key: 'guida ' + g.name, name: T('TV guide', 'Guida TV'), text: g.name, open: g.mine ? () => sure(T('Remove this guide?', 'Togliere questa guida?'), g.name + T('\nWithout chosen guides, the ones given by the list are used again.', '\nSenza guide scelte si torna a quelle indicate dalla lista.'), T('Remove', 'Togli'), () => send('guides', { remove: g.name }, T('Guide removed.', 'Guida tolta.'))) : null })),
        ...(s.guides.filter((g) => g.mine).length > 1 ? [{ name: T('Remove several guides', 'Togli più guide'), text: T('Tick them and remove them together', 'Le spunti e le togli insieme'), open: removePage }] : []),
        { name: T('Choose a guide by country', 'Scegli una guida per Paese'), text: T('From the lists of EPGImport: they are used in place of those of the list', 'Dagli elenchi di EPGImport: valgono al posto di quelle della lista'), open: guidesPage },
        { name: T('Add a guide from a link', 'Aggiungi una guida da un link'), text: T('XMLTV, in place of those of the list', 'XMLTV, al posto di quelle della lista'), open: () => type({ name: T('Link of the XMLTV guide', 'Link della guida XMLTV'), help: T('“https://” can be left out.', '«https://» si può omettere.') }, (text) => { if (text) send('guides', { url: /^[a-z]+:\/\//i.test(text) ? text : 'https://' + text }); }) },
        { name: 'User-Agent', text: T('Only if the provider asks for one', 'Solo se il fornitore ne chiede uno'), right: s.agent || T('Palinsestra\'s one', 'Quello di Palinsestra'), open: () => type({ name: 'User-Agent', value: s.agent, max: 300, help: T('Empty = Palinsestra\'s one.', 'Vuoto = quello di Palinsestra.') }, (text) => { if (text !== s.agent) send('edit', { agent: text }, '', T('Checking the list…', 'Controllo la lista…')); }) },
        ...(s.login ? [login('username', T('User', 'Utente')), login('password', 'Password'), login('token', 'Token')] : []),
        { name: T('Rules', 'Regole'), text: T('They hide, rename and move by themselves at every update', 'Nascondono, rinominano e spostano da sole a ogni aggiornamento'), right: s.rules.length ? String(s.rules.length) : '', open: rulesPage },
      ]),
      update() { if (!listOf(id)) closePanel(); },
    });
    read();

    function removePage() {
      openSeveral(T('Remove several guides', 'Togli più guide'), s.guides.filter((g) => g.mine).map((g) => ({ id: g.name, name: g.name })), [{
        name: T('Remove', 'Togli'), act: (all) => send('guides', { remove: all.map((g) => g.id) }, T('Guides removed.', 'Guide tolte.')),
        ask: (all) => [T('Remove ', 'Togliere ') + count(all.length, T('guide', 'guida'), T('guides', 'guide')) + '?', T('Their programmes go too. Without chosen guides, the ones given by the list are used again.', 'Spariscono anche i loro programmi. Senza guide scelte si torna a quelle indicate dalla lista.')],
      }]);
    }

    function guidesPage() {
      let countries = null;
      const states = {};
      const all = page({
        title: T('Guides by country', 'Guide per Paese'), empty: T('Reading the lists…', 'Leggo gli elenchi…'),
        note: T('Guides made by others, not by Palinsestra', 'Guide fatte da altri, non da Palinsestra'),
        rows: () => (countries || []).map((c) => ({ key: c.code, name: c.name, right: String(c.choices.length), open: () => ofCountry(c) })),
      });
      manage('guideSources', { id }).then((r) => { countries = r.countries; }, (e) => { all.empty = ''; say(reason(e), true); }).then(refresh);

      function ofCountry(c) {
        const text = (g, now) => (g.added ? T('Already added', 'Già aggiunta') : !now ? T('Checking whether it answers…', 'Controllo se risponde…') : now.ok ? join(now.host, now.bytes && (now.bytes / 1e6).toLocaleString(T('en-GB', 'it-IT'), { maximumFractionDigits: 1 }) + ' MB') : T('Not usable now: ', 'Ora non si può usare: ') + now.why);
        page({
          title: c.name, note: T('OK adds the guide', 'OK aggiunge la guida'),
          rows: () => c.choices.map((g) => ({
            key: g.id, name: g.name, text: text(g, states[g.id]), right: g.added ? '✓' : '', off: !g.added && !(states[g.id] || {}).ok,
            open: async () => { if (!g.added && (states[g.id] || {}).ok && await send('guides', { pick: [g.id] }, T('Guide added.', 'Guida aggiunta.'))) { g.added = true; refresh(); } },
          })),
        });
        const ids = c.choices.map((g) => g.id).filter((x) => !(states[x] || {}).ok);
        if (ids.length) manage('guideCheck', { id, ids }).then((r) => { Object.assign(states, r.states); }, (e) => say(reason(e), true)).then(refresh);
      }
    }

    function rulesPage() {
      page({
        title: T('Rules', 'Regole'), note: T('From first to last', 'Dalla prima all\'ultima'),
        rows: () => s.rules.map((r, i) => ({
          key: String(i), name: ACTIONS[r.action], text: T('If the ', 'Se il ') + (onGroup(r) ? T('group ', 'gruppo ') : T('name ', 'nome ')) + MODES[r.mode] + T(' “', ' «') + r.pattern + T('”', '»') + (targets(r) ? ' → ' + (r.target || T('no group', 'nessun gruppo')) : ''),
          right: r.enabled === false ? T('Off', 'Spenta') : '', off: r.enabled === false, open: () => ruleOptions(r, i),
        })).concat([{ key: 'nuova', name: T('Add a rule', 'Aggiungi una regola'), text: T('The original list does not change', 'La lista originale non cambia'), open: () => rulePage({ action: 'hideGroup', mode: 'contains', pattern: '' }, -1) }]),
      });
    }

    const save = (edit, done) => { const all = s.rules.slice(); edit(all); return send('rules', { rules: all }, done); };

    function ruleOptions(r, i) {
      choose(ACTIONS[r.action], r.pattern, [
        [T('Edit', 'Modifica'), () => rulePage(Object.assign({}, r), i)],
        [r.enabled === false ? T('Turn on', 'Accendi') : T('Turn off', 'Spegni'), () => save((all) => { all[i] = Object.assign({}, r, { enabled: r.enabled === false }); })],
        ...(i ? [[T('Move up', 'Sposta su'), () => save((all) => { all.splice(i, 1); all.splice(i - 1, 0, r); }, T('Done.', 'Fatto.'))]] : []),
        [T('Remove', 'Togli'), () => save((all) => { all.splice(i, 1); }, T('Rule removed.', 'Regola tolta.'))],
      ], 0);
    }

    function rulePage(r, i) {
      const pick = (title, names, key) => () => choose(title, '', Object.keys(names).map((k) => [names[k], () => { r[key] = k; drawPanel(); }]), Object.keys(names).indexOf(r[key]));
      page({
        title: i < 0 ? T('New rule', 'Regola nuova') : T('Edit the rule', 'Modifica la regola'),
        rows: () => [
          { key: 'action', name: T('What to do', 'Che cosa fare'), right: ACTIONS[r.action], open: pick(T('What to do', 'Che cosa fare'), ACTIONS, 'action') },
          { key: 'mode', name: onGroup(r) ? T('If the group name', 'Se il nome del gruppo') : T('If the channel name', 'Se il nome del canale'), right: MODES[r.mode], open: pick(T('Comparison', 'Confronto'), MODES, 'mode') },
          { key: 'pattern', name: T('Text', 'Testo'), text: T('Upper and lower case are the same', 'Maiuscole e minuscole sono uguali'), right: r.pattern, open: () => type({ name: T('Text to look for', 'Testo da cercare'), value: r.pattern, max: 500 }, (text) => { r.pattern = text; drawPanel(); }) },
          ...(targets(r) ? [{ key: 'target', name: r.action === 'renameGroup' ? T('New name', 'Nuovo nome') : T('Group', 'Gruppo'), right: r.target || T('No group', 'Nessun gruppo'), open: () => type({ name: T('Name of the group', 'Nome del gruppo'), value: r.target, max: 200 }, (text) => { r.target = text; drawPanel(); }) }] : []),
          { key: 'salva', name: T('Save', 'Salva'), open: async () => { if (!r.pattern) { say(T('The text is missing.', 'Manca il testo.'), true); return; } if (await save((all) => { if (i < 0) all.push(r); else all[i] = r; })) closePanel(); } },
        ],
      });
    }
  }

  function sortName(sort) {
    for (const country of state.orders) for (const [i, o] of country.items.entries()) if (o.sort === sort) return 'LCN ' + (i ? o.name : country.name);
    return T('As in the list', 'Come nella lista');
  }

  /** First the country, then "National" or a region; where they are missing it says why. */
  function sortPage(id) {
    const back = panel(), now = () => (listOf(id) || {}).sort;
    const pick = async (sort) => { if (await change('sort', { id, sort }, T('Order changed.', 'Ordine cambiato.'), T('One moment…', 'Un momento…'))) backTo(back); };
    const row = (o, name) => ({ key: o.sort, name: name || o.name, right: now() === o.sort ? '✓' : '', open: () => pick(o.sort) });
    const p = page({
      title: T('Order and numbers of the channels', 'Ordine e numeri dei canali'), note: T('LCN = the numbers of digital terrestrial TV', 'LCN = i numeri del digitale terrestre'),
      rows: () => [row({ sort: 'list', name: T('As in the list', 'Come nella lista') })].concat(state.orders.map((country) => ({
        key: country.name, name: country.name, text: country.items.length > 1 ? T('National or by region', 'Nazionale o per regione') : T('National only', 'Solo nazionale'), right: country.items.some((o) => o.sort === now()) ? '✓' : '',
        open: () => {
          const inner = page({
            title: T('TV numbers: ', 'Numeri della TV: ') + country.name,
            rows: () => country.items.map((o, i) => row(o, i ? o.name : T('National', 'Nazionale'))).concat(country.items.length > 1 ? [] : [{ key: 'nota', name: T('Regions', 'Regioni'), text: country.note || T('For this country there are only the national numbers.', 'Per questo paese ci sono solo i numeri nazionali.'), open: null }]),
          });
          inner.selected = Math.max(0, country.items.findIndex((o) => o.sort === now()));
          drawPanel();
        },
      })), (state.unnumbered || []).map((c) => ({ key: 'senza ' + c.name, name: c.name, text: c.note, right: T('No numbers', 'Senza numeri'), off: true, open: () => say(c.name + ': ' + c.note) }))),
    });
    p.selected = Math.max(0, p.rows().findIndex((r) => r.right));
    drawPanel();
  }

  // ------------------------------------------------------ what to import

  /**
   * Groups and channels to tick, then "Import". The service keeps the choice and
   * gives only the rows needed here (imports.js): nothing changes before.
   */
  function importPage(id) {
    const list = listOf(id), fresh = !!list.pending, MORE = 200;
    let now = null, last = null, channels = false, q = '', busy = Promise.resolve(), asking = false, over = false;
    const number = (n) => n.toLocaleString(T('en-GB', 'it-IT'));

    /** One step at a time; `data` is the choice made, `to` the key of the row to stand on. */
    function step(data, to) {
      busy = busy.then(async () => {
        if (over) return;
        const same = now && now.q === q && now.channels === channels, size = same ? now.items.length : 0;
        const ask = Object.assign({ id, q, channels, count: Math.max(MORE, size + (data && data.more ? MORE : 0)) }, now ? { draft: now.draft } : {}, data);
        delete ask.more;
        const was = to || (p.row(p.selected) || {}).key;
        try { now = Object.assign(await manage('import', ask), { q, channels }); } catch (e) { if (!over) { p.empty = ''; say(reason(e), true); } return; }
        p.find = search;
        if (panel() === p) $('panel-find').hidden = false;
        const all = commands(), at = all.findIndex((c) => c.key === was), row = now.items.findIndex((r) => r.row === was);
        if (at >= 0) p.selected = at; else if (row >= 0) p.selected = all.length + row;
        redraw(p);
      });
      return busy;
    }
    const search = (text) => { q = p.text = text; return step(null, text ? '+molti' : '+importa'); };
    const clear = () => { $('panel-input').value = ''; return search(''); };

    async function save() {
      await busy;
      if (!now || !await change('choose', { id, draft: now.draft }, T('Done: channels imported: ', 'Fatto, canali importati: ') + number(now.selected) + '.')) return;
      if (panels.includes(p)) { backTo(p); closePanel(); }
    }
    const away = () => change('remove', { id }, T('Not imported: the playlist has been removed.', 'Non importata: la playlist è stata tolta.'));
    const leave = () => choose(fresh ? T('Import this playlist?', 'Importare questa playlist?') : T('Save the choice?', 'Salvare la scelta?'), now ? number(now.selected) + T(' channels chosen of ', ' canali scelti su ') + number(now.all) + '.' : '', [
      [T('Go on choosing', 'Continua a scegliere'), null],
      ...(now ? [[T('Import ', 'Importa ') + number(now.selected), save]] : []),
      ...(fresh ? [[T('Decide later', 'Decido dopo'), closePanel], [T('Do not import: remove the playlist', 'Non importare: togli la playlist'), away]] : [[T('Leave without saving', 'Esci senza salvare'), closePanel]]),
    ], now ? 1 : 0);

    function commands() {
      if (!now) return [];
      const n = number(now.total), pick = (name, data) => [name, () => { last = null; step(data); }];
      const many = () => choose(q ? T('The ', 'I ') + n + T(' found', ' trovati') : T('All the channels', 'Tutti i canali'), '', [
        ...(q ? [pick(T('Only these ', 'Solo questi ') + n, { do: 'only' }), pick(T('Add these ', 'Aggiungi questi ') + n, { do: 'pick', on: true }), pick(T('Remove these ', 'Togli questi ') + n, { do: 'pick', on: false })]
          : [pick(T('Tick all', 'Spunta tutti'), { do: 'pick', on: true }), pick(T('Untick all', 'Togli la spunta a tutti'), { do: 'pick', on: false })]),
        pick(T('Invert', 'Inverti'), { do: 'invert' }),
        ...(q ? [[T('Clear the search', 'Togli la ricerca'), clear]] : []),
      ]);
      // Few rows: the groups must be seen at once.
      return [
        { key: '+importa', name: T('Import ', 'Importa ') + number(now.selected) + T(' of ', ' su ') + number(now.all), text: T('When you have finished ticking', 'Quando hai finito di spuntare'), open: save },
        q ? { key: '+molti', name: T('Found: ', 'Trovati: ') + n, text: T('Only these, add them, remove them or invert', 'Solo questi, aggiungili, toglili o inverti'), off: !now.total, open: () => { if (now.total) many(); else clear(); } }
          : { key: '+molti', name: T('All, none or invert', 'Tutti, nessuno o inverti'), open: many },
        { key: '+dove', name: T('Search among', 'Cerca tra'), right: channels ? T('Channels', 'Canali') : T('Groups', 'Gruppi'), open: () => { channels = !channels; step(); } },
        ...(now.present ? [{ key: '+salta', name: T('Skip the channels already present', 'Salta i canali già presenti'), text: number(now.present) + T(' with the same address or tvg-id as one you have', ' con lo stesso indirizzo o tvg-id di uno che hai'), right: yes(now.skip), open: () => step({ do: 'skip', on: !now.skip }) }] : []),
        { key: '+nuovi', name: T('Import the groups the list will add', 'Importa i gruppi che la lista aggiungerà'), right: yes(now.new), open: () => step({ do: 'new', on: !now.new }) },
      ];
    }

    const tick = (r) => { last = { row: r.row, on: r.on !== true }; step({ do: 'pick', row: r.row, on: last.on }); };
    function options(r) {
      const group = r.count !== undefined, from = last && last.row !== r.row && now.items.some((x) => x.row === last.row);
      choose(r.name, group ? channelsOf(r.count) : r.note, [
        ...(group && !q ? [[r.open ? T('Close the group', 'Chiudi il gruppo') : T('Open: choose the single channels', 'Apri: scegli i singoli canali'), () => step({ do: 'open', row: r.row, on: !r.open })]] : []),
        [group ? T('Only this group', 'Solo questo gruppo') : T('Only this channel', 'Solo questo canale'), () => { last = null; step({ do: 'only', row: r.row }); }],
        ...(from ? [[last.on ? T('Tick from the last ticked up to here', 'Spunta dall\'ultimo spuntato fino a qui') : T('Untick from the last unticked up to here', 'Togli dall\'ultimo tolto fino a qui'), () => step({ do: 'range', from: last.row, row: r.row, on: last.on })]] : []),
      ]);
    }

    const p = page({
      title: (fresh ? T('What to import from ', 'Cosa importare da ') : T('What to import: ', 'Cosa importare: ')) + list.name,
      get note() { return !now ? '' : now.fresh.toLocaleString(T('en-GB', 'it-IT')) + T(' new · ', ' nuovi · ') + number(now.present) + T(' already present · ', ' già presenti · ') + number(now.similar) + T(' similar', ' simili'); },
      filter: true, find: null, placeholder: T('Search (e.g. italy sport)', 'Cerca (es. italia sport)'), empty: T('Reading the list…', 'Leggo la lista…'),
      rows: () => [],
      count: () => (now ? commands().length + now.items.length : 0),
      row(i) {
        const top = commands(), r = now && now.items[i - top.length];
        if (i < top.length) return top[i];
        if (!r) return null;
        // Near the end of those read the next ones are asked for.
        if (i - top.length > now.items.length - 30 && now.items.length < now.total && !asking) { asking = true; step({ more: true }).then(() => { asking = false; }); }
        const mark = r.on === true ? '✓' : r.on === null ? '◪ ' + number(r.picked) + T(' of ', ' su ') + number(r.count) : '–';
        return { key: r.row, name: (r.depth ? '\u00a0'.repeat(6) : '') + (r.count !== undefined && !q ? (r.open ? '▾ ' : '▸ ') : '') + r.name, text: r.count !== undefined ? channelsOf(r.count) : r.note, right: mark, off: r.on === false };
      },
      open(i) { const top = commands(); if (i < top.length) top[i].open(); else if (now.items[i - top.length]) tick(now.items[i - top.length]); },
      key(key) {
        const r = now && now.items[this.selected - commands().length];
        if (key === 'right' && r) { options(r); return true; }
        if (key !== 'back' && key !== 'left') return false;
        if (q) clear(); else if (!now) closePanel(); else leave();
        return true;
      },
      hints() { return this.selected < commands().length ? T('OK choose · ↓ groups · ↑ at the top search · Back finish', 'OK scegli · ↓ gruppi · ↑ in cima cerca · Indietro finisci') : T('OK tick · → single channels and other choices · CH+ CH− page · Back finish', 'OK spunta · → singoli canali e altre scelte · CH+ CH− pagina · Indietro finisci'); },
      update() { const l = listOf(id); if (!l || !l.enabled) { backTo(p); closePanel(); } },
      closed: () => { over = true; },
    });
    step(null, '+importa');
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
      try { answer = await manage(channels ? 'channels' : 'groups', where({ q, from: n * PAGE })); } catch (e) {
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
      p.empty = q ? T('No results.', 'Nessun risultato.') : T('There is nothing here.', 'Qui non c\'è niente.');
      if (answer.name) p.title = answer.name;
      p.find = q || answer.of >= 12 ? search : null;
      if (panel() === p) $('panel-find').hidden = !p.find;
      // It begins from the first entry, not from the commands before it.
      if (first) p.selected = commands().length;
      redraw(p);
    }
    const page0 = () => Math.floor(Math.max(0, p.selected - commands().length) / PAGE);
    const search = (text) => { q = p.text = text; info = null; p.empty = T('One moment…', 'Un momento…'); items = []; return load(0, true); };

    /** Groups to show or hide together: all of them, the page has only a piece. */
    async function severalGroups() {
      const all = [];
      try {
        for (let total = 1; all.length < total;) {
          const answer = await manage('groups', where({ from: all.length }));
          if (!answer.items.length) break;
          all.push(...answer.items);
          total = answer.total;
        }
      } catch (e) { say(reason(e), true); return; }
      if (panel() !== p) return;
      const show = (shown) => (some) => change('show', where({ keys: some.map((g) => g.id), shown }), shown ? T('Groups visible.', 'Gruppi visibili.') : T('Groups hidden.', 'Gruppi nascosti.'));
      openSeveral(T('Select several groups', 'Scegli più gruppi'), all.map((g) => ({ id: g.key, name: g.name, text: channelsOf(g.count) + (g.shown ? '' : T(' · hidden', ' · nascosto')), shown: g.shown })), [
        { name: T('Show', 'Mostra'), on: (g) => !g.shown, act: show(true) },
        { name: T('Hide', 'Nascondi'), on: (g) => g.shown, act: show(false) },
      ]);
    }

    function commands() {
      if (!info || moving || info.of < 2) return [];
      const all = (shown) => () => {
        const act = () => change('show', where({ q, shown }), shown ? T('Groups visible.', 'Gruppi visibili.') : T('Groups hidden.', 'Gruppi nascosti.'));
        if (q) act(); else sure(shown ? T('Show all groups?', 'Mostrare tutti i gruppi?') : T('Hide all groups?', 'Nascondere tutti i gruppi?'), T('The choices made so far are lost.', 'Le scelte fatte finora si perdono.'), shown ? T('Show all', 'Mostra tutti') : T('Hide all', 'Nascondi tutti'), act);
      };
      return [
        ...(channels || q ? [] : [{ key: '+più', name: T('Select several groups', 'Scegli più gruppi'), open: severalGroups }]),
        ...(channels ? [] : [{ key: '+tutti', name: q ? T('Show the found ones', 'Mostra i trovati') : T('Show all', 'Mostra tutti'), open: all(true) }, { key: '+nessuno', name: q ? T('Hide the found ones', 'Nascondi i trovati') : T('Hide all', 'Nascondi tutti'), open: all(false) }]),
        ...(q ? [{ key: '+cerca', name: T('Clear the search', 'Togli la ricerca'), open: () => { $('panel-input').value = ''; search(''); } }]
          : [{ key: '+ordine', name: T('Original order', 'Ordine originale'), open: () => sure(T('Go back to the original order?', 'Tornare all\'ordine originale?'), T('The moves made here are lost.', 'Gli spostamenti fatti qui si perdono.'), T('Original order', 'Ordine originale'), () => { undo = null; change('place', where({ reset: true }), T('Original order.', 'Ordine originale.')); }) }]),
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
      if (await change('place', where({ key: item.key, to }), T('Moved “', 'Spostato «') + item.name + T('”.', '».') + (back ? T(' To undo: →', ' Per annullare: →') : ''))) undo = back && { text: T('Undo: “', 'Annulla: «') + item.name + T('” where it was', '» dov\'era'), data: back };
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
        ...(channels ? (c ? [[T('▶ Watch', '▶ Guarda'), () => play(c)]] : []) : [...(item.shown ? [[T('Channels of the group', 'Canali del gruppo'), () => itemsPage(id, item.key)]] : []), [item.shown ? T('Hide', 'Nascondi') : T('Show', 'Mostra'), () => toggle(item)]]),
        ...(c && c.variants ? [[T('Version… (', 'Versione… (') + c.variants.length + ')', () => choose(T('Version to use', 'Versione da usare'), c.name, c.variants.map((v) => [v.name + (v.geo ? T(' · blocked by country', ' · bloccato per Paese') : ''), () => { setVersion(c, v.id); say(T('Done.', 'Fatto.')); }]), versionOf(c))]] : []),
        ...(channels ? [
          [item.shown === false ? T('Show', 'Mostra') : T('Hide', 'Nascondi'), () => toggle(item)],
          ...(item.shown === false ? [] : [[T('Number…', 'Numero…'), () => type({ name: T('Number of ', 'Numero di ') + item.name, value: item.number ? String(item.number) : '', max: 5, replace: true, help: T('Empty = the list\'s one. A number belongs to one channel only.', 'Vuoto = quello della lista. Un numero sta su un canale solo.') }, (text) => {
            if (text && !/^\d+$/.test(text)) say(T('A number is needed.', 'Serve un numero.'), true); else change('number', where({ key: item.key, number: text ? Number(text) : null }), T('Saved.', 'Salvato.'));
          })]]),
        ] : []),
        ...(q ? [] : [[T('⇅ Move with the arrows', '⇅ Sposta con le frecce'), () => start(item, from)]]),
        ...(from > 0 || q ? [[T('Take to the top', 'Porta in cima'), () => moveTo(item, from, 0)]] : []),
        ...(from < items.length - 1 || q ? [[T('Take to the bottom', 'Porta in fondo'), () => moveTo(item, from, -1)]] : []),
        ...(hasVpn() ? [[T('⇄ Goes through…', '⇄ Passa da…'), () => chooseWay(item.name, channels ? T('Like the group', 'Come il gruppo') : T('Like the playlist', 'Come la playlist'), item.vpn, (way) => change('vpn', Object.assign(where({ key: item.key }), { do: 'rule', of: channels ? 'channel' : 'group' }, way), T('Done.', 'Fatto.')))]] : []),
        ...(undo ? [[undo.text, async () => { const { data } = undo; undo = null; await change('place', data, T('Put back where it was.', 'Rimesso dov\'era.')); }]] : []),
      ];
      choose(item.name, channels ? wayOf(item) : join(channelsOf(item.count), item.shown ? T('visible', 'visibile') : T('hidden', 'nascosto'), wayOf(item)), list, 0);
    }

    const p = page({
      title: channels ? group : T('Groups and channels', 'Gruppi e canali'),
      get note() { return !info ? '' : q ? count(info.total, T('found', 'trovato'), T('found', 'trovati')) : channels ? channelsOf(info.of) : info.shown.toLocaleString(T('en-GB', 'it-IT')) + T(' visible of ', ' visibili su ') + info.of.toLocaleString(T('en-GB', 'it-IT')); },
      filter: true, find: null, placeholder: T('Search', 'Cerca'), empty: T('One moment…', 'Un momento…'),
      rows: () => [],
      count: () => (info ? commands().length + items.length : 0),
      row(i) {
        const top = commands();
        if (i < top.length) return top[i];
        const x = at(i - top.length);
        if (!x) return null;
        const held = !!moving && x === moving.item;
        return channels
          ? { key: x.key, name: (x.number === null || x.number === undefined ? '' : x.number + '  ') + x.name, text: join(x.geo && T('blocked by country', 'bloccato per Paese'), x.variants > 1 && x.variants + T(' versions', ' versioni'), x.nolcn && T('without an LCN number', 'senza numero LCN'), wayOf(x)), right: held ? '⇅' : x.shown === false ? T('Hidden', 'Nascosto') : '', off: x.shown === false, moving: held }
          : { key: 'g' + x.key, name: x.name, text: join(channelsOf(x.count), wayOf(x)), right: held ? '⇅' : x.shown ? T('✓ Visible', '✓ Visibile') : T('Hidden', 'Nascosto'), off: !x.shown, moving: held };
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
        if (moving) return T('↑ ↓ move · CH+ CH− by 8 places · OK leave here · Back cancels', '↑ ↓ sposta · CH+ CH− di 8 posti · OK lascia qui · Indietro annulla');
        if (this.selected < commands().length) return T('OK choose · ↓ ', 'OK scegli · ↓ ') + (channels ? T('channels', 'canali') : T('groups', 'gruppi')) + T(' · Back returns', ' · Indietro torna');
        return (channels ? T('OK move, hide, number and other choices', 'OK sposta, nascondi, numero e altre scelte') : T('OK show or hide · → channels, move and other choices', 'OK mostra o nasconde · → canali, sposta e altre scelte')) + T(' · CH+ CH− page · Back returns', ' · CH+ CH− pagina · Indietro torna');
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

  const vpnState = (p) => ({ off: state.vpn.on ? T('Nothing goes through it yet', 'Non ci passa ancora nulla') : T('Off', 'Spenta'), idle: T('Disconnected: it connects by itself when needed', 'Scollegata: si collega da sola quando serve'), connecting: T('Connecting…', 'Si collega…'), up: T('Connected', 'Collegata') })[p.state] || p.problem || T('No answer', 'Non risponde');
  const vpn = (data, done, wait) => change('vpn', data, done, wait);

  function vpnPage() {
    page({
      title: 'VPN', note: T('They apply only to Palinsestra', 'Valgono solo per Palinsestra'),
      rows() {
        const v = state.vpn;
        if (!v) return [];
        const any = v.profiles.length > 0;
        return [
          ...(any ? [
            { name: T('VPNs on', 'VPN accese'), right: yes(v.on), open: () => vpn({ do: 'general', on: !v.on }) },
            { name: T('Everything else goes through', 'Tutto il resto passa da'), text: T('What has no choice of its own', 'Ciò che non ha una scelta sua'), right: vpnName(v.everything), open: () => chooseWay(T('Everything that has no choice of its own', 'Tutto ciò che non ha una scelta sua'), null, v.everything, (way) => { const go = () => vpn({ do: 'general', everything: way.vpn }, T('Done.', 'Fatto.')); if (way.vpn) sure(T('Send every channel through ', 'Far passare ogni canale da ') + vpnName(way.vpn) + '?', T('Also those that do not need it: the VPN stays connected whatever you watch.', 'Anche quelli che non ne hanno bisogno: la VPN resta collegata qualunque cosa guardi.'), T('Everything through the VPN', 'Tutto dalla VPN'), go); else go(); }) },
            { name: T('Find the right VPN by itself', 'Cerca da sola la VPN giusta'), text: T('If a channel is not available from here', 'Se un canale non è disponibile da qui'), right: yes(v.auto), open: () => (v.auto ? vpn({ do: 'general', auto: false }) : sure(T('Find the right VPN by itself', 'Trova da sola la VPN giusta'), T('Use it only for channels you have the right to watch from here too, for example with your subscription while you are travelling.', 'Usala solo per i canali che hai il diritto di vedere anche da qui, per esempio con il tuo abbonamento mentre sei in viaggio.'), T('Turn on', 'Accendi'), () => vpn({ do: 'general', auto: true }))) },
          ] : []),
          ...v.profiles.map((p) => ({ key: p.id, name: p.name, text: join(p.kind, vpnState(p)), right: p.country.toUpperCase(), open: () => oneVpn(p.id) })),
          { name: T('Add a VPN', 'Aggiungi una VPN'), text: any ? '' : T('The .ovpn or .conf file of your VPN service is needed', 'Serve il file .ovpn o .conf del tuo servizio VPN'), open: addVpn },
          ...v.rules.map((r) => ({ key: 'r' + r.target, name: r.label, text: T('Goes through: ', 'Passa da: ') + vpnName(r.vpn) + (r.auto ? T(', found by itself', ', trovata da sola') : ''), open: () => sure(T('Remove this choice?', 'Togliere questa scelta?'), r.label + ': ' + vpnName(r.vpn), T('Remove the choice', 'Togli la scelta'), () => vpn({ do: 'drop', target: r.target }, T('Choice removed.', 'Scelta tolta.'))) })),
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
          ...(p.state === 'up' || p.state === 'connecting' ? [{ name: T('Disconnect now', 'Scollega subito'), text: T('If a channel that goes through it is open, it connects again', 'Se è aperto un canale che ci passa, si ricollega'), open: () => vpn({ do: 'disconnect', vpn: id }, T('Disconnected.', 'Scollegata.')) }] : []),
          { name: T('Test', 'Prova'), text: T('It connects now and tells if it works', 'Si collega adesso e dice se va'), open: () => vpn({ do: 'test', vpn: id }, T('The VPN “', 'La VPN «') + p.name + T('” works.', '» funziona.'), T('Connecting to “', 'Mi collego a «') + p.name + T('”…', '»…')) },
          { name: T('If it drops, stop the channels', 'Se cade, ferma i canali'), text: T('Instead of using the normal network', 'Invece di usare la rete normale'), right: yes(p.block), open: () => vpn({ do: 'set', vpn: id, block: !p.block }) },
          { name: T('Country', 'Paese'), text: T('Needed to choose the right VPN by itself', 'Serve per scegliere da sola la VPN giusta'), right: p.country.toUpperCase(), open: () => type({ name: T('Country (two-letter code, for example CH)', 'Paese (sigla di due lettere, per esempio CH)'), value: p.country.toUpperCase(), max: 2 }, (country) => vpn({ do: 'set', vpn: id, country }, T('Saved.', 'Salvato.'))) },
          ...(p.login ? [{
            name: T('User and password', 'Utente e password'),
            open: () => form({
              title: T('User and password', 'Utente e password'), note: p.name, label: T('Save', 'Salva'), kind: 'vpn-' + id,
              fields: [{ key: 'username', name: T('User', 'Utente'), needed: true }, { key: 'password', name: 'Password', needed: true, secret: true }],
              send: async (values) => { if (!await vpn(Object.assign({ do: 'login', vpn: id }, values), T('Saved.', 'Salvato.'))) return false; closePanel(); return true; },
            }),
          }] : []),
          { name: T('Remove', 'Togli'), open: () => sure(T('Remove “', 'Togliere «') + p.name + T('”?', '»?'), T('The choices that use it disappear too.', 'Spariscono anche le scelte che la usano.'), T('Remove', 'Togli'), () => vpn({ do: 'remove', vpn: id }, T('VPN removed.', 'VPN tolta.'))) },
        ];
      },
      update() { if (!vpnOf(id)) closePanel(); },
    });
  }

  function addVpn() {
    const back = panel();
    page({
      title: T('Add a VPN', 'Aggiungi una VPN'),
      rows: () => [
        { name: T('From your phone or computer', 'Dal telefono o dal computer'), text: T('The easiest way: choose the file, or paste the text', 'Il modo più comodo: scegli il file, o incolli il testo'), open: pair },
        {
          name: T('From a web address', 'Da un indirizzo web'), text: T('If the .ovpn or .conf file is downloaded from a link', 'Se il file .ovpn o .conf si scarica da un link'),
          open: () => form({
            title: T('Add a VPN', 'Aggiungi una VPN'), note: T('TV apps cannot read USB sticks', 'Le app della TV non possono leggere le chiavette USB'), label: T('Add', 'Aggiungi'), kind: 'vpn',
            fields: [
              { key: 'url', name: T('Link of the .ovpn or .conf file', 'Link del file .ovpn o .conf'), needed: true, help: T('“https://” can be left out: it is tried for you.', '«https://» si può omettere: provo io.') }, { key: 'name', name: T('Name', 'Nome'), max: 60, about: T('For example Switzerland', 'Per esempio Svizzera') },
              { key: 'username', name: T('User', 'Utente'), about: T('Only if the service asks for it', 'Solo se il servizio lo chiede') }, { key: 'password', name: 'Password', secret: true, about: T('Only if the service asks for it', 'Solo se il servizio la chiede') },
            ],
            send: async (values) => {
              const name = values.name || decodeURIComponent(values.url.split(/[?#]/)[0].split('/').pop()).replace(/\.(ovpn|conf)$/i, '').slice(0, 60);
              const ok = await reach(values.url, (url, end) => quietly(end, () => vpn(Object.assign({ do: 'add' }, values, { url, name }), T('VPN added: now choose what goes through it.', 'VPN aggiunta: adesso scegli che cosa ci passa.'), T('Downloading and checking the configuration…', 'Scarico e controllo la configurazione…'))));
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
    const d = new Date(at), today = new Date(), time = d.toLocaleTimeString(T('en-GB', 'it-IT'), { hour: '2-digit', minute: '2-digit' });
    const days = Math.round((new Date(today).setHours(0, 0, 0, 0) - new Date(d).setHours(0, 0, 0, 0)) / 86400000);
    if (days < 2) return (days === 1 ? T('Yesterday, ', 'Ieri, ') : T('Today, ', 'Oggi, ')) + time;
    return d.toLocaleDateString(T('en-GB', 'it-IT'), { day: 'numeric', month: 'long', year: d.getFullYear() === today.getFullYear() ? undefined : 'numeric' }) + ', ' + time;
  }

  /** Versions of playlist `id` or, without it, of the order of them all. */
  function pastPage(id) {
    const of = (data) => Object.assign(id ? { id } : {}, data);
    let items = null;
    async function load() {
      try { items = (await manage('history', of())).items; } catch (e) { say(reason(e), true); items = items || []; }
      p.empty = T('No changes yet: from now on every version is kept.', 'Ancora nessuna modifica: da qui in poi si tiene ogni versione.');
      redraw(p);
    }
    const p = page({
      get title() { return id ? T('History of “', 'Cronologia di «') + (listOf(id) || {}).name + T('”', '»') : T('History of the order', 'Cronologia dell\'ordine'); },
      note: T('Restoring deletes nothing', 'Ripristinare non cancella niente'),
      empty: T('One moment…', 'Un momento…'),
      rows: () => (items || []).map((v) => ({
        key: String(v.id), name: v.name || v.title, right: v.current ? T('Current', 'Attuale') : v.name ? '★' : '',
        text: join(when(v.at), v.author || (v.auto && T('automatic', 'automatica')), v.name && v.title, v.labels.slice(1).join(', ')),
        open: () => options(v),
      })),
      hints: () => T('OK compare, restore, give a name · Back returns', 'OK confronta, ripristina, dai un nome · Indietro torna'),
      update() { if (id && !listOf(id)) closePanel(); else load(); },
    });

    function options(v) {
      const title = (v.name || v.title) + ' · ' + when(v.at);
      choose(title, v.current ? T('This is the current version.', 'È la versione di adesso.') : '', [
        ...(v.current ? [] : [[T('What has changed since then', 'Che cosa è cambiato da allora'), () => diff(v)], [T('Restore', 'Ripristina'), () => ask(v)]]),
        [v.name ? T('Change name', 'Cambia nome') : T('Give a name', 'Dai un nome'), () => type({ name: T('Name of the version', 'Nome della versione'), value: v.name || '', max: 60, help: T('A version with a name is never deleted by itself. Empty = removes the name.', 'Una versione con un nome non si cancella mai da sola. Vuoto = toglie il nome.') }, (name) => change('keep', of({ version: v.id, name }), T('Saved.', 'Salvato.')))],
        [T('Close', 'Chiudi'), null],
      ], 0);
    }

    const ask = (v) => sure(T('Restore this version?', 'Ripristinare questa versione?'), when(v.at) + T('\nA version is added: you will be able to go back to the current one.', '\nSi aggiunge una versione: potrai tornare a quella di adesso.'), T('Restore', 'Ripristina'), () => change('restore', of({ version: v.id }), T('Restored.', 'Ripristinata.'), T('One moment…', 'Un momento…')).then((ok) => { if (ok) backTo(p); }));

    async function diff(v) {
      let answer;
      try { answer = await manage('compare', of({ version: v.id })); } catch (e) { say(reason(e), true); return; }
      const signs = { added: '＋ ', removed: '－ ', changed: '✎ ', moved: '⇅ ' };
      page({
        title: T('What changed', 'Che cosa è cambiato'), note: T('From the version of ', 'Dalla versione di ') + when(v.at).toLowerCase() + T(' to the current one', ' a quella di adesso'), empty: T('It is the same as the current one.', 'È uguale a quella di adesso.'),
        rows: () => (answer.total ? [{ key: '+', name: T('Restore that version', 'Ripristina la versione di allora'), open: () => ask(v) }] : []).concat(answer.items.map((c, i) => ({ key: 'c' + i, name: signs[c.kind] + c.title, text: c.detail || '' }))),
      });
    }
    load();
  }

  // --------------------------------------------------------------- devices

  function devicesPage() {
    page({
      title: T('Linked phones, computers and apps', 'Telefoni, computer e app collegati'), note: T('They manage these playlists from outside', 'Gestiscono queste playlist da fuori'),
      rows: () => [{ key: '+', name: T('Link a device', 'Collega un dispositivo'), text: T('Shows the address to open and the code', 'Mostra l\'indirizzo da aprire e il codice'), open: pair }].concat(
        state.devices.map((d) => ({
          key: d.id, name: d.name, text: d.app ? T('Palinsestra app: if synchronisation is on there, it keeps the playlists the same', 'App Palinsestra: se lì hai acceso la sincronia, tiene uguali le playlist') : T('From the browser', 'Dal browser'),
          open: () => sure(T('Unlink “', 'Scollegare «') + d.name + T('”?', '»?'), T('A new code will be needed to manage the playlists again.', 'Per gestire di nuovo le playlist servirà un codice nuovo.'), T('Unlink', 'Scollega'), () => change('unpair', { id: d.id }, T('Unlinked.', 'Scollegato.'))),
        })),
        state.devices.length > 1 ? [{ key: '-', name: T('Unlink all', 'Scollega tutti'), open: () => sure(T('Unlink all devices?', 'Scollegare tutti i dispositivi?'), '', T('Unlink all', 'Scollega tutti'), () => change('unpair', {}, T('No linked devices.', 'Nessun dispositivo collegato.'))) }] : [],
      ),
    });
  }

  async function pair() {
    say(T('One moment…', 'Un momento…'), false, true);
    try {
      const { urls, code } = await host.pair();
      say('');
      pairing = host.devices().length;
      choose(T('Code: ', 'Codice: ') + code.slice(0, 3) + ' ' + code.slice(3), T('Connect the other device to the same network as the TV, scan the QR code or open in the browser\n', 'Collega l\'altro dispositivo alla stessa rete della TV, inquadra il codice QR o apri nel browser\n') + urls.join(T('  or  ', '  o  ')) + T('\nand type the code. It is needed only the first time.\nFrom the Palinsestra app: “TVs and other devices”.', '\ne scrivi il codice. Serve solo la prima volta.\nDall\'app Palinsestra: «TV e altri dispositivi».'), [[T('Close', 'Chiudi'), null]], 0, {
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
      if (pairing !== null && devices.length > pairing) { closeChoice(); say(T('Linked: now you can manage the lists from there too.', 'Collegato: ora puoi gestire le liste anche da lì.')); }
      look();
    },
  };
  if (location.hash === '#manage') { history.replaceState(null, '', 'tv.html'); open(); }
})();
