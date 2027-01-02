// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Interface for TVs: channels, viewing and remote control. It is provided both by the server
// (`/tv`, which embeds it with tools/embed_tv.dart) and by the webOS app. No requests to the
// outside (logos aside) and texts written only with `textContent`. Cautious JavaScript: a TV's
// engine stays that of its webOS (Chromium 108 for webOS 24, 87 for webOS 22).
'use strict';
// Every text in English and Italian: the page follows the browser's language.
window.T = (en, it) => (/^it\b/i.test(navigator.language || '') ? it : en);
// The fixed texts of the page, which is written in Italian.
if (T(true, false)) {
  const texts = {
    'Collega questa TV': 'Link this TV', 'Su un computer o un telefono apri': 'On a computer or a phone open',
    ', entra col token di amministrazione e scrivi questo codice in «Collega una TV».': ', sign in with the administration token and type this code in “Link a TV”.',
    'Gruppi': 'Groups', 'Canali': 'Channels', 'Info tecniche': 'Technical info', 'Indietro chiude': 'Back closes',
    'Timer finito: premi un tasto per tornare ai canali': 'Timer over: press a key to go back to the channels',
    'Che cosa cerchi?': 'What are you looking for?', 'Canali, programmi, film e serie': 'Channels, programmes, films and series',
    'Codice QR del link': 'QR code of the link',
  };
  const inEnglish = (t) => { const k = t.replace(/\s+/g, ' ').trim(); return texts[k] ? t.replace(/\S[^]*\S|\S/, () => texts[k]) : t; };
  document.documentElement.lang = 'en';
  const walk = (n) => {
    if (n.nodeType === 3) { const t = inEnglish(n.data); if (t !== n.data) n.data = t; return; }
    if (n.nodeName === 'SCRIPT' || n.nodeName === 'STYLE') return;
    if (n.getAttribute) for (const a of ['aria-label', 'placeholder', 'title', 'alt']) if (n.hasAttribute(a)) n.setAttribute(a, inEnglish(n.getAttribute(a)));
    for (const c of [...n.childNodes]) walk(c);
  };
  walk(document.documentElement);
}
// Present only in the standalone app (tv/webos/app/host.js): it gives the address of the internal
// service in place of the server's.
const host = window.palinsestraHost || null;
const at = (path) => (host ? host.base : '') + path;
const $ = (id) => document.getElementById(id);
// From the LG TV app, with a server at home: the page moves to this TV's own address
// (tv/webos/service/tunnel.js), from where it can use the official DRM module. Its memory goes along,
// so the TV does not have to be linked again; what the new address already knows is more recent.
const HOME = 'palinsestra-tv-server', NEAR = /^http:\/\/127\.0\.0\.1:\d+$/;
const moving = (() => {
  if (host) return false;
  const near = new URLSearchParams(location.search).get('near') || '', given = /^#moved=(.+)$/.exec(location.hash);
  if (NEAR.test(near) && near !== location.origin && /Web0S/i.test(navigator.userAgent)) {
    const all = { [HOME]: location.origin + location.pathname.replace(/\/tv$/, '') };
    try { for (const k of Object.keys(localStorage)) if (k.startsWith('palinsestra')) all[k] = all[k] || localStorage.getItem(k); } catch (e) { /* without it the TV is linked again */ }
    location.replace(near + '/tv#moved=' + encodeURIComponent(JSON.stringify(all)));
    return true;
  }
  if (given && NEAR.test(location.origin)) {
    try {
      const all = JSON.parse(decodeURIComponent(given[1])), same = localStorage.getItem(HOME) === all[HOME];
      for (const k of Object.keys(all)) if (k.startsWith('palinsestra') && (!same || localStorage.getItem(k) === null)) localStorage.setItem(k, all[k]);
    } catch (e) { /* the TV is linked again */ }
    history.replaceState(null, '', 'tv');
  }
  return false;
})();
/// Where the server really is: what the TV's own player opens, or another device, goes straight there.
const server = (() => { let s = null; if (!host && NEAR.test(location.origin)) try { s = localStorage.getItem(HOME); } catch (e) { /* no memory */ } return s ? s.replace(/\/$/, '') : location.origin + location.pathname.replace(/\/tv$/, ''); })();

/// The TV's official DRM module, which pages can use only from an address the browser trusts: the
/// app's own, `https` or this device's.
const canUnlock = window.isSecureContext && !!navigator.requestMediaKeySystemAccess && !!window.MediaSource;
const TOKEN = 'palinsestra-tv-token', LAST = 'palinsestra-tv-last';
const ALL = T('All channels', 'Tutti i canali'), GUIDE = T('▦ TV guide', '▦ Guida TV'), MANAGE = T('⚙ Manage', '⚙ Gestisci');

// The TV's storage: if it is off we go on without it.
const store = {
  get(k) { try { return localStorage.getItem(k); } catch (e) { return null; } },
  set(k, v) { try { if (v === null) localStorage.removeItem(k); else localStorage.setItem(k, v); } catch (e) { /* never mind */ } },
};

let token = host ? null : store.get(TOKEN);
let channels = [], playlists = [], groups = [], shown = [], numbered = false;
let group = 0, selected = 0, column = 'channels';
let home = null;         // group the channel being watched was chosen from: the list goes back there
let playing = null;      // chosen channel, even if it still has to start
let view = 'pair';       // pair, browse, watch, panel (extra.js), guide (guide.js)
let extra = null;        // favourites, catch-up, films and the rest: tv/ui/extra.js
let guide = null;        // the grid guide: tv/ui/guide.js
let info = null;         // technical information: tv/ui/info.js
let playback = null;     // audio, subtitles, sleep timer: tv/ui/playback.js
let parental = null;     // PIN and blocks: tv/ui/parental.js
let onService = null;    // the official players of YouTube and Twitch: tv/ui/official.js
let remote = null;       // the keys chosen by the viewer: tv/ui/keys.js
let saver = null;        // data saving: tv/ui/saver.js
let source = null;       // where the open video comes from: { url, relay, kind, via }
let previous = null;     // channel watched before this one (key 0)
const programmes = new Map();

function element(tag, className, text) {
  const e = document.createElement(tag);
  if (className) e.className = className;
  if (text !== undefined) write(e, text);
  return e;
}

/// Protected by DRM: full if it is certain, only outlined if it is found out on opening.
function drmMark(c) { const drm = drmOf(c); return drm ? element('span', 'drm ' + drm, drm === 'yes' ? 'DRM' : 'DRM?') : ''; }
/// Channels marked “perhaps protected” that turned out to play: no protected one gets here (see `playing`).
/// Kept, because the list with the marks may be older or come from elsewhere.
const FREE = 'palinsestra-unprotected';
const free = new Set((() => { try { return JSON.parse(store.get(FREE)) || []; } catch (e) { return []; } })());
function drmOf(c) { return c.drm === 'maybe' && free.has(c.id) ? undefined : c.drm; }
/// The mark of the channel is that of its first version.
const marked = (channel, stream) => [stream, channel.variants && channel.variants[0].id === stream.id ? channel : null].filter((c) => c && c.drm === 'maybe');
function turnsOutProtected(channel, stream) {
  const known = marked(channel, stream);
  if (!known.length) return;
  for (const c of known) c.drm = 'yes';
  drawBar();
  render();
}
function playsFreely(channel, stream) {
  const known = marked(channel, stream).filter((c) => !free.has(c.id));
  if (!known.length) return;
  for (const c of known) free.add(c.id);
  store.set(FREE, JSON.stringify([...free].slice(-2000)));
  drawBar();
  render();
}
/// Where it comes from: YouTube or Twitch, and the playlist if there are several.
function sourceOf(c) { const v = c.variants ? c.variants[versionOf(c)] : c; return { service: v.official ? v.official.service : '', from: v.from || c.from || '' }; }
function serviceMark(c) { const s = sourceOf(c).service; return s ? element('span', 'drm', s) : ''; }
function fromMark(c) { const s = sourceOf(c).from, e = s ? element('span', 'drm from', s) : ''; if (e) e.setAttribute('aria-label', T('from the playlist ', 'dalla playlist ') + s); return e; }
function pinMark(c) { const e = c.pin === undefined ? '' : element('span', 'drm pin', '⚿'); if (e) e.setAttribute('aria-label', c.pin ? T('blocked: the PIN is needed', 'bloccato: serve il PIN') : T('blocked, now open', 'bloccato, adesso aperto')); return e; }
function vpnMark(c) { const e = c && c.vpn ? element('span', 'drm vpn', 'VPN') : ''; if (e) e.setAttribute('aria-label', T('goes through the VPN ', 'passa dalla VPN ') + c.vpn); return e; }

/// Drawn symbols: some are missing from the TV's fonts, and an empty rectangle would come out
/// instead. In a 24 square; `true` = filled.
const ICONS = {
  '☰': ['M3 6h18M3 12h18M3 18h18'],
  '▦': ['M3 4h18v16H3zM3 9.5h18M3 14.75h18M9 4v16'],
  '⇄': ['M4 8h16M16 4l4 4-4 4M20 16H4M8 12l-4 4 4 4'],
  '●': ['M12 5a7 7 0 1 0 0 14a7 7 0 1 0 0-14z', true],
  '▶': ['M6 4l14 8-14 8z', true],
  'ⓘ': ['M12 3a9 9 0 1 0 0 18a9 9 0 1 0 0-18zM12 11v6M12 7v.5'],
  '∞': ['M10 13.5a4 4 0 0 0 6 .5l3-3a4 4 0 0 0-5.7-5.7l-1.5 1.5M14 10.5a4 4 0 0 0-6-.5l-3 3a4 4 0 0 0 5.7 5.7l1.5-1.5'],
  '★': ['M12 2.5l2.9 6.2 6.8.8-5 4.6 1.3 6.7-6-3.3-6 3.3 1.3-6.7-5-4.6 6.8-.8z', true],
  '☆': ['M12 2.5l2.9 6.2 6.8.8-5 4.6 1.3 6.7-6-3.3-6 3.3 1.3-6.7-5-4.6 6.8-.8z'],
  '⚙': ['M3 7h9M20 7h1M16 4a3 3 0 1 0 0 6a3 3 0 1 0 0-6zM3 17h1M12 17h9M8 14a3 3 0 1 0 0 6a3 3 0 1 0 0-6z'],
  '♪': ['M9 18V5l11-2v12M9 18a3 2.6 0 1 1-6 0a3 2.6 0 1 1 6 0zM20 15a3 2.6 0 1 1-6 0a3 2.6 0 1 1 6 0z'],
  '◷': ['M12 3a9 9 0 1 0 0 18a9 9 0 1 0 0-18zM12 7v5l3.5 2'],
  '⌨': ['M8 2.5h8v19H8zM12 6a1.5 1.5 0 1 0 0 3a1.5 1.5 0 1 0 0-3zM10.5 13h3M10.5 17h3'],
  '⇅': ['M8 20V4M4 8l4-4 4 4M16 4v16M12 16l4 4 4-4'],
  '✓': ['M4 12.5l5.5 5.5L20 6.5'],
  '⚿': ['M5.5 11h13v9.5h-13zM8.5 11V7.5a3.5 3.5 0 0 1 7 0V11M12 14.5v2.5'],
  '←': ['M21 12H4M10 5l-7 7 7 7'],
  '→': ['M3 12h17M14 5l7 7-7 7'],
  '↑': ['M12 21V4M5 10l7-7 7 7'],
  '↓': ['M12 3v17M5 14l7 7 7-7'],
  '▸': ['M8 5l9 7-9 7z', true],
  '▾': ['M5 8h14l-7 9z', true],
  '◪': ['M4 4h16v16H4zM8 12h8'],
  '⚠': ['M12 4l9.5 16h-19zM12 10v4.5M12 17v.5'],
  '＋': ['M12 4v16M4 12h16'],
  '－': ['M4 12h16'],
  '✎': ['M4 20l1-4.5L16.5 4l3.5 3.5L8.5 19zM14 6.5l3.5 3.5'],
};
const SVG = 'http://www.w3.org/2000/svg', SYMBOLS = new RegExp('([' + Object.keys(ICONS).join('') + '])');
function icon(symbol) {
  const [line, full] = ICONS[symbol], e = document.createElementNS(SVG, 'svg'), path = document.createElementNS(SVG, 'path');
  e.setAttribute('viewBox', '0 0 24 24');
  e.setAttribute('class', full ? 'icon full' : 'icon');
  e.setAttribute('aria-hidden', 'true');
  path.setAttribute('d', line);
  e.append(path);
  return e;
}

/// Puts [text] in [e], with the drawn symbols.
function write(e, text) {
  const parts = String(text).split(SYMBOLS);
  if (parts.length === 1) { if (e.children.length || e.textContent !== parts[0]) e.textContent = parts[0]; return; }
  e.replaceChildren(...parts.filter(Boolean).map((p) => (ICONS[p] ? icon(p) : p)));
}

const initials = (name) => name.split(/[^\p{L}\p{N}]+/u).filter(Boolean).map((w) => w[0]).join('').slice(0, 2).toUpperCase();
/// Logo of a channel: in the app the internal service downloads it.
const pictureOf = (c) => (!c.logo ? '' : host ? host.logo(c.logo) : c.logo);
/// Where else to look if it is gone; the app's service does it by itself.
const spareOf = (c) => (host || !c.logos ? [] : c.logos.slice());
/// True if [image] gets lost on the dark background: transparent background and a good part of the
/// drawing nearly black. A small copy is enough.
const sample = document.createElement('canvas').getContext('2d', { willReadFrequently: true });
sample.canvas.width = sample.canvas.height = 32;
function isDark(image) {
  try {
    sample.clearRect(0, 0, 32, 32);
    sample.drawImage(image, 0, 0, 32, 32);
    const { data } = sample.getImageData(0, 0, 32, 32);
    let clear = 0, dark = 0, light = 0, white = 0;
    for (let i = 0; i < data.length; i += 4) {
      const a = data[i + 3];
      if (a < 40) clear++;
      else if (a > 127) { const y = data[i] * .3 + data[i + 1] * .59 + data[i + 2] * .11; if (y < 75) dark++; else light++; if (y > 200) white++; }
    }
    // On a light one it would be the white lettering that vanishes.
    return clear > 60 && dark > (dark + light) * .3 && white < dark * .5;
  } catch (e) { return false; } // image from another site: it cannot be read
}

/// The initials, and the logo in their place when it arrives.
function logoOf(c) {
  const e = element('span', 'logo', initials(c.name)), src = pictureOf(c);
  if (src) {
    const image = new Image();
    image.alt = '';
    if (host) image.crossOrigin = 'anonymous';
    image.onload = () => { e.classList.toggle('light', isDark(image)); e.replaceChildren(image); };
    const others = spareOf(c);
    image.onerror = () => { if (others.length) image.src = others.shift(); };
    image.src = src;
  }
  return e;
}

let messageTimer, standing = '', told = '';   // the message that stays, and the last one of the lists
function say(text, bad, stay) {
  clearTimeout(messageTimer);
  standing = (stay && text) || '';
  write($('message'), text || '');
  $('message').className = bad ? 'bad' : '';
  $('message').hidden = !text;
  if (text && !stay) messageTimer = setTimeout(() => say(''), 5000);
}

/// What the lists have to say, once. They are read again every few minutes, while someone is watching:
/// what the channel is saying (the notice of an official player, that it does not start, the pause)
/// stays, or the screen would be black without a reason.
function sayOfLists(text, bad, stay) {
  if (standing && standing !== told) return;
  if (standing && !text) say('');
  if (text && (stay || text !== told)) say(text, bad, stay);
  told = text;
}

const wait = (ms) => new Promise((done) => setTimeout(done, ms));

/// The way to the server through this TV (service/tunnel.js) closes when nobody uses it for a while, as
/// with the app hidden, or if webOS closes the service: it is asked for again. True if it is there.
const reach = () => new Promise((done) => {
  if (host || !NEAR.test(location.origin) || !window.PalmServiceBridge) { done(false); return; }
  const way = new PalmServiceBridge();
  setTimeout(() => done(false), 5000);
  way.onservicecallback = (text) => { let answer = {}; try { answer = JSON.parse(text); } catch (e) { /* below */ } done(answer.address === location.origin); };
  way.call('luna://org.palinsestra.tv.service/tunnel', JSON.stringify({ server }));
});

async function get(path) {
  const ask = () => fetch(at('tv/' + path), { headers: { Authorization: 'Bearer ' + token } });
  let r;
  if (host) {
    // webOS may have closed the internal service: it is restarted and asked again.
    r = await ask().catch(() => null);
    if (!r || r.status === 401) { await host.start(); token = host.token; r = await ask(); }
  } else {
    r = await ask().catch(async (e) => { if (!await reach()) throw e; return ask(); });
    // The temporary token of an unlock is gone: back to the TV's own.
    if (r.status === 401 && parental.drop()) r = await ask();
    if (r.status === 401) { token = null; store.set(TOKEN, null); stop(); pair(); throw new Error('unpaired'); }
  }
  if (r.status === 423) throw refusal(((await r.json().catch(() => ({}))).message || '') + '.');
  if (!r.ok) throw new Error('http ' + r.status);
  return r.json();
}

// ----------------------------------------------------------------- linking

let pairingNow = false;
async function pair() {
  if (pairingNow) return;
  pairingNow = true;
  show('pair');
  $('pair-url').textContent = server + '/admin';
  while (!token) {
    try {
      const r = await fetch('tv/pair', { method: 'POST' });
      if (!r.ok) throw new Error('http ' + r.status);
      const request = await r.json();
      $('pair-code').textContent = request.code;
      say('');
      for (;;) {
        await wait(2000);
        const answer = await fetch('tv/pair/' + request.key);
        if (answer.status === 404) break; // expired: another one is requested
        if (!answer.ok) throw new Error('http ' + answer.status);
        const got = await answer.json();
        token = got.token;
        if (token && extra) extra.paired(got.control);
        if (token) break;
      }
    } catch (e) {
      $('pair-code').textContent = '';
      say(T('The server does not answer. Trying again…', 'Il server non risponde. Riprovo…'), true, true);
      await wait(5000);
    }
  }
  pairingNow = false;
  store.set(TOKEN, token);
  start();
}

// ---------------------------------------------------------------- channels

let retryTimer, unloaded = 0;   // rounds in a row with a list that did not load
/// `have`: the channels shown, in the rounds that only wait for a list: if there are no others nothing is drawn again.
async function start(have) {
  clearTimeout(retryTimer);
  try {
    if (host) { await host.start(); token = host.token; }
    const data = await get('channels?' + (canUnlock && !host ? 'drm=1' : '') + (Number.isInteger(have) ? '&have=' + have : ''));
    if (data.same) { retryTimer = setTimeout(start, 3000, have); return; }
    numbered = data.numbered;
    parental.update(data.parental, host || (data.features && data.features.parental && store.get(CONTROL)));
    if (extra) extra.ready(data.features);
    setChannels(data.channels, data.playlists);
    awaitGuide();
    if (view === 'pair') show('browse');
    onService.resume();
    // Only from the app: the lists that did not load.
    const problem = (data.errors || []).join(' ');
    // Those whose site says nothing yet: with the others one can watch, and they join them by themselves.
    const waiting = data.waiting || [];
    // In "Manage" the rows of the lists already say so.
    if (view === 'panel') { /* nothing */ } else if (problem) sayOfLists(problem, true, !channels.length);
    else if (waiting.length) sayOfLists(T('Still waiting for “', 'Aspetto ancora «') + waiting.join(T('”, “', '», «')) + T('”…', '»…'), false, !channels.length);
    else if (!channels.length && host) sayOfLists(T('No channels to show: open “Manage” to add a list or choose the groups.', 'Nessun canale da mostrare: apri «Gestisci» per aggiungere una lista o scegliere i gruppi.'), false, true);
    else if (!channels.length) sayOfLists(data.skipped ? T('The channels of these playlists cannot be watched on the TV.', 'I canali di queste playlist non si possono vedere sulla TV.') : T('No channels: add a playlist from the server\'s page.', 'Nessun canale: aggiungi una playlist dalla pagina del server.'), false, true);
    else sayOfLists('');
    // With a list that did not load, sooner: perhaps the network was not ready yet.
    unloaded = waiting.length ? unloaded : problem ? unloaded + 1 : 0;
    if (waiting.length) retryTimer = setTimeout(start, 3000, data.made);
    else retryTimer = setTimeout(start, channels.length ? Math.min(600000, problem ? 30000 * Math.pow(2, unloaded) : Infinity) : 10000);
  } catch (e) {
    if (!token && !host) return;
    // 503: the server is starting. Whoever is watching must not be disturbed. "Manage" is needed
    // even if the lists do not arrive.
    if (host && !groups.length) setChannels([]);
    if (!channels.length) { if (host && view === 'pair') show('browse'); if (view !== 'panel') sayOfLists(host ? T('Loading the lists…', 'Carico le liste…') : T('Waiting for the server…', 'Aspetto il server…'), false, true); }
    retryTimer = setTimeout(start, host ? 1000 : 5000);
  }
}

/// A playlist's "All", already in order: positions in [all], with the versions from all the groups
/// for a channel that is in more than one.
const listOfAll = (p, all) => p.channels.map((x) => (typeof x === 'number' ? all[x] : Object.assign({}, all[x.at], { variants: x.variants })));

/// A channel on YouTube or Twitch that is also in another group or list as an open stream: that one
/// becomes its first version. Not if it takes the PIN there: it must not open from here.
function withTwins(all) {
  const byId = new Map(all.map((c) => [c.id, c]));
  const own = (c) => c.variants || [{ id: c.id, name: c.name, from: c.from, kind: c.kind, official: c.official, drm: c.drm, geo: c.geo, safe: true }];
  const found = all.filter((c) => c.twin).map((c) => [c, byId.get(c.twin)]).filter(([, t]) => t && t.pin === undefined);
  // Once only: the same channels may be set again.
  for (const [c, t] of found) { c.variants = own(t).filter((v) => v.safe && !v.official).concat(own(c)); delete c.twin; }
}

function setChannels(all, each) {
  withTwins(all);
  playlists = each || [];
  const oldGroup = groups[group] ? entryKey(groups[group]) : null;
  const oldId = shown[selected] ? shown[selected].id : store.get(LAST);
  channels = all;
  // With the digital terrestrial numbers "All channels" begins from those.
  const lcn = all.filter((c) => c.lcn).sort((a, b) => a.number - b.number);
  const byName = new Map();
  for (const c of all) {
    c.groupName = c.group.join(' › ') || T('No group', 'Senza gruppo');
    if (!byName.has(c.groupName)) byName.set(c.groupName, []);
    byName.get(c.groupName).push(c);
  }
  // The playlist's groups have a key of their own: one may be called "All".
  groups = [...byName].map(([name, list]) => ({ key: 'g:' + name, name, list }));
  const lists = playlists.filter((p) => p.channels.length), one = lists.length === 1 ? lists[0] : null;
  if (!one) groups.unshift(...lists.map((p) => ({ key: 'all:' + p.id, name: T('All · ', 'Tutti · ') + p.name, list: listOfAll(p, all), order: p.order })));
  // With a single playlist "All channels" is already its "All".
  groups.unshift({ key: ALL, name: ALL, list: one ? listOfAll(one, all) : (lcn.length ? lcn.concat(all.filter((c) => !c.lcn)) : all).filter((c) => !c.again), order: one ? one.order : null });
  if (extra) groups = extra.groups(all).concat(groups);
  groups = parental.groups().concat(groups);
  if (window.palinsestraManage) groups.unshift({ name: MANAGE, list: [], open: palinsestraManage.open });
  if (guide && all.length) groups.unshift({ name: GUIDE, list: [], open: openGuideOfAll });
  const joined = playing && groups.reduce((found, g) => found || (entryKey(g) === oldGroup && g.list.find((c) => c.id === playing.id)), null);
  if (playing) {
    const { kind } = playing;
    playing = joined || all.find((c) => c.id === playing.id) || playing;
    // What was understood from the stream, when the address does not say it.
    if (!playing.kind) playing.kind = kind;
  }
  const same = groups.findIndex((g) => entryKey(g) === oldGroup);
  openGroup(same < 0 ? groups.findIndex((g) => g.key === ALL) : same, oldId);
}

/// Goes back to the group and the channel being watched, after a look around the others.
function returnToPlaying() {
  if (!playing || playing.item) return;
  const has = (g) => g.list.some((c) => c.id === playing.id);
  if (!groups[group] || entryKey(groups[group]) !== home || !has(groups[group])) {
    let i = groups.findIndex((g) => entryKey(g) === home && has(g));
    if (i < 0) i = groups.findIndex((g) => g.key === ALL && has(g));
    if (i < 0) i = groups.findIndex(has);
    if (i < 0) return;
    group = i;
    shown = groups[i].list;
    home = entryKey(groups[i]);
  }
  selected = shown.findIndex((c) => c.id === playing.id);
}

/// From the entry at the top of the groups: the guide of all the channels.
function openGuideOfAll() {
  openGroup(groups.findIndex((g) => g.key === ALL), playing ? playing.id : store.get(LAST));
  column = 'channels';
  guide.open();
}

/// Which entry of the group list this is, even with two equal names.
const entryKey = (g) => g.key || g.name;
/// A group of the playlists, not "All channels" nor a page.
const isGroup = (g) => !!g && !!g.key && g.key.startsWith('g:') && g.list.length > 0;

function openGroup(index, id) {
  group = index;
  shown = groups[index].list;
  selected = Math.max(0, shown.findIndex((c) => c.id === id));
  render();
}

// Only the visible rows are drawn: lists can have tens of thousands of channels. Rows already on
// screen are reused (logos included).
function drawList(box, count, index, make) {
  const height = parseFloat(getComputedStyle(document.documentElement).fontSize) * 6.2;
  const rows = Math.max(1, Math.floor(box.clientHeight / height));
  const first = Math.max(0, Math.min(index - Math.floor(rows / 2), count - rows));
  const old = new Map([...box.children].map((e) => [e.dataset.key, e]));
  const list = [];
  for (let i = first; i < Math.min(count, first + rows); i++) {
    const e = make(i, old);
    e.setAttribute('role', 'option');
    e.setAttribute('aria-selected', i === index);
    e.setAttribute('aria-posinset', i + 1);
    e.setAttribute('aria-setsize', count);
    e.classList.toggle('selected', i === index);
    e.id = box.id + '-' + i;
    e.dataset.index = i;
    list.push(e);
  }
  box.replaceChildren(...list);
  if (count) box.setAttribute('aria-activedescendant', box.id + '-' + index);
  else box.removeAttribute('aria-activedescendant');
  return [first, first + list.length];
}

let skimming = false, skimTimer;   // groups scrolled fast: their channels are drawn on stopping
function render() {
  if (view !== 'browse' || !groups.length) return;
  const over = !!playing;
  $('browse').classList.toggle('over', over);
  $('groups').classList.toggle('active', column === 'groups');
  $('channels').classList.toggle('active', column === 'channels');
  drawList($('groups'), groups.length, group, (i, old) => {
    const g = groups[i];
    const e = element('div', 'row');
    e.dataset.key = entryKey(g);
    e.classList.toggle('playing', over && entryKey(g) === home);
    e.append(element('span', 'name', g.name), isGroup(g) && g.list.every((c) => c.vpn && c.vpn === g.list[0].vpn) ? vpnMark(g.list[0]) : '', element('span', 'count', g.open ? '' : g.list.length));
    return e;
  });
  const [from, to] = drawList($('channels'), skimming ? 0 : shown.length, selected, (i, old) => {
    const c = shown[i];
    const key = [c.id, logosAt, c.pin, c.vpn, drmOf(c), over, ...Object.values(sourceOf(c))].join('|');
    let e = old.get(key);
    if (!e) {
      e = element('div', 'row');
      e.dataset.key = key;
      const text = element('div', 'text');
      const name = element('div', 'name');
      const marks = [pinMark(c), drmMark(c), vpnMark(c), serviceMark(c)], below = element('div', 'below');
      name.append(element('span', '', c.name));
      below.append(element('div', 'now'));
      // Beside the video there is little room: the name has the line to itself, because what tells
      // two regional channels apart is at its end. The playlist is in the box of the chosen one.
      if (over) below.append(...marks); else name.append(...marks, fromMark(c));
      text.append(name, below);
      const progress = element('div', 'progress');
      progress.append(element('span'));
      e.append(element('span', 'number'), logoOf(c), text, progress);
    }
    const p = programmes.get(c.id);
    const now = p && p.now;
    e.querySelector('.number').textContent = numberOf(c);
    e.querySelector('.now').textContent = [now && now.title, c.geo && T('blocked by country', 'bloccato per Paese'), c.variants && c.variants.length + T(' versions', ' versioni')].filter(Boolean).join(' · ');
    e.querySelector('.progress').style.visibility = now ? '' : 'hidden';
    e.querySelector('.progress span').style.width = percent(now);
    e.classList.toggle('playing', !!playing && playing.id === c.id);
    return e;
  });
  drawAbout(over && !skimming ? shown[selected] : null);
  write($('hints'), over ? (column === 'groups'
    ? T('↑ ↓ group · OK or → channels · Back to the video', '↑ ↓ gruppo · OK o → canali · Indietro al video')
    : T('OK watch · ← groups · → options · digits go to the channel · Back to the video', 'OK guarda · ← gruppi · → opzioni · numeri vai al canale · Indietro al video')) : column === 'groups'
    ? (groups[group].order && groups[group].order !== 'lcn' ? T('TV order (LCN): ', 'Ordine della TV (LCN): ') + (host ? T('“Manage”, the playlist, then the country', '«Gestisci», la playlist, poi il Paese') : T('choose the country from the server\'s page', 'scegli il Paese dalla pagina del server')) + ' · ' : '')
      + T('↑ ↓ group · OK or → channels · ', '↑ ↓ gruppo · OK o → canali · ') + (extra && extra.vpnHere() && isGroup(groups[group]) ? T('yellow its VPN · ', 'giallo la sua VPN · ') : '') + T('Back ', 'Indietro ') + (playing ? T('returns to the video', 'torna al video') : T('leaves', 'esce'))
    : T('OK watch · ← groups · digits go to the channel · → ', 'OK guarda · ← gruppi · numeri vai al canale · → ') + (host ? T('what is on, favourites, link · yellow favourite · green TV guide', 'che cosa c\'è, preferiti, link · giallo preferito · verde guida TV') : T('what is on, record, favourites, link · green TV guide', 'che cosa c\'è, registra, preferiti, link · verde guida TV')) + T(' · Back ', ' · Indietro ') + (playing ? T('returns to the video', 'torna al video') : T('leaves', 'esce')));
  $(column).focus();
  askProgrammes(shown.slice(from, to));
}

/// Beside the list, while watching: what the highlighted channel is showing.
function drawAbout(c) {
  $('about').hidden = !c;
  if (!c) return;
  const p = programmes.get(c.id) || {}, now = p.now;
  $('about-name').textContent = c.name;
  const from = sourceOf(c).from;
  $('about-from').textContent = from ? T('From the playlist ', 'Dalla playlist ') + from : '';
  $('about-now').textContent = now ? hour(now.start) + '–' + hour(now.stop) + '  ' + now.title : T('No guide', 'Nessuna guida');
  $('about-progress').parentNode.hidden = !now;
  $('about-progress').style.width = percent(now);
  $('about-next').textContent = p.next ? T('Next, at ', 'Dopo, alle ') + hour(p.next.start) + ': ' + p.next.title : '';
}

function percent(p) {
  if (!p) return '0';
  const from = Date.parse(p.start), to = Date.parse(p.stop);
  return Math.max(0, Math.min(100, (Date.now() - from) / (to - from) * 100)) + '%';
}

const hour = (iso) => new Date(iso).toLocaleTimeString(T('en-GB', 'it-IT'), { hour: '2-digit', minute: '2-digit' });

let askTimer;
function askProgrammes(list) {
  clearTimeout(askTimer);
  const now = Date.now();
  const missing = list.filter((c) => { const p = programmes.get(c.id); return !p || p.until <= now; }).slice(0, 50);
  if (!missing.length) return;
  askTimer = setTimeout(async () => {
    try {
      const found = await get('now?ids=' + missing.map((c) => c.id).join(','));
      for (const c of missing) {
        const p = found[c.id] || {};
        // Until the end of the programme, but it is checked again every five minutes.
        const end = p.now ? Date.parse(p.now.stop) : Infinity;
        programmes.set(c.id, { now: p.now, next: p.next, until: Math.min(Math.max(end, Date.now() + 10000), Date.now() + 300000) });
      }
      render();
      drawBar();
    } catch (e) { /* without a guide you can watch just the same */ }
  }, 250);
}

/// As soon as the lists open the guide may still be on its way: as long as it is, what is missing
/// on screen is asked for again.
/// Which logos those on screen are: the rest of the page rebuilds its rows when this changes.
let waitTimer, logosAt;
async function awaitGuide() {
  clearTimeout(waitTimer);
  let loading, logos;
  try { ({ loading, logos } = await get('guide-state')); } catch (e) { return; }
  // Others have been found: the channels are read again, without waiting for the next round.
  if (logos !== logosAt) { const first = logosAt === undefined; logosAt = logos; if (!first) { start(); return; } }
  for (const [id, p] of programmes) if (!p.now && !p.next) programmes.delete(id);
  if (view === 'browse') render();
  else if (playing && !playing.item) askProgrammes([playing]);
  if (loading) waitTimer = setTimeout(awaitGuide, 3000);
}

// ------------------------------------------------------------------ viewing

let tried = new Set();   // variants that went down since this channel has been watched
let attempt = 0;         // changes at every opening: old responses are ignored
/// What the service found out about a channel that does not start.
let note = '';
let engine = null, zapTimer, startTimer, againTimer, failures = 0, paused = false;
/// When the picture of a channel that was playing went away (0 = it never came): a router that
/// restarts takes longer than the attempts close together.
let lost = 0;
const PATIENCE = 30 * 60000;

function close() {
  official = null;
  attempt++;
  onService.close();
  source = null;
  endProbes();
  clearTimeout(startTimer);
  clearTimeout(againTimer);
  if (engine) { try { engine.destroy(); } catch (e) { /* already closed */ } engine = null; }
  const video = $('stage').querySelector('video');
  if (video) {
    if (playing && playing.item) extra.progress(playing, video, true);
    // Without this some TVs keep the connection open.
    video.pause();
    video.removeAttribute('src');
    video.replaceChildren();
    video.load();
    video.remove();
  }
}

function stop() {
  clearTimeout(zapTimer);
  close();
  playing = null;
  paused = false;
  hideBar();
}

/// The same channel can have several variants (SD, HD, backup, other lists): the one chosen last
/// time opens, or the first.
const VARIANTS = 'palinsestra-variants';
let detour = null;       // variant taken automatically because the other did not work
function chosen() { try { return JSON.parse(store.get(VARIANTS)) || {}; } catch (e) { return {}; } }
function versionOf(channel) {
  const all = channel.variants;
  if (!all) return 0;
  const at = all.findIndex((v) => v.id === (detour || chosen()[channel.id]));
  // Never in place of a version chosen by hand.
  return at >= 0 ? at : saver.limit() === null || channel.chosen ? 0 : saver.lightest(all, saver.limit());
}

function setVersion(channel, id) {
  const kept = Object.entries(chosen()).filter(([other]) => other !== channel.id).slice(-199);
  store.set(VARIANTS, JSON.stringify(Object.fromEntries(kept.concat([[channel.id, id]]))));
}
function nextVersion(channel) {
  const all = channel.variants;
  setVersion(channel, all[(versionOf(channel) + 1) % all.length].id);
  play(channel);
}

/// Switches to a channel. The video starts a moment later: whoever scrolls fast does not open a
/// connection for every skipped channel.
function play(channel) {
  if (parental.stops(channel, () => play(channels.find((c) => c.id === channel.id) || channel))) return;
  if (playing && !playing.item && playing.id !== channel.id) previous = playing;
  stop();
  playing = channel;
  detour = null;
  tried = new Set();
  failures = 0;
  lost = 0;
  note = '';
  if (!channel.item) store.set(LAST, channel.id);
  say('');
  if (groups[group] && shown.some((c) => c.id === channel.id)) home = entryKey(groups[group]);
  returnToPlaying();
  show('watch');
  showBar();
  zapTimer = setTimeout(() => open(channel), 350);
}

/// Ways to open a channel, best first: the TV's player knows more formats (MPEG-2, Dolby);
/// mpegts.js is the backup for continuous streams. [where] has the address for the player (`url`)
/// and the one that goes through here (`relay`), the only one a page can read: with the server they
/// are the same.
function ways(channel, where) {
  const native = (type, url) => (video) => {
    if (!type) { video.src = url; return; }
    const source = element('source');
    source.type = type;
    source.src = url;
    source.onerror = () => video.dispatchEvent(new Event('error'));
    video.append(source);
  };
  const HLS = 'application/vnd.apple.mpegurl', TS = 'video/mp2t';
  const both = (type) => (where.url === where.relay ? [native(type, where.url)] : [native(type, where.url), native(type, where.relay)]);
  const continuous = (video, alive) => withMpegts(video, where.relay, alive);
  if (channel.kind === 'file') return channel.item ? both('').concat(both(TS)) : both('');
  // Protected channels too: the TV's own player has no way to ask for a licence.
  if (channel.kind === 'dash' || where.drm) return [(video, alive) => withShaka(video, where, channel.kind, alive)];
  if (channel.kind === 'hls') return both(HLS);
  if (channel.kind === 'ts') return [native(TS, where.url), continuous];
  if (channel.kind === 'flv') return [continuous];
  if (channel.kind === 'smooth') return [native('application/vnd.ms-sstr+xml', where.url)];
  return [native('', where.url), native(HLS, where.url), continuous];
}

/// Where the video is. In the app the internal service says so.
async function locate(channel, alive) {
  if (channel.item) {
    const found = channel.where(Math.floor(channel.at));
    channel.skip = found.skip || 0;
    if (found.ask) {
      let got;
      try { got = await host.ask('GET', found.ask + (failures ? '&failed=1' : '')); } catch (e) { if (e.status) note = e.message + '.'; if (e.status === 423) throw refusal(note); throw e; }
      if (got.note) note = got.note;
      if (got.refused) throw refusal(got.refused);
      channel.via = got.vpn;
      channel.kind = got.kind;
      return { url: got.url, relay: at(got.relay), fetch: got.fetch && at(got.fetch), license: got.license && at(got.license), drm: got.drm };
    }
    if (!channel.kind) await sniff(channel, alive, found.url);
    return { url: found.url, relay: found.url };
  }
  if (host) {
    const found = await get('source?id=' + encodeURIComponent(channel.id) + (failures ? '&failed=1' : ''));
    if (found.note) note = found.note;
    // WorldLiveTV: only by asking its site does one find out that it is on YouTube, or protected.
    if (found.official) throw Object.assign(new Error('official'), { official: found.official });
    if (found.refused) { note = found.refused; throw Object.assign(new Error('refused'), { refused: true }); }
    channel.via = found.vpn;
    channel.kind = found.kind;
    return { url: found.url, relay: at(found.relay), all: found.all && at(found.all), fetch: found.fetch && at(found.fetch), license: found.license && at(found.license), drm: found.drm };
  }
  // Without a go-between the DRM module would have nobody to ask for the licence.
  if (channel.locked || (channel.drm === 'yes' && canUnlock)) return locked(channel);
  if (!channel.kind) await sniff(channel, alive);
  if (channel.locked) return locked(channel);
  const url = 'stream/' + encodeURIComponent(channel.id) + '?token=' + encodeURIComponent(token);
  // The server leaves in the playlist only the qualities allowed.
  const max = channel.kind === 'hls' ? saver.limit() : null, light = max === null ? url : url + '&max=' + max;
  return { url: !host && NEAR.test(location.origin) ? server + '/' + light : light, relay: light, all: url };
}

/// A protected channel through the server: it passes the pieces and the licence, as the app's service does.
async function locked(channel) {
  channel.locked = true;
  if (!canUnlock) throw refusal(T('It is protected (DRM): it opens in the Palinsestra app for LG TVs, from version 0.9.1, not in this browser.', 'È protetto (DRM): si apre nell\'app Palinsestra per TV LG, dalla versione 0.9.1, non in questo browser.'));
  const r = await fetch('tv/protected/' + encodeURIComponent(channel.id), { headers: { Authorization: 'Bearer ' + token } }), found = await r.json().catch(() => ({}));
  // An older server does not know how to do it.
  if (r.status === 404) throw refusal(T('It is protected (DRM): update the Palinsestra server to watch it here.', 'È protetto (DRM): per vederlo qui aggiorna il server Palinsestra.'));
  if (!r.ok) { if (found.protected) throw refusal(found.message + '.'); note = found.message ? found.message + '.' : ''; throw new Error('http ' + r.status); }
  channel.kind = found.kind;
  return Object.assign(found, { relay: found.fetch });
}

/// Format of a channel the address does not tell: the server says so by opening it. The trial
/// request stays open until the video starts: this way the server reuses the same connection, and
/// whoever allows only one does not refuse.
async function sniff(channel, alive, url) {
  const probe = new AbortController();
  probes.push(probe);
  const r = await fetch(url || 'stream/' + encodeURIComponent(channel.id), { headers: { Authorization: 'Bearer ' + token }, signal: probe.signal });
  if (!alive()) return;
  if (!r.ok) {
    // WorldLiveTV: only by opening it does the server find out that it is on YouTube or Twitch.
    const answer = await r.json().catch(() => ({}));
    if (r.status === 423) throw refusal(answer.message + '.');
    if (answer.protected && !channel.item) { channel.locked = true; endProbes(); return; }
    const e = new Error('http ' + r.status);
    e.official = answer.official;
    throw e;
  }
  const type = (r.headers.get('content-type') || '').toLowerCase();
  if (type.indexOf('mpegurl') >= 0) channel.kind = 'hls';
  else if (type.indexOf('dash+xml') >= 0) channel.kind = 'dash';
  else if (channel.item) channel.kind = type.indexOf('mp2t') >= 0 ? 'ts' : 'file';
  else if (r.headers.get('content-length')) channel.kind = 'file';
  else channel.kind = type.indexOf('mp2t') >= 0 ? 'ts' : 'other';
  if (channel.kind === 'file' || channel.item) endProbes();
}

let probes = [];
function endProbes() {
  for (const p of probes) p.abort();
  probes = [];
}

const libraries = {};
function library(name) {
  return libraries[name] = libraries[name] || new Promise((done, failed) => {
    const s = element('script');
    s.src = 'tv/' + name;
    s.onload = done;
    s.onerror = () => { delete libraries[name]; failed(new Error(name)); };
    document.head.append(s);
  });
}

/// DASH and protected channels, read by the page. Decryption belongs only to the TV's official DRM
/// module (EME). With `where.fetch` every piece is asked for there, with the source's headers, and
/// the licence at `where.license`; otherwise the stream is already rewritten by the server.
let closing = Promise.resolve();   // the DRM module allows one channel at a time on some TVs
async function withShaka(video, where, kind, alive) {
  await library('shaka.js');
  await closing;
  if (!alive()) return;
  shaka.polyfill.installAll();
  if (!shaka.Player.isBrowserSupported()) throw new Error('mse');
  if (where.drm && !(navigator.requestMediaKeySystemAccess && window.isSecureContext)) throw refusal(T('It is protected (DRM), and here the DRM module of the TV is not available.', 'È protetto (DRM), e qui il modulo DRM della TV non è disponibile.'));
  const mine = new shaka.Player();
  // The DRM module must be let go before the next channel, but a close that never ends must not block it.
  engine = {
    getVariantTracks: () => mine.getVariantTracks(), getVideoTracks: () => mine.getVideoTracks(),
    tracks: () => ({ audio: mine.getAudioTracks(), text: mine.getTextTracks(), selectAudio: (t) => mine.selectAudioTrack(t), selectText: (t) => mine.selectTextTrack(t) }),
    destroy: () => { closing = Promise.race([mine.destroy().catch(() => {}), new Promise((done) => setTimeout(done, 3000))]); },
  };
  // What it says stays as the reason if it does not start; a refusal is not worth trying again.
  const read = (e) => { const found = shakaReason(e, !!where.drm); if (found.text) note = found.text; return found.final; };
  mine.addEventListener('error', (e) => {
    if (e.detail.severity !== shaka.util.Error.Severity.CRITICAL) return;
    setTimeout(() => { if (alive()) video.dispatchEvent(Object.assign(new Event('error'), { final: read(e.detail) })); });
  });
  mine.configure({ preferredAudio: [{ language: T('en', 'it') }] });
  // None within the limit: Shaka takes the lightest, which is also how 0 is asked for.
  if (saver.limit() !== null) mine.configure({ abr: { restrictions: { maxHeight: saver.limit() || 1 } } });
  if (where.drm) {
    const d = where.drm, each = (names, value) => Object.fromEntries(names.map((n) => [n, value(n)]));
    mine.configure({ drm: {
      // The real addresses stay with the service: the page only says which system is asking.
      servers: each(d.servers, () => 'https://licenza.invalid/'), clearKeys: d.keys, preferredKeySystems: d.systems,
      advanced: each(Object.keys(d.certificates), (n) => ({ serverCertificate: Uint8Array.from(atob(d.certificates[n]), (c) => c.charCodeAt(0)) })),
    } });
  }
  if (where.fetch) throughHere(mine.getNetworkingEngine(), where);
  await mine.attach(video);
  if (!alive()) return;
  const type = kind === 'hls' ? 'application/x-mpegurl' : 'application/dash+xml';
  try { await mine.load(where.fetch ? where.url : new URL(where.relay, location.href).href, null, type); } catch (e) {
    if (e && e.code === shaka.util.Error.Code.LOAD_INTERRUPTED) return;
    // Only its manifest says it is protected: once more, in the other way.
    if (!host && !where.fetch && !where.again && isProtected(e)) { engine.destroy(); engine = null; const found = await locked(playing.variants ? playing.variants[versionOf(playing)] : playing); if (alive()) { source = Object.assign({}, source, found); await withShaka(video, Object.assign(found, { again: true }), found.kind, alive); } return; }
    if (read(e)) throw refusal(note);
    throw e;
  }
}
const isProtected = (e) => { try { return JSON.parse(e.data[2]).protected === true; } catch (x) { return false; } };
const refusal = (text) => { note = text; return Object.assign(new Error('refused'), { refused: true }); };

/// Every request of the page's player goes through the service, and the addresses stay the real ones.
function throughHere(net, where) {
  const { LICENSE, MANIFEST } = shaka.net.NetworkingEngine.RequestType, here = (path) => new URL(path, location.href).href;
  // What is already ours is a second attempt at the same request; `data:` are the published keys.
  const ours = [where.fetch, where.license].filter(Boolean).map(here), real = (u) => /^https?:/i.test(u) && !ours.some((o) => u.startsWith(o));
  const base64 = (data) => { let s = ''; for (const b of data ? shaka.util.BufferUtils.toUint8(data) : []) s += String.fromCharCode(b); return btoa(s); };
  net.registerRequestFilter((type, request) => {
    if (type === LICENSE) {
      if (!real(request.uris[0])) return;
      const about = request.drmInfo || {};
      const body = JSON.stringify({ system: about.keySystem || '', url: request.uris[0], challenge: base64(request.body), init: base64(request.initData), session: request.sessionId || '', kid: about.keyIds ? [...about.keyIds][0] || '' : '', headers: request.headers });
      request.uris = [here(where.license)];
      request.method = 'POST';
      request.headers = { 'Content-Type': 'application/json' };
      request.body = new TextEncoder().encode(body);
      return;
    }
    request.uris = request.uris.map((u) => (real(u) ? here(where.fetch + '&t=' + (type === MANIFEST ? 'manifest' : 'media') + '&u=' + encodeURIComponent(u)) : u));
  });
  net.registerResponseFilter((type, response) => { const from = response.headers['x-final-url']; if (from) response.uri = decodeURIComponent(from); });
}

/// Why the page's player stopped: `{ text, final }`. Never addresses: they may contain credentials.
function shakaReason(e, locked) {
  const code = (e && e.code) || 0, inner = code === 6007 ? e.data && e.data[0] : e, status = inner && inner.code === 1001 ? inner.data[1] : 0;
  let said = {};
  try { said = JSON.parse(inner.data[2]) || {}; } catch (x) { /* not from the service */ }
  if (said.refused) return { text: said.refused, final: true };
  const denied = status === 401 || status === 403, http = status ? ' (HTTP ' + status + ')' : '', number = T(' (code ', ' (codice ') + code + ').';
  if (code === 6007) return denied ? { text: T('Licence denied: the service says you do not have access to this channel', 'Licenza negata: il servizio dice che non hai accesso a questo canale') + http + '.', final: true } : { text: T('The licence server does not answer', 'Il server delle licenze non risponde') + http + '.' };
  if (code === 6000 || code === 6001) return { text: T('This TV does not have the DRM module the channel asks for, or not at the level it wants.', 'Questa TV non ha il modulo DRM che il canale chiede, o non al livello che vuole.'), final: true };
  if (code === 6012) return { text: T('The licence address for the DRM used by this channel is missing.', 'Manca l\'indirizzo della licenza per il DRM usato da questo canale.'), final: true };
  if (code === 6014) return { text: T('The licence of this channel has expired.', 'La licenza di questo canale è scaduta.') };
  if (code === 4012) return { text: T('The TV does not allow this quality with the protection of the channel.', 'La TV non permette questa qualità con la protezione del canale.'), final: true };
  if (code === 4032) return { text: T('The video or audio format of this channel is not among those the TV reads.', 'Il formato video o audio di questo canale non è fra quelli che la TV legge.'), final: true };
  if (code >= 6000 && code < 7000) return { text: T('The TV\'s DRM module did not open the channel', 'Il modulo DRM della TV non ha aperto il canale') + number };
  if (code >= 1000 && code < 2000) return { text: denied ? T('The source does not give access to this channel.', 'La sorgente non dà accesso a questo canale.') : T('The source of the channel does not answer', 'La sorgente del canale non risponde') + http + '.' };
  if (code >= 3000 && code < 5000) return { text: (locked ? T('The protected video cannot be read', 'Il video protetto non si riesce a leggere') : T('The video cannot be read', 'Il video non si riesce a leggere')) + number };
  return {};
}

async function withMpegts(video, url, alive) {
  await library('mpegts.js');
  if (!alive()) return;
  if (!window.mpegts || !mpegts.isSupported()) throw new Error('mse');
  engine = mpegts.createPlayer({ type: source && source.kind === 'flv' ? 'flv' : 'mpegts', isLive: !(playing && playing.item), url: new URL(url, location.href).href }, { enableWorker: false, lazyLoad: false, autoCleanupSourceBuffer: true });
  engine.on(mpegts.Events.ERROR, () => video.dispatchEvent(new Event('error')));
  engine.attachMediaElement(video);
  engine.load();
}

function open(channel, index) {
  index = index || 0;
  close();
  const mine = attempt, alive = () => mine === attempt;
  const video = element('video');
  video.autoplay = true;
  let started = false, list = [null];
  const stream = channel.variants ? channel.variants[versionOf(channel)] : channel;
  if (stream.official) { offer(channel, stream.official, stream); return; }
  const failed = (final) => {
    if (!alive()) return;
    close();
    final = final === true || !!(final && final.final);
    if (final) index = list.length;
    if (!started && index + 1 < list.length) { open(channel, index + 1); return; }
    // Dropped while playing, or never started: a few more attempts, further and further apart, then
    // the choice is left to the viewer.
    tried.add(stream.id);
    const spare = !started && (channel.variants || []).find((v) => v.safe && stream.safe && !tried.has(v.id));
    if (spare) { useVersion(channel, spare.id); return; }
    if (started) lost = Date.now();
    failures = final ? 4 : started ? 1 : failures + 1;
    // It was playing: it goes on trying, without hurry, under the message.
    if (failures > 3 && !final && lost && Date.now() - lost < PATIENCE) againTimer = setTimeout(() => open(channel), 30000);
    if (failures > 3) { say(T('“', '«') + channel.name + T('” does not start. ', '» non parte. ') + (note ? note + ' ' : '') + T('OK to try again, ', 'OK per riprovare, ') + (channel.variants ? T('“Version” in the bar (', '«Versione» nella barra (') + (remote.keyOf('bar') || remote.keyOf('menu')) + T(') for another one, ', ') per un\'altra, ') : '') + T('or change channel.', 'oppure cambia canale.'), true, true); return; }
    say(T('No signal from “', 'Nessun segnale da «') + channel.name + T('”. Trying again…', '». Riprovo…'), true, true);
    againTimer = setTimeout(() => open(channel, started ? index : 0), 2000 * failures);
  };
  video.addEventListener('error', failed);
  video.addEventListener('ended', () => {
    if (!alive()) return;
    if (channel.item) { extra.finished(channel); stop(); extra.closed(channel); } else if (stream.kind === 'file') { stop(); show('browse'); } else failed();
  });
  video.addEventListener('playing', () => {
    if (!alive()) return;
    started = true;
    failures = 0;
    if (source && source.drm) turnsOutProtected(channel, stream); else if (!channel.item) playsFreely(channel, stream);
    endProbes();
    clearTimeout(startTimer);
    say('');
    playback.restore();
  });
  if (channel.item) {
    // It resumes from where it was, after a drop too.
    video.addEventListener('loadedmetadata', () => { if (alive() && !channel.skip && channel.at > 10 && isFinite(video.duration) && channel.at < video.duration) video.currentTime = channel.at - 3; });
    video.addEventListener('timeupdate', () => { if (alive() && started && !video.seeking) extra.progress(channel, video); });
  }
  $('stage').append(video);
  // The first time on the TV the WorldLiveTV component takes a while to wake up.
  const limit = (ms) => { clearTimeout(startTimer); startTimer = setTimeout(failed, ms); };
  limit(host ? 45000 : 20000);
  watch(video, failed, alive, () => started);
  locate(stream, alive)
    .then((where) => {
      if (!alive()) return null;
      source = Object.assign({ kind: stream.kind, via: stream.via }, where);
      if (host) limit(20000);
      list = ways(stream, where);
      return list[Math.min(index, list.length - 1)](video, alive);
    })
    .then(() => { if (alive()) return video.play(); })
    .catch((e) => {
      if (!alive() || (e && e.name === 'AbortError')) return;
      if (e && e.official) { close(); offer(channel, e.official, stream); return; }
      if (e && e.name === 'NotAllowedError') { clearTimeout(startTimer); say(T('Press OK to start the video.', 'Premi OK per far partire il video.'), false, true); paused = true; return; }
      failed(!!(e && e.refused));
    });
}

/// Channel on YouTube or Twitch: only with their player, inside the page (official.js). What OK does
/// when it does not start by itself.
let official = null;
const offer = (channel, o, stream) => onService.offer(channel, o, stream);
/// Another version of the channel, taken because the one chosen does not work.
function useVersion(channel, id) { detour = id; open(channel); showBar(); }

/// A video can stop without giving an error: if it does not move forward for 15 seconds, it is
/// reopened.
function watch(video, failed, alive, started) {
  let last = -1, still = 0;
  const timer = setInterval(() => {
    if (!alive()) { clearInterval(timer); return; }
    if (!started() || paused || video.paused || video.currentTime !== last) { still = 0; last = video.currentTime; return; }
    if (++still >= 5) { clearInterval(timer); failed(); }
  }, 3000);
}

function togglePause(want) {
  if (onService.active()) { onService.pause(want); return; }
  const video = $('stage').querySelector('video');
  if (!video) return;
  paused = want === undefined ? !paused : want;
  if (paused) { video.pause(); say(T('Paused', 'In pausa'), false, true); }
  else { say(''); video.play().catch(() => {}); }
}

function zap(step) {
  if (playing && playing.item) { showBar(); return; }
  if (!shown.length) return;
  const i = shown.findIndex((c) => playing && c.id === playing.id);
  // Blocked channels are skipped: they are chosen from the list, where the PIN is asked for.
  for (let n = 0, to = i < 0 ? selected : i + step; n < shown.length; n++, to += step) {
    const c = shown[(to % shown.length + shown.length) % shown.length];
    if (c.pin !== true) { play(c); return; }
  }
}

let barTimer, action = -1;   // action: button chosen in the bar, -1 = none
function showBar() {
  if ($('bar').hidden) action = -1;
  $('bar').hidden = false;
  drawBar();
  if (playing && !playing.item) askProgrammes([playing]);
  clearTimeout(barTimer);
  barTimer = setTimeout(hideBar, action < 0 ? 5000 : 10000);
}
function hideBar() {
  clearTimeout(barTimer);
  action = -1;
  $('bar').hidden = true;
}

/// What can be done with the channel: the → arrow leads here, so there is no need to know the keys
/// by heart (or to have them).
function actions() {
  const c = playing, technical = [T('ⓘ Technical info', 'ⓘ Info tecniche'), () => { info.toggle(); showBar(); }];
  if (!c) return [];
  const common = [
    [T('♪ Audio and subtitles', '♪ Audio e sottotitoli'), () => playback.pick()],
    ['◷ Timer', () => playback.timer()],
  ];
  if (c.item) return [technical, ...common];
  const all = c.variants, played = onService.active(), v = all ? all[versionOf(c)] : c;
  return [
    [T('▦ TV guide', '▦ Guida TV'), () => guide.open()],
    [T('☰ Channels', '☰ Canali'), openList],
    ...(all ? [[T('Version ', 'Versione ') + (versionOf(c) + 1) + T(' of ', ' di ') + all.length, () => { nextVersion(c); action = 2; showBar(); }]] : []),
    // The tracks of an official player are chosen in it.
    ...(v.official ? common.slice(1) : common),
    ...(played ? [['⇄ ' + played.service, () => onService.launch(Object.assign({}, played.o, played.video ? { video: played.video } : {}))]] : []),
    ...(extra ? extra.actions(c) : []),
    technical,
    ...(saver.limit() === null ? [] : [[T('↓ Data saving', '↓ Risparmio dati'), () => saver.choice(showBar)]]),
    [T('⌨ Keys', '⌨ Tasti'), () => remote.menu()],
  ];
}

function barKey(key) {
  const all = actions();
  if (key === 'left') action--;
  else if (key === 'right') action = Math.min(all.length - 1, action + 1);
  else if (key === 'back') { hideBar(); return true; }
  else if (key === 'ok') { all[Math.min(action, all.length - 1)][1](); return true; }
  else return false;
  showBar();
  return true;
}

/// True quality of the picture, not the one promised by the name.
function quality(video) {
  const w = video ? video.videoWidth : 0, h = video ? video.videoHeight : 0;
  if (!w) return '';
  return w >= 3200 || h >= 2000 ? '4K' : w >= 1800 || h >= 1000 ? 'Full HD' : w >= 1200 || h >= 700 ? 'HD' : 'SD';
}

let barLogos = [];
function drawBar() {
  if ($('bar').hidden || !playing) return;
  const c = playing, video = $('stage').querySelector('video'), tags = [];
  const image = $('bar-image'), logo = pictureOf(c);
  if (image.dataset.src !== logosAt + ' ' + logo) {
    image.dataset.src = logosAt + ' ' + logo;
    barLogos = spareOf(c);
    image.hidden = true;
    $('bar-logo').classList.remove('light');
    if (logo) image.src = logo; else image.removeAttribute('src');
  }
  $('bar-letters').hidden = !image.hidden;
  write($('bar-letters'), c.item ? '▶' : initials(c.name));
  $('bar-clock').textContent = hour(Date.now());
  const picture = quality(video);
  if (picture) tags.push([picture, picture === 'SD' ? '' : 'good']);
  let now, left = '', next, done, hints;
  if (c.item) {
    const at = video ? extra.position(c, video) : c.at, total = video ? extra.length(c, video) : c.total;
    now = extra.clock(at) + (total ? T(' of ', ' di ') + extra.clock(total) : '') + (c.about ? '  ·  ' + c.about : '');
    if (total) left = T('left: ', 'mancano ') + extra.clock(Math.max(0, total - at));
    next = '';
    done = total ? Math.min(100, at / total * 100) + '%' : null;
    hints = T('← → 30 seconds · CH+ CH− 10 minutes · OK pause · ↑ technical info · Back to the list', '← → 30 secondi · CH+ CH− 10 minuti · OK pausa · ↑ info tecniche · Indietro all\'elenco');
  } else {
    const p = programmes.get(c.id) || {}, all = c.variants;
    if (all && all[versionOf(c)].name !== c.name) tags.push([all[versionOf(c)].name, '']);
    if ((all ? all[versionOf(c)] : c).geo) tags.push([T('Blocked by country', 'Bloccato per Paese'), '']);
    const drm = drmOf(all ? all[versionOf(c)] : c);
    const origin = sourceOf(c);
    if (origin.service) tags.push([origin.service, '']);
    if (origin.from) tags.push([origin.from, '']);
    if (drm) tags.push([drm === 'yes' ? T('DRM: protected', 'DRM: protetto') : T('DRM? Perhaps protected', 'DRM? Forse protetto'), '']);
    if (extra && extra.active()) tags.push(...extra.tags(c));
    now = p.now ? hour(p.now.start) + '–' + hour(p.now.stop) + '  ' + p.now.title : c.groupName;
    if (p.now) left = T('', 'ancora ') + Math.max(1, Math.round((Date.parse(p.now.stop) - Date.now()) / 60000)) + T(' min left', ' min');
    next = p.next ? T('Next, at ', 'Dopo, alle ') + hour(p.next.start) + ': ' + p.next.title : '';
    done = p.now ? percent(p.now) : null;
    hints = action < 0 ? remote.hints() : T('OK confirm', 'OK conferma');
  }
  if (playback.minutes()) tags.push([T('Stops in ', 'Si ferma tra ') + playback.minutes() + ' min', '']);
  $('bar-number').textContent = c.item ? '' : numberOf(c);
  $('bar-name').textContent = c.name;
  $('bar-tags').replaceChildren(...tags.map(([text, kind]) => element('span', kind, text)));
  $('bar-now').textContent = now;
  $('bar-left').textContent = left;
  $('bar-next').textContent = next;
  $('bar-progress').parentNode.hidden = done === null;
  $('bar-progress').style.width = done || 0;
  $('bar-buttons').classList.toggle('many', actions().length > 9);
  $('bar-buttons').replaceChildren(...actions().map(([name], i) => {
    const e = element('button', i === action ? 'selected' : '', name);
    e.type = 'button';
    e.tabIndex = -1;
    e.dataset.action = i;
    return e;
  }));
  // Those that do not fit slide along with the chosen one.
  const row = $('bar-buttons'), at = row.children[Math.max(0, action)];
  if (at) row.scrollLeft = at.offsetLeft - row.offsetLeft - (row.clientWidth - at.offsetWidth) / 2;
  write($('bar-hints'), hints);
}
if (host) $('bar-image').crossOrigin = 'anonymous';
$('bar-image').onload = () => { $('bar-logo').classList.toggle('light', isDark($('bar-image'))); $('bar-image').hidden = false; $('bar-letters').hidden = true; };
$('bar-image').onerror = () => {
  if (barLogos.length) { $('bar-image').src = barLogos.shift(); return; }
  $('bar-logo').classList.remove('light');
  $('bar-image').hidden = true;
  $('bar-letters').hidden = false;
};
$('bar-buttons').addEventListener('click', (e) => { const i = e.target.dataset.action; if (i !== undefined) { action = Number(i); barKey('ok'); } });

// ----------------------------------------------------------- remote control

function show(name) {
  view = name;
  $('pair').hidden = name !== 'pair';
  $('browse').hidden = name !== 'browse';
  $('panel').hidden = name !== 'panel';
  $('guide').hidden = name !== 'guide';
  if (name === 'panel' || name === 'guide') hideBar();
  if (name === 'guide') guide.draw();
  if (name === 'browse') { hideBar(); render(); }
  if (info) info.draw();
}

let digits = '', digitsTimer;
function digit(d) {
  digits = (digits + d).slice(-5);
  $('digits').textContent = digits;
  $('digits').hidden = false;
  clearTimeout(digitsTimer);
  digitsTimer = setTimeout(goToNumber, 1800);
}

function clearDigits() {
  clearTimeout(digitsTimer);
  digits = '';
  $('digits').hidden = true;
}

/// Number from the playlist or, if none has one, position in the list (same rule as ChannelNumbers
/// in library_core).
function numberOf(c) {
  if (numbered) return c.number === null ? '' : c.number;
  const i = shown.indexOf(c);
  return i < 0 ? '' : i + 1;
}

/// To the channel watched before this one, if there is one.
function goBack() {
  if (previous) play(channels.find((c) => c.id === previous.id) || previous);
  return !!previous;
}

/// First in the open group, then in the whole list.
function goToNumber() {
  const number = Number(digits), back = digits === '0';
  clearDigits();
  // Zero on its own goes back to the previous channel.
  if (back && view !== 'guide' && goBack()) return;
  // With several channels on the same number the real one (LCN) wins, then the one in the current
  // group: in "All channels", the group of the chosen channel.
  const here = shown[selected] && shown[selected].groupName, same = shown.filter((x) => x.number === number);
  let c = numbered ? same.find((x) => x.lcn) || same.find((x) => x.groupName === here) || same[0] : shown[number - 1];
  if (!c && numbered) {
    c = channels.find((x) => x.number === number && x.lcn) || channels.find((x) => x.number === number);
    if (c) openGroup(groups.findIndex((g) => g.key === ALL), c.id);
  }
  if (c && view === 'guide') guide.select(c); else if (c) play(c); else say(T('No channel ', 'Nessun canale ') + number + '.');
}

function exit() {
  // Inside the webOS app; in a browser there is nothing to close.
  if (window.PalmSystem && PalmSystem.platformBack) PalmSystem.platformBack();
  else window.close();
}

const keys = {
  13: 'ok', 37: 'left', 38: 'up', 39: 'right', 40: 'down', 33: 'pageUp', 34: 'pageDown', 427: 'pageUp', 428: 'pageDown',
  461: 'back', 27: 'back', 8: 'back', 415: 'play', 19: 'pause', 179: 'toggle', 10252: 'toggle', 32: 'toggle', 413: 'stop', 178: 'stop', 457: 'info', 73: 'info',
  412: 'rewind', 417: 'forward', 458: 'guide', 403: 'red', 404: 'green', 405: 'yellow', 406: 'blue',
};
const names = { ChannelUp: 'pageUp', ChannelDown: 'pageDown', PageUp: 'pageUp', PageDown: 'pageDown', GoBack: 'back', BrowserBack: 'back' };

/// An arrow held down goes faster and faster: lists can have tens of thousands of rows.
let held = 0;
function faster(count) { return held < 12 ? 1 : held < 40 ? 3 : Math.max(8, Math.round(count / 300)); }

function move(step) {
  if (column === 'groups') {
    step *= faster(groups.length);
    clearTimeout(skimTimer);
    skimming = held > 1;
    if (skimming) skimTimer = setTimeout(() => { skimming = false; render(); }, 200);
    openGroup(Math.max(0, Math.min(groups.length - 1, group + step)), playing && playing.id);
  } else if (shown.length) {
    // One step at a time it goes round; held down it stops at the end.
    const to = selected + step * faster(shown.length);
    selected = Math.abs(step) === 1 && !held ? (to + shown.length) % shown.length : Math.max(0, Math.min(shown.length - 1, to));
    render();
  }
}

function browseKey(key) {
  switch (key) {
    case 'up': move(-1); break;
    case 'down': move(1); break;
    case 'pageUp': move(-8); break;
    case 'pageDown': move(8); break;
    case 'left': column = 'groups'; render(); break;
    case 'right':
      if (groups[group].open) groups[group].open();
      else if (column === 'channels' && shown[selected]) extra.channel(shown[selected]);
      else { column = 'channels'; render(); }
      break;
    case 'green': case 'guide': guide.open(); break;
    case 'ok':
      if (groups[group].open) groups[group].open();
      else if (column === 'groups') { column = 'channels'; render(); }
      else if (shown[selected]) {
        if (playing && playing.id === shown[selected].id) { show('watch'); showBar(); } else play(shown[selected]);
      }
      break;
    case 'back':
      if (!playing) { exit(); break; }
      // Just a look: ↑ ↓ on the video stay those of the group being watched.
      returnToPlaying();
      show('watch');
      break;
    case 'stop': stop(); render(); break;
    default: return !!extra && extra.key(key);
  }
  return true;
}

function watchKey(key) {
  const video = $('stage').querySelector('video');
  // Back closes the technical information first, even with the bar open.
  if (key === 'back' && info.isOpen()) { info.toggle(false); return true; }
  if (action >= 0 && !$('bar').hidden && barKey(key)) return true;
  if (key === 'info' && !$('bar').hidden) { info.toggle(); return true; }
  if (playing && playing.item) {
    if (key === 'up') { showBar(); action = 0; showBar(); return true; }
    const step = { left: -30, right: 30, rewind: -30, forward: 30, pageUp: 600, pageDown: -600 }[key];
    if (step) { if (video) extra.seek(playing, video, step); showBar(); return true; }
    if (key === 'back' || key === 'stop') { const item = playing; stop(); say(''); extra.closed(item); return true; }
    if (key === 'ok' && failures <= 3) { togglePause(); showBar(); return true; }
  }
  if ((key === 'left' || key === 'right') && playing && playing.kind === 'file' && video) {
    video.currentTime = Math.max(0, video.currentTime + (key === 'left' ? -30 : 30));
    showBar();
    return true;
  }
  switch (key) {
    case 'up': case 'pageUp': zap(1); break;
    case 'down': case 'pageDown': zap(-1); break;
    case 'ok':
      if (official) official();
      else if (paused) togglePause(false);
      else if (failures > 3) { failures = 0; say(''); open(playing); }
      else openList();
      break;
    case 'left': openList(); break;
    case 'right': showBar(); action = 0; showBar(); break;
    case 'info': showBar(); break;
    case 'green': case 'guide': guide.open(); break;
    case 'play': togglePause(false); break;
    case 'pause': togglePause(true); break;
    case 'toggle': togglePause(); break;
    case 'back': case 'stop': stop(); say(''); column = 'channels'; show('browse'); break;
    default: return !!extra && extra.key(key);
  }
  return true;
}

function openList() {
  column = 'channels';
  returnToPlaying();
  show('browse');
}

document.addEventListener('keydown', (e) => {
  if (e.ctrlKey || e.altKey || e.metaKey) return;
  const code = e.keyCode;
  const d = code >= 48 && code <= 57 ? code - 48 : code >= 96 && code <= 105 ? code - 96 : -1;
  const key = names[e.key] || keys[code];
  held = e.repeat ? held + 1 : 0;
  let used = false;
  if (playback && !extra.modal() && playback.wake()) used = true;
  else if (remote && remote.down(key, code, e.repeat)) used = true;
  else if (extra && extra.modal()) used = extra.choiceKey(key, d);
  else if (view === 'panel') used = extra.panelKey(key, e);
  else if (view === 'pair') { if (key === 'back') { exit(); used = true; } }
  else if (d >= 0) { if (channels.length) digit(d); used = true; }
  else if (digits && key === 'ok') { goToNumber(); used = true; }
  else if (digits && key === 'back') { clearDigits(); used = true; }
  else if (key) used = view === 'guide' ? guide.key(key) : view === 'browse' ? browseKey(key) : watchKey(key);
  if (used) e.preventDefault();
});

document.addEventListener('keyup', (e) => { held = 0; if (remote) remote.up(e.keyCode); });

// The remote control's pointer: click on a row, wheel to scroll.
for (const id of ['groups', 'channels']) {
  $(id).addEventListener('click', (e) => {
    const row = e.target.closest('.row');
    if (!row) return;
    const i = Number(row.dataset.index);
    if (id === 'groups') { column = 'channels'; openGroup(i, playing && playing.id); if (groups[i].open) browseKey('ok'); }
    else { column = id; selected = i; browseKey('ok'); }
  });
  $(id).addEventListener('wheel', (e) => { column = id; move(e.deltaY > 0 ? 3 : -3); }, { passive: true });
}
$('stage').addEventListener('click', () => { if (view === 'watch') remote.click(); });
$('stage').addEventListener('wheel', (e) => { if (view === 'watch') zap(e.deltaY > 0 ? -1 : 1); }, { passive: true });

// Home key: the connection is freed, on return it resumes.
document.addEventListener('visibilitychange', () => {
  if (document.hidden) { clearTimeout(zapTimer); close(); }
  else {
    // The TV may have closed the internal service while the app was hidden. After standby the network
    // takes a while to come back: what was playing is waited for.
    if (playing && failures <= 3) lost = Date.now();
    const again = () => { if (playing) { failures = 0; paused = false; say(''); open(playing); } };
    if (host) host.start().then(again, again); else again();
  }
});
window.addEventListener('online', () => { if (playing && failures > 3 && !document.hidden) { failures = 0; say(''); open(playing); } });
window.addEventListener('resize', () => { render(); if (guide) guide.draw(); });

const tick = () => { $('clock').textContent = new Date().toLocaleTimeString(T('en-GB', 'it-IT'), { hour: '2-digit', minute: '2-digit' }); };
tick();
setInterval(() => { tick(); render(); drawBar(); if (guide) guide.draw(); }, 30000);

// Lists changed from the phone: the new channels are taken, without stopping the video.
if (host) host.onchange = async (change) => {
  if (window.palinsestraManage) palinsestraManage.changed(change);
  if (change.lists || change.vpn || change.parental) await start(); else if (change.sync) await extra.refresh();
  // Just blocked, while it was being watched.
  const on = playing && channels.find((c) => c.id === playing.id);
  if (change.parental && on && on.pin === true) { stop(); show('browse'); say(T('Blocked: the PIN is needed.', 'Bloccato: serve il PIN.')); return; }
  if (change.saver) { saver.restart(); return; }
  if (!change.vpn || !playing || view !== 'watch') return;
  // Whoever is watching restarts only if their route changed.
  const channel = playing, stream = channel.variants ? channel.variants[versionOf(channel)] : channel;
  const found = await get('source?id=' + encodeURIComponent(stream.id)).catch(() => null);
  if (found && playing === channel && found.vpn !== stream.via) { failures = 0; open(channel); }
};
if (moving) { /* the other address starts */ } else if (host || token) start(); else pair();
// The service behind this address closes if nobody uses it for a while.
if (!host && NEAR.test(location.origin)) setInterval(() => { fetch('health').catch(() => {}); }, 300000);
