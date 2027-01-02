// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Same rules as packages/library_core/lib/src/xtream.dart: the live channels. Films and series are
// in films.js.
'use strict';
const { T } = require('./lang');
const { readAll, UserError } = require('./http');
const { MAX_CHANNELS } = require('./m3u');
const { DEFAULT_DAYS } = require('./catchup');

/** Login from what is typed: `tv.esempio.it:8080` or a full link. */
function login(server, username, password) {
  const raw = (server || '').trim();
  let u;
  try { u = new URL(raw.includes('://') ? raw : 'http://' + raw); } catch (e) { return null; }
  if (!/^https?:$/.test(u.protocol) || !u.hostname) return null;
  return {
    base: u.origin + u.pathname.replace(/\/[^/]+\.php$/i, '').replace(/\/+$/, '') + '/',
    username: (username || '').trim() || u.searchParams.get('username') || '', password: (password || '').trim() || u.searchParams.get('password') || '',
  };
}

/** A `get.php` link with user and password: the API gives only the channels, the link thousands of
films too. */
function fromLink(link) {
  let u;
  try { u = new URL(link.trim()); } catch (e) { return null; }
  if (!/\/(get|player_api)\.php$/i.test(u.pathname)) return null;
  const l = login(link);
  return l && l.username && l.password ? l : null;
}

const text = (v) => (v === null || v === undefined ? '' : String(v).replace(/[\x00-\x1f\x7f]+/g, ' ').trim());
const int = (v) => { const n = parseInt(v === true ? 1 : v, 10); return Number.isFinite(n) ? n : null; };

function php(l, file) {
  return l.base + file + '.php?username=' + encodeURIComponent(l.username) + '&password=' + encodeURIComponent(l.password);
}

async function json(url, way) {
  const body = await readAll(url, Object.assign({}, way, { max: 150 * 1024 * 1024 }));
  try { return JSON.parse(body.toString('utf8')); } catch (e) { return null; }
}

/** Hours between the server's clock and UTC: catch-up addresses want the server's time. */
function offsetOf(server) {
  const stamp = int(server && server.timestamp_now), m = /^\s*(\d{4})-(\d\d?)-(\d\d?)[ T](\d\d?):(\d\d)(?::(\d\d))?/.exec((server && server.time_now) || '');
  if (stamp === null || !m) return 0;
  const quarters = Math.round((Date.UTC(m[1], m[2] - 1, m[3], m[4], m[5], m[6] || 0) / 1000 - stamp) / 900);
  return Math.abs(quarters) > 56 ? 0 : quarters / 4;
}

function rows(data) {
  if (Array.isArray(data)) return data.filter((x) => x && typeof x === 'object');
  if (data && typeof data === 'object' && !data.user_info) return Object.keys(data).map((k) => data[k]).filter((x) => x && typeof x === 'object');
  throw new UserError(T('The Xtream Codes server sent an invalid list', 'Il server Xtream Codes ha mandato un elenco non valido'));
}

/** Checks the login: `{ user, server }`. */
async function enter(l, way) {
  const account = await json(php(l, 'player_api'), way);
  const user = account && account.user_info;
  if (!user || typeof user !== 'object') throw new UserError(T('No Xtream Codes server answers at this address', 'A questo indirizzo non risponde un server Xtream Codes'));
  if (int(user.auth) === 0) throw new UserError(T('The server does not recognise user or password', 'Il server non riconosce utente o password'));
  const status = text(user.status).toLowerCase();
  if (status === 'expired') throw new UserError(T('The subscription has expired', 'L\'abbonamento è scaduto'));
  if (status === 'banned' || status === 'disabled') throw new UserError(T('The server has disabled this login', 'Il server ha disattivato questo accesso'));
  return { user, server: account.server_info };
}

/** `way`: `{ via, headers }`, the VPN and the headers to use (and the other options of `read`). */
async function load(l, way) {
  const { user, server } = await enter(l, way), offset = offsetOf(server);
  const formats = user.allowed_output_formats;
  // The TV opens HLS willingly: it is used when the server offers it.
  const format = Array.isArray(formats) && formats.includes('m3u8') ? 'm3u8' : 'ts';
  const groups = {};
  for (const c of rows(await json(php(l, 'player_api') + '&action=get_live_categories', way))) groups[String(c.category_id)] = text(c.category_name);
  const streams = rows(await json(php(l, 'player_api') + '&action=get_live_streams', way));
  const prefix = l.base + 'live/' + encodeURIComponent(l.username) + '/' + encodeURIComponent(l.password) + '/';
  const entries = [];
  for (const s of streams.slice(0, MAX_CHANNELS)) {
    const id = int(s.stream_id);
    if (id === null) continue;
    const logo = text(s.stream_icon), n = int(s.num);
    entries.push({
      name: text(s.name) || T('Channel ', 'Canale ') + id, group: groups[String(s.category_id)] || '', logo: /^https?:\/\//i.test(logo) ? logo : null,
      number: n > 0 ? n : null, tvgId: text(s.epg_channel_id), shift: 0, url: prefix + id + '.' + format, headers: null, kind: format === 'ts' ? 'ts' : 'hls',
    });
    if (int(s.tv_archive) === 1) {
      const days = int(s.tv_archive_duration);
      entries[entries.length - 1].archive = Object.assign({ mode: 'xtream', days: days > 0 ? days : DEFAULT_DAYS }, offset ? { correction: offset * 3600 } : {});
    }
  }
  return { entries, guides: [php(l, 'xmltv')], skipped: Math.max(0, streams.length - MAX_CHANNELS), valid: true };
}

/**
 * The programmes of a channel with an archive, past ones included: `{ start, stop, title,
 * description }`, from the server. The XMLTV guide often has only those to come. `url`: the
 * channel's address.
 */
async function past(l, url, way) {
  const id = /\/(\d+)(?:\.\w+)?$/.exec(url);
  if (!id) return [];
  const data = JSON.parse((await readAll(php(l, 'player_api') + '&action=get_simple_data_table&stream_id=' + id[1], Object.assign({ max: 8 * 1024 * 1024 }, way))).toString('utf8'));
  const plain = (v) => text(Buffer.from(typeof v === 'string' ? v : '', 'base64').toString('utf8'));
  return (data && Array.isArray(data.epg_listings) ? data.epg_listings : []).filter((x) => x && typeof x === 'object')
    .map((x) => ({ start: int(x.start_timestamp) * 1000, stop: int(x.stop_timestamp) * 1000, title: plain(x.title), description: plain(x.description).slice(0, 300) }))
    .filter((p) => p.start > 0 && p.stop > p.start).sort((a, b) => a.start - b.start);
}

module.exports = { login, fromLink, load, past, php, text, int };
