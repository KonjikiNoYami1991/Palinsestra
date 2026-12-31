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

/** Reads an XMLTV in pieces keeping only the wanted channels and the next 36 hours. */
class GuideReader {
  constructor(wanted, now) {
    this.wanted = wanted;
    this.from = now - 4 * HOUR;
    this.to = now + 36 * HOUR;
    this.decoder = new StringDecoder('utf8');
    this.buffer = '';
    this.found = new Map();
    // The plots only as long as they fit: a TV's memory is small.
    this.room = 8000000;
  }

  write(chunk) {
    this.buffer += this.decoder.write(chunk);
    let from = 0;
    for (;;) {
      const start = this.buffer.indexOf('<programme', from);
      // The start of the tag may straddle two pieces.
      if (start < 0) { from = Math.max(from, this.buffer.length - 10); break; }
      const end = this.buffer.indexOf('</programme>', start);
      if (end < 0) { from = start; break; }
      this.programme(this.buffer, start, end);
      from = end + 12;
    }
    this.buffer = this.buffer.slice(from);
    if (this.buffer.length > 4 * 1024 * 1024) this.buffer = '';
  }

  programme(text, start, end) {
    const close = text.indexOf('>', start);
    const tag = text.slice(start, close);
    const attribute = (n) => { const m = new RegExp('\\s' + n + '\\s*=\\s*(?:"([^"]*)"|\'([^\']*)\')').exec(tag); return m ? (m[1] === undefined ? m[2] : m[1]) : ''; };
    const id = unescape(attribute('channel')).toLowerCase();
    if (!this.wanted.has(id)) return;
    const at = time(attribute('start')), stop = time(attribute('stop'));
    if (!(at < this.to) || stop <= this.from || at < this.from - 24 * HOUR) return;
    const m = /<title[^>]*>([\s\S]*?)<\/title>/.exec(text.slice(close, end));
    if (!this.found.has(id)) this.found.set(id, []);
    const p = { start: at, stop, title: m ? unescape(m[1]) : T('Untitled', 'Senza titolo') };
    const d = this.room > 0 && /<desc[^>]*>([\s\S]*?)<\/desc>/.exec(text.slice(close, end));
    if (d) {
      p.description = unescape(d[1]).slice(0, 300);
      this.room -= p.description.length;
    }
    this.found.get(id).push(p);
  }

  end() {
    for (const list of this.found.values()) {
      list.sort((a, b) => a.start - b.start);
      list.forEach((p, i) => { if (!(p.stop > p.start)) p.stop = list[i + 1] ? list[i + 1].start : p.start + HOUR; });
    }
    return this.found;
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

module.exports = { GuideReader, between, nowNext, time };
