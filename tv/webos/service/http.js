// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors
'use strict';
const http = require('http');
const https = require('https');
const zlib = require('zlib');

const USER_AGENT = 'Palinsestra';

/** Errore da mostrare: il testo non contiene mai indirizzi, che possono avere credenziali. */
class UserError extends Error {}

function has(headers, name) {
  return Object.keys(headers).some((k) => k.toLowerCase() === name);
}

/** GET che segue i rinvii. Dà la risposta aperta, con `finalUrl`. */
function open(url, options, hops) {
  const { headers = {}, timeout = 15000 } = options || {};
  const left = hops === undefined ? 5 : hops;
  return new Promise((done, failed) => {
    let target;
    try { target = new URL(url); } catch (e) { failed(new UserError('Indirizzo non valido')); return; }
    if (target.protocol !== 'http:' && target.protocol !== 'https:') { failed(new UserError('Si aprono solo indirizzi http e https')); return; }
    const sent = Object.assign({}, headers);
    if (!has(sent, 'user-agent')) sent['User-Agent'] = USER_AGENT;
    let req;
    try {
      req = (target.protocol === 'https:' ? https : http).get(target, { headers: sent });
    } catch (e) { failed(new UserError('Intestazioni della lista non valide')); return; }
    const timer = setTimeout(() => { req.destroy(); failed(new UserError('Il sito non risponde in tempo')); }, timeout);
    req.on('error', (e) => { clearTimeout(timer); failed(new UserError(/CERT|SSL|TLS/i.test(e.code || '') ? 'Certificato HTTPS del sito non valido' : 'Sito non raggiungibile')); });
    req.on('response', (res) => {
      clearTimeout(timer);
      const to = res.headers.location;
      if (res.statusCode >= 300 && res.statusCode < 400 && to) {
        res.resume();
        if (!left) { failed(new UserError('Il sito rinvia troppe volte')); return; }
        let next;
        try { next = new URL(to, target); } catch (e) { failed(new UserError('Il sito rinvia a un indirizzo non valido')); return; }
        // Le credenziali date per un sito non vanno a un altro.
        const keep = {};
        for (const k of Object.keys(headers)) if (next.host === target.host || !/^(authorization|cookie)$/i.test(k)) keep[k] = headers[k];
        open(next.href, { headers: keep, timeout }, left - 1).then(done, failed);
        return;
      }
      if (res.statusCode < 200 || res.statusCode >= 300) {
        res.destroy();
        failed(new UserError(res.statusCode === 401 || res.statusCode === 403 ? 'Il sito rifiuta l\'accesso (HTTP ' + res.statusCode + ')' : 'Il sito risponde con un errore (HTTP ' + res.statusCode + ')'));
        return;
      }
      res.finalUrl = target.href;
      done(res);
    });
  });
}

/** Legge un testo a pezzi, anche compresso con gzip. `each` riceve i byte. */
async function read(url, options, each) {
  const max = (options && options.max) || 400 * 1024 * 1024;
  const res = await open(url, Object.assign({ timeout: 30000 }, options));
  await new Promise((done, failed) => {
    let out = null, size = 0, idle;
    const stop = (e) => { clearTimeout(idle); res.destroy(); failed(e instanceof UserError ? e : new UserError('Scaricamento interrotto')); };
    const alive = () => { clearTimeout(idle); idle = setTimeout(() => stop(new UserError('Scaricamento fermo da troppo tempo')), 30000); };
    const take = (chunk) => {
      size += chunk.length;
      if (size > max) { stop(new UserError('File troppo grande per la TV')); return; }
      try { each(chunk); } catch (e) { stop(e); }
    };
    const finish = () => { clearTimeout(idle); done(); };
    alive();
    res.on('data', (chunk) => {
      alive();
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
    res.on('end', () => { if (out && out !== 'plain') out.end(); else finish(); });
    res.on('aborted', () => stop());
    res.on('error', stop);
  });
}

async function readAll(url, options) {
  const parts = [];
  await read(url, options, (c) => parts.push(c));
  return Buffer.concat(parts);
}

module.exports = { open, read, readAll, has, UserError };
