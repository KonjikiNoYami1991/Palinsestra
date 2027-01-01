// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Logos for the channels neither the list nor the guide gives one: addresses from the iptv-org
// database, which is in the public domain (the logos belong to their channels: none is kept in
// Palinsestra, each device loads them from where they are). Same rules as `LogoCollection` in
// packages/backend_core: better the initials than another channel's logo.
'use strict';
const fs = require('fs');
const path = require('path');
const { parsed } = require('./guide');

const SOURCE = 'https://iptv-org.github.io/api/', WEEK = 7 * 86400000, MOST = 3;
/// Ids of WorldLiveTV and others that do not say the channel's country, or that say an edition.
const KNOWN = {
  aljazeera: 'AlJazeera.qa', aljazeeraenglish: 'AlJazeera.qa', bloomberg: 'BloombergTV.us', bloombergasia: 'BloombergTV.us', bloombergaus: 'BloombergTV.us',
  bloombergeu: 'BloombergTV.us', bloombergus: 'BloombergTV.us', euronewsit: 'EuronewsItalian.fr', euronewsitalia: 'EuronewsItalian.fr', euronewsitalian: 'EuronewsItalian.fr', france24: 'France24.fr',
  france24ar: 'France24.fr', france24en: 'France24.fr', france24es: 'France24.fr', france24fr: 'France24.fr',
};
const QUALITY = /(\s+(u?hd|fhd|sd|4k|hevc|h\.?26[45]|\d{3,4}[pi])|\s*[([][^)\]]*[)\]])+\s*$/i;

/** Lower-case name of a channel, without quality and notes, as `GuideIds` compares them. */
function nameOf(text) {
  const p = parsed(text.toLowerCase().replace(QUALITY, '').trim());
  return p && (p.country ? p.name + p.country : p.name);
}

/// Among a channel's other names there are those it had before, which may now be another channel's
/// (“RTL 102.5 News” became “RTL 102.5 Traffic”): only a longer or shorter form of the same name counts.
const akin = (other, names) => names.some((n) => n && (n.includes(other) || other.includes(n)));

/** The objects of a flat JSON array, one at a time: whole, it would weigh on the TV's memory. */
class Objects {
  constructor(each) { this.each = each; this.rest = ''; }

  write(text) {
    const parts = (this.rest + text).split('},{"');
    this.rest = parts.pop();
    for (const p of parts) this.one(p);
  }

  one(p) {
    const start = p.charCodeAt(0) === 91 ? p.slice(1) : p[0] === '{' ? p : '{"' + p;
    try { this.each(JSON.parse(start + '}')); } catch (e) { /* skipped */ }
  }

  end() { if (this.rest) this.one(this.rest.replace(/\}\s*\]\s*$/, '')); this.rest = ''; }
}

/** One line per channel with a logo: country, id, name of the id, its names, addresses. */
class Digest {
  constructor() {
    this.channels = new Map();
    this.ofChannels = new Objects((c) => {
      if (c.closed || c.is_nsfw) return;
      const id = parsed(c.id.toLowerCase()), name = nameOf(c.name);
      if (id) this.channels.set(c.id, [c.country.toLowerCase(), c.id, id.name, name, (c.alt_names || []).map(nameOf).filter((n) => n && n !== name && akin(n, [id.name, name])), []]);
    });
    this.ofLogos = new Objects((l) => {
      const c = this.channels.get(l.channel);
      // Those of a single feed are often of something else.
      if (!c || l.feed || !/^https?:\/\//i.test(l.url) || l.format === 'AVIF') return;
      c[5].push([(l.in_use ? 0 : 2) + (/\.(png|jpe?g|webp|gif)\b/i.test(l.url) ? 0 : 1), l.url]);
    });
  }

  lines() {
    const out = [];
    for (const c of this.channels.values()) {
      if (!c[5].length) continue;
      c[5] = c[5].sort((a, b) => a[0] - b[0]).slice(0, MOST).map((u) => u[1]);
      out.push(JSON.stringify(c));
    }
    return out;
  }
}

/** Addresses for the `channels` (`{ key, id, name, country, list }`): key → addresses, from the digest's `lines`. */
function matches(lines, channels) {
  const wanted = new Map(), known = new Map(), asked = new Map();
  const want = (name) => { if (name && !wanted.has(name)) wanted.set(name, []); };
  for (const c of channels) {
    if (asked.has(c.key)) continue;
    const id = c.id ? parsed(c.id.toLowerCase()) : null, name = nameOf(c.name);
    // The regional editions have the logo of their channel.
    const one = { id: id && (/^rai3tgr./.test(id.name) ? 'rai3' : id.name), name, country: (id && id.country) || (c.country || '').toLowerCase(), list: c.list };
    asked.set(c.key, one);
    want(one.id);
    want(name);
  }
  for (const line of lines) {
    let c;
    try { c = JSON.parse(line); } catch (e) { continue; }
    known.set(c[1], c);
    for (const n of new Set([c[2], c[3], ...c[4]])) { const w = wanted.get(n); if (w) w.push(c); }
  }
  // Where a list's channels are from, for those that do not say: where most of their names are.
  const votes = new Map();
  for (const a of asked.values()) {
    const from = new Set([a.id, a.name].reduce((all, n) => all.concat((n && wanted.get(n)) || []), []).map((c) => c[0]));
    if (a.country) { from.clear(); from.add(a.country); }
    if (!from.size) continue;
    if (!votes.has(a.list)) votes.set(a.list, { all: 0, by: new Map() });
    const v = votes.get(a.list);
    v.all++;
    for (const f of from) v.by.set(f, (v.by.get(f) || 0) + 1);
  }
  const home = (list) => {
    const v = votes.get(list);
    if (!v || v.all < 5) return '';
    const [country, n] = [...v.by].sort((a, b) => b[1] - a[1])[0];
    return n >= v.all * 0.6 ? country : '';
  };
  const homes = new Map([...votes.keys()].map((l) => [l, home(l)]));
  const out = new Map();
  for (const [key, a] of asked) {
    const country = a.country || homes.get(a.list);
    // The id first, then the main name, then the other ones; two channels = neither.
    const find = (n) => {
      const all = n && country ? wanted.get(n).filter((c) => c[0] === country || c[1].toLowerCase().endsWith('.' + country)) : [];
      for (const same of [(c) => c[2] === n, (c) => c[3] === n, () => true]) { const f = all.filter(same); if (f.length) return f.length === 1 ? f[0] : null; }
      return undefined;
    };
    const special = known.get(KNOWN[a.id]), byId = find(a.id), byName = find(a.name);
    // Lists often repeat an id on other channels: if the name says another one, neither.
    const found = special || (byId && byName && byId !== byName ? null : byId || byName);
    if (found) out.set(key, found[5]);
  }
  return out;
}

class LogoCollection {
  /** `download(url, each)` reads an address in pieces of text. */
  constructor(dir, download, source) {
    this.file = dir && path.join(dir, 'loghi-2.jsonl');
    this.download = download;
    this.source = source || SOURCE;
    this.retry = 0;
  }

  async lines() {
    let old = null;
    try {
      const at = (await fs.promises.stat(this.file)).mtimeMs, fresh = at <= Date.now() && Date.now() - at < WEEK;
      if (fresh || Date.now() < this.retry) return (await fs.promises.readFile(this.file, 'utf8')).split('\n');
      old = this.file;
    } catch (e) { if (Date.now() < this.retry) return []; }
    try {
      const digest = new Digest();
      await this.download(this.source + 'channels.json', (t) => digest.ofChannels.write(t));
      digest.ofChannels.end();
      await this.download(this.source + 'logos.json', (t) => digest.ofLogos.write(t));
      digest.ofLogos.end();
      const lines = digest.lines();
      if (!lines.length) throw new Error('empty');
      if (this.file) {
        try {
          await fs.promises.writeFile(this.file + '.parte', lines.join('\n'));
          await fs.promises.rename(this.file + '.parte', this.file);
        } catch (e) { /* next time it is downloaded again */ }
      }
      return lines;
    } catch (e) {
      this.retry = Date.now() + 3600000;
      return old ? (await fs.promises.readFile(old, 'utf8')).split('\n') : [];
    }
  }

  async find(channels) { return channels.length ? matches(await this.lines(), channels) : new Map(); }
}

module.exports = { LogoCollection, Digest, matches, nameOf };
