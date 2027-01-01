// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// What was read from the guides, kept on the TV: switching it on does not download them again, and
// if a site does not answer the programmes of a few hours ago are still there.
'use strict';
const fs = require('fs');
const os = require('os');
const path = require('path');
const crypto = require('crypto');
const { writable } = require('./logos');

const OLD = 3 * 86400000, MAX = 24 * 1024 * 1024;

class GuideCache {
  constructor(places) {
    // Next to the service only if it is installed: never among the sources.
    const near = fs.existsSync(path.join(__dirname, 'page')) ? [path.join(__dirname, 'guide')] : [];
    this.dir = writable(places || near.concat(path.join(os.tmpdir(), 'palinsestra-guide')));
  }

  /** Addresses may hold passwords: only their hash is written. The number changes with what is kept. */
  file(url, wanted, archive) {
    return path.join(this.dir, crypto.createHash('sha256').update(JSON.stringify([3, url, [...wanted].sort(), [...(archive || [])].sort()])).digest('hex') + '.json');
  }

  /** `{ at, programmes, icons }`, or null. */
  async read(url, wanted, archive) {
    if (!this.dir) return null;
    try {
      const { at, programmes, icons } = JSON.parse(await fs.promises.readFile(this.file(url, wanted, archive), 'utf8'));
      // A clock set back must not keep a guide forever.
      return at <= Date.now() ? { at, programmes: new Map(programmes), icons: new Map(icons) } : null;
    } catch (e) { return null; }
  }

  async write(url, wanted, archive, { programmes, icons }) {
    if (!this.dir) return;
    try {
      const text = JSON.stringify({ at: Date.now(), programmes: [...programmes], icons: [...icons] }), name = this.file(url, wanted, archive);
      if (text.length > MAX) return;
      await fs.promises.writeFile(name + '.parte', text);
      await fs.promises.rename(name + '.parte', name);
      for (const f of await fs.promises.readdir(this.dir)) {
        const one = path.join(this.dir, f);
        if (Date.now() - (await fs.promises.stat(one)).mtimeMs > OLD) await fs.promises.unlink(one);
      }
    } catch (e) { /* without the copy it is downloaded again */ }
  }
}

module.exports = { GuideCache };
