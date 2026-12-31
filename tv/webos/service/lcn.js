// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Digital terrestrial channel numbers (data/lcn/). Same rules as app/lib/src/lcn.dart and, for the
// names, as NameNormalizer in library_core.
'use strict';
const { T } = require('./lang');
const crypto = require('crypto');
const fs = require('fs');
const path = require('path');
const { readAll } = require('./http');
const { bare } = require('./marks');

// If GitHub does not answer the included copy applies.
const LATEST = 'https://raw.githubusercontent.com/KonjikiNoYami1991/Palinsestra/main/data/lcn/';
const AGAIN = 24 * 3600000;

const QUALITY = new Set(('sd hd fhd uhd qhd hq lq 2k 4k 8k hdr hevc h264 h265 avc av1 480p 576p 576i 720p 1080p 1080i 2160p '
  + '25fps 30fps 50fps 60fps backup alt bk').split(' '));
const SMALL = { 'ᴴ': 'h', 'ᴰ': 'd', 'ᶠ': 'f', 'ᵁ': 'u', 'ˢ': 's', 'ᴷ': 'k', 'ᴿ': 'r', 'ß': 'ss' };
// Letters of every alphabet, or «НТВ» and «СТС» would look like the same channel.
const tokens = (s) => s.match(/[\p{L}\p{M}\p{N}]+|\+\d*/gu) || [];

/** Key of a channel's name: `RAI1 ᴴᴰ` and `Rai 1` give `rai 1`. */
function nameKey(name) {
  let s = Array.from(bare(String(name)).toLowerCase()).map((c) => SMALL[c] || c).join('')
    // Other symbols: NFKD would turn them into letters.
    .replace(/\p{So}/gu, ' ').normalize('NFKD').replace(/[\u0300-\u036f]/g, '');
  s = s.replace(/h\.26/g, 'h26').replace(/[([{]([^)\]}]*)[)\]}]/g, (all, inner) => {
    const t = tokens(inner);
    return t.length && t.every((x) => QUALITY.has(x)) ? ' ' : ' ' + inner + ' ';
  });
  const t = tokens(s);
  while (t.length > 1 && QUALITY.has(t[t.length - 1])) t.pop();
  if (!t.length) return s.trim();
  return t.map((x) => x.replace(/([\p{L}\p{M}])(?=\d)|(\d)(?=\p{L})/gu, '$1$2 ')).join(' ');
}

const FILLERS = new Set(['tv', 'it', 'ita', 'italy', 'live', 'streaming', 'bis', 'riserva']);

/** Name stripped to the bone, for two entries with the same `tvg-id`: like
NameNormalizer.identityKey. */
function identityKey(name) {
  const all = nameKey(String(name).toLowerCase().replace(/^\s*[a-z]{2,3}\s*[:|]\s*(?=\S)/, '')).split(' ');
  const kept = all.filter((t) => !FILLERS.has(t) && !QUALITY.has(t));
  return (kept.length ? kept : all).join('').replace(/(uno|one)$/, '1').replace(/(due|two)$/, '2').replace(/(tre|three)$/, '3');
}

class LcnTable {
  /** Numbers of a country; with `region`, the local ones win over the national ones. */
  constructor(country, region, code) {
    this.ids = new Set([code].concat(Array.isArray(country.ids) ? country.ids : []));
    this.names = new Map();
    this.starts = [];
    this.numbers = new Set();
    this.prefix = new RegExp('^(' + country.prefixes.join('|') + ') ');
    if (region) this.add(region.channels);
    // Some territories have a numbering all of their own (overseas France).
    if (!region || region.only !== true) this.add(country.channels);
  }

  add(channels) {
    for (const k of Object.keys(channels)) {
      const n = Number(k);
      this.numbers.add(n);
      for (const name of channels[k]) {
        const key = nameKey(name);
        if (String(name).endsWith('*')) this.starts.push([key + ' ', n], [key, n]);
        else if (key && !this.names.has(key)) this.names.set(key, n);
      }
    }
  }

  /** Number of a channel, from its name and then from the `tvg-id`; `null` if there is none. */
  of(name, tvgId) {
    const plain = nameKey(name), id = String(tvgId || ''), country = /\.([a-z]{2})(@.*)?$/i.exec(id);
    // A channel the playlist says is from another country (`Boing.es`) does not take the number of its local
    // namesake.
    if (country && !this.ids.has(country[1].toLowerCase())) return null;
    // And the `tvg-id` is not enough for a longer name: "Sportitalia Plus" with `Sportitalia.it` is another
    // channel, perhaps on the web only, and stays without a number.
    const fromId = nameKey(id.replace(/\.[a-z]{2}(@.*)?$/i, ''));
    // `IT: Rai 1` and `IT | Rai 1`: the country in front is not part of the name.
    for (const key of [plain, plain.replace(this.prefix, '')].concat(plain.startsWith(fromId + ' ') ? [] : fromId)) {
      if (this.names.has(key)) return this.names.get(key);
      const start = key && this.starts.find(([s]) => (s.endsWith(' ') ? key.startsWith(s) : key === s));
      if (start) return start[1];
    }
    return null;
  }
}

function checkChannels(channels) {
  if (!channels || typeof channels !== 'object') throw new Error(T('invalid table', 'tabella non valida'));
  for (const k of Object.keys(channels)) if (!/^[1-9]\d{0,2}$/.test(k) || !Array.isArray(channels[k]) || channels[k].some((n) => typeof n !== 'string')) throw new Error(T('invalid table', 'tabella non valida'));
}

/** Checks a file of data/lcn/ and returns it. */
function checkCountry(data) {
  if (!data || typeof data.updated !== 'string' || typeof data.name !== 'string' || !data.regions || typeof data.regions !== 'object') throw new Error(T('invalid table', 'tabella non valida'));
  if (!Array.isArray(data.prefixes) || !data.prefixes.length || data.prefixes.some((p) => !/^[a-z ]+$/.test(p))) throw new Error(T('invalid table', 'tabella non valida'));
  checkChannels(data.channels);
  for (const key of Object.keys(data.regions)) {
    if (!/^[a-z0-9-]+$/.test(key) || typeof data.regions[key].name !== 'string') throw new Error(T('invalid table', 'tabella non valida'));
    checkChannels(data.regions[key].channels);
  }
  return data;
}

/** In the data the texts are Italian; the English one is next to them, `name_en`, if it differs. */
const text = (o, field) => T(typeof o[field + '_en'] === 'string' ? o[field + '_en'] : o[field], o[field]);
const checkNone = (data) => (Array.isArray(data.unnumbered) ? data.unnumbered : []).filter((c) => c && typeof c.name === 'string' && typeof c.note === 'string');
const checkIndex = (data) => data.countries.filter((c) => /^[a-z]{2}$/.test(c.code) && typeof c.updated === 'string');

function included() {
  const near = path.join(__dirname, 'page', 'lcn');
  const dir = fs.existsSync(near) ? near : path.join(__dirname, '..', '..', '..', 'data', 'lcn');
  const file = (name) => JSON.parse(fs.readFileSync(path.join(dir, name + '.json'), 'utf8'));
  const index = file('index');
  return { countries: new Map(checkIndex(index).map((c) => [c.code, checkCountry(file(c.code))])), unnumbered: checkNone(index) };
}

/** An LCN order is `lcn:it` (national) or `lcn:it/lazio`. */
const isLcn = (sort) => typeof sort === 'string' && /^lcn:[a-z]{2}(\/[a-z0-9-]+)?$/.test(sort);

class Lcn {
  constructor(url) { this.url = url || LATEST; this.data = null; this.tables = new Map(); this.version = 0; this.asked = 0; }

  get countries() { if (!this.data) { const all = included(); this.data = all.countries; this.unnumbered = all.unnumbered; } return this.data; }

  /** Numbers of order `sort`; `null` if it is not an LCN one or the country is not there. */
  table(sort) {
    if (!isLcn(sort)) return null;
    if (!this.tables.has(sort)) {
      const [code, region] = sort.slice(4).split('/'), country = this.countries.get(code);
      this.tables.set(sort, country ? new LcnTable(country, region && country.regions[region], code) : null);
    }
    return this.tables.get(sort);
  }

  /** Countries without numbering, with the reason. */
  none() { return this.countries && this.unnumbered.map((c) => ({ name: text(c, 'name'), note: text(c, 'note') })); }

  /** Orders to offer, country by country: the first is the national one. `note` says why the regions are
  missing. */
  options() {
    return [...this.countries].map(([code, c]) => Object.assign({
      name: text(c, 'name'),
      items: [{ sort: 'lcn:' + code, name: text(c, 'name') + T(' (national)', ' (nazionale)') }].concat(Object.keys(c.regions).map((r) => ({ sort: 'lcn:' + code + '/' + r, name: text(c.regions[r], 'name') }))),
    }, typeof c.regional === 'string' && !Object.keys(c.regions).length ? { note: text(c, 'regional') } : {}));
  }

  /** Looks for more recent numbers, at most once a day. Silently. */
  async update() {
    if (this.asked && Date.now() - this.asked < AGAIN) return;
    this.asked = Date.now();
    const raw = (name) => readAll(this.url + name + '.json', { max: 1000000, timeout: 5000 });
    try {
      const index = JSON.parse((await raw('index')).toString('utf8'));
      for (const c of checkIndex(index)) {
        const mine = this.countries.get(c.code);
        if (mine && mine.updated >= c.updated) continue;
        const bytes = await raw(c.code);
        // The index's hash, if there is one, must match.
        if (typeof c.sha256 === 'string' && crypto.createHash('sha256').update(bytes).digest('hex') !== c.sha256) throw new Error(T('checksum differs', 'impronta diversa'));
        this.countries.set(c.code, checkCountry(JSON.parse(bytes.toString('utf8'))));
        this.tables.clear();
        this.version++;
      }
      if (Array.isArray(index.unnumbered)) this.unnumbered = checkNone(index);
    } catch (e) { /* the ones already there apply */ }
  }
}

module.exports = { Lcn, isLcn, nameKey, identityKey };
