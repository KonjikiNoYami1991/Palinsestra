// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Palinsestra contributors

// Version history of the TV's playlists: who changed what, and how it was before. Same rules and
// same responses as the app (see packages/library_core/lib/src/history.dart and
// packages/backend_core/lib/src/list_history.dart).
//
// A version is the whole list as it was **after** a group of closely spaced edits by the same
// person, compressed. Links and passwords included: it lives where the lists live, in the app's
// storage on the TV, and never leaves it. Whoever manages from outside is only told what changed.
'use strict';
const { T } = require('./lang');
const zlib = require('zlib');
const { UserError } = require('./http');

const PAUSE = 600000, LONGEST = 1800000, DAY = 86400000;
const MOST = 60, MAX_SIZE = 600000, MAX_LABELS = 5;
const ORDER = ''; // in place of a list's identifier: the order of them all

const pack = (v) => zlib.deflateRawSync(JSON.stringify(v)).toString('base64');
const unpack = (s) => JSON.parse(zlib.inflateRawSync(Buffer.from(s, 'base64'), { maxOutputLength: 20000000 }).toString('utf8'));
const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);
const groupName = (g) => g || T('No group', 'Senza gruppo');

/** What is remembered of a list, with the fields always in the same order. */
function look(list) {
  const out = {};
  for (const k of Object.keys(list).sort()) if (k !== 'id' && k !== 'changed') out[k] = list[k];
  return out;
}

const LINK = ['type', 'url', 'server', 'username', 'password'];
const names = () => ({ guide: T('TV guide', 'Guida TV'), every: T('Automatic update', 'Aggiornamento automatico'), agent: 'User-Agent', rules: T('Rules', 'Regole'), picks: 'WorldLiveTV', off: T('Hidden channels', 'Canali nascosti'), pending: T('Choice of what to import', 'Scelta di che cosa importare'), numbers: T('Channel numbers', 'Numeri dei canali'), known: T('New groups', 'Gruppi nuovi') });

/** What changes from `a` to `b`: `[{ kind, title, detail }]`. Never addresses. */
function changes(a, b) {
  const out = [], add = (kind, title, detail) => out.push({ kind, title, detail: detail || null });
  if (Array.isArray(a)) {
    const now = b.map((x) => x[0]), was = a.map((x) => x[0]);
    for (const x of b) if (!was.includes(x[0])) add('added', x[1], 'playlist');
    for (const x of a) if (!now.includes(x[0])) add('removed', x[1], 'playlist');
    const common = was.filter((id) => now.includes(id)), after = now.filter((id) => was.includes(id));
    for (const x of b) if (after.indexOf(x[0]) !== common.indexOf(x[0]) && was.includes(x[0])) add('moved', x[1], T('place ', 'posto ') + (was.indexOf(x[0]) + 1) + ' → ' + (now.indexOf(x[0]) + 1));
    return out;
  }
  if (a.name !== b.name) add('changed', T('Name', 'Nome'), T('“', '«') + a.name + T('” → “', '» → «') + b.name + T('”', '»'));
  if (LINK.some((k) => a[k] !== b[k])) add('changed', 'Link');
  if (!a.off !== !b.off) add('changed', b.off ? T('Off', 'Spenta') : T('On', 'Accesa'));
  for (const k of Object.keys(Object.assign({}, a, b))) if (!LINK.includes(k) && !['name', 'off', 'view'].includes(k) && !same(a[k], b[k])) add('changed', names()[k] || T('Other settings', 'Altre impostazioni'));
  const v = a.view || {}, w = b.view || {}, hidden = v.hidden || [], hiding = w.hidden || [];
  for (const g of hiding) if (!hidden.includes(g)) add('added', groupName(g), T('group hidden', 'gruppo nascosto'));
  for (const g of hidden) if (!hiding.includes(g)) add('removed', groupName(g), T('group hidden', 'gruppo nascosto'));
  if (!same(v.groups || [], w.groups || [])) add('changed', T('Order of the groups', 'Ordine dei gruppi'));
  if (v.sort !== w.sort) add('changed', T('LCN order and numbers', 'Ordine e numeri LCN'));
  const x = v.channels || {}, y = w.channels || {};
  for (const slot of Object.keys(Object.assign({}, x, y))) if (!same(x[slot] || [], y[slot] || [])) add('changed', T('Channel order', 'Ordine dei canali'), groupName(slot.slice(1)));
  for (const k of Object.keys(Object.assign({}, v, w))) if (!['hidden', 'groups', 'sort', 'channels'].includes(k) && !same(v[k], w[k])) add('changed', names()[k] || T('Other settings', 'Altre impostazioni'));
  return out;
}

/** What the step from `a` to `b` is called, in short. */
function labelOf(a, b) {
  const all = changes(a, b);
  if (Array.isArray(a)) return T('Order of the playlists', 'Ordine delle playlist');
  const first = all.find((c) => c.kind === 'changed') || all[0];
  if (!first) return T('Edit', 'Modifica');
  if (first.detail !== T('group hidden', 'gruppo nascosto')) return first.title;
  return all.length > 1 ? T('Visible groups', 'Gruppi visibili') : (first.kind === 'added' ? T('Hidden “', 'Nascosto «') : T('Shown “', 'Mostrato «')) + first.title + T('”', '»');
}

const two = (n) => String(n).padStart(2, '0');
const day = (t) => { const d = new Date(t); return d.getDate() + '/' + (d.getMonth() + 1) + '/' + d.getFullYear() + ' ' + two(d.getHours()) + ':' + two(d.getMinutes()); };

class History {
  constructor(now) {
    this.now = now || Date.now;
    this.items = []; // oldest first; never changed in place, so it is possible to go back
  }

  /** What the TV's page had saved. */
  set(raw) {
    const text = (v, max) => (typeof v === 'string' ? v.slice(0, max) : '');
    this.items = (Array.isArray(raw) ? raw : []).filter((v) => v && Number.isSafeInteger(v.id) && typeof v.of === 'string' && typeof v.data === 'string' && v.from > 0 && v.at >= v.from).map((v) => ({
      id: v.id, of: v.of, from: v.from, at: v.at, edits: Number(v.edits) || 1, data: v.data, author: text(v.author, 40), name: text(v.name, 60),
      labels: (Array.isArray(v.labels) ? v.labels : []).slice(0, MAX_LABELS).map((l) => text(l, 200)), auto: v.auto === true, alone: v.alone === true,
    }));
  }

  last(of) { return this.of(of).pop(); }
  of(of) { return this.items.filter((v) => v.of === of); }

  /** Records the step of the lists from `before` to `after`, made by `author`. */
  saved(before, after, author, label) {
    for (const list of after) {
      const old = before.find((l) => l.id === list.id);
      if (!old) this.record(list.id, null, look(list), author, T('Added', 'Aggiunta'));
      else if (!same(look(old), look(list))) this.record(list.id, look(old), look(list), author, label);
    }
    const ids = (from, other) => from.map((l) => l.id).filter((id) => other.some((l) => l.id === id));
    const names = (lists) => lists.map((l) => [l.id, l.name]);
    if (!same(ids(before, after), ids(after, before))) this.record(ORDER, names(before), names(after), author, label);
    // With a list removed, what was remembered of it goes too, passwords included.
    this.items = this.items.filter((v) => v.of === ORDER || after.some((l) => l.id === v.of));
    this.thin();
  }

  record(of, before, after, author, label) {
    const now = this.now();
    let last = this.last(of);
    // The first time, or if it changed without going through here, how it was is kept.
    if (before && (!last || (of !== ORDER && !same(unpack(last.data), before)))) last = this.push({ of, from: now, at: now, labels: [last ? labelOf(unpack(last.data), before) : T('As it was before', 'Com\'era prima')], author: '', auto: true, alone: true, data: pack(before) });
    const text = label || (before ? labelOf(before, after) : T('Edit', 'Modifica')), alone = !!label || !before;
    if (last && !last.alone && !alone && !last.name && last.author === author && now >= last.at && now - last.at < PAUSE && now - last.from < LONGEST) {
      const first = this.of(of).slice(-2)[0];
      // Back by itself to how it was: nothing happened.
      if (first !== last && same(unpack(first.data), after)) { this.items = this.items.filter((v) => v !== last); return; }
      const labels = [text].concat(last.labels.filter((l) => l !== text)).slice(0, MAX_LABELS);
      this.items = this.items.map((v) => (v === last ? Object.assign({}, v, { at: now, edits: v.edits + 1, labels, data: pack(after) }) : v));
      return;
    }
    this.push({ of, from: now, at: now, labels: [text], author, auto: false, alone, data: pack(after) });
  }

  push(v) {
    const id = this.items.reduce((n, x) => Math.max(n, x.id), 0) + 1;
    const all = Object.assign({ id, edits: 1, name: '' }, v);
    this.items = this.items.concat(all);
    return all;
  }

  /** Thins out the old ones. The last of each list and those with a name always stay. */
  thin() {
    const now = this.now(), drop = new Set(), kept = new Map(), seen = new Set();
    const last = new Set(), free = (v) => !v.name && !last.has(v);
    for (const v of this.items.slice().reverse()) {
      if (!seen.has(v.of)) { seen.add(v.of); last.add(v); }
      const age = now - v.at, step = age < 2 * DAY ? 0 : age < 30 * DAY ? DAY : age < 365 * DAY ? 7 * DAY : 30 * DAY;
      const slot = v.of + '\n' + step + '\n' + (step ? Math.floor(v.at / step) : v.id), n = kept.get(v.of) || 0;
      if (free(v) && (kept.has(slot) || n >= MOST)) { drop.add(v); continue; }
      kept.set(slot, 1);
      kept.set(v.of, n + 1);
    }
    let size = this.items.reduce((n, v) => n + (drop.has(v) ? 0 : v.data.length), 0);
    for (const v of this.items) if (size > MAX_SIZE && free(v) && !drop.has(v)) { drop.add(v); size -= v.data.length; }
    if (drop.size) this.items = this.items.filter((v) => !drop.has(v));
  }

  // ------------------------------------------------------------- requests

  find(of, id) {
    const found = this.items.find((v) => v.of === of && v.id === id);
    if (!found) throw new UserError(T('This version is no longer there', 'Questa versione non c\'è più'));
    return found;
  }

  list(of) {
    const all = this.of(of).reverse();
    return { items: all.map((v, i) => ({ id: v.id, at: v.at, title: v.labels[0] || T('Edit', 'Modifica'), labels: v.labels, edits: v.edits, author: v.author || null, name: v.name || null, auto: v.auto, current: i === 0, count: null })), content: false, order: of !== ORDER };
  }

  compare(of, id, now) {
    const all = changes(unpack(this.find(of, id).data), now);
    return { total: all.length, items: all.slice(0, 200) };
  }

  /** The content of a version, and what its restore is called. */
  content(of, id) {
    const v = this.find(of, id);
    return { data: unpack(v.data), label: T('Restored the version of ', 'Ripristinata la versione del ') + day(v.at) };
  }

  name(of, id, name) {
    const v = this.find(of, id), text = String(name || '').trim().slice(0, 60);
    const size = this.items.reduce((n, x) => n + (x.name || x === v ? x.data.length : 0), 0);
    if (text && size > MAX_SIZE / 2) throw new UserError(T('Too many versions with a name: remove the name from some', 'Troppe versioni con un nome: togli il nome a qualcuna'));
    this.items = this.items.map((x) => (x === v ? Object.assign({}, x, { name: text }) : x));
    this.thin();
  }
}

module.exports = { History, ORDER, look, changes };
