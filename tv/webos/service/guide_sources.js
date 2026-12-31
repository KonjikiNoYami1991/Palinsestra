// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// The guides listed by EPGImport, the Enigma2 plugin: same rules as
// packages/backend_core/lib/src/guide_sources.dart. Nothing of those lists is copied here (they have
// no licence): they are read from their repository when the user opens the choice.
'use strict';
const { T } = require('./lang');
const { named, countryName } = require('./country');
const { open, readAll, isLocal, UserError } = require('./http');

const LISTING = 'https://api.github.com/repos/oe-alliance/EPGimport-Sources/contents';
const FILES = 'https://raw.githubusercontent.com/oe-alliance/EPGimport-Sources/HEAD/';
/** If the listing does not answer (GitHub limits how many can be asked). */
const KNOWN = ['polandAzman', 'russian', 'rytec', 'spainKoala', 'turkish'].map((n) => n + '.sources.xml');
/** How these lists call some countries, besides their names. */
const NAMES = { ceska: 'cz', ellada: 'gr', russian: 'ru', slovenija: 'si', slovensko: 'sk', srbija: 'rs', turkish: 'tr', uk: 'gb', vlaanderen: 'be', wallonie: 'be' };
const PATIENCE = 8000;

const unique = (all) => [...new Set(all)];
const host = (url) => { try { return new URL(url).host; } catch (e) { return url; } };
const fileOf = (url) => new URL(url).pathname.split('/').filter(Boolean).pop() || host(url);
const plain = (xml) => xml.replace(/<!\[CDATA\[([^]*?)\]\]>/g, '$1').replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&apos;/g, '\'').replace(/&amp;/g, '&').replace(/\s+/g, ' ').trim();

function countriesOf(text) {
  const words = text.replace(/[0-9]+/g, ' '); // `Turkey1`
  return unique(named(words).concat(words.toLowerCase().split(/[^a-z]+/).map((w) => (Object.prototype.hasOwnProperty.call(NAMES, w) ? NAMES[w] : '')).filter(Boolean)));
}

/** The web address in `text` (some have stray characters in front), without credentials nor
leading into the home network. */
function addressIn(text, local) {
  const found = /https?:\/\/[^\s"<>|]+/.exec(text);
  let url;
  try { url = new URL(found[0]); } catch (e) { return null; }
  return url.username || url.password || (!local && isLocal(url.hostname)) ? null : found[0];
}

/** The guides of a `*.sources.xml` file, even if it is not perfect XML. */
function parse(text, file, local) {
  // `polandAzman`: the country is a word of its own.
  const out = [], origin = file.replace('.sources.xml', '').replace(/[A-Z]/g, ' $&');
  const each = /<sourcecat\b[^>]*?sourcecatname="([^"]*)"|<source\b([^>]*)>([^]*?)<\/source>/g;
  const clean = text.replace(/<!--[^]*?-->/g, '');
  let category = '', m;
  while ((m = each.exec(clean))) {
    if (m[1] !== undefined) { category = plain(m[1]); continue; }
    const type = /type="([^"]*)"/.exec(m[2]);
    if (type && type[1] !== 'gen_xmltv') continue;
    const d = /<description>([^]*?)<\/description>/.exec(m[3]);
    // Who made it and how it is packed.
    const description = plain(d ? d[1] : '').replace(/^\(epg by [^)]*\)\W*|\s*\((xz|gz|xml)\)/gi, '');
    // Several files in one guide are guides of their own; the same file on several servers is one.
    const files = new Map();
    for (const u of m[3].match(/<url>[^]*?<\/url>/g) || []) {
      const address = addressIn(plain(u.slice(5, -6)), local);
      if (address) files.set(fileOf(address), unique((files.get(fileOf(address)) || []).concat(address)));
    }
    const countries = [description, category, origin].map(countriesOf).find((c) => c.length) || [];
    for (const [name, addresses] of files) out.push({ name: files.size > 1 || !description ? name : description, countries, addresses });
  }
  return out;
}

/** One entry per file: some lists repeat the same one for each satellite. With two names it keeps
both, with more it is called like the file. */
function merged(all) {
  const by = new Map();
  for (const c of all) by.set(c.addresses[0], (by.get(c.addresses[0]) || []).concat(c));
  return [...by].map(([id, same]) => {
    const names = unique(same.map((c) => c.name)), flat = (key) => unique([].concat(...same.map((c) => c[key])));
    return { id, name: names.length < 3 ? names.join(', ') : fileOf(id), countries: flat('countries'), addresses: flat('addresses') };
  });
}

/** Size of the guide at `url`, if known (null). Only its beginning is downloaded. */
async function probe(url, via) {
  const res = await open(url, { headers: { Range: 'bytes=0-511' }, timeout: PATIENCE, via });
  const first = await new Promise((done, failed) => {
    let all = Buffer.alloc(0);
    const late = setTimeout(() => { res.destroy(); failed(new UserError(T('it does not answer', 'non risponde'))); }, PATIENCE);
    const end = () => { clearTimeout(late); done(all); };
    res.on('data', (c) => { all = Buffer.concat([all, c]); if (all.length >= 64) { end(); res.destroy(); } });
    res.on('end', end);
    res.on('error', end);
    res.on('aborted', end);
  });
  // xz, gzip or XML: an error page is not a guide.
  const packed = first.length > 5 && ((first[0] === 0xfd && first[1] === 0x37) || (first[0] === 0x1f && first[1] === 0x8b)), text = first.toString('latin1').toLowerCase();
  if (!packed && (!/<\?xml|<!doctype tv|<tv\b/.test(text) || text.includes('<html'))) throw new UserError(T('it gives a page, not a guide', 'dà una pagina, non una guida'));
  const size = res.statusCode === 206 ? /\/(\d+)$/.exec(res.headers['content-range'] || '') : [0, res.headers['content-length']];
  return (size && Number(size[1])) || null;
}

class GuideSources {
  /** `via`: the VPN it goes through, if any; `options` are for the tests. */
  constructor(via, options) {
    Object.assign(this, { via, listing: LISTING, files: FILES, local: false }, options);
    this.choices = [];
    this.at = 0;
    this.alive = new Map(); // id → address that answered
  }

  /** Everything there is to choose, by country; `have` are the addresses already in use. */
  async countries(have) {
    if (!this.choices.length || Date.now() - this.at > 600000) try { await this.load(); } catch (e) { if (!this.choices.length) throw e; }
    const by = new Map();
    for (const c of this.choices) for (const code of c.countries.length ? c.countries : ['']) by.set(code, (by.get(code) || []).concat({ id: c.id, name: c.name, added: c.addresses.some((a) => have.includes(a)) }));
    return {
      // Those of no country at the end.
      countries: [...by].map(([code, choices]) => ({ code, name: code ? countryName(code) : T('International and others', 'Internazionali e altre'), choices }))
        .sort((a, b) => (!a.code - !b.code) || (a.name < b.name ? -1 : 1)),
    };
  }

  /** Whether the guides `ids` really answer, from where and how big they are. */
  async check(ids) {
    const left = await this.chosen(ids), states = {};
    const work = async () => { while (left.length) { const c = left.shift(); states[c.id] = await this.state(c); } };
    await Promise.all([1, 2, 3, 4].map(work));
    return { states };
  }

  async state(c) {
    let why = '';
    for (const address of c.addresses) {
      try {
        const bytes = await probe(address, await this.via());
        this.alive.set(c.id, address);
        return { ok: true, host: host(address), bytes };
      } catch (e) { why = why || (e instanceof UserError ? e.message : T('it does not answer', 'non risponde')); }
    }
    this.alive.delete(c.id);
    return { ok: false, why };
  }

  /** The addresses of each guide of `ids`, first the one that answers. */
  async addresses(ids) {
    return (await this.chosen(ids)).map((c) => {
      const first = this.alive.get(c.id) || c.id;
      return [first].concat(c.addresses.filter((a) => a !== first));
    });
  }

  async chosen(ids) {
    if (!this.choices.length) await this.load();
    return unique(Array.isArray(ids) ? ids : []).slice(0, 100).map((id) => {
      const c = this.choices.find((x) => x.id === id);
      if (!c) throw new UserError(T('This guide is no longer in the list: open the choice again', 'Questa guida non è più nell\'elenco: riapri la scelta'));
      return c;
    });
  }

  async load() {
    const via = await this.via(), text = async (url) => (await readAll(url, { via, timeout: PATIENCE, max: 4 << 20 })).toString('utf8');
    let names = [];
    try { names = JSON.parse(await text(this.listing)).map((f) => String(f.name)).filter((n) => n.endsWith('.sources.xml')).slice(0, 50); } catch (e) { /* those already known are enough */ }
    const found = await Promise.all((names.length ? names : KNOWN).map((n) => text(this.files + encodeURIComponent(n)).then((t) => parse(t, n, this.local), () => [])));
    const choices = merged([].concat(...found));
    if (!choices.length) throw new UserError(T('The list of guides cannot be read now: check the connection and try again', 'L\'elenco delle guide ora non si legge: controlla la connessione e riprova'));
    this.choices = choices;
    this.at = Date.now();
  }
}

/** The guides chosen for a list, in one text: ` ` between guides, ` | ` between the servers of the
same one. A link with spaces of its own stays whole. */
function guidesOf(text) {
  const out = [];
  let same = false;
  for (const part of String(text || '').split(/\s+/)) {
    const last = out[out.length - 1];
    if (part === '|') same = true;
    else if (!/^https?:\/\//i.test(part)) { if (last && part) last[last.length - 1] += ' ' + part; } else {
      if (same && last) last.push(part); else out.push([part]);
      same = false;
    }
  }
  return out;
}

const guidesText = (guides) => guides.map((g) => g.join(' | ')).join(' ');

module.exports = { GuideSources, guidesOf, guidesText, parse, merged };
