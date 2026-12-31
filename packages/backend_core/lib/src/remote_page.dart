// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Generato da tools/embed_tv.dart: si modificano i file in tv/remote/.

/// Pagina per gestire le playlist da un altro dispositivo.
library;

const remoteHtml = r'''
<!DOCTYPE html>
<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
<html lang="it">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Playlist di Palinsestra</title>
<link rel="stylesheet" href="remote.css">
</head>
<body>
<header>
  <a id="back" href="#" hidden aria-label="Indietro">‹</a>
  <h1 id="title" tabindex="-1">Palinsestra</h1>
</header>

<form id="login" hidden>
  <p>Scrivi il codice mostrato sullo schermo di Palinsestra. Questo dispositivo resterà collegato.</p>
  <label for="code">Codice di sei cifre</label>
  <input id="code" inputmode="numeric" maxlength="7" autocomplete="off" required>
  <button class="main">Collega</button>
</form>

<main id="view" hidden>
  <p id="info" class="info"></p>
  <div id="list-buttons" class="row">
    <button id="change">Modifica</button>
    <button id="refresh-one">Aggiorna adesso</button>
    <a id="settings-link" class="button">Altre impostazioni</a>
    <button id="export">Esporta su file</button>
    <button id="remove">Togli</button>
    <a id="list-past" class="button">Cronologia</a>
  </div>
  <div id="export-choice" hidden>
    <p id="export-note" class="info"></p>
    <div class="row">
      <button id="export-clean">Scarica senza accesso</button>
      <button id="export-full">Scarica completo</button>
      <button id="export-cancel">Annulla</button>
    </div>
  </div>
  <div id="sort-field">
    <label for="sort">Ordine e numeri dei canali</label>
    <select id="sort"></select>
    <label for="sort-region" id="sort-region-label">Nazionale o regione</label>
    <select id="sort-region"></select>
    <p id="sort-note" class="info"></p>
  </div>
  <div id="route-field">
    <label for="route">Passa da</label>
    <select id="route"></select>
  </div>
  <h2 id="subtitle"></h2>
  <div id="search-field">
    <label for="search" class="hidden">Cerca</label>
    <input id="search" type="search" autocomplete="off" placeholder="Cerca…">
  </div>
  <div id="bulk" class="row">
    <button id="all">Mostra tutti</button>
    <button id="none">Nascondi tutti</button>
    <button id="reset">Ordine originale</button>
  </div>
  <p id="hint" class="info"></p>
  <ul id="rows"></ul>
  <button id="more" hidden>Mostra altri</button>
  <div id="home-buttons" class="row">
    <a id="add" class="button main" href="#new">Aggiungi playlist</a>
    <button id="refresh">Aggiorna tutte</button>
    <a id="vpn-link" class="button" href="#vpn">VPN</a>
    <a id="order-past" class="button" href="#past">Cronologia dell'ordine</a>
  </div>
  <button id="leave" class="quiet">Scollega questo dispositivo</button>
</main>

<form id="edit" novalidate hidden>
  <div id="type-field">
    <label for="type">Tipo di lista</label>
    <select id="type"><option value="m3u">Link (M3U, JSON o XML)</option><option value="xtream">Xtream Codes (server, utente, password)</option></select>
  </div>
  <p id="keep" class="info">Indirizzi e password salvati non si possono rileggere: lascia vuoto ciò che non cambia.</p>
  <div id="m3u">
    <label for="url">Link della playlist</label>
    <input id="url" type="url" autocapitalize="none" autocomplete="off" spellcheck="false" placeholder="https://…">
  </div>
  <div id="xtream">
    <label for="server">Server</label>
    <input id="server" autocapitalize="none" autocomplete="off" spellcheck="false" placeholder="tv.esempio.it:8080">
    <label for="username">Utente</label>
    <input id="username" autocapitalize="none" autocomplete="off" spellcheck="false">
    <label for="password">Password</label>
    <input id="password" type="password" autocomplete="new-password">
  </div>
  <label for="name">Nome <span id="name-note">(facoltativo)</span></label>
  <input id="name" maxlength="60" autocomplete="off">
  <div id="guide-field">
    <label for="guide">Link della guida XMLTV (facoltativo: di solito lo dice la lista)</label>
    <input id="guide" type="url" autocapitalize="none" autocomplete="off" spellcheck="false">
  </div>
  <button id="save" class="main">Salva</button>
</form>

<section id="settings" hidden>
  <p id="set-when" class="info"></p>
  <label for="set-every">Aggiornamento automatico</label>
  <select id="set-every"></select>
  <label id="set-adaptive-row" class="check"><input id="set-adaptive" type="checkbox" class="switch" role="switch"> Adattivo: più spesso se la lista cambia spesso, più di rado se resta uguale</label>
  <label class="check"><input id="set-fresh" type="checkbox" class="switch" role="switch"> Mostra da soli i gruppi che la lista aggiungerà</label>
  <form id="set-agent-form">
    <label for="set-agent">User-Agent (solo se il fornitore lo chiede)</label>
    <input id="set-agent" maxlength="300" autocapitalize="none" autocomplete="off" spellcheck="false" placeholder="Quello di Palinsestra">
    <div class="row"><button>Salva</button></div>
  </form>
  <form id="set-login">
    <h2>Accesso</h2>
    <p class="info">Per cambiare utente, password o token senza riscrivere il link. Quelli salvati non si possono rileggere: lascia vuoto ciò che non cambia.</p>
    <label for="set-user">Utente</label>
    <input id="set-user" autocapitalize="none" autocomplete="off" spellcheck="false">
    <label for="set-password">Password</label>
    <input id="set-password" type="password" autocomplete="new-password">
    <label for="set-token">Token</label>
    <input id="set-token" type="password" autocomplete="new-password">
    <div class="row"><button>Salva l'accesso</button></div>
  </form>
  <h2>Guide TV</h2>
  <ul id="set-guides"></ul>
  <form id="set-guide">
    <label for="set-guide-url">Aggiungi il link di una guida XMLTV</label>
    <input id="set-guide-url" type="url" autocapitalize="none" autocomplete="off" spellcheck="false" placeholder="https://…" required>
    <div class="row"><button>Aggiungi la guida</button></div>
  </form>
  <h2>Regole</h2>
  <p class="info">Si riapplicano da sole a ogni aggiornamento, dalla prima all'ultima. La lista originale non cambia.</p>
  <ul id="set-rules"></ul>
  <form id="set-rule">
    <label for="rule-action">Che cosa fare</label>
    <select id="rule-action"></select>
    <label for="rule-mode" id="rule-mode-label">Se il nome</label>
    <select id="rule-mode"></select>
    <label for="rule-pattern">Testo (maiuscole indifferenti)</label>
    <input id="rule-pattern" maxlength="500" autocapitalize="none" autocomplete="off" spellcheck="false" required>
    <div id="rule-target-field">
      <label for="rule-target">Nome del gruppo (vuoto = nessun gruppo)</label>
      <input id="rule-target" maxlength="200" autocomplete="off">
    </div>
    <div class="row"><button id="rule-save">Aggiungi la regola</button><button id="rule-cancel" type="button" hidden>Annulla</button></div>
  </form>
</section>

<section id="vpn" hidden>
  <div id="vpn-general">
    <label class="check"><input id="vpn-on" type="checkbox" class="switch" role="switch"> VPN accese</label>
    <label for="vpn-everything">Tutto ciò che non ha una scelta sua passa da</label>
    <select id="vpn-everything"></select>
    <p class="info">Per una sola playlist, gruppo o canale: aprilo dall'elenco delle playlist, o tocca ⠿ accanto al nome.</p>
    <label class="check"><input id="vpn-auto" type="checkbox" class="switch" role="switch" aria-describedby="vpn-auto-note"> Se un canale non è disponibile da qui, cerca da sola la VPN giusta</label>
    <p class="info" id="vpn-auto-note">Usala solo per i canali che hai il diritto di vedere anche da qui, per esempio con il tuo abbonamento mentre sei in viaggio.</p>
    <ul id="vpn-list"></ul>
    <div id="vpn-chosen">
      <h2>Scelte fatte</h2>
      <ul id="vpn-rules"></ul>
    </div>
  </div>
  <h2>Aggiungi una VPN</h2>
  <form id="vpn-add">
    <p class="info">Serve il file .ovpn (OpenVPN) o .conf (WireGuard) che dà il tuo servizio VPN. Vale solo per Palinsestra, non per il resto del dispositivo.</p>
    <label for="vpn-file">File</label>
    <input id="vpn-file" type="file">
    <details>
      <summary>Oppure incolla il testo</summary>
      <label for="vpn-text" class="hidden">Testo del file</label>
      <textarea id="vpn-text" rows="6" autocapitalize="none" autocomplete="off" spellcheck="false"></textarea>
    </details>
    <label for="vpn-name">Nome</label>
    <input id="vpn-name" maxlength="60" autocomplete="off" placeholder="Casa">
    <label for="vpn-user">Utente (solo se il servizio lo chiede)</label>
    <input id="vpn-user" autocapitalize="none" autocomplete="off" spellcheck="false">
    <label for="vpn-password">Password</label>
    <input id="vpn-password" type="password" autocomplete="new-password">
    <button id="vpn-save" class="main">Aggiungi</button>
  </form>
</section>

<section id="past" hidden>
  <div id="past-of" class="row">
    <a id="past-settings" class="button">Impostazioni</a>
    <a id="past-content" class="button">Canali modificati nell'editor</a>
  </div>
  <p id="past-info" class="info"></p>
  <label id="past-named" class="check"><input id="past-only" type="checkbox" class="switch" role="switch"> Solo quelle con un nome</label>
  <ul id="versions"></ul>
</section>

<p id="message" role="status" aria-live="polite"></p>
<script src="remote.js"></script>
</body>
</html>
''';

const remoteCss = r'''
/* SPDX-License-Identifier: GPL-3.0-or-later */
:root { color-scheme: dark; }
* { box-sizing: border-box; }
[hidden] { display: none !important; }
body { max-width: 40rem; margin: auto; padding: 1rem 1rem 5rem; background: #0f1613; color: #f2f6f4; font: 1.1rem/1.4 system-ui, sans-serif; overflow-wrap: anywhere; }
header { display: flex; align-items: center; gap: .5rem; }
h1 { font-size: 1.5rem; color: #7fdcc0; margin: .5rem 0; outline: none; }
h2 { font-size: 1.2rem; margin: 1.5rem 0 .5rem; }
#back { width: 3rem; height: 3rem; line-height: 2.6rem; text-align: center; font-size: 2rem; color: inherit; text-decoration: none; border-radius: .6rem; background: #1d2925; flex: none; }
label { display: block; margin: 1rem 0 .3rem; }
.hidden { position: absolute; clip-path: inset(50%); width: 1px; height: 1px; overflow: hidden; }
input, select, button, .button { min-height: 3rem; padding: .6rem .9rem; border-radius: .6rem; border: 1px solid #8fa39a; background: #1d2925; color: inherit; font: inherit; }
input:not([type=checkbox]), select { width: 100%; }
button, .button { cursor: pointer; text-decoration: none; }
button:disabled { opacity: .5; cursor: default; }
:focus-visible { outline: 3px solid #fff; outline-offset: 2px; }
.main { background: #7fdcc0; color: #06261d; font-weight: 700; }
form .main { width: 100%; margin-top: 1.5rem; }
.quiet { margin-top: 2rem; border-color: transparent; background: none; text-decoration: underline; padding-left: 0; }
.row { display: flex; flex-wrap: wrap; gap: .6rem; margin: .8rem 0; }
.info, small { color: #b9c8c1; font-size: 1rem; }
.bad, small.bad { color: #ffb8ad; }
ul { list-style: none; margin: .5rem 0; padding: 0; }
li { display: flex; flex-wrap: wrap; align-items: center; background: #17211d; border-radius: .7rem; margin-bottom: .5rem; }
li.moving { background: #2b3d37; box-shadow: 0 0 0 2px #7fdcc0; }
li.off .name { color: #b9c8c1; }
.handle { flex: none; width: 3rem; min-height: 3.5rem; padding: 0; border: 0; background: none; font-size: 1.4rem; color: #b9c8c1; touch-action: none; cursor: grab; user-select: none; -webkit-user-select: none; }
.name { flex: 1; min-width: 0; min-height: 3.5rem; padding: .5rem .2rem; border: 0; background: none; text-align: left; color: inherit; text-decoration: none; display: flex; flex-direction: column; justify-content: center; }
a.name::after { content: none; }
.number { flex: none; min-width: 2.5rem; text-align: right; padding-right: .6rem; color: #7fdcc0; }
.switch { flex: none; appearance: none; -webkit-appearance: none; width: 3.4rem; height: 2rem; min-height: 0; margin: .75rem; padding: 0; border-radius: 1rem; border: 2px solid #8fa39a; background: #0f1613; position: relative; cursor: pointer; }
.switch::after { content: ''; position: absolute; top: .2rem; left: .2rem; width: 1.3rem; height: 1.3rem; border-radius: 50%; background: #8fa39a; }
.switch:checked { background: #7fdcc0; border-color: #7fdcc0; }
.switch:checked::after { left: auto; right: .2rem; background: #06261d; }
.moves { width: 100%; display: flex; flex-wrap: wrap; gap: .4rem; padding: 0 .6rem .6rem; }
.moves button { flex: 1; padding: .4rem; }
#message { position: fixed; left: 0; right: 0; bottom: 0; margin: 0; padding: .9rem 1rem; text-align: center; background: #22312c; }
#message:empty { display: none; }
.undo { margin-left: .75rem; }
textarea { width: 100%; padding: .6rem .9rem; border-radius: .6rem; border: 1px solid #8fa39a; background: #1d2925; color: inherit; font: .9rem/1.3 ui-monospace, monospace; }
summary { padding: .8rem 0; cursor: pointer; }
#versions li { padding: .6rem .9rem; }
#versions .name { flex: 1 0 100%; min-height: 0; padding: 0; }
#versions .row, #versions form { width: 100%; margin: .5rem 0 0; }
#versions .row button { flex: 1 0 auto; padding: .4rem .7rem; }
#versions .changes { width: 100%; margin: .6rem 0 0; }
#versions .changes li { display: block; margin: 0; padding: .3rem 0; background: none; border-radius: 0; border-top: 1px solid #2b3d37; }
#past-of .button[aria-current] { border-color: #7fdcc0; color: #7fdcc0; }
.check { display: flex; align-items: center; gap: .3rem; }
.check .switch { margin-left: 0; }
.moves label { width: 100%; margin: .4rem 0 0; }
.vpn { padding: .6rem .9rem; }
.vpn > div { width: 100%; }
.vpn small { display: block; }
.vpn .row { margin: .5rem 0 0; }
.vpn .row button { flex: 1; }
''';

const remoteJs = r'''
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Managing the playlists from another device on the home network. The same page is served by the
// webOS app (tv/webos/service/remote.js) and by the Android app (app/lib/src/remote_lists.dart):
// same requests, same responses. Full addresses and passwords never get this far.
//
// Three levels with the same rows (handle, name, switch): playlists, groups, channels. The address
// says where you are, so "back" works:
// #  ·  #list=ID  ·  #list=ID&in=SUBGROUPS_OF  ·  #list=ID&group=KEY  · #new  ·  #edit=ID  ·
// #settings=ID  ·  #vpn  ·  #past[=ID[&of=content]]
'use strict';
const KEY = 'palinsestra-remote';
const $ = (id) => document.getElementById(id);
const store = {
  get() { try { return localStorage.getItem(KEY); } catch (e) { return null; } },
  set(v) { try { if (v) localStorage.setItem(KEY, v); else localStorage.removeItem(KEY); } catch (e) { /* valid as long as the page is open */ } },
};
const thousands = (n) => n.toLocaleString('it-IT');

let token = store.get(), state = null;
let place = {};          // { list, in, group, form }
let rows = [], total = 0; // rows on screen and how many there are in all
let visit = 0;           // changes at every page: late responses are thrown away
let pending = 0, queue = Promise.resolve(), timer = null, sayTimer = null;

function say(text, bad, ms) {
  clearTimeout(sayTimer);
  $('message').textContent = text || '';
  $('message').className = bad ? 'bad' : '';
  if (text && !bad) sayTimer = setTimeout(() => say(''), ms || 4000);
}

/**
 * A request. Sometimes a TV's network accepts the connection and then goes
 * silent: after a few seconds it retries with a new one. Edits carry an `op`,
 * so whoever receives them twice carries them out only once.
 */
async function ask(path, data, wait) {
  const body = data ? JSON.stringify(Object.assign({ op: Date.now().toString(36) + Math.random().toString(36).slice(2) }, data)) : undefined;
  const tries = path === 'login' ? 1 : data ? 30 : 3;
  let r, answer;
  for (let i = 1; !answer; i++) {
    const stop = new AbortController(), late = setTimeout(() => stop.abort(), path === 'login' ? 15000 : wait || 4000);
    try {
      r = await fetch(path, { method: data ? 'POST' : 'GET', headers: token ? { Authorization: 'Bearer ' + token } : {}, body, signal: stop.signal });
      answer = await r.json();
    } catch (e) {
      // Nobody listening: retrying for long is pointless.
      if (i >= tries || (!stop.signal.aborted && i >= 3)) throw new Error('Palinsestra non risponde. È aperta e in primo piano?');
      if (!stop.signal.aborted) await new Promise((done) => setTimeout(done, 700));
    } finally { clearTimeout(late); }
  }
  if (r.status === 401 && token) { token = null; store.set(null); showLogin(); }
  if (!r.ok) throw new Error(answer.message);
  return answer;
}

/** Sends the edits one at a time, in the order in which they are made. */
function change(path, data, done) {
  pending++;
  const mine = queue.then(async () => {
    try { state = await ask('api/' + path, data); say(done || ''); return true; } catch (e) { say(e.message, true); return false; } finally { pending--; }
  });
  queue = mine;
  return mine;
}

// --------------------------------------------------------------- where you are

const listNow = () => state && state.lists.find((l) => l.id === place.list);
const link = (parts) => '#' + Object.keys(parts).map((k) => k + '=' + encodeURIComponent(parts[k])).join('&');

function showLogin() {
  visit++;
  clearTimeout(timer);
  $('view').hidden = $('edit').hidden = $('settings').hidden = $('vpn').hidden = $('past').hidden = $('back').hidden = true;
  $('login').hidden = false;
  $('title').textContent = 'Palinsestra';
  $('code').focus();
}

async function go() {
  if (!token) { showLogin(); return; }
  const mine = ++visit;
  const p = new URLSearchParams(location.hash.slice(1));
  place = { list: p.get('list') || p.get('edit') || p.get('settings') || p.get('past'), settings: p.has('settings'), past: p.has('past'), of: p.get('of'), in: p.get('in'), group: p.get('group'), form: p.has('new') || p.has('edit'), vpn: p.has('vpn') };
  $('search').value = '';
  $('export-choice').hidden = true;
  try {
    if (!state) state = await ask('api/state');
  } catch (e) {
    if (mine !== visit) return;
    say(e.message, true);
    if (token) setTimeout(() => { if (mine === visit) go(); }, 4000);
    return;
  }
  if (mine !== visit) return;
  if ((place.list && !listNow()) || (place.settings && !state.settings) || (place.vpn && !state.vpn) || (place.past && !state.history)) { location.replace('#'); return; }
  $('login').hidden = true;
  $('edit').hidden = !place.form;
  $('settings').hidden = !place.settings;
  $('view').hidden = place.form || place.vpn || place.settings || place.past;
  $('past').hidden = !place.past;
  $('vpn').hidden = !place.vpn;
  $('back').hidden = !(place.form || place.list || place.vpn || place.past);
  $('back').href = (place.form || place.settings || place.past) && place.list ? link({ list: place.list }) : place.group !== null || place.in ? link({ list: place.list }) : '#';
  rows = [];
  $('rows').replaceChildren();
  scrollTo(0, 0);
  if (place.settings) await openSettings(); else if (place.vpn) { $('title').textContent = 'VPN su ' + state.device; $('vpn-add').reset(); drawVpn(); } else if (place.past) await openPast(); else if (place.form) openForm(); else { frame(); await load(); }
  watch();
}

/** Country without numbering being looked at: only the reason is given. */
let peeked = -1;

/**
 * Possible orders: the list's, or the digital terrestrial numbers. First the
 * country, then "National" or a region; where they are missing it says why.
 */
function orders(now) {
  const select = $('sort'), region = $('sort-region'), option = (value, name) => new Option(name, value);
  const none = state.unnumbered || [], all = JSON.stringify([state.orders, none]);
  if (select.dataset.all !== all) {
    select.dataset.all = all;
    const group = (label, items) => { const g = document.createElement('optgroup'); g.label = label; g.append(...items); return g; };
    select.replaceChildren(option('list', 'Come nella lista'), group('Numeri della TV (LCN)', state.orders.map((c, i) => option('c' + i, c.name))),
      ...(none.length ? [group('Senza numerazione', none.map((c, i) => option('n' + i, c.name)))] : []));
    peeked = -1;
  }
  const at = state.orders.findIndex((c) => c.items.some((o) => o.sort === now)), country = state.orders[at];
  select.value = peeked >= 0 ? 'n' + peeked : country ? 'c' + at : 'list';
  const regions = peeked < 0 && country && country.items.length > 1;
  $('sort-region-label').hidden = region.hidden = !regions;
  if (regions) { region.replaceChildren(...country.items.map((o, i) => option(o.sort, i ? o.name : 'Nazionale'))); region.value = now; }
  const note = peeked >= 0 ? none[peeked].note : country && !regions ? country.note || '' : '';
  $('sort-note').textContent = note;
  $('sort-note').hidden = !note;
}

/** Everything around the rows. */
function frame() {
  const list = listNow(), inside = !!list && !place.in && place.group === null;
  $('title').textContent = list ? list.name : 'Playlist su ' + state.device;
  document.title = $('title').textContent + ' · Palinsestra';
  $('list-buttons').hidden = !inside;
  $('refresh-one').hidden = $('settings-link').hidden = !state.settings;
  if (inside) { $('settings-link').href = link({ settings: list.id }); $('refresh-one').disabled = state.loading || !list.enabled; }
  $('export').hidden = !inside || !state.export || !list.enabled;
  if (!inside || !list.enabled) $('export-choice').hidden = true;
  $('sort-field').hidden = !inside || !list.enabled;
  if (inside) orders(list.sort);
  $('vpn-link').hidden = !state.vpn;
  $('order-past').hidden = !state.history || !state.lists.length;
  $('list-past').hidden = !state.history;
  if (inside) $('list-past').href = link({ past: list.id });
  $('route-field').hidden = !inside || !list.enabled || !hasVpn();
  if (inside && hasVpn()) routes($('route'), 'Come tutto il resto (' + vpnName(state.vpn.everything) + ')', list.vpn);
  $('info').textContent = inside ? [list.where, about(list)].filter(Boolean).join(' · ') : '';
  $('home-buttons').hidden = $('leave').hidden = !!list;
  $('refresh').hidden = !state.lists.length;
  $('refresh').disabled = state.loading;
  $('refresh').textContent = state.loading ? 'Aggiornamento in corso…' : 'Aggiorna tutte';
  $('subtitle').hidden = !list;
  $('subtitle').textContent = place.group !== null ? '' : 'Gruppi';
  $('all').hidden = $('none').hidden = !list || place.group !== null;
}

function about(l) {
  if (!l.enabled) return 'Spenta';
  if (l.error) return l.error;
  if (l.count === null) return state.loading ? 'Si sta caricando…' : 'Non ancora caricata';
  return l.count === 1 ? '1 canale' : thousands(l.count) + ' canali';
}

/** Reads the rows of the current place; `more` adds the next ones. */
async function load(more) {
  const mine = visit, list = listNow(), q = $('search').value.trim();
  let shown = null;
  if (!list) {
    rows = state.lists.map((l) => ({ key: l.id, name: l.name, note: about(l), vpn: l.vpn, bad: l.enabled && !!l.error, shown: l.enabled, href: link({ list: l.id }) }));
    total = rows.length;
  } else if (!list.enabled) {
    rows = [];
    total = 0;
  } else {
    if (!rows.length) $('hint').textContent = 'Un attimo…';
    // After an edit what was on screen is read again, not only the first part.
    const want = more ? rows.length + 1 : Math.max(1, rows.length);
    let next = more ? rows.slice() : [], answer;
    do {
      const data = { id: list.id, q, from: next.length };
      if (place.in) data.in = place.in;
      if (place.group !== null) data.group = place.group;
      try { answer = await ask('api/' + (place.group !== null ? 'channels' : 'groups'), data); } catch (e) { if (mine === visit) { $('hint').textContent = ''; say(e.message, true); } return; }
      if (mine !== visit || q !== $('search').value.trim()) return;
      next = next.concat(answer.items.map((i) => (place.group !== null
        ? { key: i.key, name: i.name, number: i.number, variants: i.variants, geo: i.geo, drm: i.drm, nolcn: i.nolcn, vpn: i.vpn, shown: i.shown }
        : { key: i.key, name: i.name, note: i.count === 1 ? '1 canale' : thousands(i.count) + ' canali', vpn: i.vpn, shown: i.shown, href: i.shown ? link(i.sub ? { list: list.id, in: i.key } : { list: list.id, group: i.key }) : null })));
    } while (answer.items.length && next.length < want && next.length < answer.total);
    rows = next;
    total = answer.total;
    shown = answer;
    if (answer.name) $('title').textContent = answer.name;
  }
  $('search-field').hidden = !list || !list.enabled || (!q && (!shown || shown.of < 12));
  $('bulk').hidden = !shown || (!q && shown.of < 2);
  $('reset').hidden = !!q;
  $('all').textContent = q ? 'Mostra i trovati' : 'Mostra tutti';
  $('none').textContent = q ? 'Nascondi i trovati' : 'Nascondi tutti';
  $('hint').textContent = !list
    ? (rows.length ? '' : 'Nessuna playlist. Palinsestra non contiene canali: aggiungi una tua lista legale.')
    : !list.enabled ? 'Accendi la playlist dall\'elenco per scegliere gruppi e canali.'
      : !total ? (q ? 'Nessun risultato.' : 'Qui non c\'è niente.')
        : q ? thousands(total) + (total === 1 ? ' trovato.' : ' trovati.')
          : place.group !== null ? 'Trascina ⠿ per cambiare l\'ordine, o toccalo per altre scelte.'
            : thousands(shown.shown) + ' visibili su ' + thousands(shown.of) + '. Trascina ⠿ per cambiare l\'ordine, o toccalo per altre scelte. Tocca un gruppo per i suoi canali.';
  $('more').hidden = rows.length >= total;
  draw();
}

// ------------------------------------------------------------------------ rows

let drawn = '';
function draw() {
  const now = JSON.stringify([rows, visit, $('search').value, state.vpn && state.vpn.profiles.map((p) => p.name)]);
  if (now === drawn && $('rows').children.length === rows.length) return;
  drawn = now;
  const active = document.activeElement, at = active && active.closest && active.closest('li');
  const focus = at ? [at.dataset.key, active.className] : null;
  $('rows').replaceChildren(...rows.map(row));
  if (focus) {
    const same = [...$('rows').children].find((li) => li.dataset.key === focus[0]);
    const target = same && [...same.querySelectorAll('button, a, input')].find((x) => x.className === focus[1]);
    if (target) target.focus();
  }
}

function element(tag, className, text) {
  const e = document.createElement(tag);
  if (className) e.className = className;
  if (text !== undefined) e.textContent = text;
  return e;
}

function row(r) {
  const li = element('li', r.shown === false ? 'off' : '');
  li.dataset.key = r.key;
  const handle = element('button', 'handle', '⠿');
  handle.setAttribute('aria-label', 'Sposta ' + r.name);
  drag(li, handle, r);
  const name = element(r.href ? 'a' : 'div', 'name', r.name);
  if (r.href) name.href = r.href;
  if (r.note) name.append(element('small', r.bad ? 'bad' : '', r.note));
  li.append(handle);
  if (r.number !== undefined && r.number !== null) li.append(element('span', 'number', String(r.number)));
  if (r.geo) name.append(element('small', '', 'Bloccato per Paese'));
  if (r.drm) name.append(element('small', '', r.drm === 'yes' ? 'DRM: protetto, non si registra' : 'DRM? Forse protetto'));
  if (r.variants > 1) name.append(element('small', '', r.variants + ' versioni'));
  if (r.nolcn) name.append(element('small', '', 'Senza numero LCN'));
  if (r.vpn !== undefined && hasVpn()) name.append(element('small', '', '⇄ ' + (r.vpn ? 'VPN ' : '') + vpnName(r.vpn)));
  li.append(name);
  if (r.shown !== undefined) {
    const box = element('input', 'switch');
    box.type = 'checkbox';
    box.setAttribute('role', 'switch');
    box.checked = r.shown;
    box.setAttribute('aria-label', (place.list ? 'Mostra ' : 'Playlist accesa: ') + r.name);
    box.onchange = async () => {
      r.shown = box.checked;
      await (place.list ? change('show', where({ key: r.key, shown: box.checked })) : change('edit', { id: r.key, enabled: box.checked }));
      settle();
    };
    li.append(box);
  }
  return li;
}

const where = (data) => Object.assign({ id: place.list }, place.in ? { in: place.in } : {}, place.group !== null ? { group: place.group } : {}, data);

/** Reads again when there are no other edits in the queue. */
function settle() {
  if (!pending) { frame(); load(); }
}

async function moveTo(r, to) {
  // On screen right away, then the confirmation.
  const from = rows.indexOf(r);
  if (from < 0) return;
  if (!$('search').value.trim() && to >= 0) { rows.splice(from, 1); rows.splice(to, 0, r); draw(); }
  const send = (n) => (place.list ? ['place', where({ key: r.key, to: n })] : ['move', { id: r.key, to: n }]);
  // The previous place can only be known by looking at the whole list.
  const back = $('search').value.trim() ? null : send(from);
  if (await change(...send(to)) && back) offerUndo('Spostato «' + r.name + '».', back);
  settle();
}

/** Offers for a few seconds to undo what has just been done. */
function offerUndo(text, back) {
  say(text + ' ', false, 8000);
  const button = element('button', 'undo', 'Annulla');
  $('message').append(button);
  button.onclick = async () => { say(''); await change(...back); settle(); };
}

function drag(li, handle, r) {
  let start = null, moved = false, scroll = 0;
  const step = () => { if (start === null) return; if (scroll) scrollBy(0, scroll); requestAnimationFrame(step); };
  handle.onpointerdown = (e) => {
    if (e.button || $('search').value.trim()) return;
    start = e.clientY;
    moved = false;
    handle.setPointerCapture(e.pointerId);
    requestAnimationFrame(step);
  };
  handle.onpointermove = (e) => {
    if (start === null || (!moved && Math.abs(e.clientY - start) < 6)) return;
    moved = true;
    li.classList.add('moving');
    scroll = e.clientY < 90 ? -9 : e.clientY > innerHeight - 90 ? 9 : 0;
    const over = [...$('rows').children].find((x) => { const b = x.getBoundingClientRect(); return x !== li && e.clientY > b.top && e.clientY < b.bottom; });
    if (!over) return;
    const b = over.getBoundingClientRect(), after = e.clientY > b.top + b.height / 2;
    $('rows').insertBefore(li, after ? over.nextSibling : over);
    // Moving the row in the document may lose the pointer.
    if (!handle.hasPointerCapture(e.pointerId)) try { handle.setPointerCapture(e.pointerId); } catch (error) { /* already lifted */ }
  };
  const end = () => {
    if (start === null) return;
    start = null;
    scroll = 0;
    li.classList.remove('moving');
    const to = [...$('rows').children].indexOf(li);
    if (moved && to !== rows.indexOf(r)) moveTo(r, to);
  };
  handle.onpointerup = end;
  handle.onpointercancel = end;
  handle.onclick = () => {
    if (moved) { moved = false; return; }
    const open = li.querySelector('.moves');
    for (const m of document.querySelectorAll('.moves')) m.remove();
    if (open) return;
    const i = rows.indexOf(r), bar = element('div', 'moves');
    const choice = (text, to) => { const b = element('button', '', text); b.onclick = () => moveTo(r, to); bar.append(b); };
    choice('In cima', 0);
    if (!$('search').value.trim()) {
      if (i > 0) choice('Su', i - 1);
      if (i < rows.length - 1) choice('Giù', i + 1);
    }
    choice('In fondo', -1);
    if (place.group !== null && state.settings && r.shown !== false) {
      const label = element('label', '', 'Numero (vuoto = quello della lista)'), input = element('input');
      input.inputMode = 'numeric';
      input.maxLength = 5;
      input.className = 'number-input';
      input.value = r.number === undefined || r.number === null ? '' : String(r.number);
      input.onchange = async () => { const text = input.value.trim(); input.blur(); await change('number', where({ key: r.key, number: text ? Number(text) : null }), 'Salvato.'); bar.remove(); settle(); };
      label.append(input);
      bar.append(label);
    }
    if (hasVpn()) {
      const label = element('label', '', 'Passa da'), select = document.createElement('select');
      select.className = 'route';
      routes(select, place.group !== null ? 'Come il gruppo' : place.list ? 'Come la playlist' : 'Come tutto il resto (' + vpnName(state.vpn.everything) + ')', r.vpn);
      select.onchange = async () => { await setRoute(r, select.value); settle(); };
      label.append(select);
      bar.append(label);
    }
    li.append(bar);
  };
}

// ------------------------------------------------------------------------- VPN

const hasVpn = () => !!state.vpn && state.vpn.profiles.length > 0;
const vpnName = (id) => { const p = id && state.vpn.profiles.find((x) => x.id === id); return p ? p.name : 'rete normale'; };

/** Fills a "Goes through" choice; `inherit` is the entry of whoever has not chosen. */
function routes(select, inherit, now) {
  select.replaceChildren(...(inherit ? [new Option(inherit, '-')] : []), new Option('Rete normale', ''), ...state.vpn.profiles.map((p) => new Option('VPN ' + p.name, p.id)));
  select.value = now === undefined ? '-' : now || '';
}

function setRoute(r, value) {
  const of = place.group !== null ? 'channel' : place.list ? 'group' : 'playlist';
  const data = Object.assign(of === 'playlist' ? { id: r.key } : where({ key: r.key }), { do: 'rule', of }, value === '-' ? { inherit: true } : { vpn: value || null });
  return change('vpn', data, 'Fatto. «' + r.name + '»: ' + (value === '-' ? 'nessuna scelta sua.' : vpnName(value) + '.'));
}

const vpnState = (p) => ({ off: state.vpn.on ? 'Non ci passa ancora nulla' : 'Spenta', idle: 'Pronta: si collega da sola quando serve', connecting: 'Si collega…', up: 'Collegata' })[p.state] || p.problem || 'Non risponde';

function drawVpn() {
  const v = state.vpn;
  $('vpn-general').hidden = !v.profiles.length;
  $('vpn-on').checked = v.on;
  $('vpn-auto').checked = v.auto;
  routes($('vpn-everything'), null, v.everything);
  // Whoever is typing or choosing must not be interrupted.
  if ($('vpn-list').contains(document.activeElement) && document.activeElement.tagName !== 'BUTTON') return;
  const focus = document.activeElement && document.activeElement.dataset ? document.activeElement.dataset.is : null;
  $('vpn-list').replaceChildren(...v.profiles.map(vpnRow));
  $('vpn-chosen').hidden = !v.rules.length;
  $('vpn-rules').replaceChildren(...v.rules.map((r) => {
    const li = element('li', 'vpn'), text = element('div', '', r.label), row = element('div', 'row');
    text.append(element('small', '', (r.vpn ? 'VPN ' : '') + vpnName(r.vpn) + (r.auto ? ', trovata da sola' : '')));
    row.append(button('Togli la scelta', 'drop ' + r.target, () => { vpnChange({ do: 'drop', target: r.target }, 'Scelta tolta.'); }));
    li.append(text, row);
    return li;
  }));
  if (focus) { const same = [...$('vpn').querySelectorAll('button')].find((b) => b.dataset.is === focus); if (same) same.focus(); }
}

function button(text, is, act) {
  const b = element('button', '', text);
  b.type = 'button';
  b.dataset.is = is;
  b.onclick = () => act(b);
  return b;
}

const vpnChange = async (data, done) => { const ok = await change('vpn', data, done); if (place.vpn && !pending) drawVpn(); return ok; };

function vpnRow(p) {
  const li = element('li', 'vpn'), text = element('div', '', p.name), row = element('div', 'row');
  const bad = p.state === 'down' || p.state === 'failed';
  text.append(element('small', bad ? 'bad' : '', p.kind + ' · ' + vpnState(p)));
  const block = element('label', 'check'), box = element('input', 'switch');
  box.type = 'checkbox';
  box.setAttribute('role', 'switch');
  box.checked = p.block;
  box.onchange = () => { box.blur(); vpnChange({ do: 'set', vpn: p.id, block: box.checked }); };
  block.append(box, 'Se cade, ferma i canali invece di usare la rete normale');
  const label = element('label', '', 'Paese (sigla, per esempio CH)'), country = element('input');
  country.value = p.country.toUpperCase();
  country.maxLength = 2;
  country.onchange = () => { const value = country.value; country.blur(); vpnChange({ do: 'set', vpn: p.id, country: value }, 'Salvato.'); };
  label.append(country);
  row.append(button('Prova', 'test ' + p.id, async (b) => {
    b.disabled = true;
    say('Mi collego a «' + p.name + '»…');
    clearTimeout(sayTimer);
    await vpnChange({ do: 'test', vpn: p.id }, 'La VPN «' + p.name + '» funziona.');
    b.disabled = false;
  }));
  if (p.login) row.append(button('Password', 'login ' + p.id, () => {
    const form = element('form'), user = element('input'), password = element('input');
    const field = (name, input) => { const l = element('label', '', name); l.append(input); return l; };
    password.type = 'password';
    password.autocomplete = 'new-password';
    user.autocapitalize = 'none';
    form.append(field('Utente', user), field('Password', password), element('button', 'main', 'Salva'));
    form.onsubmit = async (e) => { e.preventDefault(); const data = { do: 'login', vpn: p.id, username: user.value, password: password.value }; form.remove(); vpnChange(data, 'Salvato.'); };
    row.after(form);
    user.focus();
  }));
  row.append(button('Togli', 'remove ' + p.id, (b) => {
    if (!b.dataset.sure) { b.dataset.sure = '1'; b.textContent = 'Tocca ancora per togliere'; return; }
    vpnChange({ do: 'remove', vpn: p.id }, 'VPN tolta.');
  }));
  li.append(text, block, label, row);
  return li;
}

$('route').onchange = async () => { const list = listNow(), value = $('route').value; await change('vpn', Object.assign({ do: 'rule', of: 'playlist', id: list.id }, value === '-' ? { inherit: true } : { vpn: value || null }), 'Fatto.'); settle(); };
$('vpn-on').onchange = () => vpnChange({ do: 'general', on: $('vpn-on').checked });
$('vpn-auto').onchange = () => vpnChange({ do: 'general', auto: $('vpn-auto').checked });
$('vpn-everything').onchange = () => vpnChange({ do: 'general', everything: $('vpn-everything').value || null }, 'Fatto.');
$('vpn-file').onchange = () => { const f = $('vpn-file').files[0]; if (f && !$('vpn-name').value) $('vpn-name').value = f.name.replace(/\.(ovpn|conf)$/i, '').slice(0, 60); };
$('vpn-add').onsubmit = async (e) => {
  e.preventDefault();
  const file = $('vpn-file').files[0];
  if (file && file.size > 100000) { say('Non è un file di configurazione VPN.', true); return; }
  const read = (f) => new Promise((done, failed) => { const r = new FileReader(); r.onload = () => done(r.result); r.onerror = failed; r.readAsText(f); });
  const config = file ? await read(file).catch(() => '') : $('vpn-text').value;
  if (!config.trim()) { say('Scegli il file della VPN, o incolla il suo testo.', true); return; }
  $('vpn-save').disabled = true;
  say('Controllo la configurazione…');
  clearTimeout(sayTimer);
  const ok = await vpnChange({ do: 'add', name: $('vpn-name').value.trim(), config, username: $('vpn-user').value.trim(), password: $('vpn-password').value }, 'VPN aggiunta: adesso scegli che cosa ci passa.');
  $('vpn-save').disabled = false;
  if (ok) { $('vpn-add').reset(); scrollTo(0, 0); }
};

// --------------------------------------------------------------------- history

const pastOf = (data) => Object.assign(place.list ? { id: place.list } : {}, place.of ? { of: place.of } : {}, data);
let versions = [];

function when(at) {
  const d = new Date(at), today = new Date(), time = d.toLocaleTimeString('it-IT', { hour: '2-digit', minute: '2-digit' });
  const days = Math.round((new Date(today).setHours(0, 0, 0, 0) - new Date(d).setHours(0, 0, 0, 0)) / 86400000);
  if (days === 0) return 'Oggi, ' + time;
  if (days === 1) return 'Ieri, ' + time;
  return d.toLocaleDateString('it-IT', { day: 'numeric', month: 'long', year: d.getFullYear() === today.getFullYear() ? undefined : 'numeric' }) + ', ' + time;
}

/** The versions of a playlist, of the channels changed in the editor (`of=content`) or of the order of
everything. */
async function openPast() {
  const mine = visit, list = listNow();
  $('title').textContent = list ? 'Cronologia di «' + list.name + '»' : 'Cronologia dell\'ordine';
  $('versions').replaceChildren();
  $('past-only').checked = false;
  $('past-of').hidden = $('past-named').hidden = true;
  $('past-info').textContent = 'Un attimo…';
  let answer;
  try { answer = await ask('api/history', pastOf()); } catch (e) { if (mine === visit) { $('past-info').textContent = ''; say(e.message, true); } return; }
  if (mine !== visit) return;
  versions = answer.items;
  $('past-of').hidden = !answer.content;
  if (list) for (const [id, of] of [['past-settings', null], ['past-content', 'content']]) {
    $(id).href = link(of ? { past: list.id, of } : { past: list.id });
    if (place.of === of) $(id).setAttribute('aria-current', 'page'); else $(id).removeAttribute('aria-current');
  }
  $('past-info').textContent = !versions.length ? 'Ancora nessuna modifica: da qui in poi si tiene ogni versione.'
    : 'Ripristinare non cancella niente: aggiunge una versione, e si può sempre tornare indietro.'
      + (list && !answer.order && !place.of ? ' L\'ordine di gruppi e canali ha la sua cronologia, nella pagina con tutte le playlist.' : '');
  drawPast();
}

function drawPast() {
  $('past-named').hidden = !versions.some((v) => v.name) && !$('past-only').checked;
  $('versions').replaceChildren(...versions.filter((v) => v.name || !$('past-only').checked).map(versionRow));
}
$('past-only').onchange = drawPast;

const KINDS = { added: '＋', removed: '－', changed: '✎', moved: '⇅' }, KIND_NAMES = { added: 'Aggiunto', removed: 'Tolto', changed: 'Cambiato', moved: 'Spostato' };

function versionRow(v) {
  const li = element('li'), name = element('div', 'name', v.name || v.title), buttons = element('div', 'row');
  li.dataset.key = v.id;
  if (v.current) name.append(element('small', '', 'Versione attuale'));
  name.append(element('small', '', [when(v.at), v.author || (v.auto ? 'automatica' : '')].filter(Boolean).join(' · ')));
  const what = (v.name ? [v.title] : []).concat(v.labels.slice(1));
  if (what.length) name.append(element('small', '', what.join(' · ') + (v.edits > v.labels.length ? ' · ' + v.edits + ' modifiche' : '')));
  if (!v.current) buttons.append(button('Che cosa è cambiato', 'diff', async (b) => {
    const open = li.querySelector('.changes');
    if (open) { open.remove(); b.setAttribute('aria-expanded', 'false'); return; }
    b.disabled = true;
    try {
      const { total, items } = await ask('api/compare', pastOf({ version: v.id })), ul = element('ul', 'changes');
      if (!total) ul.append(element('li', '', 'È uguale a quella di adesso.'));
      else ul.append(element('li', 'info', 'Da questa versione a quella di adesso:'));
      for (const c of items) {
        const row = element('li'), sign = element('span', '', KINDS[c.kind] + ' ');
        sign.setAttribute('aria-hidden', 'true');
        row.append(sign, element('span', 'hidden', KIND_NAMES[c.kind] + ': '), c.title);
        if (c.detail) row.append(element('small', '', ' · ' + c.detail));
        ul.append(row);
      }
      if (total > items.length) ul.append(element('li', 'info', 'e altre ' + thousands(total - items.length)));
      li.append(ul);
      b.setAttribute('aria-expanded', 'true');
    } catch (e) { say(e.message, true); }
    b.disabled = false;
  }));
  buttons.append(button(v.name ? 'Cambia nome' : 'Dai un nome', 'name', () => {
    if (li.querySelector('form')) return;
    const form = element('form'), field = element('input'), label = element('label', '', 'Nome (una versione con un nome non si cancella mai da sola)');
    field.value = v.name || '';
    field.maxLength = 60;
    field.autocomplete = 'off';
    label.append(field);
    form.append(label, element('button', 'main', 'Salva'));
    form.onsubmit = async (e) => {
      e.preventDefault();
      if (await change('keep', pastOf({ version: v.id, name: field.value.trim() }), 'Salvato.')) { v.name = field.value.trim() || null; drawPast(); }
    };
    buttons.after(form);
    field.focus();
  }));
  if (!v.current) buttons.append(button('Ripristina', 'restore', async (b) => {
    if (!b.dataset.sure) { b.dataset.sure = '1'; b.textContent = 'Tocca ancora per ripristinare'; b.onblur = () => { delete b.dataset.sure; b.textContent = 'Ripristina'; }; return; }
    b.disabled = true;
    if (await change('restore', pastOf({ version: v.id }), 'Ripristinata la versione di ' + when(v.at).toLowerCase() + '.') || place.past) await openPast();
  }));
  li.append(name, buttons);
  return li;
}

// -------------------------------------------------------------------- controls

let searching = null;
$('search').oninput = () => { clearTimeout(searching); searching = setTimeout(() => { rows = []; load(); }, 250); };
$('more').onclick = () => load(true);
const showAll = async (shown) => { const q = $('search').value.trim(); await change('show', where({ q, shown })); settle(); };
$('all').onclick = () => showAll(true);
$('none').onclick = () => showAll(false);
$('reset').onclick = async () => { await change('place', where({ reset: true }), 'Ordine originale.'); settle(); };
const sortBy = async (sort) => { await change('sort', { id: place.list, sort }, 'Ordine cambiato.'); settle(); };
$('sort').onchange = () => {
  const v = $('sort').value, list = listNow();
  peeked = v[0] === 'n' ? Number(v.slice(1)) : -1;
  // A country without numbering changes nothing: you only read why.
  if (peeked >= 0) { if (list) orders(list.sort); return; }
  sortBy(v === 'list' ? v : state.orders[Number(v.slice(1))].items[0].sort);
};
$('sort-region').onchange = () => sortBy($('sort-region').value);
$('refresh').onclick = async () => { await change('refresh', {}); settle(); watch(); };
$('change').onclick = () => { location.hash = link({ edit: place.list }); };
$('remove').onclick = async () => {
  const b = $('remove');
  // Two presses: an accidental tap must not delete a list.
  if (!b.dataset.sure) { b.dataset.sure = '1'; b.textContent = 'Tocca ancora per togliere'; return; }
  b.onblur();
  if (await change('remove', { id: place.list }, 'Playlist tolta.')) location.replace('#');
};
$('remove').onblur = () => { delete $('remove').dataset.sure; $('remove').textContent = 'Togli'; };
$('leave').onclick = async () => {
  // No longer with a token: the TV has already unlinked it, the response had been lost.
  try { await ask('api/leave', {}); } catch (e) { if (token) { say(e.message, true); return; } }
  token = state = null;
  store.set(null);
  showLogin();
  say('Dispositivo scollegato.');
};

// ------------------------------------------------------------- export to a file

/** Name valid on Windows too, whatever this device is: like `safeFileName` in storage_core. */
function fileName(name) {
  const s = name.replace(/[\x00-\x1f\x7f]/g, '').replace(/[<>:"/\\|?*]/g, '-').replace(/^[ .]+|[ .]+$/g, '').slice(0, 60).replace(/[ .]+$/, '');
  return (/^(con|prn|aux|nul|com\d|lpt\d)(\.|$)/i.test(s) ? '_' : '') + (s || 'playlist') + '.m3u';
}

function download(list) {
  const url = URL.createObjectURL(new Blob([list.text], { type: 'audio/x-mpegurl' })), a = element('a');
  a.href = url;
  a.download = fileName(list.name);
  document.body.append(a);
  a.click();
  a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 60000);
  say(list.count === 1 ? 'File pronto: 1 voce.' : 'File pronto: ' + thousands(list.count) + ' voci.');
}

let ready = null; // the list without its login, while choosing
const exported = (credentials) => ask('api/export', { id: place.list, credentials }, 60000);
$('export').onclick = async () => {
  const mine = visit;
  $('export').disabled = true;
  say('Preparo il file…');
  clearTimeout(sayTimer);
  try {
    const list = await exported(false);
    if (mine !== visit) return;
    // Without the login those channels do not open: first it says so, then you choose.
    if (!list.secrets) { download(list); return; }
    ready = list;
    $('export-note').textContent = (list.secrets === 1 ? 'In un indirizzo' : 'In ' + thousands(list.secrets) + ' indirizzi') + ' sembra esserci un accesso (utente, password o token). Senza, al suo posto c\'è «xxx»: il file si può dare ad altri, ma quei canali non si aprono finché non lo si rimette.'
      + (list.full ? ' Completo funziona subito, ma chi lo riceve può usare il tuo abbonamento.' : ' Il file completo non passa da questa pagina, che non è cifrata: esportalo da un\'app Palinsestra collegata.');
    $('export-full').hidden = !list.full;
    $('export-choice').hidden = false;
    say('');
    $('export-clean').focus();
  } catch (e) { if (mine === visit) say(e.message, true); } finally { $('export').disabled = false; }
};
$('export-cancel').onclick = () => { ready = null; $('export-choice').hidden = true; $('export').focus(); };
$('export-clean').onclick = () => { if (ready) download(ready); $('export-cancel').onclick(); };
$('export-full').onclick = async () => {
  $('export-cancel').onclick();
  try { download(await exported(true)); } catch (e) { say(e.message, true); }
};

// ------------------------------------------------------ other settings of a list

const EVERY = [[0, 'Solo a mano'], [60, 'Ogni ora'], [360, 'Ogni 6 ore'], [720, 'Ogni 12 ore'], [1440, 'Ogni giorno'], [10080, 'Ogni settimana']];
const ACTIONS = { hideGroup: 'Nascondi gruppi', hideChannel: 'Nascondi canali', renameGroup: 'Rinomina gruppi', moveChannel: 'Sposta canali in un gruppo' };
const MODES = { contains: 'contiene', equals: 'è', regex: 'corrisponde all\'espressione regolare' };
const everyText = (m) => (EVERY.find((x) => x[0] === m) || [0, 'Ogni ' + (m % 60 ? m + ' minuti' : m / 60 + ' ore')])[1];
const onGroup = (action) => action === 'hideGroup' || action === 'renameGroup';
const ruleText = (r) => ACTIONS[r.action] + ': se il ' + (onGroup(r.action) ? 'gruppo' : 'nome') + ' ' + MODES[r.mode] + ' «' + r.pattern + '»' + (onGroup(r.action) && r.action !== 'renameGroup' || r.action === 'hideChannel' ? '' : ' → ' + (r.target || 'nessun gruppo'));
let settings = null, editing = -1; // rule being edited

async function openSettings() {
  $('title').textContent = 'Impostazioni di «' + listNow().name + '»';
  settings = null;
  for (const f of ['set-agent-form', 'set-login', 'set-guide']) $(f).reset();
  editRule(-1);
  await readSettings();
}

async function readSettings() {
  const mine = visit;
  try { settings = await ask('api/settings', { id: place.list }); } catch (e) { if (mine === visit) say(e.message, true); return; }
  if (mine === visit) drawSettings();
}

function drawSettings() {
  const s = settings, date = (ms) => new Date(ms).toLocaleString('it-IT', { dateStyle: 'medium', timeStyle: 'short' });
  $('set-when').textContent = [s.updated && 'Cambiata il ' + date(s.updated), s.checked && 'controllata il ' + date(s.checked)].filter(Boolean).join(', ') || 'Non ancora letta.';
  const choices = EVERY.some((x) => x[0] === s.every) ? EVERY : EVERY.concat([[s.every, everyText(s.every)]]);
  $('set-every').replaceChildren(...choices.map(([m, name]) => new Option(name, m)));
  $('set-every').value = s.every;
  $('set-adaptive-row').hidden = s.adaptive === undefined || !s.every;
  $('set-adaptive').checked = !!s.adaptive;
  $('set-fresh').checked = s.fresh;
  $('set-agent-form').hidden = s.agent === undefined;
  if (document.activeElement !== $('set-agent')) $('set-agent').value = s.agent || '';
  $('set-login').hidden = !s.login;
  $('set-guides').replaceChildren(...s.guides.map((g) => {
    const li = element('li', 'vpn'), text = element('div', '', g.name);
    if (g.error || g.updated) text.append(element('small', g.error ? 'bad' : '', g.error || 'Aggiornata il ' + date(g.updated)));
    li.append(text);
    if (g.mine) { const row = element('div', 'row'); row.append(button('Togli', 'guide ' + g.name, () => setting('guides', { remove: g.name }, 'Guida tolta.'))); li.append(row); }
    return li;
  }));
  $('set-rules').replaceChildren(...s.rules.map((r, i) => {
    const li = element('li', 'vpn' + (r.enabled === false ? ' off' : '')), row = element('div', 'row');
    const save = (change, done) => { const all = s.rules.slice(); change(all); setting('rules', { rules: all }, done); };
    row.append(button('Modifica', 'edit ' + i, () => editRule(i)), button(r.enabled === false ? 'Accendi' : 'Spegni', 'turn ' + i, () => save((all) => { all[i] = Object.assign({}, r, { enabled: r.enabled === false }); }, 'Fatto.')));
    if (i) row.append(button('Su', 'up ' + i, () => save((all) => { all.splice(i, 1); all.splice(i - 1, 0, r); }, 'Fatto.')));
    row.append(button('Togli', 'remove ' + i, () => save((all) => { all.splice(i, 1); }, 'Regola tolta.')));
    li.append(element('div', '', ruleText(r) + (r.enabled === false ? ' (spenta)' : '')), row);
    return li;
  }));
}

/** An edit, and then it is read again as it is. */
async function setting(action, data, done) {
  const ok = await change(action, Object.assign({ id: place.list }, data), done || 'Salvato.');
  if (place.settings && !pending) await readSettings();
  return ok;
}

function editRule(i) {
  editing = i;
  const r = i < 0 ? { action: 'hideGroup', mode: 'contains', pattern: '' } : settings.rules[i];
  for (const [id, names] of [['rule-action', ACTIONS], ['rule-mode', MODES]]) if (!$(id).options.length) $(id).replaceChildren(...Object.keys(names).map((k) => new Option(names[k], k)));
  $('rule-action').value = r.action;
  $('rule-mode').value = r.mode;
  $('rule-pattern').value = r.pattern;
  $('rule-target').value = r.target || '';
  $('rule-save').textContent = i < 0 ? 'Aggiungi la regola' : 'Salva la regola';
  $('rule-cancel').hidden = i < 0;
  $('rule-action').onchange();
  if (i >= 0) $('rule-pattern').focus();
}
$('rule-action').onchange = () => {
  const action = $('rule-action').value;
  $('rule-mode-label').textContent = onGroup(action) ? 'Se il nome del gruppo' : 'Se il nome del canale';
  $('rule-target-field').hidden = action === 'hideGroup' || action === 'hideChannel';
};
$('rule-cancel').onclick = () => editRule(-1);
$('set-rule').onsubmit = async (e) => {
  e.preventDefault();
  if (!settings) return;
  const all = settings.rules.slice(), rule = { action: $('rule-action').value, mode: $('rule-mode').value, pattern: $('rule-pattern').value };
  if (!$('rule-target-field').hidden) rule.target = $('rule-target').value.trim();
  if (editing < 0) all.push(rule); else { if (all[editing].enabled === false) rule.enabled = false; all[editing] = rule; }
  if (await setting('rules', { rules: all })) editRule(-1);
};
$('set-every').onchange = () => setting('edit', { every: Number($('set-every').value) });
$('set-adaptive').onchange = () => setting('edit', { adaptive: $('set-adaptive').checked });
$('set-fresh').onchange = () => setting('edit', { fresh: $('set-fresh').checked });
$('set-agent-form').onsubmit = (e) => { e.preventDefault(); $('set-agent').blur(); say('Controllo la lista…'); setting('edit', { agent: $('set-agent').value.trim() }); };
$('set-login').onsubmit = async (e) => {
  e.preventDefault();
  const data = {};
  for (const [id, key] of [['set-user', 'username'], ['set-password', 'password'], ['set-token', 'token']]) if ($(id).value.trim()) data[key] = $(id).value.trim();
  if (!Object.keys(data).length) return;
  say('Controllo la lista…');
  if (await setting('edit', data)) $('set-login').reset();
};
$('set-guide').onsubmit = async (e) => {
  e.preventDefault();
  let url = $('set-guide-url').value.trim();
  if (!/^[a-z]+:\/\//i.test(url)) url = 'http://' + url;
  if (await setting('guides', { url }, 'Guida aggiunta.')) $('set-guide').reset();
};
$('refresh-one').onclick = async () => { await change('refresh', { id: place.list }); settle(); watch(); };

const typeNow = () => (place.list ? listNow().type : $('type').value);
function fields() {
  const type = typeNow();
  $('type-field').hidden = !!place.list;
  $('keep').hidden = !place.list || type === 'other';
  $('name-note').hidden = !!place.list;
  $('m3u').hidden = type !== 'm3u';
  $('xtream').hidden = type !== 'xtream';
  // Where there is the settings page, after the guides it sits there.
  $('guide-field').hidden = !state.guide || type === 'other' || (!!place.list && state.settings);
}
function openForm() {
  $('edit').reset();
  $('title').textContent = place.list ? 'Modifica «' + listNow().name + '»' : 'Aggiungi una playlist';
  if (place.list) $('name').value = listNow().name;
  fields();
  say('');
}
$('type').onchange = fields;
/** A `get.php` link is an Xtream Codes: this way guide, films and series come along. */
$('url').oninput = () => {
  if (place.list) return;
  let link;
  try { link = new URL($('url').value.trim()); } catch (e) { return; }
  const user = link.searchParams.get('username'), pass = link.searchParams.get('password');
  if (!/\/(get|player_api)\.php$/.test(link.pathname) || !user || !pass) return;
  $('server').value = link.origin;
  $('username').value = user;
  $('password').value = pass;
  $('url').value = '';
  $('type').value = 'xtream';
  fields();
  say('È un link Xtream Codes: ho riempito io i campi.');
};
$('edit').onsubmit = async (e) => {
  e.preventDefault();
  const type = typeNow(), data = place.list ? { id: place.list } : { type };
  const names = ['name'].concat(type === 'm3u' ? ['url'] : type === 'xtream' ? ['server', 'username', 'password'] : [], state.guide && type !== 'other' ? ['guide'] : []);
  for (const f of names) if ($(f).value.trim()) data[f] = $(f).value.trim();
  if (data.url && !/^[a-z]+:\/\//i.test(data.url)) data.url = 'http://' + data.url;
  const known = state.lists.map((l) => l.id);
  $('save').disabled = true;
  say('Controllo la lista…');
  clearTimeout(sayTimer);
  const ok = await change(place.list ? 'edit' : 'add', data, place.list ? 'Salvato.' : '');
  $('save').disabled = false;
  if (!ok) return;
  $('edit').reset();
  // As soon as it is added you go to its groups: it is usually the next thing to do.
  const added = state.lists.find((l) => !known.includes(l.id)), fresh = place.list || (added || {}).id;
  if (added) say('Aggiunta: ' + about(added) + '. Qui sotto scegli i gruppi da vedere.');
  location.replace(fresh ? link({ list: fresh }) : '#');
};

$('login').onsubmit = async (e) => {
  e.preventDefault();
  try {
    const answer = await ask('login', { code: $('code').value.replace(/\D/g, '') });
    token = answer.token;
    state = null;
    store.set(token);
    $('code').value = '';
    say('');
    go();
  } catch (error) { say(error.message, true); }
};

/** Follows what changes elsewhere (TV, other phones, updates). */
function watch() {
  clearTimeout(timer);
  timer = setTimeout(async () => {
    const mine = visit;
    if (token && !document.hidden && !pending && !place.form && !place.past && !document.querySelector('.moving, .moves')) {
      try {
        const fresh = await ask('api/state');
        if (mine === visit && !pending) {
          const changed = JSON.stringify(fresh) !== JSON.stringify(state);
          state = fresh;
          if ($('message').className === 'bad' && $('message').textContent.startsWith('Palinsestra non risponde')) say('');
          if (place.list && !listNow()) { location.replace('#'); return; }
          if (changed && place.vpn) { if (state.vpn) drawVpn(); else location.replace('#'); } else if (changed && !place.settings) { frame(); await load(); }
        }
      } catch (e) { if (mine === visit) say(e.message, true); }
    }
    if (token && mine === visit) watch();
  }, state && (state.loading || place.vpn) ? 1500 : 5000);
}

window.addEventListener('hashchange', go);
document.addEventListener('visibilitychange', () => { if (!document.hidden && token && state) watch(); });
go();
''';
