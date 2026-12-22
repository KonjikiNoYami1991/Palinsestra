// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

/// Pagina di amministrazione: tre risorse statiche, senza dipendenze né
/// richieste verso l'esterno. I dati arrivano dall'API e si scrivono sempre
/// come testo (`textContent`), mai come HTML.
library;

const adminHtml = '''
<!DOCTYPE html>
<html lang="it">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="color-scheme" content="dark light">
<title>Palinsestra Server</title>
<link rel="stylesheet" href="admin.css">
</head>
<body>
<header><h1>Palinsestra Server</h1><button id="logout" hidden>Esci</button></header>
<p id="message" role="status" aria-live="polite"></p>
<main>
<form id="login">
  <h2>Accesso</h2>
  <label for="token">Token di amministrazione</label>
  <input id="token" type="password" autocomplete="current-password" required aria-describedby="token-help">
  <p id="token-help">È nel file <code>server-token</code> della cartella dei dati, oppure in <code>PALINSESTRA_TOKEN</code>.</p>
  <button>Entra</button>
</form>
<div id="panel" hidden>
  <section aria-labelledby="h-links">
    <h2 id="h-links">Indirizzi per i player</h2>
    <p>Incollali in Kodi, VLC o in qualsiasi lettore. Chi li ha può guardare i canali, ma non cambiare le impostazioni.</p>
    <label for="playlist-url">Playlist M3U</label>
    <div class="row"><input id="playlist-url" readonly><button type="button" data-copy="playlist-url">Copia playlist</button></div>
    <label for="guide-url">Guida XMLTV</label>
    <div class="row"><input id="guide-url" readonly><button type="button" data-copy="guide-url">Copia guida</button></div>
  </section>
  <section aria-labelledby="h-sources">
    <h2 id="h-sources">Playlist</h2>
    <ul id="sources"></ul>
    <button type="button" id="refresh">Aggiorna tutte</button>
    <form id="add-source">
      <h3>Aggiungi una playlist</h3>
      <label for="source-name">Nome</label>
      <input id="source-name" maxlength="200" autocomplete="off">
      <label for="source-location">Indirizzo, o file nella cartella delle playlist</label>
      <input id="source-location" required autocomplete="off">
      <button>Aggiungi playlist</button>
    </form>
  </section>
  <section aria-labelledby="h-guides">
    <h2 id="h-guides">Guide EPG</h2>
    <ul id="guides"></ul>
    <form id="add-guide">
      <h3>Aggiungi una guida</h3>
      <label for="guide-name">Nome</label>
      <input id="guide-name" required maxlength="200" autocomplete="off">
      <label for="guide-location">Indirizzo XMLTV</label>
      <input id="guide-location" required autocomplete="off">
      <button>Aggiungi guida</button>
    </form>
  </section>
  <section aria-labelledby="h-streams">
    <h2 id="h-streams">In visione adesso</h2>
    <ul id="streams"></ul>
  </section>
  <section aria-labelledby="h-recordings">
    <h2 id="h-recordings">Registrazioni</h2>
    <p id="space"></p>
    <ul id="recordings"></ul>
    <form id="add-recording">
      <h3>Registra un canale</h3>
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
    </form>
  </section>
  <section aria-labelledby="h-backups">
    <h2 id="h-backups">Backup</h2>
    <ul id="backups"></ul>
    <button type="button" id="backup">Fai un backup adesso</button>
  </section>
</div>
</main>
<script src="admin.js"></script>
</body>
</html>
''';

const adminCss = '''
:root { color-scheme: dark light; --bg: #12161c; --card: #1c222b; --text: #eef1f5; --soft: #b4bdc9; --line: #7a8696; --accent: #7cc4ff; --on-accent: #06243a; --bad: #ffb0a6; }
@media (prefers-color-scheme: light) { :root { --bg: #f3f5f8; --card: #fff; --text: #171c22; --soft: #4a5564; --line: #6b7685; --accent: #0b5c99; --on-accent: #fff; --bad: #a3261a; } }
* { box-sizing: border-box; }
body { margin: 0 auto; max-width: 60rem; padding: 1rem; background: var(--bg); color: var(--text); font: 1rem/1.5 system-ui, sans-serif; }
header { display: flex; align-items: center; justify-content: space-between; gap: 1rem; }
h1 { font-size: 1.5rem; } h2 { font-size: 1.2rem; margin-top: 0; } h3 { font-size: 1rem; margin: 1.5rem 0 0; }
section, #login { background: var(--card); border-radius: .75rem; padding: 1.25rem; margin: 0 0 1rem; }
p { color: var(--soft); max-width: 65ch; } #message:empty { display: none; } #message { color: var(--text); } .bad { color: var(--bad) !important; }
label { display: block; margin: .75rem 0 .25rem; }
input { width: 100%; min-height: 3rem; padding: .5rem .75rem; font: inherit; color: inherit; background: var(--bg); border: 1px solid var(--line); border-radius: .5rem; }
button { min-height: 3rem; padding: .5rem 1rem; margin-top: .75rem; font: inherit; font-weight: 600; color: var(--on-accent); background: var(--accent); border: 0; border-radius: .5rem; cursor: pointer; }
li button { color: var(--text); background: transparent; border: 1px solid var(--line); margin: 0; }
button:disabled { opacity: .6; cursor: progress; }
:focus-visible { outline: 3px solid var(--accent); outline-offset: 2px; }
.row { display: flex; gap: .5rem; } .row button { margin: 0; flex: none; }
ul { list-style: none; margin: 0; padding: 0; }
li { display: flex; flex-wrap: wrap; align-items: center; gap: .5rem; padding: .75rem 0; border-bottom: 1px solid color-mix(in srgb, var(--line) 40%, transparent); }
li div { flex: 1 1 16rem; min-width: 0; overflow-wrap: anywhere; } li small { display: block; color: var(--soft); font-size: .9rem; }
[hidden] { display: none !important; }
@media (max-width: 32rem) { .row { flex-direction: column; } }
''';

const adminJs = r'''
'use strict';
const $ = (id) => document.getElementById(id);
const KEY = 'palinsestra-token';
let timer = null;

function say(text, bad) {
  $('message').textContent = text;
  $('message').className = bad ? 'bad' : '';
}

async function api(method, path, body) {
  const res = await fetch('v1/' + path, {
    method,
    headers: { Authorization: 'Bearer ' + (sessionStorage.getItem(KEY) || '') },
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
  // Il focus resta sul pulsante appena usato anche se l'elenco si ridisegna.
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

// Stima a 8 Mbit/s, tipica di un canale HD.
function showSpace(s) {
  const spare = s.free - s.minFree;
  const hours = Math.floor(spare / 3.6e9);
  $('space').className = s.free === null || spare < 0 ? 'bad' : '';
  $('space').textContent = s.free === null ? 'Non riesco a leggere lo spazio libero: le registrazioni sono sospese.'
    : 'Spazio libero: ' + size(s.free) + '. ' + (spare < 0
      ? 'Troppo poco: le registrazioni sono sospese finché non superi ' + size(s.minFree) + '.'
      : 'Bastano per ' + (hours < 1 ? 'meno di un\'ora' : 'circa ' + hours + (hours === 1 ? ' ora' : ' ore')) + ' in HD, lasciando liberi ' + size(s.minFree) + '.');
}

function showStatus(s) {
  showSpace(s.recordingSpace);
  $('playlist-url').value = s.playlistUrl;
  $('guide-url').value = s.guideUrl;
  list('streams', s.streams.map((x) => ({
    title: x.name,
    lines: [[x.source + ' · ' + (x.clients === 1 ? '1 dispositivo' : x.clients + ' dispositivi') + ' · ' + size(x.bytes) + ' · dalle ' + when(x.since)]],
  })), 'Nessuno sta guardando.');
}

const states = { scheduled: 'In programma', recording: 'In registrazione', done: 'Finita', failed: 'Non riuscita' };
let channels = [];

function showRecordings(all) {
  list('recordings', all.map((r) => ({
    title: r.title,
    lines: [
      [states[r.state] + ' · ' + r.channel + ' · ' + when(r.start) + ' – ' + when(r.stop) + ' · ' + size(r.bytes)],
      ...(r.error ? [[r.error, true]] : []),
    ],
    actions: [
      ...(r.url ? [['Scarica', async () => { location.href = r.url; return 'Scaricamento avviato.'; }]] : []),
      ...(r.state === 'recording' ? [['Ferma', () => api('POST', 'recordings/' + r.id + '/stop').then(() => 'Registrazione fermata.')]] : []),
      ['Elimina', () => remove('«' + r.title + '», file compreso', 'recordings/' + r.id)],
    ],
  })), 'Nessuna registrazione.');
}

// Nomi uguali distinti dal gruppo.
async function loadChannels() {
  channels = (await api('GET', 'channels')).map((c) => ({ id: c.id, label: c.name + ' — ' + c.group.join(' › ') }));
  $('rec-channels').replaceChildren(...channels.map((c) => { const o = document.createElement('option'); o.value = c.label; return o; }));
}

async function load() {
  const [status, sources, guides, backups, recordings] = await Promise.all(['status', 'sources', 'guides', 'backups', 'recordings'].map((p) => api('GET', p)));
  showStatus(status);
  showRecordings(recordings);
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
  list('guides', guides.map((g) => ({
    title: g.fromPlaylist ? 'Dichiarata da una playlist' : g.name,
    lines: [[g.location], ['Importata: ' + when(g.importedAt)], ...(g.error ? [['Errore: ' + g.error, true]] : [])],
    actions: g.fromPlaylist ? [] : [['Elimina', () => remove('la guida «' + g.name + '»', 'guides/' + encodeURIComponent(g.name))]],
  })), 'Nessuna guida.');
  list('backups', backups.map((b) => ({ title: when(b.at), lines: [[b.name + ' · ' + size(b.bytes)]] })), 'Ancora nessun backup.');
}

async function remove(what, path) {
  if (!confirm('Eliminare ' + what + '?')) return 'Non è cambiato nulla.';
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
    timer = setInterval(() => { if (!document.hidden) { api('GET', 'status').then(showStatus).catch(() => {}); api('GET', 'recordings').then(showRecordings).catch(() => {}); } }, 5000);
    loadChannels().catch(() => {});
  } catch (e) { say(e.message, true); }
}

function logout() {
  sessionStorage.removeItem(KEY);
  clearInterval(timer);
  $('login').hidden = false;
  $('panel').hidden = $('logout').hidden = true;
}

$('login').onsubmit = (e) => {
  e.preventDefault();
  sessionStorage.setItem(KEY, $('token').value.trim());
  $('token').value = '';
  enter();
};
$('logout').onclick = () => { logout(); say('Accesso chiuso.'); $('token').focus(); };
$('rec-channel').onfocus = () => { if (!channels.length) loadChannels().catch(() => {}); };
$('add-recording').onsubmit = (e) => {
  e.preventDefault();
  run(e.submitter, async () => {
    const text = $('rec-channel').value.trim().toLowerCase();
    const c = channels.find((c) => c.label.toLowerCase() === text) || channels.find((c) => c.label.toLowerCase().startsWith(text));
    if (!c) throw new Error('Canale non trovato: sceglilo dall\'elenco.');
    const start = $('rec-start').value ? new Date($('rec-start').value) : new Date();
    const stop = new Date(start.getTime() + $('rec-minutes').value * 60000);
    await api('POST', 'recordings', { channel: c.id, title: $('rec-title').value, start: start.toISOString(), stop: stop.toISOString() });
    e.target.reset();
    return 'Registrazione programmata.';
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
for (const b of document.querySelectorAll('[data-copy]')) b.onclick = async () => {
  const field = $(b.dataset.copy);
  field.select();
  try { await navigator.clipboard.writeText(field.value); say('Copiato.'); }
  catch { say(document.execCommand('copy') ? 'Copiato.' : 'Premi Ctrl+C per copiare.'); }
};
if (sessionStorage.getItem(KEY)) enter();
''';
