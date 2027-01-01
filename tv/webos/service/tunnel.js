// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// The page of a Palinsestra server, from this TV's own address. Browsers let a page use the
// official DRM module only if it comes from `https` or from the device itself: a server at home is
// neither. Here everything is passed as it is to one server only, the one chosen in the app: who may
// see what is still decided by it, with its token.
'use strict';
const http = require('http');
const https = require('https');
const { T } = require('./lang');

// Always the same port: the page's memory (the link with the server) depends on the address.
const PORT = 8756, IDLE = 30 * 60000;
// They concern one stretch of the road, not the whole of it.
const HOP = ['connection', 'keep-alive', 'proxy-connection', 'te', 'trailer', 'transfer-encoding', 'upgrade'];

class Tunnel {
  /** `ended()` is called when nobody has used it for a while. */
  constructor(ended, port) {
    this.ended = ended || (() => {});
    this.port = port === undefined ? PORT : port;
    this.http = null;
    this.to = null;
    this.open = 0;
    this.agents = { 'http:': new http.Agent({ keepAlive: true }), 'https:': new https.Agent({ keepAlive: true }) };
  }

  /** From now on it leads to `server`; it gives the address to open here. */
  async lead(server) {
    const to = new URL(server);
    if (to.protocol !== 'http:' && to.protocol !== 'https:') throw new Error('address');
    this.to = { protocol: to.protocol, hostname: to.hostname.replace(/^\[|\]$/g, ''), host: to.host, port: to.port, path: to.pathname.replace(/\/+$/, '') };
    if (!this.http) {
      const mine = http.createServer((req, res) => this.pass(req, res));
      await new Promise((done, failed) => { mine.once('error', failed); mine.listen(this.port, '127.0.0.1', done); });
      this.http = mine;
    }
    this.rest();
    return 'http://127.0.0.1:' + this.http.address().port;
  }

  rest() {
    clearTimeout(this.timer);
    this.timer = setTimeout(() => { if (this.open) this.rest(); else { this.close(); this.ended(); } }, IDLE);
  }

  close() {
    clearTimeout(this.timer);
    if (this.http) this.http.close();
    this.http = null;
    for (const a of Object.values(this.agents)) a.destroy();
  }

  pass(req, res) {
    // A site that pretends to be "127.0.0.1" has another name here.
    if (!this.http || req.headers.host !== '127.0.0.1:' + this.http.address().port || req.url[0] !== '/') { res.statusCode = 421; res.end(); return; }
    this.rest();
    const to = this.to, headers = Object.assign({}, req.headers, { host: to.host });
    for (const h of HOP) delete headers[h];
    // Whoever checks where a request starts from must recognise itself.
    if (headers.origin) headers.origin = to.protocol + '//' + to.host;
    delete headers.referer;
    if (req.headers['transfer-encoding']) headers['transfer-encoding'] = req.headers['transfer-encoding'];
    this.open++;
    const up = (to.protocol === 'https:' ? https : http).request({ hostname: to.hostname, port: to.port || undefined, method: req.method, path: to.path + req.url, headers, agent: this.agents[to.protocol] });
    res.on('close', () => { this.open--; up.destroy(); });
    up.on('response', (from) => {
      const back = Object.assign({}, from.headers);
      for (const h of HOP) delete back[h];
      res.writeHead(from.statusCode, back);
      from.on('aborted', () => res.destroy());
      from.on('error', () => res.destroy());
      from.pipe(res);
    });
    up.on('error', () => {
      if (res.headersSent) { res.destroy(); return; }
      res.statusCode = 502;
      res.setHeader('Content-Type', 'application/json; charset=utf-8');
      res.end(JSON.stringify({ message: T('The Palinsestra server does not answer', 'Il server Palinsestra non risponde') }));
    });
    req.pipe(up);
  }
}

module.exports = { Tunnel };
