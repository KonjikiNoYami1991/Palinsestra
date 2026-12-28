// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Ponte tra le pagine dell'app e il servizio interno (tv/webos/service).
'use strict';
(() => {
  const SERVICE = 'luna://org.palinsestra.tv.service/start', LISTS = 'palinsestra-lists', DEVICES = 'palinsestra-devices', VPN = 'palinsestra-vpn';
  // Cronologia delle versioni (service/history.js): solo in IndexedDB, perché
  // in localStorage occuperebbe il posto delle liste.
  let past = [];
  let bridge = null, address = null, launching = null;
  // Ultima modifica ricevuta dal servizio (vedi `rev` in service/server.js).
  let rev = 0, following = false, pairing = false, managing = 0;

  const load = (key) => { try { const v = JSON.parse(localStorage.getItem(key)); return Array.isArray(v) ? v : []; } catch (e) { return []; } };
  const keep = (key, value) => { localStorage.setItem(key, JSON.stringify(value)); backup(); };

  // localStorage arriva sul disco con qualche secondo di ritardo: se intanto
  // la TV si spegne, la modifica si perde. Una copia va subito in IndexedDB e
  // all'avvio vale la più recente.
  const AT = 'palinsestra-saved';
  const database = new Promise((done) => {
    try {
      const open = indexedDB.open('palinsestra', 1);
      open.onupgradeneeded = () => open.result.createObjectStore('copy');
      open.onsuccess = () => done(open.result);
      open.onerror = () => done(null);
    } catch (e) { done(null); }
  });
  function backup() {
    const at = Date.now(), copy = { at, [LISTS]: localStorage.getItem(LISTS), [DEVICES]: localStorage.getItem(DEVICES), [VPN]: localStorage.getItem(VPN) };
    localStorage.setItem(AT, String(at));
    return database.then((db) => new Promise((done) => {
      if (!db) { done(); return; }
      const t = db.transaction('copy', 'readwrite');
      t.objectStore('copy').put(copy, 'last');
      t.objectStore('copy').put(past, 'history');
      t.oncomplete = t.onerror = t.onabort = () => done();
    })).catch(() => {});
  }
  const ready = database.then((db) => new Promise((done) => {
    if (!db) { done(); return; }
    const copies = db.transaction('copy').objectStore('copy'), old = copies.get('history'), get = copies.get('last');
    old.onsuccess = () => { if (Array.isArray(old.result)) past = old.result; };
    get.onerror = () => done();
    get.onsuccess = () => {
      const copy = get.result;
      if (copy && copy.at > Number(localStorage.getItem(AT) || 0)) {
        for (const key of [LISTS, DEVICES, VPN]) if (copy[key]) localStorage.setItem(key, copy[key]);
        localStorage.setItem(AT, String(copy.at));
      } else if (!copy && localStorage.getItem(LISTS)) backup();
      done();
    };
  })).catch(() => {});
  const newId = () => [...crypto.getRandomValues(new Uint8Array(8))].map((b) => b.toString(16).padStart(2, '0')).join('');

  function lists() {
    const all = load(LISTS);
    // Le liste salvate dalle prime versioni non avevano un identificativo.
    if (all.some((l) => !l.id)) { for (const l of all) if (!l.id) l.id = newId(); keep(LISTS, all); }
    return all;
  }

  const push = (load) => call('POST', 'lists', { rev, lists: lists(), devices: loadDevices(), vpn: loadVpn(), history: past, load });
  const loadDevices = () => load(DEVICES);
  const loadVpn = () => { try { return JSON.parse(localStorage.getItem(VPN)); } catch (e) { return null; } };
  const hasVpn = () => ((loadVpn() || {}).profiles || []).length > 0;

  /** Tiene aperta la richiesta: finché c'è, webOS non chiude il servizio. */
  function launch() {
    if (!launching) launching = ready.then(open).then(() => push(false)).then(() => { launching = null; }, (e) => { launching = null; address = null; throw e; });
    return launching;
  }

  function open() {
    return new Promise((done, failed) => {
      if (!window.PalmServiceBridge) { failed(new Error('no webOS')); return; }
      if (bridge) { try { bridge.cancel(); } catch (e) { /* già chiusa */ } }
      bridge = new PalmServiceBridge();
      const timer = setTimeout(() => failed(new Error('timeout')), 10000);
      bridge.onservicecallback = (text) => {
        let answer = {};
        try { answer = JSON.parse(text); } catch (e) { /* sotto */ }
        clearTimeout(timer);
        if (!answer.returnValue || !answer.port) { failed(new Error(answer.errorText || 'service')); return; }
        address = { base: 'http://127.0.0.1:' + answer.port + '/', logos: 'http://127.0.0.1:' + answer.logos + '/', token: answer.token };
        rev = 0;
        done();
      };
      bridge.call(SERVICE, '{"subscribe":true}');
    });
  }

  async function call(method, path, data) {
    const r = await fetch(address.base + path, { method, headers: { Authorization: 'Bearer ' + address.token }, body: data ? JSON.stringify(data) : undefined });
    const answer = await r.json();
    if (!r.ok) { const e = new Error(answer.message); e.status = r.status; throw e; }
    return answer;
  }

  /** Fa [send]; se il servizio si è chiuso lo riavvia e ripete. */
  async function trying(send) {
    if (!address) await launch();
    try { return await send(); } catch (e) {
      if (e.status && e.status !== 401) throw e;
      address = null;
      await launch();
      return send();
    }
  }
  const ask = (method, path, data) => trying(() => call(method, path, data));

  /**
   * Segue le modifiche fatte da telefoni e computer: le salva qui e, con la
   * richiesta dopo, lo conferma al servizio. Solo se c'è
   * qualcuno collegato, o una VPN: la può scegliere anche il telecomando.
   */
  async function follow() {
    if (following) return;
    following = true;
    // Anche tolto l'ultimo dispositivo c'è da confermarlo al servizio.
    let unconfirmed = false;
    while (pairing || managing || unconfirmed || loadDevices().length || hasVpn()) {
      try {
        // Con l'app nascosta webOS può chiudere il servizio: non va riaperto.
        if (document.hidden) { await new Promise((done) => setTimeout(done, 1000)); continue; }
        const r = await ask('GET', 'remote?rev=' + rev);
        unconfirmed = r.rev !== rev;
        if (!unconfirmed) continue;
        const before = JSON.stringify(lists()), vpn = localStorage.getItem(VPN);
        past = r.history || past;
        keep(LISTS, r.lists);
        keep(DEVICES, r.devices);
        keep(VPN, r.vpn);
        await backup();
        rev = r.rev;
        if (api.onchange) api.onchange({ lists: JSON.stringify(r.lists) !== before, devices: r.devices, vpn: JSON.stringify(r.vpn) !== vpn });
      } catch (e) { await new Promise((done) => setTimeout(done, 3000)); }
    }
    following = false;
  }

  const api = window.palinsestraHost = {
    get base() { return address ? address.base : ''; },
    get token() { return address ? address.token : null; },
    /** Indirizzo di un logo: li scarica il servizio (service/logos.js). */
    logo: (path) => (address ? address.logos + path + '&token=' + address.token : ''),
    /** Pronta la memoria: prima le liste potrebbero non essere le ultime. */
    ready,
    start: () => ready.then(() => { follow(); return trying(() => push(true)); }),
    ask,
    lists,
    devices: loadDevices,
    follow,
    /**
     * Le operazioni di «Gestisci»: `state` si legge, le altre hanno `data`.
     * Il servizio risponde quando la modifica è salvata qui, quindi la si segue.
     */
    manage: async (action, data) => {
      managing++;
      follow();
      try { return await ask(data ? 'POST' : 'GET', 'manage/' + action, data && Object.assign({ op: newId() }, data)); } finally { managing--; }
    },
    /** Mostra un codice per collegare un dispositivo: `{ urls, code }`. */
    pair: async () => { const r = await ask('POST', 'pair'); pairing = true; follow(); return r; },
    stopPairing: () => { pairing = false; return ask('DELETE', 'pair'); },
    /** Indirizzi da aprire sul telefono, se c'è un dispositivo collegato. */
    urls: async () => (await ask('GET', 'remote?rev=-1')).urls,
    /** Per passare a un server Palinsestra. */
    settings: () => { location.href = 'index.html#choose'; },
    onchange: null,
  };
})();
