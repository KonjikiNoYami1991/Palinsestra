// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Bridge between the app's pages and the internal service (tv/webos/service).
'use strict';
// Every text in English and Italian: the page follows the browser's language.
window.T = (en, it) => (/^it\b/i.test(navigator.language || '') ? it : en);
// The fixed texts of the page, which is written in Italian.
if (T(true, false)) {
  const texts = {
    'Da dove prendo i canali?': 'Where do the channels come from?',
    'Dalle mie liste (link M3U, JSON o XML, o Xtream Codes)': 'From my lists (M3U, JSON or XML link, or Xtream Codes)',
    'Da un server Palinsestra che ho in casa': 'From a Palinsestra server I have at home',
    'Server Palinsestra': 'Palinsestra server', 'Indirizzo': 'Address',
    'È quello che apri sul computer per la pagina del server. La porta 8750 si può omettere.': 'It is the one you open on the computer for the server\'s page. Port 8750 can be left out.',
    'Collega': 'Link', 'Indietro': 'Back',
  };
  const inEnglish = (t) => { const k = t.replace(/\s+/g, ' ').trim(); return texts[k] ? t.replace(/\S[^]*\S|\S/, () => texts[k]) : t; };
  document.documentElement.lang = 'en';
  const walk = (n) => {
    if (n.nodeType === 3) { const t = inEnglish(n.data); if (t !== n.data) n.data = t; return; }
    if (n.nodeName === 'SCRIPT' || n.nodeName === 'STYLE') return;
    if (n.getAttribute) for (const a of ['aria-label', 'placeholder', 'title', 'alt']) if (n.hasAttribute(a)) n.setAttribute(a, inEnglish(n.getAttribute(a)));
    for (const c of [...n.childNodes]) walk(c);
  };
  walk(document.documentElement);
}
(() => {
  const SERVICE = 'luna://org.palinsestra.tv.service/start', LISTS = 'palinsestra-lists', DEVICES = 'palinsestra-devices', VPN = 'palinsestra-vpn', SAVER = 'palinsestra-saver', PARENTAL = 'palinsestra-parental', PERSONAL = 'palinsestra-personal';
  // Films watched and "My list" (service/personal.js): only in IndexedDB, they change every few
  // seconds during a film.
  let viewing = null;
  // Version history (service/history.js): only in IndexedDB, because in localStorage it would take
  // the room of the lists.
  let past = [];
  let bridge = null, address = null, launching = null;
  // Last edit received from the service (see `rev` in service/server.js).
  let rev = 0, following = false, pairing = false, managing = 0;

  const load = (key) => { try { const v = JSON.parse(localStorage.getItem(key)); return Array.isArray(v) ? v : []; } catch (e) { return []; } };
  const keep = (key, value) => { localStorage.setItem(key, JSON.stringify(value)); backup(); };

  // localStorage reaches the disk a few seconds late: if the TV is switched off in the meantime,
  // the edit is lost. A copy goes to IndexedDB right away and at start the most recent applies.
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
    const at = Date.now(), copy = { at, [LISTS]: localStorage.getItem(LISTS), [DEVICES]: localStorage.getItem(DEVICES), [VPN]: localStorage.getItem(VPN), [SAVER]: localStorage.getItem(SAVER), [PARENTAL]: localStorage.getItem(PARENTAL), [PERSONAL]: localStorage.getItem(PERSONAL) };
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
    const copies = db.transaction('copy').objectStore('copy'), old = copies.get('history'), watched = copies.get('viewing'), get = copies.get('last');
    old.onsuccess = () => { if (Array.isArray(old.result)) past = old.result; };
    watched.onsuccess = () => { viewing = watched.result || null; };
    get.onerror = () => done();
    get.onsuccess = () => {
      const copy = get.result;
      if (copy && copy.at > Number(localStorage.getItem(AT) || 0)) {
        for (const key of [LISTS, DEVICES, VPN, SAVER, PARENTAL, PERSONAL]) if (copy[key]) localStorage.setItem(key, copy[key]);
        localStorage.setItem(AT, String(copy.at));
      } else if (!copy && localStorage.getItem(LISTS)) backup();
      done();
    };
  })).catch(() => {});
  /** Films watched: on their own, so that the rest is not written again every time. */
  const keepViewing = (value) => {
    viewing = value;
    return database.then((db) => new Promise((done) => {
      if (!db) { done(); return; }
      const t = db.transaction('copy', 'readwrite');
      t.objectStore('copy').put(value, 'viewing');
      t.oncomplete = t.onerror = t.onabort = () => done();
    })).catch(() => {});
  };
  const newId = () => [...crypto.getRandomValues(new Uint8Array(8))].map((b) => b.toString(16).padStart(2, '0')).join('');

  function lists() {
    const all = load(LISTS);
    // The lists saved by the first versions had no identifier.
    if (all.some((l) => !l.id)) { for (const l of all) if (!l.id) l.id = newId(); keep(LISTS, all); }
    return all;
  }

  // The page was just opened: what takes the PIN is locked again (service/parental.js).
  let fresh = true;
  const push = (load) => call('POST', 'lists', { rev, lists: lists(), devices: loadDevices(), vpn: loadVpn(), saver: loadSaver(), parental: loadParental(), history: past, personal: { sync: loadSync(), viewing }, load, fresh }).then((r) => { fresh = false; return r; });
  const loadSync = () => { try { return JSON.parse(localStorage.getItem(PERSONAL)); } catch (e) { return null; } };
  const loadDevices = () => load(DEVICES);
  const loadVpn = () => { try { return JSON.parse(localStorage.getItem(VPN)); } catch (e) { return null; } };
  const loadParental = () => { try { return JSON.parse(localStorage.getItem(PARENTAL)); } catch (e) { return null; } };
  /** The blocks, without the count of the wrong PINs. */
  const blocks = () => JSON.stringify(Object.assign({}, loadParental(), { attempts: undefined }));
  /** Data saving: highest quality, 0 = the lightest, `null` = off. */
  const loadSaver = () => { try { return JSON.parse(localStorage.getItem(SAVER)); } catch (e) { return null; } };
  const hasVpn = () => ((loadVpn() || {}).profiles || []).length > 0;

  /** Keeps the request open: as long as it is there, webOS does not close the service. */
  function launch() {
    if (!launching) launching = ready.then(open).then(() => push(false)).then(() => { launching = null; }, (e) => { launching = null; address = null; throw e; });
    return launching;
  }

  function open() {
    return new Promise((done, failed) => {
      if (!window.PalmServiceBridge) { failed(new Error('no webOS')); return; }
      if (bridge) { try { bridge.cancel(); } catch (e) { /* already closed */ } }
      bridge = new PalmServiceBridge();
      const timer = setTimeout(() => failed(new Error('timeout')), 10000);
      bridge.onservicecallback = (text) => {
        let answer = {};
        try { answer = JSON.parse(text); } catch (e) { /* below */ }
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
    if (!r.ok) throw Object.assign(new Error(answer.message), { status: r.status, locked: r.status === 423, data: answer });
    return answer;
  }

  /** Does [send]; if the service has closed it restarts it and repeats. */
  async function trying(send) {
    if (!address) await launch();
    try { return await send(); } catch (e) {
      if (e.status && e.status !== 401) throw e;
      address = null;
      await launch();
      return send();
    }
  }
  const ask = async (method, path, data) => {
    // These answer once saved here.
    const saves = /^(v1\/)?parental/.test(path) && method !== 'GET';
    if (saves) { managing++; follow(); }
    try { return await trying(() => call(method, path, data)); } finally { if (saves) managing--; }
  };

  /** As `ask`; what the viewer has changed (`keep`) is saved here before going on. */
  async function asked(method, path, data) {
    const answer = await ask(method, path, data);
    if (answer && answer.keep) {
      if (path === 'viewing') await keepViewing(answer.keep); else { keep(PERSONAL, answer.keep); await backup(); }
      delete answer.keep;
    }
    return answer;
  }

  /**
   * Follows the edits made from phones and computers: it saves them here and,
   * with the next request, confirms this to the service. Only if there is
   * someone linked, a VPN or parental control: the remote control can choose it too.
   */
  async function follow() {
    if (following) return;
    following = true;
    // Even with the last device removed the service still needs the confirmation.
    let unconfirmed = false;
    while (pairing || managing || unconfirmed || loadDevices().length || hasVpn() || loadParental()) {
      try {
        // With the app hidden webOS may close the service: it must not be reopened.
        if (document.hidden) { await new Promise((done) => setTimeout(done, 1000)); continue; }
        const r = await ask('GET', 'remote?rev=' + rev);
        unconfirmed = r.rev !== rev;
        if (!unconfirmed) continue;
        const before = JSON.stringify(lists()), vpn = localStorage.getItem(VPN), saver = loadSaver(), locks = blocks(), personal = (loadSync() || {}).rev;
        past = r.history || past;
        keep(LISTS, r.lists);
        keep(DEVICES, r.devices);
        keep(VPN, r.vpn);
        if (!(personal > r.sync.rev)) keep(PERSONAL, r.sync);
        keep(SAVER, r.saver);
        keep(PARENTAL, r.parental);
        await backup();
        rev = r.rev;
        if (api.onchange) api.onchange({ lists: JSON.stringify(r.lists) !== before, devices: r.devices, vpn: JSON.stringify(r.vpn) !== vpn, saver: r.saver !== saver, parental: blocks() !== locks, sync: r.sync.rev !== personal });
      } catch (e) { await new Promise((done) => setTimeout(done, 3000)); }
    }
    following = false;
  }

  const api = window.palinsestraHost = {
    get base() { return address ? address.base : ''; },
    get token() { return address ? address.token : null; },
    /** Address of a logo: the service downloads them (service/logos.js). */
    logo: (path) => (address ? address.logos + path + '&token=' + address.token : ''),
    /** Storage ready: before that the lists might not be the latest. */
    ready,
    start: () => ready.then(() => { follow(); return trying(() => push(true)); }),
    ask: asked,
    lists,
    devices: loadDevices,
    saver: loadSaver,
    follow,
    /**
     * The operations of "Manage": `state` is read, the others have `data`.
     * The service answers when the edit is saved here, so it is followed.
     */
    manage: async (action, data) => {
      managing++;
      follow();
      try { return await ask(data ? 'POST' : 'GET', 'manage/' + action, data && Object.assign({ op: newId() }, data)); } finally { managing--; }
    },
    /** Shows a code to link a device: `{ urls, code }`. */
    pair: async () => { const r = await ask('POST', 'pair'); pairing = true; follow(); return r; },
    stopPairing: () => { pairing = false; return ask('DELETE', 'pair'); },
    /** Addresses to open on the phone, if a device is linked. */
    urls: async () => (await ask('GET', 'remote?rev=-1')).urls,
    /**
     * Address on this TV that leads to `server`, whose page can then use the DRM module (see
     * service/tunnel.js). `null` if it is not possible: the server's own is opened.
     */
    tunnel: (server) => new Promise((done) => {
      if (!window.PalmServiceBridge) { done(null); return; }
      const way = new PalmServiceBridge();
      setTimeout(() => done(null), 5000);
      way.onservicecallback = (text) => {
        let answer = {};
        try { answer = JSON.parse(text); } catch (e) { /* below */ }
        done(/^http:\/\/127\.0\.0\.1:\d+$/.test(answer.address) ? answer.address : null);
      };
      way.call('luna://org.palinsestra.tv.service/tunnel', JSON.stringify({ server }));
    }),
    /** To switch to a Palinsestra server. */
    settings: () => { location.href = 'index.html#choose'; },
    onchange: null,
  };
})();
