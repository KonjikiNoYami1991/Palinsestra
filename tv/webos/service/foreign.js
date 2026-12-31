// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Channel lists in JSON (JSPF, W3U, iptv-org, Palinsestra) and XML (XSPF, lists of <channel>),
// turned into M3U. The same rules as packages/library_core/lib/src/foreign_list.dart, with the same
// test cases.
'use strict';
const { T } = require('./lang');
const { UserError } = require('./http');
const { M3uReader } = require('./m3u');

// JSON and XML are read whole: a TV has little memory.
const MAX_BYTES = 30 * 1024 * 1024, MAX_DEPTH = 32;

const CONTAINERS = ['playlist', 'groups', 'stations', 'channels', 'items', 'list', 'track', 'tracks', 'streams', 'data', 'results', 'entries'];
const CHANNEL_TAGS = ['track', 'channel', 'item', 'station'];
const NAME = ['name', 'title', 'channel_name'];
const URLS = ['url', 'stream_url', 'streamurl', 'stream', 'link'];
const LOGO = ['tvg-logo', 'tvg_logo', 'logo', 'logo_url', 'image', 'icon', 'thumbnail', 'logo_30x30'];
const ID = ['tvg-id', 'tvg_id', 'tvgid', 'epg_id'];
const NUMBER = ['tvg-chno', 'tvg_chno', 'chno', 'number', 'num'];
const GROUP = ['group-title', 'group_title', 'group', 'category', 'genre'];
const AGENT = ['user_agent', 'useragent', 'user-agent'];
const REFERER = ['referer', 'referrer'];
const ENTITIES = { amp: '&', lt: '<', gt: '>', quot: '"', apos: '\'' };
const TOKEN = /<!--[\s\S]*?-->|<!\[CDATA\[([\s\S]*?)\]\]>|<\?[\s\S]*?\?>|<!DOCTYPE[^>[]*(?:\[[\s\S]*?\]\s*)?>|<\/([^\s>]+)\s*>|<([^\s/>!?]+)((?:\s+[^\s=>/]+\s*=\s*(?:"[^"]*"|'[^']*'))*)\s*(\/?)>|([^<]+)/gy;

const PAGE = () => T('an HTML page was received', 'ricevuta una pagina HTML'), DEEP = () => T('too many levels one inside another', 'troppi livelli uno dentro l\'altro');
const BROKEN_XML = () => T('the XML file is damaged or incomplete', 'il file XML è rovinato o incompleto');
const refuse = (why) => { throw new UserError(why); };

/** A single line, without control characters: a value does not add lines. */
// eslint-disable-next-line no-control-regex
const clean = (s) => s.replace(/[\x00-\x1f\x7f]+/g, ' ').replace(/ +/g, ' ').trim();

/** Texts and integers; anything else is not a usable value. */
function text(v) {
  if (typeof v === 'string') return clean(v) || null;
  return typeof v === 'number' && Number.isInteger(v) ? String(v) : null;
}
function first(map, keys) {
  for (const k of keys) { const v = text(map[k]); if (v !== null) return v; }
  return null;
}
function texts(map) {
  const out = {};
  if (map && typeof map === 'object' && !Array.isArray(map)) for (const k of Object.keys(map)) { const v = text(map[k]); if (v !== null) out[k] = v; }
  return out;
}
const isBox = (v) => v !== null && typeof v === 'object';
const seconds = (v, milli) => {
  const n = typeof v === 'number' ? v : /^\s*-?\d+\s*$/.test(v || '') ? Number(v) : NaN;
  return Number.isFinite(n) ? Math.trunc(milli ? n / 1000 : n) : null;
};
const attributes = (map) => Object.keys(map).filter((k) => /^[\w-]+$/.test(k)).map((k) => ' ' + k + '="' + map[k].replace(/"/g, '\'') + '"').join('');
const encode = encodeURIComponent;

class Writer {
  constructor(base) { this.base = base; this.out = []; this.header = {}; this.count = 0; this.skipped = 0; }

  add(c) {
    let link = c.url.replace(/ /g, '%20');
    if (!/^[a-z][a-z0-9+.-]*:/i.test(link)) {
      if (!c.relative || !this.base) return;
      try { link = new URL(link, this.base).href; } catch (e) { return; }
    }
    const all = {};
    if (c.id) all['tvg-id'] = c.id;
    if (c.number) all['tvg-chno'] = c.number;
    if (c.logo) all['tvg-logo'] = c.logo;
    if (c.group) all['group-title'] = c.group;
    Object.assign(all, c.attributes);
    const options = Object.assign({}, c.vlc), headers = c.headers || {}, suffix = [];
    for (const k of Object.keys(headers)) {
      const low = k.toLowerCase();
      if (low === 'user-agent') options['http-user-agent'] = headers[k];
      else if (low === 'referer' || low === 'referrer') { delete options['http-referer']; options['http-referrer'] = headers[k]; } else suffix.push(encode(k) + '=' + encode(headers[k]));
    }
    if (suffix.length) link += (link.includes('|') ? '&' : '|') + suffix.join('&');
    const lines = (directive, map) => { for (const k of Object.keys(map || {})) if (/^[\w.-]+$/.test(k)) this.out.push('#' + directive + ':' + k + '=' + map[k] + '\n'); };
    this.out.push('#EXTINF:' + (c.duration > 0 ? c.duration : -1) + attributes(all) + ',' + (c.name || '') + '\n');
    lines('KODIPROP', c.kodi);
    lines('EXTVLCOPT', options);
    this.out.push(link + '\n');
    this.count++;
  }

  toString() { return '#EXTM3U' + attributes(this.header) + '\n' + this.out.join(''); }
}

function readJson(source, out) {
  let root;
  try { root = JSON.parse(source); } catch (e) {
    // Lists written by hand often have one comma too many.
    try { root = JSON.parse(source.replace(/"(?:\\.|[^"\\])*"|,(?=\s*[\]}])/g, (m) => (m === ',' ? '' : m))); } catch (e2) { refuse(T('the JSON file is damaged or incomplete', 'il file JSON è rovinato o incompleto')); }
  }
  if (isBox(root) && root.format === 'palinsestra-playlist') out.header = texts(root.header);
  walk(root, null, false, 0, out);
}

function walk(node, group, isGroup, depth, out) {
  if (depth > MAX_DEPTH) refuse(DEEP());
  if (Array.isArray(node)) { for (const e of node) walk(e, group, isGroup, depth + 1, out); return; }
  if (!isBox(node)) return;
  const item = Object.create(null);
  for (const k of Object.keys(node)) item[k.toLowerCase()] = node[k];
  const inside = Object.keys(item).filter((k) => CONTAINERS.includes(k) && isBox(item[k]));
  if (inside.length) {
    const path = [group, isGroup ? first(item, NAME) : null].filter(Boolean).join(' › ') || null;
    for (const k of inside) walk(item[k], path, k === 'groups', depth + 1, out);
    return;
  }
  // JSPF: `location` is a list of addresses of the same track.
  const track = Array.isArray(item.location);
  const texted = (list) => { const t = Array.isArray(list) ? list.map(text).filter((v) => v !== null) : []; return t; };
  const url = track ? texted(item.location)[0] : first(item, URLS), name = first(item, NAME);
  if (!url || (name === null && !track)) return;
  // A group with an address is another list; `embed` and `isHost` are web pages (W3U).
  if (isGroup || ['embed', 'import', 'ishost'].some((k) => String(item[k]).toLowerCase() === 'true')) { out.skipped++; return; }
  const quality = text(item.quality), channel = text(item.channel), feed = text(item.feed);
  out.add({
    name: [name].concat(quality && /^\d{3,4}[pi]$/.test(quality) ? '(' + quality + ')' : null, texted(item.labels).map((l) => '[' + l + ']')).filter((v) => v !== null).join(' '),
    url, relative: track, duration: seconds(item.duration, track),
    group: first(item, GROUP) || texted(item.categories)[0] || group || (track ? text(item.album) : null),
    logo: first(item, LOGO), id: first(item, ID) || (channel && feed ? channel + '@' + feed : channel), number: first(item, NUMBER),
    attributes: texts(item.attributes), headers: headersOf(item, texts(item.headers)), kodi: texts(item.kodiprops), vlc: texts(item.vlcoptions),
  });
}

function headersOf(item, more) {
  const out = {}, agent = first(item, AGENT), referer = first(item, REFERER);
  if (agent) out['User-Agent'] = agent;
  if (referer) out.Referer = referer;
  return Object.assign(out, more);
}

/** Only the basic entities: those declared in the file, external ones too, stay as they are. */
function unescape(s) {
  return s.replace(/&(#x[0-9a-f]+|#\d+|\w+);/gi, (all, e) => {
    if (e[0] !== '#') return ENTITIES[e] || all;
    const n = /^#x/i.test(e) ? parseInt(e.slice(2), 16) : parseInt(e.slice(1), 10);
    return n > 0 && n <= 0x10ffff ? String.fromCodePoint(n) : all;
  });
}

function readXml(source, out) {
  const stack = [], found = [], categories = {}, folders = {};
  const local = (n) => n.slice(n.indexOf(':') + 1).toLowerCase();
  const titles = (tags, keys) => stack.filter((p) => tags.includes(p.name)).map((p) => first(p.values, keys)).filter(Boolean).join(' › ');
  let xspf = false, ended = false;

  function close() {
    const e = stack.pop(), v = e.values, value = clean(e.text), parent = stack[stack.length - 1];
    if (!parent) { ended = true; return; }
    if (e.name === 'category' || e.name === 'group') {
      const title = v.category_title || v.title;
      if (v.category_id && title) categories[v.category_id] = title;
    }
    if (e.name === 'item' && v.tid) {
      const path = titles(['node'], ['title']);
      if (path) folders[v.tid] = path;
      return;
    }
    if (CHANNEL_TAGS.includes(e.name) && (v.location || first(v, URLS))) {
      if (!v.group) v.group = titles(['group', 'category'], ['name', 'title']);
      found.push(e);
      return;
    }
    // VLC's extensions are in <extension>, inside the entry.
    const inner = parent.name === 'extension', target = inner && stack.length > 1 ? stack[stack.length - 2] : parent;
    const key = inner ? 'vlc:' + e.name : e.name;
    if (e.name === 'option') target.options.push(value);
    else if (value && !(key in target.values)) target.values[key] = value;
  }

  TOKEN.lastIndex = 0;
  while (TOKEN.lastIndex < source.length) {
    const m = TOKEN.exec(source);
    if (!m) refuse(BROKEN_XML());
    const top = stack[stack.length - 1];
    if (m[1] !== undefined) { if (top) top.text += m[1]; } else if (m[6] !== undefined) { if (top) top.text += unescape(m[6]); } else if (m[2]) {
      if (!top || top.tag !== m[2]) refuse(BROKEN_XML());
      close();
    } else if (m[3]) {
      const name = local(m[3]);
      if (!top) {
        if (ended) refuse(BROKEN_XML());
        if (name === 'html') refuse(PAGE());
        if (name === 'tv') refuse(T('this is a TV guide (XMLTV), not a list of channels: add it as a guide', 'è una guida TV (XMLTV), non una lista di canali: aggiungila come guida'));
        if (['rss', 'feed', 'opml'].includes(name)) refuse(T('this is a news feed (RSS), not a list of channels', 'è un notiziario (RSS), non una lista di canali'));
        xspf = name === 'playlist';
      }
      if (stack.length >= MAX_DEPTH) refuse(DEEP());
      const values = Object.create(null);
      for (const a of m[4].match(/[^\s=]+\s*=\s*(?:"[^"]*"|'[^']*')/g) || []) {
        const eq = a.indexOf('='), v = clean(unescape(a.slice(eq + 1).trim().slice(1, -1)));
        if (v) values[local(a.slice(0, eq).trim())] = v;
      }
      stack.push({ tag: m[3], name, values, options: [], text: '' });
      if (m[5]) close();
    }
  }
  if (!ended || stack.length) refuse(BROKEN_XML());

  for (const { name, values: v, options } of found) {
    const track = xspf && name === 'track', vlc = {};
    for (const o of options) { const eq = o.indexOf('='); if (eq > 0) vlc[o.slice(0, eq)] = o.slice(eq + 1); }
    out.add({
      name: first(v, NAME), url: (track ? v.location : null) || first(v, URLS) || v.location, relative: track, duration: seconds(v.duration, track),
      group: folders[v['vlc:id']] || categories[v.category_id] || first(v, GROUP) || (track ? v.album : null),
      logo: first(v, LOGO), id: first(v, ID), number: first(v, NUMBER), headers: headersOf(v), vlc,
    });
  }
}

/** The M3U derived from `source`, or `null` if it is neither JSON nor XML. */
function toM3u(source, base) {
  source = source.replace(/^\ufeff/, '');
  const head = source.slice(0, 512), json = /^\s*[[{]/.test(head);
  if (!json && !/^\s*</.test(head)) return null;
  if (!json && /<(!doctype\s+)?html[\s>]/i.test(head)) refuse(PAGE());
  const out = new Writer(base);
  if (json) readJson(source, out); else readXml(source, out);
  if (!out.count) refuse(out.skipped ? T('it contains only web pages or links to other lists', 'contiene solo pagine web o link ad altre liste') : T('no channel recognised in the file ', 'nessun canale riconosciuto nel file ') + (json ? 'JSON' : 'XML'));
  return out.toString();
}

/** Like `M3uReader`, but it also accepts JSON and XML: it can tell from the first character. */
class ListReader {
  constructor(base) { this.base = base; this.m3u = new M3uReader(); this.parts = null; this.size = 0; this.known = false; }

  write(chunk) {
    if (!this.known) {
      let i = 0;
      // Spaces, line breaks and BOM say nothing.
      while (i < chunk.length && [0x20, 0x09, 0x0a, 0x0d, 0xef, 0xbb, 0xbf].includes(chunk[i])) i++;
      if (i < chunk.length) {
        this.known = true;
        if ([0x3c, 0x5b, 0x7b].includes(chunk[i])) this.parts = [];
      }
    }
    if (!this.parts) { this.m3u.write(chunk); return; }
    this.size += chunk.length;
    if (this.size > MAX_BYTES) refuse(T('JSON or XML list too large for the TV', 'Lista JSON o XML troppo grande per la TV'));
    this.parts.push(chunk);
  }

  end() {
    if (this.parts) {
      const bytes = Buffer.concat(this.parts);
      this.parts = null;
      const utf8 = bytes.toString('utf8');
      this.m3u.text(toM3u(utf8.includes('\ufffd') ? bytes.toString('latin1') : utf8, this.base));
    }
    return this.m3u.end();
  }
}

module.exports = { ListReader, toM3u };
