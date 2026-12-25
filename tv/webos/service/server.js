// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Fa sulla TV la piccola parte del server Palinsestra che serve a guardare:
// carica liste e guide e risponde alle stesse richieste di tv/ui/tv.js.
'use strict';
const crypto = require('crypto');
const http = require('http');
const os = require('os');
const { open, read, UserError } = require('./http');
const { M3uReader } = require('./m3u');
const xtream = require('./xtream');
const { GuideReader, nowNext } = require('./guide');
const { phoneHtml, phoneCss, phoneJs } = require('./phone');

const REFRESH = 12 * 3600000, RETRY = 60000;
const PHONE_PORT = 8755;

async function loadLink(url) {
  const reader = new M3uReader();
  await read(url, {}, (c) => reader.write(c));
  const list = reader.end();
  if (!list.valid) throw new UserError('Questo link non è una playlist M3U');
  return list;
}

/** Canali di una lista: `{ type: 'm3u', url }` o `{ type: 'xtream', server, username, password }`. */
async function loadList(list) {
  if (list.type === 'xtream') {
    const l = xtream.login(list.server, list.username, list.password);
    if (!l) throw new UserError('Indirizzo del server non valido');
    if (!l.username || !l.password) throw new UserError('Servono utente e password');
    return xtream.load(l);
  }
  const l = xtream.fromLink(list.url || '');
  if (l) {
    // Alcuni fornitori hanno solo il link: se l'API non va, si usa quello.
    try { return await xtream.load(l); } catch (e) { return loadLink(list.url); }
  }
  return loadLink((list.url || '').trim());
}

/** Tiene solo i campi noti, così dal telefono non entra altro. */
function cleanList(raw) {
  const s = (k, max) => (typeof (raw || {})[k] === 'string' ? raw[k].trim().slice(0, max || 2000) : '');
  const type = s('type') === 'xtream' ? 'xtream' : 'm3u';
  const out = { type, name: s('name', 60) || (type === 'xtream' ? 'Xtream Codes' : 'Playlist') };
  if (type === 'xtream') Object.assign(out, { server: s('server'), username: s('username', 200), password: s('password', 200) });
  else {
    out.url = s('url');
    if (!/^https?:\/\//i.test(out.url)) throw new UserError('Il link deve cominciare con http:// o https://');
  }
  if (s('guide')) {
    out.guide = s('guide');
    if (!/^https?:\/\//i.test(out.guide)) throw new UserError('Il link della guida deve cominciare con http:// o https://');
  }
  return out;
}

const sameText = (a, b) => {
  const h = (s) => crypto.createHash('sha256').update(String(s)).digest();
  return crypto.timingSafeEqual(h(a), h(b));
};

class LocalServer {
  constructor() {
    this.token = crypto.randomBytes(24).toString('hex');
    this.lists = null;
    this.byId = new Map();
    this.answer = null;
    this.programmes = new Map();
    this.loading = null;
    this.generation = 0;
    this.phone = null;
    this.starting = null;
  }

  /** Solo da questa TV; ogni avvio ha un token nuovo. */
  listen() {
    if (!this.starting) {
      this.starting = new Promise((done, failed) => {
        this.http = http.createServer((req, res) => this.handle(req, res));
        this.http.on('error', failed);
        this.http.listen(0, '127.0.0.1', () => done({ port: this.http.address().port, token: this.token }));
      });
    }
    return this.starting;
  }

  close() {
    this.generation++;
    this.closePhone();
    if (this.http) this.http.close();
  }

  // ---------------------------------------------------------------- liste

  setLists(lists) {
    const text = JSON.stringify(lists);
    if (text === this.lists && (this.loading || Date.now() - this.loadedAt < (this.failed ? RETRY : REFRESH))) return;
    // Un aggiornamento periodico lascia a schermo i canali di prima.
    if (text !== this.lists) { this.answer = null; this.byId = new Map(); this.programmes = new Map(); }
    this.lists = text;
    const mine = ++this.generation;
    this.loadedAt = Date.now();
    this.loading = this.load(lists, mine).catch(() => {}).then(() => { if (mine === this.generation) this.loading = null; });
  }

  async load(lists, mine) {
    const byId = new Map(), channels = [], errors = [], guides = [], seen = new Map();
    let skipped = 0;
    // Una alla volta: due listoni insieme sono troppi per la memoria di una TV.
    for (const list of lists) {
      let data;
      try { data = await loadList(list); } catch (e) {
        errors.push('«' + list.name + '»: ' + (e instanceof UserError ? e.message : 'lista non leggibile') + '.');
        continue;
      }
      if (mine !== this.generation) return;
      skipped += data.skipped;
      for (const g of (list.guide ? [list.guide] : data.guides)) if (!guides.includes(g)) guides.push(g);
      for (const e of data.entries) {
        const key = list.name + '\n' + e.group + '\n' + e.name;
        const n = seen.get(key) || 0;
        seen.set(key, n + 1);
        // Stabile tra un aggiornamento e l'altro: la TV ricorda l'ultimo canale.
        const id = crypto.createHash('sha1').update(key + '\n' + n).digest('hex').slice(0, 16);
        byId.set(id, e);
        channels.push({ id, name: e.name, number: e.number, group: e.group ? [e.group] : [], logo: e.logo, kind: e.kind });
      }
    }
    // Se un aggiornamento fallisce del tutto, meglio i canali di prima.
    if (errors.length) this.failed = true;
    if (!channels.length && errors.length && this.answer && this.byId.size) return;
    this.failed = errors.length > 0;
    this.byId = byId;
    this.answer = JSON.stringify({ channels, numbered: channels.some((c) => c.number !== null), skipped, errors });
    await this.loadGuides(guides, mine);
  }

  async loadGuides(urls, mine) {
    const wanted = new Set();
    for (const e of this.byId.values()) if (e.tvgId) wanted.add(e.tvgId.toLowerCase());
    if (!wanted.size) return;
    const all = new Map();
    for (const url of urls) {
      const reader = new GuideReader(wanted, Date.now());
      try { await read(url, {}, (c) => { if (mine !== this.generation) throw new Error('superata'); reader.write(c); }); } catch (e) { /* tiene ciò che ha letto */ }
      if (mine !== this.generation) return;
      // La prima guida che ha un canale vince, come nell'app.
      for (const [id, list] of reader.end()) if (!all.has(id)) all.set(id, list);
      this.programmes = new Map(all);
    }
  }

  // ------------------------------------------------------------- richieste

  async handle(req, res) {
    // La pagina dell'app è un file sulla TV: per lei questo è un altro sito.
    // Ciò che protegge è il token, non l'origine.
    res.setHeader('Access-Control-Allow-Origin', '*');
    res.setHeader('Access-Control-Allow-Headers', 'authorization, content-type, range');
    if (req.method === 'OPTIONS') { res.statusCode = 204; res.end(); return; }
    try {
      const u = new URL(req.url, 'http://tv');
      const given = (req.headers.authorization || '').replace(/^bearer /i, '') || u.searchParams.get('token') || '';
      if (!sameText(given, this.token)) { reply(res, 401, { message: 'Token non valido' }); return; }
      await this.route(req, res, u);
    } catch (e) {
      if (res.headersSent) res.destroy();
      else reply(res, e instanceof UserError ? 502 : 500, { message: e instanceof UserError ? e.message : 'Errore interno' });
    }
  }

  async route(req, res, u) {
    const id = u.searchParams.get('id');
    const entry = () => { const e = this.byId.get(id); if (!e) throw new UserError('Canale non trovato'); return e; };
    switch (req.method + ' ' + u.pathname) {
      case 'POST /lists': this.setLists((await body(req)).lists.map(cleanList)); reply(res, 200, {}); return;
      case 'POST /check': {
        const list = cleanList(await body(req));
        const data = await loadList(list);
        if (!data.entries.length) throw new UserError('Nella lista non c\'è nessun canale che la TV possa aprire');
        reply(res, 200, { list, count: data.entries.length });
        return;
      }
      case 'POST /phone': reply(res, 200, await this.openPhone()); return;
      case 'GET /phone': reply(res, 200, { lists: this.phone ? this.phone.inbox.splice(0) : [] }); return;
      case 'DELETE /phone': this.closePhone(); reply(res, 200, {}); return;
      case 'GET /tv/channels':
        if (!this.answer) { reply(res, 503, { message: 'Le liste si stanno caricando' }); return; }
        res.setHeader('Content-Type', 'application/json');
        res.end(this.answer);
        return;
      case 'GET /tv/now': {
        const out = {}, now = Date.now();
        for (const one of (u.searchParams.get('ids') || '').split(',').slice(0, 50)) {
          const e = this.byId.get(one);
          if (e) out[one] = nowNext(this.programmes.get(e.tvgId.toLowerCase()), e.shift, now);
        }
        reply(res, 200, out);
        return;
      }
      case 'GET /tv/source': {
        // Appena riavviato, le liste arrivano tra poco.
        for (let i = 0; i < 150 && !this.answer && this.loading; i++) await new Promise((done) => setTimeout(done, 100));
        const e = entry();
        if (!e.kind) e.kind = await probe(e);
        const relay = 'relay?id=' + id + '&token=' + this.token;
        // Il lettore della TV non sa mandare intestazioni proprie: allora passa da qui.
        reply(res, 200, { kind: e.kind, url: e.headers ? 'http://127.0.0.1:' + this.http.address().port + '/' + relay : e.url, relay });
        return;
      }
      case 'GET /relay': await this.relay(req, res, entry(), id, u.searchParams.get('u')); return;
      default: reply(res, 404, { message: 'Non trovato' });
    }
  }

  /** Inoltra un flusso con le sue intestazioni; le playlist HLS si riscrivono. */
  async relay(req, res, entry, id, part) {
    const headers = Object.assign({}, entry.headers);
    if (req.headers.range && (part || entry.kind === 'file')) headers.Range = req.headers.range;
    const up = await open(part || entry.url, { headers });
    res.on('close', () => up.destroy());
    const type = up.headers['content-type'] || (entry.kind === 'ts' ? 'video/mp2t' : 'application/octet-stream');
    const first = await firstChunk(up);
    if (/mpegurl/i.test(type) || first.toString('latin1', 0, 12).replace(/^\xef\xbb\xbf/, '').startsWith('#EXTM3U')) {
      const parts = [];
      let size = 0;
      await new Promise((done, failed) => {
        up.on('data', (c) => { size += c.length; if (size > 8 * 1024 * 1024) { up.destroy(); failed(new UserError('Playlist troppo grande')); } else parts.push(c); });
        up.on('end', done);
        up.on('error', failed);
        up.on('aborted', () => failed(new UserError('Flusso interrotto')));
        up.resume();
      });
      const link = (uri) => {
        let full;
        try { full = new URL(uri, up.finalUrl); } catch (e) { return uri; }
        return /^https?:$/.test(full.protocol) ? 'relay?id=' + id + '&token=' + this.token + '&u=' + encodeURIComponent(full.href) : uri;
      };
      const text = Buffer.concat(parts).toString('utf8').split(/\r?\n/).map((l) => {
        const t = l.trim();
        if (!t) return l;
        return t[0] === '#' ? l.replace(/URI="([^"]+)"/g, (all, uri) => 'URI="' + link(uri) + '"') : link(t);
      }).join('\n');
      res.setHeader('Content-Type', 'application/vnd.apple.mpegurl');
      res.setHeader('Cache-Control', 'no-store');
      res.end(text);
      return;
    }
    res.statusCode = up.statusCode;
    res.setHeader('Content-Type', type);
    for (const h of ['content-length', 'content-range', 'accept-ranges']) if (up.headers[h]) res.setHeader(h, up.headers[h]);
    up.on('error', () => res.destroy());
    up.on('aborted', () => res.destroy());
    up.pipe(res);
  }

  // -------------------------------------------------------------- telefono

  /** Pagina per scrivere la lista dal telefono: aperta solo mentre la TV la mostra. */
  async openPhone() {
    if (!this.phone) {
      const phone = { code: String(crypto.randomBytes(4).readUInt32BE(0) % 10000).padStart(4, '0'), inbox: [], wrong: 0, busy: false };
      phone.http = http.createServer((req, res) => this.handlePhone(phone, req, res));
      const listen = (port) => new Promise((done, failed) => {
        phone.http.once('error', failed);
        phone.http.listen(port, '0.0.0.0', () => { phone.http.removeListener('error', failed); done(); });
      });
      await listen(PHONE_PORT).catch(() => listen(0));
      this.phone = phone;
    }
    const port = this.phone.http.address().port;
    const found = [];
    const cards = os.networkInterfaces();
    for (const name of Object.keys(cards)) for (const a of cards[name]) if (!a.internal && (a.family === 'IPv4' || a.family === 4) && !a.address.startsWith('169.254.')) found.push('http://' + a.address + ':' + port);
    if (!found.length) { this.closePhone(); throw new UserError('La TV non è collegata alla rete di casa'); }
    return { urls: found, code: this.phone.code };
  }

  closePhone() {
    if (this.phone) this.phone.http.close();
    this.phone = null;
  }

  async handlePhone(phone, req, res) {
    res.setHeader('Content-Security-Policy', 'default-src \'none\'; script-src \'self\'; style-src \'self\'; connect-src \'self\'; form-action \'none\'; base-uri \'none\'; frame-ancestors \'none\'');
    res.setHeader('X-Content-Type-Options', 'nosniff');
    const page = { '/': ['text/html', phoneHtml], '/phone.css': ['text/css', phoneCss], '/phone.js': ['text/javascript', phoneJs] }[req.url];
    if (req.method === 'GET' && page) { res.setHeader('Content-Type', page[0] + '; charset=utf-8'); res.end(page[1]); return; }
    if (req.method !== 'POST' || req.url !== '/add') { reply(res, 404, { message: 'Non trovato' }); return; }
    try {
      const data = await body(req);
      // Quattro cifre bastano solo se non si può provare a oltranza.
      if (phone.wrong >= 5) throw new UserError('Troppi codici sbagliati: sulla TV esci da questa schermata e rientra');
      if (!sameText(data.code, phone.code)) { phone.wrong++; throw new UserError('Codice sbagliato: è quello mostrato dalla TV'); }
      if (phone.busy) throw new UserError('Sto ancora controllando la lista di prima');
      phone.busy = true;
      try {
        const list = cleanList(data);
        const loaded = await loadList(list);
        if (!loaded.entries.length) throw new UserError('Nella lista non c\'è nessun canale che la TV possa aprire');
        phone.inbox.push(list);
        reply(res, 200, { count: loaded.entries.length });
      } finally { phone.busy = false; }
    } catch (e) { reply(res, 400, { message: e instanceof UserError ? e.message : 'Dati non validi' }); }
  }
}

function reply(res, status, data) {
  res.statusCode = status;
  res.setHeader('Content-Type', 'application/json; charset=utf-8');
  res.setHeader('Cache-Control', 'no-store');
  res.end(JSON.stringify(data));
}

function body(req) {
  return new Promise((done, failed) => {
    const parts = [];
    let size = 0;
    req.on('data', (c) => { size += c.length; if (size > 200000) { req.destroy(); failed(new UserError('Troppi dati')); } else parts.push(c); });
    req.on('end', () => { try { done(JSON.parse(Buffer.concat(parts).toString('utf8'))); } catch (e) { failed(new UserError('Dati non validi')); } });
    req.on('error', failed);
  });
}

/** Primo pezzo di una risposta, rimesso al suo posto: chi legge dopo lo ritrova. */
function firstChunk(up) {
  return new Promise((done, failed) => {
    const stop = (text) => { clearTimeout(timer); up.destroy(); failed(new UserError(text)); };
    const timer = setTimeout(() => stop('Il canale non manda niente'), 15000);
    const look = () => {
      const c = up.read();
      if (!c) return;
      clearTimeout(timer);
      up.removeListener('readable', look);
      up.removeListener('end', end);
      up.unshift(c);
      done(c);
    };
    const end = () => stop('Il canale non manda niente');
    up.on('readable', look);
    up.once('end', end);
    up.once('error', () => stop('Canale non raggiungibile'));
  });
}

/** Formato di un canale che l'indirizzo non dice: si guarda come comincia. */
async function probe(entry) {
  const up = await open(entry.url, { headers: entry.headers || {} });
  const type = (up.headers['content-type'] || '').toLowerCase();
  const first = await firstChunk(up);
  up.destroy();
  if (type.includes('mpegurl') || first.toString('latin1', 0, 12).includes('#EXTM3U')) return 'hls';
  if (type.includes('html') || type.includes('dash+xml')) throw new UserError('Il sito non manda un canale che la TV possa aprire');
  if (up.headers['content-length']) return 'file';
  return first[0] === 0x47 || type.includes('mp2t') ? 'ts' : 'other';
}

module.exports = { LocalServer, loadList, cleanList };
