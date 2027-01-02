// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Everything a Palinsestra server can do besides giving the channels:
// favourites, a channel's guide, catch-up, recordings and rules, films and series, search,
// reminders. It hooks into tv.js with `extra`. In the standalone app (`host`) the same requests are
// answered by the internal service (tv/webos/service), which does everything but recording.
'use strict';
const CONTROL = 'palinsestra-tv-control';
const ME = T('This TV is not allowed to record. Whoever manages the server must let its user record, then link the TV again with the code, from “Link a TV”.', 'Questa TV non ha il permesso di registrare. Chi amministra il server deve darlo al suo utente e poi ricollegare la TV con il codice, da «Collega una TV».');

/// What the server allows (`null` = version that does not say).
let features = null;

/// Request to the server. With [control] the recording permission applies.
async function ask(method, path, body, control) {
  if (host) {
    try { return { status: 200, data: await host.ask(method, path, body) }; } catch (e) {
      if (e.status === 409 && e.data && e.data.state) return { status: 409, data: e.data };
      throw e.status ? Object.assign(new Error(e.message + '.'), { locked: e.status === 423 }) : e;
    }
  }
  const r = await fetch(path, {
    method,
    headers: { Authorization: 'Bearer ' + (control && !parental.opened() ? store.get(CONTROL) : token) },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const data = await r.json().catch(() => null);
  if (r.ok || (r.status === 409 && data && data.state)) return { status: r.status, data };
  if (r.status === 401 && parental.drop()) return ask(method, path, body, control);
  if (r.status === 423) throw Object.assign(new Error(data.message + '.'), { locked: true });
  if (control && r.status === 401) { store.set(CONTROL, null); throw new Error(ME); }
  throw new Error((data && data.message) || T('The server answers with an error (', 'Il server risponde con un errore (') + r.status + ').');
}
const read = async (path, control) => (await ask('GET', path, undefined, control)).data;

/// Does [action] and, if it fails, says why.
async function attempted(action) {
  try { return await action(); } catch (e) { if (e.locked) { parental.unlock(e.message, () => attempted(action)); return undefined; } say(e instanceof TypeError ? (host ? T('The TV\'s internal service does not answer: try again.', 'Il servizio interno della TV non risponde: riprova.') : T('The server does not answer.', 'Il server non risponde.')) : e.message, true); return undefined; }
}

const day = (t) => new Date(t).toLocaleDateString(T('en-GB', 'it-IT'), { weekday: 'short', day: 'numeric', month: 'short' });
const moment = (t) => (new Date(t).toDateString() === new Date().toDateString() ? T('today', 'oggi') : day(t)) + ' ' + hour(t);
const clock = (s) => {
  s = Math.max(0, Math.floor(s));
  const two = (n) => String(n).padStart(2, '0'), h = Math.floor(s / 3600);
  return (h ? h + ':' + two(Math.floor(s / 60) % 60) : Math.floor(s / 60)) + ':' + two(s % 60);
};
const gb = (n) => (n >= 1e9 ? (n / 1e9).toFixed(1).replace('.', T('.', ',')) + ' GB' : Math.round(n / 1e6) + ' MB');

// ----------------------------------------------------------------- windows

// A question with a few answers, on top of everything (the video too).
let choice = null;
/// [link]: the text is an address, written in full; [code]: to be shown as a QR code too; [closed]:
/// it was closed, with or without an answer.
function choose(title, text, options, selected, { link = false, code = '', closed } = {}) {
  choice = { options, selected: selected || 0, closed };
  $('ask-title').textContent = title;
  $('ask-text').textContent = text || '';
  $('ask-text').hidden = !text;
  $('ask').classList.toggle('link', link);
  $('ask-code').hidden = !code || !qr.draw($('ask-code'), code);
  $('ask').hidden = false;
  drawChoice();
}
function drawChoice() {
  $('ask-list').replaceChildren(...choice.options.map(([label], i) => {
    const e = element('div', 'row' + (i === choice.selected ? ' selected' : ''), label);
    e.setAttribute('role', 'option');
    e.setAttribute('aria-selected', i === choice.selected);
    e.id = 'ask-' + i;
    e.dataset.index = i;
    return e;
  }));
  $('ask-list').setAttribute('aria-activedescendant', 'ask-' + choice.selected);
  $('ask-list').focus();
}
function closeChoice() {
  const { closed } = choice;
  choice = null;
  $('ask').hidden = true;
  if (closed) closed();
  if (view === 'panel') drawPanel(); else render();
}
function choiceKey(key) {
  const last = choice.options.length - 1;
  if (key === 'up') choice.selected = Math.max(0, choice.selected - 1);
  else if (key === 'down') choice.selected = Math.min(last, choice.selected + 1);
  else if (key === 'back') { closeChoice(); return true; }
  else if (key === 'ok') { const act = choice.options[choice.selected][1]; closeChoice(); if (act) act(); return true; }
  else return true;
  drawChoice();
  return true;
}

// Pages with a list, one on top of another: Back returns to the previous one. A page has: title,
// note, count(), row(i) (null = on its way), side(i), open(i), selected and, for the search,
// find(text). Optional: placeholder, filter (the search narrows the list, even with one letter or
// none), key(key) for keys of its own, hints(), shown() when you come back to it, closed(), over (at
// the side of the video instead of in its place). A row
// can be off or moving.
const panels = [];
let panelFrom = 'browse';
const panel = () => panels[panels.length - 1];

function openPanel(p) {
  if (view !== 'panel') { panelFrom = view; panels.length = 0; }
  p.selected = p.selected || 0;
  panels.push(p);
  showPanel();
}
function showPanel() {
  const p = panel();
  $('panel-list').replaceChildren();
  $('panel-find').hidden = !p.find;
  $('panel-input').maxLength = p.length || 100;
  $('panel-input').value = p.text || '';
  $('panel-input').placeholder = p.placeholder || T('Channels, programmes, films and series', 'Canali, programmi, film e serie');
  show('panel');
  drawPanel();
  if (p.find && !p.filter && !p.count()) $('panel-input').focus();
}
function closePanel() {
  const { closed } = panels.pop();
  if (closed) closed();
  if (panels.length) { showPanel(); if (panel().shown) panel().shown(); } else show(panelFrom === 'guide' || (panelFrom === 'watch' && playing) ? panelFrom : 'browse');
}

function drawPanel() {
  const p = panel();
  if (view !== 'panel' || !p) return;
  const typing = document.activeElement === $('panel-input');
  const count = p.count();
  p.selected = Math.max(0, Math.min(count - 1, p.selected));
  $('panel').classList.toggle('over', !!p.over && !!playing);
  write($('panel-title'), p.title);
  write($('panel-note'), p.note || '');
  $('panel-list').setAttribute('aria-label', p.title);
  $('panel-list').classList.toggle('active', !typing);
  drawList($('panel-list'), count, p.selected, (i, old) => {
    const r = p.row(i) || { key: 'attesa-' + i, name: '…' };
    const key = r.key + '|' + (r.image || '');
    let e = old.get(key);
    if (!e) {
      e = element('div', 'row');
      e.dataset.key = key;
      if (r.image) {
        const image = element('img', 'logo');
        image.alt = '';
        image.onerror = () => { image.style.visibility = 'hidden'; };
        image.src = r.image;
        e.append(image);
      }
      const text = element('div', 'text');
      text.append(element('div', 'name'), element('div', 'now'));
      const progress = element('div', 'progress');
      progress.append(element('span'));
      e.append(text, progress, element('span', 'count'));
    }
    e.classList.toggle('off', !!r.off);
    e.classList.toggle('moving', !!r.moving);
    write(e.querySelector('.name'), r.name);
    write(e.querySelector('.now'), r.text || '');
    e.querySelector('.now').hidden = !r.text;
    write(e.querySelector('.count'), r.right || '');
    e.querySelector('.progress').hidden = !r.progress;
    e.querySelector('.progress span').style.width = Math.min(100, (r.progress || 0) * 100) + '%';
    return e;
  });
  if (!count) $('panel-list').append(element('p', 'empty', p.empty || T('One moment…', 'Un momento…')));
  const s = (p.side && count && p.side(p.selected)) || null;
  $('panel').classList.toggle('wide', !p.side);
  $('panel-side').hidden = !p.side;
  if (s && $('panel-image').dataset.src !== (s.image || '')) {
    $('panel-image').dataset.src = s.image || '';
    $('panel-image').hidden = !s.image;
    if (s.image) $('panel-image').src = s.image; else $('panel-image').removeAttribute('src');
  }
  $('panel-about').textContent = (s && s.title) || '';
  write($('panel-facts'), (s && s.facts) || '');
  $('panel-text').textContent = (s && s.text) || '';
  write($('panel-hints'), typing ? T('Type and press OK · ↓ results · Back returns', 'Scrivi e premi OK · ↓ risultati · Indietro torna') : p.hints ? p.hints() : T('OK opens · CH+ CH− page', 'OK apre · CH+ CH− pagina') + (p.find ? T(' · ↑ at the top to type', ' · ↑ in cima per scrivere') : '') + T(' · Back returns', ' · Indietro torna'));
  if (!typing) $('panel-list').focus();
}
$('panel-image').onerror = () => { $('panel-image').hidden = true; };

function panelKey(key, event) {
  const p = panel();
  if (document.activeElement === $('panel-input')) {
    // Deleting a letter is not "Back"; the keyboard uses the rest.
    if (key === 'back' && event.keyCode !== 8) { closePanel(); return true; }
    if (key === 'ok') { find(); return true; }
    if (key === 'down' && p.count()) { $('panel-list').focus(); drawPanel(); return true; }
    return false;
  }
  if (p.key && p.key(key)) { redraw(p); return true; }
  switch (key) {
    case 'up':
      if (p.find && p.selected === 0) { $('panel-input').focus(); drawPanel(); return true; }
      p.selected--; break;
    case 'down': p.selected++; break;
    case 'pageUp': p.selected -= 8; break;
    case 'pageDown': p.selected += 8; break;
    case 'ok': case 'right': if (p.count() && p.row(p.selected)) p.open(p.selected); return true;
    case 'back': case 'left': closePanel(); return true;
    default: return !!key;
  }
  drawPanel();
  return true;
}
function find() {
  const p = panel(), text = $('panel-input').value.trim();
  if (text.length < 2 && !p.filter) { say(T('Type at least two letters.', 'Scrivi almeno due lettere.')); return; }
  p.text = text;
  $('panel-list').focus();
  attempted(() => p.find(text));
}
/// Redraws only if [p] is still the open page.
const redraw = (p) => { if (panel() === p) drawPanel(); };
/// Somebody is answering a question or typing: another window would take the keys away from them.
const occupied = () => !!choice || parental.modal() || !!$('type') || document.activeElement === $('panel-input');
/// What a page says when its request failed, instead of "One moment…" for ever.
const unread = (what) => T('Cannot read ', 'Non riesco a leggere ') + what + T(': go back and try again.', ': torna indietro e riprova.');

// ------------------------------------------------ favourites and reminders

// The same as the app's, kept in common by the server (`/sync`).
let shared = { rev: 0, state: { favorites: {}, reminders: {}, series: {} } };

async function loadShared() {
  const before = JSON.stringify(shared.state.favorites);
  shared = await read('sync');
  if (JSON.stringify(shared.state.favorites) !== before && channels.length) setChannels(channels, playlists);
}

/// Changes the shared state; if another device has changed it in the meantime it starts again from
/// what is there now.
async function changeShared(change) {
  let now = await read('sync');
  for (let i = 0; i < 5; i++) {
    change(now.state);
    const r = await ask('PUT', 'sync', now);
    now = r.data;
    if (r.status !== 409) { shared = now; if (channels.length) setChannels(channels, playlists); return; }
  }
  throw new Error(T('The server is busy: try again.', 'Il server è occupato: riprova.'));
}

const isFavorite = (c) => Object.values(shared.state.favorites).some((l) => l.includes(c.id));

function toggleFavorite(c) {
  const on = !isFavorite(c);
  return attempted(async () => {
    await changeShared((s) => {
      if (on) {
        const name = Object.keys(s.favorites)[0] || T('Favourites', 'Preferiti');
        s.favorites[name] = (s.favorites[name] || []).filter((x) => x !== c.id).concat(c.id);
      } else for (const name of Object.keys(s.favorites)) s.favorites[name] = s.favorites[name].filter((x) => x !== c.id);
    });
    say(on ? T('“', '«') + c.name + T('” is among the favourites.', '» è tra i preferiti.') : T('“', '«') + c.name + T('” is no longer among the favourites.', '» non è più tra i preferiti.'));
  });
}

const reminderKey = (c, p) => c.id + '@' + new Date(p.start).toISOString();
function toggleReminder(c, p) {
  const key = reminderKey(c, p), on = !shared.state.reminders[key];
  return attempted(async () => {
    await changeShared((s) => {
      if (on) s.reminders[key] = { channel: c.id, channelName: c.name, title: p.title, start: new Date(p.start).toISOString(), stop: new Date(p.stop).toISOString() };
      else delete s.reminders[key];
    });
    say(on ? T('You will be reminded two minutes before, if the TV is on Palinsestra.', 'Te lo ricordo due minuti prima, se la TV è su Palinsestra.') : T('Reminder removed.', 'Promemoria tolto.'));
  });
}

const reminded = new Set();
function checkReminders() {
  if (occupied() || document.hidden) return;
  for (const [key, r] of Object.entries(shared.state.reminders)) {
    const start = Date.parse(r.start), now = Date.now();
    if (reminded.has(key) || now < start - 120000 || now > start + 600000) continue;
    reminded.add(key);
    const c = channels.find((x) => x.id === r.channel);
    if (!c || (playing && playing.id === c.id)) continue;
    choose(r.title, (now < start ? T('It starts at ', 'Comincia alle ') : T('It started at ', 'È cominciato alle ')) + hour(r.start) + T(' on ', ' su ') + c.name + '.', [[T('Watch', 'Guarda'), () => play(c)], [T('Ignore', 'Ignora'), null]], 1);
    return;
  }
}

// --------------------------------------------------------------------- VPN

/// "Only the group", not "only the whole group".
const justIt = (t) => t.replace(/^tutt[oa] /, '').replace(/^the whole /, 'the ');
const VPN_WHAT = { channel: () => T('this channel', 'questo canale'), group: (n) => T('the whole group', 'tutto il gruppo') + quoted(n), playlist: (n) => T('the whole playlist', 'tutta la playlist') + quoted(n) };
const quoted = (n) => (n ? T(' “', ' «') + n + T('”', '»') : '');
const capital = (t) => t[0].toUpperCase() + t.slice(1);

/// Which way a channel goes, why, and every change in one step. With [g] it starts from that group,
/// of which [c] is a channel. [from] is the VPN offered.
function chooseVpn(c, done, g, from) {
  const path = (of, x) => 'tv/vpn?channel=' + encodeURIComponent((x || c).id) + '&of=' + of;
  /// Once chosen: marks up to date, and whoever is watching restarts from the new route.
  const changed = async () => {
    const before = playing && playing.id;
    await start();
    if (done) done();
    if (!host && playing && playing.id === before && !playing.item) { failures = 0; open(playing); }
  };
  attempted(async () => {
    const v = await read(path('channel'));
    if (!v.profiles.length) { say(T('No VPN. It is added ', 'Nessuna VPN. Si aggiunge ') + (host ? T('from “Manage”, under VPN.', 'da «Gestisci», alla voce VPN.') : T('from the server\'s page.', 'dalla pagina del server.')), true); return; }
    if (!v.editable) { say(T('Whoever manages the server chooses the VPN.', 'La VPN la sceglie chi amministra il server.'), true); return; }
    // An older server does not send `scopes`.
    const scopes = (v.scopes || v.levels.map((of) => ({ of, label: '', own: of === 'channel' && v.own, vpn: of === 'channel' && v.own ? v.vpn : null }))).filter((x) => !g || x.of !== 'channel');
    const current = g ? (await read(path('group')).catch(() => v)).vpn : v.vpn, nameOf = (id) => (v.profiles.find((p) => p.id === id) || {}).name;
    from = from || current || v.profiles[0].id;
    // Where a level already goes, counting the wider choices.
    const goes = (i) => { const r = scopes.slice(i).find((x) => x.own); return r ? r.vpn : i ? null : current; };
    const whom = (x) => VPN_WHAT[x.of](x.label), first = scopes[0], wide = scopes.slice(1).filter((x) => x.vpn), through = T(' through ', ' da ') + nameOf(from);
    const put = (of, body) => () => attempted(async () => { await ask('PUT', path(of), body); await changed(); });
    const cause = scopes.find((x) => x.own);
    const why = cause ? T('\nChosen for ', '\nScelta per ') + whom(cause) + '.' : !g && v.why ? T('\nChosen for ', '\nScelta per ') + quoted(v.why.label).trim() + '.' : current && v.scopes ? T('\nEverything goes through it: it is changed ', '\nCi passa tutto: si cambia ') + (host ? T('from “Manage”, under VPN.', 'da «Gestisci», alla voce VPN.') : T('from the server\'s page.', 'dalla pagina del server.')) : '';
    const options = [];
    scopes.forEach((x, i) => { if (goes(i) !== from) options.push([capital(whom(x)) + through, put(x.of, { vpn: from })]); });
    if (wide.length) options.push([T('Only ', 'Solo ') + justIt(whom(first)) + through + T(', and no longer ', ', e non più ') + wide.map(whom).join(T(' and ', ' e ')), put(first.of, { vpn: from, only: true })]);
    options.push([T('Several channels', 'Più canali') + through + '…', () => chooseMany(g || groups.find((x) => x.key === 'g:' + c.groupName) || { name: c.groupName, list: [c] }, from, nameOf(from), path, changed)]);
    if (current) options.push([capital(whom(first)) + T(': normal network', ': rete normale'), put(first.of, { vpn: null, only: true })]);
    for (const x of wide) options.push([T('Remove the VPN from ', 'Togli la VPN a ') + whom(x), put(x.of, { vpn: null, only: true })]);
    if (!current && first.own) options.push([T('Follow the group and the playlist again', 'Segui di nuovo il gruppo e la playlist'), put(first.of, { inherit: true })]);
    for (const p of v.profiles) if (p.id !== from) options.push([T('Use another VPN: ', 'Usa un\'altra VPN: ') + p.name + '…', () => chooseVpn(c, done, g, p.id)]);
    choose(g ? T('VPN for the group ', 'VPN per il gruppo ') + g.name : T('VPN for ', 'VPN per ') + c.name,
      (current ? T('Now it goes through ', 'Adesso passa da ') + nameOf(current) : T('Now it uses the normal network', 'Adesso usa la rete normale')) + '.' + why
      + (v.enabled ? '' : T('\nThe VPNs are off now: the choice applies when they are turned on again.', '\nLe VPN adesso sono spente: la scelta vale quando si riaccendono.')), options);
  });
}

/// Several channels of a group: OK puts one through the VPN or takes it out, at once.
function chooseMany(g, id, name, path, changed) {
  const on = new Map(g.list.map((c) => [c.id, c.vpn === name])), busy = new Set();
  let touched = false;
  const p = {
    title: T('Through ', 'Da ') + name,
    note: g.name,
    empty: T('No channels.', 'Nessun canale.'),
    count: () => g.list.length,
    row: (i) => { const c = g.list[i]; return { key: c.id, name: c.name, right: busy.has(c.id) ? '…' : on.get(c.id) ? '✓ VPN' : '' }; },
    open(i) {
      const c = g.list[i], want = !on.get(c.id);
      if (busy.has(c.id)) return;
      busy.add(c.id);
      redraw(p);
      attempted(async () => { await ask('PUT', path('channel', c), { vpn: want ? id : null, only: !want }); touched = true; on.set(c.id, want); }).then(() => { busy.delete(c.id); redraw(p); });
    },
    hints: () => T('OK puts it through the VPN or takes it out · Back when you have finished', 'OK lo fa passare dalla VPN o lo toglie · Indietro quando hai finito'),
    closed: () => { if (touched) changed(); },
  };
  openPanel(p);
}

/// A channel's link, even without starting it: it begins from the version being watched. Password
/// and token stay covered until asked for; the QR code contains the full link, so it only appears
/// then.
function showLink(c, done) {
  attempted(async () => {
    const { versions, provider } = await read('tv/link?channel=' + encodeURIComponent(c.id));
    if (!versions.length) { say(T('The server cannot relay this channel: only those allowed see the link.', 'Il server non può inoltrare questo canale: il link lo vede solo chi ha il permesso.'), true); return; }
    let i = Math.max(0, versions.findIndex((v) => c.variants && v.id === c.variants[versionOf(c)].id)), all = false;
    const draw = (selected) => {
      const v = versions[i], secret = [[v.url, v.hidden], [v.final, v.finalHidden]].some(([a, b]) => a && b && a !== b), open = all || !secret;
      const text = (versions.length > 1 ? T('Version ', 'Versione ') + (i + 1) + T(' of ', ' di ') + versions.length + ': ' + v.name + '\n\n' : '')
        + (open ? v.url : v.hidden)
        + (v.final ? T('\n\nLeads to:\n', '\n\nPorta a:\n') + (open ? v.final : v.finalHidden || v.final) : v.followed ? T('\n\nIt does not redirect to other addresses.', '\n\nNon rimanda ad altri indirizzi.') : '')
        + (provider ? '' : T('\n\nIt is the server\'s link: whoever manages the server sees the provider\'s one.', '\n\nÈ il link del server: quello del fornitore lo vede chi lo amministra.'))
        + (open ? secret ? T('\n\nIt contains the password or the token: do not show it to people you do not know.', '\n\nContiene la password o il token: non mostrarlo a chi non conosci.') : '' : T('\n\nThe login details recognised are covered.', '\n\nI dati d\'accesso riconosciuti sono coperti.'));
      const options = [];
      if (secret) options.push([all ? T('Cover again', 'Copri di nuovo') : T('Show all, with the QR code', 'Mostra tutto, con il codice QR'), () => { all = !all; draw(); }]);
      if (versions.length > 1) options.push([T('Next version', 'Versione dopo'), () => { i = (i + 1) % versions.length; draw(secret ? 1 : 0); }]);
      if (v.followed === false) options.push([T('Where does it lead?', 'Dove porta?'), () => attempted(async () => {
        Object.assign(v, (await read('tv/link?channel=' + encodeURIComponent(c.id) + '&follow=' + encodeURIComponent(v.id))).versions[i]);
        draw();
      })]);
      // On the TV there is nowhere to paste.
      if (!host && navigator.clipboard) options.push([T('Copy the whole link', 'Copia il link intero'), () => attempted(async () => { await navigator.clipboard.writeText(v.url); say(T('Link copied.', 'Link copiato.'), true); })]);
      options.push([T('Close', 'Chiudi'), done]);
      choose(T('Link of ', 'Link di ') + c.name, text, options, Math.min(selected || 0, options.length - 1), { link: true, code: open ? v.url : '' });
    };
    draw();
  });
}

// ---------------------------------------------- a channel's guide, catch-up

const canReplay = (c, p) => c.replayDays && Date.parse(p.start) < Date.now() && Date.parse(p.start) > Date.now() - c.replayDays * 86400000;
const isLive = (p) => Date.parse(p.start) <= Date.now() && Date.parse(p.stop) > Date.now();

let recordings = [];
async function loadRecordings() { if (!host) recordings = await read('tv/recordings', !!store.get(CONTROL)); }
/// Keeps "● REC" true over the video: recordings start and end by themselves, or from elsewhere.
const followRecordings = (shown) => { if (features && features.recordings && store.get(CONTROL) && !document.hidden) loadRecordings().then(() => { render(); if (shown === true && view === 'watch' && !choice) showBar(); else drawBar(); }).catch(() => {}); };
/// What went wrong is said once, over the video too; the rest is in the recordings.
const toldAlerts = new Set();
const followAlerts = () => { if (features && store.get(CONTROL) && !document.hidden && !choice) recorder('GET', 'alerts').then((all) => { const news = all.filter((a) => a.urgent && !toldAlerts.has(a.id + a.title)); news.forEach((a) => toldAlerts.add(a.id + a.title)); if (news.length) say('⚠ ' + news[0].title + (news.length > 1 ? T(', and more: ', ', e altri avvisi: ') + (news.length - 1) : '') + T('. See Recordings.', '. Vedi Registrazioni.')); }).catch(() => {}); };
/// The recording, scheduled or under way, of that programme.
const recordingOf = (c, p) => recordings.find((r) => r.channelId === c.id && (r.state === 'scheduled' || r.state === 'recording')
  && Math.abs(Date.parse(r.stop) - Date.parse(p.stop)) < 60000 && Date.parse(r.start) >= Date.parse(p.start) - 60000 && Date.parse(r.start) < Date.parse(p.stop));

function openGuide(c) {
  let list = [];
  const again = () => redraw(p);
  const commands = () => [
    { key: 'preferito', name: isFavorite(c) ? T('★ Remove from the favourites', '★ Togli dai preferiti') : T('☆ Add to the favourites', '☆ Aggiungi ai preferiti'), act: () => toggleFavorite(c).then(again) },
    ...(host ? [] : [{ key: 'registra', name: T('● Record now…', '● Registra adesso…'), act: () => recordNow(c, again) }]),
    { key: 'link', name: T('∞ Show link', '∞ Mostra link'), act: () => showLink(c) },
    ...(features.vpn ? [{ key: 'vpn', name: '⇄ VPN…', right: c.vpn || T('normal network', 'rete normale'), act: () => chooseVpn(c, again) }] : []),
    ...(parental.can ? [{ key: 'pin', name: T('⚿ Block with a PIN…', '⚿ Blocca con un PIN…'), right: c.pin === undefined ? '' : T('Blocked', 'Bloccato'), act: () => parental.menu(c, again) }] : []),
  ], top = commands().length;
  const p = {
    title: c.name,
    note: c.groupName,
    empty: '',
    count: () => top + list.length,
    row(i) {
      if (i < top) return commands()[i];
      const x = list[i - top];
      const right = recordingOf(c, x) ? T('● To be recorded', '● Si registra') : shared.state.reminders[reminderKey(c, x)] ? T('Reminder', 'Promemoria') : isLive(x) ? T('On air', 'In onda') : canReplay(c, x) ? T('Watch again', 'Da rivedere') : '';
      return { key: x.start, name: x.title || T('(untitled)', '(senza titolo)'), text: moment(x.start) + '–' + hour(x.stop), right, progress: isLive(x) ? parseFloat(percent(x)) / 100 : 0 };
    },
    side(i) {
      const x = list[i - top];
      return x ? { title: x.title, facts: moment(x.start) + '–' + hour(x.stop), text: x.description } : { image: pictureOf(c), title: c.name, text: list.length ? '' : p.about };
    },
    open(i) {
      if (i < top) commands()[i].act();
      else openProgramme(c, list[i - top], () => redraw(p));
    },
    about: T('Loading the guide…', 'Carico la guida…'),
  };
  openPanel(p);
  attempted(async () => {
    const from = new Date(Date.now() - (c.replayDays || 0) * 86400000 - 3600000), to = new Date(Date.now() + 3 * 86400000);
    const [found] = await Promise.all([read('v1/channels/' + c.id + '/guide?from=' + from.toISOString() + '&to=' + to.toISOString()), loadRecordings().catch(() => {})]);
    list = found.filter((x) => x.stop && (Date.parse(x.stop) > Date.now() || canReplay(c, x)));
    p.about = list.length ? '' : T('No guide for this channel.', 'Nessuna guida per questo canale.');
    const now = list.findIndex((x) => Date.parse(x.stop) > Date.now());
    if (p.selected === 0 && list.length) p.selected = top + Math.max(0, now);
    redraw(p);
  }).then(() => { if (p.about === T('Loading the guide…', 'Carico la guida…')) { p.about = ''; redraw(p); } });
}

/// Page of a programme: everything that can be done. [done] redraws whoever opened it.
function openProgramme(c, p, done) {
  const after = (work) => () => Promise.resolve(work()).then(() => { if (done) done(); });
  const live = isLive(p), over = Date.parse(p.stop) <= Date.now(), r = recordingOf(c, p), options = [];
  if (live) options.push([T('Watch', 'Guarda'), () => play(c)]);
  if (canReplay(c, p)) options.push([live ? T('Watch from the start', 'Guarda dall\'inizio') : T('Watch again', 'Rivedi'), () => playReplay(c, p)]);
  if (!over && !host) {
    if (r) options.push([r.state === 'recording' ? T('Stop the recording', 'Ferma la registrazione') : T('Cancel the recording', 'Annulla la registrazione'), after(() => endRecording(r))]);
    else options.push([T('Record', 'Registra'), after(() => record({ channel: c.id, title: p.title, start: live ? undefined : p.start, stop: p.stop }))]);
    options.push([T('Record all episodes', 'Registra tutte le puntate'), after(() => recordAlways(c, p.title))]);
  }
  if (!over && !live) options.push([shared.state.reminders[reminderKey(c, p)] ? T('Remove the reminder', 'Togli il promemoria') : T('Remind me', 'Ricordamelo'), after(() => toggleReminder(c, p))]);
  options.push([T('Close', 'Chiudi'), null]);
  const about = p.description || '';
  choose(p.title || T('(untitled)', '(senza titolo)'), c.name + ' · ' + moment(p.start) + '–' + hour(p.stop) + (about ? '\n' + (about.length > 400 ? about.slice(0, 400) + '…' : about) : ''), options);
}

function playReplay(c, p) {
  const start = Math.floor(Date.parse(p.start) / 1000), end = Math.floor(Date.parse(p.stop) / 1000);
  playItem({
    pin: c.pin, id: 'replay-' + c.id + '-' + start, name: p.title || c.name, about: T('Catch-up · ', 'Replay · ') + c.name + ' · ' + moment(p.start), total: end - start,
    // Not all archives allow seeking: then it is reopened further on.
    where: (skip) => (host ? { ask: 'tv/replay?channel=' + encodeURIComponent(c.id) + '&start=' + (start + skip) + '&end=' + end, skip } : { url: 'replay/' + c.id + '?token=' + encodeURIComponent(token) + '&start=' + (start + skip) + '&end=' + end, skip }),
  });
}

// ------------------------------------------------- films, catch-up, archive

/// Watch something that has an end. [item] has name, about, where(seconds already watched), and
/// optionally kind, total, at (where to resume from), entry.
function playItem(item) {
  item.item = true;
  item.at = item.at || 0;
  item.groupName = item.about;
  item.back = view === 'panel' || view === 'guide' ? view : 'browse';
  // The pages it was started from: others may open over the video, such as the one for the audio.
  item.under = { pages: panels.slice(), from: panelFrom };
  play(item);
}

const position = (item, video) => (item.skip || 0) + (video.currentTime || 0);
const lengthOf = (item, video) => (isFinite(video.duration) && video.duration > 0 ? (item.skip || 0) + video.duration : item.total || 0);

function seekItem(item, video, step) {
  const to = Math.max(0, position(item, video) + step), total = lengthOf(item, video);
  if (total && to >= total - 5) return;
  const inside = to - (item.skip || 0);
  if (isFinite(video.duration) && video.seekable.length && inside >= 0) video.currentTime = inside;
  // Closing the video writes where it was: the new place comes after.
  else if (item.where.length) { close(); item.at = to; open(item); }
}

let savedAt = 0;
/// Remembers where you got to, also to reopen after a drop.
function progress(item, video, now) {
  if (!video.currentTime) return;
  item.at = position(item, video);
  const total = lengthOf(item, video);
  if (!item.entry || !total || item.at < 10 || (!now && Date.now() - savedAt < 15000)) return;
  savedAt = Date.now();
  if (item.at < total * 0.95) { item.entry.watched = false; remember([{ ...item.entry, position: Math.floor(item.at), duration: Math.floor(total) }]); } else if (!item.entry.watched) finished(item, total);
}
function finished(item, total) {
  item.entry.watched = true;
  const changes = [{ ...item.entry, position: 0, watched: true, ...(total ? { duration: Math.floor(total) } : {}) }];
  // The next episode appears in "Continue watching".
  const next = item.next && !(seen.entries.get(keyOf(item.next)) || {}).watched && item.next;
  if (next) changes.push({ ...next, position: 0, later: 1 });
  remember(changes);
}

// Films begun, watched and "My list": shared among the devices.
const seen = { entries: new Map(), list: new Map() };
const keyOf = (x) => x.kind + '/' + x.id;
function takeSeen(data) { for (const part of ['entries', 'list']) seen[part] = new Map(data[part].filter((x) => !x.removed).map((x) => [keyOf(x), x])); }
const loadSeen = async () => takeSeen(await read('viewing'));
function remember(items, part) {
  const body = {};
  body[part || 'entries'] = items.map(({ later, ...x }) => ({ ...x, at: new Date(Date.now() + (later || 0)).toISOString() }));
  for (const x of body[part || 'entries']) if (x.removed) seen[part || 'entries'].delete(keyOf(x)); else seen[part || 'entries'].set(keyOf(x), x);
  return ask('POST', 'viewing', body).then((r) => takeSeen(r.data)).catch(() => {});
}

/// The poster of a title: on the TV alone the service downloads it, like the logos.
const posterOf = (id, url) => (!url ? undefined : host ? host.logo('poster?list=' + String(id).split('.')[0] + '&u=' + encodeURIComponent(url)) : url);

const kinds = { movie: { name: T('Films', 'Film'), one: T('film', 'film') }, series: { name: T('TV series', 'Serie TV'), one: T('series', 'serie') } };

function openCatalogue(kind) {
  let categories = null;
  const started = () => {
    const once = new Set();
    return [...seen.entries.values()].filter((x) => x.kind === kind && !x.watched).sort((a, b) => (a.at < b.at ? 1 : -1))
      .filter((x) => kind === 'movie' || (!once.has(x.seriesId) && once.add(x.seriesId)));
  };
  const saved = () => [...seen.list.values()].filter((x) => x.kind === kind).sort((a, b) => (a.at < b.at ? 1 : -1));
  const rows = () => [
    ...(started().length ? [[T('Continue watching', 'Continua a guardare'), started().length, () => openTitles(kind, T('Continue watching', 'Continua a guardare'), {}, started().map(titleOfEntry))]] : []),
    ...(saved().length ? [[T('My list', 'La mia lista'), saved().length, () => openTitles(kind, T('My list', 'La mia lista'), {}, saved().map((x) => ({ ...x, name: x.title })))]] : []),
    [T('Search…', 'Cerca…'), '', openSearch],
    [T('Recently added', 'Aggiunti di recente'), '', () => openTitles(kind, T('Recently added', 'Aggiunti di recente'), { sort: 'added' })],
    [T('All', 'Tutti'), '', () => openTitles(kind, T('All', 'Tutti'), {})],
    ...(categories || []).map((c) => [c.name, c.count, () => openTitles(kind, c.name, { category: c.id })]),
  ];
  const p = {
    title: kinds[kind].name, count: () => rows().length,
    row(i) { const [name, right] = rows()[i]; return { key: name + i, name, right: String(right) }; },
    open(i) { rows()[i][2](); },
  };
  openPanel(p);
  attempted(async () => { [categories] = await Promise.all([read('tv/films/' + kind + '/categories'), loadSeen()]); redraw(p); });
}

/// The film of an entry already watched, or the series of its episode.
const titleOfEntry = (x) => (x.seriesId === undefined ? { ...x, name: x.title } : { kind: 'series', id: x.seriesId, name: x.seriesName, poster: x.poster, category: x.category, note: 'S' + x.season + ' E' + x.number + ' · ' + x.title });

const PAGE = 60;
function openTitles(kind, title, query, ready) {
  const pages = new Map();
  let total = ready ? ready.length : null;
  const at = (i) => (ready ? ready[i] : (pages.get(Math.floor(i / PAGE)) || [])[i % PAGE]);
  function load(n) {
    if (ready || pages.has(n)) return;
    pages.set(n, []);
    const q = new URLSearchParams({ ...query, offset: n * PAGE, limit: PAGE });
    attempted(async () => {
      const d = await read('tv/films/' + kind + '?' + q);
      total = d.total;
      pages.set(n, d.titles);
      p.note = total === 1 ? T('1 title', '1 titolo') : total.toLocaleString(T('en-GB', 'it-IT')) + T(' titles', ' titoli');
      p.empty = T('No titles.', 'Nessun titolo.');
      redraw(p);
    }).then(() => {
      if (!pages.get(n).length) pages.delete(n);
      if (total === null) { p.empty = unread(T('the titles', 'i titoli')); redraw(p); }
    });
  }
  const p = {
    title: kinds[kind].name + ' · ' + title, count: () => total || 0,
    row(i) {
      const t = at(i);
      if (!t) { load(Math.floor(i / PAGE)); return null; }
      const s = seen.entries.get('movie/' + t.id);
      return { key: t.id, name: t.name, text: t.note || t.category, right: (kind === 'movie' && s && s.watched ? '✓ ' : '') + (t.year || ''), progress: kind === 'movie' && s && !s.watched && s.duration ? s.position / s.duration : 0 };
    },
    side(i) { const t = at(i); return t && { image: posterOf(t.id, t.poster), title: t.name, facts: factsOf(t) }; },
    open(i) { openTitle(kind, at(i)); },
  };
  openPanel(p);
  load(0);
}
const factsOf = (t) => [t.year, t.genre || t.category, t.duration ? Math.round(t.duration / 60) + ' min' : '', t.rating ? T('rating ', 'voto ') + String(t.rating).replace('.', T('.', ',')) : ''].filter(Boolean).join(' · ');

function openTitle(kind, t) {
  let d = null;
  const poster = () => (d && d.poster) || t.poster || undefined;
  const base = () => ({ poster: poster(), category: t.category || undefined });
  const episodes = () => (d ? d.seasons.reduce((all, s) => all.concat(s.episodes), []) : []);
  const entryOf = (e) => (e
    ? { kind: 'series', id: e.id, title: e.title, seriesId: t.id, seriesName: t.name, season: e.season, number: e.number, format: e.format, ...base() }
    : { kind: 'movie', id: t.id, title: t.name, format: d.format, ...base() });
  function start(e, over) {
    const entry = entryOf(e), old = seen.entries.get(keyOf(entry)), format = (e ? e.format : d.format) || 'mp4', all = episodes(), next = e && all[all.indexOf(e) + 1];
    playItem({
      id: keyOf(entry), entry, next: next && entryOf(next), name: e ? t.name + ' · S' + e.season + ' E' + e.number : t.name, about: e ? e.title : factsOf(d),
      kind: format === 'm3u8' ? 'hls' : format === 'ts' ? 'ts' : 'file', total: (e ? e.duration : d.duration) || 0, at: !over && old && !old.watched ? old.position || 0 : 0,
      where: () => (host ? { ask: 'tv/film?kind=' + kind + '&id=' + entry.id + '&format=' + format + (e ? '&series=' + t.id : '') } : { url: entry.kind + '/tv/' + encodeURIComponent(token) + '/' + entry.id + '.' + format }),
    });
  }
  function last() {
    const mine = [...seen.entries.values()].filter((x) => x.seriesId === t.id && x.kind === 'series').sort((a, b) => (a.at < b.at ? 1 : -1))[0];
    return (mine && !mine.watched && episodes().find((e) => e.id === mine.id)) || episodes().find((e) => !(seen.entries.get('series/' + e.id) || {}).watched) || episodes()[0];
  }
  function rows() {
    if (!d) return [];
    const inList = seen.list.has(kind + '/' + t.id);
    const list = { name: inList ? T('★ Remove from my list', '★ Togli dalla mia lista') : T('☆ Add to my list', '☆ Aggiungi alla mia lista'), act: () => { remember([{ kind, id: t.id, title: t.name, format: d.format, year: d.year || undefined, rating: d.rating || undefined, removed: inList, ...base() }], 'list'); redraw(p); } };
    const old = seen.entries.get('movie/' + t.id);
    const resume = (s) => (s && !s.watched && s.position > 10 ? T('▶ Resume from ', '▶ Riprendi da ') + clock(s.position) : T('▶ Watch', '▶ Guarda'));
    if (kind === 'movie') {
      return [
        { name: resume(old), act: () => start(null) },
        ...(old && !old.watched && old.position > 10 ? [{ name: T('From the start', 'Dall\'inizio'), act: () => start(null, true) }] : []),
        { name: old && old.watched ? T('✓ Mark as not watched', '✓ Segna da vedere') : T('Mark as watched', 'Segna come visto'), act: () => { remember([{ ...entryOf(null), position: 0, watched: !(old && old.watched) }]); redraw(p); } },
        list,
      ];
    }
    const e = last();
    return [
      ...(e ? [{ name: resume(seen.entries.get('series/' + e.id)), text: 'S' + e.season + ' E' + e.number + ' · ' + e.title, act: () => start(e) }] : []),
      list,
      ...episodes().map((x) => {
        const s = seen.entries.get('series/' + x.id);
        return { name: 'S' + x.season + ' E' + x.number + ' · ' + x.title, right: s && s.watched ? '✓' : x.duration ? Math.round(x.duration / 60) + ' min' : '', progress: s && !s.watched && s.duration ? s.position / s.duration : 0, episode: x, act: () => start(x) };
      }),
    ];
  }
  const p = {
    title: t.name, count: () => rows().length,
    row(i) { return { key: i + '', ...rows()[i] }; },
    side(i) { const e = rows()[i].episode; return { image: posterOf(t.id, poster()), title: e ? e.title : t.name, facts: e ? '' : factsOf(d), text: (e && e.plot) || d.plot }; },
    open(i) { rows()[i].act(); },
  };
  openPanel(p);
  attempted(async () => { [d] = await Promise.all([read('tv/films/' + kind + '/' + t.id), loadSeen()]); redraw(p); }).then(() => { if (!d) { p.empty = T('Details not available.', 'Scheda non disponibile.'); redraw(p); } });
}

// -------------------------------------------------------------- recordings

/// Recording is only allowed for TVs linked by the administrator.
async function recorder(method, path, body) {
  if (!store.get(CONTROL)) throw new Error(ME);
  return (await ask(method, 'v1/' + path, body, true)).data;
}
const record = (body, name) => attempted(async () => { recordings = await recorder('POST', 'recordings', body); setTimeout(followRecordings, 1500, true); const doubt = recordings.find((r) => r.channelId === body.channel && r.state === 'scheduled' && r.error && body.start && Date.parse(r.start) === Date.parse(body.start)); say(doubt ? T('Scheduled, but: ', 'In programma, ma: ') + doubt.error : T('The server records “', 'Il server registra «') + (body.title || name || T('the channel', 'il canale')) + T('”.', '».')); });
const recordAlways = (c, title) => attempted(async () => {
  await recorder('POST', 'rules', { text: title, match: 'exact', channelId: c.id });
  await loadRecordings();
  say(T('The server will record every new episode of “', 'Il server registrerà ogni nuova puntata di «') + title + T('” on ', '» su ') + c.name + '.');
});
const endRecording = (r) => attempted(async () => {
  recordings = r.state === 'recording' ? await recorder('POST', 'recordings/' + r.id + '/stop') : await recorder('DELETE', 'recordings/' + r.id);
  drawBar();
  say(r.state === 'recording' ? T('Stopped: the recorded part stays.', 'Fermata: la parte registrata resta.') : T('Recording cancelled.', 'Registrazione annullata.'));
});

async function recordNow(c, done) {
  // Better to know it now than after choosing for how long.
  if (!store.get(CONTROL)) { say(ME); return; }
  // Another device may have started, or stopped, a recording in the meantime.
  await loadRecordings().catch(() => {});
  const now = (programmes.get(c.id) || {}).now, minutes = (n) => new Date(Date.now() + n * 60000).toISOString();
  const go = (stop, title) => () => record({ channel: c.id, title, stop }, c.name).then(() => { if (done) done(); });
  const mine = recordings.find((r) => r.channelId === c.id && r.state === 'recording');
  choose(T('Record ', 'Registra ') + c.name, c.recordFrom ? T('It is recorded from the unprotected version of “', 'Si registra dalla versione non protetta di «') + c.recordFrom + T('”.', '».') : drmOf(c) === 'yes' ? T('It is protected by DRM: it cannot be recorded.', 'È protetto da DRM: non si può registrare.') : drmOf(c) ? T('It might be protected by DRM: in that case it is not recorded.', 'Potrebbe essere protetto da DRM: in quel caso non si registra.') : '', [
    ...(mine ? [[T('Stop “', 'Ferma «') + mine.title + T('”', '»'), () => endRecording(mine).then(() => { if (done) done(); })]] : []),
    ...(now && Date.parse(now.stop) > Date.now() ? [[T('Until the end of “', 'Fino alla fine di «') + now.title + T('” (', '» (') + hour(now.stop) + ')', go(now.stop, now.title)]] : []),
    [T('30 minutes', '30 minuti'), go(minutes(30))], [T('One hour', 'Un\'ora'), go(minutes(60))], [T('2 hours', '2 ore'), go(minutes(120))], [T('3 hours', '3 ore'), go(minutes(180))], [T('Cancel', 'Annulla'), null],
  ]);
}

/**
 * Entries to tick and act on together: the one page for recordings, guides, playlists and groups.
 * `items` are `{ id, name, text, all }` (`all: false` = "Select all" leaves it out); an action is
 * `{ name, on, ask, act }`: `on(item)` says which entries it is for, `ask(items)` gives title and text
 * of the confirmation (without it there is none), `act(items)` does it. `extra` adds fields to the panel.
 */
function openSeveral(title, items, actions, extra) {
  const ticked = new Set(), easy = items.filter((x) => x.all !== false), every = () => easy.length > 0 && easy.every((x) => ticked.has(x.id));
  const uses = actions.filter((a) => items.some((x) => !a.on || a.on(x)));
  const chosen = (a) => items.filter((x) => ticked.has(x.id) && (!a.on || a.on(x)));
  const p = Object.assign({
    title, note: T('OK ticks an entry, the commands are at the top', 'OK spunta una voce, i comandi sono in cima'),
    count: () => 1 + uses.length + items.length,
    row(i) {
      if (!i) return { key: '+tutte', name: T('Select all', 'Seleziona tutto'), right: every() ? '✓' : '', off: !easy.length };
      const a = uses[i - 1], x = items[i - 1 - uses.length];
      if (a) return { key: '+' + a.name, name: a.name, right: chosen(a).length ? String(chosen(a).length) : '', off: !chosen(a).length };
      return { key: 'v ' + x.id, name: x.name, text: x.text, right: ticked.has(x.id) ? '✓' : '' };
    },
    open(i) {
      const a = uses[i - 1], x = items[i - 1 - uses.length];
      if (!i) { if (every()) ticked.clear(); else for (const y of easy) ticked.add(y.id); } else if (x) { if (!ticked.delete(x.id)) ticked.add(x.id); } else {
        const now = chosen(a);
        if (!now.length) return;
        // Back to the list it came from, already up to date.
        const go = () => Promise.resolve(a.act(now)).then(() => { if (panel() === p) closePanel(); });
        if (!a.ask) { go(); return; }
        const [question, text] = a.ask(now);
        choose(question, text, [[T('Back', 'Indietro'), null], [a.name, go]], 0);
        return;
      }
      drawPanel();
    },
    hints: () => T('OK choose · CH+ CH− page · Back returns', 'OK scegli · CH+ CH− pagina · Indietro torna'),
  }, extra);
  openPanel(p);
  return p;
}
/** `act` on every entry, even if one fails; then it says how it went. */
async function forEach(items, act, done) {
  let n = 0, why = null;
  for (const x of items) try { await act(x); n++; } catch (e) { why = why || e; }
  if (why) await attempted(() => { throw why; }); else say(done + n + '.');
}

/** Recordings to delete, stop or cancel together. */
function severalRecordings(all, done) {
  const many = (n, one, more) => n + ' ' + (n === 1 ? one : more);
  const each = (method, end, said) => (list) => forEach(list, async (r) => { recordings = await recorder(method, 'recordings/' + r.id + end); }, said).then(done);
  openSeveral(T('Select several recordings', 'Scegli più registrazioni'), all.map((r) => Object.assign({}, r, {
    name: r.title, all: r.state === 'done' || r.state === 'failed',
    text: ({ recording: T('● In progress · ', '● In corso · '), scheduled: T('Scheduled · ', 'In programma · '), failed: T('Failed · ', 'Non riuscita · ') }[r.state] || '') + r.channel + ' · ' + moment(r.start) + (r.bytes ? ' · ' + gb(r.bytes) : ''),
  })), [
    {
      name: T('Delete', 'Elimina'), on: (r) => r.state === 'done' || r.state === 'failed', act: each('DELETE', '', T('Recordings deleted: ', 'Registrazioni eliminate: ')),
      ask: (l) => [T('Delete ', 'Eliminare ') + many(l.length, T('recording', 'registrazione'), T('recordings', 'registrazioni')) + '?', T('The files are deleted too, forever and for everyone. Space freed: ', 'Si eliminano anche i file, per sempre e per tutti. Spazio liberato: ') + gb(l.reduce((n, r) => n + (r.bytes || 0), 0)) + '.'],
    },
    {
      name: T('Stop', 'Ferma'), on: (r) => r.state === 'recording', act: each('POST', '/stop', T('Recordings stopped: ', 'Registrazioni fermate: ')),
      ask: (l) => [T('Stop ', 'Fermare ') + many(l.length, T('recording', 'registrazione'), T('recordings', 'registrazioni')) + '?', T('The recorded part stays.', 'La parte registrata resta.')],
    },
    {
      name: T('Cancel the scheduled ones', 'Annulla quelle in programma'), on: (r) => r.state === 'scheduled', act: each('DELETE', '', T('Scheduled recordings cancelled: ', 'Registrazioni in programma annullate: ')),
      ask: (l) => [T('Cancel ', 'Annullare ') + many(l.length, T('scheduled recording', 'registrazione in programma'), T('scheduled recordings', 'registrazioni in programma')) + '?', T('They will not be recorded.', 'Non si registreranno.')],
    },
  ]);
}

/// Writes one line, with the television's keyboard; [done] can refuse it by throwing.
function typeIn(title, note, text, length, done) {
  const write = (t) => { done(t); closePanel(); };
  const p = {
    title, note, text, length, filter: true, placeholder: title, count: () => 1,
    row: () => ({ key: 'vuoto', name: T('Leave it empty', 'Lascia vuoto') }),
    open: () => attempted(async () => write('')), find: write,
  };
  openPanel(p);
  $('panel-input').focus();
  drawPanel();
}

/// An automatic rule with all its options, one per row; [done] gets the rules once it is saved.
function openRule(rule, done) {
  const r = JSON.parse(JSON.stringify(rule)), before = JSON.stringify(r);
  let saved = false;
  const save = () => attempted(async () => {
    if (!(r.text || '').trim()) throw new Error(T('Write the title to look for first.', 'Scrivi prima il titolo da cercare.'));
    const rules = await recorder(r.id ? 'PUT' : 'POST', 'rules' + (r.id ? '/' + r.id : ''), r);
    saved = true;
    await loadRecordings();
    if (panel() === p) closePanel();
    done(rules);
    say(T('Rule saved.', 'Regola salvata.'));
  });
  const edit = {
    text: (f) => typeIn(f.name, f.hint || '', ruleForm.write(f, r, true), f.length || 100, (t) => { r[f.key] = ruleForm.read(f, t); }),
    choice: (f) => choose(f.name, '', f.options.map(([value, name]) => [name, () => { r[f.key] = value; redraw(p); }]), Math.max(0, f.options.findIndex((o) => o[0] === (r[f.key] === undefined ? f.first : r[f.key])))),
    flag: (f) => { r[f.key] = !r[f.key]; redraw(p); },
    days: (f) => openPanel({
      title: f.name, note: T('None ticked: every day', 'Nessuno spuntato: tutti i giorni'), count: () => 7,
      row: (i) => ({ key: 'g' + i, name: ruleForm.days[i], right: (r.days || []).includes(i + 1) ? '✓' : '' }),
      open(i) { const on = new Set(r.days); if (!on.delete(i + 1)) on.add(i + 1); r.days = [...on].sort(); drawPanel(); },
      hints: () => T('OK ticks or unticks · Back when you have finished', 'OK spunta o toglie · Indietro quando hai finito'),
    }),
    places(f) {
      const all = ruleForm.places(channels), on = new Map(ruleForm.chosen(r).map((x) => [x.key, x]));
      // What is chosen stays at the top while the list is open, so it can be removed.
      const first = [...on.values()];
      let list = [...first, ...all.filter((x) => !on.has(x.key))];
      openPanel({
        title: f.name, note: T('None ticked: all channels', 'Nessuno spuntato: tutti i canali'), filter: true, placeholder: T('Channel or group', 'Canale o gruppo'), empty: T('Nothing found.', 'Non trovo niente.'), count: () => list.length,
        row: (i) => { const x = list[i]; return { key: x.key, name: x.name, text: x.text, right: on.has(x.key) ? '✓' : '' }; },
        open(i) { const x = list[i]; if (!on.delete(x.key)) on.set(x.key, x); ruleForm.choose(r, [...on.values()]); drawPanel(); },
        find(text) { const words = text.toLowerCase().split(/\s+/).filter(Boolean); list = words.length ? all.filter((x) => words.every((w) => x.name.toLowerCase().includes(w))) : [...on.values(), ...all.filter((x) => !on.has(x.key))]; this.selected = 0; drawPanel(); },
        hints: () => T('OK ticks or unticks · ↑ at the top to search · Back when you have finished', 'OK spunta o toglie · ↑ in cima per cercare · Indietro quando hai finito'),
      });
    },
  };
  const tops = [
    [T('Save', 'Salva'), save],
    [T('What would it record?', 'Che cosa registrerebbe?'), () => attempted(async () => {
      const found = await recorder('POST', 'rules/preview', r);
      openPanel({ title: T('What it would record', 'Che cosa registrerebbe'), note: T('In the next 7 days', 'Nei prossimi 7 giorni'), empty: T('Nothing for now: the rule applies to the guide to come.', 'Per ora niente: la regola vale per la guida che arriverà.'), count: () => found.length, row: (i) => ({ key: 'p' + i, name: found[i].title, text: found[i].channel + ' · ' + moment(found[i].start) + '–' + hour(found[i].stop) }), open() {} });
    })],
  ];
  const p = {
    title: r.id ? T('Rule “', 'Regola «') + (r.label || r.text) + T('”', '»') : T('New rule', 'Nuova regola'), count: () => tops.length + ruleForm.fields.length,
    row(i) {
      if (i < tops.length) return { key: '+' + i, name: tops[i][0] };
      const f = ruleForm.fields[i - tops.length];
      return { key: f.key, name: f.name, text: ruleForm.shown(f, r) };
    },
    open(i) {
      if (i < tops.length) { tops[i][1](); return; }
      const f = ruleForm.fields[i - tops.length];
      (edit[f.kind] || edit.text)(f);
    },
    hints: () => T('OK changes · “Save” is at the top · Back returns', 'OK cambia · «Salva» è in cima · Indietro torna'),
    closed() {
      if (saved || JSON.stringify(r) === before) return;
      // Back, or a save that was refused, lose nothing: the rule opens again.
      let answered = false;
      const back = () => { if (!saved) openPanel(p); }, answer = (act) => () => { answered = true; if (act) act(); };
      setTimeout(() => choose(T('Save the changes to the rule?', 'Salvare le modifiche alla regola?'), '', [[T('Save', 'Salva'), answer(() => save().then(back))], [T('Keep editing', 'Continua a modificare'), answer(back)], [T('Throw them away', 'Buttale via'), answer()]], 0, { closed: () => setTimeout(() => { if (!answered) back(); }) }));
    },
  };
  openPanel(p);
}

function openRecordings() {
  let rules = [], alerts = [], known = false, arrived = false;
  const states = { recording: T('● In progress', '● In corso'), scheduled: T('Scheduled', 'In programma'), done: '', failed: T('Failed', 'Non riuscita') };
  const order = ['recording', 'scheduled', 'done', 'failed'];
  const sorted = () => [...recordings].sort((a, b) => order.indexOf(a.state) - order.indexOf(b.state) || (a.state === 'scheduled' ? 1 : -1) * (Date.parse(a.start) - Date.parse(b.start)));
  // With two recordings or more, and the permission, the first row is the one to choose several.
  const several = () => (store.get(CONTROL) && recordings.length > 1 ? 1 : 0), first = () => alerts.length + several();
  const p = {
    title: T('Recordings', 'Registrazioni'), empty: T('One moment…', 'Un momento…'), count: () => first() + recordings.length + rules.length + (store.get(CONTROL) && known ? 1 : 0),
    row(n) {
      const i = n - first(), a = alerts[n];
      if (a) return { key: '!' + a.id, name: (a.urgent ? '⚠ ' : '') + a.title, text: a.text + (a.at ? ' · ' + moment(a.at) : ''), right: T('To know', 'Da sapere') };
      if (i < 0) return { key: '+più', name: T('Select several', 'Scegli più voci'), text: T('To delete, stop or cancel them together', 'Per eliminarle, fermarle o annullarle insieme') };
      const r = sorted()[i];
      if (r) return { key: r.id, name: r.title, text: r.channel + ' · ' + moment(r.start) + '–' + hour(r.stop) + (r.bytes ? ' · ' + gb(r.bytes) : '') + (r.error ? ' · ' + r.error : ''), right: r.paused ? T('Paused', 'In pausa') : states[r.state] };
      const x = rules[i - recordings.length];
      if (!x) return { key: '+regola', name: T('New automatic rule…', 'Nuova regola automatica…'), text: T('It records by itself every programme that matches', 'Registra da sola ogni programma che corrisponde') };
      return { key: x.id, name: T('Always: ', 'Sempre: ') + (x.label || x.text), text: (x.channel || T('All channels', 'Tutti i canali')) + T(' · scheduled ', ' · in programma ') + x.planned + (x.blocked || []).map((b) => T(' · does not record on ', ' · non registra su ') + b.channel + ': ' + b.reason).join('') + (x.skipped ? T(' · skipped ', ' · saltate ') + x.skipped : ''), right: x.enabled ? T('Rule', 'Regola') : T('Rule off', 'Regola spenta') };
    },
    open(n) {
      const i = n - first(), a = alerts[n];
      if (a) {
        choose(a.title, a.text + (a.at ? '\n' + moment(a.at) : ''), [
          ...(a.dismissible ? [[T('Seen: do not show it again', 'Ho visto: non mostrarlo più'), () => attempted(async () => { alerts = await recorder('POST', 'alerts/seen', { ids: [a.id] }); }).then(() => redraw(p))]] : []),
          [T('Close', 'Chiudi'), null]]);
        return;
      }
      if (i < 0) { severalRecordings(sorted(), () => redraw(p)); return; }
      const r = sorted()[i], again = (work) => () => attempted(work).then(() => { redraw(p); });
      if (!r) {
        const x = rules[i - recordings.length], changed = (all) => { rules = all; redraw(p); };
        if (!x) { openRule(ruleForm.fresh(), changed); return; }
        choose(T('Rule “', 'Regola «') + x.text + T('”', '»'), T('Record every new episode on ', 'Registra ogni nuova puntata su ') + (x.channel || T('all channels', 'tutti i canali')) + '.', [
          [T('Edit…', 'Modifica…'), () => openRule(x, changed)],
          [x.enabled ? T('Turn off', 'Spegni') : T('Turn on', 'Accendi'), again(async () => { rules = await recorder('PUT', 'rules/' + x.id, { ...x, enabled: !x.enabled }); await loadRecordings(); })],
          [T('Delete the rule', 'Elimina la regola'), again(async () => { rules = await recorder('DELETE', 'rules/' + x.id); await loadRecordings(); })], [T('Close', 'Chiudi'), null]]);
        return;
      }
      const remove = () => choose(T('Delete “', 'Eliminare «') + r.title + T('”?', '»?'), T('The file is deleted too, forever.', 'Si elimina anche il file, per sempre.'), [[T('Cancel', 'Annulla'), null], [T('Delete', 'Elimina'), again(async () => { recordings = await recorder('DELETE', 'recordings/' + r.id); say(T('Deleted.', 'Eliminata.')); })]]);
      choose(r.title, r.channel + ' · ' + moment(r.start) + (r.error ? '\n' + r.error : ''), [
        ...(r.state === 'done' ? [[T('Watch', 'Guarda'), () => playItem({ pin: r.pin, id: 'rec-' + r.id, name: r.title, about: T('Recorded · ', 'Registrata · ') + r.channel + ' · ' + moment(r.start), kind: /\.mp4$/.test(r.file || '') ? 'file' : 'ts', total: Math.round((Date.parse(r.stop) - Date.parse(r.start)) / 1000), where: () => ({ url: 'recordings/' + r.id + '?token=' + encodeURIComponent(token) }) })]] : []),
        ...(r.state === 'recording' ? [[r.paused ? T('Resume', 'Riprendi') : T('Pause (this part does not stay)', 'Pausa (questo tratto non resta)'), again(async () => { recordings = await recorder('POST', 'recordings/' + r.id + (r.paused ? '/resume' : '/pause')); })]] : []),
        r.state === 'done' || r.state === 'failed' ? [T('Delete', 'Elimina'), remove] : [r.state === 'recording' ? T('Stop', 'Ferma') : T('Cancel the recording', 'Annulla la registrazione'), () => endRecording(r).then(() => redraw(p))],
        [T('Close', 'Chiudi'), null]]);
    },
  };
  openPanel(p);
  attempted(async () => {
    await loadRecordings();
    arrived = true;
    if (!store.get(CONTROL)) return;
    rules = await recorder('GET', 'rules');
    known = true;
    // An older server has no alerts.
    alerts = await recorder('GET', 'alerts').catch(() => []);
  }).then(() => { p.empty = !arrived ? unread(T('the recordings', 'le registrazioni')) : T('Nothing yet. You record from the guide of a channel: right arrow on the channel.', 'Ancora niente. Si registra dalla guida di un canale: freccia destra sul canale.'); if (several() && !alerts.length) p.selected = Math.max(p.selected, 1); redraw(p); });
}

// ------------------------------------------------------------------ search

function openSearch() {
  let rows = [];
  const p = {
    title: T('Search', 'Cerca'), empty: '', count: () => rows.length,
    row: (i) => rows[i], open: (i) => rows[i].act(),
    async find(text) {
      rows = [];
      p.empty = T('Searching…', 'Cerco…');
      drawPanel();
      const words = text.toLowerCase().split(/\s+/), q = encodeURIComponent(text), films = features && features.films;
      const none = () => ({ titles: [] });
      let why = null;   // the guide did not answer: the channels found are shown all the same
      const [shows, movies, series] = await Promise.all([
        read('v1/search?q=' + q).catch((e) => { why = e; return []; }),
        films ? read('tv/films/movie?limit=30&q=' + q).catch(none) : none(),
        films ? read('tv/films/series?limit=30&q=' + q).catch(none) : none(),
        loadRecordings().catch(() => {}),
      ]);
      const title = (kind) => (t) => ({ key: kind + t.id, name: t.name, text: t.category, right: kind === 'movie' ? T('Film', 'Film') : T('Series', 'Serie'), act: () => openTitle(kind, t) });
      rows = [
        ...channels.filter((c) => words.every((w) => c.name.toLowerCase().includes(w))).slice(0, 20).map((c) => ({ key: c.id, name: c.name, text: c.groupName, right: T('Channel', 'Canale'), act: () => play(c) })),
        ...movies.titles.map(title('movie')), ...series.titles.map(title('series')),
        ...shows.map((x) => ({ key: x.channelId + x.start, name: x.title, text: x.channel + ' · ' + moment(x.start) + '–' + hour(x.stop), right: T('On TV', 'In TV'), act: () => { const c = channels.find((y) => y.id === x.channelId); if (c) openProgramme(c, x, () => redraw(p)); } })),
      ];
      p.empty = why ? unread(T('the results', 'i risultati')) : T('No results for “', 'Nessun risultato per «') + text + T('”.', '».');
      p.selected = 0;
      redraw(p);
      if (why) throw why;
    },
  };
  openPanel(p);
}

// ------------------------------------------------------------------ hooks

const link = (c) => ['∞ Link', () => showLink(c, showBar)];

extra = {
  /// Entries at the top of the groups.
  groups(all) {
    if (!features) return [];
    const byId = new Map(all.map((c) => [c.id, c]));
    const lists = Object.entries(shared.state.favorites).map(([name, ids]) => ({ name: '★ ' + name, list: ids.map((id) => byId.get(id)).filter(Boolean) })).filter((g) => g.list.length);
    const page = (name, open) => ({ name, list: [], open });
    return [
      page(T('Search…', 'Cerca…'), openSearch),
      ...(features.films ? [page(T('▶ Films', '▶ Film'), () => openCatalogue('movie')), page(T('▶ TV series', '▶ Serie TV'), () => openCatalogue('series'))] : []),
      ...(features.recordings ? [page(T('● Recordings', '● Registrazioni'), openRecordings)] : []),
      ...lists,
    ];
  },
  /// Channels arrived: [found] are the possibilities declared by the server.
  ready(found) { features = found || null; if (features) { loadShared().catch(() => {}); followRecordings(); setTimeout(followAlerts, 8000); } },
  paired(control) { store.set(CONTROL, control || null); },
  active: () => !!features,
  /// The way of channels and groups can be chosen from here.
  vpnHere: () => !!features && !!features.vpn,
  channel: openGuide,
  key(name) {
    // On a group, yellow is its VPN.
    if (name === 'yellow' && view === 'browse' && column === 'groups' && extra.vpnHere() && isGroup(groups[group])) { chooseVpn(shown[0], null, groups[group]); return true; }
    const c = view === 'watch' ? playing : view === 'browse' ? shown[selected] : view === 'guide' ? guide.channel() : null;
    if (!features) return false;
    if (name === 'blue') { openSearch(); return true; }
    if (!c || c.item) return false;
    if (name === 'red' && !host) recordNow(c); else if (name === 'yellow') toggleFavorite(c).then(render); else return false;
    return true;
  },
  /// Buttons and labels for the bar over the video.
  actions: (c) => (!features ? [link(c)] : [
    ...(features.recordings ? [[T('● Record', '● Registra'), () => recordNow(c)]] : []),
    [isFavorite(c) ? T('★ Favourite', '★ Preferito') : T('☆ Favourite', '☆ Preferito'), () => toggleFavorite(c).then(showBar)],
    [T('Programmes', 'Programmi'), () => openGuide(c)],
    ...(features.vpn ? [['⇄ VPN', () => chooseVpn(c, showBar)]] : []),
    link(c),
  ]),
  tags: (c) => [
    ...(c.vpn ? [['VPN ' + c.vpn, '']] : []),
    ...(recordings.some((r) => r.channelId === c.id && r.state === 'recording') ? [['● REC', 'live']] : []),
    ...(isFavorite(c) ? [['★', '']] : []),
    ...(c.replayDays ? [[T('Catch-up', 'Replay'), '']] : []),
  ],
  modal: () => !!choice || parental.modal(),
  choiceKey: (key, digit) => (parental.modal() ? parental.key(key, digit) : choiceKey(key)),
  panelKey,
  redraw: drawPanel,
  /// End of a film or a catch-up: back to where you started from.
  closed(item) {
    if (item.back === 'panel' && item.under.pages.length) { panels.splice(0, panels.length, ...item.under.pages); panelFrom = item.under.from; showPanel(); } else show(item.back === 'guide' ? 'guide' : 'browse');
  },
  occupied,
  refresh: () => (features ? loadShared().catch(() => {}) : undefined),
  progress,
  finished(item) { if (item.entry && !item.entry.watched) finished(item, 0); },
  seek: seekItem,
  position,
  length: lengthOf,
  clock,
};

$('panel-find').addEventListener('submit', (e) => { e.preventDefault(); find(); });
$('panel-input').addEventListener('focus', drawPanel);
$('panel-list').addEventListener('click', (e) => {
  const row = e.target.closest('.row'), p = panel();
  if (!row || !p) return;
  p.selected = Number(row.dataset.index);
  $('panel-list').focus();
  drawPanel();
  panelKey('ok', e);
});
$('panel-list').addEventListener('wheel', (e) => { const p = panel(); if (p) { p.selected += e.deltaY > 0 ? 3 : -3; drawPanel(); } }, { passive: true });
$('ask-list').addEventListener('click', (e) => { const row = e.target.closest('.row'); if (row && choice) { choice.selected = Number(row.dataset.index); choiceKey('ok'); } });
setInterval(checkReminders, 15000);
setInterval(followRecordings, 30000);
setInterval(followAlerts, 300000);
setInterval(() => { if (features && token && !document.hidden) loadShared().catch(() => {}); }, 300000);
