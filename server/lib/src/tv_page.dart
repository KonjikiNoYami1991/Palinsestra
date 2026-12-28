// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Generato da tools/embed_tv.dart: si modificano i file in tv/ui/.

/// Interfaccia per le TV, servita su `/tv`.
library;

const tvHtml = r'''
<!DOCTYPE html>
<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
<html lang="it">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Palinsestra</title>
<link rel="stylesheet" href="tv/tv.css">
</head>
<body>
<div id="stage"></div>
<section id="pair" class="page" hidden>
  <h1>Collega questa TV</h1>
  <p>Su un computer o un telefono apri <strong id="pair-url"></strong>, entra col token di amministrazione e scrivi questo codice in «Collega una TV».</p>
  <p id="pair-code" aria-live="polite"></p>
</section>
<section id="browse" hidden>
  <header><h1>Palinsestra</h1><p id="clock"></p></header>
  <div id="groups" role="listbox" aria-label="Gruppi" tabindex="0"></div>
  <div id="channels" role="listbox" aria-label="Canali" tabindex="0"></div>
  <footer id="hints"></footer>
</section>
<section id="bar" hidden>
  <p id="bar-number"></p>
  <div>
    <h2 id="bar-name"></h2>
    <p id="bar-now"></p>
    <div class="progress"><span id="bar-progress"></span></div>
    <p id="bar-next"></p>
  </div>
</section>
<p id="digits" aria-live="assertive" hidden></p>
<p id="message" role="status" aria-live="polite" hidden></p>
<script src="tv/tv.js"></script>
</body>
</html>
''';

const tvCss = r'''
/* SPDX-License-Identifier: GPL-3.0-or-later */
:root { color-scheme: dark; --bg: #0f1613; --panel: rgba(15, 22, 19, .93); --row: #1d2925; --text: #f2f6f4; --soft: #b9c8c1; --accent: #7fdcc0; --on-accent: #06261d; --bad: #ffb8ad; }
/* Tutto in proporzione allo schermo: 1rem = 16px su 1920. */
html { font-size: calc(100vw / 120); }
* { box-sizing: border-box; margin: 0; }
[hidden] { display: none !important; }
body { height: 100vh; overflow: hidden; background: #000; color: var(--text); font: 1.75rem/1.3 system-ui, sans-serif; }
#stage, #stage video { position: absolute; top: 0; left: 0; width: 100%; height: 100%; background: #000; }
.page { position: absolute; top: 0; left: 0; width: 100%; height: 100%; padding: 6rem 10rem; background: var(--bg); display: flex; flex-direction: column; justify-content: center; gap: 2.5rem; }
h1 { font-size: 3rem; }
#pair p { max-width: 80rem; }
#pair #pair-code { font-size: 9rem; font-weight: 700; letter-spacing: 1.5rem; color: var(--accent); }
/* Margine del 4%: alcune TV tagliano i bordi. */
#browse { position: absolute; top: 0; left: 0; width: 100%; height: 100%; padding: 2.7rem 4.8rem; background: var(--panel); display: grid; grid-template: auto 1fr auto / 30rem 1fr; gap: 1.5rem 2.5rem; }
#browse header { grid-column: 1 / 3; display: flex; justify-content: space-between; align-items: baseline; }
#browse h1 { font-size: 2.25rem; color: var(--accent); }
#clock { font-variant-numeric: tabular-nums; }
#hints { grid-column: 1 / 3; color: var(--soft); font-size: 1.5rem; }
#groups, #channels { overflow: hidden; outline: none; min-height: 0; }
.row { height: 5.6rem; margin-bottom: .6rem; padding: 0 1.5rem; border-radius: .8rem; display: flex; align-items: center; gap: 1.5rem; cursor: pointer; border: .25rem solid transparent; }
#channels .row { background: var(--row); }
.row .name, .row .now { overflow: hidden; white-space: nowrap; text-overflow: ellipsis; }
.row .text { flex: 1; min-width: 0; }
.row .now, .row .count { color: var(--soft); font-size: 1.5rem; }
.row .name { flex: 1; min-width: 0; }
.row .number { width: 5.5rem; text-align: right; font-variant-numeric: tabular-nums; color: var(--soft); }
.row .logo { width: 6rem; height: 4rem; object-fit: contain; }
.row .progress { width: 9rem; }
.row.playing .name::before { content: '▶ '; color: var(--accent); }
.row.selected { border-color: var(--soft); }
#browse .active .row.selected { background: var(--accent); border-color: #fff; color: var(--on-accent); }
.active .row.selected .now, .active .row.selected .count, .active .row.selected .number, .active .row.selected .name::before { color: var(--on-accent); }
.progress { height: .6rem; border-radius: .3rem; background: rgba(255, 255, 255, .25); overflow: hidden; }
.progress span { display: block; height: 100%; width: 0; background: var(--accent); }
.active .row.selected .progress { background: rgba(6, 38, 29, .3); }
.active .row.selected .progress span { background: var(--on-accent); }
#bar { position: absolute; left: 4.8rem; right: 4.8rem; bottom: 2.7rem; padding: 2rem 2.5rem; border-radius: 1.2rem; background: var(--panel); display: flex; gap: 2.5rem; align-items: center; }
#bar > div { flex: 1; min-width: 0; }
#bar p, #bar h2 { overflow: hidden; white-space: nowrap; text-overflow: ellipsis; }
#bar .progress { margin: .8rem 0; }
#bar-number { font-size: 4.5rem; font-weight: 700; color: var(--accent); font-variant-numeric: tabular-nums; }
#bar-next { color: var(--soft); }
#digits { position: absolute; top: 2.7rem; right: 4.8rem; padding: 1rem 2.5rem; border-radius: 1.2rem; background: var(--panel); font-size: 5rem; font-weight: 700; color: var(--accent); }
#message { position: absolute; top: 2.7rem; left: 50%; transform: translateX(-50%); max-width: 100rem; padding: 1.2rem 2.5rem; border-radius: 1.2rem; background: var(--panel); border: .15rem solid var(--soft); }
#message.bad { color: var(--bad); border-color: var(--bad); }
''';

const tvJs = r'''
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Interfaccia per le TV: canali, visione e telecomando. La danno sia il server
// (`/tv`, che la incorpora con tools/embed_tv.dart) sia l'app per webOS.
// Niente richieste verso l'esterno (loghi esclusi) e testi scritti solo con
// `textContent`. JavaScript prudente: il motore di una TV resta quello del suo
// webOS (Chromium 108 per webOS 24, 87 per webOS 22).
'use strict';
// Presente solo nell'app che fa da sé (tv/webos/app/host.js): dà l'indirizzo
// del servizio interno al posto di quello del server.
const host = window.palinsestraHost || null;
const at = (path) => (host ? host.base : '') + path;
const $ = (id) => document.getElementById(id);
const TOKEN = 'palinsestra-tv-token', LAST = 'palinsestra-tv-last';
const ALL = 'Tutti i canali', SETTINGS = 'Liste e impostazioni';

// Memoria della TV: se è spenta si va avanti senza.
const store = {
  get(k) { try { return localStorage.getItem(k); } catch (e) { return null; } },
  set(k, v) { try { if (v === null) localStorage.removeItem(k); else localStorage.setItem(k, v); } catch (e) { /* pazienza */ } },
};

let token = host ? null : store.get(TOKEN);
let channels = [], groups = [], shown = [], numbered = false;
let group = 0, selected = 0, column = 'channels';
let playing = null;      // canale scelto, anche se deve ancora partire
let view = 'pair';       // pair, browse, watch
const programmes = new Map();

function element(tag, className, text) {
  const e = document.createElement(tag);
  if (className) e.className = className;
  if (text !== undefined) e.textContent = text;
  return e;
}

let messageTimer;
function say(text, bad, stay) {
  clearTimeout(messageTimer);
  $('message').textContent = text || '';
  $('message').className = bad ? 'bad' : '';
  $('message').hidden = !text;
  if (text && !stay) messageTimer = setTimeout(() => say(''), 5000);
}

const wait = (ms) => new Promise((done) => setTimeout(done, ms));

async function get(path) {
  const ask = () => fetch(at('tv/' + path), { headers: { Authorization: 'Bearer ' + token } });
  let r;
  if (host) {
    // webOS può aver chiuso il servizio interno: si riavvia e si richiede.
    r = await ask().catch(() => null);
    if (!r || r.status === 401) { await host.start(); token = host.token; r = await ask(); }
  } else {
    r = await ask();
    if (r.status === 401) { token = null; store.set(TOKEN, null); stop(); pair(); throw new Error('unpaired'); }
  }
  if (!r.ok) throw new Error('http ' + r.status);
  return r.json();
}

// ------------------------------------------------------------ collegamento

let pairingNow = false;
async function pair() {
  if (pairingNow) return;
  pairingNow = true;
  show('pair');
  $('pair-url').textContent = location.origin;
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
        if (answer.status === 404) break; // scaduto: se ne chiede un altro
        if (!answer.ok) throw new Error('http ' + answer.status);
        token = (await answer.json()).token;
        if (token) break;
      }
    } catch (e) {
      $('pair-code').textContent = '';
      say('Il server non risponde. Riprovo…', true, true);
      await wait(5000);
    }
  }
  pairingNow = false;
  store.set(TOKEN, token);
  start();
}

// ------------------------------------------------------------------ canali

let retryTimer;
async function start() {
  clearTimeout(retryTimer);
  try {
    if (host) { await host.start(); token = host.token; }
    const data = await get('channels');
    numbered = data.numbered;
    setChannels(data.channels);
    if (view === 'pair') show('browse');
    // Solo dall'app: le liste che non si sono caricate.
    const problem = (data.errors || []).join(' ');
    if (problem) say(problem, true, !channels.length);
    else if (!channels.length && host) say('Nessun canale da mostrare in queste liste.', false, true);
    else if (!channels.length) say(data.skipped ? 'I canali di queste playlist non si possono vedere sulla TV.' : 'Nessun canale: aggiungi una playlist dalla pagina del server.', false, true);
    else say('');
    retryTimer = setTimeout(start, channels.length ? 600000 : 10000);
  } catch (e) {
    if (!token && !host) return;
    // 503: il server si sta avviando. Chi guarda non va disturbato.
    if (!channels.length) { if (host && view === 'pair') show('browse'); say(host ? 'Carico le liste…' : 'Aspetto il server…', false, true); }
    retryTimer = setTimeout(start, host ? 1000 : 5000);
  }
}

function setChannels(all) {
  const oldGroup = groups[group] ? groups[group].name : null;
  const oldId = shown[selected] ? shown[selected].id : store.get(LAST);
  channels = all;
  // Coi numeri del digitale terrestre «Tutti i canali» comincia da quelli.
  const lcn = all.filter((c) => c.lcn).sort((a, b) => a.number - b.number);
  const byName = new Map([[ALL, (lcn.length ? lcn.concat(all.filter((c) => !c.lcn)) : all).filter((c) => !c.again)]]);
  for (const c of all) {
    c.groupName = c.group.join(' › ') || 'Senza gruppo';
    if (!byName.has(c.groupName)) byName.set(c.groupName, []);
    byName.get(c.groupName).push(c);
  }
  groups = [...byName].map(([name, list]) => ({ name, list }));
  if (host) groups.push({ name: SETTINGS, list: [], settings: true });
  if (playing) playing = all.find((c) => c.id === playing.id) || playing;
  openGroup(Math.max(0, groups.findIndex((g) => g.name === oldGroup)), oldId);
}

function openGroup(index, id) {
  group = index;
  shown = groups[index].list;
  selected = Math.max(0, shown.findIndex((c) => c.id === id));
  render();
}

// Si disegnano solo le righe visibili: le liste possono avere decine di
// migliaia di canali. Le righe già sullo schermo si riusano (loghi compresi).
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

function render() {
  if (view !== 'browse' || !groups.length) return;
  $('groups').classList.toggle('active', column === 'groups');
  $('channels').classList.toggle('active', column === 'channels');
  drawList($('groups'), groups.length, group, (i, old) => {
    const g = groups[i];
    const e = element('div', 'row');
    e.dataset.key = g.name;
    e.append(element('span', 'name', g.name), element('span', 'count', g.settings ? '' : g.list.length));
    return e;
  });
  const [from, to] = drawList($('channels'), shown.length, selected, (i, old) => {
    const c = shown[i];
    let e = old.get(c.id);
    if (!e) {
      e = element('div', 'row');
      e.dataset.key = c.id;
      const text = element('div', 'text');
      text.append(element('div', 'name', c.name), element('div', 'now'));
      const progress = element('div', 'progress');
      progress.append(element('span'));
      const logo = element('img', 'logo');
      logo.alt = '';
      logo.onerror = () => { logo.style.visibility = 'hidden'; };
      if (c.logo) logo.src = c.logo; else logo.style.visibility = 'hidden';
      e.append(element('span', 'number'), logo, text, progress);
    }
    const p = programmes.get(c.id);
    const now = p && p.now;
    e.querySelector('.number').textContent = numberOf(c);
    e.querySelector('.now').textContent = [now && now.title, c.variants && c.variants.length + ' versioni'].filter(Boolean).join(' · ');
    e.querySelector('.progress').style.visibility = now ? '' : 'hidden';
    e.querySelector('.progress span').style.width = percent(now);
    e.classList.toggle('playing', !!playing && playing.id === c.id);
    return e;
  });
  $('hints').textContent = column === 'groups'
    ? '↑ ↓ gruppo · OK o → canali · Indietro ' + (playing ? 'torna al video' : 'esce')
    : 'OK guarda · ← gruppi · CH+ CH− pagina · numeri vai al canale · Indietro ' + (playing ? 'torna al video' : 'esce');
  $(column).focus();
  askProgrammes(shown.slice(from, to));
}

function percent(p) {
  if (!p) return '0';
  const from = Date.parse(p.start), to = Date.parse(p.stop);
  return Math.max(0, Math.min(100, (Date.now() - from) / (to - from) * 100)) + '%';
}

const hour = (iso) => new Date(iso).toLocaleTimeString('it-IT', { hour: '2-digit', minute: '2-digit' });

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
        // Fino alla fine del programma, ma si ricontrolla ogni cinque minuti.
        const end = p.now ? Date.parse(p.now.stop) : Infinity;
        programmes.set(c.id, { now: p.now, next: p.next, until: Math.min(Math.max(end, Date.now() + 10000), Date.now() + 300000) });
      }
      render();
      drawBar();
    } catch (e) { /* senza guida si guarda lo stesso */ }
  }, 250);
}

// ------------------------------------------------------------------ visione

let tried = new Set();   // varianti cadute da quando si guarda questo canale
let attempt = 0;         // cambia a ogni apertura: le risposte vecchie si ignorano
let engine = null, zapTimer, startTimer, againTimer, failures = 0, paused = false;

function close() {
  attempt++;
  endProbes();
  clearTimeout(startTimer);
  clearTimeout(againTimer);
  if (engine) { try { engine.destroy(); } catch (e) { /* già chiuso */ } engine = null; }
  const video = $('stage').querySelector('video');
  if (video) {
    // Senza questo alcune TV tengono aperta la connessione.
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
  $('bar').hidden = true;
}

/// Lo stesso canale può avere più varianti (SD, HD, riserva, altre liste): si
/// apre quella scelta l'ultima volta, o la prima.
const VARIANTS = 'palinsestra-variants';
let detour = null;       // variante presa da soli perché l'altra non andava
function chosen() { try { return JSON.parse(store.get(VARIANTS)) || {}; } catch (e) { return {}; } }
function versionOf(channel) {
  const all = channel.variants;
  if (!all) return 0;
  return Math.max(0, all.findIndex((v) => v.id === (detour || chosen()[channel.id])));
}

function nextVersion(channel) {
  const all = channel.variants, next = all[(versionOf(channel) + 1) % all.length].id;
  const kept = Object.entries(chosen()).filter(([id]) => id !== channel.id).slice(-199);
  store.set(VARIANTS, JSON.stringify(Object.fromEntries(kept.concat([[channel.id, next]]))));
  play(channel);
}

/// Passa a un canale. Il video parte un attimo dopo: chi scorre veloce non
/// apre una connessione per ogni canale saltato.
function play(channel) {
  stop();
  playing = channel;
  detour = null;
  tried = new Set();
  failures = 0;
  store.set(LAST, channel.id);
  say('');
  const i = shown.indexOf(channel);
  if (i >= 0) selected = i;
  show('watch');
  showBar();
  zapTimer = setTimeout(() => open(channel), 350);
}

/// Modi di aprire un canale, dal migliore: il lettore della TV conosce più
/// formati (MPEG-2, Dolby); mpegts.js è la riserva per i flussi continui.
/// [where] ha l'indirizzo per il lettore (`url`) e quello che passa da qui
/// (`relay`), l'unico che una pagina può leggere: col server sono lo stesso.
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
  const library = (video, alive) => withMpegts(video, where.relay, alive);
  if (channel.kind === 'file') return both('');
  if (channel.kind === 'hls') return both(HLS);
  if (channel.kind === 'ts') return [native(TS, where.url), library];
  return [native('', where.url), native(HLS, where.url), library];
}

/// Dove si trova il video. Nell'app lo dice il servizio interno.
async function locate(channel, alive) {
  if (host) {
    const found = await get('source?id=' + encodeURIComponent(channel.id));
    channel.kind = found.kind;
    return { url: found.url, relay: at(found.relay) };
  }
  if (!channel.kind) await sniff(channel, alive);
  const url = 'stream/' + encodeURIComponent(channel.id) + '?token=' + encodeURIComponent(token);
  return { url, relay: url };
}

/// Formato di un canale che l'indirizzo non dice: lo dice il server aprendolo.
/// La richiesta di prova resta aperta finché il video non parte: così il
/// server riusa lo stesso collegamento, e chi ne permette uno solo non rifiuta.
async function sniff(channel, alive) {
  const probe = new AbortController();
  probes.push(probe);
  const r = await fetch('stream/' + encodeURIComponent(channel.id), { headers: { Authorization: 'Bearer ' + token }, signal: probe.signal });
  if (!alive()) return;
  if (!r.ok) throw new Error('http ' + r.status);
  const type = (r.headers.get('content-type') || '').toLowerCase();
  if (type.indexOf('mpegurl') >= 0) channel.kind = 'hls';
  else if (r.headers.get('content-length')) channel.kind = 'file';
  else channel.kind = type.indexOf('mp2t') >= 0 ? 'ts' : 'other';
  if (channel.kind === 'file') endProbes();
}

let probes = [];
function endProbes() {
  for (const p of probes) p.abort();
  probes = [];
}

let mpegtsReady;
async function withMpegts(video, url, alive) {
  mpegtsReady = mpegtsReady || new Promise((done, failed) => {
    const s = element('script');
    s.src = 'tv/mpegts.js';
    s.onload = done;
    s.onerror = () => { mpegtsReady = null; failed(new Error('mpegts.js')); };
    document.head.append(s);
  });
  await mpegtsReady;
  if (!alive()) return;
  if (!window.mpegts || !mpegts.isSupported()) throw new Error('mse');
  engine = mpegts.createPlayer({ type: 'mpegts', isLive: true, url: new URL(url, location.href).href }, { enableWorker: false, lazyLoad: false, autoCleanupSourceBuffer: true });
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
  const failed = () => {
    if (!alive()) return;
    close();
    if (!started && index + 1 < list.length) { open(channel, index + 1); return; }
    // Caduto mentre andava, o mai partito: qualche altro tentativo, sempre
    // più distanziato, poi si lascia scegliere a chi guarda.
    tried.add(stream.id);
    const spare = !started && (channel.variants || []).find((v) => v.safe && stream.safe && !tried.has(v.id));
    if (spare) { detour = spare.id; open(channel); showBar(); return; }
    failures = started ? 1 : failures + 1;
    if (failures > 3) { say('«' + channel.name + '» non parte. OK per riprovare, ' + (channel.variants ? '→ per un\'altra versione, ' : '') + '↑ ↓ per cambiare canale.', true, true); return; }
    say('Nessun segnale da «' + channel.name + '». Riprovo…', true, true);
    againTimer = setTimeout(() => open(channel, started ? index : 0), 2000 * failures);
  };
  video.addEventListener('error', failed);
  video.addEventListener('ended', () => {
    if (!alive()) return;
    if (stream.kind === 'file') { stop(); show('browse'); } else failed();
  });
  video.addEventListener('playing', () => {
    if (!alive()) return;
    started = true;
    endProbes();
    clearTimeout(startTimer);
    say('');
  });
  $('stage').append(video);
  startTimer = setTimeout(failed, 20000);
  watch(video, failed, alive, () => started);
  locate(stream, alive)
    .then((where) => {
      if (!alive()) return null;
      list = ways(stream, where);
      return list[Math.min(index, list.length - 1)](video, alive);
    })
    .then(() => { if (alive()) return video.play(); })
    .catch((e) => {
      if (!alive() || (e && e.name === 'AbortError')) return;
      if (e && e.name === 'NotAllowedError') { clearTimeout(startTimer); say('Premi OK per far partire il video.', false, true); paused = true; return; }
      failed();
    });
}

/// Un video può fermarsi senza dare errore: se per 15 secondi non va avanti,
/// si riapre.
function watch(video, failed, alive, started) {
  let last = -1, still = 0;
  const timer = setInterval(() => {
    if (!alive()) { clearInterval(timer); return; }
    if (!started() || paused || video.paused || video.currentTime !== last) { still = 0; last = video.currentTime; return; }
    if (++still >= 5) { clearInterval(timer); failed(); }
  }, 3000);
}

function togglePause(want) {
  const video = $('stage').querySelector('video');
  if (!video) return;
  paused = want === undefined ? !paused : want;
  if (paused) { video.pause(); say('In pausa', false, true); }
  else { say(''); video.play().catch(() => {}); }
}

function zap(step) {
  if (!shown.length) return;
  const i = shown.findIndex((c) => playing && c.id === playing.id);
  play(shown[((i < 0 ? selected : i + step) + shown.length) % shown.length]);
}

let barTimer;
function showBar() {
  $('bar').hidden = false;
  drawBar();
  if (playing) askProgrammes([playing]);
  clearTimeout(barTimer);
  barTimer = setTimeout(() => { $('bar').hidden = true; }, 5000);
}

function drawBar() {
  if ($('bar').hidden || !playing) return;
  const p = programmes.get(playing.id) || {};
  $('bar-number').textContent = numberOf(playing);
  const all = playing.variants, at = versionOf(playing);
  $('bar-name').textContent = all ? all[at].name + '  (' + (at + 1) + ' di ' + all.length + ', → cambia)' : playing.name;
  $('bar-now').textContent = p.now ? hour(p.now.start) + '–' + hour(p.now.stop) + '  ' + p.now.title : playing.groupName;
  $('bar-progress').parentNode.hidden = !p.now;
  $('bar-progress').style.width = percent(p.now);
  $('bar-next').textContent = p.next ? 'Dopo, alle ' + hour(p.next.start) + ': ' + p.next.title : '';
}

// -------------------------------------------------------------- telecomando

function show(name) {
  view = name;
  $('pair').hidden = name !== 'pair';
  $('browse').hidden = name !== 'browse';
  if (name === 'browse') { $('bar').hidden = true; render(); }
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

/// Numero della playlist o, se non ne ha nessuno, posizione nell'elenco
/// (stessa regola di ChannelNumbers in library_core).
function numberOf(c) {
  if (numbered) return c.number === null ? '' : c.number;
  const i = shown.indexOf(c);
  return i < 0 ? '' : i + 1;
}

/// Prima nel gruppo aperto, poi in tutta la lista.
function goToNumber() {
  const number = Number(digits);
  clearDigits();
  // Con più canali sullo stesso numero vince quello vero (LCN), poi quello
  // del gruppo in cui si è: in «Tutti i canali», il gruppo del canale scelto.
  const here = shown[selected] && shown[selected].groupName, same = shown.filter((x) => x.number === number);
  let c = numbered ? same.find((x) => x.lcn) || same.find((x) => x.groupName === here) || same[0] : shown[number - 1];
  if (!c && numbered) {
    c = channels.find((x) => x.number === number && x.lcn) || channels.find((x) => x.number === number);
    if (c) openGroup(0, c.id);
  }
  if (c) play(c); else say('Nessun canale ' + number + '.');
}

function exit() {
  // Dentro l'app webOS; in un browser non c'è niente da chiudere.
  if (window.PalmSystem && PalmSystem.platformBack) PalmSystem.platformBack();
  else window.close();
}

const keys = {
  13: 'ok', 37: 'left', 38: 'up', 39: 'right', 40: 'down', 33: 'pageUp', 34: 'pageDown', 427: 'pageUp', 428: 'pageDown',
  461: 'back', 27: 'back', 8: 'back', 415: 'play', 19: 'pause', 179: 'toggle', 10252: 'toggle', 32: 'toggle', 413: 'stop', 178: 'stop', 457: 'info', 73: 'info',
};
const names = { ChannelUp: 'pageUp', ChannelDown: 'pageDown', PageUp: 'pageUp', PageDown: 'pageDown', GoBack: 'back', BrowserBack: 'back' };

function move(step) {
  if (column === 'groups') openGroup(Math.max(0, Math.min(groups.length - 1, group + step)), playing && playing.id);
  else { selected = Math.max(0, Math.min(shown.length - 1, selected + step)); render(); }
}

function browseKey(key) {
  switch (key) {
    case 'up': move(-1); break;
    case 'down': move(1); break;
    case 'pageUp': move(-8); break;
    case 'pageDown': move(8); break;
    case 'left': column = 'groups'; render(); break;
    case 'right': column = 'channels'; render(); break;
    case 'ok':
      if (groups[group].settings) { stop(); host.settings(); }
      else if (column === 'groups') { column = 'channels'; render(); }
      else if (shown[selected]) {
        if (playing && playing.id === shown[selected].id) { show('watch'); showBar(); } else play(shown[selected]);
      }
      break;
    case 'back': if (playing) show('watch'); else exit(); break;
    case 'stop': stop(); render(); break;
    default: return false;
  }
  return true;
}

function watchKey(key) {
  const video = $('stage').querySelector('video');
  if ((key === 'left' || key === 'right') && playing && playing.kind === 'file' && video) {
    video.currentTime = Math.max(0, video.currentTime + (key === 'left' ? -30 : 30));
    showBar();
    return true;
  }
  switch (key) {
    case 'up': case 'pageUp': zap(1); break;
    case 'down': case 'pageDown': zap(-1); break;
    case 'ok':
      if (paused) togglePause(false);
      else if (failures > 3) { failures = 0; say(''); open(playing); }
      else openList();
      break;
    case 'left': openList(); break;
    case 'right': if (playing && playing.variants) nextVersion(playing); else showBar(); break;
    case 'info': showBar(); break;
    case 'play': togglePause(false); break;
    case 'pause': togglePause(true); break;
    case 'toggle': togglePause(); break;
    case 'back': case 'stop': stop(); say(''); column = 'channels'; show('browse'); break;
    default: return false;
  }
  return true;
}

function openList() {
  column = 'channels';
  if (playing) selected = Math.max(0, shown.findIndex((c) => c.id === playing.id));
  show('browse');
}

document.addEventListener('keydown', (e) => {
  if (e.ctrlKey || e.altKey || e.metaKey) return;
  const code = e.keyCode;
  const d = code >= 48 && code <= 57 ? code - 48 : code >= 96 && code <= 105 ? code - 96 : -1;
  const key = names[e.key] || keys[code];
  let used = false;
  if (view === 'pair') { if (key === 'back') { exit(); used = true; } }
  else if (d >= 0) { if (channels.length) digit(d); used = true; }
  else if (digits && key === 'ok') { goToNumber(); used = true; }
  else if (digits && key === 'back') { clearDigits(); used = true; }
  else if (key) used = view === 'browse' ? browseKey(key) : watchKey(key);
  if (used) e.preventDefault();
});

// Puntatore del telecomando: clic su una riga, rotella per scorrere.
for (const id of ['groups', 'channels']) {
  $(id).addEventListener('click', (e) => {
    const row = e.target.closest('.row');
    if (!row) return;
    const i = Number(row.dataset.index);
    if (id === 'groups') { column = 'channels'; openGroup(i, playing && playing.id); if (groups[i].settings) browseKey('ok'); }
    else { column = id; selected = i; browseKey('ok'); }
  });
  $(id).addEventListener('wheel', (e) => { column = id; move(e.deltaY > 0 ? 3 : -3); }, { passive: true });
}
$('stage').addEventListener('click', () => { if (view === 'watch') watchKey('ok'); });
$('stage').addEventListener('wheel', (e) => { if (view === 'watch') zap(e.deltaY > 0 ? -1 : 1); }, { passive: true });

// Tasto Home: si libera la connessione, al ritorno si riprende.
document.addEventListener('visibilitychange', () => {
  if (document.hidden) { clearTimeout(zapTimer); close(); }
  else {
    // La TV può aver chiuso il servizio interno mentre l'app era nascosta.
    const again = () => { if (playing) { failures = 0; paused = false; say(''); open(playing); } };
    if (host) host.start().then(again, again); else again();
  }
});
window.addEventListener('resize', render);

const tick = () => { $('clock').textContent = new Date().toLocaleTimeString('it-IT', { hour: '2-digit', minute: '2-digit' }); };
tick();
setInterval(() => { tick(); render(); drawBar(); }, 30000);

// Liste cambiate dal telefono: si prendono i canali nuovi, senza fermare il video.
if (host) host.onchange = (change) => { if (change.lists) start(); };
if (host || token) start(); else pair();
''';
