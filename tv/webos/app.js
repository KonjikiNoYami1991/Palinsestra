// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// L'app per la TV è solo una porta: chiede l'indirizzo del server una volta e
// apre la sua pagina `/tv`. Così si aggiorna insieme al server, senza
// reinstallare nulla sulla TV.
'use strict';
const KEY = 'palinsestra-server';
const $ = (id) => document.getElementById(id);
let timer = null;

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

function edit(message) {
  clearTimeout(timer);
  $('form').hidden = false;
  $('address').value = localStorage.getItem(KEY) || '';
  $('message').textContent = message || '';
  $('address').focus();
}

async function connect(server, pause) {
  $('form').hidden = true;
  $('message').textContent = 'Collegamento a ' + server + (pause ? '… Premi OK per cambiare indirizzo.' : '…');
  try {
    await Promise.all([check(server), new Promise((done) => { timer = setTimeout(done, pause); })]);
  } catch (e) {
    if ($('form').hidden) edit('Nessun server Palinsestra risponde a ' + server + '. È acceso? La TV è nella stessa rete?');
    return;
  }
  // Nel frattempo si è chiesto di cambiare indirizzo.
  if (!$('form').hidden) return;
  localStorage.setItem(KEY, server);
  location.href = server + '/tv';
}

$('form').onsubmit = (e) => {
  e.preventDefault();
  const server = normalize($('address').value);
  if (server) connect(server, 0); else $('message').textContent = 'Scrivi un indirizzo, per esempio 192.168.1.10';
};

document.addEventListener('keydown', (e) => {
  if (e.keyCode === 461) {
    e.preventDefault();
    if (window.PalmSystem && PalmSystem.platformBack) PalmSystem.platformBack(); else window.close();
  } else if ($('form').hidden && e.keyCode === 13) {
    e.preventDefault();
    edit();
  } else if (e.keyCode === 40 && document.activeElement === $('address')) {
    $('form').querySelector('button').focus();
  } else if (e.keyCode === 38 && document.activeElement !== $('address')) {
    $('address').focus();
  }
});

const saved = localStorage.getItem(KEY);
if (saved) connect(saved, 2500); else edit();
