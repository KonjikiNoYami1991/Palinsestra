// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Managing the lists from a phone or a computer on the home network. The page (tv/remote/) is the
// same as the Android app's, and so are the rules:
// app/lib/src/remote_lists.dart. The port is open only while the TV is showing the code or if at
// least one device is already linked.
'use strict';
const { T, inLanguageOf } = require('./lang');
const crypto = require('crypto');
const fs = require('fs');
const http = require('http');
const os = require('os');
const path = require('path');
const { UserError } = require('./http');

// Reads and edits of the playlists, the same for whoever manages from outside and for the TV's
// "Manage" entry (`/manage/…` in server.js).
const LOOKS = ['groups', 'channels', 'settings', 'guideSources', 'guideCheck', 'history', 'compare', 'export', 'worldlive', 'addon', 'import'], CHANGES = ['add', 'choose', 'edit', 'move', 'remove', 'refresh', 'show', 'place', 'sort', 'vpn', 'number', 'rules', 'guides', 'restore', 'keep', 'worldliveSet', 'favorite', 'saver'];
// Operations that have another name in server.js.
const METHODS = { vpn: 'changeVpn', keep: 'keepVersion', saver: 'changeSaver' };
// Parental control (parental.js).
const PIN = ['unlock', 'lock', 'parental'];
const PORT = 8755, MAX_DEVICES = 20, MAX_WRONG = 5;

const hash = (s) => crypto.createHash('sha256').update(String(s)).digest('hex');
const sameText = (a, b) => crypto.timingSafeEqual(Buffer.from(hash(a)), Buffer.from(hash(b)));

/** In the ipk the page is next to the service, in the repository in tv/remote/. */
function pageFile(name) {
  const near = path.join(__dirname, 'page', name);
  return fs.readFileSync(fs.existsSync(near) ? near : path.join(__dirname, '..', '..', 'remote', name));
}

/**
 * The page with style and code inside: a single request. The TV's Wi-Fi now
 * and then leaves a connection silent, and with three files it is enough for it
 * to happen to one. The hashes tell the browser that only this code is run.
 */
let whole = null;
function page() {
  if (!whole) {
    // The browser computes the hashes with "\n" line breaks only.
    const read = (name) => pageFile(name).toString().replace(/\r\n/g, '\n'), css = read('remote.css'), js = read('several.js') + read('remote.js');
    const sum = (text) => '\'sha256-' + crypto.createHash('sha256').update(text).digest('base64') + '\'';
    whole = {
      html: read('index.html').replace('<link rel="stylesheet" href="remote.css">', () => '<style>' + css + '</style>').replace('<script src="remote.js"></script>', () => '<script>' + js + '</script>'),
      policy: 'default-src \'none\'; script-src ' + sum(js) + '; style-src ' + sum(css) + '; connect-src \'self\'; form-action \'none\'; base-uri \'none\'; frame-ancestors \'none\'',
    };
  }
  return whole;
}

/** Only private networks, or the TV's own: never answer the Internet. */
function atHome(address) {
  const p = String(address).replace(/^::ffff:/, '').split('.').map(Number);
  if (p.length !== 4) return false;
  if (own().some((a) => a.split('.').slice(0, 3).join('.') === p.slice(0, 3).join('.'))) return true;
  return p[0] === 10 || p[0] === 127 || (p[0] === 172 && p[1] >= 16 && p[1] < 32) || (p[0] === 192 && p[1] === 168)
    || (p[0] === 169 && p[1] === 254) || (p[0] === 100 && p[1] >= 64 && p[1] < 128);
}

/** Addresses of the TV on the home network. */
function own() {
  const found = [], cards = os.networkInterfaces();
  for (const name of Object.keys(cards)) for (const a of cards[name]) if (!a.internal && (a.family === 'IPv4' || a.family === 4) && !a.address.startsWith('169.254.')) found.push(a.address);
  return found;
}

function deviceName(agent) {
  for (const [part, name] of [['iPhone', 'iPhone'], ['iPad', 'iPad'], ['Android', 'Android'], ['Windows', T('Windows PC', 'PC Windows')], ['Macintosh', 'Mac'], ['Linux', T('Linux PC', 'PC Linux')]]) if (String(agent).includes(part)) return name;
  return 'Browser';
}

/** Keeps only what is needed of a device list saved by the TV. */
function cleanDevices(raw) {
  return (Array.isArray(raw) ? raw : []).filter((d) => d && typeof d.hash === 'string' && /^[0-9a-f]{64}$/.test(d.hash))
    .slice(-MAX_DEVICES).map((d) => ({ hash: d.hash, name: String(d.name || 'Browser').slice(0, 40), app: d.app === true || undefined }));
}

class Remote {
  /**
   * `library` answers `state()`, `groups(data)`, `channels(data)`, `settings(data)` and `export(data)`, and
   * carries out `add`, `edit`, `move`, `remove`, `refresh`, `show`, `place`, `sort`, `number`, `rules`,
   * `guides`, `restore` and those in `METHODS`. `changed()` is called, and awaited, when
   * the devices change.
   */
  constructor(library, changed) {
    this.library = library;
    this.changed = changed;
    this.devices = [];
    this.code = null;
    this.wrong = 0;
    this.http = null;
    this.opening = null;
    this.busy = false;
    this.leaving = 0; // responses to finish before closing the port
    this.done = new Map(); // recent requests: `op` → outcome
  }

  /** Opens or closes the port as needed. */
  update() {
    if (this.code || this.devices.length || this.leaving) return this.listen();
    this.close();
    return Promise.resolve();
  }

  listen() {
    if (!this.opening) {
      const server = http.createServer((req, res) => this.handle(req, res));
      const listen = (port) => new Promise((done, failed) => {
        server.once('error', failed);
        server.listen(port, '0.0.0.0', () => { server.removeListener('error', failed); done(); });
      });
      // A connection that works is kept: opening another may go wrong.
      server.keepAliveTimeout = 30000;
      // The browser keeps connections open: when closing the port they must be closed too, or it
      // would still talk to this one and not to the new one.
      server.sockets = new Set();
      server.on('connection', (c) => { server.sockets.add(c); c.on('close', () => server.sockets.delete(c)); });
      this.http = server;
      // The port may become free a moment later: another one would force the address to be typed
      // again, so insist first.
      const insist = (left) => listen(PORT).catch((e) => (left && this.http === server ? new Promise((done) => setTimeout(done, 300)).then(() => insist(left - 1)) : Promise.reject(e)));
      this.opening = insist(10).catch((e) => { if (this.http !== server) throw e; return listen(0); })
        .then(() => { if (this.http !== server) server.close(); });
      this.opening.catch(() => { if (this.http === server) this.close(); });
    }
    return this.opening;
  }

  close() {
    if (this.http) {
      this.http.close();
      for (const c of this.http.sockets) c.destroy();
    }
    this.http = this.opening = null;
  }

  async startPairing() {
    this.code = String(crypto.randomBytes(6).readUIntBE(0, 6) % 1000000).padStart(6, '0');
    this.wrong = 0;
    await this.update();
    if (!this.urls().length) { this.stopPairing(); throw new UserError(T('The TV is not connected to the home network', 'La TV non è collegata alla rete di casa')); }
  }

  stopPairing() {
    this.code = null;
    this.update().catch(() => {});
  }

  urls() {
    const address = this.http && this.http.address();
    if (!address) return [];
    return own().map((a) => 'http://' + a + ':' + address.port);
  }

  handle(req, res) { return inLanguageOf(req, () => this.serve(req, res)); }

  async serve(req, res) {
    res.setHeader('X-Content-Type-Options', 'nosniff');
    res.setHeader('Referrer-Policy', 'no-referrer');
    if (!atHome(req.socket.remoteAddress)) { req.destroy(); return; }
    try {
      if (req.method === 'GET' && req.url === '/') {
        const { html, policy } = page();
        res.setHeader('Content-Security-Policy', policy);
        res.setHeader('Content-Type', 'text/html; charset=utf-8');
        res.setHeader('Cache-Control', 'no-cache');
        res.end(html);
        return;
      }
      // To be found by the app on the network: it only says what is here, and with the beginning of
      // the fingerprints whoever is already linked recognises us.
      if (req.method === 'GET' && req.url === '/hello') { reply(res, 200, { app: 'palinsestra', device: T('LG TV', 'TV LG'), pairing: !!this.code, keys: this.devices.map((d) => d.hash.slice(0, 16)) }); return; }
      if (req.method === 'POST' && req.url === '/login') { await this.login(req, res); return; }
      const device = this.deviceOf(req);
      if (!device) { reply(res, 401, { message: T('Device not linked: the code shown by the TV is needed', 'Dispositivo non collegato: serve il codice mostrato dalla TV') }); return; }
      await this.route(req, res, device);
    } catch (e) {
      if (res.headersSent) res.destroy();
      else reply(res, e.data ? e.status : e instanceof UserError ? 400 : 500, Object.assign({ message: e instanceof UserError ? e.message : T('Internal error', 'Errore interno') }, e.data));
    }
  }

  deviceOf(req) {
    const given = hash((req.headers.authorization || '').replace(/^bearer /i, ''));
    return this.devices.find((d) => crypto.timingSafeEqual(Buffer.from(d.hash), Buffer.from(given)));
  }

  async login(req, res) {
    const { code, name, app } = await body(req);
    if (!this.code) throw new UserError(T('The TV is not showing any code: open “Manage from your phone or computer”', 'La TV non sta mostrando nessun codice: apri «Gestisci dal telefono o dal computer»'));
    // Six digits are only enough if one cannot keep trying forever.
    if (this.wrong >= MAX_WRONG) throw new UserError(T('Too many wrong codes: on the TV leave that screen and enter it again', 'Troppi codici sbagliati: sulla TV esci da quella schermata e rientra'));
    if (!sameText(code, this.code)) { this.wrong++; throw new UserError(T('Wrong code: it is the one shown by the TV', 'Codice sbagliato: è quello mostrato dalla TV')); }
    this.code = null; // valid only once
    const token = crypto.randomBytes(32).toString('hex');
    await this.setDevices(this.devices.concat({ hash: hash(token), name: (typeof name === 'string' && name.trim().slice(0, 40)) || deviceName(req.headers['user-agent']), app: app === true || undefined }).slice(-MAX_DEVICES));
    reply(res, 200, { token });
  }

  async setDevices(devices) {
    const before = this.devices;
    this.devices = devices;
    try { await this.changed(); } catch (e) {
      // Whoever was removed stays out in any case; whoever is not saved does not get in.
      this.devices = devices.filter((d) => before.includes(d));
      throw e;
    }
  }

  async route(req, res, device) {
    const action = req.url.startsWith('/api/') ? req.url.slice(5) : '';
    if (req.method === 'GET' && action === 'state') { reply(res, 200, this.library.state(device.hash)); return; }
    if (req.method === 'POST' && PIN.includes(action)) { await this.parental(action, req, res, device); return; }
    const look = LOOKS.includes(action) || action === 'pull';
    if (req.method !== 'POST' || !(look || CHANGES.includes(action) || ['leave', 'put', 'order'].includes(action))) { reply(res, 404, { message: T('Not found', 'Non trovato') }); return; }
    const data = await body(req, 4000000);
    // Sync also carries addresses and passwords: never to a browser.
    if (action === 'pull' || action === 'put' || action === 'order') {
      if (!device.app) throw new UserError(T('Only a linked Palinsestra app can synchronise', 'Solo un\'app Palinsestra collegata può sincronizzare'));
    }
    else if (action !== 'leave') this.library.gate(action, device.hash);
    // A list exported with the passwords inside: as above.
    if (action === 'export') Object.assign(data, { credentials: data.credentials === true && !!device.app, full: !!device.app });
    if (look) { reply(res, 200, await this.library[action](data)); return; }
    if (action === 'leave') {
      this.leaving++;
      res.on('close', () => { this.leaving--; this.update().catch(() => {}); });
      await this.setDevices(this.devices.filter((d) => d !== device));
      reply(res, 200, {});
      return;
    }
    await this.run(action, data, device.name);
    reply(res, 200, this.library.state(device.hash));
  }

  /** PIN and blocks: each device unlocks only itself. `parental` without data to change only reads. */
  async parental(action, req, res, device) {
    const data = await body(req, 4000000), who = device.hash;
    delete data.op; // it says which request this is, not what to change
    if (action === 'unlock') reply(res, 200, await this.library.unlock(who, data));
    else if (action === 'lock') { this.library.parental.lock(who); reply(res, 200, {}); } else reply(res, 200, await this.library.parentalRules(who, Object.keys(data).length ? data : undefined));
  }

  /** Makes an edit, one at a time: from outside (`by` is the device) or from the remote
  control. */
  async run(action, data, by) {
    // If the TV's network jams the page sends the same request again, with the same `op`: it must
    // not be carried out twice.
    let work = data.op && this.done.get(String(data.op));
    if (!work) {
      if (this.busy) throw new UserError(T('Still making the previous change', 'Sto ancora facendo la modifica di prima'));
      this.busy = true;
      this.library.author = by || T('LG TV', 'TV LG');
      work = this.library[METHODS[action] || action](data);
      const free = () => { this.busy = false; };
      work.then(free, free);
      if (data.op) this.done.set(String(data.op), work);
      if (this.done.size > 20) this.done.delete(this.done.keys().next().value);
    }
    await work;
  }
}

function reply(res, status, data) {
  res.statusCode = status;
  res.setHeader('Content-Type', 'application/json; charset=utf-8');
  res.setHeader('Cache-Control', 'no-store');
  res.end(JSON.stringify(data));
}

/** JSON body of a request: always an object. */
function body(req, max) {
  return new Promise((done, failed) => {
    const parts = [];
    let size = 0;
    req.on('data', (c) => { size += c.length; if (size > (max || 200000)) { req.destroy(); failed(new UserError(T('Too much data', 'Troppi dati'))); } else parts.push(c); });
    req.on('end', () => {
      let data = null;
      try { data = JSON.parse(Buffer.concat(parts).toString('utf8')); } catch (e) { /* below */ }
      if (data && typeof data === 'object') done(data); else failed(new UserError(T('Invalid data', 'Dati non validi')));
    });
    req.on('error', failed);
  });
}

module.exports = { Remote, LOOKS, CHANGES, cleanDevices, reply, body, sameText };
