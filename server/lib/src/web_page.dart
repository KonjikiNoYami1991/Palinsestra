// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Generato da tools/embed_tv.dart: si modificano i file in server/web/.

/// Le pagine del server: per guardare dal browser (`/`) e per amministrare
/// (`/admin`).
library;

const webHtml = r'''
<!DOCTYPE html>
<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
<!-- Copyright (C) 2026 Palinsestra contributors -->
<html lang="it">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<meta name="color-scheme" content="dark light">
<title>Palinsestra</title>
<link rel="icon" href="data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 16 16'%3E%3Crect width='16' height='16' rx='4' fill='%231c5a4c'/%3E%3Cpath d='M4 4h8M4 8h5M4 12h7' stroke='%23ffd166' stroke-width='2' stroke-linecap='round'/%3E%3C/svg%3E">
<link rel="stylesheet" href="web/app.css">
</head>
<body data-view="login">
<header id="top" hidden>
  <a class="brand" href="#/canali"><svg viewBox="0 0 16 16" aria-hidden="true"><rect width="16" height="16" rx="4" fill="#ffffff26"/><path d="M4 4h8M4 8h5M4 12h7" stroke="#ffd166" stroke-width="2" stroke-linecap="round"/></svg><span>Palinsestra</span></a>
  <form id="search" role="search"><input id="search-text" type="search" aria-label="Cerca canali, programmi, film e serie" placeholder="Cerca canali, programmi, film…" autocomplete="off"></form>
  <div class="who"><span id="who"></span><button type="button" id="leave">Esci</button></div>
</header>
<nav id="nav" aria-label="Sezioni" hidden></nav>

<main id="login" class="login">
  <h1>Palinsestra</h1>
  <p>I canali, la guida e i film di casa, in questo browser.</p>
  <section aria-labelledby="h-code">
    <h2 id="h-code">Entra con un codice</h2>
    <p>Chi amministra lo scrive in Amministrazione › Collega una TV. Questa pagina si apre da sola.</p>
    <output id="code" aria-live="polite">……</output>
  </section>
  <form id="enter" aria-labelledby="h-token">
    <h2 id="h-token">Oppure con un token</h2>
    <label for="token">Quello di amministrazione, o il tuo</label>
    <input id="token" type="password" autocomplete="current-password" required>
    <label class="check"><input type="checkbox" id="remember"> Resta collegato all'amministrazione su questo browser</label>
    <button class="main">Entra</button>
    <p class="note">Quello di amministrazione è nel file <code>server-token</code> della cartella dei dati.</p>
  </form>
  <p><a href="admin">Vai all'amministrazione del server</a></p>
</main>

<main id="app" hidden>
  <section id="live" class="pane" aria-label="Canali">
    <div id="groups" role="listbox" aria-label="Gruppi" tabindex="0"></div>
    <div class="list">
      <label class="only-small"><span class="sr">Gruppo</span><select id="group-select"></select></label>
      <input id="filter" type="search" aria-label="Filtra i canali di questo gruppo" placeholder="Filtra questo gruppo" autocomplete="off">
      <div id="channels" class="rows" role="listbox" aria-label="Canali" tabindex="0"><div class="space"></div></div>
    </div>
  </section>

  <section id="stage" aria-label="Video" hidden>
    <div id="screen">
      <div id="video-box"></div>
      <div id="notice" role="status" hidden><p></p><div class="actions"></div></div>
      <div id="spin" hidden><span></span></div>
      <button type="button" id="mini-open" aria-label="Torna al video"></button>
      <button type="button" id="mini-close" aria-label="Chiudi il video"></button>
      <div id="controls">
        <div id="seek-row" hidden><span id="time"></span><input id="seek" type="range" min="0" max="1000" value="0" aria-label="Posizione"><span id="total"></span></div>
        <div class="buttons">
          <button type="button" id="c-play"></button>
          <button type="button" id="c-back" hidden></button>
          <button type="button" id="c-forward" hidden></button>
          <button type="button" id="c-prev"></button>
          <button type="button" id="c-next"></button>
          <button type="button" id="c-mute"></button>
          <input id="volume" type="range" min="0" max="100" aria-label="Volume">
          <span id="mode"></span>
          <select id="audio-track" aria-label="Lingua dell'audio" hidden></select>
          <select id="version" aria-label="Versione del canale" hidden></select>
          <button type="button" id="c-pip"></button>
          <button type="button" id="c-full"></button>
          <button type="button" id="c-stop"></button>
        </div>
      </div>
    </div>
    <div id="about">
      <div class="title"><span id="about-logo"></span><div><h2 id="about-name"></h2><p id="about-now"></p></div></div>
      <div id="about-bar" class="progress" hidden><span></span></div>
      <p id="about-text"></p>
      <p id="about-next"></p>
      <div id="about-actions" class="actions"></div>
      <details id="facts"><summary>Informazioni tecniche</summary><dl></dl></details>
    </div>
  </section>

  <section id="guide" class="pane" aria-labelledby="h-guide">
    <div class="head"><h1 id="h-guide">Guida TV</h1><label><span class="sr">Gruppo</span><select id="guide-group"></select></label><div id="guide-days" class="pills" role="group" aria-label="Giorno"></div></div>
    <div id="grid" tabindex="0" role="region" aria-label="Griglia dei programmi"><div id="grid-in"><div id="grid-hours"></div></div></div>
  </section>
  <section id="page" class="pane" aria-live="off"></section>
</main>

<dialog id="card" aria-labelledby="card-title"><form method="dialog"><div id="card-in"></div><button class="close" aria-label="Chiudi" value="no"></button></form></dialog>
<div id="toast" role="status" hidden></div>
<script src="web/player.js"></script>
<script src="web/library.js"></script>
<script src="web/app.js"></script>
</body>
</html>
''';

const webCss = r'''
/* SPDX-License-Identifier: GPL-3.0-or-later */
/* Copyright (C) 2026 Palinsestra contributors */
:root { color-scheme: dark light;
  --bg: #f3f6f4; --ink: #13201c; --soft: #50625c; --panel: #ffffff; --line: #c9d4cf; --hover: #e4ece8;
  --brand: #1c5a4c; --accent: #1c5a4c; --on-accent: #ffffff; --sun: #ffd166; --bad: #a92314; --rec: #c62828; }
@media (prefers-color-scheme: dark) { :root {
  --bg: #0e1613; --ink: #eef4f1; --soft: #a9bbb4; --panel: #17221e; --line: #34453f; --hover: #21302a;
  --accent: #7fdcc0; --on-accent: #06261d; --bad: #ffb4a8; --rec: #ff8a80; } }
* { box-sizing: border-box; min-width: 0 }
[hidden] { display: none !important }
html, body { height: 100% }
body { margin: 0; background: var(--bg); color: var(--ink); font: 16px/1.5 system-ui, -apple-system, "Segoe UI", Roboto, sans-serif;
  display: grid; grid-template: "top top" auto "nav main" minmax(0, 1fr) / 208px minmax(0, 1fr) }
h1, h2, h3, p { margin: 0 }
h1 { font-size: 1.5rem; line-height: 1.2 } h2 { font-size: 1.2rem; line-height: 1.25 } h3 { font-size: 1.05rem }
a { color: var(--accent) }
button, input, select { font: inherit; color: inherit }
button { cursor: pointer }
button:disabled { opacity: .55; cursor: default }
:focus-visible { outline: 3px solid var(--sun); outline-offset: 2px; box-shadow: 0 0 0 2px #13201c }
.sr { position: absolute; width: 1px; height: 1px; overflow: hidden; clip-path: inset(50%) }
input:not([type=range], [type=checkbox]), select { min-height: 44px; padding: 0 12px; border: 1px solid var(--line); border-radius: 10px; background: var(--panel); width: 100% }
svg.i { width: 22px; height: 22px; fill: none; stroke: currentColor; stroke-width: 2; stroke-linecap: round; stroke-linejoin: round; flex: none }
svg.i.full { fill: currentColor }
.note, small { color: var(--soft); font-size: .875rem }
.bad { color: var(--bad) }
.main, .plain { min-height: 44px; border-radius: 10px; padding: 0 18px; display: inline-flex; align-items: center; gap: 8px; text-decoration: none }
.main { background: var(--accent); color: var(--on-accent); border: 0; font-weight: 650 }
.plain { background: none; border: 1px solid var(--line); color: var(--ink) }
.plain:hover { background: var(--hover) }
.plain[aria-pressed=true] { border-color: var(--accent); color: var(--accent) }
.actions { display: flex; flex-wrap: wrap; gap: 8px }
.pills { display: flex; gap: 6px; overflow-x: auto; scrollbar-width: none; padding: 3px }
.pills button { flex: none; background: var(--panel); border: 1px solid var(--line); border-radius: 99px; padding: 0 16px; min-height: 44px }
.pills button[aria-pressed=true] { background: var(--accent); border-color: var(--accent); color: var(--on-accent) }
.progress { height: 4px; border-radius: 4px; background: var(--line); overflow: hidden }
.progress span { display: block; height: 100%; background: var(--accent) }
.check { display: flex; gap: 10px; align-items: center; min-height: 44px }
.check input { width: 22px; height: 22px; accent-color: var(--accent); flex: none }

#top { grid-area: top; background: var(--brand); color: #fff; display: flex; align-items: center; gap: 20px; padding: 10px 20px }
.brand { display: flex; align-items: center; gap: 10px; color: #fff; text-decoration: none; font-weight: 750; font-size: 1.2rem; width: 168px; min-height: 44px }
.brand svg { width: 30px; height: 30px }
#search { flex: 0 1 560px }
#search input { background: #ffffff1f; border-color: #ffffff59; color: #fff } #search input::placeholder { color: #dcebe5 }
.who { margin-inline-start: auto; display: flex; align-items: center; gap: 12px }
.who button { background: none; border: 1px solid #ffffff66; border-radius: 99px; min-height: 44px; padding: 0 16px; color: #fff }
#nav { grid-area: nav; padding: 14px 10px; display: flex; flex-direction: column; gap: 4px; overflow-y: auto }
#nav a { display: flex; align-items: center; gap: 12px; min-height: 46px; padding: 0 14px; border-radius: 10px; color: var(--ink); text-decoration: none; white-space: nowrap }
#nav a:hover { background: var(--hover) }
#nav a[aria-current] { background: var(--accent); color: var(--on-accent); font-weight: 650 }
#nav a.admin { margin-top: auto }

.login { grid-area: 1 / 1 / -1 / -1; margin: auto; width: min(460px, 100% - 32px); display: grid; gap: 18px; padding-block: 32px }
.login h1 { font-size: 2.4rem; letter-spacing: -.02em } .login > p { color: var(--soft) }
.login section, .login form { background: var(--panel); border-radius: 16px; padding: 22px; display: grid; gap: 12px }
#code { font: 700 2.4rem/1.2 ui-monospace, Consolas, Menlo, monospace; letter-spacing: .14em; color: var(--accent) }

#app { grid-area: main; display: grid; min-height: 0; position: relative; grid-template: "browse stage" minmax(0, 1fr) / minmax(0, 580px) minmax(0, 1fr) }
.pane { display: none; min-height: 0 }
#live { grid-area: browse; grid-template: minmax(0, 1fr) / 220px minmax(0, 1fr) }
body[data-view=live] #live { display: grid }
#groups { overflow-y: auto; padding: 14px 6px; border-inline-start: 1px solid var(--line) }
.group { display: flex; justify-content: space-between; gap: 8px; width: 100%; text-align: start; border-radius: 8px; padding: 9px 12px; min-height: 42px; cursor: pointer; overflow-wrap: anywhere }
.group:hover { background: var(--hover) } .group span:last-child { flex: none; overflow-wrap: normal; color: var(--soft); font-variant-numeric: tabular-nums; font-size: .875rem }
.group[aria-selected=true] { background: var(--hover); font-weight: 650; box-shadow: inset 3px 0 var(--accent) }
.list { display: grid; grid-template-rows: auto auto minmax(0, 1fr); gap: 8px; padding: 14px 8px 0 }
.rows { overflow-y: auto; position: relative }
.rows .space { width: 1px }
.row { position: absolute; inset-inline: 0; height: 64px; display: grid; grid-template-columns: 2.6em 52px minmax(0, 1fr) auto; gap: 10px; align-items: center; padding: 0 10px 0 4px; border-radius: 10px; cursor: pointer }
.row:hover { background: var(--hover) }
.row.cursor { background: var(--hover) }
.row.playing { background: var(--panel); box-shadow: inset 0 0 0 2px var(--accent) }
.row .number { text-align: end; color: var(--soft); font-variant-numeric: tabular-nums; font-size: .875rem }
.row .name, .row .now { white-space: nowrap; overflow: hidden; text-overflow: ellipsis }
.row .name { font-weight: 600; display: flex; align-items: center } .row .name > span:first-child { overflow: hidden; text-overflow: ellipsis }
.drm { flex: none; display: inline-block; margin-inline-start: 6px; padding: 0 5px; border: 1px solid var(--soft); border-radius: 4px; color: var(--soft); font-size: .72rem; font-weight: 700; line-height: 1.35; vertical-align: middle }
.drm.yes { background: var(--soft); color: var(--bg) }
 .row .now { color: var(--soft); font-size: .875rem }
.row .progress { margin-top: 4px; height: 3px }
.row.off .name { font-weight: 400; color: var(--soft) }
.row .star { background: none; border: 0; width: 40px; height: 44px; display: grid; place-items: center; color: var(--soft); opacity: 0 }
.row .star:not(.on) svg { fill: none; stroke: currentColor; stroke-width: 1.6 }
.row:hover .star, .row .star:focus-visible, .row .star.on { opacity: 1 } .star.on { color: light-dark(#8a6100, var(--sun)) !important }
.logo { width: 52px; height: 40px; border-radius: 7px; background: #2b3a34; color: #fff; display: grid; place-items: center; font-weight: 700; font-size: .875rem; overflow: hidden; flex: none }
.logo img { width: 100%; height: 100%; object-fit: contain; padding: 3px }
.logo.light { background: #e8eeeb }
.empty { padding: 28px 16px; color: var(--soft) }

#stage { grid-area: stage; overflow-y: auto; padding: 14px 20px 20px; display: flex; flex-direction: column; gap: 16px }
#screen { position: relative; background: #000; border-radius: 12px; overflow: hidden; aspect-ratio: 16 / 9; max-height: calc(100vh - 220px); width: 100%; flex: none; color: #fff }
#video-box, #video-box video { width: 100%; height: 100%; display: block }
#video-box video::cue { font-size: 1.1em }
#controls { position: absolute; inset: auto 0 0; padding: 30px 12px 8px; background: linear-gradient(#0000, #000b 45%, #000d); transition: opacity .2s; display: grid; gap: 4px }
#screen.quiet { cursor: none } #screen.quiet #controls:not(:focus-within) { opacity: 0 }
.buttons { display: flex; align-items: center; gap: 2px }
.buttons button { background: none; border: 0; color: #fff; width: 44px; height: 44px; display: grid; place-items: center; border-radius: 8px; flex: none } .buttons button:hover { background: #ffffff2e }
.buttons select { background: #000a; color: #fff; border-color: #fff6; width: auto; max-width: 150px; min-height: 40px }
#volume { width: 90px; accent-color: var(--sun); height: 32px }
#mode { margin-inline: 8px auto; font-size: .875rem; white-space: nowrap; overflow: hidden; text-overflow: ellipsis }
#seek-row { display: flex; gap: 10px; align-items: center; font-variant-numeric: tabular-nums; font-size: .875rem }
#seek { flex: 1; accent-color: var(--sun); height: 28px }
#notice { position: absolute; inset: 0 0 60px; display: grid; place-content: center; justify-items: center; gap: 14px; text-align: center; padding: 20px; background: #000a }
#notice p { max-width: 52ch } #notice .plain { color: #fff; border-color: #fff8 } #notice .plain:hover { background: #ffffff2e } #notice .main { background: var(--sun); color: #13201c }
#spin { position: absolute; inset: 0; display: grid; place-content: center; pointer-events: none }
#spin span { padding: 8px 16px; border-radius: 99px; background: #000b }
:is(#mini-open, #mini-close) { display: none }
#about { display: grid; gap: 10px; max-width: 90ch }
#about .title { display: flex; gap: 14px; align-items: center }
#about-logo:empty { display: none }
#about-now { font-weight: 600 } #about-next, #about-text { color: var(--soft) }
details summary { cursor: pointer; min-height: 44px; display: flex; align-items: center; color: var(--soft) }
dl { display: grid; grid-template-columns: max-content 1fr; gap: 4px 16px; margin: 0 } dt { color: var(--soft) } dd { margin: 0; overflow-wrap: anywhere }

/* Full width: films, catch-up, recordings. */
body[data-view=watch] #stage { grid-column: 1 / -1; width: min(1200px, 100%); margin-inline: auto }
/* While browsing elsewhere the video stays in a corner. */
body:not([data-view=live], [data-view=watch]) #stage { position: fixed; z-index: 4; right: 16px; bottom: 16px; width: 320px; padding: 0; overflow: hidden; border-radius: 12px; box-shadow: 0 6px 28px #000a }
body:not([data-view=live], [data-view=watch]) :is(#about, #controls) { display: none }
body:not([data-view=live], [data-view=watch]) #mini-open { display: block; position: absolute; inset: 0; width: 100%; background: none; border: 0 }
body:not([data-view=live], [data-view=watch]) #mini-close { display: grid; place-items: center; position: absolute; top: 4px; right: 4px; width: 44px; height: 44px; border: 0; border-radius: 99px; background: #000a; color: #fff }
body:not([data-view=live], [data-view=watch]) #notice .actions { display: none }

#guide, #page { grid-column: 1 / -1; grid-row: 1; padding: 18px 20px 0 }
body[data-view=guide] #guide { display: grid; grid-template-rows: auto minmax(0, 1fr); gap: 14px }
body[data-view=page] #page { display: block; overflow-y: auto; padding-bottom: 40px }
.head { display: flex; flex-wrap: wrap; gap: 10px 16px; align-items: center } .head label { flex: 0 1 260px } .head h1 { margin-inline-end: 6px }
#grid { overflow: auto; border-radius: 12px 12px 0 0; background: var(--panel); position: relative }
#grid-in { position: relative }
#grid-hours { position: sticky; top: 0; z-index: 3; height: 34px; background: var(--panel); border-bottom: 1px solid var(--line) }
#grid-hours span { position: absolute; top: 6px; font-size: .875rem; color: var(--soft); font-variant-numeric: tabular-nums; border-inline-start: 1px solid var(--line); padding-inline-start: 6px }
.grid-row { position: absolute; left: 0; height: 66px; border-bottom: 1px solid var(--line) }
.grid-row > button { position: absolute; top: 3px; bottom: 3px; text-align: start; background: var(--bg); border: 1px solid var(--line); border-radius: 7px; padding: 4px 8px; overflow: clip; line-height: 1.3 }
.grid-row > button:hover { background: var(--hover) } .grid-row > button.on { border-color: var(--accent); box-shadow: inset 0 0 0 1px var(--accent) } .grid-row > button.past { opacity: .75 }
.grid-row > button b, .grid-row > button small { display: block; white-space: nowrap; overflow: hidden; text-overflow: ellipsis }
/* The title of a programme already begun can still be read. */
.grid-row > button :is(b, small) { position: sticky; left: 198px; width: fit-content; max-width: 100% }
.grid-row > button b { font-weight: 600; font-size: .9375rem }
.grid-row > .channel { position: sticky; left: 0; z-index: 2; width: 190px; height: 65px; top: 0; border: 0; border-inline-end: 1px solid var(--line); border-radius: 0; background: var(--panel); display: flex; align-items: center; gap: 10px; font-size: .9375rem }
#grid-now { position: absolute; width: 2px; background: var(--rec); z-index: 1; top: 34px; bottom: 0 }

#page { max-width: 1500px }
.stack { display: grid; gap: 22px } .stack > section { display: grid; gap: 12px }
.shelf { display: flex; gap: 14px; overflow-x: auto; padding: 4px 4px 10px } .shelf .poster { flex: 0 0 150px }
.posters { display: grid; grid-template-columns: repeat(auto-fill, minmax(150px, 1fr)); gap: 20px 14px }
.poster { background: none; border: 0; padding: 0; text-align: start; display: grid; gap: 6px; align-content: start; border-radius: 10px }
.cover { aspect-ratio: 2 / 3; border-radius: 10px; overflow: hidden; background: var(--brand); color: #fff; display: grid; place-items: center; padding: 10px; text-align: center; font-weight: 650; position: relative }
.cover img { position: absolute; inset: 0; width: 100%; height: 100%; object-fit: cover }
.poster:hover .cover { box-shadow: 0 0 0 3px var(--accent) }
.poster b { font-weight: 600; line-height: 1.3 }
.item { display: grid; grid-template-columns: minmax(0, 1fr) auto; gap: 8px 14px; align-items: center; background: var(--panel); border-radius: 12px; padding: 12px 16px }
.item .actions { justify-content: end } .items { display: grid; gap: 8px }
.item b { display: block; overflow-wrap: anywhere }
.dot { display: inline-block; width: 10px; height: 10px; border-radius: 50%; background: var(--rec); margin-inline-end: 7px }

dialog { border: 0; border-radius: 16px; padding: 0; width: min(720px, calc(100vw - 24px)); max-height: calc(100dvh - 24px); background: var(--panel); color: var(--ink) }
dialog::backdrop { background: #000b }
dialog form { padding: 24px; position: relative }
#card-in { display: grid; gap: 14px } #card-title { padding-inline-end: 44px; overflow-wrap: anywhere }
dialog .close { position: absolute; top: 14px; right: 14px; width: 44px; height: 44px; border: 0; background: none; border-radius: 99px; display: grid; place-items: center } dialog .close:hover { background: var(--hover) }
.film { display: grid; grid-template-columns: 170px minmax(0, 1fr); gap: 20px } .film > div { display: grid; gap: 12px; align-content: start }
.episode { display: flex; justify-content: space-between; align-items: center; gap: 12px; width: 100%; text-align: start; background: none; border: 0; border-top: 1px solid var(--line); min-height: 50px; padding: 6px 4px } .episode:hover { background: var(--hover) }
.link { background: var(--bg); border-radius: 8px; padding: 10px 12px; font: .875rem/1.5 ui-monospace, Consolas, Menlo, monospace; overflow-wrap: anywhere; user-select: all }
#toast { position: fixed; z-index: 9; inset: auto 16px 22px; margin: auto; width: fit-content; max-width: calc(100vw - 32px); background: #13201c; color: #fff; border: 1px solid #ffffff55; border-radius: 12px; padding: 12px 18px; display: flex; gap: 14px; align-items: center }
#toast button { background: var(--sun); color: #13201c; border: 0; border-radius: 8px; min-height: 40px; padding: 0 14px; font-weight: 650 }
.only-small { display: none }

@media (max-width: 1180px) {
  body { grid-template-columns: 72px minmax(0, 1fr) }
  #nav a { padding: 0; justify-content: center } #nav a span { position: absolute; width: 1px; height: 1px; overflow: hidden; clip-path: inset(50%) }
  .brand { width: auto }
  #app { grid-template-columns: minmax(0, 360px) minmax(0, 1fr) }
  #live { grid-template: minmax(0, 1fr) / minmax(0, 1fr) } #groups { display: none } .only-small { display: block }
}
@media (max-width: 760px) {
  body { grid-template: "top" auto "main" minmax(0, 1fr) "nav" auto / minmax(0, 1fr) }
  #top { gap: 10px; padding: 8px 12px } .brand span, #who { display: none } #search { flex: 1 }
  #nav { flex-direction: row; padding: 4px 4px max(4px, env(safe-area-inset-bottom)); border-top: 1px solid var(--line); background: var(--panel); gap: 0; justify-content: space-around }
  #nav a { flex: 1 1 auto; padding: 0 3px; flex-direction: column; gap: 1px; justify-content: center; min-height: 52px; font-size: .75rem } #nav a span { position: static; width: auto; height: auto; clip-path: none } #nav a.admin { margin: 0 }
  #app { grid-template: "stage" auto "browse" minmax(0, 1fr) / minmax(0, 1fr) }
  #stage { padding: 0; gap: 0; max-height: 72dvh } #screen { border-radius: 0 }
  #about { padding: 10px 14px } body[data-view=live] :is(#about-text, #about-next, #facts) { display: none } body[data-view=live] .title #about-logo { display: none }
  body[data-view=live] #about-actions { flex-wrap: nowrap; overflow-x: auto } #about-actions > * { flex: none }
  body[data-view=watch] #stage { grid-row: 1 / -1; max-height: none }
  #guide, #page { grid-row: 1 / -1; padding: 14px 12px 0 }
  .list { padding: 8px 8px 0; grid-template: auto minmax(0, 1fr) / minmax(0, 1fr) minmax(0, 1fr) } .rows { grid-column: 1 / -1 }
  .row .star { opacity: 1 }
  .grid-row > .channel { width: 104px; font-size: .8125rem } .grid-row > .channel .logo { display: none } .grid-row > button :is(b, small) { left: 112px }
  #volume, #c-prev, #c-next { display: none }
  .film { grid-template-columns: minmax(0, 1fr) } .film .cover { width: 130px }
  .head label { flex: 1 1 150px }
  .item { grid-template-columns: minmax(0, 1fr) } .item .actions { justify-content: start }
  body:not([data-view=live], [data-view=watch]) #stage { width: 190px; bottom: 74px; right: 10px }
}
@media (max-width: 350px) { #nav a.admin span { position: absolute; width: 1px; height: 1px; overflow: hidden; clip-path: inset(50%) } }
@media (prefers-reduced-motion: reduce) { * { transition: none !important } }
''';

const webAppJs = r'''
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// The page for watching from the browser: login, channels, video. Guide, films, recordings and
// search are in library.js, the player in player.js. The texts come from the playlists: they are
// always written as text, never HTML.
'use strict';
const VIEWER = 'palinsestra-web', LAST = 'palinsestra-web-last', VERSIONS = 'palinsestra-web-versions', ADMIN = 'palinsestra-token';
const ALL = 'Tutti i canali', FAVORITES = 'Preferiti';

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
  star: 'M12 2.5l2.9 6.2 6.8.8-5 4.6 1.3 6.7-6-3.3-6 3.3 1.3-6.7-5-4.6 6.8-.8z', link: 'M10 13.5a4 4 0 0 0 6 .5l3-3a4 4 0 0 0-5.7-5.7l-1.5 1.5M14 10.5a4 4 0 0 0-6-.5l-3 3a4 4 0 0 0 5.7 5.7l1.5-1.5', check: 'M4 12.5l5.5 5.5L20 6.5',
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
const hour = (t) => new Date(t).toLocaleTimeString('it-IT', { hour: '2-digit', minute: '2-digit' });
const day = (t) => { const d = new Date(t), days = Math.round((new Date(d).setHours(0, 0, 0, 0) - new Date().setHours(0, 0, 0, 0)) / 864e5); return days === 0 ? 'oggi' : days === 1 ? 'domani' : days === -1 ? 'ieri' : d.toLocaleDateString('it-IT', { weekday: 'short', day: 'numeric', month: 'short' }); };
const clock = (s) => { s = Math.max(0, Math.floor(s)); const two = (n) => String(n).padStart(2, '0'), h = Math.floor(s / 3600); return (h ? h + ':' + two(Math.floor(s / 60) % 60) : Math.floor(s / 60)) + ':' + two(s % 60); };
const size = (n) => (n >= 1e9 ? (n / 1e9).toFixed(1).replace('.', ',') + ' GB' : Math.round(n / 1e6) + ' MB');
const plain = (s) => s.toLowerCase().normalize('NFD').replace(/\p{M}/gu, '');

let toastTimer;
function say(text, act) {
  clearTimeout(toastTimer);
  $('toast').replaceChildren(make('span', null, text), ...(act ? [button(act[0], () => { $('toast').hidden = true; act[1](); }, 'x')] : []));
  $('toast').hidden = false;
  toastTimer = setTimeout(() => { $('toast').hidden = true; }, act ? 30000 : 5000);
}

/// Request to the server. With [control] the recording permission applies.
async function api(method, path, body, control) {
  const r = await fetch(path, { method, headers: { Authorization: 'Bearer ' + (control && me.control ? me.control : me.token) }, body: body === undefined ? undefined : JSON.stringify(body) })
    .catch(() => { throw new Error('Il server non risponde.'); });
  const data = await r.json().catch(() => null);
  if (r.status === 401 && !control) { leave(); throw new Error('Il tuo accesso non vale più: entra di nuovo.'); }
  if (!r.ok && !(r.status === 409 && data && data.state)) throw new Error((data && data.message) || 'Il server risponde con un errore (' + r.status + ').');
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
    image.src = c.logo;
  }
  return e;
}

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
    } catch { $('code').textContent = 'Il server non risponde'; await wait(5000); }
  }
}

/// Logs in with any token: the administration one is not used for watching, it is kept aside for
/// the other page.
async function enter(token, remember) {
  const r = await fetch('web/me', { headers: { Authorization: 'Bearer ' + token } }).catch(() => { throw new Error('Il server non risponde.'); });
  if (r.status === 401) throw new Error('Il token non è valido: controlla di averlo copiato per intero.');
  if (!r.ok) throw new Error('Il server risponde con un errore (' + r.status + ').');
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
  ['canali', 'tv', 'Canali'], ['guida', 'guide', 'Guida TV'], ['film', 'film', 'Film', () => features.films], ['serie', 'series', 'Serie', () => features.films],
  ['registrazioni', 'rec', 'Registrazioni', () => features.recordings],
];
function drawNav() {
  const here = location.hash.slice(2).split('/')[0] || 'canali';
  $('nav').replaceChildren(...SECTIONS.filter(([, , , when]) => !when || when()).map(([path, symbol, name]) => make('a', { href: '#/' + path, 'aria-current': path === here && 'page' }, icon(symbol), make('span', null, name))),
    ...(me.admin || !me.name ? [make('a', { href: 'admin', class: 'admin' }, icon('gear'), make('span', null, 'Amministrazione'))] : []));
}
let shownPath = '';
function route() {
  if (!me) return;
  const [path, rest] = location.hash.slice(2).split('/');
  const views = { canali: 'live', guida: 'guide', guarda: 'watch' };
  if (path === 'guarda' && !player.item) { location.replace('#/canali'); return; }
  document.body.dataset.view = views[path] || (SECTIONS.some((s) => s[0] === path) || path === 'cerca' ? 'page' : 'live');
  drawNav();
  const view = document.body.dataset.view;
  if (view === 'live') { drawGroups(); drawRows(); revealPlaying(); }
  else if (view === 'guide') library.guide();
  else if (view === 'page' && location.hash !== shownPath) library.page(path, decodeURIComponent(rest || ''));
  shownPath = view === 'page' ? location.hash : '';
  document.title = (path === 'cerca' ? 'Cerca' : (SECTIONS.find((s) => s[0] === path) || SECTIONS[0])[2]) + ' · Palinsestra';
}
addEventListener('hashchange', route);
$('search').onsubmit = (e) => {
  e.preventDefault();
  const text = $('search-text').value.trim();
  if (text.length < 2) { say('Scrivi almeno due lettere.'); return; }
  location.hash = '#/cerca/' + encodeURIComponent(text);
};

// ------------------------------------------------------------------ channels

let loadTimer;
async function begin() {
  player.token = me.token;
  $('login').hidden = true;
  for (const id of ['top', 'nav', 'app']) $(id).hidden = false;
  $('who').textContent = me.name || '';
  document.body.dataset.view = 'live';
  await loadChannels(true);
}

async function loadChannels(first) {
  clearTimeout(loadTimer);
  try {
    const [data] = await Promise.all([read('tv/channels?all=1'), read('sync').then((s) => { shared = s; }, () => {})]);
    channels = data.channels;
    playlists = data.playlists || [];
    numbered = data.numbered;
    features = { ...data.features, record: !!me.control };
    byId = new Map(channels.map((c) => [c.id, c]));
    for (const c of channels) { c.groupName = c.group.join(' › ') || 'Senza gruppo'; c.find = plain(c.name); }
    makeGroups();
    route();
    if (first) resume();
    loadTimer = setTimeout(loadChannels, channels.length ? 600000 : 8000);
  } catch (e) {
    if (!me) return;
    if (first) { drawRows('Aspetto il server…'); drawNav(); }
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
    ...(one ? [] : lists.map((p) => ({ key: 'all:' + p.id, name: 'Tutti · ' + p.name, list: whole(p) }))),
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
function drawGroups() {
  $('groups').replaceChildren(...groups.map((g, i) => make('div', { class: 'group', role: 'option', id: 'g' + i, 'aria-selected': String(g.key === group), onclick: () => pickGroup(g.key) }, make('span', null, g.name), make('span', null, g.list.length.toLocaleString('it-IT')))));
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
  drm: 'Protetto da DRM: si guarda solo con l\'app di Palinsestra o quella del canale.',
  dash: 'In formato DASH, che il server non passa ancora al browser: guardalo con l\'app.',
  protocol: 'È un flusso di rete (udp, rtp, rtsp o rtmp) che un browser non apre: guardalo con l\'app.',
  plugin: 'Un canale di WorldLiveTV: al server manca il suo componente. Chi gestisce il server trova come aggiungerlo in Amministrazione, «Canali gratuiti di WorldLiveTV».',
};
const SHORT = { drm: 'Protetto (DRM): non nel browser', dash: 'DASH: non nel browser', protocol: 'Non nel browser', plugin: 'Manca il componente WorldLiveTV' };

// Protected by DRM: full if it is certain, only outlined if it is found out on opening.
const DRM = { yes: ['DRM', 'Protetto (DRM): si guarda solo dove c\'è il modulo ufficiale, non si registra'], maybe: ['DRM?', 'Forse protetto (DRM): si scopre la prima volta che si apre'] };
const drmMark = (c) => (DRM[c.drm] ? make('span', { class: 'drm ' + c.drm, role: 'img', 'aria-label': DRM[c.drm][1], title: DRM[c.drm][1] }, DRM[c.drm][0]) : '');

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
    if (!e || e.channel !== c) {
      e = make('div', { class: 'row', role: 'option', 'data-id': c.id }, make('span', { class: 'number' }), logo(c), make('div', null, make('div', { class: 'name' }, make('span', null, c.name), drmMark(c)), make('div', { class: 'now' }), make('div', { class: 'progress' }, make('span'))),
        make('button', { type: 'button', class: 'star', tabindex: '-1', onclick: (x) => { x.stopPropagation(); toggleFavorite(c); } }, icon('star', true)));
      e.channel = c;
      e.onclick = () => { cursor = shown.indexOf(c); play(c); };
    }
    const p = (now.get(c.id) || {}).now;
    e.style.top = i * ROW + 'px';
    e.id = 'c' + i;
    e.setAttribute('aria-selected', String(i === cursor));
    e.classList.toggle('cursor', i === cursor);
    e.classList.toggle('playing', !!player.item && player.item.id === c.id);
    e.classList.toggle('off', !!c.blocked);
    e.querySelector('.number').textContent = numbered ? c.number ?? '' : i + 1;
    e.querySelector('.now').textContent = c.blocked ? SHORT[c.blocked] : c.official ? 'Si apre su ' + c.official.service : p ? p.title : '';
    e.querySelector('.progress').hidden = !p;
    if (p) e.querySelector('.progress span').style.width = percent(p) + '%';
    const star = e.querySelector('.star'), is = mine.has(c.id);
    star.classList.toggle('on', is);
    star.setAttribute('aria-label', (is ? 'Togli dai preferiti ' : 'Aggiungi ai preferiti ') + c.name);
    rows.push(e);
    seen.push(c);
  }
  const keep = new Set(rows);
  for (const e of box.querySelectorAll('.row, .empty')) if (!keep.has(e)) e.remove();
  for (const e of rows) if (!e.isConnected) box.append(e);
  if (!shown.length) box.append(make('div', { class: 'empty' }, empty || ($('filter').value ? 'Nessun canale con questo nome in «' + (groups.find((g) => g.key === group) || {}).name + '».' : me.admin ? 'Ancora nessun canale: aggiungi una playlist in Amministrazione.' : 'Ancora nessun canale.')));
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
  throw new Error('Il server è occupato: riprova.');
}
function toggleFavorite(c) {
  const on = !favorites().has(c.id);
  return attempt(async () => {
    await changeShared((s) => {
      const first = Object.keys(s.favorites)[0] || 'Preferiti';
      if (on) { if (!(s.favorites[first] || []).includes(c.id)) s.favorites[first] = (s.favorites[first] || []).concat(c.id); }
      else for (const k of Object.keys(s.favorites)) if (s.favorites[k].includes(c.id)) s.favorites[k] = s.favorites[k].filter((x) => x !== c.id);
    });
    say('«' + c.name + (on ? '» è tra i preferiti.' : '» non è più tra i preferiti.'));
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
    if (!player.item || player.item.id !== c.id) say(r.title + (t < start ? ' comincia alle ' : ' è cominciato alle ') + hour(r.start) + ' su ' + c.name + '.', ['Guarda', () => { location.hash = '#/canali'; play(c); }]);
  }
}, 15000);

// --------------------------------------------------------------------- video

const chosen = () => { try { return JSON.parse(store.get(VERSIONS)) || {}; } catch { return {}; } };
const versionOf = (c) => (c.variants && (c.variants.find((v) => v.id === chosen()[c.id]) || c.variants[0])) || c;

/// Watch a channel.
function play(c, quiet) {
  if (!quiet) store.set(LAST, c.id);
  $('stage').hidden = false;
  if (c.blocked || c.official) {
    player.stop();
    blocked = c;
    notice(c.blocked ? WHY[c.blocked] : '', '', c.official ? null : linkActions(c));
    if (c.official) offer(c.official, c);
    drawAbout();
    drawControls();
    drawRows();
    return;
  }
  blocked = null;
  const v = versionOf(c);
  player.open({
    id: c.id, stream: v.id, channel: c, live: v.kind !== 'file', kind: v.kind, name: c.name,
    url: () => 'stream/' + encodeURIComponent(v.id) + '?token=' + encodeURIComponent(me.token),
    request: () => ({ kind: 'channel', id: v.id }),
  });
  opened();
}
let blocked = null;        // chosen channel that does not work in the browser
/// Watch something that has an end: film, catch-up, recording.
function playItem(item) {
  closeCard();
  blocked = null;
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
  $('stage').hidden = true;
  if (document.fullscreenElement) document.exitFullscreen();
  if (document.body.dataset.view === 'watch') { if (history.length > 1) history.back(); else location.hash = '#/canali'; }
  else if (document.body.dataset.view === 'live') drawRows();
  return item;
}
function zap(step) {
  if (!shown.length) return;
  const at = shown.findIndex((c) => player.item && c.id === player.item.id);
  for (let i = 1; i <= shown.length; i++) {
    const c = shown[(((at < 0 ? cursor : at) + step * i) % shown.length + shown.length) % shown.length];
    if (!c.blocked && !c.official) { play(c); revealPlaying(); return; }
  }
}

function notice(text, busy, actions) {
  $('notice').hidden = !text && !actions;
  $('notice').querySelector('p').textContent = text || '';
  $('notice').querySelector('.actions').replaceChildren(...(actions || []).map(([name, act], i) => button(name, act, i ? 'plain' : 'main')));
  $('spin').hidden = !busy;
  $('spin').firstElementChild.textContent = busy || '';
}
const linkActions = (c) => [['Copia il link per un altro lettore', () => showLink(c)]];
/// YouTube and Twitch: only with their official player.
function offer(o, c) {
  notice('«' + ((c || (player.item && player.item.channel) || {}).name || 'Questo canale') + '» si guarda su ' + o.service + '.', '', [['Apri ' + o.service, () => window.open(o.url, '_blank', 'noopener')]]);
}

player.listen({
  notice,
  official: (o) => offer(o),
  change: () => { drawControls(); drawFacts(); },
  progress: () => { drawTime(); library.save(false); },
  ended: () => library.ended(),
  other: (item) => {
    const c = item.channel, all = c && c.variants;
    if (!all) return [];
    return [['Prova un\'altra versione', () => setVersion(c, all[(all.findIndex((v) => v.id === item.stream) + 1) % all.length].id)]];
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
  if (c) $('about-name').append(drmMark(c));
  $('about-now').textContent = c ? (p.now ? p.now.title : c.groupName) : item.about || '';
  $('about-bar').hidden = !p.now;
  if (p.now) $('about-bar').firstElementChild.style.width = percent(p.now) + '%';
  $('about-text').textContent = p.now ? hour(p.now.start) + '–' + hour(p.now.stop) + (p.now.description ? ' · ' + p.now.description : '') : (item && item.text) || '';
  $('about-next').textContent = p.next ? 'A seguire, ' + hour(p.next.start) + ': ' + p.next.title : '';
  const mine = c && favorites().has(c.id);
  $('about-actions').replaceChildren(...(c ? [
    button([icon('star', mine), mine ? 'Nei preferiti' : 'Preferito'], () => toggleFavorite(c), 'plain', { 'aria-pressed': String(!!mine) }),
    ...(features.record && !c.blocked && !c.official ? [button([icon('rec'), 'Registra'], () => library.recordCard(c, p.now))] : []),
    ...(p.now && c.replayDays ? [button([icon('back'), 'Dall\'inizio'], () => library.replay(c, p.now))] : []),
    button([icon('guide'), 'Programmi'], () => library.channelCard(c)),
    button([icon('link'), 'Link'], () => showLink(c)),
  ] : []));
}

function drawFacts() {
  const { video, state, item } = player;
  if (!item || !$('facts').open) return;
  const q = video && video.getVideoPlaybackQuality ? video.getVideoPlaybackQuality() : null;
  const rows = [
    ['Come arriva', state.mode === 'convert' ? (state.heavy ? 'video convertito dal server in H.264' : state.copyAudio === false ? 'video originale, audio convertito in AAC' : 'originale, in un formato per il browser') : 'originale, senza conversioni'],
    ['Immagine', video && video.videoWidth ? video.videoWidth + ' × ' + video.videoHeight : 'nessuna'],
    ['Formato video', state.video || 'non disponibile'], ['Formato audio', state.sound || 'non disponibile'],
    ['Fotogrammi persi', q ? q.droppedVideoFrames + ' su ' + q.totalVideoFrames : 'non disponibile'],
  ];
  $('facts').querySelector('dl').replaceChildren(...rows.flatMap(([k, v]) => [make('dt', null, k), make('dd', null, v)]));
}
$('facts').ontoggle = drawFacts;
setInterval(drawFacts, 2000);

// A channel: the server's link, and the provider's only for those allowed.
function showLink(c) {
  attempt(async () => {
    const { versions, provider } = await read('tv/link?channel=' + encodeURIComponent(c.id));
    if (!versions.length) throw new Error('Il server non può inoltrare questo canale: il link lo vede solo chi ha il permesso.');
    let open = false;
    const draw = () => openCard('Link di ' + c.name, make('p', { class: 'note' }, provider ? 'Il link del fornitore può contenere le credenziali dell\'abbonamento.' : 'È il link del server: va bene per VLC, Kodi e ogni lettore di casa. Contiene il tuo token, dallo solo a chi ti fidi.'),
      versions.flatMap((v) => [versions.length > 1 && make('h3', null, v.name), make('div', { class: 'link' }, open ? v.url : v.hidden), make('div', { class: 'actions' }, button('Copia', () => copy(v.url)), v.url !== v.hidden && button(open ? 'Copri' : 'Mostra tutto', () => { open = !open; draw(); }))]));
    draw();
  });
}
async function copy(text) {
  try { await navigator.clipboard.writeText(text); say('Copiato.'); return; } catch { /* not available over http */ }
  const f = make('textarea', { value: text });
  ($('card').open ? $('card') : document.body).append(f);
  f.select();
  const ok = document.execCommand('copy');
  f.remove();
  say(ok ? 'Copiato.' : 'Copia non riuscita: seleziona il link e premi Ctrl+C.');
}

// ------------------------------------------------------------------ controls

const labels = {
  'c-play': () => (player.video && !player.video.paused ? ['pause', 'Pausa'] : ['play', 'Riprendi']), 'c-back': () => ['back', 'Indietro di 10 secondi'], 'c-forward': () => ['forward', 'Avanti di 30 secondi'],
  'c-prev': () => ['up', 'Canale precedente'], 'c-next': () => ['down', 'Canale successivo'], 'c-mute': () => (player.muted || !player.volume ? ['mute', 'Riattiva l\'audio'] : ['loud', 'Togli l\'audio']),
  'c-pip': () => ['pip', 'Riquadro sopra alle altre finestre'], 'c-full': () => ['full', document.fullscreenElement ? 'Esci dallo schermo intero' : 'Schermo intero'], 'c-stop': () => ['close', 'Chiudi il video'],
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
  $('c-pip').hidden = !document.pictureInPictureEnabled;
  $('volume').value = player.muted ? 0 : player.volume;
  $('mode').textContent = !item || !state.started ? '' : state.mode !== 'convert' ? (item.live ? 'In diretta' : '') : state.heavy ? 'Video convertito dal server' : state.copyAudio === false ? 'Audio convertito dal server' : item.live ? 'In diretta' : '';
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
  $('seek').setAttribute('aria-valuetext', clock(at) + (total ? ' di ' + clock(total) : ''));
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
  'c-pip': () => { if (document.pictureInPictureElement) document.exitPictureInPicture(); else if (player.video) player.video.requestPictureInPicture().catch(() => say('Il riquadro non è disponibile adesso.')); }, 'c-full': full, 'c-stop': stop,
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
      f: full, m: player.mute, i: () => { $('facts').open = !$('facts').open; },
      ...(e.target.tagName === 'BUTTON' ? {} : { ' ': player.toggle }),
      ...(live ? (document.body.dataset.view === 'live' && !$('groups').contains(e.target) ? { ArrowUp: () => zap(-1), ArrowDown: () => zap(1) } : {}) : { ArrowLeft: acts['c-back'], ArrowRight: acts['c-forward'] }),
    } : {}),
  }[e.key];
  if (act) { e.preventDefault(); awake(); act(); }
});

/// Reopens where you left off, without starting anything by itself.
function resume() {
  const c = byId.get(store.get(LAST));
  if (!c || player.item || c.blocked || c.official) return;
  $('stage').hidden = false;
  blocked = c;
  drawAbout();
  drawControls();
  notice('L\'ultima volta guardavi ' + c.name + '.', '', [['Riprendi', () => play(c)]]);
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
''';

const webPlayerJs = r'''
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// The player in the page. It always tries the stream as it is first; only if the browser cannot
// read it (or the picture, or the sound, is missing) does it ask the server to prepare it, and the
// server re-encodes only the track that needs it.
'use strict';
const $ = (id) => document.getElementById(id);
const store = {
  get(k) { try { return localStorage.getItem(k); } catch { return null; } },
  set(k, v) { try { if (v === null) localStorage.removeItem(k); else localStorage.setItem(k, v); } catch { /* never mind */ } },
};
const wait = (ms) => new Promise((done) => setTimeout(done, ms));

const player = (() => {
  const mse = window.MediaSource || window.ManagedMediaSource;
  const canPlay = (type) => (mse ? mse.isTypeSupported(type) : !!document.createElement('video').canPlayType(type));
  /// What this browser reads besides H.264 and AAC, which everyone reads.
  const caps = Object.entries({
    hevc: 'video/mp4; codecs="hvc1.1.6.L120.90"', av1: 'video/mp4; codecs="av01.0.08M.08"', vp9: 'video/mp4; codecs="vp09.00.40.08"',
    ac3: 'audio/mp4; codecs="ac-3"', eac3: 'audio/mp4; codecs="ec-3"', mp3: 'audio/mpeg',
  }).filter(([, type]) => canPlay(type)).map(([name]) => name);

  // Streams we already know must be converted: next time it starts from there right away. "direct"
  // = a track is missing, but it is made that way (a radio).
  const MEMORY = 'palinsestra-web-convert';
  let memory = {};
  try { memory = JSON.parse(store.get(MEMORY)) || {}; } catch { /* start afresh */ }
  const recall = (id) => memory[id];
  function note(id, value) {
    delete memory[id];
    if (value) memory[id] = value;
    memory = Object.fromEntries(Object.entries(memory).slice(-500));
    store.set(MEMORY, JSON.stringify(memory));
  }

  const keyOf = (x) => x.stream || x.id;

  let turn = 0;            // changes at every opening: old responses are ignored
  let video = null, engine = null, session = null, probe = null, timers = [];
  let item = null;         // what is being watched
  let state = {};          // how: { mode, reason, offset, duration, tracks, … }
  let on = {};             // who is listening: change, notice, ended, progress
  let volume = Number(store.get('palinsestra-web-volume') ?? 100), muted = false;

  const later = (ms, work) => { const t = setTimeout(work, ms); timers.push(t); return t; };
  const drop = (s) => { if (s) fetch('web/play/' + s, { method: 'DELETE', keepalive: true }).catch(() => {}); };

  function close() {
    turn++;
    timers.forEach(clearTimeout);
    timers = [];
    if (probe) { probe.abort(); probe = null; }
    if (engine) { try { engine.destroy(); } catch { /* already closed */ } engine = null; }
    if (video) {
      video.pause();
      video.removeAttribute('src');
      video.load();
      video.remove();
      video = null;
    }
    drop(session);
    session = null;
  }

  const scripts = {};
  const script = (name) => scripts[name] ||= new Promise((done, failed) => {
    const s = document.createElement('script');
    s.src = name;
    s.onload = done;
    s.onerror = () => { delete scripts[name]; failed(new Error('Il server non risponde.')); };
    document.head.append(s);
  });

  const position = () => (video ? (state.offset || 0) + video.currentTime : 0);
  const length = () => state.duration || (video && isFinite(video.duration) && !item.live ? (state.offset || 0) + video.duration : 0) || (item && item.total) || 0;

  /// Watch [next]. { id, live, kind, url(from seconds), request, total, at }
  function open(next) {
    item = next;
    item.tries = 0;
    start(recall(keyOf(item)) === 'convert' ? 'convert' : 'direct', item.at || 0);
  }

  function start(mode, at) {
    close();
    const mine = turn, alive = () => mine === turn;
    state = { mode, offset: 0, started: false };
    video = document.createElement('video');
    video.playsInline = true;
    video.autoplay = true;
    video.volume = volume / 100;
    video.muted = muted;
    $('video-box').replaceChildren(video);
    on.notice(null, mode === 'convert' ? 'Preparo il video per il browser…' : 'Un momento…');
    const failed = (why) => { if (alive()) trouble(why); };
    video.onerror = () => failed(video && video.error && video.error.message);
    video.onended = () => {
      if (!alive()) return;
      if (item.live) failed('Il flusso si è interrotto.');
      else on.ended();
    };
    video.onplaying = () => {
      if (!alive()) return;
      on.notice(null, '');
      if (!state.started) {
        state.started = true;
        if (probe) { probe.abort(); probe = null; }
        later(20000, () => { item.tries = 0; });
        if (mode === 'direct' && recall(keyOf(item)) !== 'direct') later(2500, () => { if (alive()) missing(alive); });
      }
      on.change();
    };
    for (const e of ['pause', 'play', 'volumechange', 'loadedmetadata', 'resize']) video.addEventListener(e, () => { if (alive()) on.change(); });
    video.onwaiting = () => { if (alive() && state.started && !video.paused) on.notice(null, 'Un momento…'); };
    video.ontimeupdate = () => { if (alive()) { on.progress(); if (!video.paused && !video.seeking) on.notice(null, ''); } };
    watch(alive, failed);
    (mode === 'convert' ? converted(at, alive) : direct(at, alive))
      .then(() => (alive() ? video.play() : null))
      .catch((e) => {
        if (!alive() || e.name === 'AbortError') return;
        if (e.name === 'NotAllowedError') { on.notice('Il browser aspetta un tuo clic.', '', [['Guarda', () => { on.notice(null, ''); video.play(); }]]); return; }
        if (e.official) { close(); on.official(e.official); return; }
        if (e.final) give(e.message); else failed(e.message);
      });
  }

  /// Format of a channel the address does not tell: the server says so by opening it. The request
  /// stays open until the video starts, so the server reuses the same connection.
  async function sniff(url, alive) {
    probe = new AbortController();
    const r = await fetch(url, { signal: probe.signal });
    if (!alive()) return null;
    if (!r.ok) {
      const data = await r.json().catch(() => ({}));
      throw Object.assign(new Error((data.message || 'Il canale non risponde.') + (/codice (403|451)/.test(data.message) ? ': spesso succede quando un canale si vede solo dal suo Paese.' : '')), { official: data.official, final: true });
    }
    const type = (r.headers.get('content-type') || '').toLowerCase();
    if (type.includes('mpegurl')) return 'hls';
    if (r.headers.get('content-length')) return 'file';
    return type.startsWith('audio/') && !type.includes('mp2t') ? 'native' : 'ts';
  }

  async function direct(at, alive) {
    const url = item.url(at);
    let kind = item.kind;
    if (!kind) kind = await sniff(url, alive);
    if (!alive()) return;
    if (kind === 'hls') return hls(url, alive, at);
    if (kind === 'ts' && item.live) return ts(url, alive);
    // A file: the browser reads MP4 and WebM; not the other containers.
    if (kind === 'file' && item.format && !['mp4', 'm4v', 'mov', 'webm', 'mp3', 'm4a'].includes(item.format)) throw new Error('contenitore');
    if (kind === 'ts') throw new Error('contenitore');
    if (at > 0 && item.shift) state.offset = at;
    else if (at > 0) video.addEventListener('loadedmetadata', () => { if (alive()) video.currentTime = at; }, { once: true });
    video.src = url;
  }

  async function hls(url, alive, at) {
    await script('web/hls.js');
    if (!alive()) return;
    if (!Hls.isSupported()) {
      // Old iPhones and iPads read it by themselves.
      if (!video.canPlayType('application/vnd.apple.mpegurl')) throw Object.assign(new Error('Questo browser è troppo vecchio per guardare i canali.'), { final: true });
      video.src = url;
      return;
    }
    if (item.shift) state.offset = at;
    engine = new Hls({ startPosition: item.live ? -1 : state.mode === 'convert' || item.shift ? 0 : at, backBufferLength: 60, maxBufferLength: 30, enableWorker: false, manifestLoadingMaxRetry: 2, renderTextTracksNatively: true });
    const mine = engine;
    let healed = false;
    engine.on(Hls.Events.BUFFER_CODECS, (_, d) => { state.video = (d.video && d.video.codec) || state.video; state.sound = (d.audio && d.audio.codec) || state.sound; state.known = true; });
    engine.on(Hls.Events.AUDIO_TRACKS_UPDATED, () => { if (alive()) on.change(); });
    engine.on(Hls.Events.ERROR, (_, d) => {
      if (!alive() || !d.fatal) return;
      if (d.type === Hls.ErrorTypes.MEDIA_ERROR && state.started && !healed) { healed = true; mine.recoverMediaError(); return; }
      // Outside its event: it cannot be closed in there.
      setTimeout(() => { if (alive()) trouble(d.details); });
    });
    engine.loadSource(url);
    engine.attachMedia(video);
  }

  async function ts(url, alive) {
    await script('tv/mpegts.js');
    if (!alive()) return;
    if (!window.mpegts || !mpegts.isSupported()) throw new Error('mse');
    engine = mpegts.createPlayer({ type: 'mpegts', isLive: true, url: new URL(url, location.href).href }, { enableWorker: false, lazyLoad: false, autoCleanupSourceBuffer: true, liveBufferLatencyChasing: false });
    engine.on(mpegts.Events.ERROR, (type, detail) => setTimeout(() => { if (alive()) trouble(String(detail)); }));
    engine.on(mpegts.Events.MEDIA_INFO, (i) => { state.video = i.videoCodec; state.sound = i.audioCodec; state.known = true; });
    engine.attachMediaElement(video);
    engine.load();
  }

  async function ask(at, plain) {
    const r = await fetch('web/play', {
      method: 'POST', headers: { Authorization: 'Bearer ' + player.token },
      body: JSON.stringify({ ...item.request(at), caps: plain ? [] : caps, ...(item.track === undefined ? {} : { audio: item.track }) }),
    });
    const d = await r.json().catch(() => ({}));
    if (!r.ok) throw Object.assign(new Error(d.message || 'Il server non risponde.'), { official: d.official, code: d.error, final: d.error !== 'failed' && d.error !== 'slow' });
    return d;
  }

  async function converted(at, alive) {
    const d = await ask(at, item.plain);
    if (!alive()) { drop(d.key); return; }
    await take(d, at, alive);
  }

  async function take(d, at, alive) {
    session = d.key;
    // A catch-up already begins from the right point: the duration is not the piece's.
    Object.assign(state, { offset: at, duration: item.shift ? item.total : d.duration, tracks: d.tracks, track: d.audio, heavy: !d.copyVideo, sound: d.audioCodec, video: d.video, copyAudio: d.copyAudio });
    if (!d.copyVideo || !d.copyAudio) note(keyOf(item), 'convert');
    on.notice(null, 'Un momento…');
    await hls(d.url, alive, at);
    // For `hls` a catch-up has already moved the beginning: the same point applies here.
    state.offset = at;
    on.change();
  }

  /// It works, but perhaps the picture or the sound is missing: formats the browser skips without
  /// saying so. The server decides, by looking at what is really there.
  async function missing(alive) {
    const noPicture = !video.videoWidth;
    const noSound = (state.known && !state.sound) || (video.webkitAudioDecodedByteCount === 0) || video.mozHasAudio === false;
    if (!noPicture && !noSound) return;
    const at = item.live ? 0 : position();
    let d;
    try { d = await ask(at); } catch { return; }
    // There was nothing to convert: it is a radio, or a silent video.
    if (!alive() || (d.copyVideo && d.copyAudio && (noPicture ? !d.video : d.audio === null))) { drop(d.key); if (alive()) note(keyOf(item), 'direct'); return; }
    if (engine) { try { engine.destroy(); } catch { /* already closed */ } engine = null; }
    state.mode = 'convert';
    state.started = false;
    state.known = false;
    await take(d, at, alive).then(() => { if (alive()) return video.play(); }).catch(() => { if (alive()) trouble(); });
  }

  /// Something is wrong: first try converting, then converting everything, then retry calmly. In
  /// the end say so.
  function trouble(why) {
    const at = item.live ? 0 : position() || item.at || 0, { mode, started } = state;
    const ran = started && recall(keyOf(item)) !== undefined;
    close();
    if (mode === 'direct' && !(started && item.live && item.tries === 0 && !/decod|codec|append|media/i.test(why || ''))) { state.mode = 'convert'; start('convert', at); return; }
    if (mode === 'convert' && !started && !item.plain && caps.length) { item.plain = true; start('convert', at); return; }
    if (++item.tries > 3) { give(why && /[a-z] /i.test(why) && !/[{}_]/.test(why) ? why : 'Il flusso si interrompe di continuo.'); return; }
    on.notice(null, ran ? 'Il segnale si è interrotto. Riprovo…' : 'Riprovo…');
    later(1500 * item.tries, () => start(mode, at));
  }

  function give(message) {
    const at = item.live ? 0 : position() || item.at || 0;
    close();
    note(keyOf(item), null);
    on.notice(message, '', [['Riprova', () => { item.tries = 0; item.plain = false; start('direct', at); }], ...(on.other ? on.other(item) : [])]);
    on.change();
  }

  /// A video can stop without giving an error.
  function watch(alive, failed) {
    let last = -1, still = 0;
    const look = () => {
      if (!alive()) return;
      if (video.paused && state.started) still = 0;
      else if (video.currentTime !== last) { still = 0; last = video.currentTime; } else still++;
      // A conversion may take longer to start.
      if (still >= (state.started ? 6 : state.mode === 'convert' ? 16 : 7)) { failed('Il canale non manda più niente.'); return; }
      later(3000, look);
    };
    later(3000, look);
  }

  function seek(to) {
    if (!video || !item || item.live) return;
    to = Math.max(0, Math.min(to, (length() || Infinity) - 2));
    const inside = to - (state.offset || 0);
    let ready = state.mode === 'direct' && !item.shift;
    for (let i = 0; i < video.buffered.length; i++) if (inside >= video.buffered.start(i) && inside < video.buffered.end(i)) ready = true;
    if (ready) { video.currentTime = inside; return; }
    // Further than what is ready: start again from that point.
    start(state.mode, to);
  }

  addEventListener('pagehide', () => { drop(session); session = null; });

  return {
    token: null, caps, open, close, seek, position, length,
    listen(to) { on = to; },
    get item() { return item; },
    get video() { return video; },
    get state() { return state; },
    get engine() { return engine; },
    get volume() { return volume; },
    get muted() { return muted; },
    stop() { close(); item = null; },
    toggle() { if (video) { if (video.paused) video.play().catch(() => {}); else video.pause(); } },
    setVolume(v) { volume = Math.max(0, Math.min(100, v)); muted = false; store.set('palinsestra-web-volume', volume); if (video) { video.volume = volume / 100; video.muted = false; } on.change(); },
    mute() { muted = !muted; if (video) video.muted = muted; on.change(); },
    /// The audio languages: { list: [{ id, name }], now }.
    audio() {
      const name = (code, i) => { try { return code ? new Intl.DisplayNames('it', { type: 'language' }).of(code) : 'Audio ' + (i + 1); } catch { return code; } };
      if (state.mode === 'convert' && state.tracks) return { list: state.tracks.map((t, i) => ({ id: t.index, name: name(t.language, i) })), now: state.track };
      if (engine && engine.audioTracks) return { list: engine.audioTracks.map((t, i) => ({ id: i, name: t.name || name(t.lang, i) })), now: engine.audioTrack };
      return { list: [], now: 0 };
    },
    setAudio(id) {
      if (state.mode === 'convert') { item.track = id; start('convert', item.live ? 0 : position()); } else if (engine) engine.audioTrack = id;
    },
  };
})();
''';

const webLibraryJs = r'''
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
      id: 'replay-' + c.id + '-' + start, stream: 'replay-' + c.id, name: p.title || c.name, about: 'Da rivedere · ' + c.name + ' · ' + span(p), text: p.description, total: end - start,
      // To seek, the archive is reopened further on: it works with every provider.
      shift: true,
      url: (at) => 'replay/' + c.id + '?token=' + encodeURIComponent(me.token) + '&start=' + (start + Math.floor(at)) + '&end=' + end,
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
    say(body.start && Date.parse(body.start) > Date.now() ? 'Registrazione in programma.' : 'Sto registrando.');
    if (done) done();
  });

  /// Records now, for as long as you like.
  function recordCard(c, p) {
    const minutes = make('input', { type: 'number', id: 'rec-minutes', min: '1', max: '1440', value: '60' });
    const go = (stop, title) => record({ channel: c.id, title, stop: new Date(stop).toISOString() }, closeCard);
    openCard('Registra ' + c.name,
      p && make('p', null, 'In onda: ' + p.title + ', fino alle ' + hour(p.stop) + '.'),
      p && make('div', { class: 'actions' }, button('Fino alla fine del programma', () => go(p.stop, p.title), 'main'), button('Tutte le puntate', () => always(c, p.title))),
      make('label', { for: 'rec-minutes' }, 'Oppure per quanti minuti'), minutes,
      make('div', { class: 'actions' }, button('Registra adesso', () => { if (minutes.reportValidity()) go(Date.now() + minutes.value * MINUTE); }, p ? 'plain' : 'main')));
  }
  const always = (c, title) => attempt(async () => {
    await api('POST', 'v1/rules', { text: title, match: 'exact', channelId: c.id }, true);
    await loadRecordings();
    closeCard();
    say('Registro tutte le nuove puntate di «' + title + '» su ' + c.name + '.');
  });

  function programmeCard(c, p) {
    const live = isLive(p), over = Date.parse(p.stop) <= Date.now(), r = recordingOf(c, p), key = reminderKey(c, p), reminder = (shared.state.reminders || {})[key];
    const again = () => programmeCard(c, p);
    openCard(p.title || '(senza titolo)', make('p', { class: 'note' }, c.name + ' · ' + span(p)), make('p', null, p.description || ''), make('div', { class: 'actions' },
      live && button([icon('play'), 'Guarda'], () => { closeCard(); location.hash = '#/canali'; play(c); }, 'main'),
      canReplay(c, p) && button([icon('back'), live ? 'Dall\'inizio' : 'Rivedi'], () => replay(c, p), live ? 'plain' : 'main'),
      !over && features.record && (r ? button([icon('stop'), r.state === 'recording' ? 'Ferma la registrazione' : 'Annulla la registrazione'], () => endRecording(r, again))
        : button([icon('rec'), 'Registra'], () => record({ channel: c.id, title: p.title, start: live ? undefined : p.start, stop: p.stop }, again))),
      !over && features.record && button('Tutte le puntate', () => always(c, p.title)),
      !over && !live && button(reminder ? 'Togli il promemoria' : 'Ricordamelo', () => attempt(async () => {
        await changeShared((s) => { if (reminder) delete s.reminders[key]; else s.reminders[key] = { channel: c.id, channelName: c.name, title: p.title, start: new Date(p.start).toISOString(), stop: new Date(p.stop).toISOString() }; });
        say(reminder ? 'Promemoria tolto.' : 'Te lo ricordo due minuti prima, se Palinsestra è aperta.');
        again();
      })),
      over && !canReplay(c, p) && make('p', { class: 'note' }, 'È già finito, e questo canale non ha un archivio per rivederlo.')));
  }

  /// A channel's programmes, from yesterday to three days ahead.
  function channelCard(c) {
    const box = make('div', { class: 'items' }, make('p', { class: 'note' }, 'Carico la guida…'));
    openCard('Programmi di ' + c.name, box);
    attempt(async () => {
      const from = new Date(Date.now() - (c.replayDays || 0) * DAY - HOUR), to = new Date(Date.now() + 3 * DAY);
      const [list] = await Promise.all([read('v1/channels/' + c.id + '/guide?from=' + from.toISOString() + '&to=' + to.toISOString()), loadRecordings().catch(() => {})]);
      const all = list.filter((p) => p.stop && (Date.parse(p.stop) > Date.now() || canReplay(c, p)));
      box.replaceChildren(...(all.length ? all.map((p) => make('button', { type: 'button', class: 'episode', onclick: () => programmeCard(c, p) }, make('span', null, make('small', null, span(p) + ' '), make('b', null, p.title)), make('small', null, isLive(p) ? 'In onda' : recordingOf(c, p) ? 'Si registra' : Date.parse(p.stop) < Date.now() ? 'Da rivedere' : '')))
        : [make('p', { class: 'note' }, 'Nessuna guida per questo canale.')]));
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
    $('guide-days').replaceChildren(pill('Adesso', false, () => { gridDay = today; guide(); toTime(Date.now()); }), pill('Stasera', false, () => { gridDay = today; guide(); toTime(new Date().setHours(21, 0, 0, 0)); }),
      ...[-1, 0, 1, 2, 3, 4, 5, 6].map((n) => pill(day(dayAt(n)), gridDay === dayAt(n), () => { gridDay = dayAt(n); guide(); })));
    $('grid-in').style.width = side() + 1440 * scale() + 'px';
    $('grid-in').style.height = TOP + gridList.length * LINE + 'px';
    $('grid-hours').replaceChildren(...Array.from({ length: 48 }, (_, i) => { const e = make('span', null, String(Math.floor(i / 2)).padStart(2, '0') + (i % 2 ? ':30' : ':00')); e.style.left = side() + i * 30 * scale() + 'px'; return e; }));
    for (const e of $('grid-in').querySelectorAll('.grid-row, #grid-now, .empty')) e.remove();
    if (gridDay === today) { const e = make('div', { id: 'grid-now' }); e.style.left = side() + (Date.now() - gridDay) / MINUTE * scale() + 'px'; $('grid-in').append(e); if (!$('grid').dataset.moved) toTime(Date.now()); }
    $('grid').dataset.moved = '1';
    if (!gridList.length) $('grid-in').append(make('p', { class: 'empty' }, 'Nessun canale in questo gruppo.'));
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
      e = make('div', { class: 'grid-row', 'data-id': c.id, 'data-state': state }, make('button', { type: 'button', class: 'channel', onclick: () => channelCard(c) }, logo(c), make('span', null, c.name), drmMark(c)));
      e.style.top = TOP + i * LINE + 'px';
      e.style.width = side() + 1440 * scale() + 'px';
      for (const p of list || []) {
        const a = Math.max(Date.parse(p.start), gridDay), b = Math.min(Date.parse(p.stop), gridDay + DAY);
        if (!(b > a)) continue;
        const x = make('button', { type: 'button', title: p.title, class: isLive(p) ? 'on' : Date.parse(p.stop) < Date.now() ? 'past' : null, onclick: () => programmeCard(c, p) }, make('b', null, p.title), make('small', null, hour(p.start) + (canReplay(c, p) && !isLive(p) ? ' · da rivedere' : '')));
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
    say(r.state === 'recording' ? 'Registrazione fermata: la trovi tra quelle fatte.' : 'Registrazione annullata.');
    if (done) done();
  });
  function removeRecording(r, done) {
    openCard('Eliminare «' + r.title + '»?', make('p', null, 'Il file sparisce dal server, per tutti.'), make('div', { class: 'actions' }, button('Elimina', () => attempt(async () => { await api('DELETE', 'v1/recordings/' + r.id, undefined, true); closeCard(); done(); }), 'main'), button('Annulla', closeCard)));
  }
  const playRecording = (r) => playItem({
    id: 'recording-' + r.id, name: r.title, about: 'Registrazione · ' + r.channel + ' · ' + span(r), kind: 'file', format: r.mp4 || /\.mp4$/.test(r.file || '') ? 'mp4' : 'ts',
    url: () => 'recordings/' + r.id + '?token=' + encodeURIComponent(me.token), request: () => ({ kind: 'recording', id: r.id }),
  });

  let pageTimer;
  async function recordingsPage() {
    clearTimeout(pageTimer);
    const again = () => { if (location.hash === '#/registrazioni') return recordingsPage(); return undefined; };
    let rules = [];
    await Promise.all([loadRecordings(), features.record ? read('v1/rules', true).then((r) => { rules = r; }) : null]);
    if (location.hash !== '#/registrazioni') return;
    const by = (state) => recordings.filter((r) => r.state === state), newest = (a, b) => (a.start < b.start ? 1 : -1);
    const row = (r, ...actions) => make('div', { class: 'item' }, make('div', null, make('b', null, r.state === 'recording' && make('span', { class: 'dot' }), r.title), make('small', null, [r.channel, span(r), r.bytes ? size(r.bytes) : '', r.paused ? 'in pausa' : ''].filter(Boolean).join(' · ')), r.error && make('small', { class: 'bad' }, ' ' + r.error)), make('div', { class: 'actions' }, actions));
    const lists = [
      ['In corso', by('recording').map((r) => row(r, features.record && button('Ferma', () => endRecording(r, again))))],
      ['In programma', by('scheduled').sort((a, b) => -newest(a, b)).map((r) => row(r, features.record && button('Annulla', () => endRecording(r, again))))],
      ['Fatte', [...by('done'), ...by('failed')].sort(newest).map((r) => row(r, r.url && button([icon('play'), 'Guarda'], () => playRecording(r), 'main'), r.url && make('a', { class: 'plain', href: 'recordings/' + r.id + '?token=' + encodeURIComponent(me.token), download: r.title }, 'Scarica'), features.record && button('Elimina', () => removeRecording(r, again))))],
      ['Automatiche', rules.map((r) => make('div', { class: 'item' }, make('div', null, make('b', null, r.label || r.text), make('small', null, (r.channel || 'Tutti i canali') + ' · ' + (r.enabled ? r.planned + ' in programma' : 'spenta'))), make('div', { class: 'actions' },
        button(r.enabled ? 'Spegni' : 'Accendi', () => attempt(async () => { await api('PUT', 'v1/rules/' + r.id, { ...r, enabled: !r.enabled }, true); await again(); })), button('Elimina', () => attempt(async () => { await api('DELETE', 'v1/rules/' + r.id, undefined, true); await again(); })))))],
    ].filter(([, rows]) => rows.length);
    $('page').replaceChildren(make('div', { class: 'stack' }, make('h1', null, 'Registrazioni'), lists.map(([name, rows]) => section(name, make('div', { class: 'items' }, rows))),
      !lists.length && make('p', { class: 'note' }, features.record ? 'Ancora niente. Per registrare apri un programma dalla guida, o premi «Registra» sotto a un canale.' : 'Ancora niente da vedere.')));
    pageTimer = setTimeout(() => { if (!document.hidden && !$('card').open && !$('page').contains(document.activeElement)) again(); else pageTimer = setTimeout(again, 10000); }, 10000);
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
    notice('Finito.', '', [...(item && item.after ? [['Puntata successiva', item.after]] : []), ['Rivedi', () => player.open({ ...item, at: 0 })], ['Chiudi', stop]]);
  }

  const facts = (t) => [t.year, t.genre || t.category, t.duration ? Math.round(t.duration / 60) + ' min' : '', t.rating ? 'voto ' + String(t.rating).replace('.', ',') : ''].filter(Boolean).join(' · ');
  function cover(t) {
    const e = make('span', { class: 'cover' }, t.name);
    if (t.poster) { const i = new Image(); i.alt = ''; i.loading = 'lazy'; i.onerror = () => i.remove(); i.src = t.poster; e.append(i); }
    return e;
  }
  function poster(kind, t) {
    const s = kind === 'movie' && seen.entries.get('movie/' + t.id);
    return make('button', { type: 'button', class: 'poster', onclick: () => titleCard(kind, t) }, cover(t), s && !s.watched && s.duration ? make('span', { class: 'progress' }, Object.assign(make('span'), { style: 'width:' + s.position / s.duration * 100 + '%' })) : null, make('b', null, t.name), make('small', null, t.note || [s && s.watched && 'visto', t.year, t.rating && 'voto ' + String(t.rating).replace('.', ',')].filter(Boolean).join(' · ')));
  }
  const ofEntry = (x) => (x.seriesId === undefined ? { ...x, name: x.title } : { kind: 'series', id: x.seriesId, name: x.seriesName, poster: x.poster, category: x.category, note: 'S' + x.season + ' E' + x.number });

  async function catalogue(kind, here) {
    const still = () => location.hash === here;
    const [categories] = await Promise.all([read('tv/films/' + kind + '/categories'), loadSeen()]);
    if (!still()) return;
    const once = new Set(), newest = (a, b) => (a.at < b.at ? 1 : -1);
    const started = [...seen.entries.values()].filter((x) => x.kind === kind && !x.watched).sort(newest).filter((x) => kind === 'movie' || (!once.has(x.seriesId) && once.add(x.seriesId))).map(ofEntry);
    const saved = [...seen.list.values()].filter((x) => x.kind === kind).sort(newest).map((x) => ({ ...x, name: x.title }));
    const category = make('select', { 'aria-label': 'Categoria' }, new Option('Tutte le categorie', ''), ...categories.map((c) => new Option(c.name + ' (' + c.count + ')', c.id)));
    const sort = make('select', { 'aria-label': 'Ordine' }, new Option('Aggiunti di recente', 'added'), new Option('Ordine del fornitore', 'server'), new Option('Dalla A alla Z', 'name'));
    const text = make('input', { type: 'search', placeholder: 'Cerca un titolo', 'aria-label': 'Cerca un titolo' });
    const grid = make('div', { class: 'posters' }), count = make('p', { class: 'note', role: 'status' }), more = button('Mostra altri', () => load(false));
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
      count.textContent = d.total ? (d.total === 1 ? 'Un titolo' : d.total.toLocaleString('it-IT') + ' titoli') : 'Nessun titolo.';
      more.hidden = offset >= d.total;
    });
    category.onchange = sort.onchange = () => load(true);
    let typing;
    text.oninput = () => { clearTimeout(typing); typing = setTimeout(() => load(true), 300); };
    $('page').replaceChildren(make('div', { class: 'stack' },
      make('div', { class: 'head' }, make('h1', null, kind === 'movie' ? 'Film' : 'Serie'), make('label', null, text), make('label', null, category), make('label', null, sort)),
      !!started.length && section('Continua a guardare', make('div', { class: 'shelf' }, started.map((t) => poster(kind, t)))),
      !!saved.length && section('La mia lista', make('div', { class: 'shelf' }, saved.map((t) => poster(kind, t)))),
      section(kind === 'movie' ? 'Tutti i film' : 'Tutte le serie', count, grid, make('div', { class: 'actions' }, more))));
    load(true);
  }

  function titleCard(kind, t) {
    openCard(t.name, make('p', { class: 'note' }, 'Un momento…'));
    attempt(async () => {
      const [d] = await Promise.all([read('tv/films/' + kind + '/' + t.id), loadSeen()]);
      const episodes = (d.seasons || []).flatMap((s) => s.episodes), base = { poster: d.poster || t.poster || undefined, category: t.category || undefined };
      const entryOf = (e) => (e ? { kind: 'series', id: e.id, title: e.title, seriesId: t.id, seriesName: t.name, season: e.season, number: e.number, format: e.format, ...base } : { kind: 'movie', id: t.id, title: t.name, format: d.format, ...base });
      const start = (e, over) => {
        const entry = entryOf(e), old = seen.entries.get(keyOf(entry)), format = ((e ? e.format : d.format) || 'mp4').toLowerCase(), next = e && episodes[episodes.indexOf(e) + 1];
        playItem({
          id: keyOf(entry), entry, next: next && entryOf(next), after: next && (() => start(next)), name: e ? t.name + ' · S' + e.season + ' E' + e.number : t.name, about: e ? e.title : facts({ ...t, ...d }), text: e ? '' : d.plot || d.description,
          kind: format === 'm3u8' ? 'hls' : 'file', format, total: (e ? e.duration : d.duration) || 0, at: !over && old && !old.watched ? Math.max(0, (old.position || 0) - 3) : 0,
          url: () => entry.kind + '/web/' + encodeURIComponent(me.token) + '/' + entry.id + '.' + format,
          request: () => ({ kind: entry.kind, id: String(entry.id), format }),
        });
      };
      const own = () => seen.list.has(kind + '/' + t.id), draw = () => {
        const s = kind === 'movie' ? seen.entries.get('movie/' + t.id) : null, going = s && !s.watched && s.position > 10;
        const mine = [...seen.entries.values()].filter((x) => x.seriesId === t.id && x.kind === 'series').sort((a, b) => (a.at < b.at ? 1 : -1))[0], last = (mine && !mine.watched && episodes.find((e) => e.id === mine.id)) || episodes.find((e) => !(seen.entries.get('series/' + e.id) || {}).watched) || episodes[0];
        openCard(t.name, make('div', { class: 'film' }, cover({ ...t, poster: base.poster }), make('div', null, make('p', { class: 'note' }, facts({ ...t, ...d })), make('p', null, d.plot || d.description || ''), make('div', { class: 'actions' },
          kind === 'movie' ? [button([icon('play'), going ? 'Riprendi da ' + clock(s.position) : 'Guarda'], () => start(null), 'main'), going && button('Dall\'inizio', () => start(null, true))]
            : last && button([icon('play'), 'S' + last.season + ' E' + last.number], () => start(last), 'main'),
          button([icon('star', own()), own() ? 'Nella mia lista' : 'La mia lista'], () => { remember([own() ? { kind, id: t.id, title: t.name, removed: true } : { kind, id: t.id, title: t.name, year: t.year || undefined, rating: t.rating || undefined, ...base }], 'list'); draw(); }, 'plain', { 'aria-pressed': String(own()) }),
          s && button(s.watched ? 'Segna da vedere' : 'Segna come visto', () => { remember([{ ...s, position: 0, watched: !s.watched }]); draw(); })))),
        (d.seasons || []).map((x) => make('details', { open: !last || x.episodes.includes(last) }, make('summary', null, 'Stagione ' + (x.number ?? x.season ?? (x.episodes[0] || {}).season)), x.episodes.map((e) => { const w = seen.entries.get('series/' + e.id); return make('button', { type: 'button', class: 'episode', onclick: () => start(e) }, make('span', null, e.number + '. ' + e.title), make('small', null, w && w.watched ? 'visto' : w && w.position ? 'a ' + clock(w.position) : e.duration ? Math.round(e.duration / 60) + ' min' : '')); }))));
      };
      draw();
    });
  }

  // ---------------------------------------------------------------- search

  async function searchPage(text, here) {
    const words = plain(text).split(/\s+/).filter(Boolean), found = channels.filter((c) => !c.again && words.every((w) => c.find.includes(w)));
    const head = make('h1', null, 'Risultati per «' + text + '»'), wait = make('p', { class: 'note', role: 'status' }, 'Cerco anche nella guida' + (features.films ? ', tra i film e le serie' : '') + '…'), box = make('div', { class: 'stack' }, head);
    if (found.length) box.append(section('Canali', make('div', { class: 'items' }, found.slice(0, 30).map((c) => make('div', { class: 'item' }, make('div', { class: 'title', style: 'display:flex;gap:12px;align-items:center' }, logo(c), make('div', null, make('b', null, c.name), make('small', null, c.groupName))), make('div', { class: 'actions' }, button([icon('play'), 'Guarda'], () => { location.hash = '#/canali'; play(c); }, 'main'), button('Programmi', () => channelCard(c)))))), found.length > 30 && make('p', { class: 'note' }, 'E altri ' + (found.length - 30) + ': aggiungi una parola.')));
    box.append(wait);
    $('page').replaceChildren(box);
    const q = encodeURIComponent(text), none = () => ({ titles: [] });
    const [programmes, movies, series] = await Promise.all([read('v1/search?q=' + q).catch(() => []), features.films ? read('tv/films/movie?limit=20&q=' + q).catch(none) : none(), features.films ? read('tv/films/series?limit=20&q=' + q).catch(none) : none()]);
    if (location.hash !== here) return;
    for (const [kind, name, d] of [['movie', 'Film', movies], ['series', 'Serie', series]]) if (d.titles.length) wait.before(section(name, make('div', { class: 'shelf' }, d.titles.map((t) => poster(kind, t)))));
    if (programmes.length) wait.before(section('Nella guida', make('div', { class: 'items' }, programmes.slice(0, 60).map((p) => ({ p, c: byId.get(p.channelId) })).filter((x) => x.c).map(({ p, c }) => make('button', { type: 'button', class: 'episode', onclick: () => programmeCard(c, p) }, make('b', null, p.title), make('small', null, p.channel + ' · ' + span(p)))))));
    if (box.children.length > 2) wait.remove(); else wait.textContent = 'Niente con queste parole: prova a scriverne di meno.';
  }

  function page(path, rest) {
    clearTimeout(pageTimer);
    const here = location.hash;
    $('page').scrollTop = 0;
    $('page').replaceChildren(make('p', { class: 'note' }, 'Un momento…'));
    attempt(async () => {
      try {
        if (path === 'registrazioni') await recordingsPage();
        else if (path === 'cerca') { $('search-text').value = rest; await searchPage(rest, here); } else await catalogue(path === 'film' ? 'movie' : 'series', here);
      } catch (e) { $('page').replaceChildren(make('p', { class: 'bad' }, e.message), button('Riprova', () => page(path, rest))); }
    });
  }

  return { guide, page, channelCard, programmeCard, recordCard, replay, save, ended };
})();
''';

const adminHtml = r'''
<!DOCTYPE html>
<!-- SPDX-License-Identifier: GPL-3.0-or-later -->
<!-- Copyright (C) 2026 Palinsestra contributors -->
<html lang="it">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="color-scheme" content="dark light">
<title>Amministrazione · Palinsestra</title>
<link rel="icon" href="data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 16 16'%3E%3Crect width='16' height='16' rx='4' fill='%231c5a4c'/%3E%3Cpath d='M4 4h8M4 8h5M4 12h7' stroke='%23ffd166' stroke-width='2' stroke-linecap='round'/%3E%3C/svg%3E">
<link rel="stylesheet" href="admin.css">
</head>
<body>
<header><h1>Amministrazione</h1><a href="./">Guarda i canali</a><button id="logout" hidden>Esci</button></header>
<p id="message" role="status" aria-live="polite"></p>
<main>
<form id="login">
  <h2>Accesso</h2>
  <label for="token">Token di amministrazione</label>
  <input id="token" type="password" autocomplete="current-password" required aria-describedby="token-help">
  <p id="token-help">È nel file <code>server-token</code> della cartella dei dati, oppure in <code>PALINSESTRA_TOKEN</code>.</p>
  <label class="check"><input type="checkbox" id="remember"> Resta collegato su questo browser</label>
  <button>Entra</button>
</form>
<div id="panel" hidden>
<nav aria-label="Sezioni"><label class="sr" for="find">Cerca tra le impostazioni</label><input id="find" type="search" placeholder="Cerca un'impostazione" autocomplete="off"><div id="menu"></div><ul id="matches" hidden></ul></nav>
<div id="sections">
  <section id="panoramica" aria-labelledby="h-streams" hidden>
    <h2 id="h-streams">Panoramica</h2>
    <dl id="overview"></dl>
    <ul id="alerts"></ul>
    <h3>In visione adesso</h3>
    <ul id="streams"></ul>
  </section>
  <section id="playlist" aria-labelledby="h-sources" data-group="Contenuti" hidden>
    <h2 id="h-sources">Playlist</h2>
    <ul id="sources"></ul>
    <button type="button" id="refresh">Aggiorna tutte</button>
    <button type="button" id="open-lists" class="plain">Gruppi e ordine dei canali</button>
    <details class="add"><summary>Aggiungi una playlist</summary><form id="add-source">
      <label for="source-name">Nome</label>
      <input id="source-name" maxlength="200" autocomplete="off">
      <label for="source-location">Indirizzo, o file nella cartella delle playlist</label>
      <input id="source-location" required autocomplete="off">
      <button>Aggiungi playlist</button>
    </form></details>
    <details class="add"><summary>Canali gratuiti di WorldLiveTV</summary>
    <p>Canali gratuiti, scelti per liste e gruppi: nessun link da cercare. WorldLiveTV è un progetto separato da Palinsestra e funziona dall'Italia. Serve il suo componente sul server: se manca, il pulsante qui sotto dice come aggiungerlo.</p>
    <button type="button" id="wl-open" class="plain">Scegli o cambia le liste di WorldLiveTV</button>
    <form id="wl-form" hidden>
      <div id="wl-lists"></div>
      <button>Aggiungi le liste scelte</button>
    </form>
    </details>
  </section>
  <section id="guide" aria-labelledby="h-guides" hidden>
    <h2 id="h-guides">Guide EPG</h2>
    <ul id="guides"></ul>
    <details class="add"><summary>Aggiungi una guida</summary><form id="add-guide">
      <label for="guide-name">Nome</label>
      <input id="guide-name" required maxlength="200" autocomplete="off">
      <label for="guide-location">Indirizzo XMLTV</label>
      <input id="guide-location" required autocomplete="off">
      <button>Aggiungi guida</button>
    </form></details>
  </section>
  <section id="canali" aria-labelledby="h-channels" hidden>
    <h2 id="h-channels">Canali e link</h2>
    <p>Il link del server va bene per ogni lettore di casa. Quello originale è del fornitore: può contenere utente e password, e all'inizio sono coperti.</p>
    <form id="find-channel" role="search">
      <label for="channel-text">Cerca un canale o un gruppo</label>
      <div class="row"><input id="channel-text" type="search" autocomplete="off"><button>Cerca</button></div>
    </form>
    <p id="channel-count" role="status"></p>
    <ul id="channels"></ul>
    <button type="button" id="channel-more" class="plain" hidden>Mostra altri</button>
  </section>
  <section id="registrazioni" aria-labelledby="h-recordings" data-group="Registrazioni" hidden>
    <h2 id="h-recordings">Registrazioni</h2>
    <p id="space"></p>
    <ul id="recordings"></ul>
    <details class="add"><summary>Registra un canale</summary><form id="add-recording">
      <p id="rec-margins"></p>
      <label for="rec-channel">Canale</label>
      <input id="rec-channel" list="rec-channels" required autocomplete="off">
      <datalist id="rec-channels"></datalist>
      <label for="rec-title">Titolo (vuoto = quello della guida)</label>
      <input id="rec-title" maxlength="200" autocomplete="off">
      <label for="rec-start">Inizio (vuoto = adesso)</label>
      <input id="rec-start" type="datetime-local">
      <label for="rec-minutes">Durata in minuti</label>
      <input id="rec-minutes" type="number" min="1" max="1440" value="60" required>
      <button>Registra</button>
    </form></details>
  </section>
  <section id="automatiche" aria-labelledby="h-rules" hidden>
    <h2 id="h-rules">Registrazioni automatiche</h2>
    <p>Una regola cerca un titolo nella guida e registra da sola ogni nuova puntata dei prossimi 7 giorni. Le repliche si saltano. Bastano il titolo e, se vuoi, il canale: il resto sta nelle opzioni avanzate.</p>
    <ul id="rules"></ul>
    <p class="row"><button type="button" id="rules-export" class="plain">Esporta le regole</button> <button type="button" id="rules-import" class="plain">Importa da un file…</button><input type="file" id="rules-file" accept=".json,application/json" hidden></p>
    <details class="add" id="rule-box"><summary id="rule-heading">Nuova regola</summary><form id="add-rule">
      <label for="rule-text">Titolo da cercare</label>
      <input id="rule-text" required maxlength="200" autocomplete="off">
      <label for="rule-match">Il titolo</label>
      <select id="rule-match"><option value="contains">contiene queste parole</option><option value="startsWith">inizia così</option><option value="exact">è proprio questo</option><option value="regex">corrisponde a un'espressione regolare</option></select>
      <p id="rule-regex-help" class="hint" hidden>Esempi: <code>^tg\d</code> (inizia con «tg» e una cifra), <code>film|cinema</code> (uno dei due), <code>s\d{2}e\d{2}</code>. Niente <code>(?=…)</code>, <code>(?!…)</code> né <code>\1</code>: per escludere qualcosa usa «Non deve contenere» nelle opzioni avanzate.</p>
      <label class="check"><input type="checkbox" id="rule-everywhere"> Cerca anche in sottotitolo e trama</label>
      <label for="rule-channel">Solo su questi canali o gruppi (nessuno = tutti)</label>
      <div class="row"><input id="rule-channel" list="rule-places" autocomplete="off" placeholder="Scrivi il nome e scegli dall'elenco"> <button type="button" id="rule-place-add" class="plain">Aggiungi</button></div>
      <datalist id="rule-places"></datalist>
      <ul id="rule-where" class="chips" aria-label="Canali e gruppi scelti"></ul>
      <fieldset>
        <legend>Giorni (nessuno = tutti)</legend>
        <div id="rule-days" class="days"></div>
      </fieldset>
      <label for="rule-from">Inizia dalle (facoltativo)</label>
      <input id="rule-from" type="time">
      <label for="rule-to">e non oltre le (facoltativo)</label>
      <input id="rule-to" type="time">
      <label for="rule-keep">Registrazioni da tenere: le più vecchie si eliminano (0 = tutte)</label>
      <input id="rule-keep" type="number" min="0" max="1000" value="0" required>
      <details class="more" id="rule-more"><summary>Opzioni avanzate</summary>
        <label for="rule-label">Nome della regola (vuoto = il titolo cercato)</label>
        <input id="rule-label" maxlength="100" autocomplete="off">
        <label class="check"><input type="checkbox" id="rule-case"> Distingui maiuscole e minuscole</label>
        <label for="rule-include">Deve contenere almeno una di queste (una per riga)</label>
        <textarea id="rule-include" rows="2" placeholder="prima visione"></textarea>
        <label for="rule-exclude">Non deve contenere nessuna di queste (una per riga)</label>
        <textarea id="rule-exclude" rows="2" placeholder="replica"></textarea>
        <p class="hint">Si cerca in titolo, sottotitolo e trama. Per cercare in un posto solo comincia la riga con <code>titolo:</code>, <code>sottotitolo:</code> o <code>trama:</code>.</p>
        <label for="rule-repeats">Se una puntata torna in onda</label>
        <select id="rule-repeats"><option value="skip">registrala una volta sola</option><option value="perChannel">una volta per ogni canale</option><option value="all">registra ogni messa in onda</option></select>
        <label for="rule-date-from">Vale dal giorno (facoltativo)</label>
        <input id="rule-date-from" type="date">
        <label for="rule-date-to">fino al giorno (facoltativo)</label>
        <input id="rule-date-to" type="date">
        <label for="rule-min">Durata minima in minuti (0 = qualsiasi)</label>
        <input id="rule-min" type="number" min="0" max="1440" value="0">
        <label for="rule-max">Durata massima in minuti (0 = qualsiasi)</label>
        <input id="rule-max" type="number" min="0" max="1440" value="0">
        <label for="rule-before">Minuti in più prima (vuoto = come nelle impostazioni)</label>
        <input id="rule-before" type="number" min="0" max="120">
        <label for="rule-after">Minuti in più dopo (vuoto = come nelle impostazioni)</label>
        <input id="rule-after" type="number" min="0" max="240">
        <label for="rule-folder">Sottocartella delle registrazioni (vuoto = nessuna)</label>
        <input id="rule-folder" maxlength="200" autocomplete="off" placeholder="Serie/Montalbano">
        <label for="rule-file">Nome dei file (vuoto = data-ora-canale-trasmissione)</label>
        <input id="rule-file" maxlength="120" autocomplete="off" placeholder="{title} {date}">
        <p class="hint">Puoi usare <code>{title}</code>, <code>{channel}</code>, <code>{date}</code> e <code>{time}</code>. I segni che Windows non accetta si tolgono da soli.</p>
        <label for="rule-limit">Fermati dopo questo numero di registrazioni (0 = mai)</label>
        <input id="rule-limit" type="number" min="0" max="10000" value="0">
        <label for="rule-priority">Se il fornitore non ha collegamenti liberi</label>
        <select id="rule-priority"><option value="2">questa regola passa davanti alle altre</option><option value="1" selected>vale chi è arrivato prima</option><option value="0">questa regola lascia il posto</option></select>
        <p class="hint">Vale per gli abbonamenti che dichiarano quanti collegamenti danno (Xtream Codes). Chi resta fuori prende la prossima replica. Le registrazioni scelte a mano non si toccano mai.</p>
      </details>
      <button type="button" id="rule-preview" class="plain">Che cosa registrerebbe?</button>
      <button id="rule-save">Salva regola</button>
      <button type="button" id="rule-cancel" class="plain" hidden>Annulla le modifiche</button>
      <ul id="rule-found" hidden></ul>
    </form></details>
  </section>
  <section id="collega" aria-labelledby="h-tv" data-group="Chi guarda" hidden>
    <h2 id="h-tv">Collega una TV</h2>
    <p>Per guardare da un PC, un telefono o un tablet basta aprire <a id="web-url" href="./"></a>: la pagina mostra un codice da scrivere qui sotto, oppure entri col token.</p>
    <p>Sulla TV LG apri l'app Palinsestra, oppure <code id="tv-url"></code> nel browser; su Android TV, Fire TV e nelle altre app scegli «Aggiungi playlist», «Server Palinsestra» e poi «Collega con un codice». Compare un codice di sei cifre da scrivere qui. Chi si collega potrà anche registrare (per un utente, se glielo permetti). Una TV collegata prima di questa versione va ricollegata.</p>
    <form id="pair-tv">
      <label for="tv-code">Codice mostrato dalla TV o dal browser</label>
      <input id="tv-code" required inputmode="numeric" maxlength="9" autocomplete="off">
      <label for="tv-user">Chi la usa</label>
      <select id="tv-user"></select>
      <button>Collega</button>
    </form>
  </section>
  <section id="utenti" aria-labelledby="h-users" hidden>
    <h2 id="h-users">Utenti</h2>
    <p>Facoltativi: ognuno ha i suoi indirizzi e vede solo ciò che gli interessa. Gli indirizzi qui sopra restano per tutti e mostrano tutto.</p>
    <ul id="users"></ul>
    <form id="edit-user" hidden aria-labelledby="h-edit-user">
      <h3 id="h-edit-user" tabindex="-1"></h3>
      <label for="user-web">Il suo indirizzo per guardare dal browser</label>
      <div class="row"><input id="user-web" readonly aria-describedby="user-web-help"><button type="button" data-copy="user-web">Copia indirizzo</button></div>
      <p id="user-web-help">Lo apre una volta sul telefono, sul tablet o sul PC e resta dentro. Chi ce l'ha entra al posto suo: dallo solo a lui.</p>
      <label for="user-playlist">La sua playlist M3U</label>
      <div class="row"><input id="user-playlist" readonly><button type="button" data-copy="user-playlist">Copia playlist</button></div>
      <label for="user-guide">La sua guida XMLTV</label>
      <div class="row"><input id="user-guide" readonly><button type="button" data-copy="user-guide">Copia guida</button></div>
      <label for="user-rename">Nome</label>
      <input id="user-rename" required maxlength="60" autocomplete="off">
      <label class="check"><input type="checkbox" id="user-recordings"> Vede le registrazioni</label>
      <label class="check"><input type="checkbox" id="user-films"> Vede film e serie</label>
      <label class="check"><input type="checkbox" id="user-record"> Può registrare, dalle TV e dalle app collegate con il suo indirizzo</label>
      <label class="check"><input type="checkbox" id="user-providerLinks"> Vede il link originale dei canali, con le credenziali del tuo abbonamento se ci sono</label>
      <fieldset>
        <legend>Gruppi da nascondere (con i loro sottogruppi)</legend>
        <div id="user-groups"></div>
      </fieldset>
      <button>Salva preferenze</button>
      <button type="button" id="user-token" class="plain">Cambia i suoi indirizzi</button>
      <button type="button" id="user-close" class="plain">Chiudi</button>
    </form>
    <details class="add"><summary>Aggiungi un utente</summary><form id="add-user">
      <label for="user-name">Nome</label>
      <input id="user-name" required maxlength="60" autocomplete="off">
      <button>Aggiungi utente</button>
    </form></details>
  </section>
  <section id="lettori" aria-labelledby="h-links" hidden>
    <h2 id="h-links">Altri lettori: Kodi, VLC…</h2>
    <p>Incollali in Kodi, VLC o in qualsiasi lettore. Chi li ha può guardare i canali, ma non cambiare le impostazioni.</p>
    <label for="playlist-url">Playlist M3U</label>
    <div class="row"><input id="playlist-url" readonly><button type="button" data-copy="playlist-url">Copia playlist</button></div>
    <label for="guide-url">Guida XMLTV</label>
    <div class="row"><input id="guide-url" readonly><button type="button" data-copy="guide-url">Copia guida</button></div>
  </section>
  <section id="dispositivi" aria-labelledby="h-devices" hidden>
    <h2 id="h-devices">Dispositivi associati</h2>
    <p>TV LG, Android TV, telefoni e computer dove Palinsestra ha le sue playlist: il server le tiene uguali alle proprie, nei due sensi, con gruppi e ordine dei canali. Se un dispositivo è spento, le modifiche gli arrivano quando riapre Palinsestra. Non serve a chi guarda già dal server: vedrebbe tutto doppio.</p>
    <ul id="devices"></ul>
    <button type="button" id="device-sync" class="plain" hidden>Confronta adesso</button>
    <h3>Associa un dispositivo</h3>
    <p>Lì apri Palinsestra e fatti mostrare il codice: sulla TV LG «Gestisci dal telefono o dal computer», altrove Impostazioni › Altri dispositivi › Collega un dispositivo.</p>
    <ul id="found"></ul>
    <button type="button" id="device-search">Cerca in rete</button>
    <form id="add-device">
      <label for="device-address">Indirizzo (lo riempie la ricerca, o scrivilo a mano: è quello mostrato col codice)</label>
      <input id="device-address" required autocomplete="off" autocapitalize="none" spellcheck="false" placeholder="192.168.1.50">
      <label for="device-code">Codice di sei cifre</label>
      <input id="device-code" required inputmode="numeric" maxlength="9" autocomplete="off">
      <label class="check"><input type="checkbox" id="device-keep" checked> Tieni uguali le playlist</label>
      <label class="check"><input type="checkbox" id="device-own"> Ma gruppi nascosti, ordine e playlist spente li decide il dispositivo</label>
      <p>La prima volta le playlist si uniscono, senza doppioni e senza cancellare nulla; dove le scelte sono diverse valgono quelle del server. Al dispositivo arrivano anche indirizzi e password, senza cifratura: fallo solo nella rete di casa. Chi lo usa vede tutto, anche i gruppi che hai nascosto a un utente: per lui usa «Collega una TV».</p>
      <button>Associa</button>
    </form>
  </section>
  <section id="installa" aria-labelledby="h-install" hidden>
    <h2 id="h-install">Installa su TV e telefoni</h2>
    <p id="install-missing" class="bad" hidden>A questo server manca il componente per installare: aggiornalo.</p>
    <p>Senza chiavette. Prima dai al server i file d'installazione: <code>palinsestra-standard.apk</code> (Android 10 e successivi), <code>palinsestra-legacy.apk</code> (Android 8 e 9, Fire OS 7) e il file <code>.ipk</code> per le TV LG. Sceglie lui quello giusto.</p>
    <ul id="install-files"></ul>
    <label for="install-file">Aggiungi o sostituisci un file</label>
    <input type="file" id="install-file" accept=".apk,.ipk">
    <h3>Telefoni, tablet e app Downloader</h3>
    <p>Apri dal dispositivo, nella rete di casa: <a id="install-url" href="installa/"></a></p>
    <h3>TV</h3>
    <label for="install-kind">Che TV è</label>
    <select id="install-kind"><option value="androidTv">Android TV, Google TV o box</option><option value="fireTv">Fire TV</option><option value="lg">TV LG</option></select>
    <ol id="install-steps"></ol>
    <button type="button" id="install-search">Cerca le TV pronte</button>
    <ul id="install-targets"></ul>
    <form id="install-form">
      <label for="install-address">Indirizzo della TV (lo riempie la ricerca)</label>
      <input id="install-address" required autocomplete="off" inputmode="decimal" placeholder="192.168.1.50">
      <div id="install-code-field">
        <label for="install-code" id="install-code-label"></label>
        <input id="install-code" autocomplete="off" autocapitalize="none" spellcheck="false">
      </div>
      <div id="install-port-field">
        <label for="install-port">Porta accanto al codice (vuota: la trovo io)</label>
        <input id="install-port" inputmode="numeric" autocomplete="off">
      </div>
      <label class="check" id="install-off-field"><input type="checkbox" id="install-off" checked> Alla fine spegni il debug sulla TV</label>
      <button id="install-go">Installa</button>
    </form>
    <p id="install-state" role="status"></p>
  </section>
  <section id="aggiornamenti" aria-labelledby="h-update" data-group="Sistema" hidden>
    <h2 id="h-update">Aggiornamenti</h2>
    <p id="update-version"></p>
    <p id="update-state" role="status"></p>
    <progress id="update-progress" aria-label="Aggiornamento in corso" hidden></progress>
    <ul id="update-changes" hidden></ul>
    <button type="button" id="update-run" hidden>Aggiorna adesso</button>
    <button type="button" id="update-check" class="plain">Controlla adesso</button>
    <div id="update-manual" hidden>
      <h3>Aggiornare a mano</h3>
      <p id="update-how"></p>
      <div class="row" id="update-command-row"><input id="update-command" readonly aria-label="Comando per aggiornare"><button type="button" data-copy="update-command">Copia comando</button></div>
    </div>
    <p>Ogni quanto controllare si sceglie in <a href="#impostazioni">Impostazioni</a>. Per sapere se c'è una versione nuova il server chiede a GitHub, dove sta Palinsestra, e nient'altro.</p>
  </section>
  <section id="impostazioni" aria-labelledby="h-settings" hidden>
    <h2 id="h-settings">Impostazioni</h2>
    <p>Valgono per tutti e da subito, senza riavviare. Un campo vuoto torna al valore di partenza.</p>
    <form id="settings">
      <label for="set-recordingsDir">Cartella delle registrazioni</label>
      <input id="set-recordingsDir" autocomplete="off" aria-describedby="set-dir-help">
      <p id="set-dir-help">Percorso intero sul server. Con Docker la cartella va prima collegata al container. Le registrazioni già fatte restano dove sono e continuano a comparire.</p>
      <label for="set-minFreeGb">Spazio da lasciare sempre libero (GB)</label>
      <input id="set-minFreeGb" type="number" min="1" max="100000">
      <label for="set-marginBefore">Margine prima di ogni registrazione, in minuti (0 = nessuno)</label>
      <input id="set-marginBefore" type="number" min="0" max="60" aria-describedby="set-margin-help">
      <label for="set-marginAfter">Margine dopo ogni registrazione, in minuti (0 = nessuno)</label>
      <input id="set-marginAfter" type="number" min="0" max="180" aria-describedby="set-margin-help">
      <p id="set-margin-help">Per i programmi che cominciano prima o finiscono tardi. Valgono per le prossime registrazioni: quelle già in elenco non cambiano.</p>
      <label for="set-maxConversions">Video da convertire insieme per i browser (0 = nessuno)</label>
      <input id="set-maxConversions" type="number" min="0" max="16" aria-describedby="set-convert-help">
      <p id="set-convert-help">Quasi tutti i canali arrivano al browser come sono. Quelli in un formato che non legge (MPEG-2, a volte HEVC) li converte il server: ognuno può occupare uno o più processori. L'audio pesa pochissimo e non conta. TV, app e altri lettori ricevono sempre l'originale.</p>
      <label for="set-updateHours">Controlla se c'è una versione nuova ogni quante ore (0 = mai)</label>
      <input id="set-updateHours" type="number" min="0" max="720">
      <label for="set-backupHours">Backup automatico ogni quante ore (0 = mai)</label>
      <input id="set-backupHours" type="number" min="0" max="2160">
      <label for="set-backupKeep">Copie di backup da tenere</label>
      <input id="set-backupKeep" type="number" min="1" max="365">
      <button>Salva impostazioni</button>
    </form>
  </section>
  <section id="vpn" aria-labelledby="h-vpn" hidden>
    <h2 id="h-vpn">VPN</h2>
    <p>Il server può far passare da una VPN solo ciò che scegli: vale per tutti i dispositivi collegati, TV comprese. Serve il file <code>.ovpn</code> o <code>.conf</code> del tuo servizio.</p>
    <p id="vpn-problem" class="bad" hidden></p>
    <ul id="vpns"></ul>
    <h3>Che cosa ci passa</h3>
    <label for="vpn-everything">Tutto il resto passa da</label>
    <select id="vpn-everything"></select>
    <ul id="vpn-rules"></ul>
    <form id="add-vpn-rule">
      <label for="vpn-target">Canale, gruppo o playlist</label>
      <input id="vpn-target" list="vpn-targets" required autocomplete="off">
      <datalist id="vpn-targets"></datalist>
      <label for="vpn-via">Passa da</label>
      <select id="vpn-via"></select>
      <button>Salva la scelta</button>
    </form>
    <label class="check"><input type="checkbox" id="vpn-enabled"> VPN accese</label>
    <label class="check"><input type="checkbox" id="vpn-auto" aria-describedby="vpn-auto-note"> Se un canale non è disponibile da qui, trova da sola la VPN giusta</label>
    <p id="vpn-auto-note">Usala solo per i canali che hai il diritto di vedere anche da qui, per esempio con il tuo abbonamento mentre sei in viaggio.</p>
    <details class="add"><summary>Aggiungi una VPN</summary><form id="add-vpn">
      <label for="vpn-file">File .ovpn o .conf</label>
      <input id="vpn-file" type="file" required>
      <label for="vpn-name">Nome (vuoto = quello del file)</label>
      <input id="vpn-name" maxlength="200" autocomplete="off">
      <label for="vpn-user">Nome utente, se la VPN lo chiede (spesso non è l'email dell'abbonamento)</label>
      <input id="vpn-user" autocomplete="off">
      <label for="vpn-password">Password, se la VPN la chiede</label>
      <input id="vpn-password" type="password" autocomplete="off">
      <button>Aggiungi VPN</button>
    </form></details>
  </section>
  <section id="backup" aria-labelledby="h-backups" hidden>
    <h2 id="h-backups">Backup</h2>
    <ul id="backups"></ul>
    <button type="button" id="backup">Fai un backup adesso</button>
  </section>
</div>
</div>
</main>
<script src="admin.js"></script>
</body>
</html>
''';

const adminCss = r'''
/* SPDX-License-Identifier: GPL-3.0-or-later */
/* Copyright (C) 2026 Palinsestra contributors */
:root { color-scheme: dark light; --bg: #f3f6f4; --card: #fff; --text: #13201c; --soft: #50625c; --line: #c9d4cf; --edge: #7b8d86; --hover: #e4ece8; --brand: #1c5a4c; --accent: #1c5a4c; --on-accent: #fff; --sun: #ffd166; --bad: #a92314; }
@media (prefers-color-scheme: dark) { :root { --bg: #0e1613; --card: #17221e; --text: #eef4f1; --soft: #a9bbb4; --line: #34453f; --edge: #71857d; --hover: #21302a; --accent: #7fdcc0; --on-accent: #06261d; --bad: #ffb4a8; } }
* { box-sizing: border-box; }
[hidden] { display: none !important; }
.sr { position: absolute; width: 1px; height: 1px; overflow: hidden; clip-path: inset(50%); }
body { margin: 0; background: var(--bg); color: var(--text); font: 1rem/1.5 system-ui, -apple-system, "Segoe UI", Roboto, sans-serif; }
header { background: var(--brand); color: #fff; display: flex; align-items: center; gap: .75rem; padding: .75rem max(1rem, 50vw - 37rem); }
h1 { font-size: 1.35rem; margin: 0 auto 0 0; } h2 { font-size: 1.5rem; margin: 0 0 .25rem; } h3 { font-size: 1.05rem; margin: 1.75rem 0 .25rem; }
header a, header button { color: #fff; background: none; border: 1px solid #ffffff66; border-radius: 99px; min-height: 2.75rem; padding: 0 1.1rem; margin: 0; display: inline-flex; align-items: center; text-decoration: none; font: inherit; font-weight: 600; }
header :is(a, button):hover { background: #ffffff1f; }
main { max-width: 76rem; margin: auto; padding: 1rem; }
#message { position: sticky; top: .5rem; z-index: 2; margin: .75rem auto 0; width: fit-content; max-width: min(65ch, 100% - 2rem); background: #13201c; color: #fff; border: 1px solid #ffffff55; border-radius: .75rem; padding: .6rem 1rem; } #message:empty { display: none; } #message.bad { color: #ffb4a8 !important; }
#login { max-width: 30rem; margin: 2rem auto; }
#panel { display: grid; grid-template-columns: 15rem minmax(0, 1fr); gap: 1.75rem; align-items: start; }
nav { position: sticky; top: 1rem; max-height: calc(100vh - 2rem); overflow-y: auto; padding: 3px; }
nav h3 { font-size: .875rem; color: var(--soft); margin: 1rem .8rem .25rem; font-weight: 600; }
#menu { margin-top: .75rem; } #menu a { display: flex; align-items: center; min-height: 2.75rem; padding: 0 .8rem; border-radius: .6rem; color: var(--text); text-decoration: none; }
#menu a:hover { background: var(--hover); } #menu a[aria-current] { background: var(--accent); color: var(--on-accent); font-weight: 650; }
#matches li { padding: 0; border: 0; } #matches button { width: 100%; text-align: start; border: 0; padding: .6rem .8rem; font-weight: 600; } #matches small { font-weight: 400; }
section, #login { background: var(--card); border-radius: 1rem; padding: 1.5rem; }
p { color: var(--soft); max-width: 70ch; } .bad { color: var(--bad) !important; } a { color: var(--accent); }
label { display: block; margin: 1rem 0 .3rem; font-weight: 600; }
input, select, textarea { width: 100%; min-height: 2.9rem; padding: .5rem .75rem; font: inherit; color: inherit; background: var(--bg); border: 1px solid var(--edge); border-radius: .6rem; }
form > :is(input, select), label + input[type=file] { max-width: 36rem; }
input[type=checkbox] { width: 1.5rem; height: 1.5rem; min-height: 0; margin: 0; flex: none; accent-color: var(--accent); }
.check { display: flex; align-items: center; gap: .75rem; min-height: 3rem; margin: 0; overflow-wrap: anywhere; font-weight: 400; }
fieldset { margin: 1rem 0 0; border: 1px solid var(--line); border-radius: .6rem; } #user-groups { max-height: 20rem; overflow-y: auto; }
button { min-height: 2.9rem; padding: .5rem 1.1rem; margin-top: 1rem; font: inherit; font-weight: 600; color: var(--on-accent); background: var(--accent); border: 0; border-radius: .6rem; cursor: pointer; }
li button, .plain, #matches button { color: var(--text); background: transparent; border: 1px solid var(--edge); }
li button { margin: 0; min-height: 2.75rem; } :is(li button, .plain):hover { background: var(--hover); }
button:disabled { opacity: .6; cursor: progress; }
:focus-visible { outline: 3px solid var(--sun); outline-offset: 2px; box-shadow: 0 0 0 2px #13201c; }
progress { display: block; width: 100%; max-width: 36rem; height: .6rem; accent-color: var(--accent); }
#update-version { color: var(--text); font-weight: 600; } #update-changes li { padding: .35rem 0; border: 0; }
.days { display: flex; flex-wrap: wrap; gap: 0 1.25rem; }
.row { display: flex; gap: .5rem; } .row button { margin: 0; flex: none; }
ul { list-style: none; margin: .75rem 0 0; padding: 0; }
li { display: flex; flex-wrap: wrap; align-items: center; gap: .5rem; padding: .85rem 0; border-bottom: 1px solid var(--line); }
li div { flex: 1 1 16rem; min-width: 0; overflow-wrap: anywhere; } li small { display: block; color: var(--soft); font-size: .9rem; }
ol { padding-inline-start: 1.4rem; } ol li { display: list-item; border: 0; padding: .25rem 0; }
.add { margin-top: 1.25rem; border: 1px solid var(--line); border-radius: .75rem; } .add > :not(summary) { margin-inline: 1.1rem; } .add > :last-child:not(summary) { margin-bottom: 1.1rem; }
summary { cursor: pointer; min-height: 3rem; padding: .7rem 1.1rem; font-weight: 650; } summary:hover { background: var(--hover); border-radius: .75rem; }
#overview { display: grid; grid-template-columns: repeat(auto-fit, minmax(12.5rem, 1fr)); gap: 1rem 1.5rem; margin: 1.25rem 0; } #overview dt { color: var(--soft); font-size: .9rem; } #overview dd { margin: 0; font-size: 1.15rem; font-weight: 650; }
#alerts li { background: light-dark(#fff1cc, #3a2f12); border: 0; border-radius: .75rem; padding: .85rem 1.1rem; margin-bottom: .5rem; }
.links { flex: 1 1 100%; padding: .25rem 0 .5rem; } .links p { margin: .75rem 0 .25rem; } .links code { display: block; padding: .5rem .75rem; background: var(--bg); border: 1px solid var(--line); border-radius: .5rem; overflow-wrap: anywhere; user-select: all; }
.links button { margin: .5rem .5rem 0 0; }
@media (max-width: 52rem) {
  #panel { grid-template-columns: minmax(0, 1fr); gap: 1rem; }
  nav { position: static; max-height: none; }
  #menu { display: flex; gap: .35rem; overflow-x: auto; padding: 3px 3px .5rem; } #menu h3 { display: none; } #menu a { flex: none; background: var(--card); border: 1px solid var(--line); border-radius: 99px; } #menu a[aria-current] { background: var(--accent); }
  section { padding: 1.1rem; }
}
@media (max-width: 32rem) { .row { flex-direction: column; } header a { font-weight: 400; } }
.hint { color: var(--soft); font-size: .9rem; margin: .25rem 0 0; } .hint code { overflow-wrap: anywhere; }
.chips { margin: .25rem 0 0; } .chips li { padding: .3rem 0; border: 0; } .chips button { margin: 0; }
details.more { margin: 1rem 0 0; padding: 0 .9rem .9rem; border: 1px solid var(--line); border-radius: .6rem; } details.more > summary { cursor: pointer; font-weight: 600; padding: .8rem 0; }
p.row { flex-wrap: wrap; margin: .75rem 0 0; }
textarea { display: block; resize: vertical; }
''';

const adminJs = r'''
// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Administration page, without dependencies or requests to the outside. The data come from the API
// and are always written as text, never as HTML.
'use strict';
const $ = (id) => document.getElementById(id);
const KEY = 'palinsestra-token';
// Until the browser is closed, or for ever if the administrator asks for it.
const memory = (kind) => { try { return window[kind].getItem(KEY); } catch { return null; } };
let admin = memory('sessionStorage') || memory('localStorage') || '';
function keep(token, always) {
  admin = token;
  try {
    for (const s of [sessionStorage, localStorage]) s.removeItem(KEY);
    if (token) (always ? localStorage : sessionStorage).setItem(KEY, token);
  } catch { /* without storage you log in again every time */ }
}
let timer = null;

function say(text, bad) {
  $('message').textContent = text;
  $('message').className = bad ? 'bad' : '';
}

async function api(method, path, body) {
  const res = await fetch('v1/' + path, {
    method,
    headers: { Authorization: 'Bearer ' + admin },
    body: body ? JSON.stringify(body) : undefined,
  });
  const data = await res.json().catch(() => ({}));
  if (res.status === 401) logout();
  if (!res.ok) throw new Error(data.message || 'Errore ' + res.status);
  return data;
}

const when = (t) => t ? new Date(t).toLocaleString('it-IT', { dateStyle: 'short', timeStyle: 'short' }) : 'mai';
const size = (n) => n > 1e9 ? (n / 1e9).toFixed(1) + ' GB' : (n / 1e6).toFixed(1) + ' MB';

function list(id, items, empty) {
  const ul = $(id);
  // The focus stays on the button just used even if the list is redrawn.
  const focused = ul.contains(document.activeElement) ? document.activeElement.getAttribute('aria-label') : null;
  ul.replaceChildren(...(items.length ? items : [{ title: empty }]).map((item) => {
    const li = document.createElement('li');
    const box = document.createElement('div');
    box.append(item.title);
    for (const [text, bad] of item.lines || []) {
      const s = document.createElement('small');
      s.textContent = text;
      if (bad) s.className = 'bad';
      box.append(s);
    }
    li.append(box);
    for (const [label, action] of item.actions || []) {
      const b = document.createElement('button');
      b.type = 'button';
      b.textContent = label;
      b.setAttribute('aria-label', label + ' ' + item.title);
      b.onclick = () => run(b, action);
      li.append(b);
    }
    return li;
  }));
  if (focused) for (const b of ul.querySelectorAll('button')) if (b.getAttribute('aria-label') === focused) b.focus();
}

async function run(button, action) {
  button.disabled = true;
  say('Un momento…');
  try { say(await action() || 'Fatto.'); await load(); }
  catch (e) { say(e.message, true); }
  finally { button.disabled = false; }
}

// Estimate at 8 Mbit/s, typical of an HD channel.
function showSpace(s) {
  const spare = s.free - s.minFree;
  const hours = Math.floor(spare / 3.6e9);
  $('space').className = s.free === null || spare < 0 ? 'bad' : '';
  $('space').textContent = s.free === null ? 'Non riesco a leggere lo spazio libero: le registrazioni sono sospese.'
    : 'Spazio libero: ' + size(s.free) + '. ' + (spare < 0
      ? 'Troppo poco: le registrazioni sono sospese finché non superi ' + size(s.minFree) + '.'
      : 'Bastano per ' + (hours < 1 ? 'meno di un\'ora' : 'circa ' + hours + (hours === 1 ? ' ora' : ' ore')) + ' in HD, lasciando liberi ' + size(s.minFree) + '.');
}

function facts(all) {
  $('overview').replaceChildren(...Object.entries(all).map(([name, value]) => {
    const box = document.createElement('div'), dt = document.createElement('dt'), dd = document.createElement('dd');
    dt.textContent = name;
    dd.textContent = value;
    box.append(dt, dd);
    return box;
  }));
}

/// What calls for attention, at the top of the overview.
const alerts = { server: [], sources: [], guides: [] };
function showAlerts() {
  const all = [...alerts.server, ...alerts.sources, ...alerts.guides];
  $('alerts').hidden = !all.length;
  list('alerts', all.map(([title, text, to]) => ({ title, lines: [[text]], actions: to === 'panoramica' ? [] : [['Apri', async () => { location.hash = to; return 'Ecco.'; }]] })), '');
}

function showStatus(s) {
  showSpace(s.recordingSpace);
  $('playlist-url').value = s.playlistUrl;
  $('guide-url').value = s.guideUrl;
  const viewers = s.streams.reduce((n, x) => n + x.clients, 0);
  facts({
    Canali: s.ready ? s.channels.toLocaleString('it-IT') : 'li sto caricando…',
    'Stanno guardando': viewers === 0 ? 'nessuno' : viewers === 1 ? '1 dispositivo' : viewers + ' dispositivi',
    'Spazio libero': s.recordingSpace.free === null ? 'non si legge' : size(s.recordingSpace.free),
    'Conversioni per i browser': !s.conversion.available ? 'manca ffmpeg' : s.conversion.active ? s.conversion.active + ' in corso' + (s.conversion.video ? ', ' + s.conversion.video + ' con il video' : ', solo audio o contenitore') : 'nessuna in corso',
    'Acceso dalle': when(s.startedAt),
    Versione: s.update.known ? 'del ' + when(s.update.date) : 'non si sa',
  });
  showUpdate(s.update);
  alerts.server = [
    ...(s.update.stage === 'available' ? [['C\'è una versione nuova del server', modifications(s.update.changes.length) + (s.update.canRun ? ': si installa con un clic.' : ': ti dico come installarla.'), 'aggiornamenti']] : []),
    ...(s.conversion.available ? [] : [['Manca ffmpeg: nel browser alcuni canali non si vedranno', 'Rilancia lo script d\'installazione del server, che lo aggiunge.', 'panoramica']]),
    ...(s.recordingSpace.free !== null && s.recordingSpace.free < s.recordingSpace.minFree ? [['Spazio quasi finito: le registrazioni sono sospese', 'Libera spazio, o cambia cartella nelle impostazioni.', 'impostazioni']] : []),
    ...(s.ready && !s.channels ? [['Ancora nessun canale', 'Comincia aggiungendo una playlist.', 'playlist']] : []),
  ];
  showAlerts();
  list('streams', s.streams.map((x) => ({
    title: x.name,
    lines: [[x.source + ' · ' + (x.clients === 1 ? '1 dispositivo' : x.clients + ' dispositivi') + ' · ' + size(x.bytes) + ' · dalle ' + when(x.since)]],
  })), 'Nessuno sta guardando.');
}

// ------------------------------------------------------------------ updates

const modifications = (n) => n === 1 ? 'Una modifica' : n + ' modifiche';
// The script's steps, in the order in which it reports them.
const updateSteps = { asked: [0, 'Avvio l\'aggiornamento…'], download: [1, 'scarico le novità'], packages: [2, 'preparo il sistema'], tools: [3, 'preparo gli strumenti'], build: [4, 'compilo il server: è la parte più lunga'], install: [5, 'installo e riavvio: la pagina torna da sola tra poco'] };
let updating = false;

function showUpdate(u) {
  const job = u.job || {}, step = updateSteps[job.step];
  $('update-version').textContent = u.known
    ? 'Versione installata: del ' + when(u.date) + ' (' + u.commit + ')'
    : 'Questo server non sa che versione è: è stato installato a mano, oppure prima che gli script lo scrivessero. Aggiornalo una volta come spiegato qui sotto: da lì in poi lo trovi scritto qui.';
  // Just finished: the page itself may have changed.
  if (updating && job.step === 'done') { location.reload(); return; }
  updating = !!step;
  const done = job.step === 'done' ? ' L\'ultimo aggiornamento fatto da qui è riuscito, ' + when(job.at) + '.' : '';
  let text, bad = false;
  if (step) text = step[0] ? 'Passo ' + step[0] + ' di 5: ' + step[1] + '. Ci vogliono alcuni minuti; intanto il server funziona.' : step[1];
  else if (job.step === 'failed') { bad = true; text = 'L\'aggiornamento non è riuscito' + (job.error ? ': ' + job.error : '.') + ' Puoi riprovare, da qui o a mano.'; }
  else if (job.step === 'ignored') { bad = true; text = 'Il server non è riuscito ad avviare l\'aggiornamento da solo: fallo a mano una volta, poi il pulsante funzionerà.'; }
  else if (!u.known) text = '';
  else if (u.stage === 'checking') text = 'Controllo se c\'è una versione nuova…';
  else if (u.stage === 'current') text = '✓ Hai già l\'ultima versione. Ultimo controllo: ' + when(u.checkedAt) + '.' + done;
  else if (u.stage === 'available') text = 'C\'è una versione nuova' + (u.latest ? ', del ' + when(u.latest) : '') + ', con ' + modifications(u.changes.length).toLowerCase() + ':';
  else if (u.stage === 'failed') { bad = true; text = u.problem; }
  else text = done ? '✓' + done + ' Tra poco controllo se c\'è altro.' : 'Non ho ancora controllato.';
  $('update-state').textContent = text;
  $('update-state').className = bad ? 'bad' : '';
  $('update-progress').hidden = !step;
  const changes = !step && u.stage === 'available' ? u.changes : [];
  $('update-changes').hidden = !changes.length;
  $('update-changes').replaceChildren(...changes.slice(0, 8).concat(changes.length > 8 ? ['… e altre ' + (changes.length - 8)] : []).map((c) => {
    const li = document.createElement('li');
    li.textContent = '• ' + c;
    return li;
  }));
  $('update-run').hidden = !u.canRun || !!step || u.stage !== 'available';
  $('update-check').hidden = !u.known || !!step;
  // By hand: where the button is not there, or when it did not make it.
  const manual = !step && (!u.canRun || job.step === 'failed' || job.step === 'ignored');
  $('update-manual').hidden = !manual;
  $('update-how').textContent = u.kind === 'docker'
    ? 'Con Docker il server non può aggiornarsi da solo: un container non può ricostruire se stesso. Sul computer che lo ospita apri il terminale e lancia questo comando. Playlist, impostazioni e registrazioni restano.'
    : u.command ? 'Sul computer del server apri il terminale e lancia questo comando. Playlist, impostazioni e registrazioni restano.'
    : 'Rilancia il comando con cui hai installato il server: è lo stesso che lo aggiorna. Lo trovi nella guida «Installare il server», al capitolo «Aggiornare». Playlist, impostazioni e registrazioni restano.';
  $('update-command-row').hidden = !u.command;
  $('update-command').value = u.command || '';
  const link = $('menu').querySelector('a[href="#aggiornamenti"]');
  if (link) link.textContent = 'Aggiornamenti' + (u.stage === 'available' && !step ? ' ●' : '');
}
$('update-check').onclick = (e) => run(e.target, async () => {
  const u = await api('POST', 'update/check');
  return u.stage === 'available' ? 'C\'è una versione nuova.' : u.stage === 'current' ? 'Hai già l\'ultima versione.' : 'Controllo non riuscito.';
});
$('update-run').onclick = (e) => run(e.target, async () => {
  if (!confirm('Aggiornare il server adesso?\n\nCi vogliono alcuni minuti. Alla fine il server si riavvia: chi sta guardando vede una pausa di qualche secondo. Playlist, impostazioni e registrazioni restano.')) return 'Non è cambiato nulla.';
  await api('POST', 'update/run');
  return 'Aggiornamento avviato: puoi lasciare aperta questa pagina.';
});

const states = { scheduled: 'In programma', recording: 'In registrazione', done: 'Finita', failed: 'Non riuscita' };
let channels = [];

function margins(before, after) {
  const parts = [...(before > 0 ? [before + ' min prima'] : []), ...(after > 0 ? [after + ' min dopo'] : [])];
  return parts.length ? 'più ' + parts.join(' e ') : '';
}

const qualities = { good: 'Flusso buono', fair: 'Flusso con qualche problema', poor: 'Flusso con molti problemi' };
const mbit = (n) => (n / 1e6).toFixed(1).replace('.', ',') + ' Mbit/s';

function health(r) {
  if (!r.quality) return [];
  return [[[
    r.paused ? 'In pausa' : qualities[r.quality],
    ...(r.state === 'recording' && r.rate ? ['adesso ' + mbit(r.rate)] : []),
    ...(r.averageRate ? ['media ' + mbit(r.averageRate)] : []),
    ...(r.holeCount ? [r.holeCount + (r.holeCount === 1 ? ' interruzione' : ' interruzioni') + ', ' + r.lostSeconds + ' s persi'] : []),
    ...(r.streamErrors ? [r.streamErrors + ' errori nel flusso'] : []),
  ].join(' · ')]];
}

function showRecordings(all) {
  list('recordings', all.map((r) => ({
    title: r.title,
    lines: [
      [states[r.state] + ' · ' + r.channel + ' · ' + when(r.start) + ' – ' + when(r.stop) + ' · ' + size(r.bytes)],
      ...(margins(Math.round(r.before / 60), Math.round(r.after / 60)) ? [[margins(Math.round(r.before / 60), Math.round(r.after / 60))]] : []),
      ...health(r),
      ...(r.error ? [[r.error, true]] : []),
    ],
    actions: [
      ...(r.url ? [['Scarica', async () => { location.href = r.url; return 'Scaricamento avviato.'; }]] : []),
      ...(r.state === 'recording' ? [[r.paused ? 'Riprendi' : 'Pausa', () => api('POST', 'recordings/' + r.id + (r.paused ? '/resume' : '/pause')).then(() => r.paused ? 'Registrazione ripresa.' : 'Registrazione in pausa: questo tratto non resta nel file.')]] : []),
      ...(r.state === 'recording' ? [['Ferma', () => api('POST', 'recordings/' + r.id + '/stop').then(() => 'Registrazione fermata.')]] : []),
      ['Elimina', () => remove('«' + r.title + '», file compreso', 'recordings/' + r.id)],
    ],
  })), 'Nessuna registrazione.');
}

// Equal names told apart by the group.
async function loadChannels() {
  channels = (await api('GET', 'channels')).map((c) => ({ id: c.id, name: c.name, path: c.group, group: c.group.join(' › '), variants: c.variants, drm: c.drm, label: c.name + ' — ' + c.group.join(' › ') }));
  $('rec-channels').replaceChildren(...channels.map((c) => { const o = document.createElement('option'); o.value = c.label; return o; }));
  // Per le regole: anche i gruppi, con i loro sottogruppi.
  groupPlaces = new Map();
  for (const c of channels) for (let i = 1; i <= c.path.length; i++) groupPlaces.set('Gruppo: ' + c.path.slice(0, i).join(' › '), c.path.slice(0, i));
  $('rule-places').replaceChildren(...[...groupPlaces.keys(), ...channels.map((c) => c.label)].map((v) => { const o = document.createElement('option'); o.value = v; return o; }));
}

// At most 50 rows at a time: a playlist can have tens of thousands of channels.
let shownChannels = 0;
function showChannels(more) {
  const words = $('channel-text').value.toLowerCase().split(/\s+/).filter(Boolean);
  const found = channels.filter((c) => words.every((w) => c.label.toLowerCase().includes(w)));
  if (!more) { shownChannels = 0; $('channels').replaceChildren(); }
  const rows = found.slice(shownChannels, shownChannels + 50).map(channelRow);
  $('channels').append(...rows);
  shownChannels += rows.length;
  $('channel-count').textContent = found.length ? shownChannels + ' di ' + found.length + (found.length === 1 ? ' canale' : ' canali') : 'Nessun canale trovato.';
  $('channel-more').hidden = shownChannels >= found.length;
  if (more && rows.length) rows[0].querySelector('button').focus();
}

function plainButton(text, label, action) {
  const b = document.createElement('button');
  b.type = 'button';
  b.textContent = text;
  b.setAttribute('aria-label', label);
  b.onclick = action;
  return b;
}

function channelRow(c) {
  const li = document.createElement('li'), box = document.createElement('div'), group = document.createElement('small');
  group.textContent = c.group + (c.variants > 1 ? ' · ' + c.variants + ' versioni' : '') + (c.drm === 'yes' ? ' · DRM: protetto, il server non lo passa né lo registra' : c.drm ? ' · DRM? Forse protetto: si scopre aprendolo' : '');
  box.append(c.name, group);
  const links = document.createElement('div');
  links.className = 'links';
  links.hidden = true;
  const b = plainButton('Link', 'Link di ' + c.name, async () => {
    if (links.hidden) {
      b.disabled = true;
      // Outside v1: the same address used by TVs and apps.
      try { drawLinks(links, c, (await api('GET', '../tv/link?channel=' + encodeURIComponent(c.id))).versions, false); }
      catch (e) { say(e.message, true); return; }
      finally { b.disabled = false; }
    }
    links.hidden = !links.hidden;
    b.setAttribute('aria-expanded', String(!links.hidden));
    if (!links.hidden) b.focus();
  });
  b.setAttribute('aria-expanded', 'false');
  li.append(box, b, links);
  return li;
}

function drawLinks(box, c, versions, open) {
  const parts = [];
  for (const v of versions) {
    const of = versions.length > 1 ? ' · ' + v.name + ' (' + v.source + ')' : '';
    for (const [what, full, hidden] of [['Link del server', v.server, v.serverHidden], ['Link originale', v.url, v.hidden]]) {
      const p = document.createElement('p');
      p.textContent = what + of;
      parts.push(p);
      if (!full) { p.textContent += ': non c\'è, il server non può inoltrare questo canale.'; continue; }
      const code = document.createElement('code');
      code.textContent = open ? full : hidden;
      parts.push(code, plainButton('Copia', 'Copia ' + what.toLowerCase() + ' di ' + c.name + of, () => copyText(full, full === hidden ? 'Copiato.' : 'Copiato per intero: contiene credenziali, dallo solo a chi ti fidi.')));
    }
  }
  if (versions.some((v) => v.url !== v.hidden || v.server !== v.serverHidden)) {
    const b = plainButton(open ? 'Copri' : 'Mostra tutto', (open ? 'Copri le credenziali di ' : 'Mostra tutto il link di ') + c.name, () => {
      drawLinks(box, c, versions, !open);
      box.lastElementChild.focus();
    });
    parts.push(b);
  }
  box.replaceChildren(...parts);
}

async function copyText(text, done) {
  try { await navigator.clipboard.writeText(text); return say(done); } catch { /* Over http the modern clipboard is not available. */ }
  const back = document.activeElement, field = document.createElement('textarea');
  field.value = text;
  document.body.append(field);
  field.select();
  const ok = document.execCommand('copy');
  field.remove();
  back.focus();
  say(ok ? done : 'Copia non riuscita: seleziona il link e premi Ctrl+C.', !ok);
}

$('find-channel').onsubmit = async (e) => {
  e.preventDefault();
  const b = e.submitter;
  if (b) b.disabled = true;
  try { await loadChannels(); showChannels(false); say(''); }
  catch (x) { say(x.message, true); }
  finally { if (b) b.disabled = false; }
};
$('channel-more').onclick = () => showChannels(true);

const dayNames = ['lunedì', 'martedì', 'mercoledì', 'giovedì', 'venerdì', 'sabato', 'domenica'];
$('rule-days').replaceChildren(...dayNames.map((d, i) => {
  const label = document.createElement('label');
  const box = document.createElement('input');
  label.className = 'check';
  box.type = 'checkbox';
  box.value = i + 1;
  label.append(box, d);
  return label;
}));
const hm = (m) => String(Math.floor(m / 60)).padStart(2, '0') + ':' + String(m % 60).padStart(2, '0');

let groupPlaces = new Map();
// Canali e gruppi scelti per la regola nel modulo: { label, id } o { label, group }.
let ruleWhere = [];
let ruleId = null;
let ruleEnabled = true;
const matchNames = { contains: 'nel titolo', startsWith: 'a inizio titolo', exact: 'titolo esatto', regex: 'espressione regolare' };
const filterWords = { title: 'titolo', subtitle: 'sottotitolo', description: 'trama' };

function showRules(all) {
  list('rules', all.map((r) => ({
    title: r.label || r.text,
    lines: [
      [[
        ...(r.label ? ['cerca «' + r.text + '»'] : []),
        matchNames[r.match] + (r.everywhere ? ' o nella trama' : ''),
        r.channel || 'tutti i canali',
        r.days.length ? r.days.map((d) => dayNames[d - 1]).join(', ') : 'tutti i giorni',
        ...(r.fromMinute !== undefined || r.toMinute !== undefined ? ['dalle ' + hm(r.fromMinute ?? 0) + ' alle ' + hm(r.toMinute ?? 1439)] : []),
        ...(r.keep ? ['tiene le ultime ' + r.keep] : []),
        ...(r.folder ? ['cartella ' + r.folder] : []),
        ...(r.limit ? ['fatte ' + r.made + ' di ' + r.limit] : []),
      ].join(' · ')],
      [r.enabled ? 'In programma: ' + r.planned : 'Spenta'],
      ...(r.blocked || []).map((b) => ['Non registra su ' + b.channel + ': ' + b.reason + '.', true]),
      ...(r.skipped ? [[(r.skipped === 1 ? 'Una trasmissione saltata' : r.skipped + ' trasmissioni saltate') + ': il fornitore non ha collegamenti liberi a quell\'ora. Si aspetta la replica.', true]] : []),
    ],
    actions: [
      ['Modifica', async () => { await editRule(r); return 'Cambia ciò che vuoi e salva.'; }],
      [r.enabled ? 'Spegni' : 'Accendi', () => api('PUT', 'rules/' + r.id, { ...r, enabled: !r.enabled }).then(() => 'Fatto.')],
      ['Elimina', () => remove('la regola «' + (r.label || r.text) + '»? Le registrazioni già fatte restano', 'rules/' + r.id)],
    ],
  })), 'Nessuna regola.');
}

function findChannel(text) {
  text = text.trim().toLowerCase();
  const c = channels.find((c) => c.label.toLowerCase() === text) || channels.find((c) => c.label.toLowerCase().startsWith(text));
  if (!c) throw new Error('Canale non trovato: sceglilo dall\'elenco.');
  return c;
}

function showRuleWhere() {
  $('rule-where').replaceChildren(...ruleWhere.map((w) => {
    const li = document.createElement('li');
    const b = document.createElement('button');
    b.type = 'button';
    b.className = 'plain';
    b.textContent = 'Togli';
    b.setAttribute('aria-label', 'Togli ' + w.label);
    b.onclick = () => { ruleWhere = ruleWhere.filter((x) => x !== w); showRuleWhere(); $('rule-channel').focus(); };
    li.append(w.label, ' ', b);
    return li;
  }));
}

// Aggiunge ciò che è scritto nella casella: un gruppo o un canale dell'elenco.
function addRulePlace() {
  const text = $('rule-channel').value.trim();
  if (!text) return;
  const group = groupPlaces.get(text);
  const place = group ? { label: text, group } : (() => { const c = findChannel(text); return { label: c.label, id: c.id }; })();
  if (!ruleWhere.some((w) => w.label === place.label)) ruleWhere.push(place);
  $('rule-channel').value = '';
  showRuleWhere();
}

const filterLines = (id) => $(id).value.split('\n').map((l) => l.trim()).filter(Boolean).map((l) => {
  const m = /^(titolo|sottotitolo|trama)\s*:\s*(.+)$/i.exec(l);
  return m ? { where: Object.keys(filterWords).find((k) => filterWords[k] === m[1].toLowerCase()), text: m[2] } : { where: 'any', text: l };
});
const filterText = (all) => (all || []).map((f) => (filterWords[f.where] ? filterWords[f.where] + ': ' : '') + f.text).join('\n');

function readRule() {
  const minutes = (id) => { const v = $(id).value; return v ? Number(v.slice(0, 2)) * 60 + Number(v.slice(3, 5)) : null; };
  const number = (id) => ($(id).value === '' ? null : Number($(id).value));
  // Scritto ma non ancora aggiunto: vale lo stesso.
  addRulePlace();
  return {
    text: $('rule-text').value,
    label: $('rule-label').value,
    match: $('rule-match').value,
    caseSensitive: $('rule-case').checked,
    everywhere: $('rule-everywhere').checked,
    channelIds: ruleWhere.filter((w) => w.id).map((w) => w.id),
    groups: ruleWhere.filter((w) => w.group).map((w) => w.group),
    days: [...$('rule-days').querySelectorAll('input:checked')].map((b) => Number(b.value)),
    fromMinute: minutes('rule-from'),
    toMinute: minutes('rule-to'),
    fromDate: $('rule-date-from').value || null,
    toDate: $('rule-date-to').value || null,
    minMinutes: number('rule-min') ?? 0,
    maxMinutes: number('rule-max') ?? 0,
    include: filterLines('rule-include'),
    exclude: filterLines('rule-exclude'),
    repeats: $('rule-repeats').value,
    before: number('rule-before'),
    after: number('rule-after'),
    folder: $('rule-folder').value,
    fileName: $('rule-file').value,
    keep: Number($('rule-keep').value),
    limit: number('rule-limit') ?? 0,
    priority: Number($('rule-priority').value),
    enabled: ruleEnabled,
  };
}

// Riempie il modulo con una regola (null = modulo vuoto per una nuova).
function fillRule(r) {
  ruleId = r ? r.id : null;
  ruleEnabled = r ? r.enabled : true;
  $('add-rule').reset();
  r = r || { match: 'contains', days: [], keep: 0 };
  const time = (m) => (m === undefined || m === null ? '' : hm(m));
  $('rule-text').value = r.text || '';
  $('rule-label').value = r.label || '';
  $('rule-match').value = r.match;
  $('rule-case').checked = !!r.caseSensitive;
  $('rule-everywhere').checked = !!r.everywhere;
  ruleWhere = [
    ...(r.channelIds || []).map((id, i) => ({ id, label: (channels.find((c) => c.id === id) || {}).label || (r.channelNames || [])[i] || id })),
    ...(r.groups || []).map((group) => ({ group, label: 'Gruppo: ' + group.join(' › ') })),
  ];
  showRuleWhere();
  for (const b of $('rule-days').querySelectorAll('input')) b.checked = r.days.includes(Number(b.value));
  $('rule-from').value = time(r.fromMinute);
  $('rule-to').value = time(r.toMinute);
  $('rule-date-from').value = r.fromDate || '';
  $('rule-date-to').value = r.toDate || '';
  $('rule-min').value = r.minMinutes || 0;
  $('rule-max').value = r.maxMinutes || 0;
  $('rule-include').value = filterText(r.include);
  $('rule-exclude').value = filterText(r.exclude);
  $('rule-repeats').value = r.repeats || 'skip';
  $('rule-before').value = r.before ?? '';
  $('rule-after').value = r.after ?? '';
  $('rule-folder').value = r.folder || '';
  $('rule-file').value = r.fileName || '';
  $('rule-keep').value = r.keep;
  $('rule-limit').value = r.limit || 0;
  $('rule-priority').value = r.priority ?? 1;
  // Le opzioni avanzate si aprono da sole solo se la regola ne usa.
  $('rule-more').open = !!(r.label || r.caseSensitive || r.fromDate || r.toDate || r.minMinutes || r.maxMinutes || (r.include || []).length || (r.exclude || []).length || (r.repeats && r.repeats !== 'skip') || r.before != null || r.after != null || r.folder || r.fileName || r.limit || (r.priority ?? 1) !== 1);
  $('rule-heading').textContent = ruleId ? 'Modifica la regola «' + (r.label || r.text) + '»' : 'Nuova regola';
  $('rule-cancel').hidden = !ruleId;
  $('rule-found').hidden = true;
  $('rule-regex-help').hidden = r.match !== 'regex';
}

async function editRule(r) {
  if (!channels.length) await loadChannels();
  fillRule(r);
  $('rule-box').open = true;
  $('rule-text').focus();
}

let editing = null;

function showUsers(all) {
  const chosen = $('tv-user').value;
  $('tv-user').replaceChildren(new Option('Tutti (vede ogni canale)', ''), ...all.map((u) => new Option(u.name, u.id)));
  if (all.some((u) => u.id === chosen)) $('tv-user').value = chosen;
  $('tv-url').textContent = new URL('tv', location.href).href;
  $('web-url').textContent = new URL('./', location.href).href;
  list('users', all.map((u) => ({
    title: u.name,
    lines: [[(u.hiddenGroups.length ? (u.hiddenGroups.length === 1 ? '1 gruppo nascosto' : u.hiddenGroups.length + ' gruppi nascosti') : 'Vede tutti i canali') + (u.recordings ? '' : ' · senza registrazioni') + (u.films ? '' : ' · senza film e serie') + (u.record ? '' : ' · non può registrare') + (u.providerLinks ? ' · vede i link originali' : '')]],
    actions: [
      ['Indirizzi e preferenze', () => editUser(u)],
      ['Elimina', async () => {
        const done = await remove('l\'utente «' + u.name + '»? I suoi indirizzi smetteranno di funzionare', 'users/' + u.id);
        if (editing === u.id && done === 'Eliminata.') closeUser();
        return done;
      }],
    ],
  })), 'Nessun utente.');
}

async function editUser(u) {
  const groups = await api('GET', 'groups');
  editing = u.id;
  $('h-edit-user').textContent = 'Preferenze di ' + u.name;
  showUserLinks(u);
  $('user-rename').value = u.name;
  for (const k of ['recordings', 'films', 'record', 'providerLinks']) $('user-' + k).checked = u[k];
  // The hidden groups that do not exist now too: they are not lost when saving.
  $('user-groups').replaceChildren(...[...new Set([...groups, ...u.hiddenGroups])].map((g) => {
    const label = document.createElement('label');
    const box = document.createElement('input');
    label.className = 'check';
    box.type = 'checkbox';
    box.value = g;
    box.checked = u.hiddenGroups.includes(g);
    label.append(box, g);
    return label;
  }));
  $('edit-user').hidden = false;
  $('h-edit-user').focus();
  return 'Ecco le preferenze di ' + u.name + '.';
}

function showUserLinks(u) {
  $('user-playlist').value = u.playlistUrl;
  $('user-guide').value = u.guideUrl;
  $('user-web').value = u.webUrl;
}

function closeUser() {
  editing = null;
  $('edit-user').hidden = true;
}

const settingKeys = ['recordingsDir', 'minFreeGb', 'marginBefore', 'marginAfter', 'maxConversions', 'updateHours', 'backupHours', 'backupKeep'];

function showSettings(s) {
  const m = margins(s.marginBefore, s.marginAfter);
  $('rec-margins').textContent = m ? 'All\'orario che scegli si aggiungono i margini: ' + m + '. Si cambiano in Impostazioni generali.' : '';
  for (const k of settingKeys) {
    // Never on top of what is being typed.
    if (!$('settings').contains(document.activeElement)) $('set-' + k).value = s[k];
    $('set-' + k).placeholder = s.defaults[k];
  }
}

const vpnStates = { off: 'Non ci passa ancora nulla', idle: 'Pronta: si collega quando serve', up: 'Collegata', connecting: 'Si collega…', down: 'Il server non risponde', failed: 'Non funziona' };
let vpnTargets = [];

function showVpn(v) {
  const names = Object.fromEntries(v.profiles.map((p) => [p.id, p.name]));
  $('vpn-problem').hidden = v.available && !v.problem;
  $('vpn-problem').textContent = v.available ? v.problem || '' : 'Manca il componente della VPN: rilancia lo script d\'installazione del server.';
  list('vpns', v.profiles.map((p) => ({
    title: p.name,
    lines: [
      [p.kindName + ' · ' + p.endpoint + (p.country ? ' · Paese: ' + p.country.toUpperCase() : ' · Paese non noto')],
      [(p.problem || (v.enabled ? vpnStates[p.state] : 'Spenta')) + (p.block ? ' · se cade, blocca' : ' · se cade, usa la rete normale'), v.enabled && (p.state === 'down' || p.state === 'failed')],
    ],
    actions: [
      ['Prova', () => api('POST', 'vpn/' + p.id + '/test').then((r) => { if (r.problem) throw new Error(p.name + ': ' + r.problem); return p.name + ' funziona.'; })],
      [p.block ? 'Non bloccare' : 'Se cade, blocca', () => api('PATCH', 'vpn/' + p.id, { block: !p.block }).then(() => 'Fatto.')],
      ['Paese', async () => { const c = prompt('Da che Paese esce ' + p.name + '? Due lettere, come it o ch', p.country); if (c === null) return 'Non è cambiato nulla.'; await api('PATCH', 'vpn/' + p.id, { country: c }); return 'Paese salvato.'; }],
      ['Elimina', () => remove('la VPN «' + p.name + '»? Ciò che ci passa torna alla rete normale', 'vpn/' + p.id)],
    ],
  })), 'Nessuna VPN: aggiungi la prima qui sotto.');
  list('vpn-rules', v.rules.map((r) => ({
    title: r.label,
    lines: [[(r.vpn ? 'Passa da ' + names[r.vpn] : 'Sempre dalla rete normale') + (r.auto ? ' · trovata da sola' : '')]],
    actions: [['Togli', () => api('DELETE', 'vpn/rules?target=' + encodeURIComponent(r.target)).then(() => 'Scelta tolta.')]],
  })), 'Nessuna scelta.');
  for (const [id, first, value] of [['vpn-everything', 'Rete normale', v.everything], ['vpn-via', 'Sempre dalla rete normale', $('vpn-via').value]]) {
    if (document.activeElement === $(id)) continue;
    $(id).replaceChildren(new Option(first, ''), ...v.profiles.map((p) => new Option(p.name, p.id)));
    $(id).value = value && names[value] ? value : '';
  }
  $('vpn-enabled').checked = v.enabled;
  $('vpn-auto').checked = v.auto;
}

let deviceTimer = null;

function deviceState(d) {
  if (!d.sync) return ['Collegato, ma ognuno ha le sue playlist'];
  if (d.busy) return ['Confronto le playlist…'];
  if (d.away) return ['Spento, o con Palinsestra chiusa: le modifiche gli arriveranno quando torna' + (d.last ? '. Uguali l\'ultima volta: ' + when(d.last) : '')];
  if (d.error) return [d.error, true];
  return [(d.last ? 'Uguali: ' + when(d.last) : 'In attesa') + (d.listsOnly ? ' · gruppi e ordine li decide lui' : '')];
}

function showDevices(s) {
  clearTimeout(deviceTimer);
  const patch = (d, body) => api('PATCH', 'devices/' + d.id, body).then(() => 'Fatto.');
  const answer = (d, m, choice) => api('POST', 'devices/' + d.id + '/missing', { list: m.list, choice }).then(() => 'Fatto.');
  list('devices', s.devices.flatMap((d) => [{
    title: d.name,
    lines: [[d.address], deviceState(d)],
    actions: [
      [d.sync ? 'Non tenere uguali' : 'Tieni uguali', () => d.sync || confirm('Le playlist del server e di «' + d.name + '» si uniranno, e gli arriveranno anche indirizzi e password. Continuo?') ? patch(d, { sync: !d.sync }) : 'Non è cambiato nulla.'],
      ...(d.sync ? [[d.listsOnly ? 'Uguali anche gruppi e ordine' : 'Gruppi e ordine li decide lui', () => patch(d, { listsOnly: !d.listsOnly })]] : []),
      ['Rinomina', async () => { const name = prompt('Nome del dispositivo', d.name); return name && name.trim() ? patch(d, { name }) : 'Non è cambiato nulla.'; }],
      ['Scollega', async () => { if (!confirm('Scollegare «' + d.name + '»? Le sue playlist restano come sono.')) return 'Non è cambiato nulla.'; await api('DELETE', 'devices/' + d.id); return 'Scollegato.'; }],
    ],
  }, ...d.missing.map((m) => ({
    title: m.goneHere ? '«' + m.name + '» non è più sul server. Che faccio con ' + d.name + '?' : '«' + m.name + '» non è più su ' + d.name + '. Che faccio sul server?',
    actions: [
      [m.goneHere ? 'Togli anche lì' : 'Togli anche dal server', () => answer(d, m, 'removeToo')],
      ['Rimettila', () => answer(d, m, 'restore')],
      ['Lascia così', () => answer(d, m, 'leave')],
    ],
  }))]), 'Nessun dispositivo associato.');
  $('device-sync').hidden = !s.devices.some((d) => d.sync);
  $('device-search').disabled = s.searching;
  $('device-search').textContent = s.searching ? 'Cerco in rete…' : 'Cerca in rete';
  $('found').hidden = !s.found.length;
  list('found', s.found.map((f) => ({
    title: f.name,
    lines: [[new URL(f.address).host + (f.pairing ? ' · sta mostrando un codice' : ' · fatti mostrare il codice')]],
    actions: [['Scegli', () => { $('device-address').value = new URL(f.address).host; setTimeout(() => $('device-code').focus(), 100); return 'Scrivi il codice che vedi su ' + f.name + '.'; }]],
  })), '');
  if (s.searching || s.devices.some((d) => d.busy)) deviceTimer = setTimeout(loadDevices, 2000);
  return s;
}

const installSteps = {
  androidTv: ['Impostazioni › Sistema › Informazioni: premi OK sette volte su «Build sistema operativo».', 'Torna indietro, entra in «Opzioni sviluppatore» e accendi «Debug wireless» (se non c\'è, «Debug USB» o «Debug di rete»).', 'Con «Debug wireless» entraci, scegli «Associa dispositivo con codice di accoppiamento» e lascia il codice sullo schermo.'],
  fireTv: ['Impostazioni › La mia Fire TV › Informazioni: premi OK sette volte sulla prima voce.', 'Torna indietro, entra in «Opzioni sviluppatore» e accendi «Debug ADB». Se non c\'è, è una Fire TV nuova con Vega OS: lì le app Android non vanno.'],
  lg: ['Crea un account gratuito su webostv.developer.lge.com.', 'Dal negozio della TV installa «Developer Mode», entra con l\'account e accendi «Dev Mode Status»: la TV si riavvia.', 'Riapri «Developer Mode», accendi «Key Server» e lascia l\'app aperta: il codice è la «Passphrase».'],
};
const installStages = {
  pairing: 'Abbino la TV…', connect: 'Mi collego alla TV…', authorize: 'Guarda la TV: chiede se consentire il debug. Scegli «Consenti» (o «OK»).',
  install: 'La TV la sta installando: può volerci qualche minuto…', off: 'Spengo il debug…',
};
let installer = null, installTimer = null;
const installKind = () => $('install-kind').value === 'lg' ? 'lg' : 'android';
const installTarget = () => installer && installer.targets.find((t) => t.kind === installKind() && t.address === $('install-address').value.trim());

function installFields() {
  const lg = installKind() === 'lg', t = installTarget();
  $('install-steps').replaceChildren(...installSteps[$('install-kind').value].map((s) => { const li = document.createElement('li'); li.textContent = s; return li; }));
  $('install-code-field').hidden = !lg && (!t || !t.wireless || t.paired);
  $('install-code-label').textContent = lg ? '«Passphrase» sulla TV (maiuscole comprese)' : 'Codice di sei cifre sulla TV';
  $('install-port-field').hidden = lg || !t || !t.wireless || t.paired || !!t.pair;
  $('install-off-field').hidden = lg;
}

function installDone(r) {
  const start = (r.updated ? 'Aggiornata' : 'Installata') + (r.name ? ' su ' + r.name : '') + ': versione ' + r.version + (r.opened ? ', già aperta. ' : '. ');
  if (r.kind === 'lg') return start + 'Adesso spegni «Key Server», ma lascia acceso «Dev Mode Status». Prima che passino 1000 ore premi «EXTEND» in «Developer Mode»: se scade, la TV toglie l\'app.';
  return start + (r.off ? 'Il debug sulla TV è spento.' : 'Il debug è ancora acceso: spegnilo sulla TV, in «Opzioni sviluppatore».');
}

function showInstaller(s) {
  clearTimeout(installTimer);
  installer = s;
  $('install-missing').hidden = s.available;
  $('install-url').textContent = new URL('installa/', location.href).href;
  list('install-files', s.packages.map((p) => ({ title: p.label, lines: [[p.name + ' · versione ' + p.version]] })), 'Ancora nessun file.');
  const found = s.targets.filter((t) => t.kind === installKind());
  $('install-targets').hidden = !found.length;
  list('install-targets', found.map((t) => ({
    title: t.name || 'TV trovata', lines: [[t.address + (t.kind === 'lg' && !t.keys ? ' · «Key Server» è spento' : '')]],
    actions: [['Scegli', () => { $('install-address').value = t.address; installFields(); return 'TV scelta.'; }]],
  })), '');
  $('install-search').disabled = s.searching || s.busy;
  $('install-search').textContent = s.searching ? 'Cerco…' : 'Cerca le TV pronte';
  $('install-go').disabled = s.busy || !s.available;
  $('install-state').className = s.stage === 'failed' ? 'bad' : '';
  $('install-state').textContent = s.stage === 'failed' ? s.problem : s.stage === 'done' ? installDone(s.result) : s.stage === 'send' ? 'Copio Palinsestra sulla TV: ' + s.percent + '%' : installStages[s.stage] || '';
  installFields();
  if (s.busy || s.searching) installTimer = setTimeout(loadInstaller, 1000);
  return s;
}

const loadInstaller = () => api('GET', 'installer').then(showInstaller).catch(() => {});
const installIdle = async () => {
  let s = await api('GET', 'installer');
  while (s.busy || s.searching) {
    showInstaller(s);
    await new Promise((done) => setTimeout(done, 1000));
    s = await api('GET', 'installer');
  }
  return showInstaller(s);
};

const loadDevices = () => api('GET', 'devices').then(showDevices).catch(() => {});

async function loadVpnTargets() {
  if (!channels.length) await loadChannels();
  vpnTargets = [...(await api('GET', 'vpn/targets')).map((t) => ({ label: t.label, body: { target: t.target } })), ...channels.map((c) => ({ label: c.label, body: { channel: c.id } }))];
  $('vpn-targets').replaceChildren(...vpnTargets.map((t) => { const o = document.createElement('option'); o.value = t.label; return o; }));
}

function showSources(sources) {
  alerts.sources = sources.filter((s) => s.enabled && s.error).map((s) => ['La playlist «' + s.name + '» non si aggiorna', s.error, 'playlist']);
  if (!sources.length) $('add-source').parentElement.open = true;
  showAlerts();
  list('sources', sources.map((s) => ({
    title: s.name,
    lines: [
      [s.location],
      [(s.enabled ? '' : 'Spenta · ') + (s.entries ?? 0) + ' voci · controllata: ' + when(s.checkedAt)],
      ...(s.error ? [['Errore: ' + s.error, true]] : []),
    ],
    actions: [
      ['Aggiorna', () => api('POST', 'refresh?source=' + encodeURIComponent(s.id)).then(() => 'Playlist aggiornata.')],
      [s.enabled ? 'Spegni' : 'Accendi', () => api('PATCH', 'sources/' + encodeURIComponent(s.id), { enabled: !s.enabled }).then(() => 'Fatto.')],
      ['Elimina', () => remove('la playlist «' + s.name + '»', 'sources/' + encodeURIComponent(s.id))],
    ],
  })), 'Nessuna playlist: aggiungi la prima qui sotto.');
}

async function load() {
  const [status, sources, guides, backups, recordings, users, settings, rules, vpn, devices, installing] = await Promise.all(['status', 'sources', 'guides', 'backups', 'recordings', 'users', 'settings', 'rules', 'vpn', 'devices', 'installer'].map((p) => api('GET', p)));
  showStatus(status);
  showRecordings(recordings);
  showUsers(users);
  showRules(rules);
  showVpn(vpn);
  showDevices(devices);
  showInstaller(installing);
  showSettings(settings);
  showSources(sources);
  alerts.guides = guides.filter((g) => g.error).map((g) => ['Una guida non si aggiorna' + (g.fromPlaylist ? '' : ': ' + g.name), g.error, 'guide']);
  showAlerts();
  list('guides', guides.map((g) => ({
    title: g.fromPlaylist ? 'Dichiarata da una playlist' : g.name,
    lines: [[g.location], ['Importata: ' + when(g.importedAt)], ...(g.error ? [['Errore: ' + g.error, true]] : [])],
    actions: g.fromPlaylist ? [] : [['Elimina', () => remove('la guida «' + g.name + '»', 'guides/' + encodeURIComponent(g.name))]],
  })), 'Nessuna guida.');
  list('backups', backups.map((b) => ({ title: when(b.at), lines: [[b.name + ' · ' + size(b.bytes)]] })), 'Ancora nessun backup.');
}

async function remove(what, path) {
  if (!confirm('Eliminare ' + what + (what.includes('?') ? '.' : '?'))) return 'Non è cambiato nulla.';
  await api('DELETE', path);
  return 'Eliminata.';
}

async function enter() {
  try {
    await load();
    $('login').hidden = true;
    $('panel').hidden = $('logout').hidden = false;
    say('');
    clearInterval(timer);
    timer = setInterval(() => { if (!document.hidden) { api('GET', 'status').then(showStatus).catch(() => {}); api('GET', 'recordings').then(showRecordings).catch(() => {}); api('GET', 'sources').then(showSources).catch(() => {}); loadDevices(); api('GET', 'vpn').then(showVpn).catch(() => {}); } }, 5000);
    loadChannels().catch(() => {});
  } catch (e) { say(e.message, true); }
}

function logout() {
  closeUser();
  keep('');
  clearInterval(timer);
  $('login').hidden = false;
  $('panel').hidden = $('logout').hidden = true;
}

$('login').onsubmit = (e) => {
  e.preventDefault();
  keep($('token').value.trim(), $('remember').checked);
  $('token').value = '';
  enter();
};
$('logout').onclick = () => { logout(); say('Accesso chiuso.'); $('token').focus(); };
$('rec-channel').onfocus = () => { if (!channels.length) loadChannels().catch(() => {}); };
$('add-recording').onsubmit = (e) => {
  e.preventDefault();
  run(e.submitter, async () => {
    const c = findChannel($('rec-channel').value);
    const start = $('rec-start').value ? new Date($('rec-start').value) : new Date();
    const stop = new Date(start.getTime() + $('rec-minutes').value * 60000);
    await api('POST', 'recordings', { channel: c.id, title: $('rec-title').value, start: start.toISOString(), stop: stop.toISOString() });
    e.target.reset();
    return 'Registrazione programmata.';
  });
};
$('rule-channel').onfocus = $('rec-channel').onfocus;
$('rule-place-add').onclick = () => { try { addRulePlace(); say(''); } catch (x) { say(x.message, true); } };
$('rule-channel').onkeydown = (e) => { if (e.key === 'Enter') { e.preventDefault(); $('rule-place-add').click(); } };
$('rule-match').onchange = () => { $('rule-regex-help').hidden = $('rule-match').value !== 'regex'; };
$('rule-cancel').onclick = () => { fillRule(null); say('Non è cambiato nulla.'); };
$('rules-export').onclick = (e) => run(e.target, async () => {
  const data = await api('GET', 'rules/export');
  const a = document.createElement('a');
  a.href = URL.createObjectURL(new Blob([JSON.stringify(data, null, 2)], { type: 'application/json' }));
  a.download = 'palinsestra-rules.json';
  a.click();
  URL.revokeObjectURL(a.href);
  return data.rules.length === 1 ? 'Una regola salvata nel file.' : data.rules.length + ' regole salvate nel file.';
});
$('rules-import').onclick = () => $('rules-file').click();
$('rules-file').onchange = () => run($('rules-import'), async () => {
  const file = $('rules-file').files[0];
  $('rules-file').value = '';
  if (!file) return 'Non è cambiato nulla.';
  let data;
  try { data = JSON.parse(await file.text()); } catch (x) { throw new Error('Non è un file di regole di Palinsestra.'); }
  const done = await api('POST', 'rules/import', Array.isArray(data) ? { rules: data } : data);
  return done.imported === 1 ? 'Una regola importata.' : done.imported + ' regole importate.';
});
$('rule-preview').onclick = (e) => {
  if (!$('add-rule').reportValidity()) return;
  run(e.target, async () => {
    const all = await api('POST', 'rules/preview', readRule());
    // Le prime bastano per capire se la regola è giusta.
    list('rule-found', [...all.slice(0, 8).map((f) => ({ title: f.title, lines: [[f.channel + ' · ' + when(f.start) + ' – ' + when(f.stop)]] })), ...(all.length > 8 ? [{ title: '… e altre ' + (all.length - 8) }] : [])], 'Niente nei prossimi 7 giorni.');
    $('rule-found').hidden = false;
    if (!all.length && ruleWhere.length) return 'Niente da registrare. Se i canali scelti sono protetti (DRM) o su YouTube, non si possono registrare.';
    return all.length === 1 ? 'Una trasmissione trovata.' : all.length + ' trasmissioni trovate.';
  });
};
$('add-rule').onsubmit = (e) => {
  e.preventDefault();
  run(e.submitter, async () => {
    const rule = readRule();
    await (ruleId ? api('PUT', 'rules/' + ruleId, rule) : api('POST', 'rules', rule));
    fillRule(null);
    return 'Regola salvata.';
  });
};
$('pair-tv').onsubmit = (e) => {
  e.preventDefault();
  run(e.submitter, async () => {
    await api('POST', 'tv', { code: $('tv-code').value, user: $('tv-user').value || null });
    $('tv-code').value = '';
    return 'Collegato: tra pochi secondi mostra i canali.';
  });
};
$('device-search').onclick = async () => {
  try {
    let s = showDevices(await api('POST', 'devices/search'));
    while (s && s.searching) {
      await new Promise((done) => setTimeout(done, 1500));
      s = await loadDevices();
    }
    say($('found').hidden ? 'Nessun dispositivo nuovo. Palinsestra dev\'essere aperta lì, col codice sullo schermo: se non si trova, scrivi il suo indirizzo.' : 'Scegli il dispositivo.');
  } catch (e) { say(e.message, true); }
};
$('install-kind').onchange = () => { if (installer) showInstaller(installer); };
$('install-address').oninput = installFields;
$('install-file').onchange = async (e) => {
  const file = e.target.files[0];
  if (!file) return;
  e.target.disabled = true;
  say('Carico ' + file.name + '…');
  try {
    const res = await fetch('v1/installer/files', { method: 'POST', headers: { Authorization: 'Bearer ' + admin }, body: file });
    const data = await res.json().catch(() => ({}));
    if (!res.ok) throw new Error(data.message || 'Errore ' + res.status);
    showInstaller(data);
    say('File pronto.');
  } catch (err) { say(err.message, true); }
  e.target.disabled = false;
  e.target.value = '';
};
$('install-search').onclick = async () => {
  try {
    await api('POST', 'installer/search', {});
    await installIdle();
    const found = installer.targets.filter((t) => t.kind === installKind());
    if (found.length === 1) { $('install-address').value = found[0].address; installFields(); }
    say(found.length ? 'Trovata.' : 'Nessuna TV pronta: controlla i passi qui sopra, o scrivi il suo indirizzo.');
  } catch (e) { say(e.message, true); }
};
$('install-form').onsubmit = async (e) => {
  e.preventDefault();
  $('install-go').disabled = true;
  const body = { kind: installKind(), address: $('install-address').value.trim(), code: $('install-code').value.trim() || null, off: $('install-off').checked };
  try {
    let t = installTarget();
    if (body.kind === 'android' && (!t || !t.port || (t.wireless && !t.paired && !t.pair && !$('install-port').value))) {
      await api('POST', 'installer/search', { address: body.address });
      await installIdle();
      t = installTarget();
    }
    if (t && t.wireless && !t.paired) {
      if (!body.code) throw new Error('Scrivi il codice di sei cifre che vedi sulla TV.');
      const port = Number($('install-port').value) || t.pair;
      if (!port) throw new Error('Scrivi anche la porta: sulla TV sono le cifre dopo i due punti, accanto al codice.');
      await api('POST', 'installer/pair', { ...body, off: undefined, port });
      if ((await installIdle()).stage === 'failed') return;
    }
    await api('POST', 'installer/install', body);
    const s = await installIdle();
    if (s.stage === 'done') $('install-code').value = '';
  } catch (err) { say(err.message, true); }
  finally { if (installer) $('install-go').disabled = installer.busy; }
};
$('device-sync').onclick = (e) => run(e.target, () => api('POST', 'devices/sync').then(() => 'Confronto avviato.'));
$('device-keep').onchange = (e) => { $('device-own').disabled = !e.target.checked; };
$('add-device').onsubmit = (e) => {
  e.preventDefault();
  run(e.submitter, async () => {
    const keep = $('device-keep').checked;
    await api('POST', 'devices', { address: $('device-address').value, code: $('device-code').value, sync: keep, listsOnly: keep && $('device-own').checked });
    e.target.reset();
    return keep ? 'Dispositivo associato: ora unisco le playlist.' : 'Dispositivo associato.';
  });
};
$('open-lists').onclick = (e) => run(e.target, async () => {
  // The page has its own permission: the administration token stays here.
  localStorage.setItem('palinsestra-remote', (await api('POST', 'lists')).token);
  location.href = 'lists/';
  return 'Apro…';
});
$('add-user').onsubmit = (e) => {
  e.preventDefault();
  run(e.submitter, async () => {
    const all = await api('POST', 'users', { name: $('user-name').value });
    e.target.reset();
    return editUser(all[all.length - 1]);
  });
};
$('edit-user').onsubmit = (e) => {
  e.preventDefault();
  run(e.submitter, async () => {
    await api('PATCH', 'users/' + editing, {
      name: $('user-rename').value,
      recordings: $('user-recordings').checked,
      films: $('user-films').checked,
      record: $('user-record').checked,
      providerLinks: $('user-providerLinks').checked,
      hiddenGroups: [...$('user-groups').querySelectorAll('input:checked')].map((b) => b.value),
    });
    closeUser();
    return 'Preferenze salvate. I player le vedono al prossimo aggiornamento della playlist.';
  });
};
$('user-token').onclick = (e) => run(e.target, async () => {
  if (!confirm('Cambiare gli indirizzi? Quelli di adesso smetteranno di funzionare.')) return 'Non è cambiato nulla.';
  showUserLinks((await api('POST', 'users/' + editing + '/token')).find((u) => u.id === editing));
  return 'Indirizzi cambiati: dai i nuovi a chi li usa.';
});
$('user-close').onclick = () => { closeUser(); scrollTo(0, 0); };
$('settings').onsubmit = (e) => {
  e.preventDefault();
  run(e.submitter, async () => {
    const body = {};
    for (const k of settingKeys) {
      const v = $('set-' + k).value.trim();
      body[k] = v === '' ? null : k === 'recordingsDir' ? v : Number(v);
    }
    showSettings(await api('PATCH', 'settings', body));
    return 'Impostazioni salvate.';
  });
};
$('vpn-target').onfocus = () => loadVpnTargets().catch(() => {});
for (const [id, key] of [['vpn-enabled', 'enabled'], ['vpn-auto', 'auto']]) $(id).onchange = (e) => run(e.target, () => api('PATCH', 'vpn', { [key]: e.target.checked }).then(() => 'Fatto.'));
$('vpn-everything').onchange = (e) => { e.target.blur(); run(e.target, () => api('PATCH', 'vpn', { everything: e.target.value || null }).then(() => 'Fatto.')); };
$('add-vpn-rule').onsubmit = (e) => {
  e.preventDefault();
  run(e.submitter, async () => {
    const text = $('vpn-target').value.trim().toLowerCase();
    if (!vpnTargets.length) await loadVpnTargets();
    const t = vpnTargets.find((t) => t.label.toLowerCase() === text);
    if (!t) throw new Error('Non trovato: sceglilo dall\'elenco.');
    await api('PUT', 'vpn/rules', { ...t.body, vpn: $('vpn-via').value || null });
    $('vpn-target').value = '';
    return 'Scelta salvata: vale da subito.';
  });
};
$('add-vpn').onsubmit = (e) => {
  e.preventDefault();
  run(e.submitter, async () => {
    const file = $('vpn-file').files[0];
    if (file.size > 256 * 1024) throw new Error('Non è un file di configurazione VPN.');
    await api('POST', 'vpn', { name: $('vpn-name').value || file.name.replace(/\.(conf|ovpn)$/i, ''), config: await file.text(), username: $('vpn-user').value, password: $('vpn-password').value });
    e.target.reset();
    return 'VPN aggiunta: scegli che cosa ci passa.';
  });
};
$('refresh').onclick = (e) => run(e.target, () => api('POST', 'refresh').then(() => 'Playlist aggiornate.'));
$('backup').onclick = (e) => run(e.target, () => api('POST', 'backups').then(() => 'Backup fatto.'));
for (const [form, path, label] of [['source', 'sources', 'Playlist aggiunta.'], ['guide', 'guides', 'Guida aggiunta: si scarica in sottofondo.']]) {
  $('add-' + form).onsubmit = (e) => {
    e.preventDefault();
    run(e.submitter, async () => {
      const r = await api('POST', path, { name: $(form + '-name').value, location: $(form + '-location').value });
      e.target.reset();
      return r.error ? 'Aggiunta, ma non si carica: ' + r.error : label;
    });
  };
}
// WorldLiveTV: its component gives the list and the address, here you only tick.
$('wl-open').onclick = async (e) => {
  e.target.disabled = true;
  say('Chiedo l\'elenco a WorldLiveTV…');
  try {
    const { lists, chosen } = await api('GET', 'worldlive');
    // A WorldLiveTV playlist is already there: its choices are reopened and saved on it.
    const [editing, had] = Object.entries(chosen)[0] || [null, {}];
    $('wl-form').dataset.id = editing || '';
    $('wl-form').querySelector('button').textContent = editing ? 'Salva le scelte' : 'Aggiungi le liste scelte';
    const box = $('wl-lists');
    box.textContent = '';
    for (const l of lists) {
      const set = document.createElement('fieldset');
      const all = document.createElement('label');
      const main = Object.assign(document.createElement('input'), { type: 'checkbox' });
      main.dataset.list = l.id;
      main.checked = l.id in had;
      all.append(main, ' ' + l.name);
      set.append(all);
      for (const g of l.groups.length > 1 ? l.groups : []) {
        const row = document.createElement('label');
        const one = Object.assign(document.createElement('input'), { type: 'checkbox' });
        one.dataset.group = g.id;
        one.dataset.of = l.id;
        one.checked = (had[l.id] || []).includes(g.id);
        one.onchange = () => { if (one.checked) main.checked = true; };
        row.style.marginLeft = '1.5em';
        row.append(one, ' ' + g.name);
        set.append(document.createElement('br'), row);
      }
      box.append(set);
    }
    $('wl-form').hidden = false;
    say(lists.length ? 'Spunta le liste; senza gruppi spuntati vale tutta la lista.' : 'WorldLiveTV non offre liste in questo momento.');
  } catch (err) { say(err.message, true); }
  finally { e.target.disabled = false; }
};
$('wl-form').onsubmit = (e) => {
  e.preventDefault();
  run(e.submitter, async () => {
    const picks = {};
    for (const main of $('wl-lists').querySelectorAll('[data-list]')) {
      if (!main.checked) continue;
      picks[main.dataset.list] = [...$('wl-lists').querySelectorAll('[data-group]')]
        .filter((g) => g.dataset.of === main.dataset.list && g.checked).map((g) => g.dataset.group);
    }
    if (!Object.keys(picks).length) throw new Error('Spunta almeno una lista.');
    const id = $('wl-form').dataset.id;
    const r = await api('POST', 'worldlive', id ? { picks, id } : { picks });
    $('wl-form').hidden = true;
    return r.error ? 'Salvata, ma non si carica: ' + r.error : id ? 'Scelte di WorldLiveTV salvate.' : 'Liste di WorldLiveTV aggiunte.';
  });
};
for (const b of document.querySelectorAll('[data-copy]')) b.onclick = async () => {
  const field = $(b.dataset.copy);
  field.select();
  try { await navigator.clipboard.writeText(field.value); say('Copiato.'); }
  catch { say(document.execCommand('copy') ? 'Copiato.' : 'Premi Ctrl+C per copiare.'); }
};

// ----------------------------------------------------------------- sections

// One section at a time, chosen from the menu; the name is in the address, so "back" and bookmarks
// work.
const pages = [...document.querySelectorAll('#sections > section')];
const titleOf = (s) => s.querySelector('h2').textContent;
function showSection() {
  const now = pages.find((s) => '#' + s.id === location.hash) || pages[0];
  for (const s of pages) s.hidden = s !== now;
  for (const a of $('menu').querySelectorAll('a')) if (a.hash === '#' + now.id) a.setAttribute('aria-current', 'page'); else a.removeAttribute('aria-current');
  scrollTo(0, 0);
}
$('menu').replaceChildren(...pages.flatMap((s) => {
  const a = document.createElement('a');
  a.href = '#' + s.id;
  a.textContent = titleOf(s);
  a.onclick = () => say('');
  if (!s.dataset.group) return [a];
  const g = document.createElement('h3');
  g.textContent = s.dataset.group;
  return [g, a];
}));
addEventListener('hashchange', showSection);
showSection();

// The search looks at titles, fields and buttons of all the sections.
const flat = (t) => t.toLowerCase().normalize('NFD').replace(/\p{M}/gu, '');
const entries = pages.flatMap((s) => [...s.querySelectorAll('h2, h3, label, summary, legend, button[id], form > button, p')].map((e) => ({ s, e, text: e.textContent.trim() }))).filter((x) => x.text);
$('find').oninput = () => {
  const words = flat($('find').value).split(/\s+/).filter(Boolean), used = new Set();
  const found = !words.length ? [] : entries.filter((x) => words.every((w) => flat(titleOf(x.s) + ' ' + x.text).includes(w)))
    .sort((a, b) => (a.e.tagName === 'P') - (b.e.tagName === 'P')).filter((x) => (x.e.tagName !== 'P' || !used.has(x.s)) && used.add(x.s)).slice(0, 12);
  $('menu').hidden = !!words.length;
  $('matches').hidden = !words.length;
  $('matches').replaceChildren(...(found.length ? found : [null]).map((x) => {
    const li = document.createElement('li');
    if (!x) { li.textContent = 'Niente con queste parole.'; return li; }
    const b = document.createElement('button'), small = document.createElement('small');
    b.type = 'button';
    b.textContent = x.e.tagName === 'H2' || x.e.tagName === 'P' ? titleOf(x.s) : x.text;
    small.textContent = x.e.tagName === 'P' ? x.text.slice(0, 90) + '…' : x.e.tagName === 'H2' ? '' : titleOf(x.s);
    b.append(small);
    b.onclick = () => {
      $('find').value = '';
      $('find').oninput();
      location.hash = x.s.id;
      showSection();
      for (let up = x.e.parentElement; up && up !== x.s; up = up.parentElement) if (up.tagName === 'DETAILS') up.open = true;
      x.e.scrollIntoView({ block: 'center' });
      const field = x.e.control || (x.e.tagName === 'BUTTON' || x.e.tagName === 'SUMMARY' ? x.e : null);
      if (field) field.focus();
    };
    li.append(b);
    return li;
  }));
};

if (admin) enter();
''';
