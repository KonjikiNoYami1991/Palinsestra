// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors
'use strict';
const { T } = require('./lang');
const { MAGIC, XzError, XzReader } = require('./xz');
const http = require('http');
const https = require('https');
const net = require('net');
const tls = require('tls');
const zlib = require('zlib');

const USER_AGENT = 'Palinsestra';

/** Error to show: the text never contains addresses, which may have credentials. */
class UserError extends Error {}

function has(headers, name) {
  return Object.keys(headers).some((k) => k.toLowerCase() === name);
}

/** Home addresses: they do not go through the VPN, unless they belong to one of its networks.
*/
function isLocal(host) {
  const h = host.replace(/^\[|\]$/g, '').toLowerCase();
  if (h.includes(':')) return h === '::1' || /^f[cd]|^fe[89ab]/.test(h);
  if (!/^\d+\.\d+\.\d+\.\d+$/.test(h)) return !h.includes('.') || h.endsWith('.local') || h.endsWith('.lan');
  const p = h.split('.').map(Number);
  return p[0] === 10 || p[0] === 127 || (p[0] === 172 && p[1] >= 16 && p[1] < 32) || (p[0] === 192 && p[1] === 168) || (p[0] === 169 && p[1] === 254);
}

const number = (ip) => ip.split('.').reduce((n, x) => n * 256 + Number(x), 0);
function within(host, net) {
  const [base, bits] = String(net).split('/'), size = Math.pow(2, 32 - Number(bits));
  return /^[\d.]+$/.test(host) && /^[\d.]+$/.test(base) && Math.floor(number(host) / size) === Math.floor(number(base) / size);
}

/** Connection to an https site through the proxy of VPN `via` (see vpn.js). */
function connect(target, via, timeout) {
  return new Promise((done, failed) => {
    const req = http.request({ method: 'CONNECT', path: target.hostname + ':' + (target.port || 443), host: '127.0.0.1', port: via.port, agent: false });
    const timer = setTimeout(() => req.destroy(new Error('timeout')), timeout);
    req.on('connect', (res, socket) => { clearTimeout(timer); if (res.statusCode === 200) done(socket); else { socket.destroy(); failed(new Error('proxy')); } });
    req.on('error', (e) => { clearTimeout(timer); failed(e); });
    req.end();
  });
}

// Many small pieces from the same site (DASH): the connection is kept.
const kept = { 'http:': new http.Agent({ keepAlive: true }), 'https:': new https.Agent({ keepAlive: true }) };

/** Starts the request: direct, through proxy `via` or inside `socket`. */
function start(target, headers, via, socket, method, body) {
  const go = (module, ...to) => { const req = module.request(...to); req.end(body || undefined); return req; };
  if (socket) {
    const name = target.hostname.replace(/^\[|\]$/g, '');
    // Without `agent`: with `agent: false` Node ignores createConnection.
    return go(https, target, { method, headers, createConnection: () => tls.connect({ socket, servername: net.isIP(name) ? '' : name, host: name }) });
  }
  if (!via) return go(target.protocol === 'https:' ? https : http, target, { method, headers, agent: kept[target.protocol] });
  return go(http, { method, path: target.origin + target.pathname + target.search, headers: Object.assign({ Host: target.host }, target.username ? { Authorization: 'Basic ' + Buffer.from(decodeURIComponent(target.username) + ':' + decodeURIComponent(target.password)).toString('base64') } : {}, headers), host: '127.0.0.1', port: via.port, agent: false });
}

/** Cookies the sites give along the way, only for whoever gave them: `jar` is a Map. */
function remember(jar, host, res) {
  for (const line of [].concat(res.headers['set-cookie'] || [])) {
    const m = /^\s*([^=;\s]+)=([^;]*)/.exec(line);
    if (m) jar.set(host, Object.assign({}, jar.get(host), { [m[1]]: m[2] }));
  }
}

/**
 * For `hold` of `open`: what is asked of a site lasts as long as the player `res` that is waiting for
 * it. If it leaves, even before the site answers, the connection is closed: some logins allow only
 * one, and the next channel would be refused.
 */
function tiedTo(res) {
  let now = null, gone = false;
  // One that is complete may already be carrying somebody else's request.
  const stop = () => { if (now && !now.complete) now.destroy(); };
  res.on('close', () => { gone = true; stop(); });
  return (x) => { now = x; if (gone) stop(); };
}

/**
 * Request that follows redirects, a GET if `method` does not say otherwise. It gives the open
 * response, with `finalUrl`. `hold` receives the request, then the response: see `tiedTo`.
 */
function open(url, options, hops) {
  const { headers = {}, timeout = 15000, via = null, method = 'GET', body = null, jar = null, gzip = false, hold = null } = options || {};
  const left = hops === undefined ? 5 : hops;
  return new Promise(async (done, failed) => {
    let target;
    try { target = new URL(url); } catch (e) { failed(new UserError(T('Invalid address', 'Indirizzo non valido'))); return; }
    if (target.protocol !== 'http:' && target.protocol !== 'https:') { failed(new UserError(T('Only http and https addresses can be opened', 'Si aprono solo indirizzi http e https'))); return; }
    const sent = Object.assign({}, headers);
    // Some lists copy a browser's headers, which ask for compression: here nobody would undo it.
    for (const k of Object.keys(sent)) if (k.toLowerCase() === 'accept-encoding') delete sent[k];
    sent['Accept-Encoding'] = gzip ? 'gzip' : 'identity'; // `read` undoes it
    if (!has(sent, 'user-agent')) sent['User-Agent'] = USER_AGENT;
    if (jar && jar.has(target.host)) {
      const given = Object.keys(sent).find((k) => k.toLowerCase() === 'cookie'), own = jar.get(target.host);
      sent[given || 'Cookie'] = [given && sent[given]].concat(Object.keys(own).map((k) => k + '=' + own[k])).filter(Boolean).join('; ');
    }
    if (body) sent['Content-Length'] = body.length;
    let req;
    const tunnel = via && (!isLocal(target.hostname) || via.private.some((n) => within(target.hostname, n))) ? via : null;
    let socket = null;
    if (tunnel && target.protocol === 'https:') try { socket = await connect(target, tunnel, timeout); } catch (e) { failed(new UserError(T('The VPN does not reach the site', 'La VPN non raggiunge il sito'))); return; }
    try { req = start(target, sent, tunnel, socket, method, body); } catch (e) { if (socket) socket.destroy(); failed(new UserError(T('Invalid headers in the list', 'Intestazioni della lista non valide'))); return; }
    let late = false;
    const timer = setTimeout(() => { late = true; req.destroy(); failed(new UserError(T('The site does not answer in time', 'Il sito non risponde in tempo'))); }, timeout);
    if (hold) hold(req);
    req.on('error', (e) => {
      clearTimeout(timer);
      // The site was closing the kept connection just then: on a new one it answers.
      if (req.reusedSocket && e.code === 'ECONNRESET' && !late) { open(url, options, hops).then(done, failed); return; }
      failed(new UserError(/CERT|SSL|TLS/i.test(e.code || '') ? T('Invalid HTTPS certificate of the site', 'Certificato HTTPS del sito non valido') : T('Site unreachable', 'Sito non raggiungibile')));
    });
    req.on('response', (res) => {
      clearTimeout(timer);
      if (hold) hold(res);
      if (jar) remember(jar, target.host, res);
      const to = res.headers.location;
      if (res.statusCode >= 300 && res.statusCode < 400 && to) {
        res.resume();
        if (!left) { failed(new UserError(T('The site redirects too many times', 'Il sito rinvia troppe volte'))); return; }
        let next;
        try { next = new URL(to, target); } catch (e) { failed(new UserError(T('The site redirects to an invalid address', 'Il sito rinvia a un indirizzo non valido'))); return; }
        // Credentials given for one site do not go to another.
        const keep = {};
        for (const k of Object.keys(headers)) if (next.host === target.host || !/^(authorization|cookie)$/i.test(k)) keep[k] = headers[k];
        // As browsers do: after these a POST becomes a GET.
        const again = res.statusCode >= 307 || method === 'HEAD' ? { method, body } : {};
        open(next.href, Object.assign({ headers: keep, timeout, via, jar, gzip, hold }, again), left - 1).then(done, failed);
        return;
      }
      if (res.statusCode < 200 || res.statusCode >= 300) {
        res.destroy();
        const error = new UserError(tunnel && res.statusCode >= 502 && !res.headers.server ? T('The VPN or the site do not answer', 'La VPN o il sito non rispondono') : res.statusCode === 401 || res.statusCode === 403 ? T('The site refuses access (HTTP ', 'Il sito rifiuta l\'accesso (HTTP ') + res.statusCode + ')' : T('The site answers with an error (HTTP ', 'Il sito risponde con un errore (HTTP ') + res.statusCode + ')');
        error.status = res.statusCode;
        error.retryAfter = Number(res.headers['retry-after']) || 0;
        failed(error);
        return;
      }
      res.finalUrl = target.href;
      done(res);
    });
  });
}

/**
 * Reads a text in pieces, compressed with gzip or xz too. `each` receives the bytes. An error that
 * would be the same at the next attempt is `useless`.
 */
async function read(url, options, each) {
  const max = (options && options.max) || 400 * 1024 * 1024;
  const res = await open(url, Object.assign({ timeout: 30000 }, options));
  await new Promise((done, failed) => {
    let out = null, xz = null, head = null, size = 0, idle;
    // `destroy` can call this again: the first reason is the one that counts.
    const stop = (e) => { clearTimeout(idle); failed(e instanceof UserError ? e : new UserError(T('Download interrupted', 'Scaricamento interrotto'))); res.destroy(); };
    const alive = () => { clearTimeout(idle); idle = setTimeout(() => stop(new UserError(T('Download stalled for too long', 'Scaricamento fermo da troppo tempo'))), 30000); };
    const take = (chunk) => {
      size += chunk.length;
      if (size > max) { stop(Object.assign(new UserError(T('File too large for the TV', 'File troppo grande per la TV')), { useless: true })); return; }
      try { each(chunk); } catch (e) { stop(e); }
    };
    const finish = () => { clearTimeout(idle); done(); };
    alive();
    res.on('data', (piece) => {
      alive();
      let chunk = piece;
      if (!out && !xz) {
        // Until it is clear what it is: the first pieces may be tiny.
        if (head) chunk = Buffer.concat([head, chunk]);
        head = null;
        if (chunk.length < MAGIC.length && MAGIC.slice(0, chunk.length).equals(chunk)) { head = chunk; return; }
        if (chunk.slice(0, MAGIC.length).equals(MAGIC)) xz = new XzReader((c) => { take(c); if (size > max) throw new XzError(''); });
      }
      if (xz) {
        try { xz.write(chunk); } catch (e) { stop(e instanceof XzError && e.message ? Object.assign(new UserError(e.message), { useless: true }) : e); }
        return;
      }
      if (!out) {
        if (chunk[0] === 0x1f && (chunk.length < 2 || chunk[1] === 0x8b)) {
          out = zlib.createGunzip();
          out.on('data', take);
          out.on('end', finish);
          out.on('error', stop);
          out.on('drain', () => res.resume());
        } else out = 'plain';
      }
      if (out === 'plain') take(chunk);
      else if (!out.write(chunk)) res.pause();
    });
    res.on('end', () => {
      if (xz) { try { xz.end(); finish(); } catch (e) { stop(new UserError(e.message)); } return; }
      if (head) take(head);
      if (out && out !== 'plain') out.end(); else finish();
    });
    res.on('aborted', () => stop());
    res.on('error', stop);
  });
}

async function readAll(url, options) {
  const parts = [];
  await read(url, options, (c) => parts.push(c));
  return Buffer.concat(parts);
}

module.exports = { open, tiedTo, read, readAll, has, isLocal, UserError };
