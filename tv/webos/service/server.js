// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Does on the TV the small part of the Palinsestra server needed for watching:
// loads lists and guides and answers the same requests from tv/ui/tv.js.
'use strict';
const { T, inLanguageOf } = require('./lang');
const crypto = require('crypto');
const http = require('http');
const zlib = require('zlib');
const { StringDecoder } = require('string_decoder');
const { open, tiedTo, read, readAll, has, UserError } = require('./http');
const hlg = require('./hlg');
const { ListReader } = require('./foreign');
const xtream = require('./xtream');
const { GuideReader, between, nowNext } = require('./guide');
const { Logos } = require('./logos');
const { Lcn, isLcn, nameKey } = require('./lcn');
const { geoBlocked, clean } = require('./marks');
const { sets, freeFirst, merged, certain } = require('./variants');
const { records, patched, channelId } = require('./sync');
const { cleanView, placed, shortest, groupsOf, baseOrder, channelsOf, numbering, hides, idsOf, everyChannel } = require('./view');
const { cleanRules, applyRules } = require('./rules');
const { History, ORDER, look } = require('./history');
const { Imports } = require('./imports');
const { Vpn, cleanVpn } = require('./vpn');
const { code, countriesOf, countryName } = require('./country');
const { coverLink, stripCredentials } = require('./links');
const { GuideCache } = require('./guide_cache');
const { LogoCollection } = require('./logo_collection');
const { GuideSources, guidesOf, guidesText } = require('./guide_sources');
const { Wltv, isWltv, cleanPicks, GUIDES: WORLD_GUIDES } = require('./wltv');
const { officialOf } = require('./official');
const youtube = require('./youtube');
const { Youtube, playerPage, playable } = youtube;
const twitch = require('./twitch');
const { kindOf } = require('./m3u');
const { Parental, LockedError, cleanParental, keyOf, KEYWORDS } = require('./parental');
const drm = require('./drm');
const { limited, cleanMax } = require('./limit');
const multicast = require('./multicast');
const { Personal } = require('./personal');
const { Films, KINDS } = require('./films');
const { canReplay, catchupUrl } = require('./catchup');
const { Remote, LOOKS, CHANGES, cleanDevices, reply, body, sameText } = require('./remote');

// How many minutes between reads of a list, if not chosen.
const EVERY = 720, RETRY = 60000, CHECK = 600000;
// After how long the guides that did not answer are asked again; then with the lists, as usual.
const GUIDES_AGAIN = [5, 10, 20, 40, 80].map((m) => m * 60000);
// Without a sign from Twitch's page for this long, it has been closed.
const AWAY = 90000;
/** Of the pages that hold a player of others. */
function playerHeaders(res, nonce, rules) {
  res.setHeader('Content-Type', 'text/html; charset=utf-8');
  res.setHeader('Cache-Control', 'no-store');
  res.setHeader('Referrer-Policy', 'strict-origin-when-cross-origin');
  res.setHeader('Content-Security-Policy', 'default-src \'none\'; base-uri \'none\'; style-src \'nonce-' + nonce + '\'; ' + rules);
}
// With data saving lists and guides update by themselves at most once a day.
const SAVING = 1440;
const SAVE_TIMEOUT = 8000, POLL = 25000, PAGE = 200;
// How long before looking for a VPN for the same channel again, and how many.
const AGAIN = 600000, MOST = 3;
// "Manage" without the PIN: what opens nothing and shows no channel.
const HARMLESS = ['refresh', 'addon', 'guideSources', 'guideCheck', 'unpair'];

async function loadLink(url, way) {
  const reader = new ListReader(url);
  await read(url, way, (c) => reader.write(c));
  const list = reader.end();
  if (!list.valid) throw new UserError(T('This link is not a list of channels', 'Questo link non è una lista di canali'));
  return list;
}

/** Minutes between reads of a list, if not chosen: the videos of a YouTube channel arrive during the day. */
const usual = (l) => (youtube.isLink(l.url || '') ? 60 : EVERY);

/**
 * Channels of a list: `{ type: 'm3u', url }` or `{ type: 'xtream', server, username, password }`. `answers` is called
 * when its site begins to answer.
 */
async function loadList(list, via, answers) {
  const way = { via, headers: list.agent ? { 'User-Agent': list.agent } : {}, hold: (x) => { if (answers && x.statusCode) answers(); } };
  if (list.type === 'xtream') {
    const l = xtream.login(list.server, list.username, list.password);
    if (!l) throw new UserError(T('Invalid server address', 'Indirizzo del server non valido'));
    if (!l.username || !l.password) throw new UserError(T('User and password are needed', 'Servono utente e password'));
    return xtream.load(l, way);
  }
  if (youtube.isLink(list.url || '')) return youtube.load(list.url.trim(), list.name, way);
  const l = xtream.fromLink(list.url || '');
  if (l) {
    // Some providers only have the link: if the API does not work, that is used.
    try { return await xtream.load(l, way); } catch (e) { return loadLink(list.url, way); }
  }
  return loadLink((list.url || '').trim(), way);
}

/** Keeps only the known fields, so nothing else gets in from outside. */
function cleanList(raw) {
  const s = (k, max) => (typeof (raw || {})[k] === 'string' ? raw[k].trim().slice(0, max || 2000) : '');
  const type = s('type') === 'xtream' ? 'xtream' : 'm3u';
  const id = /^[0-9a-f]{16}$/.test(s('id')) ? s('id') : crypto.randomBytes(8).toString('hex');
  const out = { id, type, name: s('name', 60) || (type === 'xtream' ? 'Xtream Codes' : 'Playlist') };
  if (type === 'xtream') Object.assign(out, { server: s('server'), username: s('username', 200), password: s('password', 200) });
  else {
    out.url = s('url');
    if (!/^https?:\/\//i.test(out.url)) throw new UserError(T('The link must start with http:// or https://', 'Il link deve cominciare con http:// o https://'));
  }
  if (s('guide')) {
    // Several, each with its other servers: see guidesOf.
    out.guide = s('guide', 8000);
    if (!/^https?:\/\//i.test(out.guide)) throw new UserError(T('The guide link must start with http:// or https://', 'Il link della guida deve cominciare con http:// o https://'));
  }
  // Lists and groups chosen from WorldLiveTV: its component has composed the link.
  const picks = type === 'm3u' && cleanPicks(raw && raw.picks);
  if (picks) out.picks = picks;
  if (raw && raw.off) out.off = true;
  // Minutes between one update and the next (0 = by hand only).
  if (raw && Number.isInteger(raw.every) && raw.every >= 0 && raw.every <= 129600 && raw.every !== usual(out)) out.every = raw.every;
  if (s('agent', 300)) out.agent = s('agent', 300).replace(/[^\x20-\x7e]+/g, ' ');
  const rules = cleanRules(raw && raw.rules);
  if (rules.length) out.rules = rules;
  // Last edit: it will serve to compare the list with another app's.
  if (raw && Number.isSafeInteger(raw.changed) && raw.changed > 0) out.changed = raw.changed;
  const view = cleanView(raw && raw.view);
  if (view) out.view = view;
  return out;
}

/** The channels of a list after the rules, with the duplicates gathered. */
function ruled(raw, rules) {
  for (const e of raw) delete e.variants;
  return merged(applyRules(raw, rules));
}

const noGroup = () => T('No group', 'Senza gruppo');

const MAX_GUIDES = 6, HALF_HOUR = 1800000;
/** How a chosen guide is called: the site or, if it is one of many there, the file too. */
const guideName = (g, host) => { const file = /([^/?]+\.(?:xz|gz))(?:\?.*)?$/i.exec(g[0]); return (file ? file[1] + ' · ' : '') + host(g[0]); };

/**
 * Some lists give a guide for every country in the world: downloading them all
 * would block the TV. Those of the countries with the most visible channels are
 * kept, recognised by the end of the `tvg-id`s (`Rai1.it`) and by the file name.
 */
function bestGuides(urls, groups) {
  if (urls.length <= MAX_GUIDES) return urls;
  const seen = new Map();
  for (const entries of groups) for (const e of entries) {
    const end = /\.([a-z]{2})(@.*)?$/i.exec(e.tvgId || '');
    if (end) seen.set(end[1].toLowerCase(), (seen.get(end[1].toLowerCase()) || 0) + 1);
  }
  const score = (url) => Math.max(0, ...url.toLowerCase().split('/').slice(3).join('/').split(/[^a-z]+/).map((word) => seen.get(word) || 0));
  return urls.map((u, i) => [score(u), i, u]).sort((a, b) => b[0] - a[0] || a[1] - b[1]).slice(0, MAX_GUIDES).map((x) => x[2]);
}

/** What the channels of a list depend on. */
const linkOf = (l) => JSON.stringify([l.type, l.url, l.server, l.username, l.password].concat(l.agent || []));

/**
 * The same link with a new user, password or token, written where they were: in
 * the parameters, or before the name of the site.
 */
function withLogin(link, given) {
  const u = new URL(link), names = { username: /^(username|user|usr|login)$/i, password: /^(password|pass|pwd)$/i, token: /^(token|auth|key|apikey|api_key|access_token)$/i };
  for (const k of Object.keys(names)) {
    if (!given[k]) continue;
    const param = [...u.searchParams.keys()].find((x) => names[k].test(x));
    if (param) u.searchParams.set(param, given[k]);
    else if (k === 'token') throw new UserError(T('There is no token in this link: type the whole new link', 'In questo link non c\'è un token: scrivi il link nuovo per intero'));
    else u[k] = encodeURIComponent(given[k]);
  }
  if (u.password && !u.username) throw new UserError(T('Type the user name too', 'Scrivi anche il nome utente'));
  return u.href;
}


/** Entries whose name contains every word of `q`. */
function matching(all, q, nameOf) {
  const words = nameKey(q || '').split(' ').filter(Boolean);
  if (!words.length) return all;
  return all.filter((x) => { const name = nameKey(nameOf(x)); return words.every((w) => name.includes(w)); });
}

const slice = (all, from) => { const i = Math.max(0, Number(from) || 0); return all.slice(i, i + PAGE); };

/** Where a list lives, without path or parameters: they may be secret. */
function hostOf(list) {
  const text = list.type === 'xtream' ? list.server : list.url;
  try { return new URL(text.includes('://') ? text : 'http://' + text).host; } catch (e) { return ''; }
}

/** Which channel a logo is for: lists repeat an id on other channels. */
const logoKey = (e) => (e.tvgId || '').toLowerCase() + '\n' + e.name;

/** Starting order of a list. */
const sortOf = (list) => (list.view && list.view.sort) || 'list';

/** The Xtream Codes login of a list, `null` if it has none. */
const loginOf = (list) => (list.type === 'xtream' ? xtream.login(list.server, list.username, list.password) : xtream.fromLink(list.url || ''));

class LocalServer {
  constructor() {
    this.token = crypto.randomBytes(24).toString('hex');
    this.lists = [];         // current lists, the same ones saved by the TV's page
    this.data = new Map();   // list id → { key, at, entries, guides, skipped, error }
    this.wanted = null;      // lists of the load under way
    this.patience = 4000;    // how long a list whose site says nothing holds up the others
    this.partial = false;    // some lists are still awaited, and the others are shown meanwhile
    this.shown = null;       // what `answer` is the list of
    this.made = 0;           // tells one `answer` from another, after a restart too
    this.reads = 0;          // tells one read of a list from another: the time is not enough
    this.guidesRead = null;      // guides already read, and for which channels
    this.guidesMissed = 0;       // times in a row some guide did not answer, and when to ask again
    this.guidesRetry = Infinity;
    this.icons = new Map();      // tvg-id → logo from the guides, for the channels without their own
    this.spares = new Map();     // logoKey → addresses from the collection, for when the others are missing or gone
    this.logosAt = 0;        // grows when other logos are found: the page draws them at once
    this.guideCount = 0;     // guides given by the lists
    this.lcn = new Lcn();
    this.imports = new Imports(matching); // what to import, while it is being chosen
    // It grows at every edit made from outside: the TV's page, which has the storage, follows it
    // with `GET /remote` and so confirms that it has saved.
    this.rev = 0;
    this.savedRev = 0;
    this.waiting = new Set();
    this.remote = new Remote(this, () => this.changed());
    this.byId = new Map();
    this.heads = new Map();  // id of a version → channel it sits under
    this.vpn = new Vpn();
    this.parental = new Parental(() => this.changed(), () => this.locksChanged());
    this.blocked = new Set(); // channels that take the PIN
    this.watching = new Map(); // responses under way → channel
    this.wltv = new Wltv(() => this.compose());
    this.youtube = new Youtube();
    this.guideCache = new GuideCache();
    this.guideList = new GuideSources(() => this.vpn.via([]));
    this.past = new History();
    this.personal = new Personal();
    this.films = new Films({
      lists: () => this.lists.filter((l) => !l.off).map((l) => ({ list: l, login: loginOf(l) })).filter((x) => x.login)
        .map(({ list, login }) => ({ id: list.id, name: list.name, every: list.every, login, way: async () => ({ via: await this.vpn.via(['s:' + list.id]), headers: list.agent ? { 'User-Agent': list.agent } : {} }) })),
      locks: (list, category) => this.locksFilm(list, category),
    });
    this.items = new Map();      // catch-up, films and episodes being watched, in the form of a channel
    this.pastGuides = new Map(); // channel → { at, list }: what its server says of the last days
    this.author = T('LG TV', 'TV LG');   // who is making the edit
    this.logos = new Logos();
    // `PALINSESTRA_LOGOS=no`: the tests do not download it.
    this.collection = process.env.PALINSESTRA_LOGOS === 'no' ? null : new LogoCollection(this.logos.dir, async (url, each) => {
      const decoder = new StringDecoder('utf8');
      await read(url, { via: await this.vpn.via([]), gzip: true }, (c) => each(decoder.write(c)));
    });
    this.saver = null;       // data saving: highest quality (0 = the lightest), `null` = off
    this.sought = new Map(); // channel → last search for a VPN
    this.answer = null;
    this.programmes = new Map();
    this.loading = null;
    this.generation = 0;
    this.starting = null;
  }

  /** Only from this TV; every start has a new token. */
  listen() {
    if (!this.starting) {
      this.starting = new Promise((done, failed) => {
        this.http = http.createServer((req, res) => this.handle(req, res));
        this.http.on('error', failed);
        // Logos have a port of their own: a browser opens at most six connections per port, and
        // slow ones would hold up the channels.
        this.logoHttp = http.createServer((req, res) => this.logo(req, res));
        this.logoHttp.on('error', failed);
        // The lists are read again even if nobody touches anything for days.
        this.clock = setInterval(() => { if (Date.now() >= this.guidesRetry || this.lists.some((l) => !l.off && this.isOld(l))) this.refresh(); }, CHECK / 2);
        this.clock.unref();
        this.logoHttp.listen(0, '127.0.0.1', () => this.http.listen(0, '127.0.0.1', () => done({ port: this.http.address().port, logos: this.logoHttp.address().port, token: this.token })));
      });
    }
    return this.starting;
  }

  close() {
    this.generation++;
    clearInterval(this.clock);
    this.remote.close();
    this.vpn.close();
    this.parental.close();
    this.wltv.close();
    this.films.close();
    if (this.http) this.http.close();
    if (this.logoHttp) this.logoHttp.close();
    this.wake();
  }

  // ---------------------------------------------------------------- lists

  isOld(l) {
    const d = this.data.get(l.id), chosen = l.every === undefined ? usual(l) : l.every, every = this.saver !== null && chosen > 0 ? Math.max(chosen, SAVING) : chosen;
    return !d || d.key !== linkOf(l) || (d.error ? Date.now() - d.at >= (d.entries.length ? RETRY : Math.min(RETRY, 2500 * Math.pow(2, d.tries))) : every > 0 && Date.now() - d.at >= every * 60000);
  }

  /** Loads the new, changed or old lists (with `data` all of them, or just `data.id`); for the others it rebuilds the
  list. */
  async refresh(data) {
    const active = this.lists.filter((l) => !l.off);
    const old = (l) => (data && (!data.id || data.id === l.id)) || this.isOld(l);
    const wanted = JSON.stringify(active.map((l) => [l.id, linkOf(l), l.guide]));
    if (this.loading && this.wanted === wanted) { this.compose(); return; }
    const missing = active.filter(old);
    if (data) this.guidesNow = true;  // asked by hand: the guides too
    // With a list never seen before the TV waits; whoever is watching carries on meanwhile.
    if (missing.some((l) => !this.data.has(l.id) || this.data.get(l.id).key !== linkOf(l))) this.answer = null;
    this.wanted = wanted;
    this.partial = false;
    const mine = ++this.generation;
    if (!missing.length) this.compose();
    this.loading = this.load(missing, mine).catch(() => {}).then(() => { if (mine === this.generation) this.loading = null; });
  }

  async load(lists, mine) {
    if (this.lists.some((l) => !l.off && sortOf(l) !== 'list')) await this.lcn.update();
    // One at a time: two huge lists together are too much for a TV's memory. Only a site that says nothing is left
    // behind: with the others the TV can be watched meanwhile.
    const silent = [];
    for (const list of lists) {
      if (mine !== this.generation) return;
      let timer, answers;
      const talking = new Promise((done) => { answers = done; }), job = this.fetchList(list, mine, answers);
      const mute = await Promise.race([job, talking, new Promise((done) => { timer = setTimeout(done, this.patience, true); })]);
      clearTimeout(timer);
      if (mute === true) silent.push(job); else await job;
    }
    if (silent.length && mine === this.generation) {
      this.partial = true;
      this.compose();
      await Promise.all(silent);
    }
    if (mine !== this.generation) return;
    this.partial = false;
    this.compose();
    // First the logos: the guides take much longer.
    await this.loadLogos(mine);
    if (mine === this.generation) await this.loadGuides(mine);
  }

  /** Reads a list, or notes why it could not. */
  async fetchList(list, mine, answers) {
    const key = linkOf(list), before = this.data.get(list.id);
    // Meanwhile the lists may have been changed, and this one with them.
    const still = () => mine === this.generation || (this.data.get(list.id) === before && this.lists.some((l) => l.id === list.id && linkOf(l) === key));
    try {
      const data = await loadList(list, await this.vpn.via(['s:' + list.id]), () => answers());
      if (still()) this.keep(list, data);
    } catch (e) {
      if (!still()) return;
      // If an update fails, better the previous channels.
      const last = before && before.key === key ? before : { key, entries: [], guides: [], skipped: 0 };
      // At switch-on the network may come a little later than the app: the first attempts are close together.
      this.data.set(list.id, Object.assign({}, last, { at: Date.now(), turn: ++this.reads, tries: (last.error ? last.tries : 0) + 1, error: e instanceof UserError ? e.message : T('Unreadable list', 'Lista non leggibile') }));
    }
  }

  /** Keeps the channels just read from a list. */
  keep(list, data) {
    const seen = new Map();
    for (const e of data.entries) {
      const key = list.id + '\n' + e.group + '\n' + e.name, n = seen.get(key) || 0;
      seen.set(key, n + 1);
      // Stable from one update to the next: the chosen order and the memory of the last channel
      // rely on it.
      e.list = list.id;
      e.id = channelId(list.id, e.group, e.name, n);
      if (n) e.copy = n;
      e.own = e.group;
      // Whoever wants a name of their own for the list wants it for the channels too.
      if (list.agent && !has(e.headers || {}, 'user-agent')) e.headers = Object.assign({ 'User-Agent': list.agent }, e.headers);
    }
    this.data.set(list.id, { key: linkOf(list), at: Date.now(), turn: ++this.reads, raw: data.entries, entries: ruled(data.entries, list.rules), rules: JSON.stringify(list.rules), guides: data.guides, skipped: data.skipped, error: null });
  }

  /** Where the logo of a channel may be: the list's, the guide's, the collection's. The first that answers is used. */
  logosOf(e) { return [e.logo, this.icons.get((e.tvgId || '').toLowerCase())].concat(this.spares.get(logoKey(e)) || []).filter(Boolean); }

  /** The collection, only if some channel has no logo of its own. */
  async loadLogos(mine) {
    if (!this.collection) return;
    const all = [];
    let missing = false;
    for (const list of this.lists) {
      const data = !list.off && this.data.get(list.id);
      for (const e of data ? data.entries : []) {
        if (!e.logo) missing = true;
        all.push({ key: logoKey(e), id: e.tvgId, name: e.name, country: e.country || (isWltv(e.url) ? 'it' : ''), list: list.id });
      }
    }
    const found = missing ? await this.collection.find(all) : new Map();
    if (mine !== this.generation) return;
    const same = found.size === this.spares.size && [...found].every(([k, v]) => String(this.spares.get(k)) === String(v));
    this.spares = found;
    if (same) return;
    this.logosAt++;
    this.shown = null;
    this.compose();
  }

  /** Rebuilds the channel list from what is already in memory. */
  compose() {
    const wanted = this.lists.filter((l) => !l.off), active = wanted.filter((l) => { const d = this.data.get(l.id); return d && d.key === linkOf(l); });
    for (const id of [...this.data.keys()]) if (!wanted.some((l) => l.id === id)) this.data.delete(id);
    if (active.length < wanted.length && !(this.partial && active.length)) return;
    const waiting = wanted.filter((l) => !active.includes(l)).map((l) => l.name);
    for (const l of active) {
      const d = this.data.get(l.id), rules = JSON.stringify(l.rules);
      if (d.raw && d.rules !== rules) { d.entries = ruled(d.raw, l.rules); d.rules = rules; }
    }
    const shown = JSON.stringify([active, active.map((l) => this.data.get(l.id).turn), this.lcn.version, this.wltv.version, this.parental.version, this.parental.state('tv'), this.vpn.data.on, this.vpn.data.everything, this.vpn.data.rules, this.vpn.data.profiles.map((p) => [p.id, p.name])]);
    if (this.answer && shown === this.shown) return;
    const byId = new Map(), heads = new Map(), errors = [], markOf = (e) => (isWltv(e.url) ? this.wltv.mark(e.url) : e.drm);
    let found = [];
    let skipped = 0;
    for (const list of active) {
      const data = this.data.get(list.id);
      if (data.error) errors.push(T('“', '«') + list.name + T('”: ', '»: ') + data.error + '.');
      skipped += data.skipped;
      const table = this.lcn.table(sortOf(list)), number = numbering(list.view, table), hidden = hides(list.view);
      for (const g of groupsOf(data.entries, list.view)) {
        if (!g.shown) continue;
        for (const e of channelsOf(g, list.view, table)) {
          if (!hidden(e)) found.push({ group: e.group, tvgId: e.tvgId, plain: e.plain, same: e.same, entry: e, number: number(e), list: list.id });
        }
      }
    }
    // Several lists: the same channel in groups with the same name is a single one.
    found = active.length > 1 ? sets(found) : found.map((f) => [f]);
    const clear = (v) => !v.official && !isWltv(v.url) && !markOf(v) && !geoBlocked(v.name), twins = new Map(), onYoutube = [];
    // The same channel for certain (same `tvg-id`, name and so language): the open stream comes first.
    const openFirst = (all) => {
      const who = all[0].official && certain(all[0]), first = who ? all.filter((v) => clear(v) && certain(v) === who) : [];
      return first.length ? first.concat(all.filter((v) => !first.includes(v))) : all;
    };
    const known = new Set(), from = (e) => (active.length > 1 ? (active.find((l) => l.id === e.list) || {}).name : undefined);
    const view = this.blocks(), versionsOf = (all) => [].concat(...all.map((f) => f.entry.variants || [f.entry])), locked = this.parental.locked('tv');
    // Those for adults do not even appear.
    if (locked) found = found.filter((all) => !versionsOf(all).some(view.hides));
    const channels = found.map((all) => {
      const versions = openFirst(freeFirst(versionsOf(all), (v) => v.name)), e = versions[0], who = certain(e);
      byId.set(e.id, e);
      const c = Object.assign({ id: e.id, name: clean(e.name), from: from(e), group: e.group ? [e.group] : [], logo: this.logosOf(e).length ? 'logo?id=' + e.id : null, kind: e.kind, official: e.official, drm: markOf(e), geo: geoBlocked(e.name) || undefined }, (all.find((f) => f.number.lcn) || all[0]).number);
      const replay = this.replayOf(versions);
      if (replay) c.replayDays = replay.archive.days;
      const vpn = this.vpn.data.on && this.vpn.chosen(['c:' + e.id, 'g:' + e.list + '/' + e.group, 's:' + e.list]);
      if (vpn) c.vpn = vpn.name;
      // `false`: blocked, but now unlocked.
      if (versions.some(view.locks)) c.pin = locked;
      if (versions.length > 1) {
        // If one drops it switches to another by itself only if it is certainly the same channel;
        // the others are chosen by hand.
        c.variants = versions.map((v) => { byId.set(v.id, v); heads.set(v.id, e.id); return { id: v.id, name: clean(v.name), from: from(v), kind: v.kind, official: v.official, drm: markOf(v), geo: geoBlocked(v.name) || undefined, safe: v === e || (!!who && certain(v) === who) }; });
      }
      // Already seen in another group: in "All channels" it is not repeated.
      if (who) { if (known.has(who)) c.again = true; else known.add(who); }
      if (who && clear(e)) { if (!twins.has(who)) twins.set(who, c.id); } else if (who && e.official) onYoutube.push([c, who]);
      return c;
    });
    // On YouTube or Twitch here, and as an open stream in another group or list.
    for (const [c, who] of onYoutube) if (twins.has(who)) c.twin = twins.get(who);
    const playlists = active.map((list) => this.everything(list, channels, found));
    this.byId = byId;
    this.heads = heads;
    this.judge(view);
    this.shown = shown;
    // Ready before the first channel is opened; whoever has no WorldLiveTV channels never starts it.
    if ([...byId.values()].some((e) => isWltv(e.url))) this.wltv.start().then(() => this.wltv.learn(), () => {});
    this.made = Math.max(this.made + 1, Date.now());
    this.answer = JSON.stringify({ made: this.made, channels, playlists, numbered: channels.some((c) => c.number !== null), skipped, errors, waiting, vpn: this.vpn.data.profiles.length > 0, parental: this.parental.state('tv'), features: { recordings: false, films: active.some((l) => loginOf(l)), vpn: this.vpn.data.profiles.length > 0 } });
  }

  // ----------------------------------------------------- parental control

  /** Every channel read, versions included. */
  everyEntry() {
    const all = [];
    for (const d of this.data.values()) for (const e of d.entries) for (const v of e.variants || [e]) all.push(v);
    return all;
  }

  blocks() { return this.parental.view(this.parental.on ? this.everyEntry().concat([...this.byId.values()]) : []); }

  /** Writes down which channels take the PIN: all the versions, if one does. */
  judge(view) {
    this.blocked = new Set();
    if (this.parental.on) for (const e of this.byId.values()) if (view.locks(e)) this.blocked.add(this.heads.get(e.id) || e.id);
  }

  /** PIN, blocks or an unlock that ended: what is open and may no longer be is closed. */
  locksChanged() {
    this.compose();
    this.judge(this.blocks());
    for (const [res, e] of [...this.watching]) if (this.locks(e)) res.destroy();
  }

  /** Does `e` take the PIN on the TV, now? */
  locks(e) {
    // Catch-up as its channel, a film as its category.
    if (e.of) return this.locks(e.of);
    if (e.film) return this.locksFilm(e.list, e.category);
    return this.parental.locked('tv') && this.blocked.has(this.heads.get(e.id) || e.id);
  }

  /** The same for a film or a series: its list and its category. */
  locksFilm(list, category) { return this.parental.locked('tv') && this.parental.locksCategory(list, category); }

  need(e) { if (this.locks(e)) throw new LockedError(); return e; }

  /** Operations of "Manage" and of the phone: with the control on they take the PIN. */
  gate(action, who) { if (!HARMLESS.includes(action)) this.parental.need(who); }

  /** Unlock, lock again and blocks, for the TV and for each linked device. Same answers as the server. */
  unlock(who, data) { return this.parental.unlock(who, data); }

  async parentalRules(who, data) {
    let granted = {};
    if (data) granted = await this.parental.change(who, data, (i) => this.target(i)); else if (this.parental.on) this.parental.need(who);
    const d = this.parental.data || cleanParental({ pinHash: '', pinSalt: '' }), groups = new Map(), single = new Map(d.lockedChannels.map((k) => [k, { id: k, name: '', ids: [] }]));
    const names = new Set();
    for (const e of this.everyEntry()) {
      names.add(e.group).add(e.own);
      if (!groups.has(e.group)) groups.set(e.group, { id: e.group, name: e.group || noGroup(), locked: d.lockedGroups.includes(e.group) || d.lockedGroups.includes(e.own), adult: this.parental.isAdult(e.group) || this.parental.isAdult(e.own) });
      const c = single.size && single.get(keyOf(e));
      if (c) { c.name = c.name || clean(e.name); c.ids.push(e.id); }
    }
    // Blocked, but not in the lists now: it can still be removed.
    for (const g of d.lockedGroups) if (!names.has(g)) groups.set(g, { id: g, name: g || noGroup(), locked: true, adult: false });
    for (const c of single.values()) if (!c.name) c.name = c.id.includes('\n') ? c.id.split('\n').pop() : c.id.slice(1);
    return Object.assign({ enabled: this.parental.on, hideAdult: d.hideAdult, extraKeywords: d.extraKeywords, keywords: KEYWORDS, groups: [...groups.values()], channels: [...single.values()], sources: this.lists.map((l) => ({ id: l.id, name: l.name, locked: d.lockedSources.includes(l.id) })) }, granted);
  }

  /** What an element to block is called in the rules; `undefined` if it is not here. */
  target(i) {
    const d = this.parental.data || {}, there = (k) => (d[k] || []).includes(i.id);
    if (i.kind === 'source') return this.lists.some((l) => l.id === i.id) || there('lockedSources') ? i.id : undefined;
    const all = this.everyEntry();
    if (i.kind === 'channel' || i.kind === 'url') {
      const e = all.find((x) => (i.kind === 'url' ? x.url : x.id) === i.id);
      return e ? keyOf(e) : there('lockedChannels') ? i.id : undefined;
    }
    // Blocked under the name it had before the rules of the list.
    if (!i.on && !there('lockedGroups')) { const e = all.find((x) => x.group === i.id && (d.lockedGroups || []).includes(x.own)); if (e) return e.own; }
    return all.some((x) => x.group === i.id) || there('lockedGroups') ? i.id : undefined;
  }

  /**
   * A list's "All": positions in `channels`, already in order. A channel in
   * several groups also has `variants`, those of all the groups together.
   */
  everything(list, channels, found) {
    const lcn = this.lcn.table(sortOf(list)) !== null, items = [];
    found.forEach((all, at) => {
      if (!all.some((f) => f.list === list.id)) return;
      const c = channels[at], e = all[0].entry;
      items.push({ at, key: certain(e) || 'n' + e.plain, number: lcn && !c.lcn ? null : c.number });
    });
    const order = everyChannel(items);
    return {
      id: list.id, name: list.name,
      order: lcn ? 'lcn' : items.some((x) => x.number !== null) ? 'number' : 'list',
      channels: order.map((all) => {
        if (all.length === 1) return all[0];
        // Without the same `tvg-id` an equal name is not enough to switch to the other version
        // automatically: it can only be chosen.
        const sure = !!certain(found[all[0]][0].entry);
        const versions = [].concat(...all.map((at, i) => {
          const c = channels[at], own = c.variants || [{ id: c.id, name: c.name, from: c.from, kind: c.kind, official: c.official, drm: c.drm, geo: c.geo, safe: true }];
          return i && !sure ? own.map((v) => Object.assign({}, v, { safe: false })) : own;
        }));
        // The official player after the open streams, when it is certainly the same channel.
        const last = (v) => (v.geo ? 2 : sure && v.safe && v.official ? 1 : 0);
        return { at: all[0], variants: [0, 1, 2].reduce((out, n) => out.concat(versions.filter((v) => last(v) === n)), []) };
      }),
    };
  }

  /** The guides of a list, each with its other servers: the chosen ones, those it declares or, for WorldLiveTV, its own. */
  guidesFor(list, data) {
    if (list.guide) return guidesOf(list.guide);
    if (!data.guides.length && data.entries.some((e) => isWltv(e.url))) return WORLD_GUIDES;
    return bestGuides(data.guides, groupsOf(data.entries, list.view).filter((g) => g.shown).map((g) => g.entries)).map((g) => [g]);
  }

  /** What a guide has for the channels `wanted`: downloaded only if the copy kept here is older than `age`. */
  async readGuide(servers, wanted, archive, age, route, mine) {
    const kept = await this.guideCache.read(servers[0], wanted, archive);
    if (kept && Date.now() - kept.at < age) return kept;
    let partial = null, again = false;
    for (const url of servers) {
      const reader = new GuideReader(wanted, Date.now(), archive);
      let whole = true;
      try {
        await read(url, { via: await this.vpn.via([route]) }, (c) => { if (mine !== this.generation) throw new Error('superata'); reader.write(c); });
      } catch (e) { whole = false; if (!e.useless) again = true; }
      if (mine !== this.generation) return null;
      const found = { programmes: reader.end(), icons: reader.icons() };
      if (whole) {
        await this.guideCache.write(servers[0], wanted, archive, found);
        return found;
      }
      partial = partial && partial.programmes.size ? partial : found;
    }
    // None has answered: better the programmes of before.
    return Object.assign({}, kept || partial, { again });
  }

  async loadGuides(mine) {
    const lists = new Map(), urls = [], wanted = new Set(), archive = new Map(), from = [], ages = new Map(), now = this.guidesNow;
    for (const list of this.lists) {
      const data = !list.off && this.data.get(list.id);
      if (!data) continue;
      from.push([list.id, data.turn]);
      const named = this.guidesFor(list, data), every = list.every || usual(list);
      for (const g of named) {
        if (!lists.has(g[0])) { urls.push(g); lists.set(g[0], list.id); }
        // As often as the list; WorldLiveTV's are made once a day and count the downloads.
        ages.set(g[0], WORLD_GUIDES.some((w) => w[0] === g[0]) ? (now ? HALF_HOUR : 20 * HALF_HOUR) : now ? 0 : Math.min(ages.has(g[0]) ? ages.get(g[0]) : Infinity, (this.saver === null ? Math.min(every, EVERY) : SAVING) * 54000));
      }
      // Those of the hidden groups too: showing them must not mean downloading everything again.
      for (const e of data.entries) {
        const id = e.tvgId && e.tvgId.toLowerCase(), replay = id && this.replayOf(e.variants || [e]);
        if (id) wanted.add(id);
        if (replay) archive.set(id, Math.max(archive.get(id) || 0, replay.archive.days));
      }
    }
    this.guideCount = urls.length;
    const guides = JSON.stringify([urls, from]);
    if (!wanted.size || (guides === this.guidesRead && Date.now() < this.guidesRetry)) return;
    if (guides !== this.guidesRead) this.guidesMissed = 0;
    const all = new Map(), icons = new Map(), before = [...this.programmes];
    let again = false;
    // Guides all removed: their programmes go too.
    if (!urls.length) this.programmes = all;
    for (const servers of urls) {
      const found = await this.readGuide(servers, wanted, archive, ages.get(servers[0]), 's:' + lists.get(servers[0]), mine);
      if (mine !== this.generation) return;
      // The first guide that has a channel wins, as in the app.
      for (const [id, list] of found.programmes) if (!all.has(id)) all.set(id, list);
      for (const [id, logo] of found.icons) if (!icons.has(id)) icons.set(id, logo);
      again = again || !!found.again;
      // Until the last one is read, the programmes of before stay for the channels still missing.
      this.programmes = new Map(before.concat([...all]));
    }
    if (!again) this.programmes = all;
    this.guidesRead = guides;
    this.guidesRetry = again && this.guidesMissed < GUIDES_AGAIN.length ? Date.now() + GUIDES_AGAIN[this.guidesMissed++] : Infinity;
    this.guidesNow = false;
    if (JSON.stringify([...icons]) === JSON.stringify([...this.icons])) return;
    this.icons = icons;
    this.logosAt++;
    this.shown = null;
    this.compose();
  }

  // ---------------------------------------------------- edits from outside

  /** What the phone sees: never full addresses, users or passwords. */
  state(who) {
    return {
      parental: this.parental.state(who || 'tv') || { off: true },
      device: T('LG TV', 'TV LG'),
      guide: true,
      settings: true,
      several: true,
      favorites: true,
      import: true,
      history: true,
      export: true,
      loading: !!this.loading,
      orders: this.lcn.options(),
      unnumbered: this.lcn.none(),
      vpn: this.vpn.available ? this.vpn.about() : null,
      worldlive: this.wltv.available,
      saver: { max: this.saver },
      lists: this.lists.map((l) => {
        const d = this.data.get(l.id);
        return {
          id: l.id, name: l.name, type: l.type, where: hostOf(l), enabled: !l.off, pending: (l.view && l.view.pending) || undefined,
          count: d && (d.entries.length || !d.error) ? d.entries.length : null, error: d ? d.error : null, sort: sortOf(l), worldlive: l.picks, ...this.ruleOf('s:' + l.id),
        };
      }),
    };
  }

  find(data) {
    const i = this.lists.findIndex((l) => l.id === data.id);
    if (i < 0) throw new UserError(T('This list is no longer there', 'Questa lista non c\'è più'));
    return i;
  }

  async add(data) {
    const list = cleanList(Object.assign({}, data, { id: null, view: data.choose === true ? { pending: true } : null, changed: Date.now() }));
    const read = await this.check(list);
    // A YouTube channel says its own name, and the link that always leads there.
    if (read.title) { list.url = read.url; if (!(typeof data.name === 'string' && data.name.trim())) list.name = read.title.slice(0, 60); }
    this.keep(list, read);
    await this.save(this.lists.concat(list));
  }

  async edit(data) {
    const old = this.lists[this.find(data)];
    const given = (k) => typeof data[k] === 'string' && data[k].trim() !== '';
    // A new server must not receive the old one's password.
    if (old.type === 'xtream' && given('server') && !(given('username') && given('password'))) throw new UserError(T('If you change the server type user and password too', 'Se cambi il server scrivi anche utente e password'));
    const next = Object.assign({}, old);
    for (const k of ['name', 'guide'].concat(old.type === 'xtream' ? ['server', 'username', 'password'] : ['url'])) if (given(k)) next[k] = data[k];
    if (typeof data.enabled === 'boolean') next.off = !data.enabled;
    const login = {};
    for (const k of ['username', 'password', 'token']) if (old.type !== 'xtream' && given(k)) login[k] = data[k].trim();
    if (Object.keys(login).length) next.url = withLogin(next.url, login);
    if (next.url !== old.url) delete next.picks;
    if (Number.isInteger(data.every)) next.every = data.every;
    if (typeof data.agent === 'string') next.agent = data.agent;
    if (typeof data.fresh === 'boolean') {
      next.view = Object.assign({}, old.view);
      if (data.fresh) {
        // Those that arrived in the meantime stay as they were: hidden.
        const read = next.view.known && this.data.get(old.id);
        if (read) next.view.hidden = groupsOf(read.entries, old.view).filter((g) => !g.shown).map((g) => g.name);
        delete next.view.known;
      } else if (!next.view.known) next.view.known = groupsOf((await this.read(data)).entries, null).map((g) => g.name);
    }
    const list = cleanList(next), read = linkOf(list) !== linkOf(old) ? await this.check(list) : null;
    // During the check the list may have been changed on the TV.
    this.find(data);
    if (read && read.title) list.url = read.url;
    if (read) this.keep(list, read);
    await this.replace(data, list);
  }

  /** What WorldLiveTV offers today. */
  async worldlive() { return { lists: await this.wltv.lists() }; }

  /** Version of the WorldLiveTV add-on; `do`: `update` or `rollback`. */
  async addon(data) { return this.wltv.addon(data.do, data.from); }

  /** A playlist with the chosen WorldLiveTV lists and groups; with `id` it changes that one. */
  async worldliveSet(data) {
    const picks = cleanPicks(data.picks);
    if (!picks) throw new UserError(T('Tick at least one list', 'Spunta almeno una lista'));
    const url = await this.wltv.listUrl(picks);
    if (!data.id) { await this.add({ type: 'm3u', name: (typeof data.name === 'string' && data.name.trim()) || 'WorldLiveTV', guide: data.guide, url, picks, choose: data.choose }); return; }
    const list = Object.assign({}, this.lists[this.find(data)], { url, picks });
    if (typeof data.name === 'string' && data.name.trim()) list.name = data.name;
    const next = cleanList(list), read = await this.check(next);
    this.find(data);
    this.keep(next, read);
    await this.replace(data, next);
  }

  // ------------------------------------------------ sync with another app

  /** The full lists, passwords included: only for linked apps. */
  async pull(data) {
    const lists = records(this.lists, (id) => { const d = this.data.get(id); return d && d.entries; });
    const stamp = crypto.createHash('sha1').update(JSON.stringify(lists)).digest('hex');
    return data.known === stamp ? { same: true } : { stamp, lists };
  }

  /** Creates list `data.list`, or changes the given fields. */
  async put(data) {
    const given = data.list || {}, i = this.lists.findIndex((l) => l.id === given.id), all = this.lists.slice();
    const list = Object.assign(cleanList(patched(all[i], given)), { changed: Date.now() });
    if (i < 0) all.push(list); else all[i] = list;
    await this.save(all);
    this.refresh();
  }

  async order(data) {
    const ids = Array.isArray(data.ids) ? data.ids : [], at = (l) => { const i = ids.indexOf(l.id); return i < 0 ? ids.length : i; };
    await this.save(this.lists.slice().sort((a, b) => at(a) - at(b)));
  }

  /** Puts `list` in place of the one with the same identifier. */
  async replace(data, list) {
    const i = this.find(data), all = this.lists.slice();
    all[i] = Object.assign({}, list, { changed: Date.now() });
    await this.save(all);
  }

  async move(data) {
    const ids = this.lists.map((l) => l.id), i = this.find(data);
    ids.splice(i, 1);
    ids.splice(data.to < 0 ? ids.length : Number(data.to) || 0, 0, data.id);
    await this.save(ids.map((id) => this.lists.find((l) => l.id === id)));
  }

  async remove(data) {
    const i = this.find(data);
    await this.save(this.lists.filter((l, n) => n !== i));
  }

  async check(list) {
    const data = await loadList(list, await this.vpn.via(['s:' + list.id]));
    if (!data.entries.length) throw new UserError(T('The list has no channel the TV can open', 'Nella lista non c\'è nessun canale che la TV possa aprire'));
    return data;
  }

  // Groups and channels. The keys are the names of the groups, as in the list, and the identifiers
  // of the channels.

  /** The list of `data` and its channels already read. */
  async read(data) {
    const list = this.lists[this.find(data)];
    if (list.off) throw new UserError(T('Turn the playlist on to see its groups', 'Accendi la playlist per vederne i gruppi'));
    if (!this.data.has(list.id)) this.refresh();
    for (let i = 0; i < 300 && !this.data.has(list.id) && this.loading; i++) await new Promise((done) => setTimeout(done, 100));
    const read = this.data.get(list.id);
    if (!read) throw new UserError(T('The list is still loading: try again shortly', 'La lista si sta ancora caricando: riprova tra poco'));
    return { list, entries: read.entries, view: list.view || {} };
  }

  async groups(data) {
    const { entries, view } = await this.read(data);
    const all = groupsOf(entries, view);
    const found = matching(all, data.q, (g) => g.name || noGroup());
    return { total: found.length, of: all.length, shown: all.filter((g) => g.shown).length, items: slice(found, data.from).map((g) => ({ key: g.name, name: g.name || noGroup(), count: g.entries.length, shown: g.shown, ...this.ruleOf('g:' + data.id + '/' + g.name) })) };
  }

  async channels(data) {
    const { entries, view } = await this.read(data);
    const group = this.group(entries, view, data);
    const table = this.lcn.table(view.sort), number = numbering(view, table), hidden = hides(view), all = channelsOf(group, view, table);
    const found = matching(all, data.q, (e) => e.name), favorites = this.sharedState().state.favorites, stars = new Set([].concat(...Object.keys(favorites).map((n) => favorites[n])));
    return { name: group.name || noGroup(), total: found.length, of: all.length, items: slice(found, data.from).map((e) => ({ key: e.id, name: clean(e.name), geo: geoBlocked(e.name) || undefined, shown: !hidden(e), favorite: idsOf(e).some((id) => stars.has(id)) || stars.has(this.heads.get(e.id)) || undefined, number: number(e).number, nolcn: (table && !number(e).lcn) || undefined, variants: e.variants ? e.variants.length : undefined, ...this.ruleOf('c:' + e.id) })) };
  }

  /**
   * The list as it is seen here, to make a file of it: only what is visible, in the
   * chosen order. Without `credentials` the addresses lose users and passwords, and `secrets`
   * says how many channels had any. Like `_export` in list_manager.dart, but the channels the
   * TV cannot open and the attributes it does not know are not there: it did not keep them.
   */
  async export(data) {
    const { list, entries, view } = await this.read(data), table = this.lcn.table(view.sort), number = numbering(view, table), hidden = hides(view);
    const line = (v) => String(v).replace(/[\r\n]+/g, ' ').trim(), out = [];
    let count = 0, secrets = 0;
    for (const g of groupsOf(entries, view)) {
      if (!g.shown) continue;
      for (const c of channelsOf(g, view, table)) {
        if (hidden(c)) continue;
        for (const e of c.variants || [c]) {
          const headers = e.headers || {}, extra = Object.keys(headers).filter((k) => !/^(user-agent|referer)$/i.test(k));
          const all = { 'tvg-id': e.tvgId, 'tvg-logo': e.logo && stripCredentials(e.logo, false), 'tvg-chno': number(c).number, 'tvg-shift': e.shift, 'tvg-country': e.country, 'group-title': g.name };
          const url = e.url + (extra.length ? '|' + extra.map((k) => encodeURIComponent(k) + '=' + encodeURIComponent(headers[k])).join('&') : ''), clean = stripCredentials(url);
          count++;
          if (clean !== url || (e.logo && all['tvg-logo'] !== e.logo)) secrets++;
          if (data.credentials) all['tvg-logo'] = e.logo;
          out.push('#EXTINF:-1' + Object.keys(all).filter((k) => all[k]).map((k) => ' ' + k + '="' + line(all[k]).replace(/"/g, '\'') + '"').join('') + ',' + line(e.name));
          for (const k of Object.keys(headers)) if (!extra.includes(k)) out.push('#EXTVLCOPT:http-' + (/^referer$/i.test(k) ? 'referrer' : 'user-agent') + '=' + line(headers[k]));
          out.push(data.credentials ? url : clean);
        }
      }
    }
    if (!count) throw new UserError(T('There is no visible channel to export', 'Non c\'è nessun canale visibile da esportare'));
    const guides = (this.data.get(list.id) || {}).guides || [], open = guides.map((g) => stripCredentials(g));
    if (!secrets && open.some((g, i) => g !== guides[i])) secrets = 1;
    const tvg = (data.credentials ? guides : open).join(',');
    return { name: list.name, count, secrets, full: data.full !== false, text: '#EXTM3U' + (tvg ? ' url-tvg="' + tvg + '"' : '') + '\n' + out.join('\n') + '\n' };
  }

  group(entries, view, data) {
    const group = groupsOf(entries, view).find((g) => g.name === data.group);
    if (!group) throw new UserError(T('This group is no longer there', 'Questo gruppo non c\'è più'));
    return group;
  }

  /** Shows or hides group `key`, all those found with `q`, or a channel of `group`. */
  async show(data) {
    const { entries, view } = await this.read(data);
    if (typeof data.group === 'string') {
      const ids = idsOf(this.channel(entries, view, data)), off = (view.off || []).filter((id) => !ids.includes(id));
      await this.look(data, { off: data.shown ? off : off.concat(ids) });
      return;
    }
    const known = view.known && new Set(view.known);
    const all = groupsOf(entries, view), hidden = new Set(view.pending ? all.map((g) => g.name) : view.hidden);
    for (const g of Array.isArray(data.keys) ? all.filter((x) => data.keys.includes(x.name)) : typeof data.key === 'string' ? all.filter((x) => x.name === data.key) : matching(all, data.q, (x) => x.name || noGroup())) {
      for (const name of [g.name, ...g.own]) {
        if (known) known.add(name);
        if (data.shown) hidden.delete(name); else hidden.add(name);
      }
    }
    await this.look(data, Object.assign({ hidden: [...hidden], pending: undefined }, known ? { known: [...known] } : {}));
  }

  /** What to import: a step of the choice. */
  async import(data) {
    const { list, entries } = await this.read(data);
    return this.imports.step(data, list, entries, () => this.lists.filter((l) => l !== list && !l.off && this.data.get(l.id)).map((l) => ({ entries: this.data.get(l.id).entries, view: l.view })));
  }

  /** The choice is over: the list shows only what was ticked. */
  async choose(data) {
    const change = this.imports.find(data).view(this.lists[this.find(data)].view || {});
    await this.look(data, change);
    this.imports.done(data);
  }

  channel(entries, view, data) {
    const e = this.group(entries, view, data).entries.find((x) => x.id === data.key);
    if (!e) throw new UserError(T('This channel is no longer there', 'Questo canale non c\'è più'));
    return e;
  }

  /** Gives a channel a number, or (`number: null`) gives it back the list's. */
  async number(data) {
    const { entries, view } = await this.read(data), ids = idsOf(this.channel(entries, view, data)), n = data.number, numbers = {};
    if (n !== null && !(Number.isInteger(n) && n > 0 && n < 100000)) throw new UserError(T('The number goes from 1 to 99999', 'Il numero va da 1 a 99999'));
    for (const id of Object.keys(view.numbers || {})) if (!ids.includes(id) && view.numbers[id] !== n) numbers[id] = view.numbers[id];
    if (n) numbers[ids[0]] = n;
    await this.look(data, { numbers });
  }

  /** The other settings of a list: never full addresses or passwords. */
  settings(data) {
    const l = this.lists[this.find(data)], d = this.data.get(l.id), at = d && !d.error ? d.at : null;
    const host = (url) => { try { return new URL(url).host; } catch (e) { return url; } };
    return Promise.resolve({
      every: l.every === undefined ? usual(l) : l.every, agent: l.agent || '', login: l.type !== 'xtream' && !l.picks, guideSources: true, removeGuides: true, updated: at, checked: at, fresh: !(l.view && l.view.known), rules: l.rules || [],
      guides: l.guide ? guidesOf(l.guide).map((g) => ({ name: guideName(g, host), mine: true })) : !d ? [] : !d.guides.length ? this.guidesFor(l, d).map((g) => ({ name: 'WorldLiveTV: ' + guideName(g, host), mine: false })) : [{ name: d.guides.length === 1 ? T('From the list: ', 'Dalla lista: ') + host(d.guides[0]) : T('The list gives ', 'La lista ne indica ') + d.guides.length + (d.guides.length > MAX_GUIDES ? T(': using the ', ': uso le ') + MAX_GUIDES + T(' of the countries most in view', ' dei Paesi che si vedono di più') : ''), mine: false }],
    });
  }

  /** The list's rules, all together. */
  async rules(data) {
    const list = this.lists[this.find(data)];
    await this.replace(data, cleanList(Object.assign({}, list, { rules: cleanRules(data.rules, true) })));
  }

  /** The guides that can be chosen, by country, and whether they answer. */
  async guideSources(data) { return this.guideList.countries([].concat(...guidesOf(this.lists[this.find(data)].guide))); }

  async guideCheck(data) { return this.guideList.check(data.ids); }

  /** The chosen guides in place of those given by the list, or those again. */
  async guides(data) {
    const list = Object.assign({}, this.lists[this.find(data)]), host = (url) => { try { return new URL(url).host; } catch (e) { return url; } };
    let all = guidesOf(list.guide);
    if (data.remove) all = all.filter((g) => ![].concat(data.remove).includes(guideName(g, host)));
    else {
      const url = String(data.url || '').trim();
      if (!data.pick && !guidesOf(url).length) list.guide = '-'; // refused by cleanList
      for (const g of data.pick ? await this.guideList.addresses(data.pick) : guidesOf(url)) if (!all.some((x) => x.some((a) => g.includes(a)))) all.push(g);
      if (all.length > MAX_GUIDES) throw new UserError(T('At most ', 'Al massimo ') + MAX_GUIDES + T(' guides per list on the TV: remove one first', ' guide per lista sulla TV: prima togline una'));
    }
    if (list.guide !== '-') { if (all.length) list.guide = guidesText(all); else delete list.guide; }
    await this.replace(data, cleanList(list));
  }

  /** Takes a group, or a channel of `group`, to place `to` (-1 = to the end). */
  async place(data) {
    const { entries, view } = await this.read(data);
    const to = Number.isInteger(data.to) ? data.to : 0;
    if (typeof data.group !== 'string') {
      const keys = groupsOf(entries, null).map((g) => g.name);
      await this.look(data, { groups: data.reset ? [] : shortest(keys, placed(keys, view.groups, data.key, to)) });
      return;
    }
    const slot = '$' + data.group, channels = Object.assign({}, view.channels);
    const keys = baseOrder(this.group(entries, view, data).entries, this.lcn.table(view.sort)).map((e) => e.id);
    channels[slot] = data.reset ? [] : shortest(keys, placed(keys, channels[slot], data.key, to));
    await this.look(data, { channels });
  }

  /** Starting order of the channels: `list` or an LCN, such as `lcn:it/lazio`. It removes the
  manual one. */
  async sort(data) {
    if (isLcn(data.sort)) await this.lcn.update();
    await this.look(data, { sort: data.sort, channels: {} });
  }

  async look(data, change) {
    const list = this.lists[this.find(data)];
    await this.replace(data, cleanList(Object.assign({}, list, { view: Object.assign({}, list.view, change) })));
  }

  /** `label`: what it is called in the history, if what changes is not enough. */
  async save(lists, label) {
    const before = this.lists, past = this.past.items;
    this.lists = lists;
    // A failure of the history must not prevent the edit.
    try { this.past.saved(before, lists, this.author, label); } catch (e) { this.past.items = past; }
    try { await this.changed(); } catch (e) {
      // Nobody saved it: back to before, so TV and phone agree.
      if (this.lists === lists) { this.lists = before; this.past.items = past; this.rev++; this.wake(); }
      throw e;
    }
    this.refresh();
  }

  // -------------------------------------------------- history (history.js)

  /** What is being asked about: a list or, without `id`, the order of them all. */
  pastOf(data) { return typeof data.id === 'string' ? this.lists[this.find(data)].id : ORDER; }

  async history(data) { return this.past.list(this.pastOf(data)); }

  async compare(data) {
    const of = this.pastOf(data);
    return this.past.compare(of, data.version, of === ORDER ? this.lists.map((l) => [l.id, l.name]) : look(this.lists[this.find(data)]));
  }

  /** Puts a version back, like any other edit: this one can be undone and is synced too. */
  async restore(data) {
    const of = this.pastOf(data), then = this.past.content(of, data.version);
    if (of === ORDER) {
      const ids = then.data.map((x) => x[0]), at = (l) => { const i = ids.indexOf(l.id); return i < 0 ? ids.length : i; };
      await this.save(this.lists.map((l, i) => [at(l), i, l]).sort((a, b) => a[0] - b[0] || a[1] - b[1]).map((x) => x[2]), then.label);
      return;
    }
    const all = this.lists.slice();
    all[this.find(data)] = Object.assign(cleanList(Object.assign({}, then.data, { id: of })), { changed: Date.now() });
    await this.save(all, then.label);
  }

  /** Gives a version a name, and so it stays; empty removes it. */
  async keepVersion(data) {
    const past = this.past.items;
    this.past.name(this.pastOf(data), data.version, data.name);
    try { await this.changed(); } catch (e) { this.past.items = past; throw e; }
  }

  // ------------------------------------------------------------------ VPN

  /** Choice made for a target (`{}` = it follows what contains it). */
  ruleOf(target) {
    const r = this.vpn.rule(target);
    return r ? { vpn: r.vpn } : {};
  }

  /** Targets of a channel: the version, the channel, the group, the list. */
  wayOf(e) {
    // Catch-up goes the way of its channel; films that of their list.
    if (e.of) return this.wayOf(e.of);
    if (e.film) return ['s:' + e.list];
    const head = this.byId.get(this.heads.get(e.id)) || e;
    return ['c:' + head.id].concat(e === head ? [] : 'c:' + e.id, 'g:' + e.list + '/' + e.group, 's:' + e.list);
  }

  /** Data saving: `max` is a height, 0 for the lightest quality, `null` to turn it off. */
  async changeSaver(data) {
    const before = this.saver, max = cleanMax(data.max);
    if (max === before) return;
    this.saver = max;
    try { await this.changed(); } catch (e) {
      if (this.saver === max) { this.saver = before; this.rev++; this.wake(); }
      throw e;
    }
  }

  async saveVpn(data) {
    const before = this.vpn.data;
    this.vpn.set(data);
    try { await this.changed(); } catch (e) {
      if (this.vpn.data === data) { this.vpn.set(before); this.rev++; this.wake(); }
      throw e;
    }
    this.compose();
  }

  /** Edits from outside: `do` says which one. */
  async changeVpn(data) {
    const v = this.vpn, id = data.vpn, words = (k) => (typeof data[k] === 'string' ? data[k].slice(0, 200) : '');
    switch (data.do) {
      case 'add': await this.saveVpn(await v.added(data)); return;
      case 'remove': await this.saveVpn(v.removed(id)); return;
      case 'login': await this.saveVpn(v.edited(id, { username: words('username').trim(), password: words('password') })); return;
      case 'set': {
        const change = {};
        if (typeof data.block === 'boolean') change.block = data.block;
        if (typeof data.country === 'string') change.country = code(data.country);
        await this.saveVpn(v.edited(id, change));
        return;
      }
      case 'general': {
        const next = {};
        for (const k of ['on', 'auto']) if (typeof data[k] === 'boolean') next[k] = data[k];
        if ('everything' in data) next.everything = data.everything;
        await this.saveVpn(cleanVpn(Object.assign({}, v.data, next)));
        return;
      }
      case 'disconnect': v.disconnect(id); return;
      case 'test': await v.through(id, () => {}); return;
      case 'drop': await this.saveVpn(v.ruled(String(data.target), '', undefined)); return;
      case 'rule': {
        const list = this.lists[this.find(data)];
        let target = 's:' + list.id, label = list.name;
        if (data.of === 'group') { target = 'g:' + list.id + '/' + data.key; label = data.key || noGroup(); } else if (data.of === 'channel') {
          const { entries, view } = await this.read(data), e = this.group(entries, view, data).entries.find((x) => x.id === data.key);
          if (!e) throw new UserError(T('This channel is no longer there', 'Questo canale non c\'è più'));
          target = 'c:' + e.id;
          label = clean(e.name);
        }
        await this.saveVpn(v.ruled(target, label, data.inherit ? undefined : data.vpn || null));
        return;
      }
      default: throw new UserError(T('Invalid data', 'Dati non validi'));
    }
  }

  /** Like the server's `/tv/vpn`: the choice for a channel, from the remote control. */
  async channelVpn(e, of, change) {
    const route = this.wayOf(e), list = this.lists.find((l) => l.id === e.list);
    const levels = { channel: [0, clean(e.name)], group: [route.length - 2, e.group || noGroup()], playlist: [route.length - 1, list ? list.name : ''] };
    if (!Object.prototype.hasOwnProperty.call(levels, of)) throw new UserError(T('Invalid data', 'Dati non validi'));
    const [at, label] = levels[of], v = this.vpn, target = route[at];
    if (change) await this.saveVpn(change.inherit ? v.ruled(target, label, undefined) : v.picked(route, at, label, change.vpn || null, change.only === true));
    const idOf = (r) => { const p = v.chosen(r); return p ? p.id : null; };
    const why = v.reason(route), scopes = Object.keys(levels).map((k) => { const r = v.rule(route[levels[k][0]]); return { of: k, label: levels[k][1], own: !!r, vpn: r ? r.vpn : null }; });
    return {
      scopes, why: why ? { label: why.label, channel: why.target === route[0] } : null,
      enabled: v.data.on, editable: true, levels: Object.keys(levels), label, own: !!v.rule(target), vpn: idOf(route.slice(at)), inherited: idOf(route.slice(at + 1)),
      profiles: v.data.profiles.map((p) => ({ id: p.id, name: p.name, state: v.stateOf(p.id).state })),
    };
  }

  /**
   * A channel does not start: if it looks blocked by country it tries the VPNs of
   * that country, and remembers the one that works. Same rules as CountryRescue in
   * backend_core. It gives what to tell the viewer, or `null`.
   */
  async rescue(e) {
    const v = this.vpn, route = this.wayOf(e);
    if (!v.data.on || !v.data.auto || !v.data.profiles.length || v.decided(route)) return null;
    const vpns = v.data.profiles.map((p) => p.id + p.country).join(), before = this.sought.get(route[0]);
    if (before && before.vpns === vpns && Date.now() - before.at < AGAIN) return before.text;
    const kept = { vpns, at: Date.now(), text: null };
    this.sought.set(route[0], kept);
    kept.text = await this.seek(e, route).catch(() => null);
    return kept.text;
  }

  async seek(e, route) {
    const v = this.vpn, look = async (via) => this.located(e, via).then((at) => at.official || probe(at, via));
    let status = 0;
    try { await look(null); return null; } catch (error) { status = error.status || 0; }
    // One already marked like this in the list may also stay silent, instead of refusing.
    const marked = geoBlocked(e.name);
    if (status !== 451 && status !== 403 && !marked) return null;
    const what = marked ? T('The list marks it as blocked by country', 'La lista lo segna come bloccato per Paese') : status === 451 ? T('The source says it cannot be watched from this country', 'La sorgente dice che da questo Paese non si vede') : T('The source refuses the connection: it may be a block by country or an expired link', 'La sorgente rifiuta il collegamento: può essere un blocco per Paese o un link scaduto');
    const countries = countriesOf(e), right = v.data.profiles.filter((p) => countries.includes(p.country)).slice(0, MOST);
    if (!countries.length) return what + '.';
    if (!right.length) return what + T('. The channel seems to be from: ', '. Il canale sembra di: ') + countries.map(countryName).join(', ') + T('. You have no VPN there.', '. Non hai una VPN di lì.');
    let trouble = null;
    for (const p of right) {
      try {
        const works = await v.through(p.id, (via) => look(via).then(() => true, () => false));
        if (!works || v.decided(route)) continue;
        await this.saveVpn(v.ruled(route[0], clean((this.byId.get(route[0].slice(2)) || e).name), p.id, route));
        return T('It was blocked by country: now it goes through the VPN “', 'Era bloccato per Paese: adesso passa dalla VPN «') + p.name + T('”, and this will be remembered.', '», e me lo ricordo.');
      } catch (error) { trouble = error.message; }
    }
    return what + (trouble ? T('. The VPN did not connect: ', '. La VPN non si è collegata: ') + trouble : T('. It does not work from the VPN of the channel\'s country either.', '. Non va nemmeno dalla VPN del Paese del canale.'));
  }

  /**
   * Where a channel is: itself or, for WorldLiveTV, what its site answers now. `known`: the
   * last answer is good too.
   */
  async located(e, via, known) {
    if (!isWltv(e.url)) return e;
    if (known && e.at) return e.at;
    const found = await this.wltv.resolve(e.url, via), official = officialOf(found.url);
    this.compose();
    const headers = Object.assign({}, found.headers, e.headers), protection = drm.fromResolver(found.drm);
    const at = { url: found.url, headers: Object.keys(headers).length ? headers : null, kind: found.manifest || kindOf(found.url, -1), official, protection };
    const why = !official && impossible(at);
    if (why) throw Object.assign(new UserError(why), { refused: true });
    e.at = at;
    return e.at;
  }

  wake() {
    for (const w of [...this.waiting]) w();
  }

  /** Waits for `ready`, checked at every change; false if the time runs out. */
  until(ready, ms) {
    return new Promise((done) => {
      if (ready()) { done(true); return; }
      const end = (ok) => { clearTimeout(timer); this.waiting.delete(look); done(ok); };
      const look = () => { if (ready()) end(true); else if (!this.http || !this.http.listening) end(false); };
      const timer = setTimeout(() => end(false), ms);
      this.waiting.add(look);
    });
  }

  /** Notifies the TV's page and waits for it to have saved. */
  async changed() {
    const mine = ++this.rev;
    this.wake();
    if (!await this.until(() => this.savedRev >= mine, SAVE_TIMEOUT)) throw new UserError(T('The TV did not save the change: bring Palinsestra to the foreground and try again', 'La TV non ha salvato la modifica: porta Palinsestra in primo piano e riprova'));
  }

  remoteState() {
    return { rev: this.rev, lists: this.lists, history: this.past.items, devices: this.remote.devices, vpn: this.vpn.data, saver: this.saver, parental: this.parental.data, sync: this.personal.sync(), urls: this.remote.urls(), code: this.remote.code };
  }

  // -------------------------------------------------------------- requests

  handle(req, res) { return inLanguageOf(req, () => this.serve(req, res)); }

  async serve(req, res) {
    // The app's page is a file on the TV: to it this is another site. What protects is the token,
    // not the origin.
    res.setHeader('Access-Control-Allow-Origin', '*');
    res.setHeader('Access-Control-Allow-Headers', 'authorization, content-type, range');
    res.setHeader('Access-Control-Allow-Methods', 'GET, HEAD, POST, PUT, PATCH, DELETE');
    res.setHeader('Access-Control-Expose-Headers', 'x-final-url, date, content-range, content-length');
    if (req.method === 'OPTIONS') { res.statusCode = 204; res.end(); return; }
    try {
      const u = new URL(req.url, 'http://tv');
      if (this.away && u.pathname.startsWith(this.away.path)) { this.elsewhere(req, res, u.pathname.slice(this.away.path.length)); return; }
      const given = (req.headers.authorization || '').replace(/^bearer /i, '') || u.searchParams.get('token') || '';
      if (!sameText(given, this.token)) { reply(res, 401, { message: T('Invalid token', 'Token non valido') }); return; }
      await this.route(req, res, u);
    } catch (e) {
      if (res.headersSent) res.destroy();
      else reply(res, e.data ? e.status : e instanceof UserError ? 502 : 500, Object.assign({ message: e instanceof UserError ? e.message : T('Internal error', 'Errore interno') }, e.data));
    }
  }

  /** The page with Twitch's player (`GET /tv/twitch`), and the sign it gives that it is still open. */
  elsewhere(req, res, what) {
    const a = this.away;
    a.at = Date.now();
    if (req.method === 'POST' && what === '/here') { res.statusCode = 204; res.end(); return; }
    if (req.method !== 'GET' || what) { reply(res, 404, { message: T('Not found', 'Non trovato') }); return; }
    const nonce = crypto.randomBytes(16).toString('base64');
    playerHeaders(res, nonce, 'frame-src https://player.twitch.tv https://clips.twitch.tv; connect-src \'self\'; script-src https://player.twitch.tv \'nonce-' + nonce + '\'');
    res.end(twitch.twitchPage(a.kind, a.id, a.name, a.end, nonce));
  }

  /** The app's page has given way to that one: everything stays ready for when it comes back. */
  get awaited() { return !!this.away && Date.now() - this.away.at < AWAY; }

  async route(req, res, u) {
    const id = u.searchParams.get('id');
    const entry = () => { const e = this.byId.get(id) || this.items.get(id); if (!e) throw new UserError(T('Channel not found', 'Canale non trovato')); return e; };
    if (u.pathname.startsWith('/manage/')) { await this.manage(req, res, u.pathname.slice(8)); return; }
    if (await this.viewer(req, res, u)) return;
    switch (req.method + ' ' + u.pathname) {
      case 'POST /lists': {
        // A page left behind does not erase what arrived from outside: it will receive it from `GET
        // /remote`.
        const data = await body(req, 12000000);
        if (data.rev === this.rev) {
          this.lists = data.lists.map(cleanList);
          this.remote.devices = cleanDevices(data.devices);
          this.vpn.set(cleanVpn(data.vpn));
          this.saver = cleanMax(data.saver);
          this.past.set(data.history);
          this.parental.set(cleanParental(data.parental));
          this.remote.update().catch(() => {});
        }
        this.personal.set(data.personal);
        // The app was just opened: locked again.
        if (data.fresh === true) this.parental.lock('tv');
        if (data.load) this.refresh();
        reply(res, 200, {});
        return;
      }
      case 'POST /check': {
        const list = cleanList(await body(req));
        reply(res, 200, { count: (await this.check(list)).entries.length, list });
        return;
      }
      case 'POST /pair': await this.remote.startPairing(); reply(res, 200, this.remoteState()); return;
      case 'DELETE /pair': this.remote.stopPairing(); reply(res, 200, {}); return;
      case 'GET /remote': {
        await this.remote.update().catch(() => {});
        const seen = Number(u.searchParams.get('rev'));
        if (seen === this.rev) { this.savedRev = seen; this.wake(); }
        let gone = false;
        res.on('close', () => { gone = true; this.wake(); });
        await this.until(() => gone || this.rev !== seen, POLL);
        if (!gone) reply(res, 200, this.remoteState());
        return;
      }
      case 'GET /parental': reply(res, 200, { state: this.parental.state('tv') || null }); return;
      case 'POST /parental/unlock': reply(res, 200, await this.unlock('tv', await body(req))); return;
      case 'POST /parental/lock': this.parental.lock('tv'); reply(res, 200, {}); return;
      case 'GET /v1/parental': reply(res, 200, await this.parentalRules('tv')); return;
      case 'PATCH /v1/parental': reply(res, 200, await this.parentalRules('tv', await body(req, 4000000))); return;
      case 'GET /tv/channels':
        if (!this.answer) { reply(res, 503, { message: T('The lists are loading', 'Le liste si stanno caricando') }); return; }
        // Asked every few seconds while a list is awaited: what the page already has is not sent, nor drawn, again.
        if (u.searchParams.get('have') === String(this.made)) { reply(res, 200, { same: true }); return; }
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
      case 'GET /tv/guide-state':
        reply(res, 200, { sources: this.guideCount, loading: !!this.loading, logos: this.logosAt });
        return;
      case 'GET /tv/guide': {
        const out = {}, from = Date.parse(u.searchParams.get('from')), to = Date.parse(u.searchParams.get('to'));
        for (const one of (u.searchParams.get('ids') || '').split(',').slice(0, 50)) {
          const e = this.byId.get(one);
          if (e) out[one] = between(this.programmes.get(e.tvgId.toLowerCase()), e.shift, from, to);
        }
        reply(res, 200, out);
        return;
      }
      case 'GET /tv/source': {
        // Just restarted, the lists will arrive shortly.
        for (let i = 0; i < 150 && !this.answer && this.loading; i++) await new Promise((done) => setTimeout(done, 100));
        const e = this.need(entry());
        if (e.official) { reply(res, 200, { official: e.official }); return; }
        if (isWltv(e.url)) { await this.worldSource(res, e, u.searchParams.get('failed')); return; }
        const closed = impossible(e);
        if (closed) { reply(res, 200, { refused: closed + '.' }); return; }
        // The page says how many times it did not start: it may be blocked here.
        let note = u.searchParams.get('failed') ? await this.rescue(e) || this.vpn.trouble(this.wayOf(e)) : null;
        if (!e.kind) {
          const look = async () => { e.kind = await probe(e, await this.vpn.via(this.wayOf(e))); };
          try { await look(); } catch (error) {
            const before = this.vpn.data;
            note = note || await this.rescue(e);
            if (this.vpn.data === before) throw note ? new UserError(note) : error;
            await look();
          }
          if (impossible(e)) { reply(res, 200, { refused: impossible(e) + '.' }); return; }
        }
        const via = await this.vpn.via(this.wayOf(e));
        await this.lookForHlg(e, e, via);
        reply(res, 200, await this.lighter(this.whereIs(e, e, via, note), e, via));
        return;
      }
      case 'GET /tv/youtube': {
        // The identifier of a channel whose link only has a name: asked when it is opened.
        const official = { user: u.searchParams.get('user'), name: u.searchParams.get('name') }, found = await this.youtube.channelOf(official, u.searchParams.get('title') || '');
        if (found) reply(res, 200, { id: found }); else reply(res, 404, { message: T('Not found', 'Non trovato') });
        return;
      }
      case 'GET /tv/twitch': {
        // The page is asked for here and opened at an address of its own, without the token: Twitch's
        // script runs in it.
        const kind = u.searchParams.get('kind');
        if (!twitch.playable(kind, id)) { reply(res, 404, { message: T('Not found', 'Non trovato') }); return; }
        const page = 'twitch/' + crypto.randomBytes(16).toString('hex');
        this.away = { path: '/' + page, at: Date.now(), kind, id, name: u.searchParams.get('name') || '', end: Math.min(2e9, Math.max(0, Math.floor(Number(u.searchParams.get('end'))) || 0)) };
        reply(res, 200, { page });
        return;
      }
      case 'GET /youtube': {
        const kind = u.searchParams.get('kind'), nonce = crypto.randomBytes(16).toString('base64');
        if (!playable(kind, id)) { reply(res, 404, { message: T('Not found', 'Non trovato') }); return; }
        playerHeaders(res, nonce, 'frame-src https://www.youtube.com; script-src \'nonce-' + nonce + '\'');
        res.end(playerPage(kind, id, nonce));
        return;
      }
      case 'GET /tv/link': {
        // The lists belong to whoever uses the TV: the provider's links are visible. `final` is the
        // address after the redirects: known if the channel went through here, or by asking for it
        // with `follow` (it opens the connection and closes it).
        const head = u.searchParams.get('channel'), one = this.byId.get(head);
        if (!one) throw new UserError(T('Channel not found', 'Canale non trovato'));
        this.need(one);
        const asked = this.byId.get(u.searchParams.get('follow'));
        if (asked) this.need(asked);
        if (asked) {
          const via = await this.vpn.via(this.wayOf(asked)), to = await this.located(asked, via);
          const up = await open(to.url, { headers: to.headers || {}, via });
          asked.finalUrl = up.finalUrl;
          up.destroy();
        }
        const all = [...this.heads].filter(([, of]) => of === head).map(([v]) => this.byId.get(v)).filter(Boolean);
        reply(res, 200, {
          provider: true,
          versions: (all.length ? all : [one]).map((e) => {
            const final = e.finalUrl && e.finalUrl !== new URL(e.url).href ? e.finalUrl : undefined;
            return { id: e.id, name: clean(e.name), followed: !!e.finalUrl, url: e.url, hidden: coverLink(e.url), final, finalHidden: final && coverLink(final) };
          }),
        });
        return;
      }
      case 'GET /tv/vpn': reply(res, 200, await this.channelVpn(this.byId.get(u.searchParams.get('channel')) || entry(), u.searchParams.get('of') || 'channel')); return;
      case 'PUT /tv/vpn': reply(res, 200, await this.channelVpn(this.byId.get(u.searchParams.get('channel')) || entry(), u.searchParams.get('of') || 'channel', await body(req))); return;
      case 'HEAD /fetch': case 'GET /fetch': await this.fetch(req, res, this.watched(res, entry()), u); return;
      case 'POST /license': await this.license(req, res, this.need(entry())); return;
      case 'GET /relay': await this.relay(req, res, this.watched(res, entry()), id, u.searchParams.get('u'), { max: u.searchParams.has('max') ? cleanMax(Number(u.searchParams.get('max'))) : null, direct: u.searchParams.has('direct') }); return;
      default: reply(res, 404, { message: T('Not found', 'Non trovato') });
    }
  }

  // ------------------------------------------ favourites, catch-up, films

  /** The version that can be replayed; `null` if there is none. */
  replayOf(versions) { return versions.find((v) => v.archive && !v.protection && !v.official && catchupUrl(v.url, v.archive, 1, 2, 3)) || null; }

  /** The channel `id` and its versions, as the page knows them. */
  versionsOf(id) {
    const head = this.byId.get(this.heads.get(id) || id);
    if (!head) throw new UserError(T('Channel not found', 'Canale non trovato'));
    const all = [...this.heads].filter(([, of]) => of === head.id).map(([v]) => this.byId.get(v));
    return [head].concat(all.filter((v) => v && v !== head));
  }

  /** The same requests as the server's. True if it was one of them. */
  async viewer(req, res, u) {
    const q = (k) => u.searchParams.get(k) || '', part = u.pathname.slice(1).split('/').map(decodeURIComponent);
    const films = part[0] === 'tv' && part[1] === 'films' && KINDS.includes(part[2]);
    if (req.method === 'GET' && films) {
      if (part.length === 3) reply(res, 200, await this.films.page(part[2], { category: q('category'), q: q('q'), sort: q('sort'), offset: q('offset'), limit: q('limit') }));
      else if (part[3] === 'categories') reply(res, 200, await this.films.categories(part[2]));
      else {
        await this.openFilm(part[2], part[3]);
        reply(res, 200, await this.films.details(part[2], part[3]));
      }
      return true;
    }
    if (req.method === 'GET' && part[0] === 'v1' && part[1] === 'channels' && part[3] === 'guide') {
      const all = this.versionsOf(part[2]);
      this.need(all[0]);
      reply(res, 200, await this.guideOf(all, Date.parse(q('from')), Date.parse(q('to'))));
      return true;
    }
    switch (req.method + ' ' + u.pathname) {
      case 'GET /sync': reply(res, 200, this.sharedState()); return true;
      case 'PUT /sync': {
        const data = await body(req, 1000000), saved = this.personal.save(data.rev, data.state, (id) => this.whoIs(id));
        reply(res, saved ? 200 : 409, Object.assign(this.sharedState(), { keep: this.personal.sync() }));
        return true;
      }
      case 'GET /viewing': reply(res, 200, this.viewed()); return true;
      case 'POST /viewing': {
        this.personal.merge(await body(req, 4000000));
        reply(res, 200, Object.assign(this.viewed(), { keep: this.personal.viewing() }));
        return true;
      }
      case 'GET /v1/search': reply(res, 200, this.search(q('q'))); return true;
      case 'GET /tv/replay': reply(res, 200, await this.replay(q('channel'), Number(q('start')), Number(q('end')), q('failed'))); return true;
      case 'GET /tv/film': reply(res, 200, await this.film(q('kind'), q('id'), q('format'), q('series'), q('failed'))); return true;
      default: return false;
    }
  }

  /** Who a favourite is, to find it again. */
  whoIs(id) { const e = this.byId.get(id); return e ? [certain(e), e.plain || ''] : null; }

  /**
   * Favourites and reminders. A list may move a channel to another group, or be removed and added
   * again: then the identifier is another, and the channel is looked for by what it is. One that is
   * only hidden, or in a list that is off or does not load, stays as it is.
   */
  sharedState() {
    const { rev, state, who } = this.personal.sync(), favorites = {};
    const lost = new Set();
    for (const name of Object.keys(state.favorites)) for (const id of state.favorites[name]) if (who[id] && !this.byId.has(id)) lost.add(id);
    const found = new Map();
    if (lost.size && this.answer && this.lists.every((l) => !l.off && this.data.has(l.id) && !this.data.get(l.id).error)) {
      for (const l of this.lists) for (const e of this.data.get(l.id).entries) for (const v of e.variants || [e]) lost.delete(v.id);
      const bySure = new Map(), byName = new Map();
      if (lost.size) for (const e of this.byId.values()) {
        const head = this.heads.get(e.id) || e.id, sure = certain(e);
        if (sure && !bySure.has(sure)) bySure.set(sure, head);
        if (e.plain) byName.set(e.plain, byName.has(e.plain) && byName.get(e.plain) !== head ? null : head);
      }
      for (const id of lost) { const to = (who[id][0] && bySure.get(who[id][0])) || (!who[id][0] && byName.get(who[id][1])); if (to) found.set(id, to); }
    }
    const now = (id) => found.get(id) || this.heads.get(id) || id;
    for (const name of Object.keys(state.favorites)) favorites[name] = [...new Set(state.favorites[name].map(now))];
    return { rev, state: Object.assign({}, state, { favorites }) };
  }

  /** From the phone: a channel among the favourites, or no longer. */
  async favorite(data) {
    const { entries, view } = await this.read(data), e = this.channel(entries, view, data), ids = idsOf(e), head = this.heads.get(e.id) || e.id;
    const { rev, state } = this.sharedState(), names = Object.keys(state.favorites);
    for (const n of names) state.favorites[n] = state.favorites[n].filter((id) => id !== head && !ids.includes(id));
    if (data.on) { const n = names[0] || T('Favourites', 'Preferiti'); state.favorites[n] = (state.favorites[n] || []).concat(head); }
    this.personal.save(rev, state, (id) => this.whoIs(id));
    await this.changed();
  }

  /** What has been watched, without what parental control blocks. */
  viewed() {
    const all = this.personal.viewing(), list = (v) => String(v.seriesId || v.id).split('.')[0];
    for (const k of Object.keys(all)) all[k] = all[k].filter((v) => !this.locksFilm(list(v), v.category || ''));
    return all;
  }

  /** Programmes of a channel, past ones included: what the guide does not have is asked of an Xtream Codes server. */
  async guideOf(all, from, to) {
    const e = all[0], own = between(this.programmes.get(e.tvgId.toLowerCase()), e.shift, from, to), replay = this.replayOf(all);
    if (!replay || replay.archive.mode !== 'xtream') return own;
    let kept = this.pastGuides.get(replay.id);
    if (!kept || Date.now() - kept.at > 10 * 60000) {
      const list = this.lists.find((l) => l.id === replay.list), login = list && loginOf(list);
      kept = { at: Date.now(), list: [] };
      if (login) try { kept.list = await xtream.past(login, replay.url, { via: await this.vpn.via(this.wayOf(replay)), headers: replay.headers || {} }); } catch (error) { /* the guide alone */ }
      if (this.pastGuides.size >= 20) this.pastGuides.delete(this.pastGuides.keys().next().value);
      this.pastGuides.set(replay.id, kept);
    }
    // Where the guide begins it is the guide that counts.
    const start = own.length ? Date.parse(own[0].start) : Infinity;
    return between(kept.list.filter((p) => p.stop <= start), 0, from, to).concat(own);
  }

  /** Programmes still to come, or on now, whose title has every word of `text`. */
  search(text) {
    const wanted = text.toLowerCase().split(/\s+/).filter(Boolean), now = Date.now(), out = [], fits = new Map();
    if (text.trim().length < 2) throw new UserError(T('Type at least two letters', 'Scrivi almeno due lettere'));
    for (const e of this.byId.values()) {
      if ((this.heads.get(e.id) || e.id) !== e.id || !e.tvgId || this.locks(e)) continue;
      const id = e.tvgId.toLowerCase();
      if (!fits.has(id)) fits.set(id, (this.programmes.get(id) || []).filter((p) => { const title = p.title.toLowerCase(); return wanted.every((w) => title.includes(w)); }));
      if (fits.get(id).length) for (const p of between(fits.get(id), e.shift, now, Infinity)) out.push(Object.assign(p, { channelId: e.id, channel: clean(e.name) }));
    }
    const seen = new Set();
    return out.sort((a, b) => (a.start < b.start ? -1 : a.start > b.start ? 1 : 0))
      // A channel that is in several groups only once.
      .filter((p) => { const key = p.channel + '\n' + p.start; return !seen.has(key) && !!seen.add(key); }).slice(0, 100);
  }

  /** Makes of an address with an end something `relay` can open, and says where it is. */
  async item(e, failed) {
    e.id = 'i' + crypto.createHash('sha1').update(e.url).digest('hex').slice(0, 20);
    this.items.delete(e.id);
    if (this.items.size >= 20) this.items.delete(this.items.keys().next().value);
    this.items.set(e.id, e);
    const note = failed ? (e.of && await this.rescue(e.of)) || this.vpn.trouble(this.wayOf(e)) : null, via = await this.vpn.via(this.wayOf(e));
    if (!e.kind) e.kind = await probe(e, via);
    return this.whereIs(e, e, via, note);
  }

  /** A programme already on air, from the source's archive: `start` and `end` in Unix seconds. */
  async replay(id, start, end, failed) {
    const all = this.versionsOf(id), e = this.replayOf(all), now = Date.now();
    this.need(all[0]);
    if (!(start >= 0 && end > start && end - start <= 86400)) throw new UserError(T('Invalid data', 'Dati non validi'));
    if (!e || !canReplay(e.archive, start * 1000, now)) throw new UserError(T('No longer (or not yet) in the archive', 'Non è più (o non ancora) in archivio'));
    const url = catchupUrl(e.url, e.archive, start, end, Math.floor(now / 1000));
    return this.item({ of: e, name: e.name, url, headers: e.headers, kind: kindOf(url, -1), list: e.list, group: e.group }, failed);
  }

  /** The title; throws if it is not there or may not be seen. */
  async openFilm(kind, id) {
    const t = await this.films.title(kind, id);
    if (this.locksFilm(t.list, t.category)) throw new LockedError();
    return t;
  }

  /** A film, or an episode of `series`. */
  async film(kind, id, format, series, failed) {
    if (!KINDS.includes(kind)) throw new UserError(T('Invalid data', 'Dati non validi'));
    const { category } = await this.openFilm(kind, kind === 'series' ? series : id);
    const url = this.films.url(kind, id, format), [inner] = this.films.inner(id), { headers } = await inner.way();
    return this.item({ film: true, category, name: '', url, headers: Object.keys(headers).length ? headers : null, kind: format === 'm3u8' ? 'hls' : format === 'ts' ? 'ts' : 'file', list: inner.id }, failed);
  }

  /** The channel of a response that stops if it is blocked meanwhile. */
  watched(res, e) {
    this.need(e);
    this.watching.set(res, e);
    res.on('close', () => this.watching.delete(res));
    return e;
  }

  /** `GET /tv/source` of a WorldLiveTV channel: its site is asked every time, addresses expire. */
  async worldSource(res, e, failed) {
    let note = failed ? await this.rescue(e) || this.vpn.trouble(this.wayOf(e)) : null, via, at;
    const look = async () => { via = await this.vpn.via(this.wayOf(e)); at = await this.located(e, via); if (!at.official && !at.kind) at.kind = await probe(at, via); };
    try { await look(); } catch (error) {
      // Retrying is pointless: the page says why right away.
      if (error.refused || error.code === 'other_addon') { reply(res, 200, { refused: error.message + '.' }); return; }
      const before = this.vpn.data;
      note = note || await this.rescue(e);
      if (this.vpn.data === before) throw note ? new UserError(note) : error;
      await look();
    }
    if (at.official) { reply(res, 200, { official: at.official }); return; }
    if (impossible(at)) { reply(res, 200, { refused: impossible(at) + '.' }); return; }
    await this.lookForHlg(e, at, via);
    reply(res, 200, await this.lighter(this.whereIs(e, at, via, note), at, via));
  }

  /**
   * With data saving, an HLS channel with several qualities: the TV's player cannot be told which
   * one to take, so it gets a main playlist with only those allowed. The pieces still come straight
   * from the source, if they could before.
   */
  async lighter(where, at, via) {
    if (this.saver === null || at.kind !== 'hls' || where.fetch || where.refused) return where;
    let choices = 0;
    try {
      const up = await open(at.url, { headers: at.headers || {}, via }), late = setTimeout(() => up.destroy(new Error('late')), 8000);
      try { choices = limited(unpacked(await whole(up)).toString('utf8'), this.saver).choices; } finally { clearTimeout(late); }
    } catch (e) { return where; } // the player will say why
    if (choices < 2) return where;
    const limit = where.relay + '&max=' + this.saver, here = 'http://127.0.0.1:' + this.http.address().port + '/';
    return Object.assign(where, { all: where.relay, relay: limit, url: here + limit + (where.url === at.url ? '&direct=1' : '') });
  }

  /** An HLG channel goes through here, so that the TV does not keep leaving HDR: see hlg.js. */
  async lookForHlg(e, at, via) {
    if (at.hlg !== undefined || at.kind !== 'hls' || at.protection || !hlg.maybe(e.name, at.url)) return;
    try { at.hlg = hlg.inPlaylist((await readAll(at.url, { headers: at.headers || {}, via, timeout: 4000, max: 1000000 })).toString('utf8')); } catch (error) { /* asked again the next time */ }
  }

  /**
   * How the page opens a channel. DASH and the protected ones are read by the page's own player,
   * which asks for every piece here (`fetch`) and for the licence (`license`).
   */
  whereIs(e, at, via, note) {
    const query = 'id=' + e.id + '&token=' + this.token, relay = 'relay?' + query, out = { note, vpn: via ? via.id : null, kind: at.kind, relay };
    if (at.kind === 'dash' || (at.protection && at.kind === 'hls')) {
      e.jar = new Map();
      return Object.assign(out, { url: at.url, fetch: 'fetch?' + query, license: 'license?' + query, drm: at.protection ? drm.forPage(at.protection) : undefined });
    }
    if (at.kind === 'smooth') {
      if (this.vpn.data.on && this.vpn.chosen(this.wayOf(e))) return { refused: T('It is a Smooth Streaming channel, and on the TV it cannot go through the VPN', 'È un canale Smooth Streaming, e sulla TV non può passare dalla VPN') + '.' };
      out.note = note || T('It is a Smooth Streaming channel: not every TV reads it', 'È un canale Smooth Streaming: non tutte le TV lo leggono') + '.';
    }
    // The TV's player cannot send headers of its own: then it goes through here.
    const through = at.headers || at.hlg || multicast.isMulticast(at.url) || (this.vpn.data.on && this.vpn.chosen(this.wayOf(e)));
    return Object.assign(out, { url: through ? 'http://127.0.0.1:' + this.http.address().port + '/' + relay : at.url });
  }

  /** `/fetch?u=…&t=manifest|media`: a piece for the page's player, just as it arrives (still encrypted). */
  async fetch(req, res, e, u) {
    const hold = tiedTo(res);
    const via = await this.vpn.via(this.wayOf(e)), at = await this.located(e, via, true), manifest = u.searchParams.get('t') === 'manifest';
    const headers = drm.mergeHeaders(at.headers, manifest ? at.manifestHeaders : at.streamHeaders, req.headers.range ? { Range: req.headers.range } : null);
    let up;
    try { up = await open(u.searchParams.get('u') || '', { method: req.method, headers, via, jar: e.jar, hold }); } catch (error) { reply(res, error.status || 502, { message: error.message }); return; }
    if (manifest && !e.finalUrl) e.finalUrl = up.finalUrl;
    res.statusCode = up.statusCode;
    res.setHeader('X-Final-Url', encodeURIComponent(up.finalUrl));
    res.setHeader('Cache-Control', 'no-store');
    for (const h of ['content-type', 'content-range', 'accept-ranges', 'date', 'last-modified']) if (up.headers[h]) res.setHeader(h, up.headers[h]);
    if (!manifest || req.method === 'HEAD') {
      if (up.headers['content-length']) res.setHeader('Content-Length', up.headers['content-length']);
      // Some sites compress even if nobody asks: the browser opens it.
      if (up.headers['content-encoding']) res.setHeader('Content-Encoding', up.headers['content-encoding']);
      up.on('error', () => res.destroy());
      up.on('aborted', () => res.destroy());
      up.pipe(res);
      return;
    }
    const text = unpacked(await whole(up));
    if (at.protection && drm.keysNotPublished(at.protection, text.toString('latin1'))) {
      reply(res, 403, { refused: T('The playlist has decryption keys that the broadcaster did not publish: Palinsestra does not use them', 'La playlist contiene chiavi che chi trasmette non ha pubblicato: Palinsestra non le usa') + '.' });
      return;
    }
    res.end(text);
  }

  /** `POST /license`: delivers the TV's DRM module's request to the licence server, and brings back the answer. */
  async license(req, res, e) {
    const data = await body(req, 2000000), via = await this.vpn.via(this.wayOf(e)), at = await this.located(e, via, true);
    // Nothing in the list: the address of the licence may be in the manifest.
    const config = drm.configFor(at.protection, data.system);
    if (!config) throw new UserError(T('The licence address for the DRM used by this channel is missing', 'Manca l\'indirizzo della licenza per il DRM usato da questo canale'));
    const bytes = (k) => Buffer.from(String(data[k] || ''), 'base64');
    const ask = drm.licenseRequest(config, { bytes: bytes('challenge'), init: bytes('init'), session: String(data.session || ''), kid: String(data.kid || ''), headers: data.headers }, String(data.url || ''), at.headers);
    let answer;
    try { answer = unpacked(await whole(await open(ask.url, { method: ask.method, headers: ask.headers, body: ask.body, via, jar: e.jar }))); } catch (error) { reply(res, error.status || 502, { message: error.message }); return; }
    const licence = drm.licenseFrom(config, answer);
    res.setHeader('Content-Type', 'application/octet-stream');
    res.setHeader('Cache-Control', 'no-store');
    res.end(licence);
  }

  /**
   * "Manage" on the TV: the same operations as the page for the phone, plus
   * what is only done from here (devices, VPN from an address).
   */
  async manage(req, res, action) {
    if (action !== 'state') this.gate(action, 'tv');
    if (req.method === 'POST' && LOOKS.includes(action)) { reply(res, 200, await this[action](await body(req))); return; }
    if (req.method === 'POST') {
      const data = await body(req);
      if (action === 'unpair') await this.remote.setDevices(this.remote.devices.filter((d) => data.id && !d.hash.startsWith(data.id)));
      else if (CHANGES.includes(action)) {
        if (action === 'vpn' && data.do === 'add' && data.url) data.config = await this.vpnFile(String(data.url));
        await this.remote.run(action, data);
      } else { reply(res, 404, { message: T('Not found', 'Non trovato') }); return; }
    } else if (action !== 'state') { reply(res, 404, { message: T('Not found', 'Non trovato') }); return; }
    reply(res, 200, Object.assign(this.state(), { devices: this.remote.devices.map((d) => ({ id: d.hash.slice(0, 16), name: d.name, app: !!d.app })) }));
  }

  /** A VPN's file from a web address: TV apps do not read USB sticks. */
  async vpnFile(url) {
    const text = (await readAll(url, { via: await this.vpn.via([]), max: 200000 })).toString('utf8');
    if (/^\s*</.test(text)) throw new UserError(T('At this address there is a page, not the VPN file', 'A questo indirizzo c\'è una pagina, non il file della VPN'));
    return text;
  }

  /** `GET /logo?id=…`: only the logos of the channels in the list. */
  async logo(req, res) {
    const u = new URL(req.url, 'http://tv');
    let gone = false;
    res.on('close', () => { gone = true; });
    try {
      if (!sameText(u.searchParams.get('token') || '', this.token)) { reply(res, 401, { message: T('Invalid token', 'Token non valido') }); return; }
      const e = u.pathname === '/logo' && this.byId.get(u.searchParams.get('id')), poster = u.pathname === '/poster' && u.searchParams.get('u');
      const places = e ? this.logosOf(e) : poster ? [poster] : [], way = e ? this.wayOf(e) : ['s:' + u.searchParams.get('list')];
      if (!places.length) { reply(res, 404, { message: T('Not found', 'Non trovato') }); return; }
      let found = null;
      for (let i = 0; !found; i++) {
        try { found = await this.logos.get(places[i], () => this.vpn.via(way), () => !gone); } catch (e) { if (gone || i + 1 >= places.length) throw e; }
      }
      const { type, bytes } = found;
      res.setHeader('Content-Type', type);
      // The page measures its colours (see isDark in tv/ui/tv.js).
      res.setHeader('Access-Control-Allow-Origin', '*');
      res.setHeader('Cache-Control', 'private, max-age=86400');
      // An SVG can contain scripts: opened on its own it must not be able to run them.
      res.setHeader('Content-Security-Policy', 'default-src \'none\'; style-src \'unsafe-inline\'; sandbox');
      res.setHeader('X-Content-Type-Options', 'nosniff');
      res.end(bytes);
    } catch (e) { if (!gone) reply(res, 502, { message: T('Logo not available', 'Logo non disponibile') }); }
  }

  /** Relays a stream with its headers; HLS playlists are rewritten. */
  async relay(req, res, e, id, part, { max, direct }) {
    const hold = tiedTo(res);
    const via = await this.vpn.via(this.wayOf(e)), entry = await this.located(e, via, true);
    if (!part && multicast.isMulticast(entry.url)) { await multicast.relay(entry.url, res); return; }
    const headers = Object.assign({}, entry.headers);
    if (req.headers.range && (part || entry.kind === 'file')) headers.Range = req.headers.range;
    const up = await open(part || entry.url, { headers, via, hold });
    if (!part) e.finalUrl = up.finalUrl;
    const type = up.headers['content-type'] || (entry.kind === 'ts' ? 'video/mp2t' : 'application/octet-stream');
    const first = await firstChunk(up);
    if (/mpegurl/i.test(type) || first.toString('latin1', 0, 12).replace(/^\xef\xbb\xbf/, '').startsWith('#EXTM3U')) {
      const link = (uri) => {
        let full;
        try { full = new URL(uri, up.finalUrl); } catch (e) { return uri; }
        if (direct) return full.href;
        return /^https?:$/.test(full.protocol) ? 'relay?id=' + id + '&token=' + this.token + '&u=' + encodeURIComponent(full.href) : uri;
      };
      const all = unpacked(await whole(up)).toString('utf8');
      const text = (max === null ? all : limited(all, max).text).split(/\r?\n/).map((l) => {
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
    // The header of the MP4 pieces: it says what to correct in the ones that follow.
    if (part && first.toString('latin1', 4, 8) === 'ftyp' && Number(up.headers['content-length']) < 200000) {
      const init = await whole(up), found = hlg.learn(init, entry.hlg);
      if (found) entry.pairs = found;
      if (up.headers['content-range']) res.setHeader('Content-Range', up.headers['content-range']);
      res.end(found ? hlg.replace(init, found) : init);
      return;
    }
    for (const h of ['content-length', 'content-range', 'accept-ranges']) if (up.headers[h]) res.setHeader(h, up.headers[h]);
    up.on('error', () => res.destroy());
    up.on('aborted', () => res.destroy());
    (part && entry.pairs ? up.pipe(hlg.steady(entry.pairs)) : up).pipe(res);
  }
}

/** Why a channel can never be seen on this TV; `null` if it is worth trying. */
function impossible(at) {
  const kind = at.kind || '';
  // Only the TV's player might read it, and it does neither licences nor headers.
  if (kind === 'smooth' && (at.protection || at.headers)) return T('It is a Smooth Streaming channel, and the TV cannot open it with a protection or headers of its own', 'È un canale Smooth Streaming, e la TV non può aprirlo con una protezione o intestazioni proprie');
  if (/^(rts|rtmp|mms|srt)/.test(kind)) return T('It is broadcast with ', 'È trasmesso con ') + kind.toUpperCase() + T(', which the TV does not read', ', che la TV non legge');
  return at.protection ? drm.impossible(at.protection) : null;
}

const LARGEST = 30 * 1024 * 1024;

/** A whole text, never a stream. */
function whole(up) {
  return new Promise((done, failed) => {
    const parts = [];
    let size = 0;
    up.on('data', (c) => { size += c.length; if (size > LARGEST) { up.destroy(); failed(new UserError(T('Playlist too large', 'Playlist troppo grande'))); } else parts.push(c); });
    up.on('end', () => done(Buffer.concat(parts)));
    up.on('error', failed);
    up.on('aborted', () => failed(new UserError(T('Stream interrupted', 'Flusso interrotto'))));
    up.resume();
  });
}

/** Some sites compress even if nobody asks. */
function unpacked(data) {
  if (data[0] !== 0x1f || data[1] !== 0x8b) return data;
  try { return zlib.gunzipSync(data, { maxOutputLength: LARGEST }); } catch (error) { throw new UserError(T('The site sends an unreadable playlist', 'Il sito manda una playlist illeggibile')); }
}

/** First piece of a response, put back in its place: whoever reads later finds it again. */
function firstChunk(up) {
  return new Promise((done, failed) => {
    const stop = (text) => { clearTimeout(timer); up.destroy(); failed(new UserError(text)); };
    const timer = setTimeout(() => stop(T('The channel sends nothing', 'Il canale non manda niente')), 15000);
    const look = () => {
      const c = up.read();
      if (!c) return;
      clearTimeout(timer);
      up.removeListener('readable', look);
      up.removeListener('end', end);
      up.unshift(c);
      done(c);
    };
    const end = () => stop(T('The channel sends nothing', 'Il canale non manda niente'));
    up.on('readable', look);
    up.once('end', end);
    up.once('error', () => stop(T('Channel unreachable', 'Canale non raggiungibile')));
  });
}

/** Format of a channel the address does not tell: look at how it begins. */
async function probe(entry, via) {
  const up = await open(entry.url, { headers: entry.headers || {}, via });
  entry.finalUrl = up.finalUrl;
  const type = (up.headers['content-type'] || '').toLowerCase();
  const first = await firstChunk(up);
  up.destroy();
  if (type.includes('mpegurl') || first.toString('latin1', 0, 12).includes('#EXTM3U')) return 'hls';
  const start = first.toString('utf8', 0, 4000);
  if (type.includes('dash+xml') || /<MPD[\s>]/.test(start)) return 'dash';
  if (/<SmoothStreamingMedia[\s>]/.test(start) || start.replace(/\0/g, '').includes('<SmoothStreamingMedia')) return 'smooth';
  if (first.toString('latin1', 0, 3) === 'FLV') return 'flv';
  if (type.includes('html')) throw new UserError(T('The site does not send a channel the TV can open', 'Il sito non manda un canale che la TV possa aprire'));
  if (up.headers['content-length']) return 'file';
  return first[0] === 0x47 || type.includes('mp2t') ? 'ts' : 'other';
}

module.exports = { LocalServer, bestGuides, loadList, cleanList };
