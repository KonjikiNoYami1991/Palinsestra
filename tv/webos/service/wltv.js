// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// WorldLiveTV on the TV: starts the component (sidecar/wltv_resolver, with the Python that
// tv/webos/python.js puts in the ipk) and asks it where a `plugin://plugin.video.wltvhelper/…`
// channel is right now, and which lists there are. The add-on is not here: the component downloads
// it from its authors the first time. Same texts as packages/library_core/lib/src/wltv.dart.
'use strict';
const { T } = require('./lang');
const crypto = require('crypto');
const fs = require('fs');
const http = require('http');
const path = require('path');
const { spawn } = require('child_process');
const { UserError } = require('./http');

const PYTHON = process.env.PALINSESTRA_WLTV_PYTHON || path.join(__dirname, 'python', 'bin', 'python3.12');
const DATA = process.env.PALINSESTRA_WLTV_DATA || path.join(__dirname, 'worldlive');
const KNOWN = path.join(DATA, 'protection.json');
// How long for the component to start, for one answer and for the add-on to arrive.
const READY = 30000, ANSWER = 40000, ARRIVE = 60000, UPDATE = 180000;
// A site that does not answer holds up the channels after it: beyond this, whoever arrives restarts
// the component.
const STUCK = 8000;

const available = () => fs.existsSync(PYTHON);
/**
 * The guides for a WorldLiveTV list, which declares none (same ones as `wltvGuides` in
 * packages/library_core): the one the add-on itself uses, 5 downloads an hour at most, and
 * Rytec's for Italy, on three servers, for its gaps.
 */
const GUIDES = [
  ['http://epg-guide.com/wltv.xz'],
  ['http://www.xmltvepg.nl/rytecIT_Basic.xz', 'http://rytecepg.wanwizard.eu/rytecIT_Basic.xz', 'http://epg.vuplus-community.net/rytecIT_Basic.xz'],
];
const isWltv = (url) => /^plugin:\/\/plugin\.video\.wltvhelper\b/i.test(url);
/** Broadcaster of a link: `rai` in `…/play/rai/Rai 1`, or `…/?play/rai/Rai 1`. */
const broadcaster = (url) => { const m = /[/?]play\/([^/|]+)\//i.exec(url); return m ? m[1].toLowerCase() : ''; };

function describe(code) {
  switch (code) {
    case 'invalid_url': return T('WorldLiveTV link not recognised', 'Link WorldLiveTV non riconosciuto');
    case 'other_addon': return T('In Kodi this channel opens with another add-on: Palinsestra cannot open it', 'Questo canale in Kodi si apre con un altro componente: Palinsestra non può aprirlo');
    case 'not_found': return T('The WorldLiveTV channel is not available right now', 'Il canale WorldLiveTV non è disponibile in questo momento');
    case 'wrong_country': return T('This channel broadcasts only to its own country, and you appear to be elsewhere (it also happens with a VPN on)', 'Questo canale trasmette solo verso il suo Paese, e da qui risulti altrove (succede anche con una VPN accesa)');
    case 'timeout': return T('The channel\'s website did not answer in time', 'Il sito del canale non ha risposto in tempo');
    case 'not_installed': return T('Still downloading the WorldLiveTV component: it takes a minute, only the first time', 'Sto ancora scaricando il componente WorldLiveTV: ci vuole un minuto, solo la prima volta');
    case 'update_failed': return T('The WorldLiveTV component was not downloaded: check the Internet connection', 'Il componente WorldLiveTV non si è scaricato: controlla la connessione a Internet');
    case 'broadcaster_error': case 'crash': return T('The channel\'s website gave an answer the WorldLiveTV component does not understand', 'Il sito del canale ha dato una risposta che il componente WorldLiveTV non capisce');
    default: return T('The WorldLiveTV component does not answer', 'Il componente WorldLiveTV non risponde');
  }
}

function problem(code, status) { return Object.assign(new UserError(describe(code)), { code, status: status || 0 }); }

/** `1.2.14, hotfix 121419`, as in WltvAddonStatus (packages/library_core). */
const release = (r) => (r ? r.version + (r.hotfix ? ', hotfix ' + r.hotfix : '') : null);

/** Choices as they are kept: `{ list: [groups] }`, without groups the whole list. */
function cleanPicks(raw) {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return null;
  const out = {}, name = (v) => typeof v === 'string' && v !== '' && v.length <= 100 && !/[:,]/.test(v) && v !== '__proto__';
  for (const list of Object.keys(raw).filter(name).slice(0, 100)) out[list] = (Array.isArray(raw[list]) ? raw[list] : []).filter(name).slice(0, 200);
  return Object.keys(out).length ? out : null;
}

class Wltv {
  /** `learnt()` is called when the broadcasters without a licence become known. */
  constructor(learnt) {
    this.learnt = learnt || (() => {});
    this.child = null;
    this.starting = null;
    this.pending = 0;        // requests under way, and since when it has been on the first one
    this.since = 0;
    this.updating = 0;       // add-on updates under way: the component must not be restarted
    this.closed = false;
    this.version = 0;        // grows when something more is known about the protected channels
    this.seen = new Map();   // link → whether it turned out to be protected
    this.free = new Set();   // broadcasters that never use a licence
    this.freeAt = 0;
    this.recall();
  }

  /** What earlier openings found out: webOS closes the service every time the app is left. */
  recall() {
    try {
      const old = JSON.parse(fs.readFileSync(KNOWN, 'utf8'));
      this.seen = new Map(Object.entries(old.links || {}).filter(([, v]) => typeof v === 'boolean'));
      this.free = new Set(Array.isArray(old.free) ? old.free : []);
    } catch (e) { /* never written, or unreadable: it is learned again */ }
  }

  known() {
    this.version++;
    while (this.seen.size > 5000) this.seen.delete(this.seen.keys().next().value);
    try {
      fs.mkdirSync(DATA, { recursive: true });
      fs.writeFileSync(KNOWN + '.tmp', JSON.stringify({ links: Object.fromEntries(this.seen), free: [...this.free] }));
      fs.renameSync(KNOWN + '.tmp', KNOWN);
    } catch (e) { /* full disk: it stays in memory */ }
  }

  get available() { return available(); }

  close() { this.closed = true; this.stop(); }

  stop() {
    const child = this.child;
    this.child = this.starting = null;
    this.since = Date.now();
    if (child) child.kill();
  }

  /** Where the component listens; it starts it if it is not running. */
  start() {
    if (this.closed || !available()) return Promise.reject(problem('unavailable'));
    if (!this.starting) {
      const token = crypto.randomBytes(24).toString('hex');
      const mine = this.starting = new Promise((done, failed) => {
        try { fs.mkdirSync(DATA, { recursive: true }); } catch (e) { /* the component will say so */ }
        // In one process: a second Python for every channel would cost a TV time and memory.
        const child = this.child = spawn(PYTHON, ['-I', '-m', 'wltv_resolver', 'serve', '--until-eof'], {
          stdio: ['pipe', 'pipe', 'ignore'], cwd: DATA,
          env: Object.assign({}, process.env, { HOME: DATA, TMPDIR: DATA, PALINSESTRA_DATA_DIR: DATA, PALINSESTRA_CACHE_DIR: DATA, PALINSESTRA_WLTV_INPROCESS: '1', PALINSESTRA_WLTV_TOKEN: token }),
        });
        const gone = () => { clearTimeout(timer); if (this.child === child) { this.child = this.starting = null; } failed(problem('unavailable')); };
        const timer = setTimeout(() => { child.kill('SIGKILL'); gone(); }, READY);
        // Its input stays open: if the service closes, even badly, it closes too.
        child.stdin.on('error', () => {});
        child.on('error', gone);
        child.on('exit', gone);
        let text = '';
        child.stdout.setEncoding('utf8');
        child.stdout.on('data', (c) => {
          if (text === null) return;
          text += c;
          const line = text.split('\n').slice(0, -1).find((l) => l.startsWith('{"event"'));
          if (!line) return;
          text = null;
          clearTimeout(timer);
          try { done({ port: JSON.parse(line).port, token }); } catch (e) { gone(); }
        });
      });
      mine.catch(() => {});
    }
    return this.starting;
  }

  /** One request to the component: its answer, or an error with text for the viewer. */
  async get(where, method) {
    const { port, token } = await this.start(), mine = this.child;
    return new Promise((done, failed) => {
      // The connection drops before the system says that the component has ended: without this, a
      // channel opened in between would still be asked of the one that is gone.
      const dropped = () => { if (this.child === mine) this.stop(); failed(problem('unavailable')); };
      const req = http.request({ host: '127.0.0.1', port, path: where, method: method || 'GET', headers: { Authorization: 'Bearer ' + token }, agent: false }, (res) => {
        const parts = [];
        res.on('data', (c) => parts.push(c));
        res.on('aborted', () => end(dropped));
        res.on('end', () => end(() => {
          let data = null;
          try { data = JSON.parse(Buffer.concat(parts).toString('utf8')); } catch (e) { /* below */ }
          if (res.statusCode === 200 && data) done(data);
          else failed(problem(data && data.error, res.statusCode));
        }));
      });
      let late = false;
      const end = (work) => { clearTimeout(timer); if (!late) work(); };
      const timer = setTimeout(() => { late = true; failed(problem('timeout')); req.destroy(); }, method ? UPDATE : ANSWER);
      req.on('error', () => { if (!late) end(dropped); });
      req.end();
    });
  }

  /** A request that makes the add-on work: one at a time, and it waits for the add-on to be there. */
  async work(where) {
    if (this.pending && !this.updating && Date.now() - this.since > STUCK) this.stop();
    for (const until = Date.now() + ARRIVE; ;) {
      await this.start();
      const mine = this.child;
      if (!this.pending++) this.since = Date.now();
      try { return await this.get(where); } catch (e) {
        // A request that hangs inside the component cannot be interrupted: it is started again.
        if (e.code === 'timeout' && this.child === mine) this.stop();
        if (e.code !== 'not_installed' || Date.now() > until) throw e;
      } finally { this.pending--; this.since = Date.now(); }
      await new Promise((done) => setTimeout(done, 700));
    }
  }

  /**
   * Version and updates of the add-on. `what`: `update`, `rollback` or nothing, to read only.
   * `from` is the version the viewer had in front of them: a request repeated because its answer
   * was lost does not go back twice.
   */
  async addon(what, from) {
    const read = async () => {
      const s = await this.get('/v1/addon');
      return { installed: release(s.installed), previous: release(s.previous), skipped: release(s.skipped), checked: s.checked_at ? Math.round(s.checked_at * 1000) : null, error: s.error || null, updating: !!s.updating };
    };
    if (what !== 'update' && what !== 'rollback') return read();
    this.updating++;
    try {
      if (what === 'rollback' && from && (await read()).installed !== from) return await read();
      await this.get('/v1/' + what, 'POST');
    } finally { this.updating--; }
    // The add-on may know other broadcasters now.
    this.freeAt = 0;
    this.learn();
    return read();
  }

  /** Where a channel is now: `{ url, headers, manifest, drm }`. `via` as in vpn.js. */
  async resolve(url, via) {
    const found = await this.work('/v1/resolve?url=' + encodeURIComponent(url) + '&proxy=' + (via ? '127.0.0.1:' + via.port : ''));
    if (!found.url) throw problem('not_found');
    if (this.seen.get(url) !== !!found.drm) { this.seen.set(url, !!found.drm); this.known(); }
    this.learn();
    return found;
  }

  /** Which broadcasters never use a licence: it reads the add-on's code, without opening channels. */
  learn() {
    if (Date.now() - this.freeAt < 12 * 3600000) return;
    this.freeAt = Date.now();
    this.get('/v1/unprotected').then((r) => { this.free = new Set(r.broadcasters || []); this.known(); this.learnt(); }, () => { this.freeAt = 0; });
  }

  /** DRM mark of a channel: `yes`, `maybe` (found out by opening it) or nothing. */
  mark(url) {
    if (this.seen.has(url)) return this.seen.get(url) ? 'yes' : undefined;
    return this.free.has(broadcaster(url)) ? undefined : 'maybe';
  }

  /** The lists offered today: `[{ id, name, groups: [{ id, name }] }]`. */
  async lists() { return (await this.work('/v1/lists')).lists || []; }

  /** Address of the list with the chosen ones: the add-on composes it. */
  async listUrl(picks) {
    return (await this.work('/v1/lists/url?' + Object.keys(picks).map((l) => 'pick=' + encodeURIComponent(l + ':' + picks[l].join(','))).join('&'))).url;
  }
}

module.exports = { GUIDES, Wltv, isWltv, available, cleanPicks };
