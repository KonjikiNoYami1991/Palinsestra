// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Pagina che si apre dal telefono per dare una lista alla TV.
'use strict';

const phoneHtml = `<!DOCTYPE html>
<html lang="it">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Palinsestra sulla TV</title>
<link rel="stylesheet" href="phone.css">
</head>
<body>
<h1>Aggiungi una lista alla TV</h1>
<form id="form">
  <label for="code">Codice mostrato dalla TV</label>
  <input id="code" name="code" inputmode="numeric" maxlength="4" autocomplete="off" required>
  <label for="type">Tipo di lista</label>
  <select id="type" name="type"><option value="m3u">Link M3U</option><option value="xtream">Xtream Codes (server, utente, password)</option></select>
  <div id="m3u">
    <label for="url">Link della playlist</label>
    <input id="url" name="url" type="url" autocapitalize="none" autocomplete="off" placeholder="https://…">
  </div>
  <div id="xtream" hidden>
    <label for="server">Server</label>
    <input id="server" name="server" autocapitalize="none" autocomplete="off" placeholder="tv.esempio.it:8080">
    <label for="username">Utente</label>
    <input id="username" name="username" autocapitalize="none" autocomplete="off">
    <label for="password">Password</label>
    <input id="password" name="password" type="password" autocomplete="off">
  </div>
  <label for="name">Nome (facoltativo)</label>
  <input id="name" name="name" maxlength="60" autocomplete="off">
  <label for="guide">Link della guida XMLTV (facoltativo: di solito lo dice la lista)</label>
  <input id="guide" name="guide" type="url" autocapitalize="none" autocomplete="off">
  <button>Manda alla TV</button>
</form>
<p id="message" role="status" aria-live="polite"></p>
<script src="phone.js"></script>
</body>
</html>
`;

const phoneCss = `:root { color-scheme: dark; }
* { box-sizing: border-box; }
[hidden] { display: none; }
body { max-width: 34rem; margin: auto; padding: 1.25rem; background: #0f1613; color: #f2f6f4; font: 1.1rem/1.4 system-ui, sans-serif; }
h1 { font-size: 1.6rem; color: #7fdcc0; }
label { display: block; margin: 1rem 0 .3rem; }
input, select, button { width: 100%; min-height: 3rem; padding: .6rem .8rem; border-radius: .6rem; border: 1px solid #8fa39a; background: #1d2925; color: inherit; font: inherit; }
button { margin-top: 1.5rem; background: #7fdcc0; color: #06261d; font-weight: 700; }
button:disabled { opacity: .6; }
#message.bad { color: #ffb8ad; }
`;

const phoneJs = `'use strict';
const $ = (id) => document.getElementById(id);
$('type').onchange = () => { $('m3u').hidden = $('type').value !== 'm3u'; $('xtream').hidden = $('type').value !== 'xtream'; };
$('form').onsubmit = async (e) => {
  e.preventDefault();
  const button = $('form').querySelector('button');
  const say = (text, bad) => { $('message').textContent = text; $('message').className = bad ? 'bad' : ''; };
  button.disabled = true;
  say('Controllo la lista…');
  try {
    const r = await fetch('add', { method: 'POST', body: JSON.stringify(Object.fromEntries(new FormData($('form')))) });
    const answer = await r.json();
    if (r.ok) { say('Fatto: ' + answer.count + ' canali. Guarda la TV!'); $('url').value = $('password').value = ''; }
    else say(answer.message, true);
  } catch (error) { say('La TV non risponde: è ancora sulla schermata col codice?', true); }
  button.disabled = false;
};
`;

module.exports = { phoneHtml, phoneCss, phoneJs };
