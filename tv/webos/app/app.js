// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// First page of the app: it chooses where the channels come from. From one's own lists (tv.html,
// with the internal service; they are managed from there, see manage.js) or from a Palinsestra
// server, whose `/tv` page is opened, so it is updated together with the server.
'use strict';
const SERVER = 'palinsestra-server', MODE = 'palinsestra-mode';
const host = window.palinsestraHost;
const $ = (id) => document.getElementById(id);
const pages = ['choose', 'server'];
let page = null, connecting = 0;

const say = (text) => { $('message').textContent = text || ''; };

/** "192.168.1.10" becomes "http://192.168.1.10:8750"; `null` if it is no good. */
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

/** Last address typed: if nobody answers it stays there to be corrected. */
let typed = '';

function show(name, message) {
  connecting++;
  page = name;
  for (const p of pages) $(p).hidden = p !== name;
  say(message);
  if (name === 'server') $('address').value = typed || localStorage.getItem(SERVER) || '';
  const first = name && ($(name).querySelector('input') || $(name).querySelector('button'));
  if (first) first.focus();
}

/** The channels of the lists entered here; without lists it starts from "Manage". */
function mine() {
  localStorage.setItem(MODE, 'local');
  location.href = host.lists().length ? 'tv.html' : 'tv.html#manage';
}

/** `pause`: at switch-on, with the address of last time; then it keeps trying by itself. */
async function connect(server, pause) {
  show(null, T('Connecting to ', 'Collegamento a ') + server + (pause ? T('… Press OK to change.', '… Premi OK per cambiare.') : '…'));
  const mine = connecting;
  try {
    await Promise.all([check(server), new Promise((done) => setTimeout(done, pause))]);
  } catch (e) {
    if (mine !== connecting) return;
    show('server', T('No Palinsestra server answers at ', 'Nessun server Palinsestra risponde a ') + server + T('. Is it on? Is the TV on the same network?', '. È acceso? La TV è nella stessa rete?') + (pause ? T(' I keep trying.', ' Continuo a provare.') : ''));
    if (pause) wait(server);
    return;
  }
  if (mine !== connecting) return;
  localStorage.setItem(SERVER, server);
  localStorage.setItem(MODE, 'server');
  // The server's page passes on by itself, with its memory: older ones stay where they are.
  const near = /^https:/i.test(server) ? null : await host.tunnel(server);
  if (mine !== connecting) return;
  location.href = server + '/tv' + (near ? '?near=' + encodeURIComponent(near) : '');
}

/** Perhaps the network or the server was not ready yet: tried again until someone touches the address. */
function wait(server) {
  const mine = connecting, still = () => mine === connecting && $('address').value === server;
  setTimeout(() => {
    if (still()) check(server).then(() => { if (still()) connect(server, 0); }, () => { if (still()) wait(server); });
  }, 5000);
}

$('server').onsubmit = (e) => {
  e.preventDefault();
  typed = $('address').value.trim();
  const server = normalize(typed);
  if (server) connect(server, 0); else say(T('Type an address, for example 192.168.1.10', 'Scrivi un indirizzo, per esempio 192.168.1.10'));
};
$('mine').onclick = mine;
for (const b of document.querySelectorAll('[data-go]')) b.onclick = () => show(b.dataset.go);

document.addEventListener('keydown', (e) => {
  if (e.keyCode === 461) {
    e.preventDefault();
    if (page === 'server') show('choose');
    else if (window.PalmSystem && PalmSystem.platformBack) PalmSystem.platformBack();
    else window.close();
  } else if (!page && e.keyCode === 13) {
    e.preventDefault();
    show('choose');
  } else if (page && e.keyCode >= 37 && e.keyCode <= 40) {
    // Arrows: previous and next field or button.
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
  if (location.hash === '#choose') { history.replaceState(null, '', 'index.html'); show('choose'); }
  else if (mode === 'local' && host.lists().length) location.replace('tv.html');
  else if (saved && mode !== 'local') connect(saved, 2500);
  else show('choose');
});
