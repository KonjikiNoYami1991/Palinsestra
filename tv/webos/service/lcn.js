// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Numeri dei canali del digitale terrestre (data/lcn/). Stesse regole di
// app/lib/src/lcn.dart e, per i nomi, di NameNormalizer in library_core.
'use strict';
const crypto = require('crypto');
const fs = require('fs');
const path = require('path');
const { readAll } = require('./http');
const { bare } = require('./marks');

// Finché il repository è privato non risponde: vale la copia inclusa.
const LATEST = 'https://raw.githubusercontent.com/KonjikiNoYami1991/Palinsestra/main/data/lcn/';
const AGAIN = 24 * 3600000;

const QUALITY = new Set(('sd hd fhd uhd qhd hq lq 2k 4k 8k hdr hevc h264 h265 avc av1 480p 576p 576i 720p 1080p 1080i 2160p '
  + '25fps 30fps 50fps 60fps backup alt bk').split(' '));
const SMALL = { 'ᴴ': 'h', 'ᴰ': 'd', 'ᶠ': 'f', 'ᵁ': 'u', 'ˢ': 's', 'ᴷ': 'k', 'ᴿ': 'r', 'ß': 'ss' };
// Lettere di ogni alfabeto, o «НТВ» e «СТС» sembrerebbero lo stesso canale.
const tokens = (s) => s.match(/[\p{L}\p{M}\p{N}]+|\+\d*/gu) || [];

/** Chiave del nome di un canale: `RAI1 ᴴᴰ` e `Rai 1` danno `rai 1`. */
function nameKey(name) {
  let s = Array.from(bare(String(name)).toLowerCase()).map((c) => SMALL[c] || c).join('')
    // Altri simboli: NFKD ne farebbe lettere.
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

/** Nome all'osso, per due voci con lo stesso `tvg-id`: come NameNormalizer.identityKey. */
function identityKey(name) {
  const all = nameKey(String(name).toLowerCase().replace(/^\s*[a-z]{2,3}\s*[:|]\s*(?=\S)/, '')).split(' ');
  const kept = all.filter((t) => !FILLERS.has(t) && !QUALITY.has(t));
  return (kept.length ? kept : all).join('').replace(/(uno|one)$/, '1').replace(/(due|two)$/, '2').replace(/(tre|three)$/, '3');
}

class LcnTable {
  /** Numeri di un paese; con `region`, quelli locali vincono sui nazionali. */
  constructor(country, region, code) {
    this.ids = new Set([code].concat(Array.isArray(country.ids) ? country.ids : []));
    this.names = new Map();
    this.starts = [];
    this.numbers = new Set();
    this.prefix = new RegExp('^(' + country.prefixes.join('|') + ') ');
    if (region) this.add(region.channels);
    // Certi territori hanno una numerazione tutta loro (Francia d'oltremare).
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

  /** Numero di un canale, dal nome e poi dal `tvg-id`; `null` se non c'è. */
  of(name, tvgId) {
    const plain = nameKey(name), id = String(tvgId || ''), country = /\.([a-z]{2})(@.*)?$/i.exec(id);
    // Un canale che la playlist dice di un altro paese (`Boing.es`) non prende il numero dell'omonimo di qui.
    if (country && !this.ids.has(country[1].toLowerCase())) return null;
    // E il `tvg-id` non basta a chi ha un nome più lungo: «Sportitalia Plus» con `Sportitalia.it` è un altro
    // canale, magari solo sul web, e resta senza numero.
    const fromId = nameKey(id.replace(/\.[a-z]{2}(@.*)?$/i, ''));
    // `IT: Rai 1` e `IT | Rai 1`: il paese davanti non fa parte del nome.
    for (const key of [plain, plain.replace(this.prefix, '')].concat(plain.startsWith(fromId + ' ') ? [] : fromId)) {
      if (this.names.has(key)) return this.names.get(key);
      const start = key && this.starts.find(([s]) => (s.endsWith(' ') ? key.startsWith(s) : key === s));
      if (start) return start[1];
    }
    return null;
  }
}

function checkChannels(channels) {
  if (!channels || typeof channels !== 'object') throw new Error('tabella non valida');
  for (const k of Object.keys(channels)) if (!/^[1-9]\d{0,2}$/.test(k) || !Array.isArray(channels[k]) || channels[k].some((n) => typeof n !== 'string')) throw new Error('tabella non valida');
}

/** Controlla un file di data/lcn/ e lo restituisce. */
function checkCountry(data) {
  if (!data || typeof data.updated !== 'string' || typeof data.name !== 'string' || !data.regions || typeof data.regions !== 'object') throw new Error('tabella non valida');
  if (!Array.isArray(data.prefixes) || !data.prefixes.length || data.prefixes.some((p) => !/^[a-z ]+$/.test(p))) throw new Error('tabella non valida');
  checkChannels(data.channels);
  for (const key of Object.keys(data.regions)) {
    if (!/^[a-z0-9-]+$/.test(key) || typeof data.regions[key].name !== 'string') throw new Error('tabella non valida');
    checkChannels(data.regions[key].channels);
  }
  return data;
}

const checkNone = (data) => (Array.isArray(data.unnumbered) ? data.unnumbered : []).filter((c) => c && typeof c.name === 'string' && typeof c.note === 'string').map((c) => ({ name: c.name, note: c.note }));
const checkIndex = (data) => data.countries.filter((c) => /^[a-z]{2}$/.test(c.code) && typeof c.updated === 'string');

function included() {
  const near = path.join(__dirname, 'page', 'lcn');
  const dir = fs.existsSync(near) ? near : path.join(__dirname, '..', '..', '..', 'data', 'lcn');
  const file = (name) => JSON.parse(fs.readFileSync(path.join(dir, name + '.json'), 'utf8'));
  const index = file('index');
  return { countries: new Map(checkIndex(index).map((c) => [c.code, checkCountry(file(c.code))])), unnumbered: checkNone(index) };
}

/** Un ordine per LCN è `lcn:it` (nazionale) oppure `lcn:it/lazio`. */
const isLcn = (sort) => typeof sort === 'string' && /^lcn:[a-z]{2}(\/[a-z0-9-]+)?$/.test(sort);

class Lcn {
  constructor(url) { this.url = url || LATEST; this.data = null; this.tables = new Map(); this.version = 0; this.asked = 0; }

  get countries() { if (!this.data) { const all = included(); this.data = all.countries; this.unnumbered = all.unnumbered; } return this.data; }

  /** Numeri dell'ordine `sort`; `null` se non è per LCN o il paese non c'è. */
  table(sort) {
    if (!isLcn(sort)) return null;
    if (!this.tables.has(sort)) {
      const [code, region] = sort.slice(4).split('/'), country = this.countries.get(code);
      this.tables.set(sort, country ? new LcnTable(country, region && country.regions[region], code) : null);
    }
    return this.tables.get(sort);
  }

  /** Paesi senza numerazione, con il perché. */
  none() { return this.countries && this.unnumbered; }

  /** Ordini da proporre, paese per paese: il primo è il nazionale. `note` dice perché mancano le regioni. */
  options() {
    return [...this.countries].map(([code, c]) => Object.assign({
      name: c.name,
      items: [{ sort: 'lcn:' + code, name: c.name + ' (nazionale)' }].concat(Object.keys(c.regions).map((r) => ({ sort: 'lcn:' + code + '/' + r, name: c.regions[r].name }))),
    }, typeof c.regional === 'string' && !Object.keys(c.regions).length ? { note: c.regional } : {}));
  }

  /** Cerca numeri più recenti, al massimo una volta al giorno. In silenzio. */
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
        // L'impronta dell'indice, se c'è, deve tornare.
        if (typeof c.sha256 === 'string' && crypto.createHash('sha256').update(bytes).digest('hex') !== c.sha256) throw new Error('impronta diversa');
        this.countries.set(c.code, checkCountry(JSON.parse(bytes.toString('utf8'))));
        this.tables.clear();
        this.version++;
      }
      if (Array.isArray(index.unnumbered)) this.unnumbered = checkNone(index);
    } catch (e) { /* valgono quelli che ci sono */ }
  }
}

module.exports = { Lcn, isLcn, nameKey, identityKey };
