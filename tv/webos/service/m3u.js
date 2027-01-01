// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors
'use strict';
const { T } = require('./lang');
const { officialOf } = require('./official');
const { isWltv, available } = require('./wltv');
const { propertiesOf, mergeHeaders } = require('./drm');
const { isMulticast } = require('./multicast');
const { catchupOf } = require('./catchup');
const { StringDecoder } = require('string_decoder');

// A TV has little memory: beyond this it is ignored, and it says so.
const MAX_CHANNELS = 100000;

const ATTRIBUTE = /([\w-]+)\s*=\s*(?:"([^"]*)"|'([^']*)'|([^\s",]+))/g;
// Streams the TV cannot open: they stay in the list, and opening them says why.
const CLOSED = /^(rtsps?|rtmp[a-z]*|mms[a-z]*|srt):\/\/./i;

function attributes(text) {
  const out = {};
  let m;
  ATTRIBUTE.lastIndex = 0;
  while ((m = ATTRIBUTE.exec(text))) {
    const v = m[2] !== undefined ? m[2] : m[3] !== undefined ? m[3] : m[4];
    out[m[1].toLowerCase()] = v.trim();
  }
  return out;
}

/** First comma outside the quotes: the name begins there. */
function nameAt(line) {
  let quoted = false;
  for (let i = 0; i < line.length; i++) {
    if (line[i] === '"') quoted = !quoted;
    else if (line[i] === ',' && !quoted) return i;
  }
  return line.lastIndexOf(',');
}

function decode(s) { try { return decodeURIComponent(s); } catch (e) { return s; } }

/** Format of a stream, from its address; `null` if it cannot be told. */
function kindOf(url, duration) {
  const path = url.split(/[?#]/)[0].toLowerCase();
  if (duration > 0 || /\.(mp4|m4v|mkv|avi|mov|webm|mp3|m4a|flac)$/.test(path)) return 'file';
  // Microsoft's servers give the same channel in several formats.
  const packed = /\.isml?\/manifest(?:\(format=(mpd|m3u8))?/.exec(path);
  if (/\.mpd$/.test(path) || (packed && packed[1] === 'mpd')) return 'dash';
  if (packed) return packed[1] ? 'hls' : 'smooth';
  if (/\.flv$/.test(path)) return 'flv';
  if (/\.m3u8?$/.test(path)) return 'hls';
  if (/\.ts$/.test(path)) return 'ts';
  return null;
}

/** Reads an M3U playlist in pieces: `write` the bytes, `end` gives the result. */
class M3uReader {
  constructor() {
    this.decoder = new StringDecoder('utf8');
    this.rest = '';
    this.first = true;
    this.entries = [];
    this.guides = [];
    this.skipped = 0;
    this.header = false;
    this.defaults = {};   // what `#EXTM3U` says for all the channels
    this.clear();
  }

  clear() { this.info = null; this.headers = null; this.group = null; this.properties = []; }

  write(chunk) { this.text(this.decoder.write(chunk)); }

  text(s) {
    const lines = (this.rest + s).split('\n');
    this.rest = lines.pop();
    for (const l of lines) this.line(l);
  }

  end() {
    this.text(this.decoder.end() + '\n');
    return { entries: this.entries, guides: this.guides, skipped: this.skipped, valid: this.header || this.entries.length > 0 };
  }

  line(raw) {
    let l = raw.trim();
    if (this.first) { l = l.replace(/^\ufeff/, ''); if (l) this.first = false; }
    if (!l) return;
    if (l[0] !== '#') { this.url(l); return; }
    const upper = l.slice(0, 12).toUpperCase();
    if (upper.startsWith('#EXTM3U')) {
      this.header = true;
      const a = this.defaults = attributes(l);
      for (const k of ['url-tvg', 'x-tvg-url']) {
        for (const u of (a[k] || '').split(',')) if (/^https?:\/\//i.test(u.trim()) && !this.guides.includes(u.trim())) this.guides.push(u.trim());
      }
    } else if (upper.startsWith('#EXTINF:')) {
      const i = nameAt(l);
      const head = i < 0 ? l : l.slice(0, i);
      const a = attributes(head);
      this.info = {
        name: i < 0 ? '' : l.slice(i + 1).trim(), tvgId: a['tvg-id'] || '', tvgName: a['tvg-name'] || '', drm: a['x-palinsestra-drm'], logo: a['tvg-logo'] || '', country: a['tvg-country'], archive: catchupOf(a, this.defaults),
        chno: a['tvg-chno'] || '', shift: Number(a['tvg-shift']) || 0, group: a['group-title'], duration: parseFloat(l.slice(8)) || -1,
      };
    } else if (upper.startsWith('#EXTGRP:')) this.group = l.slice(8).trim();
    else if (upper.startsWith('#EXTVLCOPT:')) {
      const m = /^#EXTVLCOPT:\s*http-(user-agent|referrer|referer)\s*=\s*(.+)$/i.exec(l);
      if (m) this.header_(m[1].toLowerCase() === 'user-agent' ? 'User-Agent' : 'Referer', m[2]);
    } else if (upper.startsWith('#KODIPROP:')) {
      const eq = l.indexOf('=');
      if (eq > 0) this.properties.push([l.slice(10, eq).trim(), l.slice(eq + 1).trim()]);
    }
  }

  header_(name, value) {
    this.headers = this.headers || {};
    for (const k of Object.keys(this.headers)) if (k.toLowerCase() === name.toLowerCase()) delete this.headers[k];
    this.headers[name] = value.trim();
  }

  /** What the `#KODIPROP` lines say: format, protection and headers of their own. */
  declared(entry) {
    const p = propertiesOf(this.properties);
    if (p.manifest) entry.kind = p.manifest;
    if (p.drm) Object.assign(entry, { protection: p.drm, drm: 'yes' });
    for (const k of ['manifestHeaders', 'streamHeaders']) if (Object.keys(p[k]).length) entry[k] = p[k];
    // For the formats the TV's player opens there is only one set.
    if (p.manifest !== 'dash' && !p.drm && entry.streamHeaders) entry.headers = mergeHeaders(entry.headers, entry.streamHeaders);
  }

  url(l) {
    const pipe = l.indexOf('|');
    const url = pipe < 0 ? l : l.slice(0, pipe).trim();
    if (pipe >= 0) {
      for (const part of l.slice(pipe + 1).split('&')) {
        const eq = part.indexOf('=');
        if (eq > 0) this.header_(decode(part.slice(0, eq)), decode(part.slice(eq + 1)));
      }
    }
    const i = this.info || { name: '', tvgId: '', tvgName: '', logo: '', chno: '', shift: 0, duration: -1 };
    const official = officialOf(url);
    const world = isWltv(url) && available();
    const local = isMulticast(url), closed = CLOSED.exec(url);
    if ((!official && !world && !local && !closed && !/^https?:\/\//i.test(url)) || this.entries.length >= MAX_CHANNELS) this.skipped++;
    else {
      const chno = i.chno ? Number(i.chno.replace(',', '.')) : NaN;
      this.entries.push({
        name: i.name || i.tvgName || decode(url.split(/[?#]/)[0].split('/').pop()) || T('No name', 'Senza nome'), group: i.group || this.group || '',
        logo: /^https?:\/\//i.test(i.logo) ? i.logo : null, number: Number.isFinite(chno) ? chno : null,
        tvgId: i.tvgId, shift: i.shift, url, headers: this.headers, kind: local ? 'ts' : closed ? closed[1].toLowerCase() : kindOf(url, i.duration),
      });
      const entry = this.entries[this.entries.length - 1];
      if (this.properties.length && !official && !world) this.declared(entry);
      if (official) Object.assign(this.entries[this.entries.length - 1], { official, kind: null });
      // From the Palinsestra server's playlist.
      if (i.drm === 'yes' || i.drm === 'maybe') this.entries[this.entries.length - 1].drm = i.drm;
      if (i.archive && !official && !world && !local && !closed) entry.archive = i.archive;
      if (i.country) this.entries[this.entries.length - 1].country = i.country;
    }
    this.clear();
  }
}

module.exports = { M3uReader, kindOf, MAX_CHANNELS };
