// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Loghi dei canali. Alcuni siti (imgur) rifiutano il browser delle TV LG:
// allora li scarica il servizio, che si presenta come Palinsestra. Pochi alla
// volta, una volta sola (restano su disco) e con una pausa quando il sito dice
// che sono troppi. Se un logo non arriva, la TV mostra le iniziali del canale.
'use strict';
const crypto = require('crypto');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { readAll, UserError } = require('./http');

const TOGETHER = 4, WAITING = 300, MAX_LOGO = 2 * 1024 * 1024, MAX_DISK = 40 * 1024 * 1024, MAX_MEMORY = 6 * 1024 * 1024;
const DAY = 86400000, FRESH = 30 * DAY, PAUSE = 60000, RETRY = 10 * 60000;

/** Che immagine è, dai suoi primi byte: ciò che dichiara il sito non basta. */
function typeOf(b) {
  if (b.length < 12) return null;
  const start = b.toString('latin1', 0, 12);
  if (start.startsWith('\x89PNG')) return 'image/png';
  if (start.startsWith('\xff\xd8\xff')) return 'image/jpeg';
  if (start.startsWith('GIF8')) return 'image/gif';
  if (start.startsWith('RIFF') && start.endsWith('WEBP')) return 'image/webp';
  if (/^ftypavi[fs]$/.test(start.slice(4))) return 'image/avif';
  if (start.startsWith('\0\0\x01\0')) return 'image/x-icon';
  const text = b.toString('utf8', 0, 4096).replace(/^\ufeff/, '').replace(/^\s*(<\?xml[^>]*\?>|<!--[\s\S]*?-->|<!DOCTYPE svg[^>[]*(\[[\s\S]*?\])?>|\s)+/i, '').trim();
  return /^<svg[\s>]/i.test(text) ? 'image/svg+xml' : null;
}

/** La prima cartella in cui si può scrivere: non è scontato, sulla TV. */
function writable(places) {
  for (const dir of places) {
    try {
      fs.mkdirSync(dir, { recursive: true });
      const probe = path.join(dir, 'prova');
      fs.writeFileSync(probe, '');
      fs.unlinkSync(probe);
      return dir;
    } catch (e) { /* la prossima */ }
  }
  return null;
}

class Logos {
  constructor(places) {
    // Accanto al servizio solo se è installato: mai tra i sorgenti.
    const near = fs.existsSync(path.join(__dirname, 'page')) ? [path.join(__dirname, 'loghi')] : [];
    this.dir = writable(places || near.concat(path.join(os.tmpdir(), 'palinsestra-loghi')));
    this.memory = new Map();  // file → byte, dal meno recente
    this.weight = 0;
    this.work = new Map();    // file → richiesta in corso
    this.queue = [];
    this.running = 0;
    this.paused = new Map();  // sito → fino a quando
    this.failed = new Map();  // file → quando riprovare
    this.clean();
  }

  /** L'immagine e il suo tipo. `wanted` dice se serve ancora. */
  get(url, via, wanted) {
    const file = crypto.createHash('sha256').update(url).digest('hex');
    const kept = this.kept(file);
    if (kept) return Promise.resolve(kept);
    const same = this.work.get(file);
    if (same) { same.wanted.push(wanted); return same.result; }
    const job = { file, url, via, wanted: [wanted] };
    job.result = new Promise((done, failed) => { job.done = done; job.failed = failed; });
    this.work.set(file, job);
    this.queue.push(job);
    // Chi scorre l'elenco in fretta lascia indietro i più vecchi.
    if (this.queue.length > WAITING) this.end(this.queue.shift(), new UserError('Troppi loghi insieme'));
    this.next();
    return job.result;
  }

  kept(file) {
    let bytes = this.memory.get(file);
    if (bytes) this.memory.delete(file);
    else if (this.dir) {
      try {
        const name = path.join(this.dir, file);
        if (Date.now() - fs.statSync(name).mtimeMs > FRESH) return null;
        bytes = fs.readFileSync(name);
      } catch (e) { return null; }
      this.weight += bytes.length;
    }
    if (!bytes) return null;
    this.memory.set(file, bytes);
    this.lighten();
    const type = typeOf(bytes);
    return type && { type, bytes };
  }

  keep(file, bytes) {
    this.memory.set(file, bytes);
    this.weight += bytes.length;
    this.lighten();
    if (!this.dir) return;
    // Prima a parte: se la TV si spegne non resta un'immagine a metà.
    const name = path.join(this.dir, file);
    fs.writeFile(name + '.parte', bytes, (e) => { if (!e) fs.rename(name + '.parte', name, () => {}); });
    this.disk += bytes.length;
    if (this.disk > MAX_DISK) this.clean();
  }

  lighten() {
    for (const [file, bytes] of this.memory) {
      if (this.weight <= MAX_MEMORY) return;
      this.memory.delete(file);
      this.weight -= bytes.length;
    }
  }

  /** Toglie dal disco i loghi vecchi e, se sono troppi, i meno recenti. */
  clean() {
    this.disk = 0;
    if (!this.dir) return;
    const all = [];
    try {
      for (const f of fs.readdirSync(this.dir)) { const s = fs.statSync(path.join(this.dir, f)); all.push({ f, size: s.size, at: s.mtimeMs }); }
    } catch (e) { return; }
    all.sort((a, b) => b.at - a.at);
    for (const one of all) {
      const old = Date.now() - one.at > FRESH || this.disk + one.size > MAX_DISK * 3 / 4;
      if (old) { try { fs.unlinkSync(path.join(this.dir, one.f)); } catch (e) { /* resta */ } } else this.disk += one.size;
    }
  }

  next() {
    while (this.running < TOGETHER && this.queue.length) {
      // Prima gli ultimi chiesti: sono quelli a schermo adesso.
      const job = this.queue.pop();
      this.running++;
      this.fetch(job).then((x) => this.end(job, null, x), (e) => this.end(job, e)).then(() => { this.running--; this.next(); });
    }
  }

  end(job, error, found) {
    this.work.delete(job.file);
    if (error) job.failed(error); else job.done(found);
  }

  async fetch(job) {
    if (!job.wanted.some((w) => w())) throw new UserError('Logo non più richiesto');
    let host;
    try { host = new URL(job.url).host; } catch (e) { throw new UserError('Indirizzo non valido'); }
    const now = Date.now();
    if (now < (this.paused.get(host) || 0) || now < (this.failed.get(job.file) || 0)) throw new UserError('Il sito dei loghi non risponde');
    try {
      const bytes = await readAll(job.url, { via: await job.via(), timeout: 10000, max: MAX_LOGO });
      const type = typeOf(bytes);
      if (!type) throw new UserError('Non è un\'immagine');
      this.failed.delete(job.file);
      this.keep(job.file, bytes);
      return { type, bytes };
    } catch (e) {
      if (e.status === 429 || e.status === 503) this.paused.set(host, Date.now() + Math.min(RETRY, Math.max(PAUSE, (e.retryAfter || 0) * 1000)));
      else {
        if (this.failed.size > 5000) this.failed.clear();
        this.failed.set(job.file, Date.now() + RETRY);
      }
      throw e;
    }
  }
}

module.exports = { Logos, typeOf };
