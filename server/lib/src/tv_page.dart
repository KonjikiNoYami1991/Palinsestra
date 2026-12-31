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
<section id="info" aria-label="Info tecniche" hidden>
  <h2>Info tecniche</h2>
  <p id="info-name"></p>
  <dl id="info-rows"></dl>
  <p class="hint">Indietro chiude</p>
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
  <canvas id="ask-code" role="img" aria-label="Codice QR del link" hidden></canvas>
  <p id="ask-text"></p>
  <div id="ask-list" class="active" role="listbox" aria-labelledby="ask-title" tabindex="0"></div>
</section>
<p id="digits" aria-live="assertive" hidden></p>
<p id="message" role="status" aria-live="polite" hidden></p>
<script src="tv/tv.js"></script>
<script src="tv/qr.js"></script>
<script src="tv/extra.js"></script>
<script src="tv/guide.js"></script>
<script src="tv/probe.js"></script>
<script src="tv/info.js"></script>
</body>
</html>
''';

const tvCss = r'''
/* SPDX-License-Identifier: GPL-3.0-or-later */
:root { color-scheme: dark; --bg: #0f1613; --panel: rgba(15, 22, 19, .93); --row: #1d2925; --text: #f2f6f4; --soft: #b9c8c1; --accent: #7fdcc0; --on-accent: #06261d; --bad: #ffb8ad; }
/* Everything in proportion to the screen: 1rem = 16px on 1920. */
html { font-size: calc(100vw / 120); }
* { box-sizing: border-box; margin: 0; }
[hidden] { display: none !important; }
body { height: 100vh; overflow: hidden; background: #000; color: var(--text); font: 1.75rem/1.3 system-ui, sans-serif; }
#stage, #stage video { position: absolute; top: 0; left: 0; width: 100%; height: 100%; background: #000; }
.page { position: absolute; top: 0; left: 0; width: 100%; height: 100%; padding: 6rem 10rem; background: var(--bg); display: flex; flex-direction: column; justify-content: center; gap: 2.5rem; }
h1 { font-size: 3rem; }
#pair p { max-width: 80rem; }
#pair #pair-code { font-size: 9rem; font-weight: 700; letter-spacing: 1.5rem; color: var(--accent); }
/* 4% margin: some TVs cut off the edges. */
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
.row .text .name { display: flex; align-items: center; }
.row .text .name span:first-child { overflow: hidden; text-overflow: ellipsis; }
.drm { flex: none; margin-left: 1rem; padding: 0 .8rem; border: .2rem solid currentColor; border-radius: .5rem; font-size: 1.4rem; font-weight: 700; line-height: 1.5; }
.drm.yes { background: var(--text); border-color: var(--text); color: #0f1613; }
.line .head .drm { margin-left: 0; padding: 0 .5rem; font-size: 1.2rem; }
.row .number { width: 5.5rem; text-align: right; font-variant-numeric: tabular-nums; color: var(--soft); }
.row .logo { width: 6rem; height: 4rem; object-fit: contain; }
/* The initials until the logo is there. */
span.logo { flex: none; display: flex; align-items: center; justify-content: center; border-radius: .6rem; background: rgba(255, 255, 255, .08); color: var(--soft); font-size: 1.8rem; font-weight: 700; }
/* Under dark logos. */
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
/* Bar over the video: it comes and goes with opacity and movement, the only effects
   that do not weigh on the TV's processor. */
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
#bar-buttons { flex: none; display: flex; gap: .7rem; }
#bar-buttons button { padding: .8rem 1.3rem; font: inherit; font-size: 1.6rem; color: inherit; background: rgba(255, 255, 255, .1); border: .25rem solid transparent; border-radius: 4rem; cursor: pointer; white-space: nowrap; }
#bar-buttons .selected { background: var(--accent); border-color: #fff; color: var(--on-accent); }
#bar-hints { min-width: 0; overflow: hidden; text-overflow: ellipsis; color: var(--soft); font-size: 1.5rem; white-space: nowrap; }
#info { position: absolute; top: 2.7rem; left: 4.8rem; width: 48rem; padding: 1.6rem 2rem; border-radius: 1.2rem; background: rgba(8, 13, 11, .88); font-size: 1.5rem; cursor: pointer; }
#info h2 { font-size: 1.9rem; color: var(--accent); }
#info-name { margin-bottom: .8rem; overflow: hidden; white-space: nowrap; text-overflow: ellipsis; }
#info dl { display: grid; grid-template-columns: 15rem 1fr; gap: .25rem 1rem; }
#info dt, #info .none, #info .hint { color: var(--soft); }
#info dd { overflow-wrap: anywhere; font-variant-numeric: tabular-nums; }
#info .hint { margin-top: .8rem; }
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
#ask.link { width: 84rem; }
#ask.link #ask-text { max-height: 60rem; color: inherit; overflow-wrap: anywhere; user-select: text; }
#ask-code { float: right; width: 26rem; height: 26rem; margin: 1rem 0 1rem 2rem; border-radius: .8rem; image-rendering: pixelated; }
#ask-list { clear: both; margin-top: 1.5rem; outline: none; }
#ask .row { height: 4.8rem; background: var(--row); overflow: hidden; white-space: nowrap; }
/* Typing: at the top, because the TV's keyboard opens below. */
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

// Interface for TVs: channels, viewing and remote control. It is provided both by the server
// (`/tv`, which embeds it with tools/embed_tv.dart) and by the webOS app. No requests to the
// outside (logos aside) and texts written only with `textContent`. Cautious JavaScript: a TV's
// engine stays that of its webOS (Chromium 108 for webOS 24, 87 for webOS 22).
'use strict';
// Present only in the standalone app (tv/webos/app/host.js): it gives the address of the internal
// service in place of the server's.
const host = window.palinsestraHost || null;
const at = (path) => (host ? host.base : '') + path;
const $ = (id) => document.getElementById(id);
const TOKEN = 'palinsestra-tv-token', LAST = 'palinsestra-tv-last';
const ALL = 'Tutti i canali', GUIDE = '▦ Guida TV', MANAGE = '⚙ Gestisci';

// The TV's storage: if it is off we go on without it.
const store = {
  get(k) { try { return localStorage.getItem(k); } catch (e) { return null; } },
  set(k, v) { try { if (v === null) localStorage.removeItem(k); else localStorage.setItem(k, v); } catch (e) { /* never mind */ } },
};

let token = host ? null : store.get(TOKEN);
let channels = [], groups = [], shown = [], numbered = false;
let group = 0, selected = 0, column = 'channels';
let playing = null;      // chosen channel, even if it still has to start
let view = 'pair';       // pair, browse, watch, panel (extra.js), guide (guide.js)
let extra = null;        // the extra functions of a server: tv/ui/extra.js
let guide = null;        // the grid guide: tv/ui/guide.js
let info = null;         // technical information: tv/ui/info.js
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
function drmMark(c) { return c.drm ? element('span', 'drm ' + c.drm, c.drm === 'yes' ? 'DRM' : 'DRM?') : ''; }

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

/// Puts [text] in [e], with the drawn symbols.
function write(e, text) {
  const parts = String(text).split(SYMBOLS);
  if (parts.length === 1) { if (e.children.length || e.textContent !== parts[0]) e.textContent = parts[0]; return; }
  e.replaceChildren(...parts.filter(Boolean).map((p) => (ICONS[p] ? icon(p) : p)));
}

const initials = (name) => name.split(/[^\p{L}\p{N}]+/u).filter(Boolean).map((w) => w[0]).join('').slice(0, 2).toUpperCase();
/// Logo of a channel: in the app the internal service downloads it.
const pictureOf = (c) => (!c.logo ? '' : host ? host.logo(c.logo) : c.logo);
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
    // webOS may have closed the internal service: it is restarted and asked again.
    r = await ask().catch(() => null);
    if (!r || r.status === 401) { await host.start(); token = host.token; r = await ask(); }
  } else {
    r = await ask();
    if (r.status === 401) { token = null; store.set(TOKEN, null); stop(); pair(); throw new Error('unpaired'); }
  }
  if (!r.ok) throw new Error('http ' + r.status);
  return r.json();
}

// ----------------------------------------------------------------- linking

let pairingNow = false;
async function pair() {
  if (pairingNow) return;
  pairingNow = true;
  show('pair');
  $('pair-url').textContent = location.origin + '/admin';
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
      say('Il server non risponde. Riprovo…', true, true);
      await wait(5000);
    }
  }
  pairingNow = false;
  store.set(TOKEN, token);
  start();
}

// ---------------------------------------------------------------- channels

let retryTimer;
async function start() {
  clearTimeout(retryTimer);
  try {
    if (host) { await host.start(); token = host.token; }
    const data = await get('channels');
    numbered = data.numbered;
    if (extra) { extra.ready(data.features); extra.vpn = !!data.vpn; }
    setChannels(data.channels, data.playlists);
    awaitGuide();
    if (view === 'pair') show('browse');
    // Only from the app: the lists that did not load.
    const problem = (data.errors || []).join(' ');
    // In "Manage" the rows of the lists already say so.
    if (view === 'panel') { /* nothing */ } else if (problem) say(problem, true, !channels.length);
    else if (!channels.length && host) say('Nessun canale da mostrare: apri «Gestisci» per aggiungere una lista o scegliere i gruppi.', false, true);
    else if (!channels.length) say(data.skipped ? 'I canali di queste playlist non si possono vedere sulla TV.' : 'Nessun canale: aggiungi una playlist dalla pagina del server.', false, true);
    else say('');
    retryTimer = setTimeout(start, channels.length ? 600000 : 10000);
  } catch (e) {
    if (!token && !host) return;
    // 503: the server is starting. Whoever is watching must not be disturbed. "Manage" is needed
    // even if the lists do not arrive.
    if (host && !groups.length) setChannels([]);
    if (!channels.length) { if (host && view === 'pair') show('browse'); if (view !== 'panel') say(host ? 'Carico le liste…' : 'Aspetto il server…', false, true); }
    retryTimer = setTimeout(start, host ? 1000 : 5000);
  }
}

/// A playlist's "All", already in order: positions in [all], with the versions from all the groups
/// for a channel that is in more than one.
const listOfAll = (p, all) => p.channels.map((x) => (typeof x === 'number' ? all[x] : Object.assign({}, all[x.at], { variants: x.variants })));

function setChannels(all, playlists) {
  const oldGroup = groups[group] ? entryKey(groups[group]) : null;
  const oldId = shown[selected] ? shown[selected].id : store.get(LAST);
  channels = all;
  // With the digital terrestrial numbers "All channels" begins from those.
  const lcn = all.filter((c) => c.lcn).sort((a, b) => a.number - b.number);
  const byName = new Map();
  for (const c of all) {
    c.groupName = c.group.join(' › ') || 'Senza gruppo';
    if (!byName.has(c.groupName)) byName.set(c.groupName, []);
    byName.get(c.groupName).push(c);
  }
  // The playlist's groups have a key of their own: one may be called "All".
  groups = [...byName].map(([name, list]) => ({ key: 'g:' + name, name, list }));
  const lists = (playlists || []).filter((p) => p.channels.length), one = lists.length === 1 ? lists[0] : null;
  if (!one) groups.unshift(...lists.map((p) => ({ key: 'all:' + p.id, name: 'Tutti · ' + p.name, list: listOfAll(p, all), order: p.order })));
  // With a single playlist "All channels" is already its "All".
  groups.unshift({ key: ALL, name: ALL, list: one ? listOfAll(one, all) : (lcn.length ? lcn.concat(all.filter((c) => !c.lcn)) : all).filter((c) => !c.again), order: one ? one.order : null });
  if (extra) groups = extra.groups(all).concat(groups);
  if (window.palinsestraManage) groups.unshift({ name: MANAGE, list: [], open: palinsestraManage.open });
  if (guide && all.length) groups.unshift({ name: GUIDE, list: [], open: openGuideOfAll });
  const joined = playing && groups.reduce((found, g) => found || (entryKey(g) === oldGroup && g.list.find((c) => c.id === playing.id)), null);
  if (playing) playing = joined || all.find((c) => c.id === playing.id) || playing;
  const same = groups.findIndex((g) => entryKey(g) === oldGroup);
  openGroup(same < 0 ? groups.findIndex((g) => g.key === ALL) : same, oldId);
}

/// From the entry at the top of the groups: the guide of all the channels.
function openGuideOfAll() {
  openGroup(groups.findIndex((g) => g.key === ALL), playing ? playing.id : store.get(LAST));
  column = 'channels';
  guide.open();
}

/// Which entry of the group list this is, even with two equal names.
const entryKey = (g) => g.key || g.name;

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

function render() {
  if (view !== 'browse' || !groups.length) return;
  $('groups').classList.toggle('active', column === 'groups');
  $('channels').classList.toggle('active', column === 'channels');
  drawList($('groups'), groups.length, group, (i, old) => {
    const g = groups[i];
    const e = element('div', 'row');
    e.dataset.key = entryKey(g);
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
      const name = element('div', 'name');
      name.append(element('span', '', c.name), drmMark(c));
      text.append(name, element('div', 'now'));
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
    ? (groups[group].order && groups[group].order !== 'lcn' ? 'Ordine della TV (LCN): ' + (host ? '«Gestisci», la playlist, poi il Paese' : 'scegli il Paese dalla pagina del server') + ' · ' : '')
      + '↑ ↓ gruppo · OK o → canali · Indietro ' + (playing ? 'torna al video' : 'esce')
    : 'OK guarda · ← gruppi · numeri vai al canale · → ' + (extra && extra.active() ? 'che cosa c\'è, registra, preferiti, link · verde guida TV' : 'guida TV, link') + (extra && extra.vpn ? ' · giallo VPN' : '') + ' · Indietro ' + (playing ? 'torna al video' : 'esce'));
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

// ------------------------------------------------------------------ viewing

let tried = new Set();   // variants that went down since this channel has been watched
let attempt = 0;         // changes at every opening: old responses are ignored
/// What the service found out about a channel that does not start.
let note = '';
let engine = null, zapTimer, startTimer, againTimer, failures = 0, paused = false;

function close() {
  official = null;
  attempt++;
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

/// Switches to a channel. The video starts a moment later: whoever scrolls fast does not open a
/// connection for every skipped channel.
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
  const library = (video, alive) => withMpegts(video, where.relay, alive);
  if (channel.kind === 'file') return channel.item ? both('').concat(both(TS)) : both('');
  if (channel.kind === 'hls') return both(HLS);
  if (channel.kind === 'ts') return [native(TS, where.url), library];
  return [native('', where.url), native(HLS, where.url), library];
}

/// Where the video is. In the app the internal service says so.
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
    const e = new Error('http ' + r.status);
    e.official = answer.official;
    throw e;
  }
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
  if (stream.official) { offer(channel, stream.official); return; }
  const failed = () => {
    if (!alive()) return;
    close();
    if (!started && index + 1 < list.length) { open(channel, index + 1); return; }
    // Dropped while playing, or never started: a few more attempts, further and further apart, then
    // the choice is left to the viewer.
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
    // It resumes from where it was, after a drop too.
    video.addEventListener('loadedmetadata', () => { if (alive() && !channel.skip && channel.at > 10 && isFinite(video.duration) && channel.at < video.duration) video.currentTime = channel.at - 3; });
    video.addEventListener('timeupdate', () => { if (alive() && started && !video.seeking) extra.progress(channel, video); });
  }
  $('stage').append(video);
  startTimer = setTimeout(failed, 20000);
  watch(video, failed, alive, () => started);
  locate(stream, alive)
    .then((where) => {
      if (!alive()) return null;
      source = Object.assign({ kind: stream.kind, via: stream.via }, where);
      list = ways(stream, where);
      return list[Math.min(index, list.length - 1)](video, alive);
    })
    .then(() => { if (alive()) return video.play(); })
    .catch((e) => {
      if (!alive() || (e && e.name === 'AbortError')) return;
      if (e && e.official) { close(); offer(channel, e.official); return; }
      if (e && e.name === 'NotAllowedError') { clearTimeout(startTimer); say('Premi OK per far partire il video.', false, true); paused = true; return; }
      failed();
    });
}

/// Channel on YouTube or Twitch: it can only be watched with their player, hence in the official
/// app or in the browser. It opens with OK, not by itself: whoever scrolls through the channels
/// must not end up outside Palinsestra.
let official = null;
function offer(channel, o) {
  official = o;
  say('«' + channel.name + '» si guarda su ' + o.service + '. Premi OK per aprirlo: per tornare qui, riapri Palinsestra. (La VPN di Palinsestra lì non vale.)', false, true);
}
function openOfficial() {
  const o = official;
  if (!window.PalmServiceBridge) { window.open(o.url, '_blank', 'noopener'); return; }
  const launch = (id, params, otherwise) => {
    const bridge = new PalmServiceBridge();
    bridge.onservicecallback = (text) => {
      let done = false;
      try { done = JSON.parse(text).returnValue; } catch (e) { /* not open */ }
      if (!done) otherwise();
    };
    bridge.call('luna://com.webos.applicationManager/launch', JSON.stringify({ id, params }));
  };
  const browser = () => launch('com.webos.app.browser', { target: o.url }, () => say('Non riesco ad aprire ' + o.service + ' su questa TV.', true, true));
  // The YouTube app is on almost every TV; without it, or for the rest, the browser.
  if (o.video) launch('youtube.leanback.v4', { contentTarget: 'https://www.youtube.com/tv?v=' + o.video }, browser);
  else browser();
}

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
  const c = playing, technical = ['ⓘ Info tecniche', () => { info.toggle(); showBar(); }];
  if (!c) return [];
  if (c.item) return [technical];
  const all = c.variants;
  return [
    ['▦ Guida TV', () => guide.open()],
    ['☰ Canali', openList],
    ...(all ? [['Versione ' + (versionOf(c) + 1) + ' di ' + all.length, () => { nextVersion(c); action = 2; showBar(); }]] : []),
    ...(extra ? extra.actions(c) : []),
    technical,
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
    hints = '← → 30 secondi · CH+ CH− 10 minuti · OK pausa · ↑ info tecniche · Indietro all\'elenco';
  } else {
    const p = programmes.get(c.id) || {}, all = c.variants;
    if (all && all[versionOf(c)].name !== c.name) tags.push([all[versionOf(c)].name, '']);
    if ((all ? all[versionOf(c)] : c).geo) tags.push(['Bloccato per Paese', '']);
    const drm = all ? all[versionOf(c)].drm : c.drm;
    if (drm) tags.push([drm === 'yes' ? 'DRM: protetto' : 'DRM? Forse protetto', '']);
    if (extra && extra.active()) tags.push(...extra.tags(c));
    now = p.now ? hour(p.now.start) + '–' + hour(p.now.stop) + '  ' + p.now.title : c.groupName;
    if (p.now) left = 'ancora ' + Math.max(1, Math.round((Date.parse(p.now.stop) - Date.now()) / 60000)) + ' min';
    next = p.next ? 'Dopo, alle ' + hour(p.next.start) + ': ' + p.next.title : '';
    done = p.now ? percent(p.now) : null;
    hints = action < 0 ? '→ guida e comandi · ↑ ↓ canale · OK elenco' : actions().length > 8 ? '' : 'OK conferma';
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

/// First in the open group, then in the whole list.
function goToNumber() {
  const number = Number(digits), back = digits === '0';
  clearDigits();
  // Zero on its own goes back to the previous channel.
  if (back && previous && view !== 'guide') { play(channels.find((c) => c.id === previous.id) || previous); return; }
  // With several channels on the same number the real one (LCN) wins, then the one in the current
  // group: in "All channels", the group of the chosen channel.
  const here = shown[selected] && shown[selected].groupName, same = shown.filter((x) => x.number === number);
  let c = numbered ? same.find((x) => x.lcn) || same.find((x) => x.groupName === here) || same[0] : shown[number - 1];
  if (!c && numbered) {
    c = channels.find((x) => x.number === number && x.lcn) || channels.find((x) => x.number === number);
    if (c) openGroup(groups.findIndex((g) => g.key === ALL), c.id);
  }
  if (c && view === 'guide') guide.select(c); else if (c) play(c); else say('Nessun canale ' + number + '.');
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
    case 'back': if (playing) show('watch'); else exit(); break;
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
      if (official) openOfficial();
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
$('stage').addEventListener('click', () => { if (view === 'watch') watchKey('ok'); });
$('stage').addEventListener('wheel', (e) => { if (view === 'watch') zap(e.deltaY > 0 ? -1 : 1); }, { passive: true });

// Home key: the connection is freed, on return it resumes.
document.addEventListener('visibilitychange', () => {
  if (document.hidden) { clearTimeout(zapTimer); close(); }
  else {
    // The TV may have closed the internal service while the app was hidden.
    const again = () => { if (playing) { failures = 0; paused = false; say(''); open(playing); } };
    if (host) host.start().then(again, again); else again();
  }
});
window.addEventListener('resize', () => { render(); if (guide) guide.draw(); });

const tick = () => { $('clock').textContent = new Date().toLocaleTimeString('it-IT', { hour: '2-digit', minute: '2-digit' }); };
tick();
setInterval(() => { tick(); render(); drawBar(); if (guide) guide.draw(); }, 30000);

// Lists changed from the phone: the new channels are taken, without stopping the video.
if (host) host.onchange = async (change) => {
  if (window.palinsestraManage) palinsestraManage.changed(change);
  if (change.lists || change.vpn) await start();
  if (!change.vpn || !playing || view !== 'watch') return;
  // Whoever is watching restarts only if their route changed.
  const channel = playing, stream = channel.variants ? channel.variants[versionOf(channel)] : channel;
  const found = await get('source?id=' + encodeURIComponent(stream.id)).catch(() => null);
  if (found && playing === channel && found.vpn !== stream.via) { failures = 0; open(channel); }
};
if (host || token) start(); else pair();
''';

const tvExtraJs = r'''
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Everything a Palinsestra server can do besides giving the channels:
// favourites, a channel's guide, catch-up, recordings and rules, films and series, search,
// reminders. It hooks into tv.js with `extra`; in the standalone app (`host`) there is no server,
// and these entries do not appear.
'use strict';
const CONTROL = 'palinsestra-tv-control';
const ME = 'Questa TV non può registrare. Chi amministra il server deve collegarla di nuovo, con il codice, da «Collega una TV».';

/// What the server allows (`null` = version that does not say).
let features = null;

/// Request to the server. With [control] the recording permission applies.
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

/// Does [action] and, if it fails, says why.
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
// none), key(key) for keys of its own, hints(), shown() when you come back to it, closed(). A row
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
  if (text.length < 2 && !p.filter) { say('Scrivi almeno due lettere.'); return; }
  p.text = text;
  $('panel-list').focus();
  attempted(() => p.find(text));
}
/// Redraws only if [p] is still the open page.
const redraw = (p) => { if (panel() === p) drawPanel(); };

// ------------------------------------------------ favourites and reminders

// The same as the app's, kept in common by the server (`/sync`).
let shared = { rev: 0, state: { favorites: {}, reminders: {}, series: {} } };

async function loadShared() {
  const before = JSON.stringify(shared.state.favorites);
  shared = await read('sync');
  if (JSON.stringify(shared.state.favorites) !== before && channels.length) setChannels(channels);
}

/// Changes the shared state; if another device has changed it in the meantime it starts again from
/// what is there now.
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

/// Which way a channel, its group or its playlist goes ([of]).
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
      // Whoever is watching restarts from the new route.
      if (!host && playing && !playing.item) { failures = 0; open(playing); }
    });
    const options = [[(of === 'playlist' ? 'Come tutto il resto' : 'Come ' + (of === 'group' ? 'la playlist' : 'il gruppo')) + ' (' + nameOf(v.inherited) + ')', pick({ inherit: true })], ['Rete normale', pick({ vpn: null })]]
      .concat(v.profiles.map((p) => ['VPN ' + p.name, pick({ vpn: p.id })]));
    const now = !v.own ? 0 : v.vpn === null ? 1 : 2 + v.profiles.findIndex((p) => p.id === v.vpn);
    for (const level of v.levels) if (level !== of) options.push([VPN_LEVELS[level] + '…', () => chooseVpn(c, done, level)]);
    choose('Passa da…', (v.label || c.name) + ' · ' + VPN_LEVELS[of].toLowerCase() + (v.enabled ? '' : '\nLe VPN adesso sono spente: la scelta vale quando si riaccendono.'), options, now);
  });
}

/// A channel's link, even without starting it: it begins from the version being watched. Password
/// and token stay covered until asked for; the QR code contains the full link, so it only appears
/// then.
function showLink(c, done) {
  attempted(async () => {
    const { versions, provider } = await read('tv/link?channel=' + encodeURIComponent(c.id));
    if (!versions.length) { say('Il server non può inoltrare questo canale: il link lo vede solo chi ha il permesso.', true); return; }
    let i = Math.max(0, versions.findIndex((v) => c.variants && v.id === c.variants[versionOf(c)].id)), all = false;
    const draw = (selected) => {
      const v = versions[i], secret = [[v.url, v.hidden], [v.final, v.finalHidden]].some(([a, b]) => a && b && a !== b), open = all || !secret;
      const text = (versions.length > 1 ? 'Versione ' + (i + 1) + ' di ' + versions.length + ': ' + v.name + '\n\n' : '')
        + (open ? v.url : v.hidden)
        + (v.final ? '\n\nPorta a:\n' + (open ? v.final : v.finalHidden || v.final) : v.followed ? '\n\nNon rimanda ad altri indirizzi.' : '')
        + (provider ? '' : '\n\nÈ il link del server: quello del fornitore lo vede chi lo amministra.')
        + (open ? secret ? '\n\nContiene la password o il token: non mostrarlo a chi non conosci.' : '' : '\n\nI dati d\'accesso riconosciuti sono coperti.');
      const options = [];
      if (secret) options.push([all ? 'Copri di nuovo' : 'Mostra tutto, con il codice QR', () => { all = !all; draw(); }]);
      if (versions.length > 1) options.push(['Versione dopo', () => { i = (i + 1) % versions.length; draw(secret ? 1 : 0); }]);
      if (v.followed === false) options.push(['Dove porta?', () => attempted(async () => {
        Object.assign(v, (await read('tv/link?channel=' + encodeURIComponent(c.id) + '&follow=' + encodeURIComponent(v.id))).versions[i]);
        draw();
      })]);
      // On the TV there is nowhere to paste.
      if (!host && navigator.clipboard) options.push(['Copia il link intero', () => attempted(async () => { await navigator.clipboard.writeText(v.url); say('Link copiato.', true); })]);
      options.push(['Chiudi', done]);
      choose('Link di ' + c.name, text, options, Math.min(selected || 0, options.length - 1), { link: true, code: open ? v.url : '' });
    };
    draw();
  });
}

/// What can be done with a channel of the list when there is no server.
function channelMenu(c) {
  choose(c.name, c.groupName, [
    ['▦ Guida TV', () => guide.open()],
    ...(extra.vpn ? [['⇄ Passa da…', () => chooseVpn(c)]] : []),
    ['∞ Mostra link', () => showLink(c)],
  ]);
}

// ---------------------------------------------- a channel's guide, catch-up

const canReplay = (c, p) => c.replayDays && Date.parse(p.start) < Date.now() && Date.parse(p.start) > Date.now() - c.replayDays * 86400000;
const isLive = (p) => Date.parse(p.start) <= Date.now() && Date.parse(p.stop) > Date.now();

let recordings = [];
async function loadRecordings() { recordings = await read('tv/recordings', !!store.get(CONTROL)); }
/// The recording, scheduled or under way, of that programme.
const recordingOf = (c, p) => recordings.find((r) => r.channelId === c.id && (r.state === 'scheduled' || r.state === 'recording')
  && Math.abs(Date.parse(r.stop) - Date.parse(p.stop)) < 60000 && Date.parse(r.start) >= Date.parse(p.start) - 60000 && Date.parse(r.start) < Date.parse(p.stop));

function openGuide(c) {
  let list = [];
  const top = features.vpn ? 4 : 3;
  const p = {
    title: c.name,
    note: c.groupName,
    empty: '',
    count: () => top + list.length,
    row(i) {
      if (i === 0) return { key: 'preferito', name: isFavorite(c) ? '★ Togli dai preferiti' : '☆ Aggiungi ai preferiti' };
      if (i === 1) return { key: 'registra', name: '● Registra adesso…' };
      if (i === 2) return { key: 'link', name: '∞ Mostra link' };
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
      else if (i === 2) showLink(c);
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

/// Page of a programme: everything that can be done. [done] redraws whoever opened it.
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
    // Not all archives allow seeking: then it is reopened further on.
    where: (skip) => ({ url: 'replay/' + c.id + '?token=' + encodeURIComponent(token) + '&start=' + (start + skip) + '&end=' + end, skip }),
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

// -------------------------------------------------------------- recordings

/// Recording is only allowed for TVs linked by the administrator.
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
  choose('Registra ' + c.name, c.drm === 'yes' ? 'È protetto da DRM: non si può registrare.' : c.drm ? 'Potrebbe essere protetto da DRM: in quel caso non si registra.' : '', [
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
      return { key: x.id, name: 'Sempre: ' + (x.label || x.text), text: (x.channel || 'Tutti i canali') + ' · in programma ' + x.planned, right: x.enabled ? 'Regola' : 'Regola spenta' };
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

// ------------------------------------------------------------------ search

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
      page('Cerca…', openSearch),
      ...(features.films ? [page('► Film', () => openCatalogue('movie')), page('► Serie TV', () => openCatalogue('series'))] : []),
      ...(features.recordings ? [page('● Registrazioni', openRecordings)] : []),
      ...lists,
    ];
  },
  /// Channels arrived: [found] are the possibilities declared by the server.
  ready(found) { features = found || null; if (features) loadShared().catch(() => {}); },
  paired(control) { store.set(CONTROL, control || null); },
  active: () => !!features,
  /// In the standalone app, of all this there is only the choice of the VPN.
  vpn: false,
  channel: (c) => (features ? openGuide(c) : channelMenu(c)),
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
  /// Buttons and labels for the bar over the video.
  actions: (c) => (!features ? extra.vpn ? [['⇄ VPN', () => chooseVpn(c, showBar)], link(c)] : [link(c)] : [
    ...(features.recordings ? [['● Registra', () => recordNow(c)]] : []),
    [isFavorite(c) ? '★ Preferito' : '☆ Preferito', () => toggleFavorite(c).then(showBar)],
    ['Programmi', () => openGuide(c)],
    ...(features.vpn ? [['⇄ VPN', () => chooseVpn(c, showBar)]] : []),
    link(c),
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
  /// End of a film or a catch-up: back to where you started from.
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

// Grid TV guide: the channels of the open group by the hours. It works with the server and without
// (the standalone app). The selection is a channel and a time: going up and down you stay at the
// same time. At the top, the buttons to change the time:
// so arrows, OK and Back are enough even on remote controls without coloured keys.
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
  // Six-hour pieces: key "channel@piece" → { at, list }.
  let blocks = new Map();
  let origin = null;   // { sources, loading }: where the guide comes from
  const keyOf = (c, b) => c.id + '@' + b;

  const canDo = () => !!extra && extra.active();
  /// How far back and forward it makes sense to go: without a server the TV only keeps the nearby
  /// hours in memory.
  const limit = (t) => Math.max(Date.now() - (canDo() ? 7 * 24 : 4) * HOUR, Math.min(Date.now() + (canDo() ? 14 * 24 : 36) * HOUR, t));

  function listOf(c) {
    const found = new Map();
    for (let b = Math.floor(start / BLOCK) - 1; b <= Math.floor((start + SPAN) / BLOCK) + 1; b++) {
      for (const p of (blocks.get(keyOf(c, b)) || { list: [] }).list) found.set(p.start, p);
    }
    const list = [...found.values()].sort((a, b) => a.from - b.from);
    // Whoever does not say when it ends lasts until the next programme.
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
        // Marked right away, so they are not asked for twice; if it goes wrong, retry.
        for (const c of missing) blocks.set(keyOf(c, b), { at: now, list: (blocks.get(keyOf(c, b)) || { list: [] }).list });
        try {
          const found = await get('guide?ids=' + missing.map((c) => c.id).join(',') + '&from=' + new Date(b * BLOCK).toISOString() + '&to=' + new Date((b + 1) * BLOCK).toISOString());
          for (const c of missing) {
            const list = (found[c.id] || []).map((p) => Object.assign(p, { from: Date.parse(p.start) }));
            // Just switched on, the TV is still reading the guide.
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

  /// An empty grid says why, and what to do.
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

  /// As long as the guide is loading we come back to look.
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
        head.append(element('span', 'number'), logoOf(c), element('span', 'name', c.name), drmMark(c));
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
    $('guide-facts').textContent = c ? c.name + ' · ' + (c.drm === 'yes' ? 'protetto (DRM), non si registra · ' : c.drm ? 'forse protetto (DRM) · ' : '') + (p ? hour(p.from) + '–' + hour(p.to) : hour(cursor)) : '';
    $('guide-text').textContent = (p && p.description) || '';
    write($('guide-hints'), button >= 0
      ? '← → scegli · OK conferma · ↓ torna ai canali · Indietro chiude'
      : '← → programma · OK ' + (canDo() ? 'che cosa farne' : 'guarda o dettagli') + ' · CH+ CH− pagina · numeri vai al canale · ↑ in cima per cambiare giorno · Indietro chiude');
    load();
  }

  /// Takes the selection to time [t], moving the visible hours if needed.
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
    // A long programme begun before the visible hours: stop there.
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
    /// Opens the grid on the chosen channel (or on the one being watched).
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
    /// Number typed with the remote control: the selection goes to that channel.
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

const tvProbeJs = r'''
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Reads from the stream what a TV's player does not say: codec, profile, HDR, audio channels and
// language, bitrate. It only reads bytes, no network: the caller brings the first piece of a
// segment or the HLS playlist.
'use strict';
const probe = (() => {
  const H264 = { 66: 'Baseline', 77: 'Main', 88: 'Extended', 100: 'High', 110: 'High 10', 122: 'High 4:2:2', 244: 'High 4:4:4' };
  const HEVC = { 1: 'Main', 2: 'Main 10', 3: 'Main Still Picture', 4: 'Range Extensions' };
  const AAC = { 1: 'Main', 2: 'LC', 5: 'HE', 29: 'HE v2', 42: 'xHE' };
  const curve = (n) => (n === 16 ? 'HDR10 (PQ)' : n === 18 ? 'HLG' : n === 1 || n === 6 || n === 13 || n === 14 || n === 15 ? 'no (SDR)' : undefined);

  /// Bit reader; it removes the bytes added so as not to imitate a start code (00 00 03).
  function bits(data, from, to) {
    const b = [];
    for (let i = from; i < to; i++) if (!(data[i] === 3 && i >= from + 2 && !data[i - 1] && !data[i - 2])) b.push(data[i]);
    let at = 0;
    const u = (n) => { let v = 0; for (; n > 0; n--, at++) { if (at >= b.length * 8) throw new Error('fine'); v = v * 2 + ((b[at >> 3] >> (7 - (at & 7))) & 1); } return v; };
    const ue = () => { let z = 0; while (!u(1)) if (++z > 32) throw new Error('ue'); return Math.pow(2, z) - 1 + u(z); };
    const se = () => { const v = ue(); return v % 2 ? (v + 1) / 2 : -v / 2; };
    return { u, ue, se, skip: (n) => { at += n; } };
  }

  /// Part common to the H.264 and HEVC VUIs, up to the colours.
  function colours(r, out) {
    if (r.u(1) && r.u(8) === 255) r.skip(32);  // aspect ratio
    if (r.u(1)) r.skip(1);                     // overscan
    if (r.u(1)) {
      r.skip(4);
      if (r.u(1)) { r.skip(8); out.hdr = curve(r.u(8)); r.skip(8); }
    }
    if (r.u(1)) { r.ue(); r.ue(); }            // colour position
  }

  function h264(data, from, to) {
    const r = bits(data, from + 1, to), out = { video: 'H.264' };
    const profile = r.u(8);
    const narrow = r.u(8) & 0x40;
    out.profile = (profile === 66 && narrow ? 'Constrained ' : '') + (H264[profile] || 'profilo ' + profile) + ', livello ' + (r.u(8) / 10).toFixed(1);
    try {
      r.ue();
      let chroma = 1;
      if ([100, 110, 122, 244, 44, 83, 86, 118, 128].includes(profile)) {
        chroma = r.ue();
        if (chroma === 3) r.skip(1);
        r.ue(); r.ue(); r.skip(1);
        if (r.u(1)) for (let i = 0; i < (chroma === 3 ? 12 : 8); i++) if (r.u(1)) {
          for (let j = 0, last = 8, next = 8; j < (i < 6 ? 16 : 64); j++) { if (next) next = (last + r.se() + 256) % 256; if (next) last = next; }
        }
      }
      r.ue();
      const order = r.ue();
      if (order === 0) r.ue();
      else if (order === 1) { r.skip(1); r.se(); r.se(); for (let n = r.ue(); n > 0; n--) r.se(); }
      r.ue(); r.skip(1);
      const w = (r.ue() + 1) * 16, map = r.ue() + 1, whole = r.u(1);
      if (!whole) r.skip(1);
      r.skip(1);
      let x = 0, y = 0;
      if (r.u(1)) { x = r.ue() + r.ue(); y = r.ue() + r.ue(); }
      out.width = w - x * (chroma === 1 || chroma === 2 ? 2 : 1);
      out.height = map * 16 * (2 - whole) - y * (chroma === 1 ? 2 : 1) * (2 - whole);
      out.interlaced = !whole;
      if (r.u(1)) {
        colours(r, out);
        if (r.u(1)) { const unit = r.u(32), scale = r.u(32); if (unit) out.fps = scale / unit / 2; }
      }
    } catch (e) { /* what has been read stays */ }
    return out;
  }

  function hevc(data, from, to) {
    const r = bits(data, from + 2, to), out = { video: 'HEVC' };
    try {
      r.skip(4);
      const layers = r.u(3);
      r.skip(1);
      r.skip(3);
      const profile = r.u(5);
      r.skip(32 + 48);
      out.profile = (HEVC[profile] || 'profilo ' + profile) + ', livello ' + (r.u(8) / 30).toFixed(1);
      const has = [];
      for (let i = 0; i < layers; i++) has.push([r.u(1), r.u(1)]);
      if (layers) r.skip(2 * (8 - layers));
      for (const [p, l] of has) r.skip((p ? 88 : 0) + (l ? 8 : 0));
      r.ue();
      const chroma = r.ue();
      if (chroma === 3) r.skip(1);
      let w = r.ue(), h = r.ue();
      if (r.u(1)) { const k = chroma === 1 || chroma === 2 ? 2 : 1, v = chroma === 1 ? 2 : 1; w -= k * (r.ue() + r.ue()); h -= v * (r.ue() + r.ue()); }
      out.width = w;
      out.height = h;
      r.ue(); r.ue();
      const poc = r.ue() + 4;
      for (let i = r.u(1) ? 0 : layers; i <= layers; i++) { r.ue(); r.ue(); r.ue(); }
      for (let i = 0; i < 6; i++) r.ue();
      if (r.u(1) && r.u(1)) for (let s = 0; s < 4; s++) for (let m = 0; m < 6; m += s === 3 ? 3 : 1) {
        if (!r.u(1)) { r.ue(); continue; }
        if (s > 1) r.se();
        for (let i = 0; i < Math.min(64, 1 << (4 + (s << 1))); i++) r.se();
      }
      r.skip(2);
      if (r.u(1)) { r.skip(8); r.ue(); r.ue(); r.skip(1); }
      const sets = r.ue(), sizes = [];
      for (let i = 0; i < sets; i++) {
        if (i && r.u(1)) {
          r.skip(1); r.ue();
          let n = 0;
          for (let j = 0; j <= sizes[i - 1]; j++) if (r.u(1) || r.u(1)) n++;
          sizes.push(n);
        } else {
          const n = r.ue() + r.ue();
          if (n > 32) throw new Error('rps');
          for (let j = 0; j < n; j++) { r.ue(); r.skip(1); }
          sizes.push(n);
        }
      }
      if (r.u(1)) for (let n = r.ue(); n > 0; n--) r.skip(poc + 1);
      r.skip(2);
      if (r.u(1)) {
        colours(r, out);
        r.skip(3);
        if (r.u(1)) { r.ue(); r.ue(); r.ue(); r.ue(); }
        if (r.u(1)) { const unit = r.u(32), scale = r.u(32); if (unit) out.fps = scale / unit; }
      }
    } catch (e) { /* what has been read stays */ }
    return out;
  }

  /// Looks for the description of the video (SPS) among the bytes of [d].
  function picture(d, type) {
    for (let i = 0; i + 8 < d.length; i++) {
      if (d[i] || d[i + 1] || d[i + 2] !== 1) continue;
      const n = i + 3;
      if (type === 2) {
        if (d[n] !== 0xb3) continue;
        const rate = [0, 24000 / 1001, 24, 25, 30000 / 1001, 30, 50, 60000 / 1001, 60][d[n + 4] & 15];
        return { video: 'MPEG-2', width: (d[n + 1] << 4) | (d[n + 2] >> 4), height: ((d[n + 2] & 15) << 8) | d[n + 3], fps: rate || undefined, hdr: 'no (SDR)' };
      }
      if (type === 0x1b ? (d[n] & 31) !== 7 : ((d[n] >> 1) & 63) !== 33) continue;
      let end = n + 4;
      while (end + 2 < d.length && !(d[end] === 0 && d[end + 1] === 0 && d[end + 2] <= 1)) end++;
      return type === 0x1b ? h264(d, n, end + 2 < d.length ? end : d.length) : hevc(d, n, end + 2 < d.length ? end : d.length);
    }
    return null;
  }

  function sound(d, type) {
    for (let i = 0; i + 8 < d.length; i++) {
      if (type === 0x0f && d[i] === 0xff && (d[i + 1] & 0xf6) === 0xf0) {
        const n = ((d[i + 2] & 1) << 2) | (d[i + 3] >> 6);
        return { audio: 'AAC ' + (AAC[(d[i + 2] >> 6) + 1] || ''), channels: n === 7 ? 8 : n || undefined };
      }
      if ((type === 3 || type === 4) && d[i] === 0xff && (d[i + 1] & 0xe0) === 0xe0) {
        const layer = 4 - ((d[i + 1] >> 1) & 3);
        return { audio: 'MPEG layer ' + layer, channels: d[i + 3] >> 6 === 3 ? 1 : 2 };
      }
      if ((type === 0x81 || type === 0x87) && d[i] === 0x0b && d[i + 1] === 0x77) {
        const many = [2, 1, 2, 3, 3, 4, 4, 5];
        if (d[i + 5] >> 3 > 10) return { audio: 'Dolby Digital Plus', channels: many[(d[i + 4] >> 1) & 7] + (d[i + 4] & 1) };
        const mode = d[i + 6] >> 5, r = bits(d, i + 6, i + 8);
        r.skip(3);
        if ((mode & 1) && mode !== 1) r.skip(2);
        if (mode & 4) r.skip(2);
        if (mode === 2) r.skip(2);
        return { audio: 'Dolby Digital', channels: many[mode] + r.u(1) };
      }
    }
    return null;
  }

  const SOUNDS = { 3: 'MPEG audio', 4: 'MPEG audio', 0x0f: 'AAC', 0x11: 'AAC', 0x81: 'Dolby Digital', 0x87: 'Dolby Digital Plus' };
  const PICTURES = { 1: 'MPEG-1', 2: 'MPEG-2', 0x1b: 'H.264', 0x24: 'HEVC' };

  function ts(d) {
    let start = 0;
    while (start < 188 * 3 && !(d[start] === 0x47 && d[start + 188] === 0x47 && d[start + 376] === 0x47)) start++;
    if (d[start] !== 0x47 || d[start + 188] !== 0x47) return null;
    let pmt = -1, map = null, first = null, last = null;
    const parts = {}, sizes = {};
    for (let p = start; p + 188 <= d.length; p += 188) {
      if (d[p] !== 0x47) break;
      const pid = ((d[p + 1] & 31) << 8) | d[p + 2], begins = d[p + 1] & 64, extra = (d[p + 3] >> 4) & 3;
      let at = p + 4;
      if (extra & 2) {
        if (d[at] > 6 && d[at + 1] & 16) {
          const clock = (d[at + 2] * 33554432 + (d[at + 3] << 17) + (d[at + 4] << 9) + (d[at + 5] << 1) + (d[at + 6] >> 7)) / 90000;
          if (!first) first = { pid, clock, at: p };
          else if (first.pid === pid && clock > first.clock) last = { clock, at: p };
        }
        at += d[at] + 1;
      }
      if (!(extra & 1) || at >= p + 188) continue;
      if (pid === 0 && pmt < 0 && begins) {
        at += d[at] + 1;
        const end = at + 3 + (((d[at + 1] & 15) << 8) | d[at + 2]) - 4;
        for (let i = at + 8; i + 3 < Math.min(end, p + 188); i += 4) if ((d[i] << 8) | d[i + 1]) { pmt = ((d[i + 2] & 31) << 8) | d[i + 3]; break; }
      } else if (pid === pmt && !map && begins) {
        at += d[at] + 1;
        const end = Math.min(p + 188, at + 3 + (((d[at + 1] & 15) << 8) | d[at + 2]) - 4);
        map = { sounds: [] };
        for (let i = at + 12 + (((d[at + 10] & 15) << 8) | d[at + 11]); i + 4 < end;) {
          let type = d[i], lang;
          const one = ((d[i + 1] & 31) << 8) | d[i + 2], stop = i + 5 + (((d[i + 3] & 15) << 8) | d[i + 4]);
          for (let k = i + 5; k + 1 < stop; k += d[k + 1] + 2) {
            if (d[k] === 0x0a) lang = String.fromCharCode(d[k + 2], d[k + 3], d[k + 4]);
            if (type === 6 && d[k] === 0x6a) type = 0x81;
            if (type === 6 && d[k] === 0x7a) type = 0x87;
          }
          if (PICTURES[type] && !map.video) map.video = { pid: one, type };
          else if (SOUNDS[type]) map.sounds.push({ pid: one, type, lang });
          i = stop;
        }
      } else if (map) {
        const video = map.video && map.video.pid === pid, audio = map.sounds[0] && map.sounds[0].pid === pid;
        if (!video && !audio) continue;
        if (begins) at += 9 + d[at + 8];
        if ((sizes[pid] || 0) < (video ? 300000 : 6000) && (sizes[pid] || begins)) { (parts[pid] = parts[pid] || []).push(d.subarray(at, p + 188)); sizes[pid] = (sizes[pid] || 0) + p + 188 - at; }
      }
    }
    if (!map) return null;
    const joined = (pid) => { const out = new Uint8Array(sizes[pid] || 0); let n = 0; for (const x of parts[pid] || []) { out.set(x, n); n += x.length; } return out; };
    const out = { container: 'MPEG-TS' };
    if (map.video) Object.assign(out, { video: PICTURES[map.video.type] }, picture(joined(map.video.pid), map.video.type));
    if (map.sounds[0]) {
      const s = map.sounds[0];
      Object.assign(out, { audio: SOUNDS[s.type] }, sound(joined(s.pid), s.type));
      out.languages = map.sounds.map((x) => x.lang).filter(Boolean);
    }
    // Bytes gone by between two clocks of the stream: the real bitrate, everything included.
    if (last && last.clock - first.clock > 0.2 && last.clock - first.clock < 60) out.bitrate = (last.at - first.at) * 8 / (last.clock - first.clock);
    return out;
  }

  /// Beginning of an MP4 segment: the codec descriptions are enough.
  function mp4(d) {
    const find = (name, from) => { for (let i = from || 4; i + 4 < d.length; i++) if (d[i] === name.charCodeAt(0) && d[i + 1] === name.charCodeAt(1) && d[i + 2] === name.charCodeAt(2) && d[i + 3] === name.charCodeAt(3)) return i; return -1; };
    if (find('ftyp') !== 4 && find('styp') !== 4 && find('moov') < 0) return null;
    const out = { container: 'MP4' };
    const avc = find('avcC'), hvc = find('hvcC');
    if (avc > 0) { const n = (d[avc + 10] << 8) | d[avc + 11]; Object.assign(out, h264(d, avc + 12, Math.min(d.length, avc + 12 + n))); }
    else if (hvc > 0) {
      let at = hvc + 27;
      for (let sets = d[hvc + 26]; sets > 0 && at + 5 < d.length; sets--) {
        const type = d[at] & 63, n = (d[at + 3] << 8) | d[at + 4];
        if (type === 33) Object.assign(out, hevc(d, at + 5, Math.min(d.length, at + 5 + n)));
        at += 3;
        for (let k = (d[at - 2] << 8) | d[at - 1]; k > 0 && at + 1 < d.length; k--) at += 2 + ((d[at] << 8) | d[at + 1]);
      }
    }
    for (const [box, name] of [['mp4a', 'AAC'], ['ac-3', 'Dolby Digital'], ['ec-3', 'Dolby Digital Plus']]) {
      const i = find(box);
      // For Dolby the number written here is not valid: only the stream says it.
      if (i > 0) { out.audio = name; if (box === 'mp4a') out.channels = (d[i + 20] << 8) | d[i + 21] || undefined; break; }
    }
    return out;
  }

  /// Codecs as playlists write them: `avc1.640028,mp4a.40.2`.
  function named(codecs) {
    const out = {};
    for (const c of codecs.split(',').map((x) => x.trim())) {
      const p = c.split('.');
      if (/^avc[13]$/.test(p[0])) { out.video = 'H.264'; if (/^[0-9a-f]{6}$/i.test(p[1] || '')) out.profile = (H264[parseInt(p[1].slice(0, 2), 16)] || 'altro') + ', livello ' + (parseInt(p[1].slice(4), 16) / 10).toFixed(1); }
      else if (/^(hvc1|hev1|dvh1|dvhe)$/.test(p[0])) {
        out.video = 'HEVC';
        if (p[0][0] === 'd') out.hdr = 'Dolby Vision';
        else { const l = p.find((x) => /^[LH]\d+$/.test(x)); if (HEVC[p[1]]) out.profile = HEVC[p[1]] + (l ? ', livello ' + (l.slice(1) / 30).toFixed(1) : ''); }
      } else if (p[0] === 'av01') out.video = 'AV1';
      else if (p[0] === 'mp4a') out.audio = p[1] === '40' && AAC[p[2]] ? 'AAC ' + AAC[p[2]] : 'AAC';
      else if (p[0] === 'ac-3') out.audio = 'Dolby Digital';
      else if (p[0] === 'ec-3') out.audio = 'Dolby Digital Plus';
    }
    return out;
  }

  const attributes = (line) => { const out = {}; for (const m of line.matchAll(/([A-Z0-9-]+)=(?:"([^"]*)"|([^,]*))/g)) out[m[1]] = m[2] === undefined ? m[3] : m[2]; return out; };

  /// An HLS playlist: the qualities (`variants`) or the segments.
  function playlist(text) {
    const variants = [], sounds = [], segments = [];
    let next = null, length = 0, map = null;
    for (const line of text.split(/\r?\n/).map((l) => l.trim())) {
      if (line.startsWith('#EXT-X-STREAM-INF:')) next = attributes(line.slice(18));
      else if (line.startsWith('#EXT-X-MEDIA:')) { const a = attributes(line.slice(13)); if (a.TYPE === 'AUDIO') sounds.push(a); }
      else if (line.startsWith('#EXT-X-MAP:')) map = attributes(line.slice(11)).URI;
      else if (line.startsWith('#EXTINF:')) length = parseFloat(line.slice(8));
      else if (line && line[0] !== '#') {
        if (next) {
          const size = /^(\d+)x(\d+)$/.exec(next.RESOLUTION || ''), group = sounds.filter((s) => s['GROUP-ID'] === next.AUDIO);
          const main = group.find((s) => s.DEFAULT === 'YES') || group[0] || {};
          const range = { PQ: 'HDR10 (PQ)', HLG: 'HLG', SDR: 'no (SDR)' }[next['VIDEO-RANGE']];
          variants.push(Object.assign(named(next.CODECS || ''), {
            uri: line, declared: Number(next['AVERAGE-BANDWIDTH'] || next.BANDWIDTH) || undefined, width: size ? Number(size[1]) : undefined, height: size ? Number(size[2]) : undefined,
            fps: parseFloat(next['FRAME-RATE']) || undefined, channels: parseInt(main.CHANNELS, 10) || undefined, languages: main.LANGUAGE ? [main.LANGUAGE] : undefined,
          }, range ? { hdr: range } : {}));
          next = null;
        } else segments.push({ uri: line, length });
      }
    }
    return { variants, segments, map, encrypted: /#EXT-X-KEY:(?!METHOD=NONE)/.test(text) };
  }

  return { bytes: (d) => ts(d) || mp4(d), playlist, named };
})();
if (typeof module !== 'undefined') module.exports = probe;
''';

const tvQrJs = r'''
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// QR code made here, without asking anyone for anything: ISO/IEC 18004, bytes only and correction L
// (the screen is clean, and the links are long).
'use strict';
const qr = (() => {
  // By version (1-40): correction bytes per block and number of blocks.
  const CHECK = [7, 10, 15, 20, 26, 18, 20, 24, 30, 18, 20, 24, 26, 30, 22, 24, 28, 30, 28, 28, 28, 28, 30, 30, 26, 28, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30, 30];
  const BLOCKS = [1, 1, 1, 1, 1, 2, 2, 2, 2, 4, 4, 4, 4, 4, 6, 6, 6, 6, 7, 8, 8, 9, 9, 10, 12, 12, 12, 13, 14, 15, 16, 17, 18, 19, 19, 20, 21, 22, 24, 25];

  function times(a, b) { let z = 0; for (let i = 7; i >= 0; i--) { z = (z << 1) ^ ((z >> 7) * 0x11d); z ^= ((b >> i) & 1) * a; } return z; }

  function corners(version) {
    if (version === 1) return [];
    const n = Math.floor(version / 7) + 2, size = version * 4 + 17, step = version === 32 ? 26 : Math.ceil((size - 13) / (n * 2 - 2)) * 2, out = [6];
    for (let p = size - 7; out.length < n; p -= step) out.splice(1, 0, p);
    return out;
  }

  /// Bytes in all, correction included.
  function room(v) {
    let bits = (16 * v + 128) * v + 64;
    if (v >= 2) { const n = Math.floor(v / 7) + 2; bits -= (25 * n - 10) * n - 55; if (v >= 7) bits -= 36; }
    return bits >> 3;
  }

  function codewords(data, version) {
    const blocks = BLOCKS[version - 1], check = CHECK[version - 1], total = room(version), full = total - blocks * check;
    const bits = [], push = (v, n) => { for (let i = n - 1; i >= 0; i--) bits.push((v >> i) & 1); };
    push(4, 4);
    push(data.length, version < 10 ? 8 : 16);
    for (const b of data) push(b, 8);
    push(0, Math.min(4, full * 8 - bits.length));
    push(0, (8 - bits.length % 8) % 8);
    for (let pad = 0xec; bits.length < full * 8; pad ^= 0xec ^ 0x11) push(pad, 8);
    const bytes = [];
    for (let i = 0; i < bits.length; i += 8) bytes.push(parseInt(bits.slice(i, i + 8).join(''), 2));
    let divisor = new Array(check).fill(0), root = 1;
    divisor[check - 1] = 1;
    for (let i = 0; i < check; i++) { divisor = divisor.map((d, j) => times(d, root) ^ (divisor[j + 1] || 0)); root = times(root, 2); }
    const small = blocks - total % blocks, length = Math.floor(total / blocks) - check, parts = [];
    for (let i = 0, k = 0; i < blocks; i++) {
      const part = bytes.slice(k, k + length + (i < small ? 0 : 1));
      k += part.length;
      let rest = new Array(check).fill(0);
      for (const b of part) { const f = b ^ rest[0]; rest = rest.slice(1).concat(0).map((r, j) => r ^ times(divisor[j], f)); }
      parts.push([part, rest]);
    }
    const out = [];
    for (let i = 0; i <= length; i++) for (const [part] of parts) if (i < part.length) out.push(part[i]);
    for (let i = 0; i < check; i++) for (const [, rest] of parts) out.push(rest[i]);
    return out;
  }

  const MASKS = [(x, y) => (x + y) % 2, (x, y) => y % 2, (x) => x % 3, (x, y) => (x + y) % 3, (x, y) => (Math.floor(x / 3) + Math.floor(y / 2)) % 2, (x, y) => (x * y) % 2 + (x * y) % 3, (x, y) => ((x * y) % 2 + (x * y) % 3) % 2, (x, y) => ((x + y) % 2 + (x * y) % 3) % 2];

  function penalty(m) {
    const n = m.length;
    let out = 0, dark = 0;
    for (const at of [(i, j) => m[i][j], (i, j) => m[j][i]]) for (let i = 0; i < n; i++) {
      let line = '';
      for (let j = 0; j < n; j++) line += at(i, j) ? '1' : '0';
      for (const run of line.match(/0{5,}|1{5,}/g) || []) out += run.length - 2;
      for (let j = 0; j + 11 <= n; j++) { const s = line.substr(j, 11); if (s === '10111010000' || s === '00001011101') out += 40; }
    }
    for (let i = 0; i < n; i++) for (let j = 0; j < n; j++) {
      if (m[i][j]) dark++;
      if (i && j && m[i][j] === m[i - 1][j] && m[i][j] === m[i][j - 1] && m[i][j] === m[i - 1][j - 1]) out += 3;
    }
    return out + Math.floor(Math.abs(dark * 20 - n * n * 10) / (n * n)) * 10;
  }

  /// Black squares (`true`) row by row, or `null` if [text] does not fit.
  function make(text) {
    const data = new TextEncoder().encode(text);
    let version = 1;
    while (version <= 40 && (room(version) - BLOCKS[version - 1] * CHECK[version - 1]) * 8 < 4 + (version < 10 ? 8 : 16) + data.length * 8) version++;
    if (version > 40) return null;
    const n = version * 4 + 17, m = [], fixed = [];
    for (let i = 0; i < n; i++) { m.push(new Array(n).fill(false)); fixed.push(new Array(n).fill(false)); }
    const set = (x, y, on) => { if (x >= 0 && y >= 0 && x < n && y < n) { m[y][x] = !!on; fixed[y][x] = true; } };
    for (let i = 0; i < n; i++) { set(6, i, i % 2 === 0); set(i, 6, i % 2 === 0); }
    for (const [cx, cy] of [[3, 3], [n - 4, 3], [3, n - 4]]) for (let y = -4; y <= 4; y++) for (let x = -4; x <= 4; x++) { const d = Math.max(Math.abs(x), Math.abs(y)); set(cx + x, cy + y, d !== 2 && d !== 4); }
    const c = corners(version), last = c.length - 1;
    c.forEach((x, i) => c.forEach((y, j) => {
      if ((i === 0 && j === 0) || (i === 0 && j === last) || (i === last && j === 0)) return;
      for (let b = -2; b <= 2; b++) for (let a = -2; a <= 2; a++) set(x + a, y + b, Math.max(Math.abs(a), Math.abs(b)) !== 1);
    }));
    const format = (mask) => {
      const value = 8 | mask;   // 01 = correction L
      let rest = value;
      for (let i = 0; i < 10; i++) rest = (rest << 1) ^ ((rest >> 9) * 0x537);
      const bits = ((value << 10) | rest) ^ 0x5412, bit = (i) => (bits >> i) & 1;
      for (let i = 0; i <= 5; i++) set(8, i, bit(i));
      set(8, 7, bit(6)); set(8, 8, bit(7)); set(7, 8, bit(8));
      for (let i = 9; i < 15; i++) set(14 - i, 8, bit(i));
      for (let i = 0; i < 8; i++) set(n - 1 - i, 8, bit(i));
      for (let i = 8; i < 15; i++) set(8, n - 15 + i, bit(i));
      set(8, n - 8, true);
    };
    format(0);
    if (version >= 7) {
      let rest = version;
      for (let i = 0; i < 12; i++) rest = (rest << 1) ^ ((rest >> 11) * 0x1f25);
      const bits = (version << 12) | rest;
      for (let i = 0; i < 18; i++) { const a = n - 11 + i % 3, b = Math.floor(i / 3); set(a, b, (bits >> i) & 1); set(b, a, (bits >> i) & 1); }
    }
    const words = codewords(data, version);
    let k = 0;
    for (let right = n - 1; right >= 1; right -= 2) {
      if (right === 6) right = 5;
      for (let v = 0; v < n; v++) for (let j = 0; j < 2; j++) {
        const x = right - j, y = (right + 1) & 2 ? v : n - 1 - v, up = !((right + 1) & 2);
        const row = up ? n - 1 - v : y;
        if (!fixed[row][x] && k < words.length * 8) { m[row][x] = !!((words[k >> 3] >> (7 - (k & 7))) & 1); k++; }
      }
    }
    const flip = (mask) => { for (let y = 0; y < n; y++) for (let x = 0; x < n; x++) if (!fixed[y][x] && MASKS[mask](x, y) === 0) m[y][x] = !m[y][x]; };
    let best = 0, least = Infinity;
    for (let i = 0; i < 8; i++) { flip(i); format(i); const p = penalty(m); if (p < least) { least = p; best = i; } flip(i); }
    flip(best);
    format(best);
    return m;
  }

  /// Draws [text] in [canvas]; false if it does not fit.
  function draw(canvas, text) {
    const m = make(text);
    if (!m) return false;
    const n = m.length + 8, scale = Math.max(2, Math.floor(480 / n)), g = canvas.getContext('2d');
    canvas.width = canvas.height = n * scale;
    g.fillStyle = '#fff';
    g.fillRect(0, 0, canvas.width, canvas.height);
    g.fillStyle = '#000';
    m.forEach((row, y) => row.forEach((on, x) => { if (on) g.fillRect((x + 4) * scale, (y + 4) * scale, scale, scale); }));
    return true;
  }

  return { make, draw };
})();
if (typeof module !== 'undefined') module.exports = qr;
''';

const tvInfoJs = r'''
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Technical information about the stream, with the app's entries. A TV's player says little: the
// rest is read only once from the HLS playlist and from the beginning of a segment (probe.js), and
// what is not known is written as "not available". Never addresses: they can contain passwords.
'use strict';
{
  const NA = 'non disponibile', ENOUGH = 700000;
  let open = false, timer = null, seen = -1, facts = {}, vpn = null, before = null;

  const video = () => $('stage').querySelector('video');
  const speakers = (n) => ({ 1: 'mono', 2: 'stereo', 6: '5.1', 8: '7.1' }[n] || n + ' canali');
  const rate = (bps) => (bps >= 1e6 ? (bps / 1e6).toFixed(1).replace('.', ',') + ' Mbit/s' : Math.round(bps / 1000) + ' kbit/s');
  // "und", "root" and the like mean that the stream does not say it.
  const known = (code) => /^[a-z]{2,3}(-|$)/i.test(code || '') && !/^(und|mis|mul|zxx|q[a-t][a-z])(-|$)/i.test(code);
  const language = (code) => { try { return new Intl.DisplayNames(['it'], { type: 'language' }).of(code) || code; } catch (e) { return code; } };

  /// The first bytes of [url]; then it closes, without downloading the rest.
  async function start(url, enough) {
    const stopper = new AbortController(), limit = setTimeout(() => stopper.abort(), 10000);
    try {
      const r = await fetch(url, { signal: stopper.signal });
      if (!r.ok || !r.body) return null;
      const reader = r.body.getReader(), parts = [];
      let size = 0;
      while (size < enough) {
        const { done, value } = await reader.read().catch((e) => { if (size) return { done: true }; throw e; });
        if (done) break;
        parts.push(value);
        size += value.length;
      }
      const all = new Uint8Array(size);
      let n = 0;
      for (const p of parts) { all.set(p, n); n += p.length; }
      return all;
    } finally { clearTimeout(limit); stopper.abort(); }
  }

  async function playlist(url) {
    const data = await start(url, 4000000);
    return data ? probe.playlist(new TextDecoder().decode(data)) : null;
  }

  /// What the stream says. A second request is made only if it does not take up another of the
  /// provider's connections: an HLS segment, or what the server is already receiving.
  async function read(where, kind, item, keep) {
    const base = new URL(where.relay, location.href).href;
    if (kind === 'hls') {
      let url = base, list = await playlist(url);
      if (list && list.variants.length) {
        const v = video(), h = v && v.videoHeight, same = list.variants.filter((x) => x.height === h);
        // Which quality the TV has chosen can only be told from the picture.
        const one = list.variants.length === 1 ? list.variants[0] : same.length === 1 ? same[0] : null;
        if (!one) { keep({ choices: list.variants.length }); return; }
        const { uri, ...known } = one;
        keep(Object.assign({ choices: list.variants.length }, known));
        url = new URL(uri, url).href;
        list = await playlist(url);
      }
      if (!list || !list.segments.length || list.encrypted) return;
      if (list.map) keep(probe.bytes(await start(new URL(list.map, url).href, 100000) || new Uint8Array(0)) || {});
      else keep(probe.bytes(await start(new URL(list.segments[list.segments.length - 1].uri, url).href, ENOUGH) || new Uint8Array(0)) || {});
    } else if (!host && !item && kind !== 'file') keep(probe.bytes(await start(base, ENOUGH) || new Uint8Array(0)) || {});
  }

  function look() {
    const v = video();
    if (!playing || !source || seen === attempt || !v || !v.videoWidth) return;
    const mine = seen = attempt, c = playing;
    facts = {};
    vpn = null;
    before = null;
    const keep = (more) => { if (mine !== attempt) return; for (const k of Object.keys(more)) if (more[k] !== undefined && more[k] !== '') facts[k] = more[k]; draw(); };
    read(source, source.kind, c.item, keep).catch(() => {});
    if (!c.item) {
      get('vpn?channel=' + encodeURIComponent(c.id)).then((x) => {
        const id = !x.enabled ? null : host ? source.via : x.own ? x.vpn : x.inherited, p = x.profiles.find((y) => y.id === id);
        if (mine === attempt) { vpn = id ? p ? 'sì, «' + p.name + '»' : 'sì' : 'no, rete normale'; draw(); }
      }).catch(() => {});
    }
  }

  /// Frames shown and lost, if the TV really counts them.
  function frames(v) {
    const q = v && v.getVideoPlaybackQuality && v.getVideoPlaybackQuality();
    if (!q || !q.totalVideoFrames) return {};
    const now = { at: performance.now(), n: q.totalVideoFrames }, last = before;
    if (!last || now.at - last.at > 1500) before = now;
    const fps = last && now.at - last.at > 1500 && !v.paused ? (now.n - last.n) * 1000 / (now.at - last.at) : null;
    return { fps, dropped: q.droppedVideoFrames, total: q.totalVideoFrames };
  }

  function rows() {
    const v = video(), c = playing, f = Object.assign({}, facts), counted = frames(v);
    if (engine && engine.mediaInfo) {
      const m = engine.mediaInfo, s = engine.statisticsInfo || {}, more = probe.named([m.videoCodec, m.audioCodec].filter(Boolean).join());
      Object.assign(f, Object.fromEntries(Object.entries(more).filter(([k]) => !f[k])));
      f.fps = f.fps || m.fps;
      f.channels = f.channels || m.audioChannelCount;
      f.speed = s.speed ? s.speed * 8000 : undefined;
    }
    const w = v && v.videoWidth, h = v && v.videoHeight;
    let ahead = null;
    if (v) for (let i = 0; i < v.buffered.length; i++) if (v.buffered.start(i) <= v.currentTime + 0.5 && v.buffered.end(i) > v.currentTime) ahead = v.buffered.end(i) - v.currentTime;
    const track = v && v.audioTracks && [...v.audioTracks].find((t) => t.enabled && known(t.language));
    const languages = track ? [track.language] : (f.languages || []).filter(known);
    const kinds = { hls: 'HLS', ts: 'MPEG-TS continuo', file: 'file' };
    const all = c.variants;
    return [
      ['Risoluzione', w ? w + '×' + h + (quality(v) ? ' (' + quality(v) + ')' : '') + (f.interlaced ? ', interlacciato' : '') : NA],
      ['Fotogrammi', f.fps ? f.fps.toFixed(2).replace('.', ',') + ' fps' : counted.fps ? 'circa ' + Math.round(counted.fps) + ' fps' : NA],
      ['Video', f.video || NA],
      ['Profilo', f.profile || NA],
      ['HDR', f.hdr || (f.video ? 'non dichiarato' : NA)],
      ['Audio', f.audio ? f.audio + (f.channels ? ', ' + speakers(f.channels) : '') : f.channels ? speakers(f.channels) : NA],
      ['Lingua audio', languages.length ? [...new Set(languages)].map(language).join(', ') : NA],
      ['Bitrate', f.bitrate ? rate(f.bitrate) : f.speed ? rate(f.speed) : f.declared ? rate(f.declared) + ' (dichiarato)' : NA],
      ['Buffer', ahead === null ? NA : ahead.toFixed(1).replace('.', ',') + ' s'],
      ['Fotogrammi persi', counted.total ? counted.dropped + ' su ' + counted.total : NA],
      ['Flusso', (kinds[source && source.kind] || NA) + (f.container === 'MP4' ? ', segmenti MP4' : '') + (f.choices > 1 ? ', ' + f.choices + ' qualità' : '')],
      ['Decodifica', engine ? 'lettore web della TV' : 'lettore della TV (non dice se hardware)'],
      ['VPN', vpn || NA],
      ...(all ? [['Versione', (versionOf(c) + 1) + ' di ' + all.length + ': ' + all[versionOf(c)].name]] : []),
    ];
  }

  function draw() {
    $('info').hidden = !open || view !== 'watch' || !playing;
    if ($('info').hidden) return;
    look();
    $('info-name').textContent = playing.name;
    const list = rows(), box = $('info-rows');
    while (box.children.length > list.length * 2) box.lastChild.remove();
    while (box.children.length < list.length * 2) box.append(element('dt'), element('dd'));
    // Only what changes is touched: on slow TVs every redraw counts.
    list.forEach(([name, value], i) => {
      const [a, b] = [box.children[i * 2], box.children[i * 2 + 1]];
      if (a.textContent !== name) a.textContent = name;
      if (b.textContent !== value) { b.textContent = value; b.className = value === NA ? 'none' : ''; }
    });
  }

  info = {
    toggle(want) {
      open = want === undefined ? !open : want;
      clearInterval(timer);
      if (open) timer = setInterval(draw, 2000);
      draw();
    },
    isOpen: () => open,
    draw,
  };
  $('info').addEventListener('click', () => info.toggle(false));
}
''';
