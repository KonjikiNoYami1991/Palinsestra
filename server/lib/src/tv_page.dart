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
  <div id="bar-logo"><img id="bar-image" alt="" hidden><span id="bar-letters"></span></div>
  <div id="bar-main">
    <div class="line-top"><span id="bar-number"></span><h2 id="bar-name"></h2><span id="bar-tags"></span><span id="bar-clock"></span></div>
    <div class="line-now"><p id="bar-now"></p><p id="bar-left"></p></div>
    <div class="progress"><span id="bar-progress"></span></div>
    <p id="bar-next"></p>
  </div>
  <div id="bar-foot"><div id="bar-buttons"></div><p id="bar-hints"></p></div>
</section>
<section id="panel" hidden>
  <header><h1 id="panel-title"></h1><p id="panel-note"></p></header>
  <form id="panel-find"><input id="panel-input" aria-label="Che cosa cerchi?" placeholder="Canali, programmi, film e serie" autocomplete="off" maxlength="100"></form>
  <aside id="panel-side">
    <img id="panel-image" alt="" hidden>
    <h2 id="panel-about"></h2>
    <p id="panel-facts"></p>
    <p id="panel-text"></p>
  </aside>
  <div id="panel-list" role="listbox" tabindex="0"></div>
  <footer id="panel-hints"></footer>
</section>
<section id="guide" hidden>
  <header><h1 id="guide-title"></h1><div id="guide-buttons"></div><p id="guide-day"></p></header>
  <div id="guide-grid">
    <div id="guide-hours"></div>
    <div id="guide-rows"></div>
    <div id="guide-now"></div>
  </div>
  <p id="guide-none" role="status" hidden></p>
  <div id="guide-about" aria-live="polite">
    <h2 id="guide-name"></h2>
    <p id="guide-facts"></p>
    <p id="guide-text"></p>
  </div>
  <footer id="guide-hints"></footer>
</section>
<section id="ask" role="dialog" aria-modal="true" aria-labelledby="ask-title" aria-describedby="ask-text" hidden>
  <h2 id="ask-title"></h2>
  <p id="ask-text"></p>
  <div id="ask-list" class="active" role="listbox" aria-labelledby="ask-title" tabindex="0"></div>
</section>
<p id="digits" aria-live="assertive" hidden></p>
<p id="message" role="status" aria-live="polite" hidden></p>
<script src="tv/tv.js"></script>
<script src="tv/extra.js"></script>
<script src="tv/guide.js"></script>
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
/* Le iniziali finché il logo non c'è. */
span.logo { flex: none; display: flex; align-items: center; justify-content: center; border-radius: .6rem; background: rgba(255, 255, 255, .08); color: var(--soft); font-size: 1.8rem; font-weight: 700; }
/* Sotto ai loghi scuri. */
span.logo.light, #bar-logo.light { background: #dfe7e3; }
span.logo img { width: 100%; height: 100%; object-fit: contain; }
.active .row.selected span.logo { color: inherit; }
.icon { pointer-events: none; width: 1em; height: 1em; vertical-align: -.12em; fill: none; stroke: currentColor; stroke-width: 2.4; stroke-linecap: round; stroke-linejoin: round; }
.icon.full { fill: currentColor; stroke-width: 1; }
.row .progress { width: 9rem; }
.row.playing .name::before { content: ''; display: inline-block; margin-right: .8rem; border: solid transparent; border-width: .6rem 0 .6rem 1rem; border-left-color: var(--accent); }
.row.selected { border-color: var(--soft); }
#browse .active .row.selected { background: var(--accent); border-color: #fff; color: var(--on-accent); }
.active .row.selected .now, .active .row.selected .count, .active .row.selected .number { color: var(--on-accent); }
.active .row.selected .name::before { border-left-color: var(--on-accent); }
.progress { height: .6rem; border-radius: .3rem; background: rgba(255, 255, 255, .25); overflow: hidden; }
.progress span { display: block; height: 100%; width: 0; background: var(--accent); }
.active .row.selected .progress { background: rgba(6, 38, 29, .3); }
.active .row.selected .progress span { background: var(--on-accent); }
/* Barra sul video: entra ed esce con opacità e spostamento, i soli effetti che
   non pesano sul processore della TV. */
#bar { position: absolute; left: 0; right: 0; bottom: 0; padding: 9rem 4.8rem 2.7rem; display: grid; grid-template-columns: auto 1fr; gap: 1.6rem 2.8rem; align-items: center; background: linear-gradient(to top, rgba(8, 13, 11, .97) 55%, rgba(8, 13, 11, .8) 78%, transparent); transition: opacity .22s ease-out, transform .22s ease-out; }
#bar[hidden] { display: grid !important; opacity: 0; transform: translateY(2.5rem); visibility: hidden; pointer-events: none; transition: opacity .3s ease-in, transform .3s ease-in, visibility 0s .3s; }
@media (prefers-reduced-motion: reduce) { #bar, #bar[hidden] { transition: none; } }
#bar-logo { width: 15rem; height: 11rem; padding: 1.2rem; border-radius: 1.4rem; background: rgba(255, 255, 255, .1); display: flex; align-items: center; justify-content: center; }
#bar-logo img { max-width: 100%; max-height: 100%; object-fit: contain; }
#bar-letters { font-size: 4rem; font-weight: 700; color: var(--accent); }
#bar-main { min-width: 0; }
#bar .line-top, #bar .line-now { display: flex; align-items: baseline; gap: 1.6rem; }
#bar-number { font-size: 3rem; font-weight: 700; color: var(--accent); font-variant-numeric: tabular-nums; }
#bar-name { font-size: 3rem; line-height: 1.2; }
#bar-name, #bar-now, #bar-next { min-width: 0; overflow: hidden; white-space: nowrap; text-overflow: ellipsis; }
#bar-tags { flex: 1; min-width: max-content; display: flex; gap: .8rem; align-self: center; }
#bar-tags span { padding: .1rem 1rem; border-radius: .6rem; background: rgba(255, 255, 255, .14); font-size: 1.4rem; font-weight: 600; white-space: nowrap; }
#bar-tags .good { background: var(--accent); color: var(--on-accent); }
#bar-tags .live { background: #b3261e; color: #fff; }
#bar-clock { font-size: 2.2rem; font-variant-numeric: tabular-nums; }
#bar-now { flex: 1; font-size: 2rem; }
#bar-left, #bar-next { color: var(--soft); white-space: nowrap; }
#bar .progress { margin: .9rem 0; }
#bar-foot { grid-column: 1 / 3; display: flex; align-items: center; justify-content: space-between; gap: 2rem; }
#bar-buttons { flex: none; display: flex; gap: 1rem; }
#bar-buttons button { padding: .8rem 1.8rem; font: inherit; font-size: 1.6rem; color: inherit; background: rgba(255, 255, 255, .1); border: .25rem solid transparent; border-radius: 4rem; cursor: pointer; white-space: nowrap; }
#bar-buttons .selected { background: var(--accent); border-color: #fff; color: var(--on-accent); }
#bar-hints { min-width: 0; overflow: hidden; text-overflow: ellipsis; color: var(--soft); font-size: 1.5rem; white-space: nowrap; }
#panel { position: absolute; top: 0; left: 0; width: 100%; height: 100%; padding: 2.7rem 4.8rem; background: var(--bg); display: grid; grid-template: auto auto 1fr auto / 34rem 1fr; gap: 1.5rem 2.5rem; }
#panel header { grid-column: 1 / 3; display: flex; justify-content: space-between; align-items: baseline; gap: 2rem; }
#panel h1 { font-size: 2.25rem; color: var(--accent); overflow: hidden; white-space: nowrap; text-overflow: ellipsis; }
#panel-note, #panel-hints, #panel-facts { color: var(--soft); }
#panel-find { grid-column: 1 / 3; }
#panel-input { width: 100%; padding: 1.2rem 1.5rem; font: inherit; color: inherit; background: var(--row); border: .25rem solid var(--soft); border-radius: .8rem; }
#panel-input:focus { border-color: var(--accent); outline: none; }
#panel-side { grid-row: 3; overflow: hidden; display: flex; flex-direction: column; gap: 1.2rem; min-height: 0; }
#panel-image { max-width: 100%; max-height: 40rem; object-fit: contain; object-position: left top; border-radius: .8rem; }
#panel-text { overflow: hidden; font-size: 1.6rem; }
#panel-list { grid-row: 3; grid-column: 2; overflow: hidden; outline: none; min-height: 0; }
#panel.wide #panel-list { grid-column: 1 / 3; }
#panel-list .row { background: var(--row); }
#panel-list .count { flex: none; }
#panel-list .off .name, #panel-list .off .now { opacity: .55; }
#panel-list .active .row.moving, #panel-list .row.moving { outline: .4rem dashed #fff; outline-offset: -.9rem; }
#panel-hints { grid-row: 4; grid-column: 1 / 3; font-size: 1.5rem; }
.empty { padding: 2rem 0; color: var(--soft); }
#panel .active .row.selected, #ask .row.selected { background: var(--accent); border-color: #fff; color: var(--on-accent); }
#guide { position: absolute; top: 0; left: 0; width: 100%; height: 100%; padding: 2.7rem 4.8rem; background: var(--panel); display: grid; grid-template: auto 1fr 10rem auto / 100%; gap: 1.2rem; }
#guide header { display: flex; align-items: center; gap: 2.5rem; }
#guide h1 { flex: 1; min-width: 0; font-size: 2.25rem; color: var(--accent); overflow: hidden; white-space: nowrap; text-overflow: ellipsis; }
#guide-buttons { display: flex; gap: .8rem; }
#guide-buttons button { padding: .5rem 1.4rem; font: inherit; font-size: 1.5rem; color: inherit; background: var(--row); border: .25rem solid transparent; border-radius: .8rem; cursor: pointer; }
#guide-buttons .selected { background: var(--accent); border-color: #fff; color: var(--on-accent); }
#guide-day { color: var(--soft); }
#guide-grid { position: relative; min-height: 0; display: flex; flex-direction: column; }
#guide-hours { position: relative; height: 2.6rem; margin-left: 26rem; color: var(--soft); font-size: 1.5rem; font-variant-numeric: tabular-nums; }
#guide-hours span { position: absolute; }
#guide-rows { flex: 1; min-height: 0; }
.line { height: calc(100% / 7); padding-bottom: .5rem; display: flex; }
.line .head { width: 26rem; flex: none; padding-right: 1rem; display: flex; align-items: center; gap: 1rem; font-size: 1.6rem; }
.line .head .number { width: 4rem; flex: none; text-align: right; color: var(--soft); font-variant-numeric: tabular-nums; }
.line .head .logo { width: 5rem; height: 3.4rem; flex: none; object-fit: contain; }
.line .head .name { flex: 1; min-width: 0; overflow: hidden; white-space: nowrap; text-overflow: ellipsis; }
.line.current .head .name { color: var(--accent); font-weight: 700; }
.cells { position: relative; flex: 1; min-width: 0; }
.cell { position: absolute; top: 0; bottom: 0; display: flex; align-items: center; }
.cell { padding: 0 1rem; overflow: hidden; white-space: nowrap; background: var(--row); border: .2rem solid #0f1613; border-radius: .8rem; cursor: pointer; font-size: 1.6rem; }
.cell.none { background: rgba(29, 41, 37, .4); }
.cell.over { color: var(--soft); }
.cell.live { background: #2b433b; }
.cell.selected { background: var(--accent); border-color: #fff; color: var(--on-accent); }
#guide-now { position: absolute; top: 2.6rem; bottom: .5rem; left: calc(26rem + (100% - 26rem) * var(--at, 0)); width: .2rem; background: #fff; pointer-events: none; }
#guide-none { position: absolute; left: 50%; top: 46%; transform: translate(-50%, -50%); width: 84rem; padding: 2.5rem; border-radius: 1.2rem; background: var(--bg); border: .15rem solid var(--soft); white-space: pre-line; }
#guide-about { overflow: hidden; }
#guide-about h2, #guide-facts { overflow: hidden; white-space: nowrap; text-overflow: ellipsis; }
#guide-facts, #guide-hints { color: var(--soft); font-size: 1.5rem; }
#guide-text { font-size: 1.5rem; display: -webkit-box; -webkit-line-clamp: 2; -webkit-box-orient: vertical; overflow: hidden; }
#ask { position: absolute; left: 50%; top: 50%; transform: translate(-50%, -50%); width: 62rem; max-height: 92vh; overflow: hidden; padding: 2.5rem; border-radius: 1.2rem; background: var(--bg); border: .15rem solid var(--soft); box-shadow: 0 0 0 100vw rgba(0, 0, 0, .55); }
#ask-text { margin: 1rem 0 0; color: var(--soft); white-space: pre-line; max-height: 24rem; overflow: hidden; }
#ask-list { margin-top: 1.5rem; outline: none; }
#ask .row { height: 4.8rem; background: var(--row); overflow: hidden; white-space: nowrap; }
/* Scrivere: in alto, perché sotto si apre la tastiera della TV. */
#type { position: absolute; left: 50%; top: 9rem; transform: translateX(-50%); width: 90rem; padding: 2.5rem; border-radius: 1.2rem; background: var(--bg); border: .15rem solid var(--soft); box-shadow: 0 0 0 100vw rgba(0, 0, 0, .55); display: flex; flex-direction: column; gap: 1.4rem; }
#type input { width: 100%; padding: 1.2rem 1.5rem; font: inherit; color: inherit; background: var(--row); border: .25rem solid var(--soft); border-radius: .8rem; }
.type-buttons { display: flex; gap: 1rem; }
.type-buttons button { padding: .8rem 1.8rem; font: inherit; font-size: 1.6rem; color: inherit; background: var(--row); border: .25rem solid transparent; border-radius: .8rem; }
#type input:focus { border-color: var(--accent); outline: none; }
.type-buttons button:focus { background: var(--accent); border-color: #fff; color: var(--on-accent); outline: none; }
.type-help { color: var(--soft); font-size: 1.5rem; }
.type-help:empty { display: none; }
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
const ALL = 'Tutti i canali', GUIDE = '▦ Guida TV', MANAGE = '⚙ Gestisci';

// Memoria della TV: se è spenta si va avanti senza.
const store = {
  get(k) { try { return localStorage.getItem(k); } catch (e) { return null; } },
  set(k, v) { try { if (v === null) localStorage.removeItem(k); else localStorage.setItem(k, v); } catch (e) { /* pazienza */ } },
};

let token = host ? null : store.get(TOKEN);
let channels = [], groups = [], shown = [], numbered = false;
let group = 0, selected = 0, column = 'channels';
let playing = null;      // canale scelto, anche se deve ancora partire
let view = 'pair';       // pair, browse, watch, panel (extra.js), guide (guide.js)
let extra = null;        // le funzioni in più di un server: tv/ui/extra.js
let guide = null;        // la guida a griglia: tv/ui/guide.js
let previous = null;     // canale guardato prima di questo (tasto 0)
const programmes = new Map();

function element(tag, className, text) {
  const e = document.createElement(tag);
  if (className) e.className = className;
  if (text !== undefined) write(e, text);
  return e;
}

/// Simboli disegnati: nei caratteri della TV qualcuno manca, e al suo posto
/// uscirebbe un rettangolo vuoto. In un quadrato di 24; `true` = pieno.
const ICONS = {
  '☰': ['M3 6h18M3 12h18M3 18h18'],
  '▦': ['M3 4h18v16H3zM3 9.5h18M3 14.75h18M9 4v16'],
  '⇄': ['M4 8h16M16 4l4 4-4 4M20 16H4M8 12l-4 4 4 4'],
  '●': ['M12 5a7 7 0 1 0 0 14a7 7 0 1 0 0-14z', true],
  '▶': ['M6 4l14 8-14 8z', true],
  '★': ['M12 2.5l2.9 6.2 6.8.8-5 4.6 1.3 6.7-6-3.3-6 3.3 1.3-6.7-5-4.6 6.8-.8z', true],
  '☆': ['M12 2.5l2.9 6.2 6.8.8-5 4.6 1.3 6.7-6-3.3-6 3.3 1.3-6.7-5-4.6 6.8-.8z'],
  '⚙': ['M3 7h9M20 7h1M16 4a3 3 0 1 0 0 6a3 3 0 1 0 0-6zM3 17h1M12 17h9M8 14a3 3 0 1 0 0 6a3 3 0 1 0 0-6z'],
  '⇅': ['M8 20V4M4 8l4-4 4 4M16 4v16M12 16l4 4 4-4'],
  '✓': ['M4 12.5l5.5 5.5L20 6.5'],
  '←': ['M21 12H4M10 5l-7 7 7 7'],
  '→': ['M3 12h17M14 5l7 7-7 7'],
  '↑': ['M12 21V4M5 10l7-7 7 7'],
  '↓': ['M12 3v17M5 14l7 7 7-7'],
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

/// Mette [text] in [e], coi simboli disegnati.
function write(e, text) {
  const parts = String(text).split(SYMBOLS);
  if (parts.length === 1) { if (e.children.length || e.textContent !== parts[0]) e.textContent = parts[0]; return; }
  e.replaceChildren(...parts.filter(Boolean).map((p) => (ICONS[p] ? icon(p) : p)));
}

const initials = (name) => name.split(/[^\p{L}\p{N}]+/u).filter(Boolean).map((w) => w[0]).join('').slice(0, 2).toUpperCase();
/// Logo di un canale: nell'app lo scarica il servizio interno.
const pictureOf = (c) => (!c.logo ? '' : host ? host.logo(c.logo) : c.logo);
/// Vero se [image] sullo sfondo scuro si perde: fondo trasparente e buona
/// parte del disegno quasi nera. Le basta una copia piccola.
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
    // Le scritte bianche sul chiaro sparirebbero loro.
    return clear > 60 && dark > (dark + light) * .3 && white < dark * .5;
  } catch (e) { return false; } // immagine di un altro sito: non si può leggere
}

/// Le iniziali, e il logo al loro posto quando arriva.
function logoOf(c) {
  const e = element('span', 'logo', initials(c.name)), src = pictureOf(c);
  if (src) {
    const image = new Image();
    image.alt = '';
    if (host) image.crossOrigin = 'anonymous';
    image.onload = () => { e.classList.toggle('light', isDark(image)); e.replaceChildren(image); };
    image.src = src;
  }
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
        const got = await answer.json();
        token = got.token;
        if (token && extra) extra.paired(got.control);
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
    if (extra) { extra.ready(data.features); extra.vpn = !!data.vpn; }
    setChannels(data.channels);
    awaitGuide();
    if (view === 'pair') show('browse');
    // Solo dall'app: le liste che non si sono caricate.
    const problem = (data.errors || []).join(' ');
    // In «Gestisci» lo dicono già le righe delle liste.
    if (view === 'panel') { /* niente */ } else if (problem) say(problem, true, !channels.length);
    else if (!channels.length && host) say('Nessun canale da mostrare: apri «Gestisci» per aggiungere una lista o scegliere i gruppi.', false, true);
    else if (!channels.length) say(data.skipped ? 'I canali di queste playlist non si possono vedere sulla TV.' : 'Nessun canale: aggiungi una playlist dalla pagina del server.', false, true);
    else say('');
    retryTimer = setTimeout(start, channels.length ? 600000 : 10000);
  } catch (e) {
    if (!token && !host) return;
    // 503: il server si sta avviando. Chi guarda non va disturbato.
    // «Gestisci» serve anche se le liste non arrivano.
    if (host && !groups.length) setChannels([]);
    if (!channels.length) { if (host && view === 'pair') show('browse'); if (view !== 'panel') say(host ? 'Carico le liste…' : 'Aspetto il server…', false, true); }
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
  if (extra) groups = extra.groups(all).concat(groups);
  if (window.palinsestraManage) groups.unshift({ name: MANAGE, list: [], open: palinsestraManage.open });
  if (guide && all.length) groups.unshift({ name: GUIDE, list: [], open: openGuideOfAll });
  if (playing) playing = all.find((c) => c.id === playing.id) || playing;
  const same = groups.findIndex((g) => g.name === oldGroup);
  openGroup(same < 0 ? groups.findIndex((g) => g.name === ALL) : same, oldId);
}

/// Dalla voce in cima ai gruppi: la guida di tutti i canali.
function openGuideOfAll() {
  openGroup(groups.findIndex((g) => g.name === ALL), playing ? playing.id : store.get(LAST));
  column = 'channels';
  guide.open();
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
    e.append(element('span', 'name', g.name), element('span', 'count', g.open ? '' : g.list.length));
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
      e.append(element('span', 'number'), logoOf(c), text, progress);
    }
    const p = programmes.get(c.id);
    const now = p && p.now;
    e.querySelector('.number').textContent = numberOf(c);
    e.querySelector('.now').textContent = [now && now.title, c.geo && 'bloccato per Paese', c.variants && c.variants.length + ' versioni'].filter(Boolean).join(' · ');
    e.querySelector('.progress').style.visibility = now ? '' : 'hidden';
    e.querySelector('.progress span').style.width = percent(now);
    e.classList.toggle('playing', !!playing && playing.id === c.id);
    return e;
  });
  write($('hints'), column === 'groups'
    ? '↑ ↓ gruppo · OK o → canali · Indietro ' + (playing ? 'torna al video' : 'esce')
    : 'OK guarda · ← gruppi · numeri vai al canale · → ' + (extra && extra.active() ? 'che cosa c\'è, registra, preferiti · verde guida TV' : 'guida TV') + (extra && extra.vpn ? ' · giallo VPN' : '') + ' · Indietro ' + (playing ? 'torna al video' : 'esce'));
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

/// Appena aperte le liste la guida può essere ancora in arrivo: finché lo è
/// si richiede ciò che manca a schermo.
let waitTimer;
async function awaitGuide() {
  clearTimeout(waitTimer);
  let loading;
  try { loading = (await get('guide-state')).loading; } catch (e) { return; }
  for (const [id, p] of programmes) if (!p.now && !p.next) programmes.delete(id);
  if (view === 'browse') render();
  else if (playing && !playing.item) askProgrammes([playing]);
  if (loading) waitTimer = setTimeout(awaitGuide, 3000);
}

// ------------------------------------------------------------------ visione

let tried = new Set();   // varianti cadute da quando si guarda questo canale
let attempt = 0;         // cambia a ogni apertura: le risposte vecchie si ignorano
/// Che cosa ha scoperto il servizio di un canale che non parte.
let note = '';
let engine = null, zapTimer, startTimer, againTimer, failures = 0, paused = false;

function close() {
  attempt++;
  endProbes();
  clearTimeout(startTimer);
  clearTimeout(againTimer);
  if (engine) { try { engine.destroy(); } catch (e) { /* già chiuso */ } engine = null; }
  const video = $('stage').querySelector('video');
  if (video) {
    if (playing && playing.item) extra.progress(playing, video, true);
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
  hideBar();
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

function setVersion(channel, id) {
  const kept = Object.entries(chosen()).filter(([other]) => other !== channel.id).slice(-199);
  store.set(VARIANTS, JSON.stringify(Object.fromEntries(kept.concat([[channel.id, id]]))));
}
function nextVersion(channel) {
  const all = channel.variants;
  setVersion(channel, all[(versionOf(channel) + 1) % all.length].id);
  play(channel);
}

/// Passa a un canale. Il video parte un attimo dopo: chi scorre veloce non
/// apre una connessione per ogni canale saltato.
function play(channel) {
  if (playing && !playing.item && playing.id !== channel.id) previous = playing;
  stop();
  playing = channel;
  detour = null;
  tried = new Set();
  failures = 0;
  note = '';
  if (!channel.item) store.set(LAST, channel.id);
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
  if (channel.kind === 'file') return channel.item ? both('').concat(both(TS)) : both('');
  if (channel.kind === 'hls') return both(HLS);
  if (channel.kind === 'ts') return [native(TS, where.url), library];
  return [native('', where.url), native(HLS, where.url), library];
}

/// Dove si trova il video. Nell'app lo dice il servizio interno.
async function locate(channel, alive) {
  if (channel.item) {
    const found = channel.where(Math.floor(channel.at));
    channel.skip = found.skip || 0;
    if (!channel.kind) await sniff(channel, alive, found.url);
    return { url: found.url, relay: found.url };
  }
  if (host) {
    const found = await get('source?id=' + encodeURIComponent(channel.id) + (failures ? '&failed=1' : ''));
    if (found.note) note = found.note;
    channel.via = found.vpn;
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
async function sniff(channel, alive, url) {
  const probe = new AbortController();
  probes.push(probe);
  const r = await fetch(url || 'stream/' + encodeURIComponent(channel.id), { headers: { Authorization: 'Bearer ' + token }, signal: probe.signal });
  if (!alive()) return;
  if (!r.ok) throw new Error('http ' + r.status);
  const type = (r.headers.get('content-type') || '').toLowerCase();
  if (type.indexOf('mpegurl') >= 0) channel.kind = 'hls';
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
  engine = mpegts.createPlayer({ type: 'mpegts', isLive: !(playing && playing.item), url: new URL(url, location.href).href }, { enableWorker: false, lazyLoad: false, autoCleanupSourceBuffer: true });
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
    if (failures > 3) { say('«' + channel.name + '» non parte. ' + (note ? note + ' ' : '') + 'OK per riprovare, ' + (channel.variants ? '→ e «Versione» per un\'altra, ' : '') + '↑ ↓ per cambiare canale.', true, true); return; }
    say('Nessun segnale da «' + channel.name + '». Riprovo…', true, true);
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
    endProbes();
    clearTimeout(startTimer);
    say('');
  });
  if (channel.item) {
    // Si riprende da dove si era, anche dopo una caduta.
    video.addEventListener('loadedmetadata', () => { if (alive() && !channel.skip && channel.at > 10 && isFinite(video.duration) && channel.at < video.duration) video.currentTime = channel.at - 3; });
    video.addEventListener('timeupdate', () => { if (alive() && started && !video.seeking) extra.progress(channel, video); });
  }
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
  if (playing && playing.item) { showBar(); return; }
  if (!shown.length) return;
  const i = shown.findIndex((c) => playing && c.id === playing.id);
  play(shown[((i < 0 ? selected : i + step) + shown.length) % shown.length]);
}

let barTimer, action = -1;   // action: pulsante scelto nella barra, -1 = nessuno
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

/// Ciò che si può fare col canale: la freccia → porta qui, così non serve
/// sapere a memoria i tasti (né averli).
function actions() {
  const c = playing;
  if (!c || c.item) return [];
  const all = c.variants;
  return [
    ['▦ Guida TV', () => guide.open()],
    ['☰ Canali', openList],
    ...(all ? [['Versione ' + (versionOf(c) + 1) + ' di ' + all.length, () => { nextVersion(c); action = 2; showBar(); }]] : []),
    ...(extra ? extra.actions(c) : []),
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

/// Qualità vera dell'immagine, non quella promessa dal nome.
function quality(video) {
  const w = video ? video.videoWidth : 0, h = video ? video.videoHeight : 0;
  if (!w) return '';
  return w >= 3200 || h >= 2000 ? '4K' : w >= 1800 || h >= 1000 ? 'Full HD' : w >= 1200 || h >= 700 ? 'HD' : 'SD';
}

function drawBar() {
  if ($('bar').hidden || !playing) return;
  const c = playing, video = $('stage').querySelector('video'), tags = [];
  const image = $('bar-image'), logo = pictureOf(c);
  if (image.dataset.src !== logo) {
    image.dataset.src = logo;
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
    now = extra.clock(at) + (total ? ' di ' + extra.clock(total) : '') + (c.about ? '  ·  ' + c.about : '');
    if (total) left = 'mancano ' + extra.clock(Math.max(0, total - at));
    next = '';
    done = total ? Math.min(100, at / total * 100) + '%' : null;
    hints = '← → 30 secondi · CH+ CH− 10 minuti · OK pausa · Indietro all\'elenco';
  } else {
    const p = programmes.get(c.id) || {}, all = c.variants;
    if (all && all[versionOf(c)].name !== c.name) tags.push([all[versionOf(c)].name, '']);
    if ((all ? all[versionOf(c)] : c).geo) tags.push(['Bloccato per Paese', '']);
    if (extra && extra.active()) tags.push(...extra.tags(c));
    now = p.now ? hour(p.now.start) + '–' + hour(p.now.stop) + '  ' + p.now.title : c.groupName;
    if (p.now) left = 'ancora ' + Math.max(1, Math.round((Date.parse(p.now.stop) - Date.now()) / 60000)) + ' min';
    next = p.next ? 'Dopo, alle ' + hour(p.next.start) + ': ' + p.next.title : '';
    done = p.now ? percent(p.now) : null;
    hints = action < 0 ? '→ guida e comandi · ↑ ↓ canale · OK elenco' : 'OK conferma';
  }
  $('bar-number').textContent = c.item ? '' : numberOf(c);
  $('bar-name').textContent = c.name;
  $('bar-tags').replaceChildren(...tags.map(([text, kind]) => element('span', kind, text)));
  $('bar-now').textContent = now;
  $('bar-left').textContent = left;
  $('bar-next').textContent = next;
  $('bar-progress').parentNode.hidden = done === null;
  $('bar-progress').style.width = done || 0;
  $('bar-buttons').replaceChildren(...actions().map(([name], i) => {
    const e = element('button', i === action ? 'selected' : '', name);
    e.type = 'button';
    e.tabIndex = -1;
    e.dataset.action = i;
    return e;
  }));
  write($('bar-hints'), hints);
}
if (host) $('bar-image').crossOrigin = 'anonymous';
$('bar-image').onload = () => { $('bar-logo').classList.toggle('light', isDark($('bar-image'))); $('bar-image').hidden = false; $('bar-letters').hidden = true; };
$('bar-image').onerror = () => { $('bar-logo').classList.remove('light'); $('bar-image').hidden = true; $('bar-letters').hidden = false; };
$('bar-buttons').addEventListener('click', (e) => { const i = e.target.dataset.action; if (i !== undefined) { action = Number(i); barKey('ok'); } });

// -------------------------------------------------------------- telecomando

function show(name) {
  view = name;
  $('pair').hidden = name !== 'pair';
  $('browse').hidden = name !== 'browse';
  $('panel').hidden = name !== 'panel';
  $('guide').hidden = name !== 'guide';
  if (name === 'panel' || name === 'guide') hideBar();
  if (name === 'guide') guide.draw();
  if (name === 'browse') { hideBar(); render(); }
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
  const number = Number(digits), back = digits === '0';
  clearDigits();
  // Lo zero da solo torna al canale di prima.
  if (back && previous && view !== 'guide') { play(channels.find((c) => c.id === previous.id) || previous); return; }
  // Con più canali sullo stesso numero vince quello vero (LCN), poi quello
  // del gruppo in cui si è: in «Tutti i canali», il gruppo del canale scelto.
  const here = shown[selected] && shown[selected].groupName, same = shown.filter((x) => x.number === number);
  let c = numbered ? same.find((x) => x.lcn) || same.find((x) => x.groupName === here) || same[0] : shown[number - 1];
  if (!c && numbered) {
    c = channels.find((x) => x.number === number && x.lcn) || channels.find((x) => x.number === number);
    if (c) openGroup(0, c.id);
  }
  if (c && view === 'guide') guide.select(c); else if (c) play(c); else say('Nessun canale ' + number + '.');
}

function exit() {
  // Dentro l'app webOS; in un browser non c'è niente da chiudere.
  if (window.PalmSystem && PalmSystem.platformBack) PalmSystem.platformBack();
  else window.close();
}

const keys = {
  13: 'ok', 37: 'left', 38: 'up', 39: 'right', 40: 'down', 33: 'pageUp', 34: 'pageDown', 427: 'pageUp', 428: 'pageDown',
  461: 'back', 27: 'back', 8: 'back', 415: 'play', 19: 'pause', 179: 'toggle', 10252: 'toggle', 32: 'toggle', 413: 'stop', 178: 'stop', 457: 'info', 73: 'info',
  412: 'rewind', 417: 'forward', 458: 'guide', 403: 'red', 404: 'green', 405: 'yellow', 406: 'blue',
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
    case 'right':
      if (groups[group].open) groups[group].open();
      else if (column === 'channels' && extra && extra.active() && shown[selected]) extra.channel(shown[selected]);
      else if (column === 'channels' && shown[selected]) guide.open();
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
    case 'back': if (playing) show('watch'); else exit(); break;
    case 'stop': stop(); render(); break;
    default: return !!extra && extra.key(key);
  }
  return true;
}

function watchKey(key) {
  const video = $('stage').querySelector('video');
  if (playing && playing.item) {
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
  if (action >= 0 && !$('bar').hidden && barKey(key)) return true;
  switch (key) {
    case 'up': case 'pageUp': zap(1); break;
    case 'down': case 'pageDown': zap(-1); break;
    case 'ok':
      if (paused) togglePause(false);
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
  if (playing) selected = Math.max(0, shown.findIndex((c) => c.id === playing.id));
  show('browse');
}

document.addEventListener('keydown', (e) => {
  if (e.ctrlKey || e.altKey || e.metaKey) return;
  const code = e.keyCode;
  const d = code >= 48 && code <= 57 ? code - 48 : code >= 96 && code <= 105 ? code - 96 : -1;
  const key = names[e.key] || keys[code];
  let used = false;
  if (extra && extra.modal()) used = extra.choiceKey(key);
  else if (view === 'panel') used = extra.panelKey(key, e);
  else if (view === 'pair') { if (key === 'back') { exit(); used = true; } }
  else if (d >= 0) { if (channels.length) digit(d); used = true; }
  else if (digits && key === 'ok') { goToNumber(); used = true; }
  else if (digits && key === 'back') { clearDigits(); used = true; }
  else if (key) used = view === 'guide' ? guide.key(key) : view === 'browse' ? browseKey(key) : watchKey(key);
  if (used) e.preventDefault();
});

// Puntatore del telecomando: clic su una riga, rotella per scorrere.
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
window.addEventListener('resize', () => { render(); if (guide) guide.draw(); });

const tick = () => { $('clock').textContent = new Date().toLocaleTimeString('it-IT', { hour: '2-digit', minute: '2-digit' }); };
tick();
setInterval(() => { tick(); render(); drawBar(); if (guide) guide.draw(); }, 30000);

// Liste cambiate dal telefono: si prendono i canali nuovi, senza fermare il video.
if (host) host.onchange = async (change) => {
  if (window.palinsestraManage) palinsestraManage.changed(change);
  if (change.lists || change.vpn) await start();
  if (!change.vpn || !playing || view !== 'watch') return;
  // Chi guarda riparte solo se la sua strada è cambiata.
  const channel = playing, stream = channel.variants ? channel.variants[versionOf(channel)] : channel;
  const found = await get('source?id=' + encodeURIComponent(stream.id)).catch(() => null);
  if (found && playing === channel && found.vpn !== stream.via) { failures = 0; open(channel); }
};
if (host || token) start(); else pair();
''';

const tvExtraJs = r'''
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Tutto ciò che un server Palinsestra sa fare oltre a dare i canali:
// preferiti, guida di un canale, replay, registrazioni e regole, film e serie,
// ricerca, promemoria. Si aggancia a tv.js con `extra`; nell'app che fa da sé
// (`host`) non c'è un server, e queste voci non compaiono.
'use strict';
const CONTROL = 'palinsestra-tv-control';
const ME = 'Questa TV non può registrare. Chi amministra il server deve collegarla di nuovo, con il codice, da «Collega una TV».';

/// Che cosa permette il server (`null` = versione che non lo dice).
let features = null;

/// Richiesta al server. Con [control] vale il permesso di registrare.
async function ask(method, path, body, control) {
  if (host) return { status: 200, data: await host.ask(method, path, body) };
  const r = await fetch(path, {
    method,
    headers: { Authorization: 'Bearer ' + (control ? store.get(CONTROL) : token) },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const data = await r.json().catch(() => null);
  if (r.ok || (r.status === 409 && data && data.state)) return { status: r.status, data };
  if (control && r.status === 401) { store.set(CONTROL, null); throw new Error(ME); }
  throw new Error((data && data.message) || 'Il server risponde con un errore (' + r.status + ').');
}
const read = async (path, control) => (await ask('GET', path, undefined, control)).data;

/// Fa [action] e, se non riesce, dice perché.
async function attempted(action) {
  try { return await action(); } catch (e) { say(e instanceof TypeError ? 'Il server non risponde.' : e.message, true); return undefined; }
}

const day = (t) => new Date(t).toLocaleDateString('it-IT', { weekday: 'short', day: 'numeric', month: 'short' });
const moment = (t) => (new Date(t).toDateString() === new Date().toDateString() ? 'oggi' : day(t)) + ' ' + hour(t);
const clock = (s) => {
  s = Math.max(0, Math.floor(s));
  const two = (n) => String(n).padStart(2, '0'), h = Math.floor(s / 3600);
  return (h ? h + ':' + two(Math.floor(s / 60) % 60) : Math.floor(s / 60)) + ':' + two(s % 60);
};
const gb = (n) => (n >= 1e9 ? (n / 1e9).toFixed(1).replace('.', ',') + ' GB' : Math.round(n / 1e6) + ' MB');

// ---------------------------------------------------------------- finestre

// Una domanda con poche risposte, sopra a tutto (anche al video).
let choice = null;
/// [closed] dice che è stata chiusa, con o senza risposta.
function choose(title, text, options, selected, closed) {
  choice = { options, selected: selected || 0, closed };
  $('ask-title').textContent = title;
  $('ask-text').textContent = text || '';
  $('ask-text').hidden = !text;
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

// Pagine con un elenco, una sopra l'altra: Indietro torna a quella di prima.
// Una pagina ha: title, note, count(), row(i) (null = in arrivo), side(i),
// open(i), selected e, per la ricerca, find(testo). Facoltativi: placeholder,
// filter (la ricerca stringe l'elenco, anche con una lettera o nessuna),
// key(tasto) per tasti suoi, hints(), shown() quando ci si torna, closed(). Una
// riga può essere off (spenta) o moving.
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
  $('panel-input').value = p.text || '';
  $('panel-input').placeholder = p.placeholder || 'Canali, programmi, film e serie';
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
  if (!count) $('panel-list').append(element('p', 'empty', p.empty || 'Un momento…'));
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
  write($('panel-hints'), typing ? 'Scrivi e premi OK · ↓ risultati · Indietro torna' : p.hints ? p.hints() : 'OK apre · CH+ CH− pagina' + (p.find ? ' · ↑ in cima per scrivere' : '') + ' · Indietro torna');
  if (!typing) $('panel-list').focus();
}
$('panel-image').onerror = () => { $('panel-image').hidden = true; };

function panelKey(key, event) {
  const p = panel();
  if (document.activeElement === $('panel-input')) {
    // Cancellare una lettera non è «Indietro»; il resto lo usa la tastiera.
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
  if (text.length < 2 && !p.filter) { say('Scrivi almeno due lettere.'); return; }
  p.text = text;
  $('panel-list').focus();
  attempted(() => p.find(text));
}
/// Ridisegna solo se [p] è ancora la pagina aperta.
const redraw = (p) => { if (panel() === p) drawPanel(); };

// -------------------------------------------------- preferiti e promemoria

// Gli stessi dell'app, tenuti in comune dal server (`/sync`).
let shared = { rev: 0, state: { favorites: {}, reminders: {}, series: {} } };

async function loadShared() {
  const before = JSON.stringify(shared.state.favorites);
  shared = await read('sync');
  if (JSON.stringify(shared.state.favorites) !== before && channels.length) setChannels(channels);
}

/// Cambia lo stato in comune; se intanto l'ha cambiato un altro dispositivo
/// si riparte da ciò che c'è adesso.
async function changeShared(change) {
  let now = await read('sync');
  for (let i = 0; i < 5; i++) {
    change(now.state);
    const r = await ask('PUT', 'sync', now);
    now = r.data;
    if (r.status !== 409) { shared = now; if (channels.length) setChannels(channels); return; }
  }
  throw new Error('Il server è occupato: riprova.');
}

const isFavorite = (c) => Object.values(shared.state.favorites).some((l) => l.includes(c.id));

function toggleFavorite(c) {
  const on = !isFavorite(c);
  return attempted(async () => {
    await changeShared((s) => {
      if (on) {
        const name = Object.keys(s.favorites)[0] || 'Preferiti';
        s.favorites[name] = (s.favorites[name] || []).filter((x) => x !== c.id).concat(c.id);
      } else for (const name of Object.keys(s.favorites)) s.favorites[name] = s.favorites[name].filter((x) => x !== c.id);
    });
    say(on ? '«' + c.name + '» è tra i preferiti.' : '«' + c.name + '» non è più tra i preferiti.');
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
    say(on ? 'Te lo ricordo due minuti prima, se la TV è su Palinsestra.' : 'Promemoria tolto.');
  });
}

const reminded = new Set();
function checkReminders() {
  if (choice || document.hidden) return;
  for (const [key, r] of Object.entries(shared.state.reminders)) {
    const start = Date.parse(r.start), now = Date.now();
    if (reminded.has(key) || now < start - 120000 || now > start + 600000) continue;
    reminded.add(key);
    const c = channels.find((x) => x.id === r.channel);
    if (!c || (playing && playing.id === c.id)) continue;
    choose(r.title, (now < start ? 'Comincia alle ' : 'È cominciato alle ') + hour(r.start) + ' su ' + c.name + '.', [['Guarda', () => play(c)], ['Ignora', null]], 1);
    return;
  }
}

// --------------------------------------------------------------------- VPN

const VPN_LEVELS = { channel: 'Solo questo canale', group: 'Tutto il gruppo', playlist: 'Tutta la playlist' };

/// Da dove passa un canale, il suo gruppo o la sua playlist ([of]).
function chooseVpn(c, done, of) {
  of = of || 'channel';
  const path = 'tv/vpn?channel=' + encodeURIComponent(c.id) + '&of=' + of;
  attempted(async () => {
    const v = await read(path), names = new Map(v.profiles.map((p) => [p.id, p.name]));
    if (!v.profiles.length) { say('Nessuna VPN. Si aggiunge ' + (host ? 'da «Gestisci», alla voce VPN.' : 'dalla pagina del server.'), true); return; }
    if (!v.editable) { say('La VPN la sceglie chi amministra il server.', true); return; }
    const nameOf = (id) => names.get(id) || 'rete normale';
    const pick = (body) => () => attempted(async () => {
      await ask('PUT', path, body);
      if (done) done();
      // Chi guarda riparte dalla strada nuova.
      if (!host && playing && !playing.item) { failures = 0; open(playing); }
    });
    const options = [[(of === 'playlist' ? 'Come tutto il resto' : 'Come ' + (of === 'group' ? 'la playlist' : 'il gruppo')) + ' (' + nameOf(v.inherited) + ')', pick({ inherit: true })], ['Rete normale', pick({ vpn: null })]]
      .concat(v.profiles.map((p) => ['VPN ' + p.name, pick({ vpn: p.id })]));
    const now = !v.own ? 0 : v.vpn === null ? 1 : 2 + v.profiles.findIndex((p) => p.id === v.vpn);
    for (const level of v.levels) if (level !== of) options.push([VPN_LEVELS[level] + '…', () => chooseVpn(c, done, level)]);
    choose('Passa da…', (v.label || c.name) + ' · ' + VPN_LEVELS[of].toLowerCase() + (v.enabled ? '' : '\nLe VPN adesso sono spente: la scelta vale quando si riaccendono.'), options, now);
  });
}

// ----------------------------------------------- guida di un canale, replay

const canReplay = (c, p) => c.replayDays && Date.parse(p.start) < Date.now() && Date.parse(p.start) > Date.now() - c.replayDays * 86400000;
const isLive = (p) => Date.parse(p.start) <= Date.now() && Date.parse(p.stop) > Date.now();

let recordings = [];
async function loadRecordings() { recordings = await read('tv/recordings', !!store.get(CONTROL)); }
/// La registrazione, in programma o in corso, di quel programma.
const recordingOf = (c, p) => recordings.find((r) => r.channelId === c.id && (r.state === 'scheduled' || r.state === 'recording')
  && Math.abs(Date.parse(r.stop) - Date.parse(p.stop)) < 60000 && Date.parse(r.start) >= Date.parse(p.start) - 60000 && Date.parse(r.start) < Date.parse(p.stop));

function openGuide(c) {
  let list = [];
  const top = features.vpn ? 3 : 2;
  const p = {
    title: c.name,
    note: c.groupName,
    empty: '',
    count: () => top + list.length,
    row(i) {
      if (i === 0) return { key: 'preferito', name: isFavorite(c) ? '★ Togli dai preferiti' : '☆ Aggiungi ai preferiti' };
      if (i === 1) return { key: 'registra', name: '● Registra adesso…' };
      if (i < top) return { key: 'vpn', name: '⇄ Passa da…', right: 'VPN' };
      const x = list[i - top];
      const right = recordingOf(c, x) ? '● Si registra' : shared.state.reminders[reminderKey(c, x)] ? 'Promemoria' : isLive(x) ? 'In onda' : canReplay(c, x) ? 'Da rivedere' : '';
      return { key: x.start, name: x.title || '(senza titolo)', text: moment(x.start) + '–' + hour(x.stop), right, progress: isLive(x) ? parseFloat(percent(x)) / 100 : 0 };
    },
    side(i) {
      const x = list[i - top];
      return x ? { title: x.title, facts: moment(x.start) + '–' + hour(x.stop), text: x.description } : { image: pictureOf(c), title: c.name, text: list.length ? '' : p.about };
    },
    open(i) {
      if (i === 0) toggleFavorite(c).then(() => redraw(p));
      else if (i === 1) recordNow(c, () => redraw(p));
      else if (i < top) chooseVpn(c, () => redraw(p));
      else openProgramme(c, list[i - top], () => redraw(p));
    },
    about: 'Carico la guida…',
  };
  openPanel(p);
  attempted(async () => {
    const from = new Date(Date.now() - (c.replayDays || 0) * 86400000 - 3600000), to = new Date(Date.now() + 3 * 86400000);
    const [found] = await Promise.all([read('v1/channels/' + c.id + '/guide?from=' + from.toISOString() + '&to=' + to.toISOString()), loadRecordings().catch(() => {})]);
    list = found.filter((x) => x.stop && (Date.parse(x.stop) > Date.now() || canReplay(c, x)));
    p.about = list.length ? '' : 'Nessuna guida per questo canale.';
    const now = list.findIndex((x) => Date.parse(x.stop) > Date.now());
    if (p.selected === 0 && list.length) p.selected = top + Math.max(0, now);
    redraw(p);
  }).then(() => { if (p.about === 'Carico la guida…') { p.about = ''; redraw(p); } });
}

/// Scheda di un programma: tutto ciò che si può fare. [done] ridisegna chi
/// l'ha aperta.
function openProgramme(c, p, done) {
  const after = (work) => () => Promise.resolve(work()).then(() => { if (done) done(); });
  const live = isLive(p), over = Date.parse(p.stop) <= Date.now(), r = recordingOf(c, p), options = [];
  if (live) options.push(['Guarda', () => play(c)]);
  if (canReplay(c, p)) options.push([live ? 'Guarda dall\'inizio' : 'Rivedi', () => playReplay(c, p)]);
  if (!over) {
    if (r) options.push([r.state === 'recording' ? 'Ferma la registrazione' : 'Annulla la registrazione', after(() => endRecording(r))]);
    else options.push(['Registra', after(() => record({ channel: c.id, title: p.title, start: live ? undefined : p.start, stop: p.stop }))]);
    options.push(['Registra tutte le puntate', after(() => recordAlways(c, p.title))]);
  }
  if (!over && !live) options.push([shared.state.reminders[reminderKey(c, p)] ? 'Togli il promemoria' : 'Ricordamelo', after(() => toggleReminder(c, p))]);
  options.push(['Chiudi', null]);
  const about = p.description || '';
  choose(p.title || '(senza titolo)', c.name + ' · ' + moment(p.start) + '–' + hour(p.stop) + (about ? '\n' + (about.length > 400 ? about.slice(0, 400) + '…' : about) : ''), options);
}

function playReplay(c, p) {
  const start = Math.floor(Date.parse(p.start) / 1000), end = Math.floor(Date.parse(p.stop) / 1000);
  playItem({
    id: 'replay-' + c.id + '-' + start, name: p.title || c.name, about: 'Replay · ' + c.name + ' · ' + moment(p.start), total: end - start,
    // Non tutti gli archivi permettono di saltare: allora si riapre più avanti.
    where: (skip) => ({ url: 'replay/' + c.id + '?token=' + encodeURIComponent(token) + '&start=' + (start + skip) + '&end=' + end, skip }),
  });
}

// ------------------------------------------------- film, repliche, archivio

/// Guarda qualcosa che ha una fine. [item] ha name, about, where(secondi già
/// visti), e facoltativi kind, total, at (da dove riprendere), entry.
function playItem(item) {
  item.item = true;
  item.at = item.at || 0;
  item.groupName = item.about;
  item.back = view === 'panel' || view === 'guide' ? view : 'browse';
  play(item);
}

const position = (item, video) => (item.skip || 0) + (video.currentTime || 0);
const lengthOf = (item, video) => (isFinite(video.duration) && video.duration > 0 ? (item.skip || 0) + video.duration : item.total || 0);

function seekItem(item, video, step) {
  const to = Math.max(0, position(item, video) + step), total = lengthOf(item, video);
  if (total && to >= total - 5) return;
  const inside = to - (item.skip || 0);
  if (isFinite(video.duration) && video.seekable.length && inside >= 0) video.currentTime = inside;
  else if (item.where.length) { item.at = to; open(item); item.at = to; }
}

let savedAt = 0;
/// Ricorda dove si è arrivati, anche per riaprire dopo una caduta.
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
  // Il prossimo episodio compare in «Continua a guardare».
  const next = item.next && !(seen.entries.get(keyOf(item.next)) || {}).watched && item.next;
  if (next) changes.push({ ...next, position: 0, later: 1 });
  remember(changes);
}

// Film cominciati, visti e «La mia lista»: in comune tra i dispositivi.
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

const kinds = { movie: { name: 'Film', one: 'film' }, series: { name: 'Serie TV', one: 'serie' } };

function openCatalogue(kind) {
  let categories = null;
  const started = () => {
    const once = new Set();
    return [...seen.entries.values()].filter((x) => x.kind === kind && !x.watched).sort((a, b) => (a.at < b.at ? 1 : -1))
      .filter((x) => kind === 'movie' || (!once.has(x.seriesId) && once.add(x.seriesId)));
  };
  const saved = () => [...seen.list.values()].filter((x) => x.kind === kind).sort((a, b) => (a.at < b.at ? 1 : -1));
  const rows = () => [
    ...(started().length ? [['Continua a guardare', started().length, () => openTitles(kind, 'Continua a guardare', {}, started().map(titleOfEntry))]] : []),
    ...(saved().length ? [['La mia lista', saved().length, () => openTitles(kind, 'La mia lista', {}, saved().map((x) => ({ ...x, name: x.title })))]] : []),
    ['Cerca…', '', openSearch],
    ['Aggiunti di recente', '', () => openTitles(kind, 'Aggiunti di recente', { sort: 'added' })],
    ['Tutti', '', () => openTitles(kind, 'Tutti', {})],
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

/// Il film di una voce già vista, o la serie del suo episodio.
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
      p.note = total === 1 ? '1 titolo' : total.toLocaleString('it-IT') + ' titoli';
      p.empty = 'Nessun titolo.';
      redraw(p);
    }).then(() => { if (!pages.get(n).length) pages.delete(n); });
  }
  const p = {
    title: kinds[kind].name + ' · ' + title, count: () => total || 0,
    row(i) {
      const t = at(i);
      if (!t) { load(Math.floor(i / PAGE)); return null; }
      const s = seen.entries.get('movie/' + t.id);
      return { key: t.id, name: t.name, text: t.note || t.category, right: (kind === 'movie' && s && s.watched ? '✓ ' : '') + (t.year || ''), progress: kind === 'movie' && s && !s.watched && s.duration ? s.position / s.duration : 0 };
    },
    side(i) { const t = at(i); return t && { image: t.poster, title: t.name, facts: factsOf(t) }; },
    open(i) { openTitle(kind, at(i)); },
  };
  openPanel(p);
  load(0);
}
const factsOf = (t) => [t.year, t.genre || t.category, t.duration ? Math.round(t.duration / 60) + ' min' : '', t.rating ? 'voto ' + String(t.rating).replace('.', ',') : ''].filter(Boolean).join(' · ');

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
      where: () => ({ url: entry.kind + '/tv/' + encodeURIComponent(token) + '/' + entry.id + '.' + format }),
    });
  }
  function last() {
    const mine = [...seen.entries.values()].filter((x) => x.seriesId === t.id && x.kind === 'series').sort((a, b) => (a.at < b.at ? 1 : -1))[0];
    return (mine && !mine.watched && episodes().find((e) => e.id === mine.id)) || episodes().find((e) => !(seen.entries.get('series/' + e.id) || {}).watched) || episodes()[0];
  }
  function rows() {
    if (!d) return [];
    const inList = seen.list.has(kind + '/' + t.id);
    const list = { name: inList ? '★ Togli dalla mia lista' : '☆ Aggiungi alla mia lista', act: () => { remember([{ kind, id: t.id, title: t.name, format: d.format, year: d.year || undefined, rating: d.rating || undefined, removed: inList, ...base() }], 'list'); redraw(p); } };
    const old = seen.entries.get('movie/' + t.id);
    const resume = (s) => (s && !s.watched && s.position > 10 ? '▶ Riprendi da ' + clock(s.position) : '▶ Guarda');
    if (kind === 'movie') {
      return [
        { name: resume(old), act: () => start(null) },
        ...(old && !old.watched && old.position > 10 ? [{ name: 'Dall\'inizio', act: () => start(null, true) }] : []),
        { name: old && old.watched ? '✓ Segna da vedere' : 'Segna come visto', act: () => { remember([{ ...entryOf(null), position: 0, watched: !(old && old.watched) }]); redraw(p); } },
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
    side(i) { const e = rows()[i].episode; return { image: poster(), title: e ? e.title : t.name, facts: e ? '' : factsOf(d), text: (e && e.plot) || d.plot }; },
    open(i) { rows()[i].act(); },
  };
  openPanel(p);
  attempted(async () => { [d] = await Promise.all([read('tv/films/' + kind + '/' + t.id), loadSeen()]); redraw(p); }).then(() => { if (!d) { p.empty = 'Scheda non disponibile.'; redraw(p); } });
}

// ----------------------------------------------------------- registrazioni

/// Registrare è permesso solo alle TV collegate da chi amministra.
async function recorder(method, path, body) {
  if (!store.get(CONTROL)) throw new Error(ME);
  return (await ask(method, 'v1/' + path, body, true)).data;
}
const record = (body) => attempted(async () => { recordings = await recorder('POST', 'recordings', body); say('Il server registra «' + (body.title || 'il canale') + '».'); });
const recordAlways = (c, title) => attempted(async () => {
  await recorder('POST', 'rules', { text: title, match: 'exact', channelId: c.id });
  await loadRecordings();
  say('Il server registrerà ogni nuova puntata di «' + title + '» su ' + c.name + '.');
});
const endRecording = (r) => attempted(async () => {
  recordings = r.state === 'recording' ? await recorder('POST', 'recordings/' + r.id + '/stop') : await recorder('DELETE', 'recordings/' + r.id);
  say(r.state === 'recording' ? 'Fermata: la parte registrata resta.' : 'Registrazione annullata.');
});

function recordNow(c, done) {
  const now = (programmes.get(c.id) || {}).now, minutes = (n) => new Date(Date.now() + n * 60000).toISOString();
  const go = (stop, title) => () => record({ channel: c.id, title, stop }).then(() => { if (done) done(); });
  const mine = recordings.find((r) => r.channelId === c.id && r.state === 'recording');
  choose('Registra ' + c.name, '', [
    ...(mine ? [['Ferma «' + mine.title + '»', () => endRecording(mine).then(() => { if (done) done(); })]] : []),
    ...(now && Date.parse(now.stop) > Date.now() ? [['Fino alla fine di «' + now.title + '» (' + hour(now.stop) + ')', go(now.stop, now.title)]] : []),
    ['30 minuti', go(minutes(30))], ['Un\'ora', go(minutes(60))], ['2 ore', go(minutes(120))], ['3 ore', go(minutes(180))], ['Annulla', null],
  ]);
}

function openRecordings() {
  let rules = [];
  const states = { recording: '● In corso', scheduled: 'In programma', done: '', failed: 'Non riuscita' };
  const order = ['recording', 'scheduled', 'done', 'failed'];
  const sorted = () => [...recordings].sort((a, b) => order.indexOf(a.state) - order.indexOf(b.state) || (a.state === 'scheduled' ? 1 : -1) * (Date.parse(a.start) - Date.parse(b.start)));
  const p = {
    title: 'Registrazioni', empty: 'Un momento…', count: () => recordings.length + rules.length,
    row(i) {
      const r = sorted()[i];
      if (r) return { key: r.id, name: r.title, text: r.channel + ' · ' + moment(r.start) + '–' + hour(r.stop) + (r.bytes ? ' · ' + gb(r.bytes) : '') + (r.error ? ' · ' + r.error : ''), right: r.paused ? 'In pausa' : states[r.state] };
      const x = rules[i - recordings.length];
      return { key: x.id, name: 'Sempre: ' + x.text, text: (x.channel || 'Tutti i canali') + ' · in programma ' + x.planned, right: x.enabled ? 'Regola' : 'Regola spenta' };
    },
    open(i) {
      const r = sorted()[i], again = (work) => () => attempted(work).then(() => { redraw(p); });
      if (!r) {
        const x = rules[i - recordings.length];
        choose('Regola «' + x.text + '»', 'Registra ogni nuova puntata su ' + (x.channel || 'tutti i canali') + '.', [
          [x.enabled ? 'Spegni' : 'Accendi', again(async () => { rules = await recorder('PUT', 'rules/' + x.id, { ...x, enabled: !x.enabled }); await loadRecordings(); })],
          ['Elimina la regola', again(async () => { rules = await recorder('DELETE', 'rules/' + x.id); await loadRecordings(); })], ['Chiudi', null]]);
        return;
      }
      const remove = () => choose('Eliminare «' + r.title + '»?', 'Si elimina anche il file, per sempre.', [['Annulla', null], ['Elimina', again(async () => { recordings = await recorder('DELETE', 'recordings/' + r.id); say('Eliminata.'); })]]);
      choose(r.title, r.channel + ' · ' + moment(r.start) + (r.error ? '\n' + r.error : ''), [
        ...(r.state === 'done' ? [['Guarda', () => playItem({ id: 'rec-' + r.id, name: r.title, about: 'Registrata · ' + r.channel + ' · ' + moment(r.start), kind: /\.mp4$/.test(r.file || '') ? 'file' : 'ts', total: Math.round((Date.parse(r.stop) - Date.parse(r.start)) / 1000), where: () => ({ url: 'recordings/' + r.id + '?token=' + encodeURIComponent(token) }) })]] : []),
        ...(r.state === 'recording' ? [[r.paused ? 'Riprendi' : 'Pausa (questo tratto non resta)', again(async () => { recordings = await recorder('POST', 'recordings/' + r.id + (r.paused ? '/resume' : '/pause')); })]] : []),
        r.state === 'done' || r.state === 'failed' ? ['Elimina', remove] : [r.state === 'recording' ? 'Ferma' : 'Annulla la registrazione', () => endRecording(r).then(() => redraw(p))],
        ['Chiudi', null]]);
    },
  };
  openPanel(p);
  attempted(async () => {
    await loadRecordings();
    if (store.get(CONTROL)) rules = await recorder('GET', 'rules');
  }).then(() => { p.empty = 'Ancora niente. Si registra dalla guida di un canale: freccia destra sul canale.'; redraw(p); });
}

// ----------------------------------------------------------------- ricerca

function openSearch() {
  let rows = [];
  const p = {
    title: 'Cerca', empty: '', count: () => rows.length,
    row: (i) => rows[i], open: (i) => rows[i].act(),
    async find(text) {
      rows = [];
      p.empty = 'Cerco…';
      drawPanel();
      const words = text.toLowerCase().split(/\s+/), q = encodeURIComponent(text), films = features && features.films;
      const none = () => ({ titles: [] });
      const [shows, movies, series] = await Promise.all([
        read('v1/search?q=' + q),
        films ? read('tv/films/movie?limit=30&q=' + q).catch(none) : none(),
        films ? read('tv/films/series?limit=30&q=' + q).catch(none) : none(),
        loadRecordings().catch(() => {}),
      ]);
      const title = (kind) => (t) => ({ key: kind + t.id, name: t.name, text: t.category, right: kind === 'movie' ? 'Film' : 'Serie', act: () => openTitle(kind, t) });
      rows = [
        ...channels.filter((c) => words.every((w) => c.name.toLowerCase().includes(w))).slice(0, 20).map((c) => ({ key: c.id, name: c.name, text: c.groupName, right: 'Canale', act: () => play(c) })),
        ...movies.titles.map(title('movie')), ...series.titles.map(title('series')),
        ...shows.map((x) => ({ key: x.channelId + x.start, name: x.title, text: x.channel + ' · ' + moment(x.start) + '–' + hour(x.stop), right: 'In TV', act: () => { const c = channels.find((y) => y.id === x.channelId); if (c) openProgramme(c, x, () => redraw(p)); } })),
      ];
      p.empty = 'Nessun risultato per «' + text + '».';
      p.selected = 0;
      redraw(p);
    },
  };
  openPanel(p);
}

// ---------------------------------------------------------------- agganci

extra = {
  /// Voci in cima ai gruppi.
  groups(all) {
    if (!features) return [];
    const byId = new Map(all.map((c) => [c.id, c]));
    const lists = Object.entries(shared.state.favorites).map(([name, ids]) => ({ name: '★ ' + name, list: ids.map((id) => byId.get(id)).filter(Boolean) })).filter((g) => g.list.length);
    const page = (name, open) => ({ name, list: [], open });
    return [
      page('Cerca…', openSearch),
      ...(features.films ? [page('► Film', () => openCatalogue('movie')), page('► Serie TV', () => openCatalogue('series'))] : []),
      ...(features.recordings ? [page('● Registrazioni', openRecordings)] : []),
      ...lists,
    ];
  },
  /// Canali arrivati: [found] sono le possibilità dichiarate dal server.
  ready(found) { features = found || null; if (features) loadShared().catch(() => {}); },
  paired(control) { store.set(CONTROL, control || null); },
  active: () => !!features,
  /// Nell'app che fa da sé, di tutto questo c'è solo la scelta della VPN.
  vpn: false,
  channel: openGuide,
  key(name) {
    const c = view === 'watch' ? playing : view === 'browse' ? shown[selected] : view === 'guide' ? guide.channel() : null;
    if (!features) {
      if (name !== 'yellow' || !extra.vpn || !c) return false;
      chooseVpn(c);
      return true;
    }
    if (name === 'blue') { openSearch(); return true; }
    if (!c || c.item) return false;
    if (name === 'red') recordNow(c); else if (name === 'yellow') toggleFavorite(c).then(render); else return false;
    return true;
  },
  /// Pulsanti e etichette per la barra sul video.
  actions: (c) => (!features ? extra.vpn ? [['⇄ VPN', () => chooseVpn(c, showBar)]] : [] : [
    ...(features.recordings ? [['● Registra', () => recordNow(c)]] : []),
    [isFavorite(c) ? '★ Togli dai preferiti' : '☆ Preferito', () => toggleFavorite(c).then(showBar)],
    ['Programmi del canale', () => openGuide(c)],
    ...(features.vpn ? [['⇄ VPN', () => chooseVpn(c, showBar)]] : []),
  ]),
  tags: (c) => [
    ...(recordings.some((r) => r.channelId === c.id && r.state === 'recording') ? [['● REC', 'live']] : []),
    ...(isFavorite(c) ? [['★', '']] : []),
    ...(c.replayDays ? [['Replay', '']] : []),
  ],
  modal: () => !!choice,
  choiceKey,
  panelKey,
  redraw: drawPanel,
  /// Fine di un film o di una replica: si torna da dove si era partiti.
  closed(item) { if (item.back === 'panel' && panels.length) showPanel(); else show(item.back === 'guide' ? 'guide' : 'browse'); },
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
setInterval(() => { if (features && token && !document.hidden) loadShared().catch(() => {}); }, 300000);
''';

const tvGuideJs = r'''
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
      ? 'Da «Gestisci» (in cima ai gruppi) apri la lista e scrivi il link in «Guida TV».'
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
        head.append(element('span', 'number'), logoOf(c), element('span', 'name', c.name));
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
    write($('guide-hints'), button >= 0
      ? '← → scegli · OK conferma · ↓ torna ai canali · Indietro chiude'
      : '← → programma · OK ' + (canDo() ? 'che cosa farne' : 'guarda o dettagli') + ' · CH+ CH− pagina · numeri vai al canale · ↑ in cima per cambiare giorno · Indietro chiude');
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
''';
