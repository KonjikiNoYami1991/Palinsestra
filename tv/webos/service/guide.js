// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors
'use strict';
const { T } = require('./lang');
const { StringDecoder } = require('string_decoder');

const HOUR = 3600000;
const ENTITIES = { amp: '&', lt: '<', gt: '>', quot: '"', apos: '\'' };

function unescape(s) {
  return s.replace(/^\s*<!\[CDATA\[([\s\S]*?)\]\]>\s*$/, '$1').replace(/&(#x[0-9a-f]+|#\d+|\w+);/gi, (all, e) => {
    if (e[0] !== '#') return ENTITIES[e] || all;
    const n = /^#x/i.test(e) ? parseInt(e.slice(2), 16) : parseInt(e.slice(1), 10);
    return n > 0 && n <= 0x10ffff ? String.fromCodePoint(n) : all;
  }).replace(/\s+/g, ' ').trim();
}

/** `20261225203000 +0100`; without a time zone UTC is assumed. */
function time(s) {
  const m = /^\s*(\d{4})(\d\d)(\d\d)(\d\d)(\d\d)(\d\d)?\s*(?:([+-])(\d\d):?(\d\d))?/.exec(s || '');
  if (!m) return NaN;
  const zone = m[7] ? (m[7] === '-' ? -1 : 1) * (Number(m[8]) * 60 + Number(m[9])) * 60000 : 0;
  return Date.UTC(m[1], m[2] - 1, m[3], m[4], m[5], m[6] || 0) - zone;
}

/// Channels everybody calls in two ways.
const SAME_AS = { '20mediaset': 'mediaset20', rai3tgraosta: 'rai3tgrvalledaosta', rai3tgrfvgbis: 'rai3tgrfurlanijajulijskakrajina', rairadio2visualradio: 'rairadio2' };
/// The free services' channels: `PlutoTvAnime` and `PlutoAnime` are the same.
const SERVICE = /^(pluto|rakuten|samsung|wedo|rlaxx)tv(?=.)/;

/** Name and country of a guide id; null without letters (numbers only match when written the same). */
function parsed(lower) {
  const m = /^(.*[^.\s])\.([a-z]{2})$/.exec(lower), country = m && m[2] !== 'tv' ? m[2] : '';
  const name = (country ? m[1] : lower).replace(/(?<=\p{N})[^\p{L}\p{M}\p{N}+&]+(?=\p{N})/gu, '.').replace(/[^\p{L}\p{M}\p{N}+&.]+/gu, '').replace(/(?<!\p{N})\.|\.(?!\p{N})/gu, '').replace(SERVICE, '$1');
  return /\p{L}/u.test(name) ? { name: SAME_AS[name] || name, country } : null;
}

/** The guide's ids looked up the way lists write them: same rule as `GuideIds` in packages/epg_core. */
class GuideIds {
  constructor() {
    this.exact = new Set();
    this.spelled = new Map();
    this.countries = new Map();
    this.names = new Map();
  }

  /** The name shown for the channel `id`: on two channels it says nothing. */
  addName(id, name) {
    const p = parsed(name.toLowerCase()), key = p && p.name + ' ' + p.country, lower = id.toLowerCase();
    if (p) this.names.set(key, !this.names.has(key) || this.names.get(key) === lower ? lower : null);
  }

  add(id) {
    const lower = id.toLowerCase();
    if (this.exact.has(lower)) return;
    this.exact.add(lower);
    const p = parsed(lower);
    if (!p) return;
    const key = p.name + ' ' + p.country;
    if (!this.spelled.has(key)) this.spelled.set(key, lower);
    if (!p.country) return;
    if (!this.countries.has(p.name)) this.countries.set(p.name, new Map());
    const all = this.countries.get(p.name);
    if (!all.has(p.country)) all.set(p.country, lower);
  }

  find(id) {
    const lower = id.toLowerCase();
    if (this.exact.has(lower)) return lower;
    const p = parsed(lower);
    if (!p) return null;
    const same = this.spelled.get(p.name + ' ' + p.country);
    if (same) return same;
    const all = !p.country && this.countries.get(p.name);
    if (all) return all.size === 1 ? all.values().next().value : null;
    return this.names.get(p.name + ' ' + p.country) || null;
  }
}

/// Fake programmes some guides put where they know nothing («EPG non disponibile»): same rule as
/// `isPlaceholderTitle` in packages/epg_core. They would hide the real ones of the next guides.
const NOTICE = /^(?:no epg(?: (?:data|info|information))?(?: (?:available|found))?|no (?:tv )?(?:guide|programme?|program|schedule|event)s? (?:data|info|information|details)(?: (?:available|found))?|no (?:data|info|information|details|(?:tv )?guide|programme?s?|programs?|programming|schedule|listings?) (?:available|found)|no information|(?:epg|(?:tv )?guide|schedule|(?:programme? |program )?(?:data|info|information|details)|programming) (?:is |are )?(?:currently )?(?:not available|unavailable)|(?:epg|guida(?: tv)?|palinsesto|programmazione|programmi|informazioni?(?: sul programma)?|dati) (?:al momento )?(?:non disponibil[ei]|assent[ei])|nessun[ao]? (?:epg|guida|informazione|programmazione|dato)(?: disponibile)?|keine? (?:epg|epg daten|programm|programmdaten|programminformation(?:en)?|sendungsinformation(?:en)?|informationen|daten) (?:verfügbar|vorhanden)|kein epg|keine (?:epg daten|programmdaten|programminformation(?:en)?|sendungsinformation(?:en)?)|(?:epg|programm|programminformation(?:en)?) nicht (?:verfügbar|vorhanden)|(?:epg|programme|programmation|guide|grille|informations?) (?:non |in|pas )disponibles?|(?:aucune?|pas d|pas de) (?:epg|information|programme|programmation|donnée)s?(?: disponibles?)|aucune information|pas d epg|(?:epg|guía|programación|información|programa) no disponible|sin (?:epg|programación|información|datos)(?: disponibles?)?|(?:epg|guia|programação|informação|informações|programa) (?:não disponíve(?:l|is)|indisponíve(?:l|is))|sem (?:epg|programação|informação|informações)|geen (?:epg|programma ?informatie|programmagegevens|informatie|gegevens)(?: beschikbaar)?|brak (?:epg|informacji|informacji o programie|danych|danych epg|programu))$/;
function placeholder(title) { return title.length <= 80 && NOTICE.test(title.toLowerCase().replace(/[^\p{L}\p{M}\p{N}]+/gu, ' ').trim()); }

/// Programmes already over, for the channels with catch-up: at most this many, without plot.
const MAX_PAST = 40000;

/**
 * Reads an XMLTV in pieces keeping only the wanted channels and the next 36 hours. `archive`: the
 * channels with catch-up, each with its days; of those the past is kept too.
 */
class GuideReader {
  constructor(wanted, now, archive) {
    this.wanted = wanted;
    this.now = now;
    // By spelling: the guide may write the ids in another way.
    this.archive = new Map();
    this.days = 0;
    for (const [id, days] of archive || []) {
      const p = parsed(id);
      for (const key of [id].concat(p ? [p.name + ' ' + p.country, p.name + ' '] : [])) this.archive.set(key, Math.max(days, this.archive.get(key) || 0));
      this.days = Math.max(this.days, days);
    }
    this.past = 0;
    this.names = new Set();
    for (const id of wanted) { const p = parsed(id); if (p) this.names.add(p.name + ' ' + p.country); }
    this.from = now - 4 * HOUR;
    this.to = now + 36 * HOUR;
    this.decoder = new StringDecoder('utf8');
    this.buffer = '';
    this.found = new Map();
    this.logos = new Map();
    this.useful = new Map(); // id in the guide → is it for a wanted channel?
    this.taken = new Set();  // spellings already found: the first one is enough
    this.declared = new Set();
    this.chosen = new Map();
    this.titles = [];        // [id, name shown] of the channels that may be wanted
    // The plots only as long as they fit: a TV's memory is small.
    this.room = 8000000;
  }

  write(chunk) {
    this.buffer += this.decoder.write(chunk);
    const text = this.buffer;
    let from = 0, channel = text.indexOf('<channel');
    for (;;) {
      if (channel >= 0 && channel < from) channel = text.indexOf('<channel', from);
      const start = text.indexOf('<programme', from);
      if (channel >= 0 && (start < 0 || channel < start)) {
        const close = text.indexOf('>', channel);
        if (close < 0) { from = channel; break; }
        const end = text[close - 1] === '/' ? close + 1 : text.indexOf('</channel>', close);
        if (end < 0) { from = channel; break; }
        this.channel(text.slice(channel, end));
        from = end;
        continue;
      }
      // The start of the tag may straddle two pieces.
      if (start < 0) { from = Math.max(from, text.length - 10); break; }
      const end = text.indexOf('</programme>', start);
      if (end < 0) { from = start; break; }
      this.programme(text, start, end);
      from = end + 12;
    }
    this.buffer = text.slice(from);
    if (this.buffer.length > 4 * 1024 * 1024) this.buffer = '';
  }

  /** Could this id of the guide be a wanted channel? `end` decides. */
  wants(raw) {
    if (this.useful.has(raw)) return this.useful.get(raw);
    const lower = raw.toLowerCase();
    let yes = this.wanted.has(lower);
    if (!yes) {
      const p = parsed(lower), key = p && p.name + ' ' + p.country;
      yes = !!p && !this.taken.has(key) && (this.names.has(key) || this.names.has(p.name + ' '));
      if (yes) this.taken.add(key);
    }
    this.useful.set(raw, yes);
    return yes;
  }

  channel(text) {
    const id = /\sid\s*=\s*(?:"([^"]*)"|'([^']*)')/.exec(text);
    if (!id) return;
    const raw = unescape(id[1] === undefined ? id[2] : id[1]), lower = raw.toLowerCase();
    this.declared.add(raw);
    const p = parsed(lower);
    let wanted = this.wanted.has(lower) || (p && (this.names.has(p.name + ' ' + p.country) || this.names.has(p.name + ' ')));
    for (const m of text.match(/<display-name[^>]*>[^<]*/g) || []) {
      const title = unescape(m.slice(m.indexOf('>') + 1)), n = parsed(title.toLowerCase());
      if (!n || !this.names.has(n.name + ' ' + n.country)) continue;
      this.titles.push([raw, title]);
      if (!wanted) this.useful.set(raw, wanted = true);
    }
    const icon = /<icon\s[^>]*?src\s*=\s*(?:"([^"]*)"|'([^']*)')/.exec(text);
    const src = icon && unescape(icon[1] === undefined ? icon[2] : icon[1]);
    if (!src || !/^https?:\/\//i.test(src) || this.logos.has(lower)) return;
    if (wanted) this.logos.set(lower, src);
  }

  programme(text, start, end) {
    const close = text.indexOf('>', start);
    const tag = text.slice(start, close);
    const attribute = (n) => { const m = new RegExp('\\s' + n + '\\s*=\\s*(?:"([^"]*)"|\'([^\']*)\')').exec(tag); return m ? (m[1] === undefined ? m[2] : m[1]) : ''; };
    const raw = unescape(attribute('channel')), id = raw.toLowerCase();
    if (this.useful.get(raw) === false) return;
    const m = /<title[^>]*>([\s\S]*?)<\/title>/.exec(text.slice(close, end)), title = m ? unescape(m[1]) : T('Untitled', 'Senza titolo');
    if (placeholder(title) || !this.wants(raw)) return;
    // Some guides repeat a channel with ids that differ only in case: the first one stays.
    if (this.declared.has(raw)) {
      if (!this.chosen.has(id)) this.chosen.set(id, raw);
      if (this.chosen.get(id) !== raw) return;
    }
    const at = time(attribute('start')), stop = time(attribute('stop'));
    if (!(at < this.to)) return;
    const old = stop <= this.from || at < this.from - 24 * HOUR;
    if (old && (!(stop > at) || at < this.now - this.days * 24 * HOUR || at < this.now - this.daysOf(id) * 24 * HOUR || ++this.past > MAX_PAST)) return;
    if (!this.found.has(id)) this.found.set(id, []);
    const p = { start: at, stop, title };
    const d = !old && this.room > 0 && /<desc[^>]*>([\s\S]*?)<\/desc>/.exec(text.slice(close, end));
    if (d) {
      p.description = unescape(d[1]).slice(0, 300);
      this.room -= p.description.length;
    }
    this.found.get(id).push(p);
  }

  /** Days of catch-up of a channel of the guide. */
  daysOf(id) {
    const p = parsed(id);
    return this.archive.get(id) || (p && (this.archive.get(p.name + ' ' + p.country) || this.archive.get(p.name + ' '))) || 0;
  }

  end() {
    for (const list of this.found.values()) {
      list.sort((a, b) => a.start - b.start);
      list.forEach((p, i) => { if (!(p.stop > p.start)) p.stop = list[i + 1] ? list[i + 1].start : p.start + HOUR; });
    }
    return this.forWanted(this.found);
  }

  /** The logos the guide gives, by the ids of the lists. */
  icons() { return this.forWanted(this.logos); }

  /** From the guide's ids to those of the lists. */
  forWanted(by) {
    const ids = new GuideIds(), out = new Map();
    for (const id of by.keys()) ids.add(id);
    for (const [id, title] of this.titles) if (by.has(id.toLowerCase())) ids.addName(id, title);
    for (const id of this.wanted) { const found = ids.find(id); if (found) out.set(id, by.get(found)); }
    return out;
  }
}

/** Now and next; `shift` in hours, like `tvg-shift`. */
function nowNext(list, shift, now) {
  const move = (shift || 0) * HOUR, t = now - move;
  const out = (p) => (p ? { title: p.title, start: new Date(p.start + move).toISOString(), stop: new Date(p.stop + move).toISOString() } : null);
  const i = (list || []).findIndex((p) => p.stop > t);
  if (i < 0) return { now: null, next: null };
  return list[i].start <= t ? { now: out(list[i]), next: out(list[i + 1]) } : { now: null, next: out(list[i]) };
}

/** The programmes between `from` and `to`, for the grid; `shift` as in `nowNext`. */
function between(list, shift, from, to) {
  const move = (shift || 0) * HOUR;
  return (list || []).filter((p) => p.stop + move > from && p.start + move < to)
    .map((p) => ({ title: p.title, start: new Date(p.start + move).toISOString(), stop: new Date(p.stop + move).toISOString(), description: p.description }));
}

module.exports = { parsed, placeholder, GuideIds, GuideReader, between, nowNext, time };
