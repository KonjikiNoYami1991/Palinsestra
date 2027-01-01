// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Parental control of the TV on its own: same rules, same PIN record and same answers as the server
// (packages/library_core/lib/src/parental.dart, server/lib/src/parental.dart). Without a PIN it
// blocks nothing. The PIN is kept only as a costly salted fingerprint.
'use strict';
const { T } = require('./lang');
const crypto = require('crypto');
const { UserError } = require('./http');
const { certain } = require('./variants');
const { nameKey } = require('./lcn');

const KEYWORDS = ['adult', 'adults', 'adulti', 'xxx', '18+', 'porn', 'porno', 'erotic', 'erotico', 'erotica', 'for adults', 'per adulti'];
const ROUNDS = 120000, FREE = 5, WAITS = [1, 2, 5, 15].map((m) => m * 60000), LONGEST = 720, AFTER_PIN = 15;

/** It takes the PIN (`423`, like the server). */
class LockedError extends UserError {
  constructor() {
    super(T('Blocked by parental control: the PIN is needed', 'Bloccato dal controllo parentale: serve il PIN'));
    this.status = 423;
    this.data = { error: 'locked' };
  }
}

function refused(wait) {
  const e = new UserError(wait ? T('Too many wrong PINs: try again in ', 'Troppi PIN sbagliati: riprova tra ') + Math.ceil(wait / 60000) + ' min' : T('Wrong PIN', 'PIN sbagliato'));
  e.status = wait ? 429 : 403;
  e.data = wait ? { error: 'pin_wait', wait: Math.ceil(wait / 1000) } : { error: 'pin' };
  return e;
}

const strings = (v) => [...new Set((Array.isArray(v) ? v : []).filter((x) => typeof x === 'string'))];
const words = (v) => strings(strings(v).map((w) => w.trim().toLowerCase())).filter((w) => w && !KEYWORDS.includes(w)).slice(0, 200);

/** What the TV's page saved; `null` = off. */
function cleanParental(raw) {
  if (!raw || typeof raw !== 'object' || typeof raw.pinHash !== 'string' || typeof raw.pinSalt !== 'string') return null;
  const a = raw.attempts || {};
  return {
    pinHash: raw.pinHash, pinSalt: raw.pinSalt, kdf: /^pbkdf2-hmac-sha256:\d{4,7}$/.test(raw.kdf) ? raw.kdf : 'pbkdf2-hmac-sha256:' + ROUNDS,
    hideAdult: raw.hideAdult !== false, lockedGroups: strings(raw.lockedGroups), lockedChannels: strings(raw.lockedChannels), lockedSources: strings(raw.lockedSources), extraKeywords: words(raw.extraKeywords),
    attempts: a.failures > 0 ? { failures: Math.floor(a.failures), until: Number(a.until) || 0 } : undefined,
  };
}

const valid = (pin) => typeof pin === 'string' && /^\d{4,8}$/.test(pin);
const derive = (pin, salt, rounds) => new Promise((done, failed) => crypto.pbkdf2(pin, salt, rounds, 32, 'sha256', (e, key) => (e ? failed(e) : done(key))));

/** Who a channel is, in every group and list: a block must not depend on where it was found. */
const keyOf = (e) => certain(e) || 'n' + (e.plain === undefined ? nameKey(e.name) : e.plain);

class Parental {
  /** `save()` stores `data` on the TV; `changed()`: something was just locked or opened. */
  constructor(save, changed) {
    this.data = null;
    this.save = save;
    this.changed = changed;
    this.open = new Map();   // who ('tv' or the fingerprint of a device) → until when
    this.last = Promise.resolve();
    this.version = 0;
  }

  get on() { return !!this.data; }

  set(data) {
    if (JSON.stringify(data) === JSON.stringify(this.data)) return;
    this.data = data;
    this.version++;
    this.adult = null;
  }

  close() { clearTimeout(this.timer); }

  // ------------------------------------------------------------- rules

  isAdult(group) {
    if (!this.adult) this.adult = new RegExp('(^|[^\\p{L}\\p{N}])(' + KEYWORDS.concat(this.data ? this.data.extraKeywords : []).map((w) => w.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')).join('|') + ')(?![\\p{L}\\p{N}])', 'u');
    return this.adult.test(String(group || '').toLowerCase());
  }

  /** The blocks on `entries`: `{ locks(e), hides(e) }`. */
  view(entries) {
    const d = this.data, blocked = new Set(), adults = new Set(), single = new Set(d ? d.lockedChannels : []), groups = new Set(d ? d.lockedGroups : []), lists = new Set(d ? d.lockedSources : []), known = new Map();
    const adult = (g) => { if (!known.has(g)) known.set(g, this.isAdult(g)); return known.get(g); };
    const of = (e) => [e.group, e.own].filter((g) => g !== undefined);
    const isBlocked = (e) => lists.has(e.list) || of(e).some((g) => groups.has(g)), isAdult = (e) => of(e).some(adult);
    // Certainly the same channel in another group: as in the app, it is blocked there too.
    if (d) for (const e of entries) { const who = certain(e); if (!who) continue; if (isBlocked(e)) blocked.add(who); if (isAdult(e)) adults.add(who); }
    const hidden = (e) => !!d && (isAdult(e) || adults.has(certain(e)));
    return {
      locks: (e) => !!d && (isBlocked(e) || hidden(e) || blocked.has(certain(e)) || single.has(keyOf(e))),
      hides: (e) => !!d && d.hideAdult && hidden(e),
    };
  }

  /** A category of films or series. */
  locksCategory(list, name) { return this.on && (this.data.lockedSources.includes(list) || this.data.lockedGroups.includes(name) || this.isAdult(name)); }

  // ------------------------------------------------------- lock and unlock

  /** Until when it is open for `who` (0 = locked). */
  until(who) { const t = this.open.get(who) || 0; return t > Date.now() ? t : 0; }

  /** Is it blocked now for `who`? */
  locked(who) { return this.on && !this.until(who); }

  need(who) { if (this.locked(who)) throw new LockedError(); }

  state(who) {
    if (!this.on) return undefined;
    const until = this.until(who);
    return { locked: !until, until: until ? new Date(until).toISOString() : undefined, manage: true };
  }

  grant(who, minutes) {
    // No longer than this, even if the clock of the TV moves.
    this.open.set(who, Date.now() + Math.min(LONGEST, minutes) * 60000);
    this.schedule();
    this.changed();
    return { until: new Date(this.until(who)).toISOString() };
  }

  lock(who) { if (who === undefined) this.open.clear(); else this.open.delete(who); this.schedule(); this.changed(); }

  schedule() {
    clearTimeout(this.timer);
    const next = Math.min(...[...this.open.values()].filter((t) => t > Date.now()));
    if (!Number.isFinite(next)) return;
    this.timer = setTimeout(() => { this.schedule(); this.changed(); }, next - Date.now() + 20);
    this.timer.unref();
  }

  /** How many milliseconds before trying again. */
  wait() { const a = this.data && this.data.attempts; return a ? Math.max(0, Math.min(a.until - Date.now(), WAITS[WAITS.length - 1])) : 0; }

  /** Checks the PIN: one at a time, and the wrong ones count even if the TV is turned off. */
  check(pin) {
    const work = this.last.then(async () => {
      const d = this.data;
      if (!d) return;
      if (this.wait()) throw refused(this.wait());
      if (valid(pin)) {
        const failures = (d.attempts ? d.attempts.failures : 0) + 1;
        d.attempts = { failures, until: failures >= FREE ? Date.now() + WAITS[Math.min(failures - FREE, WAITS.length - 1)] : 0 };
        const right = crypto.timingSafeEqual(await derive(pin, Buffer.from(d.pinSalt, 'base64'), Number(d.kdf.split(':')[1])), Buffer.concat([Buffer.from(d.pinHash, 'base64'), Buffer.alloc(32)]).slice(0, 32));
        const counted = failures > 1;
        if (right) delete d.attempts;
        if (!right || counted) this.save().catch(() => {});
        if (right) return;
      }
      throw refused(this.wait());
    });
    this.last = work.catch(() => {});
    return work;
  }

  // ------------------------------------------------------------- requests

  async unlock(who, data) {
    const minutes = data.minutes === undefined ? 60 : data.minutes;
    if (!(minutes >= 1 && minutes <= LONGEST)) throw new UserError(T('minutes: between 1 and 720', 'minutes: tra 1 e 720'));
    // `check`: the PIN is asked for again, to confirm something.
    if (!this.on || (this.until(who) && data.check !== true)) return { state: this.state(who) };
    await this.check(data.pin);
    return this.until(who) ? { state: this.state(who) } : this.grant(who, minutes);
  }

  /** Changes PIN and blocks. `found(item)`: the key of a channel, its group or its list, if it exists. */
  async change(who, data, found) {
    if (this.on) this.need(who);
    const pin = data.pin, d = this.data;
    if (pin !== undefined && !valid(pin)) throw new UserError(T('The PIN has 4 to 8 digits', 'Il PIN ha da 4 a 8 cifre'));
    if (!d && pin === undefined) throw new UserError(T('Choose a PIN first', 'Prima scegli un PIN'));
    // Being unlocked is not enough to change the PIN or remove it.
    if (d && (pin !== undefined || data.off === true)) await this.check(data.current);
    let next = null;
    if (data.off !== true) {
      next = Object.assign({ hideAdult: true, lockedGroups: [], lockedChannels: [], lockedSources: [], extraKeywords: [] }, d);
      const fields = { channel: 'lockedChannels', url: 'lockedChannels', group: 'lockedGroups', title: 'lockedGroups', source: 'lockedSources' };
      for (const i of Array.isArray(data.items) ? data.items : []) {
        const field = i && Object.prototype.hasOwnProperty.call(fields, i.kind) && typeof i.id === 'string' && typeof i.on === 'boolean' && fields[i.kind], key = field && found(i);
        // Those sent by an app may name what is not on this TV.
        if (field && typeof key !== 'string' && (i.kind === 'url' || i.kind === 'title')) continue;
        if (typeof key !== 'string') throw new UserError(T('This is no longer there', 'Questo non c\'è più'));
        next[field] = next[field].filter((x) => x !== key).concat(i.on ? key : []);
      }
      if (typeof data.hideAdult === 'boolean') next.hideAdult = data.hideAdult;
      if (Array.isArray(data.extraKeywords)) next.extraKeywords = words(data.extraKeywords);
      if (pin !== undefined) {
        const salt = crypto.randomBytes(16);
        Object.assign(next, { pinHash: (await derive(pin, salt, ROUNDS)).toString('base64'), pinSalt: salt.toString('base64'), kdf: 'pbkdf2-hmac-sha256:' + ROUNDS });
        delete next.attempts;
      }
      next = cleanParental(next);
    }
    this.set(next);
    try { await this.save(); } catch (e) { if (this.data === next) this.set(d); throw e; }
    if (!next || pin !== undefined) this.lock(); else this.changed();
    return next && pin !== undefined ? this.grant(who, AFTER_PIN) : {};
  }
}

module.exports = { Parental, LockedError, cleanParental, keyOf, KEYWORDS };
