// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Prima pagina dell'app: sceglie da dove vengono i canali. Dalle liste scritte
// qui (tv.html, col servizio interno) o da un server Palinsestra, di cui si
// apre la pagina `/tv`, che così si aggiorna insieme al server.
'use strict';
const SERVER = 'palinsestra-server', MODE = 'palinsestra-mode';
const host = window.palinsestraHost;
const $ = (id) => document.getElementById(id);
const pages = ['choose', 'lists', 'phone', 'add', 'server'];
let page = null, connecting = 0;

const NOT_SAVED = 'La TV non ha salvato la modifica: spegnila e riaccendila, poi riprova.';
const say = (text) => { $('message').textContent = text || ''; };

/** "192.168.1.10" diventa "http://192.168.1.10:8750"; `null` se non va. */
function normalize(text) {
  let t = text.trim();
  if (!t) return null;
  const typed = /^https?:\/\//i.test(t);
  if (!typed) t = 'http://' + t;
  try {
    const u = new URL(t);
    if (!u.hostname) return null;
    const path = u.pathname.replace(/\/+(tv\/*)?$/, '');
    return u.protocol + '//' + (typed || u.port ? u.host : u.hostname + ':8750') + path;
  } catch (e) {
    return null;
  }
}

function check(server) {
  return new Promise((done, failed) => {
    const r = new XMLHttpRequest();
    r.open('GET', server + '/health');
    r.timeout = 6000;
    r.onload = () => (r.status === 200 && r.responseText.indexOf('"ready"') > 0 ? done() : failed());
    r.onerror = r.ontimeout = failed;
    r.send();
  });
}

function show(name, message) {
  if (page === 'phone' && name !== 'phone') host.stopPairing().catch(() => {});
  connecting++;
  page = name;
  for (const p of pages) $(p).hidden = p !== name;
  say(message);
  if (name === 'lists') drawLists();
  if (name === 'phone') openPhone();
  if (name === 'server') $('address').value = localStorage.getItem(SERVER) || '';
  const first = name && $(name).querySelector(name === 'lists' && host.lists().length ? '#watch' : 'button:not([hidden]), input');
  const field = name && $(name).querySelector('input');
  if (field || first) (field || first).focus();
}

function drawLists() {
  const all = host.lists();
  $('watch').hidden = !all.length;
  $('all').replaceChildren(...all.map((l, i) => {
    const row = document.createElement('div'), name = document.createElement('span'), button = document.createElement('button');
    row.className = 'row';
    name.textContent = l.name + (l.off ? ' (spenta)' : '');
    button.textContent = 'Togli';
    button.setAttribute('aria-label', 'Togli ' + l.name);
    button.onclick = () => {
      // Due pressioni: un tasto sfiorato non deve cancellare una lista.
      if (button.dataset.sure) { const ok = host.save(host.lists().filter((x, n) => n !== i)); show('lists', ok ? 'Lista tolta.' : NOT_SAVED); } else { button.dataset.sure = '1'; button.textContent = 'Premi ancora per togliere'; }
    };
    button.onblur = () => { delete button.dataset.sure; button.textContent = 'Togli'; };
    row.append(name, button);
    return row;
  }));
  if (!all.length) $('all').textContent = 'Ancora nessuna. Palinsestra non contiene canali: serve una tua lista legale.';
  drawRemote();
}

/** Chi può già gestire le liste da fuori, e a quale indirizzo. */
async function drawRemote() {
  const devices = host.devices();
  $('remote').hidden = !devices.length;
  if (!devices.length) return;
  const names = 'Collegati: ' + devices.map((d) => d.name).join(', ') + '.';
  $('remote-text').textContent = names;
  try {
    const urls = await host.urls();
    if (urls.length) $('remote-text').textContent = names + ' Indirizzo: ' + urls.join('  o  ');
  } catch (e) { /* bastano i nomi */ }
}

$('unpair').onclick = () => {
  if (!$('unpair').dataset.sure) { $('unpair').dataset.sure = '1'; $('unpair').textContent = 'Premi ancora per scollegarli'; return; }
  host.unpairAll().then(() => show('lists', 'Nessun dispositivo collegato.'), () => say('Non riuscito: riprova.'));
};
$('unpair').onblur = () => { delete $('unpair').dataset.sure; $('unpair').textContent = 'Scollega tutti'; };

host.onchange = ({ lists, devices }) => {
  if (page === 'phone' && devices.length > paired) show('lists', 'Collegato: ora puoi gestire le liste da lì. Compariranno qui.');
  // Chi sta scrivendo sulla TV non va interrotto.
  else if (page === 'lists') { show('lists', lists ? 'Liste aggiornate dal telefono o dal computer.' : ''); }
};

function watch() {
  localStorage.setItem(MODE, 'local');
  location.href = 'tv.html';
}

let paired = 0;
async function openPhone() {
  $('phone-url').textContent = '…';
  $('phone-code').textContent = '';
  paired = host.devices().length;
  try {
    const { urls, code } = await host.pair();
    if (page !== 'phone') { host.stopPairing().catch(() => {}); return; }
    $('phone-url').textContent = urls.join('  o  ');
    $('phone-code').textContent = code.slice(0, 3) + ' ' + code.slice(3);
  } catch (e) { if (page === 'phone') show('lists', e.status ? e.message : 'Il servizio interno dell\'app non parte.'); }
}

$('add').onsubmit = async (e) => {
  e.preventDefault();
  const address = $('address-list').value.trim(), username = $('username').value.trim(), password = $('password').value.trim();
  const list = username || password ? { type: 'xtream', server: address, username, password } : { type: 'm3u', url: address };
  const mine = ++connecting;
  say('Controllo la lista…');
  try {
    const answer = await host.ask('POST', 'check', list);
    if (mine !== connecting) return;
    if (!host.save(host.lists().concat([answer.list]))) { say(NOT_SAVED); return; }
    $('add').reset();
    show('lists', 'Aggiunta: ' + answer.count + ' canali.');
  } catch (error) { if (mine === connecting) say(error.status ? error.message : 'Il servizio interno dell\'app non parte.'); }
};

async function connect(server, pause) {
  show(null, 'Collegamento a ' + server + (pause ? '… Premi OK per cambiare.' : '…'));
  const mine = connecting;
  try {
    await Promise.all([check(server), new Promise((done) => setTimeout(done, pause))]);
  } catch (e) {
    if (mine === connecting) show('server', 'Nessun server Palinsestra risponde a ' + server + '. È acceso? La TV è nella stessa rete?');
    return;
  }
  if (mine !== connecting) return;
  localStorage.setItem(SERVER, server);
  localStorage.setItem(MODE, 'server');
  location.href = server + '/tv';
}

$('server').onsubmit = (e) => {
  e.preventDefault();
  const server = normalize($('address').value);
  if (server) connect(server, 0); else say('Scrivi un indirizzo, per esempio 192.168.1.10');
};
$('watch').onclick = watch;
for (const b of document.querySelectorAll('[data-go]')) b.onclick = () => show(b.dataset.go);

document.addEventListener('keydown', (e) => {
  if (e.keyCode === 461) {
    e.preventDefault();
    if (page === 'phone' || page === 'add') show('lists');
    else if (page === 'server') show('choose');
    else if (page === 'lists' && !host.lists().length) show('choose');
    else if (page === 'lists') watch();
    else if (window.PalmSystem && PalmSystem.platformBack) PalmSystem.platformBack();
    else window.close();
  } else if (!page && e.keyCode === 13) {
    e.preventDefault();
    show('choose');
  } else if (page && e.keyCode >= 37 && e.keyCode <= 40) {
    // Frecce: campo o pulsante precedente e successivo.
    const inField = document.activeElement.tagName === 'INPUT';
    if (inField && (e.keyCode === 37 || e.keyCode === 39)) return;
    e.preventDefault();
    const all = [...$(page).querySelectorAll('input, button')].filter((x) => x.offsetParent);
    const next = all.indexOf(document.activeElement) + (e.keyCode === 38 || e.keyCode === 37 ? -1 : 1);
    if (all[next]) { all[next].focus(); all[next].scrollIntoView({ block: 'nearest' }); }
  }
});

host.ready.then(() => {
  if (host.devices().length) host.follow();
  const mode = localStorage.getItem(MODE), saved = localStorage.getItem(SERVER);
  if (location.hash === '#lists') { history.replaceState(null, '', 'index.html'); show('lists'); }
  else if (mode === 'local' && host.lists().length) location.replace('tv.html');
  else if (saved && mode !== 'local') connect(saved, 2500);
  else show('choose');
});
