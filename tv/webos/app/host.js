// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Ponte tra le pagine dell'app e il servizio interno (tv/webos/service).
'use strict';
(() => {
  const SERVICE = 'luna://org.palinsestra.tv.service/start', LISTS = 'palinsestra-lists';
  let bridge = null, address = null;

  /** Tiene aperta la richiesta: finché c'è, webOS non chiude il servizio. */
  function launch() {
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
        address = { base: 'http://127.0.0.1:' + answer.port + '/', token: answer.token };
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

  /** Come [call], ma se il servizio si è chiuso lo riavvia. */
  async function ask(method, path, data) {
    if (!address) await launch();
    try { return await call(method, path, data); } catch (e) {
      if (e.status && e.status !== 401) throw e;
      address = null;
      await launch();
      return call(method, path, data);
    }
  }

  const lists = () => { try { return JSON.parse(localStorage.getItem(LISTS)) || []; } catch (e) { return []; } };

  window.palinsestraHost = {
    get base() { return address ? address.base : ''; },
    get token() { return address ? address.token : null; },
    start: () => ask('POST', 'lists', { lists: lists() }),
    ask,
    lists,
    save: (all) => localStorage.setItem(LISTS, JSON.stringify(all)),
    settings: () => { location.href = 'index.html#lists'; },
  };
})();
