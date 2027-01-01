// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// The page for watching from the browser: login, channels, video. Guide, films, recordings and
// search are in library.js, the player in player.js. The texts come from the playlists: they are
// always written as text, never HTML.
'use strict';
const VIEWER = 'palinsestra-web', LAST = 'palinsestra-web-last', VERSIONS = 'palinsestra-web-versions', ADMIN = 'palinsestra-token';
const ALL = T('All channels', 'Tutti i canali'), FAVORITES = T('Favourites', 'Preferiti');

let me = null;             // { token, control, name, admin }
let features = {};
let channels = [], byId = new Map(), groups = [], playlists = [], numbered = false;
let shown = [];            // channels of the list, filtered
let group = null, cursor = -1;
let shared = { rev: 0, state: { favorites: {}, reminders: {}, series: {} } };
const now = new Map();     // channel → { now, next, until }

// ----------------------------------------------------------- building blocks

const ICONS = {
  tv: 'M3 6h18v12H3zM8 21h8', guide: 'M3 5h18v14H3zM3 10h18M9 10v9M15 10v9', film: 'M4 4h16v16H4zM8 4v16M16 4v16M4 9h4M4 15h4M16 9h4M16 15h4', series: 'M3 8h18v12H3zM8 3l4 5 4-5',
  rec: ['M12 5a7 7 0 1 0 0 14a7 7 0 1 0 0-14z'], gear: 'M3 7h9M20 7h1M16 4a3 3 0 1 0 0 6a3 3 0 1 0 0-6zM3 17h1M12 17h9M8 14a3 3 0 1 0 0 6a3 3 0 1 0 0-6z',
  play: ['M7 4l13 8-13 8z'], pause: ['M6 4h4v16H6zM14 4h4v16h-4z'], stop: ['M5 5h14v14H5z'], back: 'M4 12a8 8 0 1 0 3-6.2M4 3v5h5', forward: 'M20 12a8 8 0 1 1-3-6.2M20 3v5h-5',
  up: 'M5 15l7-7 7 7', down: 'M5 9l7 7 7-7', loud: 'M4 9v6h4l5 4V5L8 9zM16.5 8.5a5 5 0 0 1 0 7M19 6a9 9 0 0 1 0 12', mute: 'M4 9v6h4l5 4V5L8 9zM17 9l5 6M22 9l-5 6',
  pip: 'M3 5h18v14H3zM12 12h7v5h-7z', full: 'M4 9V4h5M15 4h5v5M20 15v5h-5M9 20H4v-5', close: 'M6 6l12 12M18 6L6 18',
  fit: 'M3 5h18v14H3zM7 12h10M9.5 9.5L7 12l2.5 2.5M14.5 9.5L17 12l-2.5 2.5', moon: 'M20 14.5A8.5 8.5 0 1 1 9.5 4a7 7 0 0 0 10.5 10.5z', info: 'M12 4a8 8 0 1 0 0 16a8 8 0 1 0 0-16zM12 11v5.5M12 7.5v.5',
  lock: 'M6 11h12v9H6zM8.5 11V8a3.5 3.5 0 0 1 7 0v3',
  star: 'M12 2.5l2.9 6.2 6.8.8-5 4.6 1.3 6.7-6-3.3-6 3.3 1.3-6.7-5-4.6 6.8-.8z', link: 'M10 13.5a4 4 0 0 0 6 .5l3-3a4 4 0 0 0-5.7-5.7l-1.5 1.5M14 10.5a4 4 0 0 0-6-.5l-3 3a4 4 0 0 0 5.7 5.7l1.5-1.5', check: 'M4 12.5l5.5 5.5L20 6.5', shield: 'M12 3l8 3v6c0 5-3.5 8-8 9.5C7.5 20 4 17 4 12V6z',
};
function icon(name, full) {
  const at = 'http://www.w3.org/2000/svg', e = document.createElementNS(at, 'svg'), p = document.createElementNS(at, 'path'), d = ICONS[name];
  e.setAttribute('viewBox', '0 0 24 24');
  e.setAttribute('class', 'i' + (full || Array.isArray(d) ? ' full' : ''));
  e.setAttribute('aria-hidden', 'true');
  p.setAttribute('d', [].concat(d)[0]);
  e.append(p);
  return e;
}
/// An element: make('p', { class: 'x', onclick }, 'text', others…).
function make(tag, props, ...inside) {
  const e = document.createElement(tag);
  for (const [k, v] of Object.entries(props || {})) {
    if (v === undefined || v === null || v === false) continue;
    // The page's policy forbids `style` as an attribute.
    if (k === 'style') e.style.cssText = v;
    else if (k.startsWith('on') || k === 'value' || k === 'checked' || k === 'disabled') e[k] = v; else e.setAttribute(k, v === true ? '' : v);
  }
  e.append(...inside.flat().filter((x) => x !== null && x !== undefined && x !== false && x !== ''));
  return e;
}
const button = (text, onclick, style, props) => make('button', { type: 'button', class: style || 'plain', onclick, ...props }, ...[].concat(text));
const hour = (t) => new Date(t).toLocaleTimeString(T('en-GB', 'it-IT'), { hour: '2-digit', minute: '2-digit' });
const day = (t) => { const d = new Date(t), days = Math.round((new Date(d).setHours(0, 0, 0, 0) - new Date().setHours(0, 0, 0, 0)) / 864e5); return days === 0 ? T('today', 'oggi') : days === 1 ? T('tomorrow', 'domani') : days === -1 ? T('yesterday', 'ieri') : d.toLocaleDateString(T('en-GB', 'it-IT'), { weekday: 'short', day: 'numeric', month: 'short' }); };
const clock = (s) => { s = Math.max(0, Math.floor(s)); const two = (n) => String(n).padStart(2, '0'), h = Math.floor(s / 3600); return (h ? h + ':' + two(Math.floor(s / 60) % 60) : Math.floor(s / 60)) + ':' + two(s % 60); };
const size = (n) => (n >= 1e9 ? (n / 1e9).toFixed(1).replace('.', T('.', ',')) + ' GB' : Math.round(n / 1e6) + ' MB');
const plain = (s) => s.toLowerCase().normalize('NFD').replace(/\p{M}/gu, '');

let toastTimer;
function say(text, act) {
  clearTimeout(toastTimer);
  $('toast').replaceChildren(make('span', null, text), ...(act ? [button(act[0], () => { $('toast').hidden = true; act[1](); }, 'x')] : []));
  $('toast').hidden = false;
  toastTimer = setTimeout(() => { $('toast').hidden = true; }, act ? 30000 : 5000);
}

/// What the requests are signed with: for as long as the PIN has unlocked, a temporary token.
let lent = null;
const bearer = (control) => lent || (control && me.control) || me.token;

/// Request to the server. With [control] the recording permission applies.
async function api(method, path, body, control) {
  const r = await fetch(path, { method, headers: { Authorization: 'Bearer ' + bearer(control) }, body: body === undefined ? undefined : JSON.stringify(body) })
    .catch(() => { throw new Error(T('The server does not answer.', 'Il server non risponde.')); });
  const data = await r.json().catch(() => null);
  // The unlock is over, or the server has restarted: back to one's own.
  if (r.status === 401 && lent) { lockedAgain(); return api(method, path, body, control); }
  if (r.status === 423) { await askPin(data.message + '.'); return api(method, path, body, control); }
  if (r.status === 401 && !control) { leave(); throw new Error(T('Your login is no longer valid: sign in again.', 'Il tuo accesso non vale più: entra di nuovo.')); }
  if (!r.ok && !(r.status === 409 && data && data.state)) throw new Error((data && data.message) || T('The server answers with an error (', 'Il server risponde con un errore (') + r.status + ').');
  // Another device got there first: `data` is the current state.
  if (r.status === 409) data.conflict = true;
  return data;
}
const read = (path, control) => api('GET', path, undefined, control);
/// Does [work] and, if it fails, says why.
async function attempt(work) { try { return await work(); } catch (e) { say(e.message); return undefined; } }

function openCard(title, ...inside) {
  $('card-in').replaceChildren(make('h2', { id: 'card-title' }, title), ...inside.flat().filter(Boolean));
  if (!$('card').open) $('card').showModal();
  $('card').scrollTop = 0;
}
const closeCard = () => { if ($('card').open) $('card').close(); };
$('card').onclick = (e) => { if (e.target === $('card')) closeCard(); };
$('card').querySelector('.close').append(icon('close'));

// A black logo on a dark background would vanish: then the background is lightened.
const sample = document.createElement('canvas').getContext('2d', { willReadFrequently: true });
sample.canvas.width = sample.canvas.height = 24;
function logo(c) {
  const e = make('span', { class: 'logo', 'aria-hidden': 'true' }, c.name.split(/[^\p{L}\p{N}]+/u).filter(Boolean).map((w) => w[0]).join('').slice(0, 2).toUpperCase());
  if (c.logo) {
    const image = new Image();
    image.alt = '';
    image.loading = 'eager';
    image.onload = () => {
      e.replaceChildren(image);
      try {
        sample.clearRect(0, 0, 24, 24);
        sample.drawImage(image, 0, 0, 24, 24);
        const { data } = sample.getImageData(0, 0, 24, 24);
        let clear = 0, dark = 0, seen = 0;
        for (let i = 0; i < data.length; i += 4) if (data[i + 3] < 40) clear++; else { seen++; if (data[i] + data[i + 1] + data[i + 2] < 220) dark++; }
        e.classList.toggle('light', clear > 40 && dark > seen * 0.3);
      } catch { e.classList.add('light'); } // from another site: we cannot look inside
    };
    const others = [...(c.logos || [])];
    image.onerror = () => { if (others.length) image.src = others.shift(); };
    image.src = c.logo;
  }
  return e;
}

// ---------------------------------------------------------- parental control

let pin = null;            // { locked, until }; null = off, or not for this user
let pinTimer, asking = null;

/// Asks for the PIN and unlocks; it fails if the card is closed without it.
function askPin(why) {
  return asking ||= new Promise((done, failed) => {
    const box = make('input', { type: 'password', inputmode: 'numeric', id: 'pin', maxlength: '8', autocomplete: 'off' }), bad = make('p', { class: 'bad', role: 'alert' });
    const length = make('select', { id: 'pin-for' }, [[30, T('30 minutes', '30 minuti')], [60, T('1 hour', '1 ora')], [120, T('2 hours', '2 ore')], [240, T('4 hours', '4 ore')], [720, T('12 hours', '12 ore')]].map(([m, name]) => new Option(name, m, false, m === 60)));
    let busy = false, open = false;
    const send = async () => {
      if (busy) return;
      busy = true;
      try {
        const ask = (t) => fetch('parental/unlock', { method: 'POST', headers: { Authorization: 'Bearer ' + t }, body: JSON.stringify({ pin: box.value.trim(), minutes: Number(length.value) }) });
        let r = await ask(me.control || me.token);
        if (r.status === 401 && me.control) r = await ask(me.token);
        const data = await r.json().catch(() => ({}));
        if (!r.ok) throw new Error((data.message || T('The server answers with an error (', 'Il server risponde con un errore (') + r.status + ')') + '.');
        if (data.token) {
          lent = player.token = data.token;
          clearTimeout(pinTimer);
          pinTimer = setTimeout(() => lockedAgain(T('Locked again: the PIN is needed.', 'Di nuovo bloccato: serve il PIN.')), Date.parse(data.until) - Date.now());
        }
        open = true;
        closeCard();
      } catch (e) { bad.textContent = e instanceof TypeError ? T('The server does not answer.', 'Il server non risponde.') : e.message; box.value = ''; box.focus(); }
      busy = false;
    };
    box.onkeydown = (e) => { if (e.key === 'Enter') { e.preventDefault(); send(); } };
    openCard(T('Parental control', 'Controllo parentale'), make('p', null, why || T('What is blocked can be watched until the time you choose.', 'Quello che è bloccato si può guardare fino all\'ora che scegli.')),
      make('label', { for: 'pin' }, 'PIN'), box, make('label', { for: 'pin-for' }, T('Unlock for', 'Sblocca per')), length, bad, make('div', { class: 'actions' }, button([icon('lock'), T('Unlock', 'Sblocca')], send, 'main'), button(T('Cancel', 'Annulla'), closeCard)));
    box.focus();
    $('card').addEventListener('close', () => { asking = null; if (open) { shownPath = ''; loadChannels().then(done, done); } else failed(new Error(T('The PIN is needed.', 'Serve il PIN.'))); }, { once: true });
  });
}
/// The temporary token is over: what is blocked closes.
function lockedAgain(text) {
  clearTimeout(pinTimer);
  lent = null;
  player.token = bearer();
  const c = player.item && player.item.channel, was = player.item && (c ? c.pin !== undefined : player.item.pin !== undefined);
  if (was) stop();
  shownPath = '';
  loadChannels().then(() => { if (text) say(text); });
}
function drawPin() {
  $('pin-button').hidden = !pin;
  if (!pin) return;
  $('pin-button').replaceChildren(icon('lock'), make('span', null, pin.locked ? T('Unlock', 'Sblocca') : T('Lock again', 'Richiudi')));
  $('pin-button').title = pin.locked ? T('Blocked by parental control: the PIN is needed', 'Bloccato dal controllo parentale: serve il PIN') : T('Unlocked until ', 'Sbloccato fino alle ') + hour(pin.until);
}
$('pin-button').onclick = () => attempt(async () => {
  if (pin && pin.locked) { await askPin(); return; }
  await api('POST', 'parental/lock', {});
  lockedAgain(T('Locked.', 'Bloccato.'));
});
const pinMark = (c) => (c.pin === undefined ? '' : make('span', { class: 'drm pin', role: 'img', 'aria-label': c.pin ? T('Blocked: the PIN is needed', 'Bloccato: serve il PIN') : T('Blocked, now open', 'Bloccato, adesso aperto'), title: c.pin ? T('Blocked: the PIN is needed', 'Bloccato: serve il PIN') : T('Blocked, now open', 'Bloccato, adesso aperto') }, icon('lock')));

// --------------------------------------------------------------------- login

let codeTurn = 0;
async function showCode() {
  const mine = ++codeTurn;
  while (mine === codeTurn) {
    try {
      const r = await fetch('tv/pair', { method: 'POST' });
      if (!r.ok) throw new Error();
      const ticket = await r.json();
      $('code').textContent = ticket.code;
      for (;;) {
        await wait(2000);
        if (mine !== codeTurn) return;
        const a = await fetch('tv/pair/' + ticket.key);
        if (a.status === 404) break;
        if (!a.ok) throw new Error();
        const got = await a.json();
        if (got.token) { await enter(got.control || got.token); return; }
      }
    } catch { $('code').textContent = T('The server does not answer', 'Il server non risponde'); await wait(5000); }
  }
}

/// Logs in with any token: the administration one is not used for watching, it is kept aside for
/// the other page.
async function enter(token, remember) {
  const r = await fetch('web/me', { headers: { Authorization: 'Bearer ' + token } }).catch(() => { throw new Error(T('The server does not answer.', 'Il server non risponde.')); });
  if (r.status === 401) throw new Error(T('The token is not valid: check that you copied all of it.', 'Il token non è valido: controlla di averlo copiato per intero.'));
  if (!r.ok) throw new Error(T('The server answers with an error (', 'Il server risponde con un errore (') + r.status + ').');
  me = await r.json();
  if (me.admin) {
    try { sessionStorage.setItem(ADMIN, token); } catch { /* never mind */ }
    if (remember) store.set(ADMIN, token);
  }
  store.set(VIEWER, JSON.stringify(me));
  codeTurn++;
  await begin();
}

function leave() {
  player.stop();
  me = null;
  store.set(VIEWER, null);
  store.set(ADMIN, null);
  try { sessionStorage.removeItem(ADMIN); } catch { /* never mind */ }
  location.hash = '';
  location.reload();
}

$('enter').onsubmit = (e) => {
  e.preventDefault();
  const b = e.submitter;
  if (b) b.disabled = true;
  attempt(() => enter($('token').value.trim(), $('remember').checked)).then(() => { if (b) b.disabled = false; });
};
$('leave').onclick = leave;

// -------------------------------------------------------------------- routes

const SECTIONS = [
  ['canali', 'tv', T('Channels', 'Canali')], ['guida', 'guide', T('TV guide', 'Guida TV')], ['film', 'film', T('Films', 'Film'), () => features.films], ['serie', 'series', T('Series', 'Serie'), () => features.films],
  ['registrazioni', 'rec', T('Recordings', 'Registrazioni'), () => features.recordings],
];
function drawNav() {
  const here = location.hash.slice(2).split('/')[0] || 'canali';
  $('nav').replaceChildren(...SECTIONS.filter(([, , , when]) => !when || when()).map(([path, symbol, name]) => make('a', { href: '#/' + path, 'aria-current': path === here && 'page' }, icon(symbol), make('span', null, name))),
    ...(me.admin || !me.name ? [make('a', { href: 'admin', class: 'admin' }, icon('gear'), make('span', null, T('Administration', 'Amministrazione')))] : []));
}
let shownPath = '';
function route() {
  if (!me) return;
  const [path, rest] = location.hash.slice(2).split('/');
  const views = { canali: 'live', guida: 'guide', guarda: 'watch' };
  if (path === 'guarda' && !player.item) { location.replace('#/canali'); return; }
  document.body.dataset.view = views[path] || (SECTIONS.some((s) => s[0] === path) || path === 'cerca' ? 'page' : 'live');
  // The official players must never be small or covered: no corner for them.
  if (frame && !['live', 'watch'].includes(document.body.dataset.view)) stop();
  drawNav();
  const view = document.body.dataset.view;
  if (view === 'live') { drawGroups(); drawRows(); revealPlaying(); }
  else if (view === 'guide') library.guide();
  else if (view === 'page' && location.hash !== shownPath) library.page(path, decodeURIComponent(rest || ''));
  shownPath = view === 'page' ? location.hash : '';
  document.title = (path === 'cerca' ? T('Search', 'Cerca') : (SECTIONS.find((s) => s[0] === path) || SECTIONS[0])[2]) + ' · Palinsestra';
}
addEventListener('hashchange', route);
$('search').onsubmit = (e) => {
  e.preventDefault();
  const text = $('search-text').value.trim();
  if (text.length < 2) { say(T('Type at least two letters.', 'Scrivi almeno due lettere.')); return; }
  location.hash = '#/cerca/' + encodeURIComponent(text);
};

// ------------------------------------------------------------------ channels

let loadTimer;
async function begin() {
  player.token = bearer();
  $('login').hidden = true;
  for (const id of ['top', 'nav', 'app']) $(id).hidden = false;
  $('who').textContent = me.name || '';
  document.body.dataset.view = 'live';
  await loadChannels(true);
}

/// At the first start the guides and the logos arrive after the channels.
let logosAt, logosTimer;
async function awaitLogos() {
  clearTimeout(logosTimer);
  let state;
  try { state = await read('tv/guide-state'); } catch { return; }
  if (!me) return;
  const other = logosAt !== undefined && state.logos !== logosAt;
  logosAt = state.logos;
  if (other) loadChannels(); else if (state.loading) logosTimer = setTimeout(awaitLogos, 5000);
}

/// What went wrong is said once; the rest is in the recordings page.
const toldAlerts = new Set();
async function tellAlerts() {
  if (!me || !features.record || document.hidden) return;
  const all = await read('v1/alerts', true).catch(() => []);
  const news = all.filter((a) => a.urgent && !toldAlerts.has(a.id + a.title));
  for (const a of news) toldAlerts.add(a.id + a.title);
  if (news.length && location.hash !== '#/registrazioni') say(news[0].title + (news.length > 1 ? T(', and more: ', ', e altri avvisi: ') + (news.length - 1) : ''), [T('Open', 'Apri'), () => { location.hash = '#/registrazioni'; }]);
}
setInterval(tellAlerts, 300000);

async function loadChannels(first) {
  clearTimeout(loadTimer);
  try {
    const [data] = await Promise.all([read('tv/channels?all=1'), read('sync').then((s) => { shared = s; }, () => {})]);
    channels = data.channels;
    playlists = data.playlists || [];
    numbered = data.numbered;
    pin = data.parental || null;
    drawPin();
    features = { ...data.features, record: !!me.control };
    byId = new Map(channels.map((c) => [c.id, c]));
    for (const c of channels) { c.groupName = c.group.join(' › ') || T('No group', 'Senza gruppo'); c.find = plain(c.name); }
    makeGroups();
    route();
    if (first) { resume(); setTimeout(tellAlerts, 4000); }
    loadTimer = setTimeout(loadChannels, channels.length ? 600000 : 8000);
    awaitLogos();
  } catch (e) {
    if (!me) return;
    if (first) { drawRows(T('Waiting for the server…', 'Aspetto il server…')); drawNav(); }
    loadTimer = setTimeout(() => loadChannels(first), 4000);
  }
}

const favorites = () => new Set(Object.values(shared.state.favorites).flat());
function makeGroups() {
  const lcn = channels.filter((c) => c.lcn || c.number).length ? [...channels].sort((a, b) => (a.number ?? 1e9) - (b.number ?? 1e9)) : channels;
  const byName = new Map(), mine = favorites();
  for (const c of channels) { if (!byName.has(c.groupName)) byName.set(c.groupName, []); byName.get(c.groupName).push(c); }
  // The server decides the order of "All", the same on TV and app: positions in the channel list, with
  // that playlist's versions if the channel is in several groups.
  const lists = playlists.filter((p) => p.channels.length), one = lists.length === 1;
  const whole = (p) => p.channels.map((x) => (typeof x === 'number' ? channels[x] : { ...channels[x.at], variants: x.variants }));
  // A separate key: a group of the playlist may be called "Favourites" or "All channels".
  groups = [
    { key: ALL, name: ALL, list: one ? whole(lists[0]) : lcn.filter((c) => !c.again) },
    ...(mine.size ? [{ key: FAVORITES, name: FAVORITES, list: channels.filter((c) => mine.has(c.id)) }] : []),
    ...(one ? [] : lists.map((p) => ({ key: 'all:' + p.id, name: T('All · ', 'Tutti · ') + p.name, list: whole(p) }))),
    ...[...byName].map(([name, list]) => ({ key: 'g:' + name, name, list })),
  ];
  const known = (key) => groups.some((g) => g.key === key);
  if (!known(group)) group = store.get('palinsestra-web-group');
  if (!known(group)) group = ALL;
  filter();
}
function filter() {
  const words = plain($('filter').value).split(/\s+/).filter(Boolean);
  const list = (groups.find((g) => g.key === group) || { list: [] }).list;
  shown = words.length ? list.filter((c) => words.every((w) => c.find.includes(w))) : list;
  cursor = Math.max(-1, shown.findIndex((c) => player.item && c.id === player.item.id));
}
function pickGroup(key) {
  group = key;
  store.set('palinsestra-web-group', key);
  $('filter').value = '';
  filter();
  drawGroups();
  $('channels').scrollTop = 0;
  drawRows();
}
/// The mark on a group, only if all its channels go through the same VPN.
const groupVpn = (g) => (g.key.startsWith('g:') && g.list.length && g.list.every((c) => c.vpn && c.vpn === g.list[0].vpn) ? vpnMark(g.list[0]) : '');
function drawGroups() {
  $('groups').replaceChildren(...groups.map((g, i) => make('div', { class: 'group', role: 'option', id: 'g' + i, 'aria-selected': String(g.key === group), onclick: () => pickGroup(g.key), oncontextmenu: features.vpn && g.key.startsWith('g:') && g.list.length ? (x) => { x.preventDefault(); vpnCard(g.list[0], g); } : null }, make('span', null, g.name, groupVpn(g)), make('span', null, g.list.length.toLocaleString(T('en-GB', 'it-IT'))))));
  const i = groups.findIndex((g) => g.key === group);
  $('groups').setAttribute('aria-activedescendant', 'g' + i);
  if ($('groups').children[i]) $('groups').children[i].scrollIntoView({ block: 'nearest' });
  $('group-select').replaceChildren(...groups.map((g) => new Option(g.name + ' (' + g.list.length + ')', g.key, false, g.key === group)));
}
$('group-select').onchange = (e) => pickGroup(e.target.value);
$('groups').onkeydown = (e) => {
  const step = { ArrowDown: 1, ArrowUp: -1 }[e.key];
  if (!step) return;
  e.preventDefault();
  const i = groups.findIndex((g) => g.key === group) + step;
  if (groups[i]) pickGroup(groups[i].key);
};
$('filter').oninput = () => { filter(); $('channels').scrollTop = 0; drawRows(); };

const WHY = {
  drm: LOCKED,
  protocol: T('It is a network stream (udp, rtp, rtsp or rtmp) that a browser cannot open: watch it with the app.', 'È un flusso di rete (udp, rtp, rtsp o rtmp) che un browser non apre: guardalo con l\'app.'),
  plugin: T('A WorldLiveTV channel: the server lacks its component. Whoever manages the server finds how to add it in Administration, “Free WorldLiveTV channels”.', 'Un canale di WorldLiveTV: al server manca il suo componente. Chi gestisce il server trova come aggiungerlo in Amministrazione, «Canali gratuiti di WorldLiveTV».'),
};
const SHORT = { drm: T('Protected (DRM): not in the browser', 'Protetto (DRM): non nel browser'), protocol: T('Not in the browser', 'Non nel browser'), plugin: T('The WorldLiveTV component is missing', 'Manca il componente WorldLiveTV') };

// Protected by DRM: full if it is certain, only outlined if it is found out on opening.
const DRM = { yes: ['DRM', T('Protected (DRM): it plays only where the official module is present, it is not recorded', 'Protetto (DRM): si guarda solo dove c\'è il modulo ufficiale, non si registra')], maybe: ['DRM?', T('Perhaps protected (DRM): it is found out the first time you open it', 'Forse protetto (DRM): si scopre la prima volta che si apre')] };
const openFrom = (c) => T('It is recorded from the unprotected version of “', 'Si registra dalla versione non protetta di «') + c.recordFrom + T('”', '»');
const drmWhy = (c) => (c.recordFrom ? (c.drm === 'yes' ? T('Protected (DRM). ', 'Protetto (DRM). ') : T('Perhaps protected (DRM). ', 'Forse protetto (DRM). ')) + openFrom(c) : DRM[c.drm][1]);
const drmMark = (c) => (DRM[c.drm] ? make('span', { class: 'drm ' + c.drm, role: 'img', 'aria-label': drmWhy(c), title: drmWhy(c) }, DRM[c.drm][0]) : '');

// The mark was written when the page was opened: a channel that plays here is not protected, and from
// now on the server knows it too.
function playsFreely() {
  const { item } = player, c = item && item.channel;
  if (!c || !player.state.started) return;
  const v = (c.variants || []).find((x) => x.id === item.stream), first = !c.variants || c.variants[0] === v;
  if (!(first && c.drm === 'maybe') && !(v && v.drm === 'maybe')) return;
  if (v) delete v.drm;
  if (first) delete c.drm;
  drawRows();
  drawAbout();
}

// Where it comes from: YouTube or Twitch, and the playlist if there are several.
const sourceMarks = (c) => {
  const v = versionOf(c), o = v.official || (!c.variants && c.official), from = v.from || c.from, where = T('From the playlist ', 'Dalla playlist ') + from;
  return [o ? make('span', { class: 'drm service', title: T('Plays with the official player', 'Si guarda col lettore ufficiale') }, o.service) : '',
    from ? make('span', { class: 'drm from', title: where }, make('span', { class: 'sr' }, T('From the playlist ', 'Dalla playlist ')), from) : ''];
};
const vpnMark = (c) => (c.vpn ? make('span', { class: 'drm vpn', role: 'img', 'aria-label': T('Goes through the VPN ', 'Passa dalla VPN ') + c.vpn, title: T('Goes through the VPN ', 'Passa dalla VPN ') + c.vpn }, 'VPN') : '');

const percent = (p) => { const a = Date.parse(p.start), b = Date.parse(p.stop); return Math.max(0, Math.min(100, (Date.now() - a) / (b - a) * 100)); };

// Only the visible rows: a list can have tens of thousands of channels.
const ROW = 64;
function drawRows(empty) {
  const box = $('channels'), first = Math.max(0, Math.floor(box.scrollTop / ROW) - 4), last = Math.min(shown.length, first + Math.ceil(box.clientHeight / ROW) + 8);
  box.firstElementChild.style.height = shown.length * ROW + 'px';
  const old = new Map([...box.querySelectorAll('.row')].map((e) => [e.dataset.id, e])), mine = favorites(), seen = [], rows = [];
  for (let i = first; i < last; i++) {
    const c = shown[i];
    let e = old.get(c.id);
    if (!e || e.channel !== c || e.drm !== c.drm) {
      e = make('div', { class: 'row', role: 'option', 'data-id': c.id }, make('span', { class: 'number' }), logo(c), make('div', null, make('div', { class: 'name' }, make('span', null, c.name), pinMark(c), drmMark(c), vpnMark(c), sourceMarks(c)[0]), make('div', { class: 'below' }, make('div', { class: 'now' }), sourceMarks(c)[1]), make('div', { class: 'progress' }, make('span'))),
        make('button', { type: 'button', class: 'star', tabindex: '-1', onclick: (x) => { x.stopPropagation(); toggleFavorite(c); } }, icon('star', true)));
      e.channel = c;
      e.drm = c.drm;
      e.onclick = () => { cursor = shown.indexOf(c); play(c); };
      if (features.vpn) e.oncontextmenu = (x) => { x.preventDefault(); vpnCard(c); };
    }
    const p = (now.get(c.id) || {}).now;
    e.style.top = i * ROW + 'px';
    e.id = 'c' + i;
    e.setAttribute('aria-selected', String(i === cursor));
    e.classList.toggle('cursor', i === cursor);
    e.classList.toggle('playing', !!player.item && player.item.id === c.id);
    e.classList.toggle('off', !!c.blocked);
    e.querySelector('.number').textContent = numbered ? c.number ?? '' : i + 1;
    e.querySelector('.now').textContent = c.blocked ? SHORT[c.blocked] : c.official ? inside(c.official) ? T('Official player', 'Lettore ufficiale') : T('Opens on ', 'Si apre su ') + c.official.service : p ? p.title : '';
    e.querySelector('.progress').hidden = !p;
    if (p) e.querySelector('.progress span').style.width = percent(p) + '%';
    const star = e.querySelector('.star'), is = mine.has(c.id);
    star.classList.toggle('on', is);
    star.setAttribute('aria-label', (is ? T('Remove from the favourites: ', 'Togli dai preferiti ') : T('Add to the favourites: ', 'Aggiungi ai preferiti ')) + c.name);
    rows.push(e);
    seen.push(c);
  }
  const keep = new Set(rows);
  for (const e of box.querySelectorAll('.row, .empty')) if (!keep.has(e)) e.remove();
  for (const e of rows) if (!e.isConnected) box.append(e);
  if (!shown.length) box.append(make('div', { class: 'empty' }, empty || ($('filter').value ? T('No channel with this name in “', 'Nessun canale con questo nome in «') + (groups.find((g) => g.key === group) || {}).name + T('”.', '».') : me.admin ? T('No channels yet: add a playlist in Administration.', 'Ancora nessun canale: aggiungi una playlist in Amministrazione.') : T('No channels yet.', 'Ancora nessun canale.'))));
  box.setAttribute('aria-activedescendant', cursor >= 0 ? 'c' + cursor : '');
  askNow(seen);
}
let rowsFrame = 0;
$('channels').onscroll = () => { rowsFrame ||= requestAnimationFrame(() => { rowsFrame = 0; drawRows(); }); };
addEventListener('resize', () => { if (me && document.body.dataset.view === 'live') drawRows(); });
function reveal(i) {
  const box = $('channels');
  if (i < 0) return;
  if (i * ROW < box.scrollTop) box.scrollTop = i * ROW;
  else if ((i + 1) * ROW > box.scrollTop + box.clientHeight) box.scrollTop = (i + 1) * ROW - box.clientHeight;
}
function revealPlaying() { cursor = player.item ? shown.findIndex((c) => c.id === player.item.id) : cursor; reveal(cursor); drawRows(); }
$('channels').onkeydown = (e) => {
  const step = { ArrowDown: 1, ArrowUp: -1, PageDown: 8, PageUp: -8, Home: -1e9, End: 1e9 }[e.key];
  if (step) { e.preventDefault(); e.stopPropagation(); cursor = Math.max(0, Math.min(shown.length - 1, cursor + step)); reveal(cursor); drawRows(); }
  else if ((e.key === 'Enter' || e.key === ' ') && shown[cursor]) { e.preventDefault(); e.stopPropagation(); play(shown[cursor]); }
};

let askTimer;
function askNow(list) {
  clearTimeout(askTimer);
  const t = Date.now(), missing = list.filter((c) => !c.blocked && !((now.get(c.id) || {}).until > t)).slice(0, 50);
  if (!missing.length) return;
  askTimer = setTimeout(async () => {
    try {
      const found = await read('tv/now?ids=' + missing.map((c) => c.id).join(','));
      for (const c of missing) {
        const p = found[c.id] || {}, end = p.now ? Date.parse(p.now.stop) : Infinity;
        now.set(c.id, { now: p.now, next: p.next, until: Math.min(Math.max(end, Date.now() + 10000), Date.now() + (p.now ? 300000 : 60000)) });
      }
      if (document.body.dataset.view === 'live') drawRows();
      drawAbout();
    } catch { /* without a guide you can watch just the same */ }
  }, 200);
}
setInterval(() => { if (me && !document.hidden) { if (document.body.dataset.view === 'live') drawRows(); if (player.item && player.item.channel) askNow([player.item.channel]); drawAbout(); } }, 30000);

// ----------------------------------------------- favourites and reminders

/// Changes the state shared with the apps; if another device has changed it in the meantime it
/// starts again from what is there now.
async function changeShared(change) {
  let state = await read('sync');
  for (let i = 0; i < 5; i++) {
    change(state.state);
    state = await api('PUT', 'sync', { rev: state.rev, state: state.state });
    if (!state.conflict) { shared = state; makeGroups(); return; }
  }
  throw new Error(T('The server is busy: try again.', 'Il server è occupato: riprova.'));
}
function toggleFavorite(c) {
  const on = !favorites().has(c.id);
  return attempt(async () => {
    await changeShared((s) => {
      const first = Object.keys(s.favorites)[0] || T('Favourites', 'Preferiti');
      if (on) { if (!(s.favorites[first] || []).includes(c.id)) s.favorites[first] = (s.favorites[first] || []).concat(c.id); }
      else for (const k of Object.keys(s.favorites)) if (s.favorites[k].includes(c.id)) s.favorites[k] = s.favorites[k].filter((x) => x !== c.id);
    });
    say(T('“', '«') + c.name + (on ? T('” is among the favourites.', '» è tra i preferiti.') : T('” is no longer among the favourites.', '» non è più tra i preferiti.')));
    if (document.body.dataset.view === 'live') { drawGroups(); drawRows(); }
    drawAbout();
  });
}
const reminderKey = (c, p) => c.id + '@' + new Date(p.start).toISOString();
const reminded = new Set();
setInterval(() => {
  if (!me) return;
  for (const [key, r] of Object.entries(shared.state.reminders || {})) {
    const start = Date.parse(r.start), t = Date.now(), c = byId.get(r.channel);
    if (reminded.has(key) || !c || t < start - 120000 || t > start + 600000) continue;
    reminded.add(key);
    if (!player.item || player.item.id !== c.id) say(r.title + (t < start ? T(' starts at ', ' comincia alle ') : T(' started at ', ' è cominciato alle ')) + hour(r.start) + T(' on ', ' su ') + c.name + '.', [T('Watch', 'Guarda'), () => { location.hash = '#/canali'; play(c); }]);
  }
}, 15000);

// --------------------------------------------------------------------- video

const chosen = () => { try { return JSON.parse(store.get(VERSIONS)) || {}; } catch { return {}; } };
const versionOf = (c) => (c.variants && (c.variants.find((v) => v.id === chosen()[c.id]) || c.variants[0])) || c;

/// Watch a channel.
function play(c, quiet) {
  // At the start nothing is asked: it is opened when it is chosen.
  if (c.pin) { if (!quiet) attempt(async () => { await askPin(T('“', '«') + c.name + T('” is blocked. Type the PIN to watch it.', '» è bloccato. Scrivi il PIN per guardarlo.')); play(byId.get(c.id) || c); }); return; }
  if (!quiet) store.set(LAST, c.id);
  $('stage').hidden = false;
  if (c.blocked || c.official) {
    player.stop();
    blocked = c;
    closeOfficial();
    if (c.official) offer(c.official, c); else notice(WHY[c.blocked], '', linkActions(c));
    drawAbout();
    drawControls();
    drawRows();
    return;
  }
  blocked = null;
  closeOfficial();
  const v = versionOf(c);
  player.open({
    id: c.id, stream: v.id, channel: c, live: v.kind !== 'file', kind: v.kind, name: c.name,
    url: () => 'stream/' + encodeURIComponent(v.id) + '?token=' + encodeURIComponent(bearer()),
    request: () => ({ kind: 'channel', id: v.id }),
  });
  opened();
}
let blocked = null;        // chosen channel that does not work in the browser
/// Watch something that has an end: film, catch-up, recording.
function playItem(item) {
  closeCard();
  blocked = null;
  closeOfficial();
  $('stage').hidden = false;
  player.open({ live: false, ...item });
  location.hash = '#/guarda';
  opened();
}
function opened() { drawAbout(); drawControls(); if (document.body.dataset.view === 'live') drawRows(); askNow(player.item.channel ? [player.item.channel] : []); }

function stop() {
  library.save(true);
  const { item } = player;
  player.stop();
  blocked = null;
  closeOfficial();
  $('stage').hidden = true;
  if (document.fullscreenElement) document.exitFullscreen();
  if (document.body.dataset.view === 'watch') { if (history.length > 1) history.back(); else location.hash = '#/canali'; }
  else if (document.body.dataset.view === 'live') drawRows();
  return item;
}
function zap(step) {
  if (!shown.length) return;
  const on = player.item || blocked, at = shown.findIndex((c) => on && c.id === on.id);
  for (let i = 1; i <= shown.length; i++) {
    const c = shown[(((at < 0 ? cursor : at) + step * i) % shown.length + shown.length) % shown.length];
    if (!c.blocked && !c.pin && (!c.official || (inside(c.official) && agreed(c.official)))) { play(c); revealPlaying(); return; }
  }
}

function notice(text, busy, actions) {
  $('notice').hidden = !text && !actions;
  $('notice').querySelector('p').textContent = text || '';
  $('notice').querySelector('.actions').replaceChildren(...(actions || []).map(([name, act], i) => button(name, act, i ? 'plain' : 'main')));
  $('spin').hidden = !busy;
  $('spin').firstElementChild.textContent = busy || '';
}
const linkActions = (c) => [[T('Copy the link for another player', 'Copia il link per un altro lettore'), () => showLink(c)]];

// YouTube and Twitch: only with their official player, whole, with its ads and its controls, and
// nothing in front. It is a plain frame: none of their scripts runs in this page.
const AGREED = 'palinsestra-web-official', POLICIES = {
  YouTube: ['https://www.youtube.com/t/terms', 'https://policies.google.com/privacy'],
  Twitch: ['https://www.twitch.tv/p/legal/terms-of-service/', 'https://www.twitch.tv/p/legal/privacy-notice/'],
};
const agreed = (o) => (store.get(AGREED) || '').split(',').includes(o.service);
/// Twitch lets itself be embedded only in secure pages with a name, or on this computer.
const hostable = (o) => o.service !== 'Twitch' || location.hostname === 'localhost' || (location.protocol === 'https:' && !/^[\d.]+$|:/.test(location.hostname));
const inside = (o) => !!(o.embed || o.user || o.name) && hostable(o);
const openOn = (o) => [T('Open on ', 'Apri su ') + o.service, () => window.open(o.url, '_blank', 'noopener')];
let frame = null, framed = null;
function closeOfficial() {
  if (!frame) return;
  frame.remove();
  frame = null;
  $('screen').classList.remove('official');
}
function offer(o, c) {
  c = c || (player.item && player.item.channel) || blocked;
  const name = T('“', '«') + (c ? c.name : T('This channel', 'Questo canale')) + T('”', '»');
  if (!inside(o)) {
    notice(name + T(' is on ', ' è su ') + o.service + '. ' + (!hostable(o)
      ? T('Twitch lets its player be shown only in HTTPS pages, and this one is HTTP: it opens in a tab of its own.', 'Twitch lascia mostrare il suo lettore solo nelle pagine HTTPS, e questa è HTTP: si apre in una scheda a parte.')
      : T('Its link leads only to a page, not to a video the official player can open here: it opens in a tab of its own.', 'Il suo link porta solo a una pagina, non a un video che il lettore ufficiale possa aprire qui: si apre in una scheda a parte.')), '', [openOn(o)]);
    return;
  }
  if (!agreed(o)) {
    notice(name + T(' plays with the official player of ', ' si guarda col lettore ufficiale di ') + o.service + T(', with its ads and its rules. ', ', con la sua pubblicità e le sue regole. ') + o.service + T(' will see this browser as if you opened its site, and Palinsestra\'s VPN does not apply.', ' vedrà questo browser come se aprissi il suo sito, e la VPN di Palinsestra lì non vale.'), '', [
      [T('Watch here', 'Guarda qui'), () => { store.set(AGREED, [store.get(AGREED), o.service].filter(Boolean).join()); showOfficial(o, c); }], openOn(o),
      [T('Terms', 'Condizioni'), () => window.open(POLICIES[o.service][0], '_blank', 'noopener')], ['Privacy', () => window.open(POLICIES[o.service][1], '_blank', 'noopener')]]);
    return;
  }
  showOfficial(o, c);
}
async function showOfficial(o, c) {
  player.stop();
  closeOfficial();
  blocked = c;
  framed = o;
  const mine = frame = make('iframe', { title: o.service, allow: 'autoplay; encrypted-media; fullscreen; picture-in-picture', referrerpolicy: 'strict-origin-when-cross-origin', allowfullscreen: '' });
  notice('', T('Opening the official player…', 'Apro il lettore ufficiale…'));
  let { embed } = o;
  if (!embed) {
    const r = await fetch('web/youtube?' + new URLSearchParams(o.user ? { user: o.user } : { name: o.name, title: c ? c.name : '' }), { headers: { Authorization: 'Bearer ' + bearer() } }).then((x) => (x.ok ? x.json() : null)).catch(() => null);
    if (frame !== mine) return;
    if (!r) { frame = null; notice(T('YouTube does not say which channel this is: it opens in a tab of its own.', 'YouTube non dice di quale canale si tratta: si apre in una scheda a parte.'), '', [openOn(o)]); return; }
    embed = { kind: 'live', id: r.id };
  }
  const live = embed.kind === 'live';
  if (o.service === 'YouTube') {
    const q = new URLSearchParams({ autoplay: '1', playsinline: '1', enablejsapi: '1', origin: location.origin, ...(live ? { channel: embed.id } : {}) });
    mine.src = 'https://www.youtube.com/embed/' + (live ? 'live_stream' : encodeURIComponent(embed.id)) + '?' + q;
    // This way the player tells its errors.
    mine.onload = () => mine.contentWindow.postMessage(JSON.stringify({ event: 'listening', id: 1, channel: 'widget' }), 'https://www.youtube.com');
  } else if (embed.kind === 'clip') mine.src = 'https://clips.twitch.tv/embed?' + new URLSearchParams({ clip: embed.id, parent: location.hostname, autoplay: 'true' });
  else mine.src = 'https://player.twitch.tv/?' + new URLSearchParams({ [live ? 'channel' : 'video']: embed.id, parent: location.hostname, autoplay: 'true' });
  $('screen').classList.add('official');
  $('video-box').replaceChildren(mine);
  notice('', '');
  drawAbout();
  drawControls();
  drawRows();
}
addEventListener('message', (e) => {
  if (!frame || e.source !== frame.contentWindow || e.origin !== 'https://www.youtube.com') return;
  let d;
  try { d = JSON.parse(e.data); } catch { return; }
  if (d.event !== 'onError' || !blocked) return;
  const o = framed;
  closeOfficial();
  drawControls();
  notice(d.info === 101 || d.info === 150 ? T('Whoever broadcasts does not let it be watched outside YouTube, or is not live right now.', 'Chi trasmette non lo lascia vedere fuori da YouTube, oppure adesso non è in diretta.')
    : d.info === 100 ? T('The video is no longer on YouTube.', 'Il video non c\'è più su YouTube.') : T('The YouTube player cannot open it here (code ', 'Il lettore di YouTube non riesce ad aprirlo qui (codice ') + Number(d.info) + ').', '', [openOn(o), [T('Try again', 'Riprova'), () => offer(o, blocked)]]);
});

player.listen({
  notice,
  official: (o) => offer(o),
  locked: (text, again) => notice(text, '', [[T('Unlock with the PIN', 'Sblocca con il PIN'), () => attempt(async () => { await askPin(text); again(); })]]),
  change: () => { playsFreely(); drawControls(); watching.drawFacts(); },
  progress: () => { drawTime(); library.save(false); },
  ended: () => library.ended(),
  other: (item) => {
    const c = item.channel, all = c && c.variants;
    if (!all) return [];
    return [[T('Try another version', 'Prova un\'altra versione'), () => setVersion(c, all[(all.findIndex((v) => v.id === item.stream) + 1) % all.length].id)]];
  },
});
function setVersion(c, id) {
  store.set(VERSIONS, JSON.stringify(Object.fromEntries(Object.entries(chosen()).filter(([k]) => k !== c.id).slice(-300).concat([[c.id, id]]))));
  play(c);
}

function drawAbout() {
  const { item } = player, c = blocked || (item && item.channel);
  if (!item && !blocked) return;
  const p = (c && now.get(c.id)) || {};
  if ($('about').dataset.id !== (c ? c.id : item.id)) {
    $('about').dataset.id = c ? c.id : item.id;
    $('about-logo').replaceChildren(...(c ? [logo(c)] : []));
  }
  $('about-name').textContent = c ? (numbered && c.number ? c.number + ' · ' : '') + c.name : item.name;
  if (c) $('about-name').append(pinMark(c), drmMark(c), vpnMark(c), ...sourceMarks(c));
  $('about-now').textContent = c ? (p.now ? p.now.title : c.groupName) : item.about || '';
  $('about-bar').hidden = !p.now;
  if (p.now) $('about-bar').firstElementChild.style.width = percent(p.now) + '%';
  $('about-text').textContent = p.now ? hour(p.now.start) + '–' + hour(p.now.stop) + (p.now.description ? ' · ' + p.now.description : '') : (item && item.text) || '';
  $('about-next').textContent = p.next ? T('Next, ', 'A seguire, ') + hour(p.next.start) + ': ' + p.next.title : '';
  const mine = c && favorites().has(c.id);
  $('about-actions').replaceChildren(...(c ? [
    button([icon('star', mine), mine ? T('In the favourites', 'Nei preferiti') : T('Favourite', 'Preferito')], () => toggleFavorite(c), 'plain', { 'aria-pressed': String(!!mine) }),
    ...(features.record && !c.blocked && !c.official ? [button([icon('rec'), T('Record', 'Registra')], () => library.recordCard(c, p.now))] : []),
    ...(p.now && c.replayDays ? [button([icon('back'), T('From the start', 'Dall\'inizio')], () => library.replay(c, p.now))] : []),
    button([icon('guide'), T('Programmes', 'Programmi')], () => library.channelCard(c)),
    ...(c.official ? [button([icon('link'), openOn(c.official)[0]], openOn(c.official)[1])] : []),
    button([icon('link'), 'Link'], () => showLink(c)),
    ...(item ? [button([icon('info'), T('Information', 'Informazioni')], watching.toggleFacts, 'plain small-facts')] : []),
    ...(features.vpn ? [button([icon('shield', !!c.vpn), c.vpn ? 'VPN: ' + c.vpn : 'VPN'], () => vpnCard(c), 'plain', { 'aria-haspopup': 'dialog' })] : []),
  ] : []));
  // The guide may have just told when the programme ends.
  watching.draw(!!frame);
}

watching.begin();

// ---------------------------------------------------------------------- VPN

/// "Only the group", not "only the whole group".
const justIt = (t) => t.replace(/^tutt[oa] /, '').replace(/^the whole /, 'the ');
const VPN_WHAT = { channel: (n) => T('this channel', 'questo canale'), group: (n) => T('the whole group “', 'tutto il gruppo «') + n + T('”', '»'), playlist: (n) => T('the whole playlist “', 'tutta la playlist «') + n + T('”', '»') };

/// Which way a channel goes, why, and how to change it in one step. With [g] it starts from a
/// group, of which [c] is a channel.
function vpnCard(c, g) {
  const path = (x, of) => 'tv/vpn?channel=' + encodeURIComponent(x.id) + '&of=' + of;
  let from = null;
  /// Once chosen: marks up to date, and whoever is watching starts again from the new route.
  const changed = async (text) => {
    const was = player.item && player.item.channel, before = was && was.vpn;
    await loadChannels();
    say(text);
    const now = was && byId.get(was.id);
    if (now && now.vpn !== before) play(now); else if (now) player.item.channel = now;
    drawAbout();
  };
  const draw = () => attempt(async () => {
    const v = await read(path(c, 'channel')), name = (id) => (v.profiles.find((p) => p.id === id) || {}).name, scopes = v.scopes.filter((s) => !g || s.of !== 'channel');
    // Seen from the group, its own choice counts and not the one of the channel used to ask.
    const at = g ? await read(path(c, 'group')).catch(() => v) : v, current = at.vpn;
    from = from || current || v.profiles[0].id;
    const put = (of, body, text) => { closeCard(); return attempt(async () => { await api('PUT', path(c, of), body); await changed(text); }); };
    const wide = scopes.filter((s) => s.vpn && s !== scopes[0]), whom = VPN_WHAT[scopes[0].of](scopes[0].label);
    const cause = scopes.find((s) => s.own);
    // Where a level already goes, counting the wider choices.
    const goes = (i) => { const r = scopes.slice(i).find((s) => s.own); return r ? r.vpn : null; };
    const why = g ? cause && cause.vpn === current ? T(', chosen for ', ', scelta per ') + VPN_WHAT[cause.of](cause.label) : '' : v.why ? T(', chosen for ', ', scelta per ') + (v.why.channel ? VPN_WHAT.channel() : '«' + v.why.label + '»') : '';
    const every = current && !cause && (g || !v.why);
    openCard(g ? T('VPN for the group ', 'VPN per il gruppo ') + g.name : T('VPN for ', 'VPN per ') + c.name,
      make('p', null, current ? T('Now it goes through ', 'Adesso passa da ') + name(current) + (every ? T(', because everything goes through it: whoever manages the server changes that in Administration, VPN.', ', perché ci passa tutto: si cambia in Amministrazione, VPN.') : why + '.') : T('Now it uses the normal network', 'Adesso usa la rete normale') + why + '.'),
      !v.enabled && make('p', { class: 'note' }, T('The VPNs are off: the choice applies when they are turned on again in Administration.', 'Le VPN sono spente: la scelta vale quando si riaccendono in Amministrazione.')),
      v.profiles.length > 1 && [make('label', { for: 'vpn-from' }, T('Which VPN', 'Quale VPN')), make('select', { id: 'vpn-from', onchange: (e) => { from = e.target.value; draw(); } }, ...v.profiles.map((p) => new Option(p.name, p.id, false, p.id === from)))],
      make('h3', null, T('Send through ', 'Fai passare da ') + name(from)),
      make('div', { class: 'steps' },
        scopes.map((s, i) => goes(i) !== from && button(cap(VPN_WHAT[s.of](s.label)), () => put(s.of, { vpn: from }, T('Done: ', 'Fatto: ') + VPN_WHAT[s.of](s.label) + T(' goes through ', ' passa da ') + name(from) + '.'), 'plain')),
        wide.length > 0 && button(T('Only ', 'Solo ') + justIt(whom) + T(', and no longer ', ', e non più ') + wide.map((s) => VPN_WHAT[s.of](s.label)).join(T(' and ', ' e ')), () => put(scopes[0].of, { vpn: from, only: true }, T('Done: only ', 'Fatto: solo ') + justIt(whom) + T(' goes through ', ' passa da ') + name(from) + '.'), 'plain'),
        button(T('Several channels…', 'Più canali…'), () => vpnMany(g || groups.find((x) => x.key === 'g:' + c.groupName) || { name: c.groupName, list: [c] }, from, name(from), changed), 'plain')),
      (current || scopes.some((s) => s.own)) && [make('h3', null, T('Do not use the VPN', 'Non usare la VPN')), make('div', { class: 'steps' },
        current && button(cap(whom) + T(': normal network', ': rete normale'), () => put(scopes[0].of, { vpn: null, only: true }, cap(whom) + T(' uses the normal network.', ' usa la rete normale.')), 'plain'),
        wide.map((s) => button(T('Remove the VPN from ', 'Togli la VPN a ') + VPN_WHAT[s.of](s.label), () => put(s.of, { vpn: null, only: true }, T('Done.', 'Fatto.')), 'plain')),
        !current && scopes[0].own && button(T('Follow the group and the playlist again', 'Segui di nuovo il gruppo e la playlist'), () => put(scopes[0].of, { inherit: true }, T('Done.', 'Fatto.')), 'plain'))]);
  });
  draw();
}
const cap = (t) => t[0].toUpperCase() + t.slice(1);

/// Several channels of a group in one go: ticked = through the VPN.
function vpnMany(g, id, vpn, changed) {
  const find = make('input', { type: 'search', 'aria-label': T('Search in the group', 'Cerca nel gruppo'), placeholder: T('Search in the group', 'Cerca nel gruppo') }), box = make('div', { class: 'ticks' }), want = new Map();
  const on = (c) => (want.has(c.id) ? want.get(c.id) : c.vpn === vpn);
  const draw = () => {
    const words = plain(find.value).split(/\s+/).filter(Boolean), found = g.list.filter((c) => words.every((w) => c.find.includes(w)));
    box.replaceChildren(...found.slice(0, 200).map((c) => make('label', { class: 'check' }, make('input', { type: 'checkbox', checked: on(c), onchange: (e) => want.set(c.id, e.target.checked) }), make('span', null, c.name), c.vpn && c.vpn !== vpn ? vpnMark(c) : '')),
      found.length > 200 ? make('p', { class: 'note' }, T('There are more: search to narrow them down.', 'Ce ne sono altri: cerca per restringere.')) : '');
  };
  find.oninput = draw;
  openCard(T('Which channels go through ', 'Quali canali passano da ') + vpn, make('p', { class: 'note' }, T('Group: ', 'Gruppo: ') + g.name), find, box, make('div', { class: 'actions' }, button(T('Save', 'Salva'), () => attempt(async () => {
    const changes = g.list.filter((c) => want.has(c.id) && want.get(c.id) !== (c.vpn === vpn));
    for (const c of changes) await api('PUT', 'tv/vpn?channel=' + encodeURIComponent(c.id) + '&of=channel', { vpn: want.get(c.id) ? id : null, only: !want.get(c.id) });
    closeCard();
    await changed(changes.length ? T('Done: ', 'Fatto: ') + changes.length + (changes.length === 1 ? T(' channel changed.', ' canale cambiato.') : T(' channels changed.', ' canali cambiati.')) : T('Nothing has changed.', 'Non è cambiato nulla.'));
  }), 'main')));
  draw();
}

// A channel: the server's link, and the provider's only for those allowed.
function showLink(c) {
  attempt(async () => {
    const { versions, provider } = await read('tv/link?channel=' + encodeURIComponent(c.id));
    if (!versions.length) throw new Error(T('The server cannot relay this channel: only those allowed see the link.', 'Il server non può inoltrare questo canale: il link lo vede solo chi ha il permesso.'));
    let open = false;
    const draw = () => openCard(T('Link of ', 'Link di ') + c.name, make('p', { class: 'note' }, provider ? T('The provider\'s link may contain the login of the subscription.', 'Il link del fornitore può contenere le credenziali dell\'abbonamento.') : T('It is the server\'s link: fine for VLC, Kodi and any player at home. It contains your token, give it only to people you trust.', 'È il link del server: va bene per VLC, Kodi e ogni lettore di casa. Contiene il tuo token, dallo solo a chi ti fidi.')),
      versions.flatMap((v) => [versions.length > 1 && make('h3', null, v.name), make('div', { class: 'link' }, open ? v.url : v.hidden), make('div', { class: 'actions' }, button(T('Copy', 'Copia'), () => copy(v.url)), v.url !== v.hidden && button(open ? T('Cover', 'Copri') : T('Show all', 'Mostra tutto'), () => { open = !open; draw(); }))]));
    draw();
  });
}
async function copy(text) {
  try { await navigator.clipboard.writeText(text); say(T('Copied.', 'Copiato.')); return; } catch { /* not available over http */ }
  const f = make('textarea', { value: text });
  ($('card').open ? $('card') : document.body).append(f);
  f.select();
  const ok = document.execCommand('copy');
  f.remove();
  say(ok ? T('Copied.', 'Copiato.') : T('Could not copy: select the link and press Ctrl+C.', 'Copia non riuscita: seleziona il link e premi Ctrl+C.'));
}

// ------------------------------------------------------------------ controls

const labels = {
  'c-play': () => (player.video && !player.video.paused ? ['pause', T('Pause', 'Pausa')] : ['play', T('Resume', 'Riprendi')]), 'c-back': () => ['back', T('Back 10 seconds', 'Indietro di 10 secondi')], 'c-forward': () => ['forward', T('Forward 30 seconds', 'Avanti di 30 secondi')],
  'c-prev': () => ['up', T('Previous channel', 'Canale precedente')], 'c-next': () => ['down', T('Next channel', 'Canale successivo')], 'c-mute': () => (player.muted || !player.volume ? ['mute', T('Unmute', 'Riattiva l\'audio')] : ['loud', T('Mute', 'Togli l\'audio')]),
  'c-pip': () => ['pip', T('Tile above the other windows', 'Riquadro sopra alle altre finestre')], 'c-full': () => ['full', document.fullscreenElement ? T('Leave full screen', 'Esci dallo schermo intero') : T('Full screen', 'Schermo intero')], 'c-stop': () => ['close', T('Close the video', 'Chiudi il video')],
};
function drawControls() {
  const { item, state } = player;
  for (const [id, of] of Object.entries(labels)) {
    const [symbol, name] = of();
    if ($(id).dataset.symbol === symbol && $(id).title === name) continue;
    $(id).dataset.symbol = symbol;
    $(id).title = name;
    $(id).setAttribute('aria-label', name);
    $(id).replaceChildren(icon(symbol));
  }
  const file = !!item && !item.live;
  $('seek-row').hidden = $('c-back').hidden = $('c-forward').hidden = !file;
  $('c-prev').hidden = $('c-next').hidden = !(item && item.channel) && !blocked;
  $('c-play').disabled = !item;
  $('c-pip').hidden = !!frame || !document.pictureInPictureEnabled;
  $('volume').value = player.muted ? 0 : player.volume;
  const o = frame && $('screen').classList.contains('official');
  for (const id of ['c-play', 'c-mute', 'volume']) $(id).hidden = o;
  $('mode').textContent = o ? T('Official player of ', 'Lettore ufficiale di ') + frame.title : !item || !state.started ? '' : state.mode !== 'convert' ? (item.live ? T('Live', 'In diretta') : '') : state.heavy ? T('Video converted by the server', 'Video convertito dal server') : state.copyAudio === false ? T('Audio converted by the server', 'Audio convertito dal server') : item.live ? T('Live', 'In diretta') : '';
  watching.draw(!!o);
  const sounds = player.audio(), c = item && item.channel;
  $('audio-track').hidden = sounds.list.length < 2;
  if (sounds.list.length > 1) $('audio-track').replaceChildren(...sounds.list.map((t) => new Option(t.name, t.id, false, t.id === sounds.now)));
  $('version').hidden = !(c && c.variants);
  if (c && c.variants && $('version').dataset.of !== c.id + item.stream) { $('version').dataset.of = c.id + item.stream; $('version').replaceChildren(...c.variants.map((v) => new Option(v.name, v.id, false, v.id === item.stream))); }
  drawTime();
}
let seeking = false;
function drawTime() {
  const { item } = player;
  if (!item || item.live || seeking) return;
  const total = player.length(), at = player.position();
  $('time').textContent = clock(at);
  $('total').textContent = total ? clock(total) : '';
  $('seek').disabled = !total;
  $('seek').value = total ? at / total * 1000 : 0;
  $('seek').setAttribute('aria-valuetext', clock(at) + (total ? T(' of ', ' di ') + clock(total) : ''));
}
$('seek').oninput = () => { seeking = true; $('time').textContent = clock($('seek').value / 1000 * player.length()); };
$('seek').onchange = () => { seeking = false; player.seek($('seek').value / 1000 * player.length()); };
$('volume').oninput = () => player.setVolume(Number($('volume').value));
$('audio-track').onchange = (e) => player.setAudio(Number(e.target.value));
$('version').onchange = (e) => setVersion(player.item.channel, e.target.value);
function full() {
  if (document.fullscreenElement) document.exitFullscreen();
  else if ($('screen').requestFullscreen) $('screen').requestFullscreen().catch(() => {});
  else if (player.video && player.video.webkitEnterFullscreen) player.video.webkitEnterFullscreen();
}
document.addEventListener('fullscreenchange', drawControls);
const acts = {
  'c-play': player.toggle, 'c-back': () => player.seek(player.position() - 10), 'c-forward': () => player.seek(player.position() + 30), 'c-prev': () => zap(-1), 'c-next': () => zap(1), 'c-mute': player.mute,
  'c-pip': () => { if (document.pictureInPictureElement) document.exitPictureInPicture(); else if (player.video) player.video.requestPictureInPicture().catch(() => say(T('The tile is not available right now.', 'Il riquadro non è disponibile adesso.'))); }, 'c-full': full, 'c-stop': stop,
};
for (const [id, act] of Object.entries(acts)) $(id).onclick = act;
$('mini-open').onclick = () => { location.hash = player.item && !player.item.channel ? '#/guarda' : '#/canali'; };
$('mini-close').onclick = stop; $('mini-close').append(icon('close'));
$('video-box').onclick = () => { if (matchMedia('(hover: hover)').matches) player.toggle(); };
$('video-box').ondblclick = full;

let quietTimer;
function awake() {
  $('screen').classList.remove('quiet');
  clearTimeout(quietTimer);
  quietTimer = setTimeout(() => { if (player.video && !player.video.paused) $('screen').classList.add('quiet'); }, 3500);
}
for (const e of ['pointermove', 'pointerdown', 'focusin']) $('screen').addEventListener(e, awake);
document.addEventListener('keydown', (e) => {
  if (!me || e.ctrlKey || e.metaKey || e.altKey || $('card').open || /^(INPUT|SELECT|TEXTAREA)$/.test(e.target.tagName)) return;
  const on = !!player.item, live = on && player.item.live, act = {
    '/': () => $('search-text').focus(), ...(on ? {
      f: full, m: player.mute, i: watching.toggleFacts, r: watching.nextFit,
      ...(e.target.tagName === 'BUTTON' ? {} : { ' ': player.toggle }),
      ...(live ? (document.body.dataset.view === 'live' && !$('groups').contains(e.target) ? { ArrowUp: () => zap(-1), ArrowDown: () => zap(1) } : {}) : { ArrowLeft: acts['c-back'], ArrowRight: acts['c-forward'] }),
    } : {}),
  }[e.key];
  if (act) { e.preventDefault(); awake(); act(); }
});

/// Reopens where you left off, without starting anything by itself.
function resume() {
  const c = byId.get(store.get(LAST));
  if (!c || player.item || c.blocked) return;
  $('stage').hidden = false;
  blocked = c;
  drawAbout();
  drawControls();
  notice(T('Last time you were watching ', 'L\'ultima volta guardavi ') + c.name + '.', '', [[T('Resume', 'Riprendi'), () => play(c)]]);
  askNow([c]);
}

// The personal address carries the token after "#": it reaches no server, and disappears right away
// from the address bar and the history too.
(async () => {
  const given = /^#entra=([\w-]+)$/.exec(location.hash);
  if (given) {
    history.replaceState(null, '', location.pathname);
    try { await enter(given[1]); return; } catch (e) { say(e.message); }
  }
  try { me = JSON.parse(store.get(VIEWER)); } catch { /* log in again */ }
  if (me && me.token) { me.admin = me.admin || !!store.get(ADMIN); begin(); } else { me = null; showCode(); }
})();
