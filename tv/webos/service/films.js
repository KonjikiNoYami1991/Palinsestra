// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Films and series of the Xtream Codes lists. Same rules as xtream_catalog.dart and
// xtream_media.dart in library_core, but a TV has little memory: the catalogue, which may have a
// hundred thousand titles, is read from the network one title at a time and written to a file. In
// memory there are only a few numbers per title, and only while someone is looking at it.
'use strict';
const { T } = require('./lang');
const crypto = require('crypto');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { read, readAll, UserError } = require('./http');
const { writable } = require('./logos');
const { php, text, int } = require('./xtream');

const VERSION = 1, OLD = 30 * 86400000, MOST = 250000, RETRY = 60000, IDLE = 5 * 60000;
const MAX_LIST = 256 * 1024 * 1024, MAX_DETAILS = 16 * 1024 * 1024, MAX_ITEM = 1024 * 1024;
// Numbers kept of each title: where it is in the file, its identifier, category, date and rating.
const FIELDS = 6, AT = 0, SIZE = 1, ID = 2, CATEGORY = 3, ADDED = 4, RATING = 5, NONE = 0xffffffff;
const ACTIONS = { movie: ['get_vod_categories', 'get_vod_streams'], series: ['get_series_categories', 'get_series'] };

const image = (v) => { const s = text(Array.isArray(v) ? v[0] : v); return /^https?:\/\//i.test(s) ? s : null; };
const words = (v) => { const s = typeof v === 'string' || typeof v === 'number' ? text(v) : ''; return s && s !== 'null' ? s : null; };
const rating = (v) => { const n = Number(String(v).replace(',', '.')); return n > 0 && n <= 10 ? n : null; };
/** Lower case without accents, on one line: to search. */
const fold = (s) => s.toLowerCase().replace(/ß/g, 'ss').normalize('NFD').replace(/\p{M}/gu, '').replace(/\s+/g, ' ');

function yearOf(t, name) {
  const said = /^(?:19|20)\d\d/.exec(String(t.year || t.releaseDate || t.release_date || '')), named = /[([ ]((?:19|20)\d\d)[)\]]?\s*$/.exec(name);
  return said ? Number(said[0]) : named ? Number(named[1]) : null;
}

/**
 * Gives `each` the objects of a JSON list one at a time, without ever having it whole. Some servers
 * send an object with numbers as keys in place of the list.
 */
class Items {
  constructor(each) {
    this.each = each;
    this.depth = 0;
    this.quoted = false;
    this.escaped = false;
    this.root = 0;
    this.parts = [];   // beginning of the object under way, from the pieces before
    this.size = 0;
    this.found = 0;
    this.keys = 0;
  }

  write(chunk) {
    let from = this.depth >= 2 ? 0 : -1;
    for (let i = 0; i < chunk.length; i++) {
      const c = chunk[i];
      if (this.quoted) {
        if (this.escaped) this.escaped = false; else if (c === 0x5c) this.escaped = true; else if (c === 0x22) this.quoted = false;
        continue;
      }
      if (c === 0x22) { if (!this.root) throw invalid(); this.quoted = true; if (this.depth === 1) this.keys++; } else if (c === 0x7b || c === 0x5b) {
        if (!this.root) this.root = c;
        if (++this.depth === 2) from = i;
      } else if (c === 0x7d || c === 0x5d) {
        if (--this.depth === 1) {
          const last = chunk.slice(from, i + 1), whole = this.parts.length ? Buffer.concat(this.parts.concat(last)) : last;
          this.parts = [];
          this.size = 0;
          from = -1;
          let item;
          try { item = JSON.parse(whole.toString('utf8')); } catch (e) { throw invalid(); }
          // The answer to a login, not a list.
          if (this.root === 0x7b && item && item.auth !== undefined) throw invalid();
          this.found++;
          if (item && !Array.isArray(item)) this.each(item);
        }
      } else if (!this.root && c > 0x20 && c !== 0xef && c !== 0xbb && c !== 0xbf) throw invalid();
    }
    if (from >= 0) {
      const rest = Buffer.from(chunk.slice(from));
      this.parts.push(rest);
      this.size += rest.length;
      if (this.size > MAX_ITEM) throw invalid();
    }
  }

  /** Cut short, or a message (`{"error": "…"}`) in place of the list. */
  end() { if (!this.root || this.depth || this.quoted || (this.keys && !this.found)) throw invalid(); }
}
const invalid = () => new UserError(T('The Xtream Codes server sent an invalid list', 'Il server Xtream Codes ha mandato un elenco non valido'));

/** Films, or series, of one list. */
class Catalogue {
  constructor(file) {
    this.file = file;
    this.about = null;   // { at, categories: [{ id, name, count }], count }
    this.index = null;
    this.names = null;   // names folded, one per line
    this.starts = null;  // where each name begins
    this.last = null;    // the last question: whoever scrolls asks for its pages
    this.failed = null;  // { at, error }
    this.work = null;
    this.timer = null;
  }

  /** From the file, if there is one. */
  load() {
    if (this.index) return true;
    try {
      const about = JSON.parse(fs.readFileSync(this.file + '.json', 'utf8'));
      if (about.version !== VERSION) return false;
      const bytes = fs.readFileSync(this.file + '.' + about.at + '.index'), names = fs.readFileSync(this.file + '.' + about.at + '.names');
      if (bytes.length !== about.count * FIELDS * 4) return false;
      this.take(about, new Uint32Array(bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.length)), names);
      return true;
    } catch (e) { return false; }
  }

  take(about, index, names) {
    this.about = about;
    this.index = index;
    this.names = names;
    this.starts = new Uint32Array(about.count + 1);
    for (let i = 0, at = 0; i < about.count; i++) { at = names.indexOf(10, at) + 1; this.starts[i + 1] = at; }
    this.last = null;
  }

  /** Whoever is not looking at it must not pay for it. */
  touch() {
    clearTimeout(this.timer);
    this.timer = setTimeout(() => this.rest(), IDLE);
    this.timer.unref();
  }

  rest() { clearTimeout(this.timer); this.index = this.names = this.starts = this.last = null; }

  /** Downloads it: until it is whole the one before stays. `get(action, each)` reads from the server. */
  async download(kind, get) {
    const categories = [], places = new Map();
    await get(ACTIONS[kind][0], (c) => {
      const id = String(c.category_id);
      if (places.has(id)) return;
      places.set(id, categories.length);
      categories.push({ id, name: words(c.category_name) || T('No name', 'Senza nome'), count: 0 });
    });
    const at = Date.now(), base = this.file + '.' + at, fd = fs.openSync(base + '.titles', 'w'), rows = [], seen = new Set(), names = [];
    let waiting = [], weight = 0, size = 0, closed = false;
    const flush = () => { if (waiting.length) fs.writeSync(fd, Buffer.concat(waiting)); waiting = []; weight = 0; };
    try {
      await get(ACTIONS[kind][1], (t) => {
        const id = int(t[kind === 'series' ? 'series_id' : 'stream_id']);
        if (id === null || id < 0 || id >= NONE || seen.has(id) || seen.size >= MOST) return;
        seen.add(id);
        const name = words(t.name) || T('Title ', 'Titolo ') + id, place = places.get(String(t.category_id)), stars = rating(t.rating), added = int(t[kind === 'series' ? 'last_modified' : 'added']);
        const line = Buffer.from(JSON.stringify({ name, poster: image(t[kind === 'series' ? 'cover' : 'stream_icon']) || undefined, rating: stars || undefined, year: yearOf(t, name) || undefined, format: words(t.container_extension) || undefined }));
        if (place !== undefined) categories[place].count++;
        rows.push(size, line.length, id, place === undefined ? NONE : place, added > 0 && added < NONE ? added : 0, Math.round((stars || 0) * 10));
        names.push(fold(name));
        waiting.push(line);
        size += line.length;
        weight += line.length;
        if (weight > 256 * 1024) flush();
      });
      flush();
      closed = true;
      fs.closeSync(fd);
      const index = Uint32Array.from(rows), text = Buffer.from(names.length ? names.join('\n') + '\n' : ''), about = { version: VERSION, at, count: names.length, categories };
      fs.writeFileSync(base + '.index', Buffer.from(index.buffer));
      fs.writeFileSync(base + '.names', text);
      fs.writeFileSync(this.file + '.json.parte', JSON.stringify(about));
      fs.renameSync(this.file + '.json.parte', this.file + '.json');
      this.take(about, index, text);
    } catch (e) {
      if (!closed) try { fs.closeSync(fd); } catch (x) { /* never mind */ }
      this.clean(base);
      throw e instanceof UserError ? e : new UserError(T('There is no room on the TV for the catalogue of films and series', 'Sulla TV non c\'è posto per il catalogo di film e serie'));
    }
    this.clean(null, at);
  }

  /** Removes the files that begin with `base`, or all those of this list except the ones of `at`. */
  clean(base, at) {
    const dir = path.dirname(this.file), own = path.basename(this.file) + '.';
    try { for (const f of fs.readdirSync(dir)) if (base ? f.startsWith(path.basename(base) + '.') : f.startsWith(own) && !f.startsWith(own + at + '.') && f !== own + 'json') fs.unlinkSync(path.join(dir, f)); } catch (e) { /* next time */ }
  }

  /** Positions of the titles of `q`: `{ category, text, sort, open }`; `open(i)`: category `i` may be seen. */
  find(q) {
    const key = JSON.stringify([this.about.at, q.category, q.text, q.sort, q.key]);
    if (this.last && this.last.key === key) return this.last.found;
    const { index } = this, all = this.about.categories, only = q.category === undefined ? null : all.findIndex((c) => c.id === q.category);
    const open = all.map((c, i) => (only === null || i === only) && q.open(c.name)), loose = only === null && q.open('');
    const fits = (i) => { const c = index[i * FIELDS + CATEGORY]; return c === NONE ? loose : open[c]; };
    const parts = fold(q.text || '').split(' ').filter(Boolean);
    let found = [];
    if (!parts.length) { for (let i = 0; i < this.about.count; i++) if (fits(i)) found.push(i); } else {
      // The longest word first: it is the rarest.
      const first = Buffer.from(parts.slice().sort((a, b) => b.length - a.length)[0]);
      for (let at = this.names.indexOf(first), i = 0; at >= 0; at = this.names.indexOf(first, this.starts[i])) {
        while (this.starts[i + 1] <= at) i++;
        const name = this.names.toString('utf8', this.starts[i], this.starts[i + 1] - 1);
        if (fits(i) && parts.every((p) => name.includes(p))) found.push(i);
        i++;
        if (i >= this.about.count) break;
      }
    }
    const by = q.sort === 'added' ? ADDED : q.sort === 'rating' ? RATING : -1;
    if (by >= 0) found.sort((a, b) => index[b * FIELDS + by] - index[a * FIELDS + by] || a - b);
    else if (q.sort === 'name') {
      const name = new Map(found.map((i) => [i, this.names.toString('utf8', this.starts[i], this.starts[i + 1] - 1)]));
      found.sort((a, b) => (name.get(a) < name.get(b) ? -1 : name.get(a) > name.get(b) ? 1 : a - b));
    }
    found = Uint32Array.from(found);
    this.last = { key, found };
    return found;
  }

  /** The titles at `places`, from the file. */
  titles(places) {
    const fd = fs.openSync(this.file + '.' + this.about.at + '.titles', 'r');
    try {
      return Array.from(places, (i) => {
        const o = i * FIELDS, bytes = Buffer.alloc(this.index[o + SIZE]), c = this.index[o + CATEGORY];
        fs.readSync(fd, bytes, 0, bytes.length, this.index[o + AT]);
        return Object.assign({ id: this.index[o + ID], category: c === NONE ? '' : this.about.categories[c].name, format: '' }, JSON.parse(bytes.toString('utf8')));
      });
    } finally { fs.closeSync(fd); }
  }

  title(id) {
    for (let o = ID, i = 0; i < this.about.count; i++, o += FIELDS) if (this.index[o] === id) return this.titles([i])[0];
    return null;
  }
}

/** Duration in seconds: `duration_secs`, or `duration` as `01:32:05`. */
function seconds(info) {
  const said = int(info.duration_secs), m = /^(\d{1,2}):(\d\d):(\d\d)$/.exec(info.duration);
  return said > 0 ? said : m ? Number(m[1]) * 3600 + Number(m[2]) * 60 + Number(m[3]) || null : null;
}

/** Reads the answer of `get_vod_info` or `get_series_info`. */
function detailsOf(data) {
  const map = (v) => (v && typeof v === 'object' && !Array.isArray(v) ? v : {});
  // Whoever has no information sends an empty list instead of the object.
  if (!data || typeof data !== 'object' || (Array.isArray(data) && data.length)) throw new UserError(T('Details not available on this server', 'Scheda non disponibile su questo server'));
  const info = map(data.info), names = new Map(), all = [], seasons = new Map();
  for (const s of Array.isArray(data.seasons) ? data.seasons : []) if (s && int(s.season_number) !== null && words(s.name)) names.set(int(s.season_number), words(s.name));
  // Usually an object {"1": […]}; some servers send a list of lists, or all the episodes in a row.
  const add = (season, list) => { for (const e of Array.isArray(list) ? list : Object.keys(list).map((k) => list[k])) if (Array.isArray(e)) add(season, e); else if (e && typeof e === 'object') all.push([season, e]); };
  if (Array.isArray(data.episodes)) add(null, data.episodes);
  else for (const k of Object.keys(map(data.episodes))) if (data.episodes[k] && typeof data.episodes[k] === 'object') add(int(k), data.episodes[k]);
  for (const [key, e] of all) {
    const id = int(e.id);
    if (id === null) continue;
    const season = key !== null ? key : int(e.season) === null ? 1 : int(e.season), about = map(e.info);
    if (!seasons.has(season)) seasons.set(season, []);
    const list = seasons.get(season), number = int(e.episode_num) === null ? list.length + 1 : int(e.episode_num);
    list.push({ id, season, number, title: words(e.title) || T('Episode ', 'Episodio ') + number, plot: words(about.plot), image: image(about.movie_image), duration: seconds(about), format: words(e.container_extension) || '' });
  }
  return {
    plot: words(info.plot) || words(info.description), genre: words(info.genre), cast: words(info.cast) || words(info.actors), director: words(info.director),
    released: words(info.releasedate) || words(info.releaseDate) || words(info.release_date) || words(info.air_date), duration: seconds(info),
    poster: image(info.movie_image) || image(info.cover_big) || image(info.cover), format: words(map(data.movie_data).container_extension),
    seasons: [...seasons.keys()].sort((a, b) => a - b).map((n) => ({ number: n, name: names.get(n) || (n === 0 ? T('Specials', 'Speciali') : T('Season ', 'Stagione ') + n), episodes: seasons.get(n).sort((a, b) => a.number - b.number) })),
  };
}

const KINDS = ['movie', 'series'];

/**
 * The films and series of all the lists. Outside, a title is called `list.number`. `library` gives
 * `lists()`: those with a login, `{ id, name, every, login, way() }`, and `locks(list, category)`,
 * what parental control does not let through.
 */
class Films {
  constructor(library, places) {
    this.library = library;
    const near = fs.existsSync(path.join(__dirname, 'page')) ? [path.join(__dirname, 'films')] : [];
    this.places = places || near.concat(path.join(os.tmpdir(), 'palinsestra-films'));
    this.all = new Map();
    this.details_ = new Map();
    this.line = Promise.resolve();
  }

  of(list, kind) {
    if (this.dir === undefined) { this.dir = writable(this.places); this.tidy(); }
    if (!this.dir) throw new UserError(T('There is no room on the TV for the catalogue of films and series', 'Sulla TV non c\'è posto per il catalogo di film e serie'));
    // Another server or user is another catalogue; only a hash is written.
    const key = crypto.createHash('sha256').update([list.login.base, list.login.username, list.id, kind].join('\n')).digest('hex').slice(0, 24);
    if (!this.all.has(key)) this.all.set(key, new Catalogue(path.join(this.dir, key)));
    return this.all.get(key);
  }

  /** What nobody has updated for a month, or was left half done. */
  tidy() {
    if (!this.dir) return;
    try { for (const f of fs.readdirSync(this.dir)) { const one = path.join(this.dir, f); if (Date.now() - fs.statSync(one).mtimeMs > OLD) fs.unlinkSync(one); } } catch (e) { /* next time */ }
  }

  /** The catalogue ready to be looked at: an old one is used at once, and updated meanwhile. */
  async ready(list, kind) {
    const c = this.of(list, kind), there = c.load();
    c.touch();
    if (there && Date.now() - c.about.at < (list.every || 720) * 60000) return c;
    if (!c.work && !(c.failed && Date.now() - c.failed.at < RETRY)) {
      c.failed = null;
      // One request at a time: many logins allow a single connection.
      c.work = this.line.then(async () => {
        const way = await list.way();
        await c.download(kind, async (action, each) => {
          const items = new Items(each);
          // Preparing a large catalogue can take the server a while.
          await read(php(list.login, 'player_api') + '&action=' + action, Object.assign({ timeout: 120000, max: MAX_LIST }, way), (chunk) => items.write(chunk));
          items.end();
        });
      }).then(() => { c.work = null; c.touch(); }, (error) => { c.work = null; c.failed = { at: Date.now(), error }; });
      this.line = c.work;
    }
    if (there) return c;
    await c.work;
    if (c.failed) throw c.failed.error;
    c.load();
    return c;
  }

  /** The catalogues of every list; one that does not answer does not hide the others. */
  async every(kind) {
    const out = [];
    let error = null;
    for (const list of this.library.lists()) try { out.push([list, await this.ready(list, kind)]); } catch (e) { error = error || e; }
    if (!out.length && error) throw error;
    return out;
  }

  open(list) { return (category) => !this.library.locks(list.id, category); }

  async categories(kind) {
    const all = await this.every(kind), out = [];
    for (const [list, c] of all) {
      const open = this.open(list);
      for (const x of c.about.categories) if (x.count && open(x.name)) out.push({ id: list.id + '.' + x.id, name: all.length > 1 ? x.name + ' (' + list.name + ')' : x.name, count: x.count });
    }
    return out;
  }

  /** A page of titles, and how many there are in all: one list after another. */
  async page(kind, q) {
    const offset = Math.max(0, parseInt(q.offset, 10) || 0), limit = Math.max(1, Math.min(200, parseInt(q.limit, 10) || 60)), titles = [];
    let total = 0;
    for (const [list, c] of await this.every(kind)) {
      if (q.category && !q.category.startsWith(list.id + '.')) continue;
      c.load();
      c.touch();
      const open = this.open(list);
      const found = c.find({ category: q.category ? q.category.slice(list.id.length + 1) : undefined, text: q.q, sort: q.sort, open, key: [open('')].concat(c.about.categories.map((x) => open(x.name))).map(Number).join('') });
      const from = Math.max(0, offset - total);
      total += found.length;
      if (titles.length < limit && from < found.length) for (const t of c.titles(found.slice(from, from + limit - titles.length))) titles.push(Object.assign(t, { id: list.id + '.' + t.id }));
    }
    return { total, titles };
  }

  /** The list and the number of a title or an episode. */
  inner(id) {
    const m = /^([0-9a-f]{16})\.(\d{1,10})$/.exec(id), list = m && this.library.lists().find((l) => l.id === m[1]);
    if (!list) throw new UserError(T('This title is no longer there', 'Questo titolo non c\'è più'));
    return [list, Number(m[2])];
  }

  async title(kind, id) {
    const [list, n] = this.inner(id), t = (await this.ready(list, kind)).title(n);
    if (!t) throw new UserError(T('This title is no longer there', 'Questo titolo non c\'è più'));
    return Object.assign(t, { id, list: list.id });
  }

  /** The page of a title. */
  async details(kind, id) {
    const t = await this.title(kind, id), [list, n] = this.inner(id), key = kind + '/' + id;
    let d = this.details_.get(key);
    if (!d) {
      const body = await readAll(php(list.login, 'player_api') + (kind === 'series' ? '&action=get_series_info&series_id=' : '&action=get_vod_info&vod_id=') + n, Object.assign({ max: MAX_DETAILS }, await list.way()));
      let data = null;
      try { data = JSON.parse(body.toString('utf8')); } catch (e) { /* below */ }
      d = detailsOf(data);
      for (const s of d.seasons) for (const e of s.episodes) e.id = list.id + '.' + e.id;
      if (this.details_.size >= 20) this.details_.delete(this.details_.keys().next().value);
      this.details_.set(key, d);
    }
    return Object.assign({}, d, t, { list: undefined, poster: t.poster || d.poster, format: t.format || d.format || '' });
  }

  /** Address of a film, or of an episode, with the login inside. */
  url(kind, id, format) {
    const [{ login }, n] = this.inner(id);
    return login.base + kind + '/' + encodeURIComponent(login.username) + '/' + encodeURIComponent(login.password) + '/' + n + '.' + (/^[A-Za-z0-9]{1,8}$/.test(format) ? format : 'mp4');
  }

  close() { for (const c of this.all.values()) c.rest(); }
}

module.exports = { Films, Items, detailsOf, KINDS };
